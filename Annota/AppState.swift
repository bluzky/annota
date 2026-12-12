//
//  AppState.swift
//  Annota
//
//  Global singleton that bridges the CanvasViewModel into Commands,
//  working around the unreliability of @FocusedObject when AppKit views
//  (NSTextView etc.) hold first responder.
//

import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import os.log
import AnotarCanvas

private let exportLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Annota", category: "Export")

@MainActor
final class AppState {
    static let shared = AppState()
    private init() {}

    weak var canvasViewModel: CanvasViewModel?

    // MARK: - View

    /// Back to the canvas origin at 100%.
    func resetView() {
        guard let viewModel = canvasViewModel else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            viewModel.resetViewport()
        }
    }

    /// Zoom factor for one zoom in / zoom out step
    static let zoomStep: CGFloat = 1.25

    /// Zoom around the center of the canvas.
    func zoom(by factor: CGFloat) {
        guard let viewModel = canvasViewModel else { return }
        let size = viewModel.canvasSize
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        withAnimation(.easeInOut(duration: 0.15)) {
            viewModel.zoomViewport(by: factor, around: center)
        }
    }

    /// Pan and zoom so every object is visible, centered in the area not covered
    /// by the title bar and the bottom toolbar. Never zooms in past 100%.
    /// With an empty canvas this resets the view instead.
    func zoomToFit() {
        guard let viewModel = canvasViewModel else { return }
        let bounds = viewModel.objects
            .map { $0.boundingBox() }
            .reduce(CGRect.null) { $0.union($1) }
        let canvas = viewModel.canvasSize
        guard !bounds.isNull, bounds.width > 0 || bounds.height > 0,
              canvas.width > 0, canvas.height > 0 else {
            resetView()
            return
        }

        // Free area: margins, title bar on top, toolbar at the bottom
        let visible = CGRect(x: 48, y: 56, width: canvas.width - 96, height: canvas.height - 56 - 110)
        let scale = min(
            visible.width / max(bounds.width, 1),
            visible.height / max(bounds.height, 1),
            1.0
        )
        let clamped = max(scale, ViewportState.minScale)
        let offset = CGPoint(
            x: visible.midX - bounds.midX * clamped,
            y: visible.midY - bounds.midY * clamped
        )
        withAnimation(.easeInOut(duration: 0.25)) {
            viewModel.viewport = ViewportState(offset: offset, scale: clamped)
        }
    }

    // MARK: - Export

    enum ExportFormat {
        case png, jpeg

        var fileType: NSBitmapImageRep.FileType {
            switch self {
            case .png: return .png
            case .jpeg: return .jpeg
            }
        }

        var fileExtension: String {
            switch self {
            case .png: return "png"
            case .jpeg: return "jpg"
            }
        }

        var contentType: UTType {
            switch self {
            case .png: return .png
            case .jpeg: return .jpeg
            }
        }
    }

    /// Called from Commands — renders the image immediately (while the view model
    /// is still accessible) and then defers the NSSavePanel until the menu runloop exits.
    func requestExport(format: ExportFormat) {
        exportLogger.debug("requestExport called for format: \(String(describing: format))")

        guard let viewModel = canvasViewModel else {
            exportLogger.error("canvasViewModel is nil")
            return
        }
        guard let image = viewModel.renderToImage() else {
            exportLogger.error("renderToImage returned nil")
            return
        }
        exportLogger.debug("Image rendered: \(image.size.debugDescription)")

        // Use CFRunLoopPerformBlock to schedule panel creation in the default
        // run loop mode. This ensures we wait until the menu-tracking mode
        // has fully exited before creating AppKit panels (NSSavePanel crashes
        // if created while the menu run loop is still active).
        CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue) { [weak self] in
            self?.showSavePanel(image: image, format: format)
        }
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    /// Copies the current canvas as an image to the system clipboard.
    /// If there are selected objects, copies only the selection. Otherwise, copies all objects.
    func copyToClipboard() {
        exportLogger.debug("copyToClipboard called")

        guard let viewModel = canvasViewModel else {
            exportLogger.error("canvasViewModel is nil")
            return
        }

        // If objects are selected, export only the selection; otherwise export all
        let image: NSImage?
        if viewModel.selectionState.hasSelection {
            image = viewModel.renderSelectionToImage()
            exportLogger.debug("Rendering selection to clipboard")
        } else {
            image = viewModel.renderToImage()
            exportLogger.debug("Rendering all objects to clipboard")
        }

        guard let image = image else {
            exportLogger.error("renderToImage returned nil (no objects to render)")
            return
        }
        exportLogger.debug("Image rendered for clipboard: \(image.size.debugDescription)")

        ClipboardService.copyImage(image)
        exportLogger.debug("Image copied to clipboard successfully")
    }

    // MARK: - File Save/Open

    /// Save to the current file, or show Save As if no file is set.
    func saveFile() {
        guard let viewModel = canvasViewModel else { return }

        if let url = viewModel.currentFileURL {
            // Save directly to existing file
            guard let data = viewModel.saveToFile() else {
                exportLogger.error("Failed to serialize canvas data")
                return
            }
            do {
                try data.write(to: url, options: .atomic)
                viewModel.markClean()
                exportLogger.debug("Saved to: \(url.path)")
            } catch {
                exportLogger.error("Failed to save file: \(error.localizedDescription)")
                showErrorAlert(title: "Save Failed", message: error.localizedDescription)
            }
        } else {
            saveFileAs()
        }
    }

    /// Show Save As panel and write to the chosen location.
    func saveFileAs() {
        guard let viewModel = canvasViewModel else { return }
        guard let data = viewModel.saveToFile() else {
            exportLogger.error("Failed to serialize canvas data for Save As")
            return
        }

        CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue) { [weak self] in
            self?.showSaveAsPanel(data: data)
        }
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    /// Show Open panel and load the selected file.
    func openFile() {
        CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue) { [weak self] in
            self?.showOpenPanel()
        }
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    private func showSaveAsPanel(data: Data) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "canvas.annota"
        panel.allowedContentTypes = [.annota]
        panel.canCreateDirectories = true

        guard let window = NSApp.keyWindow else {
            showErrorAlert(title: "Save Unavailable", message: "The canvas window could not be found.")
            return
        }

        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url, options: .atomic)
                self?.canvasViewModel?.currentFileURL = url
                self?.canvasViewModel?.markClean()
                exportLogger.debug("Saved As: \(url.path)")
            } catch {
                exportLogger.error("Save As failed: \(error.localizedDescription)")
                self?.showErrorAlert(title: "Save Failed", message: error.localizedDescription)
            }
        }
    }

    private func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.annota]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard let window = NSApp.keyWindow else {
            showErrorAlert(title: "Open Unavailable", message: "The canvas window could not be found.")
            return
        }

        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let data = try Data(contentsOf: url)
                try self?.canvasViewModel?.loadFromFile(data)
                self?.canvasViewModel?.currentFileURL = url
                exportLogger.debug("Opened: \(url.path)")
            } catch {
                exportLogger.error("Open failed: \(error.localizedDescription)")
                self?.showErrorAlert(title: "Open Failed", message: error.localizedDescription)
            }
        }
    }

    private func showErrorAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message

        if let window = NSApp.keyWindow {
            alert.beginSheetModal(for: window, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }

    private func showSavePanel(image: NSImage, format: ExportFormat) {
        exportLogger.debug("Creating NSSavePanel...")
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "canvas.\(format.fileExtension)"
        panel.allowedContentTypes = [format.contentType]
        panel.canCreateDirectories = true

        guard let window = NSApp.keyWindow else {
            // No key window available — inform the user instead of silently dropping the export.
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Export Unavailable"
            alert.informativeText = "The canvas window could not be found. Please bring the app to the foreground and try again."
            alert.runModal()
            return
        }
        exportLogger.debug("Presenting sheet on window: \(window.debugDescription)")

        panel.beginSheetModal(for: window) { [weak self] response in
            exportLogger.debug("Sheet completed with response: \(response.rawValue)")
            guard response == .OK, let url = panel.url else { return }
            do {
                try self?.writeImage(image, format: format, to: url)
                exportLogger.debug("Successfully wrote to: \(url.path)")
            } catch {
                exportLogger.error("Error writing image: \(error.localizedDescription)")
                let alert = NSAlert()
                alert.messageText = "Export Failed"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    private func writeImage(_ image: NSImage, format: ExportFormat, to url: URL) throws {
        guard let tiffData = image.tiffRepresentation,
              let bitmapRep = NSBitmapImageRep(data: tiffData) else {
            throw ExportError.renderFailed
        }
        let properties: [NSBitmapImageRep.PropertyKey: Any] = format == .jpeg
            ? [.compressionFactor: 0.9]
            : [:]
        guard let data = bitmapRep.representation(using: format.fileType, properties: properties) else {
            throw ExportError.encodingFailed
        }
        try data.write(to: url, options: .atomic)
    }
}

private enum ExportError: LocalizedError {
    case renderFailed, encodingFailed
    var errorDescription: String? {
        switch self {
        case .renderFailed: return "Could not render the canvas to an image."
        case .encodingFailed: return "Could not encode the image data."
        }
    }
}
