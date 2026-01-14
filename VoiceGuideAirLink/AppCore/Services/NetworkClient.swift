import Foundation

enum NetworkError: Error {
    case invalidResponse
    case httpStatus(Int, String?, URL?)
    case invalidURL
    case decodingFailed(String) // ✅ utile quando vogliamo propagare raw body
}

final class NetworkClient {

    static let shared = NetworkClient()
    private init() {}

    // MARK: - Public API

    func get(path: String) async throws -> (Data, HTTPURLResponse) {
        let url = try buildURL(path: path, query: nil)

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(AppEnvironment.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        let http = try validateHTTPResponse(response: response, data: data, requestURL: url)
        return (data, http)
    }

    /// GET RAW: non valida status (utile per leggere raw body anche su errori)
    func getRaw(
        path: String,
        query: [String: String?]? = nil
    ) async throws -> (Data, URLResponse) {
        let url = try buildURL(path: path, query: query)

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(AppEnvironment.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        return try await URLSession.shared.data(for: request)
    }

    /// POST con query e body opzionale
    func post(
        path: String,
        query: [String: String?]? = nil,
        jsonBody: Data? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        let url = try buildURL(path: path, query: query)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(AppEnvironment.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        if let jsonBody = jsonBody {
            request.httpBody = jsonBody
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        let http = try validateHTTPResponse(response: response, data: data, requestURL: url)
        return (data, http)
    }

    // MARK: - RAW helpers

    /// POST RAW: non valida status (utile per loggare body raw anche quando il decode fallisce)
    func postRaw(
        path: String,
        query: [String: String?]? = nil,
        jsonBody: Data? = nil
    ) async throws -> (Data, URLResponse) {
        let url = try buildURL(path: path, query: query)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(AppEnvironment.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        if let jsonBody = jsonBody {
            request.httpBody = jsonBody
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        return try await URLSession.shared.data(for: request)
    }

    /// Decoder “ufficiale” del client (snake_case + date strategy).
    func decodeJSON<T: Decodable>(_ data: Data, as type: T.Type) throws -> T {
        let decoder = makeJSONDecoder()
        return try decoder.decode(T.self, from: data)
    }

    /// Utility: prova a decodificare un plain JSON string, togliendo anche eventuali virgolette
    func decodeJSONString(_ data: Data) -> String {
        // Caso standard: JSON "string"
        if let s = try? JSONDecoder().decode(String.self, from: data) {
            return s
        }
        // Fallback: raw text
        let raw = String(data: data, encoding: .utf8) ?? ""
        return raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }

    // MARK: - Convenience JSON helpers

    func getJSON<T: Decodable>(path: String, as type: T.Type) async throws -> T {
        let (data, http) = try await get(path: path)

        let decoder = makeJSONDecoder()
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            let raw = String(data: data, encoding: .utf8) ?? "<non-utf8>"
            throw NetworkError.httpStatus(
                http.statusCode,
                "DECODING_FAILED: \(raw)",
                http.url
            )
        }
    }

    func postJSON<T: Decodable>(
        path: String,
        query: [String: String?]? = nil,
        jsonBody: Data? = nil,
        as type: T.Type
    ) async throws -> T {
        let (data, http) = try await post(path: path, query: query, jsonBody: jsonBody)

        let decoder = makeJSONDecoder()
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            let raw = String(data: data, encoding: .utf8) ?? "<non-utf8>"
            throw NetworkError.httpStatus(
                http.statusCode,
                "DECODING_FAILED: \(raw)",
                http.url
            )
        }
    }

    // MARK: - Private helpers

    private func validateHTTPResponse(
        response: URLResponse,
        data: Data,
        requestURL: URL?
    ) throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse else {
            throw NetworkError.invalidResponse
        }

        // OK 200-299
        guard (200...299).contains(http.statusCode) else {
            let body = extractReadableBody(from: data)
            throw NetworkError.httpStatus(http.statusCode, body, requestURL)
        }

        return http
    }

    private func buildURL(path: String, query: [String: String?]?) throws -> URL {
        let cleanPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let base = AppEnvironment.baseURL.appendingPathComponent(cleanPath)

        guard let query, !query.isEmpty else {
            return base
        }

        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw NetworkError.invalidURL
        }

        components.queryItems = query.compactMap { key, value in
            guard let value else { return nil }
            return URLQueryItem(name: key, value: value)
        }

        guard let finalURL = components.url else {
            throw NetworkError.invalidURL
        }

        return finalURL
    }

    private func makeJSONDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        // ✅ ISO8601 con supporto millisecondi (es: 2026-01-11T13:33:28.410Z)
        let isoWithMs = ISO8601DateFormatter()
        isoWithMs.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        // fallback senza millisecondi
        let isoNoMs = ISO8601DateFormatter()
        isoNoMs.formatOptions = [.withInternetDateTime]

        decoder.dateDecodingStrategy = .custom { d in
            let c = try d.singleValueContainer()
            let s = try c.decode(String.self)

            if let dt = isoWithMs.date(from: s) { return dt }
            if let dt2 = isoNoMs.date(from: s) { return dt2 }

            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid ISO8601 date: \(s)")
        }

        return decoder
    }

    private func extractReadableBody(from data: Data) -> String? {
        guard !data.isEmpty else { return nil }

        // FastAPI spesso ritorna { "detail": "..." }
        if
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let detail = obj["detail"]
        {
            if let s = detail as? String { return s }
            return String(describing: detail)
        }

        return String(data: data, encoding: .utf8)
    }
}
