import AppKit
import HoldpadCore
import SwiftUI
import UniformTypeIdentifiers

enum Page: Hashable { case layout(UUID), shapes, templates, settings }

final class Navigation: ObservableObject {
    @Published var page: Page
    init(page: Page) { self.page = page }
}

struct MainView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var controller: PadController
    @ObservedObject var navigation: Navigation
    @State private var removing: PadLayout?
    @State private var problem: String?

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { navigation.page }, set: { if let page = $0 { navigation.page = page } })) {
                Section("Layouts") {
                    ForEach(store.config.layouts) { layout in
                        Label { Text(layout.name) } icon: { LayoutIcon(layout: layout, size: 20) }
                            .tag(Page.layout(layout.id))
                            .contextMenu {
                                Button("Save to File…") { export(layout) }
                                if layout.bundleID != nil { Button("Remove…", role: .destructive) { removing = layout } }
                            }
                    }
                }
                Section("Library") {
                    item("Templates", "square.on.square").tag(Page.templates)
                    item("Shapes", "scribble").tag(Page.shapes)
                    item("Settings", "gearshape").tag(Page.settings)
                }
            }
            .safeAreaInset(edge: .bottom) { status }
            .navigationSplitViewColumnWidth(min: 200, ideal: 216, max: 280)
        } detail: {
            switch navigation.page {
            case .layout(let id): EditorPage(live: controller.live, id: store.layout(id) == nil ? store.everything.id : id)
            case .shapes: ShapesPage(live: controller.live)
            case .templates: TemplatesPage { navigation.page = .layout($0) }
            case .settings: SettingsPage()
            }
        }
        .navigationTitle("Holdpad")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Layout for an App…") { addApp() }
                    Button("Layout from a File…") { importFile() }
                } label: { Label("Add Layout", systemImage: "plus") }
            }
        }
        .tint(Theme.accent)
        .frame(minWidth: 980, minHeight: 640)
        .confirmationDialog("Remove the \(removing?.name ?? "") layout?", isPresented: .constant(removing != nil), presenting: removing) { layout in
            Button("Remove Layout", role: .destructive) {
                if navigation.page == .layout(layout.id) { navigation.page = .layout(store.everything.id) }
                store.removeLayout(layout.id); removing = nil
            }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: { Text("\($0.name) goes back to using Everything.") }
        .alert(problem ?? "", isPresented: .constant(problem != nil)) { Button("OK") { problem = nil } }
    }

    private func item(_ title: String, _ symbol: String) -> some View {
        Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(Theme.accent) }
    }

    private var status: some View {
        let on = store.config.preferences.isOn
        let ready = on && controller.isTrusted && controller.trackpads > 0
        return HStack(spacing: 9) {
            Circle().fill(ready ? Theme.lamp : .secondary.opacity(0.5)).frame(width: 8, height: 8)
                .shadow(color: Theme.lamp.opacity(ready ? 0.9 : 0), radius: 4)
            Text(!on ? "Off" : !controller.isTrusted ? "Needs permission" : controller.trackpads == 0 ? "No trackpad" : "Ready")
            Spacer()
            Toggle("Holdpad", isOn: $store.config.preferences.isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini).tint(Theme.accent)
        }
        .font(.callout).padding(14)
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.prompt = "Add Layout"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let id = Bundle(url: url)?.bundleIdentifier else { problem = "That app has no identifier, so it can't have its own layout."; return }
        navigation.page = .layout(store.addLayout(name: url.deletingPathExtension().lastPathComponent, bundleID: id))
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.holdpad, .json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { navigation.page = .layout(try store.importLayout(from: url)) } catch { problem = "That file isn't a Holdpad layout." }
    }

    private func export(_ layout: PadLayout) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.holdpad]
        panel.nameFieldStringValue = layout.name
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try store.export(layout.id, to: url) } catch { problem = "Couldn't save the layout. \(error.localizedDescription)" }
    }
}

extension UTType { static let holdpad = UTType(exportedAs: "studio.deora.holdpad.layout", conformingTo: .json) }
