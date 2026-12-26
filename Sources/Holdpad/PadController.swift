import AppKit
import Combine
import CTrackpad
import HoldpadCore
import IOKit

/// What the pad is doing right now, for drawing.
struct LivePad: Equatable {
    var held = false
    var touches: [CGPoint] = []
    var zone: Zone?
    var stroke: [CGPoint] = []
    var levels: [PadEdge: Double] = [:]
    /// Finger travel on sliders that move in steps, to animate them.
    var travel: [PadEdge: Double] = [:]
    var pressed: Int?
}

/// Where sliders and actions reach the Mac. Tests swap these so nothing on it changes.
struct PadOutputs {
    var readLevel: (SliderKind) -> Double? = Levels.read
    var writeLevel: (SliderKind, Double) -> Void = Levels.write
    var players: () -> [String] = { TrackScrubber.runningPlayers }
    var post: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }
}

enum HUDCard: Equatable {
    case none
    case slider(PadEdge, PadSlider, readout: String)
    case buttons
    case stroke
    case matched(PadShape, PadAction)
    case noMatch
}

final class LiveState: ObservableObject {
    @Published var pad = LivePad()
    @Published var card = HUDCard.none
    /// The layout in use: the front app's, or the one being edited.
    @Published var layout: PadLayout
    init(layout: PadLayout) { self.layout = layout }
}

private weak var current: PadController?

/// Connects the trackpad and keyboard to the engine, and the engine to actions.
final class PadController: ObservableObject {
    @Published private(set) var isTrusted = AXIsProcessTrusted()
    @Published private(set) var trackpads = 0
    let live: LiveState

    /// The layout open in the editor. Used while Holdpad is in front, so it can be tried on the spot.
    var editing: UUID? { didSet { refreshLayout() } }
    /// Finger positions are only passed on while something draws them.
    var showsTouches = false
    /// Set while a shape is being taught: strokes go here instead.
    var onTeach: (([CGPoint]) -> Void)? {
        didSet { let on = onTeach != nil; withEngine { $0.isTeaching = on } }
    }

    private let store: Store
    private let runner: ActionRunner
    private let outputs: PadOutputs
    private var bag = Set<AnyCancellable>()

    // Shared between the trackpad thread, the event thread and the main thread.
    private let lock = NSLock()
    private let engine: PadEngine
    private let pin = PointerPin()
    private var trigger: HoldTrigger
    private var isOn: Bool
    private var isSuspended = false     // a shortcut was typed with the key; wait for it to be let go
    private var device: UInt64 = 0

    private var tap: EventTap!
    private var trustTimer: Timer?
    private var notifyPort: IONotificationPortRef?
    private var frontApp: NSRunningApplication?

    // The slider being moved.
    private var slider: (edge: PadEdge, config: PadSlider, value: Double?, steps: Double, detent: Int)?
    private var scrubber: TrackScrubber?
    private var cardTimer: Timer?

    init(store: Store, outputs: PadOutputs = PadOutputs()) {
        self.store = store
        self.outputs = outputs
        runner = ActionRunner(post: outputs.post)
        live = LiveState(layout: store.everything)
        engine = PadEngine(layout: store.everything, metrics: store.config.preferences.metrics)
        trigger = store.config.preferences.trigger
        isOn = store.config.preferences.isOn
        tap = EventTap { [unowned self] in self.handle($0, $1) }

        store.$config.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] config in
            guard let self else { return }
            self.locked {
                self.trigger = config.preferences.trigger
                self.isOn = config.preferences.isOn
                self.engine.metrics = config.preferences.metrics
            }
            self.refreshLayout()
        }.store(in: &bag)
    }

    // MARK: Starting and stopping

    func start() {
        current = self
        frontApp = NSWorkspace.shared.frontmostApplication
        let center = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSWorkspace.didActivateApplicationNotification).sink { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app != self.frontApp else { return }
            self.runner.previousApp = self.frontApp
            self.frontApp = app
            self.refreshLayout()
        }.store(in: &bag)
        center.publisher(for: NSWorkspace.didWakeNotification).delay(for: 1, scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.listen() }.store(in: &bag)

        listen()
        watchForTrackpads()
        checkTrust()
        trustTimer = .scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.checkTrust() }
    }

    func stop() {
        HPStopTouches()
        tap.stop()
        locked { pin.set(false) }
        runner.endSteps()
    }

    private func checkTrust() {
        let trusted = AXIsProcessTrusted()
        // A tap left running after access is taken away can freeze input, so it goes at once.
        if !trusted, tap.isRunning {
            tap.stop()
            run { $0.setHeld(false, at: ProcessInfo.processInfo.systemUptime) }
        }
        if trusted, !tap.isRunning { _ = tap.start() }
        if trusted != isTrusted { isTrusted = trusted }
    }

    private func listen() {
        let found = HPStartTouches { device, touches, count in
            current?.receive(device, UnsafeBufferPointer(start: touches, count: Int(count)))
        }
        trackpads = Int(found)
    }

    /// A Magic Trackpad connecting or leaving.
    private func watchForTrackpads() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        IONotificationPortSetDispatchQueue(port, .main)
        let changed: IOServiceMatchingCallback = { _, iterator in
            while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
            current?.scheduleListen()
        }
        for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            IOServiceAddMatchingNotification(port, kind, IOServiceMatching("AppleMultitouchDevice"), changed, nil, &iterator)
            while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }   // arms it
        }
    }

    private var relisten: DispatchWorkItem?
    private func scheduleListen() {
        relisten?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.listen() }
        relisten = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private var isEditorInFront: Bool { NSApp.isActive && editing != nil }

    private func refreshLayout() {
        let layout = (isEditorInFront ? store.layout(editing) : nil) ?? store.layout(forApp: frontApp?.bundleIdentifier)
        withEngine { $0.layout = layout }
        if live.layout != layout { live.layout = layout }
    }

    // MARK: Input, off the main thread

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body()
    }
    private func withEngine(_ body: (PadEngine) -> Void) { locked { body(engine) } }

    /// Runs a step of the engine, keeps the pointer in line with it, and passes the results on.
    private func run(_ body: (PadEngine) -> [PadEvent]) {
        let (events, held, zone) = locked { () -> ([PadEvent], Bool, Zone?) in
            let events = body(engine)
            pin.set(engine.ownsPointer)
            return (events, engine.isHeld, engine.activeZone)
        }
        DispatchQueue.main.async { self.show(events, held: held, zone: zone) }
    }

    private func receive(_ source: UInt64, _ raw: UnsafeBufferPointer<HPRawTouch>) {
        let touches = raw.filter { $0.state == 3 || $0.state == 4 }.map {
            PadTouch(id: Int($0.identifier),
                     point: CGPoint(x: Double($0.normalized.position.x), y: Double($0.normalized.position.y)))
        }
        let time = ProcessInfo.processInfo.systemUptime
        var accepted = false
        let (events, held, zone) = locked { () -> ([PadEvent], Bool, Zone?) in
            // With two trackpads, the one in use keeps the pad until it's clear.
            guard device == 0 || device == source else { return ([], false, nil) }
            accepted = true
            device = touches.isEmpty ? 0 : source
            if !touches.isEmpty { hapticDevice = source }
            let events = engine.frame(touches, at: time)
            pin.set(engine.ownsPointer)
            return (events, engine.isHeld, engine.activeZone)
        }
        guard accepted, held || showsTouches || !events.isEmpty else { return }
        let points = touches.map(\.point)
        DispatchQueue.main.async {
            if self.live.pad.touches != points { self.live.pad.touches = points }
            self.show(events, held: held, zone: zone)
        }
    }
    private var hapticDevice: UInt64 = 0

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let time = ProcessInfo.processInfo.systemUptime
        switch type {
        case .flagsChanged:
            let flags = event.flags.rawValue
            let change = locked { () -> Bool? in
                let down = isOn && trigger.matches(flags: flags)
                if !down { isSuspended = false }
                let hold = down && !isSuspended
                return hold == engine.isHeld ? nil : hold
            }
            if let change { run { $0.setHeld(change, at: time) } }
            return false
        case .keyDown:
            let wasHeld = locked { () -> Bool in
                if engine.isHeld { isSuspended = true }
                return engine.isHeld
            }
            if wasHeld { run { $0.setHeld(false, at: time) } }
            return false
        case .leftMouseDown, .rightMouseDown:
            var swallow = false
            guard locked({ engine.isHeld }) else {
                return locked { engine.mouseDown(button: type == .leftMouseDown ? 0 : 1, at: time).swallow }
            }
            run {
                let result = $0.mouseDown(button: type == .leftMouseDown ? 0 : 1, at: time)
                swallow = result.swallow
                return result.events
            }
            return swallow
        case .leftMouseUp, .rightMouseUp:
            return locked { engine.mouseUp(button: type == .leftMouseUp ? 0 : 1) }
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged:
            return locked {
                if engine.ownsPointer { pin.hold(event.location) }
                return type == .mouseMoved ? engine.ownsPointer : engine.mouseDragged(button: type == .leftMouseDragged ? 0 : 1)
            }
        default: return false
        }
    }

    // MARK: Results, on the main thread

    private func show(_ events: [PadEvent], held: Bool, zone: Zone?) {
        if live.pad.held != held {
            live.pad.held = held
            if held { readLevels() } else { live.pad.pressed = nil }
        }
        if live.pad.zone != zone { live.pad.zone = zone }
        events.forEach(perform)
    }

    func readLevels() {
        for edge in PadEdge.allCases where live.layout[edge].kind.isLevel {
            live.pad.levels[edge] = outputs.readLevel(live.layout[edge].kind)
        }
    }

    func perform(_ event: PadEvent) {
        switch event {
        case .sliderBegan(let edge): beginSlider(edge)
        case .sliderMoved(let edge, let travel): moveSlider(edge, travel)
        case .sliderEnded: endSlider()

        case .buttonTouched: card(.buttons)
        case .buttonPressed(let index):
            guard live.layout.buttons.indices.contains(index) else { return }
            live.pad.pressed = index
            card(.buttons)
            tick()
            run(live.layout.buttons[index].action)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.live.pad.pressed = nil }
        case .buttonsLeft: if live.card == .buttons { fade(after: 0.5) }

        case .strokeMoved(let points):
            live.pad.stroke = points
            if onTeach == nil { card(.stroke) }
        case .strokeEnded(let points): endStroke(points)
        case .strokeCancelled:
            live.pad.stroke = []
            if live.card == .stroke { fade(after: 0) }
        }
    }

    private func run(_ action: PadAction) {
        // Trying a layout in the editor shouldn't, say, close the editor.
        if isEditorInFront, action.pressesKeys { return }
        runner.run(action)
    }

    private func endStroke(_ points: [CGPoint]) {
        defer { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.live.pad.stroke = [] } }
        let square = Recognizer.square(points)
        if let onTeach { return onTeach(square) }
        let usable = store.config.shapes.filter { (live.layout.shapeActions[$0.id] ?? .none) != .none }
        guard let shape = Recognizer.match(square, in: usable), let action = live.layout.shapeActions[shape.id] else {
            card(.noMatch)
            return fade(after: 0.8)
        }
        card(.matched(shape, action))
        tick()
        run(action)
        fade(after: 1)
    }

    // MARK: Sliders

    private func beginSlider(_ edge: PadEdge) {
        let config = live.layout[edge]
        slider = (edge, config, outputs.readLevel(config.kind), 0, 0)
        if config.kind == .trackPosition {
            let scrubber = TrackScrubber()
            self.scrubber = scrubber
            scrubber.load(from: outputs.players()) { [weak self] in if self?.scrubber === scrubber { self?.showSlider() } }
        }
        // Read first: detent() looks at `slider`, which can't be read while it's being changed.
        let start = detent()
        slider?.detent = start
        showSlider()
    }

    private func detent() -> Int { Int(((scrubber?.position ?? slider?.value ?? 0) * 16).rounded()) }

    private func moveSlider(_ edge: PadEdge, _ rawTravel: Double) {
        guard var s = slider, s.edge == edge else { return }
        let travel = rawTravel * s.config.speed
        live.pad.travel[edge, default: 0] += travel

        if s.config.kind == .trackPosition {
            scrubber?.move(by: travel)
        } else if s.config.kind.isLevel {
            guard let value = s.value else { return }
            let new = min(max(value + travel, 0), 1)
            s.value = new
            slider = s
            if new != value { outputs.writeLevel(s.config.kind, new) }
        } else if s.config.kind == .scroll {
            if !isEditorInFront { runner.scroll(travel) }
            return
        } else {
            s.steps += travel / s.config.kind.stepTravel
            while abs(s.steps) >= 1 {
                let direction = s.steps > 0 ? 1 : -1
                s.steps -= Double(direction)
                tick()
                if !isEditorInFront { runner.step(s.config, edge: edge, direction: direction) }
            }
            slider = s
            return showSlider()
        }
        let now = detent()
        if now != s.detent { tick(); slider?.detent = now }
        showSlider()
    }

    private func endSlider() {
        if slider?.config.kind == .trackPosition { scrubber?.commit() }
        scrubber = nil
        slider = nil
        runner.endSteps()
        fade(after: 0.6)
    }

    private func showSlider() {
        guard let s = slider else { return }
        let level = s.config.kind == .trackPosition ? scrubber?.position : s.value
        live.pad.levels[s.edge] = level
        let readout: String
        switch s.config.kind {
        case .trackPosition: readout = scrubber?.clock ?? ""
        case let kind where kind.isLevel: readout = level.map { String(Int(($0 * 100).rounded())) } ?? "n/a"
        default: readout = ""
        }
        card(.slider(s.edge, s.config, readout: readout))
    }

    // MARK: Feedback

    private func tick() {
        guard store.config.preferences.haptics else { return }
        if !HPHapticTick(locked { hapticDevice }) {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    private func card(_ card: HUDCard) {
        cardTimer?.invalidate()
        cardTimer = nil
        if live.card != card { live.card = card }
    }

    private func fade(after delay: TimeInterval) {
        cardTimer?.invalidate()
        cardTimer = .scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in self?.live.card = .none }
    }
}

#if DEBUG
extension PadController {
    /// For pictures: looks allowed and connected without starting anything.
    func pretendReady() { isTrusted = true; trackpads = 1 }
}
#endif
