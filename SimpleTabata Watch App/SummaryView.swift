import SwiftUI
import Combine

// Dummy WorkoutManager for compilation
class WorkoutManager: ObservableObject {
    @Published var distance: Double = 0.0
    @Published var averagePace: Double = 0.0
    @Published var fastestWorkRep: Double = 0.0
}

struct WorkoutSummaryView: View {
    @ObservedObject var workoutManager: WorkoutManager
    var doneAction: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text("Workout Summary")
                .font(.title)
                .bold()

            HStack {
                Text("Distance:")
                Spacer()
                Text(String(format: "%.2f km", workoutManager.distance))
            }
            HStack {
                Text("Average Pace:")
                Spacer()
                Text(String(format: "%.2f min/km", workoutManager.averagePace))
            }
            HStack {
                Text("Fastest Work Rep:")
                Spacer()
                Text(String(format: "%.2f min", workoutManager.fastestWorkRep))
            }

            Button("Done") {
                doneAction()
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(Color.blue)
            .foregroundColor(.white)
            .cornerRadius(8)
        }
        .padding()
    }
}
