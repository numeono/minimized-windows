import Cocoa

func shortenedWindowTitle(_ title: String) -> String {
    guard title.count > 42 else { return title }
    return String(title.prefix(41)) + "…"
}

/// The native disabled title is very faint over dark menu material. A label
/// keeps the heading noninteractive while following the system's primary text color.
private final class AppHeadingView: NSView {
    init(name: String) {
        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        label.textColor = .labelColor
        label.sizeToFit()
        let inset: CGFloat = 14
        super.init(frame: NSRect(x: 0, y: 0, width: label.frame.width + 2 * inset,
                                 height: label.frame.height + 8))
        label.setFrameOrigin(NSPoint(x: inset, y: 4))
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// AppKit supplies the menu material, corner treatment, typography, and tracking.
final class WindowPicker: NSObject {
    private(set) var menu: NSMenu?
    private var selection: ((WindowInfo) -> Void)?

    func show(windows: [WindowInfo], on screen: NSScreen, selection: @escaping (WindowInfo) -> Void) {
        dismiss()
        self.selection = selection
        let menu = makeMenu(windows: windows)
        self.menu = menu
        menu.popUp(positioning: nil, at: menuOrigin(size: menu.size, screen: screen), in: nil)
        self.menu = nil
        self.selection = nil
    }

    func makeMenu(windows: [WindowInfo]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.minimumWidth = 360
        if windows.isEmpty {
            let item = NSMenuItem(title: "No minimized windows", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        let groups = Dictionary(grouping: windows, by: \.applicationID)
        let orderedGroups = groups.values.sorted { lhs, rhs in
            let order = lhs[0].applicationName.localizedStandardCompare(rhs[0].applicationName)
            return order == .orderedSame ? lhs[0].applicationID < rhs[0].applicationID : order == .orderedAscending
        }
        for group in orderedGroups {
            let name = group[0].applicationName
            let header: NSMenuItem
            if #available(macOS 14, *) {
                header = .sectionHeader(title: name)
            } else {
                header = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            }
            header.view = AppHeadingView(name: name)
            header.isEnabled = false
            menu.addItem(header)
            let ordered = group.sorted {
                if $0.minimizeSequence != $1.minimizeSequence { return $0.minimizeSequence > $1.minimizeSequence }
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
            for window in ordered {
                let item = NSMenuItem(title: shortenedWindowTitle(window.title),
                                      action: #selector(chooseWindow(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = window
                item.toolTip = window.title
                let icon = (window.appIcon ?? NSImage(named: NSImage.applicationIconName))?.copy() as? NSImage
                icon?.size = NSSize(width: 16, height: 16)
                item.image = icon
                if #available(macOS 27.0, *) {
                    item.preferredImageVisibility = .visible
                }
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        return menu
    }

    func menuOrigin(size: NSSize, screen: NSScreen) -> NSPoint {
        // Allow for the inset between the native menu content and its glass border.
        NSPoint(x: screen.frame.midX - size.width / 2,
                y: screen.frame.maxY - menuBarHeight(screen) - 8)
    }

    @objc private func chooseWindow(_ sender: NSMenuItem) {
        guard let window = sender.representedObject as? WindowInfo else { return }
        selection?(window)
    }

    @discardableResult
    func releaseHeldGesture() -> Bool {
        guard let menu else { return false }
        guard let item = menu.highlightedItem, item.isEnabled, item.action != nil else {
            menu.cancelTracking()
            return true
        }
        // Return confirms the current highlight inside AppKit's tracking loop.
        // AppKit draws its selection feedback and dispatches the action once.
        if let confirm = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: 0, context: nil, characters: "\r",
                                          charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) {
            NSApp.postEvent(confirm, atStart: true)
        } else {
            menu.cancelTracking()
        }
        return true
    }

    func dismiss() { menu?.cancelTracking() }
}
