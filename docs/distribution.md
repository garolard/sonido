# Distribution

Sonido releases are built by GitHub Actions from version tags. The workflow runs the
SonidoKit tests, archives both app targets without signing, packages the archives as IPAs,
and attaches those IPAs, a generated `CHANGELOG.md`, and an updated AltStore source JSON to a
GitHub release.

## Create a release

Create and push a semantic version tag on the commit to release:

```sh
git tag v1.2.3
git push origin v1.2.3
```

Tags must use `vMAJOR.MINOR.PATCH`. The workflow uses the tag as the app version and the
GitHub Actions run number as the build number. The changelog lists commit subjects since the
nearest previous `vMAJOR.MINOR.PATCH` tag. For the first tagged release, it lists the repository
history through that tag.

## Install the IPAs

The release contains `Sonido-<version>-iOS.ipa` and `Sonido-<version>-tvOS.ipa`. They are
unsigned and do not contain a provisioning profile, so users can import them into a sideloading
tool and sign them with their own Apple account. Signing, provisioning, and installation are
handled by the sideloading tool and the user's device setup.

The AltStore Classic source lists the iOS app and is generated from
[`apple/Config/altstore-source.json`](../apple/Config/altstore-source.json) for each release. Add this stable
URL to AltStore after the first release to get the latest source:

```text
https://github.com/garolard/sonido/releases/latest/download/altstore-source.json
```

Each release prepends its version to the source's `versions` array and retains prior entries, so
AltStore can detect updates and offer an older compatible version when needed.

The tvOS IPA remains available as a GitHub release asset and is not listed in the iOS AltStore
source.
