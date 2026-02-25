import Foundation

struct UserProfile: Codable {
    var name: String
    var email: String
}

struct PractitionerProfile: Codable {
    var name: String
    var clinic: String
    var email: String
}

enum EmailProvider: String, Codable, CaseIterable, Identifiable {
    case gmail
    case outlook

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gmail:
            return "Gmail"
        case .outlook:
            return "Outlook"
        }
    }
}

enum InboundSource: String, Codable {
    case imessageShortcut = "imessage_shortcut"
    case emailWebhook = "email_webhook"
    case emailImap = "email_imap"
    case testCallback = "test_callback"
}

struct InboundMessage: Identifiable, Codable {
    let id: String
    let sender: String
    let timestamp: Date
    let receivedAt: Date
    let source: InboundSource
    let deviceId: String
    let subject: String?
    let body: String
    let hash: String
    let intent: String

    enum CodingKeys: String, CodingKey {
        case id
        case sender
        case timestamp
        case receivedAt = "received_at"
        case source
        case deviceId = "device_id"
        case subject
        case body
        case hash
        case intent
    }
}

struct CalendarSuggestion: Identifiable, Codable {
    let id = UUID()
    let title: String
    let startIso: String?
    let endIso: String?
    let location: String?
    let notes: String
    let confidence: Double

    enum CodingKeys: String, CodingKey {
        case title
        case startIso = "start_iso"
        case endIso = "end_iso"
        case location
        case notes
        case confidence
    }
}

enum JSONValue: Codable {
    case string(String)
    case double(Double)
    case bool(Bool)
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
            return
        }
        if let string = try? container.decode(String.self) {
            self = .string(string)
            return
        }
        if let double = try? container.decode(Double.self) {
            self = .double(double)
            return
        }
        if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
            return
        }
        throw DecodingError.typeMismatch(JSONValue.self, DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Unsupported JSON value"))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value):
            try container.encode(value)
        case .double(let value):
            try container.encode(value)
        case .bool(let value):
            try container.encode(value)
        case .null:
            try container.encodeNil()
        }
    }

    var displayText: String {
        switch self {
        case .string(let value):
            return value
        case .double(let value):
            return String(format: "%.2f", value)
        case .bool(let value):
            return value ? "Yes" : "No"
        case .null:
            return "Unknown"
        }
    }
}

struct ExtractedTask: Identifiable, Codable {
    let id: String
    let messageId: String
    let summary: String
    let details: [String: JSONValue]
    let confidence: Double
    var status: String
    let calendarSuggestion: CalendarSuggestion

    enum CodingKeys: String, CodingKey {
        case id
        case messageId = "message_id"
        case summary
        case details
        case confidence
        case status
        case calendarSuggestion = "calendar_suggestion"
    }
}

struct AutomationHealthStatus: Codable {
    let deviceId: String
    let shortcutsConnected: Bool
    let emailMonitoringEnabled: Bool
    let lastTestCallbackAt: Date?

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case shortcutsConnected = "shortcuts_connected"
        case emailMonitoringEnabled = "email_monitoring_enabled"
        case lastTestCallbackAt = "last_test_callback_at"
    }
}

struct FeedResponse: Codable {
    let messages: [InboundMessage]
    let tasks: [ExtractedTask]
}

struct AssistantSummary {
    let title: String
    let body: String
}

struct AssistantChatRequest: Codable {
    let deviceId: String
    let message: String
    let context: [String]

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case message
        case context
    }
}

struct AssistantChatResponse: Codable {
    let reply: String
    let model: String
}

struct AssistantMessage: Identifiable {
    let id = UUID()
    let role: String
    let text: String
}

struct EmailOAuthStartResponse: Codable {
    let provider: EmailProvider
    let authURL: String
    let state: String
    let devMode: Bool

    enum CodingKeys: String, CodingKey {
        case provider
        case authURL = "auth_url"
        case state
        case devMode = "dev_mode"
    }
}

struct EmailConnectionStatus: Codable {
    let deviceId: String
    let provider: EmailProvider?
    let email: String?
    let connected: Bool
    let pendingAuthorization: Bool
    let connectedAt: Date?
    let lastError: String?

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case provider
        case email
        case connected
        case pendingAuthorization = "pending_authorization"
        case connectedAt = "connected_at"
        case lastError = "last_error"
    }
}

struct EmailImapConnectRequest: Codable {
    let deviceId: String
    let email: String
    let host: String
    let port: Int
    let password: String
    let mailbox: String

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case email
        case host
        case port
        case password
        case mailbox
    }
}

struct EmailImapConnectResponse: Codable {
    let connected: Bool
    let pulledMessages: Int
    let message: String

    enum CodingKeys: String, CodingKey {
        case connected
        case pulledMessages = "pulled_messages"
        case message
    }
}
