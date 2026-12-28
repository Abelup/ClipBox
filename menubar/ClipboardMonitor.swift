import AppKit
import Foundation

extension Notification.Name {
    static let clipBoxDidChange = Notification.Name("com.antigravity.clipbox.didChange")
}

/// Native NSPasteboard watcher supporting text and images (PNG/TIFF/NSImage).
/// Per user preference, ConcealedType/TransientType items are NOT filtered out.
final class ClipboardMonitor {
    private let store: ClipStore
    private var timer: Timer?
    private var lastChangeCount: Int
    private let queue = DispatchQueue(label: "ClipBox.monitor", qos: .utility)

    init(store: ClipStore) {
        self.store = store
        self.lastChangeCount = NSPasteboard.general.changeCount
    }

    func start() {
        stop()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.checkPasteboard()
        }
        t.tolerance = 0.15
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Remember the pasteboard changeCount after ClipBox writes to it, avoiding redundant self-capture.
    func noteInternalWrite() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    private func checkPasteboard() {
        let pb = NSPasteboard.general
        let current = pb.changeCount
        guard current != lastChangeCount else { return }
        lastChangeCount = current

        let text = pb.string(forType: .string)
        let hasNonEmptyText = !(text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let pngData = pb.data(forType: .png)
        let tiffData = hasNonEmptyText ? nil : pb.data(forType: .tiff)

        // Capture image when pasteboard carries image data without plain text (e.g. screenshots, Chrome Copy Image).
        if !hasNonEmptyText, let rawImage = pngData ?? tiffData {
            let isPNG = (pngData != nil)
            let store = self.store
            queue.async {
                guard let (finalPNG, w, h) = Self.normalizeToPNG(data: rawImage, alreadyPNG: isPNG),
                      (try? store.saveImage(pngData: finalPNG, width: w, height: h)) == true else { return }
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .clipBoxDidChange, object: nil)
                }
            }
            return
        }

        if let text, hasNonEmptyText {
            let store = self.store
            queue.async {
                guard (try? store.saveClip(text)) == true else { return }
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .clipBoxDidChange, object: nil)
                }
            }
        }
    }

    private static func normalizeToPNG(data: Data, alreadyPNG: Bool) -> (Data, Int, Int)? {
        if let rep = NSBitmapImageRep(data: data) {
            let w = rep.pixelsWide
            let h = rep.pixelsHigh
            if alreadyPNG && data.count <= ClipStore.maxImageBytes {
                return (data, w, h)
            }
            if let png = rep.representation(using: .png, properties: [:]), png.count <= ClipStore.maxImageBytes {
                return (png, w, h)
            }
        }
        guard let image = NSImage(data: data),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]),
              png.count <= ClipStore.maxImageBytes else {
            return nil
        }
        return (png, rep.pixelsWide, rep.pixelsHigh)
    }
}
