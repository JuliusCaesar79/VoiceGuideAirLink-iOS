import SwiftUI

struct GuestJoinView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var pinCode: String = ""

    // UI state
    @State private var isJoining: Bool = false
    @State private var showErrorAlert: Bool = false
    @State private var errorMessage: String = "Something went wrong."

    // Joined data
    @State private var joinedListenerId: String = ""
    @State private var joinedSessionId: String = ""
    @State private var joinedRemainingSeconds: Int = 0
    @State private var joinedPin: String = ""

    // Navigation
    @State private var goToGuestTour: Bool = false

    // Cache keys
    private let kListenerIds = "vg_listener_ids"          // [String] (legacy/local)
    private let kMyListenerId = "vg_my_listener_id"       // String (ultimo guest su questo device)
    private let kLastPin = "vg_last_pin"                  // ultimo PIN inserito (lo dismettiamo)

    private var trimmedPin: String {
        pinCode
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
    }

    private var canJoin: Bool {
        !trimmedPin.isEmpty && trimmedPin.count >= 4 && !isJoining
    }

    var body: some View {
        VStack(spacing: 0) {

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

            // Title
            Text("Enter Tour PIN")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(.black)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            // Subtitle
            Text("Type the PIN code you received from your guide to join the tour.")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(.gray)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)
                .padding(.top, 10)

            // Input PIN
            TextField("e.g. 006BT9", text: $pinCode)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled(true)
                .keyboardType(.asciiCapable)
                .submitLabel(.go)
                .onSubmit {
                    if canJoin { Task { await joinTour() } }
                }
                .disabled(isJoining)
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(Color.brandYellow, lineWidth: 3)
                )
                .padding(.horizontal, 26)
                .padding(.top, 22)

            // Helper text
            Text("Don't have a PIN? Ask your tour guide.")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(.gray)
                .padding(.top, 10)

            // Join Tour button
            Button(action: { Task { await joinTour() } }) {
                HStack(spacing: 10) {
                    if isJoining {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .black))
                    }
                    Text(isJoining ? "Joining..." : "Join Tour")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(canJoin ? .black : .gray)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                }
            }
            .background(canJoin ? Color.brandYellow : Color.gray.opacity(0.15))
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .padding(.horizontal, 26)
            .padding(.top, 24)
            .disabled(!canJoin)

            Spacer()
        }
        .background(Color.white)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)

        // ✅ Android-like: ogni volta che arrivo qui, campo vuoto
        .onAppear {
            pinCode = ""
            joinedPin = ""
            joinedListenerId = ""
            joinedSessionId = ""
            joinedRemainingSeconds = 0

            // Se in passato avevamo salvato un pin, lo cancelliamo:
            UserDefaults.standard.removeObject(forKey: kLastPin)
        }

        .navigationDestination(isPresented: $goToGuestTour) {
            // ✅ FIX MIGLIORE: passiamo listenerId direttamente al GuestTourView
            GuestTourView(
                tourPin: joinedPin.isEmpty ? trimmedPin : joinedPin,
                sessionId: joinedSessionId,
                listenerId: joinedListenerId,
                initialRemainingSeconds: joinedRemainingSeconds,
                onStartListening: {
                    // Per ora UX-only: qui agganceremo Agora start (fase successiva)
                },
                onStopListening: {
                    // Per ora UX-only: qui agganceremo Agora stop (fase successiva)
                },
                onLeaveTour: {
                    // Compat: non serve più per la navigazione (ora fa reset a Home da GuestTourView),
                    // ma lo lasciamo per eventuali hook futuri.
                    goToGuestTour = false
                }
            )
        }

        .alert("Join failed", isPresented: $showErrorAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage)
        }
    }

    // MARK: - Join API

    @MainActor
    private func joinTour() async {
        let pin = trimmedPin
        guard !pin.isEmpty else { return }

        isJoining = true
        showErrorAlert = false
        errorMessage = "Something went wrong."
        defer { isJoining = false }

        do {
            // 1) Join (POST /api/join-pin?pin=XXXX&display_name=YYY)
            let resp = try await LicenseService.shared.joinPin(pin: pin, displayName: nil)

            joinedPin = pin
            joinedSessionId = resp.sessionId

            // ✅ FIX: listenerId DEVE esserci, altrimenti non potremo fare leave reale
            let listenerTrim = resp.listenerId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !listenerTrim.isEmpty else {
                errorMessage = "Join succeeded but listener_id is empty.\nThe backend response did not include a valid listener_id, so Leave Tour cannot decrement guests.\n\nTry again or check /api/join-pin response format."
                showErrorAlert = true
                return
            }
            joinedListenerId = listenerTrim

            // ✅ NON salviamo più il PIN (Android-like)
            // UserDefaults.standard.set(pin, forKey: kLastPin)

            // Cache listener id
            cacheListenerId(listenerTrim)

            // 2) Fetch status (GET /api/sessions/{session_id}/status) -> remainingSeconds
            let status = try await LicenseService.shared.getSessionStatus(sessionId: resp.sessionId)
            joinedRemainingSeconds = status.remainingSeconds

            // 3) Navigate
            goToGuestTour = true

        } catch let LicenseServiceError.httpError(statusCode, body, url) {
            errorMessage = "HTTP \(statusCode)\n\(body)\n\n\(url ?? "(unknown endpoint)")"
            showErrorAlert = true
        } catch let LicenseServiceError.decodingFailed(statusCode, body, url, underlying) {
            errorMessage = "DECODING_FAILED (HTTP \(statusCode))\n\(underlying.localizedDescription)\n\n\(body)\n\n\(url ?? "(unknown endpoint)")"
            showErrorAlert = true
        } catch {
            errorMessage = (error as NSError).localizedDescription
            showErrorAlert = true
        }
    }

    private func cacheListenerId(_ id: String) {
        let ud = UserDefaults.standard

        // Sempre aggiorno l’ultimo listener su questo device
        ud.set(id, forKey: kMyListenerId)

        // Array legacy: evitiamo crescita infinita (teniamo max 50)
        var ids = ud.stringArray(forKey: kListenerIds) ?? []
        if !ids.contains(id) {
            ids.append(id)
            if ids.count > 50 {
                ids = Array(ids.suffix(50))
            }
            ud.set(ids, forKey: kListenerIds)
        }

        ud.synchronize()
    }
}

private extension Color {
    static let brandYellow = Color(red: 0.992, green: 0.773, blue: 0.0) // ~ #FDC500
}

#Preview {
    NavigationStack {
        GuestJoinView()
    }
}
