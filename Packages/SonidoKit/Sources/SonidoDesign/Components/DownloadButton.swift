import SonidoKit
import SwiftUI

/// Keeps a collection offline. An icon capsule beside Play / Shuffle: an arrow when it isn't
/// downloaded, a ring filling up while it downloads, a check when it's all on the device. White,
/// never pink (pink is for favorites only).
public struct DownloadButton: View {
    let state: DownloadStore.PinState
    /// How much is on the device, counting tracks partly received. Defaults to done / total.
    let progress: Double?
    let action: () -> Void

    public init(state: DownloadStore.PinState, progress: Double? = nil, action: @escaping () -> Void) {
        self.state = state
        self.progress = progress
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            ZStack {
                switch state {
                case .notPinned:
                    Image(systemName: "arrow.down")
                case .downloading(let done, let total):
                    let fraction = progress ?? (total > 0 ? Double(done) / Double(total) : 0)
                    ProgressRing(progress: fraction, lineWidth: Sizes.ringWidth / 2)
                        .padding(Spacing.xs)
                        .animation(.linear(duration: 0.3), value: fraction)
                    Image(systemName: "arrow.down")
                        .imageScale(.small)
                case .downloaded:
                    Image(systemName: "checkmark")
                }
            }
            .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.sonidoIcon(size: Sizes.capsule))
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityHint(state == .notPinned ? "Keeps these tracks on this device to play offline" : "")
    }

    private var label: String {
        state == .notPinned ? "Download" : "Remove Download"
    }

    private var value: String {
        switch state {
        case .notPinned: ""
        case .downloading(let done, let total): "Downloading, \(done) of \(total)"
        case .downloaded: "Downloaded"
        }
    }
}
