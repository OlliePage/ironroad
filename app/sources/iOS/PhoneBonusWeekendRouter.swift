import Combine

@MainActor final class PhoneBonusWeekendRouter: ObservableObject {
    static let shared = PhoneBonusWeekendRouter()
    @Published var pending = false
}
