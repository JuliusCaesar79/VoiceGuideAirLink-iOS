import SwiftUI
import Combine

struct LiveTourView: View {
    @EnvironmentObject private var router: AppRouter
    @Environment(\.scenePhase) private var scenePhase

    // Input
    let sessionId: String
    let pin: String
    let maxGuests: Int
    let remainingSecondsStart: Int

    // UI state
    @State private var guestsCount: Int = 0
    @State private var isOnAir: Bool = false
    @State private var remainingSeconds: Int = 0
    @State private var isEnding: Bool = false

    // Alerts
    @State private var showTourStartedAlert: Bool = true
    @State private var showEndConfirm: Bool = false
    @State private var showSessionEndedAlert: Bool = false
    @State private var showErrorAlert: Bool = false
    @State private var errorMessage: String = ""

    // Session lifecycle
    @State private var didEndSession: Bool = false

    // Timers
    private let countdownTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let pollingTimer   = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    // Cache keys
    private let kActiveSessionExpiresAt = "vg_active_session_expires_at"
    private let kActiveSessionId = "vg_active_session_id"

    // Safety thresholds
    private let kHardStopSeconds: Int = 4 * 60 * 60 // 4h max UI

    var body: some View {
        VStack(spacing: 0) {

            // Top-left back (safe: asks End Tour)
            HStack {
                Button(action: { showEndConfirm = true }) {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.left")
                        Text("Back to Home")
                    }
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(.black)
                }
                .padding(.leading, 18)
                .padding(.top, 14)

                Spacer()
            }
            .padding(.bottom, 14)

            Spacer().frame(height: 6)

            Text("Live Tour")
                .font(.system(size: 42, weight: .bold))
                .foregroundStyle(.black)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Text("Start real-time audio for your group.")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(.gray)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)
                .padding(.top, 8)

            statusPill
                .padding(.top, 16)

            infoCard
                .padding(.horizontal, 22)
                .padding(.top, 18)

            Spacer()

            VStack(spacing: 14) {
                if isOnAir {
                    Button(action: {
                        isOnAir = false
                        // (Agora stop verrà collegato dopo)
                    }) {
                        Text("Stop Broadcasting")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                    }
                    .background(Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24)
                            .stroke(Color.black, lineWidth: 2.5)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .padding(.horizontal, 22)

                } else {
                    Button(action: {
                        isOnAir = true
                        // (Agora start verrà collegato dopo)
                    }) {
                        Text("Start Broadcasting")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                    }
                    .background(Color.brandYellow)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .shadow(color: .black.opacity(0.14), radius: 10, x: 0, y: 6)
                    .padding(.horizontal, 22)
                }

                Button(action: { showEndConfirm = true }) {
                    HStack(spacing: 10) {
                        if isEnding {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        }
                        Text(isEnding ? "Ending..." : "End Tour")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                }
                .disabled(isEnding)
                .background(Color.endRed.opacity(isEnding ? 0.75 : 1.0))
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .padding(.horizontal, 22)
            }
            .padding(.bottom, 24)
        }
        .background(Color.white)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)

        .onAppear {
            // ✅ Background audio base for Guide (mic + speaker)
            AudioSessionManager.shared.configureForPlayAndRecord()

            // Bootstrap UI (fallback) + immediate backend sync
            bootstrapCountdownFallback()
            UserDefaults.standard.set(sessionId, forKey: kActiveSessionId)

            // ✅ IMPORTANT: non fare hardStop qui basandoti sul fallback.
            // Aspetta sempre la prima sync reale dal backend.
            Task {
                await pollSessionStatusOnce()
            }
        }

        .onDisappear {
            // ✅ Release audio resources when leaving the view
            AudioSessionManager.shared.deactivate()
        }

        // Foreground: re-sync immediato da backend
        .onChange(of: scenePhase) { phase in
            guard !didEndSession else { return }
            if phase == .active {
                Task { await pollSessionStatusOnce() }
            }
        }

        // UI countdown tick (estetico): la verità viene sempre dal backend
        .onReceive(countdownTimer) { _ in
            guard !didEndSession else { return }
            guard remainingSeconds > 0 else { return }

            remainingSeconds -= 1

            if remainingSeconds == 0 {
                // non decidiamo qui: chiediamo subito conferma backend
                Task { await pollSessionStatusOnce() }
            }
        }

        // Polling backend: fonte di verità per countdown + guest count + is_active
        .onReceive(pollingTimer) { _ in
            guard !didEndSession else { return }
            Task { await pollSessionStatusOnce() }
        }

        .alert("Tour started", isPresented: $showTourStartedAlert) {
            Button("OK") { }
        } message: {
            Text("""
Session started successfully.
PIN: \(pin)
Max guests: \(maxGuests)
""")
        }

        .alert("End tour?", isPresented: $showEndConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("End Tour", role: .destructive) {
                Task { await endTour() }
            }
        } message: {
            Text("This will close the live session for everyone.")
        }

        .alert("Error", isPresented: $showErrorAlert) {
            Button("OK") { }
        } message: { Text(errorMessage) }

        .alert("Session ended", isPresented: $showSessionEndedAlert) {
            Button("OK") { router.goHome() }
        } message: {
            Text("Your tour session has expired or was closed.")
        }
    }

    // MARK: - UI pieces

    private var statusPill: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isOnAir ? Color.onAirGreen : Color.gray.opacity(0.55))
                .frame(width: 10, height: 10)

            Text(isOnAir ? "ON AIR" : "READY")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(isOnAir ? Color.onAirGreen : Color.gray)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Color.white)
        .overlay(
            Capsule().stroke(isOnAir ? Color.onAirGreen : Color.gray.opacity(0.55), lineWidth: 2)
        )
        .clipShape(Capsule())
    }

    private var infoCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(spacing: 8) {
                    Text("Tour PIN")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(.black.opacity(0.65))

                    Text(pin)
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(.black)

                    Text("Share this PIN with your\nguests.")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(.gray)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)

                Divider().frame(width: 1).background(Color.black.opacity(0.15))

                VStack(spacing: 8) {
                    Text("Guests")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(.black.opacity(0.65))

                    Text("\(guestsCount) / \(maxGuests)")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.black)

                    Text("Maximum allowed by\nyour license.")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(.gray)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            }

            Divider().frame(height: 1).background(Color.black.opacity(0.15))

            VStack(spacing: 10) {
                Text("Countdown")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.black.opacity(0.65))
                    .padding(.top, 16)

                Text(formatTime(remainingSeconds))
                    .font(.system(size: 46, weight: .bold))
                    .foregroundStyle(.black)

                Text("Time remaining for this session.")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(.gray)
                    .padding(.bottom, 18)
            }
        }
        .background(Color.cardBeige)
        .overlay(
            RoundedRectangle(cornerRadius: 26)
                .stroke(Color.brandYellow, lineWidth: 3)
        )
        .clipShape(RoundedRectangle(cornerRadius: 26))
    }

    // MARK: - Bootstrap (fallback only)

    private func bootstrapCountdownFallback() {
        // 1) Prefer input
        if remainingSecondsStart > 0 {
            remainingSeconds = max(0, min(remainingSecondsStart, kHardStopSeconds))
            return
        }

        // 2) Otherwise fallback using cached expires_at
        let expires = UserDefaults.standard.string(forKey: kActiveSessionExpiresAt) ?? ""
        if let expiry = parseISO8601(expires) {
            let remaining = Int(expiry.timeIntervalSince(Date()))
            remainingSeconds = max(0, min(remaining, kHardStopSeconds))
        } else {
            remainingSeconds = 0
        }
    }

    // MARK: - Polling Session Status (✅ REAL)

    @MainActor
    private func pollSessionStatusOnce() async {
        do {
            let status = try await LicenseService.shared.getSessionStatus(sessionId: sessionId)

            // Guests count (real)
            guestsCount = max(0, status.currentListeners)

            // Countdown (real)
            remainingSeconds = max(0, min(status.remainingSeconds, kHardStopSeconds))

            // Keep cache aligned (optional robustness)
            UserDefaults.standard.set(status.expiresAt, forKey: kActiveSessionExpiresAt)

            // Hard stop conditions (real)
            if status.isActive == false || status.endedAt != nil || remainingSeconds <= 0 {
                await hardStop()
                return
            }

        } catch {
            // errore rete temporaneo -> NON chiudiamo.
            // Continuiamo col countdown UI e riproviamo al prossimo polling.
        }
    }

    // MARK: - End Session (manual)

    @MainActor
    private func endTour() async {
        guard !isEnding else { return }
        isEnding = true
        defer { isEnding = false }

        isOnAir = false

        // ✅ Release audio immediately (we are ending)
        AudioSessionManager.shared.deactivate()

        do {
            try await LicenseService.shared.endSession(sessionId: sessionId)
            await hardStop()

        } catch let NetworkError.httpStatus(code, body, _) {
            errorMessage = "End session failed (\(code)). \(body ?? "")"
            showErrorAlert = true
            await hardStop()

        } catch {
            errorMessage = "End session failed. Please try again."
            showErrorAlert = true
            await hardStop()
        }
    }

    // MARK: - Hard Stop

    @MainActor
    private func hardStop() async {
        guard !didEndSession else { return }
        didEndSession = true

        isOnAir = false

        // ✅ Ensure audio session released
        AudioSessionManager.shared.deactivate()

        clearAllTourCache()
        showSessionEndedAlert = true
    }

    private func clearAllTourCache() {
        let ud = UserDefaults.standard
        let keys = [
            "vg_active_license_code",
            "vg_active_license_max_guests",
            "vg_active_license_remaining_minutes",
            "vg_active_session_id",
            "vg_active_session_expires_at",
            "vg_listener_ids",
            "vg_my_listener_id",
            "vg_last_pin"
        ]
        keys.forEach { ud.removeObject(forKey: $0) }
        ud.synchronize()

        ud.removeObject(forKey: kActiveSessionId)
    }

    // MARK: - ISO8601 (fallback)

    private func parseISO8601(_ s: String) -> Date? {
        let s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }

        let iso1 = ISO8601DateFormatter()
        iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso1.date(from: s) { return d }

        let iso2 = ISO8601DateFormatter()
        iso2.formatOptions = [.withInternetDateTime]
        if let d = iso2.date(from: s) { return d }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX"
        if let d = df.date(from: s) { return d }

        df.dateFormat = "yyyy-MM-dd'T'HH:mm:ssXXXXX"
        return df.date(from: s)
    }

    // MARK: - Utilities

    private func formatTime(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let r = s % 60
        return String(format: "%d:%02d:%02d", h, m, r)
    }
}

private extension Color {
    static let brandYellow = Color(red: 0.992, green: 0.773, blue: 0.0)
    static let cardBeige  = Color(red: 0.985, green: 0.955, blue: 0.875)
    static let endRed     = Color(red: 0.85, green: 0.15, blue: 0.15)
    static let onAirGreen = Color(red: 0.12, green: 0.65, blue: 0.30)
}

#Preview {
    NavigationStack {
        LiveTourView(
            sessionId: "539fcf31-b19b-4f61-be02-ad133cf7a5c5",
            pin: "J9PMKL",
            maxGuests: 10,
            remainingSecondsStart: 0
        )
        .environmentObject(AppRouter())
    }
}
