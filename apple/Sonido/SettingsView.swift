import SonidoDesign
import SonidoKit
import SwiftUI

/// Settings, pushed from the account menu: Plex server and library, playback transitions,
/// downloads and lyrics, in token cards over the room.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaybackEngine.self) private var engine
    @Environment(DownloadStore.self) private var downloads: DownloadStore?
    @Environment(LyricsStore.self) private var lyrics
    @State private var confirmsRemoveAll = false

    var body: some View {
        @Bindable var settings = model.settings
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                Text("Settings")
                    .sonidoText(.display)
                    .padding(.horizontal, Spacing.xs)
                    .accessibilityAddTraits(.isHeader)
                if let session = model.session {
                    section("Plex") {
                        choiceRow("Server", value: session.server.name) { model.changeServer() }
                        divider
                        choiceRow("Library", value: session.section.title) { model.changeLibrary() }
                    }
                }
                section("Playback") {
                    transitionPicker
                    if settings.transitionMode == .crossfade {
                        divider
                        crossfadeSlider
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
            .padding(.horizontal, Spacing.md)
            .padding(.bottom, Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .background { AmbientBackground() }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: settings.transitionMode) { engine.transitionSettingsChanged() }
        .onChange(of: settings.crossfadeDuration) { engine.transitionSettingsChanged() }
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
    }

    /// Off / Crossfade / Smart as chips, the chosen one explained underneath.
    private var transitionPicker: some View {
        VStack(alignment: .leading, spacing: 0) {
            label("Transitions", detail: model.settings.transitionMode.detail)
            HStack(spacing: Spacing.xs) {
                ForEach(TransitionMode.allCases, id: \.self) { mode in
                    let isSelected = model.settings.transitionMode == mode
                    Button {
                        model.settings.transitionMode = mode
                    } label: {
                        Chip(mode.label, isSelected: isSelected)
                            .frame(minHeight: Sizes.tapTarget)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.bottom, Spacing.xs)
        }
    }

    private var crossfadeSlider: some View {
        @Bindable var settings = model.settings
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Spacing.md) {
                label("Crossfade length")
                Spacer(minLength: 0)
                Text("\(Int(settings.crossfadeDuration)) s")
                    .font(.sonido(.caption).monospacedDigit())
                    .foregroundStyle(SonidoColor.textTertiary)
            }
            Slider(value: $settings.crossfadeDuration, in: AppSettings.crossfadeRange, step: 1)
                .tint(SonidoColor.textPrimary)  // the tab tint is heart pink, reserved for favorites
                .accessibilityLabel("Crossfade length")
                .accessibilityValue("\(Int(settings.crossfadeDuration)) seconds")
                .frame(minHeight: Sizes.tapTarget)
        }
    }

    private var storageLine: String {
        guard let downloads, downloads.downloadedCount > 0 else { return "No downloads" }
        return "\(downloads.downloadedBytes.formatted(.byteCount(style: .file))) · \(downloads.downloadedCount.trackCount)"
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
