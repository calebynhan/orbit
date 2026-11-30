import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    GuideRenderer.runIfRequested() // `--render-guide <folder>`: screenshots of the guide, then exit
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
