import Foundation

/// Where the app finds Beacon: the public CloudFront URL (not a secret). CloudFront adds the
/// secret origin header itself, and every call except login carries the JWT.
enum Config {
    static let apiBase = URL(string: "https://d1lel8jaaotyxh.cloudfront.net/api")!
    /// Launch with `-mock` to run on built-in sample data (previews, screenshots, offline demos).
    static let mock = ProcessInfo.processInfo.arguments.contains("-mock")
}

struct APIError: LocalizedError, Equatable {
    var status: Int
    var code: String
    var message: String
    var errorDescription: String? { message }

    static let network = APIError(status: 0, code: "network", message: "Can't reach Beacon. Check your connection.")
}

private struct ErrorBody: Decodable {
    struct Detail: Decodable {
        var code: String?
        var message: String?
    }
    var error: Detail?
}

/// JSON over HTTPS to the Beacon API: Bearer token in, `{error:{code,message}}` out as APIError.
@MainActor
final class API {
    static let shared = API()

    /// Called when the API rejects the token, so the app can return to the login screen.
    var onUnauthorized: (() -> Void)?

    private let session = URLSession(configuration: .ephemeral)
    private let mock = MockServer()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = parseISODate(text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(text)"))
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    func get<T: Decodable>(_ path: String) async throws -> T {
        try await request("GET", path, body: Optional<Int>.none)
    }

    func send<T: Decodable, B: Encodable>(_ method: String, _ path: String, body: B?) async throws -> T {
        try await request(method, path, body: body)
    }

    func send<T: Decodable>(_ method: String, _ path: String) async throws -> T {
        try await request(method, path, body: Optional<Int>.none)
    }

    /// For calls whose reply we don't need (DELETE -> 204).
    func perform(_ method: String, _ path: String) async throws {
        let _: Empty = try await request(method, path, body: Optional<Int>.none)
    }

    private struct Empty: Decodable {}

    private func request<T: Decodable, B: Encodable>(_ method: String, _ path: String, body: B?) async throws -> T {
        let payload = try body.map { try Self.encoder.encode($0) }
        let (status, data): (Int, Data)
        if Config.mock {
            (status, data) = try await mock.respond(method, path, payload)
        } else {
            var req = URLRequest(url: URL(string: Config.apiBase.absoluteString + path)!)
            req.httpMethod = method
            req.timeoutInterval = 20
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if let token = TokenStore.token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            if let payload {
                req.httpBody = payload
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            do {
                let (d, response) = try await session.data(for: req)
                (status, data) = ((response as? HTTPURLResponse)?.statusCode ?? 0, d)
            } catch {
                throw APIError.network
            }
        }

        guard (200..<300).contains(status) else {
            let detail = (try? Self.decoder.decode(ErrorBody.self, from: data))?.error
            if status == 401 && path != "/auth/login" { onUnauthorized?() }
            throw APIError(
                status: status, code: detail?.code ?? "http_error",
                message: detail?.message ?? "Request failed (HTTP \(status))")
        }
        if status == 204 || data.isEmpty {
            return try Self.decoder.decode(T.self, from: Data("{}".utf8))
        }
        return try Self.decoder.decode(T.self, from: data)
    }
}

/// ISO-8601 with or without fractional seconds (the API sends UTC, e.g. "2026-10-24T06:33:34Z").
func parseISODate(_ text: String) -> Date? {
    if let d = try? Date(text, strategy: .iso8601) { return d }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.date(from: text)
}
