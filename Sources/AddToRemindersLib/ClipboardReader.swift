import Cocoa

enum ClipboardContent {
    case image(Data)  // JPEG data, resized
    case text(String)
}

class ClipboardReader {
    /// Reads the general pasteboard and returns image (as JPEG data) or text.
    /// Returns nil if the clipboard is empty or has unsupported content.
    static func read() -> ClipboardContent? {
        let pasteboard = NSPasteboard.general

        // Check for image first
        if let image = NSImage(pasteboard: pasteboard) {
            if let jpegData = resizeAndCompress(image: image) {
                return .image(jpegData)
            }
        }

        // Fall back to text
        if let text = pasteboard.string(forType: .string), !text.isEmpty {
            return .text(text)
        }

        return nil
    }

    /// Resize image so longest edge is max 1920px, compress to JPEG at 0.8 quality.
    private static func resizeAndCompress(image: NSImage, maxDimension: CGFloat = 1920, quality: CGFloat = 0.8) -> Data? {
        var size = image.size
        let scale = min(maxDimension / size.width, maxDimension / size.height, 1.0)
        size = NSSize(width: size.width * scale, height: size.height * scale)

        let resized = NSImage(size: size)
        resized.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size),
                   from: NSRect(origin: .zero, size: image.size),
                   operation: .copy,
                   fraction: 1.0)
        resized.unlockFocus()

        guard let tiffData = resized.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData) else {
            return nil
        }

        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }
}
