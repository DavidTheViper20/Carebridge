import Foundation
import SwiftUI

enum OnboardingStep: Int, CaseIterable {
    case welcome
    case account
    case profiles
    case shortcutSetup
    case connectivity
    case completed

    var title: String {
        switch self {
        case .welcome: return "Welcome"
        case .account: return "Account"
        case .profiles: return "Care Team"
        case .shortcutSetup: return "iMessage Syncing"
        case .connectivity: return "Connectivity"
        case .completed: return "Ready"
        }
    }
}

@MainActor
final class AppViewModel: ObservableObject {
    @Published var onboardingStep: OnboardingStep = .welcome
    @Published var onboardingComplete = false
    @Published var consentGiven = false
    @Published var userProfile = UserProfile(name: "", email: "")
    @Published var practitionerProfile = PractitionerProfile(name: "", clinic: "", email: "")
    @Published var healthStatus: AutomationHealthStatus?
    @Published var emailProvider: EmailProvider = .outlook
    @Published var emailAddress = ""
    @Published var emailImapHost = "outlook.office365.com"
    @Published var emailImapPort = "993"
    @Published var emailImapMailbox = "INBOX"
    @Published var emailPassword = ""
    @Published var emailConnectionStatus: EmailConnectionStatus?
    @Published var emailConnectLoading = false
    @Published var messages: [InboundMessage] = []
    @Published var tasks: [ExtractedTask] = []
    @Published var assistantSummary = ""
    @Published var assistantMessages: [AssistantMessage] = []
    @Published var assistantInputText = ""
    @Published var assistantPanelOpen = false
    @Published var assistantLoading = false
    @Published var selectedTaskForConfirmation: ExtractedTask?
    @Published var editingTask: ExtractedTask?
    @Published var editTitle = ""
    @Published var editStartIso = ""
    @Published var editLocation = ""
    @Published var bannerMessage: String?
    @Published var isLoading = false
    @Published var useDemoMode = AppViewModel.defaultDemoMode

    let deviceId: String
    let backendClient: BackendClient
    let assistantService: AssistantService
    let calendarService: CalendarService
    let playbackManager = PlaybackStateManager()
    let shortcutShareURLString = "https://www.icloud.com/shortcuts/0087cf7ae1614ddeae60feb3b5add86b"

    private static var defaultDemoMode: Bool {
        // Keep false for realistic connectivity behavior.
        // Change to true only when you intentionally want offline seeded demo mode.
        return false
    }

    var emailSetupComplete: Bool {
        emailConnectionStatus?.connected == true
    }

    var shortDeviceId: String {
        String(deviceId.prefix(8))
    }

    init(
        backendClient: BackendClient = BackendClient(),
        assistantService: AssistantService = OnDeviceCareAssistantService(),
        calendarService: CalendarService = EventKitCalendarService()
    ) {
        self.backendClient = backendClient
        self.assistantService = assistantService
        self.calendarService = calendarService
        self.deviceId = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
    }

    func bootstrap() async {
        guard onboardingStep == .welcome else { return }
        if useDemoMode {
            loadDemoSeed()
        }
    }

    func nextStep() {
        guard let idx = OnboardingStep.allCases.firstIndex(of: onboardingStep), idx < OnboardingStep.allCases.count - 1 else {
            return
        }
        onboardingStep = OnboardingStep.allCases[idx + 1]
    }

    func previousStep() {
        guard let idx = OnboardingStep.allCases.firstIndex(of: onboardingStep), idx > 0 else {
            return
        }
        onboardingStep = OnboardingStep.allCases[idx - 1]
    }

    func markOnboardingComplete() {
        onboardingComplete = true
    }

    func checkConnectivity() async {
        isLoading = true
        defer { isLoading = false }

        if useDemoMode {
            healthStatus = AutomationHealthStatus(
                deviceId: deviceId,
                shortcutsConnected: false,
                emailMonitoringEnabled: true,
                lastTestCallbackAt: nil
            )
            bannerMessage = "Demo mode is on. Backend callback checks are disabled."
            return
        }

        do {
            let status = try await backendClient.fetchConnectivity(deviceId: deviceId)
            healthStatus = status
            if status.shortcutsConnected {
                bannerMessage = "Shortcut callback received"
            } else {
                bannerMessage = "Waiting for test callback from this device."
            }
        } catch {
            healthStatus = AutomationHealthStatus(
                deviceId: deviceId,
                shortcutsConnected: false,
                emailMonitoringEnabled: false,
                lastTestCallbackAt: nil
            )
            bannerMessage = "Backend offline or unreachable."
        }
    }

    func beginEmailOAuth() async -> URL? {
        if emailAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            emailAddress = userProfile.email
        }
        let normalizedEmail = emailAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedEmail.isEmpty else {
            bannerMessage = "Please enter your email before connecting."
            return nil
        }

        emailConnectLoading = true
        defer { emailConnectLoading = false }

        do {
            let provider: EmailProvider = .outlook
            let authURL = try await backendClient.startEmailOAuth(
                deviceId: deviceId,
                email: normalizedEmail,
                provider: provider
            )
            bannerMessage = "Opening Microsoft sign-in..."
            return authURL
        } catch {
            bannerMessage = "Could not start Outlook connection. Check backend OAuth config."
            return nil
        }
    }

    func refreshEmailConnectionStatus() async {
        emailConnectLoading = true
        defer { emailConnectLoading = false }

        do {
            let status = try await backendClient.fetchEmailStatus(deviceId: deviceId)
            emailConnectionStatus = status
            if status.connected {
                bannerMessage = "Email connected successfully."
            } else if status.pendingAuthorization {
                bannerMessage = "Email approval still pending."
            } else if let error = status.lastError {
                bannerMessage = "Email connection failed: \(error)"
            } else {
                bannerMessage = "Email not connected yet."
            }
        } catch {
            bannerMessage = "Could not check email status."
        }
    }

    func connectEmailWithPassword() async {
        let normalizedEmail = emailAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedHost = emailImapHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedMailbox = emailImapMailbox.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !normalizedEmail.isEmpty, !normalizedHost.isEmpty, !emailPassword.isEmpty else {
            bannerMessage = "Please enter email, host, and password."
            return
        }

        let port = Int(emailImapPort) ?? 993

        emailConnectLoading = true
        defer { emailConnectLoading = false }

        do {
            let result = try await backendClient.connectImap(
                deviceId: deviceId,
                email: normalizedEmail,
                host: normalizedHost,
                port: port,
                password: emailPassword,
                mailbox: normalizedMailbox.isEmpty ? "INBOX" : normalizedMailbox
            )
            bannerMessage = "\(result.message). Pulled \(result.pulledMessages) email(s)."
            await refreshEmailConnectionStatus()
            await refreshFeed()
        } catch let err as BackendClientError {
            switch err {
            case .serverMessage(let message):
                bannerMessage = message
            default:
                bannerMessage = "Could not connect IMAP. Check credentials and server."
            }
        } catch {
            bannerMessage = "Could not connect IMAP. Check credentials and server."
        }
    }

    func simulateInboundForDemo() async {
        guard !useDemoMode else {
            loadDemoSeed()
            return
        }

        do {
            try await backendClient.sendUnsignedTestCallback(deviceId: deviceId)
            await refreshFeed()
            bannerMessage = "Simulated email ingested"
        } catch {
            bannerMessage = "Simulation failed. Check backend is running."
        }
    }

    func refreshFeed() async {
        if useDemoMode {
            loadDemoSeed()
            return
        }

        do {
            _ = try? await backendClient.pullEmail(deviceId: deviceId)
            let feed = try await backendClient.fetchFeed(deviceId: deviceId)
            messages = feed.messages

            var mergedTasks = feed.tasks
            let knownMessageIDs = Set(feed.tasks.map(\.messageId))

            for message in feed.messages where !knownMessageIDs.contains(message.id) {
                if let parsed = await assistantService.extract_appointment_details(message: message) {
                    mergedTasks.append(parsed)
                }
            }

            tasks = mergedTasks.sorted { $0.confidence > $1.confidence }

            if let first = feed.messages.first {
                let summary = await assistantService.summarize(message: first)
                assistantSummary = "\(summary.title)\n\(summary.body)"
            } else {
                assistantSummary = "I will summarize care updates here and suggest next actions."
            }
        } catch {
            bannerMessage = "Could not refresh feed from backend."
            messages = []
            tasks = []
            assistantSummary = "Backend is offline. Start backend and refresh."
        }
    }

    func openAssistantPanel() {
        assistantPanelOpen = true
        if assistantMessages.isEmpty {
            assistantMessages.append(
                AssistantMessage(
                    role: "assistant",
                    text: "Hey, I’m your assistant. How can I help with your care documents or appointments today?"
                )
            )
        }
    }

    func sendAssistantChat() async {
        let prompt = assistantInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }

        assistantMessages.append(AssistantMessage(role: "user", text: prompt))
        assistantInputText = ""
        assistantLoading = true

        let context = messages.prefix(3).map { "\($0.sender): \($0.body)" }

        defer { assistantLoading = false }
        do {
            let reply = try await backendClient.sendAssistantMessage(deviceId: deviceId, message: prompt, context: Array(context))
            assistantMessages.append(AssistantMessage(role: "assistant", text: reply.reply))
        } catch {
            assistantMessages.append(AssistantMessage(role: "assistant", text: "I couldn’t reach ChatGPT right now. Check backend and API key settings."))
        }
    }

    func dismissTask(_ task: ExtractedTask) {
        tasks = tasks.map { existing in
            guard existing.id == task.id else { return existing }
            var updated = existing
            updated.status = "dismissed"
            return updated
        }
    }

    func confirmTaskForCalendar(_ task: ExtractedTask) {
        selectedTaskForConfirmation = task
    }

    func startEditingTask(_ task: ExtractedTask) {
        editingTask = task
        editTitle = task.calendarSuggestion.title
        editStartIso = task.calendarSuggestion.startIso ?? ""
        editLocation = task.calendarSuggestion.location ?? ""
    }

    func cancelEditing() {
        editingTask = nil
        editTitle = ""
        editStartIso = ""
        editLocation = ""
    }

    func applyTaskEdits() {
        guard let editingTask else { return }
        let updatedSuggestion = CalendarSuggestion(
            title: editTitle.isEmpty ? editingTask.calendarSuggestion.title : editTitle,
            startIso: editStartIso.isEmpty ? nil : editStartIso,
            endIso: editingTask.calendarSuggestion.endIso,
            location: editLocation.isEmpty ? nil : editLocation,
            notes: editingTask.calendarSuggestion.notes,
            confidence: editingTask.calendarSuggestion.confidence
        )
        tasks = tasks.map { existing in
            guard existing.id == editingTask.id else { return existing }
            return ExtractedTask(
                id: existing.id,
                messageId: existing.messageId,
                summary: existing.summary,
                details: existing.details,
                confidence: existing.confidence,
                status: existing.status,
                calendarSuggestion: updatedSuggestion
            )
        }
        bannerMessage = "Task updated. Review and confirm when ready."
        cancelEditing()
    }

    func updateTaskSuggestion(taskID: String, title: String, startIso: String, location: String) {
        tasks = tasks.map { existing in
            guard existing.id == taskID else { return existing }
            let updatedSuggestion = CalendarSuggestion(
                title: title.isEmpty ? existing.calendarSuggestion.title : title,
                startIso: startIso.isEmpty ? nil : startIso,
                endIso: existing.calendarSuggestion.endIso,
                location: location.isEmpty ? nil : location,
                notes: existing.calendarSuggestion.notes,
                confidence: existing.calendarSuggestion.confidence
            )
            return ExtractedTask(
                id: existing.id,
                messageId: existing.messageId,
                summary: existing.summary,
                details: existing.details,
                confidence: existing.confidence,
                status: existing.status,
                calendarSuggestion: updatedSuggestion
            )
        }
        if selectedTaskForConfirmation?.id == taskID,
           let updated = tasks.first(where: { $0.id == taskID }) {
            selectedTaskForConfirmation = updated
        }
        bannerMessage = "Appointment details updated."
    }

    func createCalendarEventForSelectedTask() async {
        guard let task = selectedTaskForConfirmation else { return }

        do {
            _ = try await calendarService.create_calendar_event(suggestion: task.calendarSuggestion)
            bannerMessage = "Calendar event created"
            tasks = tasks.map { existing in
                guard existing.id == task.id else { return existing }
                var updated = existing
                updated.status = "confirmed"
                return updated
            }
        } catch {
            bannerMessage = "Could not create calendar event. Check permissions."
        }

        selectedTaskForConfirmation = nil
    }

    private func loadDemoSeed() {
        let seed = DemoSeed.make(deviceId: deviceId)
        messages = seed.messages
        tasks = seed.tasks
        assistantSummary = "I found one appointment update and prepared a calendar suggestion for your review."
        if emailAddress.isEmpty {
            emailAddress = userProfile.email
        }
    }
}
