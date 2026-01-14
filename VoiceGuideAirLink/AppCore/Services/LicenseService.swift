import Foundation

// MARK: - Activate License

struct ActivateLicenseRequest: Codable {
    let licenseCode: String

    enum CodingKeys: String, CodingKey {
        case licenseCode = "license_code"
    }
}

struct ActivateLicenseResponse: Decodable {
    let id: String
    let code: String
    let isActive: Bool
    let activatedAt: String?
    let remainingMinutes: Int?
    let maxGuests: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case code
        case isActive = "is_active"
        case activatedAt = "activated_at"
        case remainingMinutes = "remaining_minutes"
        case maxGuests = "max_guests"
    }
}

// MARK: - Start Session

struct StartSessionResponse: Decodable {
    let id: String
    let pin: String
    let startedAt: String
    let expiresAt: String
    let maxListeners: Int
    let isActive: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case pin
        case startedAt = "started_at"
        case expiresAt = "expires_at"
        case maxListeners = "max_listeners"
        case isActive = "is_active"
    }
}

// MARK: - Join Pin (Guest)

/// Backend può ritornare:
/// 1) Oggetto JSON (production attuale):
///    { "id": "...", "session_id": "...", "joined_at": "..." }
/// 2) Oggetto JSON (altro formato/legacy):
///    { "listener_id": "...", "session_id": "...", "expires_at": "..." }
/// 3) String JSON: "..."  (Swagger a volte mostra solo "string")
///
/// In caso (3) assumiamo che la stringa sia il session_id, lasciando listenerId vuoto.
struct JoinPinResponse: Decodable {
    let listenerId: String
    let sessionId: String
    let expiresAt: String?
    let joinedAt: String?

    enum CodingKeys: String, CodingKey {
        case listenerId = "listener_id"   // legacy
        case id                          // ✅ production: listener id reale
        case sessionId  = "session_id"
        case expiresAt  = "expires_at"
        case joinedAt   = "joined_at"
    }

    init(listenerId: String, sessionId: String, expiresAt: String?, joinedAt: String?) {
        self.listenerId = listenerId
        self.sessionId = sessionId
        self.expiresAt = expiresAt
        self.joinedAt = joinedAt
    }

    init(from decoder: Decoder) throws {
        // Caso 3: "string"
        if let single = try? decoder.singleValueContainer(),
           let s = try? single.decode(String.self) {
            self.listenerId = ""
            self.sessionId = s
            self.expiresAt = nil
            self.joinedAt = nil
            return
        }

        // Caso 1/2: oggetto
        let c = try decoder.container(keyedBy: CodingKeys.self)

        let legacyListener = (try? c.decode(String.self, forKey: .listenerId)) ?? ""
        let prodId = (try? c.decode(String.self, forKey: .id)) ?? ""
        self.listenerId = !legacyListener.isEmpty ? legacyListener : prodId

        self.sessionId  = (try? c.decode(String.self, forKey: .sessionId)) ?? ""
        self.expiresAt  = try? c.decodeIfPresent(String.self, forKey: .expiresAt)
        self.joinedAt   = try? c.decodeIfPresent(String.self, forKey: .joinedAt)
    }
}

// MARK: - Listener Status (legacy per-listener)

/// Il backend può ritornare:
/// 1) "joined" (string JSON)
/// 2) { "status": "joined" }
struct ListenerStatusResponse: Decodable {
    let status: String

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let s = try? single.decode(String.self) {
            self.status = s
            return
        }

        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.status = (try? c.decode(String.self, forKey: .status)) ?? ""
    }

    enum CodingKeys: String, CodingKey {
        case status
    }
}

// MARK: - Session Status (✅ REAL SOURCE OF TRUTH)

/// GET /api/sessions/{session_id}/status
///
/// Response reale (Swagger):
/// {
///   "id": "...",
///   "pin": "...",
///   "is_active": true,
///   "max_listeners": 10,
///   "current_listeners": 0,
///   "started_at": "...",
///   "ended_at": null,
///   "expires_at": "...",
///   "remaining_seconds": 14353
/// }
struct SessionStatusResponse: Decodable {
    let id: String
    let pin: String
    let isActive: Bool
    let maxListeners: Int
    let currentListeners: Int
    let startedAt: String
    let endedAt: String?
    let expiresAt: String
    let remainingSeconds: Int

    enum CodingKeys: String, CodingKey {
        case id
        case pin
        case isActive = "is_active"
        case maxListeners = "max_listeners"
        case currentListeners = "current_listeners"
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case expiresAt = "expires_at"
        case remainingSeconds = "remaining_seconds"
    }
}

// MARK: - Errors

enum LicenseServiceError: LocalizedError {
    case invalidHTTPResponse
    case httpError(statusCode: Int, body: String, url: String?)
    case decodingFailed(statusCode: Int, body: String, url: String?, underlying: Error)

    var errorDescription: String? {
        switch self {
        case .invalidHTTPResponse:
            return "Invalid HTTP response"

        case .httpError(let statusCode, let body, let url):
            let u = url ?? "(unknown endpoint)"
            return "HTTP \(statusCode)\n\(body)\n\n\(u)"

        case .decodingFailed(let statusCode, let body, let url, let underlying):
            let u = url ?? "(unknown endpoint)"
            return "DECODING_FAILED (HTTP \(statusCode))\n\(underlying.localizedDescription)\n\n\(body)\n\n\(u)"
        }
    }
}

// MARK: - Service

final class LicenseService {

    static let shared = LicenseService()
    private init() {}

    // MARK: - Local Decoder

    private func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .useDefaultKeys
        return d
    }

    private func rawString(_ data: Data) -> String {
        String(data: data, encoding: .utf8) ?? "<non-utf8 body>"
    }

    // MARK: - Activate License

    func activateLicense(licenseCode: String) async throws -> ActivateLicenseResponse {

        let body = ActivateLicenseRequest(licenseCode: licenseCode)
        let bodyData = try JSONEncoder().encode(body)

        let (data, response) = try await NetworkClient.shared.postRaw(
            path: "/api/activate-license",
            query: nil,
            jsonBody: bodyData
        )

        guard let http = response as? HTTPURLResponse else {
            throw LicenseServiceError.invalidHTTPResponse
        }

        let raw = rawString(data)
        let endpoint = http.url?.absoluteString

        guard (200...299).contains(http.statusCode) else {
            throw LicenseServiceError.httpError(
                statusCode: http.statusCode,
                body: raw,
                url: endpoint
            )
        }

        do {
            return try makeDecoder().decode(ActivateLicenseResponse.self, from: data)
        } catch {
            throw LicenseServiceError.decodingFailed(
                statusCode: http.statusCode,
                body: raw,
                url: endpoint,
                underlying: error
            )
        }
    }

    // MARK: - Start Session

    func startSession(
        licenseCode: String,
        maxListeners: Int? = nil
    ) async throws -> StartSessionResponse {

        var query: [String: String?] = [
            "license_code": licenseCode
        ]
        if let maxListeners {
            query["max_listeners"] = String(maxListeners)
        }

        let (data, response) = try await NetworkClient.shared.postRaw(
            path: "/api/start-session",
            query: query,
            jsonBody: nil
        )

        guard let http = response as? HTTPURLResponse else {
            throw LicenseServiceError.invalidHTTPResponse
        }

        let raw = rawString(data)
        let endpoint = http.url?.absoluteString

        guard (200...299).contains(http.statusCode) else {
            throw LicenseServiceError.httpError(
                statusCode: http.statusCode,
                body: raw,
                url: endpoint
            )
        }

        do {
            return try makeDecoder().decode(StartSessionResponse.self, from: data)
        } catch {
            throw LicenseServiceError.decodingFailed(
                statusCode: http.statusCode,
                body: raw,
                url: endpoint,
                underlying: error
            )
        }
    }

    // MARK: - End Session (END TOUR)

    func endSession(sessionId: String) async throws {

        let query: [String: String?] = [
            "session_id": sessionId
        ]

        let (data, response) = try await NetworkClient.shared.postRaw(
            path: "/api/end-session",
            query: query,
            jsonBody: nil
        )

        guard let http = response as? HTTPURLResponse else {
            throw LicenseServiceError.invalidHTTPResponse
        }

        let raw = rawString(data)
        let endpoint = http.url?.absoluteString

        guard (200...299).contains(http.statusCode) else {
            throw LicenseServiceError.httpError(
                statusCode: http.statusCode,
                body: raw,
                url: endpoint
            )
        }

        // success: ignore body
    }

    // MARK: - Join via PIN (Guest)

    /// Backend (Swagger): POST /api/join-pin?pin=XXXX&display_name=YYY
    func joinPin(pin: String, displayName: String? = nil) async throws -> JoinPinResponse {

        var query: [String: String?] = [
            "pin": pin
        ]
        if let displayName, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            query["display_name"] = displayName
        }

        let (data, response) = try await NetworkClient.shared.postRaw(
            path: "/api/join-pin",
            query: query,
            jsonBody: nil
        )

        guard let http = response as? HTTPURLResponse else {
            throw LicenseServiceError.invalidHTTPResponse
        }

        let raw = rawString(data)
        let endpoint = http.url?.absoluteString

        guard (200...299).contains(http.statusCode) else {
            throw LicenseServiceError.httpError(
                statusCode: http.statusCode,
                body: raw,
                url: endpoint
            )
        }

        do {
            return try makeDecoder().decode(JoinPinResponse.self, from: data)
        } catch {
            throw LicenseServiceError.decodingFailed(
                statusCode: http.statusCode,
                body: raw,
                url: endpoint,
                underlying: error
            )
        }
    }

    // MARK: - Session Status (🔥 USARE QUESTO)

    /// ✅ ENDPOINT UFFICIALE GUIDA / GUEST
    /// GET /api/sessions/{session_id}/status
    func getSessionStatus(sessionId: String) async throws -> SessionStatusResponse {
        let path = "/api/sessions/\(sessionId)/status"

        let (data, http) = try await NetworkClient.shared.get(path: path)

        let raw = rawString(data)
        let endpoint = http.url?.absoluteString

        guard (200...299).contains(http.statusCode) else {
            throw LicenseServiceError.httpError(
                statusCode: http.statusCode,
                body: raw,
                url: endpoint
            )
        }

        do {
            return try makeDecoder().decode(SessionStatusResponse.self, from: data)
        } catch {
            throw LicenseServiceError.decodingFailed(
                statusCode: http.statusCode,
                body: raw,
                url: endpoint,
                underlying: error
            )
        }
    }

    // MARK: - Listener Status (Legacy polling)

    /// GET /api/listeners/{listener_id}
    func getListenerStatus(listenerId: String) async throws -> ListenerStatusResponse {
        let path = "/api/listeners/\(listenerId)"

        let (data, http) = try await NetworkClient.shared.get(path: path)

        let raw = rawString(data)
        let endpoint = http.url?.absoluteString

        guard (200...299).contains(http.statusCode) else {
            throw LicenseServiceError.httpError(
                statusCode: http.statusCode,
                body: raw,
                url: endpoint
            )
        }

        do {
            return try makeDecoder().decode(ListenerStatusResponse.self, from: data)
        } catch {
            throw LicenseServiceError.decodingFailed(
                statusCode: http.statusCode,
                body: raw,
                url: endpoint,
                underlying: error
            )
        }
    }

    // MARK: - Leave Listener (✅ REAL LEAVE TOUR GUEST)

    /// POST /api/listeners/{listener_id}/leave
    /// Swagger spesso mostra "string" come response.
    /// Torniamo una stringa "message" safe per logging/debug.
    func leaveListener(listenerId: String) async throws -> String {
        let path = "/api/listeners/\(listenerId)/leave"

        let (data, response) = try await NetworkClient.shared.postRaw(
            path: path,
            query: nil,
            jsonBody: nil
        )

        guard let http = response as? HTTPURLResponse else {
            throw LicenseServiceError.invalidHTTPResponse
        }

        let raw = rawString(data)
        let endpoint = http.url?.absoluteString

        guard (200...299).contains(http.statusCode) else {
            throw LicenseServiceError.httpError(
                statusCode: http.statusCode,
                body: raw,
                url: endpoint
            )
        }

        // Caso 1: "string"
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            // Proviamo a decodificare string JSON (con virgolette) oppure raw plain.
            if let decoded = try? makeDecoder().decode(String.self, from: data) {
                return decoded
            }
            return raw
        }

        return "OK"
    }
}
