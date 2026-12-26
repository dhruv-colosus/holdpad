import AppKit
import HoldpadCore
import ServiceManagement
import SwiftUI

// MARK: - Templates

struct TemplatesPage: View {
    @EnvironmentObject var store: Store
    var open: (UUID) -> Void
    private let columns = [GridItem(.adaptive(minimum: 210), spacing: 18, alignment: .top)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Templates").font(Theme.title)
                    Text("Start from one, then change anything.").foregroundStyle(.secondary)
                }
                section("For your apps", installed + missing)
                section("For everything", PadTemplate.everyday)
            }
            .padding(28)
        }
    }

    private func isInstalled(_ t: PadTemplate) -> Bool {
        t.bundleID.map { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil } ?? true
    }
    private var installed: [PadTemplate] { PadTemplate.apps.filter(isInstalled) }
    private var missing: [PadTemplate] { PadTemplate.apps.filter { !isInstalled($0) } }

    private func section(_ title: String, _ items: [PadTemplate]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(Theme.heading)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 24) { ForEach(items) { tile($0) } }
        }
    }

    private func tile(_ template: PadTemplate) -> some View {
        let layout = template.layout()
        return VStack(alignment: .leading, spacing: 10) {
            PadSurface(layout: layout, isCompact: true)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if template.bundleID != nil { LayoutIcon(layout: layout, size: 18) } else { Image(systemName: template.symbol).foregroundStyle(Theme.accent) }
                        Text(template.name).fontWeight(.semibold)
                    }
                    Text(template.summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                use(template, layout)
            }
        }
        .opacity(isInstalled(template) ? 1 : 0.5)
    }

    @ViewBuilder
    private func use(_ template: PadTemplate, _ layout: PadLayout) -> some View {
        if let bundleID = template.bundleID {
            let exists = store.config.layouts.contains { $0.bundleID == bundleID }
            Button(exists ? "Replace" : "Add") { open(store.addLayout(name: template.name, bundleID: bundleID, from: layout)) }
                .help(exists ? "Replaces your \(template.name) layout with this one" : "Adds a layout for \(template.name)")
        } else {
            Menu("Use") {
                ForEach(store.config.layouts) { target in
                    Button("Replace \(target.name)") { store.replaceParts(of: target.id, with: layout); open(target.id) }
                }
            }.fixedSize()
        }
    }
}

// MARK: - Shapes

struct ShapesPage: View {
    @EnvironmentObject var store: Store
    @ObservedObject var live: LiveState
    @State private var teaching: Teaching?
    @State private var removing: PadShape?

    private struct Teaching: Identifiable { var id = UUID(); var shape: PadShape? }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Shapes").font(Theme.title)
                        Text("Everything Holdpad can recognize. Each layout picks what a shape does.").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Teach a New Shape…") { teaching = Teaching() }.buttonStyle(.borderedProminent).tint(Theme.accent)
                }
                if store.config.shapes.isEmpty {
                    ContentUnavailableView("No shapes", systemImage: "scribble", description: Text("Teach one by drawing it three times."))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 20, alignment: .top)], alignment: .leading, spacing: 24) {
                    ForEach($store.config.shapes) { $shape in
                        VStack(alignment: .leading, spacing: 10) {
                            ShapeTile(shape: shape, size: 160)
                            TextField("Name", text: $shape.name).textFieldStyle(.plain).fontWeight(.semibold)
                            HStack {
                                Text("\(shape.samples.count) examples").font(.callout).foregroundStyle(.secondary)
                                Spacer()
                                Menu {
                                    Button("Add an Example…") { teaching = Teaching(shape: shape) }
                                    Button("Remove…", role: .destructive) { removing = shape }
                                } label: { Image(systemName: "ellipsis") }
                                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More for \(shape.name)")
                            }
                        }.frame(width: 160)
                    }
                }
            }.padding(28)
        }
        .sheet(item: $teaching) { TeachSheet(live: live, layoutID: store.everything.id, shape: $0.shape) }
        .confirmationDialog("Remove \(removing?.name ?? "")?", isPresented: .constant(removing != nil), presenting: removing) { shape in
            Button("Remove Shape", role: .destructive) { store.removeShape(shape.id); removing = nil }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: { _ in Text("It stops working in every layout that uses it.") }
    }
}

// MARK: - Settings

struct SettingsPage: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var controller: PadController
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    private var p: Binding<Preferences> { $store.config.preferences }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text("Settings").font(Theme.title)
                group("The key you hold") {
                    KeyRow(trigger: p.trigger)
                    row("Left and right count as the same key", p.trigger.eitherSide)
                    if store.config.preferences.trigger.keys == [.fn] {
                        note("If fn also opens the emoji picker, set “Press 🌐 key to” to Do Nothing in System Settings › Keyboard.")
                    }
                }
                group("On screen") {
                    HStack {
                        Text("Show")
                        Spacer()
                        Picker("Show", selection: p.hud) { ForEach(HUDStyle.allCases) { Text($0.title).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    HStack {
                        Text("Where")
                        Spacer()
                        Picker("Where", selection: p.place) { ForEach(HUDPlace.allCases) { Text($0.title).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden().fixedSize().disabled(store.config.preferences.hud == .off)
                    }
                }
                group("Feel") {
                    row("Tick in the trackpad for each step", p.haptics)
                    HStack {
                        Text("Size of the edges")
                        Spacer()
                        Slider(value: p.partScale, in: 0.7...1.5).tint(Theme.accent).frame(width: 200).accessibilityLabel("Size of the edges")
                        PadSurface(layout: store.everything, metrics: store.config.preferences.metrics, isCompact: true).frame(width: 96)
                    }
                }
                group("This Mac") {
                    row("Open Holdpad at login", Binding(get: { opensAtLogin }, set: setLogin))
                    if let loginError { note(loginError) }
                    HStack {
                        Text(PermissionCard.name)
                        Spacer()
                        if controller.isTrusted { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                        else { Button("Allow…") { PermissionCard.request() } }
                    }
                    HStack {
                        Text("Trackpads"); Spacer()
                        Text(controller.trackpads == 0 ? "None found" : "\(controller.trackpads) connected").foregroundStyle(.secondary)
                    }
                    note("Holdpad has no account and never goes online. Touches are read as they happen and never saved; your layouts and shapes stay in a file on this Mac.")
                }
            }
            .padding(28).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .toggleStyle(.switch).tint(Theme.accent)
    }

    private func row(_ title: String, _ isOn: Binding<Bool>) -> some View {
        HStack { Text(title); Spacer(); Toggle(title, isOn: isOn).labelsHidden().controlSize(.small) }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func group(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(Theme.heading)
            VStack(alignment: .leading, spacing: 14) { content() }.frame(maxWidth: .infinity, alignment: .leading).card(16)
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = "macOS refused: \(error.localizedDescription) Moving Holdpad to Applications usually fixes this." }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

/// The bottom rows of a Mac keyboard. Click the keys to hold.
private struct KeyRow: View {
    @Binding var trigger: HoldTrigger

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) { key(.leftShift, 92); blank(); key(.rightShift, 92) }
            HStack(spacing: 6) {
                key(.fn, 44); key(.leftControl, 44); key(.leftOption, 44); key(.leftCommand, 56)
                blank()
                key(.rightCommand, 56); key(.rightOption, 44); key(.rightControl, 44)
            }
        }
        .padding(10)
        .background(LinearGradient(colors: [Theme.glassTop, Theme.glassBottom], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 12, style: .continuous))
    }

    private func blank() -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(0.03)).frame(maxWidth: .infinity).frame(height: 40)
    }

    private func key(_ key: HoldKey, _ width: CGFloat) -> some View {
        let on = trigger.keys.contains(key)
        return Button {
            if on { if trigger.keys.count > 1 { trigger.keys.remove(key) } } else if NSEvent.modifierFlags.contains(.shift) { trigger.keys.insert(key) } else { trigger.keys = [key] }
        } label: {
            Group { if let name = key.symbolName { Image(systemName: name) } else { Text(key.symbol) } }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(on ? .black : Theme.ink.opacity(0.8))
                .frame(width: width, height: 40)
                .background(on ? Theme.lamp : .white.opacity(0.08), in: .rect(cornerRadius: 7, style: .continuous))
                .shadow(color: Theme.lamp.opacity(on ? 0.45 : 0), radius: 8)
        }
        .buttonStyle(.plain)
        .help("Click to hold this key. Shift-click to hold several together.")
        .accessibilityLabel(key.rawValue).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private extension HoldKey {
    var symbolName: String? {
        switch symbol { case "⌃": "control"; case "⌥": "option"; case "⌘": "command"; case "⇧": "shift"; default: nil }
    }
}
