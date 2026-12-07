import RealityKit
import SwiftUI

/// The mixed-reality dojo: your real room, your real stick, virtual targets.
/// While it is open the controls float off to your left, so the window in front of you is closed.
struct ImmersiveView: View {
    private static let panelID = "controls"
    private static let clockID = "clock"
    private static let statsID = "stats"
    private static let resultsID = "results"

    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        RealityView { content, attachments in
            content.add(model.scene.root)
            model.scene.attach(to: content, tracker: model.tracker)
            if let panel = attachments.entity(for: Self.panelID) {
                model.scene.mountPanel(panel)
            }
            if let results = attachments.entity(for: Self.resultsID) {
                model.scene.mountResults(results)
            }
            if let clock = attachments.entity(for: Self.clockID),
               let stats = attachments.entity(for: Self.statsID) {
                model.scene.mountHUD(clock: clock, stats: stats)
            }
        } attachments: {
            Attachment(id: Self.resultsID) {
                ResultsCard().environment(model)
            }
            Attachment(id: Self.clockID) {
                HUDClock().environment(model)
            }
            Attachment(id: Self.statsID) {
                HUDStats().environment(model)
            }
            Attachment(id: Self.panelID) {
                ControlPanel(isInDojo: true)
                    .environment(model)
                    .frame(width: 520, height: 760)
                    .glassBackgroundEffect()
            }
        }
        .task {
            await model.tracker.start()
            if model.isDemo { model.startRound() }
        }
        .onAppear { dismissWindow(id: AppModel.controlWindowID) }
        .onDisappear {
            model.stop()
            model.tracker.stop()
            openWindow(id: AppModel.controlWindowID)
        }
    }
}
