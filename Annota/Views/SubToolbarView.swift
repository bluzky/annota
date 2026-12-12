//
//  SubToolbarView.swift
//  Annota
//
//  Strip below the main toolbar. Attribute controls live in the property panel
//  (PropertyPanelView); this strip only offers the shape picker while a shape
//  tool is active.
//

import SwiftUI
import AnotarCanvas

struct SubToolbarView: View {
    @ObservedObject var viewModel: CanvasViewModel
    @Binding var lastShapeTool: DrawingTool

    var body: some View {
        HStack(spacing: 8) {
            ShapePickerStrip(viewModel: viewModel, lastShapeTool: $lastShapeTool)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor))
        .cornerRadius(8)
        .shadow(color: Color.black.opacity(0.1), radius: 2, x: 0, y: 1)
    }
}
