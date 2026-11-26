import SonidoKit
import SwiftUI

struct ContentView: View {
    var body: some View {
        Text("Sonido \(SonidoKit.version)")
            .padding()
    }
}

#Preview {
    ContentView()
}
