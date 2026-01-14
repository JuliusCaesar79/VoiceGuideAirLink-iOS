import SwiftUI

struct GuideActivateLicenseView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var licenseCode: String = ""

    // UI State
    @State private var isLoading: Bool = false
    @State private var showSuccessAlert: Bool = false
    @State private var showErrorAlert: Bool = false
    @State private var showAlreadyActivatedAlert: Bool = false
    @State private var errorMessage: String = "Something went wrong."

    // Navigation
    @State private var goToDashboard: Bool = false

    // API Result data (from backend)
    @State private var activatedCode: String = ""
    @State private var remainingMinutes: Int = 0
    @State private var maxGuests: Int = 0

    // Persisted cache keys (NEW)
    private let kActiveLicenseCode = "vg_active_license_code"
    private let kActiveLicenseMaxGuests = "vg_active_license_max_guests"
    private let kActiveLicenseRemainingMinutes = "vg_active_license_remaining_minutes"

    // Persisted cache keys (LEGACY)
    private let kLegacyActiveLicenseCode = "active_license_code"
    private let kLegacyActiveLicenseMaxGuests = "active_license_max_guests"
    private let kLegacyActiveLicenseRemainingMinutes = "active_license_remaining_minutes"

    // Session cache keys (zombie protection)
    private let kActiveSessionId = "vg_active_session_id"
    private let kActiveSessionExpiresAt = "vg_active_session_expires_at"

    private var trimmedLicense: String {
        licenseCode.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {

            NavigationLink(
                destination: GuideDashboardView(maxGuests: maxGuests),
                isActive: $goToDashboard
            ) {
                EmptyView()
            }
            .hidden()

            // Top-left back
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
            .padding(.bottom, 18)

            Spacer()

            Text("Activate License")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(.black)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Text("Enter your Voice Guide AirLink license code to unlock guide mode and start your tours.")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(.gray)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)
                .padding(.top, 10)

            // TextField + Clear button
            HStack(spacing: 10) {
                TextField("License code", text: $licenseCode)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .disabled(isLoading)

                Button {
                    licenseCode = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.gray.opacity(0.65))
                }
                .buttonStyle(.plain)
                .disabled(isLoading || licenseCode.isEmpty)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(Color.brandYellow, lineWidth: 3)
            )
            .padding(.horizontal, 26)
            .padding(.top, 22)

            Button(action: {
                Task { await activateLicense() }
            }) {
                Text(isLoading ? "Activating..." : "Activate License")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .opacity(isLoading ? 0.65 : 1.0)
            }
            .background(Color.brandYellow)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .shadow(color: .black.opacity(0.15), radius: 10, x: 0, y: 6)
            .padding(.horizontal, 26)
            .padding(.top, 16)
            .disabled(isLoading || trimmedLicense.isEmpty)

            Text("After activation, this license will be ready to start a live audio session as a guide. You will then receive a PIN to share with your guests.")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(.gray)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)
                .padding(.top, 18)

            Spacer()
        }
        .background(Color.white)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)

        // SUCCESS
        .alert("License activated", isPresented: $showSuccessAlert) {
            Button("OK") { goToDashboard = true }
        } message: {
            Text("""
Code: \(activatedCode)
Remaining time: \(remainingMinutes) minutes
Max guests: \(maxGuests)
""")
        }

        // ALREADY ACTIVATED (local cache)
        .alert("License already activated", isPresented: $showAlreadyActivatedAlert) {
            Button("Go to Dashboard") { goToDashboard = true }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This license is already active on this device. You can continue from the dashboard.")
        }

        // ERROR
        .alert("Activation failed", isPresented: $showErrorAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage)
        }

        .onAppear {
            // 🔥 FORZA UX PULITA: quando entri, il campo parte vuoto SEMPRE.
            // Se esiste davvero cache valida, la ripristiniamo subito dopo.
            licenseCode = ""
            print("🟣 GuideActivateLicenseView.onAppear → forced licenseCode cleared")

            sanitizeZombieCache()
            restoreCachedLicenseIfAny()

            print("🟣 After restore → licenseCode:", licenseCode.isEmpty ? "EMPTY" : licenseCode)
        }
    }

    // MARK: - Zombie cache protection

    private func sanitizeZombieCache() {
        let ud = UserDefaults.standard
        let expiresAt = ud.string(forKey: kActiveSessionExpiresAt) ?? ""

        if isExpiredISO(expiresAt) {
            // Clear session
            ud.removeObject(forKey: kActiveSessionId)
            ud.removeObject(forKey: kActiveSessionExpiresAt)

            // Clear licenses (NEW + legacy)
            ud.removeObject(forKey: kActiveLicenseCode)
            ud.removeObject(forKey: kActiveLicenseMaxGuests)
            ud.removeObject(forKey: kActiveLicenseRemainingMinutes)

            ud.removeObject(forKey: kLegacyActiveLicenseCode)
            ud.removeObject(forKey: kLegacyActiveLicenseMaxGuests)
            ud.removeObject(forKey: kLegacyActiveLicenseRemainingMinutes)

            ud.synchronize()

            activatedCode = ""
            remainingMinutes = 0
            maxGuests = 0

            print("💣 sanitizeZombieCache → cleared session + license caches (expired)")
        }
    }

    private func isExpiredISO(_ iso: String) -> Bool {
        guard !iso.isEmpty else { return false }

        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let date =
            f.date(from: iso)
            ?? ISO8601DateFormatter().date(from: iso)

        guard let d = date else {
            return true
        }
        return d <= Date()
    }

    // MARK: - Restore cache

    private func restoreCachedLicenseIfAny() {
        let ud = UserDefaults.standard

        // Restore only if a license exists in cache (new or legacy)
        let cachedNew = ud.string(forKey: kActiveLicenseCode) ?? ""
        let cachedLegacy = ud.string(forKey: kLegacyActiveLicenseCode) ?? ""
        let cached = !cachedNew.isEmpty ? cachedNew : cachedLegacy

        guard !cached.isEmpty else {
            // keep it empty
            return
        }

        licenseCode = cached
        activatedCode = cached

        let mgNew = ud.integer(forKey: kActiveLicenseMaxGuests)
        let rmNew = ud.integer(forKey: kActiveLicenseRemainingMinutes)
        let mgLegacy = ud.integer(forKey: kLegacyActiveLicenseMaxGuests)
        let rmLegacy = ud.integer(forKey: kLegacyActiveLicenseRemainingMinutes)

        maxGuests = (mgNew > 0) ? mgNew : mgLegacy
        remainingMinutes = (rmNew > 0) ? rmNew : rmLegacy
    }

    @MainActor
    private func activateLicense() async {
        let code = trimmedLicense
        guard !code.isEmpty else { return }

        let ud = UserDefaults.standard

        // Reset alerts
        showErrorAlert = false
        showSuccessAlert = false
        showAlreadyActivatedAlert = false
        errorMessage = "Something went wrong."

        // Se già cached (NEW o legacy) non richiamiamo
        let cachedNew = ud.string(forKey: kActiveLicenseCode) ?? ""
        let cachedLegacy = ud.string(forKey: kLegacyActiveLicenseCode) ?? ""
        let cached = !cachedNew.isEmpty ? cachedNew : cachedLegacy

        if cached == code && !cached.isEmpty {
            activatedCode = cached
            showAlreadyActivatedAlert = true
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let resp = try await LicenseService.shared.activateLicense(licenseCode: code)

            guard resp.isActive else {
                errorMessage = "This license is not active."
                showErrorAlert = true
                return
            }

            activatedCode = resp.code
            remainingMinutes = resp.remainingMinutes ?? 0
            maxGuests = resp.maxGuests ?? 0

            // Activation is license-only; clear stale session to avoid mismatches
            ud.removeObject(forKey: kActiveSessionId)
            ud.removeObject(forKey: kActiveSessionExpiresAt)

            // Cache NEW + LEGACY
            ud.set(resp.code, forKey: kActiveLicenseCode)
            ud.set(maxGuests, forKey: kActiveLicenseMaxGuests)
            ud.set(remainingMinutes, forKey: kActiveLicenseRemainingMinutes)

            ud.set(resp.code, forKey: kLegacyActiveLicenseCode)
            ud.set(maxGuests, forKey: kLegacyActiveLicenseMaxGuests)
            ud.set(remainingMinutes, forKey: kLegacyActiveLicenseRemainingMinutes)

            ud.synchronize()

            showSuccessAlert = true

        } catch let NetworkError.httpStatus(status, body, url) {
            let endpoint = url?.absoluteString ?? "(unknown endpoint)"
            let detail = body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            if status == 404 || status == 400 {
                errorMessage = "Invalid license code or server rejected the request.\n\n\(detail)\n\n\(endpoint)"
            } else {
                errorMessage = "Activation failed (\(status))\n\(detail)\n\n\(endpoint)"
            }

            showErrorAlert = true

        } catch {
            errorMessage = (error as NSError).localizedDescription
            showErrorAlert = true
        }
    }
}

private extension Color {
    static let brandYellow = Color(red: 0.992, green: 0.773, blue: 0.0)
}

#Preview {
    GuideActivateLicenseView()
}
