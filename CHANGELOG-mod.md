# Tsumiru Mod Changelog

Unofficial community mod. Pairs with **Suwayomi Server Mod**: https://github.com/Skelomorph/Suwayomi-Server

## 1.8.1-mod.5.5 - 2027-01-01

Backlog review: all completed items are archived; #23 (self-hosted runner / GitHub Actions hardening) remains deferred/on hold by user per `HomeLab/docs/suwayomi-backlog.md`. No open in-scope backlog items.

### New Features
- **Separate download filters**: chapter and library filters now distinguish **Server / archive** downloads (**Downloaded** / **Not downloaded**) from **On device** downloads (**On device** / **Not on device**); the chapter on-device filter is saved per series on the device.
- **Blocked sources troubleshooting**: expanding **Blocked sources** on the Downloads Server tab loads failing chapter, stage, error, root cause and failure count, with **Clear park & retry** and **Skip chapter & retry** buttons and a diagnostics dialog with the top stack frames.
- **Server-controlled device limits**: the server sets active series and chapters per device, pending chapters per series, and device queue size; clients default to unlimited only when the server provides no limits and cannot exceed the server's limits.
- **Force resync**: an administrator can ask all devices on an account to resync; each device reapplies keep rules, sends full state, and rebuilds download requests on its next sync.
- **Keep-on-Device full request**: setting a keep rule queues every needed chapter to the server in one batch, with no client-side per-series or rolling queue cap; the server decides pacing and source priority.
- **Archive-aware downloads**: archived chapters download directly without waiting behind source queue limits, restored copies are cleaned up after device confirmation, and archive outages show a clear banner and wait instead of falling back to sources.
- **Automatic device-download retry**: failed device chapters retry automatically after six hours while the app is active; **Retry all** remains available.
- **Upstream Tsumiru 1.8.1**: chapter filters are saved per series; notifications can be muted for one series; chapters from Local sources copy straight to the device without a server download; series with missing chapters can be migrated; library search checks authors and tags first; owned series open from suggestions with full-width failed covers; failed device chapters can be retried individually or all at once; Simple Login signs back in automatically; keep passed long-strip pages in memory and stop long-strip taps from turning the page while moving; hide the empty Default tab and fix adding from History.

### Improvements
- **Blocked sources dropdown**: blocked sources on the Downloads Server tab appear in a collapsed dropdown with the count always visible and the source name, reason, and paused-until details inside.
- **Server downloads layout and progress**: active rows show source name, downloaded chapter count, downloaded/total chapters with percent, and **Downloading** / **Page X/Y** / **Z%**; compact toggle/search sizing and no reserved empty hover actions keep status text readable on tablets; failed or stuck downloads stay in a collapsed dropdown with **Retry all** in the header.
- **Faster, steadier device downloads**: interleaved scheduling (4 series × 2 chapters), automatic queue refill when a series drains, improved transfer scheduling and retry handling, and no scroll jump when starting a download.
- **Keep-rule backfill and sync**: bounded rotation/backfill budget, keep-rule catch-up refill when the device queue drains, and improved cross-device rule sync and recovery from stalled or failed downloads.
- **Offline storage switch recovery**: recover offline storage after SD-card location switches and guard background replay during storage swaps.
- **Automatic library updates** now default to every four hours.
- **Both build variants** (same-ID and side-by-side) use the **Tsumiru Mod** label.

### Bug Fixes
- **Active On Device stale rows**: shows only chapters with live progress; stale pending rows from an interrupted run return to the queue when the download service stops, and a busy download lock during final replay is retried instead of leaving rows stuck.
- **Page `?/?` on Server tab**: downloading rows refresh when the chapter page count becomes known instead of staying at `Page ?/?`.
- **Blocked sources disappearing**: transient summary-query failures no longer disable the richer `parkedSources` query for the session; only a server that rejects `parkedSources` falls back.
- **Stale `Downloading` rows**: full queue snapshots replace the local map and same-position progress updates promote queued chapters to downloading.
- **Download callback lifecycle**: download callbacks no longer keep disposed providers after navigation.
- Version bumped to `1.8.1-mod.5.5+6015`.
## 1.8.0-mod.4.3 - 2026-12-31

- [Feature] Added **Active Server** and **Active On Device** tabs to Downloads, showing only chapters currently downloading with progress.
- [Improvement] Queued downloads are grouped by source and collapsed by default; active downloads stay at the top.
- [Improvement] Reduced redraws and database work for large download queues.
- [Feature] Added paused and blocked-source states, per-source pause/resume controls, and **Retry all** for failed or stuck downloads.
- [Improvement] Keep-rule series outside the recent updates list are revisited in rotation so downloads enqueue automatically.
- [Bug] Improved Active Server refresh recovery after server restarts.
- [Bug] Keep-rule changes are no longer ignored when the automatic server request allowance is full.
- [Bug] Fixed the Side app label to **Tsumiru Mod**.

## 1.8.0-mod.4.2 - 2026-12-30

- [Bug] Fixed repeated "queue full" notices during bulk retry or download actions; one notice is shown per batch.
- [Bug] Bulk actions respect remaining queue space instead of failing chapter by chapter.

## 1.8.0-mod.4.1 - 2026-12-30

- [Bug] Automatic server requests for keep rules were limited to a rolling batch so large rulesets did not flood the server; user-initiated downloads were never limited.
- [Bug] The app now recovers automatically from temporary server unreachable states and timeouts.

## 1.8.0-mod.4.0 - 2026-12-29

- [Feature] **Devices & sync:** filter and search devices, inspect per-series state, retry failures on a device, and rename devices.
- [Feature] **Sync and download power policies:** sync only on Wi-Fi, download only while charging, and pause on battery saver.
- [Feature] iPads now report total and free storage like Android devices.
- [Feature] Keep-rule conflicts now resolve by newest edit across devices even with clock differences.
- [Feature] Downloads respect server retry-after responses instead of retrying immediately.
- [Compatibility] Full feature set with Server Mod 3.0; sync works with Server Mod 2.x and 1.1; stock servers keep the app usable without mod sync.

## 1.8.0-mod.3.0 - 2026-12-29

- [Feature] Server compatibility summary in Devices & sync with graceful fallback on older servers.
- [Feature] Periodic sync and sync frequency control, with device-list auto-refresh while the screen is open.
- [Feature] Richer device status: online state, queued/downloading counts, current chapter and progress, client version, storage, and stale-device removal.
- [Change] Default device transfer queue limit is 50 chapters and remains configurable.
- [Improvement] Server activity can identify which device transferred pages.
- [Compatibility] Full feature set with Server Mod 2; basic sync/keep rules with 1.x; stock servers remain usable.

## 1.8.0-mod.2.2 - 2026-12-29

- [Bug] Cross-device keep-rule sync now applies the newest rule on each device and reconciles downloads to match.
- [Bug] Downloading missing chapters from another device resolves chapter details from the server instead of skipping unavailable entries.

## 1.8.0-mod.2.1 - 2026-12-28

- [Bug] Fixed Settings on tablets and desktop layouts so Security & privacy, Local files, and Devices & sync appear in the wide-screen sidebar and open correctly.

## 1.8.0-mod.2 - 2026-12-28

- [Security] Added PIN app lock, biometric unlock, automatic lock when leaving the app, and recent-app/screenshot privacy protection.
- [Feature] Scheduled local device backups with selectable interval and retention, **Back up now**, and optional WebDAV upload.
- [Feature] Per-series overrides to mute new-chapter notifications or exclude a series from background downloads and catch-up.
- [Feature] Queue scheduling: maximum queued chapters and a background download time window.
- [Feature] Local files: add and read CBZ/ZIP comics and PDF files from the device.
- [Feature] Devices & sync integration with device storage/download state, cross-device chapter status, optional automatic download of missing chapters, and a manual download button.
- [Feature] About screen with install notes, variant guidance, and server-pairing links.
- [Bug] App lock now fails closed if secure storage is unavailable.
- [Bug] Backup restore staging avoids closing the live database mid-session.
- [Improvement] CBZ pages load lazily to reduce memory use.
- [Improvement] Privacy protection follows the **Hide recents** setting on Android and iOS.
- [Bug] Backups and restore work with account-scoped storage.
- [Bug] Device sync works with Basic auth and servers hosted under a subpath.
- [Bug] Download time windows stop active downloads when closed and resume on schedule.
- [Bug] Queue limits are checked before starting downloads and explained when full.
- [Bug] Improved biometric compatibility on older Android versions and safer local-file imports.

## 1.8.0-mod.1 - 2026-12-28

- [Feature] **Retry All** actions across series and On Device screens.
- [Feature] **Force clear download locks** in Advanced settings to recover stalled background work without deleting files.
- [Feature] Local Backup & Restore with device profiles, export/import, and optional WebDAV upload.
- [Bug] Chapters waiting on the server queue no longer become Failed after temporary server or source errors.
- [Bug] Background retry limits no longer turn temporary failures into permanent chapter errors.
- [Change] Fork versioning and in-app update links point to the Tsumiru Mod fork.
- [Note] Android ships same-ID and side-by-side variants; iOS ships unsigned IPAs for sideloading.
