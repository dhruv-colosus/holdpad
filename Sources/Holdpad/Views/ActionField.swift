import AppKit
import HoldpadCore
import SwiftUI
import UniformTypeIdentifiers

/// Picks an action, with whatever extra it needs underneath.
struct ActionField: View {
    @Binding var action: PadAction
    @State private var shortcuts: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu {
                Button("Nothing", systemImage: "circle.dashed") { action = .none }
                Divider()
                ForEach(ActionCategory.allCases) { category in
                    Menu(category.rawValue) {
                        ForEach(category.actions) { item in
                            Button(item.title, systemImage: item.symbol) { action = .system(item) }
                        }
                    }
                }
                Divider()
                Button("Open an App…", systemImage: "app") { pick(.app) }
                Button("Open a File…", systemImage: "doc") { pick(.file) }
                Button("Open a Folder…", systemImage: "folder") { pick(.folder) }
                Button("Open a Link", systemImage: "link") { action = .open(.init(kind: .link, value: "")) }
                Divider()
                Button("Press a Keyboard Shortcut", systemImage: "command") { action = .keys(nil, name: "") }
                Button("Type Text", systemImage: "character.cursor.ibeam") { action = .text("") }
                Button("Run a Shortcut", systemImage: "square.2.layers.3d") { action = .shortcut("") }
            } label: {
                Label(menuTitle, systemImage: action.symbol)
            }
            .accessibilityLabel("Action: \(menuTitle)")
            details
        }
    }

    private var menuTitle: String {
        switch action {
        case .keys(let keys, let name): name.isEmpty ? (keys == nil ? "Keyboard Shortcut" : keys!.display) : name
        case .text: "Type Text"
        case .shortcut(let name): name.isEmpty ? "Run a Shortcut" : name
        case .open(let target) where target.kind == .link: "Open a Link"
        default: action.title
        }
    }

    @ViewBuilder
    private var details: some View {
        switch action {
        case .keys(let keys, let name):
            KeyRecorder(keys: Binding(get: { keys }, set: { action = .keys($0, name: name) })).frame(height: 26)
        case .text(let text):
            TextField("Text to type", text: Binding(get: { text }, set: { action = .text($0) }), axis: .vertical).lineLimit(1...4)
        case .open(let target) where target.kind == .link:
            TextField("example.com", text: Binding(get: { target.value }, set: { action = .open(.init(kind: .link, value: $0)) }))
        case .shortcut(let name):
            Picker("Shortcut", selection: Binding(get: { name }, set: { action = .shortcut($0) })) {
                Text(shortcuts.isEmpty ? "No shortcuts found" : "Choose…").tag("")
                ForEach(shortcuts.contains(name) || name.isEmpty ? shortcuts : [name] + shortcuts, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .task { shortcuts = await Self.loadShortcuts() }
        default: EmptyView()
        }
    }

    private func pick(_ kind: OpenTarget.Kind) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = kind == .folder
        panel.canChooseFiles = kind != .folder
        if kind == .app { panel.allowedContentTypes = [.application]; panel.directoryURL = URL(filePath: "/Applications") }
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { action = .open(.init(kind: kind, value: url.path(percentEncoded: false))) }
    }

    private static func loadShortcuts() async -> [String] {
        await Task.detached {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(filePath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            process.standardOutput = pipe
            guard (try? process.run()) != nil else { return [] }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).sorted()
        }.value
    }
}

/// Click, then press the shortcut.
struct KeyRecorder: NSViewRepresentable {
    @Binding var keys: Keystroke?

    func makeNSView(context: Context) -> RecorderButton {
        let view = RecorderButton()
        view.bezelStyle = .rounded
        view.onRecord = { keys = $0 }
        return view
    }
    func updateNSView(_ view: RecorderButton, context: Context) {
        view.onRecord = { keys = $0 }
        view.keys = keys
    }

    final class RecorderButton: NSButton {
        var onRecord: ((Keystroke) -> Void)?
        var keys: Keystroke? { didSet { refresh() } }
        private var recording = false { didSet { refresh() } }

        override init(frame: NSRect) {
            super.init(frame: frame)
            target = self; action = #selector(begin)
            refresh()
        }
        required init?(coder: NSCoder) { fatalError() }

        override var acceptsFirstResponder: Bool { true }
        @objc private func begin() { window?.makeFirstResponder(self); recording = true }
        override func resignFirstResponder() -> Bool { recording = false; return super.resignFirstResponder() }
        private func refresh() { title = recording ? "Press the keys…" : keys?.display ?? "Click to record" }

        override func keyDown(with event: NSEvent) { if recording { record(event) } else { super.keyDown(with: event) } }
        // Catches ⌘ shortcuts before the menu bar does.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard recording, event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
            record(event)
            return true
        }

        private func record(_ event: NSEvent) {
            var modifiers: KeyModifiers = []
            if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
            if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
            if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
            if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
            let plain = event.characters(byApplyingModifiers: []) ?? ""
            let printable = Keystroke.named[event.keyCode] == nil && plain.count == 1
            onRecord?(printable ? Keystroke(plain.lowercased(), modifiers) : Keystroke(code: event.keyCode, modifiers))
            recording = false
        }
    }
}
