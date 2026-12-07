import SwiftUI

/// Safety check, stick setup, and practice. A window before you enter the dojo, then a panel
/// at your side inside it.
struct ControlPanel: View {
    var isInDojo = false

    @Environment(AppModel.self) private var model
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @AppStorage("safetyAcknowledged") private var safetyAcknowledged = false
    @AppStorage("bestScore") private var bestScore = 0
    @State private var openError: String?

    var body: some View {
        NavigationStack {
            Form {
                if safetyAcknowledged || model.isDemo {
                    dojoSection
                    stickSection
                    practiceSection
                } else {
                    SafetySection { safetyAcknowledged = true }
                }
            }
            .navigationTitle("Kendo Fruit Ninja")
        }
        .task {
            if model.isDemo, !isInDojo, !model.isDojoOpen { await toggleDojo() }
        }
        .onChange(of: model.status.phase) { _, phase in
            if phase == .finished { bestScore = max(bestScore, model.status.board.score) }
        }
    }

    // MARK: - Sections

    private var dojoSection: some View {
        Section {
            Button(model.isDojoOpen ? "Leave dojo" : "Enter dojo", systemImage: "figure.martial.arts") {
                Task { await toggleDojo() }
            }
            if let openError {
                Text(openError).foregroundStyle(.red)
            }
            if model.isDojoOpen {
                SafetyBanner(status: model.status.safety)
            }
            if model.status.handTrackingDenied {
                Label("Kendo Fruit Ninja needs hand tracking to see your stick. Turn it on in Settings > Privacy & Security > Hand Structure & Movements.",
                      systemImage: "hand.raised.slash")
                    .foregroundStyle(.red)
            }
        } footer: {
            Text("Stand in the middle of a clear space at least 2.5 m across. Use a light stick: foam, PVC or a real shinai.")
        }
    }

    private var stickSection: some View {
        @Bindable var model = model
        return Section("Your shinai") {
            if !model.status.stick.isCalibrated {
                Text("Hold any light stick and calibrate it to turn it into your shinai.")
                    .foregroundStyle(.secondary)
            }
            LabeledContent("Reach", value: reachDescription)
            if case let .calibrating(progress) = model.status.phase {
                ProgressView(value: Double(progress), total: 10) {
                    Text("Follow the steps below")
                }
                if let message = model.status.message {
                    Text(message).font(.callout)
                }
                Button("Cancel", role: .cancel) { model.stop() }
            } else {
                Button("Calibrate shinai", systemImage: "scope") { model.calibrate() }
                    .disabled(!model.isDojoOpen || model.isBusy)
            }
            Picker("Lead hand", selection: $model.leadHand) {
                ForEach(LeadHand.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            if !model.status.stick.isCalibrated {
                Slider(value: $model.manualReachCentimetres,
                       in: Double(StickModel.reachRange.lowerBound * 100)...Double(StickModel.reachRange.upperBound * 100),
                       step: 1) {
                    Text("Reach")
                } minimumValueLabel: { Text("30") } maximumValueLabel: { Text("160") }
            }
            if model.status.stick.isCalibrated {
                Toggle("Aim with both hands", isOn: $model.followBothHands)
            }
            LabeledContent("Swing prediction",
                           value: "\(Int(model.swingPredictionMilliseconds.rounded())) ms")
            Slider(value: $model.swingPredictionMilliseconds, in: 0...100, step: 5) {
                Text("Swing prediction")
            } minimumValueLabel: { Text("0") } maximumValueLabel: { Text("100") }
            Toggle("Show shinai", isOn: $model.showBlade)
        }
    }

    private var practiceSection: some View {
        Section {
            switch model.status.phase {
            case .countdown, .practice, .round:
                Button("Stop", systemImage: "stop.fill", role: .destructive) { model.stop() }
            default:
                Button("Start 60-second round", systemImage: "timer") { model.startRound() }
                    .disabled(!model.isDojoOpen || model.isBusy)
                Button("Free practice", systemImage: "infinity") { model.startPractice() }
                    .disabled(!model.isDojoOpen || model.isBusy)
            }
            ScoreGrid(status: model.status, bestScore: bestScore)
            if let message = model.status.message {
                Text(message).font(.callout).foregroundStyle(.secondary)
            }
            if model.isDojoOpen, !model.status.bladeTracked, model.status.phase != .idle {
                Label("Can't see the stick. Hold it with both hands, or calibrate for one-handed cuts.",
                      systemImage: "hand.raised.slash")
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Practice")
        } footer: {
            Text("Fruit flies at your head, wrist and chest heights. Cut each one edge-first as the white ring closes around it. Perfect timing doubles the points.")
        }
    }

    private var reachDescription: String {
        let centimetres = Int((model.status.stick.reach * 100).rounded())
        return model.status.stick.isCalibrated ? "\(centimetres) cm (calibrated)" : "\(centimetres) cm (manual)"
    }

    private func toggleDojo() async {
        if model.isDojoOpen {
            await dismissImmersiveSpace()
            return
        }
        switch await openImmersiveSpace(id: AppModel.dojoSpaceID) {
        case .opened: openError = nil
        case .userCancelled: openError = nil
        case .error: openError = "The dojo couldn't open. Close other immersive apps and try again."
        @unknown default: openError = nil
        }
    }
}

/// Shown once, before the first session.
private struct SafetySection: View {
    let onAccept: () -> Void

    var body: some View {
        Section("Before you swing") {
            Label("Clear a circle at least 2.5 m across: no people, pets, lamps or ceiling fans.", systemImage: "circle.dashed")
            Label("Use a light stick (foam, PVC or a shinai). Never a bokken or anything heavy or sharp.", systemImage: "exclamationmark.triangle")
            Label("Keep a firm grip with both hands. A ring on the floor shows your circle.", systemImage: "hand.raised")
            Button("My space is clear", systemImage: "checkmark.circle", action: onAccept)
        }
    }
}

private struct SafetyBanner: View {
    let status: SafetyStatus

    var body: some View {
        switch status {
        case .safe:
            EmptyView()
        case .nearEdge:
            Label("You're near the edge of your circle.", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        case .outside:
            Label("Step back into your circle. Fruit is paused.", systemImage: "exclamationmark.octagon")
                .foregroundStyle(.red)
        }
    }
}

private struct ScoreGrid: View {
    let status: DojoStatus
    let bestScore: Int

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
            GridRow {
                stat("Score", status.board.score)
                stat("Combo", status.board.combo)
                stat("Best combo", status.board.bestCombo)
            }
            GridRow {
                stat("Cuts", status.board.cuts)
                stat("Misses", status.board.misses)
                if case let .round(secondsLeft) = status.phase {
                    stat("Time", secondsLeft)
                } else {
                    stat("High score", bestScore)
                }
            }
        }
    }

    private func stat(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value, format: .number).font(.title2.monospacedDigit().bold())
        }
    }
}
