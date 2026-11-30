import SonidoDesign
import SonidoKit
import SwiftUI

/// Settings, pushed from the account menu: Plex, Playback, Lyrics. Every choice is a capsule
/// button (focus turns it white); the chosen one carries a checkmark.
struct TVSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaybackEngine.self) private var engine
    @Environment(LyricsStore.self) private var lyrics

    /// The remote has no slider: a few lengths to pick from.
    private static let crossfadeChoices: [TimeInterval] = [2, 4, 6, 8, 10, 12]

    var body: some View {
        let settings = model.settings
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxl) {
                Text("Settings")
                    .sonidoText(.display)
                    .accessibilityAddTraits(.isHeader)
                if let session = model.session {
                    section("Plex") {
                        Button {
                            model.changeServer()
                        } label: {
                            Label("Server · \(session.server.name)", systemImage: "server.rack")
                        }
                        Button {
                            model.changeLibrary()
                        } label: {
                            Label("Library · \(session.section.title)", systemImage: "music.note.house")
                        }
                    }
                }
                section("Transitions", detail: settings.transitionMode.detail) {
                    ForEach(TransitionMode.allCases, id: \.self) { mode in
                        choice(mode.label, isSelected: settings.transitionMode == mode) {
                            settings.transitionMode = mode
                        }
                    }
                }
                if settings.transitionMode == .crossfade {
                    section("Crossfade length") {
                        ForEach(Self.crossfadeChoices, id: \.self) { seconds in
                            choice("\(Int(seconds)) s", isSelected: settings.crossfadeDuration == seconds) {
                                settings.crossfadeDuration = seconds
                            }
                            .monospacedDigit()
                        }
                    }
                }
                section(
                    "Lyrics", detail: "When Plex has none, the title, artist and album are sent to lrclib.net."
                ) {
                    choice("Look Up Missing Lyrics on LRCLIB", isSelected: settings.lrclibEnabled) {
                        settings.lrclibEnabled.toggle()
                    }
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.screenTop)
            .padding(.bottom, Spacing.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollClipDisabled()
        .background { AmbientBackground() }
        .foregroundStyle(SonidoColor.textPrimary)
        .onChange(of: settings.transitionMode) { engine.transitionSettingsChanged() }
        .onChange(of: settings.crossfadeDuration) { engine.transitionSettingsChanged() }
        .onChange(of: settings.lrclibEnabled) { lyrics.reload() }
    }

    /// A caption heading, a row of buttons, and what the current choice means.
    private func section<Content: View>(
        _ title: String, detail: String? = nil, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(title)
                .sonidoText(.caption, .semibold)
                .foregroundStyle(SonidoColor.textTertiary)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Spacing.md) {
                content()
            }
            .buttonStyle(.sonidoSecondary)
            .focusSection()
            if let detail {
                Text(detail)
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textSecondary)
            }
        }
    }

    private func choice(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if isSelected {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
