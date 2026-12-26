import CoreGraphics
import Foundation

public enum PadEdge: String, Codable, CaseIterable, Identifiable {
    case left, right, bottom
    public var id: String { rawValue }
    public var isVertical: Bool { self != .bottom }
    public var title: String { rawValue.capitalized + " edge" }
}

public struct PadSlider: Codable, Hashable {
    public var isOn = true
    public var kind: SliderKind
    public var speed = 1.0
    /// Used by `.custom`: up (or right), and down (or left).
    public var up: PadAction = .none
    public var down: PadAction = .none
    public init(_ kind: SliderKind, isOn: Bool = true, up: PadAction = .none, down: PadAction = .none) {
        self.kind = kind; self.isOn = isOn; self.up = up; self.down = down
    }
}

public struct PadButton: Codable, Hashable, Identifiable {
    public var id = UUID()
    public var action: PadAction
    public var label = ""
    public var weight = 1.0
    public init(_ action: PadAction, weight: Double = 1) { self.action = action; self.weight = weight }
    public var title: String { label.isEmpty ? action.title : label }
}

public enum Zone: Hashable {
    case slider(PadEdge), button(Int), canvas
}

public struct PadMetrics: Codable, Hashable {
    public var side = 0.13
    public var top = 0.24
    public var bottom = 0.17
    public init() {}
    public init(scale: Double) { side *= scale; top *= scale; bottom *= scale }
}

public struct PadLayout: Codable, Hashable, Identifiable {
    public static let maxButtons = 8
    public static let maxWeightedButtons = 3

    public var id = UUID()
    public var name: String
    /// nil for the layout used everywhere else.
    public var bundleID: String?
    public var left = PadSlider(.brightness)
    public var right = PadSlider(.volume)
    public var bottom = PadSlider(.scroll, isOn: false)
    public var buttonsOn = true
    public var buttons: [PadButton]
    public var drawOn = true
    /// Shape id → what drawing it does.
    public var shapeActions: [UUID: PadAction] = [:]

    public init(name: String, bundleID: String? = nil, buttons: [PadButton]) {
        self.name = name; self.bundleID = bundleID; self.buttons = buttons
    }

    public subscript(edge: PadEdge) -> PadSlider {
        get { switch edge { case .left: left; case .right: right; case .bottom: bottom } }
        set { switch edge { case .left: left = newValue; case .right: right = newValue; case .bottom: bottom = newValue } }
    }

    public var hasButtons: Bool { buttonsOn && !buttons.isEmpty }

    /// Widths only count while there are few enough buttons for them to be useful.
    private var weights: [Double] {
        buttons.count <= Self.maxWeightedButtons ? buttons.map { max($0.weight, 0.2) } : buttons.map { _ in 1 }
    }

    /// Area of a zone in unit coordinates, origin at the bottom left like the trackpad's own.
    public func rect(of zone: Zone, _ m: PadMetrics) -> CGRect {
        let ceiling = hasButtons ? 1 - m.top : 1
        let l = left.isOn ? m.side : 0, r = right.isOn ? m.side : 0
        let floor = bottom.isOn ? m.bottom : 0
        switch zone {
        case .slider(.left): return CGRect(x: 0, y: 0, width: m.side, height: ceiling)
        case .slider(.right): return CGRect(x: 1 - m.side, y: 0, width: m.side, height: ceiling)
        case .slider(.bottom): return CGRect(x: l, y: 0, width: 1 - l - r, height: m.bottom)
        case .canvas: return CGRect(x: l, y: floor, width: 1 - l - r, height: ceiling - floor)
        case .button(let index):
            guard buttons.indices.contains(index) else { return .null }
            let w = weights, total = w.reduce(0, +)
            return CGRect(x: w[..<index].reduce(0, +) / total, y: 1 - m.top, width: w[index] / total, height: m.top)
        }
    }

    /// The part of the pad under a point, or nil where that part is turned off.
    public func zone(at p: CGPoint, _ m: PadMetrics) -> Zone? {
        if hasButtons, p.y >= 1 - m.top {
            let index = buttons.indices.first { p.x < rect(of: .button($0), m).maxX }
            return .button(index ?? buttons.count - 1)
        }
        if left.isOn, p.x <= m.side { return .slider(.left) }
        if right.isOn, p.x >= 1 - m.side { return .slider(.right) }
        if bottom.isOn, p.y <= m.bottom { return .slider(.bottom) }
        return drawOn ? .canvas : nil
    }
}

/// A shape the user taught the app: a few examples, one stroke each, x already scaled by the pad's aspect.
public struct PadShape: Codable, Hashable, Identifiable {
    public var id = UUID()
    public var name: String
    public var samples: [[CGPoint]]
    public init(id: UUID = UUID(), name: String, samples: [[CGPoint]]) {
        self.id = id; self.name = name; self.samples = samples
    }
}

public enum HoldKey: String, Codable, CaseIterable, Hashable {
    case fn, leftControl, leftOption, leftCommand, rightCommand, rightOption, rightControl, leftShift, rightShift

    /// Device-dependent bit in a flagsChanged event.
    public var flag: UInt64 {
        switch self {
        case .leftControl: 0x1
        case .leftShift: 0x2
        case .rightShift: 0x4
        case .leftCommand: 0x8
        case .rightCommand: 0x10
        case .leftOption: 0x20
        case .rightOption: 0x40
        case .rightControl: 0x2000
        case .fn: 0x800000
        }
    }
    public var symbol: String {
        switch self {
        case .fn: "fn"
        case .leftControl, .rightControl: "⌃"
        case .leftOption, .rightOption: "⌥"
        case .leftCommand, .rightCommand: "⌘"
        case .leftShift, .rightShift: "⇧"
        }
    }
    var twin: HoldKey {
        switch self {
        case .fn: .fn
        case .leftControl: .rightControl
        case .rightControl: .leftControl
        case .leftOption: .rightOption
        case .rightOption: .leftOption
        case .leftCommand: .rightCommand
        case .rightCommand: .leftCommand
        case .leftShift: .rightShift
        case .rightShift: .leftShift
        }
    }
    var isLeft: Bool { rawValue.hasPrefix("left") }
}

public struct HoldTrigger: Codable, Hashable {
    public var keys: Set<HoldKey>
    /// Left and right versions of a key count as the same.
    public var eitherSide: Bool
    public init(keys: Set<HoldKey> = [.rightCommand], eitherSide: Bool = false) {
        self.keys = keys; self.eitherSide = eitherSide
    }

    /// True when exactly these keys are down. An extra modifier means the user is after a shortcut.
    public func matches(flags: UInt64) -> Bool {
        let down = Set(HoldKey.allCases.filter { flags & $0.flag != 0 })
        guard !keys.isEmpty else { return false }
        if !eitherSide { return down == keys }
        func fold(_ set: Set<HoldKey>) -> Set<HoldKey> { Set(set.map { $0.isLeft ? $0 : $0.twin }) }
        return fold(down) == fold(keys)
    }

    public var display: String {
        let ordered = HoldKey.allCases.filter(keys.contains)
        return ordered.map { key in
            if key == .fn || eitherSide { return key.symbol }
            return (key.isLeft ? "left " : "right ") + key.symbol
        }.joined(separator: " + ")
    }
}
