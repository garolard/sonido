# Implementation: favorites-playback

Source plan: `plans/favorites-playback/plan.md`. Each step's section is generated right before it runs, so it can use what earlier steps found. Check items off as they're done.

---

## Step 1: Project wiring

**Decision (differs slightly from plan):** the plan said to add the ATS local-networking exception *only if needed*, checked on the simulator. That check needs the connection code from step 3. So the exception goes in now, since it's harmless and always accepted on the App Store. Step 3 re-checks plain-HTTP LAN loading with and without it, and removes the exception if it isn't needed.

- [x] 1.1 Create `Shared/` (app-layer code compiled into both targets) with a placeholder `Shared/SharedPlaceholder.swift`:
  ```swift
  // App-layer code shared by the iOS and tvOS targets lives in this folder.
  // (AppModel, ArtworkView, NowPlayingBridge arrive in step 7.)
  enum SharedAppCode {}
  ```
- [x] 1.2 `Sonido.xcodeproj/project.xcproj`, in `files`, after the SonidoTV folder:
  ```
  { "kind": "folder", "path": "Shared", "target-membership": [ "Sonido", "SonidoTV" ] },
  ```
- [x] 1.3 Create `Config/AppInfo.plist` (partial Info.plist, merged with the generated one). It lives outside the synced folders so it isn't copied as a resource:
  ```xml
  <?xml version="1.0" encoding="UTF-8"?>
  <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
  <plist version="1.0">
  <dict>
      <key>NSAppTransportSecurity</key>
      <dict>
          <key>NSAllowsLocalNetworking</key>
          <true/>
      </dict>
  </dict>
  </plist>
  ```
- [x] 1.4 Build settings on **both** targets:
  ```
  "INFOPLIST_FILE": "Config/AppInfo.plist",
  "INFOPLIST_KEY_NSLocalNetworkUsageDescription": "Sonido connects to your Plex server on your local network to play your music.",
  ```
- [x] 1.5 `xcrun xcprojformatter --update Sonido.xcodeproj`, then confirm the `Shared` folder entry and both new settings survived.
- [x] 1.6 `scripts/build.sh all` succeeds. Check that the built `Info.plist` of both apps contains `NSAppTransportSecurity` and `NSLocalNetworkUsageDescription` (`plutil -p`).

**STOP & COMMIT**: `chore: shared app folder, local network + ATS plist keys`

> Done: both apps build, both Info.plists contain the keys, and `SharedPlaceholder.o` is compiled for both targets.
