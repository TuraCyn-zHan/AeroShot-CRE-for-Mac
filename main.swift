import Cocoa
import Carbon
import UserNotifications

// MARK: - Global hotkey (Carbon)

final class HotkeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    var onTrigger: (() -> Void)?

    func register(keyCode: UInt32, modifiers: UInt32) -> Bool {
        unregister()
        let id = EventHotKeyID(signature: OSType(0x4145_524F), id: 1) // 'AERO'
        guard RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef) == noErr else {
            return false
        }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData -> OSStatus in
            if let p = userData {
                Unmanaged<HotkeyManager>.fromOpaque(p).takeUnretainedValue().onTrigger?()
            }
            return noErr
        }, 1, &spec, selfPtr, &handlerRef)
        return status == noErr
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef); self.hotKeyRef = nil }
        if let handlerRef { RemoveEventHandler(handlerRef); self.handlerRef = nil }
    }
}

// MARK: - Settings window (faithful replica of AeroShot's MainForm, localized)

final class SettingsWindowController: NSWindowController {
    let s = Settings.shared
    var onHotkeyChanged: (() -> Void)?
    private var l = L10n.shared

    // Save target
    private let diskRadio = NSButton(radioButtonWithTitle: "", target: nil, action: nil)
    private let clipRadio = NSButton(radioButtonWithTitle: "", target: nil, action: nil)
    private let folderField = NSTextField(string: "")
    private let browseButton = NSButton(title: "", target: nil, action: nil)

    // Resize
    private let resizeCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let resizeW = NSTextField(string: "640")
    private let resizeH = NSTextField(string: "480")

    // Custom glass color (Windows-only, disabled)
    private let aeroColorCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let aeroColorHex = NSTextField(string: "FFFFFF")
    private let aeroColorSwatch = NSView()

    // Mouse / delay
    private let mouseCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let delayCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let delayField = NSTextField(string: "3")

    // ClearType (Windows-only, disabled)
    private let clearTypeCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)

    // Shadow
    private let shadowCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)

    // Canvas
    private let canvasCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let canvasW = NSTextField(string: "1280")
    private let canvasH = NSTextField(string: "720")

    // Hotkey
    private let hotkeyButton = NSButton(title: "", target: nil, action: nil)

    // Crop mode
    private let cropRemove = NSButton(radioButtonWithTitle: "", target: nil, action: nil)
    private let cropCenter = NSButton(radioButtonWithTitle: "", target: nil, action: nil)

    // Save variants
    private let saveActiveDark = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let saveActiveLight = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let saveActiveTransparent = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let saveMask = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let saveInactiveDark = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let saveInactiveLight = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let saveInactiveTransparent = NSButton(checkboxWithTitle: "", target: nil, action: nil)

    private var capturingHotkey = false
    private var hotkeyMonitor: Any?

    convenience init() { self.init(window: nil) }

    func show() {
        if window == nil { window = buildWindow() }
        load()
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Build UI

    private func buildWindow() -> NSWindow {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 470, height: 600),
                           styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        win.title = l.t("win_title")
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 470, height: 360)
        win.setFrameAutosaveName("AeroShotSettingsWindow")

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false

        func desc(_ text: String) -> NSTextField {
            let l = NSTextField(wrappingLabelWithString: text)
            l.font = NSFont.systemFont(ofSize: 11)
            l.textColor = .secondaryLabelColor
            l.preferredMaxLayoutWidth = 420
            return l
        }

        func field(_ tf: NSTextField, width: CGFloat = 56) -> NSTextField {
            tf.frame = NSRect(x: 0, y: 0, width: width, height: 22)
            return tf
        }

        // 0. Language
        let langPopup = NSPopUpButton()
        langPopup.addItems(withTitles: Lang.allCases.map { $0.label })
        for (i, lang) in Lang.allCases.enumerated() { langPopup.item(at: i)?.representedObject = lang.rawValue }
        langPopup.selectItem(at: Lang.allCases.firstIndex(of: L10n.shared.lang) ?? 0)
        langPopup.target = self
        langPopup.action = #selector(languageChanged)
        let langRow = NSStackView(views: [NSTextField(labelWithString: l.t("language")), langPopup])
        langRow.orientation = .horizontal
        langRow.spacing = 8
        stack.addArrangedSubview(langRow)
        stack.addArrangedSubview(separator())

        // 1. Save screenshots to
        stack.addArrangedSubview(NSTextField(labelWithString: l.t("save_to")))
        diskRadio.title = l.t("disk")
        clipRadio.title = l.t("clipboard")
        diskRadio.target = self; diskRadio.action = #selector(diskChanged)
        clipRadio.target = self; clipRadio.action = #selector(clipChanged)
        let targetRow = NSStackView(views: [diskRadio, NSTextField(labelWithString: l.t("or")), clipRadio])
        targetRow.orientation = .horizontal
        targetRow.spacing = 6
        stack.addArrangedSubview(targetRow)
        browseButton.title = l.t("browse")
        browseButton.target = self; browseButton.action = #selector(chooseDir)
        let folderRow = NSStackView(views: [field(folderField, width: 300), browseButton])
        folderRow.orientation = .horizontal
        folderRow.spacing = 8
        stack.addArrangedSubview(folderRow)
        stack.addArrangedSubview(separator())

        // 2. Resize window
        resizeCheck.title = l.t("resize")
        resizeCheck.target = self; resizeCheck.action = #selector(checkToggled)
        stack.addArrangedSubview(resizeCheck)
        stack.addArrangedSubview(desc(l.t("resize_desc")))
        let resizeRow = NSStackView(views: [field(resizeW), NSTextField(labelWithString: "x"), field(resizeH)])
        resizeRow.orientation = .horizontal
        resizeRow.spacing = 6
        stack.addArrangedSubview(resizeRow)
        stack.addArrangedSubview(separator())

        // 3. Custom Glass Color (disabled — Windows Aero only)
        aeroColorCheck.title = l.t("aero_color")
        aeroColorCheck.isEnabled = false
        stack.addArrangedSubview(aeroColorCheck)
        stack.addArrangedSubview(desc(l.t("aero_color_desc")))
        let colorRow = NSStackView(views: [NSTextField(labelWithString: l.t("color")), NSTextField(labelWithString: "#"), field(aeroColorHex, width: 60), aeroColorSwatch])
        colorRow.orientation = .horizontal
        colorRow.spacing = 6
        for v in colorRow.arrangedSubviews { (v as? NSControl)?.isEnabled = false }
        aeroColorSwatch.wantsLayer = true
        aeroColorSwatch.layer?.backgroundColor = NSColor.white.cgColor
        aeroColorSwatch.layer?.borderWidth = 1
        aeroColorSwatch.layer?.borderColor = NSColor.gray.cgColor
        aeroColorSwatch.translatesAutoresizingMaskIntoConstraints = false
        aeroColorSwatch.widthAnchor.constraint(equalToConstant: 48).isActive = true
        aeroColorSwatch.heightAnchor.constraint(equalToConstant: 18).isActive = true
        stack.addArrangedSubview(colorRow)
        stack.addArrangedSubview(separator())

        // 4. Capture mouse pointer
        mouseCheck.title = l.t("mouse")
        mouseCheck.target = self; mouseCheck.action = #selector(checkToggled)
        stack.addArrangedSubview(mouseCheck)
        stack.addArrangedSubview(desc(l.t("mouse_desc")))
        stack.addArrangedSubview(separator())

        // 5. Delay capture
        delayCheck.title = l.t("delay")
        delayCheck.target = self; delayCheck.action = #selector(checkToggled)
        stack.addArrangedSubview(delayCheck)
        stack.addArrangedSubview(desc(l.t("delay_desc")))
        let delayRow = NSStackView(views: [field(delayField, width: 40), NSTextField(labelWithString: l.t("sec"))])
        delayRow.orientation = .horizontal
        delayRow.spacing = 6
        stack.addArrangedSubview(delayRow)
        stack.addArrangedSubview(separator())

        // 6. Disable ClearType (disabled — Windows only)
        clearTypeCheck.title = l.t("clear_type")
        clearTypeCheck.isEnabled = false
        stack.addArrangedSubview(clearTypeCheck)
        stack.addArrangedSubview(desc(l.t("clear_type_desc")))
        stack.addArrangedSubview(separator())

        // 7. Disable window shadows
        shadowCheck.title = l.t("shadow")
        shadowCheck.target = self; shadowCheck.action = #selector(checkToggled)
        stack.addArrangedSubview(shadowCheck)
        stack.addArrangedSubview(desc(l.t("shadow_desc")))
        stack.addArrangedSubview(separator())

        // 8. Custom canvas size
        canvasCheck.title = l.t("canvas")
        canvasCheck.target = self; canvasCheck.action = #selector(checkToggled)
        stack.addArrangedSubview(canvasCheck)
        stack.addArrangedSubview(desc(l.t("canvas_desc")))
        let canvasRow = NSStackView(views: [field(canvasW), NSTextField(labelWithString: "x"), field(canvasH)])
        canvasRow.orientation = .horizontal
        canvasRow.spacing = 6
        stack.addArrangedSubview(canvasRow)
        stack.addArrangedSubview(separator())

        // 9. Custom keyboard shortcut
        stack.addArrangedSubview(NSTextField(labelWithString: l.t("hotkey")))
        hotkeyButton.target = self; hotkeyButton.action = #selector(hotkeyClicked)
        hotkeyButton.bezelStyle = .rounded
        hotkeyButton.widthAnchor.constraint(equalToConstant: 200).isActive = true
        stack.addArrangedSubview(hotkeyButton)
        stack.addArrangedSubview(separator())

        // 10. Crop mode
        stack.addArrangedSubview(NSTextField(labelWithString: l.t("crop_mode")))
        cropRemove.title = l.t("crop_remove")
        cropCenter.title = l.t("crop_center")
        cropRemove.target = self; cropRemove.action = #selector(cropChanged)
        cropCenter.target = self; cropCenter.action = #selector(cropChanged)
        let cropRow = NSStackView(views: [cropRemove, cropCenter])
        cropRow.orientation = .horizontal
        cropRow.spacing = 20
        stack.addArrangedSubview(cropRow)
        stack.addArrangedSubview(separator())

        // 11. Choose screenshots to save
        stack.addArrangedSubview(NSTextField(labelWithString: l.t("choose_save")))
        saveActiveDark.title = l.t("save_active_dark")
        saveActiveLight.title = l.t("save_active_light")
        saveActiveTransparent.title = l.t("save_active_transparent")
        saveMask.title = l.t("save_mask")
        saveInactiveDark.title = l.t("save_inactive_dark")
        saveInactiveLight.title = l.t("save_inactive_light")
        saveInactiveTransparent.title = l.t("save_inactive_transparent")
        // Disable Windows-only variants (no Aero afterglow / transparency on macOS).
        saveActiveLight.isEnabled = false
        saveActiveTransparent.isEnabled = false
        saveInactiveLight.isEnabled = false
        saveInactiveTransparent.isEnabled = false
        let grid = NSGridView(views: [
            [saveActiveDark, saveInactiveDark],
            [saveActiveLight, saveInactiveLight],
            [saveActiveTransparent, saveInactiveTransparent],
            [saveMask, NSView()],
        ])
        grid.columnSpacing = 16
        grid.rowSpacing = 6
        stack.addArrangedSubview(grid)
        stack.addArrangedSubview(separator())

        // 12. Save / Cancel
        let saveButton = NSButton(title: l.t("save"), target: self, action: #selector(saveClicked))
        let cancelButton = NSButton(title: l.t("cancel"), target: self, action: #selector(cancelClicked))
        saveButton.keyEquivalent = "\r"
        cancelButton.keyEquivalent = "\u{1b}"
        let actionRow = NSStackView(views: [saveButton, cancelButton])
        actionRow.orientation = .horizontal
        actionRow.spacing = 8
        actionRow.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(actionRow)

        // 窗口可自由缩放并记住大小；内容放入滚动视图，缩小时仍可滚动查看全部设置。
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        win.contentView = scroll

        scroll.documentView = stack
        let clip = scroll.contentView
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            stack.topAnchor.constraint(equalTo: clip.topAnchor),
            stack.widthAnchor.constraint(equalTo: clip.widthAnchor),
            actionRow.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
        ])
        return win
    }

    private func separator() -> NSView {
        let box = NSBox()
        box.boxType = .separator
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: 436).isActive = true
        return box
    }

    // MARK: - Load / save

    private func load() {
        diskRadio.state = s.saveToClipboard ? .off : .on
        clipRadio.state = s.saveToClipboard ? .on : .off
        folderField.stringValue = s.saveDirectory
        resizeCheck.state = s.resizeEnabled ? .on : .off
        resizeW.stringValue = String(s.resizeW)
        resizeH.stringValue = String(s.resizeH)
        mouseCheck.state = s.captureCursor ? .on : .off
        delayCheck.state = s.delayEnabled ? .on : .off
        delayField.stringValue = String(s.delaySeconds)
        shadowCheck.state = s.disableShadows ? .on : .off
        canvasCheck.state = s.canvasEnabled ? .on : .off
        canvasW.stringValue = String(s.canvasW)
        canvasH.stringValue = String(s.canvasH)
        cropRemove.state = s.keepCentered ? .off : .on
        cropCenter.state = s.keepCentered ? .on : .off
        saveActiveDark.state = s.saveActiveDark ? .on : .off
        saveInactiveDark.state = s.saveInactiveDark ? .on : .off
        saveMask.state = s.saveMask ? .on : .off
        hotkeyButton.title = s.hotkeyDisplay
        updateEnabledStates()
    }

    private func collect() {
        s.saveToClipboard = clipRadio.state == .on
        s.saveDirectory = folderField.stringValue
        s.resizeEnabled = resizeCheck.state == .on
        s.resizeW = Int(resizeW.stringValue) ?? 640
        s.resizeH = Int(resizeH.stringValue) ?? 480
        s.captureCursor = mouseCheck.state == .on
        s.delayEnabled = delayCheck.state == .on
        s.delaySeconds = min(max(Int(delayField.stringValue) ?? 3, 1), 10)
        s.disableShadows = shadowCheck.state == .on
        s.canvasEnabled = canvasCheck.state == .on
        s.canvasW = Int(canvasW.stringValue) ?? 1280
        s.canvasH = Int(canvasH.stringValue) ?? 720
        s.keepCentered = cropCenter.state == .on
        s.saveActiveDark = saveActiveDark.state == .on
        s.saveInactiveDark = saveInactiveDark.state == .on
        s.saveMask = saveMask.state == .on
    }

    private func updateEnabledStates() {
        folderField.isEnabled = !s.saveToClipboard
        browseButton.isEnabled = !s.saveToClipboard
    }

    // MARK: - Actions

    @objc private func languageChanged(_ sender: NSPopUpButton) {
        collect()
        if let raw = sender.selectedItem?.representedObject as? String, let lang = Lang(rawValue: raw) {
            L10n.shared.lang = lang
        }
        window?.orderOut(nil)
        window = nil
        show()
    }

    @objc private func diskChanged() {
        if diskRadio.state == .on { clipRadio.state = .off }
        folderField.isEnabled = true
        browseButton.isEnabled = true
    }

    @objc private func clipChanged() {
        if clipRadio.state == .on { diskRadio.state = .off }
        folderField.isEnabled = false
        browseButton.isEnabled = false
    }

    @objc private func checkToggled() {}

    @objc private func cropChanged() {}

    @objc private func chooseDir() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = l.t("browse")
        if panel.runModal() == .OK, let url = panel.url {
            folderField.stringValue = url.path
        }
    }

    @objc private func hotkeyClicked() {
        capturingHotkey = true
        hotkeyButton.title = "..."
        if hotkeyMonitor == nil {
            hotkeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self = self else { return event }
                if self.capturingHotkey {
                    // Ignore pure modifier key presses.
                    let modKeys: Set<UInt16> = [0x38, 0x3C, 0x3B, 0x3E, 0x3A, 0x3D, 0x37, 0x36, 0x3F]
                    if modKeys.contains(event.keyCode) { return nil }
                    var mods: UInt32 = 0
                    let flags = event.modifierFlags
                    if flags.contains(.control) { mods |= kModControl }
                    if flags.contains(.option) { mods |= kModOption }
                    if flags.contains(.shift) { mods |= kModShift }
                    if flags.contains(.command) { mods |= kModCmd }
                    if mods == 0 { return nil } // original requires at least one modifier
                    self.s.hotkeyKeyCode = UInt32(event.keyCode)
                    self.s.hotkeyModifiers = mods
                    self.capturingHotkey = false
                    self.hotkeyButton.title = self.s.hotkeyDisplay
                    return nil
                }
                return event
            }
        }
    }

    var onSettingsSaved: (() -> Void)?

    @objc private func saveClicked() {
        collect()
        onHotkeyChanged?()
        onSettingsSaved?()
        window?.orderOut(nil)
    }

    @objc private func cancelClicked() {
        capturingHotkey = false
        window?.orderOut(nil)
    }

    deinit {
        if let hotkeyMonitor { NSEvent.removeMonitor(hotkeyMonitor) }
    }
}

// MARK: - App delegate

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let hotkeys = HotkeyManager()
    let settingsWindow = SettingsWindowController()
    private var shouldQuit = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        let me = NSRunningApplication.current
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "local.turacyn.aeroshot")
            .filter { $0.processIdentifier != me.processIdentifier }
        if !others.isEmpty { shouldQuit = true }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if shouldQuit {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = L10n.shared.t("already_running")
            alert.informativeText = L10n.shared.t("press_hotkey")
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        NSApp.setActivationPolicy(.accessory)

        if let button = statusItem.button {
            var img = NSImage(named: "menubar")
            if img == nil {
                if #available(macOS 11.0, *) {
                    img = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "AeroShot")
                }
            }
            img?.isTemplate = true
            button.image = img
            button.toolTip = "AeroShot CRE for Mac"
        }
        rebuildMenu()

        hotkeys.onTrigger = { [weak self] in
            self?.captureForeground()
        }
        applyHotkey()

        settingsWindow.onHotkeyChanged = { [weak self] in self?.applyHotkey() }
        settingsWindow.onSettingsSaved = { [weak self] in self?.showLaunchNotification() }

        showLaunchNotification()

        if ProcessInfo.processInfo.environment["AEROSHOT_SELFTEST"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                self.injectHotkey()
            }
        }
        if ProcessInfo.processInfo.environment["AEROSHOT_OPEN_SETTINGS"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.openSettings()
            }
        }
    }

    private func injectHotkey() {
        NSLog("AeroShot: SELFTEST 注入快捷键")
        let s = Settings.shared
        var flags: CGEventFlags = []
        if s.hotkeyModifiers & UInt32(controlKey) != 0 { flags.insert(.maskControl) }
        if s.hotkeyModifiers & UInt32(optionKey) != 0 { flags.insert(.maskAlternate) }
        if s.hotkeyModifiers & UInt32(shiftKey) != 0 { flags.insert(.maskShift) }
        if s.hotkeyModifiers & UInt32(cmdKey) != 0 { flags.insert(.maskCommand) }
        let key = CGKeyCode(s.hotkeyKeyCode)
        let down = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true)!
        down.flags = flags
        down.post(tap: .cghidEventTap)
        let up = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false)!
        up.flags = flags
        up.post(tap: .cghidEventTap)
    }

    func applyHotkey() {
        let s = Settings.shared
        let ok = hotkeys.register(keyCode: s.hotkeyKeyCode, modifiers: s.hotkeyModifiers)
        if !ok {
            NSLog("AeroShot: 快捷键注册失败 \(s.hotkeyDisplay)")
        }
    }

    /// Faithful replica of the original tray balloon tip.
    private func showLaunchNotification() {
        let s = Settings.shared
        let location = s.saveToClipboard ? L10n.shared.t("clipboard_loc") : "\"\(s.saveDirectory)\""
        let title = String(format: L10n.shared.t("notify_title"), s.hotkeyDisplay)
        let body = String(format: L10n.shared.t("notify_body"), location)

        if #available(macOS 10.14, *) {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            let center = UNUserNotificationCenter.current()
            center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                if granted {
                    center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
                }
            }
        }
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        let dockItem = NSMenuItem(title: L10n.shared.t("capture_dock"), action: #selector(captureDock), keyEquivalent: "")
        dockItem.target = self
        menu.addItem(dockItem)
        let menubarItem = NSMenuItem(title: L10n.shared.t("capture_menubar"), action: #selector(captureMenubar), keyEquivalent: "")
        menubarItem.target = self
        menu.addItem(menubarItem)
        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: L10n.shared.t("settings") + "…", action: #selector(openSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: L10n.shared.t("exit"), action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        statusItem.menu = menu
    }

    // MARK: - Capture

    @objc func captureForeground() {
        NSLog("AeroShot: 热键触发，开始截取")
        let s = Settings.shared
        if s.delayEnabled && s.delaySeconds > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(s.delaySeconds)) { [weak self] in
                self?.captureNow()
            }
        } else {
            captureNow()
        }
    }

    @objc func captureDock() {
        captureSystemSurface(.dock)
    }

    @objc func captureMenubar() {
        captureSystemSurface(.menuBar)
    }

    private func captureSystemSurface(_ surface: CaptureEngine.SystemSurface) {
        guard let w = CaptureEngine.systemWindow(surface) else {
            flash(L10n.shared.t("no_window"))
            return
        }
        do {
            try performCapture(window: w)
        } catch {
            flash(L10n.shared.t("failed"))
        }
    }

    private func captureNow() {
        guard let w = CaptureEngine.frontmostWindow() else {
            flash(L10n.shared.t("no_window"))
            return
        }
        do {
            try performCapture(window: w)
        } catch {
            flash(L10n.shared.t("failed"))
        }
    }

    private func performCapture(window: CaptureEngine.WindowInfo) throws {
        let s = Settings.shared
        let title = CaptureEngine.sanitize(window.title ?? "AeroShot")
        let canvas: (w: Int, h: Int)? = s.canvasEnabled ? (w: s.canvasW, h: s.canvasH) : nil

        func process(_ image: CGImage) -> CGImage {
            var img = image
            if s.resizeEnabled {
                img = CaptureEngine.scaleTo(img, w: s.resizeW, h: s.resizeH)
            }
            return CaptureEngine.cropAndCanvas(img, keepCentered: s.keepCentered, canvas: canvas)
        }

        // System surfaces (Dock / menu bar) are always "active" and always want their real shape
        // (with framing), so we never strip shadows and never take an inactive variant.
        let withShadow = window.isSystemSurface ? true : !s.disableShadows
        guard let active = CaptureEngine.capture(window: window, shadow: withShadow, cursor: s.captureCursor) else {
            throw NSError(domain: "AeroShot", code: 1, userInfo: [NSLocalizedDescriptionKey: "截取失败"])
        }
        var final = process(active)

        var inactiveFinal: CGImage?
        if s.saveInactiveDark && !s.saveToClipboard && !window.isSystemSurface {
            // "Inactive, for dark backgrounds": the same window after its app loses focus
            // (greyed traffic lights / dimmed title bar), as the original does by foregrounding
            // an empty form for the second capture.
            if let inactive = captureInactive(window: window) {
                inactiveFinal = process(inactive)
            }
        }

        // macOS reports a smaller shadow for inactive windows, so the raw b1/b2 captures differ in
        // size and window position. Align the window rectangles and pad to a shared canvas so both
        // variants are pixel-identical in dimensions and layout.
        if let b2 = inactiveFinal {
            let (a, bb) = CaptureEngine.unify(final, b2)
            final = a
            inactiveFinal = bb
        }

        let needsDockMask = window.isDock

        if s.saveToClipboard {
            // The transparent Dock capture goes to the clipboard even if writing the extra mask
            // below fails. Dock captures always get a black mask, even in clipboard mode.
            CaptureEngine.toClipboard(final)
            if needsDockMask {
                let index = CaptureEngine.nextIndex(directory: s.saveDirectory, base: title, suffixes: ["_mask"])
                try CaptureEngine.savePNG(CaptureEngine.dockMask(final),
                                          to: CaptureEngine.url(directory: s.saveDirectory, base: title, suffix: "_mask", index: index))
            }
            flash(L10n.shared.t("copied"))
            return
        }

        // All saved variants share one index, like the original: Name_b1.png + Name_b2.png,
        // then Name 1_b1.png + Name 1_b2.png, ...
        let savesInactive = s.saveInactiveDark && !window.isSystemSurface
        let savesMask = s.saveMask || needsDockMask
        let suffixes = (s.saveActiveDark ? ["_b1"] : [])
            + (savesInactive ? ["_b2"] : [])
            + (savesMask ? ["_mask"] : [])
        var count = 0
        if !suffixes.isEmpty {
            let index = CaptureEngine.nextIndex(directory: s.saveDirectory, base: title, suffixes: suffixes)
            if s.saveActiveDark {
                try CaptureEngine.savePNG(final, to: CaptureEngine.url(directory: s.saveDirectory, base: title, suffix: "_b1", index: index))
                count += 1
            }
            if s.saveInactiveDark, let inactiveFinal {
                try CaptureEngine.savePNG(inactiveFinal, to: CaptureEngine.url(directory: s.saveDirectory, base: title, suffix: "_b2", index: index))
                count += 1
            }
            if savesMask {
                let maskImage = needsDockMask ? CaptureEngine.dockMask(final) : CaptureEngine.mask(final)
                try CaptureEngine.savePNG(maskImage, to: CaptureEngine.url(directory: s.saveDirectory, base: title, suffix: "_mask", index: index))
                count += 1
            }
        }
        flash(count > 0 ? "\(L10n.shared.t("saved")) \(count)" : L10n.shared.t("nothing"))
    }

    /// Capture the window in its inactive appearance: briefly deactivate the owning app by activating
    /// ourselves (we are an accessory app, so nothing appears), grab the window, then restore focus.
    private func captureInactive(window: CaptureEngine.WindowInfo) -> CGImage? {
        let s = Settings.shared
        let prev = NSWorkspace.shared.frontmostApplication
        let targetPID = window.ownerPID
        let needsDeactivate = prev?.processIdentifier == targetPID
        if needsDeactivate {
            NSApp.activate(ignoringOtherApps: true)
            Thread.sleep(forTimeInterval: 0.3)
        }
        defer {
            if needsDeactivate, let prev,
               prev.processIdentifier != NSRunningApplication.current.processIdentifier {
                prev.activate(options: [.activateIgnoringOtherApps])
            }
        }
        return CaptureEngine.capture(window: window, shadow: !s.disableShadows, cursor: s.captureCursor)
    }

    private func flash(_ text: String) {
        DispatchQueue.main.async {
            if let button = self.statusItem.button {
                button.title = "  \(text)"
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    button.title = ""
                }
            }
        }
    }

    // MARK: - Actions

    @objc func openSettings() {
        settingsWindow.show()
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
