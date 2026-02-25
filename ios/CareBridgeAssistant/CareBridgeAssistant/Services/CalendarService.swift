import EventKit
import Foundation

protocol CalendarService {
    func create_calendar_event(suggestion: CalendarSuggestion) async throws -> String
}

enum CalendarServiceError: Error {
    case permissionDenied
    case invalidDate
}

final class EventKitCalendarService: CalendarService {
    private let store = EKEventStore()

    func create_calendar_event(suggestion: CalendarSuggestion) async throws -> String {
        let granted = try await requestPermission()
        guard granted else { throw CalendarServiceError.permissionDenied }

        guard let startIso = suggestion.startIso,
              let start = ISO8601DateFormatter().date(from: startIso) else {
            throw CalendarServiceError.invalidDate
        }

        let end = start.addingTimeInterval(45 * 60)
        let event = EKEvent(eventStore: store)
        event.title = suggestion.title
        event.startDate = start
        event.endDate = end
        event.location = suggestion.location
        event.notes = suggestion.notes
        event.calendar = store.defaultCalendarForNewEvents
        try store.save(event, span: .thisEvent)
        return event.eventIdentifier
    }

    private func requestPermission() async throws -> Bool {
        if #available(iOS 17.0, *) {
            return try await store.requestFullAccessToEvents()
        }
        return try await withCheckedThrowingContinuation { continuation in
            store.requestAccess(to: .event) { granted, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: granted)
            }
        }
    }
}
