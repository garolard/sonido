# Implementation: offline-playback

Generated from `plans/offline-playback/plan.md`, step by step as it is built. New files are listed
with their path (complete content is in the commit); smaller edits are described inline. One
commit per step.

Notes found while implementing (they refine the plan):
- Settings live on `AppModel` (`let settings = AppSettings()`), not on `LibrarySession`: they
  outlive sign-out and server changes, and the downloader (step 3) reads the cellular switch from
  there. Views reach them through the `AppModel` environment, no extra injection.
- Switches use a new `SonidoToggleStyle` (`.toggleStyle(.sonido)`) in SonidoDesign: on is a white
  capsule with a dark knob (the primary-action language), off is 16% with a white knob. No stock
  green switch. VoiceOver gets a real toggle through `accessibilityRepresentation`.
- `scripts/format.sh` reformats ~60 files the repo never formatted (`#if` indentation, long
  signatures). That churn is kept out of feature commits.

---

## Step 1: Settings screen

- [x] `Packages/SonidoKit/Sources/SonidoKit/Settings/AppSettings.swift`: `@Observable @MainActor`,
      `UserDefaults`-backed. `downloadsOverCellular` (default `false`), `lrclibEnabled` (default
      `true`, stored only: not read by the lyrics chain yet, separate commit).
- [x] `Packages/SonidoKit/Tests/SonidoKitTests/AppSettingsTests.swift`: defaults, persistence
      across instances (throwaway `UserDefaults` suite).
- [x] `Packages/SonidoKit/Sources/SonidoDesign/Components/SonidoToggle.swift`: `SonidoToggleStyle`.
- [x] `Tokens/Layout.swift`: `Sizes.toggleWidth = 52`, `Sizes.toggleHeight = 32`.
- [x] `Sonido/SettingsSheet.swift`: glass sheet (same background as `UpNextSheet`), "Settings"
      header with Done, two cards: **Downloads** (Download over cellular; Storage: "No downloads"
      until step 4) and **Lyrics** (Look up missing lyrics on LRCLIB).
- [x] `Sonido/FavoritesView.swift`: "Settings" (gearshape) at the top of the account menu,
      `@State showsSettings`, `.sheet { SettingsSheet() }`.
- [x] `Shared/AppModel.swift`: `let settings = AppSettings()`.
- [x] `scripts/test.sh` (191 tests) and `scripts/build.sh all` pass. Not checked on screen yet
      (opening the sheet needs a tap).

**STOP & COMMIT** ✅ `feat(ios): settings screen with download and lyrics switches`
