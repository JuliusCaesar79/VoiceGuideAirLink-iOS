import SwiftUI

struct GuestTourView: View {

    // MARK: - Inputs (dal join)
    let tourPin: String
    let sessionId: String
    let listenerId: String
    let initialRemainingSeconds: Int

    // MARK: - Actions (poi colleghiamo endpoints)
    var onStartListening: (() -> Void)? = nil
    var onStopListening: (() -> Void)? = nil
    var onLeaveTour: (() -> Void)? = nil

    // Router (per tornare a Home in modo definitivo)
    @EnvironmentObject private var router: AppRouter

    // MARK: - Cache keys (fallback)
    private let kMyListenerId = "vg_my_listener_id"

    // MARK: - UI State
    @State private var isListening: Bool = false
    @State private var showLeaveConfirm: Bool = false

    // Countdown / status
    @State private var remainingSeconds: Int = 0
    @State private var didReceiveBackendStatus: Bool = false

    // Timers
    @State private var pollTimer: Timer? = nil
    @State private var tickTimer: Timer? = nil

    // Network state (opzionale: per disabilitare doppio tap)
    @State private var isLeaving: Bool = false

    // Brand-ish colors (simili Android)
    private let brandYellow = Color(red: 253/255, green: 197/255, blue: 0/255)
    private let leaveRed = Color(red: 214/255, green: 38/255, blue: 38/255)

    var body: some View {
        VStack(spacing: 0) {

            Spacer().frame(height: 28)

            // Title
            Text("Guest Tour")
                .font(.system(size: 40, weight: .bold))
                .foregroundColor(.black)
                .padding(.top, 8)

            // Subtitle
            Text("Listen to your guide in real time.")
                .font(.system(size: 18, weight: .regular))
                .foregroundColor(.gray)
                .padding(.top, 6)

            // Status pill
            StatusPill(
                text: isListening ? "LISTENING" : "READY",
                dotColor: isListening ? .green : .gray,
                borderColor: isListening ? .green : .gray,
                textColor: isListening ? .green : .gray
            )
            .padding(.top, 16)

            // Card
            card
                .padding(.top, 22)
                .padding(.horizontal, 22)

            Spacer()

            // Buttons
            VStack(spacing: 14) {

                if isListening {
                    // Stop Listening (outlined)
                    Button {
                        isListening = false
                        onStopListening?()
                    } label: {
                        Text("Stop Listening")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 62)
                            .background(Color.white)
                            .overlay(
                                RoundedRectangle(cornerRadius: 22)
                                    .stroke(Color.black, lineWidth: 2)
                            )
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 18)
                    .disabled(isLeaving)
                } else {
                    // Start Listening (filled yellow)
                    Button {
                        isListening = true
                        onStartListening?()
                    } label: {
                        Text("Start Listening")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 62)
                            .background(brandYellow)
                            .clipShape(RoundedRectangle(cornerRadius: 22))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 18)
                    .disabled(isLeaving)
                }

                // Leave Tour (red)
                Button {
                    showLeaveConfirm = true
                } label: {
                    Text(isLeaving ? "Leaving..." : "Leave Tour")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 62)
                        .background(leaveRed)
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 18)
                .disabled(isLeaving)
            }
            .padding(.bottom, 22)
        }
        .background(Color.white.ignoresSafeArea())
        .onAppear {
            // ✅ Background audio base for Guest listening
            AudioSessionManager.shared.configureForPlayback()

            // bootstrap
            remainingSeconds = max(0, initialRemainingSeconds)

            startTickTimer()
            startPollTimer()

            // primo poll immediato
            Task { await fetchStatusOnce() }
        }
        .onDisappear {
            stopTimers()
            // ✅ Release audio resources when leaving the view
            AudioSessionManager.shared.deactivate()
        }
        .alert("Leave tour?", isPresented: $showLeaveConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("Leave Tour", role: .destructive) {
                Task { await performLeaveTourAndGoHome() }
            }
        } message: {
            Text("You will stop listening and exit the session.")
        }
    }

    private var card: some View {
        let cardBg = Color(red: 1.0, green: 0.965, blue: 0.86)

        return ZStack {
            RoundedRectangle(cornerRadius: 22)
                .fill(cardBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 22)
                        .stroke(brandYellow, lineWidth: 3)
                )

            VStack(spacing: 0) {
                Spacer().frame(height: 18)

                Text("Tour PIN")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(.gray)

                Text(tourPin)
                    .font(.system(size: 44, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.top, 10)

                Text("You are connected to this tour. Keep this screen open\nwhile listening.")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(.gray)
                    .multilineTextAlignment(.center)
                    .padding(.top, 10)
                    .padding(.horizontal, 18)

                Divider()
                    .padding(.top, 16)
                    .padding(.horizontal, 18)

                Text("Time remaining")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(.gray)
                    .padding(.top, 16)

                Text(formatHMS(remainingSeconds))
                    .font(.system(size: 46, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.top, 10)

                Text("When time runs out, the tour will end automatically.")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(.gray)
                    .multilineTextAlignment(.center)
                    .padding(.top, 10)
                    .padding(.horizontal, 18)

                Spacer().frame(height: 18)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 360)
    }

    // MARK: - Timers

    private func startTickTimer() {
        tickTimer?.invalidate()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            // Tick locale solo per UX (tra polling e polling)
            if remainingSeconds > 0 {
                remainingSeconds -= 1
            }

            // Non chiudiamo finché non abbiamo ricevuto almeno 1 status dal backend
            if didReceiveBackendStatus, remainingSeconds <= 0 {
                hardStopBecauseEnded()
            }
        }
    }

    private func startPollTimer() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in
            Task { await fetchStatusOnce() }
        }
    }

    private func stopTimers() {
        pollTimer?.invalidate()
        pollTimer = nil
        tickTimer?.invalidate()
        tickTimer = nil
    }

    // MARK: - Backend polling

    @MainActor
    private func fetchStatusOnce() async {
        do {
            let status = try await LicenseService.shared.getSessionStatus(sessionId: sessionId)
            didReceiveBackendStatus = true

            // Backend è fonte di verità
            remainingSeconds = max(0, status.remainingSeconds)

            // Hard stop backend-driven
            if status.isActive == false || status.endedAt != nil || status.remainingSeconds <= 0 {
                hardStopBecauseEnded()
            }
        } catch {
            // se un poll fallisce non chiudiamo nulla: ritentiamo al prossimo giro
        }
    }

    @MainActor
    private func hardStopBecauseEnded() {
        stopTimers()
        isListening = false
        // ✅ Ensure audio session released when tour ends
        AudioSessionManager.shared.deactivate()
        // Se il tour finisce, torniamo a home (non solo dismiss), così non resta impigliato nello stack
        router.path = NavigationPath()
    }

    // MARK: - Leave Tour (REAL endpoint)

    @MainActor
    private func performLeaveTourAndGoHome() async {
        guard isLeaving == false else { return }
        isLeaving = true

        // Stop UX immediato
        stopTimers()
        isListening = false
        onStopListening?()

        // ✅ Release audio session immediately
        AudioSessionManager.shared.deactivate()

        // Compat: callback esterna se serve
        onLeaveTour?()

        // ✅ FIX MIGLIORE: usiamo listenerId passato dal Join (source of truth)
        let lid = listenerId.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = UserDefaults.standard.string(forKey: kMyListenerId)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let effectiveListenerId = !lid.isEmpty ? lid : fallback

        if !effectiveListenerId.isEmpty {
            do {
                _ = try await LicenseService.shared.leaveListener(listenerId: effectiveListenerId)
            } catch {
                // Anche se fallisce, UX: usciamo comunque.
            }
        }

        // Reset stack -> Home
        router.path = NavigationPath()

        // Sblocca (in caso la view resti viva un frame)
        isLeaving = false
    }

    // MARK: - Utils

    private func formatHMS(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        return String(format: "%d:%02d:%02d", h, m, sec)
    }
}

// MARK: - Pill component
private struct StatusPill: View {
    let text: String
    let dotColor: Color
    let borderColor: Color
    let textColor: Color

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(dotColor)
                .frame(width: 10, height: 10)

            Text(text)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(textColor)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Color.white)
        .overlay(
            Capsule()
                .stroke(borderColor.opacity(0.7), lineWidth: 2)
        )
        .clipShape(Capsule())
    }
}

#Preview {
    NavigationStack {
        GuestTourView(
            tourPin: "FJF7P0",
            sessionId: "SESSION_ID",
            listenerId: "LISTENER_ID",
            initialRemainingSeconds: 3 * 3600 + 59 * 60 + 26
        )
    }
}
