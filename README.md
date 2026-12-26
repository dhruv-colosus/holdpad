![Holdpad: hold a key and your trackpad becomes a control pad](docs/images/hero.png)

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Swift-native-orange" alt="Native Swift app">
  <img src="https://img.shields.io/badge/dependencies-none-FFB23D" alt="No dependencies">
</p>

<p align="center">
  <a href="../../releases/latest">Download</a> ·
  <a href="#what-it-does">What it does</a> ·
  <a href="#install">Install</a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="../../issues">Report an issue</a>
</p>

Hold a key (right ⌘ to start with) and the Mac's trackpad becomes a control pad: sliders on the edges, buttons along the top, shapes drawn in the middle. The pointer stays put while you use it. Let go and it's a normal trackpad again.

## What it does

- **Edge sliders.** Slide the left, right or bottom edge for volume, brightness, keyboard brightness, scrolling, zoom, undo and redo, your place in a track, or to move between apps, tabs and desktops. You can also give each direction an action of its own.
- **Buttons.** Up to eight along the top. Each can run a system action or a keyboard shortcut, type text, open an app or link, or run one of your Shortcuts.
- **Shapes.** Draw a circle for Mission Control, a tick for Spotlight or a Z for undo. Teach it your own by drawing them three times.
- **A layout for each app.** One layout covers everything, and any app can have its own that takes over while it's in front.
- **Haptics.** The trackpad ticks as you slide and tap.

A small indicator shows what you're doing. It can also show the whole pad, or stay hidden.

![The indicator while changing the volume, tapping a button and drawing a circle](docs/images/indicators.png)

### Make it yours

Click any part of the pad to change it, then hold the key to try it right there. Your fingers show up on the pad as you go.

![The layout editor with the right edge set to volume](docs/images/editor.png)

### Start from a template

There are 34 templates: 24 for apps such as Safari, Chrome, VS Code, Figma, Slack and Spotify, and 10 for everyday use. Layouts can be exported as `.holdpad` files and shared.

![Templates for Safari, Chrome, Finder, Mail, Notes, Messages, Calendar and Music](docs/images/templates.png)

## Install

You need macOS 14 or later and a built-in trackpad or a Magic Trackpad. The download is for Apple silicon.

1. Download the zip from [Releases](../../releases/latest), unzip it and move `Holdpad.app` to Applications.
2. Open it. The app isn't notarized by Apple, so macOS will block it the first time. Allow it in **System Settings › Privacy & Security** with **Open Anyway**.
3. In Holdpad, click **Open Settings** and turn Holdpad on in the list. macOS calls this permission **Accessibility**; macOS 27 renamed it **Device Control and Data Access**.
4. Hold right ⌘ and slide the right edge.

Holdpad needs that permission to notice the key, hold the pointer still and press shortcuts for you. It makes no network connections, and your settings stay in `~/Library/Application Support/Holdpad/config.json`.

## Build from source

You need Xcode. There are no dependencies to install.

```sh
Scripts/build.sh      # makes build/Holdpad.app
swift test
```

To edit it in Xcode, open `Package.swift`.

**After a rebuild, the permission stops working.** Without a signing certificate, macOS treats every build as a new app, even though the switch still looks on. Clear the old entry, then allow Holdpad again:

```sh
tccutil reset Accessibility studio.deora.holdpad
```

To avoid this, sign with your own certificate: `SIGN_IDENTITY="certificate name" Scripts/build.sh`.

### Where things are

| Folder | What's in it |
| --- | --- |
| `Sources/HoldpadCore` | Layouts, actions, templates, the gesture engine and the shape recognizer. No interface code. |
| `Sources/CTrackpad` | The system features with no public API: raw touches, haptics, brightness and Mission Control. |
| `Sources/Holdpad` | The app. `PadController` connects the trackpad to the engine, and the engine to actions. |
| `Tests` | The engine, shapes, templates, storage, and every slider on every edge. |

The pictures on this page are drawn by the app itself, without opening a window:

```sh
swift build && .build/debug/Holdpad --snapshot docs/images readme
```

## Good to know

- Holdpad reads the trackpad through private Apple frameworks. That rules out the Mac App Store, and a macOS update could break it.
- This is an early version. The shortcuts in the app templates haven't all been tried in every app, so [say so](../../issues) if one is wrong.

## License

[MIT](LICENSE). Use it, change it and share it, as long as you keep the copyright notice.
