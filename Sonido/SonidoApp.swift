import SonidoDesign
import SwiftUI
import UIKit

@main
struct SonidoApp: App {
    @State private var model = AppModel(deviceName: UIDevice.current.name)

    init() {
        FontRegistry.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .task { await model.start() }
        }
    }
}
