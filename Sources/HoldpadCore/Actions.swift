import Foundation

public struct KeyModifiers: OptionSet, Codable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let command = KeyModifiers(rawValue: 1)
    public static let option = KeyModifiers(rawValue: 2)
    public static let control = KeyModifiers(rawValue: 4)
    public static let shift = KeyModifiers(rawValue: 8)

    public var symbols: String {
        (contains(.control) ? "⌃" : "") + (contains(.option) ? "⌥" : "")
            + (contains(.shift) ? "⇧" : "") + (contains(.command) ? "⌘" : "")
    }
}

/// A key press. Letters are stored as characters, so they follow the keyboard layout in use;
/// keys that print nothing (arrows, Return) are stored as key codes.
public struct Keystroke: Codable, Hashable {
    public var character: String?
    public var keyCode: UInt16?
    public var modifiers: KeyModifiers

    public init(_ character: String, _ modifiers: KeyModifiers = []) {
        self.character = character; self.modifiers = modifiers
    }
    public init(code: UInt16, _ modifiers: KeyModifiers = []) {
        self.keyCode = code; self.modifiers = modifiers
    }

    public static let named: [UInt16: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 76: "⌤", 115: "↖", 116: "⇞", 117: "⌦",
        119: "↘", 121: "⇟", 123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]

    public var display: String {
        modifiers.symbols + (character?.uppercased() ?? keyCode.map { Self.named[$0] ?? "Key \($0)" } ?? "")
    }
}

public enum ActionCategory: String, CaseIterable, Identifiable {
    case media = "Music and sound", screen = "Screen", mac = "Your Mac"
    case editing = "Editing", windows = "Tabs and windows"
    public var id: String { rawValue }
    public var actions: [SystemAction] { SystemAction.allCases.filter { $0.category == self } }
}

public enum SystemAction: String, Codable, CaseIterable, Identifiable {
    case playPause, nextTrack, previousTrack, volumeUp, volumeDown, mute
    case brightnessUp, brightnessDown, sleepDisplay, lockScreen, screenshotArea, screenshotFull, screenshotTools
    case missionControl, appWindows, showDesktop, spotlight, desktopLeft, desktopRight
    case copy, paste, cut, undo, redo, selectAll
    case newTab, closeTab, reopenTab, nextTab, previousTab, back, forward, reload, minimize, fullScreen, lastApp

    public var id: String { rawValue }

    private var info: (String, String, ActionCategory) {
        switch self {
        case .playPause: ("Play/Pause", "playpause.fill", .media)
        case .nextTrack: ("Next Track", "forward.fill", .media)
        case .previousTrack: ("Previous Track", "backward.fill", .media)
        case .volumeUp: ("Volume Up", "speaker.wave.3.fill", .media)
        case .volumeDown: ("Volume Down", "speaker.wave.1.fill", .media)
        case .mute: ("Mute", "speaker.slash.fill", .media)
        case .brightnessUp: ("Brightness Up", "sun.max.fill", .screen)
        case .brightnessDown: ("Brightness Down", "sun.min.fill", .screen)
        case .sleepDisplay: ("Sleep Display", "moon.zzz.fill", .screen)
        case .lockScreen: ("Lock Screen", "lock.fill", .screen)
        case .screenshotArea: ("Capture Area", "crop", .screen)
        case .screenshotFull: ("Capture Screen", "camera.viewfinder", .screen)
        case .screenshotTools: ("Screenshot Tools", "record.circle", .screen)
        case .missionControl: ("Mission Control", "rectangle.3.group", .mac)
        case .appWindows: ("App Windows", "macwindow.on.rectangle", .mac)
        case .showDesktop: ("Show Desktop", "menubar.dock.rectangle", .mac)
        case .spotlight: ("Spotlight", "magnifyingglass", .mac)
        case .desktopLeft: ("Desktop to the Left", "arrow.left.square", .mac)
        case .desktopRight: ("Desktop to the Right", "arrow.right.square", .mac)
        case .copy: ("Copy", "doc.on.doc", .editing)
        case .paste: ("Paste", "doc.on.clipboard", .editing)
        case .cut: ("Cut", "scissors", .editing)
        case .undo: ("Undo", "arrow.uturn.backward", .editing)
        case .redo: ("Redo", "arrow.uturn.forward", .editing)
        case .selectAll: ("Select All", "selection.pin.in.out", .editing)
        case .newTab: ("New Tab", "plus.square", .windows)
        case .closeTab: ("Close Tab", "xmark.square", .windows)
        case .reopenTab: ("Reopen Tab", "arrow.uturn.left.square", .windows)
        case .nextTab: ("Next Tab", "arrow.right.to.line", .windows)
        case .previousTab: ("Previous Tab", "arrow.left.to.line", .windows)
        case .back: ("Back", "chevron.left", .windows)
        case .forward: ("Forward", "chevron.right", .windows)
        case .reload: ("Reload", "arrow.clockwise", .windows)
        case .minimize: ("Minimize", "minus.square", .windows)
        case .fullScreen: ("Full Screen", "arrow.up.left.and.arrow.down.right", .windows)
        case .lastApp: ("Last App", "arrow.left.arrow.right", .windows)
        }
    }
    public var title: String { info.0 }
    public var symbol: String { info.1 }
    public var category: ActionCategory { info.2 }

    /// The shortcut that performs this action, for actions that are plain shortcuts.
    public var keystroke: Keystroke? {
        switch self {
        case .lockScreen: Keystroke("q", [.control, .command])
        case .screenshotArea: Keystroke("4", [.shift, .command])
        case .screenshotFull: Keystroke("3", [.shift, .command])
        case .screenshotTools: Keystroke("5", [.shift, .command])
        case .spotlight: Keystroke(code: 49, .command)
        case .desktopLeft: Keystroke(code: 123, .control)
        case .desktopRight: Keystroke(code: 124, .control)
        case .copy: Keystroke("c", .command)
        case .paste: Keystroke("v", .command)
        case .cut: Keystroke("x", .command)
        case .undo: Keystroke("z", .command)
        case .redo: Keystroke("z", [.shift, .command])
        case .selectAll: Keystroke("a", .command)
        case .newTab: Keystroke("t", .command)
        case .closeTab: Keystroke("w", .command)
        case .reopenTab: Keystroke("t", [.shift, .command])
        case .nextTab: Keystroke(code: 48, .control)
        case .previousTab: Keystroke(code: 48, [.control, .shift])
        case .back: Keystroke("[", .command)
        case .forward: Keystroke("]", .command)
        case .reload: Keystroke("r", .command)
        case .minimize: Keystroke("m", .command)
        case .fullScreen: Keystroke("f", [.control, .command])
        default: nil
        }
    }
}

public struct OpenTarget: Codable, Hashable {
    public enum Kind: String, Codable { case app, file, folder, link }
    public var kind: Kind
    public var value: String
    public init(kind: Kind, value: String) { self.kind = kind; self.value = value }
    public var name: String {
        if kind == .link { return URL(string: value)?.host ?? (value.isEmpty ? "Link" : value) }
        return URL(fileURLWithPath: value).deletingPathExtension().lastPathComponent
    }
}

public enum PadAction: Codable, Hashable {
    case none
    case system(SystemAction)
    case keys(Keystroke?, name: String)
    case text(String)
    case open(OpenTarget)
    case shortcut(String)

    public var title: String {
        switch self {
        case .none: "Nothing"
        case .system(let action): action.title
        case .keys(let keys, let name): name.isEmpty ? (keys?.display ?? "Shortcut") : name
        case .text(let text): text.isEmpty ? "Type Text" : "“\(text.prefix(14))\(text.count > 14 ? "…" : "")”"
        case .open(let target): target.name
        case .shortcut(let name): name.isEmpty ? "Run Shortcut" : name
        }
    }

    public var symbol: String {
        switch self {
        case .none: "circle.dashed"
        case .system(let action): action.symbol
        case .keys: "command"
        case .text: "character.cursor.ibeam"
        case .open(let target):
            switch target.kind {
            case .app: "app.fill"
            case .file: "doc.fill"
            case .folder: "folder.fill"
            case .link: "link"
            }
        case .shortcut: "square.2.layers.3d.fill"
        }
    }

    /// True when the action presses keys in whatever app is in front.
    public var pressesKeys: Bool {
        switch self {
        case .system(let action): action.keystroke != nil
        case .keys, .text: true
        default: false
        }
    }
}

public enum SliderKind: String, Codable, CaseIterable, Identifiable {
    case volume, brightness, keyboardBrightness, scroll, zoom, switchApps, switchTabs, switchDesktops
    case undoRedo, trackPosition, custom
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .volume: "Volume"
        case .brightness: "Brightness"
        case .keyboardBrightness: "Keyboard Brightness"
        case .scroll: "Scroll"
        case .zoom: "Zoom"
        case .switchApps: "Switch Apps"
        case .switchTabs: "Switch Tabs"
        case .switchDesktops: "Switch Desktops"
        case .undoRedo: "Undo and Redo"
        case .trackPosition: "Place in Track"
        case .custom: "Two Actions"
        }
    }
    public var symbol: String {
        switch self {
        case .volume: "speaker.wave.2.fill"
        case .brightness: "sun.max.fill"
        case .keyboardBrightness: "light.max"
        case .scroll: "arrow.up.and.down"
        case .zoom: "plus.magnifyingglass"
        case .switchApps: "square.stack.3d.up.fill"
        case .switchTabs: "rectangle.on.rectangle"
        case .switchDesktops: "rectangle.split.3x1"
        case .undoRedo: "arrow.uturn.backward.circle"
        case .trackPosition: "waveform"
        case .custom: "arrow.up.arrow.down"
        }
    }
    /// Has a level from 0 to 1, as opposed to moving in steps.
    public var isLevel: Bool {
        switch self {
        case .volume, .brightness, .keyboardBrightness, .trackPosition: true
        default: false
        }
    }
    /// Finger travel, as a fraction of the slider, for one step.
    public var stepTravel: Double {
        switch self {
        case .switchDesktops: 0.28
        case .switchApps, .switchTabs, .undoRedo: 0.11
        default: 0.08
        }
    }
}
