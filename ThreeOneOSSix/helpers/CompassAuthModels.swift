import Foundation

enum CompassLicenseStatus: String, Equatable, Codable {
    case unconfigured
    case unauthenticated
    case active
    case expired
    case banned
    case revoked
    case maintenance
    case updateRequired
}

enum CompassDateParser {
    static func parse(_ raw: String?) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              raw.uppercased() != "LIFETIME" else {
            return nil
        }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: raw) {
            return date
        }

        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: raw) {
            return date
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        for format in [
            "yyyy-MM-dd'T'HH:mm:ss.SSSSSS",
            "yyyy-MM-dd'T'HH:mm:ss.SSS",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss"
        ] {
            formatter.dateFormat = format
            if let date = formatter.date(from: raw) {
                return date
            }
        }
        return nil
    }
}

enum CompassLicenseMasker {
    static func mask(_ key: String) -> String {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !clean.isEmpty else { return "—" }
        let parts = clean.split(separator: "-")
        if parts.count >= 3 {
            let head = parts.first.map(String.init) ?? ""
            let tail = parts.last.map(String.init) ?? ""
            let middle = Array(repeating: "••••", count: max(1, parts.count - 2)).joined(separator: "-")
            return "\(head)-\(middle)-\(tail)"
        }
        if clean.count <= 8 {
            return String(repeating: "•", count: clean.count)
        }
        return "\(clean.prefix(4))••••\(clean.suffix(4))"
    }
}

struct CompassSession: Codable, Equatable {
    let token: String
    let licenseKey: String
    let expiresAtRaw: String
    let authenticatedAt: Date

    var isLifetime: Bool {
        expiresAtRaw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "LIFETIME"
    }

    var maskedLicenseKey: String {
        CompassLicenseMasker.mask(licenseKey)
    }

    var expiryDate: Date? {
        guard !isLifetime else { return nil }
        return CompassDateParser.parse(expiresAtRaw)
    }

    func remainingSeconds(now: Date = Date()) -> Int? {
        guard let expiry = expiryDate else { return nil }
        return max(0, Int(expiry.timeIntervalSince(now)))
    }

    func daysRemaining(now: Date = Date()) -> Int? {
        guard let seconds = remainingSeconds(now: now) else { return nil }
        return seconds / 86_400
    }

    func isExpired(now: Date = Date()) -> Bool {
        if isLifetime { return false }
        guard let seconds = remainingSeconds(now: now) else { return false }
        return seconds <= 0
    }

    func updatingExpiry(_ newExpiry: String) -> CompassSession {
        CompassSession(
            token: token,
            licenseKey: licenseKey,
            expiresAtRaw: newExpiry,
            authenticatedAt: authenticatedAt
        )
    }

    static func formatRemaining(_ totalSeconds: Int) -> String {
        if totalSeconds <= 0 { return "Expired" }
        let days = totalSeconds / 86_400
        let hours = (totalSeconds % 86_400) / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60
        if days > 0 {
            return "\(days)d \(hours)h"
        }
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m \(seconds)s"
    }
}

struct CompassUpdateNotice: Equatable, Identifiable {
    var id: String { latestVersion }
    let latestVersion: String
    let releaseNotes: String
    let downloadURL: URL?
    let forceUpdate: Bool
}

struct CompassMaintenanceNotice: Equatable {
    let message: String
}

struct CompassServerStatus: Equatable {
    let safeStatus: Bool
    let appStatus: String

    var isPaused: Bool {
        appStatus.uppercased() == "PAUSED"
    }
}

struct CompassChallengeResponse: Equatable {
    let nonce: String
    let serverTime: Int
    let expiresIn: Int
}

struct CompassLoginResponse: Equatable {
    let token: String
    let expiresAt: String
    let serverTime: Int
}

struct CompassValidateResult: Equatable {
    let valid: Bool
    let forceLogout: Bool
    let status: String?
    let expiresAt: String?
    let remainingSeconds: Int?
    let detail: String?
    let updateRequired: CompassUpdateNotice?
    let maintenance: CompassMaintenanceNotice?
}

struct CompassReleaseNote: Equatable, Identifiable {
    let id: String
    let title: String
    let version: String?
    let summary: String
    let createdAt: String?
}

enum CompassNoticeKind: Equatable {
    case info
    case success
    case warning
    case error
}

struct CompassStatusNotice: Equatable, Identifiable {
    let id: UUID
    let kind: CompassNoticeKind
    let title: String
    let message: String
    let actionTitle: String?
    let actionURL: URL?

    init(
        id: UUID = UUID(),
        kind: CompassNoticeKind,
        title: String,
        message: String,
        actionTitle: String? = nil,
        actionURL: URL? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.actionURL = actionURL
    }
}

enum CompassAuthError: Error, Equatable, LocalizedError {
    case notConfigured
    case insecureURL
    case invalidLicenseKey
    case missingSession
    case keyGenerationFailed
    case signingFailed
    case invalidResponse
    case httpError(status: Int, message: String)
    case rateLimited(message: String)
    case updateRequired(CompassUpdateNotice)
    case maintenance(CompassMaintenanceNotice)
    case unauthorized(message: String)
    case conflict(message: String)
    case network(message: String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Authentication server URL is not configured."
        case .insecureURL:
            return "Only HTTPS server URLs are permitted (HTTP allowed only for localhost or explicit dev opt-in)."
        case .invalidLicenseKey:
            return "Please enter a valid license key."
        case .missingSession:
            return "No active session found."
        case .keyGenerationFailed:
            return "Failed to generate device signing key."
        case .signingFailed:
            return "Failed to sign authentication challenge."
        case .invalidResponse:
            return "The server returned an invalid response."
        case .httpError(_, let message),
             .rateLimited(let message),
             .unauthorized(let message),
             .conflict(let message),
             .network(let message):
            return message
        case .updateRequired(let info):
            return "Update required: v\(info.latestVersion). \(info.releaseNotes)"
        case .maintenance(let info):
            return info.message
        case .cancelled:
            return "Request cancelled."
        }
    }
}
