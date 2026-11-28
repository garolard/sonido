import SonidoDesign
import SonidoKit
import SwiftUI

/// Settings, from the account menu: Plex server and library, downloads and lyrics. Glass over
/// the room.
struct SettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(DownloadStore.self) private var downloads: DownloadStore?
    @Environment(LyricsStore.self) private var lyrics
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsRemoveAll = false

    var body: some View {
        @Bindable var settings = model.settings
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                header
                if let session = model.session {
                    section("Plex") {
                        choiceRow("Server", value: session.server.name) { model.changeServer() }
                        divider
                        choiceRow("Library", value: session.section.title) { model.changeLibrary() }
                    }
                }
                section("Downloads") {
                    Toggle(isOn: $settings.downloadsOverCellular) {
                        label("Download over cellular", detail: "When off, downloads wait for Wi-Fi.")
                    }
                    divider
                    HStack(spacing: Spacing.md) {
                        label("Storage")
                        Spacer(minLength: 0)
                        Text(storageLine)
                            .font(.sonido(.caption).monospacedDigit())
                            .foregroundStyle(SonidoColor.textTertiary)
                    }
                    .frame(minHeight: Sizes.tapTarget)
                    .accessibilityElement(children: .combine)
                    if let downloads, !downloads.isEmpty {
                        divider
                        Button {
                            confirmsRemoveAll = true
                        } label: {
                            label("Remove All Downloads")
                                .frame(maxWidth: .infinity, minHeight: Sizes.tapTarget, alignment: .leading)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .confirmationDialog(
                            "Remove All Downloads?", isPresented: $confirmsRemoveAll, titleVisibility: .visible
                        ) {
                            Button("Remove All Downloads", role: .destructive) {
                                Task { await downloads.removeAll() }
                            }
                        } message: {
                            Text("Every downloaded track is deleted from this iPhone. They stream again when online.")
                        }
                    }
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
        .onChange(of: settings.downloadsOverCellular) {
            Task { await downloads?.networkRulesChanged() }
        }
        .onChange(of: settings.lrclibEnabled) { lyrics.reload() }
        .fullScreenCover(
            isPresented: Binding(get: { model.presentedSetup != nil }, set: { if !$0 { model.cancelSetup() } })
        ) {
            if let setup = model.presentedSetup {
                ServerSetupView(
                    setup: setup, onCancel: model.cancelSetup,
                    favoritesPinned: downloads.map { $0.state(of: .favorites) != .notPinned } ?? false
                )
                .id(ObjectIdentifier(setup))
            }
        }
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

    private var storageLine: String {
        guard let downloads, downloads.downloadedCount > 0 else { return "No downloads" }
        return "\(downloads.downloadedBytes.formatted(.byteCount(style: .file))) · \(downloads.downloadedCount.trackCount)"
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

    /// "Server   Home NAS  ›": opens the picker for it.
    private func choiceRow(_ title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Spacing.md) {
                label(title)
                Spacer(minLength: 0)
                Text(value)
                    .sonidoText(.body)
                    .foregroundStyle(SonidoColor.textTertiary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.sonido(.caption, .semibold))
                    .foregroundStyle(SonidoColor.textTertiary)
            }
            .frame(minHeight: Sizes.tapTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Choose another \(title.lowercased())")
    }

    private var divider: some View {
        Rectangle().fill(SonidoColor.hairline).frame(height: 1)
    }
}
