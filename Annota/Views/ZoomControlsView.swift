//
//  ZoomControlsView.swift
//  Annota
//
//  Floating control at the bottom left of the canvas: reset view, zoom out,
//  zoom in.
//

import SwiftUI
import AnotarCanvas

struct ZoomControlsView: View {
    var body: some View {
        HStack(spacing: 2) {
            controlButton("viewfinder", help: "Reset View (⌘0)") {
                AppState.shared.resetView()
            }
            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1, height: 20)
                .padding(.horizontal, 4)
            controlButton("minus.magnifyingglass", help: "Zoom Out (⌘−)") {
                AppState.shared.zoom(by: 1 / AppState.zoomStep)
            }
            controlButton("plus.magnifyingglass", help: "Zoom In (⌘+)") {
                AppState.shared.zoom(by: AppState.zoomStep)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.06)))
        .shadow(color: Color.black.opacity(0.1), radius: 2, x: 0, y: 1)
    }

    private func controlButton(_ systemImage: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tooltip(help)
        .accessibilityLabel(help)
    }
}
