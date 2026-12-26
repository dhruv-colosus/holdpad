import XCTest
@testable import HoldpadCore

final class EngineTests: XCTestCase {
    var engine: PadEngine!
    override func setUp() { engine = PadEngine(layout: Starter.layout) }

    @discardableResult
    func touch(_ x: Double, _ y: Double, _ t: Double, id: Int = 1) -> [PadEvent] {
        engine.frame([PadTouch(id: id, point: CGPoint(x: x, y: y))], at: t)
    }
    @discardableResult func lift(_ t: Double) -> [PadEvent] { engine.frame([], at: t) }

    func testNothingHappensWithoutTheKey() {
        XCTAssertEqual(touch(0.05, 0.2, 0), [])
        XCTAssertEqual(touch(0.05, 0.6, 0.1), [])
        XCTAssertFalse(engine.ownsPointer)
        XCTAssertFalse(engine.mouseDown(at: 0.1).swallow)
        XCTAssertFalse(engine.mouseUp())
    }

    func testSliderReportsFullTravel() {
        _ = engine.setHeld(true, at: 0)
        touch(0.95, 0, 0.1)
        var total = 0.0
        for i in 1...76 {
            for case .sliderMoved(.right, let d) in touch(0.95, Double(i) / 100, 0.1 + Double(i) / 100) { total += d }
        }
        XCTAssertEqual(total, 1, accuracy: 0.001)
        XCTAssertTrue(engine.ownsPointer)
        XCTAssertEqual(lift(2), [.sliderEnded(.right)])
        XCTAssertFalse(engine.ownsPointer)
    }

    func testTapPressesOnceEvenWithTheLateClick() {
        _ = engine.setHeld(true, at: 0)
        XCTAssertEqual(touch(0.5, 0.9, 1), [.buttonTouched(1)])
        XCTAssertEqual(lift(1.1), [.buttonPressed(1), .buttonsLeft])
        let click = engine.mouseDown(at: 1.2)
        XCTAssertTrue(click.swallow)
        XCTAssertEqual(click.events, [])
        XCTAssertTrue(engine.mouseUp())
    }

    func testPhysicalPressFiresOnceAndRestingFingerDoesNot() {
        _ = engine.setHeld(true, at: 0)
        touch(0.05, 0.9, 1)
        XCTAssertEqual(engine.mouseDown(at: 1.2).events, [.buttonPressed(0)])
        XCTAssertTrue(engine.mouseUp())
        XCTAssertEqual(lift(1.3), [.buttonsLeft])
        touch(0.05, 0.9, 3)
        XCTAssertEqual(lift(5), [.buttonsLeft])
    }

    func testFingerAlreadyDownDoesNotPressWhenLifted() {
        touch(0.05, 0.9, 1)
        XCTAssertEqual(engine.setHeld(true, at: 1.05), [.buttonTouched(0)])
        XCTAssertEqual(lift(1.1), [.buttonsLeft])
    }

    func testTwoFingersAreTheMacsUntilAllLift() {
        _ = engine.setHeld(true, at: 0)
        touch(0.5, 0.4, 1)
        let two = [PadTouch(id: 1, point: CGPoint(x: 0.5, y: 0.4)), PadTouch(id: 2, point: CGPoint(x: 0.6, y: 0.4))]
        XCTAssertEqual(engine.frame(two, at: 1.02), [])
        XCTAssertFalse(engine.ownsPointer)
        XCTAssertEqual(touch(0.05, 0.9, 1.1), [])   // one finger left over
        XCTAssertFalse(engine.ownsPointer)
        XCTAssertEqual(lift(1.2), [])
        XCTAssertFalse(engine.mouseDown(at: 1.25).swallow)
    }

    func testStillTapInTheMiddleIsAClick() {
        _ = engine.setHeld(true, at: 0)
        touch(0.5, 0.4, 1)
        XCTAssertEqual(lift(1.1), [])
        XCTAssertFalse(engine.mouseDown(at: 1.2).swallow)
        XCTAssertFalse(engine.mouseUp())
    }

    func testDrawingSwallowsItsClickAndEndsWithTheKey() {
        _ = engine.setHeld(true, at: 0)
        touch(0.3, 0.4, 1); touch(0.4, 0.4, 1.1); touch(0.5, 0.4, 1.2)
        XCTAssertTrue(engine.mouseDown(at: 1.3).swallow)
        guard case .strokeEnded(let points)? = engine.setHeld(false, at: 1.4).first else { return XCTFail() }
        XCTAssertEqual(points.count, 3)
        XCTAssertTrue(engine.mouseUp(), "the up of a swallowed down must be swallowed after the key is let go")
        XCTAssertFalse(engine.ownsPointer)
    }

    func testPartsTurnedOffAreTheMacs() {
        engine.layout.left.isOn = false; engine.layout.drawOn = false
        _ = engine.setHeld(true, at: 0)
        touch(0.05, 0.3, 1)
        XCTAssertFalse(engine.ownsPointer)
        XCTAssertFalse(engine.mouseDown(at: 1.1).swallow)
    }

    func testZonesCoverThePad() {
        var layout = Starter.layout
        layout.bottom.isOn = true
        let m = PadMetrics()
        let zones: [Zone] = [.slider(.left), .slider(.right), .slider(.bottom), .canvas, .button(0), .button(1), .button(2)]
        XCTAssertEqual(zones.map { layout.rect(of: $0, m) }.reduce(0) { $0 + $1.width * $1.height }, 1, accuracy: 1e-9)
        for zone in zones {
            let r = layout.rect(of: zone, m)
            XCTAssertEqual(layout.zone(at: CGPoint(x: r.midX, y: r.midY), m), zone)
        }
    }
}

final class HoldTests: XCTestCase {
    func testTrigger() {
        XCTAssertTrue(HoldTrigger().matches(flags: 0x100110))
        XCTAssertFalse(HoldTrigger().matches(flags: 0x100108))
        XCTAssertFalse(HoldTrigger().matches(flags: 0x100110 | 0x2), "extra modifier means a shortcut")
        XCTAssertTrue(HoldTrigger(eitherSide: true).matches(flags: 0x8))
        XCTAssertTrue(HoldTrigger(keys: [.fn, .leftOption]).matches(flags: 0x800020))
        XCTAssertFalse(HoldTrigger(keys: []).matches(flags: 0))
    }
}

final class RecognizerTests: XCTestCase {
    func wobble(_ stroke: [CGPoint], _ amount: Double, _ rng: inout SystemRandomNumberGenerator) -> [CGPoint] {
        let a = Double.random(in: 0...6, using: &rng), b = Double.random(in: 0...6, using: &rng)
        return stroke.enumerated().map { i, p in
            let t = Double(i) / Double(stroke.count) * 9
            return CGPoint(x: p.x + amount * sin(t + a), y: p.y + amount * cos(t * 1.3 + b))
        }
    }

    func testRecognisesWobblyDrawings() {
        var rng = SystemRandomNumberGenerator()
        for shape in Starter.shapes {
            for sample in shape.samples {
                for _ in 0..<40 {
                    let drawn = wobble(sample, 0.04, &rng).map { CGPoint(x: $0.x * 0.5 + 0.7, y: $0.y * 0.5 + 0.2) }
                    XCTAssertEqual(Recognizer.match(drawn, in: Starter.shapes)?.name, shape.name)
                }
            }
        }
    }

    func testCircleCanStartAnywhereAndGoEitherWay() {
        let circle = Array(Starter.ellipse(1).dropLast())
        for start in stride(from: 0, to: 48, by: 7) {
            let turned = Array(circle[start...] + circle[..<start])
            XCTAssertEqual(Recognizer.match(turned, in: Starter.shapes)?.name, "Circle")
            XCTAssertEqual(Recognizer.match(turned.reversed(), in: Starter.shapes)?.name, "Circle")
        }
    }

    func testDirectionMattersForOpenStrokes() {
        let up = PadShape(name: "Up", samples: [Starter.line([(0, 0), (0, 1)])])
        XCTAssertNotNil(Recognizer.match(Starter.line([(0.5, 0.1), (0.52, 0.8)]), in: [up]))
        XCTAssertNil(Recognizer.match(Starter.line([(0.5, 0.8), (0.5, 0.1)]), in: [up]))
        XCTAssertNil(Recognizer.match(Starter.line([(0, 0), (1, 0)]), in: [up]))
    }

    func testDoesNotGuess() {
        for scribble in [[(0, 0), (1, 1)], [(0, 0), (0, 1), (1, 1)], [(0, 0), (1, 0), (0, 1), (1, 1)],
                         [(0, 0), (0.2, 1), (0.4, 0), (0.6, 1), (0.8, 0), (1, 1)], [(0, 1), (0.5, 0), (1, 1), (1, 0)]] as [[(CGFloat, CGFloat)]] {
            XCTAssertNil(Recognizer.match(Starter.line(scribble), in: Starter.shapes)?.name)
        }
        XCTAssertNil(Recognizer.match([CGPoint(x: 0, y: 0), CGPoint(x: 0.01, y: 0.02)], in: Starter.shapes))
        XCTAssertNil(Recognizer.match([], in: Starter.shapes))
    }

    func testConflict() {
        XCTAssertEqual(Recognizer.conflict([Starter.ellipse(1.1)], in: Starter.shapes)?.name, "Circle")
        XCTAssertNil(Recognizer.conflict([Starter.line([(0, 0), (0.5, 1), (1, 0)])], in: Starter.shapes))
    }
}

final class StorageTests: XCTestCase {
    func testTemplatesAreValidAndRoundTrip() throws {
        let all = PadTemplate.everyday + PadTemplate.apps
        XCTAssertEqual(Set(all.map(\.name)).count, all.count)
        for template in all {
            let layout = template.layout()
            XCTAssertTrue((1...PadLayout.maxButtons).contains(layout.buttons.count), template.name)
            XCTAssertEqual(try JSONDecoder().decode(PadLayout.self, from: JSONEncoder().encode(layout)), layout)
        }
    }
}
