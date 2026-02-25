import Foundation

struct TestCallbackPayload: Codable {
    let sender: String
    let timestamp: String
    let messageBody: String
    let source: String
    let deviceId: String

    enum CodingKeys: String, CodingKey {
        case sender
        case timestamp
        case messageBody = "message_body"
        case source
        case deviceId = "device_id"
    }
}

enum BackendClientError: Error {
    case invalidURL
    case badResponse
    case invalidAuthURL
    case serverMessage(String)
}

enum BackendEnvironment {
    // static let defaultBaseURL = "http://127.0.0.1:8000"
    // For a physical iPhone on your local network, comment the line above
    // and uncomment the line below:
    static let defaultBaseURL = "http://192.168.1.139:8000"
}

final class BackendClient {
    private let baseURL: URL
    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    init(baseURLString: String = BackendEnvironment.defaultBaseURL, session: URLSession = .shared) {
        self.baseURL = URL(string: baseURLString) ?? URL(string: BackendEnvironment.defaultBaseURL)!
        self.session = session

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = Self.iso8601WithFractional.date(from: raw) ?? Self.iso8601Basic.date(from: raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date: \(raw)")
        }
        self.decoder = decoder

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
    }

    private static let iso8601Basic: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let iso8601WithFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    func fetchConnectivity(deviceId: String) async throws -> AutomationHealthStatus {
        guard let url = URL(string: "/onboarding/connectivity/\(deviceId)", relativeTo: baseURL) else {
            throw BackendClientError.invalidURL
        }

        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw BackendClientError.badResponse
        }
        return try decoder.decode(AutomationHealthStatus.self, from: data)
    }

    func fetchFeed(deviceId: String) async throws -> FeedResponse {
        guard var components = URLComponents(url: baseURL.appendingPathComponent("/feed"), resolvingAgainstBaseURL: false) else {
            throw BackendClientError.invalidURL
        }
        components.queryItems = [URLQueryItem(name: "device_id", value: deviceId)]
        guard let url = components.url else {
            throw BackendClientError.invalidURL
        }

        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw BackendClientError.badResponse
        }
        return try decoder.decode(FeedResponse.self, from: data)
    }

    func sendAssistantMessage(deviceId: String, message: String, context: [String]) async throws -> AssistantChatResponse {
        guard let url = URL(string: "/assistant/chat", relativeTo: baseURL) else {
            throw BackendClientError.invalidURL
        }

        let payload = AssistantChatRequest(deviceId: deviceId, message: message, context: context)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(payload)

        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw BackendClientError.badResponse
        }
        return try decoder.decode(AssistantChatResponse.self, from: data)
    }

    func sendUnsignedTestCallback(deviceId: String) async throws {
        // For simulator demos only. Production Shortcuts callback must use signed backend webhook payloads.
        guard let url = URL(string: "/email/simulate", relativeTo: baseURL) else {
            throw BackendClientError.invalidURL
        }

        let payload = [
            "sender": "CareBridge Demo",
            "timestamp": ISO8601DateFormatter().string(from: Date()),
            "subject": "Northern Health Appointment Test",
            "body": "Appointment with Health Practitioner on March 20 2026 at 1:00 PM at Oncology Wing",
            "device_id": deviceId,
            "source": "email_imap"
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (_, response) = try await session.data(for: request)
        guard let code = (response as? HTTPURLResponse)?.statusCode, code >= 200 && code < 300 else {
            throw BackendClientError.badResponse
        }
    }

    func startEmailOAuth(deviceId: String, email: String, provider: EmailProvider) async throws -> URL {
        guard var components = URLComponents(url: baseURL.appendingPathComponent("/email/oauth/start"), resolvingAgainstBaseURL: false) else {
            throw BackendClientError.invalidURL
        }
        components.queryItems = [
            URLQueryItem(name: "provider", value: provider.rawValue),
            URLQueryItem(name: "device_id", value: deviceId),
            URLQueryItem(name: "email", value: email)
        ]
        guard let url = components.url else {
            throw BackendClientError.invalidURL
        }

        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw BackendClientError.badResponse
        }
        let payload = try decoder.decode(EmailOAuthStartResponse.self, from: data)
        guard let authURL = URL(string: payload.authURL) else {
            throw BackendClientError.invalidAuthURL
        }
        return authURL
    }

    func fetchEmailStatus(deviceId: String) async throws -> EmailConnectionStatus {
        guard let url = URL(string: "/email/status/\(deviceId)", relativeTo: baseURL) else {
            throw BackendClientError.invalidURL
        }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw BackendClientError.badResponse
        }
        return try decoder.decode(EmailConnectionStatus.self, from: data)
    }

    func connectImap(deviceId: String, email: String, host: String, port: Int, password: String, mailbox: String) async throws -> EmailImapConnectResponse {
        guard let url = URL(string: "/email/connect-imap", relativeTo: baseURL) else {
            throw BackendClientError.invalidURL
        }

        let payload = EmailImapConnectRequest(
            deviceId: deviceId,
            email: email,
            host: host,
            port: port,
            password: password,
            mailbox: mailbox
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(payload)

        let (data, response) = try await session.data(for: request)
        guard let statusCode = (response as? HTTPURLResponse)?.statusCode else {
            throw BackendClientError.badResponse
        }
        if statusCode < 200 || statusCode >= 300 {
            if let payload = try? decoder.decode(EmailImapConnectResponse.self, from: data) {
                throw BackendClientError.serverMessage(payload.message)
            }
            throw BackendClientError.badResponse
        }
        return try decoder.decode(EmailImapConnectResponse.self, from: data)
    }

    func pullEmail(deviceId: String) async throws -> EmailImapConnectResponse {
        guard let url = URL(string: "/email/pull/\(deviceId)", relativeTo: baseURL) else {
            throw BackendClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"

        let (data, response) = try await session.data(for: request)
        guard let statusCode = (response as? HTTPURLResponse)?.statusCode else {
            throw BackendClientError.badResponse
        }
        if statusCode < 200 || statusCode >= 300 {
            if let payload = try? decoder.decode(EmailImapConnectResponse.self, from: data) {
                throw BackendClientError.serverMessage(payload.message)
            }
            throw BackendClientError.badResponse
        }
        return try decoder.decode(EmailImapConnectResponse.self, from: data)
    }
}
