import SwiftUI
import UIKit

enum DashboardRoute: Hashable {
    case fileManagement
    case appointments
    case settings
}

struct DashboardView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let banner = viewModel.bannerMessage {
                        Text(banner)
                            .font(.footnote)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white.opacity(0.86))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    assistantSection
                    todoSection
                    inboxSection
                    quickActionsSection
                }
                .padding()
            }
            .navigationTitle("CareBridge Assistant")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: DashboardRoute.settings) {
                        Image(systemName: "gearshape.fill")
                            .foregroundStyle(CareBridgeTheme.primary)
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .navigationDestination(for: DashboardRoute.self) { route in
                switch route {
                case .fileManagement:
                    FileManagementView()
                case .appointments:
                    AppointmentsView()
                        .environmentObject(viewModel)
                case .settings:
                    SettingsView()
                        .environmentObject(viewModel)
                }
            }
            .task {
                await viewModel.refreshFeed()
            }
        }
    }

    private var assistantSection: some View {
        CardContainer(title: "Assistant") {
            VStack(spacing: 14) {
                VoiceInteractionCircle(isActive: viewModel.assistantPanelOpen) {
                    withAnimation(.spring(duration: 0.35)) {
                        viewModel.openAssistantPanel()
                    }
                }

                Text(viewModel.assistantSummary.isEmpty ? "I will summarize care updates here and suggest next actions." : viewModel.assistantSummary)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if viewModel.assistantPanelOpen {
                    VStack(spacing: 10) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(viewModel.assistantMessages) { msg in
                                    HStack {
                                        if msg.role == "assistant" {
                                            Text(msg.text)
                                                .padding(10)
                                                .background(Color.blue.opacity(0.08))
                                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                            Spacer()
                                        } else {
                                            Spacer()
                                            Text(msg.text)
                                                .padding(10)
                                                .background(Color.green.opacity(0.12))
                                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                        }
                                    }
                                }
                                if viewModel.assistantLoading {
                                    ProgressView("Thinking…")
                                }
                            }
                        }
                        .frame(maxHeight: 220)

                        HStack {
                            TextField("Ask your assistant…", text: $viewModel.assistantInputText)
                                .textFieldStyle(.roundedBorder)
                            Button("Send") {
                                Task { await viewModel.sendAssistantChat() }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
    }

    private var todoSection: some View {
        CardContainer(title: "Detected To-Do Items") {
            if viewModel.tasks.isEmpty {
                Text("No appointment to-dos detected yet.")
                    .foregroundStyle(.secondary)
                    .font(.footnote)
            } else {
                ForEach(Array(viewModel.tasks.prefix(3))) { task in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(task.summary)
                            .font(.headline)
                        Text(task.calendarSuggestion.title)
                            .font(.subheadline)
                        if let start = task.calendarSuggestion.startIso {
                            Text(start)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var inboxSection: some View {
        CardContainer(title: "Email Inbox Preview") {
            VStack(alignment: .leading, spacing: 10) {
                Button("Refresh + Pull Latest Emails") {
                    Task { await viewModel.refreshFeed() }
                }
                .buttonStyle(.borderedProminent)
                .tint(CareBridgeTheme.secondary)

                if viewModel.messages.isEmpty {
                    Text("No emails ingested yet.")
                        .foregroundStyle(.secondary)
                        .font(.footnote)
                } else {
                    ForEach(Array(viewModel.messages.prefix(5))) { msg in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(msg.subject?.isEmpty == false ? msg.subject! : "(No subject)")
                                .font(.headline)
                            Text("From: \(msg.sender)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(msg.body)
                                .font(.subheadline)
                                .lineLimit(3)
                                .foregroundStyle(.primary)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.gray.opacity(0.15), lineWidth: 1)
                        )
                    }
                }
            }
        }
    }

    private var quickActionsSection: some View {
        CardContainer(title: "Quick Actions") {
            QuickActionLink(
                title: "File Management",
                subtitle: "Upload records and organize documents",
                icon: "folder.fill",
                tint: CareBridgeTheme.primary,
                route: .fileManagement
            )

            QuickActionLink(
                title: "Appointments",
                subtitle: "Review, confirm, edit, or dismiss",
                icon: "calendar",
                tint: CareBridgeTheme.secondary,
                route: .appointments
            )
        }
    }
}

struct QuickActionLink: View {
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color
    let route: DashboardRoute

    var body: some View {
        NavigationLink(value: route) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(tint)
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(tint.opacity(0.22), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

struct FileManagementView: View {
    var body: some View {
        List {
            Section("Files") {
                Text("Upload and document workflows can be connected here.")
                    .foregroundStyle(.secondary)
            }
            Section("Status") {
                Text("No files available yet.")
            }
        }
        .navigationTitle("File Management")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AppointmentsView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var editTask: ExtractedTask?

    var body: some View {
        List {
            if viewModel.tasks.isEmpty {
                Text("No appointments available.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.tasks) { task in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(task.summary)
                            .font(.headline)
                        Text(task.calendarSuggestion.title)
                        if let startIso = task.calendarSuggestion.startIso {
                            Text(startIso)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        HStack {
                            Button("Confirm") {
                                viewModel.confirmTaskForCalendar(task)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(CareBridgeTheme.primary)

                            Button("Edit") {
                                editTask = task
                            }
                            .buttonStyle(.bordered)

                            Button("Dismiss") {
                                viewModel.dismissTask(task)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .navigationTitle("Appointments")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Create Calendar Event", isPresented: Binding(get: {
            viewModel.selectedTaskForConfirmation != nil
        }, set: { newValue in
            if !newValue {
                viewModel.selectedTaskForConfirmation = nil
            }
        })) {
            Button("Cancel", role: .cancel) {
                viewModel.selectedTaskForConfirmation = nil
            }
            Button("Confirm") {
                Task {
                    await viewModel.createCalendarEventForSelectedTask()
                }
            }
        } message: {
            if let task = viewModel.selectedTaskForConfirmation {
                Text("\(task.calendarSuggestion.title)\n\(task.calendarSuggestion.startIso ?? "Date not found")")
            }
        }
        .fullScreenCover(item: $editTask) { task in
            AppointmentEditView(task: task)
                .environmentObject(viewModel)
        }
    }
}

struct AppointmentEditView: View {
    let task: ExtractedTask
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var startIso: String
    @State private var location: String

    init(task: ExtractedTask) {
        self.task = task
        _title = State(initialValue: task.calendarSuggestion.title)
        _startIso = State(initialValue: task.calendarSuggestion.startIso ?? "")
        _location = State(initialValue: task.calendarSuggestion.location ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Calendar Suggestion") {
                    TextField("Title", text: $title)
                    TextField("Start ISO8601", text: $startIso)
                    TextField("Location", text: $location)
                }
            }
            .navigationTitle("Edit Appointment")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        viewModel.updateTaskSuggestion(
                            taskID: task.id,
                            title: title,
                            startIso: startIso,
                            location: location
                        )
                        dismiss()
                    }
                }
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    var body: some View {
        List {
            Section("Backend") {
                Text("Device ID: \(viewModel.shortDeviceId)")
                    .font(.footnote.monospaced())
                Text(viewModel.healthStatus?.shortcutsConnected == true ? "Callback connected" : "Callback not connected")
                    .foregroundStyle(viewModel.healthStatus?.shortcutsConnected == true ? .green : .orange)
            }

            Section("Email") {
                TextField("Email", text: $viewModel.emailAddress)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)

                Button(viewModel.emailConnectLoading ? "Connecting..." : "Connect Outlook") {
                    Task {
                        if let url = await viewModel.beginEmailOAuth() {
                            await UIApplication.shared.open(url)
                        }
                    }
                }
                .disabled(viewModel.emailConnectLoading)

                Button("I Approved Outlook Access") {
                    Task {
                        await viewModel.refreshEmailConnectionStatus()
                        await viewModel.refreshFeed()
                    }
                }
            }

            Section("Developer") {
                Toggle("Demo Mode", isOn: $viewModel.useDemoMode)
                Button("Refresh Feed") {
                    Task {
                        await viewModel.refreshFeed()
                    }
                }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
