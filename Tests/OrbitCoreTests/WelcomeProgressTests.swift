import XCTest
@testable import OrbitCore

/// Feedback: "After access permissions granted and Orbit restarts, no introduction.
/// Had to find Orbit in the menu bar."
final class WelcomeProgressTests: XCTestCase {
    private static let steps = 4 // intro, permissions, shortcut, how-to
    private static let permissions = 1
    private var suite: String!
    private var defaults: UserDefaults!

    override func setUp() {
        suite = "orbit-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    /// A fresh launch of Orbit reading the same saved settings.
    private func launch() -> WelcomeProgress {
        WelcomeProgress(defaults: defaults, stepCount: Self.steps)
    }

    func testFirstLaunchShowsTheGuideFromTheStart() {
        XCTAssertEqual(launch().launchAction(), .showGuide(step: 0))
    }

    /// The reported bug, end to end: grant Screen Recording, macOS quits and reopens Orbit.
    func testGrantingScreenRecordingThenRelaunchResumesTheGuide() {
        let first = launch()
        first.stepShown(1) // the user reaches "Allow"
        first.stepShown(Self.permissions) // clicks Screen: macOS shows "Quit & Reopen"
        first.guideClosed(byQuitting: true) // Orbit quits; its windows close on the way out

        let relaunched = launch()
        XCTAssertFalse(relaunched.hasOnboarded, "quitting mid-guide must not count as finishing it")
        XCTAssertEqual(relaunched.launchAction(), .showGuide(step: Self.permissions))
    }

    func testQuittingMidGuideAnyWayResumesThere() {
        let first = launch()
        first.stepShown(2)
        first.guideClosed(byQuitting: true)
        XCTAssertEqual(launch().launchAction(), .showGuide(step: 2))
    }

    func testFinishingPointsAtTheMenuBarOnEveryLaterLaunch() {
        let first = launch()
        first.stepShown(3)
        first.finished()

        let next = launch()
        XCTAssertEqual(next.launchAction(), .pointAtMenuBar)
        XCTAssertNil(next.savedStep)
    }

    func testClosingTheGuideYourselfCountsAsDone() {
        let first = launch()
        first.stepShown(1)
        first.guideClosed(byQuitting: false)
        XCTAssertEqual(launch().launchAction(), .pointAtMenuBar)
    }

    func testOpeningOrbitAgainWhileRunningShowsWhereItIs() {
        let progress = launch()
        XCTAssertEqual(progress.reopenAction(hasVisibleWindows: false), .showGuide(step: 0))
        progress.finished()
        XCTAssertEqual(progress.reopenAction(hasVisibleWindows: false), .pointAtMenuBar)
        XCTAssertNil(progress.reopenAction(hasVisibleWindows: true), "an open editor already shows Orbit")
    }

    func testStepThatNoLongerExistsStartsOver() {
        defaults.set(9, forKey: WelcomeProgress.stepKey)
        XCTAssertEqual(launch().launchAction(), .showGuide(step: 0))
    }

    func testPeopleWhoOnboardedBeforeThisChangeStayOnboarded() {
        defaults.set(true, forKey: "onboardingCompleted")
        XCTAssertEqual(launch().launchAction(), .pointAtMenuBar)
    }
}
