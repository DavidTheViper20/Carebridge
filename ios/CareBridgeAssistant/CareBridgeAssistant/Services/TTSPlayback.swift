import AVFoundation
import Foundation

protocol TTSService {
    func synthesize(text: String) async throws -> URL
}

final class ElevenLabsReadyTTSService: TTSService {
    func synthesize(text: String) async throws -> URL {
        // TODO: Integrate ElevenLabs with credentialed API call.
        throw NSError(domain: "CareBridge.TTS", code: 0, userInfo: [NSLocalizedDescriptionKey: "TTS provider not configured"])
    }
}

enum PlaybackState {
    case idle
    case generating
    case playing
    case error(String)
}

@MainActor
final class PlaybackStateManager: ObservableObject {
    @Published var state: PlaybackState = .idle

    func setGenerating() {
        state = .generating
    }

    func setPlaying() {
        state = .playing
    }

    func setIdle() {
        state = .idle
    }

    func setError(_ message: String) {
        state = .error(message)
    }
}
