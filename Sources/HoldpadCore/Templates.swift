import Foundation

public struct PadTemplate: Identifiable {
    public var id: String { name }
    public let name: String
    public let symbol: String
    /// Set when the template is made for one app.
    public let bundleID: String?
    public let summary: String
    let left: PadSlider, right: PadSlider, bottom: PadSlider?
    let buttons: [PadAction]

    public func layout() -> PadLayout {
        var layout = PadLayout(name: name, bundleID: bundleID, buttons: buttons.map { PadButton($0) })
        layout.left = left
        layout.right = right
        if let bottom { layout.bottom = bottom }
        layout.shapeActions = Starter.shapeActions
        return layout
    }

    // A compact way to write them down.
    private init(_ name: String, _ symbol: String, _ bundleID: String?, _ summary: String,
                 left: PadSlider, right: PadSlider, bottom: PadSlider? = nil, _ buttons: [PadAction]) {
        self.name = name; self.symbol = symbol; self.bundleID = bundleID; self.summary = summary
        self.left = left; self.right = right; self.bottom = bottom; self.buttons = buttons
    }
    private static func k(_ name: String, _ key: String, _ m: KeyModifiers = .command) -> PadAction {
        .keys(Keystroke(key, m), name: name)
    }
    private static func c(_ name: String, _ code: UInt16, _ m: KeyModifiers = []) -> PadAction {
        .keys(Keystroke(code: code, m), name: name)
    }
    private static func s(_ action: SystemAction) -> PadAction { .system(action) }
    private static let volume = PadSlider(.volume), brightness = PadSlider(.brightness), scroll = PadSlider(.scroll)
    private static let zoom = PadSlider(.zoom), tabs = PadSlider(.switchTabs), undo = PadSlider(.undoRedo)

    public static let everyday: [PadTemplate] = [
        .init("Media", "music.note", nil, "Playback along the top, your place in the track below", left: brightness, right: volume,
              bottom: PadSlider(.trackPosition), [s(.previousTrack), s(.playPause), s(.nextTrack)]),
        .init("Editing", "pencil", nil, "Clipboard and undo, one tap away", left: undo, right: scroll,
              [s(.copy), s(.paste), s(.cut), s(.undo), s(.redo), s(.selectAll)]),
        .init("Windows and Spaces", "macwindow.on.rectangle", nil, "Move between apps, windows and desktops",
              left: PadSlider(.switchApps), right: volume, bottom: PadSlider(.switchDesktops),
              [s(.missionControl), s(.appWindows), s(.showDesktop), s(.lastApp), s(.minimize), s(.fullScreen)]),
        .init("Browsing", "globe", nil, "Tabs on the left, zoom on the right", left: tabs, right: zoom,
              [s(.back), s(.forward), s(.reload), s(.newTab), s(.closeTab), s(.reopenTab)]),
        .init("Writing", "text.cursor", nil, "Bold, italic and the words around the cursor", left: undo, right: scroll,
              bottom: PadSlider(.custom, up: c("Word Right", 124, .option), down: c("Word Left", 123, .option)),
              [k("Bold", "b"), k("Italic", "i"), k("Underline", "u"), k("Find", "f"), k("Save", "s")]),
        .init("Reading", "book", nil, "One thumb to scroll, one to zoom", left: zoom, right: scroll,
              [c("Page Up", 116), c("Page Down", 121), k("Find", "f"), s(.copy)]),
        .init("Screenshots", "camera.viewfinder", nil, "Every kind of capture", left: brightness, right: zoom,
              [s(.screenshotArea), s(.screenshotFull), s(.screenshotTools), s(.paste)]),
        .init("Presenter", "play.rectangle", nil, "Big buttons for slides", left: brightness, right: volume,
              [c("Previous", 123), c("Next", 124)]),
        .init("Mac Controls", "slider.horizontal.3", nil, "Screen, sound, keyboard light and lock", left: brightness, right: volume,
              bottom: PadSlider(.keyboardBrightness), [s(.mute), s(.showDesktop), s(.sleepDisplay), s(.lockScreen)]),
        .init("Minimal", "circle", nil, "Two sliders and one button", left: brightness, right: volume, [s(.playPause)]),
    ]

    public static let apps: [PadTemplate] = [
        .init("Safari", "safari", "com.apple.Safari", "Tabs, Reader and zoom", left: tabs, right: zoom,
              [s(.back), s(.forward), s(.reload), s(.newTab), s(.closeTab), s(.reopenTab),
               k("All Tabs", "\\", [.shift, .command]), k("Reader", "r", [.shift, .command])]),
        .init("Chrome", "globe", "com.google.Chrome", "Tabs, address bar and DevTools", left: tabs, right: zoom,
              [s(.back), s(.forward), s(.reload), s(.newTab), s(.closeTab), s(.reopenTab), k("Address", "l"),
               k("DevTools", "i", [.option, .command])]),
        .init("Finder", "folder", "com.apple.finder", "Get around folders", left: tabs, right: scroll,
              [s(.back), s(.forward), k("New Folder", "n", [.shift, .command]), k("Quick Look", "y"),
               k("Get Info", "i"), k("Go to", "g", [.shift, .command])]),
        .init("Mail", "envelope", "com.apple.mail", "Reply, archive, next", left: scroll, right: volume,
              [k("New", "n"), k("Reply", "r"), k("Reply All", "r", [.shift, .command]),
               k("Forward", "f", [.shift, .command]), k("Archive", "a", [.control, .command])]),
        .init("Notes", "note.text", "com.apple.Notes", "Headings, checklists and tables", left: undo, right: scroll,
              [k("New", "n"), k("Checklist", "l", [.shift, .command]), k("Heading", "h", [.shift, .command]),
               k("Body", "b", [.shift, .command]), k("Table", "t", [.option, .command])]),
        .init("Messages", "message", "com.apple.MobileSMS", "Between conversations", left: tabs, right: scroll,
              [k("New", "n"), k("Find", "f"), s(.previousTab), s(.nextTab)]),
        .init("Calendar", "calendar", "com.apple.iCal", "Day, week, month and today", left: scroll, right: volume,
              bottom: PadSlider(.custom, up: c("Later", 124, .command), down: c("Earlier", 123, .command)),
              [k("Today", "t"), k("Day", "1"), k("Week", "2"), k("Month", "3"), k("New Event", "n")]),
        .init("Music", "music.note", "com.apple.Music", "Playback and your place in the song", left: brightness, right: volume,
              bottom: PadSlider(.trackPosition), [s(.previousTrack), s(.playPause), s(.nextTrack)]),
        .init("Spotify", "music.note.list", "com.spotify.client", "Playback and your place in the song", left: brightness,
              right: volume, bottom: PadSlider(.trackPosition), [s(.previousTrack), s(.playPause), s(.nextTrack)]),
        .init("Photos", "photo", "com.apple.Photos", "Flick through, favorite, rotate", left: zoom, right: brightness,
              bottom: PadSlider(.custom, up: c("Next", 124), down: c("Previous", 123)),
              [k("Favorite", ".", []), c("Edit", 36), k("Rotate", "r"), k("Info", "i")]),
        .init("Preview", "doc.richtext", "com.apple.Preview", "Pages, zoom and markup", left: zoom, right: scroll,
              [k("Markup", "a", [.shift, .command]), k("Rotate Left", "l"), k("Rotate", "r"), k("Find", "f")]),
        .init("Keynote", "play.rectangle", "com.apple.iWork.Keynote", "Slides, groups and play", left: undo, right: zoom,
              [k("Play", "p", [.option, .command]), k("New Slide", "n", [.shift, .command]), k("Duplicate", "d"),
               k("Group", "g", [.option, .command])]),
        .init("Pages", "doc.text", "com.apple.iWork.Pages", "Text styles and undo", left: undo, right: zoom,
              [k("Bold", "b"), k("Italic", "i"), k("Underline", "u"), k("Find", "f")]),
        .init("Xcode", "hammer", "com.apple.dt.Xcode", "Run, stop, test, jump", left: tabs, right: scroll,
              [k("Run", "r"), k("Stop", "."), k("Build", "b"), k("Test", "u"),
               k("Open", "o", [.shift, .command]), k("Navigator", "0")]),
        .init("VS Code", "chevron.left.forwardslash.chevron.right", "com.microsoft.VSCode", "Palette, terminal and files",
              left: tabs, right: zoom,
              [k("Commands", "p", [.shift, .command]), k("Go to File", "p"), k("Terminal", "`", .control),
               k("Sidebar", "b"), k("Comment", "/"), k("Search", "f", [.shift, .command]), k("Save", "s")]),
        .init("Cursor", "cursorarrow.rays", "com.todesktop.230313mzl4w4u92", "Chat, edit in place and files", left: tabs, right: zoom,
              [k("Chat", "l"), k("Edit", "k"), k("Commands", "p", [.shift, .command]), k("Go to File", "p"),
               k("Terminal", "`", .control), k("Save", "s")]),
        .init("Terminal", "terminal", "com.apple.Terminal", "Last command, clear, stop", left: tabs, right: zoom,
              [c("Last", 126), c("Run", 36), k("Clear", "k"), k("Stop", "c", .control), s(.newTab)]),
        .init("Slack", "number", "com.tinyspeck.slackmacgap", "Jump, unreads and threads", left: scroll, right: volume,
              [k("Jump to", "k"), k("Unreads", "a", [.shift, .command]), k("Threads", "t", [.shift, .command]), s(.back)]),
        .init("Zoom", "video", "us.zoom.xos", "Mute, camera, share", left: brightness, right: volume,
              [k("Mute", "a", [.shift, .command]), k("Camera", "v", [.shift, .command]), k("Share", "s", [.shift, .command])]),
        .init("Figma", "paintbrush.pointed", "com.figma.Desktop", "Tools, components and zoom", left: undo, right: zoom,
              [k("Move", "v", []), k("Frame", "f", []), k("Text", "t", []), k("Rectangle", "r", []),
               k("Comment", "c", []), k("Component", "k", [.option, .command]), k("Hide UI", "\\")]),
        .init("Photoshop", "paintbrush", "com.adobe.Photoshop", "Brush size under your finger",
              left: PadSlider(.custom, up: k("Bigger Brush", "]", []), down: k("Smaller Brush", "[", [])), right: zoom,
              [k("Brush", "b", []), k("Eraser", "e", []), k("Lasso", "l", []), s(.undo), k("Deselect", "d")]),
        .init("Final Cut Pro", "film", "com.apple.FinalCut", "Blade, select and frame by frame", left: undo, right: zoom,
              bottom: PadSlider(.custom, up: c("Next Frame", 124), down: c("Previous Frame", 123)),
              [c("Play", 49), k("Select", "a", []), k("Blade", "b", []), k("Cut Here", "b")]),
        .init("Logic Pro", "pianokeys", "com.apple.logic10", "Transport, cycle and mixer", left: undo, right: volume,
              [c("Play", 49), k("Record", "r", []), k("Cycle", "c", []), k("Click", "k", []), k("Mixer", "x", [])]),
        .init("Notion", "square.text.square", "notion.id", "Search, new page, sidebar", left: undo, right: scroll,
              [k("Search", "p"), k("New Page", "n"), s(.back), s(.forward), k("Sidebar", "\\")]),
    ]
}
