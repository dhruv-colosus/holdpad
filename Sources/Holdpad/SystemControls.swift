import AppKit
import AudioToolbox
import CoreAudio
import CTrackpad
import HoldpadCore

/// Levels from 0 to 1. nil means this Mac, or this output, can't do it.
enum Levels {
    static func read(_ kind: SliderKind) -> Double? {
        switch kind {
        case .volume: return Volume.level
        case .brightness: return Display.level
        case .keyboardBrightness:
            var value: Float = 0
            return HPGetKeyboardBrightness(&value) ? Double(value) : nil
        default: return nil
        }
    }

    static func write(_ kind: SliderKind, _ value: Double) {
        switch kind {
        case .volume: Volume.level = value
        case .brightness: Display.level = value
        case .keyboardBrightness: _ = HPSetKeyboardBrightness(Float(value))
        default: break
        }
    }
}

enum Volume {
    private static var device: AudioObjectID? {
        var id = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    private static func get<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ initial: T) -> T? {
        guard let device else { return nil }
        var value = initial, size = UInt32(MemoryLayout<T>.size)
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func set<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ value: T) {
        guard let device else { return }
        var value = value
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(device, &address) else { return }
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value)
    }

    static var level: Double? {
        get { get(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0)).map(Double.init) }
        set {
            guard let newValue else { return }
            set(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(newValue))
            if newValue > 0, isMuted { isMuted = false }
        }
    }
    static var isMuted: Bool {
        get { get(kAudioDevicePropertyMute, UInt32(0)) == 1 }
        set { set(kAudioDevicePropertyMute, UInt32(newValue ? 1 : 0)) }
    }
}

enum Display {
    /// The screen the pointer is on if it can be dimmed, else any screen that can.
    private static var target: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), count: UInt32 = 0
        if let point = CGEvent(source: nil)?.location { CGGetDisplaysWithPoint(point, 1, &ids, &count) }
        var candidates = Array(ids.prefix(Int(count)))
        CGGetOnlineDisplayList(8, &ids, &count)
        candidates += ids.prefix(Int(count))
        var value: Float = 0
        return candidates.first { HPGetDisplayBrightness($0, &value) }
    }
    static var level: Double? {
        get {
            var value: Float = 0
            guard let target, HPGetDisplayBrightness(target, &value) else { return nil }
            return Double(value)
        }
        set { if let newValue, let target { _ = HPSetDisplayBrightness(target, Float(newValue)) } }
    }
}

/// Reads and sets the place in the current track, in Music or Spotify.
final class TrackScrubber {
    private(set) var position: Double?      // 0...1
    private var app = "", duration = 0.0
    private static let queue = DispatchQueue(label: "Holdpad.track", qos: .userInitiated)

    static var runningPlayers: [String] {
        let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        return [("com.spotify.client", "Spotify"), ("com.apple.Music", "Music")].filter { running.contains($0.0) }.map(\.1)
    }

    func load(from apps: [String], _ done: @escaping () -> Void) {
        Self.queue.async {
            var found: (String, Double, Double)?
            for app in apps {
                let out = Self.run("tell application \"\(app)\" to return (player state as text) & \"|\" & (player position as integer) & \"|\" & ((duration of current track) as integer)")
                let parts = out.split(separator: "|")
                guard parts.count == 3, let at = Double(parts[1]), var length = Double(parts[2]), length > 0 else { continue }
                if app == "Spotify" { length /= 1000 }
                if found == nil || parts[0] == "playing" { found = (app, at, length) }
                if parts[0] == "playing" { break }
            }
            DispatchQueue.main.async {
                if let found { self.app = found.0; self.duration = found.2; self.position = min(found.1 / found.2, 1) }
                done()
            }
        }
    }

    func move(by delta: Double) { position = position.map { min(max($0 + delta, 0), 1) } }

    var clock: String {
        guard let position else { return "–:––" }
        let seconds = Int(position * duration)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    func commit() {
        guard let position else { return }
        let app = app, seconds = Int(position * duration)
        Self.queue.async { _ = Self.run("tell application \"\(app)\" to set player position to \(seconds)") }
    }

    private static func run(_ script: String) -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
