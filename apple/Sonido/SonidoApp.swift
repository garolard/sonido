import SonidoDesign
import SonidoKit
import SwiftUI
import UIKit

@main
struct SonidoApp: App {
    @State private var model = AppModel(deviceName: UIDevice.current.name, offlineDownloads: true)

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
        // Downloads finished while the app was suspended: the system relaunches it to hand them over.
        .backgroundTask(.urlSession(BackgroundDownloader.sessionIdentifier)) {
            await model.downloader?.waitForBackgroundEvents()
        }
    }
}
