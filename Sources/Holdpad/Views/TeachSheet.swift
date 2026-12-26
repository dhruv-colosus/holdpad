import HoldpadCore
import SwiftUI

/// Draw a shape three times and pick what it does. With `shape` set, adds one more example to it instead.
struct TeachSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var controller: PadController
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var live: LiveState
    var layoutID: UUID
    var shape: PadShape?

    @State private var samples: [[CGPoint]] = []
    @State private var dragged: [CGPoint] = []
    @State private var note: String?
    @State private var name = ""
    @State private var action = PadAction.none

    private var needed: Int { shape == nil ? 3 : 1 }
    private var isComplete: Bool { samples.count >= needed }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(shape.map { "Another \($0.name)" } ?? "Teach a new shape").font(Theme.title)
                Text(shape == nil ? "Draw it three times, in one stroke." : "One more example helps Holdpad recognize it.").foregroundStyle(.secondary)
            }
            canvas
            HStack(spacing: 10) {
                ForEach(0..<needed, id: \.self) { index in slot(index) }
                Text(note ?? hint).foregroundStyle(note == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.accent))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if !samples.isEmpty { Button("Start Over") { samples = []; note = nil } }
            }
            if shape == nil {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow { Text("Name"); TextField("Shape", text: $name) }
                    GridRow { Text("Does"); ActionField(action: $action) }
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(shape == nil ? "Save Shape" : "Add Example") { save() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).tint(Theme.accent)
                    .disabled(!isComplete || conflict != nil)
            }
        }
        .padding(26).frame(width: 540)
        .onAppear { controller.onTeach = add }
        .onDisappear { controller.onTeach = nil }
    }

    private var hint: String {
        if isComplete { return "Got it." }
        return controller.isTrusted ? "Hold \(store.config.preferences.trigger.display) and draw with one finger, or drag here." : "Drag here to draw."
    }

    private var conflict: PadShape? { Recognizer.conflict(samples, in: store.config.shapes.filter { $0.id != shape?.id }) }

    private var canvas: some View {
        GeometryReader { geo in
            let size = geo.size
            let stroke = dragged.isEmpty ? live.pad.stroke : dragged
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.glassTop, Theme.glassBottom], startPoint: .top, endPoint: .bottom))
                    .strokeBorder(live.pad.held ? Theme.lamp.opacity(0.8) : .white.opacity(0.12), lineWidth: 1.5)
                if stroke.isEmpty, let last = samples.last {
                    ShapeGlyph(points: last).stroke(.white.opacity(0.16), style: .init(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        .frame(width: size.height * 0.6, height: size.height * 0.6)
                } else if stroke.isEmpty {
                    Text("Draw here").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.5))
                }
                Path { $0.addLines(stroke.map { CGPoint(x: $0.x * size.width, y: (1 - $0.y) * size.height) }) }
                    .stroke(Theme.lamp, style: .init(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    .shadow(color: Theme.lamp.opacity(0.6), radius: 8)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { dragged.append(CGPoint(x: $0.location.x / size.width, y: 1 - $0.location.y / size.height)) }
                .onEnded { _ in add(Recognizer.square(dragged)); dragged = [] })
        }
        .aspectRatio(1.6, contentMode: .fit)
        .accessibilityLabel("Drawing area")
    }

    private func slot(_ index: Int) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.quaternary)
            if samples.indices.contains(index) {
                ShapeGlyph(points: samples[index]).stroke(Theme.accent, style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round)).padding(10)
            } else { Text("\(index + 1)").foregroundStyle(.tertiary) }
        }.frame(width: 42, height: 42)
    }

    private func add(_ stroke: [CGPoint]) {
        guard !isComplete else { return }
        guard Recognizer.isConsistent(stroke, with: []) else { note = "Too small. Draw it bigger."; return }
        guard Recognizer.isConsistent(stroke, with: samples + (shape?.samples ?? [])) else {
            note = "That one looks different. Try again."
            return
        }
        samples.append(stroke)
        note = conflict.map { "Too close to \($0.name). Start over with another shape." }
    }

    private func save() {
        if let shape, let index = store.config.shapes.firstIndex(where: { $0.id == shape.id }) {
            store.config.shapes[index].samples += samples
        } else {
            let new = PadShape(name: name.isEmpty ? "Shape \(store.config.shapes.count + 1)" : name, samples: samples)
            store.config.shapes.append(new)
            store.update(layoutID) { $0.shapeActions[new.id] = action }
        }
        dismiss()
    }
}
