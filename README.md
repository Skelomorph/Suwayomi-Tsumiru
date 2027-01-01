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
| Fork release | `v1.8.1-mod.5.5` |
| Upstream baseline | `Suwayomi/Suwayomi-Tsumiru` `main` @ `e07970e0` (2026-12-31, includes `v1.8.1`) |
| Fork docs updated | 2027-01-01 |
| Changelog | [CHANGELOG-mod.md](CHANGELOG-mod.md) |

### Features added by this mod

- **Security & privacy** (Settings -> Security & privacy): PIN app lock, biometric unlock, automatic lock when leaving the app, and hidden app-switcher/screenshot previews.
- **Scheduled device backups** (Settings -> Backup): automatic local backups with configurable interval and retention, **Back up now**, and optional WebDAV upload; restore is staged and applied on next launch.
- **Per-series overrides** (library cover menu -> Series overrides): mute new-chapter notifications and exclude a series from background catch-up/keep-rule downloads.
- **Queue scheduling** (Settings -> Downloads): maximum queued chapters and a background download time window. Server-provided limits remain authoritative.
- **Local files** (Settings -> Local files): add and read CBZ/ZIP comics and PDF files from the device.
- **Server Mod integration**: cross-device device sync (download state, progress, storage, keep rules), failure reporting, server compatibility summary, configurable sync frequency, device management, and optional automatic download of chapters saved on other devices.
- **Keep-on-Device on the server**: keep-rule selections send all needed chapters to the server in one batch; source pacing and queue limits are controlled by the server, not the client.
- **Server-controlled device limits**: server settings govern device download concurrency, pending chapters per series, and device queue size; clients cannot override them.
- **Force resync**: server administrators can ask all devices on an account to reapply keep rules and rebuild their queue on the next sync.
- **Archive-aware downloads**: archived chapters download directly without waiting in the source queue, restored copies are cleaned up after device confirmation, and archive outages show a clear banner.
- **Blocked sources troubleshooting**: expanding **Blocked sources** on the Downloads Server tab shows failing chapter, stage, error, root cause and failure count, with **Clear park & retry** and **Skip chapter & retry** actions plus a stack dialog.
- **Separate download filters**: chapter and library filters distinguish **Server / archive** (`Downloaded` / `Not downloaded`) from **On device** (`On device` / `Not on device`); the chapter on-device filter is saved per series on the device.
- **Queue-friendly retries**: chapters waiting on the server queue stay queued/resumable, failed on-device chapters retry automatically after six hours, and **Retry all** remains available.
- **Clearer Server downloads**: active rows show source name, downloaded chapter count, and a three-line status (**Downloading**, **Page X/Y**, **Z%**); **Active Server** and **Active On Device** tabs list current transfers; failed or stuck downloads are in a collapsed dropdown showing the count.
- **Force clear download locks** (Settings -> Advanced) and **Local Backup & Restore** with WebDAV upload.
- **Fork update channel**: in-app update checks point to `Skelomorph/Suwayomi-Tsumiru`.
- **Android build variants**: same package ID (`io.github.aaronbamblett.tsumiru`) or side-by-side package ID (`io.github.aaronbamblett.tsumiru.mod`); both are labeled **Tsumiru Mod**.
- **iOS build variants**: unsigned IPAs for same bundle ID (`com.suwayomi.tachideskSorayomi`) or side-by-side bundle ID (`com.suwayomi.tachideskSorayomi.mod`); both are labeled **Tsumiru Mod**.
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
2. Sign and install it with SideStore or AltStore (or TrollStore where supported). The side-by-side app is labeled **Tsumiru Mod**; the same-ID app is labeled **Tsumiru Mod**.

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
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName 'Tsumiru Mod'" build/ios/iphoneos/Runner.app/Info.plist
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
