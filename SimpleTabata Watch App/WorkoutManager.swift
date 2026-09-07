import Foundation
import HealthKit
import WatchKit
import Combine

@MainActor
final class WorkoutManager: NSObject, ObservableObject {
    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    
    private var isManuallyPaused: Bool = false
    private var cumulativeDistanceAtPause: Double = 0

    private func cleanupSession(resetStateToNotStarted: Bool = false) {
        self.session = nil
        self.builder = nil
        self.isManuallyPaused = false
        self.cumulativeDistanceAtPause = 0
        if resetStateToNotStarted {
            self.sessionState = .notStarted
        }
    }

    enum SegmentType { 
        case work, rest
        var isRest: Bool { if case .rest = self { return true } else { return false } }
    }
    struct Segment: Identifiable {
        let id = UUID()
        let type: SegmentType
        let start: Date
        var end: Date?
        var distanceMeters: Double = 0
        var duration: TimeInterval { (end ?? Date()).timeIntervalSince(start) }
        var paceSecondsPerKm: Double? {
            guard type == .work, distanceMeters > 0 else { return nil }
            return duration / (distanceMeters / 1000.0)
        }
    }

    @Published var isAuthorized: Bool = false
    @Published var sessionState: HKWorkoutSessionState = .notStarted
    @Published var lastSavedWorkout: HKWorkout?
    @Published var didSaveWorkout: Bool = false
    @Published var segments: [Segment] = []
    @Published var totalWorkDistanceMeters: Double = 0

    private var cumulativeDistanceAtSegmentStart: Double = 0

    func requestAuthorization() {
        // Request permission for workout types. Adjust if you need more data types.
        guard HKHealthStore.isHealthDataAvailable() else {
            isAuthorized = false
            return
        }

        let distanceType = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning)!

        let typesToShare: Set = [
            HKObjectType.workoutType()
        ]
        let typesToRead: Set = [
            HKObjectType.workoutType(),
            distanceType
        ]

        healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead) { [weak self] success, _ in
            DispatchQueue.main.async {
                self?.isAuthorized = success
            }
        }
    }

    private func currentCumulativeDistance() -> Double {
        guard let distType = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning),
              let sum = builder?.statistics(for: distType)?.sumQuantity()?.doubleValue(for: .meter()) else { return 0 }
        return sum
    }

    func startWorkout(activity: HKWorkoutActivityType, location: HKWorkoutSessionLocationType) {
        // Avoid starting twice, but allow restart after a previous session ended
        if let existing = session {
            switch existing.state {
            case .ended, .stopped:
                // Clean up stale references and allow a fresh start
                cleanupSession()
            default:
                return
            }
        }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = activity
        configuration.locationType = location
        
        self.isManuallyPaused = false
        self.cumulativeDistanceAtPause = 0

        do {
            let workoutSession = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            let workoutBuilder = workoutSession.associatedWorkoutBuilder()

            // Set up delegates
            workoutSession.delegate = self
            workoutBuilder.delegate = self

            // Provide a data source for live metrics
            workoutBuilder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)

            // Keep strong references
            self.session = workoutSession
            self.builder = workoutBuilder

            // Initialize segment tracking
            self.segments = []
            self.cumulativeDistanceAtSegmentStart = 0
            self.totalWorkDistanceMeters = 0

            let startDate = Date()
            workoutSession.startActivity(with: startDate)
            workoutBuilder.beginCollection(withStart: startDate) { _, _ in }

        } catch {
            // If session creation fails, ensure cleanup so UI can recover
            self.sessionState = .ended
            cleanupSession(resetStateToNotStarted: true)
        }
    }

    func endWorkout() {
        guard let session, let builder else {
            // Nothing to end; ensure clean state so a new start can proceed
            cleanupSession(resetStateToNotStarted: true)
            return
        }

        // Close any open segment before ending
        if var last = segments.last, last.end == nil {
            last.end = Date()
            let current = currentCumulativeDistance()
            var delta = max(0, current - cumulativeDistanceAtSegmentStart)
            if isManuallyPaused {
                let pausedDelta = max(0, current - cumulativeDistanceAtPause)
                delta = max(0, delta - pausedDelta)
            }
            if last.type == .work {
                last.distanceMeters = delta
                totalWorkDistanceMeters += delta
            } else {
                last.distanceMeters = 0
            }
            segments.removeLast()
            segments.append(last)
        }

        // If the last recorded segment is a rest-only placeholder with no duration, drop it
        if let last = segments.last, last.type == .rest, last.duration <= 0.05 {
            segments.removeLast()
        }

        session.end()
        builder.endCollection(withEnd: Date()) { [weak self] _, _ in
            self?.builder?.finishWorkout(completion: { workout, _ in
                DispatchQueue.main.async {
                    self?.lastSavedWorkout = workout
                    self?.didSaveWorkout = (workout != nil)

                    // no-op here; segments are already computed. UI can derive fastest rep from segments.

                    self?.sessionState = .ended
                    self?.cleanupSession(resetStateToNotStarted: true)
                }
            })
        }
    }

    func pauseWorkout() {
        guard let session else { return }
        if session.state == .running {
            // Mark paused and capture distance at pause
            self.isManuallyPaused = true
            self.cumulativeDistanceAtPause = currentCumulativeDistance()
            session.pause()
        }
    }

    func resumeWorkout() {
        guard let session else { return }
        if session.state == .paused {
            // Re-anchor so distance accumulated during pause is ignored
            let current = currentCumulativeDistance()
            self.cumulativeDistanceAtSegmentStart = current
            self.isManuallyPaused = false
            self.cumulativeDistanceAtPause = 0
            session.resume()
        }
    }

    func markIntervalTransition(to nextType: SegmentType, at date: Date = Date(), isFinalCycle: Bool = false) {
        // Close current segment
        if var last = segments.last, last.end == nil {
            last.end = date
            // compute distance delta for the segment
            let current = currentCumulativeDistance()
            var delta = max(0, current - cumulativeDistanceAtSegmentStart)
            // If paused, ignore any distance that may have accumulated during pause
            if isManuallyPaused {
                let pausedDelta = max(0, current - cumulativeDistanceAtPause)
                delta = max(0, delta - pausedDelta)
            }
            if last.type == .work {
                last.distanceMeters = delta
                totalWorkDistanceMeters += delta
            } else {
                last.distanceMeters = 0
            }
            // replace last
            segments.removeLast()
            segments.append(last)
        }
        // Start next segment

        // If this is the final cycle, we don't need to create a trailing rest segment
        if isFinalCycle && nextType.isRest {
            // If we are about to enter a final rest, do not create it and ensure the session is running for proper closure
            if session?.state == .paused {
                session?.resume()
            }
            return
        }

        // Control data collection according to next segment type
        if nextType.isRest {
            // Pause the HKWorkoutSession so HealthKit does not collect distance during rest
            if session?.state == .running {
                self.isManuallyPaused = true
                self.cumulativeDistanceAtPause = currentCumulativeDistance()
                session?.pause()
            }
        } else {
            // Resume for work segments to collect distance again
            if session?.state == .paused {
                // Re-anchor so distance accumulated during rest is ignored
                let current = currentCumulativeDistance()
                self.cumulativeDistanceAtSegmentStart = current
                self.isManuallyPaused = false
                self.cumulativeDistanceAtPause = 0
                session?.resume()
            }
        }

        // Anchor the start for the new segment using the current cumulative distance
        cumulativeDistanceAtSegmentStart = currentCumulativeDistance()
        segments.append(Segment(type: nextType, start: date))
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        // Publish state changes so UI can react
        DispatchQueue.main.async {
            self.sessionState = toState
            
            if toState == .paused {
                self.isManuallyPaused = true
                self.cumulativeDistanceAtPause = self.currentCumulativeDistance()
            } else if toState == .running {
                // When the session resumes (including from system resume), re-anchor to current distance
                self.cumulativeDistanceAtSegmentStart = self.currentCumulativeDistance()
                self.isManuallyPaused = false
                self.cumulativeDistanceAtPause = 0
            }
        }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        // Cleanup on error; publish terminal state and reset so a new start can proceed
        self.sessionState = .ended
        cleanupSession(resetStateToNotStarted: true)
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

