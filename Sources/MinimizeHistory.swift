import Cocoa

/// One subscription per regular application. The callback records only window identity.
final class MinimizeHistory: NSObject {
    private final class Subscription {
        let process: NSRunningApplication
        let observer: AXObserver
        var ranks: [AXUIElement: UInt64] = [:]
        weak var history: MinimizeHistory?

        init?(process: NSRunningApplication, history: MinimizeHistory) {
            self.process = process
            self.history = history
            var created: AXObserver?
            let status = AXObserverCreate(process.processIdentifier, { _, window, notification, context in
                guard let context else { return }
                let entry = Unmanaged<Subscription>.fromOpaque(context).takeUnretainedValue()
                if notification as String == kAXWindowMiniaturizedNotification {
                    guard let history = entry.history else { return }
                    history.sequence += 1
                    entry.ranks[window] = history.sequence
                    // Some apps omit restore notifications when closing minimized windows.
                    if entry.ranks.count > 256, let oldest = entry.ranks.min(by: { $0.value < $1.value }) {
                        entry.ranks.removeValue(forKey: oldest.key)
                    }
                } else {
                    entry.ranks.removeValue(forKey: window)
                }
            }, &created)
            guard status == .success, let created else { return nil }
            observer = created
            let app = AXUIElementCreateApplication(process.processIdentifier)
            let context = Unmanaged.passUnretained(self).toOpaque()
            guard AXObserverAddNotification(observer, app, kAXWindowMiniaturizedNotification as CFString,
                                            context) == .success else { return nil }
            AXObserverAddNotification(observer, app, kAXWindowDeminiaturizedNotification as CFString, context)
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }

        deinit {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
    }

    private var attempted: Set<NSRunningApplication> = []
    private var subscriptions: [pid_t: Subscription] = [:]
    private var sequence: UInt64 = 0
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        let workspace = NSWorkspace.shared
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.notificationCenter.addObserver(self, selector: #selector(appAvailable(_:)), name: name, object: nil)
        }
        workspace.notificationCenter.addObserver(self, selector: #selector(appTerminated(_:)),
                                                  name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        workspace.runningApplications.forEach(subscribe)
    }

    func stop() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        attempted.removeAll()
        subscriptions.removeAll()
        started = false
    }

    @objc private func appAvailable(_ notice: Notification) {
        if let app = notice.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            subscribe(app)
        }
    }

    private func subscribe(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular, app.isFinishedLaunching, !app.isTerminated,
              app.processIdentifier > 0, attempted.insert(app).inserted else { return }
        subscriptions[app.processIdentifier] = Subscription(process: app, history: self)
    }

    @objc private func appTerminated(_ notice: Notification) {
        guard let app = notice.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        attempted.remove(app)
        if subscriptions[app.processIdentifier]?.process == app {
            subscriptions.removeValue(forKey: app.processIdentifier)
        }
    }

    func rank(of window: AXUIElement, in pid: pid_t) -> UInt64 {
        subscriptions[pid]?.ranks[window] ?? 0
    }
}
