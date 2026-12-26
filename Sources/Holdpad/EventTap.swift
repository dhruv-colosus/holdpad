import CoreGraphics
import Foundation

/// Sees pointer and modifier events before other apps, on its own thread so the UI can never delay the pointer.
final class EventTap {
    /// Returns true to swallow the event.
    typealias Handler = (CGEventType, CGEvent) -> Bool

    /// Stamped on every event Holdpad sends, so it doesn't react to itself.
    static let signature: Int64 = 0x484F_4C44

    private let handler: Handler
    private var port: CFMachPort?
    private var runLoop: CFRunLoop?

    init(handler: @escaping Handler) { self.handler = handler }

    var isRunning: Bool { port != nil }

    func start() -> Bool {
        guard port == nil else { return true }
        let types: [CGEventType] = [
            .flagsChanged, .keyDown, .mouseMoved,
            .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, context in
            let tap = Unmanaged<EventTap>.fromOpaque(context!).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let port = tap.port { CGEvent.tapEnable(tap: port, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            if event.getIntegerValueField(.eventSourceUserData) == EventTap.signature {
                return Unmanaged.passUnretained(event)
            }
            return tap.handler(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback, userInfo: context)
        else { return false }
        self.port = port

        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            self?.runLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.name = "Holdpad events"
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        if let runLoop { CFRunLoopStop(runLoop) }
        self.port = nil
        runLoop = nil
    }
}

/// Holds the pointer in place while a finger is busy with the pad.
final class PointerPin {
    private var spot: CGPoint?

    func set(_ pinned: Bool) {
        guard pinned != (spot != nil) else { return }
        spot = pinned ? CGEvent(source: nil)?.location ?? .zero : nil
        CGAssociateMouseAndMouseCursorPosition(pinned ? 0 : 1)
    }

    /// Puts the pointer back if the system moved it anyway.
    func hold(_ location: CGPoint) {
        guard let spot, hypot(location.x - spot.x, location.y - spot.y) > 1 else { return }
        CGWarpMouseCursorPosition(spot)
    }
}
