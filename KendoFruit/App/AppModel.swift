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
    var showBlade = true {
        didSet { scene.showBlade = showBlade }
    }
    var followBothHands = false {
        didSet { scene.followBothHands = followBothHands }
    }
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
        scene.onStatusChanged = { [weak self] status in self?.status = status }
    }

    var isBusy: Bool {
        switch status.phase {
        case .calibrating, .countdown, .practice, .round: true
        case .idle, .finished: false
        }
    }

    func calibrate() { scene.startCalibration() }
    func startRound() { scene.startRound() }
    func startPractice() { scene.startPractice() }
    func stop() { scene.stop() }
}
