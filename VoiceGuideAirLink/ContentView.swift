import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var router: AppRouter

    private let kActiveSessionId = "vg_active_session_id"

    var body: some View {
        NavigationStack(path: $router.path) {
            StartView()
                .environmentObject(router)
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {

                    case .guideActivate:
                        GuideActivateLicenseView()
                            .environmentObject(router)

                    case .guideDashboard(let maxGuests):
                        GuideDashboardView(maxGuests: maxGuests)
                            .environmentObject(router)

                    case .liveTour(let pin, let maxGuests, let remainingSecondsStart):
                        let sessionId = UserDefaults.standard.string(forKey: kActiveSessionId) ?? ""

                        LiveTourView(
                            sessionId: sessionId,
                            pin: pin,
                            maxGuests: maxGuests,
                            remainingSecondsStart: remainingSecondsStart
                        )
                        .environmentObject(router)

                    case .guestJoin:
                        GuestJoinView()
                            .environmentObject(router)
                    }
                }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppRouter())
}
