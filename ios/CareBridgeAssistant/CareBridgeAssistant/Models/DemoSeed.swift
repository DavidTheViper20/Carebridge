import Foundation

enum DemoSeed {
    static func make(deviceId: String) -> FeedResponse {
        let baseDate = Date()
        let message = InboundMessage(
            id: UUID().uuidString,
            sender: "Northern Health",
            timestamp: baseDate,
            receivedAt: baseDate,
            source: .imessageShortcut,
            deviceId: deviceId,
            subject: nil,
            body: "Appointment with Health Practitioner Dr Lopez on March 18 2026 at 10:00 AM at Oncology Centre",
            hash: UUID().uuidString,
            intent: "appointment"
        )

        let suggestion = CalendarSuggestion(
            title: "Appointment with Dr Lopez",
            startIso: ISO8601DateFormatter().string(from: baseDate.addingTimeInterval(3600 * 24)),
            endIso: nil,
            location: "Oncology Centre",
            notes: "Bring medical card and medication list.",
            confidence: 0.82
        )

        let task = ExtractedTask(
            id: UUID().uuidString,
            messageId: message.id,
            summary: "Appointment detected",
            details: [
                "practitioner": .string("Dr Lopez"),
                "location": .string("Oncology Centre"),
                "confidence": .double(0.82)
            ],
            confidence: 0.82,
            status: "new",
            calendarSuggestion: suggestion
        )

        return FeedResponse(messages: [message], tasks: [task])
    }
}
