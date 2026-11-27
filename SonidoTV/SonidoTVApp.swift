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
                .preferredColorScheme(.dark)
                .task { await model.start() }
        }
    }
}
