/// Who answers ⇧⌘5 while Orbit runs, and making sure macOS gets it back when Orbit quits.
///
/// Taking ⇧⌘5 means switching off macOS's "Screenshot and recording options" shortcut. If that
/// stayed off after quitting Orbit, ⇧⌘5 would do nothing at all. So Orbit hands it back on quit
/// and takes it again on the next launch, as long as the user still wants Orbit to have it.
public enum ScreenshotShortcutOwnership {
    public enum Change: Equatable, Sendable {
        /// Switch macOS's shortcut off so ⇧⌘5 reaches Orbit.
        case takeFromMacOS
        /// Switch macOS's shortcut back on.
        case giveBackToMacOS
    }

    /// - Parameters:
    ///   - orbitWantsIt: the user chose "Use ⇧⌘5 for Orbit" and hasn't given it back.
    ///   - macOSHasIt: macOS's own ⇧⌘5 shortcut is currently on.
    ///   - orbitUsesCommandShift5: Orbit's recording shortcut is ⇧⌘5.
    public static func onLaunch(orbitWantsIt: Bool, macOSHasIt: Bool, orbitUsesCommandShift5: Bool) -> Change? {
        orbitWantsIt && macOSHasIt && orbitUsesCommandShift5 ? .takeFromMacOS : nil
    }

    /// Quitting Orbit always leaves ⇧⌘5 working: macOS's toolbar comes back.
    public static func onQuit(orbitWantsIt: Bool, macOSHasIt: Bool) -> Change? {
        orbitWantsIt && !macOSHasIt ? .giveBackToMacOS : nil
    }
}
