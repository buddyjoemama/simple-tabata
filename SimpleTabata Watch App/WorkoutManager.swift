import Foundation
import HealthKit
import WatchKit

@MainActor
final class WorkoutManager: NSObject, ObservableObject {
    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?

    @Published var isAuthorized: Bool = false

    func requestAuthorization() {
        // Request permission for workout types. Adjust if you need more data types.
        guard HKHealthStore.isHealthDataAvailable() else {
            isAuthorized = false
            return
        }

        let typesToShare: Set = [
            HKObjectType.workoutType()
        ]
        let typesToRead: Set = [
            HKObjectType.workoutType()
        ]

        healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead) { [weak self] success, _ in
            DispatchQueue.main.async {
                self?.isAuthorized = success
            }
        }
    }

    func startWorkout(activity: HKWorkoutActivityType, location: HKWorkoutSessionLocationType) {
        // Avoid starting twice
        if session != nil { return }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = activity
        configuration.locationType = location

        do {
            session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            builder = session.map { HKLiveWorkoutBuilder(healthStore: healthStore, configuration: configuration, device: .local()) }

            session?.delegate = self
            builder?.delegate = self

            let startDate = Date()
            session?.startActivity(with: startDate)
            builder?.beginCollection(withStart: startDate) { _, _ in }
        } catch {
            // If session creation fails, ensure cleanup so UI can recover
            endWorkout()
        }
    }

    func endWorkout() {
        guard let session, let builder else {
            // Nothing to end
            self.session = nil
            self.builder = nil
            return
        }
        session.end()
        builder.endCollection(withEnd: Date()) { [weak self] _, _ in
            self?.builder?.finishWorkout(completion: { _, _ in
                DispatchQueue.main.async {
                    self?.session = nil
                    self?.builder = nil
                }
            })
        }
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        // You can update UI or state here if needed
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        // Cleanup on error
        endWorkout()
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {
        // Not used here
    }

    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        // Not used here
    }
}
