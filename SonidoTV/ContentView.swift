import SonidoKit
import SwiftUI

struct ContentView: View {
    var body: some View {
        Text("Sonido TV \(SonidoKit.version)")
            .font(.largeTitle)
    }
}

#Preview {
    ContentView()
}
