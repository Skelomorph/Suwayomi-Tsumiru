# Tsumiru Mod Release Workflow

Last updated: 2026-12-28 (for fork release `v1.8.0-mod.2.1`).

Follow this checklist for every Tsumiru Mod release. Update the README **Fork tracking** table
(fork release, upstream baseline, docs updated date) and the `CHANGELOG-mod.md` heading date on
every release.

## 1. Prepare the release

1. Bump `version:` in `pubspec.yaml` (format `1.8.0-mod.N+60NN`, keep versionCode monotonic).
2. Update `CHANGELOG-mod.md` (new section at the top) and `README.md` feature/install lists.
3. Update iOS label/bundle IDs if changed:
   - same-ID bundle: `com.suwayomi.tachideskSorayomi`
   - side-by-side bundle: `com.suwayomi.tachideskSorayomi.mod`
   - display name: `Tsumiru Mod`
4. Run formatting, generated code and analysis:
   ```bash
   dart format lib test
   flutter pub get
   flutter gen-l10n
   dart run build_runner build --delete-conflicting-outputs
   flutter analyze
   ```
5. Run tests on a macOS host/VM (Windows lacks the MSVC toolchain needed by `pdfrx` native assets):
   ```bash
   flutter test
   ```

## 2. Build artifacts

### Android (two variants)
- Local build:
  ```bash
  flutter build apk --release
  flutter build apk --release --android-project-arg=sideBySide=1
  ```
- Outputs are `build/app/outputs/flutter-apk/app-release.apk`; copy to:
  - `tsumiru-mod-sameid.apk` (`io.github.aaronbamblett.tsumiru`)
  - `tsumiru-mod-sidebyside.apk` (`io.github.aaronbamblett.tsumiru.mod`)
- For public releases use **GitHub Actions `Mod Build`** (it signs APKs with the
  `MOD_KEYSTORE_*` repository secrets). Local test-keystore builds must not be published as official
  release assets. CI uploads the signed APKs as the `tsumiru-mod-android` artifact on branch pushes
  and attaches them to the release on `v*` tags.

### iOS (two unsigned IPAs)
On the macOS build VM (e.g. `macos-sequoia`), with Xcode + iOS platform installed:
```bash
flutter build ios --release --no-codesign
# package build/ios/iphoneos/Runner.app as Payload/Runner.app -> tsumiru-mod-unsigned-sameid.ipa

FLUTTER_XCODE_PRODUCT_BUNDLE_IDENTIFIER=com.suwayomi.tachideskSorayomi.mod \
  flutter build ios --release --no-codesign
# package as tsumiru-mod-unsigned-sidebyside.ipa
```
Verify both `Info.plist` values: `CFBundleIdentifier`, `CFBundleDisplayName` (`Tsumiru Mod`),
`CFBundleShortVersionString`, `CFBundleVersion`.

### Verification and staging
1. APK metadata/signature:
   ```bash
   aapt2 dump badging tsumiru-mod-sameid.apk | grep -E '^package:|^application-label'
   aapt2 dump badging tsumiru-mod-sidebyside.apk | grep -E '^package:|^application-label'
   apksigner verify --verbose --print-certs tsumiru-mod-sameid.apk
   apksigner verify --verbose --print-certs tsumiru-mod-sidebyside.apk
   ```
2. Record size + SHA256 for all four artifacts.
3. Copy artifacts to `C:\Users\tylor\OpenCodeWork\HomeLab\artifacts\` and
   `Y:\Ventoy\Software Configs\AI\HomeLab\artifacts\`; verify hashes.
4. Optional smoke installs: `adb install -r tsumiru-mod-sidebyside.apk` on the connected Android
   devices; install IPAs on iPad through SideStore/AltStore.

## 3. Publish to GitHub

1. Commit on `mod-tweaks` and push:
   ```bash
   git add -A && git commit -m "mod: v<version> ..."
   git push origin mod-tweaks
   ```
2. Wait for the branch `Mod Build` run to succeed (Android job is production-signed).
3. Tag and push to trigger the release workflow:
   ```bash
   git tag v1.8.0-mod.N
   git push origin v1.8.0-mod.N
   ```
4. The tag run builds production-signed APKs and both unsigned IPAs and creates/updates a GitHub
   release using `CHANGELOG-mod.md` as notes. If the macOS job is unavailable or queued and gets
   cancelled, the release job still publishes the production-signed Android APKs after the timeout;
   attach the local IPAs manually in that case. Verify the release has:
   - `tsumiru-mod-sameid.apk`
   - `tsumiru-mod-sidebyside.apk`
   - `tsumiru-mod-unsigned-sameid.ipa`
   - `tsumiru-mod-unsigned-sidebyside.ipa`
5. If the macOS runner is unavailable or queued, download the signed APK artifact from the branch
   run and create/upload the release manually with local IPAs:
   ```bash
   gh release create v1.8.0-mod.N --title "Tsumiru Mod v1.8.0-mod.N" --notes-file CHANGELOG-mod.md \
     tsumiru-mod-sameid.apk tsumiru-mod-sidebyside.apk \
     tsumiru-mod-unsigned-sameid.ipa tsumiru-mod-unsigned-sidebyside.ipa
   ```
   Never publish local test-keystore APKs as the official release when CI signing is available.

## 4. Post-release checks
- Confirm latest release assets/changelog on GitHub.
- Update Y copies (`README.md`, `CHANGELOG-mod.md`, artifacts) and verify hashes.
- Communicate changes and installation notes (same-ID vs side-by-side, unsigned IPAs require
  SideStore/AltStore).
