import SwiftUI
import UIKit

@main
struct SonidoApp: App {
    @State private var model = AppModel(deviceName: UIDevice.current.name)

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.start() }
        }
    }
}
