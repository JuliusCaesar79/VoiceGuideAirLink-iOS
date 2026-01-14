import SwiftUI

struct StartView: View {
    @EnvironmentObject private var router: AppRouter

    // MARK: - Cache keys (NEW)
    private let kActiveLicenseCode = "vg_active_license_code"
    private let kActiveLicenseMaxGuests = "vg_active_license_max_guests"
    private let kActiveLicenseRemainingMinutes = "vg_active_license_remaining_minutes"

    private let kActiveSessionId = "vg_active_session_id"
    private let kActiveSessionExpiresAt = "vg_active_session_expires_at"
    private let kListenerIds = "vg_listener_ids"
    private let kMyListenerId = "vg_my_listener_id"

    // MARK: - Cache keys (LEGACY)
    private let kLegacyActiveLicenseCode = "active_license_code"
    private let kLegacyActiveLicenseMaxGuests = "active_license_max_guests"
    private let kLegacyActiveLicenseRemainingMinutes = "active_license_remaining_minutes"

    // MARK: - UI
    @State private var showResetAlert: Bool = false

    var body: some View {
        VStack(spacing: 0) {

            Spacer().frame(height: 56)

            Image("AppLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 120, height: 120)
                .padding(.bottom, 10)

            Text("Voice Guide AirLink")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.black)

            Text("Wireless audio for professional guided tours.")
                .font(.system(size: 16))
                .foregroundStyle(.gray)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)
                .padding(.top, 8)

            Spacer().frame(height: 26)

            Text("Choose your role")
                .font(.system(size: 20))
                .foregroundStyle(.gray)

            Spacer().frame(height: 18)

            // MARK: - CTA: GUIDE (router)
            Button(action: { routeGuide() }) {
                VStack(spacing: 8) {
                    Text("I am a Guide")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.black)

                    Text("Start a new tour and broadcast your voice.")
                        .font(.system(size: 15))
                        .foregroundStyle(.black.opacity(0.55))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(Color.brandYellow)
                .clipShape(RoundedRectangle(cornerRadius: 26))
                .shadow(color: .black.opacity(0.14), radius: 10, x: 0, y: 6)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 26)

            Spacer().frame(height: 16)

            // MARK: - CTA: GUEST (push di lato)
            Button {
                print("🟡 StartView → routing to GuestJoin")
                router.path.append(AppRoute.guestJoin)
            } label: {
                VStack(spacing: 8) {
                    Text("I am a Guest")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Color.brandYellow)

                    Text("Join a tour using the PIN from your guide.")
                        .font(.system(size: 15))
                        .foregroundStyle(.gray)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 26)
                        .stroke(Color.brandYellow, lineWidth: 2.5)
                )
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 26)

            Spacer()

            Text("Powered by Virgilius Labs")
                .font(.system(size: 13))
                .foregroundStyle(.gray)
                .padding(.bottom, 18)
                .onLongPressGesture(minimumDuration: 0.8) {
                    showResetAlert = true
                }
        }
        .onAppear {
            print("🟢 StartView.onAppear CALLED")
            debugDumpCache()
        }
        .alert("Reset app state?", isPresented: $showResetAlert) {
            Button("Reset", role: .destructive) {
                resetLocalState()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will clear cached license + session data on this device.")
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: - Routing (STRICT)

    private func routeGuide() {
        print("🟢 routeGuide() CALLED")

        let ud = UserDefaults.standard

        let newCode = ud.string(forKey: kActiveLicenseCode) ?? ""
        let legacyCode = ud.string(forKey: kLegacyActiveLicenseCode) ?? ""
        let sessionId = ud.string(forKey: kActiveSessionId) ?? ""
        let expiresAt = ud.string(forKey: kActiveSessionExpiresAt) ?? ""

        print("🟢 Cached NEW licenseCode:", newCode.isEmpty ? "nil" : newCode)
        print("🟢 Cached LEGACY licenseCode:", legacyCode.isEmpty ? "nil" : legacyCode)
        print("🟢 Cached sessionId:", sessionId.isEmpty ? "nil" : sessionId)
        print("🟢 Cached expiresAt:", expiresAt.isEmpty ? "nil" : expiresAt)

        // RULE 1: session scaduta → pulizia totale
        if isExpiredISO(expiresAt) {
            print("💣 EXPIRED session → clearing license + session")
            clearSessionCache(ud)
            clearLicenseCache(ud)
            ud.synchronize()
        }

        // RULE 2: senza sessionId → MAI dashboard
        let freshSessionId = ud.string(forKey: kActiveSessionId) ?? ""
        if freshSessionId.isEmpty {
            if !newCode.isEmpty || !legacyCode.isEmpty {
                print("💣 License without session → clearing license cache")
                clearLicenseCache(ud)
                ud.synchronize()
            }

            print("🟢 Routing to ACTIVATE LICENSE")
            router.path.append(AppRoute.guideActivate)
            return
        }

        // Solo con sessionId valido
        print("🔴 Routing to DASHBOARD (active session)")
        router.path.append(
            AppRoute.guideDashboard(maxGuests: cachedMaxGuests())
        )
    }

    private func cachedMaxGuests() -> Int {
        let v = UserDefaults.standard.integer(forKey: kActiveLicenseMaxGuests)
        if v > 0 { return v }

        let legacy = UserDefaults.standard.integer(forKey: kLegacyActiveLicenseMaxGuests)
        return legacy > 0 ? legacy : 10
    }

    // MARK: - Cache helpers

    private func clearSessionCache(_ ud: UserDefaults) {
        ud.removeObject(forKey: kActiveSessionId)
        ud.removeObject(forKey: kActiveSessionExpiresAt)
    }

    private func clearLicenseCache(_ ud: UserDefaults) {
        ud.removeObject(forKey: kActiveLicenseCode)
        ud.removeObject(forKey: kActiveLicenseMaxGuests)
        ud.removeObject(forKey: kActiveLicenseRemainingMinutes)

        ud.removeObject(forKey: kLegacyActiveLicenseCode)
        ud.removeObject(forKey: kLegacyActiveLicenseMaxGuests)
        ud.removeObject(forKey: kLegacyActiveLicenseRemainingMinutes)
    }

    private func clearGuestCache(_ ud: UserDefaults) {
        ud.removeObject(forKey: kListenerIds)
        ud.removeObject(forKey: kMyListenerId)
    }

    // MARK: - Expiration

    private func isExpiredISO(_ iso: String) -> Bool {
        guard !iso.isEmpty else { return false }

        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let date = f.date(from: iso)
            ?? ISO8601DateFormatter().date(from: iso)

        guard let d = date else { return true }
        return d <= Date()
    }

    // MARK: - Debug

    private func debugDumpCache() {
        let ud = UserDefaults.standard
        print("🧨 DEBUG CACHE DUMP")
        print(" - NEW licenseCode:", ud.string(forKey: kActiveLicenseCode) ?? "nil")
        print(" - LEGACY licenseCode:", ud.string(forKey: kLegacyActiveLicenseCode) ?? "nil")
        print(" - sessionId:", ud.string(forKey: kActiveSessionId) ?? "nil")
        print(" - expiresAt:", ud.string(forKey: kActiveSessionExpiresAt) ?? "nil")
        print("🧨 END CACHE DUMP")
    }

    // MARK: - Manual reset

    private func resetLocalState() {
        print("💣 MANUAL RESET CALLED")

        let ud = UserDefaults.standard
        clearLicenseCache(ud)
        clearSessionCache(ud)
        clearGuestCache(ud)
        ud.synchronize()

        router.path = NavigationPath()
        router.path.append(AppRoute.guideActivate)
    }
}

private extension Color {
    static let brandYellow = Color(red: 0.992, green: 0.773, blue: 0.0)
}

#Preview {
    NavigationStack {
        StartView()
            .environmentObject(AppRouter())
    }
}
