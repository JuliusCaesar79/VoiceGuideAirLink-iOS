import SwiftUI

struct GuideDashboardView: View {

    @Environment(\.dismiss) private var dismiss

    // MARK: - Input
    let maxGuests: Int

    // MARK: - UI State
    @State private var isStartingTour = false
    @State private var showErrorAlert = false
    @State private var errorMessage: String = ""

    // Navigation
    @State private var goLiveTour = false

    // Session data
    @State private var sessionId: String = ""
    @State private var sessionPin: String = ""
    @State private var sessionMaxGuests: Int = 0
    @State private var sessionRemainingSecondsStart: Int = 0

    // Cache
    private let kActiveLicenseCode = "vg_active_license_code"
    private let kActiveSessionId = "vg_active_session_id"
    private let kActiveSessionExpiresAt = "vg_active_session_expires_at"
    private let kListenerIds = "vg_listener_ids" // [String] — ripulito quando parte un nuovo tour
    private let kMyListenerId = "vg_my_listener_id"
    private let kLastPin = "vg_last_pin"

    // Safety thresholds
    private let kHardStopSeconds: Int = 4 * 60 * 60 // 4h

    var body: some View {
        VStack(spacing: 0) {

            NavigationLink(
                destination: LiveTourView(
                    sessionId: sessionId,
                    pin: sessionPin,
                    maxGuests: sessionMaxGuests,
                    remainingSecondsStart: sessionRemainingSecondsStart
                ),
                isActive: $goLiveTour
            ) { EmptyView() }
            .hidden()

            // Top-left back (Android-like)
            HStack {
                Button(action: { dismiss() }) {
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
            .padding(.bottom, 24)

            Spacer()

            // Title
            Text("Guide Dashboard")
                .font(.system(size: 38, weight: .bold))
                .foregroundStyle(.black)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            // Subtitle
            Text("Check your license and start a new tour.")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(.gray)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)
                .padding(.top, 8)

            // Active License Card
            VStack(spacing: 10) {
                Text("Active License")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.gray)

                Text("Up to \(maxGuests) guests")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.black)

                Text("This is the maximum number of guests allowed for your current license.")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(.gray)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
            }
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 22)
                    .fill(Color.brandYellow.opacity(0.15))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22)
                            .stroke(Color.brandYellow, lineWidth: 3)
                    )
            )
            .padding(.horizontal, 26)
            .padding(.top, 26)

            // Start New Tour
            Button(action: { Task { await startNewTour() } }) {
                Text(isStartingTour ? "Starting…" : "Start New Tour")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .opacity(isStartingTour ? 0.65 : 1.0)
            }
            .background(Color.brandYellow)
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 6)
            .padding(.horizontal, 26)
            .padding(.top, 26)
            .disabled(isStartingTour)

            Spacer()
        }
        .background(Color.white)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .alert("Error", isPresented: $showErrorAlert) {
            Button("OK", role: .cancel) { }
        } message: { Text(errorMessage) }
    }

    // MARK: - Start Tour

    @MainActor
    private func startNewTour() async {
        let ud = UserDefaults.standard

        guard let licenseCode = ud.string(forKey: kActiveLicenseCode), !licenseCode.isEmpty else {
            errorMessage = "Missing active license code. Please activate your license again."
            showErrorAlert = true
            return
        }

        isStartingTour = true
        showErrorAlert = false
        errorMessage = ""
        defer { isStartingTour = false }

        // Per sicurezza: quando parto con un nuovo tour, azzero eventuali listener vecchi
        ud.removeObject(forKey: kListenerIds)
        ud.removeObject(forKey: kMyListenerId)
        ud.removeObject(forKey: kLastPin)

        do {
            let session = try await LicenseService.shared.startSession(
                licenseCode: licenseCode,
                maxListeners: maxGuests
            )

            // Cache session id (for end-session)
            sessionId = session.id
            ud.set(session.id, forKey: kActiveSessionId)

            // Cache expires_at (single source of truth per countdown)
            ud.set(session.expiresAt, forKey: kActiveSessionExpiresAt)

            // PIN
            sessionPin = session.pin
            ud.set(session.pin, forKey: kLastPin)

            // max guests
            sessionMaxGuests = session.maxListeners > 0 ? session.maxListeners : maxGuests

            // Countdown (robusto, clamp a 4h)
            if let expiry = parseISO8601(session.expiresAt) {
                let remaining = Int(expiry.timeIntervalSince(Date()))
                sessionRemainingSecondsStart = max(0, min(remaining, kHardStopSeconds))
            } else {
                // se parsing fallisce, LiveTourView lo ricalcola leggendo expires_at
                sessionRemainingSecondsStart = 0
            }

            goLiveTour = true

        } catch let NetworkError.httpStatus(code, body, _) {
            errorMessage = "Start session failed (\(code)). \(body ?? "")"
            showErrorAlert = true
        } catch {
            errorMessage = "Start session failed. Please try again."
            showErrorAlert = true
        }
    }

    // MARK: - ISO8601 parsing (robusto)

    private func parseISO8601(_ s: String) -> Date? {
        let s = s.trimmingCharacters(in: .whitespacesAndNewlines)

        let iso1 = ISO8601DateFormatter()
        iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso1.date(from: s) { return d }

        let iso2 = ISO8601DateFormatter()
        iso2.formatOptions = [.withInternetDateTime]
        if let d = iso2.date(from: s) { return d }

        // fallback con DateFormatter (ultimissima spiaggia)
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX"
        if let d = df.date(from: s) { return d }

        df.dateFormat = "yyyy-MM-dd'T'HH:mm:ssXXXXX"
        return df.date(from: s)
    }
}

// MARK: - Colors
private extension Color {
    static let brandYellow = Color(red: 0.992, green: 0.773, blue: 0.0)
}

#Preview {
    NavigationStack { GuideDashboardView(maxGuests: 10) }
}
