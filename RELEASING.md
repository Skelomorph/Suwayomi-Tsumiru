# Tsumiru Mod Release Workflow

Last updated: 2027-01-01 (for fork release `v1.8.1-mod.5.5`).

Follow this checklist for every Tsumiru Mod release. Update the README **Fork tracking** table
(fork release, upstream baseline, docs updated date) and the `CHANGELOG-mod.md` heading date on
every release.

## 1. Prepare the release

1. **Incremental numbering**: bug fixes increment the last number (`mod.2.1` → `mod.2.2`, and server `mod.1` → `mod.1.1`). Bump the minor number (`mod.2.x` → `mod.3.0`) only for a feature batch or multiple user-visible changes.
2. Bump `version:` in `pubspec.yaml` (format `1.8.0-mod.N+60NN`, keep versionCode monotonic).
3. Update `CHANGELOG-mod.md` (new section at the top) and `README.md` feature/install lists.
4. Update iOS label/bundle IDs if changed:
   - same-ID bundle: `com.suwayomi.tachideskSorayomi`
   - side-by-side bundle: `com.suwayomi.tachideskSorayomi.mod`
   - display name: `Tsumiru Mod`
5. Run formatting, generated code and analysis:
   ```bash
   dart format lib test
   flutter pub get
   flutter gen-l10n
   dart run build_runner build --delete-conflicting-outputs
   flutter analyze
   ```
6. Run tests on a macOS host/VM (Windows lacks the MSVC toolchain needed by `pdfrx` native assets):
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

## 3. Pre-release test gate (mandatory before publishing)

Do not push a release tag or publish assets until this gate passes for the exact commit being released.

### Automated checks
- [ ] `flutter gen-l10n` and `dart run build_runner build --delete-conflicting-outputs` succeed.
- [ ] `flutter analyze` has no new errors/warnings (only the known pre-existing test info allowed).
- [ ] `flutter test` passes on the macOS build VM.
- [ ] Both APKs and both IPAs build successfully with the release version/build number.

### Android emulator check (tablet/expanded and compact)
1. Ensure hardware acceleration is available (on 3900x, AEHD driver; `emulator -accel-check` must report usable).
2. Create/boot a tablet AVD (e.g. Nexus 10 / Medium Tablet, 2560x1600 @ 320dpi = 1280dp expanded layout):
   ```bash
   avdmanager create avd -n TestTablet -k "system-images;android-36;google_apis;x86_64" -d "Nexus 10" --force
   emulator -avd TestTablet -no-window -no-audio -no-boot-anim -gpu swiftshader_indirect -no-snapshot
   adb wait-for-device
   adb -s emulator-5554 install -r <release-apk>
   ```
3. Launch the app, complete/skip onboarding, open **More → Settings**.
4. Verify the expanded/two-pane Settings sidebar includes **Security & privacy**, **Local files**, and **Devices & sync** (all recently added mod screens must be reachable in both compact and wide layouts).
5. Open **Devices & sync** and verify:
   - **Sync this device now**
   - **Download chapters saved on other devices** toggle
   - **Download missing chapters from other devices**
   - no clipped/overflowing text on tablet width.
6. Capture screenshots with `adb exec-out screencap -p > emu.png` or `adb shell screencap -p /sdcard/x.png && adb pull /sdcard/x.png`.
7. If time allows, repeat on a phone/compact AVD to confirm the compact Settings list still shows the mod entries.

### iPad / iOS manual verification (user-assisted when laptop screenshot tools lack DDI)
1. Build both unsigned IPAs; verify `CFBundleIdentifier` (`com.suwayomi.tachideskSorayomi` / `.mod`), `CFBundleShortVersionString`, `CFBundleVersion`, and display name `Tsumiru Mod` with `plutil`.
2. Install both IPAs on the user's iPad via iLoader over USB (SideStore Stable updated/refreshed as needed).
3. Ask the user to take iPad screenshots (Top button + Home button on iPad Pro 12.9 2nd gen; leave the iPad unlocked and plugged in):
   - [ ] **Settings sidebar (wide layout)** — confirm **Security & privacy** under App and **Local files**, **Devices & sync** under Library.
   - [ ] **Devices & sync page** — confirm sync button, cross-device toggle, manual download button, and rendered device stats.
   - [ ] **Security & privacy** page — app lock/hide-recents controls render.
   - [ ] **Local files** page — empty state or file list + Add local files.
   - [ ] **Backup and restore** — scheduled backups / WebDAV section.
4. Pull the screenshots over MTP (Windows):
   - Keep iPad unlocked + connected; copy newest `DCIM/2026xx__/IMG_*.PNG` via Shell COM MTP (`Shell.Application.Namespace(17)`) or ask the user to send them.
   - `idevicescreenshot` only works if the matching Developer Disk Image is mounted (iOS 16 needs a legacy DDI); otherwise use MTP.
5. Inspect the screenshots for missing entries, clipped/overflowing text, or wrong app version; fix, bump the version/build number, rebuild, and re-run this gate before publishing.

### Backward compatibility checks (mandatory for every change/release)
- [ ] Version/build number strictly increased (`versionCode`/`CFBundleVersion`); package IDs (`io.github.aaronbamblett.tsumiru`, `.mod`) and bundle IDs (`com.suwayomi.tachideskSorayomi`, `.mod`) unchanged for their respective variants; side-by-side IDs never reused for same-ID.
- [ ] **In-place upgrade preserves data:** install the new APK with `adb install -r` over the previous production-signed release (same signing key) and confirm app data/settings/server config remain; update iPad IPAs over the previous SideStore/iLoader install without uninstalling and confirm library/server settings remain.
- [ ] **New client + old server:** verify the new build still works against stock Suwayomi and the previous Server Mod release; optional `/api/v1/mod` calls fail quietly and UI stays usable.
  - Check `serverMod` compatibility display and legacy fallback (no `serverMod` must not force delta heartbeat; keep-rule sync disabled unless legacy `mergedKeepRules` is present).
  - Check sync frequency dropdown, periodic push, auto-refresh, and device online/offline/progress display.
- [ ] **Old client + new server (for server changes):** previous client releases continue working; new server JSON fields default safely when absent; distribution/telemetry view works and no secrets are exposed.
- [ ] Persisted formats remain readable: SharedPreferences keys/types, local backup `.tsumiru.zip` manifest format/version, SQLite catalogue/schema migrations, and on-device payload formats must not break existing data without a migration/fallback.
- [ ] If a breaking change is truly unavoidable: bump the version appropriately, add migration or fallback handling, and document the impact in `CHANGELOG-mod.md` and upgrade notes.

### Release test record
Fill in before tagging: `version/tag`, `commit`, `analyze`, `flutter test`, `emulator screenshots`, `iPad screenshots`, `backward-compatibility upgrade check`, `APK/IPA SHA256`, `tester/date`.

## 4. Publish to GitHub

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
   Use the release-notes extractor so the release body contains only this version's section, never the full changelog:
   ```bash
   python3 scripts/release-notes.py v1.8.0-mod.N --changelog CHANGELOG-mod.md > release-notes.md
   gh release create v1.8.0-mod.N --title "Tsumiru Mod v1.8.0-mod.N" --notes-file release-notes.md \
     tsumiru-mod-sameid.apk tsumiru-mod-sidebyside.apk \
     tsumiru-mod-unsigned-sameid.ipa tsumiru-mod-unsigned-sidebyside.ipa
   ```
   Never use `CHANGELOG-mod.md` directly as `--notes-file`; that copies every prior release into the new release notes.
   Never publish local test-keystore APKs as the official release when CI signing is available.

## 5. Post-release checks
- Confirm latest release assets/changelog on GitHub.
- Update Y copies (`README.md`, `CHANGELOG-mod.md`, artifacts) and verify hashes.
- Communicate changes and installation notes (same-ID vs side-by-side, unsigned IPAs require
  SideStore/AltStore).

## Definition of Done (mandatory)
- Build a requirement-to-evidence checklist for every backlog acceptance bullet; mark an item
  **partial** and open a follow-up item for any unchecked bullet instead of calling it complete.
- Every user-facing feature must be reachable from the normal UI navigation/menu (not only an API
  or hidden URL) and verified with an actual screenshot showing the navigation path.
- Implement Android/iOS/other platform parity or document the limitation explicitly in release notes.
- Verify backward compatibility (old client + new server, new client + old/stock server) and record
  results in the release test record.
- Do not claim completion from unit/parser tests alone; require real UI visual verification and live
  deployment/health checks where applicable.
## Release cadence and test builds

- **Daily changes -> CI artifacts only:** branch pushes build the signed APKs (`tsumiru-mod-android` artifact); no tag or release for routine testing. Artifacts require a GitHub login to download and expire (~90 days).
- **Nightly pre-release:** `.github/workflows/nightly-prerelease.yml` runs nightly (08:00 UTC), skips when HEAD matches the last `nightly-*` pre-release, otherwise publishes a `nightly-YYYYMMDD-<shortsha>` **pre-release** with same-ID + side-by-side APKs. Pre-releases are never GitHub Latest; the workflow keeps only the newest two nightly pre-releases. iOS IPAs are built on the macOS VM when needed and are not part of the automated nightly.
- **Formal releases only when** approved, a critical/major bug fix cannot wait, or a whole batch of changes is ready. Formal releases use `v*` tags with single-section release notes from `scripts/release-notes.py`; they are the only builds that update the main release. Keep an Unreleased/batch changelog section and bump the version only then.
- Hotfix tags are only for critical outage/regression/data-loss/security/unusable-release cases and must state why in the changelog.
- `nightly-*` tags and branch CI builds are test-only and must never trigger formal release jobs or Docker `:latest`.
