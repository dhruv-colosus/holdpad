import AppKit
import Carbon.HIToolbox
import CTrackpad
import HoldpadCore

/// Performs actions. Main thread only.
final class ActionRunner {
    /// The app to go back to for "Last App".
    var previousApp: NSRunningApplication?
    private let output: (CGEvent) -> Void
    private var switcherOpen = false
    private lazy var keyboard = KeyboardMap()

    init(post: @escaping (CGEvent) -> Void) { output = post }

    func run(_ action: PadAction) {
        switch action {
        case .none: break
        case .system(let action): run(action)
        case .keys(let keys, _): if let keys { press(keys) }
        case .text(let text): type(text)
        case .open(let target): open(target)
        case .shortcut(let name): if !name.isEmpty { launch("/usr/bin/shortcuts", ["run", name]) }
        }
    }

    private func run(_ action: SystemAction) {
        if let keys = action.keystroke { return press(keys) }
        switch action {
        case .playPause: mediaKey(NX_KEYTYPE_PLAY)
        case .nextTrack: mediaKey(NX_KEYTYPE_NEXT)
        case .previousTrack: mediaKey(NX_KEYTYPE_PREVIOUS)
        case .volumeUp: nudge(.volume, 1 / 16)
        case .volumeDown: nudge(.volume, -1 / 16)
        case .mute: Volume.isMuted.toggle()
        case .brightnessUp: nudge(.brightness, 1 / 16)
        case .brightnessDown: nudge(.brightness, -1 / 16)
        case .sleepDisplay: launch("/usr/bin/pmset", ["displaysleepnow"])
        case .missionControl: _ = HPDockNotify("com.apple.expose.awake" as CFString)
        case .appWindows: _ = HPDockNotify("com.apple.expose.front.awake" as CFString)
        case .showDesktop: _ = HPDockNotify("com.apple.showdesktop.awake" as CFString)
        case .lastApp: previousApp?.activate()
        default: break
        }
    }

    private func nudge(_ kind: SliderKind, _ amount: Double) {
        guard let level = Levels.read(kind) else { return }
        Levels.write(kind, min(max(level + amount, 0), 1))
    }

    // MARK: Slider steps

    /// `direction` is +1 for up or right. Lists read top to bottom, so on a side edge up means previous.
    func step(_ slider: PadSlider, edge: PadEdge, direction: Int) {
        let next = edge.isVertical ? direction < 0 : direction > 0
        switch slider.kind {
        case .zoom: press(direction > 0 ? Keystroke("=", .command) : Keystroke("-", .command))
        case .switchTabs: run(next ? .nextTab : .previousTab)
        case .switchDesktops: run(next ? .desktopRight : .desktopLeft)
        case .undoRedo: run(direction > 0 ? .redo : .undo)
        case .custom: run(direction > 0 ? slider.up : slider.down)
        case .switchApps:
            if !switcherOpen { post(key: UInt16(kVK_Command), down: true, flags: .maskCommand); switcherOpen = true }
            press(Keystroke(code: UInt16(kVK_Tab), next ? .command : [.command, .shift]))
        default: break
        }
    }

    func scroll(_ travel: Double) {
        guard let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1,
                                  wheel1: Int32(travel * 1800), wheel2: 0, wheel3: 0) else { return }
        // Without this the held key would turn it into, say, a zoom.
        event.flags = []
        send(event)
    }

    /// Lets go of ⌘, which picks the app the switcher is on.
    func endSteps() {
        guard switcherOpen else { return }
        post(key: UInt16(kVK_Command), down: false, flags: [])
        switcherOpen = false
    }

    // MARK: Keys

    private let source = CGEventSource(stateID: .privateState)

    private func send(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: EventTap.signature)
        output(event)
    }

    private func post(key: UInt16, down: Bool, flags: CGEventFlags) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { return }
        event.flags = flags
        send(event)
    }

    func press(_ keys: Keystroke) {
        guard let code = keys.keyCode ?? keys.character.flatMap(keyboard.code) else { return NSSound.beep() }
        var flags: CGEventFlags = []
        if keys.modifiers.contains(.command) { flags.insert(.maskCommand) }
        if keys.modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if keys.modifiers.contains(.control) { flags.insert(.maskControl) }
        if keys.modifiers.contains(.shift) { flags.insert(.maskShift) }
        if (123...126).contains(code) { flags.formUnion([.maskNumericPad, .maskSecondaryFn]) }
        post(key: code, down: true, flags: flags)
        post(key: code, down: false, flags: flags)
    }

    private func type(_ text: String) {
        let units = Array(text.utf16)
        for start in stride(from: 0, to: units.count, by: 20) {
            let chunk = Array(units[start..<min(start + 20, units.count)])
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                event.flags = []
                event.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                send(event)
            }
        }
    }

    private func mediaKey(_ key: Int32) {
        for down in [true, false] {
            let data = (Int(key) << 16) | ((down ? 0xA : 0xB) << 8)
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: down ? 0xA00 : 0xB00),
                                           timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: data, data2: -1)
            if let event = event?.cgEvent { send(event) }
        }
    }

    // MARK: Opening

    private func open(_ target: OpenTarget) {
        switch target.kind {
        case .link:
            let text = target.value.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, let url = URL(string: text.contains(":") ? text : "https://" + text) else { return NSSound.beep() }
            NSWorkspace.shared.open(url)
        case .app:
            NSWorkspace.shared.openApplication(at: URL(filePath: target.value), configuration: .init())
        case .file, .folder:
            NSWorkspace.shared.open(URL(filePath: target.value))
        }
    }

    private func launch(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        try? process.run()
    }
}

/// Finds the key that types a character on the current keyboard layout.
final class KeyboardMap {
    private var codes: [String: UInt16] = [:]
    private var observer: NSObjectProtocol?

    init() {
        load()
        observer = DistributedNotificationCenter.default().addObserver(
            forName: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main
        ) { [weak self] _ in self?.load() }
    }

    /// Where punctuation sits on a US keyboard, for layouts that can't type it directly.
    private static let positions: [String: UInt16] = [
        "`": 50, "-": 27, "=": 24, "[": 33, "]": 30, "\\": 42, ";": 41, "'": 39, ",": 43, ".": 47, "/": 44,
    ]

    func code(_ character: String) -> UInt16? { codes[character.lowercased()] ?? Self.positions[character] }

    private func load() {
        codes = [:]
        guard let input = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(input, kTISPropertyUnicodeKeyLayoutData) else { return }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        data.withUnsafeBytes { bytes in
            let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress!
            for code in UInt16(0)..<128 where !(65...92).contains(code) || code == 93 {   // skip the number pad
                var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
                guard UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                     OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &chars) == noErr,
                      length > 0, chars[0] > 32 else { continue }
                let character = String(utf16CodeUnits: chars, count: length).lowercased()
                if codes[character] == nil { codes[character] = code }
            }
        }
    }
}
