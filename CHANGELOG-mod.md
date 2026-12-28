# Tsumiru Mod Changelog

Unofficial community mod. Pairs with **Suwayomi Server Mod**: https://github.com/Skelomorph/Suwayomi-Server

## 1.8.0-mod.1

### New Features
- **Retry All** buttons: series page chapter list, On Device series chapter screen, and On Device main screen (all failed chapters across kept series).
- **Force clear download locks** in Settings → Advanced, with confirmation dialog explaining that it stops the background worker, clears stuck lock files, and restarts scheduling without deleting anything.
- **Local Backup & Restore** settings section: device name profile, export/import device-named `*.tsumiru.zip` backups (settings, keep rules/offline database), and **Upload backup to WebDAV** (pCloud/Nextcloud/ownCloud). Restore note explains that server backup restore (Mihon/Tachibk) imports into the connected Suwayomi server, not just the app.

### Bug Fixes
- Chapters waiting on the server download queue are no longer marked **Failed** after repeated server-fetch attempts; they stay Queued/resumable.
- Background retry budgets no longer turn temporary server/source failures into terminal chapter errors.

### Changes / Improvements
- Renamed app label to **Tsumiru Mod**; forked versioning `1.8.0-mod.x+60xx`.
- In-app updater now checks fork releases at `Skelomorph/Suwayomi-Tsumiru` and points release links at the fork.
- Android builds: two variants — same package ID (`io.github.aaronbamblett.tsumiru`, manual migration required over stock) and side-by-side ID (`io.github.aaronbamblett.tsumiru.mod`).
- iOS build: unsigned IPA for SideStore/AltStore sideloading.

### Upgrade / Migration Notes
- Same-ID APK cannot install over the stock signed app; back up first (ADB backup) then uninstall/reinstall/restore.
- Side-by-side APK installs alongside stock; settings can be transferred via local Backup & Restore.
- No personal data is stored in this repository or its build artifacts.

### Install Notes (short)
- Android: download the APK matching your preference; allow install from browser/file manager if prompted.
- iOS: download the unsigned IPA and sign/install with SideStore or AltStore.

Full compatibility and setup notes: see the repository README.
