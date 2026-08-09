//
//  ContentView.swift
//  TimerWatch Watch App
//
//  Created by Brian Bacon on 8/5/26.
//

import SwiftUI
import WatchKit
import HealthKit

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
    @State private var stageEnd = Date()
    @StateObject private var workoutManager = WorkoutManager()
    @State private var shouldStartFirstInterval = false
    
    private var isPreview: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        #else
        return false
        #endif
    }
    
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
                        ForEach(1..<21, id: \.self) { value in
                            Text("\(value)").tag(value)
                        }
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
                            Button("Start") {
                                shouldStartFirstInterval = true
                                // Reset local interval/timer state so repeated Stop/Start cycles initialize cleanly
                                currentRep = 1
                                isRun = true
                                isRunning = false
                                timeRemaining = 0
                                stageEnd = Date()
                                timer?.invalidate()
                                timer = nil

                                if !isPreview {
                                    workoutManager.startWorkout(activity: HKWorkoutActivityType.running, location: HKWorkoutSessionLocationType.outdoor)
                                } else {
                                    // In previews, start immediately
                                    startTabata()
                                    shouldStartFirstInterval = false
                                }

                                // Fallback: if the HK session doesn't report .running soon, start intervals anyway
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                                    if shouldStartFirstInterval && workoutManager.sessionState != .running {
                                        startTabata()
                                        shouldStartFirstInterval = false
                                    }
                                }
                            }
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
                        HStack(spacing: 12) {
                            if workoutManager.sessionState == .running {
                                Button("Pause") {
                                    // Pause HealthKit session and local timer
                                    workoutManager.pauseWorkout()
                                    timer?.invalidate()
                                }
                                .buttonStyle(.bordered)
                            } else if workoutManager.sessionState == .paused {
                                Button("Resume") {
                                    // Resume HealthKit session; onChange will adjust stageEnd and start the timer.
                                    workoutManager.resumeWorkout()
                                }
                                .buttonStyle(.bordered)
                            }

                            Button("Stop") { reset() }
                                .buttonStyle(.borderedProminent)
                        }
                        .padding(.top)
                    }
                case .finished:
                    WorkoutSummaryView(workoutManager: workoutManager) {
                        reset(full: true)
                    }
                }
            }
            .padding()
            .onChange(of: workoutManager.sessionState) { _, newValue in
                switch newValue {
                case .paused:
                    // Freeze the countdown exactly where it is.
                    timer?.invalidate()
                    // Keep timeRemaining as-is while paused.
                case .running:
                    if shouldStartFirstInterval {
                        // Start the first interval only once the HK session is running.
                        startTabata()
                        shouldStartFirstInterval = false
                        return
                    }
                    // When resuming, re-anchor stageEnd to now + remaining and restart the timer.
                    stageEnd = Date().addingTimeInterval(TimeInterval(timeRemaining))
                    startTimer()
                default:
                    break
                }
            }
            .onAppear {
                if !isPreview {
                    workoutManager.requestAuthorization()
                }
            }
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
        if !isPreview { workoutManager.markIntervalTransition(to: .work, at: Date()) }
        stageEnd = Date().addingTimeInterval(TimeInterval(runTotal))
        timeRemaining = max(0, Int(stageEnd.timeIntervalSinceNow))
        isRunning = true
        step = .running
        playRunHaptic()
        startTimer()
    }
    
    func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            let remaining = max(0, Int(stageEnd.timeIntervalSinceNow))
            if remaining != timeRemaining { timeRemaining = remaining }
            if remaining <= 0 {
                timer?.invalidate()
                onStageEnd()
            }
        }
    }
    
    func onStageEnd() {
        if isRun {
            // Finished run -> walk
            isRun = false
            if !isPreview { workoutManager.markIntervalTransition(to: .rest, at: Date()) }
            stageEnd = Date().addingTimeInterval(TimeInterval(walkTotal))
            timeRemaining = max(0, Int(stageEnd.timeIntervalSinceNow))
            playWalkHaptic()
            startTimer()
        } else {
            // Finished walk
            if currentRep < reps {
                currentRep += 1
                isRun = true
                if !isPreview { workoutManager.markIntervalTransition(to: .work, at: Date()) }
                stageEnd = Date().addingTimeInterval(TimeInterval(runTotal))
                timeRemaining = max(0, Int(stageEnd.timeIntervalSinceNow))
                playRunHaptic()
                startTimer()
            } else {
                // All done
                if !isPreview {
                    // Ensure any final work segment is closed before ending so the last rep is counted.
                    if isRun {
                        workoutManager.markIntervalTransition(to: .rest, at: Date())
                    }
                    workoutManager.endWorkout()
                }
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
        timer = nil
        if !isPreview {
            workoutManager.endWorkout()
        }
        // Fully reset interval/timer state so a new session can start cleanly
        isRunning = false
        shouldStartFirstInterval = false
        currentRep = 1
        isRun = true
        timeRemaining = 0
        stageEnd = Date()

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

