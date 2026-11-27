import Observation
import SwiftUI

public struct ToastMessage: Identifiable, Equatable {
    public let id = UUID()
    public var text: String
    public var detail: String?
    public var systemImage: String?
    public var actionTitle: String?
    public var action: (@MainActor () -> Void)?

    public init(
        _ text: String, detail: String? = nil, systemImage: String? = nil, actionTitle: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        self.text = text
        self.detail = detail
        self.systemImage = systemImage
        self.actionTitle = actionTitle
        self.action = action
    }

    public static func == (lhs: ToastMessage, rhs: ToastMessage) -> Bool { lhs.id == rhs.id }
}

/// One toast at a time, dismissed after `Motion.toastDuration`. Announced to VoiceOver.
@Observable
@MainActor
public final class ToastCenter {
    public private(set) var current: ToastMessage?
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    public init() {}

    public func show(_ message: ToastMessage) {
        current = message
        AccessibilityNotification.Announcement(message.text).post()
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: Motion.toastDuration)
            guard !Task.isCancelled else { return }
            self?.current = nil
        }
    }

    public func dismiss() {
        dismissTask?.cancel()
        current = nil
    }
}

extension View {
    /// Shows the centre's toasts at the bottom of this view.
    public func toastHost(_ center: ToastCenter) -> some View {
        overlay(alignment: .bottom) { ToastOverlay(center: center) }
    }
}

struct ToastOverlay: View {
    let center: ToastCenter

    var body: some View {
        ZStack {
            if let message = center.current {
                ToastView(message: message) { center.dismiss() }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: center.current)
        .padding(.bottom, Spacing.xl)
    }
}

struct ToastView: View {
    let message: ToastMessage
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: Spacing.xs) {
            if let systemImage = message.systemImage {
                Image(systemName: systemImage).foregroundStyle(SonidoColor.heartOnLight)
            }
            Text(message.text).sonidoText(.body, .semibold)
            if let detail = message.detail {
                Text(detail)
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.groundFallback.opacity(0.7))
            }
            if let title = message.actionTitle, let action = message.action {
                Button(title) {
                    action()
                    dismiss()
                }
                .sonidoText(.caption, .semibold)
                .padding(.horizontal, Spacing.sm)
                .frame(minHeight: Sizes.chip)
                .background(Capsule().fill(SonidoColor.groundFallback.opacity(0.08)))
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(SonidoColor.groundFallback)
        .padding(.leading, Spacing.md)
        .padding(.trailing, message.action == nil ? Spacing.md : Spacing.xs)
        .frame(minHeight: Sizes.capsule)
        .background(Capsule().fill(SonidoColor.toastSurface))
        .sonidoShadow(.float, tint: SonidoColor.groundFallback)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ToastView(
        message: ToastMessage("Favorite #38", detail: "synced to Plex", systemImage: "heart.fill", actionTitle: "Undo") {}
    ) {}
    .padding(Spacing.xl)
    .background(AmbientBackground(palette: .previewPlum))
}
