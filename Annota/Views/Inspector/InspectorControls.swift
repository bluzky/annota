//
//  InspectorControls.swift
//  Annota
//
//  Building blocks for the property panel: labelled groups, choice buttons,
//  quick color rows with a full palette popover, and numeric fields.
//

import SwiftUI
import AppKit

// MARK: - Group

/// A small label above a row of controls. Groups are separated by spacing only.
struct InspectorGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Wrapping row of 32 pt buttons.
struct InspectorButtonRow<Content: View>: View {
    @ViewBuilder let content: Content

    private let columns = [GridItem(.adaptive(minimum: 32, maximum: 32), spacing: 6)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
            content
        }
    }
}

// MARK: - Choice button

/// Square button with a tinted background when selected.
struct ChoiceButton<Label: View>: View {
    let help: String
    var isSelected: Bool = false
    let action: () -> Void
    @ViewBuilder let label: Label

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            label
                .font(.system(size: 13))
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
                )
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tooltip(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Color row

/// Quick colors in a strip, a divider, then the current color which opens the
/// full palette. With `onNone`, a transparent "no color" swatch leads the strip.
struct QuickColorRow: View {
    let quickColors: [(name: String, color: Color)]
    let color: Color?
    var isNone: Bool = false
    var onNone: (() -> Void)? = nil
    let onChange: (Color) -> Void

    @State private var showPalette = false

    var body: some View {
        let selectedHex = isNone ? nil : color?.hexString
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                if let onNone {
                    swatch(fill: AnyShapeStyle(TransparencyPattern()), help: "Transparent", isSelected: isNone, action: onNone)
                }
                ForEach(quickColors, id: \.name) { preset in
                    swatch(
                        fill: AnyShapeStyle(preset.color),
                        help: preset.name,
                        isSelected: preset.color.hexString == selectedHex
                    ) { onChange(preset.color) }
                }
            }
            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1, height: 20)
            Button { showPalette.toggle() } label: {
                RoundedRectangle(cornerRadius: 6)
                    .fill(currentFill)
                    .frame(width: 30, height: 30)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.15)))
            }
            .buttonStyle(.plain)
            .tooltip("More Colors")
            .accessibilityLabel("More Colors")
            .popover(isPresented: $showPalette, arrowEdge: .leading) {
                ColorPalettePopover(color: isNone ? nil : color, onPick: onChange)
            }
        }
    }

    private var currentFill: AnyShapeStyle {
        if !isNone, let color { return AnyShapeStyle(color) }
        return AnyShapeStyle(TransparencyPattern())
    }

    private func swatch(fill: AnyShapeStyle, help: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 4)
                .fill(fill)
                .frame(width: 24, height: 24)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary.opacity(0.1)))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.accentColor, lineWidth: isSelected ? 2 : 0)
                        .padding(-2)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tooltip(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Checkerboard used for "transparent".
struct TransparencyPattern: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        ImagePaint(image: Image(nsImage: Self.tile), scale: 1)
    }

    private static let tile: NSImage = {
        let size = NSSize(width: 8, height: 8)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        NSColor(white: 0.85, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        NSRect(x: 4, y: 4, width: 4, height: 4).fill()
        image.unlockFocus()
        return image
    }()
}

// MARK: - Palette popover

private struct ColorPalettePopover: View {
    let color: Color?
    let onPick: (Color) -> Void

    @State private var hexText = ""

    private let columns = Array(repeating: GridItem(.fixed(28), spacing: 6), count: 7)

    var body: some View {
        let selectedHex = color?.hexString
        VStack(alignment: .leading, spacing: 10) {
            Text("Colors")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                ForEach(lightPresets + darkPresets, id: \.name) { preset in
                    Button { pick(preset.color) } label: {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(preset.color)
                            .frame(width: 28, height: 28)
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.12)))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Color.accentColor, lineWidth: preset.color.hexString == selectedHex ? 2 : 0)
                                    .padding(-2)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(preset.name)
                    .accessibilityLabel(preset.name)
                }
            }
            Text("Hex code")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Text("#").foregroundStyle(.secondary)
                    TextField("", text: $hexText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12).monospaced())
                        .onSubmit(commitHex)
                }
                .inspectorField()
                ColorPicker("Custom Color", selection: Binding(
                    get: { color ?? .black },
                    set: { pick($0) }
                ), supportsOpacity: false)
                .labelsHidden()
                .help("Custom Color")
            }
        }
        .padding(14)
        .frame(width: 254)
        .onAppear { hexText = color?.hexString ?? "" }
    }

    private func pick(_ color: Color) {
        hexText = color.hexString
        onPick(color)
    }

    private func commitHex() {
        let cleaned = hexText.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).uppercased()
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else {
            hexText = color?.hexString ?? ""
            return
        }
        pick(Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        ))
    }
}

// MARK: - Field chrome

private struct InspectorFieldChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }
}

extension View {
    func inspectorField() -> some View { modifier(InspectorFieldChrome()) }
}

// MARK: - Number field

/// Numeric text field with a leading label. A nil value means the selection has
/// mixed values; the field then shows "Mixed" until the user types a number.
struct InspectorNumberField: View {
    let label: String
    /// Shown instead of the text label when set (label becomes the tooltip)
    var systemImage: String? = nil
    let value: CGFloat?
    var suffix: String = ""
    var range: ClosedRange<CGFloat> = -100_000...100_000
    /// Shown when value is nil (mixed selection by default)
    var placeholder: String = "Mixed"
    let onCommit: (CGFloat) -> Void

    @State private var text = ""
    /// Value before live edits started, so Escape can restore it.
    /// Outer nil = not editing; inner nil = the selection was mixed.
    @State private var valueBeforeEdit: CGFloat?? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else if !label.isEmpty {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            SelectAllTextField(
                text: $text,
                placeholder: value == nil ? placeholder : "",
                onTextChange: applyWhileTyping,
                onEndEditing: commit,
                onCancel: cancel
            )
            if !suffix.isEmpty {
                Text(suffix)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .inspectorField()
        .tooltip(label)
        .onAppear { text = Self.format(value) }
        // The text field ignores this while it is being edited
        .onChange(of: value) { _, newValue in text = Self.format(newValue) }
    }

    private func parse(_ string: String) -> CGFloat? {
        var cleaned = string
        if !suffix.isEmpty { cleaned = cleaned.replacingOccurrences(of: suffix, with: "") }
        cleaned = cleaned.trimmingCharacters(in: .whitespaces)
        return Double(cleaned).map { CGFloat($0) }
    }

    /// Apply each keystroke that forms a valid in-range number. Partial input
    /// ("", "-", "1." on the way to "1.5") or out-of-range values wait for
    /// Return / leaving the field, which clamps them.
    private func applyWhileTyping(_ string: String) {
        guard let parsed = parse(string), range.contains(parsed) else { return }
        if let value, abs(value - parsed) < 0.0001 { return }
        if valueBeforeEdit == nil { valueBeforeEdit = .some(value) }
        onCommit(parsed)
    }

    /// Escape: undo any live edits and show the original value again.
    private func cancel() {
        if case .some(let original) = valueBeforeEdit, let original, original != value {
            onCommit(original)
        }
        if case .some(let original) = valueBeforeEdit {
            text = Self.format(original)
        } else {
            text = Self.format(value)
        }
        valueBeforeEdit = nil
    }

    private func commit() {
        defer { valueBeforeEdit = nil }
        guard let parsed = parse(text) else {
            text = Self.format(value)
            return
        }
        let clamped = min(max(parsed, range.lowerBound), range.upperBound)
        text = Self.format(clamped)
        if let value, abs(value - clamped) < 0.0001 { return }
        onCommit(clamped)
    }

    static func format(_ value: CGFloat?) -> String {
        guard let value else { return "" }
        if abs(value - value.rounded()) < 0.05 {
            return "\(Int(value.rounded()))"
        }
        return String(format: "%.1f", value)
    }
}

// MARK: - Select-all text field

/// Plain single-line text field that selects its whole value when clicked into,
/// so typing replaces it. Return or leaving the field commits; Escape cancels.
private struct SelectAllTextField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var onTextChange: (String) -> Void = { _ in }
    var onEndEditing: () -> Void
    var onCancel: () -> Void

    func makeNSView(context: Context) -> SelectAllNSTextField {
        let field = SelectAllNSTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.cell?.isScrollable = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: SelectAllNSTextField, context: Context) {
        context.coordinator.parent = self
        // Don't overwrite what the user is typing
        if field.currentEditor() == nil, field.stringValue != text {
            field.stringValue = text
        }
        field.placeholderString = placeholder
        // SwiftUI's .disabled() doesn't reach AppKit controls on its own
        let enabled = context.environment.isEnabled
        field.isEnabled = enabled
        field.textColor = enabled ? .labelColor : .disabledControlTextColor
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SelectAllTextField

        init(parent: SelectAllTextField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
            parent.onTextChange(field.stringValue)
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            parent.onEndEditing()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                control.window?.makeFirstResponder(nil) // ends editing -> commit
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
                control.window?.makeFirstResponder(nil)
                return true
            default:
                return false
            }
        }
    }
}

final class SelectAllNSTextField: NSTextField {
    override func mouseDown(with event: NSEvent) {
        let wasEditing = currentEditor() != nil
        // Returns after the click is fully handled, caret placement included
        super.mouseDown(with: event)
        if !wasEditing {
            currentEditor()?.selectAll(nil)
        }
    }
}
