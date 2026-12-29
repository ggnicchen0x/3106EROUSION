import Combine
import Foundation

struct RepositoryStoreAlert: Identifiable {
    let id = UUID()
    let titleKey: String
    let messageKey: String
}

@MainActor
final class PackageRepositoryStore: ObservableObject {
    @Published private(set) var sources: [RepositorySource]
    @Published private(set) var repositories: [UUID: PackageRepository] = [:]
    @Published private(set) var sourceStates: [UUID: RepositorySourceState] = [:]
    @Published private(set) var downloadingPackageKeys = Set<String>()
    @Published private(set) var downloadStartedAtByPackageKey: [String: Date] = [:]
    @Published private(set) var downloadProgressByPackageKey: [String: PackageDownloadProgress] = [:]
    @Published private(set) var failedDownloadErrors: [String: PackageRepositoryError] = [:]
    @Published private(set) var completedPackageKeys = Set<String>()
    @Published var alert: RepositoryStoreAlert?
    @Published private var catalogSyncOperations = 0

    private static let storageKey = "repository.sources.v1"
    private static let resolutionStorageKey = "repository.package_resolutions.v1"
    private let defaults: UserDefaults
    private var resolutionIndex: RepositoryPackageResolutionIndex
    private var refreshedThisLaunch = false
    private var activeDownloadTasks: [String: Task<Void, Never>] = [:]
    /// Identifies the task that owns each package key, so a finishing task
    /// cannot clear state belonging to a newer download of the same package.
    private var activeDownloadTokens: [String: UUID] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Nothing is downloading during init, so every staged file is leftover
        // from an earlier run that was killed or crashed.
        PackageDownloadPolicy.sweepStaging(
            in: PackageDownloadPolicy.stagingDirectory(in: FileManager.default.temporaryDirectory)
        )
        if let data = defaults.data(forKey: Self.resolutionStorageKey),
           let decoded = try? JSONDecoder().decode(
               RepositoryPackageResolutionIndex.self,
               from: data
           ) {
            resolutionIndex = decoded
        } else {
            resolutionIndex = RepositoryPackageResolutionIndex()
        }
        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([RepositorySource].self, from: data) {
            sources = decoded
        } else {
            sources = []
        }
        // Single-source policy (operator-set): AltGallery's all-apps.json is
        // the only source. Seed it on first run and REMOVE anything else
        // persisted from earlier builds, so both fresh installs and updates
        // converge to the same one source.
        sources.removeAll {
            $0.manifestURL.absoluteString.caseInsensitiveCompare(
                AltStoreSourceAdapter.altGalleryURL.absoluteString
            ) != .orderedSame
        }
        if !sources.contains(where: {
            $0.manifestURL.absoluteString.caseInsensitiveCompare(
                AltStoreSourceAdapter.altGalleryURL.absoluteString
            ) == .orderedSame
        }) {
            let seed = RepositorySource(manifestURL: AltStoreSourceAdapter.altGalleryURL)
            sources.append(seed)
            persist()
        }
        for source in sources {
            sourceStates[source.id] = .idle
        }
#if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--simulate-repository") {
            installSimulatorPreviewRepository()
        }
#endif
    }

    var packages: [RepositoryPackageRecord] {
        sources.flatMap { source -> [RepositoryPackageRecord] in
            guard let repository = repositories[source.id] else {
                return []
            }
            return repository.packages.map {
                RepositoryPackageRecord(
                    sourceID: source.id,
                    sourceName: repository.name,
                    sourceURL: repository.sourceURL,
                    package: $0
                )
            }
        }
        .sorted {
            if $0.package.isFeatured != $1.package.isFeatured {
                return $0.package.isFeatured && !$1.package.isFeatured
            }
            return $0.package.name.localizedCaseInsensitiveCompare($1.package.name)
                == .orderedAscending
        }
    }

    var isRefreshing: Bool {
        catalogSyncOperations > 0 || sourceStates.values.contains(.loading)
    }

    func repository(for sourceID: UUID) -> PackageRepository? {
        repositories[sourceID]
    }

    func state(for sourceID: UUID) -> RepositorySourceState {
        sourceStates[sourceID] ?? .idle
    }

    func resolvedPackageID(for record: RepositoryPackageRecord) -> UUID? {
        resolutionIndex.packageID(
            sourceURL: record.sourceURL,
            packageIdentifier: record.package.identifier
        )
    }

    @discardableResult
    func addSource(rawURL: String) -> Bool {
        do {
            let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let candidate = URL(string: trimmed) else {
                throw PackageRepositoryError.insecureURL
            }
            let url = try PackageRepositoryURLPolicy.validate(candidate)
            guard !sources.contains(where: {
                $0.manifestURL.absoluteString.caseInsensitiveCompare(url.absoluteString)
                    == .orderedSame
            }) else {
                throw PackageRepositoryError.sourceAlreadyExists
            }
            let source = RepositorySource(manifestURL: url)
            sources.append(source)
            sourceStates[source.id] = .idle
            persist()
            refresh(source)
            return true
        } catch let error as PackageRepositoryError {
            present(error)
            return false
        } catch {
            present(.insecureURL)
            return false
        }
    }

    func removeSource(_ source: RepositorySource) {
        sources.removeAll { $0.id == source.id }
        repositories[source.id] = nil
        sourceStates[source.id] = nil
        persist()
    }

    func refreshAllIfNeeded() {
        guard !refreshedThisLaunch else { return }
        refreshedThisLaunch = true
        Task { [weak self] in
            guard let self else { return }
            await self.synchronizeDefaultSources()
            self.refreshStoredSources()
        }
    }

    func refreshAll() {
        Task { [weak self] in
            guard let self else { return }
            await self.synchronizeDefaultSources()
            self.refreshStoredSources()
        }
    }

    func refreshAllAndWait() async {
        await synchronizeDefaultSources()
        refreshStoredSources()
        while isRefreshing {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private func refreshStoredSources() {
        for source in sources {
            refresh(source)
        }
    }

    private func synchronizeDefaultSources() async {
        // 3106 ships no upstream source catalog; users add their own sources.
        log("repository: default catalog disabled")
    }

    func refresh(_ source: RepositorySource) {
        guard state(for: source.id) != .loading else {
            return
        }
        sourceStates[source.id] = .loading
        Task {
            do {
                let repository = try await PackageRepositoryNetworkClient.loadRepository(
                    from: source.manifestURL
                )
                repositories[source.id] = repository
                sourceStates[source.id] = .loaded(Date())
                log(
                    "repository: loaded \(repository.identifier) " +
                    "packages=\(repository.packages.count)"
                )
            } catch let error as PackageRepositoryError {
                repositories[source.id] = nil
                sourceStates[source.id] = .failed(error)
                log("repository: failed \(source.manifestURL.host ?? "unknown") \(error)")
            } catch {
                repositories[source.id] = nil
                sourceStates[source.id] = .failed(.sourceUnavailable)
                log("repository: failed \(source.manifestURL.host ?? "unknown")")
            }
        }
    }

    func compatibility(for record: RepositoryPackageRecord) -> PackageCompatibility {
        PackageCompatibilityEvaluator.evaluate(
            record.package.supportedOS,
            major: AppInfo.versionTuple.major,
            minor: AppInfo.versionTuple.minor,
            patch: AppInfo.versionTuple.patch,
            build: AppInfo.osBuild
        )
    }

    func loadState(for record: RepositoryPackageRecord) -> PackageLoadState {
        PackageInstallStateMapper.state(for: PackageLoadInput(
            kind: record.package.kind,
            compatibility: compatibility(for: record),
            isActive: downloadingPackageKeys.contains(record.id),
            progress: downloadProgressByPackageKey[record.id],
            failure: failedDownloadErrors[record.id],
            isLoaded: isLoaded(record)
        ))
    }

    /// Loaded means verified and stored. IPAs are checked on disk so the state
    /// survives a relaunch; wallpapers answer from their own store.
    func isLoaded(_ record: RepositoryPackageRecord) -> Bool {
        if completedPackageKeys.contains(record.id) {
            return true
        }
        switch record.package.kind {
        case .ipa:
            return FileManager.default.fileExists(
                atPath: PackageRepositoryNetworkClient.ipaDestination(for: record.package).path
            )
        case .wallpaper:
            return WallpaperPackageStore.contains(repositoryIdentity: record.repositoryIdentity)
        case .patch:
            return false
        }
    }

    func install(_ record: RepositoryPackageRecord) {
        guard PackageInstallStateMapper.isLoadable(record.package.kind) else {
            return
        }
        guard compatibility(for: record) == .compatible else {
            present(.incompatiblePackage)
            return
        }
        guard !downloadingPackageKeys.contains(record.id) else {
            return
        }
        let expectedBytes = record.package.expectedSize.flatMap { Int64(exactly: $0) } ?? 0
        guard PackageDownloadPolicy.hasRoomFor(
            expectedBytes: expectedBytes,
            availableBytes: Self.availableCapacity()
        ) else {
            failedDownloadErrors[record.id] = .insufficientStorage
            downloadProgressByPackageKey[record.id] = PackageDownloadProgress(
                phase: .failed(.insufficientStorage),
                bytesReceived: 0,
                totalBytesExpected: 0
            )
            present(.insufficientStorage)
            return
        }

        failedDownloadErrors[record.id] = nil
        completedPackageKeys.remove(record.id)
        downloadStartedAtByPackageKey[record.id] = Date()
        downloadingPackageKeys.insert(record.id)
        downloadProgressByPackageKey[record.id] = PackageDownloadProgress(
            phase: .queued,
            bytesReceived: 0,
            totalBytesExpected: expectedBytes
        )

        let token = UUID()
        activeDownloadTokens[record.id] = token
        let throttle = PackageProgressThrottle()
        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.activeDownloadTokens[record.id] == token {
                    self.activeDownloadTokens[record.id] = nil
                    self.activeDownloadTasks[record.id] = nil
                    self.downloadingPackageKeys.remove(record.id)
                    self.downloadStartedAtByPackageKey[record.id] = nil
                }
            }
            // A cancelled task must not write state that now belongs to a newer
            // download of the same package.
            let isCurrent: () -> Bool = { [weak self] in
                self?.activeDownloadTokens[record.id] == token
            }
            let reportProgress: @Sendable (PackageDownloadProgress) -> Void = { [weak self] progress in
                guard throttle.shouldEmit(progress) else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.downloadingPackageKeys.contains(record.id) else { return }
                    self.downloadProgressByPackageKey[record.id] = progress
                }
            }
            do {
                switch record.package.kind {
                case .ipa:
                    // Upstream IPAs are stored in Documents/3106/IPAs and handed to
                    // the user's own signing tool; the app never installs them.
                    let url = try await Self.withRetry {
                        try await PackageRepositoryNetworkClient.downloadIPA(
                            record.package,
                            onProgress: reportProgress
                        )
                    }
                    try Task.checkCancellation()
                    guard isCurrent() else { return }
                    self.downloadProgressByPackageKey[record.id] = PackageDownloadProgress(
                        phase: .completed,
                        bytesReceived: expectedBytes,
                        totalBytesExpected: expectedBytes
                    )
                    self.completedPackageKeys.insert(record.id)
                    await MainActor.run {
                        NotificationCenter.default.post(
                            name: .repositoryShareIPA,
                            object: url
                        )
                    }
                case .patch:
                    // Patch packages are not loadable from this surface.
                    throw PackageRepositoryError.invalidPackage
                case .wallpaper:
                    let packageURL = try await Self.withRetry {
                        try await PackageRepositoryNetworkClient.downloadWallpaper(
                            record.package,
                            onProgress: reportProgress
                        )
                    }
                    defer { try? FileManager.default.removeItem(at: packageURL) }
                    try Task.checkCancellation()
                    guard isCurrent() else { return }
                    self.downloadProgressByPackageKey[record.id] = PackageDownloadProgress(
                        phase: .importing,
                        bytesReceived: expectedBytes,
                        totalBytesExpected: expectedBytes
                    )
                    try await Task.detached(priority: .userInitiated) {
                        _ = try WallpaperPackageStore.importPackage(
                            from: packageURL,
                            displayName: record.package.name,
                            repositoryIdentity: record.repositoryIdentity
                        )
                    }.value
                    self.downloadProgressByPackageKey[record.id] = PackageDownloadProgress(
                        phase: .completed,
                        bytesReceived: expectedBytes,
                        totalBytesExpected: expectedBytes
                    )
                    self.completedPackageKeys.insert(record.id)
                    self.alert = RepositoryStoreAlert(
                        titleKey: "wallpaper.import_done_title",
                        messageKey: "repository.wallpaper_imported"
                    )
                    log(
                        "repository: imported wallpaper " +
                            record.package.identifier
                    )
                }
            } catch is CancellationError {
                guard isCurrent() else { return }
                self.downloadProgressByPackageKey[record.id] = PackageDownloadProgress(
                    phase: .cancelled,
                    bytesReceived: 0,
                    totalBytesExpected: 0
                )
                log("repository: cancelled download for \(record.package.identifier)")
            } catch let urlError as URLError where urlError.code == .cancelled {
                guard isCurrent() else { return }
                self.downloadProgressByPackageKey[record.id] = PackageDownloadProgress(
                    phase: .cancelled,
                    bytesReceived: 0,
                    totalBytesExpected: 0
                )
                log("repository: cancelled download for \(record.package.identifier)")
            } catch let error as PackageRepositoryError {
                guard isCurrent() else { return }
                self.failedDownloadErrors[record.id] = error
                self.downloadProgressByPackageKey[record.id] = PackageDownloadProgress(
                    phase: .failed(error),
                    bytesReceived: 0,
                    totalBytesExpected: 0
                )
                present(error)
            } catch let error as WallpaperLabError {
                guard isCurrent() else { return }
                self.failedDownloadErrors[record.id] = .importUnavailable
                self.downloadProgressByPackageKey[record.id] = PackageDownloadProgress(
                    phase: .failed(.importUnavailable),
                    bytesReceived: 0,
                    totalBytesExpected: 0
                )
                present(error)
            } catch {
                guard isCurrent() else { return }
                self.failedDownloadErrors[record.id] = .sourceUnavailable
                self.downloadProgressByPackageKey[record.id] = PackageDownloadProgress(
                    phase: .failed(.sourceUnavailable),
                    bytesReceived: 0,
                    totalBytesExpected: 0
                )
                present(.sourceUnavailable)
            }
        }
        activeDownloadTasks[record.id] = task
    }

    func cancelDownload(for record: RepositoryPackageRecord) {
        activeDownloadTasks[record.id]?.cancel()
        activeDownloadTasks[record.id] = nil
        activeDownloadTokens[record.id] = nil
        downloadingPackageKeys.remove(record.id)
        downloadStartedAtByPackageKey[record.id] = nil
        downloadProgressByPackageKey[record.id] = PackageDownloadProgress(
            phase: .cancelled,
            bytesReceived: 0,
            totalBytesExpected: 0
        )
    }

    func retryDownload(_ record: RepositoryPackageRecord) {
        failedDownloadErrors[record.id] = nil
        downloadProgressByPackageKey[record.id] = nil
        install(record)
    }

    /// Free space for the volume holding Documents, or nil when unknown.
    private static func availableCapacity() -> Int64? {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// Retries transient source failures with bounded backoff. Cancellation
    /// during a backoff sleep surfaces as CancellationError.
    private static func withRetry<T>(_ operation: () async throws -> T) async throws -> T {
        var attempt = 1
        while true {
            do {
                return try await operation()
            } catch let error as PackageRepositoryError {
                guard let delay = PackageDownloadPolicy.nextRetryDelay(
                    afterAttempt: attempt,
                    error: error
                ) else {
                    throw error
                }
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                attempt += 1
            }
        }
    }

    func downloadProgress(for record: RepositoryPackageRecord) -> PackageDownloadProgress? {
        downloadProgressByPackageKey[record.id]
    }

    func failedError(for record: RepositoryPackageRecord) -> PackageRepositoryError? {
        failedDownloadErrors[record.id]
    }

    func isCompleted(_ record: RepositoryPackageRecord) -> Bool {
        completedPackageKeys.contains(record.id)
    }

    func isDownloading(_ record: RepositoryPackageRecord) -> Bool {
        downloadingPackageKeys.contains(record.id)
    }

    func downloadStartedAt(for record: RepositoryPackageRecord) -> Date? {
        downloadStartedAtByPackageKey[record.id]
    }

    func isInstalled(_ record: RepositoryPackageRecord) -> Bool {
        switch record.package.kind {
        case .patch:
            return false
        case .wallpaper:
            return WallpaperPackageStore.contains(
                repositoryIdentity: record.repositoryIdentity
            )
        case .ipa:
            // IPAs are installed by the user's own signing tool, not by the
            // app — there is no in-app "installed" state to report.
            return false
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(sources) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    private func persistResolutionIndex() {
        guard let data = try? JSONEncoder().encode(resolutionIndex) else { return }
        defaults.set(data, forKey: Self.resolutionStorageKey)
    }

    private func present(_ error: PackageRepositoryError) {
        alert = RepositoryStoreAlert(
            titleKey: "common.failed",
            messageKey: error.localizationKey
        )
    }

    private func present(_ error: WallpaperLabError) {
        alert = RepositoryStoreAlert(
            titleKey: "wallpaper.operation_failed",
            messageKey: error.localizationKey
        )
    }

#if targetEnvironment(simulator)
    private func installSimulatorPreviewRepository() {
        let sourceURL = URL(string: "https://example.com/3106/repo.json")!
        let source = RepositorySource(manifestURL: sourceURL)
        let ranges = [
            PackageOSRange(minimum: "17.0", maximum: "18.7.1", builds: nil),
            PackageOSRange(minimum: "26.0", maximum: "26.6.1", builds: nil),
            PackageOSRange(minimum: "27.0", maximum: "27.0", builds: ["24A5390f"])
        ]
        let previewPackages = [
            RepositoryPackage(
                identifier: "clean-layout",
                kind: .patch,
                name: "Clean Layout",
                author: "Compass",
                version: "1.2.0",
                summary: "A compact layout patch for a cleaner app interface.",
                details: "Simulator preview package used to verify marketplace layout.",
                category: "Customization",
                tags: ["Customization", "Layout", "Featured"],
                publishedAt: ISO8601DateFormatter().date(
                    from: "2026-08-21T08:00:00Z"
                ),
                iconURL: nil,
                bannerURL: nil,
                screenshotURLs: [
                    URL(string: "https://example.com/previews/clean-layout-1.png")!,
                    URL(string: "https://example.com/previews/clean-layout-2.png")!,
                    URL(string: "https://example.com/previews/clean-layout-3.png")!
                ],
                downloadURL: URL(string: "https://example.com/clean-layout.3106")!,
                sha256: String(repeating: "a", count: 64),
                expectedSize: nil,
                supportedOS: ranges,
                changelog: "Improved spacing and added iOS 27 metadata.",
                isFeatured: true,
                isPrivate: false,
                sharedPassword: nil
            ),
            RepositoryPackage(
                identifier: "profile-switcher",
                kind: .patch,
                name: "Profile Switcher",
                author: "Compass Community",
                version: "1.0.0",
                summary: "A portable workspace example with multiple bundle targets.",
                details: nil,
                category: "Utilities",
                tags: ["Utilities", "Profiles"],
                publishedAt: ISO8601DateFormatter().date(
                    from: "2026-08-18T08:00:00Z"
                ),
                iconURL: nil,
                bannerURL: nil,
                screenshotURLs: [],
                downloadURL: URL(string: "https://example.com/profile-switcher.3106")!,
                sha256: String(repeating: "b", count: 64),
                expectedSize: nil,
                supportedOS: ranges,
                changelog: nil,
                isFeatured: false,
                isPrivate: false,
                sharedPassword: nil
            )
        ]
        sources = [source]
        repositories[source.id] = PackageRepository(
            identifier: "com.qingtang.3106.preview",
            name: "Compass Preview",
            summary: "Simulator-only marketplace preview",
            iconURL: nil,
            sourceURL: sourceURL,
            packages: previewPackages
        )
        sourceStates[source.id] = .loaded(Date())
        refreshedThisLaunch = true
    }

#endif
}

private final class PackageRepositoryRedirectDelegate: NSObject, URLSessionDownloadDelegate, URLSessionTaskDelegate {
    private let onProgress: (@Sendable (Int64, Int64) -> Void)?
    private let stagingDirectory: URL
    // URLSession calls these delegate methods on its own queue, while cancellation can
    // arrive on any task. Every field below is read and written only under stateLock.
    private let stateLock = NSLock()
    private var continuation: CheckedContinuation<(URL, URLResponse), Error>?
    private var completedTempURL: URL?
    private var isFinished = false

    init(
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil,
        stagingDirectory: URL
    ) {
        self.onProgress = onProgress
        self.stagingDirectory = stagingDirectory
    }

    /// Runs `task` and suspends until it completes, fails, or the calling task is
    /// cancelled. The continuation is resumed exactly once, by whichever happens first.
    func download(_ task: URLSessionDownloadTask) async throws -> (URL, URLResponse) {
        try await withTaskCancellationHandler(
            operation: { () async throws -> (URL, URLResponse) in
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(URL, URLResponse), Error>) in
                    self.stateLock.lock()
                    if Task.isCancelled {
                        self.isFinished = true
                        self.stateLock.unlock()
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    self.continuation = continuation
                    self.stateLock.unlock()
                    task.resume()
                }
            },
            onCancel: {
                self.cancel(task)
            }
        )
    }

    private func cancel(_ task: URLSessionDownloadTask) {
        stateLock.lock()
        isFinished = true
        let pending = continuation
        continuation = nil
        let staged = completedTempURL
        completedTempURL = nil
        stateLock.unlock()

        task.cancel()
        if let staged {
            try? FileManager.default.removeItem(at: staged)
        }
        pending?.resume(throwing: CancellationError())
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let url = request.url,
              (try? PackageRepositoryURLPolicy.validate(url)) != nil else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        onProgress?(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // Move out of URLSession's ephemeral location before this delegate returns.
        let staged = PackageDownloadPolicy.stagedFileURL(in: stagingDirectory, pathExtension: "")
        stateLock.lock()
        defer { stateLock.unlock() }
        // A cancelled download must not leave a staged file behind.
        guard !isFinished else { return }
        do {
            try FileManager.default.moveItem(at: location, to: staged)
            completedTempURL = staged
        } catch {
            completedTempURL = nil
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        stateLock.lock()
        isFinished = true
        let pending = continuation
        continuation = nil
        let staged = completedTempURL
        completedTempURL = nil
        stateLock.unlock()

        guard let pending else {
            // cancel() already resumed the continuation; only clean up the staged file.
            if let staged {
                try? FileManager.default.removeItem(at: staged)
            }
            return
        }
        if let error {
            if let staged {
                try? FileManager.default.removeItem(at: staged)
            }
            pending.resume(throwing: error)
            return
        }
        guard let tempURL = staged, let response = task.response else {
            pending.resume(throwing: PackageRepositoryError.sourceUnavailable)
            return
        }
        pending.resume(returning: (tempURL, response))
    }
}

enum PackageRepositoryNetworkClient {
    static func loadSourceCatalog(from catalogURL: URL) async throws -> [URL] {
        let trustedURL = try PackageRepositoryURLPolicy.validate(catalogURL)
        let download = try await downloadFile(
            from: trustedURL,
            maximumBytes: PackageRepositoryLimits.maximumCatalogBytes
        )
        defer { try? FileManager.default.removeItem(at: download.fileURL) }
        let data = try Data(contentsOf: download.fileURL, options: .mappedIfSafe)
        return try PackageRepositoryCatalogValidator.decode(
            data,
            catalogURL: download.finalURL
        )
    }

    static func loadRepository(from sourceURL: URL) async throws -> PackageRepository {
        let trustedURL = try PackageRepositoryURLPolicy.validate(sourceURL)
        let download = try await downloadFile(
            from: trustedURL,
            maximumBytes: PackageRepositoryLimits.maximumManifestBytes
        )
        defer { try? FileManager.default.removeItem(at: download.fileURL) }
        let data = try Data(contentsOf: download.fileURL, options: .mappedIfSafe)
        // AltStore-format manifests (the AltGallery default source) have no
        // schemaVersion field and would fail the native decode; dispatch on
        // the known URL so they go through the adapter instead.
        if download.finalURL.absoluteString == AltStoreSourceAdapter.altGalleryURL.absoluteString {
            return try AltStoreSourceAdapter.decode(data, sourceURL: download.finalURL)
        }
        return try PackageRepositoryValidator.decode(
            data,
            sourceURL: download.finalURL
        )
    }

    static func download(
        _ package: RepositoryPackage,
        onProgress: (@Sendable (PackageDownloadProgress) -> Void)? = nil
    ) async throws -> Data {
        guard package.kind == .patch else {
            throw PackageRepositoryError.invalidPackage
        }
        let fileURL = try await verifiedDownload(
            package,
            maximumBytes: nil,
            onProgress: onProgress
        )
        defer { try? FileManager.default.removeItem(at: fileURL) }
        return try Data(contentsOf: fileURL, options: .mappedIfSafe)
    }

    /// Download an upstream IPA into Documents/3106/IPAs, overwriting a
    /// previous release of the same app (bundle identifier is the name key).
    /// 512 MB cap: upstream releases are single-digit MB to a few hundred;
    /// anything larger is almost certainly a wrong link.
    static func ipaDestination(for package: RepositoryPackage) -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("3106/IPAs", isDirectory: true)
        let safeName = package.identifier
            .replacingOccurrences(of: "/", with: "_")
        return dir.appendingPathComponent("\(safeName)-\(package.version).ipa")
    }

    static func downloadIPA(
        _ package: RepositoryPackage,
        onProgress: (@Sendable (PackageDownloadProgress) -> Void)? = nil
    ) async throws -> URL {
        let destination = ipaDestination(for: package)
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let (fileURL, _) = try await downloadFile(
            from: package.downloadURL,
            maximumBytes: 512 * 1024 * 1024,
            onProgress: { received, expected in
                onProgress?(PackageDownloadProgress(
                    phase: .downloading,
                    bytesReceived: received,
                    totalBytesExpected: expected
                ))
            }
        )
        do {
            try Task.checkCancellation()
            onProgress?(PackageDownloadProgress(
                phase: .verifying,
                bytesReceived: package.expectedSize.flatMap { Int64(exactly: $0) } ?? 0,
                totalBytesExpected: package.expectedSize.flatMap { Int64(exactly: $0) } ?? 0
            ))
            if let expectedSize = package.expectedSize {
                let values = try fileURL.resourceValues(forKeys: [.fileSizeKey])
                guard let size = values.fileSize, size >= 0, UInt64(size) == expectedSize else {
                    throw PackageRepositoryError.checksumMismatch
                }
            }
            if let expectedDigest = package.sha256 {
                guard try PackageDigest.sha256Hex(fileURL: fileURL)
                    .caseInsensitiveCompare(expectedDigest) == .orderedSame else {
                    throw PackageRepositoryError.checksumMismatch
                }
            }
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: fileURL, to: destination)
            return destination
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }
    }

    static func downloadWallpaper(
        _ package: RepositoryPackage,
        onProgress: (@Sendable (PackageDownloadProgress) -> Void)? = nil
    ) async throws -> URL {
        guard package.kind == .wallpaper else {
            throw PackageRepositoryError.invalidPackage
        }
        return try await verifiedDownload(
            package,
            maximumBytes: Int(WallpaperLabLimits.maximumArchiveBytes),
            onProgress: onProgress
        )
    }

    private static func verifiedDownload(
        _ package: RepositoryPackage,
        maximumBytes: Int?,
        onProgress: (@Sendable (PackageDownloadProgress) -> Void)? = nil
    ) async throws -> URL {
        let download = try await downloadFile(
            from: package.downloadURL,
            maximumBytes: maximumBytes,
            onProgress: { received, expected in
                onProgress?(PackageDownloadProgress(
                    phase: .downloading,
                    bytesReceived: received,
                    totalBytesExpected: expected
                ))
            }
        )
        do {
            try Task.checkCancellation()
            let values = try download.fileURL.resourceValues(
                forKeys: [.fileSizeKey, .isRegularFileKey]
            )
            let actualBytes = Int64(values.fileSize ?? 0)
            onProgress?(PackageDownloadProgress(
                phase: .verifying,
                bytesReceived: actualBytes,
                totalBytesExpected: actualBytes
            ))
            guard values.isRegularFile == true else {
                throw PackageRepositoryError.sourceUnavailable
            }
            if let expectedSize = package.expectedSize {
                guard let fileSize = values.fileSize,
                      fileSize >= 0,
                      UInt64(fileSize) == expectedSize else {
                    throw PackageRepositoryError.checksumMismatch
                }
            }
            if let expectedDigest = package.sha256 {
                guard try PackageDigest.sha256Hex(fileURL: download.fileURL)
                    .caseInsensitiveCompare(expectedDigest) == .orderedSame else {
                    throw PackageRepositoryError.checksumMismatch
                }
            }
            return download.fileURL
        } catch {
            try? FileManager.default.removeItem(at: download.fileURL)
            throw error
        }
    }

    private static func downloadFile(
        from rawURL: URL,
        maximumBytes: Int?,
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws -> (fileURL: URL, finalURL: URL) {
        let url = try PackageRepositoryURLPolicy.validate(rawURL)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 600
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let stagingDirectory = PackageDownloadPolicy.stagingDirectory(
            in: FileManager.default.temporaryDirectory
        )
        try FileManager.default.createDirectory(
            at: stagingDirectory,
            withIntermediateDirectories: true
        )
        let delegate = PackageRepositoryRedirectDelegate(
            onProgress: onProgress,
            stagingDirectory: stagingDirectory
        )
        let session = URLSession(
            configuration: configuration,
            delegate: delegate,
            delegateQueue: nil
        )
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: url)
        request.setValue("Compass", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: request)
        let (temporaryURL, response): (URL, URLResponse) = try await delegate.download(task)
        guard let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode),
              let finalURL = response.url,
              (try? PackageRepositoryURLPolicy.validate(finalURL)) != nil else {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw PackageRepositoryError.sourceUnavailable
        }
        if let maximumBytes {
            let values = try temporaryURL.resourceValues(forKeys: [.fileSizeKey])
            guard let byteCount = values.fileSize, byteCount <= maximumBytes else {
                try? FileManager.default.removeItem(at: temporaryURL)
                throw PackageRepositoryError.invalidManifest
            }
        }

        let destination = PackageDownloadPolicy.stagedFileURL(
            in: stagingDirectory,
            pathExtension: rawURL.pathExtension
        )
        do {
            try FileManager.default.moveItem(at: temporaryURL, to: destination)
            return (destination, finalURL)
        } catch {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw PackageRepositoryError.sourceUnavailable
        }
    }
}

extension Notification.Name {
    static let repositoryShareIPA = Notification.Name("repositoryShareIPA")
}
