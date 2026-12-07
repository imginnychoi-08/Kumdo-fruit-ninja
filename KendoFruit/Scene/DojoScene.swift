import RealityKit
import SwiftUI
import os
import simd

/// What the control window shows.
enum DojoPhase: Equatable {
    case idle
    case calibrating(progress: Int) // 0...10
    case countdown(secondsLeft: Int)
    case practice
    case round(secondsLeft: Int)
    case finished
}

struct DojoStatus: Equatable {
    var phase: DojoPhase = .idle
    var board = ScoreBoard()
    var stick = StickModel.standard
    var safety: SafetyStatus = .safe
    var bladeTracked = false
    var handTrackingDenied = false
    var message: String?
}

/// The player's frame when a session starts: targets are placed relative to it and stay put
/// when you turn your head.
struct ArenaFrame {
    let origin: SIMD3<Float>
    let forward: SIMD3<Float>

    var right: SIMD3<Float> { simd_cross(forward, [0, 1, 0]) }
    /// Where the control panel floats: far enough to the left to leave the strike zones clear.
    static let panelOffset = SIMD3<Float>(-1.04, -0.25, -0.6)
    /// Turns the panel (which faces +Z) back toward the player.
    static let panelTurn = simd_quatf(angle: .pi / 3, axis: [0, 1, 0])

    static let clockOffset = SIMD3<Float>(0, 0.38, -1.8)
    static let statsOffset = SIMD3<Float>(0.72, -0.05, -1.7)
    static let statsTurn = simd_quatf(angle: -.pi / 8, axis: [0, 1, 0])
    static let statsScale: Float = 1.25

    var yaw: simd_quatf { simd_quatf(angle: atan2(-forward.x, -forward.z), axis: [0, 1, 0]) }

    func world(_ offset: SIMD3<Float>) -> SIMD3<Float> {
        origin + right * offset.x + SIMD3(0, offset.y, 0) - forward * offset.z
    }
}

/// Owns the RealityKit content of the dojo and runs the game each frame.
@MainActor
final class DojoScene {
    static let logger = Logger(subsystem: "org.nvot.kendofruit", category: "DojoScene")
    static let roundDuration: Float = 60
    static let pieceLifetime: TimeInterval = 4
    static let fallbackHead = Transform(translation: [0, 1.6, 0]).matrix

    let root = Entity()
    var onStatusChanged: (DojoStatus) -> Void = { _ in }
    /// The calibration is stored in one hand's grip frame; on the other hand it would be mirrored.
    var leadHand: LeadHand = .right {
        didSet { if leadHand != oldValue { stick = stick.withReach(stick.reach) } }
    }
    var showBlade = true
    /// Off: a calibrated shinai turns with the lead hand, wrist snap included.
    /// On: it follows the line between both hands.
    var followBothHands = false
    let isDemo: Bool

    var stick = StickModel.standard
    private(set) var board = ScoreBoard()
    private(set) var time: TimeInterval = 0
    var phase: DojoPhase = .idle
    private var spawner = FruitSpawner(seed: 1)
    private(set) var arena: ArenaFrame?
    private(set) var head = DojoScene.fallbackHead

    private var rig = BladeRig()
    private let shinai = DojoFactory.makeShinai()
    let calibrationMarker = DojoFactory.makeCalibrationMarker()
    /// Stays on the stick where the first calibration touch was.
    let nearMarker = DojoFactory.makeCalibrationMarker()
    var calibration = CalibrationState()
    let angleGuide = DojoFactory.makeAngleGuide()
    let sounds = SoundPlayer()
    private var swing = SwingDetector()
    private let ring: ModelEntity?
    private var countdown = Countdown()
    private var countdownGoal = DojoPhase.practice
    private let countdownAnchor = Entity()
    private let panelAnchor = Entity()
    private var isPanelPlaced = false
    private let clockAnchor = Entity()
    private let statsAnchor = Entity()
    private var roundTimeLeft: Float = 0
    private var circle: PracticeCircle?
    private var safety: SafetyStatus = .safe
    var message: String?
    private var lastStatus = DojoStatus()
    private var handTrackingDenied = false
    private var subscriptions: [EventSubscription] = []

    init(isDemo: Bool) {
        self.isDemo = isDemo
        ring = try? DojoFactory.makeRing(radius: PracticeCircle.defaultRadius)
        root.components.set(PhysicsSimulationComponent())
        let fixtures = [shinai, calibrationMarker, nearMarker, DojoFactory.makeFloor(), countdownAnchor, panelAnchor, clockAnchor, statsAnchor, angleGuide, sounds.root]
        for entity in fixtures + [ring].compactMap({ $0 }) {
            root.addChild(entity)
        }
    }

    func attach(to content: RealityViewContent, tracker: StickTracker) {
        isPanelPlaced = false
        subscriptions = [
            content.subscribe(to: SceneEvents.Update.self) { [weak self] event in
                self?.update(dt: Float(event.deltaTime), tracker: tracker)
            },
        ]
    }

    /// Takes the control panel's entity; it is positioned once the headset pose is known.
    func mountPanel(_ panel: Entity) {
        panelAnchor.children.removeAll()
        panelAnchor.addChild(panel)
    }

    /// Takes the in-view clock and stats; they are positioned with the play area.
    func mountHUD(clock: Entity, stats: Entity) {
        clockAnchor.children.removeAll()
        clockAnchor.addChild(clock)
        statsAnchor.children.removeAll()
        statsAnchor.addChild(stats)
    }

    // MARK: - Commands from the control panel

    func startCalibration() {
        clearTargets()
        hideCountdown()
        resetCalibration()
    }

    func setReach(_ reach: Float) {
        stick = stick.withReach(reach)
    }

    func startPractice() { beginSession(goal: .practice) }

    func startRound() {
        roundTimeLeft = Self.roundDuration
        beginSession(goal: .round(secondsLeft: Int(Self.roundDuration)))
    }

    func stop() {
        clearTargets()
        hideCountdown()
        hideCalibrationMarkers()
        phase = .idle
        message = nil
        circle = nil
    }

    // MARK: - Per frame

    private func update(dt: Float, tracker: StickTracker) {
        guard dt > 0 else { return }
        time += TimeInterval(dt)
        let trackedHead = tracker.headTransform()
        head = trackedHead ?? Self.fallbackHead
        if !isPanelPlaced {
            placePanel(relativeTo: facingFrame)
            // Keep trying until the headset reports a real pose.
            isPanelPlaced = trackedHead != nil
        }
        handTrackingDenied = tracker.handTrackingDenied
        let hands = tracker.hands(lead: leadHand)
        rig = rig.updated(raw: rawBlade(hands: hands, tracker: tracker), dt: dt)
        updateShinaiVisual()
        playSwingSound(dt: dt)

        switch phase {
        case .calibrating: stepCalibration(hands: hands, dt: dt)
        case .countdown: stepCountdown(dt: dt)
        case .practice, .round: stepGame(dt: dt)
        case .idle, .finished: break
        }
        updateSafety()
        ageDebris(dt: dt)
        publishStatus()
    }

    private func rawBlade(hands: TrackedHands, tracker: StickTracker) -> BladePose? {
        if isDemo, !tracker.handsAvailable {
            return DemoSwing.pose(next: nextStrike(), head: head, reach: stick.reach)
        }
        if case .calibrating = phase { return calibrationPreview(hands: hands) }
        // An uncalibrated stick always needs both hands.
        let rear = stick.isCalibrated && !followBothHands ? nil : hands.rear
        return BladeSolver.solve(lead: hands.lead, rear: rear, stick: stick)
    }

    private func stepGame(dt: Float) {
        // Spawning pauses while you are outside your circle, so nothing lures you further out.
        if safety != .outside {
            let (next, request) = spawner.advanced(by: dt, aliveCount: liveTargets().count)
            spawner = next
            request.map(spawn)
        }
        flyTargets()
        if let sweep = rig.sweep { cutTargets(from: sweep.from, to: sweep.to, dt: dt) }
        guard case .round = phase else { return }
        roundTimeLeft -= dt
        if roundTimeLeft <= 0 {
            clearTargets()
            phase = .finished
            message = "Round over: \(board.score) points, best combo \(board.bestCombo)."
        } else {
            phase = .round(secondsLeft: Int(ceil(roundTimeLeft)))
        }
    }

    private func beginSession(goal: DojoPhase) {
        clearTargets()
        hideCalibrationMarkers()
        board = ScoreBoard()
        spawner = FruitSpawner(seed: UInt64.random(in: 0...UInt64.max))
        // The play area is chosen when the countdown ends, not now: you are probably still looking
        // at the panel you just pressed.
        circle = nil
        message = "Face where you want to play before the countdown ends."
        countdown = Countdown()
        countdownGoal = goal
        phase = .countdown(secondsLeft: countdown.secondsLeft)
        showCountdown(countdown.secondsLeft)
        followGaze()
    }

    private func stepCountdown(dt: Float) {
        let previous = countdown.secondsLeft
        countdown = countdown.advanced(by: dt)
        guard !countdown.isFinished else {
            hideCountdown()
            lockArena()
            message = nil
            phase = countdownGoal
            sounds.play(.go, at: countdownAnchor.position)
            return
        }
        followGaze()
        guard countdown.secondsLeft != previous else { return }
        phase = .countdown(secondsLeft: countdown.secondsLeft)
        showCountdown(countdown.secondsLeft)
    }

    /// Where you are standing and facing right now (level, whatever your head's tilt).
    var facingFrame: ArenaFrame {
        ArenaFrame(origin: head.translation, forward: DemoSwing.flatForward(of: head))
    }

    /// Fixes the play area (targets, safety circle, panel) to where you face.
    private func lockArena() {
        let frame = facingFrame
        arena = frame
        circle = PracticeCircle(center: frame.origin)
        placePanel(relativeTo: frame)
        placeHUD(relativeTo: frame)
    }

    /// Fixed in the room, beyond the strike points and clear of the fruit's flight.
    private func placeHUD(relativeTo frame: ArenaFrame) {
        clockAnchor.position = frame.world(ArenaFrame.clockOffset)
        clockAnchor.orientation = frame.yaw
        statsAnchor.position = frame.world(ArenaFrame.statsOffset)
        statsAnchor.orientation = frame.yaw * ArenaFrame.statsTurn
        statsAnchor.scale = SIMD3(repeating: ArenaFrame.statsScale)
    }

    /// Keeps the countdown number in view, so you can see where the area will land.
    private func followGaze() {
        countdownAnchor.position = facingFrame.world([0, -0.1, -1.5])
    }

    private func showCountdown(_ number: Int) {
        hideCountdown()
        countdownAnchor.addChild(DojoFactory.makeCountdownNumber(number))
        sounds.play(.beep, at: facingFrame.world([0, 0, -1.5]))
    }

    private func hideCountdown() {
        countdownAnchor.children.removeAll()
    }

    private func placePanel(relativeTo frame: ArenaFrame) {
        panelAnchor.position = frame.world(ArenaFrame.panelOffset)
        panelAnchor.orientation = frame.yaw * ArenaFrame.panelTurn
    }

    func record(_ cut: CutResult) {
        board = board.recording(cut)
    }

    func recordMiss() {
        board = board.recordingMiss()
    }

    func recordBonus(_ points: Int) {
        board = board.recordingBonus(points)
    }

    // MARK: - Visuals and housekeeping

    private func updateShinaiVisual() {
        guard showBlade, let pose = rig.current else {
            shinai.isEnabled = false
            return
        }
        shinai.isEnabled = true
        shinai.position = pose.hilt
        shinai.orientation = simd_quatf(from: [0, 1, 0], to: pose.direction)
        DojoFactory.layOutShinai(shinai, reach: pose.length, handle: stick.handleLength)
    }

    private func playSwingSound(dt: Float) {
        if case .calibrating = phase { return }
        guard let sweep = rig.sweep else {
            swing = SwingDetector()
            return
        }
        swing = swing.updated(tipSpeed: simd_distance(sweep.from.tip, sweep.to.tip) / dt)
        if swing.didStartSwing { sounds.play(.swing, at: sweep.to.point(at: 0.7)) }
    }

    private func updateSafety() {
        guard let circle, let ring else {
            ring?.isEnabled = false
            safety = .safe
            return
        }
        let status = circle.status(head: head.translation)
        ring.isEnabled = true
        ring.position = [circle.center.x, 0.005, circle.center.z]
        if status != safety { ring.model?.materials = [DojoFactory.ringMaterial(for: status)] }
        safety = status
    }

    private func ageDebris(dt: Float) {
        for entity in Array(root.children) {
            if let debris = entity.components[DebrisComponent.self] {
                let age = time - debris.birthTime
                if age > debris.lifetime { entity.removeFromParent(); continue }
                if entity.components.has(BillboardComponent.self) { entity.position.y += 0.25 * dt }
            } else if let target = entity.components[TargetComponent.self], target.isPiece,
                      time - target.birthTime > Self.pieceLifetime {
                entity.removeFromParent()
            }
        }
    }

    /// Whole fruit still flying toward you.
    func liveTargets() -> [Entity] {
        root.children.filter { $0.components[TargetComponent.self]?.isPiece == false }
    }

    func clearTargets() {
        root.children
            .filter { $0.components.has(TargetComponent.self) || $0.components.has(DebrisComponent.self) }
            .forEach { $0.removeFromParent() }
    }

    private func publishStatus() {
        let status = DojoStatus(phase: phase, board: board, stick: stick, safety: safety,
                                bladeTracked: rig.current != nil, handTrackingDenied: handTrackingDenied,
                                message: message)
        guard status != lastStatus else { return }
        lastStatus = status
        onStatusChanged(status)
    }
}
