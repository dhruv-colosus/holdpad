import AppKit
import Combine
import HoldpadCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private(set) var store: Store!
    private(set) var controller: PadController!
    private(set) var navigation: Navigation!
    private var hud: HUDWindow!
    private var window: NSWindow?
    private var statusItem: NSStatusItem!
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > index + 1 {
            return Snapshots.run(into: URL(filePath: CommandLine.arguments[index + 1]), only: CommandLine.arguments.dropFirst(index + 2).first)
        }
        #endif
        // A second copy would hold the pointer twice.
        let id = Bundle.main.bundleIdentifier ?? ""
        if let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) {
            other.activate()
            return NSApp.terminate(nil)
        }
        store = Store()
        controller = PadController(store: store)
        navigation = Navigation(page: .layout(store.everything.id))
        hud = HUDWindow(live: controller.live, store: store)
        NSApp.mainMenu = makeMainMenu()
        makeStatusItem()
        controller.start()
        if !controller.isTrusted || !UserDefaults.standard.bool(forKey: "opened") {
            UserDefaults.standard.set(true, forKey: "opened")
            showWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { showWindow(); return true }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.stop()
        store?.saveNow()
    }

    // MARK: Window

    @objc func showWindow() {
        NSApp.setActivationPolicy(.regular)     // in the Dock while the window is open
        if window == nil {
            window = Self.makeWindow(store, controller, navigation)
            window?.delegate = self
            window?.center()
            window?.setFrameAutosaveName("main")
        }
        controller.showsTouches = true
        controller.readLevels()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    static func makeWindow(_ store: Store, _ controller: PadController, _ navigation: Navigation) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1160, height: 740),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Holdpad"
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.contentViewController = NSHostingController(
            rootView: MainView(navigation: navigation).environmentObject(store).environmentObject(controller))
        window.setContentSize(CGSize(width: 1160, height: 740))
        return window
    }

    func windowWillClose(_ notification: Notification) {
        controller.showsTouches = false
        controller.live.pad.touches = []
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: Menus

    private func makeStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.menu = NSMenu()
        statusItem.menu?.delegate = self
        // Lights up while the key is held; dims when off.
        Publishers.CombineLatest3(controller.live.$pad.map(\.held).removeDuplicates(),
                                  store.$config.map(\.preferences.isOn).removeDuplicates(), controller.$isTrusted)
            .receive(on: RunLoop.main)
            .sink { [weak self] held, on, trusted in
                let button = self?.statusItem.button
                button?.image = Self.icon(filled: held)
                button?.appearsDisabled = !on || !trusted
                button?.setAccessibilityLabel("Holdpad")
            }.store(in: &bag)
    }

    /// A pad with one edge lit.
    static func icon(filled: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let pad = NSBezierPath(roundedRect: NSRect(x: 1.75, y: 3.75, width: 14.5, height: 10.5), xRadius: 2.8, yRadius: 2.8)
            pad.lineWidth = 1.5
            NSColor.black.set()
            pad.stroke()
            if filled { pad.fill(); NSGraphicsContext.current?.compositingOperation = .clear }
            NSBezierPath(roundedRect: NSRect(x: 4.5, y: 6, width: 2, height: 6), xRadius: 1, yRadius: 1).fill()
            NSBezierPath(ovalIn: NSRect(x: 9.8, y: 7.4, width: 3.2, height: 3.2)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let preferences = store.config.preferences
        let line = !controller.isTrusted ? "Needs permission" : "Hold \(preferences.trigger.display) · \(controller.live.layout.name)"
        menu.addItem(withTitle: line, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        let toggle = menu.addItem(withTitle: "Holdpad On", action: #selector(toggleOn), keyEquivalent: "")
        toggle.target = self
        toggle.state = preferences.isOn ? .on : .off
        menu.addItem(withTitle: "Edit Pad…", action: #selector(showWindow), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Holdpad", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    @objc private func toggleOn() { store.config.preferences.isOn.toggle() }
    @objc private func showSettings() { navigation.page = .settings; showWindow() }

    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [(String, Selector?, String, NSEvent.ModifierFlags)]) {
            let menu = NSMenu(title: title)
            for (name, action, key, flags) in items {
                if name == "-" { menu.addItem(.separator()); continue }
                let item = menu.addItem(withTitle: name, action: action, keyEquivalent: key)
                item.keyEquivalentModifierMask = flags
                if action == #selector(showSettings) { item.target = self }
            }
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
        }
        add("Holdpad", [
            ("About Holdpad", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", []), ("-", nil, "", []),
            ("Settings…", #selector(showSettings), ",", .command), ("-", nil, "", []),
            ("Hide Holdpad", #selector(NSApplication.hide), "h", .command),
            ("Quit Holdpad", #selector(NSApplication.terminate), "q", .command),
        ])
        add("Edit", [
            ("Undo", Selector(("undo:")), "z", .command), ("Redo", Selector(("redo:")), "z", [.command, .shift]), ("-", nil, "", []),
            ("Cut", #selector(NSText.cut), "x", .command), ("Copy", #selector(NSText.copy(_:)), "c", .command),
            ("Paste", #selector(NSText.paste), "v", .command), ("Select All", #selector(NSText.selectAll), "a", .command),
        ])
        add("Window", [
            ("Close", #selector(NSWindow.performClose), "w", .command), ("Minimize", #selector(NSWindow.performMiniaturize), "m", .command),
            ("Zoom", #selector(NSWindow.performZoom), "", []),
        ])
        return main
    }
}
