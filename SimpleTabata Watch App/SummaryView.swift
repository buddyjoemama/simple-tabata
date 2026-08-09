import SwiftUI
import Combine
import HealthKit // Uses the real WorkoutManager

struct WorkoutSummaryView: View {
    @ObservedObject var workoutManager: WorkoutManager
    var doneAction: () -> Void

    private var distanceMiles: Double {
        (workoutManager.lastSavedWorkout?.totalDistance?.doubleValue(for: .mile()) ?? 0)
    }

    private var durationSec: Double {
        workoutManager.lastSavedWorkout?.duration ?? 0
    }

    private var averagePaceMinPerMile: Double? {
        let miles = distanceMiles
        guard miles > 0 else { return nil }
        return durationSec / 60.0 / miles
    }

    private var fastestWorkRepPaceMinPerMile: Double? {
        let work = workoutManager.segments.filter { $0.type == .work && $0.end != nil }
        guard let fastest = work.min(by: { (a, b) in
            (a.paceSecondsPerKm ?? .infinity) < (b.paceSecondsPerKm ?? .infinity)
        }),
        let paceSecPerKm = fastest.paceSecondsPerKm,
        paceSecPerKm.isFinite else {
            return nil
        }
        let secPerMile = paceSecPerKm * 1.60934
        return secPerMile / 60.0
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("Summary")
                    .font(.title)
                    .bold()

                HStack {
                    Text("Distance:")
                    Spacer()
                    Text(String(format: "%.2f mi", distanceMiles))
                }
                HStack {
                    Text("Avg Pace:")
                    Spacer()
                    if let pace = averagePaceMinPerMile {
                        let minutes = Int(pace)
                        let seconds = Int((pace - Double(minutes)) * 60)
                        Text(String(format: "%d:%02d min/mi", minutes, seconds))
                    } else {
                        Text("–")
                    }
                }
                HStack {
                    Text("Fastest:")
                    Spacer()
                    if let fastest = fastestWorkRepPaceMinPerMile {
                        let minutes = Int(fastest)
                        let seconds = Int((fastest - Double(minutes)) * 60)
                        Text(String(format: "%d:%02d min/mi", minutes, seconds))
                    } else {
                        Text("–")
                    }
                }

                Button("Done") {
                    doneAction()
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
            }
            .padding()
        }
    }
}
#Preview {
    // Build a sample WorkoutManager with mock data for preview
    let manager = WorkoutManager()

    // Mock segments: two work reps with durations and distances
    let now = Date()
    var seg1 = WorkoutManager.Segment(type: .work, start: now.addingTimeInterval(-900))
    seg1.end = now.addingTimeInterval(-840) // 60s
    seg1.distanceMeters = 300.0

    var seg2 = WorkoutManager.Segment(type: .work, start: now.addingTimeInterval(-600))
    seg2.end = now.addingTimeInterval(-540) // 60s
    seg2.distanceMeters = 320.0

    manager.segments = [seg1, seg2]

    // Mock saved workout: 2 km in 12 minutes
    let configuration = HKWorkoutConfiguration()
    configuration.activityType = .running
    configuration.locationType = .outdoor

    let start = now.addingTimeInterval(-12 * 60)
    let end = now
    let workout = HKWorkout(activityType: .running,
                            start: start,
                            end: end,
                            workoutEvents: nil,
                            totalEnergyBurned: nil,
                            totalDistance: HKQuantity(unit: .meter(), doubleValue: 2000),
                            metadata: nil)
    manager.lastSavedWorkout = workout

    return WorkoutSummaryView(workoutManager: manager) { }
}
