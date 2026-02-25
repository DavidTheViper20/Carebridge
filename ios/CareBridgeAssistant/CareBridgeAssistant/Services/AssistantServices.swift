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
