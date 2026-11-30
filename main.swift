import Cocoa
import Carbon
import UserNotifications

enum ShortcutPreset: String, CaseIterable {
    case optionSpace = "Option + Space"
    case optionC = "Option + C"
    case cmdShiftV = "Command + Shift + V"
    case cmdOptionV = "Command + Option + V"
    
    var keyCode: UInt32 {
        switch self {
        case .optionSpace: return 49
        case .optionC: return 8
        case .cmdShiftV: return 9
        case .cmdOptionV: return 9
        }
    }
    
    var modifiers: UInt32 {
        switch self {
        case .optionSpace: return UInt32(optionKey)
        case .optionC: return UInt32(optionKey)
        case .cmdShiftV: return UInt32(cmdKey | shiftKey)
        case .cmdOptionV: return UInt32(cmdKey | optionKey)
        }
    }
    
    var displayString: String {
        switch self {
        case .optionSpace: return "⌥Space"
        case .optionC: return "⌥C"
        case .cmdShiftV: return "⌘⇧V"
        case .cmdOptionV: return "⌘⌥V"
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    var statusItem: NSStatusItem?
    var clipboardHistory: [String] = []
    let maxHistoryItems = 20
    var lastChangeCount = 0
    
    var activeShortcut: ShortcutPreset = .cmdShiftV
    var hotKeyRef: EventHotKeyRef?
    var eventHandlerRef: EventHandlerRef?
    
    var previouslyActiveApp: NSRunningApplication?
    var pinnedItems: [String] = []
    let phoneSync = PhoneSyncServer()
    
    var launchAtLoginEnabled: Bool {
        get {
            let fileManager = FileManager.default
            let launchFolder = fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
            let plistURL = launchFolder.appendingPathComponent("com.user.ClipboardManager.plist")
            return fileManager.fileExists(atPath: plistURL.path)
        }
        set {
            let fileManager = FileManager.default
            let launchFolder = fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
            let plistURL = launchFolder.appendingPathComponent("com.user.ClipboardManager.plist")
            
            if newValue {
                try? fileManager.createDirectory(at: launchFolder, withIntermediateDirectories: true, attributes: nil)
                
                guard let execPath = Bundle.main.executablePath else { return }
                
                let plistDict: [String: Any] = [
                    "Label": "com.user.ClipboardManager",
                    "ProgramArguments": [execPath],
                    "RunAtLoad": true
                ]
                
                let plistData = try? PropertyListSerialization.data(fromPropertyList: plistDict, format: .xml, options: 0)
                try? plistData?.write(to: plistURL)
            } else {
                try? fileManager.removeItem(at: plistURL)
            }
        }
    }
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Run as a background/agent app (no Dock icon)
        NSApp.setActivationPolicy(.accessory)
        
        // Setup status bar item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            // Use system symbol on macOS 11+; fallback to title otherwise
            if #available(macOS 11.0, *) {
                if let image = NSImage(systemSymbolName: "paperclip", accessibilityDescription: "Clipboard Manager") {
                    button.image = image
                } else {
                    button.title = "📋"
                }
            } else {
                button.title = "📋"
            }
        }
        
        // Load data
        loadHistory()
        loadPinnedItems()
        loadShortcutPreference()
        
        // Phone sync server (off by default)
        phoneSync.provideData = { [weak self] in
            (pinned: self?.pinnedItems ?? [], history: self?.clipboardHistory ?? [])
        }
        phoneSync.onPush = { [weak self] text in
            self?.receiveFromPhone(text)
        }
        setupNotifications()
        phoneSync.onStateChange = { [weak self] in self?.setupMenu() }
        
        // Initialize menu
        setupMenu()
        
        // Initialize global hotkey handler
        setupEventHandler()
        updateShortcut(activeShortcut)
        
        // Start clipboard polling (0.5s interval)
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.checkClipboard()
        }
    }
    
    func loadHistory() {
        if let saved = UserDefaults.standard.stringArray(forKey: "clipboardHistory") {
            clipboardHistory = saved
        }
    }
    
    func saveHistory() {
        UserDefaults.standard.set(clipboardHistory, forKey: "clipboardHistory")
    }
    
    func loadPinnedItems() {
        if let saved = UserDefaults.standard.stringArray(forKey: "pinnedItems") {
            pinnedItems = saved
        }
    }
    
    func savePinnedItems() {
        UserDefaults.standard.set(pinnedItems, forKey: "pinnedItems")
    }
    
    func togglePinItem(_ text: String) {
        if let index = pinnedItems.firstIndex(of: text) {
            pinnedItems.remove(at: index)
            
            if let histIndex = clipboardHistory.firstIndex(of: text) {
                clipboardHistory.remove(at: histIndex)
            }
            clipboardHistory.insert(text, at: 0)
            if clipboardHistory.count > maxHistoryItems {
                clipboardHistory.removeLast()
            }
            
            savePinnedItems()
            saveHistory()
            setupMenu()
        } else {
            if pinnedItems.count >= 5 {
                NSSound.beep()
            } else {
                pinnedItems.append(text)
                if let histIndex = clipboardHistory.firstIndex(of: text) {
                    clipboardHistory.remove(at: histIndex)
                }
                savePinnedItems()
                saveHistory()
                setupMenu()
            }
        }
    }
    
    func loadShortcutPreference() {
        if let savedRaw = UserDefaults.standard.string(forKey: "selectedShortcut"),
           let preset = ShortcutPreset(rawValue: savedRaw) {
            activeShortcut = preset
        }
    }
    
    func setupMenu() {
        let menu = NSMenu()
        menu.delegate = self
        
        // Header
        let header = NSMenuItem(title: "Clipboard Manager", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        
        // Help tip
        let tipItem = NSMenuItem(title: "Hold ⌥ Option + Click to Pin/Unpin", action: nil, keyEquivalent: "")
        tipItem.isEnabled = false
        tipItem.attributedTitle = NSAttributedString(string: "Hold ⌥ Option + Click to Pin/Unpin", attributes: [
            .font: NSFont.systemFont(ofSize: 10),
            .foregroundColor: NSColor.secondaryLabelColor
        ])
        menu.addItem(tipItem)
        menu.addItem(NSMenuItem.separator())
        
        // Pinned Items Section
        if !pinnedItems.isEmpty {
            let pinnedHeader = NSMenuItem(title: "Pinned Items", action: nil, keyEquivalent: "")
            pinnedHeader.isEnabled = false
            pinnedHeader.attributedTitle = NSAttributedString(string: "📌 PINNED", attributes: [
                .font: NSFont.boldSystemFont(ofSize: 10),
                .foregroundColor: NSColor.secondaryLabelColor
            ])
            menu.addItem(pinnedHeader)
            
            for item in pinnedItems {
                let singleLineText = item.replacingOccurrences(of: "\n", with: " ")
                let displayTitle = singleLineText.count > 45 ? String(singleLineText.prefix(42)) + "..." : singleLineText
                
                let menuItem = NSMenuItem(title: "📌 " + displayTitle, action: #selector(copyItem(_:)), keyEquivalent: "")
                menuItem.representedObject = item
                menuItem.target = self
                menuItem.toolTip = item
                menu.addItem(menuItem)
            }
            menu.addItem(NSMenuItem.separator())
        }
        
        // Clipboard History Items
        if clipboardHistory.isEmpty {
            let emptyItem = NSMenuItem(title: "No copied text", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            for (index, item) in clipboardHistory.enumerated() {
                // Prettify by replacing newlines with spaces for single-line menu items
                let singleLineText = item.replacingOccurrences(of: "\n", with: " ")
                
                // Truncate display title
                let displayTitle = singleLineText.count > 45 ? String(singleLineText.prefix(42)) + "..." : singleLineText
                
                // Shortcut key equivalent (1 to 9 for keyboard navigation)
                var keyEq = ""
                if index < 9 {
                    keyEq = "\(index + 1)"
                }
                
                let menuItem = NSMenuItem(title: displayTitle, action: #selector(copyItem(_:)), keyEquivalent: keyEq)
                menuItem.keyEquivalentModifierMask = []
                menuItem.representedObject = item
                menuItem.target = self
                menuItem.toolTip = item // Hover to see full multiline content
                menu.addItem(menuItem)
            }
        }
        
        menu.addItem(NSMenuItem.separator())
        
        // Global Shortcuts submenu
        let shortcutsMenu = NSMenu()
        for preset in ShortcutPreset.allCases {
            let item = NSMenuItem(title: "\(preset.rawValue) (\(preset.displayString))", action: #selector(selectShortcutPreset(_:)), keyEquivalent: "")
            item.representedObject = preset.rawValue
            item.target = self
            if preset == activeShortcut {
                item.state = .on
            }
            shortcutsMenu.addItem(item)
        }
        
        let shortcutParent = NSMenuItem(title: "Global Shortcut", action: nil, keyEquivalent: "")
        shortcutParent.submenu = shortcutsMenu
        menu.addItem(shortcutParent)
        
        // Launch at Login checkbox
        let launchItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin(_:)), keyEquivalent: "")
        launchItem.target = self
        launchItem.state = launchAtLoginEnabled ? .on : .off
        menu.addItem(launchItem)
        
        // Phone Sync
        let syncItem = NSMenuItem(title: "Phone Sync (same Wi‑Fi)", action: #selector(togglePhoneSync), keyEquivalent: "")
        syncItem.target = self
        syncItem.state = phoneSync.isRunning ? .on : .off
        menu.addItem(syncItem)
        if phoneSync.isRunning {
            let qrItem = NSMenuItem(title: "   Show QR / PIN…", action: #selector(showPhoneSyncInfo), keyEquivalent: "")
            qrItem.target = self
            menu.addItem(qrItem)
        }
        
        
        menu.addItem(NSMenuItem.separator())
        
        // Actions
        let clearItem = NSMenuItem(title: "Clear History", action: #selector(clearHistory), keyEquivalent: "")
        clearItem.target = self
        menu.addItem(clearItem)
        
        let quitItem = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)
        
        statusItem?.menu = menu
    }
    
    // MARK: Phone → Mac notifications
    
    func setupNotifications() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let copy = UNNotificationAction(identifier: "COPY", title: "Copy", options: [])
        let category = UNNotificationCategory(identifier: "PHONE_TEXT", actions: [copy],
                                              intentIdentifiers: [], options: [])
        center.setNotificationCategories([category])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
    
    func receiveFromPhone(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        // Add to history (unless pinned) without touching the system clipboard
        if !pinnedItems.contains(trimmed) {
            if let index = clipboardHistory.firstIndex(of: trimmed) {
                clipboardHistory.remove(at: index)
            }
            clipboardHistory.insert(trimmed, at: 0)
            if clipboardHistory.count > maxHistoryItems { clipboardHistory.removeLast() }
            saveHistory()
            setupMenu()
        }
        
        let content = UNMutableNotificationContent()
        content.title = "Text from phone"
        content.body = trimmed.count > 200 ? String(trimmed.prefix(200)) + "…" : trimmed
        content.sound = .default
        content.categoryIdentifier = "PHONE_TEXT"
        content.userInfo = ["text": trimmed]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        // "Copy" button or clicking the notification itself
        if response.actionIdentifier == "COPY" || response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let text = response.notification.request.content.userInfo["text"] as? String {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            lastChangeCount = pasteboard.changeCount
        }
        completionHandler()
    }
    
    @objc func togglePhoneSync() {
        if phoneSync.isRunning {
            phoneSync.stop()
        } else {
            phoneSync.start()
            // Give the listener a moment to become ready, then show connection info
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                if self?.phoneSync.isRunning == true { self?.showPhoneSyncInfo() }
            }
        }
        setupMenu()
    }
    
    @objc func showPhoneSyncInfo() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Phone Sync"
        if let url = phoneSync.url {
            alert.informativeText = "Scan the QR code with the Clip Sync app (or your phone camera) on the same Wi‑Fi.\n\n\(url)\nPIN: \(phoneSync.pin)\n\nSync stops when you turn it off or quit the app."
            if let img = PhoneSyncServer.qrImage(for: "\(url)/?pin=\(phoneSync.pin)") {
                let view = NSImageView(frame: NSRect(x: 0, y: 0, width: 220, height: 220))
                view.image = img
                alert.accessoryView = view
            }
        } else {
            alert.informativeText = "Could not determine a Wi‑Fi address. Make sure you're connected to a network."
        }
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
    
    @objc func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        launchAtLoginEnabled.toggle()
        setupMenu()
    }
    
    
    @objc func copyItem(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        
        // If Option key is pressed, toggle pin status
        if NSEvent.modifierFlags.contains(.option) {
            togglePinItem(text)
            return
        }
        
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        
        // Update change count so we ignore our own write
        lastChangeCount = pasteboard.changeCount
        
        // Restore focus to previously active app
        if let prevApp = previouslyActiveApp {
            prevApp.activate(options: .activateIgnoringOtherApps)
            previouslyActiveApp = nil
        }
    }
    
    @objc func clearHistory() {
        clipboardHistory.removeAll()
        saveHistory()
        setupMenu()
    }
    
    @objc func selectShortcutPreset(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let preset = ShortcutPreset(rawValue: rawValue) else { return }
        
        updateShortcut(preset)
        setupMenu()
    }
    
    func captureActiveApp() {
        if let currentApp = NSWorkspace.shared.frontmostApplication,
           currentApp.bundleIdentifier != Bundle.main.bundleIdentifier {
            previouslyActiveApp = currentApp
        }
    }
    
    func menuWillOpen(_ menu: NSMenu) {
        captureActiveApp()
    }
    
    func toggleMenu() {
        captureActiveApp()
        NSApplication.shared.activate(ignoringOtherApps: true)
        setupMenu() // Ensure current items are loaded
        
        let mouseLocation = NSEvent.mouseLocation
        if let menu = statusItem?.menu {
            menu.popUp(positioning: nil, at: mouseLocation, in: nil)
        }
    }
    
    func checkClipboard() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        
        if let newString = pasteboard.string(forType: .string) {
            let trimmed = newString.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            
            // If the item is already pinned, copying it again shouldn't duplicate it in history
            if pinnedItems.contains(trimmed) {
                return
            }
            
            // Avoid duplicate items, move existing to top
            if let index = clipboardHistory.firstIndex(of: trimmed) {
                clipboardHistory.remove(at: index)
            }
            
            clipboardHistory.insert(trimmed, at: 0)
            if clipboardHistory.count > maxHistoryItems {
                clipboardHistory.removeLast()
            }
            
            saveHistory()
            setupMenu()
        }
    }
    
    func setupEventHandler() {
        let hotKeyHandler: EventHandlerUPP = { (nextHandler, theEvent, userData) -> OSStatus in
            DispatchQueue.main.async {
                if let delegate = NSApplication.shared.delegate as? AppDelegate {
                    delegate.toggleMenu()
                }
            }
            return noErr
        }
        
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            hotKeyHandler,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
        
        if status != noErr {
            print("Failed to install global hotkey handler: \(status)")
        }
    }
    
    func updateShortcut(_ preset: ShortcutPreset) {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        
        activeShortcut = preset
        UserDefaults.standard.set(preset.rawValue, forKey: "selectedShortcut")
        
        let hotKeyID = EventHotKeyID(signature: OSType(0x636c7031), id: 1)
        let status = RegisterEventHotKey(
            preset.keyCode,
            preset.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        
        if status != noErr {
            print("Failed to register hotkey for \(preset.rawValue): \(status)")
        }
    }
}

// Entrypoint
let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
