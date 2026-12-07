import SwiftUI

/// The menu: safety check, then play, your shinai and the leaderboard. A window before you enter
/// the dojo, then a board at your side inside it.
struct ControlPanel: View {
    var isInDojo = false

    @Environment(AppModel.self) private var model
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @AppStorage("safetyAcknowledged") private var safetyAcknowledged = false
    @State private var openError: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if safetyAcknowledged || model.isDemo {
                    welcomeBoard
                    PlayBoard()
                    ShinaiBoard()
                    LeaderBoard()
                } else {
                    SafetyBoard { safetyAcknowledged = true }
                }
            }
            .padding(20)
        }
        .task {
            if model.isDemo, !isInDojo, !model.isDojoOpen { await toggleDojo() }
        }
    }

    private var welcomeBoard: some View {
        SignBoard(title: "Welcome to Sky Dojo", symbol: "info.circle") {
            Text("Cut the flying fruit and let the bombs pass. Stand in a clear space at least 2.5 m across with a light stick: foam, PVC or a real shinai.")
            Button(model.isDojoOpen ? "Leave dojo" : "Enter dojo", systemImage: "figure.martial.arts") {
                Task { await toggleDojo() }
            }
            .buttonStyle(ChunkyButtonStyle(color: model.isDojoOpen ? SkyStyle.back : SkyStyle.go))
            if let openError {
                Text(openError).foregroundStyle(.red)
            }
            if model.isDojoOpen {
                SafetyBanner(status: model.status.safety)
            }
            if model.status.handTrackingDenied {
                Label("Kendo Fruit Ninja needs hand tracking to see your stick. Turn it on in Settings > Privacy & Security > Hand Structure & Movements.",
                      systemImage: "hand.raised.slash")
                    .foregroundStyle(.orange)
            }
        }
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
private struct SafetyBoard: View {
    let onAccept: () -> Void

    var body: some View {
        SignBoard(title: "Before you swing", symbol: "exclamationmark.triangle") {
            Label("Clear a circle at least 2.5 m across: no people, pets, lamps or ceiling fans.", systemImage: "circle.dashed")
            Label("Use a light stick (foam, PVC or a shinai). Never a bokken or anything heavy or sharp.", systemImage: "exclamationmark.triangle")
            Label("Keep a firm grip with both hands. A ring on the floor shows your circle.", systemImage: "hand.raised")
            Label("The sky backdrop covers part of your room. It clears near the edge of your circle.", systemImage: "cloud")
            Button("My space is clear", systemImage: "checkmark.circle", action: onAccept)
                .buttonStyle(ChunkyButtonStyle(color: SkyStyle.go))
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
