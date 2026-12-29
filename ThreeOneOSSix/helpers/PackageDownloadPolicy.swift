import Foundation

/// Limits and file-placement rules for the package download pipeline.
/// Pure functions only, so the policy harness can exercise every branch.
enum PackageDownloadPolicy {
    /// Every staged download lives in this one directory so launch can sweep
    /// leftovers from a killed or crashed download without touching other temp files.
    static let stagingDirectoryName = "compass-packages"

    /// Total attempts for transient network failures, including the first.
    static let maximumAttempts = 3

    /// Free space kept back on top of the expected size.
    static let minimumFreeMargin: Int64 = 64 * 1024 * 1024

    /// Minimum spacing between emitted progress updates.
    static let progressInterval: TimeInterval = 0.1

    private static let retryDelays: [TimeInterval] = [1, 3]

    static func stagingDirectory(in temporaryDirectory: URL) -> URL {
        temporaryDirectory.appendingPathComponent(stagingDirectoryName, isDirectory: true)
    }

    static func stagedFileURL(in directory: URL, pathExtension: String) -> URL {
        let url = directory.appendingPathComponent(UUID().uuidString, isDirectory: false)
        if pathExtension.isEmpty {
            return url
        }
        return url.appendingPathExtension(pathExtension)
    }

    /// Requires room for the download plus a second copy during the move into
    /// its final location, with a fixed margin. Unknown capacity never blocks.
    static func hasRoomFor(expectedBytes: Int64, availableBytes: Int64?) -> Bool {
        guard let availableBytes = availableBytes else {
            return true
        }
        return availableBytes >= expectedBytes * 2 + minimumFreeMargin
    }

    /// Only transient source failures are retried. Checksum, size and manifest
    /// failures are integrity answers and must never be retried silently.
    static func nextRetryDelay(afterAttempt attempt: Int, error: PackageRepositoryError) -> TimeInterval? {
        guard error == .sourceUnavailable else {
            return nil
        }
        guard attempt >= 1, attempt < maximumAttempts else {
            return nil
        }
        return retryDelays[min(attempt - 1, retryDelays.count - 1)]
    }

    /// Removes every item in the staging directory. Call only when no download
    /// is running, which holds at launch. Returns the number of items removed.
    @discardableResult
    static func sweepStaging(in directory: URL) -> Int {
        let fileManager = FileManager.default
        guard let items = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ) else {
            return 0
        }
        var removed = 0
        for item in items {
            if (try? fileManager.removeItem(at: item)) != nil {
                removed += 1
            }
        }
        return removed
    }
}

/// Emits progress at a fixed interval and always emits the final update.
/// Called from URLSession's delegate queue, so state is guarded by a lock.
final class PackageProgressThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private let interval: TimeInterval
    private let clock: () -> TimeInterval
    private var lastEmit: TimeInterval?

    init(
        interval: TimeInterval = PackageDownloadPolicy.progressInterval,
        clock: @escaping () -> TimeInterval = { Date().timeIntervalSinceReferenceDate }
    ) {
        self.interval = interval
        self.clock = clock
    }

    func shouldEmit(_ progress: PackageDownloadProgress) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let now = clock()
        let finished = progress.totalBytesExpected > 0
            && progress.bytesReceived >= progress.totalBytesExpected
        guard let last = lastEmit else {
            lastEmit = now
            return true
        }
        if finished || now - last >= interval {
            lastEmit = now
            return true
        }
        return false
    }
}
