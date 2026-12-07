import Foundation
import Observation

/// Shared state between the control window and the immersive dojo.
@MainActor
@Observable
final class AppModel {
    static let dojoSpaceID = "Dojo"
    static let controlWindowID = "Controls"

    /// Launch argument for simulator runs: a scripted swing replaces hand tracking.
    let isDemo = ProcessInfo.processInfo.arguments.contains("-demo")
    let scene: DojoScene
    let tracker = StickTracker()

    var isDojoOpen = false
    private(set) var status = DojoStatus()

    var leadHand: LeadHand = .right {
        didSet { scene.leadHand = leadHand }
    }
    var level = Level.medium {
        didSet { scene.level = level }
    }
    var showBlade = true {
        didSet { scene.showBlade = showBlade }
    }
    var showBackdrop = true {
        didSet { scene.showBackdrop = showBackdrop }
    }
    /// Best round score for each level.
    private(set) var bestScores = AppModel.savedBestScores()
    private(set) var isNewBest = false
    /// How far ahead the hands are predicted, in milliseconds.
    var swingPredictionMilliseconds = StickTracker.defaultLookahead * 1000 {
        didSet { tracker.predictionLookahead = swingPredictionMilliseconds / 1000 }
    }
    /// Lead-hand-to-tip distance in centimetres, used until the stick is calibrated.
    var manualReachCentimetres = Double(StickModel.standard.reach * 100) {
        didSet { scene.setReach(Float(manualReachCentimetres) / 100) }
    }

    init() {
        scene = DojoScene(isDemo: isDemo)
        scene.onStatusChanged = { [weak self] status in self?.receive(status) }
    }

    var isBusy: Bool {
        switch status.phase {
        case .calibrating, .adjusting, .matching, .countdown, .practice, .round: true
        case .idle, .finished: false
        }
    }

    var isCalibrating: Bool {
        switch status.phase {
        case .calibrating, .adjusting, .matching: true
        default: false
        }
    }

    var bestScore: Int { bestScores[level] ?? 0 }

    /// Medium keeps the original key, so earlier high scores carry over.
    private static func scoreKey(_ level: Level) -> String {
        level == .medium ? "bestScore" : "bestScore.\(level.rawValue)"
    }

    private static func savedBestScores() -> [Level: Int] {
        Dictionary(uniqueKeysWithValues: Level.allCases.map {
            ($0, UserDefaults.standard.integer(forKey: scoreKey($0)))
        })
    }

    private func receive(_ new: DojoStatus) {
        let justFinished = new.phase == .finished && status.phase != .finished
        status = new
        guard justFinished else { return }
        isNewBest = new.board.score > bestScore
        guard isNewBest else { return }
        bestScores[level] = new.board.score
        UserDefaults.standard.set(new.board.score, forKey: Self.scoreKey(level))
    }

    func calibrate() { scene.startCalibration() }
    func adjustAngle() { scene.startAdjusting() }
    func matchDots() { scene.startDots() }
    func finishCalibration() { scene.finishCalibration() }
    func startRound() { scene.startRound() }
    func startPractice() { scene.startPractice() }
    func stop() { scene.stop() }
}
