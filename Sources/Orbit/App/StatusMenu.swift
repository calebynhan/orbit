import AppKit
import OrbitCore
import SwiftUI

/// Menu bar item. Idle: a menu. Recording: a red stop button with elapsed time (like macOS's own).
@MainActor
final class StatusMenu: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let coordinator: RecordingCoordinator
    private let openRecording: () -> Void
    private let showWelcome: () -> Void
    private let setOrbitOwnsShortcut: (Bool) -> Void
    private var clock: Timer?
    private var hint: NSPopover?
    private var hintTimer: Timer?

    /// - Parameter setOrbitOwnsShortcut: `true` = take ⌘⇧5 from macOS, `false` = give it back.
    init(coordinator: RecordingCoordinator, openRecording: @escaping () -> Void, showWelcome: @escaping () -> Void, setOrbitOwnsShortcut: @escaping (Bool) -> Void) {
        self.coordinator = coordinator
        self.openRecording = openRecording
        self.showWelcome = showWelcome
        self.setOrbitOwnsShortcut = setOrbitOwnsShortcut
        super.init()
        showIdle()
    }

    /// Rebuilds the idle menu, e.g. after the ⌘⇧5 owner changes.
    func refresh() {
        if !coordinator.isRecording, !coordinator.isBusy { showIdle() }
    }

    /// Points at the menu bar icon, so a menu-bar-only app doesn't seem to vanish after launch.
    /// Closes itself after a few seconds or on the next click.
    func showHint() {
        guard !coordinator.isRecording, !coordinator.isBusy, let button = item.button, button.window != nil else { return }
        closeHint()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.contentViewController = NSHostingController(rootView: MenuBarHint(shortcut: ShortcutStore.shortcut))
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        hint = popover
        let timer = Timer(timeInterval: 6, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeHint() }
        }
        RunLoop.main.add(timer, forMode: .common)
        hintTimer = timer
    }

    private func closeHint() {
        hintTimer?.invalidate()
        hintTimer = nil
        hint?.performClose(nil)
        hint = nil
    }

    func update(for phase: RecordingCoordinator.Phase) {
        closeHint()
        switch phase {
        case .idle, .choosing: showIdle()
        case .recording(let startedAt): showRecording(since: startedAt)
        case .finishing: showFinishing()
        }
    }

    private func showIdle() {
        stopClock()
        item.button?.image = NSImage(systemSymbolName: "record.circle", accessibilityDescription: "Orbit")
        item.button?.title = ""
        item.button?.contentTintColor = nil
        item.button?.action = nil
        item.menu = makeMenu()
    }

    private func showRecording(since start: Date) {
        item.menu = nil
        item.button?.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: "Stop recording")
        item.button?.contentTintColor = .systemRed
        item.button?.imagePosition = .imageLeading
        item.button?.target = self
        item.button?.action = #selector(stop)
        stopClock()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.item.button?.title = " " + Self.format(Date().timeIntervalSince(start)) }
        }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
        item.button?.title = " 0:00"
    }

    private func showFinishing() {
        stopClock()
        item.menu = nil
        item.button?.action = nil
        item.button?.title = " Saving…"
        item.button?.contentTintColor = nil
    }

    private func stopClock() {
        clock?.invalidate()
        clock = nil
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let shortcut = ShortcutStore.shortcut
        menu.addItem(NSMenuItem(title: "New Recording…  \(shortcut.displayString)", action: #selector(newRecording), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Open Recording…", action: #selector(open), keyEquivalent: "o"))
        menu.addItem(NSMenuItem(title: "Show Recordings in Finder", action: #selector(revealRecordings), keyEquivalent: ""))

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Welcome Guide & Shortcut…", action: #selector(welcome), keyEquivalent: ""))
        if SystemShortcut.macOSOwnsCommandShift5, shortcut.isMacOSScreenshotShortcut {
            let takeOver = NSMenuItem(title: "⚠︎ ⇧⌘5 Opens macOS’s Toolbar — Use It for Orbit…", action: #selector(takeOverShortcut), keyEquivalent: "")
            takeOver.toolTip = "Turns off macOS’s “Screenshot and recording options” shortcut so ⌘⇧5 opens Orbit. ⌘⇧3 and ⌘⇧4 keep working."
            menu.addItem(takeOver)
        } else if !SystemShortcut.macOSOwnsCommandShift5 {
            let giveBack = NSMenuItem(title: "Give ⇧⌘5 Back to macOS", action: #selector(restoreShortcut), keyEquivalent: "")
            giveBack.toolTip = "Turns macOS’s screenshot toolbar shortcut back on."
            menu.addItem(giveBack)
        }

        menu.addItem(.separator())
        // Quitting hands ⇧⌘5 back to macOS (see AppDelegate.applicationWillTerminate); say so.
        let quitTitle = SystemShortcut.macOSOwnsCommandShift5 ? "Quit Orbit" : "Quit Orbit (⇧⌘5 Goes Back to macOS)"
        menu.addItem(NSMenuItem(title: quitTitle, action: #selector(quit), keyEquivalent: "q"))
        menu.items.forEach { $0.target = self }
        return menu
    }

    @objc private func newRecording() { coordinator.showToolbar() }
    @objc private func stop() { coordinator.stopRecording() }
    @objc private func open() { openRecording() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func revealRecordings() {
        let root = RecordingCoordinator.recordingsRoot
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        NSWorkspace.shared.open(root)
    }

    @objc private func welcome() { showWelcome() }
    @objc private func takeOverShortcut() { setOrbitOwnsShortcut(true) }
    @objc private func restoreShortcut() { setOrbitOwnsShortcut(false) }

    private static func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// "Orbit lives here", under the menu bar icon.
struct MenuBarHint: View {
    let shortcut: OrbitCore.KeyboardShortcut

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Orbit lives up here").font(.system(size: 13, weight: .semibold))
            Text("Press \(shortcut.displayString) to record, or click this icon.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .fixedSize()
    }
}
