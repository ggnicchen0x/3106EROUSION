import Foundation

protocol CompassNetworkRequesting {
    func postJSON(
        endpoint: CompassAPIEndpoint,
        body: [String: Any],
        configuration: CompassAuthConfiguration
    ) async throws -> (statusCode: Int, json: [String: Any])

    func getJSON(
        endpoint: CompassAPIEndpoint,
        configuration: CompassAuthConfiguration
    ) async throws -> (statusCode: Int, json: [String: Any])
}

final class CompassNetworkClient: CompassNetworkRequesting {
    private let sessionProvider: (CompassAuthConfiguration) -> URLSession

    init(
        sessionProvider: ((CompassAuthConfiguration) -> URLSession)? = nil
    ) {
        self.sessionProvider = sessionProvider ?? { config in
            let urlConfig = URLSessionConfiguration.ephemeral
            urlConfig.timeoutIntervalForRequest = config.requestTimeout
            urlConfig.timeoutIntervalForResource = config.resourceTimeout
            urlConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
            return URLSession(configuration: urlConfig)
        }
    }

    func postJSON(
        endpoint: CompassAPIEndpoint,
        body: [String: Any],
        configuration: CompassAuthConfiguration
    ) async throws -> (statusCode: Int, json: [String: Any]) {
        guard configuration.isConfigured, let url = configuration.url(for: endpoint) else {
            throw CompassAuthError.notConfigured
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Compass/\(AppInfo.appVersion)", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await execute(request: request, configuration: configuration)
    }

    func getJSON(
        endpoint: CompassAPIEndpoint,
        configuration: CompassAuthConfiguration
    ) async throws -> (statusCode: Int, json: [String: Any]) {
        guard configuration.isConfigured, let url = configuration.url(for: endpoint) else {
            throw CompassAuthError.notConfigured
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Compass/\(AppInfo.appVersion)", forHTTPHeaderField: "User-Agent")
        return try await execute(request: request, configuration: configuration)
    }

    private func execute(
        request: URLRequest,
        configuration: CompassAuthConfiguration
    ) async throws -> (statusCode: Int, json: [String: Any]) {
        let session = sessionProvider(configuration)
        defer { session.finishTasksAndInvalidate() }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CompassAuthError.cancelled
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CompassAuthError.cancelled
        } catch {
            throw CompassAuthError.network(message: "Network error: \(error.localizedDescription)")
        }

        guard let http = response as? HTTPURLResponse else {
            throw CompassAuthError.invalidResponse
        }
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let json = object as? [String: Any] else {
            throw CompassAuthError.invalidResponse
        }
        return (http.statusCode, json)
    }

    static func parseUpdateNotice(from json: [String: Any]) -> CompassUpdateNotice {
        let version = (json["latest_version"] as? String ?? "?").trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = (json["release_notes"] as? String ?? json["detail"] as? String ?? "A new update is available.")
        let urlString = json["download_url"] as? String
        let force = json["force_update"] as? Bool ?? false
        return CompassUpdateNotice(
            latestVersion: version,
            releaseNotes: notes,
            downloadURL: urlString.flatMap(URL.init(string:)),
            forceUpdate: force
        )
    }

    static func parseMaintenanceNotice(from json: [String: Any]) -> CompassMaintenanceNotice {
        let msg = json["message"] as? String
            ?? json["maintenance_message"] as? String
            ?? json["detail"] as? String
            ?? "Service is under maintenance."
        return CompassMaintenanceNotice(message: msg)
    }
}
