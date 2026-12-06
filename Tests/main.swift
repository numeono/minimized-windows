import Cocoa

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let screen = NSScreen.screens.first!
let picker = WindowPicker()
let fixture = WindowInfo(pid: getpid(), applicationID: "notes", applicationName: "Notes", minimizeSequence: 2,
    axWindow: AXUIElementCreateApplication(getpid()),
    title: "Design notes — macOS menu appearance and window selection behavior",
    appIcon: NSWorkspace.shared.icon(forFile: "/System/Applications/TextEdit.app"))
let menu = picker.makeMenu(windows: [fixture])
assert(menu.items.count == 4)
assert(menu.items[0].title == "Notes" && !menu.items[0].isEnabled)
let headingView = menu.items[0].view!
let headingLabel = headingView.subviews.compactMap { $0 as? NSTextField }.first!
assert(headingLabel.stringValue == "Notes" && headingLabel.textColor == .labelColor)
assert(headingView.hitTest(.zero) == nil)
assert(menu.items[1].image?.size == NSSize(width: 16, height: 16))
assert(menu.items[1].title == String(fixture.title.prefix(41)) + "…")
assert(menu.items[1].toolTip == fixture.title)
assert(menu.items[2].isSeparatorItem)
assert(menu.items[3].title == "Quit")
assert(menu.size.width >= 360)
if #available(macOS 14, *) { assert(menu.items[0].isSectionHeader) }
if #available(macOS 27, *) { assert(menu.items[1].preferredImageVisibility == .visible) }
func row(_ app: String, _ title: String, _ rank: UInt64) -> WindowInfo {
    WindowInfo(pid: getpid(), applicationID: app, applicationName: app, minimizeSequence: rank,
               axWindow: fixture.axWindow, title: title, appIcon: nil)
}
let grouped = picker.makeMenu(windows: [row("TextEdit", "A", 6), row("Notes", "A", 0),
                                        row("Notes", "Z", 8), row("TextEdit", "B", 7), row("Notes", "B", 0)])
assert(grouped.items.map(\.title) == ["Notes", "Z", "A", "B", "TextEdit", "B", "A", "", "Quit"])
let click = NSPoint(x: screen.frame.midX + 50, y: screen.frame.maxY - 10)
let origin = picker.menuOrigin(size: menu.size, screen: screen)
assert(abs(origin.x + menu.size.width / 2 - screen.frame.midX) < 0.1)
let barBottom = screen.frame.maxY - menuBarHeight(screen)
assert(origin.y == barBottom - 8)
let emptyMenu = picker.makeMenu(windows: [])
assert(emptyMenu.items[0].title == "No minimized windows")
assert(!emptyMenu.items[0].isEnabled)

var interaction = MenuBarInteraction()
for type in [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
    assert(interaction.handle(type, eligible: true) == .pass)
}
assert(interaction.handle(.rightMouseDown) == .pass)
assert(interaction.handle(.rightMouseDown, eligible: true) == .consume)
assert(interaction.handle(.rightMouseUp) == .open)
assert(interaction.handle(.rightMouseUp) == .pass)
interaction.reset()
assert(interaction.handle(.rightMouseUp) == .pass)
assert(interaction.handle(.rightMouseDown, eligible: true) == .consume)
assert(interaction.handle(.rightMouseDragged, y: 15, timestamp: 300_000_000) == .openHeld)
assert(interaction.handle(.rightMouseDragged) == .pass)
assert(interaction.handle(.rightMouseUp) == .pass)
// Control is required only at mouse-down, and the initiating button owns the gesture.
interaction.reset()
assert(interaction.handle(.leftMouseDown, flags: .maskControl) == .pass)
assert(interaction.handle(.leftMouseDown, eligible: true, flags: .maskShift) == .pass)
assert(interaction.handle(.leftMouseDown, eligible: true, flags: .maskControl) == .consume)
assert(interaction.handle(.rightMouseUp) == .pass)
assert(interaction.handle(.rightMouseDown, eligible: true) == .pass)
assert(interaction.handle(.leftMouseUp) == .open)
assert(interaction.handle(.leftMouseUp) == .pass)
assert(interaction.heldReleaseType == nil)
assert(interaction.handle(.leftMouseDown, eligible: true, flags: .maskControl) == .consume)
assert(interaction.handle(.rightMouseDragged) == .pass)
assert(interaction.handle(.leftMouseDragged, y: 15, timestamp: 300_000_000) == .openHeld)
assert(interaction.heldReleaseType == .leftMouseUp)
interaction.reset()
assert(interaction.heldReleaseType == nil)
assert(interaction.handle(.leftMouseUp) == .pass)
assert(interaction.handle(.rightMouseDown, eligible: true) == .consume)
assert(interaction.handle(.leftMouseUp) == .pass)
assert(interaction.handle(.rightMouseDragged, y: 15, timestamp: 300_000_000) == .openHeld)
assert(interaction.heldReleaseType == .rightMouseUp)
interaction.reset()
print("PASS: Control-click, Control-drag, modifier release, matching button ownership, reset")
for (button, drag, up) in [(CGEventType.leftMouseDown, CGEventType.leftMouseDragged, CGEventType.leftMouseUp),
                           (.rightMouseDown, .rightMouseDragged, .rightMouseUp)] {
    assert(interaction.handle(button, eligible: true, flags: .maskControl, y: 0, timestamp: 1) == .consume)
    assert(interaction.handle(drag, y: 40, timestamp: 50_000_000) == .consume)
    assert(interaction.handle(up, y: 50, timestamp: 70_000_000) == .open)
    assert(interaction.handle(.mouseMoved, y: 100) == .pass)
    assert(interaction.heldReleaseType == nil)
    assert(interaction.handle(button, eligible: true, flags: .maskControl) == .consume)
    assert(interaction.handle(drag, y: 2, timestamp: 700_000_000) == .consume)
    assert(interaction.handle(up) == .open)
}
for frame in [CGRect(x: -1920, y: 900, width: 1920, height: 1080),
              CGRect(x: 0, y: 0, width: 1920, height: 1080)] {
    let zone = menuBarTrigger(frame: frame, primaryTop: 1080, height: 32)
    let top = 1080 - frame.maxY
    assert(zone.width == 640)
    for y in [top, top + 1, top + 31] {
        for dx in [-319, 0, 319] {
            assert(zone.contains(CGPoint(x: frame.midX + CGFloat(dx), y: y)))
        }
    }
    for dx in [-321, 321] { assert(!zone.contains(CGPoint(x: frame.midX + CGFloat(dx), y: top))) }
    assert(!zone.contains(CGPoint(x: frame.midX, y: top - 1)))
    assert(!zone.contains(CGPoint(x: frame.midX, y: top + 32)))
}
let screenshot = CGRect(x: 0, y: 0, width: 2000, height: 1250)
let band = menuBarTrigger(frame: screenshot, primaryTop: 1250, height: 40)
assert(abs(band.minX - 654) < 15 && abs(band.maxX - 1338) < 15)
print("PASS: top-edge Control-click and middle-third trigger on offset displays and screenshot dimensions")
assert(shortenedWindowTitle("Short title") == "Short title")

// Exercise a real AppKit tracking session, its action, and its cancellation.
var selected: [pid_t] = []
var timerFired = false
let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
    timerFired = true
    // On newer macOS the backing glass window includes a wide transparent margin.
    // The content layout rect measures the menu itself on both window styles.
    let displayedMenu = NSApp.windows.filter(\.isVisible).map {
        $0.convertToScreen($0.contentLayoutRect)
    }.first { $0.size == menu.size }
    guard let displayedMenu else { fatalError("Could not find the visible menu content") }
    assert(displayedMenu.maxY <= barBottom,
           "The native menu must start below the menu bar without pointer movement")
    assert(abs(displayedMenu.midX - screen.frame.midX) <= 1,
           "The actual menu frame must remain horizontally centered on the display")
    picker.menu?.performActionForItem(at: 1)
    picker.dismiss()
}
RunLoop.main.add(timer, forMode: .common)
RunLoop.main.add(timer, forMode: .eventTracking)
picker.show(windows: [fixture], on: screen) { selected.append($0.pid) }
assert(timerFired && selected == [getpid()])
assert(picker.menu == nil)
// Drive the production event handler without installing a global tap on the test Mac.
let gesture = MenuBarGesture()
gesture.refreshTriggerRegions()
let topCenter = CGPoint(x: screen.frame.midX, y: 0)
func sendGesture(_ type: CGEventType, at point: CGPoint, time: UInt64, flags: CGEventFlags = []) -> Bool {
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!
    event.flags = flags
    event.timestamp = time
    return gesture.process(type, event: event) == nil
}

for x in [screen.frame.minX + screen.frame.width / 3 - 1,
          screen.frame.maxX - screen.frame.width / 3 + 1] {
    let side = CGPoint(x: x, y: 0)
    assert(!sendGesture(.rightMouseDown, at: side, time: 1))
    assert(!sendGesture(.rightMouseUp, at: side, time: 2))
    assert(!sendGesture(.leftMouseDown, at: side, time: 3, flags: .maskControl))
    assert(!sendGesture(.leftMouseUp, at: side, time: 4))
}
var stayedOpen = false
gesture.onHeldRelease = { fatalError("A quick Control-click generated a held release") }
gesture.onOpen = { down in
    assert(down == topCenter)
    let motionTimer = Timer(timeInterval: 0.05, repeats: false) { _ in
        let outside = CGPoint(x: screen.frame.minX + 5, y: 1)
        assert(sendGesture(.rightMouseDown, at: topCenter, time: 85_000_000))
        assert(sendGesture(.rightMouseDragged, at: outside, time: 90_000_000))
        assert(sendGesture(.rightMouseUp, at: outside, time: 91_000_000))
        assert(sendGesture(.leftMouseDown, at: outside, time: 95_000_000, flags: .maskControl))
        assert(sendGesture(.leftMouseUp, at: outside, time: 99_000_000))
        let motion = NSEvent.mouseEvent(with: .mouseMoved, location: NSPoint(x: click.x, y: click.y - 50),
                                        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
        app.postEvent(motion, atStart: false)
    }
    let checkTimer = Timer(timeInterval: 0.25, repeats: false) { _ in
        stayedOpen = picker.menu != nil
        picker.dismiss()
    }
    RunLoop.main.add(motionTimer, forMode: .eventTracking)
    RunLoop.main.add(checkTimer, forMode: .eventTracking)
    picker.show(windows: [fixture], on: screen) { _ in
        fatalError("Pointer motion selected a window")
    }
}
assert(!sendGesture(.leftMouseDown, at: CGPoint(x: screen.frame.minX + 2, y: 0), time: 0, flags: .maskControl))
assert(sendGesture(.leftMouseDown, at: topCenter, time: 1, flags: .maskControl))
let moved = CGPoint(x: topCenter.x + 18, y: 24)
assert(sendGesture(.leftMouseDragged, at: moved, time: 40_000_000))
assert(sendGesture(.leftMouseUp, at: moved, time: 60_000_000))
assert(!sendGesture(.mouseMoved, at: moved, time: 65_000_000))
assert(sendGesture(.rightMouseDown, at: topCenter, time: 70_000_000))
assert(sendGesture(.rightMouseUp, at: topCenter, time: 75_000_000))

RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
assert(stayedOpen, "Moving immediately after a top-edge click must leave the menu open")
print("PASS: quick Control-click at the topmost pixel stays open through pointer motion in native tracking")

// A deliberate drag can finish before the menu starts its nested tracking loop.
var heldReleases = 0
gesture.onHeldRelease = {
    heldReleases += 1
    return picker.releaseHeldGesture()
}
gesture.onOpen = { _ in
    let timeout = Timer(timeInterval: 1, repeats: false) { _ in fatalError("Held release left the menu open") }
    RunLoop.main.add(timeout, forMode: .eventTracking)
    defer { timeout.invalidate() }
    picker.show(windows: [], on: screen) { _ in fatalError("Empty list selected a window") }
}
assert(sendGesture(.leftMouseDown, at: topCenter, time: 1, flags: .maskControl))
assert(sendGesture(.leftMouseDragged, at: moved, time: 300_000_000))
assert(sendGesture(.leftMouseUp, at: moved, time: 305_000_000))
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
assert(heldReleases == 1 && picker.menu == nil)
let cancelTimer = Timer(timeInterval: 0.1, repeats: false) { _ in picker.dismiss() }
RunLoop.main.add(cancelTimer, forMode: .common)
RunLoop.main.add(cancelTimer, forMode: .eventTracking)
picker.show(windows: [fixture], on: screen) { _ in fatalError("Cancellation selected a window") }
print("PASS: native menu tracking/action/cancellation, icons, separators, prefix titles, initial native frame below menu bar, display-centered anchor, explicit icon visibility, right-click opening, left-button passthrough, empty list, full-height boundaries")

// Catch the unlaid-out NSAlert template that previously exposed blank controls.
func descendants(_ view: NSView) -> [NSView] {
    [view] + view.subviews.flatMap(descendants)
}
for trusted in [false, true] {
    let alert = makeAccessSetupAlert(trusted: trusted)
    assert(alert.buttons.map(\.title) == ["Open Accessibility Settings", "Try Again", "Quit"])
    let content = alert.window.contentView!
    let visibleButtons = descendants(content).compactMap { $0 as? NSButton }
        .filter { !$0.isHiddenOrHasHiddenAncestor }
    assert(visibleButtons.count == 3, "Settings, Try Again and Quit should be visible")
    assert(visibleButtons.allSatisfy { !$0.title.isEmpty })
    let info = descendants(content).compactMap { $0 as? NSTextField }
        .first { $0.stringValue == alert.informativeText }!
    let requiredHeight = info.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: info.bounds.width, height: 1000)).height
    assert(info.bounds.height >= requiredHeight - 1, "The complete instructions must fit")

}
print("PASS: setup alert has three visible buttons, no placeholder controls, and full instruction text")

let enabledAlert = makeEnabledAlert()
assert(enabledAlert.messageText == "Successfully enabled")
assert(enabledAlert.buttons.map(\.title) == ["Got it"])
let enabledContent = enabledAlert.window.contentView!
let enabledButtons = descendants(enabledContent).compactMap { $0 as? NSButton }
    .filter { !$0.isHiddenOrHasHiddenAncestor }
assert(enabledButtons.count == 1 && enabledButtons[0].title == "Got it")
let enabledInfo = descendants(enabledContent).compactMap { $0 as? NSTextField }
    .first { $0.stringValue == enabledAlert.informativeText }!
assert(enabledInfo.bounds.height >= enabledInfo.cell!.cellSize(forBounds:
    NSRect(x: 0, y: 0, width: enabledInfo.bounds.width, height: 1000)).height - 1)
print("PASS: enabled notice has one button and complete right-click instructions")

// Let AppKit highlight an actual row, then confirm through the held-release path.
let highlightTimer = Timer(timeInterval: 0.1, repeats: false) { _ in
    let down = String(UnicodeScalar(NSDownArrowFunctionKey)!)
    let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.function],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                               context: nil, characters: down, charactersIgnoringModifiers: down,
                               isARepeat: false, keyCode: 125)!
    NSApp.postEvent(key, atStart: true)
}
var heldReleaseTime: TimeInterval = 0
let heldTimer = Timer(timeInterval: 0.25, repeats: false) { _ in
    assert(picker.menu?.highlightedItem?.representedObject is WindowInfo, "AppKit must highlight a window")
    heldReleaseTime = ProcessInfo.processInfo.systemUptime
    picker.releaseHeldGesture()
}
let watchdog = Timer(timeInterval: 2, repeats: false) { _ in picker.dismiss() }
for timer in [highlightTimer, heldTimer, watchdog] { RunLoop.main.add(timer, forMode: .eventTracking) }
picker.show(windows: [fixture], on: screen) {
    print("Native held selection dispatched", Int((ProcessInfo.processInfo.systemUptime - heldReleaseTime) * 1000), "ms after release")
    selected.append($0.pid)
}
watchdog.invalidate()
assert(selected == [getpid(), getpid()], "Native confirmation must dispatch exactly one action")
let outsideTimer = Timer(timeInterval: 0.1, repeats: false) { _ in picker.releaseHeldGesture() }
RunLoop.main.add(outsideTimer, forMode: .eventTracking)
picker.show(windows: [fixture], on: screen) { _ in fatalError("Outside release selected a window") }
print("PASS: native highlighted-row confirmation and empty release cancellation")

let loginAlert = makeLoginAlert(message: "Enable Minimized Windows in System Settings → General → Login Items so it opens automatically when you log in.")
assert(loginAlert.buttons.map(\.title) == ["Open Login Items", "Later"])
let loginContent = loginAlert.window.contentView!
let loginInfo = descendants(loginContent).compactMap { $0 as? NSTextField }
    .first { $0.stringValue == loginAlert.informativeText }!
assert(loginInfo.bounds.height >= loginInfo.cell!.cellSize(forBounds:
    NSRect(x: 0, y: 0, width: loginInfo.bounds.width, height: 1000)).height - 1)
print("PASS: login setup notice has the intended controls and complete instructions")
