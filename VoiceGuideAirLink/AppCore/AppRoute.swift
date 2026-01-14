import Foundation

enum AppRoute: Hashable {
    case guideActivate
    case guideDashboard(maxGuests: Int)
    case liveTour(pin: String, maxGuests: Int, remainingSecondsStart: Int)
    case guestJoin
}
