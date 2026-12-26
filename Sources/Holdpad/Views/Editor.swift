import AppKit
import HoldpadCore
import SwiftUI

/// One layout: the pad in the middle, the picked part's settings beside it.
struct EditorPage: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var controller: PadController
    @ObservedObject var live: LiveState
    let id: UUID
    @State var part = PadPart.buttons
    @State private var buttonID: UUID?
    @State private var isTeaching = false

    var body: some View {
        if let layout = store.layout(id) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    header(layout)
                    if !controller.isTrusted { PermissionCard().padding(.top, 18) }
                    Spacer(minLength: 20)
                    PadSurface(layout: layout, metrics: store.config.preferences.metrics, shapes: store.config.shapes, live: live.pad,
                               part: part, buttonID: buttonID ?? layout.buttons.first?.id) { part = $0; if let id = $1 { buttonID = id } }
                        .frame(maxWidth: 720)
                    Spacer(minLength: 20)
                    TryHint(live: live)
                }
                .padding(28)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                Inspector(layout: layout, part: $part, buttonID: $buttonID, isTeaching: $isTeaching)
                    .frame(width: 304)
            }
            .sheet(isPresented: $isTeaching) { TeachSheet(live: live, layoutID: id) }
            .onAppear { controller.editing = id }
            .onChange(of: id) { controller.editing = id; buttonID = nil }
            .onDisappear { controller.editing = nil }
        }
    }

    private func header(_ layout: PadLayout) -> some View {
        HStack(spacing: 12) {
            LayoutIcon(layout: layout, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(layout.name).font(Theme.title)
                Text(layout.bundleID == nil ? "Used in every app without a layout of its own" : "Takes over while \(layout.name) is in front")
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

struct LayoutIcon: View {
    var layout: PadLayout
    var size: CGFloat
    var body: some View {
        if let id = layout.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: size, height: size)
        } else {
            Image(systemName: layout.bundleID == nil ? "square.grid.2x2.fill" : "app.dashed")
                .font(.system(size: size * 0.5, weight: .medium)).foregroundStyle(Theme.accent).frame(width: size, height: size)
        }
    }
}

/// Says what to do, and what's happening once you do it.
private struct TryHint: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var controller: PadController
    @ObservedObject var live: LiveState

    var body: some View {
        HStack(spacing: 10) {
            KeyCap(text: store.config.preferences.trigger.display, lit: live.pad.held)
            Text(message).foregroundStyle(.secondary).contentTransition(.opacity)
        }
        .frame(height: 34)
        .animation(.easeOut(duration: 0.15), value: message)
    }

    private var message: String {
        if controller.trackpads == 0 { return "No trackpad found. Connect one to use Holdpad." }
        if !store.config.preferences.isOn { return "Holdpad is turned off." }
        if !controller.isTrusted { return "The key starts working once you allow Holdpad." }
        switch live.card {
        case .slider(_, let slider, let readout): return readout.isEmpty ? slider.kind.title : "\(slider.kind.title) \(readout)"
        case .buttons:
            if let index = live.pad.pressed, live.layout.buttons.indices.contains(index) { return live.layout.buttons[index].title }
            return "Tap to press"
        case .stroke: return "Drawing…"
        case .matched(let shape, let action): return "\(shape.name): \(action.title)"
        case .noMatch: return "No match, so nothing runs"
        case .none: return live.pad.held ? "Slide an edge, tap a button or draw" : "Hold the key to try this layout right here"
        }
    }
}

struct KeyCap: View {
    var text: String
    var lit = false
    var body: some View {
        Text(text).font(.system(size: 13, weight: .semibold))
            .foregroundStyle(lit ? Color.black : .primary)
            .padding(.horizontal, 11).frame(minWidth: 30, minHeight: 28)
            .background(lit ? AnyShapeStyle(Theme.lamp) : AnyShapeStyle(.quaternary), in: .rect(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.primary.opacity(0.12)))
    }
}

struct PermissionCard: View {
    @EnvironmentObject var controller: PadController

    /// Apple renamed this permission in macOS 27.
    static var name: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        if v.majorVersion < 27 { return "Accessibility" }
        return v.majorVersion == 27 && v.minorVersion < 3 ? "Device Control and Data Access" : "System & App Protection Override"
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "hand.raised.fill").font(.system(size: 20)).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text("Allow Holdpad to hold the pointer").fontWeight(.semibold)
                Text("It keeps the pointer still and presses keys for you while the key is down. In System Settings › Privacy & Security › \(Self.name), turn on Holdpad.")
                    .foregroundStyle(.secondary).lineLimit(4)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            Button("Open Settings") { Self.request() }.fixedSize().buttonStyle(.borderedProminent).tint(Theme.accent)
        }
        .card()
    }

    static func request() {
        // Adds Holdpad to the list, then opens it.
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

// MARK: - Inspector

private struct Inspector: View {
    @EnvironmentObject var store: Store
    let layout: PadLayout
    @Binding var part: PadPart
    @Binding var buttonID: UUID?
    @Binding var isTeaching: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(spacing: 2) {
                    row(.buttons, "Buttons", "rectangle.split.3x1", \.buttonsOn)
                    row(.slider(.left), "Left edge", "rectangle.leadinghalf.inset.filled", \.left.isOn)
                    row(.slider(.right), "Right edge", "rectangle.trailinghalf.inset.filled", \.right.isOn)
                    row(.slider(.bottom), "Bottom edge", "rectangle.bottomhalf.inset.filled", \.bottom.isOn)
                    row(.canvas, "Shapes", "scribble", \.drawOn)
                }
                Group {
                    switch part {
                    case .slider(let edge): SliderSettings(edge: edge, slider: bind(\.[edge]))
                    case .buttons: ButtonSettings(buttons: bind(\.buttons), picked: $buttonID)
                    case .canvas: ShapeSettings(layout: layout, isTeaching: $isTeaching)
                    }
                }
                .disabled(!isOn)
                .opacity(isOn ? 1 : 0.45)
            }
            .padding(18)
        }
        .background(.background.secondary)
    }

    private var isOn: Bool {
        switch part { case .slider(let edge): layout[edge].isOn; case .buttons: layout.buttonsOn; case .canvas: layout.drawOn }
    }

    private func bind<T>(_ path: WritableKeyPath<PadLayout, T>) -> Binding<T> {
        Binding(get: { (store.layout(layout.id) ?? layout)[keyPath: path] },
                set: { value in store.update(layout.id) { $0[keyPath: path] = value } })
    }

    private func row(_ item: PadPart, _ title: String, _ symbol: String, _ on: WritableKeyPath<PadLayout, Bool>) -> some View {
        HStack {
            Button { part = item } label: {
                HStack(spacing: 9) {
                    Image(systemName: symbol).frame(width: 20).foregroundStyle(part == item ? Theme.accent : .secondary)
                    Text(title).fontWeight(part == item ? .semibold : .regular)
                    Spacer()
                }.contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(part == item ? .isSelected : [])
            Toggle(title, isOn: Binding(get: { layout[keyPath: on] }, set: { value in
                store.update(layout.id) { $0[keyPath: on] = value }
                part = item
            })).labelsHidden().toggleStyle(.switch).controlSize(.mini).tint(Theme.accent)
        }
        .padding(.horizontal, 10).frame(height: 34)
        .background(part == item ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8, style: .continuous))
    }
}

private struct SliderSettings: View {
    let edge: PadEdge
    @Binding var slider: PadSlider

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(edge.title).font(Theme.heading)
            Picker("Controls", selection: $slider.kind) {
                ForEach(SliderKind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            if slider.kind == .custom {
                VStack(alignment: .leading, spacing: 6) {
                    Text(edge.isVertical ? "Slide up" : "Slide right").foregroundStyle(.secondary)
                    ActionField(action: $slider.up)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(edge.isVertical ? "Slide down" : "Slide left").foregroundStyle(.secondary)
                    ActionField(action: $slider.down)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Speed").foregroundStyle(.secondary)
                Slider(value: $slider.speed, in: 0.4...2) { Text("Speed") } minimumValueLabel: { Image(systemName: "tortoise") } maximumValueLabel: { Image(systemName: "hare") }
                    .labelsHidden().tint(Theme.accent)
            }
            if slider.kind == .trackPosition {
                Text("Works with Music and Spotify. macOS asks once for each.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

private struct ButtonSettings: View {
    @Binding var buttons: [PadButton]
    @Binding var picked: UUID?

    private var index: Int? { buttons.firstIndex { $0.id == picked } ?? (buttons.isEmpty ? nil : 0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(index.map { "Button \($0 + 1) of \(buttons.count)" } ?? "No buttons").font(Theme.heading)
                Spacer()
                Button("Add Button", systemImage: "plus") {
                    let new = PadButton(.none)
                    buttons.insert(new, at: index.map { $0 + 1 } ?? 0)
                    picked = new.id
                }
                .labelStyle(.iconOnly).disabled(buttons.count >= PadLayout.maxButtons)
                .help(buttons.count >= PadLayout.maxButtons ? "Eight is the most that fit" : "Add a button after this one")
            }
            if let index {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tap to").foregroundStyle(.secondary)
                    ActionField(action: $buttons[index].action)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Name").foregroundStyle(.secondary)
                    TextField(buttons[index].action.title, text: $buttons[index].label)
                }
                if (2...PadLayout.maxWeightedButtons).contains(buttons.count) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Width").foregroundStyle(.secondary)
                        Slider(value: $buttons[index].weight, in: 0.5...3).tint(Theme.accent).accessibilityLabel("Width")
                    }
                }
                HStack {
                    Button("Move Left", systemImage: "arrow.left") { move(index, -1) }.disabled(index == 0)
                    Button("Move Right", systemImage: "arrow.right") { move(index, 1) }.disabled(index == buttons.count - 1)
                    Spacer()
                    Button("Remove", role: .destructive) {
                        let next = index + 1 < buttons.count ? buttons[index + 1].id : index > 0 ? buttons[index - 1].id : nil
                        buttons.remove(at: index)
                        picked = next
                    }
                }.labelStyle(.iconOnly)
            }
        }
    }

    private func move(_ index: Int, _ by: Int) {
        picked = buttons[index].id
        buttons.swapAt(index, index + by)
    }
}

private struct ShapeSettings: View {
    @EnvironmentObject var store: Store
    let layout: PadLayout
    @Binding var isTeaching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Shapes").font(Theme.heading)
            if store.config.shapes.isEmpty { Text("Teach Holdpad a shape, then pick what drawing it does.").foregroundStyle(.secondary) }
            ForEach(store.config.shapes) { shape in
                HStack(alignment: .top, spacing: 12) {
                    ShapeTile(shape: shape, size: 44)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(shape.name).fontWeight(.medium)
                        ActionField(action: Binding(
                            get: { layout.shapeActions[shape.id] ?? .none },
                            set: { value in store.update(layout.id) { $0.shapeActions[shape.id] = value } }))
                    }
                }
            }
            Button("Teach a New Shape…", systemImage: "scribble.variable") { isTeaching = true }
        }
    }
}

struct ShapeTile: View {
    var shape: PadShape
    var size: CGFloat
    var body: some View {
        ShapeGlyph(shape: shape).stroke(Theme.lamp, style: .init(lineWidth: max(size * 0.05, 2), lineCap: .round, lineJoin: .round))
            .padding(size * 0.24).frame(width: size, height: size)
            .background(LinearGradient(colors: [Theme.glassTop, Theme.glassBottom], startPoint: .top, endPoint: .bottom),
                        in: .rect(cornerRadius: size * 0.2, style: .continuous))
            .accessibilityHidden(true)
    }
}
