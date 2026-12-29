import Foundation

// Package lifecycle checks: the pure install-state mapper, bounded retry,
// disk-space preflight, progress throttling, staging cleanup and SHA-256
// verification. Fixtures are harmless text written to a private temp directory.

func runPackageLifecycleTests() {
    func lifecycleInput(
        _ kind: RepositoryPackageKind = .ipa,
        compatibility: PackageCompatibility = .compatible,
        active: Bool = false,
        progress: PackageDownloadProgress? = nil,
        failure: PackageRepositoryError? = nil,
        loaded: Bool = false
    ) -> PackageLoadInput {
        PackageLoadInput(
            kind: kind,
            compatibility: compatibility,
            isActive: active,
            progress: progress,
            failure: failure,
            isLoaded: loaded
        )
    }

    func phaseProgress(
        _ phase: PackageDownloadPhase,
        _ received: Int64 = 0,
        _ total: Int64 = 0
    ) -> PackageDownloadProgress {
        PackageDownloadProgress(phase: phase, bytesReceived: received, totalBytesExpected: total)
    }

    // Only authorized general-purpose kinds enter the Load lifecycle.
    expect(PackageInstallStateMapper.isLoadable(.ipa), "ipa packages are loadable")
    expect(PackageInstallStateMapper.isLoadable(.wallpaper), "wallpaper packages are loadable")
    expectFalse(PackageInstallStateMapper.isLoadable(.patch), "patch packages never enter the Load lifecycle")
    expect(
        PackageInstallStateMapper.state(for: lifecycleInput(.patch)) == .unsupported,
        "patch packages map to unsupported"
    )

    // Compatibility gates every other state.
    expect(
        PackageInstallStateMapper.state(for: lifecycleInput(compatibility: .incompatible)) == .incompatible,
        "incompatible packages map to incompatible"
    )
    expect(
        PackageInstallStateMapper.state(for: lifecycleInput(compatibility: .unknown)) == .incompatible,
        "unknown compatibility is treated as not compatible"
    )
    expect(PackageInstallStateMapper.action(for: .incompatible) == .none, "incompatible offers no action")

    // Idle states.
    expect(PackageInstallStateMapper.state(for: lifecycleInput()) == .notLoaded, "fresh package is not loaded")
    expect(PackageInstallStateMapper.action(for: .notLoaded) == .load, "not loaded offers Load")
    expect(
        PackageInstallStateMapper.state(for: lifecycleInput(loaded: true)) == .loaded,
        "stored package shows loaded"
    )
    expect(PackageInstallStateMapper.action(for: .loaded) == .none, "loaded offers no action")

    // In flight: the lifecycle follows the phase, and loaded is never shown mid-download.
    expect(
        PackageInstallStateMapper.state(for: lifecycleInput(active: true)) == .connecting,
        "active with no progress is connecting"
    )
    expect(
        PackageInstallStateMapper.state(for: lifecycleInput(active: true, progress: phaseProgress(.queued))) == .connecting,
        "queued maps to connecting"
    )
    expect(
        PackageInstallStateMapper.state(
            for: lifecycleInput(active: true, progress: phaseProgress(.downloading, 50, 100))
        ) == .downloading(fraction: 0.5),
        "download reports its fraction"
    )
    expect(
        PackageInstallStateMapper.state(
            for: lifecycleInput(active: true, progress: phaseProgress(.downloading, 10, 0))
        ) == .downloading(fraction: nil),
        "unknown total size stays indeterminate"
    )
    expect(
        PackageInstallStateMapper.state(
            for: lifecycleInput(active: true, progress: phaseProgress(.verifying, 100, 100))
        ) == .verifying,
        "verifying maps to verifying"
    )
    expect(
        PackageInstallStateMapper.state(
            for: lifecycleInput(active: true, progress: phaseProgress(.importing, 100, 100))
        ) == .verifying,
        "the storage step stays under verifying"
    )
    expect(
        PackageInstallStateMapper.state(
            for: lifecycleInput(active: true, progress: phaseProgress(.downloading, 100, 100), loaded: true)
        ) == .downloading(fraction: 1.0),
        "an in-flight download is never reported as loaded"
    )
    expect(PackageInstallStateMapper.action(for: .connecting) == .cancel, "connecting offers Cancel")
    expect(PackageInstallStateMapper.action(for: .downloading(fraction: 0.5)) == .cancel, "downloading offers Cancel")
    expect(PackageInstallStateMapper.action(for: .verifying) == .cancel, "verifying offers Cancel")

    // Failure and cancellation.
    expect(
        PackageInstallStateMapper.state(for: lifecycleInput(failure: .checksumMismatch)) == .failed(.checksumMismatch),
        "a failed package shows its error"
    )
    expect(PackageInstallStateMapper.action(for: .failed(.sourceUnavailable)) == .retry, "failed offers Retry")
    expect(
        PackageInstallStateMapper.state(
            for: lifecycleInput(active: true, progress: phaseProgress(.failed(.sourceUnavailable)))
        ) == .failed(.sourceUnavailable),
        "a failed phase while active maps to failed"
    )
    expect(
        PackageInstallStateMapper.state(for: lifecycleInput(progress: phaseProgress(.cancelled))) == .cancelled,
        "a cancelled download maps to cancelled"
    )
    expect(PackageInstallStateMapper.action(for: .cancelled) == .load, "cancelled offers Load again")

    // Localization keys for the card.
    expect(PackageInstallStateMapper.buttonKey(for: .load) == "repository.load", "Load uses the load key")
    expect(PackageInstallStateMapper.buttonKey(for: .retry) == "repository.retry_download", "Retry uses the retry key")
    expect(PackageInstallStateMapper.buttonKey(for: .cancel) == "common.cancel", "Cancel uses the cancel key")
    expect(PackageInstallStateMapper.buttonKey(for: .none) == nil, "no action has no button key")

    // Bounded retry: only transient source failures, and only up to the limit.
    expect(
        PackageDownloadPolicy.nextRetryDelay(afterAttempt: 1, error: .sourceUnavailable) == 1,
        "first transient failure waits one second"
    )
    expect(
        PackageDownloadPolicy.nextRetryDelay(afterAttempt: 2, error: .sourceUnavailable) == 3,
        "second transient failure waits three seconds"
    )
    expect(
        PackageDownloadPolicy.nextRetryDelay(afterAttempt: PackageDownloadPolicy.maximumAttempts, error: .sourceUnavailable) == nil,
        "retries stop at the attempt limit"
    )
    expect(
        PackageDownloadPolicy.nextRetryDelay(afterAttempt: 1, error: .checksumMismatch) == nil,
        "checksum failures are never retried"
    )
    expect(
        PackageDownloadPolicy.nextRetryDelay(afterAttempt: 1, error: .invalidManifest) == nil,
        "manifest failures are never retried"
    )
    expect(
        PackageDownloadPolicy.nextRetryDelay(afterAttempt: 0, error: .sourceUnavailable) == nil,
        "attempt numbers start at one"
    )

    // Disk-space preflight.
    let packageBytes: Int64 = 100 * 1024 * 1024
    let margin = PackageDownloadPolicy.minimumFreeMargin
    expect(
        PackageDownloadPolicy.hasRoomFor(expectedBytes: packageBytes, availableBytes: nil),
        "unknown capacity does not block a download"
    )
    expect(
        PackageDownloadPolicy.hasRoomFor(expectedBytes: packageBytes, availableBytes: packageBytes * 2 + margin),
        "an exact fit is accepted"
    )
    expectFalse(
        PackageDownloadPolicy.hasRoomFor(expectedBytes: packageBytes, availableBytes: packageBytes * 2 + margin - 1),
        "one byte short is refused"
    )
    expect(
        PackageDownloadPolicy.hasRoomFor(expectedBytes: 0, availableBytes: margin),
        "an unsized package still keeps the free-space margin"
    )

    // Progress throttling, with an injected clock.
    var now: TimeInterval = 0
    let throttle = PackageProgressThrottle(interval: 0.1, clock: { now })
    expect(throttle.shouldEmit(phaseProgress(.downloading, 1, 100)), "the first update always emits")
    expectFalse(throttle.shouldEmit(phaseProgress(.downloading, 2, 100)), "an update inside the interval is dropped")
    now = 0.05
    expectFalse(throttle.shouldEmit(phaseProgress(.downloading, 3, 100)), "still inside the interval")
    now = 0.1
    expect(throttle.shouldEmit(phaseProgress(.downloading, 4, 100)), "an update at the interval emits")
    expect(throttle.shouldEmit(phaseProgress(.downloading, 100, 100)), "the final update emits inside the interval")

    // Staging: one directory, swept at launch, and fixture verification.
    let base = FileManager.default.temporaryDirectory
        .appendingPathComponent("3106-package-tests-\(UUID().uuidString)", isDirectory: true)
    let staging = PackageDownloadPolicy.stagingDirectory(in: base)
    try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)

    let staged = PackageDownloadPolicy.stagedFileURL(in: staging, pathExtension: "ipa")
    expect(staged.deletingLastPathComponent().path == staging.path, "staged files live in the staging directory")
    expect(staged.pathExtension == "ipa", "staged files keep their extension")
    expect(
        PackageDownloadPolicy.stagedFileURL(in: staging, pathExtension: "").pathExtension.isEmpty,
        "an empty extension adds nothing"
    )

    try? Data("leftover".utf8).write(to: staged)
    try? Data("leftover".utf8).write(to: staging.appendingPathComponent("second-leftover"))
    expect(PackageDownloadPolicy.sweepStaging(in: staging) == 2, "the sweep removes every leftover")
    let remaining = (try? FileManager.default.contentsOfDirectory(atPath: staging.path)) ?? []
    expect(remaining.isEmpty, "the staging directory is empty after the sweep")
    expect(
        PackageDownloadPolicy.sweepStaging(in: base.appendingPathComponent("missing", isDirectory: true)) == 0,
        "sweeping a missing directory is a no-op"
    )

    // Harmless fixture: its digest was computed independently with sha256sum.
    let fixtureURL = base.appendingPathComponent("fixture.txt", isDirectory: false)
    try? Data("3106 authorized package fixture\n".utf8).write(to: fixtureURL)
    let fixtureDigest = try? PackageDigest.sha256Hex(fileURL: fixtureURL)
    expect(
        fixtureDigest == "e75592606bc258e10db317fe72820439aeb91cf558a29439abe85de62ed908c8",
        "the fixture digest matches the independently computed SHA-256"
    )

    try? FileManager.default.removeItem(at: base)
}
