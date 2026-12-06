import Cocoa

/// A click opens on release; a held drag opens while the button is still down.
struct MenuBarInteraction {
    enum Action: Equatable { case pass, consume, open, openHeld }
    private var openingButton: CGMouseButton?
    private var downY: CGFloat = 0
    private var downTime: CGEventTimestamp = 0
    private(set) var heldReleaseType: CGEventType?

    var isPressInProgress: Bool { openingButton != nil }

    mutating func reset() {
        openingButton = nil
        heldReleaseType = nil
    }

    mutating func handle(_ type: CGEventType, eligible: Bool = false,
                         flags: CGEventFlags = [], y: CGFloat = 0,
                         timestamp: CGEventTimestamp = 0) -> Action {
        if let button = openingButton {
            let release: CGEventType = button == .left ? .leftMouseUp : .rightMouseUp
            let drag: CGEventType = button == .left ? .leftMouseDragged : .rightMouseDragged
            if type == release { openingButton = nil; return .open }
            // Quartz y increases downwards. Jitter and quick flicks stay click gestures.
            if type == drag, y - downY >= 8, timestamp >= downTime,
               timestamp - downTime >= 200_000_000 {
                openingButton = nil
                heldReleaseType = release
                return .openHeld
            }
            return type == drag ? .consume : .pass
        }
        if eligible && (type == .rightMouseDown ||
                        (type == .leftMouseDown && flags.contains(.maskControl))) {
            downY = y
            downTime = timestamp
            openingButton = type == .leftMouseDown ? .left : .right
            heldReleaseType = nil
            return .consume
        }
        return .pass
    }
}

final class MenuBarGesture {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var interaction = MenuBarInteraction()
    private var triggerRegions: [CGRect] = []
    private var ignoredRightPress = false
    private var ignoredControlPress = false
    private var openingPoint = CGPoint.zero
    private var trackingSession: UUID?
    private var heldReleaseType: CGEventType?
    var onHeldRelease: (() -> Bool)?
    var onOpen: (@MainActor (CGPoint) async -> Void)?

    @discardableResult
    func start() -> Bool {
        if let tap, CFMachPortIsValid(tap) {
            if !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
            return CGEvent.tapIsEnabled(tap: tap)
        }
        stop()
        refreshTriggerRegions()
        let mask = [CGEventType.rightMouseDown, .rightMouseDragged, .rightMouseUp,
                    .leftMouseDown, .leftMouseDragged, .leftMouseUp]
            .reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, context in
                guard let context = context else { return Unmanaged.passUnretained(event) }
                let gesture = Unmanaged<MenuBarGesture>.fromOpaque(context).takeUnretainedValue()
                return gesture.process(type, event: event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func process(_ type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            interaction.reset()
            ignoredRightPress = false
            ignoredControlPress = false
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        // Consume the complete repeated press, even if Escape closes the menu
        // before its matching button-up or Control is released first.
        switch type {
        case .rightMouseDown:
            ignoredRightPress = trackingSession != nil
            if ignoredRightPress { return nil }
        case .rightMouseDragged where ignoredRightPress: return nil
        case .rightMouseUp where ignoredRightPress:
            ignoredRightPress = false
            return nil
        case .leftMouseDown:
            ignoredControlPress = trackingSession != nil && event.flags.contains(.maskControl)
            if ignoredControlPress { return nil }
        case .leftMouseDragged where ignoredControlPress: return nil
        case .leftMouseUp where ignoredControlPress:
            ignoredControlPress = false
            return nil
        default: break
        }
        // Native tracking handles motion and ordinary clicks. Only the
        // opening held gesture needs an explicit release action.
        if let session = trackingSession {
            if type == heldReleaseType {
                heldReleaseType = nil
                // The menu is running a nested tracking loop inside the
                // main-queue open callback. Use that run loop rather than
                // queueing behind the still-blocked main-queue callback.
                RunLoop.main.perform(inModes: [.eventTracking, .common]) {
                    guard self.trackingSession == session else { return }
                    if self.onHeldRelease?() != true { self.trackingSession = nil }
                }
                return nil
            }
            return Unmanaged.passUnretained(event)
        }
        // Ordinary movement, clicks and drags need no display or Accessibility lookup.
        let secondaryDown = type == .rightMouseDown ||
            (type == .leftMouseDown && event.flags.contains(.maskControl))
        guard secondaryDown || interaction.isPressInProgress else {
            return Unmanaged.passUnretained(event)
        }
        let point = event.location
        let eligible = secondaryDown && triggerRegions.contains { $0.contains(point) }
            && NSMenu.menuBarVisible()
        switch interaction.handle(type, eligible: eligible, flags: event.flags,
                                  y: point.y, timestamp: event.timestamp) {
        case .pass: return Unmanaged.passUnretained(event)
        case .consume:
            if secondaryDown { openingPoint = point }
        case .open, .openHeld:
            heldReleaseType = interaction.heldReleaseType
            let point = openingPoint
            let session = UUID()
            trackingSession = session
            Task { @MainActor in
                guard self.trackingSession == session else { return }
                await self.onOpen?(point)
                if self.trackingSession == session {
                    self.trackingSession = nil
                    self.heldReleaseType = nil
                }
            }
        }
        return nil
    }

    func stop() {
        if let tap = tap { CFMachPortInvalidate(tap) }
        if let source = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        source = nil
        tap = nil
        interaction.reset()
    }

    func refreshTriggerRegions() {
        let screens = NSScreen.screens
        guard let primary = screens.first else { triggerRegions = []; return }
        triggerRegions = screens.map { screen in
            return menuBarTrigger(frame: screen.frame, primaryTop: primary.frame.maxY,
                                  height: menuBarHeight(screen))
        }
    }

    deinit { stop() }
}

func menuBarHeight(_ screen: NSScreen) -> CGFloat {
    let inset = screen.frame.maxY - screen.visibleFrame.maxY
    return max(NSStatusBar.system.thickness, screen.safeAreaInsets.top,
               inset <= 64 ? inset : 0)
}

/// Return a Quartz rectangle so y == 0 (the topmost pixel) belongs to the bar.
func menuBarTrigger(frame: CGRect, primaryTop: CGFloat, height: CGFloat) -> CGRect {
    let width = frame.width / 3
    return CGRect(x: frame.midX - width / 2, y: primaryTop - frame.maxY,
                  width: width, height: height)
}
