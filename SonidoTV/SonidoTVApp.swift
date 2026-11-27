import SonidoDesign
import SwiftUI
import UIKit

@main
struct SonidoTVApp: App {
    @State private var model = AppModel(deviceName: UIDevice.current.name)

    init() {
        FontRegistry.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup {
            TVRootView()
                .environment(model)
                .task { await model.start() }
        }
    }
}
