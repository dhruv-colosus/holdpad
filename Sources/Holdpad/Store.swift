import Combine
import Foundation
import HoldpadCore

enum HUDStyle: String, Codable, CaseIterable, Identifiable {
    case minimal, full, off
    var id: String { rawValue }
    var title: String { switch self { case .minimal: "What I’m doing"; case .full: "Whole pad"; case .off: "Nothing" } }
}

enum HUDPlace: String, Codable, CaseIterable, Identifiable {
    case bottom, pointer
    var id: String { rawValue }
    var title: String { switch self { case .bottom: "Bottom of the screen"; case .pointer: "Beside the pointer" } }
}

struct Preferences: Codable, Equatable {
    var isOn = true
    var trigger = HoldTrigger()
    var hud = HUDStyle.minimal
    var place = HUDPlace.bottom
    var haptics = true
    var partScale = 1.0

    init() {}
    /// Missing keys fall back to defaults, so files from older versions keep loading.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Preferences()
        isOn = try c.decodeIfPresent(Bool.self, forKey: .isOn) ?? d.isOn
        trigger = try c.decodeIfPresent(HoldTrigger.self, forKey: .trigger) ?? d.trigger
        hud = try c.decodeIfPresent(HUDStyle.self, forKey: .hud) ?? d.hud
        place = try c.decodeIfPresent(HUDPlace.self, forKey: .place) ?? d.place
        haptics = try c.decodeIfPresent(Bool.self, forKey: .haptics) ?? d.haptics
        partScale = try c.decodeIfPresent(Double.self, forKey: .partScale) ?? d.partScale
    }
    var metrics: PadMetrics { PadMetrics(scale: partScale) }
}

struct Config: Codable, Equatable {
    /// The first layout is the one for everything; the rest belong to apps.
    var layouts = [Starter.layout]
    var shapes = Starter.shapes
    var preferences = Preferences()
}

/// A layout saved to a file, with the shapes it uses.
struct LayoutFile: Codable {
    var version = 1
    var layout: PadLayout
    var shapes: [PadShape]
}

final class Store: ObservableObject {
    @Published var config: Config
    private let url: URL
    private var saving: AnyCancellable?

    static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "Holdpad/config.json")
    }

    init(url: URL = Store.defaultURL) {
        self.url = url
        config = Config()
        if let data = try? Data(contentsOf: url) {
            if let loaded = try? JSONDecoder().decode(Config.self, from: data), !loaded.layouts.isEmpty {
                config = loaded
            } else {
                // Never overwrite a file we couldn't read.
                try? FileManager.default.moveItem(
                    at: url, to: url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json"))
            }
        }
        saving = $config.dropFirst().removeDuplicates()
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] in self?.write($0) }
    }

    func saveNow() { write(config) }

    private func write(_ config: Config) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(config).write(to: url, options: .atomic)
        } catch { NSLog("Holdpad: couldn't save settings: \(error)") }
    }

    // MARK: Layouts

    var everything: PadLayout { config.layouts[0] }
    func layout(_ id: UUID?) -> PadLayout? { config.layouts.first { $0.id == id } }
    func layout(forApp bundleID: String?) -> PadLayout {
        config.layouts.dropFirst().first { $0.bundleID != nil && $0.bundleID == bundleID } ?? everything
    }

    func update(_ id: UUID, _ change: (inout PadLayout) -> Void) {
        guard let index = config.layouts.firstIndex(where: { $0.id == id }) else { return }
        change(&config.layouts[index])
    }

    /// Adds a layout for an app, or returns the one it already has.
    func addLayout(name: String, bundleID: String, from source: PadLayout? = nil) -> UUID {
        if let existing = config.layouts.first(where: { $0.bundleID == bundleID }) {
            if let source { replaceParts(of: existing.id, with: source) }
            return existing.id
        }
        var layout = source ?? everything
        layout.id = UUID(); layout.name = name; layout.bundleID = bundleID
        config.layouts.append(layout)
        return layout.id
    }

    /// Takes everything but the identity, and the shapes, which stay the user's.
    func replaceParts(of id: UUID, with source: PadLayout) {
        update(id) { layout in
            var new = source
            new.id = layout.id; new.name = layout.name; new.bundleID = layout.bundleID
            new.shapeActions = layout.shapeActions
            layout = new
        }
    }

    func removeLayout(_ id: UUID) {
        guard id != everything.id else { return }
        config.layouts.removeAll { $0.id == id }
    }

    func removeShape(_ id: UUID) {
        config.shapes.removeAll { $0.id == id }
        for index in config.layouts.indices { config.layouts[index].shapeActions[id] = nil }
    }

    // MARK: Files

    func export(_ id: UUID, to url: URL) throws {
        guard let layout = layout(id) else { return }
        let used = config.shapes.filter { layout.shapeActions[$0.id] != nil }
        try JSONEncoder().encode(LayoutFile(layout: layout, shapes: used)).write(to: url, options: .atomic)
    }

    func importLayout(from url: URL) throws -> UUID {
        let file = try JSONDecoder().decode(LayoutFile.self, from: Data(contentsOf: url))
        var layout = file.layout
        layout.buttons = Array(layout.buttons.prefix(PadLayout.maxButtons))
        for shape in file.shapes where !config.shapes.contains(where: { $0.id == shape.id }) { config.shapes.append(shape) }
        let target = config.layouts.first { $0.bundleID == layout.bundleID }?.id
        if let target {
            update(target) { layout.id = target; $0 = layout }
            return target
        }
        layout.id = UUID()
        config.layouts.append(layout)
        return layout.id
    }
}
