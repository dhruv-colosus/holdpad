import HoldpadCore
import SwiftUI

/// The part of the pad picked in the editor.
enum PadPart: Hashable {
    case slider(PadEdge), buttons, canvas
}

/// The trackpad, drawn from a layout. The editor, the templates and the indicator all use this one view.
struct PadSurface: View {
    var layout: PadLayout
    var metrics = PadMetrics()
    var shapes: [PadShape] = []
    var live = LivePad()
    /// Small previews leave out words.
    var isCompact = false
    var part: PadPart?
    var buttonID: UUID?
    var onPick: ((PadPart, UUID?) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let gap = max(size.width * 0.009, 1.5)
            ZStack(alignment: .topLeading) {
                glass(size)
                ForEach(PadEdge.allCases) { edge in
                    if layout[edge].isOn {
                        place(.slider(edge), size, gap) { sliderZone(edge, $0) }
                    }
                }
                if layout.drawOn { place(.canvas, size, gap) { canvasZone($0) } }
                if layout.hasButtons {
                    ForEach(Array(layout.buttons.enumerated()), id: \.element.id) { index, button in
                        place(.button(index), size, gap) { buttonZone(index, button, $0) }
                    }
                }
                strokeLine(size)
                fingers(size)
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: layout)
        }
        .aspectRatio(1.6, contentMode: .fit)
        .environment(\.colorScheme, .dark)
    }

    private func corner(_ size: CGSize) -> CGFloat { size.width * 0.04 }

    private func glass(_ size: CGSize) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner(size), style: .continuous)
        return shape
            .fill(LinearGradient(colors: [Theme.glassTop, Theme.glassBottom], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1))
            .overlay(shape.strokeBorder(Theme.lamp.opacity(live.held ? 0.75 : 0), lineWidth: 1.5))
            .shadow(color: Theme.lamp.opacity(live.held ? 0.35 : 0), radius: size.width * 0.04)
            .shadow(color: .black.opacity(isCompact ? 0.12 : 0.28), radius: isCompact ? 3 : 18, y: isCompact ? 1 : 10)
            .animation(.easeOut(duration: 0.18), value: live.held)
    }

    /// Puts a zone where the engine has it. The engine counts y from the bottom, the screen from the top.
    private func place<V: View>(_ zone: Zone, _ size: CGSize, _ gap: CGFloat, @ViewBuilder _ content: (CGSize) -> V) -> some View {
        let unit = layout.rect(of: zone, metrics)
        let inner = CGRect(x: gap, y: gap, width: size.width - 2 * gap, height: size.height - 2 * gap)
        let frame = CGRect(x: inner.minX + unit.minX * inner.width, y: inner.minY + (1 - unit.maxY) * inner.height,
                           width: unit.width * inner.width, height: unit.height * inner.height).insetBy(dx: gap / 2, dy: gap / 2)
        let inside = CGSize(width: max(frame.width, 1), height: max(frame.height, 1))
        return content(inside)
            .frame(width: inside.width, height: inside.height)
            .offset(x: frame.minX, y: frame.minY)
    }

    private func isPicked(_ zone: Zone) -> Bool {
        switch zone {
        case .slider(let edge): part == .slider(edge)
        case .canvas: part == .canvas
        case .button(let index): part == .buttons && layout.buttons[index].id == buttonID
        }
    }

    /// The etched well every zone sits in.
    private func well(_ zone: Zone, _ size: CGSize, lit: Bool = false) -> some View {
        let radius = min(size.width, size.height) * 0.16
        let shape = RoundedRectangle(cornerRadius: min(max(radius, 3), 16), style: .continuous)
        return shape
            .fill(lit ? AnyShapeStyle(Theme.lamp) : AnyShapeStyle(.black.opacity(0.26)))
            .overlay(shape.strokeBorder(.white.opacity(lit ? 0 : 0.05), lineWidth: 1))
            .overlay { if isPicked(zone) { shape.strokeBorder(Theme.lamp, lineWidth: 2) } }
            .contentShape(shape)
    }

    @ViewBuilder
    private func pickable(_ zone: Zone, label: String, _ content: some View) -> some View {
        if let onPick {
            Button {
                switch zone {
                case .slider(let edge): onPick(.slider(edge), nil)
                case .canvas: onPick(.canvas, nil)
                case .button(let index): onPick(.buttons, layout.buttons[index].id)
                }
            } label: { content }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .accessibilityAddTraits(isPicked(zone) ? .isSelected : [])
        } else {
            content.accessibilityElement(children: .ignore).accessibilityLabel(label)
        }
    }

    // MARK: Zones

    private func sliderZone(_ edge: PadEdge, _ size: CGSize) -> some View {
        let config = layout[edge]
        let active = live.zone == .slider(edge)
        let icon = min(size.width, size.height) * (isCompact ? 0.42 : 0.24)
        return pickable(.slider(edge), label: "\(edge.title): \(config.kind.title)", ZStack {
            well(.slider(edge), size)
            let marks = SliderMarks(vertical: edge.isVertical, level: config.kind.isLevel ? live.levels[edge] : nil,
                                    offset: live.travel[edge] ?? 0, active: active, coarse: isCompact)
            let glyph = Image(systemName: config.kind.symbol).font(.system(size: icon, weight: .medium))
                .foregroundStyle(active ? Theme.lamp : Theme.ink.opacity(0.75))
            if edge.isVertical {
                VStack(spacing: size.width * 0.12) {
                    marks.padding(.horizontal, size.width * 0.26)
                    glyph.frame(height: icon * 1.2)
                }.padding(.vertical, size.width * 0.18)
            } else {
                HStack(spacing: size.height * 0.2) {
                    glyph.frame(width: icon * 1.4)
                    marks.padding(.vertical, size.height * 0.28)
                }.padding(.horizontal, size.height * 0.24)
            }
        })
    }

    private func buttonZone(_ index: Int, _ button: PadButton, _ size: CGSize) -> some View {
        let lit = live.zone == .button(index) || live.pressed == index
        let icon = min(size.height * 0.30, size.width * 0.34)
        let showsLabel = !isCompact && size.width > 44
        return pickable(.button(index), label: "Button: \(button.title)", ZStack {
            well(.button(index), size, lit: lit)
            VStack(spacing: size.height * 0.09) {
                ActionIcon(action: button.action, size: icon)
                if showsLabel {
                    Text(button.title).font(.system(size: min(max(size.height * 0.135, 9), 12), weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 4)
                }
            }
            .foregroundStyle(lit ? Color.black : Theme.ink.opacity(0.88))
        }
        .scaleEffect(live.pressed == index && !reduceMotion ? 0.95 : 1)
        .animation(.snappy(duration: 0.12), value: live.pressed))
    }

    private func canvasZone(_ size: CGSize) -> some View {
        let assigned = shapes.filter { (layout.shapeActions[$0.id] ?? .none) != .none }
        let quiet = !live.stroke.isEmpty
        return pickable(.canvas, label: "Draw pad, \(assigned.count) shapes", ZStack {
            well(.canvas, size)
            DotGrid().opacity(isCompact ? 0.25 : 0.4).padding(size.width * 0.03)
            if !isCompact {
                HStack(spacing: size.width * 0.06) {
                    ForEach(assigned.prefix(4)) { shape in
                        VStack(spacing: 8) {
                            ShapeGlyph(shape: shape).stroke(Theme.ink.opacity(0.7), style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round))
                                .frame(width: size.height * 0.22, height: size.height * 0.22)
                            Text((layout.shapeActions[shape.id] ?? .none).title)
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.6)).lineLimit(1)
                        }
                    }
                    if assigned.count > 4 { Text("+\(assigned.count - 4)").foregroundStyle(Theme.ink.opacity(0.6)) }
                    if assigned.isEmpty {
                        Text("No shapes yet").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.55))
                    }
                }
                .padding(.horizontal, 12)
                .opacity(quiet ? 0.12 : 1)
                .animation(.easeOut(duration: 0.15), value: quiet)
            }
        })
    }

    // MARK: Live

    private func strokeLine(_ size: CGSize) -> some View {
        Path { path in
            path.addLines(live.stroke.map { CGPoint(x: $0.x * size.width, y: (1 - $0.y) * size.height) })
        }
        .stroke(Theme.lamp, style: .init(lineWidth: max(size.width * 0.009, 2.5), lineCap: .round, lineJoin: .round))
        .shadow(color: Theme.lamp.opacity(0.7), radius: 8)
        .allowsHitTesting(false)
    }

    private func fingers(_ size: CGSize) -> some View {
        ForEach(Array(live.touches.enumerated()), id: \.offset) { _, point in
            let d = size.width * 0.055
            Circle()
                .fill(live.held ? Theme.lamp.opacity(0.35) : .white.opacity(0.14))
                .overlay(Circle().strokeBorder(live.held ? Theme.lamp : .white.opacity(0.45), lineWidth: 1.5))
                .frame(width: d, height: d)
                .offset(x: point.x * size.width - d / 2, y: (1 - point.y) * size.height - d / 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The slider's scale. Levels light up from the bottom; sliders that move in steps roll under the finger.
struct SliderMarks: View {
    var vertical: Bool
    var level: Double?
    var offset = 0.0
    var active = false
    var coarse = false

    var body: some View {
        Canvas { context, size in
            let full = vertical ? size.height : size.width, across = vertical ? size.width : size.height
            let count = coarse ? 9 : 25
            let thickness: CGFloat = min(max(full / CGFloat(count) * 0.3, 1), 3)
            let length = full - thickness
            let spacing = length / CGFloat(count - 1)
            for i in 0..<count {
                var at = CGFloat(i) * spacing
                var color = Color.white.opacity(0.17)
                if let level {
                    if Double(i) / Double(count - 1) <= level + 0.001, level > 0 { color = Theme.lamp }
                } else {
                    at = (at + CGFloat(offset) * length).truncatingRemainder(dividingBy: length)
                    if at < 0 { at += length }
                    let fromMiddle = Double(abs(at / length - 0.5) * 2)
                    color = active ? Theme.lamp.opacity(1 - fromMiddle * 0.85) : Color.white.opacity(0.32 - 0.24 * fromMiddle)
                }
                let major = i % 6 == 0 && !coarse
                let width = across * (major ? 1 : 0.68)
                let y = vertical ? length - at : (size.height - width) / 2
                let rect = vertical
                    ? CGRect(x: (size.width - width) / 2, y: y, width: width, height: thickness)
                    : CGRect(x: at, y: y, width: thickness, height: width)
                context.fill(Path(roundedRect: rect, cornerRadius: thickness / 2), with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct DotGrid: View {
    var body: some View {
        Canvas { context, size in
            let step = max(size.width / 26, 7)
            for x in stride(from: size.width.truncatingRemainder(dividingBy: step) / 2, through: size.width, by: step) {
                for y in stride(from: size.height.truncatingRemainder(dividingBy: step) / 2, through: size.height, by: step) {
                    context.fill(Path(ellipseIn: CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5)), with: .color(.white.opacity(0.3)))
                }
            }
        }
    }
}

/// A taught shape's first example, fitted to its frame.
struct ShapeGlyph: Shape {
    var points: [CGPoint]
    init(shape: PadShape) { points = shape.samples.first ?? [] }
    init(points: [CGPoint]) { self.points = points }

    func path(in rect: CGRect) -> Path {
        guard points.count > 1 else { return Path() }
        let xs = points.map(\.x), ys = points.map(\.y)
        let w = xs.max()! - xs.min()!, h = ys.max()! - ys.min()!
        let scale = min(rect.width / max(w, 0.001), rect.height / max(h, 0.001), min(rect.width, rect.height) / max(w, h, 0.001))
        return Path { path in
            path.addLines(points.map {
                CGPoint(x: rect.midX + ($0.x - xs.min()! - w / 2) * scale, y: rect.midY - ($0.y - ys.min()! - h / 2) * scale)
            })
        }
    }
}

/// An action's symbol, or the real icon when it opens an app.
struct ActionIcon: View {
    var action: PadAction
    var size: CGFloat

    /// Symbols for shortcuts with a familiar name; the rest show their keys.
    private static let symbols: [String: String] = [
        "new": "square.and.pencil", "new page": "square.and.pencil", "new event": "calendar.badge.plus", "new folder": "folder.badge.plus",
        "new slide": "plus.rectangle", "reply": "arrowshape.turn.up.left.fill", "reply all": "arrowshape.turn.up.left.2.fill",
        "forward": "arrowshape.turn.up.right.fill", "archive": "archivebox.fill", "find": "magnifyingglass", "search": "magnifyingglass",
        "save": "square.and.arrow.down", "bold": "bold", "italic": "italic", "underline": "underline", "quick look": "eye.fill",
        "get info": "info.circle", "info": "info.circle", "go to": "folder.badge.gearshape", "checklist": "checklist",
        "heading": "textformat.size.larger", "body": "text.alignleft", "table": "tablecells", "today": "calendar.circle",
        "day": "calendar.day.timeline.left", "week": "calendar", "month": "square.grid.3x3", "favorite": "heart.fill", "edit": "slider.horizontal.3",
        "rotate": "rotate.right", "rotate left": "rotate.left", "markup": "pencil.tip.crop.circle", "play": "play.fill", "duplicate": "plus.square.on.square",
        "group": "square.on.square.dashed", "run": "play.fill", "stop": "stop.fill", "build": "hammer.fill", "test": "checkmark.diamond",
        "open": "doc.text.magnifyingglass", "go to file": "doc.text.magnifyingglass", "navigator": "sidebar.left", "sidebar": "sidebar.left",
        "commands": "command", "terminal": "terminal.fill", "comment": "text.bubble", "chat": "bubble.left.fill", "clear": "clear",
        "last": "arrow.up", "jump to": "arrow.right.circle", "unreads": "envelope.badge", "threads": "bubble.left.and.bubble.right.fill",
        "mute": "mic.slash.fill", "camera": "video.fill", "share": "rectangle.on.rectangle.angled", "move": "cursorarrow", "select": "cursorarrow",
        "frame": "number", "text": "textformat", "rectangle": "rectangle", "component": "diamond.fill", "hide ui": "eye.slash.fill",
        "brush": "paintbrush.fill", "eraser": "eraser.fill", "lasso": "lasso", "deselect": "rectangle.dashed", "blade": "scissors",
        "cut here": "square.split.2x1", "record": "record.circle", "cycle": "repeat", "click": "metronome.fill", "mixer": "slider.vertical.3",
        "reader": "doc.plaintext", "all tabs": "square.grid.2x2", "address": "link", "devtools": "wrench.and.screwdriver.fill",
        "page up": "arrow.up.doc", "page down": "arrow.down.doc", "previous": "chevron.left", "next": "chevron.right",
    ]

    var body: some View {
        if case .open(let target) = action, target.kind != .link, !target.value.isEmpty {
            Image(nsImage: NSWorkspace.shared.icon(forFile: target.value)).resizable().scaledToFit().frame(width: size * 1.35, height: size * 1.35)
        } else if case .keys(_, let name) = action, let symbol = Self.symbols[name.lowercased()] {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
        } else if case .keys(let keys?, _) = action {
            Text(keys.display).font(.system(size: size * 0.8, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.45)
        } else {
            Image(systemName: action.symbol).font(.system(size: size, weight: .semibold))
        }
    }
}
