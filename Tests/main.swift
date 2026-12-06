import Cocoa

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let screen = NSScreen.screens.first!
let picker = WindowPicker()
let fixture = WindowInfo(pid: getpid(),
    axWindow: AXUIElementCreateApplication(getpid()),
    title: "Design notes — macOS menu appearance and window selection behavior",
    appIcon: NSWorkspace.shared.icon(forFile: "/System/Applications/TextEdit.app"))
let menu = picker.makeMenu(windows: [fixture])
assert(menu.items.count == 3)
assert(menu.items[0].image?.size == NSSize(width: 16, height: 16))
assert(menu.items[0].title == String(fixture.title.prefix(41)) + "…")
assert(menu.items[0].toolTip == fixture.title)
assert(menu.items[1].isSeparatorItem)
assert(menu.items[2].title == "Quit")
assert(menu.size.width >= 360)
let click = NSPoint(x: screen.frame.midX + 50, y: screen.frame.maxY - 10)
let origin = picker.menuOrigin(size: menu.size, screen: screen, point: click)
assert(abs(origin.x + menu.size.width / 2 - click.x) < 0.1)
let barBottom = screen.frame.maxY - menuBarHeight(screen)
assert(abs(origin.y - (barBottom - 8)) < 0.1)
for clickY in [screen.frame.maxY, screen.frame.maxY - 1, barBottom + 1] {
    let anchor = picker.menuOrigin(size: menu.size, screen: screen,
                                  point: NSPoint(x: click.x, y: clickY))
    assert(anchor.y == barBottom - 8, "All menu-bar click heights must open below the bar")
}
if #available(macOS 27.0, *) {
    assert(menu.items[0].preferredImageVisibility == .visible)
}
let left = picker.menuOrigin(size: menu.size, screen: screen, point: NSPoint(x: screen.frame.minX, y: click.y))
let right = picker.menuOrigin(size: menu.size, screen: screen, point: NSPoint(x: screen.frame.maxX, y: click.y))
assert(left.x >= screen.frame.minX)
assert(right.x + menu.size.width <= screen.frame.maxX)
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
    let zone = menuBarTrigger(frame: frame, primaryTop: 1080, height: 32, widthMM: 600)
    let top = 1080 - frame.maxY
    assert(zone.width == 480)
    for y in [top, top + 1, top + 31] {
        for dx in [-239, 0, 239] {
            assert(zone.contains(CGPoint(x: frame.midX + CGFloat(dx), y: y)))
        }
    }
    for dx in [-241, 241] { assert(!zone.contains(CGPoint(x: frame.midX + CGFloat(dx), y: top))) }
    assert(!zone.contains(CGPoint(x: frame.midX, y: top - 1)))
    assert(!zone.contains(CGPoint(x: frame.midX, y: top + 32)))
}
let virtual = CGRect(x: 0, y: 0, width: 1000, height: 800)
assert(menuBarTrigger(frame: virtual, primaryTop: 800, height: 24, widthMM: 0).width == 400)
assert(menuBarTrigger(frame: virtual, primaryTop: 800, height: 24, widthMM: 1).width == 500)
print("PASS: top-edge quick Control-click with immediate movement, deliberate held drag, per-display physical trigger")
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
    assert(abs(displayedMenu.midX - click.x) <= 1,
           "The actual menu frame must remain horizontally centered on the click")
    picker.menu?.performActionForItem(at: 0)
    picker.dismiss()
}
RunLoop.main.add(timer, forMode: .common)
RunLoop.main.add(timer, forMode: .eventTracking)
picker.show(windows: [fixture], on: screen, at: click) { selected.append($0.pid) }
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

var stayedOpen = false
gesture.onHeldRelease = { fatalError("A quick Control-click generated a held release") }
gesture.onOpen = { down in
    assert(down == topCenter)
    let motionTimer = Timer(timeInterval: 0.05, repeats: false) { _ in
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
    picker.show(windows: [fixture], on: screen, at: NSPoint(x: down.x, y: screen.frame.maxY - down.y)) { _ in
        fatalError("Pointer motion selected a window")
    }
}
assert(!sendGesture(.leftMouseDown, at: CGPoint(x: screen.frame.minX + 2, y: 0), time: 0, flags: .maskControl))
assert(sendGesture(.leftMouseDown, at: topCenter, time: 1, flags: .maskControl))
let moved = CGPoint(x: topCenter.x + 18, y: 24)
assert(sendGesture(.leftMouseDragged, at: moved, time: 40_000_000))
assert(sendGesture(.leftMouseUp, at: moved, time: 60_000_000))
assert(!sendGesture(.mouseMoved, at: moved, time: 65_000_000))
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
assert(stayedOpen, "Moving immediately after a top-edge click must leave the menu open")
print("PASS: quick Control-click at the topmost pixel stays open through pointer motion in native tracking")

// A deliberate drag can finish before the menu starts its nested tracking loop.
var heldReleases = 0
gesture.onHeldRelease = {
    heldReleases += 1
    picker.releaseHeldGesture()
}
gesture.onOpen = { _ in
    let timeout = Timer(timeInterval: 1, repeats: false) { _ in picker.dismiss() }
    RunLoop.main.add(timeout, forMode: .eventTracking)
    defer { timeout.invalidate() }
    picker.show(windows: [], on: screen, at: click) { _ in fatalError("Empty list selected a window") }
}
assert(sendGesture(.leftMouseDown, at: topCenter, time: 1, flags: .maskControl))
assert(sendGesture(.leftMouseDragged, at: moved, time: 300_000_000))
assert(sendGesture(.leftMouseUp, at: moved, time: 305_000_000))
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
assert(heldReleases == 1 && picker.menu == nil)
let cancelTimer = Timer(timeInterval: 0.1, repeats: false) { _ in picker.dismiss() }
RunLoop.main.add(cancelTimer, forMode: .common)
RunLoop.main.add(cancelTimer, forMode: .eventTracking)
picker.show(windows: [fixture], on: screen, at: click) { _ in fatalError("Cancellation selected a window") }
print("PASS: native menu tracking/action/cancellation, icons, separators, prefix titles, initial native frame below menu bar, cursor-centered anchor, explicit icon visibility, right-click opening, left-button passthrough, empty list, full-height boundaries")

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

let heldTimer = Timer(timeInterval: 0.1, repeats: false) { _ in
    RunLoop.main.perform(inModes: [.eventTracking, .common]) {
        picker.completeHeldSelection(picker.menu?.items[0])
    }
}
RunLoop.main.add(heldTimer, forMode: .eventTracking)
picker.show(windows: [fixture], on: screen, at: click) { selected.append($0.pid) }
assert(selected == [getpid(), getpid()], "Held release must dispatch exactly one window action")
let outsideTimer = Timer(timeInterval: 0.1, repeats: false) { _ in picker.completeHeldSelection(nil) }
RunLoop.main.add(outsideTimer, forMode: .eventTracking)
picker.show(windows: [fixture], on: screen, at: click) { _ in fatalError("Outside release selected a window") }
print("PASS: held selection/cancellation")

let loginAlert = makeLoginAlert(message: "Enable Minimized Windows in System Settings → General → Login Items so it opens automatically when you log in.")
assert(loginAlert.buttons.map(\.title) == ["Open Login Items", "Later"])
let loginContent = loginAlert.window.contentView!
let loginInfo = descendants(loginContent).compactMap { $0 as? NSTextField }
    .first { $0.stringValue == loginAlert.informativeText }!
assert(loginInfo.bounds.height >= loginInfo.cell!.cellSize(forBounds:
    NSRect(x: 0, y: 0, width: loginInfo.bounds.width, height: 1000)).height - 1)
print("PASS: login setup notice has the intended controls and complete instructions")
