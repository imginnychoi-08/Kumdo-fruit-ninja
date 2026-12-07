import RealityKit
import simd

/// Progress through the two calibration touches.
struct CalibrationState {
    var stillness = StillnessDetector()
    var dropout = DropoutTolerance()
    /// Handle, middle and tip touches so far, in the stick hand's grip frame.
    var touches: [SIMD3<Float>] = []
    var pull = AnglePull()
    /// Where you stood and faced when the dots began, and the dot to rest the tip on now.
    var frame: ArenaFrame?
    var target: SIMD3<Float>?
    var aims: [SIMD3<Float>] = []
    /// Time since the dot appeared; nothing is captured until you have had time to reach it.
    var targetAge: Float = 0
}

/// Calibration: touch the end of the handle, the middle and the tip (this fits the shinai's line
/// and length). Then pinch the virtual shinai and pull it onto the real one.
extension DojoScene {
    private static let adjustPrompt = "Step 4 of 5: keep holding the stick. With your other hand, pinch the virtual shinai and pull it onto the real one. Let go and pinch again to fine-tune, then press Next."

    private var calibrationPrompt: String {
        let steps = ["hold the stick in your \(leadHand.rawValue) hand only. Touch the end of the handle",
                     "touch the middle of the stick", "touch the very tip of the stick"]
        let index = min(calibration.touches.count, steps.count - 1)
        return "Step \(index + 1) of 5: \(steps[index]) with your other index finger and hold still until the purple dot shrinks."
    }

    /// Also reachable from the panel, to correct the angle without touching the stick again.
    func startAdjusting() {
        guard stick.isCalibrated else { return }
        clearTargets()
        calibration = CalibrationState()
        hideCalibrationMarkers()
        phase = .adjusting
        message = Self.adjustPrompt
    }

    /// Seconds to get the tip onto the dot before holding still counts.
    private static let targetSettleTime: Float = 0.8

    func startDots() {
        guard stick.isCalibrated else { return }
        clearTargets()
        calibration = CalibrationState()
        calibration.frame = dotFrame
        showTarget()
    }

    private func dotPrompt(hint: String) -> String {
        let all = AngleCheckpoint.allCases
        let index = min(calibration.aims.count, all.count - 1)
        return "Step 5, dot \(index + 1) of \(all.count), \(all[index].title): rest the tip of your real stick on the purple dot. \(hint)"
    }

    private func showTarget() {
        let all = AngleCheckpoint.allCases
        guard let frame = calibration.frame, calibration.aims.count < all.count else { return }
        let target = frame.world(all[calibration.aims.count].offset(reach: stick.reach))
        calibration.target = target
        calibration.stillness = StillnessDetector()
        calibration.dropout = DropoutTolerance()
        calibration.targetAge = 0
        calibrationMarker.position = target
        calibrationMarker.scale = .one
        calibrationMarker.isEnabled = true
        phase = .matching(progress: 0)
        message = dotPrompt(hint: "Hold still until it shrinks.")
    }

    func stepDots(hands: TrackedHands, dt: Float) {
        guard stick.isCalibrated, let target = calibration.target else { return resetCalibration() }
        calibration.targetAge += dt
        showAngleGuide(lead: hands.lead, target: target)
        let fit = hands.lead.map { stick.fit(lead: $0, at: target) }
        guard calibration.targetAge >= Self.targetSettleTime, fit == .onDot, let lead = hands.lead,
              let pose = BladeSolver.solve(lead: lead, rear: nil, stick: stick) else {
            // Brief dropouts are normal with fingers wrapped round the handle.
            calibration.dropout = calibration.dropout.missing(for: dt)
            guard calibration.dropout.isExpired else { return }
            calibration.stillness = StillnessDetector()
            calibrationMarker.scale = .one
            phase = .matching(progress: 0)
            message = dotPrompt(hint: Self.hint(for: fit))
            return
        }
        calibration.dropout = DropoutTolerance()
        // A point part-way up the blade notices a turning wrist without demanding a rock-steady tip.
        calibration.stillness = calibration.stillness.updated(with: [lead.gripCenter, pose.point(at: 0.4)], dt: dt)
        calibrationMarker.scale = SIMD3(repeating: 1 - 0.6 * calibration.stillness.progress)
        phase = .matching(progress: Int(calibration.stillness.progress * 10))
        message = dotPrompt(hint: "Hold still.")
        guard calibration.stillness.isComplete, let aim = stick.aim(lead: lead, at: target) else { return }
        calibration.aims = calibration.aims + [aim]
        sounds.play(.captured, at: target)
        guard calibration.aims.count == AngleCheckpoint.allCases.count else { return showTarget() }
        stick = stick.fitted(to: calibration.aims)
        finishCalibration()
    }

    /// A line from your stick hand to the dot: lay the real stick along it. It plays no part in
    /// what gets captured.
    private func showAngleGuide(lead: HandPoints?, target: SIMD3<Float>) {
        guard let grip = lead?.gripFrame, let hiltInGrip = stick.hiltInGrip else {
            angleGuide.isEnabled = false
            return
        }
        let hilt = DojoScene.transform(hiltInGrip, by: grip)
        let length = simd_distance(hilt, target)
        guard length > 0.05 else { return }
        angleGuide.position = (hilt + target) / 2
        angleGuide.orientation = simd_quatf(from: [0, 1, 0], to: (target - hilt) / length)
        angleGuide.scale = [1, length, 1]
        angleGuide.isEnabled = true
    }

    private static func hint(for fit: DotFit?) -> String {
        switch fit {
        case nil: "Can't see your stick hand. Look toward it."
        case .tooClose: "Move your hands back, away from the dot."
        case .tooFar: "Reach closer to the dot."
        case .offLine: "Point the shinai at the dot."
        case .onDot: "Hold still until it shrinks."
        }
    }

    func finishCalibration() {
        calibration = CalibrationState()
        hideCalibrationMarkers()
        phase = .idle
        message = "Shinai calibrated: \(Int((stick.reach * 100).rounded())) cm."
    }

    func stepAdjusting(hands: TrackedHands) {
        // Switching the lead hand clears the calibration, so there is nothing left to pull.
        guard stick.isCalibrated else { return resetCalibration() }
        let grip = hands.lead?.gripFrame
        let pinch = hands.rear?.pinch(holding: calibration.pull.isHolding)
        let local = grip.flatMap { frame in pinch.map { StickModel.local($0, in: frame) } }
        let result = calibration.pull.updated(pinch: local, stick: stick)
        calibration.pull = result.pull
        stick = result.stick
    }

    func resetCalibration(message override: String? = nil) {
        calibration = CalibrationState()
        hideCalibrationMarkers()
        phase = .calibrating(progress: 0)
        message = override.map { "\($0) \(calibrationPrompt)" } ?? calibrationPrompt
    }

    func hideCalibrationMarkers() {
        calibrationMarker.isEnabled = false
        nearMarker.isEnabled = false
        angleGuide.isEnabled = false
    }

    /// While you reach for the tip, the shinai as it would come out if the tip were at your finger.
    func calibrationPreview(hands: TrackedHands) -> BladePose? {
        let touches = calibration.touches
        guard touches.count == 2, let lead = hands.lead, let rear = hands.rear,
              let grip = lead.gripFrame,
              let preview = try? StickModel.calibrated(handle: touches[0], middle: touches[1],
                                                       tip: StickModel.local(rear.indexTip, in: grip))
        else { return nil }
        return BladeSolver.solve(lead: lead, rear: nil, stick: preview)
    }

    func stepCalibration(hands: TrackedHands, dt: Float) {
        guard let lead = hands.lead, let rear = hands.rear, let grip = lead.gripFrame else {
            calibration.dropout = calibration.dropout.missing(for: dt)
            guard calibration.dropout.isExpired else { return }
            calibrationMarker.isEnabled = false
            calibration.stillness = StillnessDetector()
            phase = .calibrating(progress: 0)
            let unseen = hands.lead == nil ? "\(leadHand.rawValue) (stick)" : "free"
            message = "Can't see your \(unseen) hand. Look toward both hands."
            return
        }
        calibration.dropout = DropoutTolerance()
        message = calibrationPrompt
        let touch = rear.indexTip
        let local = StickModel.local(touch, in: grip)
        calibrationMarker.isEnabled = true
        calibrationMarker.position = touch
        // Progress you can see without looking away at the panel: the dot shrinks as you hold still.
        calibrationMarker.scale = SIMD3(repeating: 1 - 0.6 * calibration.stillness.progress)
        if let last = calibration.touches.last {
            nearMarker.isEnabled = true
            nearMarker.position = DojoScene.transform(last, by: grip)
            nearMarker.scale = SIMD3(repeating: 0.6)
        }
        guard isPlausibleTouch(local) else {
            calibration.stillness = StillnessDetector()
            phase = .calibrating(progress: 0)
            return
        }
        calibration.stillness = calibration.stillness.updated(with: [lead.gripCenter, touch], dt: dt)
        phase = .calibrating(progress: Int(calibration.stillness.progress * 10))
        guard calibration.stillness.isComplete else { return }
        capture(local, at: touch)
    }

    /// Rules out resting poses: each touch must be where that zone of a stick could be.
    private func isPlausibleTouch(_ local: SIMD3<Float>) -> Bool {
        let touches = calibration.touches
        switch touches.count {
        case 0: return (0.08...0.5).contains(simd_length(local))
        case 1: return simd_distance(touches[0], local) >= 0.25
        default:
            return simd_distance(touches[0], local) >= max(StickModel.minimumTouchSpacing,
                                                           simd_distance(touches[0], touches[1]) + 0.15)
        }
    }

    private func capture(_ local: SIMD3<Float>, at touch: SIMD3<Float>) {
        let touches = calibration.touches + [local]
        guard touches.count == 3 else {
            calibration.touches = touches
            calibration.stillness = StillnessDetector()
            sounds.play(.captured, at: touch)
            message = calibrationPrompt
            return
        }
        do {
            stick = try StickModel.calibrated(handle: touches[0], middle: touches[1], tip: touches[2])
            sounds.play(.captured, at: touch)
            startAdjusting()
        } catch {
            resetCalibration(message: "Those three touches didn't make a straight stick through your hand.")
        }
    }
}
