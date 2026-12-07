import RealityKit
import SwiftUI

@main
struct KendoFruitApp: App {
    @State private var model = AppModel()

    init() {
        TargetComponent.registerComponent()
        DebrisComponent.registerComponent()
        FlightComponent.registerComponent()
        BombComponent.registerComponent()
    }

    var body: some SwiftUI.Scene {
        WindowGroup(id: AppModel.controlWindowID) {
            ControlPanel()
                .environment(model)
        }
        .defaultSize(width: 520, height: 760)

        ImmersiveSpace(id: AppModel.dojoSpaceID) {
            ImmersiveView()
                .environment(model)
                .onAppear { model.isDojoOpen = true }
                .onDisappear { model.isDojoOpen = false }
        }
        // Mixed: you keep seeing your room, your hands and the real stick.
        .immersionStyle(selection: .constant(.mixed), in: .mixed)
    }
}
