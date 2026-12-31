<p align="center">
 <picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/icons/dark_icon.png">
  <source media="(prefers-color-scheme: light)" srcset="assets/icons/logo_on_light.png">
  <img width=120px height=120px src="assets/icons/dark_icon.png" alt="Tsumiru logo"/>
 </picture>
</p>

<h1 align="center">Tsumiru</h1>

<div align="center">

[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20iOS%20%7C%20Linux%20%7C%20Windows%20%7C%20macOS%20%7C%20Web-lightgrey)](https://github.com/Skelomorph/Suwayomi-Tsumiru/releases)
[![License: MPL-2.0](https://img.shields.io/badge/license-MPL--2.0-blue)](LICENSE)
[![Latest release](https://img.shields.io/github/v/release/Skelomorph/Suwayomi-Tsumiru?label=release)](https://github.com/Skelomorph/Suwayomi-Tsumiru/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/Skelomorph/Suwayomi-Tsumiru/total?label=downloads)](https://github.com/Skelomorph/Suwayomi-Tsumiru/releases)
[![Upstream translation status](https://hosted.weblate.org/widget/suwayomi/suwayomi-tsumiru/svg-badge.svg)](https://hosted.weblate.org/engage/suwayomi/)

</div>

<p align="center">A manga and webtoon reader for your Suwayomi server</p>

> *Tsumiru* (積みる) takes the 積, "pile up", from *tsundoku* (積ん読), the Japanese habit of buying books faster than you can read them. It swaps the "read" for *miru*, "to look".

> [!IMPORTANT]
> This is the **Tsumiru Mod fork**. Mod features, install steps and build instructions are in **[Fork notes: Tsumiru Mod](#fork-notes-tsumiru-mod-unofficial-fork)** below. The original stock app documentation is kept below for reference under **[Upstream notes: Tsumiru](#upstream-notes-tsumiru-original-project)**.

## Fork notes: Tsumiru Mod (unofficial fork)

This repository is an **unofficial community mod** of [Tsumiru](https://github.com/Suwayomi/Suwayomi-Tsumiru). It is not affiliated with or endorsed by the upstream Tsumiru, Suwayomi, or Mihon projects. All original code and features come from those projects — please support and star the upstream source:

- **Upstream client (Tsumiru):** https://github.com/Suwayomi/Suwayomi-Tsumiru
- **Upstream server (Suwayomi-Server):** https://github.com/Suwayomi/Suwayomi-Server
- **Paired server mod fork:** https://github.com/Skelomorph/Suwayomi-Server
- **Original inspiration (Tachidesk-Sorayomi / Mihon):** https://github.com/Suwayomi/Tachidesk-Sorayomi and https://github.com/mihonapp/mihon

Inherited Tsumiru features include offline chapter downloads and reading, the webtoon reader with pinch-to-zoom, guided server setup, incognito mode, 13 themes + custom accent/AMOLED, server login (`simple_login`/`ui_login`) with secure credential storage, library sorting/filtering and bulk downloads, plus Mihon/Tachibk-compatible server backups. See the [Upstream notes: Tsumiru](#upstream-notes-tsumiru-original-project) below for the full upstream feature list.

| Tracking | Value |
| --- | --- |
| Fork release | `v1.8.0-mod.4.2` (app version `1.8.0-mod.4.2+6008`) |
| Upstream baseline | `Suwayomi/Suwayomi-Tsumiru` `main` @ `df7f9ca5` (2026-12-27) |
| Fork docs updated | 2026-12-29 |
| Changelog | [CHANGELOG-mod.md](CHANGELOG-mod.md) |

### Features added by this mod

- **Security & privacy** (Settings → Security & privacy): PIN app lock with salted hash in secure storage, biometric unlock, automatic lock on backgrounding, hidden app-switcher/screenshot previews (Android `FLAG_SECURE`, iOS app-switcher blur + privacy cover).
- **Scheduled device backups** (Settings → Backup): automatic local backups with configurable interval and retention, "Back up now", saved WebDAV settings and optional automatic WebDAV upload; restore is staged and applied on next launch.
- **Per-series overrides** (library cover menu → Series overrides): mute new-chapter notifications and exclude a series from background catch-up/keep-rule downloads. Reader mode/layout/orientation/tap overrides are available per series in the reader settings menu.
- **Queue scheduling limits** (Settings → Downloads): max queued chapters and a background download time window (stops active downloads when the window closes and resumes at the next window).
- **Local files** (Settings → Local files): add and read CBZ/ZIP comics (lazy per-page decompression) and PDF files stored on the device.
- **Install notes & server-fork link** in About.
- **Server Mod integration**: launch/manual/periodic device sync (downloaded/failed/queued/downloading chapters, current progress, per-series keep rules, storage usage/free, client version, state-hash delta heartbeat) to the paired Suwayomi Server Mod API, failure reporting with server-side retry, and a Settings → Devices & sync screen showing each device's online/storage/progress state, server compatibility summary, configurable sync frequency (manual/30s/60s/5m), auto-refresh, device removal, and merged cross-device state. Keep rules set on one device propagate to other synced devices and are fetched/reconciled automatically. Optional "Download chapters saved on other devices" queues missing chapters automatically (up to 25 per sync, respecting per-series background-download opt-outs), with a manual button on Devices & sync. Default local transfer queue cap is 50 chapters (configurable).
- **Queue-friendly retries**: chapters waiting on the server download queue stay queued/resumable instead of becoming Failed; background retry budgets no longer create false terminal errors.
- **Retry All** buttons on the series page and On Device screens.
- **Force clear download locks** (Settings → Advanced) without deleting anything.
- **Local Backup & Restore** with device-named `.tsumiru.zip` files and WebDAV upload.
- **Fork update channel**: in-app update checks point to `Skelomorph/Suwayomi-Tsumiru`.
- **Android build variants**: same package ID (`io.github.aaronbamblett.tsumiru`, labeled **Tsumiru Mod**) or side-by-side (`io.github.aaronbamblett.tsumiru.mod`, labeled **Tsumiru Mod Side**).
- **iOS build variants**: unsigned IPAs for same bundle ID (`com.suwayomi.tachideskSorayomi`, labeled **Tsumiru Mod**) or side-by-side (`com.suwayomi.tachideskSorayomi.mod`, labeled **Tsumiru Mod Side**).

### Install Tsumiru Mod

**Android**
1. Download one of the APKs from the fork's [Releases](https://github.com/Skelomorph/Suwayomi-Tsumiru/releases/latest):
   - `tsumiru-mod-sidebyside.apk` (`io.github.aaronbamblett.tsumiru.mod`) — recommended; installs alongside the stock Tsumiru app without replacing it.
   - `tsumiru-mod-sameid.apk` (`io.github.aaronbamblett.tsumiru`) — uses the stock package ID. Official release APKs are production-signed by CI, but still back up first (Settings → Backup → device backup), uninstall the stock app if Android rejects the update due to a signing-key mismatch, install this APK, then restore.
2. Allow install from your browser/file manager if Android asks.

**iOS**
1. Download one of the unsigned IPAs from the fork's [Releases](https://github.com/Skelomorph/Suwayomi-Tsumiru/releases/latest):
   - `tsumiru-mod-unsigned-sidebyside.ipa` (`com.suwayomi.tachideskSorayomi.mod`) — recommended; installs alongside the stock Tsumiru app.
   - `tsumiru-mod-unsigned-sameid.ipa` (`com.suwayomi.tachideskSorayomi`) — uses the stock bundle ID; it cannot coexist with the App Store Tsumiru app, so back up and uninstall the stock app first.
2. Sign and install it with SideStore or AltStore (or TrollStore where supported). The side-by-side app is labeled **Tsumiru Mod Side**; the same-ID app is labeled **Tsumiru Mod**.

**Server**
1. Run a Suwayomi server; for the paired server-side features and fixes use the [Suwayomi Server Mod fork](https://github.com/Skelomorph/Suwayomi-Server). Quick Docker install:
   ```bash
   docker run -d --name suwayomi-mod -p 4567:4567 \
     -v suwayomi-mod-data:/home/suwayomi/.local/share/Tachidesk \
     ghcr.io/skelomorph/suwayomi-server:latest
   ```
   Compose, default settings and upgrade notes are in the server fork's README.
2. In Tsumiru Mod, enter your server address and log in with your server credentials.

**Build from source**
```bash
git clone -b mod-tweaks https://github.com/Skelomorph/Suwayomi-Tsumiru.git
cd Suwayomi-Tsumiru
flutter pub get
flutter gen-l10n
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test   # run on macOS/Linux; Windows lacks the MSVC toolchain needed by pdfrx
flutter build apk --release
```
Copy the built `build/app/outputs/flutter-apk/app-release.apk` to `tsumiru-mod-sameid.apk`; build the side-by-side APK next (it overwrites the same output file):
```bash
flutter build apk --release --android-project-arg=sideBySide=1
cp build/app/outputs/flutter-apk/app-release.apk ../tsumiru-mod-sidebyside.apk
```
For the two unsigned iOS IPAs on macOS:
```bash
flutter build ios --release --no-codesign
# package build/ios/iphoneos/Runner.app as Payload/Runner.app in Payload/Runner.app -> tsumiru-mod-unsigned-sameid.ipa
FLUTTER_XCODE_PRODUCT_BUNDLE_IDENTIFIER=com.suwayomi.tachideskSorayomi.mod \
  flutter build ios --release --no-codesign
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName 'Tsumiru Mod Side'" build/ios/iphoneos/Runner.app/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleName 'Tsumiru Mod Side'" build/ios/iphoneos/Runner.app/Info.plist
# package again -> tsumiru-mod-unsigned-sidebyside.ipa
```
The generated router/l10n files are gitignored, so `build_runner` must run once after cloning (or after changing routes/providers). The mod targets Flutter 3.50.4 and Android minSdk 24 / iOS 15.0. Android signing is configured via `android/key.properties` (see `CONTRIBUTING.md`); use the CI workflow for production-signed release APKs. iOS builds require Xcode with the iOS platform installed; the AppCompat theme and `USE_BIOMETRIC` permission support BiometricPrompt. Full release steps are in [RELEASING.md](RELEASING.md) and changes are listed in [CHANGELOG-mod.md](CHANGELOG-mod.md).

---

## Upstream notes: Tsumiru (original project)

> [!NOTE]
> Everything below this heading is the **original upstream stock Tsumiru documentation**, inherited from [Suwayomi/Suwayomi-Tsumiru](https://github.com/Suwayomi/Suwayomi-Tsumiru). It is kept for reference and describes the stock app, not the mod. For Tsumiru Mod use the Fork notes above and the fork [Releases](https://github.com/Skelomorph/Suwayomi-Tsumiru/releases/latest).
>
> Snapshot baseline: upstream `main` @ `df7f9ca5` (2026-12-27).

## About

Tsumiru is a client for [Suwayomi-Server](https://github.com/Suwayomi/Suwayomi-Server), so [you'll need a server running first](https://github.com/Suwayomi/Suwayomi-Server#downloading-and-running-the-app). Your library and reading progress are stored on the server, and Tsumiru reads them on Android, iOS, Linux, Windows, macOS or the web. Guides and the FAQ are at [tsumiru.app](https://tsumiru.app).

## Screenshots

<img src="./.github/readme-images/phone-series-framed.png" alt="A series page on Android" width="26%"/> <img src="flatpak/screenshots/02-series.png" alt="A series page on desktop" width="71%"/>

## Features

- **Offline reading.** Download chapters to your device and read them without a connection. When the server is unreachable, Tsumiru opens the copies on your device.
- **Webtoon reader.** Chapters scroll into each other, and pinch-to-zoom keeps working mid-scroll.
- **Guided setup.** The first launch looks for your server on the local network and connects to it.
- **Incognito mode.** Read without adding to your history. Library categories can be hidden too.
- **Themes.** 13 built-in themes, a custom accent colour and a pure black mode for OLED screens.
- **Server login.** Supports the server's `simple_login` and `ui_login` modes and keeps credentials in the device's secure storage.
- **Library tools.** Sort by last read, latest chapter or chapter count, filter by status and bookmarks, and download chapter ranges in bulk.

## Download

> [!NOTE]
> This section is inherited from upstream Tsumiru and its links point to the **stock upstream project**. For **Tsumiru Mod**, use the fork [Releases](https://github.com/Skelomorph/Suwayomi-Tsumiru/releases/latest) assets described under [Install Tsumiru Mod](#install-tsumiru-mod) above.

You need a running [Suwayomi-Server](https://github.com/Suwayomi/Suwayomi-Server) (or the paired [Suwayomi Server Mod fork](https://github.com/Skelomorph/Suwayomi-Server)) that your device can reach. The upstream [download page](https://tsumiru.app/download/) has install steps for each platform.

### Android

<a href="https://apps.obtainium.imranr.dev/redirect?r=obtainium://app/%7B%22id%22%3A%22io.github.aaronbamblett.tsumiru%22%2C%22url%22%3A%22https%3A%2F%2Fgithub.com%2FSuwayomi%2FSuwayomi-Tsumiru%22%2C%22author%22%3A%22Suwayomi%22%2C%22name%22%3A%22Tsumiru%22%7D"><img src=".github/readme-images/badge_obtainium.png" alt="Get it on Obtainium" height="60"/></a>
<a href="https://github.com/Suwayomi/Suwayomi-Tsumiru/releases/latest"><img src="https://raw.githubusercontent.com/Kunzisoft/Github-badge/main/get-it-on-github.png" alt="Get it on GitHub" height="60"/></a>

Obtainium installs new releases straight from GitHub. Or grab the APK from [Releases](https://github.com/Suwayomi/Suwayomi-Tsumiru/releases/latest).

### iOS

<a href="https://tsumiru.app/open.html?r=sidestore%3A%2F%2Fsource%3Furl%3Dhttps%3A%2F%2Ftsumiru.app%2Fapps.json"><img src=".github/readme-images/get-it-on-sidestore.png" alt="Get it on SideStore" height="60"/></a>
<a href="https://tsumiru.app/open.html?r=altstore%3A%2F%2Fsource%3Furl%3Dhttps%3A%2F%2Ftsumiru.app%2Fapps.json"><img src=".github/readme-images/get-it-on-altstore.png" alt="Get it on AltStore" height="60"/></a>
<a href="https://tsumiru.app/open.html?r=feather%3A%2F%2Fsource%2Fhttps%3A%2F%2Ftsumiru.app%2Fapps.json"><img src=".github/readme-images/get-it-on-feather.png" alt="Get it on Feather" height="60"/></a>

The build is unsigned, so it has to be sideloaded. Each badge adds the Tsumiru source to that app, so new releases show up there. For TrollStore, grab the .ipa from [Releases](https://github.com/Suwayomi/Suwayomi-Tsumiru/releases/latest). See the [iOS guide](https://tsumiru.app/docs/guides/install-ios).

### Linux

```bash
flatpak remote-add --if-not-exists tsumiru https://flatpak.tsumiru.app/index.flatpakrepo
flatpak install tsumiru app.tsumiru.Tsumiru
```

The Flatpak updates itself. Existing installs keep receiving updates under `io.github.aaronbamblett.tsumiru`. An AppImage is also on [Releases](https://github.com/Suwayomi/Suwayomi-Tsumiru/releases/latest).

### Windows, macOS and web

<a href="https://github.com/Suwayomi/Suwayomi-Tsumiru/releases/latest"><img src="https://raw.githubusercontent.com/Kunzisoft/Github-badge/main/get-it-on-github.png" alt="Get it on GitHub" height="60"/></a>

Download the build for your platform from Releases.

## Translations

Tsumiru is translated on [Hosted Weblate](https://hosted.weblate.org/projects/suwayomi/suwayomi-tsumiru/). Pick your language there to fix or add translations; changes come back to this repo as pull requests.

<a href="https://hosted.weblate.org/engage/suwayomi/">
  <img src="https://hosted.weblate.org/widget/suwayomi/suwayomi-tsumiru/multi-auto.svg" alt="Translation status" />
</a>

## Contributing

Pull requests are welcome. For larger changes, open an issue first so we can talk it through. Build steps are in the [contributing guide](CONTRIBUTING.md).

## Related projects

- [Suwayomi-Server](https://github.com/Suwayomi/Suwayomi-Server): the server Tsumiru connects to. It runs the sources and extensions and stores your library.
- [Suwayomi-Server-docker](https://github.com/Suwayomi/Suwayomi-Server-docker): the official Docker image, the quickest way to run the server on a home server or NAS.

## Contributors

Thank you to everyone who has contributed to Tsumiru and to Tachidesk-Sorayomi before it.

<a href="https://github.com/Suwayomi/Suwayomi-Tsumiru/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=Suwayomi/Suwayomi-Tsumiru" alt="Tsumiru contributors" width="800"/>
</a>

## Disclaimer

Tsumiru hosts no content and has no affiliation with any content provider. It shows what your own Suwayomi server provides.

## Credits and license

Tsumiru started as a fork of [Tachidesk-Sorayomi](https://github.com/Suwayomi/Tachidesk-Sorayomi) and depends on [Suwayomi-Server](https://github.com/Suwayomi/Suwayomi-Server). Thanks to everyone who built and maintains both.

The app typeface is [Inter](https://github.com/rsms/inter) by Rasmus Andersson, bundled (Regular, Medium, SemiBold) under the SIL Open Font License 1.1. See [assets/fonts/inter/OFL.txt](assets/fonts/inter/OFL.txt). It is also registered with the app's licence list at startup, like the Font Awesome licence.

Licensed under the [Mozilla Public License 2.0](LICENSE). Source files keep their MPL-2.0 headers.
