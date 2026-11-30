import Foundation

/// Where the user is in the first-run guide. Granting Screen Recording makes macOS quit and
/// reopen Orbit ("Quit & Reopen"), so progress is persisted and the guide resumes where it was.
public final class WelcomeProgress {
    public enum Action: Equatable, Sendable {
        /// Show the guide at this step.
        case showGuide(step: Int)
        /// Orbit is set up; point at its menu bar icon so it doesn't seem to vanish.
        case pointAtMenuBar
    }

    // Keys match what earlier versions stored, so existing users stay onboarded.
    static let onboardedKey = "onboardingCompleted"
    static let stepKey = "welcomeStep"

    private let defaults: UserDefaults
    private let stepCount: Int

    public init(defaults: UserDefaults = .standard, stepCount: Int) {
        self.defaults = defaults
        self.stepCount = stepCount
    }

    public var hasOnboarded: Bool { defaults.bool(forKey: Self.onboardedKey) }

    /// The step to resume at, if one was saved and still exists.
    public var savedStep: Int? {
        guard let step = defaults.object(forKey: Self.stepKey) as? Int, (0..<stepCount).contains(step) else { return nil }
        return step
    }

    /// What to show when Orbit launches.
    public func launchAction() -> Action {
        hasOnboarded ? .pointAtMenuBar : .showGuide(step: savedStep ?? 0)
    }

    /// What to show when Orbit is opened again while already running (Finder, Spotlight, Launchpad).
    public func reopenAction(hasVisibleWindows: Bool) -> Action? {
        if !hasOnboarded { return .showGuide(step: savedStep ?? 0) }
        return hasVisibleWindows ? nil : .pointAtMenuBar
    }

    public func stepShown(_ step: Int) {
        defaults.set(step, forKey: Self.stepKey)
    }

    /// The user pressed Done.
    public func finished() {
        defaults.set(true, forKey: Self.onboardedKey)
        defaults.removeObject(forKey: Self.stepKey)
    }

    /// The guide's window closed. Closing it yourself counts as done (it's in the menu if wanted);
    /// windows closing because Orbit is quitting — including macOS's "Quit & Reopen" — don't.
    public func guideClosed(byQuitting: Bool) {
        if !byQuitting { finished() }
    }
}
