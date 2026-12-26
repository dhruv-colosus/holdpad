#if DEBUG
import AppKit
import HoldpadCore
import SwiftUI

/// `Holdpad --snapshot <folder> [light|dark|hud|parts|readme]` draws every screen to PNG files with sample data, then quits.
/// Nothing appears on screen: windows are never ordered in, only drawn into images.
/// Uses its own settings file, so the user's are never touched.
enum Snapshots {
    private static var keep: [Any] = []

    static func run(into folder: URL, only: String?) {
        NSApp.setActivationPolicy(.prohibited)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = Store(url: folder.appending(path: "sample-config-\(only ?? "all").json"))
        store.config = Config()
        var bottom = store.everything
        bottom.bottom.isOn = true
        let safari = store.addLayout(name: "Safari", bundleID: "com.apple.Safari", from: PadTemplate.apps[0].layout())
        _ = store.addLayout(name: "Music", bundleID: "com.apple.Music", from: PadTemplate.apps[7].layout())
        let controller = PadController(store: store)
        controller.live.pad.levels = [.left: 0.62, .right: 0.4]
        let navigation = Navigation(page: .layout(store.everything.id))
        let window = AppDelegate.makeWindow(store, controller, navigation)
        window.setContentSize(CGSize(width: 1160, height: 800))
        window.center()
        window.contentView?.layoutSubtreeIfNeeded()
        keep = [store, controller, navigation, window]

        var steps: [(String, () -> Void)] = []
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            for (page, value) in [("editor", Page.layout(store.everything.id)), ("safari", .layout(safari)),
                                  ("templates", .templates), ("shapes", .shapes), ("settings", .settings)] {
                steps.append(("\(page)-\(name)", { window.appearance = NSAppearance(named: look); navigation.page = value }))
            }
        }
        steps.append(("editor-held-dark", {
            navigation.page = .layout(store.everything.id)
            controller.live.pad.held = true
            controller.live.pad.stroke = (0...40).map { let a = Double($0) / 40 * 5.9 + 1.4; return CGPoint(x: 0.5 + 0.11 * cos(a), y: 0.38 + 0.18 * sin(a)) }
            controller.live.pad.touches = [controller.live.pad.stroke.last!]
            controller.live.pad.zone = .canvas
            controller.live.card = .stroke
        }))
        if let only { steps = steps.filter { $0.0.hasSuffix(only) } }
        next(steps[...], window, folder) {
            if only == "parts" { parts(store, controller, folder) } else if only == "readme" { readme(store, controller, folder) } else if only == nil || only == "hud" { hud(store, controller.live, folder) } else { exit(0) }
        }
    }

    private static func next(_ steps: ArraySlice<(String, () -> Void)>, _ window: NSWindow, _ folder: URL, _ done: @escaping () -> Void) {
        guard let step = steps.first else { return done() }
        step.1()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            save(window, folder.appending(path: step.0 + ".png"))
            next(steps.dropFirst(), window, folder, done)
        }
    }

    /// The editor's other panels, and the teaching sheet.
    private static func parts(_ store: Store, _ controller: PadController, _ folder: URL) {
        store.update(store.everything.id) {
            $0.bottom = PadSlider(.custom, up: .open(.init(kind: .app, value: "/System/Applications/Notes.app")), down: .keys(Keystroke("k", [.shift, .command]), name: ""))
        }
        func show(_ view: some View, _ size: CGSize) -> NSWindow {
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = NSHostingView(rootView: view.environmentObject(store).environmentObject(controller).background(.background))
            keep.append(window)
            return window
        }
        let size = CGSize(width: 940, height: 760), id = store.everything.id
        let windows = [
            ("part-slider", show(EditorPage(live: controller.live, id: id, part: .slider(.bottom)), size)),
            ("part-shapes", show(EditorPage(live: controller.live, id: id, part: .canvas), size)),
            ("teach", show(TeachSheet(live: controller.live, layoutID: id), CGSize(width: 540, height: 680))),
        ]
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            for (name, window) in windows { save(window, folder.appending(path: name + ".png")) }
            exit(0)
        }
    }

    /// The pictures in the README. Holdpad is drawn as it looks once it's allowed to run.
    private static func readme(_ store: Store, _ controller: PadController, _ folder: URL) {
        controller.pretendReady()
        let live = controller.live, id = store.everything.id
        live.pad.levels = [.left: 0.62, .right: 0.8]

        var sliding = live.pad
        sliding.held = true
        sliding.zone = .slider(.right)
        sliding.touches = [CGPoint(x: 0.94, y: 0.56)]
        let hero = HStack(spacing: 64) {
            VStack(alignment: .leading, spacing: 20) {
                Image(nsImage: NSImage(contentsOfFile: "Resources/Holdpad.icns") ?? NSImage()).resizable().frame(width: 104, height: 104)
                Text("Holdpad").font(.system(size: 58, weight: .bold).width(.expanded)).fixedSize()
                Text("Hold a key and your trackpad\nbecomes a control pad.").font(.system(size: 23)).foregroundStyle(Theme.ink.opacity(0.65)).fixedSize()
                KeyCap(text: "right ⌘", lit: true).scaleEffect(1.35, anchor: .leading).padding(.top, 10)
            }
            PadSurface(layout: store.everything, shapes: store.config.shapes, live: sliding).frame(width: 660)
        }
        .foregroundStyle(Theme.ink)
        .frame(width: 1280, height: 640)
        .background(backdrop)

        func state(_ card: HUDCard, _ change: (inout LivePad) -> Void = { _ in }) -> LiveState {
            let state = LiveState(layout: store.everything)
            state.pad.levels = [.right: 0.8]
            change(&state.pad)
            state.card = card
            return state
        }
        let cards = [state(.slider(.right, PadSlider(.volume), readout: "80")), state(.buttons) { $0.zone = .button(1) },
                     state(.matched(store.config.shapes[0], .system(.missionControl)))]
        let indicators = HStack(spacing: 0) {
            ForEach(cards.indices, id: \.self) { HUDView(live: cards[$0], store: store).frame(width: 400, height: 170) }
        }
        .offset(y: -28)
        .frame(width: 1280, height: 200)
        .background(backdrop)

        func panel(_ view: some View) -> some View { view.background(Color(nsColor: .windowBackgroundColor)) }
        let size = CGSize(width: 1040, height: 700)
        let windows: [(String, NSWindow)] = [
            ("hero", picture(hero, CGSize(width: 1280, height: 640), store, controller, corner: 0)),
            ("indicators", picture(indicators, CGSize(width: 1280, height: 200), store, controller)),
            ("editor", picture(panel(EditorPage(live: live, id: id, part: .slider(.right))), size, store, controller)),
            ("templates", picture(panel(TemplatesPage { _ in }), size, store, controller)),
        ]
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            for (name, window) in windows { save(window, folder.appending(path: name + ".png")) }
            exit(0)
        }
    }

    private static var backdrop: some View {
        RadialGradient(colors: [Color(red: 0.20, green: 0.15, blue: 0.09), Color(red: 0.055, green: 0.055, blue: 0.062)],
                       center: .init(x: 0.7, y: 0.45), startRadius: 0, endRadius: 760)
    }

    private static func picture(_ view: some View, _ size: CGSize, _ store: Store, _ controller: PadController, corner: CGFloat = 14) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = NSHostingView(rootView: view.environmentObject(store).environmentObject(controller)
            .frame(width: size.width, height: size.height).clipShape(.rect(cornerRadius: corner, style: .continuous)))
        keep.append(window)
        return window
    }

    private static func hud(_ store: Store, _ live: LiveState, _ folder: URL) {
        let window = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 520, height: 360), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(white: 0.55, alpha: 1)
        window.contentView = NSHostingView(rootView: HUDView(live: live, store: store))
        window.contentView?.layoutSubtreeIfNeeded()
        keep.append(window)
        let circle = store.config.shapes[0]
        next([
            ("hud-slider", { live.card = .slider(.right, PadSlider(.volume), readout: "40") }),
            ("hud-steps", { live.pad.travel[.left] = 0.13; live.card = .slider(.left, PadSlider(.switchTabs), readout: "") }),
            ("hud-buttons", { live.pad.zone = .button(1); live.card = .buttons }),
            ("hud-stroke", { live.card = .stroke }),
            ("hud-matched", { live.card = .matched(circle, .system(.missionControl)) }),
            ("hud-nomatch", { live.card = .noMatch }),
            ("hud-full", { store.config.preferences.hud = .full; live.pad.stroke = []; live.pad.touches = []; live.pad.zone = .slider(.right)
                live.card = .slider(.right, PadSlider(.volume), readout: "40") }),
        ], window, folder) { exit(0) }
    }

    private static func save(_ window: NSWindow, _ url: URL) {
        guard let view = window.contentView?.superview ?? window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return print("couldn't draw \(url.lastPathComponent)") }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
