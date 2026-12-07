import ARKit
import QuartzCore
import os
import simd

/// Both hands as the game sees them: the lead hand (near the tip) and the rear hand.
struct TrackedHands {
    static let none = TrackedHands(lead: nil, rear: nil)

    let lead: HandPoints?
    let rear: HandPoints?
}

/// Runs ARKit hand and head tracking. In the simulator (no hand tracking) it reports no hands.
@MainActor
final class StickTracker {
    private static let logger = Logger(subsystem: "org.nvot.kendofruit", category: "StickTracker")
    /// Ask ARKit where the hands will be slightly ahead of now, so the blade keeps up with fast
    /// swings instead of trailing them. Set from the panel: too high overshoots at the end of a cut.
    static let defaultLookahead: TimeInterval = 0.05
    var predictionLookahead = StickTracker.defaultLookahead

    // Fresh instances for every visit to the dojo: ARKit data providers can't be restarted
    // once their session has stopped.
    private var session: ARKitSession?
    private var handProvider: HandTrackingProvider?
    private var worldProvider: WorldTrackingProvider?
    private(set) var handsAvailable = false
    /// The person said no to hand tracking (or it is restricted); the game can't see the stick.
    private(set) var handTrackingDenied = false

    func start() async {
        guard session == nil else { return }
        let session = ARKitSession()
        let hands = HandTrackingProvider()
        let world = WorldTrackingProvider()
        self.session = session
        var providers: [any DataProvider] = []
        if HandTrackingProvider.isSupported {
            let authorization = await session.requestAuthorization(for: [.handTracking])
            if authorization[.handTracking] == .allowed {
                providers.append(hands)
            } else {
                handTrackingDenied = true
                Self.logger.info("Hand tracking not authorized")
            }
        }
        // The dojo may have closed while the permission prompt was up.
        guard self.session === session else { return }
        if WorldTrackingProvider.isSupported { providers.append(world) }
        guard !providers.isEmpty else {
            Self.logger.info("No ARKit providers available (simulator, or hand tracking denied)")
            return
        }
        do {
            try await session.run(providers)
            guard self.session === session else { return session.stop() }
            handProvider = providers.contains { $0 === hands } ? hands : nil
            worldProvider = providers.contains { $0 === world } ? world : nil
            handsAvailable = handProvider != nil
        } catch {
            Self.logger.error("ARKit session failed: \(error.localizedDescription)")
        }
    }

    func stop() {
        session?.stop()
        session = nil
        handProvider = nil
        worldProvider = nil
        handsAvailable = false
    }

    func hands(lead: LeadHand) -> TrackedHands {
        guard let handProvider, handProvider.state == .running else { return .none }
        let anchors = handProvider.handAnchors(at: CACurrentMediaTime() + predictionLookahead)
        let right = Self.points(from: anchors.rightHand)
        let left = Self.points(from: anchors.leftHand)
        return lead == .right ? TrackedHands(lead: right, rear: left) : TrackedHands(lead: left, rear: right)
    }

    /// The headset's pose in world space, if world tracking is running.
    func headTransform() -> simd_float4x4? {
        guard let worldProvider, worldProvider.state == .running else { return nil }
        // The first readings can arrive before tracking has settled, as an all-zero position on the
        // floor (even flagged as tracked). A real headset is never exactly there.
        guard let anchor = worldProvider.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()),
              anchor.isTracked, anchor.originFromAnchorTransform.translation != .zero else { return nil }
        return anchor.originFromAnchorTransform
    }

    /// Fingers wrapped round a stick are partly hidden, so individual joints are often inferred
    /// rather than seen. We accept them as long as the hand as a whole is tracked.
    private static func points(from anchor: HandAnchor?) -> HandPoints? {
        guard let anchor, anchor.isTracked, let skeleton = anchor.handSkeleton else { return nil }
        func position(_ name: HandSkeleton.JointName) -> SIMD3<Float> {
            (anchor.originFromAnchorTransform * skeleton.joint(name).anchorFromJointTransform).translation
        }
        return HandPoints(wrist: position(.wrist),
                          indexKnuckle: position(.indexFingerKnuckle),
                          littleKnuckle: position(.littleFingerKnuckle),
                          indexTip: position(.indexFingerTip),
                          orientation: simd_quatf(anchor.originFromAnchorTransform),
                          thumbTip: position(.thumbTip))
    }
}
