import Foundation
import os

/// Deleting a recording. The file work runs off the caller's thread so the app never stalls,
/// however slow the disk or the Trash is.
public enum RecordingTrash {
    private static let log = Logger(subsystem: "dev.orbit.Orbit", category: "Trash")

    /// Moves `folder` to the Trash, or deletes it where there's no Trash (some volumes).
    public static func move(_ folder: URL, fileManager: FileManager = .default) async throws {
        try await Task.detached(priority: .userInitiated) { () throws -> Void in
            do {
                try fileManager.trashItem(at: folder, resultingItemURL: nil)
            } catch {
                log.error("Trash failed (\(error.localizedDescription)); deleting instead")
                try fileManager.removeItem(at: folder)
            }
        }.value
    }
}

/// A counter shared between AVFoundation's thread and the compositor's render queue. Bumping it
/// cancels every request started before; those are dropped instead of rendered, so tearing down
/// a player (closing or deleting a recording) doesn't wait for a backlog of frames.
public final class RequestGeneration: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    public init() {}

    public var current: Int { lock.withLock { value } }

    public func bump() { lock.withLock { value += 1 } }

    /// Whether a request started at `generation` should still be rendered.
    public func isCurrent(_ generation: Int) -> Bool { generation == current }
}
