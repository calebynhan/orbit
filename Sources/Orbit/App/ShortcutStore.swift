import Foundation
import OrbitCore

/// Persists the user's chosen global shortcut and who owns ⇧⌘5. First-run state is `WelcomeProgress`.
enum ShortcutStore {
    private static let shortcutKey = "globalShortcut"

    static var shortcut: KeyboardShortcut {
        get {
            guard
                let data = UserDefaults.standard.data(forKey: shortcutKey),
                let stored = try? JSONDecoder().decode(KeyboardShortcut.self, from: data)
            else { return .default }
            return stored
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: shortcutKey)
            }
        }
    }

    private static let ownsCommandShift5Key = "orbitOwnsCommandShift5"

    /// The user chose "Use ⇧⌘5 for Orbit" and hasn't given it back. Orbit still hands ⇧⌘5 to
    /// macOS whenever it quits, and takes it again on launch.
    static var orbitOwnsCommandShift5: Bool {
        get { UserDefaults.standard.bool(forKey: ownsCommandShift5Key) }
        set { UserDefaults.standard.set(newValue, forKey: ownsCommandShift5Key) }
    }

    static var hasRecordedCommandShift5Choice: Bool {
        UserDefaults.standard.object(forKey: ownsCommandShift5Key) != nil
    }
}
