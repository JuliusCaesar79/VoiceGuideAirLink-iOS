import Foundation
import AVFoundation

/// Centralizza la configurazione AudioSession per:
/// - ascolto in background
/// - live voice (Agora)
/// - gestione interruzioni (chiamate, Siri, ecc.)
final class AudioSessionManager {

    static let shared = AudioSessionManager()
    private init() {}

    private let session = AVAudioSession.sharedInstance()

    /// Modalità per chi ascolta (guest).
    /// Permette audio in background e convivenza con altri suoni (opzionale).
    func configureForPlayback() {
        do {
            // .playback -> consente riproduzione audio in background
            // .spokenAudio -> ottimizza per voce parlata
            try session.setCategory(.playback, mode: .spokenAudio, options: [])
            try session.setActive(true, options: [])
        } catch {
            print("❌ AudioSession configureForPlayback error: \(error)")
        }
    }

    /// Modalità per chi trasmette/usa microfono (guida).
    /// .playAndRecord con opzione .defaultToSpeaker per uscire dallo speaker.
    /// .allowBluetooth per cuffie.
    func configureForPlayAndRecord() {
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .voiceChat,
                options: [
                    .defaultToSpeaker,
                    .allowBluetooth,
                    .allowBluetoothA2DP
                ]
            )
            try session.setActive(true, options: [])
        } catch {
            print("❌ AudioSession configureForPlayAndRecord error: \(error)")
        }
    }

    /// Da chiamare quando finisce il tour e vogliamo liberare risorse.
    func deactivate() {
        do {
            try session.setActive(false, options: [.notifyOthersOnDeactivation])
        } catch {
            print("❌ AudioSession deactivate error: \(error)")
        }
    }
}
