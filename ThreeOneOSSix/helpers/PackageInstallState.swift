import Foundation

/// Phases reported while a package moves through the download pipeline.
enum PackageDownloadPhase: Equatable {
    case queued
    case downloading
    case verifying
    case importing
    case completed
    case cancelled
    case failed(PackageRepositoryError)
}

struct PackageDownloadProgress: Equatable {
    let phase: PackageDownloadPhase
    let bytesReceived: Int64
    let totalBytesExpected: Int64

    var fractionCompleted: Double? {
        guard totalBytesExpected > 0 else { return nil }
        return min(1.0, max(0.0, Double(bytesReceived) / Double(totalBytesExpected)))
    }
}

/// Lifecycle shown on a package card. `loaded` is only reachable after the
/// download has been verified and stored, never while bytes are in flight.
enum PackageLoadState: Equatable {
    case unsupported
    case incompatible
    case notLoaded
    case connecting
    case downloading(fraction: Double?)
    case verifying
    case loaded
    case failed(PackageRepositoryError)
    case cancelled
}

enum PackageLoadAction: Equatable {
    case none
    case load
    case cancel
    case retry
}

struct PackageLoadInput: Equatable {
    let kind: RepositoryPackageKind
    let compatibility: PackageCompatibility
    let isActive: Bool
    let progress: PackageDownloadProgress?
    let failure: PackageRepositoryError?
    let isLoaded: Bool
}

/// Pure mapping from store facts to what a card should show. Keeps the
/// presentation layer free of phase-switching logic and testable on its own.
enum PackageInstallStateMapper {
    /// Only authorized general-purpose kinds take part in the lifecycle.
    /// Patch packages are never loaded from this surface.
    static func isLoadable(_ kind: RepositoryPackageKind) -> Bool {
        kind == .ipa || kind == .wallpaper
    }

    static func state(for input: PackageLoadInput) -> PackageLoadState {
        guard isLoadable(input.kind) else { return .unsupported }
        guard input.compatibility == .compatible else { return .incompatible }

        if input.isActive {
            guard let progress = input.progress else { return .connecting }
            return activeState(for: progress)
        }

        if input.progress?.phase == .cancelled {
            return .cancelled
        }
        if let failure = input.failure {
            return .failed(failure)
        }
        if input.isLoaded {
            return .loaded
        }
        return .notLoaded
    }

    private static func activeState(for progress: PackageDownloadProgress) -> PackageLoadState {
        switch progress.phase {
        case .queued:
            return .connecting
        case .downloading:
            return .downloading(fraction: progress.fractionCompleted)
        case .verifying, .importing:
            return .verifying
        case .completed:
            return .loaded
        case .cancelled:
            return .cancelled
        case .failed(let error):
            return .failed(error)
        }
    }

    static func action(for state: PackageLoadState) -> PackageLoadAction {
        switch state {
        case .notLoaded, .cancelled:
            return .load
        case .connecting, .downloading, .verifying:
            return .cancel
        case .failed:
            return .retry
        case .loaded, .unsupported, .incompatible:
            return .none
        }
    }

    /// Localization key for the status line under the package title.
    static func statusKey(for state: PackageLoadState) -> String {
        switch state {
        case .unsupported: return "repository.state_unsupported"
        case .incompatible: return "repository.state_incompatible"
        case .notLoaded: return "repository.state_not_loaded"
        case .connecting: return "repository.state_connecting"
        case .downloading: return "repository.phase_downloading"
        case .verifying: return "repository.phase_verifying"
        case .loaded: return "repository.state_loaded"
        case .failed: return "common.failed"
        case .cancelled: return "repository.phase_cancelled"
        }
    }

    /// Localization key for the action button, or nil when there is none.
    static func buttonKey(for action: PackageLoadAction) -> String? {
        switch action {
        case .none: return nil
        case .load: return "repository.load"
        case .cancel: return "common.cancel"
        case .retry: return "repository.retry_download"
        }
    }
}
