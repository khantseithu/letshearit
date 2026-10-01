import Foundation

@main
enum PlaybackSpeedChecks {
    static func main() {
        let defaults = UserDefaults(suiteName: "letshearit-playback-speed-\(UUID().uuidString)")!
        guard PlaybackSpeed.restore(from: defaults) == 1 else {
            fatalError("The default playback speed should be 1×.")
        }
        defaults.set(1.55, forKey: "playbackSpeed")
        guard PlaybackSpeed.restore(from: defaults) == 1.55 else {
            fatalError("The saved fractional playback speed was not restored.")
        }
        defaults.set(3.5, forKey: "playbackSpeed")
        guard PlaybackSpeed.restore(from: defaults) == 2,
              PlaybackSpeed.clamp(0.2) == 0.75 else {
            fatalError("Playback speed was not clamped to the supported range.")
        }
    }
}
