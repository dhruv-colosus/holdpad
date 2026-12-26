import CoreGraphics
import Foundation

public struct PadTouch: Equatable {
    public var id: Int
    public var point: CGPoint
    public init(id: Int, point: CGPoint) { self.id = id; self.point = point }
}

public enum PadEvent: Equatable {
    case sliderBegan(PadEdge)
    /// Travel since the last event, as a fraction of the slider's length. Up and right are positive.
    case sliderMoved(PadEdge, Double)
    case sliderEnded(PadEdge)
    case buttonTouched(Int)
    case buttonPressed(Int)
    case buttonsLeft
    case strokeMoved([CGPoint])
    case strokeEnded([CGPoint])
    case strokeCancelled
}

/// Decides, frame by frame, whether a finger belongs to the pad or to the Mac.
///
/// Rules: nothing happens unless the key is held; two or more fingers are always the Mac's;
/// a still tap or press in the middle is the Mac's click; a part that is off is the Mac's.
/// Not thread safe: the caller serialises access.
public final class PadEngine {
    public var layout: PadLayout
    public var metrics: PadMetrics
    /// Everything is drawing surface, for teaching a shape.
    public var isTeaching = false
    public private(set) var isHeld = false

    static let aspect = 1.6
    static let strokeStart = 0.035, slideStart = 0.012
    static let tapTime = 0.45, tapSlop = 0.07
    /// With tap to click, macOS sends the click a moment after the finger lifts.
    static let lateClick = 0.6

    private struct Contact {
        var id: Int
        var start: CGPoint, last: CGPoint
        var began: TimeInterval
        var adopted: Bool       // was already down when the key was pressed
        var farthest = 0.0
    }
    private enum Phase {
        case idle
        case slider(Contact, PadEdge, moving: Bool)
        case button(Contact, Int, pressed: Bool)
        case canvas(Contact, stroke: [CGPoint], drawing: Bool)
        case mac
    }
    private var phase = Phase.idle
    private var touches: [PadTouch] = []
    private var lastPadLift = -Double.infinity
    private var swallowedButtons: Set<Int> = []

    public init(layout: PadLayout, metrics: PadMetrics = PadMetrics()) {
        self.layout = layout; self.metrics = metrics
    }

    /// The pointer must stay where it is.
    public var ownsPointer: Bool {
        guard isHeld else { return false }
        switch phase {
        case .slider, .button, .canvas: return true
        case .idle, .mac: return false
        }
    }

    public var activeZone: Zone? {
        switch phase {
        case .slider(_, let edge, _): .slider(edge)
        case .button(_, let index, _): .button(index)
        case .canvas: .canvas
        case .idle, .mac: nil
        }
    }

    // MARK: Input

    public func setHeld(_ held: Bool, at time: TimeInterval) -> [PadEvent] {
        guard held != isHeld else { return [] }
        if held {
            isHeld = true
            phase = .idle
            lastPadLift = -.infinity
            return advance(time, adopted: true)
        }
        let events = finish(at: time, lifted: false)
        isHeld = false
        phase = .idle
        return events
    }

    public func frame(_ touches: [PadTouch], at time: TimeInterval) -> [PadEvent] {
        self.touches = touches
        return isHeld ? advance(time, adopted: false) : []
    }

    /// Returns whether to swallow the click, and what it did.
    public func mouseDown(button: Int = 0, at time: TimeInterval) -> (swallow: Bool, events: [PadEvent]) {
        var swallow = false
        var events: [PadEvent] = []
        if isHeld {
            switch phase {
            case .button(let contact, let index, let pressed):
                swallow = true
                if !pressed { events = [.buttonPressed(index)] }
                phase = .button(contact, index, pressed: true)
            case .slider: swallow = true
            case .canvas(_, _, let drawing):
                swallow = drawing
                if !drawing { phase = .mac }
            case .idle: swallow = time - lastPadLift < Self.lateClick
            case .mac: break
            }
        }
        if swallow { swallowedButtons.insert(button) } else { swallowedButtons.remove(button) }
        return (swallow, events)
    }

    public func mouseDragged(button: Int = 0) -> Bool { swallowedButtons.contains(button) || ownsPointer }

    /// An up always follows its down, even if the key was let go in between.
    public func mouseUp(button: Int = 0) -> Bool { swallowedButtons.remove(button) != nil }

    // MARK: Phases

    private func advance(_ time: TimeInterval, adopted: Bool) -> [PadEvent] {
        guard let touch = touches.first else {
            let events = finish(at: time, lifted: true)
            phase = .idle
            return events
        }
        guard touches.count == 1 else {
            let events = cancel()
            phase = .mac
            return events
        }
        var events: [PadEvent] = []
        if let id = contactID, id != touch.id {     // lifted and landed within one frame
            events = finish(at: time, lifted: true)
            phase = .idle
        }
        if case .idle = phase { return events + begin(touch, at: time, adopted: adopted) }
        return events + move(to: touch.point)
    }

    private var contactID: Int? {
        switch phase {
        case .slider(let c, _, _): c.id
        case .button(let c, _, _): c.id
        case .canvas(let c, _, _): c.id
        case .idle, .mac: nil
        }
    }

    private func begin(_ touch: PadTouch, at time: TimeInterval, adopted: Bool) -> [PadEvent] {
        let contact = Contact(id: touch.id, start: touch.point, last: touch.point, began: time, adopted: adopted)
        switch isTeaching ? .canvas : layout.zone(at: touch.point, metrics) {
        case .slider(let edge): phase = .slider(contact, edge, moving: false)
        case .button(let index):
            phase = .button(contact, index, pressed: false)
            return [.buttonTouched(index)]
        case .canvas: phase = .canvas(contact, stroke: [touch.point], drawing: false)
        case nil: phase = .mac
        }
        return []
    }

    private func move(to point: CGPoint) -> [PadEvent] {
        switch phase {
        case .slider(var contact, let edge, var moving):
            let length = Double(edge.isVertical ? layout.rect(of: .slider(edge), metrics).height
                                                : layout.rect(of: .slider(edge), metrics).width)
            let travel = Double(edge.isVertical ? point.y - contact.last.y : point.x - contact.last.x) / max(length, 0.1)
            var events: [PadEvent] = []
            if !moving {
                guard abs(travel) >= Self.slideStart else { return [] }
                moving = true
                events.append(.sliderBegan(edge))
            }
            contact.last = point
            phase = .slider(contact, edge, moving: true)
            if travel != 0 { events.append(.sliderMoved(edge, travel)) }
            return events

        case .button(var contact, let index, let pressed):
            contact.last = point
            contact.farthest = max(contact.farthest, distance(contact.start, point))
            // Sliding along the row moves the highlight; leaving the row keeps the last button.
            var now = index
            if !pressed, case .button(let under)? = layout.zone(at: point, metrics) { now = under }
            phase = .button(contact, now, pressed: pressed)
            return now == index ? [] : [.buttonTouched(now)]

        case .canvas(var contact, var stroke, var drawing):
            guard distance(contact.last, point) > 0.004 else { return [] }
            contact.last = point
            stroke.append(point)
            if !drawing { drawing = distance(contact.start, point) >= Self.strokeStart }
            phase = .canvas(contact, stroke: stroke, drawing: drawing)
            return drawing ? [.strokeMoved(stroke)] : []

        case .idle, .mac: return []
        }
    }

    private func finish(at time: TimeInterval, lifted: Bool) -> [PadEvent] {
        switch phase {
        case .slider(_, let edge, let moving):
            lastPadLift = time
            return moving ? [.sliderEnded(edge)] : []
        case .button(let contact, let index, let pressed):
            lastPadLift = time
            let isTap = lifted && !pressed && !contact.adopted
                && time - contact.began <= Self.tapTime && contact.farthest <= Self.tapSlop
            return isTap ? [.buttonPressed(index), .buttonsLeft] : [.buttonsLeft]
        case .canvas(_, let stroke, let drawing):
            guard drawing else { return [] }
            lastPadLift = time
            return [.strokeEnded(stroke)]
        case .idle, .mac: return []
        }
    }

    private func cancel() -> [PadEvent] {
        switch phase {
        case .slider(_, let edge, true): [.sliderEnded(edge)]
        case .button: [.buttonsLeft]
        case .canvas(_, _, true): [.strokeCancelled]
        default: []
        }
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        hypot((a.x - b.x) * Self.aspect, a.y - b.y)
    }
}
