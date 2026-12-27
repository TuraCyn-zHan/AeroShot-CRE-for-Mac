import Foundation
import ScreenCaptureKit
import CoreGraphics
import AppKit
import ImageIO
import UniformTypeIdentifiers

final class CaptureEngine {

    // MARK: - Window enumeration

    static func shareableContent() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }

    /// Frontmost app's topmost on-screen layer-0 window (excluding our own app).
    static func frontmostWindow(in content: SCShareableContent) -> SCWindow? {
        let frontApp = NSWorkspace.shared.frontmostApplication
        guard let frontPID = frontApp?.processIdentifier else { return nil }

        // CGWindowListCopyWindowInfo returns windows ordered front-to-back.
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        var frontWindowNumber: CGWindowID? = nil
        for info in infoList {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid == frontPID else { continue }
            guard let number = info[kCGWindowNumber as String] as? CGWindowID else { continue }
            frontWindowNumber = number
            break
        }

        guard let targetID = frontWindowNumber else { return nil }

        let ourBundle = Bundle.main.bundleIdentifier
        return content.windows.first { w in
            w.windowID == targetID
                && w.windowLayer == 0
                && w.isOnScreen
                && w.owningApplication?.bundleIdentifier != ourBundle
        }
    }

    static func window(byID id: CGWindowID, in content: SCShareableContent) -> SCWindow? {
        content.windows.first { $0.windowID == id }
    }

    // MARK: - Capture

    static func capture(window: SCWindow, shadow: Bool, cursor: Bool) async throws -> CGImage {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCScreenshotConfiguration()
        config.showsCursor = cursor
        config.ignoreShadows = !shadow
        config.dynamicRange = .sdr
        let output = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: config)
        guard let image = output.sdrImage else {
            throw NSError(domain: "AeroShot", code: 1, userInfo: [NSLocalizedDescriptionKey: "截图返回空图像"])
        }
        return image
    }

    // MARK: - Post-processing

    /// "Resize window": scale to the exact (w × h) resolution (matches original window-resize behaviour).
    static func scaleTo(_ image: CGImage, w: Int, h: Int) -> CGImage {
        guard w > 0, h > 0, w != image.width || h != image.height else { return image }
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }

    /// Tight bounds of non-transparent pixels (nil if fully transparent).
    static func contentBounds(_ image: CGImage) -> (left: Int, top: Int, width: Int, height: Int)? {
        let w = image.width, h = image.height
        let bytesPerRow = w * 4
        var buf = [UInt8](repeating: 0, count: h * bytesPerRow)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let row = y * bytesPerRow
            for x in 0..<w {
                if buf[row + x * 4 + 3] > 0 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        if maxX < minX { return nil }
        return (minX, minY, maxX - minX + 1, maxY - minY + 1)
    }

    /// Faithful replica of AeroShot's CropEmptyEdges: trims transparent edges (or keeps the
    /// window centered with symmetric margins), rounds to even, then places on the custom canvas
    /// (top-left, like the original) when a canvas size is supplied.
    static func cropAndCanvas(_ image: CGImage, keepCentered: Bool, canvas: (w: Int, h: Int)?) -> CGImage {
        guard let b = contentBounds(image) else { return image }
        var left = b.left, top = b.top, rw = b.width, bh = b.height
        let W = image.width, H = image.height

        if keepCentered {
            if W - rw - left > left {
                rw = W - 2 * left
            } else {
                let oldLeft = left
                left = W - rw - left
                rw += (oldLeft - left)
            }
            if H - bh - top > top {
                bh = H - 2 * top
            } else {
                let oldTop = top
                top = H - bh - top
                bh += (oldTop - top)
            }
        }

        var cw = (rw % 2 == 0) ? rw : rw + 1
        var ch = (bh % 2 == 0) ? bh : bh + 1
        if let canvas { cw = canvas.w; ch = canvas.h }

        let crop = image.cropping(to: CGRect(x: left, y: top, width: rw, height: bh)) ?? image
        if cw == crop.width && ch == crop.height { return crop }

        guard let ctx = CGContext(data: nil, width: cw, height: ch, bitsPerComponent: 8, bytesPerRow: cw * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return crop }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        return ctx.makeImage() ?? crop
    }

    /// Bounding box of fully opaque pixels — i.e. the window itself, excluding the soft shadow.
    static func opaqueBounds(_ image: CGImage) -> (left: Int, top: Int, width: Int, height: Int)? {
        let w = image.width, h = image.height
        let bytesPerRow = w * 4
        var buf = [UInt8](repeating: 0, count: h * bytesPerRow)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let row = y * bytesPerRow
            for x in 0..<w where buf[row + x * 4 + 3] >= 250 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        if maxX < minX { return nil }
        return (minX, minY, maxX - minX + 1, maxY - minY + 1)
    }

    private static func drawAt(_ image: CGImage, canvasW: Int, canvasH: Int, dx: Int, topDy: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: canvasW, height: canvasH, bitsPerComponent: 8, bytesPerRow: canvasW * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let y = canvasH - topDy - image.height
        ctx.draw(image, in: CGRect(x: dx, y: y, width: image.width, height: image.height))
        return ctx.makeImage()
    }

    /// Make two captures (active b1 / inactive b2) identical in size AND window position.
    /// macOS draws a smaller shadow for inactive windows, so the raw captures differ in both
    /// dimensions and window offset. We align the opaque window rectangles, then pad the union
    /// of the shadow bounds.
    static func unify(_ a: CGImage, _ b: CGImage) -> (CGImage, CGImage) {
        guard let oa = opaqueBounds(a), let ob = opaqueBounds(b) else { return (a, b) }
        let dx = oa.left - ob.left
        let dy = oa.top - ob.top
        let ca = contentBounds(a) ?? (0, 0, a.width, a.height)
        let cb = contentBounds(b) ?? (0, 0, b.width, b.height)
        let x0 = min(ca.left, cb.left + dx)
        let y0 = min(ca.top, cb.top + dy)
        let x1 = max(ca.left + ca.width, cb.left + cb.width + dx)
        let y1 = max(ca.top + ca.height, cb.top + cb.height + dy)
        let W = x1 - x0, H = y1 - y0
        if dx == 0 && dy == 0 && x0 == 0 && y0 == 0 && W == a.width && H == a.height && W == b.width && H == b.height {
            return (a, b)
        }
        let na = drawAt(a, canvasW: W, canvasH: H, dx: -x0, topDy: -y0) ?? a
        let nb = drawAt(b, canvasW: W, canvasH: H, dx: dx - x0, topDy: dy - y0) ?? b
        return (na, nb)
    }

    /// Black mask: alpha > 0 -> opaque black, else transparent.
    static func mask(_ image: CGImage) -> CGImage {
        let w = image.width, h = image.height
        let bytesPerRow = w * 4
        var buf = [UInt8](repeating: 0, count: h * bytesPerRow)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        for i in stride(from: 3, to: buf.count, by: 4) {
            if buf[i] > 0 {
                buf[i - 3] = 0; buf[i - 2] = 0; buf[i - 1] = 0; buf[i] = 255
            } else {
                buf[i - 3] = 0; buf[i - 2] = 0; buf[i - 1] = 0; buf[i] = 0
            }
        }
        return ctx.makeImage() ?? image
    }

    // MARK: - Output

    static func savePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "AeroShot", code: 2, userInfo: [NSLocalizedDescriptionKey: "无法创建 PNG 目标"])
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "AeroShot", code: 3, userInfo: [NSLocalizedDescriptionKey: "PNG 写入失败"])
        }
    }

    static func toClipboard(_ image: CGImage) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))])
    }

    /// Sanitize a window title into a filesystem-safe base name. Fallback matches the original.
    static func sanitize(_ s: String) -> String {
        var out = s
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|")
        out = out.components(separatedBy: bad).joined(separator: " ")
        out = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if out.isEmpty { out = "AeroShot" }
        if out.count > 80 { out = String(out.prefix(80)) }
        return out
    }

    /// Original naming scheme: base.png, "base 1.png", "base 2.png" … with suffix inserted before extension,
    /// e.g. "Window_b1.png", "Window 1_b1.png", "Window_mask.png".
    static func uniqueURL(directory: String, base: String, suffix: String) -> URL {
        let dir = URL(fileURLWithPath: directory, isDirectory: true)
        var candidate = dir.appendingPathComponent(base + suffix).appendingPathExtension("png")
        var i = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(base) \(i)\(suffix)").appendingPathExtension("png")
            i += 1
        }
        return candidate
    }

    /// Shared index so every saved variant of one capture gets the same number,
    /// like the original: Name_b1.png + Name_b2.png, then Name 1_b1.png + Name 1_b2.png, ...
    static func nextIndex(directory: String, base: String, suffixes: [String]) -> Int {
        let dir = URL(fileURLWithPath: directory, isDirectory: true)
        var i = 0
        while true {
            let names = suffixes.map { suffix in
                (i == 0 ? base + suffix : "\(base) \(i)\(suffix)") + ".png"
            }
            if !names.contains(where: { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) }) {
                return i
            }
            i += 1
        }
    }

    static func url(directory: String, base: String, suffix: String, index: Int) -> URL {
        let dir = URL(fileURLWithPath: directory, isDirectory: true)
        let name = (index == 0 ? base + suffix : "\(base) \(index)\(suffix)") + ".png"
        return dir.appendingPathComponent(name)
    }
}
