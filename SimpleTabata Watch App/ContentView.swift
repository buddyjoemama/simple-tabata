//
//  ContentView.swift
//  TimerWatch Watch App
//
//  Created by Brian Bacon on 8/5/26.
//

import SwiftUI
import WatchKit

struct ContentView: View {
    enum Step: Int {
        case run, walk, reps, summary, running, finished
    }
    
    @State private var step: Step = .run
    @State private var runMinutes = 2
    @State private var runSeconds = 0
    @State private var walkMinutes = 1
    @State private var walkSeconds = 0
    @State private var reps = 8
    
    // Timer state
    @State private var currentRep = 1
    @State private var isRun = true
    @State private var timeRemaining = 0
    @State private var timer: Timer? = nil
    @State private var isRunning = false
    
    func goBack() {
        switch step {
        case .run:
            break
        case .walk:
            step = .run
        case .reps:
            step = .walk
        case .summary:
            step = .reps
        case .running:
            // Go back to summary and stop any running timer
            reset()
        case .finished:
            // Go back to summary from finished
            step = .summary
        }
    }
    
    var body: some View {
        NavigationStack {
            VStack {
                switch step {
                case .run:
                    Text("Work Interval")
                        .font(.headline)
                    HStack {
                        Picker("Min", selection: $runMinutes) {
                            ForEach(0..<6) { Text("\($0) m") }
                        }
                        .frame(width: 60)
                        Picker("Sec", selection: $runSeconds) {
                            ForEach(0..<60) { Text("\($0) s") }
                        }
                        .frame(width: 60)
                    }
                    .labelsHidden()
                    Button("Next") { step = .walk }
                        .padding(.top)
                case .walk:
                    Text("Rest Interval")
                        .font(.headline)
                    HStack(spacing: 8) {
                        Picker("Min", selection: $walkMinutes) {
                            ForEach(0..<6) { Text("\($0) m") }
                        }
                        .frame(width: 58)
                        Picker("Sec", selection: $walkSeconds) {
                            ForEach(0..<60) { Text("\($0) s") }
                        }
                        .frame(width: 58)
                    }
                    .labelsHidden()
                    HStack(spacing: 12) {
                        Button("Back") { goBack() }
                            .buttonStyle(.bordered)
                        Button("Next") { step = .reps }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 6)
                case .reps:
                    Text("Repetitions")
                        .font(.headline)
                    Picker("Reps", selection: $reps) {
                        ForEach(1..<21) { Text("\($0)") }
                    }
                    .labelsHidden()
                    .frame(width: 80)
                    HStack(spacing: 12) {
                        Button("Back") { goBack() }
                            .buttonStyle(.bordered)
                        Button("Next") { step = .summary }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 6)
                case .summary:
                    VStack(spacing: 12) {
                        Text("Summary")
                            .font(.headline)
                        HStack {
                            Text("Run:")
                            Text(String(format: "%02d:%02d", runMinutes, runSeconds))
                        }
                        HStack {
                            Text("Walk:")
                            Text(String(format: "%02d:%02d", walkMinutes, walkSeconds))
                        }
                        Text("Reps: \(reps)")
                        HStack(spacing: 12) {
                            Button("Back") { goBack() }
                                .buttonStyle(.bordered)
                            Button("Start") { startTabata() }
                                .buttonStyle(.borderedProminent)
                                .tint(.green)
                        }
                        .padding(.top, 8)
                    }
                case .running:
                    VStack(spacing: 12) {
                        Text(isRun ? "Work" : "Rest")
                            .font(.title2)
                            .foregroundColor(isRun ? .red : .blue)
                        Text(timerString)
                            .font(.system(size: 44, design: .monospaced))
                            .frame(height: 48)
                        Text("Rep \(currentRep) of \(reps)")
                            .font(.body)
                        Button("Stop") { reset() }
                            .padding(.top)
                    }
                case .finished:
                    VStack(spacing: 12) {
                        Text("Completed!")
                            .font(.title2)
                            .foregroundColor(.green)
                        Button("Restart") { reset(full: true) }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding()
        }
    }
    
    var runTotal: Int { runMinutes * 60 + runSeconds }
    var walkTotal: Int { walkMinutes * 60 + walkSeconds }
    var timerString: String {
        String(format: "%02d:%02d", timeRemaining / 60, timeRemaining % 60)
    }
    
    func startTabata() {
        currentRep = 1
        isRun = true
        timeRemaining = runTotal
        isRunning = true
        step = .running
        playRunHaptic()
        startTimer()
    }
    
    func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            if timeRemaining > 0 {
                timeRemaining -= 1
            } else {
                timer?.invalidate()
                onStageEnd()
            }
        }
    }
    
    func onStageEnd() {
        if isRun {
            // Finished run -> walk
            isRun = false
            timeRemaining = walkTotal
            playWalkHaptic()
            startTimer()
        } else {
            // Finished walk
            if currentRep < reps {
                currentRep += 1
                isRun = true
                timeRemaining = runTotal
                playRunHaptic()
                startTimer()
            } else {
                // All done
                step = .finished
                isRunning = false
            }
        }
    }
    
    func playRunHaptic() {
        // Double tap (run) on watchOS
        WKInterfaceDevice.current().play(.directionUp)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            WKInterfaceDevice.current().play(.directionUp)
        }
    }
    
    func playWalkHaptic() {
        // Single tap (walk) on watchOS
        WKInterfaceDevice.current().play(.notification)
    }
    
    func reset(full: Bool = false) {
        timer?.invalidate()
        isRunning = false
        if full {
            step = .run
        } else {
            step = .summary
        }
    }
}

#Preview {
    ContentView()
}
