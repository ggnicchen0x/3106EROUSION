import Combine
import Foundation

extension Notification.Name {
    static let compassDidLogin = Notification.Name("compassDidLogin")
    static let compassDidLogout = Notification.Name("compassDidLogout")
    static let compassExpiryUpdated = Notification.Name("compassExpiryUpdated")
    static let compassUpdateRequired = Notification.Name("compassUpdateRequired")
    static let compassMaintenanceActive = Notification.Name("compassMaintenanceActive")
}

@MainActor
final class CompassAuthService: ObservableObject {
    static let shared = CompassAuthService()

    private static let tokenAccount = "compass_auth_token"
    private static let licenseAccount = "compass_license_key"
    private static let expiresAccount = "compass_license_expires"
    private static let loginTimeAccount = "compass_login_time"
    private static let legacyUserNameKey = "byte_user_name"
    private static let userNameKey = "compass.auth.user_name"

    @Published private(set) var configuration: CompassAuthConfiguration
    @Published private(set) var session: CompassSession?
    @Published private(set) var status: CompassLicenseStatus = .unauthenticated
    @Published private(set) var isAuthenticating = false
    @Published private(set) var isValidating = false
    @Published private(set) var lastValidatedAt: Date?
    @Published private(set) var lastError: String?
    @Published var statusNotice: CompassStatusNotice?
    @Published private(set) var updateNotice: CompassUpdateNotice?
    @Published private(set) var maintenanceNotice: CompassMaintenanceNotice?
    @Published private(set) var serverStatus: CompassServerStatus?
    @Published var userName: String? {
        didSet {
            if let userName, !userName.isEmpty {
                defaults.set(userName, forKey: Self.userNameKey)
            } else {
                defaults.removeObject(forKey: Self.userNameKey)
            }
        }
    }

    private let keychain: KeychainStoring
    private let legacyKeychain: KeychainStoring
    private let networkClient: CompassNetworkRequesting
    private let deviceIdentity: CompassDeviceIdentityProviding
    private let defaults: UserDefaults
    private var heartbeatTask: Task<Void, Never>?

    init(
        configuration: CompassAuthConfiguration = .fromEnvironment(),
        keychain: KeychainStoring = KeychainStore(service: "com.compass.auth"),
        legacyKeychain: KeychainStoring = KeychainStore(service: "CompassAuth"),
        networkClient: CompassNetworkRequesting = CompassNetworkClient(),
        deviceIdentity: CompassDeviceIdentityProviding? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.configuration = configuration
        self.keychain = keychain
        self.legacyKeychain = legacyKeychain
        self.networkClient = networkClient
        self.deviceIdentity = deviceIdentity ?? CompassDeviceIdentityService(keychain: keychain)
        self.defaults = defaults
        self.userName = defaults.string(forKey: Self.userNameKey)
            ?? defaults.string(forKey: Self.legacyUserNameKey)

        migrateLegacySessionIfNeeded()
        restoreSession()
    }

    var isConfigured: Bool {
        configuration.isConfigured
    }

    var isAuthenticated: Bool {
        guard let session else { return false }
        return !session.isExpired()
    }

    var deviceIdentifier: String {
        deviceIdentity.deviceIdentifier()
    }

    var enrolledUDID: String? {
        deviceIdentity.enrolledHardwareUDID()
    }

    func dismissNotice() {
        statusNotice = nil
    }

    func updateServerConfiguration(rawURL: String, allowInsecureHTTP: Bool) -> Result<Void, CompassAuthError> {
        do {
            let url = try CompassAuthConfiguration.validateBaseURL(
                rawURL,
                allowInsecureHTTP: allowInsecureHTTP
            )
            let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                defaults.removeObject(forKey: CompassAuthConfiguration.storedServerURLKey)
            } else {
                defaults.set(trimmed, forKey: CompassAuthConfiguration.storedServerURLKey)
            }
            defaults.set(
                allowInsecureHTTP && CompassAuthConfiguration.insecureHTTPPermitted,
                forKey: CompassAuthConfiguration.storedAllowInsecureHTTPKey
            )
            configuration = CompassAuthConfiguration(
                baseURL: url,
                allowInsecureHTTP: allowInsecureHTTP,
                heartbeatInterval: configuration.heartbeatInterval,
                requestTimeout: configuration.requestTimeout,
                resourceTimeout: configuration.resourceTimeout
            )
            reconcileStatus()
            lastError = nil
            statusNotice = CompassStatusNotice(
                kind: url == nil ? .info : .success,
                title: url == nil ? "Server Cleared" : "Server Updated",
                message: url?.absoluteString ?? "No authentication server is configured."
            )
            return .success(())
        } catch let error as CompassAuthError {
            lastError = error.localizedDescription
            statusNotice = CompassStatusNotice(
                kind: .error,
                title: "Invalid Server URL",
                message: error.localizedDescription
            )
            return .failure(error)
        } catch {
            let err = CompassAuthError.invalidResponse
            lastError = err.localizedDescription
            return .failure(err)
        }
    }

    // MARK: - Session Restoration & Migration

    func restoreSession() {
        guard let token = keychain.readString(account: Self.tokenAccount),
              let licenseKey = keychain.readString(account: Self.licenseAccount) else {
            session = nil
            reconcileStatus()
            return
        }
        let expiresAtRaw = keychain.readString(account: Self.expiresAccount) ?? "LIFETIME"
        let timestamp = Double(keychain.readString(account: Self.loginTimeAccount) ?? "")
        let authenticatedAt = timestamp.map(Date.init(timeIntervalSince1970:)) ?? Date()

        let restored = CompassSession(
            token: token,
            licenseKey: licenseKey,
            expiresAtRaw: expiresAtRaw,
            authenticatedAt: authenticatedAt
        )

        if restored.isExpired() {
            logout(reason: "Your license has expired.", nextStatus: .expired)
            return
        }

        session = restored
        status = .active
    }

    private static let legacyMigrationDoneKey = "compass.auth.legacy_migrated_v1"
    private static let legacyAccounts = ["byte_auth_token", "byte_license_key", "byte_license_expires"]

    /// One-time import of the session stored by the old app. The legacy items are
    /// removed once this has run, so a later logout cannot bring the old session back.
    private func migrateLegacySessionIfNeeded() {
        guard !defaults.bool(forKey: Self.legacyMigrationDoneKey) else {
            return
        }
        defer {
            clearLegacySessionItems()
            defaults.set(true, forKey: Self.legacyMigrationDoneKey)
        }
        guard keychain.readString(account: Self.tokenAccount) == nil else {
            return
        }
        let pairs: [(legacy: String, current: String)] = [
            ("byte_auth_token", Self.tokenAccount),
            ("byte_license_key", Self.licenseAccount),
            ("byte_license_expires", Self.expiresAccount)
        ]
        var migratedAny = false
        for pair in pairs {
            if let value = legacyKeychain.readString(account: pair.legacy) {
                try? keychain.writeString(value, account: pair.current)
                migratedAny = true
            } else if let value = defaults.string(forKey: pair.legacy), !value.isEmpty {
                try? keychain.writeString(value, account: pair.current)
                migratedAny = true
            }
        }
        if migratedAny {
            log("auth: migrated legacy session values into Keychain")
        }
    }

    /// Removes the old app's session items from the legacy Keychain service and UserDefaults.
    private func clearLegacySessionItems() {
        for account in Self.legacyAccounts {
            legacyKeychain.deleteQuietly(account: account)
            defaults.removeObject(forKey: account)
        }
    }

    // MARK: - V2 Asymmetric Challenge-Response Login

    @discardableResult
    func login(licenseKey rawKey: String) async -> Result<CompassSession, CompassAuthError> {
        let cleanKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanKey.isEmpty else {
            return .failure(.invalidLicenseKey)
        }
        guard configuration.isConfigured else {
            let error = CompassAuthError.notConfigured
            lastError = error.localizedDescription
            status = .unconfigured
            statusNotice = CompassStatusNotice(
                kind: .warning,
                title: "Server Not Configured",
                message: error.localizedDescription
            )
            return .failure(error)
        }

        isAuthenticating = true
        lastError = nil
        defer { isAuthenticating = false }

        do {
            let deviceHash = deviceIdentity.deviceIdentifier()
            let publicKeyHex = try deviceIdentity.publicKeyHex()
            let challenge = try await requestChallenge(deviceHash: deviceHash)

            let appVersion = AppInfo.appVersion
            let canonical = "V2-AUTH:\(challenge.nonce):\(cleanKey):\(deviceHash):\(appVersion)"
            let signatureHex = try deviceIdentity.sign(canonicalMessage: canonical)

            let body: [String: Any] = [
                "license_key": cleanKey,
                "device_hash": deviceHash,
                "nonce": challenge.nonce,
                "device_public_key": publicKeyHex,
                "device_signature": signatureHex,
                "device_name": deviceIdentity.deviceName,
                "device_model": deviceIdentity.deviceModel,
                "os_version": deviceIdentity.osVersion,
                "app_version": appVersion
            ]

            let (statusCode, json) = try await networkClient.postJSON(
                endpoint: .login,
                body: body,
                configuration: configuration
            )

            if statusCode == 426 {
                let info = CompassNetworkClient.parseUpdateNotice(from: json)
                applyUpdateRequired(info)
                return .failure(.updateRequired(info))
            }
            if statusCode == 503 {
                let info = CompassNetworkClient.parseMaintenanceNotice(from: json)
                applyMaintenance(info)
                return .failure(.maintenance(info))
            }
            if statusCode == 429 {
                let detail = json["detail"] as? String ?? "Too many attempts. Please wait and try again."
                throw CompassAuthError.rateLimited(message: detail)
            }
            if statusCode == 409 {
                let detail = json["detail"] as? String ?? "License key is bound to another device."
                throw CompassAuthError.conflict(message: detail)
            }
            if statusCode == 401 || statusCode == 403 {
                let detail = json["detail"] as? String ?? "Authentication failed."
                throw CompassAuthError.unauthorized(message: detail)
            }
            guard statusCode == 200,
                  json["success"] as? Bool == true,
                  let token = json["token"] as? String,
                  !token.isEmpty else {
                let detail = json["detail"] as? String ?? "Login failed."
                throw CompassAuthError.httpError(status: statusCode, message: detail)
            }

            let expiresAt = json["expires_at"] as? String ?? "LIFETIME"
            let newSession = CompassSession(
                token: token,
                licenseKey: cleanKey,
                expiresAtRaw: expiresAt,
                authenticatedAt: Date()
            )
            persistSession(newSession)
            session = newSession
            status = .active
            maintenanceNotice = nil
            updateNotice = nil
            lastValidatedAt = Date()
            statusNotice = CompassStatusNotice(
                kind: .success,
                title: "Signed In",
                message: "License \(newSession.maskedLicenseKey) activated."
            )
            startHeartbeat()
            NotificationCenter.default.post(name: .compassDidLogin, object: nil)
            log("auth: login succeeded key=\(newSession.maskedLicenseKey)")
            return .success(newSession)
        } catch let error as CompassAuthError {
            lastError = error.localizedDescription
            if case .cancelled = error {
                return .failure(error)
            }
            statusNotice = CompassStatusNotice(
                kind: .error,
                title: "Authentication Failed",
                message: error.localizedDescription
            )
            log("auth: login failed — \(error.localizedDescription)")
            return .failure(error)
        } catch {
            let authError = CompassAuthError.network(message: error.localizedDescription)
            lastError = authError.localizedDescription
            return .failure(authError)
        }
    }

    private func requestChallenge(deviceHash: String) async throws -> CompassChallengeResponse {
        let body: [String: Any] = [
            "device_hash": deviceHash,
            "client_version": AppInfo.appVersion
        ]
        let (statusCode, json) = try await networkClient.postJSON(
            endpoint: .challenge,
            body: body,
            configuration: configuration
        )
        if statusCode == 429 {
            let detail = json["detail"] as? String ?? "Rate limit exceeded."
            throw CompassAuthError.rateLimited(message: detail)
        }
        guard statusCode == 200,
              let nonce = json["nonce"] as? String,
              !nonce.isEmpty else {
            let detail = json["detail"] as? String ?? "Challenge request failed."
            throw CompassAuthError.httpError(status: statusCode, message: detail)
        }
        let serverTime = json["server_time"] as? Int ?? Int(Date().timeIntervalSince1970)
        let expiresIn = json["expires_in"] as? Int ?? 120
        return CompassChallengeResponse(nonce: nonce, serverTime: serverTime, expiresIn: expiresIn)
    }

    // MARK: - Session Validation & Heartbeat

    @discardableResult
    func validateSession() async -> CompassValidateResult {
        guard let currentSession = session else {
            return CompassValidateResult(
                valid: false,
                forceLogout: false,
                status: nil,
                expiresAt: nil,
                remainingSeconds: nil,
                detail: "No active session.",
                updateRequired: nil,
                maintenance: nil
            )
        }
        if currentSession.isExpired() {
            logout(reason: "Your license has expired.", nextStatus: .expired)
            return CompassValidateResult(
                valid: false,
                forceLogout: true,
                status: "expired",
                expiresAt: currentSession.expiresAtRaw,
                remainingSeconds: 0,
                detail: "License expired.",
                updateRequired: nil,
                maintenance: nil
            )
        }
        guard configuration.isConfigured else {
            return CompassValidateResult(
                valid: false,
                forceLogout: false,
                status: nil,
                expiresAt: currentSession.expiresAtRaw,
                remainingSeconds: currentSession.remainingSeconds(),
                detail: CompassAuthError.notConfigured.localizedDescription,
                updateRequired: nil,
                maintenance: nil
            )
        }

        isValidating = true
        defer { isValidating = false }

        let deviceHash = deviceIdentity.deviceIdentifier()
        let timestamp = Int(Date().timeIntervalSince1970)
        // Sign with the device's own P-256 key rather than embedding any shared
        // HMAC secret inside the app binary.
        let signature: String
        do {
            signature = try deviceIdentity.sign(
                canonicalMessage: "\(currentSession.licenseKey):\(deviceHash):\(timestamp)"
            )
        } catch {
            return CompassValidateResult(
                valid: false,
                forceLogout: false,
                status: nil,
                expiresAt: nil,
                remainingSeconds: nil,
                detail: error.localizedDescription,
                updateRequired: nil,
                maintenance: nil
            )
        }

        let body: [String: Any] = [
            "token": currentSession.token,
            "device_hash": deviceHash,
            "app_version": AppInfo.appVersion,
            "timestamp": timestamp,
            "signature": signature
        ]

        do {
            let (statusCode, json) = try await networkClient.postJSON(
                endpoint: .validate,
                body: body,
                configuration: configuration
            )

            if statusCode == 426 {
                let info = CompassNetworkClient.parseUpdateNotice(from: json)
                applyUpdateRequired(info)
                return CompassValidateResult(
                    valid: false,
                    forceLogout: false,
                    status: "update_required",
                    expiresAt: nil,
                    remainingSeconds: nil,
                    detail: info.releaseNotes,
                    updateRequired: info,
                    maintenance: nil
                )
            }

            if statusCode == 503 {
                let info = CompassNetworkClient.parseMaintenanceNotice(from: json)
                applyMaintenance(info)
                return CompassValidateResult(
                    valid: false,
                    forceLogout: false,
                    status: "paused",
                    expiresAt: nil,
                    remainingSeconds: nil,
                    detail: info.message,
                    updateRequired: nil,
                    maintenance: info
                )
            }

            let valid = json["valid"] as? Bool ?? false
            let forceLogout = json["force_logout"] as? Bool ?? false
            let serverStatusValue = json["status"] as? String
            let expiresAt = json["expires_at"] as? String
            let remaining = json["remaining_seconds"] as? Int
            let detail = json["detail"] as? String

            if statusCode == 401 || statusCode == 403 || forceLogout {
                let mappedStatus: CompassLicenseStatus
                switch serverStatusValue?.lowercased() {
                case "banned": mappedStatus = .banned
                case "revoked": mappedStatus = .revoked
                case "expired": mappedStatus = .expired
                default: mappedStatus = .unauthenticated
                }
                logout(reason: detail ?? "Session is no longer valid.", nextStatus: mappedStatus)
                return CompassValidateResult(
                    valid: false,
                    forceLogout: true,
                    status: serverStatusValue,
                    expiresAt: expiresAt,
                    remainingSeconds: remaining,
                    detail: detail,
                    updateRequired: nil,
                    maintenance: nil
                )
            }

            if valid {
                maintenanceNotice = nil
                updateNotice = nil
                lastValidatedAt = Date()
                status = .active
                if let expiresAt, !expiresAt.isEmpty {
                    let updated = currentSession.updatingExpiry(expiresAt)
                    session = updated
                    try? keychain.writeString(expiresAt, account: Self.expiresAccount)
                    NotificationCenter.default.post(name: .compassExpiryUpdated, object: nil)
                }
            }

            return CompassValidateResult(
                valid: valid,
                forceLogout: false,
                status: serverStatusValue,
                expiresAt: expiresAt,
                remainingSeconds: remaining,
                detail: detail,
                updateRequired: nil,
                maintenance: nil
            )
        } catch {
            return CompassValidateResult(
                valid: false,
                forceLogout: false,
                status: nil,
                expiresAt: nil,
                remainingSeconds: nil,
                detail: error.localizedDescription,
                updateRequired: nil,
                maintenance: nil
            )
        }
    }

    func startHeartbeat() {
        stopHeartbeat()
        guard configuration.isConfigured, let session, !session.isLifetime else {
            return
        }
        if session.isExpired() {
            logout(reason: "Your license has expired.", nextStatus: .expired)
            return
        }
        let intervalNanos = UInt64(max(5, configuration.heartbeatInterval) * 1_000_000_000)
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: intervalNanos)
                guard !Task.isCancelled, let self else { break }
                await self.validateSession()
            }
        }
    }

    func stopHeartbeat() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
    }

    func handleAppBecameActive() {
        guard let session else {
            reconcileStatus()
            return
        }
        if session.isExpired() {
            logout(reason: "Your license has expired.", nextStatus: .expired)
            return
        }
        startHeartbeat()
        if configuration.isConfigured {
            Task {
                await validateSession()
            }
        }
    }

    func handleAppEnteredBackground() {
        stopHeartbeat()
    }

    // MARK: - Server Status & Releases

    func refreshServerStatus() async {
        guard configuration.isConfigured else { return }
        do {
            let (statusCode, json) = try await networkClient.getJSON(
                endpoint: .serverStatus,
                configuration: configuration
            )
            guard statusCode == 200 else { return }
            let safe = json["safe_status"] as? Bool ?? true
            let appStatus = json["app_status"] as? String ?? "ACTIVE"
            serverStatus = CompassServerStatus(safeStatus: safe, appStatus: appStatus)
            if appStatus.uppercased() == "PAUSED" {
                applyMaintenance(CompassMaintenanceNotice(message: "Service is currently paused for maintenance."))
            } else if case .maintenance = status {
                maintenanceNotice = nil
                reconcileStatus()
            }
        } catch {
            log("auth: server status probe failed — \(error.localizedDescription)")
        }
    }

    func checkVersionStatus() async -> CompassUpdateNotice? {
        guard configuration.isConfigured else { return nil }
        do {
            let (statusCode, json) = try await networkClient.getJSON(
                endpoint: .versionCheck,
                configuration: configuration
            )
            guard statusCode == 200 else { return nil }
            let appStatus = (json["app_status"] as? String ?? "ACTIVE").uppercased()
            if appStatus == "PAUSED" {
                applyMaintenance(CompassNetworkClient.parseMaintenanceNotice(from: json))
                return nil
            }
            let notice = CompassNetworkClient.parseUpdateNotice(from: json)
            if AppUpdateChecker.isNewer(notice.latestVersion, than: AppInfo.appVersion) {
                updateNotice = notice
                if notice.forceUpdate {
                    applyUpdateRequired(notice)
                }
                return notice
            }
            return nil
        } catch {
            log("auth: version check failed — \(error.localizedDescription)")
            return nil
        }
    }

    func fetchUnseenReleases() async -> [CompassReleaseNote] {
        guard configuration.isConfigured, let session else { return [] }
        let body: [String: Any] = [
            "device_hash": deviceIdentity.deviceIdentifier(),
            "token": session.token
        ]
        do {
            let (statusCode, json) = try await networkClient.postJSON(
                endpoint: .unseenReleases,
                body: body,
                configuration: configuration
            )
            guard statusCode == 200,
                  let items = json["unseen_releases"] as? [[String: Any]] else {
                return []
            }
            return items.compactMap { item in
                guard let id = item["id"] as? String ?? item["release_id"] as? String else {
                    return nil
                }
                return CompassReleaseNote(
                    id: id,
                    title: item["title"] as? String ?? "Release Update",
                    version: item["version"] as? String,
                    summary: item["summary"] as? String ?? item["changelog"] as? String ?? "",
                    createdAt: item["created_at"] as? String
                )
            }
        } catch {
            return []
        }
    }

    func acknowledgeRelease(id: String) async {
        guard configuration.isConfigured, let session else { return }
        let body: [String: Any] = [
            "device_hash": deviceIdentity.deviceIdentifier(),
            "token": session.token,
            "release_id": id
        ]
        _ = try? await networkClient.postJSON(
            endpoint: .acknowledgeRelease,
            body: body,
            configuration: configuration
        )
    }

    // MARK: - Logout & Deep Link Activation

    /// Asks the server to revoke this session. Best effort: the local sign-out
    /// always completes, even when the network is unavailable.
    private func revokeServerSession() {
        guard configuration.isConfigured,
              let token = keychain.readString(account: Self.tokenAccount) else { return }
        let deviceHash = deviceIdentity.deviceIdentifier()
        let config = configuration
        let client = networkClient
        Task {
            _ = try? await client.postJSON(
                endpoint: .logout,
                body: ["token": token, "device_hash": deviceHash],
                configuration: config
            )
        }
    }

    func logout(reason: String? = nil, nextStatus: CompassLicenseStatus = .unauthenticated) {
        stopHeartbeat()
        revokeServerSession()
        keychain.deleteQuietly(account: Self.tokenAccount)
        keychain.deleteQuietly(account: Self.licenseAccount)
        keychain.deleteQuietly(account: Self.expiresAccount)
        keychain.deleteQuietly(account: Self.loginTimeAccount)
        clearLegacySessionItems()
        session = nil
        lastValidatedAt = nil
        maintenanceNotice = nil
        updateNotice = nil
        if nextStatus == .unauthenticated && !configuration.isConfigured {
            status = .unconfigured
        } else {
            status = nextStatus
        }
        if let reason, !reason.isEmpty {
            lastError = reason
            statusNotice = CompassStatusNotice(
                kind: nextStatus == .unauthenticated ? .info : .warning,
                title: "Signed Out",
                message: reason
            )
        }
        NotificationCenter.default.post(
            name: .compassDidLogout,
            object: nil,
            userInfo: reason.map { ["reason": $0] }
        )
    }

    /// Handles `compass://activate` enrollment links. The link is untrusted input:
    /// nothing is stored, and the device UDID is not changed, until the server
    /// confirms the token for the UDID in the link. Returns true when the URL is an
    /// activation link, so the caller does not route it anywhere else.
    @discardableResult
    func handleActivationURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              scheme == "compass" || scheme == "threeoneossix",
              components.host?.lowercased() == "activate" || components.path.lowercased().contains("activate"),
              let queryItems = components.queryItems else {
            return false
        }

        let udid = (queryItems.first(where: { $0.name == "udid" })?.value ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        let licenseKey = (queryItems.first(where: { $0.name == "key" })?.value ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        let token = (queryItems.first(where: { $0.name == "token" })?.value ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let expiresAt = queryItems.first(where: { $0.name == "expires_at" })?.value ?? "LIFETIME"

        guard !udid.isEmpty, !licenseKey.isEmpty, !token.isEmpty else {
            rejectActivation("The activation link is incomplete.")
            return true
        }
        guard configuration.isConfigured else {
            rejectActivation(CompassAuthError.notConfigured.localizedDescription)
            return true
        }

        Task {
            await self.completeActivation(
                token: token,
                licenseKey: licenseKey,
                udid: udid,
                fallbackExpiresAt: expiresAt
            )
        }
        return true
    }

    private func completeActivation(
        token: String,
        licenseKey: String,
        udid: String,
        fallbackExpiresAt: String
    ) async {
        let timestamp = Int(Date().timeIntervalSince1970)
        let signature: String
        do {
            signature = try deviceIdentity.sign(canonicalMessage: "\(licenseKey):\(udid):\(timestamp)")
        } catch {
            rejectActivation(error.localizedDescription)
            return
        }

        // The server checks that the token's hardware claim equals the UDID in the link,
        // so a token issued for another device or license is refused here.
        let body: [String: Any] = [
            "token": token,
            "device_hash": udid,
            "app_version": AppInfo.appVersion,
            "timestamp": timestamp,
            "signature": signature
        ]
        do {
            let (statusCode, json) = try await networkClient.postJSON(
                endpoint: .validate,
                body: body,
                configuration: configuration
            )
            guard statusCode == 200, (json["valid"] as? Bool) == true else {
                let detail = (json["detail"] as? String) ?? "The server did not accept this activation link."
                rejectActivation(detail)
                return
            }

            let serverExpiry = (json["expires_at"] as? String) ?? fallbackExpiresAt
            let newSession = CompassSession(
                token: token,
                licenseKey: licenseKey,
                expiresAtRaw: serverExpiry,
                authenticatedAt: Date()
            )
            guard !newSession.isExpired() else {
                rejectActivation("The activation link contains an expired license.")
                return
            }

            deviceIdentity.saveEnrolledHardwareUDID(udid)
            persistSession(newSession)
            session = newSession
            status = .active
            lastError = nil
            statusNotice = CompassStatusNotice(
                kind: .success,
                title: "Device Registered",
                message: "License \(newSession.maskedLicenseKey) activated."
            )
            startHeartbeat()
            NotificationCenter.default.post(name: .compassDidLogin, object: nil)
        } catch {
            rejectActivation(error.localizedDescription)
        }
    }

    /// Reports a failed activation without touching the current session or device identity.
    private func rejectActivation(_ message: String) {
        lastError = message
        statusNotice = CompassStatusNotice(
            kind: .error,
            title: "Activation Failed",
            message: message
        )
    }

    // MARK: - Private Helpers

    private func persistSession(_ session: CompassSession) {
        try? keychain.writeString(session.token, account: Self.tokenAccount)
        try? keychain.writeString(session.licenseKey, account: Self.licenseAccount)
        try? keychain.writeString(session.expiresAtRaw, account: Self.expiresAccount)
        try? keychain.writeString(
            String(session.authenticatedAt.timeIntervalSince1970),
            account: Self.loginTimeAccount
        )
    }

    private func reconcileStatus() {
        if let session {
            status = session.isExpired() ? .expired : .active
        } else {
            status = configuration.isConfigured ? .unauthenticated : .unconfigured
        }
    }

    private func applyUpdateRequired(_ info: CompassUpdateNotice) {
        updateNotice = info
        maintenanceNotice = nil
        status = .updateRequired
        statusNotice = CompassStatusNotice(
            kind: .warning,
            title: "Update Required",
            message: "New version v\(info.latestVersion) is available.",
            actionTitle: info.downloadURL != nil ? "Update" : nil,
            actionURL: info.downloadURL
        )
        NotificationCenter.default.post(
            name: .compassUpdateRequired,
            object: nil,
            userInfo: [
                "version": info.latestVersion,
                "notes": info.releaseNotes,
                "url": info.downloadURL?.absoluteString ?? ""
            ]
        )
    }

    private func applyMaintenance(_ info: CompassMaintenanceNotice) {
        maintenanceNotice = info
        updateNotice = nil
        status = .maintenance
        statusNotice = CompassStatusNotice(
            kind: .warning,
            title: "Maintenance",
            message: info.message
        )
        NotificationCenter.default.post(
            name: .compassMaintenanceActive,
            object: nil,
            userInfo: ["message": info.message]
        )
    }
}
