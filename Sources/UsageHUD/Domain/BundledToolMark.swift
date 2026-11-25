import AppKit
import Foundation

/// Circular provider artwork packaged inside the Mac app.
enum BundledToolMark {
    static let directoryName = "ToolMarks"
    static let environmentKey = "USAIGE_TOOL_MARKS_DIR"

    private struct CacheKey: Hashable {
        let id: AIToolID
        let isLight: Bool
    }

    nonisolated(unsafe) private static var cache: [CacheKey: NSImage] = [:]
    private static let lock = NSLock()
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func fileName(for id: AIToolID) -> String? {
        switch id {
        case .chatGPT: "ToolMarkChatGPT.png"
        case .claude: "ToolMarkClaude.png"
        case .cursor: "ToolMarkCursor.png"
        case .grok: "ToolMarkGrok.png"
        case .gemini: "ToolMarkGemini.png"
        case .jetBrainsAI: "ToolMarkJetBrains.png"
        case .windsurf: "ToolMarkWindsurf.png"
        case .copilot: "ToolMarkGitHubCopilot.png"
        case .cline: "ToolMarkCline.png"
        case .openCodeGo: "ToolMarkOpenCode.png"
        default: nil
        }
    }

    /// Search order: an explicit directory from the environment (tests and
    /// `swift run`), then the app bundle's resources.
    static func searchDirectories(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main
    ) -> [URL] {
        var directories: [URL] = []
        if let override = environment[environmentKey], !override.isEmpty {
            directories.append(URL(fileURLWithPath: override, isDirectory: true))
        }
        if let resources = bundle.resourceURL {
            directories.append(resources.appendingPathComponent(directoryName, isDirectory: true))
        }
        return directories
    }

    static func url(
        for id: AIToolID,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main,
        fileManager: FileManager = .default
    ) -> URL? {
        guard let fileName = fileName(for: id) else { return nil }
        return searchDirectories(environment: environment, bundle: bundle)
            .map { $0.appendingPathComponent(fileName) }
            .first { fileManager.fileExists(atPath: $0.path) }
    }

    static func image(for id: AIToolID, isLight: Bool) -> NSImage? {
        let key = CacheKey(id: id, isLight: isLight)
        lock.lock()
        if let cached = cache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let original = url(for: id).flatMap(NSImage.init(contentsOf:)) else { return nil }
        let image = isLight ? lightArtwork(from: original) : original
        lock.lock()
        cache[key] = image
        lock.unlock()
        return image
    }

    // Invert the palette while preserving the original glyph and circle alpha.
    private static func lightArtwork(from original: NSImage) -> NSImage? {
        guard let bitmap = original.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: nil, width: bitmap.width, height: bitmap.height,
            bitsPerComponent: 8, bytesPerRow: bitmap.width * 4, space: sRGB, bitmapInfo: format
        ), let data = context.data else { return nil }
        context.draw(bitmap, in: CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        for offset in stride(from: 0, to: context.bytesPerRow * bitmap.height, by: 4) {
            let alpha = Int(pixels[offset + 3])
            // Premultiplied RGB spans zero to alpha. Keep 4% headroom at either end.
            for component in offset..<(offset + 3) {
                let value = 96 * alpha - 92 * Int(pixels[component])
                pixels[component] = UInt8(clamping: (value + 50) / 100)
            }
        }
        guard let image = context.makeImage() else { return nil }
        return NSImage(cgImage: image, size: original.size)
    }
}
