import SonidoDesign
import SonidoKit
import SwiftUI

/// Settings, from the account menu: downloads and lyrics. Glass over the room.
struct SettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var settings = model.settings
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                header
                section("Downloads") {
                    Toggle(isOn: $settings.downloadsOverCellular) {
                        label("Download over cellular", detail: "When off, downloads wait for Wi-Fi.")
                    }
                    divider
                    HStack(spacing: Spacing.md) {
                        label("Storage")
                        Spacer(minLength: 0)
                        Text("No downloads")
                            .sonidoText(.caption)
                            .foregroundStyle(SonidoColor.textTertiary)
                    }
                    .frame(minHeight: Sizes.tapTarget)
                    .accessibilityElement(children: .combine)
                }
                section("Lyrics") {
                    Toggle(isOn: $settings.lrclibEnabled) {
                        label(
                            "Look up missing lyrics on LRCLIB",
                            detail: "When Plex has none, the title, artist and album are sent to lrclib.net.")
                    }
                }
            }
            .padding(Spacing.lg)
        }
        .scrollIndicators(.hidden)
        .toggleStyle(.sonido)
        .foregroundStyle(SonidoColor.textPrimary)
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(Radius.sheet)
        .presentationBackground {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill((tint?.palette ?? .fallback).groundColor.opacity(0.72))
            }
        }
    }

    private var header: some View {
        HStack {
            Text("Settings")
                .sonidoText(.title, .semibold)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Done") { dismiss() }
                .buttonStyle(.sonidoSecondary(height: Sizes.chip))
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .sonidoText(.caption, .semibold)
                .foregroundStyle(SonidoColor.textTertiary)
                .padding(.horizontal, Spacing.md)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.xs)
            .background {
                RoundedRectangle(cornerRadius: Radius.card).fill(SonidoColor.fillSubtle)
            }
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card).strokeBorder(SonidoColor.hairline, lineWidth: 1)
            }
        }
    }

    private func label(_ title: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(title).sonidoText(.body, .semibold)
            if let detail {
                Text(detail)
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
            }
        }
        .padding(.vertical, Spacing.xs)
    }

    private var divider: some View {
        Rectangle().fill(SonidoColor.hairline).frame(height: 1)
    }
}
