import Foundation
import OrbitCore

/// Persists the user's chosen global shortcut and first-run state.
enum ShortcutStore {
    private static let shortcutKey = "globalShortcut"
    static let onboardedKey = "onboardingCompleted"
    private static let welcomeStepKey = "welcomeStep"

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

    static var hasOnboarded: Bool {
        get { UserDefaults.standard.bool(forKey: onboardedKey) }
        set { UserDefaults.standard.set(newValue, forKey: onboardedKey) }
    }

    /// The welcome guide step the user last saw. Granting Screen Recording makes macOS quit and
    /// reopen Orbit, so the guide resumes here instead of vanishing mid-setup.
    static var welcomeStep: Int? {
        get { UserDefaults.standard.object(forKey: welcomeStepKey) as? Int }
        set { UserDefaults.standard.set(newValue, forKey: welcomeStepKey) }
    }
}
