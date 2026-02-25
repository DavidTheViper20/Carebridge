import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    var body: some View {
        ZStack {
            CareBridgeTheme.backgroundGradient
                .ignoresSafeArea()

            if viewModel.onboardingComplete {
                DashboardView()
            } else {
                OnboardingRootView()
            }
        }
        .task {
            await viewModel.bootstrap()
        }
    }
}
