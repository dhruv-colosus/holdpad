import AppKit
import SwiftUI

/// Holdpad looks like a piece of hi-fi: black glass, etched marks, one warm lamp that means "on".
enum Theme {
    /// The lamp, as light on black glass.
    static let lamp = Color(red: 1, green: 0.70, blue: 0.24)
    /// The lamp as ink, readable on the window in both appearances.
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(red: 1, green: 0.70, blue: 0.24, alpha: 1)
            : NSColor(red: 0.70, green: 0.36, blue: 0.0, alpha: 1)
    })
    static let glassTop = Color(red: 0.165, green: 0.168, blue: 0.180)
    static let glassBottom = Color(red: 0.086, green: 0.088, blue: 0.098)
    static let ink = Color(red: 0.95, green: 0.94, blue: 0.92)

    static let title = Font.system(size: 24, weight: .semibold).width(.expanded)
    static let heading = Font.system(size: 13, weight: .semibold).width(.expanded)
}

struct Card: ViewModifier {
    var padding: CGFloat = 14
    func body(content: Content) -> some View {
        content.padding(padding)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12, style: .continuous))
    }
}

extension View {
    func card(_ padding: CGFloat = 14) -> some View { modifier(Card(padding: padding)) }
}
