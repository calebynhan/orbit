import AppKit
import OrbitCore
import SwiftUI

/// `Orbit --render-guide <folder>` writes a PNG of every welcome guide step and of the menu bar
/// hint, then exits. Lets the guide be reviewed without clicking through it; CI runs it.
/// Renders offscreen, so it needs no Screen Recording permission.
@MainActor
enum GuideRenderer {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--render-guide") else { return }
        guard flag + 1 < args.count else {
            FileHandle.standardError.write(Data("usage: Orbit --render-guide <folder>\n".utf8))
            exit(2)
        }
        do {
            try render(to: URL(fileURLWithPath: args[flag + 1], isDirectory: true))
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("render failed: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private static func render(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSApp.setActivationPolicy(.accessory)
        NSApp.appearance = NSAppearance(named: .darkAqua)

        let shots: [(String, (WelcomeModel) -> Void)] = [
            ("1-intro", { $0.step = .intro }),
            ("2-allow", { model in
                model.step = .permissions
                model.camera = .unknown
                model.microphone = .unknown
                model.screen = .unknown
            }),
            ("3-allow-after-relaunch", { model in
                // What the guide shows when it comes back after macOS's "Quit & Reopen".
                model.step = .permissions
                model.camera = .granted
                model.microphone = .granted
                model.screen = .granted
            }),
            ("4-shortcut", { model in
                model.step = .shortcut
                model.macOSOwnsScreenshotShortcut = true
            }),
            ("5-how-to", { $0.step = .howTo }),
        ]
        for (name, configure) in shots {
            let model = WelcomeModel(shortcut: .default, onFinish: { _ in }, takeOverSystemShortcut: { nil })
            model.readsSystemPermissions = false // keep the staged permission state
            configure(model)
            try write(WelcomeView(model: model), size: WelcomeWindowController.size, to: folder.appendingPathComponent("\(name).png"))
        }

        let hint = MenuBarHint(shortcut: .default)
            .background(Color(white: 0.17))
            .environment(\.colorScheme, .dark)
        let hintView = NSHostingView(rootView: hint)
        try write(hint, size: hintView.fittingSize, to: folder.appendingPathComponent("6-menu-bar-hint.png"))
    }

    private static func write(_ content: some View, size: CGSize, to url: URL) throws {
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -10_000, y: -10_000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(Theme.bg)
        let view = NSHostingView(rootView: content.frame(width: size.width, height: size.height))
        window.contentView = view
        window.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6)) // let SwiftUI lay out and draw
        view.layoutSubtreeIfNeeded()
        view.display()

        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw RenderError.noBitmap }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw RenderError.noBitmap }
        try png.write(to: url)
        window.orderOut(nil)
    }

    private enum RenderError: LocalizedError {
        case noBitmap
        var errorDescription: String? { "Couldn’t draw the view." }
    }
}
