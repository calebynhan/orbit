import XCTest
@testable import OrbitCore

/// Feedback: "The app stalls when pressing delete."
final class RecordingTrashTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("Recording \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["screen.mov", "camera.mov", "project.json"] {
            try Data(repeating: 7, count: 64 * 1024).write(to: folder.appendingPathComponent(name))
        }
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testRecordingIsGone() async throws {
        try await RecordingTrash.move(folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    /// A slow Trash (big files, network volume, a busy disk) must not freeze the app: the main
    /// thread keeps running while the recording is moved. The old code moved it on the main thread.
    @MainActor
    func testSlowTrashDoesNotStallTheApp() async throws {
        let slow = SlowFileManager(delay: 0.6)
        let heartbeat = Heartbeat()
        let ticking = Task { @MainActor in
            while !Task.isCancelled {
                heartbeat.beats += 1
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
        }
        try await RecordingTrash.move(folder, fileManager: slow)
        ticking.cancel()

        XCTAssertFalse(slow.ranOnMainThread, "file work must run off the main thread")
        XCTAssertGreaterThan(heartbeat.beats, 15, "the main thread should keep running during a 0.6 s Trash")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testFallsBackToDeletingWhereThereIsNoTrash() async throws {
        try await RecordingTrash.move(folder, fileManager: NoTrashFileManager())
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testCancellingDropsQueuedFrames() {
        // The video compositor tags each frame request; tearing down the player cancels them all.
        let generation = RequestGeneration()
        let queued = generation.current
        generation.bump()
        XCTAssertFalse(generation.isCurrent(queued), "frames queued before the cancel are dropped")
        XCTAssertTrue(generation.isCurrent(generation.current), "new frames still render")
    }
}

@MainActor
private final class Heartbeat {
    var beats = 0
}

private final class SlowFileManager: FileManager {
    private let delay: TimeInterval
    private let lock = NSLock()
    private var onMain = false

    init(delay: TimeInterval) {
        self.delay = delay
        super.init()
    }

    var ranOnMainThread: Bool { lock.withLock { onMain } }

    override func trashItem(at url: URL, resultingItemURL outResultingURL: AutoreleasingUnsafeMutablePointer<NSURL?>?) throws {
        lock.withLock { onMain = onMain || Thread.isMainThread }
        Thread.sleep(forTimeInterval: delay)
        try removeItem(at: url)
    }
}

private final class NoTrashFileManager: FileManager {
    override func trashItem(at url: URL, resultingItemURL outResultingURL: AutoreleasingUnsafeMutablePointer<NSURL?>?) throws {
        throw CocoaError(.featureUnsupported)
    }
}
