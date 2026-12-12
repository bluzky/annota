//
//  InspectorCommands.swift
//  Annota
//
//  View menu item to pin or unpin the property panel. Pinned, it stays open
//  while drawing tools are active instead of collapsing to the edge.
//  The B quick key is handled in ContentView's key monitor, not here: a bare
//  letter as a menu shortcut could fire while typing in a text field.
//

import SwiftUI

struct InspectorCommands: Commands {
    /// Same preference ContentView reads to pin the panel open
    @AppStorage("pinInspector") private var showInspector = false

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button(showInspector ? "Unpin Inspector (B)" : "Pin Inspector (B)") {
                showInspector.toggle()
            }

            Divider()

            // ⇧1 is handled in ContentView's key monitor (ignored while typing)
            Button("Zoom to Fit (⇧1)") {
                AppState.shared.zoomToFit()
            }

            Button("Reset View") {
                AppState.shared.resetView()
            }
            .keyboardShortcut("0", modifiers: .command)

            Button("Zoom In") {
                AppState.shared.zoom(by: AppState.zoomStep)
            }
            .keyboardShortcut("=", modifiers: .command)

            Button("Zoom Out") {
                AppState.shared.zoom(by: 1 / AppState.zoomStep)
            }
            .keyboardShortcut("-", modifiers: .command)
        }
    }
}
