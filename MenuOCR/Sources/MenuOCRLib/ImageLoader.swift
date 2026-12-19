import AppKit
import CoreGraphics
import ImageIO
import PDFKit
import UniformTypeIdentifiers

public enum ImageLoaderError: LocalizedError {
    case unsupportedFile(String)
    case unreadable(String)
    case renderFailed

    public var errorDescription: String? {
        switch self {
        case .unsupportedFile(let name): return "不支持的文件类型：\(name)"
        case .unreadable(let name): return "无法读取文件：\(name)"
        case .renderFailed: return "图片或 PDF 渲染失败。"
        }
    }
}

public enum ImageLoader {
    public static let supportedContentTypes: [UTType] = [.image, .pdf]

    /// Loads an image file, or renders every page of a PDF as an image.
    public static func loadImages(from url: URL) throws -> [CGImage] {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            guard let document = PDFDocument(url: url) else {
                throw ImageLoaderError.unreadable(url.lastPathComponent)
            }
            var images: [CGImage] = []
            for index in 0..<document.pageCount {
                guard let page = document.page(at: index) else { continue }
                let bounds = page.bounds(for: .mediaBox)
                let scale: CGFloat = 2.0
                let size = NSSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
                let thumbnail = page.thumbnail(of: size, for: .mediaBox)
                if let cg = cgImage(from: thumbnail) {
                    images.append(cg)
                }
            }
            guard !images.isEmpty else { throw ImageLoaderError.renderFailed }
            return images
        }

        let image = NSImage(contentsOf: url)
        guard let nsImage = image else {
            if !supportedContentTypes.contains(where: { $0.preferredFilenameExtension == ext }) {
                throw ImageLoaderError.unsupportedFile(url.lastPathComponent)
            }
            throw ImageLoaderError.unreadable(url.lastPathComponent)
        }
        guard let cg = cgImage(from: nsImage) else {
            throw ImageLoaderError.unreadable(url.lastPathComponent)
        }
        return [cg]
    }

    public static func cgImage(from nsImage: NSImage) -> CGImage? {
        var rect = NSRect(origin: .zero, size: nsImage.size)
        if let cg = nsImage.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
            return cg
        }
        guard let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.cgImage
    }

    public static func pngData(from cgImage: CGImage) -> Data? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(using: .png, properties: [:])
    }

    public static func jpegData(from cgImage: CGImage, quality: CGFloat = 0.9) -> Data? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }

    /// Renders text lines onto a white bitmap. Used by the integration tests and the
    /// built-in diagnostics mode to exercise real OCR without needing a fixture file.
    public static func makeTextImage(
        lines: [(text: String, fontSize: CGFloat)],
        width: Int = 1200,
        height: Int = 520,
        margin: CGFloat = 70,
        lineSpacing: CGFloat = 46,
        fontName: String? = nil
    ) -> CGImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        var top: CGFloat = margin
        for line in lines {
            let font: NSFont
            if let name = fontName, let custom = NSFont(name: name, size: line.fontSize) {
                font = custom
            } else {
                font = NSFont.systemFont(ofSize: line.fontSize, weight: .regular)
            }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black,
            ]
            let text = line.text as NSString
            let size = text.size(withAttributes: attributes)
            // Convert top-origin layout to the bitmap context's bottom-left origin.
            let y = CGFloat(height) - top - size.height
            text.draw(at: NSPoint(x: margin, y: y), withAttributes: attributes)
            top += size.height + lineSpacing
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}
