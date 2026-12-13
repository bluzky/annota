//
//  PropertyPanelView.swift
//  Annota
//
//  Docked inspector on the right of the window, laid out as labelled groups of
//  swatches and choice buttons. With a selection it edits the selected objects;
//  with no selection it edits the active tool's defaults (ToolAttributeStore).
//

import SwiftUI
import AnotarCanvas

struct PropertyPanelView: View {
    @ObservedObject var viewModel: CanvasViewModel
    @ObservedObject var toolRegistry: ToolRegistry
    @ObservedObject var attributeStore: ToolAttributeStore

    var body: some View {
        // Size to the content; scroll only when it is taller than the space available
        ViewThatFits(in: .vertical) {
            panelContent
            ScrollView { panelContent }
                .scrollIndicators(.never)
                .onScrollGeometryChange(for: ScrollMetrics.self) { geometry in
                    ScrollMetrics(
                        offset: geometry.contentOffset.y,
                        content: geometry.contentSize.height,
                        visible: geometry.containerSize.height
                    )
                } action: { _, metrics in
                    scrollMetrics = metrics
                }
                .onScrollPhaseChange { _, phase in
                    withAnimation(.easeOut(duration: phase.isScrolling ? 0.1 : 0.6)) {
                        isScrolling = phase.isScrolling
                    }
                }
                .overlay(alignment: .topTrailing) { thinScrollIndicator }
        }
    }

    // MARK: - Thin scroll indicator

    private struct ScrollMetrics: Equatable {
        var offset: CGFloat = 0
        var content: CGFloat = 0
        var visible: CGFloat = 0
    }

    @State private var scrollMetrics = ScrollMetrics()
    @State private var isScrolling = false

    /// Slim replacement for the system scroller, shown while scrolling.
    @ViewBuilder
    private var thinScrollIndicator: some View {
        let m = scrollMetrics
        if m.content > m.visible, m.visible > 0 {
            let height = max(24, m.visible * m.visible / m.content)
            let progress = min(max(m.offset / (m.content - m.visible), 0), 1)
            Capsule()
                .fill(Color.primary.opacity(0.3))
                .frame(width: 3, height: height)
                .offset(y: progress * (m.visible - height))
                .padding(.trailing, 3)
                .opacity(isScrolling ? 1 : 0)
                .allowsHitTesting(false)
        }
    }

    private var panelContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if viewModel.selectionState.hasSelection {
                selectionContent
            } else if let tool = activeTool, Self.hasEditableAttributes(tool) {
                toolContent(tool)
            } else {
                Text("Nothing selected")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            }
        }
        .padding(16)
    }

    private var activeTool: (any CanvasTool)? {
        toolRegistry.tool(for: viewModel.selectedTool)
    }

    static func hasEditableAttributes(_ tool: any CanvasTool) -> Bool {
        toolSections(for: tool).hasAny
    }

    /// Which attribute groups a tool's defaults have, based on what the tool
    /// actually reads when it creates objects (its category alone is not
    /// enough: Pixelate and Step Number are both "annotation" tools).
    struct ToolSections {
        var stroke = false
        var fill = false
        var text = false
        var textAlign = false
        var fontFamily = true
        /// Step numbers: font size (circle size) and number color only
        var stepNumber = false

        var hasAny: Bool { stroke || fill || text || stepNumber }
    }

    static func toolSections(for tool: any CanvasTool) -> ToolSections {
        if tool.category == .shape {
            return ToolSections(stroke: true, fill: true, text: true, textAlign: true)
        }
        switch tool.toolType {
        case .line, .arrow:
            return ToolSections(stroke: true, text: true) // label text
        case .pencil, .highlight:
            return ToolSections(stroke: true)
        case .path:
            // Background applies to paths closed on their first point
            return ToolSections(stroke: true, fill: true)
        case .text:
            return ToolSections(text: true, textAlign: true)
        case .stepNumber:
            // Same groups as a selected step number: stroke + font (size, color)
            return ToolSections(stroke: true, stepNumber: true)
        default:
            // Pixelate, stamp, select, hand…: nothing to set before using them
            return ToolSections()
        }
    }

    // MARK: - Presets

    private static func presets(_ names: [String]) -> [(name: String, color: Color)] {
        let all = lightPresets + darkPresets
        return names.compactMap { name in all.first { $0.name == name } }
    }

    /// One palette for every color row: these 6, after a transparent swatch
    /// (stroke and backgrounds). The larger swatch opens the full palette.
    private static let quickColors = presets(["Black", "Red", "Orange", "Green", "Blue", "Violet"])
    /// Backgrounds use soft pastel tints so text and strokes stay readable on them
    private static let backgroundQuickColors: [(name: String, color: Color)] = [
        ("Pale Grey", rgb(0xE9ECEF)),
        ("Pale Red", rgb(0xFFC9C9)),
        ("Pale Yellow", rgb(0xFFEC99)),
        ("Pale Green", rgb(0xB2F2BB)),
        ("Pale Blue", rgb(0xA5D8FF)),
        ("Pale Violet", rgb(0xEEBEFA)),
    ]

    private static func rgb(_ hex: UInt32) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
    /// Text gets white instead of transparent (light text on dark backgrounds)
    private static let textQuickColors = quickColors + presets(["White"])

    /// Stroke width presets and the custom-width range, per kind of stroke
    private struct StrokeWidthScale {
        let presets: [(value: CGFloat, name: String, thickness: CGFloat)]
        let range: ClosedRange<CGFloat>
    }

    private static let penWidths = StrokeWidthScale(
        presets: [(1, "Thin", 1.5), (2, "Bold", 2.5), (4, "Extra Bold", 4)],
        range: 1...30
    )

    /// Highlighter (marker) strokes are much wider
    private static let markerWidths = StrokeWidthScale(
        presets: [(12, "Thin", 2.5), (20, "Bold", 4), (32, "Extra Bold", 6)],
        range: 4...80
    )

    private static let fontSizes: [(label: String, value: CGFloat)] = [
        ("S", 12), ("M", 16), ("L", 24), ("XL", 36),
    ]

    /// Fonts shown as buttons; the rest sit behind the "more" menu.
    private static let mainFonts: [(family: String, name: String)] = [
        ("System", "Sans"), ("Georgia", "Serif"), ("Menlo", "Code"), ("Comic Sans MS", "Hand-drawn"),
    ]

    // MARK: - Attribute context

    /// Which groups to show and where edits go: the selection or the tool defaults.
    private struct AttributeContext {
        let attributes: ObjectAttributes
        let showStroke: Bool
        let showFill: Bool
        let showText: Bool
        let canAlignText: Bool
        var strokeWidths: StrokeWidthScale = PropertyPanelView.penWidths
        /// Text objects can have a background behind their text
        var showTextBackground = false
        /// Rectangles can have rounded corners
        var showEdges = false
        /// Step numbers use a fixed rounded font
        var showFontFamily = true
        /// Step numbers: font size and number color, stored differently for the
        /// tool (font size, text color) and for objects (diameter, custom attribute)
        var stepFont: StepFont? = nil
        let set: (String, Any) -> Void
    }

    /// Font controls for step numbers, shared by the tool and selected objects.
    /// `setColor` keeps the number color in step with the stroke color.
    private struct StepFont {
        let size: CGFloat?
        let setSize: (CGFloat) -> Void
        let setColor: (Color) -> Void
    }

    /// Step number circles are 1.4 × the font size across (see StepNumberTool)
    private static let stepDiameterPerFontSize: CGFloat = 1.4

    /// Font controls for selected step numbers; nil unless only step numbers are selected.
    private func selectedStepFont(_ objects: [AnyCanvasObject]) -> StepFont? {
        let steps = objects.compactMap { $0.asType(StepNumberObject.self) }
        guard !steps.isEmpty, steps.count == objects.count else { return nil }
        let sizes = Set(steps.map { ($0.size.width / Self.stepDiameterPerFontSize).rounded() })
        return StepFont(
            size: sizes.count == 1 ? sizes.first : nil,
            setSize: { fontSize in
                attributeStore.updateAttribute(for: .stepNumber, key: ObjectAttributes.fontSize, value: fontSize)
                let diameter = fontSize * Self.stepDiameterPerFontSize
                transformSelection {
                    for step in steps {
                        // Resize around the circle's center
                        let center = CGPoint(x: step.position.x + step.size.width / 2, y: step.position.y + step.size.height / 2)
                        viewModel.updateObjectFrame(
                            id: step.id,
                            position: CGPoint(x: center.x - diameter / 2, y: center.y - diameter / 2),
                            size: CGSize(width: diameter, height: diameter)
                        )
                    }
                }
            },
            setColor: { color in
                viewModel.updateSelected([ObjectAttributes.customAttributes: ["textColor": color]])
                attributeStore.updateAttribute(for: .stepNumber, key: ObjectAttributes.textColor, value: color)
            }
        )
    }

    // MARK: - Remember for next drawing

    /// The tool that draws objects like this one, so edits to a selected object
    /// become that tool's defaults for the next object drawn.
    static func tool(for object: AnyCanvasObject) -> DrawingTool? {
        if let shape = object.asType(ShapeObject.self) { return DrawingTool(id: shape.toolId) }
        // Lines are drawn with the Arrow tool (no heads = a plain line)
        if object.asType(LineObject.self) != nil { return .arrow }
        if object.asType(PencilObject.self) != nil { return .pencil }
        if object.asType(PathObject.self) != nil { return .path }
        if object.asType(HighlightObject.self) != nil { return .highlight }
        if object.asType(TextObject.self) != nil { return .text }
        if object.asType(StepNumberObject.self) != nil { return .stepNumber }
        return nil
    }

    /// Store a property edited on the selection as the default of each tool
    /// that draws the selected kinds of object.
    private func rememberForNextDrawing(_ key: String, _ value: Any, from objects: [AnyCanvasObject]) {
        let tools = Set(objects.compactMap(Self.tool(for:)))
        for tool in tools {
            if key == ObjectAttributes.customAttributes, let custom = value as? [String: Any] {
                // Merge, so e.g. a corner radius doesn't wipe a tool's arrowheads
                for (customKey, customValue) in custom {
                    attributeStore.updateCustomAttribute(for: tool, key: customKey, value: customValue)
                }
            } else {
                attributeStore.updateAttribute(for: tool, key: key, value: value)
            }
        }
        // If the active tool was one of them, it uses the new defaults right away
        attributeStore.sync(to: viewModel)
    }

    // MARK: - Selection

    @ViewBuilder
    private var selectionContent: some View {
        let objects = viewModel.selectedObjects
        let capabilities = viewModel.cachedSelectionCapabilities
        let allLocked = !objects.isEmpty && objects.allSatisfy { $0.isLocked }
        let context = AttributeContext(
            attributes: viewModel.cachedSelectionAttributes,
            showStroke: capabilities.supports(.stroke),
            // Open paths can't show a fill, so no Background for them
            showFill: capabilities.supports(.fill)
                && !objects.allSatisfy { $0.asType(PathObject.self).map { !$0.isClosed } ?? false },
            showText: capabilities.supports(.textContent),
            canAlignText: capabilities.supports(.textAlignment),
            strokeWidths: objects.allSatisfy { $0.asType(HighlightObject.self) != nil } ? Self.markerWidths : Self.penWidths,
            showTextBackground: objects.allSatisfy { $0.asType(TextObject.self) != nil },
            showEdges: objects.allSatisfy { $0.asType(ShapeObject.self)?.supportsBorderRadius ?? false },
            stepFont: selectedStepFont(objects),
            set: { key, value in
                viewModel.updateSelected([key: value])
                rememberForNextDrawing(key, value, from: objects)
            }
        )

        Group {
            attributeGroups(context)
            if objects.allSatisfy({ $0.asType(LineObject.self) != nil }) {
                routingGroup(context, defaultRouting: nil)
            }
            // Arrows, and paths with open ends
            if !objects.isEmpty, objects.allSatisfy({
                $0.asType(LineObject.self) != nil || $0.asType(PathObject.self).map { !$0.isClosed } == true
            }) {
                arrowheadsGroup(context, defaults: nil)
            }
        }
        .disabled(allLocked)

        objectGroups(objects: objects, allLocked: allLocked)
    }

    // MARK: - Object groups

    /// Layers, Align, Position and Actions. Always shown so the panel keeps its
    /// shape; with no selection (a drawing tool's defaults) they are disabled.
    @ViewBuilder
    private func objectGroups(objects: [AnyCanvasObject], allLocked: Bool, reset: (label: String, action: () -> Void)? = nil) -> some View {
        let hasObjects = !objects.isEmpty

        InspectorGroup("Layers") {
            InspectorButtonRow {
                ChoiceButton(help: "Send to Back", action: viewModel.sendToBack) { Image(systemName: "square.3.layers.3d.bottom.filled") }
                ChoiceButton(help: "Send Backward", action: viewModel.sendBackward) { Image(systemName: "square.2.layers.3d.bottom.filled") }
                ChoiceButton(help: "Bring Forward", action: viewModel.bringForward) { Image(systemName: "square.2.layers.3d.top.filled") }
                ChoiceButton(help: "Bring to Front", action: viewModel.bringToFront) { Image(systemName: "square.3.layers.3d.top.filled") }
            }
        }
        .disabled(!hasObjects)

        if objects.count >= 2 {
            InspectorGroup("Align") {
                InspectorButtonRow {
                    ForEach(AlignmentAction.allCases, id: \.self) { action in
                        ChoiceButton(help: action.title, action: { viewModel.alignSelected(action) }) {
                            Image(systemName: action.systemImage)
                        }
                    }
                    ForEach(DistributionAction.allCases, id: \.self) { action in
                        ChoiceButton(help: action.title, action: { viewModel.distributeSelected(action) }) {
                            Image(systemName: action.systemImage)
                        }
                        .disabled(objects.count < 3)
                    }
                }
            }
        }

        positionGroup(objects: objects)
            .disabled(allLocked || !hasObjects)

        InspectorGroup("Actions") {
            InspectorButtonRow {
                ChoiceButton(help: allLocked ? "Unlock" : "Lock", isSelected: allLocked, action: {
                    viewModel.updateSelected([ObjectAttributes.isLocked: !allLocked])
                }) {
                    Image(systemName: allLocked ? "lock.fill" : "lock.open")
                }
                .disabled(!hasObjects)
                ChoiceButton(help: "Delete", action: viewModel.deleteSelected) {
                    Image(systemName: "trash")
                }
                .disabled(allLocked || !hasObjects)
                if let reset {
                    ChoiceButton(help: reset.label, action: reset.action) {
                        Image(systemName: "arrow.counterclockwise")
                    }
                }
            }
        }
    }

    // MARK: Position

    @ViewBuilder
    private func positionGroup(objects: [AnyCanvasObject]) -> some View {
        if objects.count == 1, let object = objects.first, !object.usesControlPoints {
            InspectorGroup("Position") {
                HStack(spacing: 6) {
                    InspectorNumberField(label: "X", value: object.position.x) { x in
                        setFrame(object, position: CGPoint(x: x, y: object.position.y), size: object.size)
                    }
                    InspectorNumberField(label: "Y", value: object.position.y) { y in
                        setFrame(object, position: CGPoint(x: object.position.x, y: y), size: object.size)
                    }
                }
                HStack(spacing: 6) {
                    InspectorNumberField(label: "W", value: object.size.width, range: 1...100_000) { w in
                        setFrame(object, position: object.position, size: CGSize(width: w, height: object.size.height))
                    }
                    InspectorNumberField(label: "H", value: object.size.height, range: 1...100_000) { h in
                        setFrame(object, position: object.position, size: CGSize(width: object.size.width, height: h))
                    }
                }
                .disabled(!object.isResizable)
                HStack(spacing: 6) {
                    InspectorNumberField(label: "Rotation", systemImage: "rotate.right", value: Self.degrees(object.rotation), suffix: "°", range: -360...360) { deg in
                        transformSelection {
                            viewModel.updateObjectRotation(id: object.id, rotation: deg * .pi / 180)
                        }
                    }
                    Spacer().frame(maxWidth: .infinity)
                }
            }
        } else if objects.isEmpty {
            // Nothing selected: same layout as a single object, disabled and empty
            InspectorGroup("Position") {
                HStack(spacing: 6) {
                    InspectorNumberField(label: "X", value: nil, placeholder: "–") { _ in }
                    InspectorNumberField(label: "Y", value: nil, placeholder: "–") { _ in }
                }
                HStack(spacing: 6) {
                    InspectorNumberField(label: "W", value: nil, placeholder: "–") { _ in }
                    InspectorNumberField(label: "H", value: nil, placeholder: "–") { _ in }
                }
                HStack(spacing: 6) {
                    InspectorNumberField(label: "Rotation", systemImage: "rotate.right", value: nil, placeholder: "–") { _ in }
                    Spacer().frame(maxWidth: .infinity)
                }
            }
        } else if let bounds = viewModel.selectionBox?.bounds {
            // Lines and multi-selection: move the whole selection
            InspectorGroup("Position") {
                HStack(spacing: 6) {
                    InspectorNumberField(label: "X", value: bounds.minX) { x in
                        transformSelection { viewModel.moveSelectedObjects(by: CGSize(width: x - bounds.minX, height: 0)) }
                    }
                    InspectorNumberField(label: "Y", value: bounds.minY) { y in
                        transformSelection { viewModel.moveSelectedObjects(by: CGSize(width: 0, height: y - bounds.minY)) }
                    }
                }
            }
        }
    }

    private func setFrame(_ object: AnyCanvasObject, position: CGPoint, size: CGSize) {
        transformSelection {
            viewModel.updateObjectFrame(id: object.id, position: position, size: size)
        }
    }

    /// Apply a geometry change to the selection and record it as one undo step.
    private func transformSelection(_ change: () -> Void) {
        let before = viewModel.selectedObjects.map { ObjectGeometryState(from: $0) }
        change()
        let after = viewModel.selectedObjects.map { ObjectGeometryState(from: $0) }
        viewModel.undoManager?.recordWithoutExecuting(
            TransformObjectsAction(beforeStates: before, afterStates: after)
        )
    }

    static func degrees(_ radians: CGFloat) -> CGFloat {
        var deg = (radians * 180 / .pi).truncatingRemainder(dividingBy: 360)
        if deg < 0 { deg += 360 }
        return deg
    }

    // MARK: - Tool defaults

    private func setToolAttribute(_ key: String, _ value: Any) {
        attributeStore.updateAttribute(for: viewModel.selectedTool, key: key, value: value)
        attributeStore.sync(to: viewModel)
    }

    @ViewBuilder
    private func toolContent(_ tool: any CanvasTool) -> some View {
        let sections = Self.toolSections(for: tool)
        let context = AttributeContext(
            attributes: attributeStore.attributes(for: viewModel.selectedTool),
            showStroke: sections.stroke,
            showFill: sections.fill,
            showText: sections.text,
            canAlignText: sections.textAlign,
            strokeWidths: viewModel.selectedTool == .highlight ? Self.markerWidths : Self.penWidths,
            showTextBackground: viewModel.selectedTool == .text,
            showEdges: viewModel.selectedTool == .rectangle,
            showFontFamily: sections.fontFamily,
            stepFont: sections.stepNumber ? StepFont(
                size: attributeStore.attributes(for: viewModel.selectedTool)[ObjectAttributes.fontSize] as? CGFloat,
                setSize: { setToolAttribute(ObjectAttributes.fontSize, $0) },
                setColor: { setToolAttribute(ObjectAttributes.textColor, $0) }
            ) : nil,
            set: setToolAttribute
        )

        attributeGroups(context)

        if viewModel.selectedTool == .arrow {
            routingGroup(context, defaultRouting: .straight)
            arrowheadsGroup(context, defaults: (start: .none, end: .open))
        } else if viewModel.selectedTool == .path {
            arrowheadsGroup(context, defaults: (start: .none, end: .none))
        }

        if let custom = tool.customToolControls(viewModel: viewModel) {
            InspectorGroup("Options") {
                HStack(spacing: 8) { custom }
            }
        }

        objectGroups(objects: [], allLocked: false, reset: (
            label: "Reset \(tool.name) to Defaults",
            action: {
                attributeStore.resetAttributes(for: viewModel.selectedTool)
                attributeStore.sync(to: viewModel)
            }
        ))
    }

    // MARK: - Shared attribute groups

    @ViewBuilder
    private func attributeGroups(_ context: AttributeContext) -> some View {
        let attrs = context.attributes
        let fillOpacity = attrs[ObjectAttributes.fillOpacity] as? CGFloat

        if context.showStroke {
            let strokeColor = attrs[ObjectAttributes.strokeColor] as? Color
            InspectorGroup("Stroke") {
                QuickColorRow(
                    quickColors: Self.quickColors,
                    color: strokeColor,
                    isNone: strokeColor?.isTransparent ?? false,
                    onNone: { context.set(ObjectAttributes.strokeColor, Color.clear) }
                ) {
                    context.set(ObjectAttributes.strokeColor, $0)
                    // Step numbers draw the number in the stroke color too
                    context.stepFont?.setColor($0)
                }
            }
        }

        if context.showFill {
            InspectorGroup("Background") {
                QuickColorRow(
                    quickColors: Self.backgroundQuickColors,
                    color: attrs[ObjectAttributes.fillColor] as? Color,
                    isNone: fillOpacity == 0,
                    onNone: { context.set(ObjectAttributes.fillOpacity, 0.0 as CGFloat) }
                ) {
                    context.set(ObjectAttributes.fillColor, $0)
                    // Picking a color on an invisible fill should make it visible
                    if (fillOpacity ?? 1) == 0 {
                        context.set(ObjectAttributes.fillOpacity, 1.0 as CGFloat)
                    }
                }
            }
        }

        if context.showStroke {
            let width = attrs[ObjectAttributes.strokeWidth] as? CGFloat
            InspectorGroup("Stroke width") {
                HStack(spacing: 6) {
                    ForEach(context.strokeWidths.presets, id: \.value) { option in
                        ChoiceButton(help: "\(option.name) (\(Int(option.value)) px)", isSelected: width == option.value, action: {
                            context.set(ObjectAttributes.strokeWidth, option.value)
                        }) {
                            Capsule().frame(width: 14, height: option.thickness)
                        }
                    }
                    InspectorNumberField(label: "Custom Stroke Width", systemImage: "lineweight", value: width, range: context.strokeWidths.range) {
                        context.set(ObjectAttributes.strokeWidth, $0)
                    }
                    .frame(width: 60)
                }
            }

            let style = (attrs[ObjectAttributes.strokeStyle] as? StrokeStyleType).map(StrokeStyleOption.init(from:))
            InspectorGroup("Stroke style") {
                InspectorButtonRow {
                    ForEach(StrokeStyleOption.allCases) { option in
                        ChoiceButton(help: option.rawValue, isSelected: style == option, action: {
                            context.set(ObjectAttributes.strokeStyle, option.strokeStyleType)
                        }) {
                            Self.strokeStyleGlyph(option)
                        }
                    }
                }
            }
        }

        if context.showEdges {
            edgesGroup(context)
        }

        if context.showFill, let fillOpacity, fillOpacity > 0 {
            InspectorGroup("Background opacity") {
                Slider(
                    value: Binding(
                        get: { fillOpacity * 100 },
                        set: { context.set(ObjectAttributes.fillOpacity, $0 / 100) }
                    ),
                    in: 0...100,
                    step: 10
                )
                .controlSize(.small)
                .tooltip("Background Opacity (\(Int((fillOpacity * 100).rounded()))%)")
            }
        }

        if context.showText {
            textGroups(context)
        }

        if let stepFont = context.stepFont {
            // Number color follows the stroke color, so no separate text color here
            fontSizeGroup(size: stepFont.size, set: stepFont.setSize)
        }
    }

    /// Straight, curved or elbow lines.
    /// - Parameter defaultRouting: shown when the attributes have no routing
    ///   (a tool's untouched defaults); nil means a mixed selection.
    @ViewBuilder
    private func routingGroup(_ context: AttributeContext, defaultRouting: LineRouting?) -> some View {
        let custom = context.attributes[ObjectAttributes.customAttributes] as? [String: Any] ?? [:]
        let routing = (custom[ArrowTool.CustomAttr.routing] as? String).flatMap(LineRouting.init(rawValue:)) ?? defaultRouting
        let setRouting = { (value: LineRouting) in
            var updated = custom
            updated[ArrowTool.CustomAttr.routing] = value.rawValue
            context.set(ObjectAttributes.customAttributes, updated)
        }

        InspectorGroup("Route") {
            HStack(spacing: 6) {
                ChoiceButton(help: "Straight", isSelected: routing == .straight, action: { setRouting(.straight) }) {
                    Path { p in
                        p.move(to: CGPoint(x: 1, y: 13))
                        p.addLine(to: CGPoint(x: 13, y: 1))
                    }
                    .stroke(lineWidth: 1.5)
                    .frame(width: 14, height: 14)
                }
                ChoiceButton(help: "Curved", isSelected: routing == .curved, action: { setRouting(.curved) }) {
                    Path { p in
                        p.move(to: CGPoint(x: 1, y: 13))
                        p.addCurve(to: CGPoint(x: 13, y: 1), control1: CGPoint(x: 1, y: 3), control2: CGPoint(x: 11, y: 13))
                    }
                    .stroke(lineWidth: 1.5)
                    .frame(width: 14, height: 14)
                }
                ChoiceButton(help: "Elbow", isSelected: routing == .elbow, action: { setRouting(.elbow) }) {
                    Path { p in
                        p.move(to: CGPoint(x: 1, y: 13))
                        p.addLine(to: CGPoint(x: 7, y: 13))
                        p.addLine(to: CGPoint(x: 7, y: 1))
                        p.addLine(to: CGPoint(x: 13, y: 1))
                    }
                    .stroke(lineWidth: 1.5)
                    .frame(width: 14, height: 14)
                }
            }
        }
    }

    /// Start and end arrowheads. None on both ends makes a plain line.
    /// - Parameter defaults: shown when the attributes have no arrowheads
    ///   (a tool's untouched defaults); nil means a mixed selection.
    @ViewBuilder
    private func arrowheadsGroup(_ context: AttributeContext, defaults: (start: ArrowHead, end: ArrowHead)?) -> some View {
        let custom = context.attributes[ObjectAttributes.customAttributes] as? [String: Any] ?? [:]
        let start = (custom["startArrowHead"] as? String).flatMap(ArrowHead.init(rawValue:)) ?? defaults?.start
        let end = (custom["endArrowHead"] as? String).flatMap(ArrowHead.init(rawValue:)) ?? defaults?.end
        let set = { (key: String, head: ArrowHead) in
            var updated = custom
            updated[key] = head.rawValue
            // Keep the other end explicit, so a tool's default (e.g. open end) isn't lost
            if let defaults {
                if updated["startArrowHead"] == nil { updated["startArrowHead"] = defaults.start.rawValue }
                if updated["endArrowHead"] == nil { updated["endArrowHead"] = defaults.end.rawValue }
            }
            context.set(ObjectAttributes.customAttributes, updated)
        }

        InspectorGroup("Arrowheads") {
            VStack(alignment: .leading, spacing: 6) {
                arrowheadRow(label: "Start", current: start, pointsRight: false) { set("startArrowHead", $0) }
                arrowheadRow(label: "End", current: end, pointsRight: true) { set("endArrowHead", $0) }
            }
        }
    }

    private func arrowheadRow(label: String, current: ArrowHead?, pointsRight: Bool, select: @escaping (ArrowHead) -> Void) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 32, alignment: .leading)
            ForEach(ArrowHead.allCases, id: \.self) { head in
                ChoiceButton(help: "\(label): \(head.rawValue.capitalized)", isSelected: current == head, action: { select(head) }) {
                    ArrowheadIcon(head: head)
                        .scaleEffect(x: pointsRight ? 1 : -1, y: 1)
                }
            }
        }
    }

    /// Corner radius used by the "Round" edge button
    private static let roundRadius: CGFloat = 12

    @ViewBuilder
    private func edgesGroup(_ context: AttributeContext) -> some View {
        let custom = context.attributes[ObjectAttributes.customAttributes] as? [String: Any] ?? [:]
        // nil = mixed selection
        let radius = custom["borderRadius"] as? CGFloat
        let setRadius = { (value: CGFloat) in
            var updated = custom
            updated["borderRadius"] = value
            context.set(ObjectAttributes.customAttributes, updated)
        }

        InspectorGroup("Edges") {
            HStack(spacing: 6) {
                ChoiceButton(help: "Sharp", isSelected: radius == 0, action: { setRadius(0) }) {
                    Rectangle()
                        .stroke(lineWidth: 1.5)
                        .frame(width: 14, height: 14)
                }
                ChoiceButton(help: "Round (\(Int(Self.roundRadius)) px)", isSelected: radius == Self.roundRadius, action: {
                    setRadius(Self.roundRadius)
                }) {
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(lineWidth: 1.5)
                        .frame(width: 14, height: 14)
                }
                InspectorNumberField(label: "Corner Radius", systemImage: "square.dashed", value: radius, range: 0...200) {
                    setRadius($0)
                }
                .frame(width: 60)
            }
        }
    }

    @ViewBuilder
    private func textGroups(_ context: AttributeContext) -> some View {
        let attrs = context.attributes
        let family = attrs[ObjectAttributes.fontFamily] as? String
        let otherFonts = availableFontFamilies.filter { name in !Self.mainFonts.contains { $0.family == name } }

        if context.showFontFamily {
            InspectorGroup("Font family") {
                InspectorButtonRow {
                    ForEach(Self.mainFonts, id: \.family) { font in
                        ChoiceButton(help: "\(font.name) (\(font.family))", isSelected: family == font.family, action: {
                            context.set(ObjectAttributes.fontFamily, font.family)
                        }) {
                            Text("Aa").font(font.family == "System" ? .system(size: 13) : .custom(font.family, size: 13))
                        }
                    }
                    Menu {
                        ForEach(otherFonts, id: \.self) { name in
                            Button {
                                DispatchQueue.main.async { context.set(ObjectAttributes.fontFamily, name) }
                            } label: {
                                if name == family { Label(name, systemImage: "checkmark") } else { Text(name) }
                            }
                        }
                    } label: {
                        let isOther = family.map(otherFonts.contains) ?? false
                        Image(systemName: "ellipsis")
                            .foregroundStyle(isOther ? Color.accentColor : Color.primary)
                            .frame(width: 32, height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(isOther ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .tooltip("More Fonts")
                }
            }
        }

        fontSizeGroup(size: attrs[ObjectAttributes.fontSize] as? CGFloat) {
            context.set(ObjectAttributes.fontSize, $0)
        }

        textColorGroup(color: attrs[ObjectAttributes.textColor] as? Color) {
            context.set(ObjectAttributes.textColor, $0)
        }

        if context.showTextBackground {
            // NSNull = no background; a missing key = mixed selection
            let background = attrs[ObjectAttributes.textBackgroundColor]
            InspectorGroup("Text background") {
                QuickColorRow(
                    quickColors: Self.backgroundQuickColors,
                    color: background as? Color,
                    isNone: background is NSNull,
                    onNone: { context.set(ObjectAttributes.textBackgroundColor, NSNull()) }
                ) {
                    context.set(ObjectAttributes.textBackgroundColor, $0)
                }
            }
        }

        if context.canAlignText {
            let hAlign = attrs[ObjectAttributes.horizontalTextAlignment] as? HorizontalTextAlignment
            let vAlign = attrs[ObjectAttributes.verticalTextAlignment] as? VerticalTextAlignment
            InspectorGroup("Text align") {
                InspectorButtonRow {
                    ForEach(HorizontalTextAlignment.allCases, id: \.self) { option in
                        ChoiceButton(help: option.label, isSelected: hAlign == option, action: {
                            context.set(ObjectAttributes.horizontalTextAlignment, option)
                        }) {
                            Image(systemName: option.systemImage)
                        }
                    }
                    ForEach(VerticalTextAlignment.allCases, id: \.self) { option in
                        ChoiceButton(help: option.label, isSelected: vAlign == option, action: {
                            context.set(ObjectAttributes.verticalTextAlignment, option)
                        }) {
                            Image(systemName: option.systemImage)
                        }
                    }
                }
            }
        }
    }

    static func fontSizeName(_ label: String) -> String {
        switch label {
        case "S": return "Small"
        case "M": return "Medium"
        case "L": return "Large"
        default: return "Extra Large"
        }
    }

    private func fontSizeGroup(size: CGFloat?, set: @escaping (CGFloat) -> Void) -> some View {
        InspectorGroup("Font size") {
            HStack(spacing: 6) {
                ForEach(Self.fontSizes, id: \.label) { option in
                    ChoiceButton(help: "\(Self.fontSizeName(option.label)) (\(Int(option.value)) pt)", isSelected: size == option.value, action: {
                        set(option.value)
                    }) {
                        Text(option.label)
                    }
                }
                InspectorNumberField(label: "Custom Font Size", systemImage: "textformat.size", value: size, range: 8...200) {
                    set($0)
                }
                .frame(width: 60)
            }
        }
    }

    private func textColorGroup(color: Color?, set: @escaping (Color) -> Void) -> some View {
        InspectorGroup("Text color") {
            QuickColorRow(quickColors: Self.textQuickColors, color: color, onChange: set)
        }
    }

    /// Short line sample for the stroke style buttons
    static func strokeStyleGlyph(_ option: StrokeStyleOption) -> some View {
        Path { p in
            p.move(to: CGPoint(x: 1, y: 1))
            p.addLine(to: CGPoint(x: 15, y: 1))
        }
        .stroke(style: StrokeStyle(
            lineWidth: 2,
            lineCap: .round,
            dash: option == .dashed ? [4, 3] : option == .dotted ? [0.5, 3] : []
        ))
        .frame(width: 16, height: 2)
    }
}


/// A short line ending in an arrowhead style, pointing right
private struct ArrowheadIcon: View {
    let head: ArrowHead

    var body: some View {
        Canvas { ctx, size in
            let y = size.height / 2
            let tip = CGPoint(x: size.width - 1, y: y)
            let lineEnd: CGFloat = head == .none || head == .open ? tip.x : tip.x - 6
            var line = Path()
            line.move(to: CGPoint(x: 1, y: y))
            line.addLine(to: CGPoint(x: lineEnd, y: y))
            ctx.stroke(line, with: .foreground, lineWidth: 1.5)

            var shape = Path()
            switch head {
            case .none:
                return
            case .open:
                shape.move(to: CGPoint(x: tip.x - 5, y: y - 4))
                shape.addLine(to: tip)
                shape.addLine(to: CGPoint(x: tip.x - 5, y: y + 4))
                ctx.stroke(shape, with: .foreground, lineWidth: 1.5)
                return
            case .filled:
                shape.move(to: tip)
                shape.addLine(to: CGPoint(x: tip.x - 7, y: y - 4))
                shape.addLine(to: CGPoint(x: tip.x - 7, y: y + 4))
                shape.closeSubpath()
            case .circle:
                shape.addEllipse(in: CGRect(x: tip.x - 7, y: y - 3.5, width: 7, height: 7))
            case .diamond:
                shape.move(to: tip)
                shape.addLine(to: CGPoint(x: tip.x - 4, y: y - 3.5))
                shape.addLine(to: CGPoint(x: tip.x - 8, y: y))
                shape.addLine(to: CGPoint(x: tip.x - 4, y: y + 3.5))
                shape.closeSubpath()
            }
            ctx.fill(shape, with: .foreground)
        }
        .frame(width: 18, height: 14)
    }
}
