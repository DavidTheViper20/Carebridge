import SwiftUI

struct CareBridgeTheme {
    static let primary = Color(red: 0.10, green: 0.33, blue: 0.45)
    static let secondary = Color(red: 0.25, green: 0.47, blue: 0.39)
    static let card = Color.white.opacity(0.92)

    static var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [Color(red: 0.90, green: 0.96, blue: 0.98), Color(red: 0.96, green: 0.97, blue: 0.93)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

struct CardContainer<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .foregroundStyle(CareBridgeTheme.primary)
                .accessibilityAddTraits(.isHeader)

            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CareBridgeTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(CareBridgeTheme.primary.opacity(0.15), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
    }
}

struct VoiceInteractionCircle: View {
    var isActive: Bool = false
    var onTap: (() -> Void)? = nil
    @State private var breathe = false

    var body: some View {
        Button(action: { onTap?() }) {
            ZStack {
                Circle()
                    .stroke(CareBridgeTheme.secondary.opacity(0.30), lineWidth: 10)
                    .frame(width: isActive ? 180 : 140, height: isActive ? 180 : 140)

                Circle()
                    .fill(CareBridgeTheme.primary)
                    .frame(width: isActive ? 110 : 86, height: isActive ? 110 : 86)
                    .shadow(color: CareBridgeTheme.primary.opacity(breathe ? 0.32 : 0.14), radius: breathe ? 20 : 10)
                    .scaleEffect(breathe ? 1.03 : 0.97)
                    .animation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true), value: breathe)
                    .overlay(Image(systemName: "waveform").foregroundStyle(.white).font(.title2))
            }
            .frame(width: isActive ? 180 : 140, height: isActive ? 180 : 140)
        }
        .buttonStyle(.plain)
        .onAppear {
            breathe = true
        }
        .accessibilityLabel("Assistant interaction")
    }
}
