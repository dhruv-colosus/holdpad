import AppKit
import Combine
import HoldpadCore
import SwiftUI

/// The indicator window: floats over everything, ignores the pointer, never takes focus.
final class HUDWindow {
    private let panel: NSPanel
    private var bag = Set<AnyCancellable>()
    private static let size = CGSize(width: 520, height: 360)

    init(live: LiveState, store: Store) {
        panel = NSPanel(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: HUDView(live: live, store: store))

        // Placed once, when it appears; it doesn't chase the pointer.
        Publishers.CombineLatest(live.$card.map { $0 != .none }, live.$pad.map(\.held))
            .map { card, held in
                switch store.config.preferences.hud { case .off: false; case .minimal: card; case .full: held || card }
            }
            .removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] visible in
                guard let self else { return }
                if visible { self.place(store.config.preferences.place); self.panel.orderFrontRegardless() }
                else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if !self.isWanted { self.panel.orderOut(nil) } } }
                self.isWanted = visible
            }.store(in: &bag)
    }
    private var isWanted = false

    private func place(_ place: HUDPlace) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? .main else { return }
        let area = screen.visibleFrame
        var origin = CGPoint(x: area.midX - Self.size.width / 2, y: area.minY + 12)
        if place == .pointer {
            // The card sits at the bottom centre of the panel; bring that point just under the pointer.
            origin = CGPoint(x: mouse.x - Self.size.width / 2, y: mouse.y - 110)
            origin.x = min(max(origin.x, area.minX - 90), area.maxX - Self.size.width + 90)
            origin.y = min(max(origin.y, area.minY), area.maxY - Self.size.height)
        }
        panel.setFrameOrigin(origin)
    }
}

struct HUDView: View {
    @ObservedObject var live: LiveState
    @ObservedObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let style = store.config.preferences.hud
        let card = live.card
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            switch style {
            case .off: EmptyView()
            case .minimal: content(card)
            case .full:
                if live.pad.held || card != .none {
                    if case .matched = card { content(card) } else if card == .noMatch { content(card) }
                    PadSurface(layout: live.layout, metrics: store.config.preferences.metrics, shapes: store.config.shapes, live: live.pad)
                        .frame(width: 380)
                        .transition(rise)
                }
            }
        }
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.snappy(duration: 0.22), value: kind(card))
        .animation(.snappy(duration: 0.22).delay(live.pad.held ? 0.1 : 0), value: live.pad.held)
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }

    private var rise: AnyTransition { reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 14)) }

    /// Only a change of card animates in; its contents update in place.
    private func kind(_ card: HUDCard) -> Int {
        switch card { case .none: 0; case .slider: 1; case .buttons: 2; case .stroke: 3; case .matched: 4; case .noMatch: 5 }
    }

    @ViewBuilder
    private func content(_ card: HUDCard) -> some View {
        switch card {
        case .none: EmptyView()
        case .slider(let edge, let slider, let readout):
            HStack(spacing: 14) {
                Image(systemName: slider.kind.symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.lamp).frame(width: 24)
                SliderMarks(vertical: false, level: slider.kind.isLevel ? live.pad.levels[edge] ?? 0 : nil,
                            offset: live.pad.travel[edge] ?? 0, active: true).frame(width: 190, height: 18)
                Text(slider.kind.isLevel ? readout : slider.kind.title)
                    .font(.system(size: slider.kind.isLevel ? 19 : 13, weight: .semibold).width(.expanded)).monospacedDigit()
                    .frame(minWidth: 46, alignment: .trailing)
            }
            .hudPlate().transition(rise)
        case .buttons:
            HStack(spacing: 6) {
                ForEach(Array(live.layout.buttons.enumerated()), id: \.element.id) { index, button in
                    let lit = live.pad.zone == .button(index) || live.pad.pressed == index
                    VStack(spacing: 5) {
                        ActionIcon(action: button.action, size: 16).frame(height: 20)
                        if lit || live.layout.buttons.count <= 4 {
                            Text(button.title).font(.system(size: 10.5, weight: .medium)).lineLimit(1).fixedSize()
                        }
                    }
                    .foregroundStyle(lit ? .black : Theme.ink.opacity(0.8))
                    .padding(.horizontal, 12).frame(minWidth: 40, minHeight: 50)
                    .background(lit ? Theme.lamp : .white.opacity(0.07), in: .rect(cornerRadius: 11, style: .continuous))
                    .scaleEffect(live.pad.pressed == index && !reduceMotion ? 0.93 : 1)
                }
            }
            .animation(.snappy(duration: 0.14), value: live.pad.zone)
            .hudPlate(padding: 7).transition(rise)
        case .stroke:
            GeometryReader { geo in
                Path { $0.addLines(live.pad.stroke.map { CGPoint(x: $0.x * geo.size.width, y: (1 - $0.y) * geo.size.height) }) }
                    .stroke(Theme.lamp, style: .init(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    .shadow(color: Theme.lamp.opacity(0.6), radius: 8)
            }
            .frame(width: 224, height: 140).hudPlate().transition(rise)
        case .matched(let shape, let action):
            HStack(spacing: 14) {
                ShapeGlyph(shape: shape).stroke(Theme.lamp, style: .init(lineWidth: 3, lineCap: .round, lineJoin: .round)).frame(width: 26, height: 26)
                Text(action.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
            }
            .hudPlate().transition(rise)
        case .noMatch:
            Text("No match").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.7)).hudPlate().transition(rise)
        }
    }
}

private extension View {
    func hudPlate(padding: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return self.foregroundStyle(Theme.ink).padding(padding)
            .background(LinearGradient(colors: [Theme.glassTop, Theme.glassBottom], startPoint: .top, endPoint: .bottom), in: shape)
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom)))
            .shadow(color: .black.opacity(0.4), radius: 16, y: 7)
    }
}
