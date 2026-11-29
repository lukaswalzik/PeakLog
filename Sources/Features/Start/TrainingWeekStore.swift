import Combine
import Foundation

final class TrainingWeekStore: ObservableObject {
    static let shared = TrainingWeekStore()
    private static let defaultsKey = "strongtracker.training_week.v1"

    @Published var plan: TrainingWeekPlan {
        didSet {
            if let data = try? JSONEncoder().encode(plan) {
                UserDefaults.standard.set(data, forKey: Self.defaultsKey)
            }
        }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode(TrainingWeekPlan.self, from: data) {
            plan = decoded
        } else {
            plan = TrainingWeekPlan()
        }
    }
}
