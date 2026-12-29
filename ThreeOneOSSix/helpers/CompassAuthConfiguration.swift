import Foundation

enum CompassAPIEndpoint: String, CaseIterable {
    case challenge = "/api/v2/auth/challenge"
    case login = "/api/v2/auth/login"
    case validate = "/api/v2/auth/validate"
    case logout = "/api/v2/auth/logout"
    case versionCheck = "/api/v2/auth/version-check"
    case serverStatus = "/api/v1/status"
    case unseenReleases = "/api/v2/releases/unseen"
    case acknowledgeRelease = "/api/v2/releases/acknowledge"
    case enroll = "/enroll"
}

struct CompassAuthConfiguration: Equatable {
    static let infoPlistBaseURLKey = "COMPASS_API_BASE_URL"
    static let storedServerURLKey = "compass.auth.server_url"
    static let storedAllowInsecureHTTPKey = "compass.auth.allow_insecure_http"

    let baseURL: URL?
    let allowInsecureHTTP: Bool
    let heartbeatInterval: TimeInterval
    let requestTimeout: TimeInterval
    let resourceTimeout: TimeInterval

    init(
        baseURL: URL? = nil,
        allowInsecureHTTP: Bool = false,
        heartbeatInterval: TimeInterval = 30,
        requestTimeout: TimeInterval = 15,
        resourceTimeout: TimeInterval = 30
    ) {
        self.baseURL = baseURL
        self.allowInsecureHTTP = allowInsecureHTTP
        self.heartbeatInterval = heartbeatInterval
        self.requestTimeout = requestTimeout
        self.resourceTimeout = resourceTimeout
    }

    var isConfigured: Bool {
        baseURL != nil
    }

    func url(for endpoint: CompassAPIEndpoint) -> URL? {
        guard let baseURL else { return nil }
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let existingPath = components.path.hasSuffix("/")
            ? String(components.path.dropLast())
            : components.path
        components.path = existingPath + endpoint.rawValue
        return components.url
    }

    /// Plain HTTP is allowed only in debug builds, for local development. Release
    /// builds accept HTTPS only, and a stored opt-in is ignored.
    static var insecureHTTPPermitted: Bool {
#if DEBUG
        return true
#else
        return false
#endif
    }

    static func validateBaseURL(
        _ rawString: String,
        allowInsecureHTTP: Bool
    ) throws -> URL? {
        let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              let host = url.host,
              !host.isEmpty else {
            throw CompassAuthError.invalidResponse
        }

        if scheme == "https" {
            return url
        }
        if scheme == "http", insecureHTTPPermitted {
            let lowerHost = host.lowercased()
            let isLoopback = lowerHost == "localhost"
                || lowerHost == "127.0.0.1"
                || lowerHost == "::1"
            if isLoopback || allowInsecureHTTP {
                return url
            }
        }
        throw CompassAuthError.insecureURL
    }

    static func fromEnvironment(
        bundle: Bundle = .main,
        defaults: UserDefaults = .standard
    ) -> CompassAuthConfiguration {
        let allowInsecure = insecureHTTPPermitted && defaults.bool(forKey: storedAllowInsecureHTTPKey)
        let storedRaw = defaults.string(forKey: storedServerURLKey) ?? ""
        let plistRaw = bundle.object(forInfoDictionaryKey: infoPlistBaseURLKey) as? String ?? ""
        let candidate = !storedRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? storedRaw
            : plistRaw

        let validatedURL = (try? validateBaseURL(
            candidate,
            allowInsecureHTTP: allowInsecure
        )) ?? nil

        return CompassAuthConfiguration(
            baseURL: validatedURL,
            allowInsecureHTTP: allowInsecure
        )
    }
}
