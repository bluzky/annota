//
//  ContentView.swift
//  Annota
//
//  Created by Flex on 12/11/25.
//

import SwiftUI
import AppKit
import AnotarCanvas

struct ContentView: View {
    @StateObject private var viewModel = CanvasViewModel()
    @StateObject private var toolRegistry = ToolRegistry.shared
    @StateObject private var attributeStore = ToolAttributeStore()
    @EnvironmentObject private var settings: SettingsManager<AnnotaSettings>
    @State private var keyMonitor: Any?
    @State private var lastShapeTool: DrawingTool = .rectangle
    @AppStorage("pinInspector") private var showInspector = false
    @State private var isPeekingInspector = false
    @State private var hidePeekTask: Task<Void, Never>?
    /// Toolbar lock: on keeps the drawing tool active, off returns to Select
    @AppStorage("toolLocked") private var toolLocked = false
    /// Objects just drawn with the text tool, selected once editing ends
    @State private var pendingDrawnIds: [UUID] = []

    var body: some View {
        ZStack(alignment: .top) {
            // Canvas fills the entire space
            CanvasView(viewModel: viewModel)
                .frame(minWidth: 800, minHeight: 600)
                // Draw the canvas under the transparent title bar
                .ignoresSafeArea(.container, edges: .top)
                .onContinuousHover { phase in
                    // Pointer back on the canvas: put the peeking panel away
                    if case .active = phase, isPeekingInspector { scheduleHidePeek() }
                }

            // Floating toolbars overlaid at the bottom
            HStack {
                Spacer()
                VStack(spacing: 4) {
                    Spacer()

                    // Shape picker strip above the main toolbar while a shape tool is active
                    if showSubToolbar {
                        SubToolbarView(viewModel: viewModel, lastShapeTool: $lastShapeTool)
                    }

                    // Main toolbar - floating at the bottom of the window
                    ToolbarView(viewModel: viewModel, toolRegistry: toolRegistry, lastShapeTool: $lastShapeTool)
                        .padding(.bottom, 16)
                }
                Spacer()
            }
        }
        // Reset view / zoom out / zoom in, bottom left
        .overlay(alignment: .bottomLeading) {
            ZoomControlsView()
                .padding(.leading, 16)
                .padding(.bottom, 16)
        }
        // Floating panel over the canvas, so the canvas and toolbar never move
        .overlay(alignment: .topTrailing) {
            inspectorOverlay
        }
        .frame(minWidth: 800, minHeight: 600)
        .toolbar {
            // Copy and export, next to the pin button (same actions as the File menu)
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    AppState.shared.zoomToFit()
                } label: {
                    Label("Zoom to Fit", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
                }
                .help("Zoom to Fit: show all drawings (⇧1). Reset View: ⌘0")

                Button {
                    AppState.shared.copyToClipboard()
                } label: {
                    Label("Copy Image", systemImage: "doc.on.doc")
                }
                .help("Copy Image to Clipboard (⇧⌘C)")
                .disabled(viewModel.objects.isEmpty)

                Menu {
                    Button("Export as PNG…") { AppState.shared.requestExport(format: .png) }
                    Button("Export as JPEG…") { AppState.shared.requestExport(format: .jpeg) }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .menuIndicator(.hidden)
                .help("Export Image (⇧⌘E for PNG)")
                .disabled(viewModel.objects.isEmpty)
            }

            ToolbarItem(placement: .primaryAction) {
                Button {
                    showInspector.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.trailing")
                }
                .help(showInspector ? "Unpin Inspector (B)" : "Pin Inspector (B)")
                .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .navigationTitle(windowTitle)
        .focusedSceneObject(viewModel)
        .onAppear {
            AppState.shared.canvasViewModel = viewModel
            attributeStore.sync(to: viewModel)
            viewModel.smartGuidesEnabled = settings.current.canvas.smartGuides
            viewModel.snapToGrid = settings.current.canvas.snapToGrid
            installKeyMonitor()
        }
        .onChange(of: settings.current.canvas.smartGuides) { _, enabled in
            viewModel.smartGuidesEnabled = enabled
        }
        .onChange(of: settings.current.canvas.snapToGrid) { _, enabled in
            viewModel.snapToGrid = enabled
        }
        .onChange(of: hasSelection) { _, selected in
            if !selected {
                hidePeekTask?.cancel()
                isPeekingInspector = false
            }
        }
        .onChange(of: showInspector) { _, _ in
            hidePeekTask?.cancel()
            isPeekingInspector = false
        }
        .onChange(of: viewModel.objects.count) { oldCount, newCount in
            handleObjectsAdded(count: newCount - oldCount)
        }
        .onChange(of: viewModel.isAnyObjectEditing) { _, editing in
            // Text drawn with the tool: switch to Select only after typing ends
            if !editing, !pendingDrawnIds.isEmpty {
                finishDrawing(pendingDrawnIds)
            }
        }
        .onChange(of: viewModel.selectedTool) { _, newTool in
            // A manual tool switch cancels a pending return to Select
            pendingDrawnIds = []
            hidePeekTask?.cancel()
            isPeekingInspector = false
            attributeStore.sync(to: viewModel)
            // Track the last-used shape tool
            if toolRegistry.tool(for: newTool)?.category == .shape {
                lastShapeTool = newTool
            }
        }
        .onReceive(viewModel.$currentToolAttributes) { _ in
            // Persist changes made by framework-side controls (e.g. ArrowToolControls)
            attributeStore.persist(from: viewModel)
        }
        .onDisappear {
            if let monitor = keyMonitor {
                NSEvent.removeMonitor(monitor)
                keyMonitor = nil
            }
        }
    }

    // MARK: - Text editing

    /// Commit in-place text editing and leave the edited object selected with
    /// the Select tool active. Empty new text objects are discarded by the
    /// framework when editing ends, so only surviving objects get selected.
    private func commitTextEditing() {
        let editedIds = viewModel.objects.filter { $0.isEditing }.map(\.id)
        viewModel.endAllEditing()
        if viewModel.selectedTool != .select {
            viewModel.selectedTool = .select // also clears the selection
        }
        let remaining = Set(editedIds.filter { viewModel.object(withId: $0) != nil })
        if !remaining.isEmpty {
            viewModel.selectMultiple(ids: remaining)
        }
    }

    // MARK: - Tool lock

    /// When the tool is unlocked, drawing an object switches back to Select with
    /// the new object selected. Text waits until editing ends, since switching
    /// tools would end editing before the user types.
    private func handleObjectsAdded(count: Int) {
        let tool = viewModel.selectedTool
        guard count > 0, !toolLocked, tool != .select, tool != .hand else { return }
        // New objects get the highest zIndex, so they are last
        let newObjects = viewModel.objects.suffix(count)
        // Only react to objects the active tool drew. E.g. a path finished because
        // the user switched to the rectangle tool shouldn't pull them into Select.
        // (Images have no tool: they come from the pixelate tool or a paste.)
        let drawnByActiveTool = newObjects.allSatisfy { object in
            PropertyPanelView.tool(for: object).map { $0 == tool } ?? true
        }
        guard drawnByActiveTool else { return }
        let ids = newObjects.map(\.id)
        if newObjects.contains(where: { $0.isEditing }) {
            pendingDrawnIds = ids
        } else {
            finishDrawing(ids)
        }
    }

    private func finishDrawing(_ ids: [UUID]) {
        pendingDrawnIds = []
        viewModel.selectedTool = .select
        // Empty text objects may have been discarded when editing ended
        let remaining = Set(ids.filter { viewModel.object(withId: $0) != nil })
        if !remaining.isEmpty {
            viewModel.selectMultiple(ids: remaining)
        }
    }

    // MARK: - Inspector

    private var hasSelection: Bool { viewModel.selectionState.hasSelection }

    private static let panelWidth: CGFloat = 272
    private static let panelMargin: CGFloat = 12
    /// How much of an unpinned panel stays visible at the right edge
    private static let peekWidth: CGFloat = 18

    private enum PanelPlacement { case hidden, peeking, revealed }

    /// - Hand tool: hidden.
    /// - Select tool: open while something is selected, hidden otherwise.
    /// - Drawing tools: tucked to the edge (hover to open), or open if pinned
    ///   with the toolbar button / ⌘E. Hidden for a tool with no settings.
    private var panelPlacement: PanelPlacement {
        let tool = viewModel.selectedTool
        if tool == .hand { return .hidden }
        if tool == .select { return hasSelection ? .revealed : .hidden }
        let toolHasSettings = toolRegistry.tool(for: tool).map(PropertyPanelView.hasEditableAttributes) ?? false
        if !toolHasSettings && !hasSelection { return .hidden }
        return showInspector || isPeekingInspector ? .revealed : .peeking
    }

    /// Trailing padding that places the card. Negative values push it past the
    /// window edge. Animating layout (not .offset) moves the AppKit-backed
    /// controls inside the panel together with its background.
    private var panelTrailingPadding: CGFloat {
        switch panelPlacement {
        case .revealed: return 0
        case .peeking: return Self.peekWidth - Self.panelWidth - Self.panelMargin
        case .hidden: return -(Self.panelWidth + Self.panelMargin + 24) // fully off, shadow included
        }
    }

    /// The panel floats over the right side of the canvas while something is
    /// selected. `showInspector` (toolbar button / ⌥⌘I) pins it open. Unpinned,
    /// it tucks away leaving a sliver at the right edge; hovering the sliver
    /// slides it out until the pointer returns to the canvas.
    private var inspectorOverlay: some View {
        let placement = panelPlacement
        return PropertyPanelView(viewModel: viewModel, toolRegistry: toolRegistry, attributeStore: attributeStore)
            // Tucked away, only the card's edge and grip show, not slivers of its controls
            .opacity(placement == .revealed ? 1 : 0)
            .frame(width: Self.panelWidth)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.primary.opacity(placement == .peeking ? 0.3 : 0.08), lineWidth: placement == .peeking ? 1.5 : 1)
            )
            .overlay(alignment: .leading) {
                if placement == .peeking {
                    // Grip so the tucked-away panel reads as something to pull out
                    Capsule()
                        .fill(Color.secondary.opacity(0.7))
                        .frame(width: 4, height: 40)
                        .padding(.leading, 6)
                        .transition(.opacity)
                }
            }
            .overlay {
                if placement == .peeking {
                    // Tucked away: the sliver only reveals on hover, it doesn't take clicks
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white.opacity(0.001))
                        .onHover { inside in
                            guard inside else { return }
                            hidePeekTask?.cancel()
                            isPeekingInspector = true
                        }
                }
            }
            .shadow(color: .black.opacity(0.12), radius: 12, y: 2)
            // Scrolling inside the panel must not pan the canvas
            .blocksCanvasScroll()
            // The margin to the window edge belongs to the panel, so hovering it
            // doesn't count as returning to the canvas (which would tuck the panel
            // away under the pointer and re-reveal it in a loop)
            .padding(.trailing, Self.panelMargin)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { hidePeekTask?.cancel() }
            }
            .geometryGroup()
            .allowsHitTesting(placement != .hidden)
            .padding(.top, 8)
            .padding(.trailing, panelTrailingPadding)
            // Leave room for the bottom toolbar so the two never overlap
            .padding(.bottom, 80)
            .animation(.spring(response: 0.32, dampingFraction: 0.88), value: placement)
    }

    /// Hide after a short grace period so a quick overshoot doesn't close the panel.
    private func scheduleHidePeek() {
        guard hidePeekTask == nil || hidePeekTask!.isCancelled else { return }
        hidePeekTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            isPeekingInspector = false
            hidePeekTask = nil
        }
    }

    private var windowTitle: String {
        if let url = viewModel.currentFileURL {
            let name = url.deletingPathExtension().lastPathComponent
            return viewModel.isDirty ? "\(name) — Edited" : name
        }
        return "Untitled"
    }

    // The sub-toolbar only holds the shape picker now
    private var showSubToolbar: Bool {
        !viewModel.selectionState.hasSelection
            && toolRegistry.tool(for: viewModel.selectedTool)?.category == .shape
    }

    // MARK: - Keyboard Shortcuts

    /// Build a mapping from key character → DrawingTool using current settings.
    /// The shape key maps to whatever the last-used shape tool is.
    private func toolKeyMap() -> [String: DrawingTool] {
        let keys = settings.current.toolKeys
        return [
            keys.select: .select,
            keys.hand: .hand,
            keys.text: .text,
            keys.shape: lastShapeTool,
            keys.line: .line,
            keys.arrow: .arrow,
            keys.pencil: .pencil,
            keys.highlight: .highlight,
            keys.stepNumber: .stepNumber,
            keys.pixelate: .pixelate,
            // Fixed (not in settings yet, so older settings files keep loading)
            ToolbarView.pathKey: .path,
        ]
    }

    /// Check if event matches a keyboard shortcut pattern (e.g., "cmd+shift+]")
    private func matchesShortcut(_ event: NSEvent, _ pattern: String) -> Bool {
        let parts = pattern.lowercased().split(separator: "+").map(String.init)
        guard let keyChar = parts.last else { return false }

        var expectedModifiers: NSEvent.ModifierFlags = []
        for part in parts.dropLast() {
            switch part {
            case "cmd", "command": expectedModifiers.insert(.command)
            case "shift": expectedModifiers.insert(.shift)
            case "ctrl", "control": expectedModifiers.insert(.control)
            case "opt", "option", "alt": expectedModifiers.insert(.option)
            default: break
            }
        }

        let actualModifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Special key mapping
        let eventKey: String
        if keyChar == "left" && event.keyCode == 123 {
            eventKey = "left"
        } else if keyChar == "right" && event.keyCode == 124 {
            eventKey = "right"
        } else if keyChar == "up" && event.keyCode == 126 {
            eventKey = "up"
        } else if keyChar == "down" && event.keyCode == 125 {
            eventKey = "down"
        } else if keyChar == "[" || keyChar == "]" {
            eventKey = event.characters?.lowercased() ?? ""
        } else {
            eventKey = event.charactersIgnoringModifiers?.lowercased() ?? ""
        }

        return actualModifiers == expectedModifiers && eventKey == keyChar
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Escape while editing text (text object, shape text, line/arrow label):
            // commit the text, switch to Select and keep the edited object selected
            if event.keyCode == 53, viewModel.isAnyObjectEditing {
                commitTextEditing()
                return nil
            }

            // Let text fields handle their own keyboard input: canvas text editing,
            // and any focused text field (panel number fields, the hex field in the
            // color popover window). Otherwise Backspace would delete the selection.
            if viewModel.isAnyObjectEditing || event.window?.firstResponder is NSText {
                return event
            }

            // A tool in the middle of a multi-click drawing (the path tool) gets
            // Return / Escape / Backspace first, before Backspace deletes the selection
            if let tool = toolRegistry.tool(for: viewModel.selectedTool),
               tool.isInProgress(viewModel: viewModel),
               event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.shift).isEmpty {
                let key: CanvasToolKey?
                switch event.keyCode {
                case 36, 76: key = .returnKey     // Return, keypad Enter
                case 53: key = .escape
                case 51, 117: key = .deleteBackward // Backspace, forward delete
                default: key = nil
                }
                if let key, tool.handleKey(key, viewModel: viewModel) {
                    return nil
                }
            }

            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let keys = settings.current.commandKeys

            // Cmd+A: Select All
            if matchesShortcut(event, keys.selectAll) {
                viewModel.selectMultiple(ids: Set(viewModel.objects.map { $0.id }))
                return nil
            }

            // Cmd+C: Copy
            if matchesShortcut(event, keys.copy) {
                viewModel.copySelection()
                return nil
            }

            // Cmd+X: Cut
            if matchesShortcut(event, keys.cut) {
                viewModel.cutSelection()
                return nil
            }

            // Cmd+V: Paste
            if matchesShortcut(event, keys.paste) {
                viewModel.pasteFromClipboard(viewportSize: viewModel.canvasSize)
                return nil
            }

            // Cmd+Z: Undo
            if matchesShortcut(event, keys.undo) {
                viewModel.undoManager?.undo(on: viewModel)
                return nil
            }

            // Cmd+Shift+Z: Redo
            if matchesShortcut(event, keys.redo) {
                viewModel.undoManager?.redo(on: viewModel)
                return nil
            }

            // Z-order arrangement
            if matchesShortcut(event, keys.bringToFront) {
                viewModel.bringToFront()
                return nil
            }
            if matchesShortcut(event, keys.bringForward) {
                viewModel.bringForward()
                return nil
            }
            if matchesShortcut(event, keys.sendBackward) {
                viewModel.sendBackward()
                return nil
            }
            if matchesShortcut(event, keys.sendToBack) {
                viewModel.sendToBack()
                return nil
            }

            // Alignment (requires 2+ selected)
            if viewModel.selectionState.selectedIds.count >= 2 {
                if matchesShortcut(event, keys.alignLeft) {
                    viewModel.alignSelected(.left)
                    return nil
                }
                if matchesShortcut(event, keys.alignRight) {
                    viewModel.alignSelected(.right)
                    return nil
                }
                if matchesShortcut(event, keys.alignTop) {
                    viewModel.alignSelected(.top)
                    return nil
                }
                if matchesShortcut(event, keys.alignBottom) {
                    viewModel.alignSelected(.bottom)
                    return nil
                }
                if matchesShortcut(event, keys.alignCenterH) {
                    viewModel.alignSelected(.centerHorizontal)
                    return nil
                }
                if matchesShortcut(event, keys.alignCenterV) {
                    viewModel.alignSelected(.centerVertical)
                    return nil
                }
            }

            // Distribution (requires 3+ selected)
            if viewModel.selectionState.selectedIds.count >= 3 {
                if matchesShortcut(event, keys.distributeH) {
                    viewModel.distributeSelected(.horizontal)
                    return nil
                }
                if matchesShortcut(event, keys.distributeV) {
                    viewModel.distributeSelected(.vertical)
                    return nil
                }
            }

            // Delete (keyCode 51) or Forward Delete (keyCode 117)
            if modifiers.isEmpty && (event.keyCode == 51 || event.keyCode == 117) {
                if viewModel.selectionState.hasSelection {
                    viewModel.deleteSelected()
                    return nil
                }
            }

            // ⇧1 zooms to fit all objects (like Excalidraw)
            if modifiers == .shift, event.keyCode == 18 { // the "1" key
                AppState.shared.zoomToFit()
                return nil
            }

            // B pins/unpins the property panel. Like all quick keys this only runs
            // when no text field or canvas text is being edited (checked above).
            if modifiers.isEmpty, event.charactersIgnoringModifiers?.lowercased() == "b" {
                showInspector.toggle()
                return nil
            }

            // X toggles the toolbar lock (keep the tool active after drawing)
            if modifiers.isEmpty, event.charactersIgnoringModifiers?.lowercased() == ToolbarView.lockKey {
                toolLocked.toggle()
                return nil
            }

            // Tool quick keys — single key without modifiers switches the active tool
            if modifiers.isEmpty, let key = event.charactersIgnoringModifiers?.lowercased() {
                let map = toolKeyMap()
                if let tool = map[key] {
                    viewModel.selectedTool = tool
                    // Track shape tool for the toolbar shape picker
                    if ToolRegistry.shared.tool(for: tool)?.category == .shape {
                        lastShapeTool = tool
                    }
                    return nil
                }
            }

            return event
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(
            SettingsManager(
                defaults: AnnotaSettings(),
                storage: TOMLSettingsStorage(appName: "Annota")
            )
        )
}
