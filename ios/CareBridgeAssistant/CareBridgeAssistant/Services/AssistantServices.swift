import Foundation

protocol AssistantService {
    func summarize(message: InboundMessage) async -> AssistantSummary
    func extract_appointment_details(message: InboundMessage) async -> ExtractedTask?
    func suggest_calendar_entry(task: ExtractedTask) async -> CalendarSuggestion
}

final class StubAssistantService: AssistantService {
    func summarize(message: InboundMessage) async -> AssistantSummary {
        AssistantSummary(
            title: "Message from \(message.sender)",
            body: "I found a care-related update. I can suggest a calendar entry after you review details."
        )
    }

    func extract_appointment_details(message: InboundMessage) async -> ExtractedTask? {
        nil
    }

    func suggest_calendar_entry(task: ExtractedTask) async -> CalendarSuggestion {
        task.calendarSuggestion
    }
}

final class OnDeviceCareAssistantService: AssistantService {
    private let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)

    func summarize(message: InboundMessage) async -> AssistantSummary {
        if message.intent.lowercased().contains("appointment") {
            return AssistantSummary(
                title: "Appointment update from \(message.sender)",
                body: "I detected an appointment-related message and prepared it as a to-do item for review."
            )
        }
        return AssistantSummary(
            title: "Message from \(message.sender)",
            body: "I found a care-related update. I can suggest a calendar entry after you review details."
        )
    }

    func extract_appointment_details(message: InboundMessage) async -> ExtractedTask? {
        let text = [message.subject ?? "", message.body].joined(separator: "\n").lowercased()
        let shouldParse = text.contains("appointment") || text.contains("schedule") || text.contains("book")
        guard shouldParse else { return nil }

        let fullText = [message.subject ?? "", message.body].joined(separator: "\n")
        let startDate = extractDate(from: fullText) ?? message.timestamp
        let startIso = ISO8601DateFormatter().string(from: startDate)

        let location = capture(pattern: "(?:at|location)\\s+([A-Za-z0-9 ,\\-]+)", in: fullText)
        let practitioner = capture(pattern: "(?:dr\\.?|doctor|practitioner)\\s+([A-Za-z .'-]+)", in: fullText)

        let title: String
        if let practitioner, !practitioner.isEmpty {
            title = "Appointment with \(practitioner)"
        } else {
            title = "Care Appointment"
        }

        let suggestion = CalendarSuggestion(
            title: title,
            startIso: startIso,
            endIso: nil,
            location: location,
            notes: "From: \(message.sender)\n\n\(message.body)",
            confidence: 0.82
        )

        var details: [String: JSONValue] = [
            "confidence": .double(0.82),
            "source": .string("apple_on_device")
        ]
        if let practitioner, !practitioner.isEmpty { details["practitioner"] = .string(practitioner) }
        if let location, !location.isEmpty { details["location"] = .string(location) }
        details["start_iso"] = .string(startIso)

        return ExtractedTask(
            id: UUID().uuidString,
            messageId: message.id,
            summary: "Appointment to schedule",
            details: details,
            confidence: 0.82,
            status: "new",
            calendarSuggestion: suggestion
        )
    }

    func suggest_calendar_entry(task: ExtractedTask) async -> CalendarSuggestion {
        task.calendarSuggestion
    }

    private func extractDate(from text: String) -> Date? {
        guard let detector else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let match = detector.firstMatch(in: text, options: [], range: range)
        return match?.date
    }

    private func capture(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range), match.numberOfRanges > 1,
              let valueRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[valueRange]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
