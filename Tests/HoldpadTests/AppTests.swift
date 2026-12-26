import HoldpadCore
import XCTest
@testable import Holdpad

/// None of these open a window, post events or change the Mac's settings.
final class StoreTests: XCTestCase {
    private var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "HoldpadTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testSavesAndLoads() {
        let url = folder.appending(path: "config.json")
        let store = Store(url: url)
        let id = store.addLayout(name: "Safari", bundleID: "com.apple.Safari", from: PadTemplate.apps[0].layout())
        store.config.preferences.trigger = HoldTrigger(keys: [.fn, .leftShift])
        store.saveNow()
        let again = Store(url: url)
        XCTAssertEqual(again.config, store.config)
        XCTAssertEqual(again.layout(forApp: "com.apple.Safari").id, id)
        XCTAssertEqual(again.layout(forApp: "com.example.other").id, again.everything.id)
        XCTAssertEqual(again.layout(forApp: nil).id, again.everything.id)
    }

    func testKeepsAFileItCannotRead() throws {
        let url = folder.appending(path: "config.json")
        try Data("not json".utf8).write(to: url)
        XCTAssertEqual(Store(url: url).config.layouts.map(\.name), ["Everything"])
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.contains("unreadable") })
    }

    func testLoadsPreferencesFromAnOlderVersion() throws {
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: Data(#"{"isOn":false}"#.utf8)).haptics, true)
    }

    func testLayoutFileBringsItsShapes() throws {
        let store = Store(url: folder.appending(path: "a.json"))
        let shape = PadShape(name: "Hook", samples: [[.zero, CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1)]])
        store.config.shapes.append(shape)
        let id = store.addLayout(name: "Notes", bundleID: "com.apple.Notes")
        store.update(id) { $0.shapeActions = [shape.id: .system(.copy)] }
        let file = folder.appending(path: "Notes.holdpad")
        try store.export(id, to: file)

        let other = Store(url: folder.appending(path: "b.json"))
        let imported = try other.importLayout(from: file)
        XCTAssertEqual(other.layout(imported)?.shapeActions[shape.id], .system(.copy))
        XCTAssertTrue(other.config.shapes.contains(shape))
        _ = try other.importLayout(from: file)
        XCTAssertEqual(other.config.layouts.count, 2, "importing twice replaces, not duplicates")
    }

    func testRemovingAShapeRemovesItsActions() {
        let store = Store(url: folder.appending(path: "c.json"))
        store.removeShape(Starter.circle)
        XCTAssertNil(store.everything.shapeActions[Starter.circle])
        store.removeLayout(store.everything.id)
        XCTAssertEqual(store.config.layouts.count, 1, "the layout for everything can't be removed")
    }
}

final class KeyboardTests: XCTestCase {
    func testEveryShortcutHasAKey() {
        let map = KeyboardMap()
        let layouts = (PadTemplate.everyday + PadTemplate.apps).map { $0.layout() }
        let actions = layouts.flatMap { layout in
            layout.buttons.map(\.action) + PadEdge.allCases.flatMap { [layout[$0].up, layout[$0].down] }
        }
        var strokes = SystemAction.allCases.compactMap(\.keystroke) + [Keystroke("="), Keystroke("-")]
        for case .keys(let keys?, _) in actions { strokes.append(keys) }
        for keys in strokes { if let c = keys.character { XCTAssertNotNil(map.code(c), "no key for \(c)") } }
    }
}

/// Runs sliders through the app's own controller, with stand-ins for the Mac's levels and key presses.
final class SliderTests: XCTestCase {
    private var url: URL!
    private var levels: [SliderKind: Double] = [:]
    private var posted = 0

    override func setUp() {
        _ = NSApplication.shared
        url = FileManager.default.temporaryDirectory.appending(path: "HoldpadTests-\(UUID().uuidString).json")
        levels = [.volume: 0.5, .brightness: 0.5, .keyboardBrightness: 0.5]
        posted = 0
    }
    override func tearDown() { try? FileManager.default.removeItem(at: url) }

    private func controller(_ kind: SliderKind, on edge: PadEdge) -> PadController {
        let store = Store(url: url)
        store.config.preferences.haptics = false
        let action = PadAction.keys(Keystroke("a"), name: "")
        store.update(store.everything.id) { $0[edge] = PadSlider(kind, up: action, down: action) }
        return PadController(store: store, outputs: PadOutputs(
            readLevel: { self.levels[$0] }, writeLevel: { self.levels[$0] = $1 }, players: { [] }, post: { _ in self.posted += 1 }))
    }

    func testEverySliderRunsOnEveryEdge() {
        for kind in SliderKind.allCases {
            for edge in PadEdge.allCases {
                let pad = controller(kind, on: edge)
                posted = 0
                pad.perform(.sliderBegan(edge))
                for travel in [0.3, 0.3, -0.2, -0.6] { pad.perform(.sliderMoved(edge, travel)) }
                pad.perform(.sliderEnded(edge))
                if !kind.isLevel, kind != .trackPosition { XCTAssertGreaterThan(posted, 0, "\(kind) on \(edge) did nothing") }
            }
        }
    }

    func testLevelsFollowTheFingerAndStopAtTheEnds() {
        for (kind, edge) in [(SliderKind.brightness, PadEdge.left), (.volume, .right)] {
            let pad = controller(kind, on: edge)
            pad.perform(.sliderBegan(edge))
            pad.perform(.sliderMoved(edge, 0.25))
            XCTAssertEqual(levels[kind]!, 0.75, accuracy: 0.001)
            XCTAssertEqual(pad.live.pad.levels[edge]!, 0.75, accuracy: 0.001)
            guard case .slider(edge, _, "75") = pad.live.card else { return XCTFail("card: \(pad.live.card)") }
            pad.perform(.sliderMoved(edge, 2))
            XCTAssertEqual(levels[kind], 1)
            pad.perform(.sliderMoved(edge, -3))
            XCTAssertEqual(levels[kind], 0)
        }
    }

    func testALevelThatCannotBeReadIsLeftAlone() {
        let pad = controller(.volume, on: .right)
        levels = [:]
        pad.perform(.sliderBegan(.right))
        pad.perform(.sliderMoved(.right, 0.3))
        XCTAssertEqual(levels, [:])
    }
}
