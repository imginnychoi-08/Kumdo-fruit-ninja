import RealityKit
import simd

/// Progress through the two calibration touches.
struct CalibrationState {
    var stillness = StillnessDetector()
    var dropout = DropoutTolerance()
    /// Handle, middle and tip touches so far, in the stick hand's grip frame.
    var touches: [SIMD3<Float>] = []
    /// Where you stood and faced when the dots began. Set once both touches are captured.
    var frame: ArenaFrame?
    var samples: [AngleSample] = []
    /// The dot to rest the tip on now, in the world.
    var target: SIMD3<Float>?
    /// Time since the dot appeared; nothing is captured until you have had time to reach it.
    var targetAge: Float = 0
}

/// Calibration: touch the end of the handle, the middle and the tip (this fits the shinai's line
/// and length). Then rest the tip on six dots in your two-handed grip (this corrects its angle).
extension DojoScene {
    /// Seconds to get the tip onto the dot before holding still counts.
    static let targetSettleTime: Float = 0.8
    /// After the first checkpoint the app roughly knows the angle, so it only counts a pose
    /// whose tip is about on the new dot.
    static let checkpointTolerance: Float = 0.12

    private var calibrationPrompt: String {
        let hold = "and hold still until the purple dot shrinks."
        if calibration.target != nil {
            let all = AngleCheckpoint.allCases
            let index = min(calibration.samples.count, all.count - 1)
            return "Step 4, dot \(index + 1) of \(all.count), \(all[index].title): with your two-handed grip, lay your real stick along the purple line with its tip on the purple dot, look so you can see both hands, \(hold)"
        }
        let steps = ["hold the stick in your \(leadHand.rawValue) hand only. Touch the end of the handle",
                     "touch the middle of the stick", "touch the very tip of the stick"]
        let index = min(calibration.touches.count, steps.count - 1)
        return "Step \(index + 1) of 4: \(steps[index]) with your other index finger \(hold)"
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
        guard calibration.target == nil, touches.count == 2, let lead = hands.lead, let rear = hands.rear,
              let grip = lead.gripFrame,
              let preview = try? StickModel.calibrated(handle: touches[0], middle: touches[1],
                                                       tip: StickModel.local(rear.indexTip, in: grip))
        else { return nil }
        return BladeSolver.solve(lead: lead, rear: nil, stick: preview)
    }

    func stepCalibration(hands: TrackedHands, dt: Float) {
        if let target = calibration.target {
            stepAngle(target: target, hands: hands, dt: dt)
            return
        }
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
            calibration.touches = touches
            sounds.play(.captured, at: touch)
            calibration.frame = facingFrame
            showTarget()
        } catch {
            resetCalibration(message: "Those three touches didn't make a straight stick through your hand.")
        }
    }

    private func showTarget() {
        let all = AngleCheckpoint.allCases
        guard let frame = calibration.frame, calibration.samples.count < all.count else { return }
        let target = frame.world(all[calibration.samples.count].offset(reach: stick.reach))
        calibration.target = target
        calibration.stillness = StillnessDetector()
        calibration.dropout = DropoutTolerance()
        calibration.targetAge = 0
        nearMarker.isEnabled = false
        calibrationMarker.position = target
        calibrationMarker.scale = .one
        calibrationMarker.isEnabled = true
        phase = .calibrating(progress: 0)
        message = calibrationPrompt
    }

    private func isTipOnTarget(lead: HandPoints, rear: HandPoints, target: SIMD3<Float>) -> Bool {
        guard stick.canRefine(lead: lead, rear: rear, target: target) else { return false }
        guard !calibration.samples.isEmpty else { return true }
        let estimate = BladeSolver.solve(lead: lead, rear: rear, stick: stick.fitted(to: calibration.samples))
        return estimate.map { simd_distance($0.tip, target) <= Self.checkpointTolerance } ?? false
    }

    private func stepAngle(target: SIMD3<Float>, hands: TrackedHands, dt: Float) {
        calibration.targetAge += dt
        showAngleGuide(lead: hands.lead, target: target)
        guard let lead = hands.lead, let rear = hands.rear,
              calibration.targetAge >= Self.targetSettleTime,
              isTipOnTarget(lead: lead, rear: rear, target: target) else {
            // Brief dropouts are normal with fingers wrapped round the handle.
            calibration.dropout = calibration.dropout.missing(for: dt)
            guard calibration.dropout.isExpired else { return }
            calibration.stillness = StillnessDetector()
            calibrationMarker.scale = .one
            phase = .calibrating(progress: 0)
            return
        }
        calibration.dropout = DropoutTolerance()
        calibration.stillness = calibration.stillness.updated(with: [lead.gripCenter, rear.gripCenter], dt: dt)
        calibrationMarker.scale = SIMD3(repeating: 1 - 0.6 * calibration.stillness.progress)
        phase = .calibrating(progress: Int(calibration.stillness.progress * 10))
        guard calibration.stillness.isComplete else { return }
        capturePoint(lead: lead, rear: rear, target: target)
    }

    /// Shows the angle to hold. Display only: it plays no part in what gets captured.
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

    private func capturePoint(lead: HandPoints, rear: HandPoints, target: SIMD3<Float>) {
        guard let sample = try? stick.sample(lead: lead, rear: rear, target: target) else { return }
        calibration.samples.append(sample)
        sounds.play(.captured, at: target)
        guard calibration.samples.count == AngleCheckpoint.allCases.count else {
            showTarget()
            return
        }
        stick = stick.fitted(to: calibration.samples)
        hideCalibrationMarkers()
        let spread = Int(stick.spreadDegrees(of: calibration.samples).rounded())
        message = "Shinai calibrated: \(Int((stick.reach * 100).rounded())) cm. The dots agreed to within \(spread)°."
        phase = .idle
    }
}
