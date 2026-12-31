# Tsumiru Mod Changelog

Unofficial community mod. Pairs with **Suwayomi Server Mod**: https://github.com/Skelomorph/Suwayomi-Server

## Unreleased (branch test build; no formal release during freeze)

Backlog review: #25 archive-outage resilience completed and verified; remaining resilience follow-ups recorded as #26-#29 in `HomeLab/docs/suwayomi-backlog.md`; #14 and #23 remain deferred.

- **Download source labels:** Downloads → Server tab queue rows and the Active Server tab now show `Source: <source name>` under each series/chapter (download fragment now selects `manga.source.name`); Active On Device remains unchanged.
- **Automatic retry of Failed device chapters (6 hours):** terminal Failed on-device chapters now store `failedAt` (offline DB schema v24; existing error rows migrate from `updated_at`) and are automatically re-queued once 6 hours have elapsed (`retryDueFailedChapters`), bounded by remaining queue room and skipped while downloads are paused. Checks run shortly after session start, every 10 minutes while the app is active, and at the end of each keep-rule catch-up pass; a retry that fails again gets a fresh 6-hour window. Manual `Retry all` remains available. (iOS suspends timers in the background, so the check runs when the app is active/resumed; the background WorkManager catch-up still excludes Failed chapters.)
- **Server-to-device archive fast path:** archived chapters are now pulled directly to the device (server lazy-restores the archived CBZ on page request) and no longer wait behind the 12-chapter / 3-per-series source download queue budget. The reconciler uses the server's archived chapter list (`GET /api/v1/mod/archive/chapters`) so archived keep-rule chapters queue directly on device; non-archived chapters keep the paced source queue. Catch-up refills automatically when the on-device queue drains (the 50-chapter cap no longer stalls further keep-rule work), auto-queueing is capped at 3 pending chapters per series and the download coordinators (main/iOS and Android worker) schedule 4 series at a time with up to 2 chapters per series (8 concurrent chapters max), so device downloads span multiple series instead of filling the queue from one, and download callbacks use the container `read` instead of a provider `ref` to avoid disposed-provider errors during rebuilds. New `offline_archive_chapters.dart` with a short-TTL archive-id cache.
- **Faster device transfers:** on-device downloads run up to 3 chapters concurrently with page concurrency defaulting to **4** (was 1, configurable 1-8) on both the main/iOS download coordinator and the Android background worker (which now reads the same setting instead of a hardcoded 1). "Active On Device" now shows all in-flight chapters.
- **Early archive-copy cleanup confirmation:** after an archived chapter finishes downloading to the device, the client batches the newly completed chapter IDs (2-second debounce, persisted outbox, retried on failure) and sends `POST /api/v1/mod/archive/confirm`; the server forwards to the archive service to purge its restored copy immediately instead of waiting for the 20-minute keep window. Servers without the endpoint clear the outbox silently.
- **Archive unavailable banner/status:** polls `GET /api/v1/mod/archive/status` every 15 s and shows a persistent `ArchiveUnavailableBanner` in the app shell ("Archive unavailable - downloads are waiting"; archived chapters are not re-fetched from sources, with server reason and retry). Existing queued rows show the server's `ARCHIVE_UNAVAILABLE` message; banner clears automatically when the server reports the archive is available again. Poller is cancellation-safe for widget tests.
- **Keep-rule catch-up fixes (Peanut Soup):** `selectKeepRuleBackfill` now rotates stale keep-rule series from the cursor instead of always reprocessing the lowest 10 IDs (series 331 Peanut Soup was starved); `pruneServerEnqueuePending` now drops pending obligations for parked/blocked sources and throttled queue rows so the 12-chapter rolling server-enqueue budget frees up for healthy sources.
- **Chapter scroll reset fix:** single-chapter updates in small-screen series details now refresh only the chapter list (`onListRefresh`) instead of reloading the whole manga page, so tapping download-to-device no longer jumps to the top.
- **Library update default:** enabling automatic updates now defaults to **4 hours** (was 12).
- **Side label rename + migration builds:** Both same-ID and Side variants continue to be generated (workflow/nightly restored explicitly for iPad migration); Side app label is now **Tsumiru Mod** on Android/iOS (same-ID label also Tsumiru Mod; bundle/package IDs unchanged — `.mod` Side, original ID same-ID). Install policy: **Side only** on Active3 and iPad (iPad both apps uninstalled, Side IPA reinstalled alone; Active3 Side only, non-Side package uninstalled); same-ID artifacts are generated but not installed.
- **Tests:** `archive_status_test.dart` covers parsing/warning rules; full Flutter suite on upgraded macOS build VM (8 vCPU/12 GB).
- **CI:** `Mod Build` Android and iOS jobs now target the self-hosted macOS runner (`self-hosted, macOS, X64, macos-build`) with bash/native signing setup; signing keystore remains in GitHub repo secrets and is decoded only during the job, then removed. W11-1 runner deprecated/removed.

## 1.8.0-mod.4.3 - 2026-12-31

Backlog review: #20 keep-rule backfill, #12 performance, and #21/#24 build/label verification are complete; #14 and #23 remain deferred by user per `HomeLab/docs/suwayomi-backlog.md`.

### Features
- **Downloads Active tabs**: added **Active Server** and **Active On Device** tabs to the Downloads page. They list only the chapters currently downloading, showing the series name, chapter name, and % progress with a progress bar. Active Server reuses the existing live server queue map (no extra server request); Active On Device uses a targeted local database query plus live page progress.
- **Server downloads tab layout**: active downloads are always shown at the top; queued chapters are collapsed by default in a Queued section with per-source collapsible groups (lazy sliver lists, so expanding one source does not build the rest).

### Performance
- Offline queue-full skips no longer log repeated stack traces and reconciliation stops once the device queue cap is reached.
- Queue-cap checks use SQL counts instead of loading pending chapter rows; pending state watchers select only needed columns; Android worker page events use cached chapter generations instead of a database read per page.
- Server download progress updates are isolated in `downloadsProgressProvider`: progress ticks no longer copy/re-sort the queue map or rebuild the Downloads screen. Active Server polls a lightweight `downloadQueueSummary` query on newer servers (falling back to the full queue on older servers); the full queue now loads only on the Server tab.
- Reader download-ahead watches only queue presence instead of rebuilding on every progress tick.
- Offline DB migration 23 resets stale `downloading` rows to `queued`; a trim banner on the On-device tab safely trims excess unpinned queued chapters to the configured cap without deleting downloaded files.
- `.github/workflows/nightly-prerelease.yml`: nightly `nightly-YYYYMMDD-<sha>` pre-release when commits changed (APKs), keeping the newest two; formal releases remain `v*` only.
- **Per-source pause + error wording (items 13/14/16):** Server tab shows a Paused sources section (resume, pending count, paused-until) and a per-source menu (Pause 1/3/5/7 days / Resume now); queue error/parked rows show structured server error wording with Retry now; client honors Retry-After on 503 cooldowns; on-device page/chapter concurrency default capped to 1; source summary polling includes paused/pending data with old-server fallback.
- **Blocked sources, Retry all, keep-rule dedupe (items 6/7a/8):** Server tab shows a **Blocked sources** section with each parked source's reason/retry message and keeps paused/blocked sections visible even when the active queue is empty; failed/stuck rows show a count with a **Retry all** action; automatic keep-rule catch-up skips chapters already in the server queue and skips candidates from parked sources (explicit user downloads still bypass); queue-summary parsing supports servers without `parkedSources` via fallback.
- **Active Server polling resilience:** the 2 s queue-summary stream now retries transient failures and keeps the last value instead of terminating and falling back to a stale full-queue map (which could leave iPad stuck on an old chapter after a server restart); only an initial unsupported-server failure falls back. Added regression test.
- **Keep-rule backfill:** keep-rule series outside the recent Updates-feed window are revisited in a bounded rotation (up to 10 per catch-up pass), prioritizing series whose local chapter count is behind the server count, so **Download All Unread** and other keep rules auto-enqueue missing chapters without opening the manga page; added backfill selection tests.
- **Scrolling/Downloads performance:** disabled fade-in animations for dense Library/Download thumbnails, limited Library badge rebuilds to changed offline membership, deduplicated the On-device series stream to avoid whole-list rebuilds on no-op DB writes, and raised the decoded image cache item cap to 2000 under the existing 256 MB byte cap.

### Bug Fixes
- **Keep-rule changes blocked by full server-fetch budget:** setting a keep rule (or applying a pulled rule change) now sends its first per-series batch even when the rolling pending budget is exhausted, instead of silently selecting zero chapters. Stale/errored/absent pending obligations are pruned against the live server queue after a short grace instead of blocking new work for the 2-hour TTL, and the reconciler only charges server-fetch attempts for chapters actually enqueued.
- **Side-by-side app label:** the side-by-side variant (`.mod` package/bundle ID) is now labeled **Tsumiru Mod Side** on Android and iOS, distinguishing it from the same-ID **Tsumiru Mod** app while keeping existing installs/data intact.
- Version bumped to `1.8.0-mod.4.3+6009`.

## 1.8.0-mod.4.2 - 2026-12-30

### Bug Fixes
- **Queue-full toast spam on bulk retry/download**: `retryAllFailedChapters` and `keepChaptersOffline` now use quiet saves, bound retries to the remaining queue room (`availableQueueSlots`), and emit at most one queue-full notice per batch instead of one toast per failed chapter. Single manual saves still show the notice once per 5s.
- Version bumped to `1.8.0-mod.4.2+6008`.

## 1.8.0-mod.4.1 - 2026-12-30

### Bug Fixes
- **Bounded server-download enqueue budget**: keep-rule catch-up no longer pushes every chapter onto the server download queue at once. Each device now keeps at most 12 rolling server-download obligations (3 next-up chapters per series), persisted in prefs (`mod_server_enqueue_pending_v1`), rechecked when the server reports the chapter downloaded; explicit user downloads still bypass the cap.
- **Auto-recovery from server busy/timeout**: the library "Can't reach your server" banner retries every 10s and on app resume instead of requiring a manual Refresh, and reader/detail error views auto-retry every 10s while mounted.
- Version bumped to `1.8.0-mod.4.1+6007`.

## 1.8.0-mod.4.0 - 2026-12-29

### New Features
- **Devices & sync filters + actions**: filter devices by All/Online/Offline, search by device name, filter by locally known series (with per-device downloaded/failed counts for that series), one-tap **Retry failed on this device**, last-error display, visible Sync-now progress, and **Rename device** (renames this device locally and pushes it on sync; renames other devices through the server mod API).
- **Download/sync power policy**: optional **Sync only on Wi-Fi**, **Download only while charging**, and **Pause on battery saver** switches in Devices & sync (charging/battery-saver also in Offline settings). Automatic sync, foreground downloads, the Android foreground worker, and restarts honor these policies; manual Sync now still works.
- **iOS storage total/free** is now reported to the server (native `tsumiru/storage` channel) so distribution/device cards show total/free on iPad as well as Android.
- **Keep-rule revisions**: keep-rule edits carry a persisted Lamport-style revision; newer revisions win over clock skew, including `off` tombstones, while legacy servers keep timestamp ordering. Revision fields are only sent to servers advertising `keepRuleRevisions`.
- **Retry-After / 429 handling**: page downloads honor HTTP `Retry-After` on 429 with bounded backoff, and mod sync stores 429/503 `Retry-After` values so the periodic scheduler waits instead of hammering; gateway 503s still park downloads resumably.
- Version bumped to `1.8.0-mod.4.0+6006`.

### Compatibility
| Client mod | Server mod | Behavior |
| --- | --- | --- |
| 4.0 (API 2) | 3.0 (API 2) | Full: compatibility block, heartbeat/delta, progress, keep-rule revisions, device rename, distribution route/metrics, iOS+Android storage |
| 4.0 (API 2) | 2.1 / 2 (API 2) | Full sync/delta/heartbeat; keep-rule revisions, rename, and archive metrics gracefully unavailable |
| 4.0 (API 2) | 1.1 | Devices/keep-rule sync via legacy `mergedKeepRules`; newer features disabled safely |
| 4.0 (API 2) | 1.0 / stock | Devices-only legacy or quiet unavailable; app stays usable |

## 1.8.0-mod.3.0 — 2026-12-29

### New Features
- **Server compatibility handshake**: Devices & sync now reads the server’s `serverMod` block (mod version, server version, API version, capabilities), shows a compatibility summary, and gates keep-rule sync on the advertised capability (with legacy `mergedKeepRules` fallback). Old servers without `serverMod` still work quietly.
- **Periodic sync + frequency selector**: Settings → Devices & sync now has a **Sync frequency** dropdown (Off, Manual only, every 30 seconds, every 60 seconds [default], every 5 minutes), shows **Last sent**, auto-refreshes the device list while the screen is open, pushes progress on resume and on a timer, backs off quietly on failures, and keeps Android background worker heartbeats alive while the foreground download service runs.
- **Richer device progress/heartbeat**: Sync payload now includes queued/downloading chapter IDs, current chapter name and progress, client version, storage total/free (Android), and a state hash. Unchanged snapshots use a lightweight delta/heartbeat payload (legacy servers still receive full lists). Devices & sync shows online/offline status, queued/downloading counts, current chapter/progress, client version, last update, and supports removing a stale device.
- **Transfer queue budget**: default max queued chapters is now **50** (still configurable 0 = unlimited up to 100) so a fresh device with a large keep rule queues in bounded batches instead of requesting hundreds of chapters at once.
- **Distribution identification**: Mod API and page requests send the stable non-secret device ID/name headers so the server distribution view can attribute transfers to a device.

### Compatibility
| Client mod | Server mod | Behavior |
| --- | --- | --- |
| 3.0 (API 2) | 2 (API 2) | Full: compatibility block, heartbeat/delta, progress, keep-rule sync, distribution attribution |
| 2.2 | 2 (API 2) | Full legacy sync (full lists + keep rules) |
| 3.0 (API 2) | 1.1 | Devices/keep-rule sync via legacy `mergedKeepRules`; delta/heartbeat disabled safely |
| 3.0 (API 2) | 1.0 / stock | Devices-only legacy or server mod API unavailable; app stays usable |

### Tests
- Flutter suite: **462 tests passed** on macOS build VM (includes new compatibility/protocol tests).

## 1.8.0-mod.2.2 — 2026-12-29

### Bug Fixes
- **Cross-device keep-rule sync**: per-series keep rules (`Keep next N unread`, `Keep all unread`, `Keep all chapters`, and off) now sync between devices; the newest edit wins. A receiving device applies the rule, fetches that series' chapter list when needed, and reconciles downloads so it keeps the same chapters (including unread-based rules) as the device that set the rule.
- **Fresh-device cross-device downloads**: "Download missing chapters from other devices" now resolves missing chapter metadata from the server instead of silently skipping chapters that are not yet in the local offline catalogue.
- Version bumped to `1.8.0-mod.2.2+6004`.

## 1.8.0-mod.2.1 — 2026-12-28

### Bug Fixes
- **Wide-screen/iPad Settings fix**: on expanded layouts (iPad and desktop), Settings uses a separate two-pane sidebar list that did not include the mod screens; **Security & privacy**, **Local files**, and **Devices & sync** are now present in that sidebar too.
- Added proper GoRouter routes for **Local files** and **Devices & sync** so they open correctly from both compact and wide Settings layouts.
- Version bumped to `1.8.0-mod.2.1+6003`.

## 1.8.0-mod.2 — 2026-12-28

### New Features
- **Security & privacy**: Settings → Security & privacy
  - App lock with a 4–8 digit PIN (salted SHA-256 hash stored in secure storage).
  - Biometric unlock (fingerprint / face) via `local_auth` when available.
  - Locks automatically when the app leaves the foreground and shows a full lock screen.
  - Recents/screenshot protection: Android `FLAG_SECURE`, iOS app-switcher blur overlay, and a privacy cover while inactive.
  - Change PIN, lock now, and hide-recents toggle.
- **Scheduled device backups**: Settings → Backup → Scheduled backups
  - Automatic local backups to the app's `TsumiruBackups/` folder using WorkManager (Android) / BGTask (iOS).
  - Configurable interval (1/3/7/14/30 days) and retention (1/2/3/5/10 backups), plus **Back up now**.
  - Saved WebDAV settings and optional automatic WebDAV upload of scheduled backups.
- **Per-series overrides** from the library cover menu → **Series overrides**:
  - Mute new-chapter notifications for a series.
  - Exclude a series from background catch-up/keep-rule downloads.
  - Reader mode, layout, orientation and tap settings already support per-series overrides in the reader settings menu.
- **Queue scheduling limits** in Settings → Downloads:
  - Max queued chapters (0 = unlimited).
  - Background download time window (start/end hour) with automatic pause/resume and a pause reason.
- **Local files**: Settings → Local files
  - Add and read CBZ/ZIP comics stored on the device in a built-in page reader (pinch-zoom, page counter).
  - Add and read PDF files with the built-in PDF viewer (`pdfrx`).
- **Install notes & cross-links** on the About screen: Android APK variants, iOS IPAs, server pairing, backups, and a link to the Suwayomi Server Mod fork.
- **Server Mod integration**: on launch the app reports this device's downloaded/failed chapter IDs and storage usage to the paired server fork's `/api/v1/mod` API; failed background downloads are reported with a server-side retry request. Settings → Devices & sync lists each device's storage/download state and merged cross-device chapter state (silently unavailable on older servers), with an opt-in auto-download toggle (up to 25 chapters per sync, skipped for series opted out of background downloads) and a manual "Download missing chapters" button.
- **Cross-device auto-download**: opt-in setting queues chapters already downloaded on another synced device when they exist in this device's offline catalogue.

### Reliability / privacy hardening
- **Fail-closed app lock**: lock stays enabled if secure storage is temporarily unreadable, shows a retry action on the lock screen, and disables only when storage becomes readable and the PIN record is genuinely absent.
- **Staged backup restore**: restore archives are validated and staged, then applied on next launch before the offline database opens; the live database is no longer closed mid-session.
- **Lazy CBZ reader**: page images are decompressed on demand from disk instead of decoding the entire archive into memory; PDF files use the built-in `pdfrx` viewer.
- **iOS hide-recents toggle**: the Android `FLAG_SECURE` and iOS app-switcher blur are now both controlled by Security & privacy → Hide recents.

### Bug Fixes / Review fixes
- Scheduled and manual device backups now resolve account-scoped/non-account offline storage and snapshot SQLite consistently (`VACUUM INTO`) instead of reading a hardcoded path.
- Device sync / failure reports now also work with Basic auth and servers hosted under a subpath.
- Background download window now also stops active downloads when the window closes (and resumes at the next window), not just before starting.
- Local save now checks the queue limit before pinning or requesting a server download and shows a message when the queue is full.
- Biometric unlock on Android uses AppCompat launch/normal themes and `USE_BIOMETRIC`, avoiding crashes on Android 8 and below.
- iOS app-switcher privacy blur now targets the active scene window (FlutterSceneDelegate); app lock refuses to enable if the PIN cannot be written to secure storage.
- Local file import sanitizes file names and ignores unsupported extensions.
- Server mod state updates are fully synchronized, `retryScheduled` reflects what was actually queued, and device/payload sizes are capped.

### Changes / Improvements
- Version bumped to `1.8.0-mod.2+6002`.
- iOS deployment target raised to 15.0 (required by `pdfrx`).
- iOS app label updated to **Tsumiru Mod**; two unsigned IPA variants are shipped (same bundle ID and side-by-side `.mod` bundle ID).

### Upgrade / Migration Notes
- **Android side-by-side** (`tsumiru-mod-sidebyside.apk`) is recommended and installs alongside stock; settings can be transferred via local Backup & Restore.
- **Android same-ID** (`tsumiru-mod-sameid.apk`) uses the stock package ID; back up first, uninstall the stock app if Android rejects the update due to a signing-key mismatch, install, then restore.
- **iOS side-by-side** (`tsumiru-mod-unsigned-sidebyside.ipa`) installs alongside stock Tsumiru through SideStore/AltStore. **iOS same-ID** (`tsumiru-mod-unsigned-sameid.ipa`) cannot coexist with the App Store app; uninstall stock first (unsigned IPAs require re-signing by SideStore/AltStore).
- No personal data is stored in this repository or its build artifacts.

## 1.8.0-mod.1 — 2026-12-28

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
