//
//  AttributeOptions.swift
//  Annota
//
//  Shared option lists and display helpers for attribute controls.
//

import SwiftUI
import AppKit
import AnotarCanvas

let availableFontFamilies = [
    "System", "Helvetica Neue", "Times New Roman", "Courier New", "Georgia", "Arial", "Menlo", "Comic Sans MS"
]

/// Simplified stroke style cases for picker UI (avoids associated-value issues with Picker)
enum StrokeStyleOption: String, CaseIterable, Identifiable {
    case solid = "Solid"
    case dashed = "Dashed"
    case dotted = "Dotted"

    var id: String { rawValue }

    var strokeStyleType: StrokeStyleType {
        switch self {
        case .solid: return .solid
        case .dashed: return .defaultDashed
        case .dotted: return .dotted
        }
    }

    init(from style: StrokeStyleType) {
        switch style {
        case .solid: self = .solid
        case .dashed: self = .dashed
        case .dotted: self = .dotted
        }
    }
}

extension HorizontalTextAlignment {
    var systemImage: String {
        switch self {
        case .leading: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .trailing: return "text.alignright"
        }
    }

    var label: String {
        switch self {
        case .leading: return "Align Left"
        case .center: return "Align Center"
        case .trailing: return "Align Right"
        }
    }
}

extension VerticalTextAlignment {
    var systemImage: String {
        switch self {
        case .top: return "arrow.up.to.line"
        case .center: return "arrow.up.and.down"
        case .bottom: return "arrow.down.to.line"
        }
    }

    var label: String {
        switch self {
        case .top: return "Align Top"
        case .center: return "Align Middle"
        case .bottom: return "Align Bottom"
        }
    }
}

extension Color {
    /// Fully transparent (e.g. a shape stroke set to "Transparent")
    var isTransparent: Bool {
        (NSColor(self).usingColorSpace(.sRGB)?.alphaComponent ?? 1) == 0
    }

    /// Six-digit uppercase sRGB hex, e.g. "1F2937".
    var hexString: String {
        guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return "------" }
        let r = Int((rgb.redComponent * 255).rounded())
        let g = Int((rgb.greenComponent * 255).rounded())
        let b = Int((rgb.blueComponent * 255).rounded())
        return String(format: "%02X%02X%02X", r, g, b)
    }
}
