import Foundation
import CoreGraphics
import AppKit
import ImageIO
import Darwin

final class CaptureEngine {

    struct WindowInfo {
        let id: CGWindowID
        let title: String?
        let ownerPID: pid_t
        let bounds: CGRect
        var isSystemSurface: Bool = false
        var isDock: Bool = false
    }

    // MARK: - Window capture (macOS 10.13 – 26)

    // CGWindowListCreateImage is marked obsolete in the SDK (SCREEN_CAPTURE_OBSOLETE(10.5,14.0,15.0))
    // but is still present at runtime. Resolve it dynamically so one binary works from macOS 10.13
    // to macOS 26 without linking ScreenCaptureKit.
    private typealias CreateImageFn = @convention(c) (CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption) -> Unmanaged<CGImage>?

    private static let createImageFn: CreateImageFn? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
              let sym = dlsym(handle, "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(sym, to: CreateImageFn.self)
    }()

    // MARK: - Window enumeration

    /// The frontmost on-screen window — mirrors Windows `GetForegroundWindow()`, which returns
    /// whatever window currently has the user's focus: a normal window, a dialog, a sheet, a
    /// popover or a menu. We skip only our own app and the always-present system chrome
    /// (menu bar, Dock, cursor, menu-bar status items, notification widgets).
    static func frontmostWindow() -> WindowInfo? {
        let ourPID = getpid()

        // CGWindowListCopyWindowInfo returns windows ordered front-to-back.
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for info in infoList {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ourPID else { continue }
            if isSystemChrome(info) { continue }
            if let layer = info[kCGWindowLayer as String] as? Int, isSystemChromeLayer(layer) { continue }
            guard let number = info[kCGWindowNumber as String] as? CGWindowID else { continue }
            guard let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict) else { continue }
            guard bounds.width > 1, bounds.height > 1 else { continue }
            if isStatusItem(info, bounds) { continue }
            let title = info[kCGWindowName as String] as? String
            return WindowInfo(id: number, title: title, ownerPID: pid, bounds: bounds)
        }
        return nil
    }

    /// Window-server surfaces that are always on screen but never a user window. Owner names are
    /// matched in both English and Chinese because these are localized on the running system.
    private static let systemOwners: Set<String> = [
        "Window Server", "Dock", "程序坞", "Control Center", "控制中心", "ControlCenter",
        "Notification Center", "通知中心", "NotificationCenter", "SystemUIServer",
        "loginwindow", "Screenshot", "截屏",
    ]

    private static func isSystemChrome(_ info: [String: Any]) -> Bool {
        if let owner = info[kCGWindowOwnerName as String] as? String, systemOwners.contains(owner) {
            return true
        }
        if let name = info[kCGWindowName as String] as? String {
            switch name.lowercased() {
            case "menubar", "menu bar", "dock", "cursor", "statusindicator": return true
            default: break
            }
        }
        return false
    }

    /// Dedicated window-server levels that are never a user window: Dock (20), menu bar (24),
    /// menu-bar status items (25), screensaver (1000+), and negative-level widgets
    /// (notification centre). Context menus / popovers live at 101–102 and are deliberately kept.
    /// Status items are also filtered above by owner name, because on older macOS (Catalina)
    /// they can be reported at level 0 and the name-only check would miss them.
    private static func isSystemChromeLayer(_ layer: Int) -> Bool {
        return layer == 20 || (layer >= 24 && layer < 100) || layer >= 1000 || layer < 0
    }

    /// Menu-bar status items (NSStatusItem) are exposed as tiny windows named "Item-0",
    /// "Item-1", … On Catalina and earlier they are reported at layer 0, so the layer/owner
    /// checks above miss them; on Big Sur+ they are at layer 25 and caught there. They are
    /// always at most menu-bar height and sit at the very top of the screen.
    private static func isStatusItem(_ info: [String: Any], _ bounds: CGRect) -> Bool {
        if let name = info[kCGWindowName as String] as? String,
           name.range(of: #"^Item-\d+$"#, options: .regularExpression) != nil {
            return true
        }
        return bounds.height <= 36 && bounds.minY <= 36
    }

    static func window(byID id: CGWindowID) -> WindowInfo? {
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for info in infoList {
            guard let number = info[kCGWindowNumber as String] as? CGWindowID, number == id else { continue }
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t else { continue }
            guard let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict) else { continue }
            let title = info[kCGWindowName as String] as? String
            return WindowInfo(id: id, title: title, ownerPID: pid, bounds: bounds)
        }
        return nil
    }

    /// The Dock (window-server level 20) and the menu bar (level 24). These are always-on-screen
    /// system surfaces that `frontmostWindow()` deliberately skips. They are captured on demand so
    /// the user can screenshot the Dock and the menu bar (Finder bar) with transparency.
    enum SystemSurface { case dock, menuBar }

    static func systemWindow(_ surface: SystemSurface) -> WindowInfo? {
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for info in infoList {
            guard let layer = info[kCGWindowLayer as String] as? Int else { continue }
            let name = (info[kCGWindowName as String] as? String ?? "").lowercased()
            let owner = info[kCGWindowOwnerName as String] as? String ?? ""
            switch surface {
            case .dock:
                guard layer == 20 || name == "dock" || owner == "Dock" || owner == "程序坞" else { continue }
            case .menuBar:
                guard layer == 24 || name == "menubar" || name == "菜单栏" else { continue }
            }
            guard let number = info[kCGWindowNumber as String] as? CGWindowID else { continue }
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t else { continue }
            guard let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict) else { continue }
            let title = surface == .dock ? "Dock" : "Menubar"
            var wi = WindowInfo(id: number, title: title, ownerPID: pid, bounds: bounds)
            wi.isSystemSurface = true
            wi.isDock = (surface == .dock)
            return wi
        }
        return nil
    }

    // MARK: - Capture

    /// Capture the window with (or without) its real shadow. `shadow == false` strips the shadow
    /// with .boundsIgnoreFraming.
    static func capture(window: WindowInfo, shadow: Bool, cursor: Bool) -> CGImage? {
        guard let fn = createImageFn else { return nil }
        var options: CGWindowImageOption = [.bestResolution]
        if !shadow { options.insert(.boundsIgnoreFraming) }
        guard let image = fn(.null, .optionIncludingWindow, window.id, options)?.takeRetainedValue() else { return nil }
        if window.isDock {
            // macOS 26 "liquid glass": the Dock surface stores the glass as opaque near-black;
            // its blur + translucency only exists in the live Window Server composite. Measure it
            // the same way the Windows original does, with a pure white and a pure black backdrop.
            if let glass = captureDockGlassByDifference(window: window) {
                return glass
            }
            return image
        }
        if cursor, let withCursor = compositeCursor(on: image, window: window) {
            return withCursor
        }
        return image
    }

    // MARK: - Dock liquid glass (black/white background difference)

    /// The Windows original places the window over a pure white and then a pure black backdrop and
    /// recovers alpha from `(black - white)`: a translucent pixel is darker over black and brighter
    /// over white, while an opaque icon looks the same over both. macOS cannot put a window behind
    /// the Dock, but a borderless `NSWindow` at level 19 renders *below* the Dock (Dock is level 20)
    /// and *above* ordinary windows. Showing that window white, then black, gives the exact
    /// two-backdrop measurement without touching the wallpaper.
    private static func captureDockGlassByDifference(window: WindowInfo) -> CGImage? {
        guard Thread.isMainThread, let fn = createImageFn else { return nil }
        _ = NSApplication.shared

        guard let screen = targetScreen(for: window.bounds) else { return nil }
        let displayRect = quartzRect(for: screen)
        guard displayRect.width > 1, displayRect.height > 1 else { return nil }

        let panel = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered,
                             defer: false, screen: screen)
        panel.isOpaque = true
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.level = NSWindow.Level(rawValue: 19)  // Dock is 20
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }

        guard let whiteImage = captureBackdrop(panel: panel, white: true, rect: displayRect, fn: fn) else {
            NSLog("AeroShot: Dock glass capture failed to establish white backdrop")
            return nil
        }
        panel.backgroundColor = .black
        panel.display()
        guard let blackImage = captureBackdrop(panel: panel, white: false, rect: displayRect, fn: fn) else {
            NSLog("AeroShot: Dock glass capture failed to establish black backdrop")
            return nil
        }
        return makeDockDifferenceImage(white: whiteImage, black: blackImage)
    }

    /// Capture the full target display while the backdrop window is up, waiting until the Window
    /// Server has actually composited the requested backdrop color before accepting the shot.
    private static func captureBackdrop(panel: NSWindow, white: Bool, rect: CGRect, fn: CreateImageFn) -> CGImage? {
        panel.backgroundColor = white ? .white : .black
        panel.display()
        for attempt in 0..<6 {
            pumpRunLoop(attempt == 0 ? 0.15 : 0.08)
            guard let shot = fn(rect, [.optionOnScreenOnly], kCGNullWindowID, [.bestResolution])?.takeRetainedValue() else {
                continue
            }
            if isBackdropColor(shot, white: white) { return shot }
        }
        return nil
    }

    private static func pumpRunLoop(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    /// Median of nine sample points away from the screen edges. The Dock lives near an edge and the
    /// menu bar is at the top, so these points only see the helper backdrop (unless another app is
    /// above level 19, in which case the median still rejects the outlier in most cases).
    private static func medianBackdropColor(_ image: CGImage) -> (r: Int, g: Int, b: Int)? {
        var rs: [Int] = [], gs: [Int] = [], bs: [Int] = []
        for fy in [0.25, 0.5, 0.75] {
            for fx in [0.25, 0.5, 0.75] {
                let x = min(max(Int(Double(image.width) * fx), 0), image.width - 1)
                let y = min(max(Int(Double(image.height) * fy), 0), image.height - 1)
                guard let rgb = sampleRGB(image, x: x, y: y) else { continue }
                rs.append(rgb.0); gs.append(rgb.1); bs.append(rgb.2)
            }
        }
        guard rs.count >= 5 else { return nil }
        rs.sort(); gs.sort(); bs.sort()
        let mid = rs.count / 2
        return (rs[mid], gs[mid], bs[mid])
    }

    private static func isBackdropColor(_ image: CGImage, white: Bool) -> Bool {
        guard let bg = medianBackdropColor(image) else { return false }
        if white {
            return bg.r >= 240 && bg.g >= 240 && bg.b >= 240
        }
        return bg.r <= 15 && bg.g <= 15 && bg.b <= 15
    }

    private static func sampleRGB(_ image: CGImage, x: Int, y: Int) -> (Int, Int, Int)? {
        guard let crop = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Int(px[0]), Int(px[1]), Int(px[2]))
    }

    /// Cocoa screen coordinates have their origin at the bottom-left, Quartz/CGWindowList coordinates
    /// at the top-left of the primary display.
    private static func quartzRect(for screen: NSScreen) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        return CGRect(x: screen.frame.minX, y: primaryHeight - screen.frame.maxY,
                      width: screen.frame.width, height: screen.frame.height)
    }

    private static func targetScreen(for targetRect: CGRect) -> NSScreen? {
        let center = CGPoint(x: targetRect.midX, y: targetRect.midY)
        return NSScreen.screens.first(where: { quartzRect(for: $0).contains(center) })
            ?? NSScreen.main ?? NSScreen.screens.first
    }

    private static func dockOrientation() -> String {
        if let value = CFPreferencesCopyAppValue("orientation" as CFString, "com.apple.dock" as CFString) as? String {
            let lower = value.lowercased()
            if lower == "left" || lower == "right" || lower == "bottom" { return lower }
        }
        return "bottom"
    }

    /// Apply the original AeroShot `DifferentiateAlpha` formula:
    ///   alpha = clamp(255 - (white - black))
    ///   dark-background RGB = black (premultiplied), i.e. straight RGB = 255 * black / alpha
    /// White/black captures are taken from the live display, so the effective backdrop range is
    /// measured rather than assumed to be exactly 255; this keeps transparent areas at alpha 0.
    private static func makeDockDifferenceImage(white: CGImage, black: CGImage) -> CGImage? {
        let w = white.width, h = white.height
        guard w > 2, h > 2, black.width == w, black.height == h else { return nil }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bytesPerRow = w * 4

        var whiteBuf = [UInt8](repeating: 0, count: h * bytesPerRow)
        var blackBuf = [UInt8](repeating: 0, count: h * bytesPerRow)
        guard let whiteCtx = CGContext(data: &whiteBuf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                       space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let blackCtx = CGContext(data: &blackBuf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                       space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        whiteCtx.draw(white, in: CGRect(x: 0, y: 0, width: w, height: h))
        blackCtx.draw(black, in: CGRect(x: 0, y: 0, width: w, height: h))

        guard let whiteBg = medianBackdropColor(white), let blackBg = medianBackdropColor(black) else { return nil }
        let rangeR = max(1, whiteBg.r - blackBg.r)
        let rangeG = max(1, whiteBg.g - blackBg.g)
        let rangeB = max(1, whiteBg.b - blackBg.b)

        var alpha = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            let row = y * bytesPerRow
            for x in 0..<w {
                let p = row + x * 4
                let dr = (Int(whiteBuf[p]) - Int(blackBuf[p])) * 255 / rangeR
                let dg = (Int(whiteBuf[p + 1]) - Int(blackBuf[p + 1])) * 255 / rangeG
                let db = (Int(whiteBuf[p + 2]) - Int(blackBuf[p + 2])) * 255 / rangeB
                let ar = max(0, min(255, 255 - dr))
                let ag = max(0, min(255, 255 - dg))
                let ab = max(0, min(255, 255 - db))
                alpha[y * w + x] = UInt8((ar + ag + ab) / 3)
            }
        }

        // Find the Dock as the largest connected translucent region on its screen side. The menu
        // bar is another wide translucent strip at the top, so components confined to the top band
        // are ignored. Taking the largest remaining component also excludes tiny stray surfaces.
        let orientation = dockOrientation()
        var visited = [Bool](repeating: false, count: w * h)
        var stack: [Int] = []
        stack.reserveCapacity(8192)
        var best: (minX: Int, minY: Int, maxX: Int, maxY: Int, area: Int)?

        for y in 0..<h {
            for x in 0..<w {
                let start = y * w + x
                if alpha[start] == 0 || visited[start] { continue }
                visited[start] = true
                stack.removeAll(keepingCapacity: true)
                stack.append(start)
                var minX = x, maxX = x, minY = y, maxY = y, area = 0
                while let idx = stack.popLast() {
                    let cy = idx / w
                    let cx = idx - cy * w
                    area += 1
                    if cx < minX { minX = cx }
                    if cx > maxX { maxX = cx }
                    if cy < minY { minY = cy }
                    if cy > maxY { maxY = cy }
                    if cx > 0 {
                        let n = idx - 1
                        if alpha[n] != 0 && !visited[n] { visited[n] = true; stack.append(n) }
                    }
                    if cx + 1 < w {
                        let n = idx + 1
                        if alpha[n] != 0 && !visited[n] { visited[n] = true; stack.append(n) }
                    }
                    if cy > 0 {
                        let n = idx - w
                        if alpha[n] != 0 && !visited[n] { visited[n] = true; stack.append(n) }
                    }
                    if cy + 1 < h {
                        let n = idx + w
                        if alpha[n] != 0 && !visited[n] { visited[n] = true; stack.append(n) }
                    }
                }

                guard area >= 200 else { continue }
                let topBand = h / 12
                if maxY < topBand { continue }  // menu bar / status items
                switch orientation {
                case "left":
                    guard minX < w / 3 else { continue }
                case "right":
                    guard maxX > w * 2 / 3 else { continue }
                default:
                    guard maxY > h / 2 else { continue }
                }
                if best == nil || area > best!.area {
                    best = (minX, minY, maxX, maxY, area)
                }
            }
        }

        guard let b = best else { return nil }
        let cw = b.maxX - b.minX + 1
        let ch = b.maxY - b.minY + 1
        guard cw > 1, ch > 1 else { return nil }

        // Output premultiplied RGBA: A from the difference, RGB from the black-backdrop capture.
        var out = [UInt8](repeating: 0, count: cw * ch * 4)
        for cy in 0..<ch {
            let sy = b.minY + cy
            for cx in 0..<cw {
                let si = sy * w + b.minX + cx
                let a = Int(alpha[si])
                if a == 0 { continue }
                let sp = si * 4
                let dp = (cy * cw + cx) * 4
                out[dp]     = UInt8(min(Int(blackBuf[sp]), a))
                out[dp + 1] = UInt8(min(Int(blackBuf[sp + 1]), a))
                out[dp + 2] = UInt8(min(Int(blackBuf[sp + 2]), a))
                out[dp + 3] = UInt8(a)
            }
        }
        guard let outCtx = CGContext(data: &out, width: cw, height: ch, bitsPerComponent: 8, bytesPerRow: cw * 4,
                                     space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        return outCtx.makeImage()
    }

    /// CGWindowListCreateImage never includes the mouse pointer, so draw the current cursor onto
    /// the capture at its screen position (only when it lies inside the captured window).
    private static func compositeCursor(on image: CGImage, window: WindowInfo) -> CGImage? {
        guard window.bounds.width > 0, window.bounds.height > 0, let screen = NSScreen.screens.first else { return nil }
        let mouse = NSEvent.mouseLocation
        // Cocoa screen coordinates (bottom-left origin) → CG window coordinates (top-left origin).
        let point = CGPoint(x: mouse.x, y: screen.frame.height - mouse.y)
        guard window.bounds.contains(point) else { return nil }
        guard let ob = opaqueBounds(image) else { return nil }
        let sx = CGFloat(ob.width) / window.bounds.width
        let sy = CGFloat(ob.height) / window.bounds.height
        let px = CGFloat(ob.left) + (point.x - window.bounds.minX) * sx
        let py = CGFloat(ob.top) + (point.y - window.bounds.minY) * sy

        let cursor = NSCursor.current
        let cursorImage = cursor.image
        var rect = NSRect(origin: .zero, size: cursorImage.size)
        guard let cgCursor = cursorImage.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }

        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let tw = cursorImage.size.width * sx
        let th = cursorImage.size.height * sy
        let left = px - cursor.hotSpot.x * sx
        let top = py - cursor.hotSpot.y * sy
        ctx.draw(cgCursor, in: CGRect(x: left, y: CGFloat(h) - top - th, width: tw, height: th))
        return ctx.makeImage()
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

    /// Black mask: alpha > alphaThreshold -> opaque black, else transparent.
    /// The default 0 preserves the full alpha silhouette, including soft shadows.
    static func mask(_ image: CGImage, alphaThreshold: UInt8 = 0) -> CGImage {
        let w = image.width, h = image.height
        let bytesPerRow = w * 4
        var buf = [UInt8](repeating: 0, count: h * bytesPerRow)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        for i in stride(from: 3, to: buf.count, by: 4) {
            if buf[i] > alphaThreshold {
                buf[i - 3] = 0; buf[i - 2] = 0; buf[i - 1] = 0; buf[i] = 255
            } else {
                buf[i - 3] = 0; buf[i - 2] = 0; buf[i - 1] = 0; buf[i] = 0
            }
        }
        return ctx.makeImage() ?? image
    }

    /// Dock mask: only the Dock bar (liquid-glass body + icons), excluding its soft outer shadow.
    /// Dock shadow alpha is ~1-3 while the glass surface is ~69+, so a threshold of 4 cleanly separates them.
    static func dockMask(_ image: CGImage) -> CGImage {
        mask(image, alphaThreshold: 4)
    }

    // MARK: - Output

    static func savePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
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
