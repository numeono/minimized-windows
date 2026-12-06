import Cocoa
import ServiceManagement
import Sparkle

// MARK: - App Delegate

class AppDelegate: NSObject, NSApplicationDelegate {
    private var pendingLoginMessage: String?
    private var loginAlert: NSAlert?
    private let updates = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    private var accessAlert: NSAlert?
    private var enabledAlert: NSAlert?
    private let enabledNoticeKey = "hasAcknowledgedMenuBarSetup"
    private var returningFromAccessSettings = false
    private var alertHasAccessibility: Bool?
    private let minimizeHistory = MinimizeHistory()
    private let gesture = MenuBarGesture()
    private let windowPicker = WindowPicker()
    private var pendingPicker: UUID?
    private var windowScan: Task<[WindowInfo], Never>?
    private var updateSessionObserver: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ notification: Notification) {
        gesture.onOpen = { [weak self] point in await self?.showWindowMenu(at: point) }
        gesture.onHeldRelease = { [weak self] in
            self?.pendingPicker = nil
            return self?.windowPicker.releaseHeldGesture() ?? false
        }
        registerLoginItem()
        if pendingLoginMessage != nil {
            updateSessionObserver = updates.updater.observe(\.sessionInProgress, options: [.new]) { [weak self] _, change in
                if change.newValue == false {
                    DispatchQueue.main.async { self?.showLoginNoticeIfReady() }
                }
            }
        }
        updates.startUpdater()
        if updates.updater.automaticallyChecksForUpdates {
            updates.updater.checkForUpdatesInBackground()
        }

        updateGestureAvailability()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        gesture.refreshTriggerRegions()
    }

    func applicationWillTerminate(_ notification: Notification) {
        gesture.stop()
        minimizeHistory.stop()
        windowPicker.dismiss()
        updateSessionObserver?.invalidate()
    }

    @objc private func updateGestureAvailability() {
        let trusted = AXIsProcessTrusted()
        if trusted && gesture.start() {
            minimizeHistory.start()
            accessAlert?.window.orderOut(nil)
            accessAlert = nil
            alertHasAccessibility = nil
            showEnabledNoticeIfNeeded()
            showLoginNoticeIfReady()
        } else {
            gesture.stop()
            minimizeHistory.stop()
            windowPicker.dismiss()
            enabledAlert?.window.orderOut(nil)
            enabledAlert = nil
            showAccessSetup(trusted: trusted)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard returningFromAccessSettings else { return }
        returningFromAccessSettings = false
        if accessAlert != nil { updateGestureAvailability() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Sparkle also brings an existing download/install window back to the front.
        pendingPicker = nil
        windowPicker.dismiss()
        updateGestureAvailability()
        updates.checkForUpdates(nil)
        return false
    }

    private func showEnabledNoticeIfNeeded() {
        guard enabledAlert == nil, !UserDefaults.standard.bool(forKey: enabledNoticeKey) else { return }
        let alert = makeEnabledAlert()
        alert.buttons[0].target = self
        alert.buttons[0].action = #selector(dismissEnabledNotice)
        enabledAlert = alert
        alert.window.center()
        NSApp.activate(ignoringOtherApps: true)
        alert.window.makeKeyAndOrderFront(nil)
    }

    @objc private func dismissEnabledNotice() {
        enabledAlert?.window.orderOut(nil)
        enabledAlert = nil
        UserDefaults.standard.set(true, forKey: enabledNoticeKey)
        showLoginNoticeIfReady()
    }

    private func showAccessSetup(trusted: Bool) {
        guard accessAlert == nil || alertHasAccessibility != trusted else { return }
        accessAlert?.window.orderOut(nil)
        let alert = makeAccessSetupAlert(trusted: trusted)
        let settings = alert.buttons[0]
        settings.target = self
        settings.action = #selector(openAccessibilitySettings)
        let retry = alert.buttons[1]
        retry.target = self
        retry.action = #selector(updateGestureAvailability)
        let quit = alert.buttons[2]
        quit.target = NSApp
        quit.action = #selector(NSApplication.terminate(_:))
        accessAlert = alert
        alertHasAccessibility = trusted
        alert.window.center()
        NSApp.activate(ignoringOtherApps: true)
        alert.window.makeKeyAndOrderFront(nil)
    }

    @objc private func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        returningFromAccessSettings = NSWorkspace.shared.open(url)
    }

    @MainActor private func showWindowMenu(at point: CGPoint) async {
        guard AXIsProcessTrusted() else {
            updateGestureAvailability()
            return
        }
        // Keep the event tap responsive to a second click while other apps answer AX requests.
        let request = UUID()
        pendingPicker = request
        var windows = await scanWindows()
        guard pendingPicker == request else { return }
        pendingPicker = nil
        for i in windows.indices {
            windows[i].minimizeSequence = minimizeHistory.rank(of: windows[i].axWindow, in: windows[i].pid)
        }
        let screens = NSScreen.screens
        guard let primary = screens.first, let screen = screens.first(where: {
            CGRect(x: $0.frame.minX, y: primary.frame.maxY - $0.frame.maxY,
                   width: $0.frame.width, height: $0.frame.height).contains(point)
        }) else { return }
        windowPicker.show(windows: windows, on: screen) { [weak self] info in
            self?.restoreWindow(info)
        }
        showLoginNoticeIfReady()
    }

    @MainActor private func scanWindows() async -> [WindowInfo] {
        // A canceled hold followed by another click can share an in-flight scan.
        if let windowScan { return await windowScan.value }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
        let scan = Task.detached(priority: .userInitiated) { await getMinimizedWindows(in: apps) }
        windowScan = scan
        let windows = await scan.value
        windowScan = nil
        return windows
    }

    private func restoreWindow(_ info: WindowInfo) {
        guard AXUIElementSetAttributeValue(info.axWindow, kAXMinimizedAttribute as CFString, false as CFTypeRef) == .success else { return }
        AXUIElementPerformAction(info.axWindow, kAXRaiseAction as CFString)
        NSRunningApplication(processIdentifier: info.pid)?.activate()
    }

    private func registerLoginItem() {
        if #available(macOS 13.0, *) {
            let service = SMAppService.mainApp
            if service.status == .enabled { return }
            if service.status != .requiresApproval {
                do {
                    try service.register()
                } catch {
                    // Read the final status too: registration may require approval.
                    if service.status != .enabled && service.status != .requiresApproval {
                        pendingLoginMessage = "Minimized Windows could not enable launch at login. Keep the app in Applications, then add or enable it in System Settings → General → Login Items."
                        return
                    }
                }
            }
            switch service.status {
            case .enabled: break
            case .requiresApproval:
                pendingLoginMessage = "Enable Minimized Windows in System Settings → General → Login Items so it opens automatically when you log in."
            default:
                pendingLoginMessage = "Launch at login is not enabled yet. Add or enable Minimized Windows in System Settings → General → Login Items."
            }
        } else {
            // SMLoginItemSetEnabled requires a bundled helper, not the main app.
            pendingLoginMessage = "On macOS 12, add Minimized Windows in System Preferences → Users & Groups → Login Items to open it automatically when you log in."
        }
    }

    private func showLoginNoticeIfReady() {
        guard pendingLoginMessage != nil || loginAlert != nil else { return }
        if #available(macOS 13.0, *), SMAppService.mainApp.status == .enabled {
            pendingLoginMessage = nil
            updateSessionObserver = nil
            loginAlert?.window.orderOut(nil)
            loginAlert = nil
            return
        }
        guard let message = pendingLoginMessage, loginAlert == nil, accessAlert == nil,
              enabledAlert == nil, !updates.updater.sessionInProgress, windowPicker.menu == nil else { return }
        pendingLoginMessage = nil
        updateSessionObserver = nil
        let alert = makeLoginAlert(message: message)
        alert.buttons[0].target = self
        alert.buttons[0].action = #selector(openLoginSettings)
        alert.buttons[1].target = self
        alert.buttons[1].action = #selector(dismissLoginNotice)
        loginAlert = alert
        alert.window.center()
        NSApp.activate(ignoringOtherApps: true)
        alert.window.makeKeyAndOrderFront(nil)
    }

    @objc private func openLoginSettings() {
        if #available(macOS 13.0, *) {
            SMAppService.openSystemSettingsLoginItems()
            dismissLoginNotice()
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Preferences.app"))
        }
    }

    @objc private func dismissLoginNotice() {
        loginAlert?.window.orderOut(nil)
        loginAlert = nil
    }

}

// MARK: - Window Info

struct WindowInfo {
    let pid: pid_t
    let applicationID: String
    let applicationName: String
    var minimizeSequence: UInt64
    let axWindow: AXUIElement
    let title: String
    let appIcon: NSImage?
}

// MARK: - Window detection
private func minimizedWindows(of app: AXUIElement) -> [AXUIElement] {
    var value: CFTypeRef?
    if AXUIElementCopyAttributeValue(app, "AXMinimizedWindows" as CFString, &value) == .success,
       let minimized = value as? [AXUIElement] {
        return minimized
    }

    // Apps without the dedicated list expose the minimized flag on individual windows.
    guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
          let windows = value as? [AXUIElement] else { return [] }
    return windows.filter { window in
        var flag: CFTypeRef?
        return AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &flag) == .success
            && (flag as? Bool) == true
    }
}

// Query distinct processes concurrently. Each process still receives one scan per open.
private func getMinimizedWindows(in apps: [NSRunningApplication]) async -> [WindowInfo] {
    await withTaskGroup(of: [WindowInfo].self) { group in
        var remaining = apps.makeIterator()
        for _ in 0..<min(3, apps.count) {
            if let app = remaining.next() { group.addTask { windowRows(for: app) } }
        }
        var windows: [WindowInfo] = []
        while let rows = await group.next() {
            windows.append(contentsOf: rows)
            if let app = remaining.next() { group.addTask { windowRows(for: app) } }
        }
        return windows
    }
}

private func windowRows(for app: NSRunningApplication) -> [WindowInfo] {
    let windows = minimizedWindows(of: AXUIElementCreateApplication(app.processIdentifier))
    guard !windows.isEmpty else { return [] }
    let icon = app.icon
    let name = app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? "Unknown app"
    let id = app.bundleIdentifier ?? app.bundleURL?.path ?? "pid-\(app.processIdentifier)"
    return windows.map { window in
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &value)
        let title = (value as? String) ?? ""
        return WindowInfo(pid: app.processIdentifier, applicationID: id, applicationName: name,
                          minimizeSequence: 0, axWindow: window,
                          title: title.isEmpty ? name : title, appIcon: icon)
    }
}

/// NSAlert normally lays out during modal presentation. This setup window is
/// modeless so it can close when permission changes, so layout must be explicit.
func makeAccessSetupAlert(trusted: Bool) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = trusted ? "Menu-bar access could not start" : "Allow Accessibility access"
    alert.informativeText = trusted
        ? "Minimized Windows cannot listen for menu-bar clicks yet. Choose Try Again. If this continues, quit and reopen the app."
        : "Open System Settings → Privacy & Security → Accessibility and enable Minimized Windows. If it already appears enabled after an update, remove the old entry and add the copy in Applications. Return here to check access."
    alert.showsHelp = false
    alert.showsSuppressionButton = false
    alert.addButton(withTitle: "Open Accessibility Settings")
    alert.addButton(withTitle: "Try Again")
    alert.addButton(withTitle: "Quit")
    alert.layout()
    return alert
}

func makeEnabledAlert() -> NSAlert {
    let alert = NSAlert()
    alert.messageText = "Successfully enabled"
    alert.informativeText = "Right-click or Control-click in the middle of the menu bar to see your minimized windows. Click a window in the list to restore it."
    alert.showsHelp = false
    alert.showsSuppressionButton = false
    alert.addButton(withTitle: "Got it")
    alert.layout()
    return alert
}

func makeLoginAlert(message: String) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = "Enable launch at login"
    alert.informativeText = message
    alert.showsHelp = false
    alert.showsSuppressionButton = false
    alert.addButton(withTitle: "Open Login Items")
    alert.addButton(withTitle: "Later")
    alert.layout()
    return alert
}
