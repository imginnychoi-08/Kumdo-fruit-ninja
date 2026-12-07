import SwiftUI

/// Level, start buttons and the running score.
struct PlayBoard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        SignBoard(title: "Practice", symbol: "figure.fencing") {
            Picker("Level", selection: $model.level) {
                ForEach(Level.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(model.isBusy)
            if model.level.usesSides {
                Label("Fruit comes from your left, middle and right. Clear room to both sides before you start.",
                      systemImage: "arrow.left.and.right")
                    .foregroundStyle(.orange)
            }
            switch model.status.phase {
            case .countdown, .practice, .round:
                Button("Stop", systemImage: "stop.fill") { model.stop() }
                    .buttonStyle(ChunkyButtonStyle(color: SkyStyle.back))
            default:
                Button("START 60-SECOND ROUND", systemImage: "timer") { model.startRound() }
                    .buttonStyle(ChunkyButtonStyle(color: SkyStyle.go))
                    .disabled(!model.isDojoOpen || model.isBusy)
                Button("Free practice", systemImage: "infinity") { model.startPractice() }
                    .buttonStyle(ChunkyButtonStyle())
                    .disabled(!model.isDojoOpen || model.isBusy)
            }
            ScoreGrid(status: model.status, bestScore: model.bestScore)
            if let message = model.status.message, !model.isCalibrating {
                Text(message).font(.callout).foregroundStyle(.secondary)
            }
            if model.isDojoOpen, !model.status.bladeTracked, model.status.phase != .idle {
                Label("Can't see the stick. Hold it with both hands, or calibrate for one-handed cuts.",
                      systemImage: "hand.raised.slash")
                    .foregroundStyle(.orange)
            }
            Text("Cut each fruit edge-first as the white ring closes. Perfect timing doubles the points. Hitting a bomb (red ring) costs \(ScoreBoard.bombPenalty) points.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Toggle("Sky island backdrop", isOn: $model.showBackdrop)
        }
    }
}

/// Calibration and how the shinai behaves.
struct ShinaiBoard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        SignBoard(title: "Your shinai", symbol: "scope") {
            if !model.status.stick.isCalibrated {
                Text("Hold any light stick and calibrate it to turn it into your shinai.")
                    .foregroundStyle(.secondary)
            }
            LabeledContent("Reach", value: reachDescription)
            calibrationSteps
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
            if model.status.stick.isCalibrated, !model.isBusy {
                Button("Adjust angle", systemImage: "hand.draw") { model.adjustAngle() }
                    .buttonStyle(ChunkyButtonStyle())
                    .disabled(!model.isDojoOpen)
                Button("Match dots", systemImage: "circle.grid.cross") { model.matchDots() }
                    .buttonStyle(ChunkyButtonStyle())
                    .disabled(!model.isDojoOpen)
            }
            LabeledContent("Swing prediction",
                           value: "\(Int(model.swingPredictionMilliseconds.rounded())) ms")
            Slider(value: $model.swingPredictionMilliseconds, in: 0...100, step: 5) {
                Text("Swing prediction")
            } minimumValueLabel: { Text("0") } maximumValueLabel: { Text("100") }
            Toggle("Show shinai", isOn: $model.showBlade)
        }
    }

    @ViewBuilder private var calibrationSteps: some View {
        switch model.status.phase {
        case let .calibrating(progress):
            ProgressView(value: Double(progress), total: 10) { Text("Follow the steps below") }
            instructions
            Button("Cancel") { model.stop() }
                .buttonStyle(ChunkyButtonStyle(color: SkyStyle.back))
        case .adjusting:
            instructions
            Button("Next: match the dots", systemImage: "arrow.right") { model.matchDots() }
                .buttonStyle(ChunkyButtonStyle(color: SkyStyle.go))
            Button("Done, skip dots", systemImage: "checkmark") { model.finishCalibration() }
                .buttonStyle(ChunkyButtonStyle())
            Button("Start over", systemImage: "arrow.counterclockwise") { model.calibrate() }
                .buttonStyle(ChunkyButtonStyle(color: SkyStyle.back))
        case let .matching(progress):
            ProgressView(value: Double(progress), total: 10) { Text("Match the dots") }
            instructions
            Button("Skip dots", systemImage: "forward") { model.finishCalibration() }
                .buttonStyle(ChunkyButtonStyle())
        default:
            Button("Calibrate shinai", systemImage: "scope") { model.calibrate() }
                .buttonStyle(ChunkyButtonStyle())
                .disabled(!model.isDojoOpen || model.isBusy)
        }
    }

    @ViewBuilder private var instructions: some View {
        if let message = model.status.message {
            Text(message).font(.callout)
        }
    }

    private var reachDescription: String {
        let centimetres = Int((model.status.stick.reach * 100).rounded())
        return model.status.stick.isCalibrated ? "\(centimetres) cm (calibrated)" : "\(centimetres) cm (manual)"
    }
}

/// Best round score on each level, as hanging name plates.
struct LeaderBoard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SignBoard(title: "Best scores", symbol: "trophy") {
            plate(.impossible, color: SkyStyle.impossible)
            plate(.master, color: SkyStyle.gold)
            plate(.medium, color: SkyStyle.silver)
            plate(.easy, color: SkyStyle.bronze)
        }
    }

    private func plate(_ level: Level, color: Color) -> some View {
        HStack {
            Text(level.title.uppercased())
            Spacer()
            Text(model.bestScores[level] ?? 0, format: .number).monospacedDigit()
        }
        .font(.title3.weight(.bold))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(color, in: RoundedRectangle(cornerRadius: 8))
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
                stat("Bombs hit", status.board.bombs)
            }
            GridRow {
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
