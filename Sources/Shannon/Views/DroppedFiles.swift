import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Files dropped on Chat, as attachments: Finder files, files an app only promises
/// (a ⌘⇧4 screenshot's thumbnail, Photos), and bare image data, saved to a temporary file.
enum DroppedFiles {
    static let utTypes: [UTType] = [.fileURL, .image]

    static let pasteboardTypes: [NSPasteboard.PasteboardType] =
        [.fileURL, .png, .tiff] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    static func canRead(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: pasteboardTypes) != nil
    }

    /// Calls `done` on the main queue, once per batch of files it gets.
    static func read(_ pasteboard: NSPasteboard, done: @escaping ([URL]) -> Void) {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            done(urls)
        } else if let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver],
                  !promises.isEmpty {
            let folder = newFolder()
            for promise in promises {
                promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) { url, error in
                    if error == nil { done([url]) }
                }
            }
        } else if let image = NSImage(pasteboard: pasteboard), let url = save(image) {
            done([url])
        }
    }

    /// SwiftUI's drop: the same, from item providers.
    static func read(_ providers: [NSItemProvider], done: @escaping ([URL]) -> Void) {
        // Providers call back on their own queues; `done` only ever runs on the main one.
        nonisolated(unsafe) let done = done
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url, url.isFileURL { DispatchQueue.main.async { done([url]) } }
                }
            } else if let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true }) {
                // The file only lives for the callback: keep a copy.
                provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                    guard let url else { return }
                    let copy = newFolder().appendingPathComponent(url.lastPathComponent)
                    guard (try? FileManager.default.copyItem(at: url, to: copy)) != nil else { return }
                    DispatchQueue.main.async { done([copy]) }
                }
            }
        }
    }

    private static func newFolder() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShannonDrops", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func save(_ image: NSImage) -> URL? {
        guard let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
        let url = newFolder().appendingPathComponent("Image.png")
        return (try? png.write(to: url)) == nil ? nil : url
    }
}
