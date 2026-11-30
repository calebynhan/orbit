import XCTest
@testable import OrbitCore

/// "Make it easy to disable Orbit and have the regular screenshot toolbar come back."
final class ScreenshotShortcutOwnershipTests: XCTestCase {
    func testQuittingOrbitGivesCommandShift5BackToMacOS() {
        XCTAssertEqual(ScreenshotShortcutOwnership.onQuit(orbitWantsIt: true, macOSHasIt: false), .giveBackToMacOS)
    }

    func testNextLaunchTakesItAgain() {
        XCTAssertEqual(
            ScreenshotShortcutOwnership.onLaunch(orbitWantsIt: true, macOSHasIt: true, orbitUsesCommandShift5: true),
            .takeFromMacOS
        )
    }

    func testAfterGivingItBackOrbitLeavesItAlone() {
        XCTAssertNil(ScreenshotShortcutOwnership.onLaunch(orbitWantsIt: false, macOSHasIt: true, orbitUsesCommandShift5: true))
        XCTAssertNil(ScreenshotShortcutOwnership.onQuit(orbitWantsIt: false, macOSHasIt: true))
    }

    func testNeverTouchesAShortcutTheUserTurnedOffThemselves() {
        // Off in System Settings by the user, not by Orbit: quitting Orbit mustn't switch it on.
        XCTAssertNil(ScreenshotShortcutOwnership.onQuit(orbitWantsIt: false, macOSHasIt: false))
    }

    func testDoesNotTakeItWhenOrbitUsesAnotherShortcut() {
        XCTAssertNil(ScreenshotShortcutOwnership.onLaunch(orbitWantsIt: true, macOSHasIt: true, orbitUsesCommandShift5: false))
    }

    func testFullCycle() {
        // Use ⇧⌘5 for Orbit → quit → relaunch → quit: macOS has it whenever Orbit isn't running.
        var macOSHasIt = false // Orbit took it
        for _ in 0..<3 {
            if ScreenshotShortcutOwnership.onQuit(orbitWantsIt: true, macOSHasIt: macOSHasIt) == .giveBackToMacOS { macOSHasIt = true }
            XCTAssertTrue(macOSHasIt, "Orbit not running: ⇧⌘5 opens macOS's toolbar")
            if ScreenshotShortcutOwnership.onLaunch(orbitWantsIt: true, macOSHasIt: macOSHasIt, orbitUsesCommandShift5: true) == .takeFromMacOS { macOSHasIt = false }
            XCTAssertFalse(macOSHasIt, "Orbit running: ⇧⌘5 opens Orbit")
        }
    }
}
