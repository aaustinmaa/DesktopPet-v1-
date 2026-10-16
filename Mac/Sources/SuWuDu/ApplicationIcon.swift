import AppKit

enum ApplicationIcon: String, CaseIterable, Codable, Identifiable {
    static let exportArgument = "--export-application-icon"
    case suwudu
    case shenqing

    var id: String { rawValue }
    var title: String { self == .shenqing ? "沈青" : "苏无度" }
    @MainActor private static var renderedImages: [ApplicationIcon: NSImage] = [:]

    private static var resourceBundle: Bundle {
        // Packaged apps keep the SwiftPM resource bundle in Contents/Resources.
        let packaged = Bundle.main.resourceURL?.appendingPathComponent("SuWuDuMac_SuWuDu.bundle")
        return packaged.flatMap { Bundle(url: $0) } ?? Bundle.module
    }

    func resourceURL(in bundle: Bundle) -> URL? {
        bundle.url(forResource: rawValue, withExtension: "png", subdirectory: "AppIcons")
    }

    @MainActor func image(in bundle: Bundle? = nil) throws -> NSImage {
        if bundle == nil, let cached = Self.renderedImages[self] { return cached }
        guard let url = resourceURL(in: bundle ?? Self.resourceBundle),
              let image = NSImage(contentsOf: url), image.isValid else {
            throw AppError.message("无法加载“\(title)”的应用图标，请重新安装应用后再试。")
        }
        // Runtime Dock images and Finder custom icons do not acquire the asset
        // catalog's mask. Give both paths the same transparent margin and shape.
        let size = NSSize(width: 1024, height: 1024)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
                                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                           isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            throw AppError.message("无法准备应用图标，请重新打开应用后再试。")
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: size).fill(using: .copy)
        let artwork = NSRect(x: 100, y: 100, width: 824, height: 824)
        NSBezierPath(roundedRect: artwork, xRadius: 185, yRadius: 185).addClip()
        image.draw(in: artwork, from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let result = NSImage(size: size)
        result.addRepresentation(bitmap)
        if bundle == nil { Self.renderedImages[self] = result }
        return result
    }

    @MainActor func apply(to application: NSApplication? = nil) throws {
        (application ?? .shared).applicationIconImage = try image()
    }

    @MainActor func pngData() throws -> Data {
        guard let tiff = try image().tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            throw AppError.message("无法准备应用图标，请重新打开应用后再试。")
        }
        return png
    }
}
