import SwiftUI
import UIKit

struct OnboardingRootView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Text("Step \(viewModel.onboardingStep.rawValue + 1) of \(OnboardingStep.allCases.count)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    currentStepView

                    HStack {
                        if viewModel.onboardingStep != .welcome {
                            Button("Back") {
                                viewModel.previousStep()
                            }
                            .buttonStyle(.bordered)
                        }

                        Spacer()

                        Button(viewModel.onboardingStep == .completed ? "Go to Dashboard" : "Next") {
                            if viewModel.onboardingStep == .completed {
                                viewModel.markOnboardingComplete()
                            } else {
                                viewModel.nextStep()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(CareBridgeTheme.primary)
                        .disabled(isNextDisabled)
                    }
                }
                .padding()
            }
            .navigationTitle(viewModel.onboardingStep.title)
        }
    }

    private var isNextDisabled: Bool {
        if viewModel.onboardingStep == .account {
            return !viewModel.emailSetupComplete
        }
        if viewModel.onboardingStep == .completed {
            return !viewModel.consentGiven
        }
        return false
    }

    @ViewBuilder
    private var currentStepView: some View {
        switch viewModel.onboardingStep {
        case .welcome:
            CardContainer(title: "Welcome to CareBridge") {
                HStack(spacing: 12) {
                    Circle()
                        .fill(CareBridgeTheme.secondary.opacity(0.18))
                        .frame(width: 56, height: 56)
                        .overlay(
                            Image(systemName: "heart.text.square.fill")
                                .font(.title2)
                                .foregroundStyle(CareBridgeTheme.primary)
                        )
                    Text("Your care companion")
                        .font(.headline)
                        .foregroundStyle(CareBridgeTheme.primary)
                    Spacer()
                }
                Text("CareBridge helps you manage appointments and cancer treatment updates all in one place.")
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text("Your care information stays organized so you can focus on what matters most.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .account:
            CardContainer(title: "Account + Email Connection") {
                TextField("Name", text: $viewModel.userProfile.name)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Patient name")

                TextField("Email", text: $viewModel.userProfile.email)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    .accessibilityLabel("Patient email")
                    .onChange(of: viewModel.userProfile.email) { _, newValue in
                        viewModel.emailAddress = newValue
                    }

                TextField("IMAP Host", text: $viewModel.emailImapHost)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                HStack {
                    TextField("Port", text: $viewModel.emailImapPort)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.numberPad)
                    TextField("Mailbox", text: $viewModel.emailImapMailbox)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                }
                SecureField("Email Password", text: $viewModel.emailPassword)
                    .textFieldStyle(.roundedBorder)

                Button("Connect Email") {
                    Task {
                        await viewModel.connectEmailWithPassword()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(CareBridgeTheme.secondary)

                if viewModel.emailConnectLoading {
                    ProgressView("Checking email connection...")
                }

                if let status = viewModel.emailConnectionStatus {
                    Label(
                        status.connected ? "Email connected" : (status.pendingAuthorization ? "Approval pending" : "Not connected"),
                        systemImage: status.connected ? "checkmark.circle.fill" : "clock"
                    )
                    .foregroundStyle(status.connected ? .green : .orange)

                    if let email = status.email {
                        Text(email)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    if let err = status.lastError {
                        Text(err)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Text("Next stays disabled until email connection is confirmed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

        case .profiles:
            CardContainer(title: "Patient + Health Practitioner") {
                TextField("Practitioner name", text: $viewModel.practitionerProfile.name)
                    .textFieldStyle(.roundedBorder)
                TextField("Clinic", text: $viewModel.practitionerProfile.clinic)
                    .textFieldStyle(.roundedBorder)
                TextField("Practitioner email", text: $viewModel.practitionerProfile.email)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
            }

        case .shortcutSetup:
            CardContainer(title: "iMessage Syncing") {
                Text("Install CareBridge syncing so appointment messages update this app automatically.")
                    .fixedSize(horizontal: false, vertical: true)

                Button("Install CareBridge Shortcut") {
                    UIPasteboard.general.string = viewModel.deviceId
                    viewModel.bannerMessage = "Install link opened and Device ID copied"
                    if let url = URL(string: viewModel.shortcutShareURLString),
                       viewModel.shortcutShareURLString.contains("icloud.com/shortcuts/"),
                       !viewModel.shortcutShareURLString.contains("REPLACE_WITH_YOUR_SHARED_SHORTCUT_ID") {
                        openURL(url)
                    } else if let fallback = URL(string: "shortcuts://") {
                        openURL(fallback)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(CareBridgeTheme.secondary)

                HStack {
                    Text("Device ID")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Copy") {
                        UIPasteboard.general.string = viewModel.deviceId
                        viewModel.bannerMessage = "Device ID copied"
                    }
                    .buttonStyle(.bordered)
                }

                Text(viewModel.deviceId)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text("Device ID is copied automatically when you tap Install. Paste it once into shortcut setup.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

        case .connectivity:
            ConnectivityCheckCard()

        case .completed:
            CardContainer(title: "Setup Complete") {
                Text("Final step: confirm consent to enable syncing.")
                    .font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("I consent to ingestion for relevant care messages and emails", isOn: $viewModel.consentGiven)
                    .tint(CareBridgeTheme.secondary)
                Text("You can change this anytime in Settings.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct ConnectivityCheckCard: View {
    @EnvironmentObject private var viewModel: AppViewModel
    private let pollTimer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    var body: some View {
        CardContainer(title: "Connection Check") {
            Text("Run the test shortcut once, then check your sync status.")
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text("Device ID")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(viewModel.shortDeviceId)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
            }

            Button("Check Connectivity Now") {
                Task {
                    await viewModel.checkConnectivity()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(CareBridgeTheme.secondary)

            if viewModel.isLoading {
                ProgressView("Checking callback...")
            }

            if let status = viewModel.healthStatus {
                Label(status.shortcutsConnected ? "Connected" : "Waiting for first synced message", systemImage: status.shortcutsConnected ? "checkmark.circle.fill" : "clock")
                    .foregroundStyle(status.shortcutsConnected ? .green : .orange)
                if let lastCallback = status.lastTestCallbackAt {
                    Text("Last sync: \(lastCallback.formatted(date: .abbreviated, time: .shortened))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear {
            Task {
                await viewModel.checkConnectivity()
            }
        }
        .onReceive(pollTimer) { _ in
            guard viewModel.healthStatus?.shortcutsConnected != true else { return }
            Task {
                await viewModel.checkConnectivity()
            }
        }
    }
}
