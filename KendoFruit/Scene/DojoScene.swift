import RealityKit
import SwiftUI
import os
import simd

/// What the control window shows.
enum DojoPhase: Equatable {
    case idle
    case calibrating(progress: Int) // 0...10
    case adjusting
    case matching(progress: Int) // 0...10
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

    static let resultsOffset = SIMD3<Float>(0, -0.1, -1.3)
    static let resultsScale: Float = 1.35
    static let raisedStatsOffset = SIMD3<Float>(1.0, 0.56, -1.65)
    static let raisedStatsScale: Float = 1.4
    static let panelSwing: Float = 25 * .pi / 180
    static let clockOffset = SIMD3<Float>(0, 0.38, -1.8)
    static let statsOffset = SIMD3<Float>(1.0, 0.2, -1.65)
    static let statsTurn = simd_quatf(angle: -.pi / 6, axis: [0, 1, 0])
    static let statsScale: Float = 1.75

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
    var showBackdrop = true
    private let backdrop = SkyIsland()
    /// Where you stood and faced when the menu was last placed.
    private var home: ArenaFrame?
    private let resultsAnchor = Entity()
    /// Takes effect when the next session starts.
    var level = Level.medium
    let isDemo: Bool

    var stick = StickModel.standard
    private(set) var board = ScoreBoard()
    private(set) var time: TimeInterval = 0
    var phase: DojoPhase = .idle
    private(set) var spawner = FruitSpawner(seed: 1)
    private(set) var arena: ArenaFrame?
    private(set) var head = DojoScene.fallbackHead

    private var rig = BladeRig()
    private let streak = SlashStreak()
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
        let fixtures = [shinai, calibrationMarker, nearMarker, DojoFactory.makeFloor(), countdownAnchor, panelAnchor, clockAnchor, statsAnchor, angleGuide, streak.root, resultsAnchor, backdrop.root, sounds.root]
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
        SkyIsland.drawAboveSky(panel)
    }

    /// Takes the in-view clock and stats; they are positioned with the play area.
    func mountHUD(clock: Entity, stats: Entity) {
        clockAnchor.children.removeAll()
        clockAnchor.addChild(clock)
        statsAnchor.children.removeAll()
        statsAnchor.addChild(stats)
        SkyIsland.drawAboveSky(clock)
        SkyIsland.drawAboveSky(stats)
    }

    /// Takes the end-of-round card; it is positioned with the play area.
    func mountResults(_ card: Entity) {
        resultsAnchor.children.removeAll()
        resultsAnchor.addChild(card)
        SkyIsland.drawAboveSky(card)
    }

    /// In front of your play space (not wherever you are looking), so dots never land on the menu.
    var dotFrame: ArenaFrame {
        ArenaFrame(origin: head.translation, forward: home?.forward ?? facingFrame.forward)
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
        streak.update(tip: rig.current?.tip ?? .zero, tipSpeed: isCalibrating ? 0 : tipSpeed(dt: dt), time: time)

        switch phase {
        case .calibrating: stepCalibration(hands: hands, dt: dt)
        case .adjusting: stepAdjusting(hands: hands)
        case .matching: stepDots(hands: hands, dt: dt)
        case .countdown: stepCountdown(dt: dt)
        case .practice, .round: stepGame(dt: dt)
        case .idle, .finished: break
        }
        updateSafety()
        keepMarkersToCalibration()
        updateBackdrop(dt: dt)
        ageDebris(dt: dt)
        publishStatus()
    }

    private func rawBlade(hands: TrackedHands, tracker: StickTracker) -> BladePose? {
        if isDemo, !tracker.handsAvailable {
            return DemoSwing.pose(next: nextStrike(), head: head, reach: stick.reach)
        }
        if case .calibrating = phase { return calibrationPreview(hands: hands) }
        // An uncalibrated stick always needs both hands.
        let rear = stick.isCalibrated ? nil : hands.rear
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
        showTrailWhenReaching(dt: dt)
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
        spawner = FruitSpawner(seed: UInt64.random(in: 0...UInt64.max), level: level)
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
        // With fruit coming from the right, the stats sit higher, above its flight.
        statsAnchor.position = frame.world(spawner.level.usesSides ? ArenaFrame.raisedStatsOffset
                                                                   : ArenaFrame.statsOffset)
        statsAnchor.orientation = frame.yaw * ArenaFrame.statsTurn
        statsAnchor.scale = SIMD3(repeating: spawner.level.usesSides ? ArenaFrame.raisedStatsScale
                                                                       : ArenaFrame.statsScale)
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
        home = frame
        backdrop.place(origin: frame.origin, yaw: frame.yaw)
        resultsAnchor.position = frame.world(ArenaFrame.resultsOffset)
        resultsAnchor.orientation = frame.yaw
        resultsAnchor.scale = SIMD3(repeating: ArenaFrame.resultsScale)
        // With fruit coming from the left, the menu moves further round, out of its way.
        let swing = spawner.level.usesSides ? ArenaFrame.panelSwing : 0
        let turn = simd_quatf(angle: swing, axis: [0, 1, 0])
        panelAnchor.position = frame.world(turn.act(ArenaFrame.panelOffset))
        panelAnchor.orientation = frame.yaw * turn * ArenaFrame.panelTurn
    }

    func record(_ cut: CutResult) {
        board = board.recording(cut)
    }

    func recordBomb() {
        board = board.recordingBomb()
    }

    func recordMiss() {
        board = board.recordingMiss()
    }

    func recordBonus(_ points: Int) {
        board = board.recordingBonus(points)
    }

    // MARK: - Visuals and housekeeping

    private func updateShinaiVisual() {
        guard showBlade || phase == .adjusting, phase != .finished, let pose = rig.current else {
            shinai.isEnabled = false
            return
        }
        shinai.isEnabled = true
        shinai.position = pose.hilt
        shinai.orientation = simd_quatf(from: [0, 1, 0], to: pose.direction)
        DojoFactory.layOutShinai(shinai, reach: pose.length, handle: stick.handleLength)
    }

    private var isCalibrating: Bool {
        switch phase {
        case .calibrating, .adjusting, .matching: true
        case .idle, .countdown, .practice, .round, .finished: false
        }
    }

    /// A calibration dot can never be left floating once its step is over.
    private func keepMarkersToCalibration() {
        switch phase {
        case .calibrating, .matching: break
        case .idle, .adjusting, .countdown, .practice, .round, .finished: hideCalibrationMarkers()
        }
    }

    private func updateBackdrop(dt: Float) {
        // Between sessions there is no practice circle, so measure from where the menu was placed.
        let status = circle == nil
            ? home.map { PracticeCircle(center: $0.origin).status(head: head.translation) } ?? .safe
            : safety
        let target = showBackdrop ? Backdrop.opacity(isCalibrating: isCalibrating, safety: status) : 0
        backdrop.update(target: target, time: time, dt: dt)
    }

    private func tipSpeed(dt: Float) -> Float {
        rig.sweep.map { simd_distance($0.from.tip, $0.to.tip) / dt } ?? 0
    }

    /// The path of the next fruit lights up only while you are going for it.
    private func showTrailWhenReaching(dt: Float) {
        let reaching = rig.current.map {
            Reach.isReaching($0, head: head.translation, tipSpeed: tipSpeed(dt: dt))
        } ?? false
        let flights = liveTargets()
            .filter { !$0.components.has(BombComponent.self) }
            .compactMap { $0.components[FlightComponent.self] }
        let next = flights.min { $0.launchTime < $1.launchTime }
        flights.forEach { $0.trail.isEnabled = reaching && $0.launchTime == next?.launchTime }
    }

    private func playSwingSound(dt: Float) {
        if case .calibrating = phase { return }
        if phase == .adjusting { return }
        if case .matching = phase { return }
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

    /// Fruit and bombs still flying toward you.
    func liveTargets() -> [Entity] {
        root.children.filter { $0.components.has(FlightComponent.self) }
    }

    func clearTargets() {
        root.children
            .filter { entity in
                entity.components.has(TargetComponent.self) || entity.components.has(DebrisComponent.self)
                    || entity.components.has(BombComponent.self)
            }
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
