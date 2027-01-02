# Over-the-air (OTA) updates

Khatwa ships two update systems that work together so they never confuse the
user:

| System | Carries | Delivery | User-visible |
|---|---|---|---|
| **Full APK update** | anything, incl. native code | GitHub Release APK, opened in the browser | a dialog asking to update |
| **OTA patch** (flutter_patcher) | Dart code and assets only | a signed `.fptc` downloaded in the background | silent, then a "what's new" card |

## How they coexist

One rule keeps them from fighting: **a newer full release supersedes any patch of
the current build.** The patch flow asks the release checker first; if a newer
APK is being offered, it steps aside and does nothing. So the user gets an APK
prompt *or* a silent patch, never both.

The consequences:

- A Dart/UI/asset fix goes out as a **patch** (small, silent, no reinstall).
- **Prefer a patch when one is possible (owner, 2026-12-20).** Do not cut a new
  APK version for a change the patch channel can carry; build the patch against
  the exact installed build and keep the APK for native/plugin/lockfile/removed-
  asset changes or when a new host is genuinely required.
- Native changes, a new plugin, or a version bump go out as a **release** (the
  dialog, because only a new APK can carry them).
- A patch targets one exact build (`baseVersionCode` == the installed Android
  `versionCode`). A build with no patch simply gets none.
- On a build made without `flutter_patcher` (a plain `flutter build`, or the
  CI fallback), `FlutterPatcher.isAvailable` is false and the whole flow is a
  no-op. Nothing breaks.

## Architecture

All of it lives in `lib/features/updates/` (application → data → domain →
presentation):

```
domain/patch_manifest.dart     pure: PatchManifest, PatchCatalog, selection rules
domain/update_failure.dart     the one typed failure the UI localizes
data/mirrored_json.dart        the silent mirror waterfall (timeouts + backoff)
data/update_mirrors.dart       the ordered tier URLs for both catalogs
data/update_repository.dart    reads update.json (full APK)
data/patch_repository.dart     reads patch.json (OTA patches)
data/patch_downloader.dart     resumable + backoff HTTP download, atomic commit
application/patch_engine.dart  PatchEngine interface + flutter_patcher impl
application/patch_controller.dart  the orchestrator (Riverpod)
application/whats_new.dart     pure "should we announce?" rules
application/patch_state.dart   freezed UI state
presentation/update_gate.dart  coordination + boot/announce (above the router)
presentation/whats_new_dialog.dart  the "ما الجديد" card
presentation/patch_progress_banner.dart  the quiet status strip
application/patch_bootstrap.dart  arms crash protection in main()
```

Flow:

```
cold start
  └─ main(): FlutterPatcher.init()  (crash protection, before runApp)
  └─ UpdateGate._start()
       ├─ PatchController.boot()   → is a just-applied patch running? announce it
       ├─ UpdateController.maybeCheck()   → a newer APK?
       └─ PatchController.maybeApply()
            ├─ engine.isAvailable()? no → stop
            ├─ a newer release is offered? yes → step aside
            ├─ fetch patch.json → candidate for THIS build, seq > accepted
            ├─ download (resume + backoff) to <support>/ota/<name>.part
            ├─ verify size, rename onto <name>   (atomic)
            └─ engine.applyFile() → installs for the NEXT cold start
next cold start
  └─ the patch runs; boot() sees it, shows "what's new" once
```

## Catalogs and mirrors (why an update still arrives)

Both catalogs — `update.json` (the newest release) and `patch.json` (the OTA
patches) — are read by the **same** silent waterfall
(`data/mirrored_json.dart`), in this order:

| # | Tier | What it is |
|---|------|------------|
| 1 | jsDelivr | a global CDN serving the committed `updates/*.json` copy |
| 2 | Statically | the same committed copy through a second CDN |
| 3 | raw.githubusercontent.com | the same committed copy, straight from GitHub |
| 4 | GitHub Releases | the asset CI publishes with the release / on `patches` |
| 5 | Supabase `app_catalogs` | one tiny row, the last resort when GitHub is unreachable |

**Why the free mirrors lead** (owner, 2026-12-16d): `github.com` is *blocked* on
some networks — Syria among them — so the authority being first meant a blocked
member could be told nothing at all while a perfectly good copy sat on a CDN
they can reach. jsDelivr and Statically are not GitHub and are not blocked;
`raw.githubusercontent.com` and `github.com` are the ones that are. The
consequence is stated in the "Fresh enough" rule below.

Rules:

- **Silent.** A dead tier is never reported; the next one is simply tried. The
  caller sees a document, `null` ("nothing published"), or one typed
  `UpdateFailure` after *every* tier is exhausted.
- **Ordered.** Tiers run sequentially — the first mirror is the source of truth,
  the rest are backups — so a healthy check costs exactly one request.
- **Time-boxed.** 10 s per request, exponential backoff (with jitter) inside a
  tier, and a 40 s ceiling on the whole waterfall.
- **Deterministic.** `404` means "not published here" and moves on at once; a
  `4xx`/`5xx` is never retried.
- **Fresh enough.** GitHub Releases and `raw.githubusercontent.com` serve a new
  catalog within seconds, and CI **purges the leading CDN copy** the moment it
  commits the new one (jsDelivr caches a `@branch` URL for hours and would
  otherwise keep describing the previous release). Statically has no purge API,
  so it is the one tier that can lag by a few hours — and a lagging tier can
  only *delay* a notification, never name a wrong version: an older catalog is
  never "newer" than the installed build, so the worst case is a late prompt,
  never a wrong one. A delayed nudge a blocked member can act on beats an
  accurate one they can never reach.
- **Honest at the edge.** Only when everything fails does the UI show one
  sentence: `offline` → "لا يوجد اتصال بالإنترنت.", `timeout` → "انتهت مهلة
  الاتصال بالخادم.", `server` → "الخادم غير متاح حاليًا.". A mirror that
  *answered* with an error proves the device is online, so the message never
  blames the user's connection for a server fault. Tiers, hosts, URLs and HTTP
  codes are never shown (`presentation/update_failure_text.dart`).

### What is mirrored — and what is not

Only the **catalogs** (a few KB) are copied. The heavy binaries stay on GitHub
Releases and nowhere else:

- the APK is ~30 MB and Supabase's free tier allows 5 GB/month egress — a
  handful of installs would exhaust it;
- jsDelivr cannot serve release assets at all.

CI keeps the mirrors in step: the release job commits `updates/update.json` and
upserts the `update` row; the `OTA patch` workflow does the same for
`updates/patch.json` and the `patch` row. Both jobs also **purge jsDelivr's
leading copy** immediately after committing their catalog — the patch workflow
missed that purge once, which is why patch 34 (2026-12-25) was live on raw,
GitHub Releases and Supabase but invisible to clients whose first mirror was a
stale jsDelivr copy. The Supabase write needs the optional
`SUPABASE_SERVICE_ROLE_KEY` secret and skips itself (with a warning) when it is
absent; a stale row is harmless, because an older catalog simply never looks
newer than the installed build.

### When GitHub itself is blocked (Syria)

A catalog tier is only half the journey: the catalog says *where* the APK is, and
that URL is `github.com`. On a connection where `github.com` is blocked — the
owner tested this himself on a Syrian line — the update dialog's own button
cannot succeed, whatever the catalog says.

So the **binary gets a second door, carried by a human**:

- every release is posted by the owner to the Telegram channel
  `https://t.me/khatwa_a` (the same APK CI built);
- the **update dialog always shows «تحميل من تيليجرام»** beside «حدّث الآن» — not
  only when the download fails, because whether `github.com` answers on the
  member's connection is not something the app can know (owner, 2026-12-16d);
- the **website's** download block carries the same door, third, beside both
  architecture buttons;
- the release run **fills the post** (`tool/telegram_post.sh` → the run summary),
  so the owner's only manual step is uploading the APK and pasting it.

The mushaf's page fonts never had this problem: they come from jsDelivr /
Statically / raw with two further CDNs behind them (`qcf_pack.dart`), all in
small chunks, and never from `github.com` —
see `docs/mushaf-reader.md` → *Downloads*.

### Client lifetime

One keep-alive `http.Client` serves the whole feature and is **never** closed by
a provider's `onDispose`. Update providers are created and dropped as checks
come and go; closing the client under an in-flight request is what produced
`Bad state: Client is closed`.

## Robustness and fault tolerance

- **Automatic rollback.** The native engine verifies the whole file (host
  fingerprint, payload SHA-256, Ed25519 signature, sequence) and installs it
  atomically. If the patched build fails to start repeatedly, the patch is
  turned off and blacklisted and the built-in code runs again. Khatwa raises
  `maxCrashCount` to **3** (from flutter_patcher's default 1) and shortens
  `verifyAfter` to **5s**, so a single transient failed start (a process kill
  before the first frame, one startup error, or a missing patch file) never
  permanently blacklists a healthy patch; a genuinely broken patch still trips
  after three consecutive failures. A Dart error once the patch's own code
  started still quarantines immediately.
- **Silent recovery (2027-01-02).** On every cold start `PatchController.boot`
  records the native boot status/message/crashCount/recordedAt and whether the
  staged `.fptc` exists. If the patch rolled back, was blacklisted, is missing,
  or its staged file disappeared, the **same** cold start bypasses the
  cold-start floor/cooldown and runs a completely silent recovery: no progress
  strip, no toast, no dialog, no notification and no pending «ما الجديد»
  announcement. It clears the local blacklist when needed, reuses the staged
  file if present (otherwise re-downloads the latest cumulative catalog patch),
  and applies it for the next start. With `maxCrashCount: 3`, a missing native
  patch file leaves the active candidate in place long enough to reapply the
  same sequence in place. flutter_patcher's `clearBlacklist()` keeps the
  accepted-sequence high-water mark, so a hard circuit-breaker rollback of the
  same sequence needs a newer published sequence (which old and new bases both
  accept and recovery checks immediately).
- **Signed.** The host is built trusting one Ed25519 key; a device installs only
  files signed by it, so the download channel need not be trusted.
- **Fail-soft everywhere.** OTA never blocks a screen, never throws to the UI,
  and never delays launch. Every plugin call is wrapped and every failure is
  silent.

### Download robustness

The transfer itself (`data/patch_downloader.dart`) is built so a weak or
flapping connection — or Android killing the app — never costs the whole
transfer and never installs a broken file:

- **Atomic install.** The bytes land in `<name>.part` and are renamed onto
  `<name>` only after a size check. A kill, reboot or power loss leaves either
  the previous file or a resumable partial — never a half file that looks
  complete.
- **Resumable across a kill.** A partial survives the app dying; the next run
  continues it with an HTTP `Range` request instead of starting over. A server
  that ignores `Range` (answers `200`) is handled by restarting the file
  cleanly.
- **Backoff with jitter.** Transient failures retry up to 6 times, doubling the
  delay from 2 s to a 60 s ceiling, with ±25 % jitter so devices do not retry in
  lockstep. A stalled transfer (no data for 30 s) is retried.
- **Size-gated parallel chunks.** A *fresh* download of **8 MB or more** is
  split into 2–3 ranged chunks fetched at once, each with the same retries and
  timeout, written straight into the one `.part` file. The fast path is used
  only when there is no usable partial and the server has proved it honours
  `Range` (a `206` whose `Content-Range` matches, or `Accept-Ranges: bytes`).
  If any chunk fails after its retries, the parallel attempt is abandoned, its
  partial removed, and the ordinary single-stream download takes over, so the
  user is never worse off.
- **No foreground service, on purpose.** A download simply continues while the
  app is alive in the background and resumes after a kill. A patch is only a
  few MB, so a persistent notification is deliberately not wanted.

## The "what's new" experience

After a patch is installed and the app restarts, `boot()` decides whether to
show the card:

- only when the patch that just installed is the one **now running**, and its
  boot was healthy;
- **once per patch** (`announcedSeq` in `SharedPreferences`);
- **never on a fresh install** (an `app_has_launched` marker is planted on the
  first launch);
- a patch that was rolled back, withdrawn or dropped by an upgrade is forgotten,
  never announced.

The card (`showWhatsNewDialog`) is a warm mushaf-themed modal — deep green and
gold, a hand-drawn sparkle, the patch's release notes as diamond bullets — shown
with a soft scale-and-fade.

## Background feedback

While a patch is downloading or installing, a slim strip sits at the top of the
app (`PatchProgressBanner`) with a spinner, the phase, and a live percentage.
When the patch is ready it says it will apply on the next launch and can be
dismissed. A quiet background check is deliberately excluded so the strip never
flashes on a resume — but a **manual** check (and its failure) always shows.

## Visibility: the Profile updater card

`Profile → التحديثات` has a **"فحص التحديثات"** button and a persisted
diagnostics card (`OtaDiagnosticsCard`, «حالة التحديثات»), built so a silent
failure can never hide. The card is **not shown in Profile or any visible
surface for any account**. It opens only through the hidden gesture: **five
consecutive long presses on the version number at the bottom of About within 6
seconds** (the About footer otherwise just shows the ordinary version). Anyone
taught the gesture can open the full diagnostics screen; ordinary users never
see boot or recovery diagnostics anywhere in the app.

- the button runs the release check **and** the OTA check immediately, bypassing
  every cooldown, then reports both outcomes in a snackbar;
- the card shows the installed build, the last known/running/accepted patch
  `seq`, the latest boot status and classified reason (`healthy`, `noPatch`,
  `missingPatch`, `missingFile`, `circuitBreaker`, `bootFailed`, `hookFailed`,
  `versionMismatch`, `unknown`), failed-boot count, whether the staged `.fptc`
  is present, the automatic recovery reason/result/time, and — expanded — the
  catalog URL, engine availability, strategy/signing, last check/next check,
  last result, native boot message and recorded time. Everything is persisted
  in `patch_diagnostic_v1` so it survives a restart.

### Patch storage

- `flutter_patcher` keeps the active candidate's files in Android internal
  `filesDir/flutter_patcher_<strategy>` and its state (active candidate,
  accepted-sequence high-water mark, crash counters, local blacklist) in
  `shared_prefs/flutter_patcher_<strategy>.xml`.
- Khatwa's downloaded `.fptc` lives in app-support `ota/` (not cache), so
  Android's «مسح التخزين المؤقت» does not remove it and low storage does not
  normally delete app-private files. «مسح بيانات التطبيق» or reinstalling wipes
  everything (including the blacklist/high-water mark), which is why it
  appeared to fix the device.
- If the staged `.fptc` disappears, the next boot detects `missingFile` and
  silently downloads it again; if the native patch file disappears, the boot
  report is `soBootFailed`/`bytecodeBootFailed` and recovery reapplies the
  staged file (or re-downloads it) while the active candidate is still present
  thanks to the raised crash threshold.

### Scheduling

- A **cold start** checks the OTA catalog unless one ran within
  `coldStartFloor` (5 minutes) plus a per-process random jitter of up to 3
  minutes. That keeps a hotfix landing within minutes while an app that Android
  kills and reopens all day no longer re-reads the catalog on every launch, and
  the jitter stops a fleet that opens together from hitting one mirror at the
  same second.
- A **resume** honours `PatchController.cooldown` — **30 minutes**.
- The full-APK updater is checked at most **once per foreground session**, and
  not more often than every **60 minutes** (`UpdateController.cooldown`).
- A **failure never arms the cooldown**, so the next check retries.
- Every step of the cold-start sequence is guarded and time-boxed: one failure
  can never abort the steps behind it.

### Conditional requests (why the load stays low)

`MirroredJsonFetcher` keeps the last good body and its `ETag` **per tier, in
memory**, and sends `If-None-Match` on the next check. An unchanged catalog
answers `304` with no body, so a check that finds nothing new costs almost no
bytes and no decode. A miss (a cold process, a rotated `ETag`) simply falls back
to a normal full fetch.

**The tier order is deliberate, and it is about a blocked network.**
`github.com` is blocked in Syria (owner-tested), so GitHub being *first* meant a
blocked member could be told nothing at all while a good copy sat on a CDN they
can reach. The CDNs lead (`jsDelivr`, `Statically`), the committed copies on
GitHub's own hosts follow, the release asset is the authority behind them, and
Supabase is the last resort. The price is freshness — a CDN may serve the
previous catalog for a few hours — which is a *delayed* notification and never a
wrong one; a notification a blocked member can act on is worth more than an
accurate one they cannot fetch. The heaviest traffic (the several-MB page fonts)
goes through the same CDNs in **small chunks**, so a CDN read is the normal path
there too.

## Device requirements

- **Patches:** Android 9 (API 28) or later **on the 64-bit build**
  (`arm64-v8a`). A `flutter_patcher` host carries a single ABI, so a 32-bit
  install can never take a patch — it is updated by full APK only, and
  `PatchController` refuses to look for one (`_isPatchHost`). On a device the
  host refuses, the app runs as built and simply never patches.
- A build produced by `dart run flutter_patcher build android` — CI does this
  automatically, for the arm64 APK, with a plain-APK fallback.

### Which APK, and which patch

Since `1.0.2` a release publishes **two APKs**, because Android only installs an
APK whose native libraries include the device's own architecture:

| Asset | Architecture | OTA patches |
|---|---|---|
| `Khatwa.apk` | `arm64-v8a` | **yes** — the patch host |
| `Khatwa-armeabi-v7a.apk` | `armeabi-v7a` (32-bit) | never |

`update.json` names both in `apkUrls` (`{"arm64-v8a": …, "armeabi-v7a": …}`) and
keeps `apkUrl` pointing at the arm64 build. That field is the compatibility one:
an install old enough to read only `apkUrl` is necessarily arm64, because no
32-bit build existed before `1.0.2`.

The app reads its own architecture once (`AndroidAbi.current()`, over
`dart:ffi`) and `UpdateManifest.apkFor` resolves the URL **when the catalog is
parsed**, so everything downstream just opens `apkUrl`. A 32-bit device is never
handed the 64-bit APK — the install would be refused — and a catalog with no
build for the device reads as *up to date*, never as an error.

`patch.json` stays keyed by `versionCode` alone, deliberately: there is exactly
**one** patchable architecture, so one patch per host. A per-ABI patch catalog
would advertise patches that could never apply.

If the 32-bit build fails — Maven Central answers `429` while fetching
`io.flutter:armeabi_v7a_release` often enough on a shared runner — the release
**still ships**: the arm64 APK and the catalog are published, `apkUrls` simply
carries no `armeabi-v7a` entry, and a 32-bit device is answered *up to date*
rather than sent to a file that is not there. The job retries a genuine
network-failed fetch up to three times (30s, then 60s), and says so in its run
summary. Every Gradle/patcher attempt is capped at **12 minutes** with live
`tee`d output; a timed-out attempt stops instead of stacking more retries, so a
stalled fetch cannot hold the release job for an hour (2026-12-25). The arm64
host build and the OTA patch job use the same 3-attempt / 12-minute bound,
because a host lost to a throttle costs the release its whole OTA channel.
The next release carries the 32-bit build.

> The Gradle cache deserves its own note, because it hid this for two releases:
> the cache key is written **once** and then only read, and the first key was
> created before the 32-bit build existed. Every later run restored a cache with
> no `armeabi_v7a_release` in it and could never save a better one, so the arm32
> build went to Maven Central — and met its `429` — every single time. The key
> now carries a `v5` epoch (each job its own key, so each can save its
> warmed cache) with the old keys as a `restore-keys` fallback, so a
> warm start still happens and the improved cache (both ABIs) is actually
> written. Bump the epoch if the set of architectures ever changes again.
>
> **Shipped in 1.0.4 — for the 32-bit build only.** Maven Central throttles a
> shared runner's IP with `429` on `io.flutter:armeabi_v7a_release`, which cost
> four consecutive releases their 32-bit APK. Flutter's own bucket
> (`https://storage.googleapis.com/download.flutter.io`) serves the same
> coordinates and is not rate-limited, so `tool/patch_android_release.py
> --engine-bucket` inserts it **first** in the project's `repositories { }` —
> and the 32-bit build runs with it.
>
> **The host must not use it.** The bucket's `libflutter.so` is not
> byte-identical to Central's, and `flutter_patcher` verifies that binary against
> the engine manifest before injecting, so a bucket-built host dies with
> `ENGINE_INJECTION_FAILED` and ships as a plain APK (`ota: false`) — learned the
> hard way, three releases in a row. The step is therefore opt-in, runs **after**
> the OTA health check (so the health check and the baseline both see the pristine
> `android/`), and touches nothing the patcher fingerprints.
>
> When the 32-bit build cannot reach the engine at all, the release still ships
> arm64 only: `apkUrls` then carries no `armeabi-v7a` entry and a 32-bit device is
> answered *up to date*, never a 404.

> **2026-12-19 — the bucket alone was never the fix.** The engine came from
> Flutter's bucket, but every other artifact still resolved from Maven
> Central itself, whose `429` on a shared runner IP hung the 32-bit build
> for 18 minutes (six full-build retries × eight internal Gradle retries)
> until the owner cancelled it; the arm64 warm-up failed the same way.
> `tool/patch_android_release.py` now also pins **Google's mirror of Maven
> Central** (`maven-central.storage-download.googleapis.com/maven2`, identical
> artifacts, no shared-IP throttle) ahead of `mavenCentral()` in the project
> repositories **and** `pluginManagement`, with `io.flutter` excluded so the
> engine's source — bucket for the plain build, the patcher's path for the
> host — is unchanged. The bucket declaration is content-filtered to
> `io.flutter` only. Retries are bounded everywhere (3 attempts, 12-minute
> cap, 3 internal Gradle retries, HTTP timeouts), a preflight step proves
> the `armeabi_v7a_release` jar is reachable before Gradle starts, and each
> job saves its own `v5` Gradle cache.


### One update row, and it is silent (owner, 2026-12-13)

There is **one** control — Settings → «تحديثات التطبيق» — and it checks both
channels: the full release first (it wins), then the fast update. What the member
sees is the same as before: the release dialog for a full build, the top progress
strip while a patch downloads, and «ما الجديد» after the restart.

A status row for the OTA channel was tried on 2026-12-13 and **rejected**: it read
like a technical dashboard and cluttered Settings. So `PatchState` keeps its
diagnostics for the *code* (they are what a developer reads), and the app shows
none of them. Two consequences worth knowing:

* a patch landing is proven by **behaviour**, not by a version number (a patch
  deliberately does not move it) — see the checklist below;
* "nothing happened" can mean "the check was skipped because a newer full release
  existed" (`PatchController` steps aside for a full release by design). That is
  the intended behaviour, not a fault.

To confirm a patch on a device without any dashboard:

1. tap «تحديثات التطبيق» (the strip answers if a download starts);
2. restart the app — «ما الجديد» appears once, quoting the patch's own notes;
3. observe the change itself (for `7-arm64-v8a.fptc`: a four-character invite
   code, «اعرض كودك وشاركه», and «أنهى ٥:٤٥ مساءً» in the roster).

### Dual-track releases

Sometimes the two architectures need **different deliveries at the same time**
(owner, 2026-12-13): the change is a Dart one that arm64 can take as an OTA
patch — no download, no reinstall — while the 32-bit build cannot be patched at
all and therefore needs a full APK under a new version.

> **1.0.3 did not go out that way.** The patch for `1.0.2+4` was started and then
> cancelled before it published, and the release was built for **both**
> architectures instead (owner's decision): with a full release for everyone, a
> patch for the previous build would only ever be superseded by it —
> `PatchController` steps aside for a newer full release — so publishing it
> would have left a `.fptc` and a catalog entry that nothing can apply. The
> mechanism below stays, documented and available, for a change that is genuinely
> 32-bit-only.

The 64-bit track:

1. commit the change to `main` **without** bumping `version`;
2. run **OTA patch** (`.github/workflows/patch.yml`) — it publishes
   `<versionCode>-arm64-v8a.fptc` and the `patch.json` entry for that build.

The 32-bit track:

3. bump `version` (a new `versionCode`) on a short-lived branch and push **that
   branch** — a branch push starts no run, so nothing has published yet;
4. dispatch CI on it:

   ```bash
   gh workflow run ci.yml --ref <branch> -f platforms=arm32-only
   ```

   A manual run always releases (that is what `detect` says for a non-`main`
   ref), and the flag is what keeps the arm64 build — and the OTA baseline and
   health steps — out of it;
5. merge the branch into `main`. That push finds its `versionCode` already
   published and **steps aside** (the hotfix rule), so nothing builds twice.

Why a branch and not a push straight to `main`: a `main` push cannot carry the
`platforms` input, so it would publish both APKs — exactly what the patch made
unnecessary for 64-bit.

That run skips the arm64 build and the OTA baseline/health steps (it publishes
no host), signs and releases the 32-bit APK, and writes a catalog whose
`apkUrls` carries **only** `armeabi-v7a`.

The catalog is what makes the two tracks safe, and `apkFor` is why:

* a **64-bit** device on the patched build reads the new `versionCode`, finds no
  `arm64-v8a` entry in a catalog that *does* carry the map, and is answered
  **up to date** — it never downloads a 30 MB APK over itself for a change the
  patch already delivered;
* a **32-bit** device gets `Khatwa-armeabi-v7a.apk` under the new version;
* a client **older than `1.0.2`** (which cannot read `apkUrls`) still reads
  `apkUrl`, and that field keeps naming the newest **arm64** APK — the one it
  can actually install. It installs that build and then reads this same catalog
  as up to date, so it neither loops nor lands on a 32-bit file;
* the **patch catalog is untouched**, so the 64-bit device still finds its
  patch by `versionCode`.

For that to work, `apkUrls` must be **authoritative when present**: a missing
entry means "no build for this architecture", never "use the 64-bit one". Only a
legacy single-APK catalog (no map at all) falls back to `apkUrl` for a 64-bit
device. `test/features/updates/update_manifest_test.dart` holds both rules down.

The next ordinary release builds both APKs again, and from then on every device
is on the same version.

When an arm32-only build replaces the 32-bit asset of the **existing** latest
release (keeping its `versionName`, e.g. `1.3.5`, with a higher Android
`versionCode` for the 32-bit catalog — `1.3.5+37` builds `armeabi-v7a` with
`1037`), that `update.json` also carries `otaHostVersionCode` with the
still-patchable arm64 host's build number (`36`), and `pubspecVersionCode` with
the source build number (`37`) so `detect` still recognises the existing main
release. `patch.yml` uses `otaHostVersionCode` for its default target instead of
the 32-bit catalog's `versionCode`, so later OTA patches continue to target the
real host; `detect` uses `pubspecVersionCode` before `versionCode` for the same
reason. Normal releases now write the same source build in both fields.

## Publishing a patch (operator runbook)

Use this when a fix under `lib/` or an asset must reach installed builds **without
a reinstall and without changing the Android version code**.

1. Commit the fix to `main`. **Do not bump `version` in `pubspec.yaml`** — a
   patch finds its host by build number.
   **Cumulative rule (owner, 2026-12-29):** the patch must come from the latest
   `main` and carry every change from every previous patch, never only the
   current file edits against the official release. Before publishing, verify
   explicitly and write down the previous patches included in this cumulative
   batch (the existing catalog entry for the host's build number plus the
   earlier patch history already merged into `main`), so a new batch can never
   drop an earlier fix.
2. Optionally edit `release_notes/patch_ar.txt` (the notes the "what's new" card
   shows), or pass them in the workflow. **Owner approves notes before any
   publication.**
3. Run the **OTA patch** workflow:

   ```bash
   gh workflow run patch.yml --repo 7sn-17/khatwa
   # or target a specific build / withdraw the current patch:
   gh workflow run patch.yml -f version_code=18 -f notes="..."
   gh workflow run patch.yml -f withdraw=true
   ```

4. CI restores the build's baseline, compiles and signs one `.fptc`, and
   publishes it with `patch.json` to the `patches` release.
5. On devices, the next check downloads it and the following launch runs it and
   shows "what's new".

Because a hotfix commit does not bump the version, the `main`-push release is
skipped on purpose (the `detect` job). Pushing a `vX.Y.Z` tag alongside the
commit also makes the main run step aside, so one push never releases twice.

## Publishing a release (host)

The normal release flow is unchanged (see `docs/RELEASING.md`): bump `version`,
write `release_notes/ar.txt`, push. The only addition is that the release job
builds the APK with
`dart run flutter_patcher build android --strategy so`, archives the baseline,
and stores the rolling baseline archive on the `patches` release. If the patcher
toolchain fails, the job falls back to a plain `flutter build apk` and ships
anyway — that build just cannot take patches.

### Why the `so` strategy

A Flutter release compiles Dart to `libapp.so`. `flutter_patcher` can patch it
two ways: **bytecode** (small patches, interpreted) or **so** (a whole
recompiled `libapp.so`, full native speed). Khatwa uses **`so`**, for two
reasons:

- the bytecode path first builds a "detailed dynamic interface" of the app and
  its packages, which for our dependency set exceeds `flutter_patcher`'s 64 MB
  cap (`BASELINE_INVALID: interface_detailed.json`); the `so` path skips it;
- `so` patches run as machine code, with no interpreter slowdown.

The cost is a larger patch (roughly the app's `libapp.so`), which the resumable
downloader handles well. The strategy is recorded in the host's baseline; every
patch of a build uses the one it was built with, so `patch` needs no flag.

## Baselines and the `patches` release

A patch is a diff against the **baseline** of the exact released build. CI keeps
every baseline in one rolling `baselines.tar.gz` on a non-`v*`, prerelease
GitHub release tagged `patches`:

- the release job **restores** it before building, so the new baseline is added
  next to the old ones, then **re-uploads** it;
- the patch job **restores** it and compiles against the target build's baseline.

The `patches` release also holds `patch.json` (the catalog the app fetches) and
one `<versionCode>-arm64-v8a.fptc` per host build. It is a prerelease with a
non-semver tag, so the in-app APK updater ignores it entirely.

> Losing a baseline ends patching for that build forever — keep the `patches`
> release and its assets.

## Signing keys

One Ed25519 key signs every patch. A host is built trusting its **public** half
(`trust.patch` in the committed `flutter_patcher.yaml`); the **private** half
lives only in the `FLUTTER_PATCHER_KEYS` GitHub secret and is backed up off-repo
at `~/keys/khatwa/flutter_patcher_keys.txt`. CI's `patch` job signs with it.

> A lost key ends patching for hosts built with it; a leaked key lets its holder
> run code in them. Either way, create a new key and ship a new release.

## What can and cannot be patched

| Patchable | Not patchable |
|---|---|
| Code under `lib/` (widgets, logic, routes, constants) | native code (Kotlin/Java/C++), `AndroidManifest.xml`, `res/` |
| pure-Dart dependencies | plugins with native code, FFI packages |
| added or changed assets (registered in `pubspec.yaml`) | removed assets |
| | the Flutter SDK version |

`patch` refuses a change it cannot carry and exits non-zero, so a bad patch is
never published.

> **Icon fonts and OTA.** Release builds use Flutter's `--tree-shake-icons`, so
> the host APK's icon fonts contain only the glyphs referenced when that host
> was built. A Dart-only patch that starts using a new Lucide glyph (for
> example a new `LucideIcons.*` or `Lu.*` icon) can fall back to a system font
> and show CJK characters on the old host, even though the patch is complete.
> Patch-safe changes therefore reuse glyphs already used by the host (or draw
> with `CustomPaint`); new glyphs belong in a full APK host release. The full `1.3.4+35` host restores the original Lucide glyphs
> (including the original badge-check artwork) now that the host font is built
> with the complete current icon set.

## Keeping OTA healthy

> **Strict Golden Rule (owner, 2026-12-14): a release MUST ALWAYS be a patchable
> OTA host (`ota: true`).** If CI cannot produce one, the release job **aborts**
> and nothing is published — no plain-APK fallback exists any more, because a
> build that can never be hot-fixed forces every member to download a full APK
> for the next fix. CI enforces it in three places: the arm64 build step fails
> when `flutter_patcher` cannot produce a host, the health check fails on
> `PATCH_NATIVE_CHANGE`, and a final `Fail fast: the host must be patchable` step
> reads `update.json` and aborts if `ota` is not `true`. The only exception is the
> dual-track `platforms: arm32-only` run, which publishes no host by design.
>
> `gh workflow run ci.yml -f drill_ota_gate=true` **proves** the gate: it rewrites
> `update.json` with `ota: false` just before the check, so the run must abort
> without publishing anything.

A patch is only possible while the current sources still match the baseline of
the **installed** host. Three rules keep that true, and one check proves it on
every release.

1. **Freeze the environment.** Every CI job runs on `ubuntu-24.04`, never
   `ubuntu-latest`. GitHub moves `ubuntu-latest` (a newer Android SDK, AGP and
   Gradle templates), so the generated `android/` folder would differ from the
   one the host was built with — and `patch` reports exactly that as
   `PATCH_NATIVE_CHANGE ... rebuild host`. Move the image deliberately, in
   **both** workflows at once, and treat the next release as a fresh baseline.
2. **Pin `flutter_patcher` exactly** (`1.1.3` in `pubspec.yaml`, no caret) and
   **commit `pubspec.lock`**, which `.github/workflows/lockfile.yml` writes
   (Actions → Lockfile → Run workflow, or automatically on a `pubspec.yaml`
   change). A version other than the host's — the patcher itself or any plugin —
   counts as a native change and the patch is refused.
3. **Never pass a strategy to `patch`.** The release builds the host with
   `build --strategy so`; `patch` has no `--strategy` option and always follows
   the baseline.
4. **A new native plugin needs a release before patches work again.** Adding a
   plugin that ships Android code — as Stage C did with
   `flutter_local_notifications` (plus its manifest permissions, receivers and
   core-library desugaring in `tool/patch_android_release.py`) — changes the
   native side, so a patch against the **previous** host is refused with
   `PATCH_NATIVE_CHANGE`. That is expected, not a fault: ship the next release
   (which rebuilds the baseline and runs the health check), and patching works
   again from that host onwards. Do not try to hot-fix a native change.
   The `compileSdk` 37 bump (see `docs/SETUP.md`) is part of that native set, and
   1.2.3+31 is the receipt: it carries the bump **and** reports *OTA health: OK*,
   which is the health check confirming that host and a rebuild of it agree.

> **Drift can also come from the resolver, not from a plugin the app added.**
> A job's `pub get` takes the newest compatible version of everything, so a
> transitive plugin whose own constraints are loose can differ between a host
> build and a patch build hours later. The 2026-12-11 patch against 1.2.3+31 was
> refused with `PATCH_NATIVE_CHANGE: Native plugin/build hook changed: sqflite`
> for exactly that reason, with no app change involved — and that refusal is
> **not** fixable from the patch side (ship a new host and patch from it
> onwards). `pubspec.lock` is therefore **committed**, written by
> `.github/workflows/lockfile.yml` (the phone checkout has no Flutter SDK, so CI
> is the only place that can resolve it), and every job resolves with
> `flutter pub get --enforce-lockfile`: a stale lock fails the run loudly instead
> of silently re-resolving and breaking the next patch.

### The release health check

Every release, immediately after it saves its baseline, runs one `patch` against
the host it just built and expects `PATCH_NO_CHANGES`, i.e. "nothing differs from
the baseline". The outcome is written into the run summary:

| Summary | Meaning | What to do |
|---|---|---|
| **OTA health: OK** | The baseline matches; patches will work for this build | Nothing |
| **OTA health: FAILED — this host is not patchable** | `PATCH_NATIVE_CHANGE` | The release still publishes (users should get the APK), but nothing can ever be hot-fixed into it. Find the cause below and ship a new version |

`PATCH_NO_CHANGES` is an error code from `patch` (exit 2) and that is the healthy
answer here.

### A Gradle fetch failure is not a patch verdict

`patch` and `build` run in a **fresh** `android/` work dir, so Gradle re-fetches
its artifacts, and the public Maven mirrors answer `429`/`5xx` often enough that
this has killed two patch runs and — worse — could have pushed the release job
into its *plain-APK* fallback, shipping a host that can never be patched.

Both jobs now:

- cache `~/.gradle/caches` and `~/.gradle/wrapper` (keyed on the Flutter version
  and `pubspec.lock`), so a warm runner needs no network for the common case;
- raise Gradle's own retries
  (`org.gradle.internal.repository.max.retries=3`, 2 s initial backoff) through
  `GRADLE_OPTS`;
- retry the `flutter_patcher` command itself up to **three times**, and **only**
  when the failure names a network fetch (`downloading artifacts`, `could not
  resolve/get`, `timed out`, `429`). A `PATCH_NATIVE_CHANGE`, a bad key or a
  compile error still fails on the first attempt — those do not improve by
  waiting;
- cap every `flutter_patcher` invocation at **12 minutes** (`timeout`, live
  `tee`d output) and stop on a timeout instead of retrying the hung process, so
  a stalled Maven fetch cannot consume the job budget (2026-12-25).

So if a patch run fails again, read the JSON: `"phase":"apk"` with
`Gradle threw an error while downloading artifacts` after three attempts is an
outage on the mirrors, not a fault in the build; the next run will normally pass.

### When `patch` says `PATCH_NATIVE_CHANGE`, check in this order

1. `pubspec.yaml` still pins `flutter_patcher` to the host's version.
2. Both workflows use the same runner image and the same `FLUTTER_VERSION`.
3. Nothing native changed since the host commit: `git diff <host>..HEAD` for
   `android/`, a native plugin, a plugin added to `pubspec.yaml`, or a build
   hook.
4. Line endings: every tracked text file is `LF`. A `CRLF` checkout makes every
   file differ, byte for byte.
5. The asset **set** is unchanged — a patch can add or change assets, never
   remove them. (Taking the dev mushaf fonts from 10 pages down to 5 removes
   five assets, so that change needs a new host. **This is exactly why Stage E
   shipped as `1.3.0+33` and not as a patch**: it deleted the last of the QCF
   fonts outright, so the asset set shrank. A stage that only *removes* build
   inputs still needs a host unless it keeps the asset list identical.)
6. A baseline exists for that `versionCode` on the `patches` release.

If the installed build cannot be fixed, the documented remedy is a new host:
bump `version: X.Y.Z+N` in `pubspec.yaml` and release. That also writes a fresh
baseline, so patching works again from that build onward.

## Troubleshooting

- **No patch arrives.** Open `Profile → التحديثات` and press **فحص التحديثات**:
  the card and the snackbar say exactly what happened. The engine must be
  *available* (a host build, Android 9+, `arm64-v8a`), the installed
  `versionCode` must match the catalog entry, and the patch `seq` must be above
  the accepted `seq`.
- **`PATCH_BASELINE_INCOMPATIBLE`.** The patch job used a different Flutter
  version than the host. Both use `FLUTTER_VERSION` (3.50.1 — the newest
  Flutter `flutter_patcher` builds engines for); keep them equal.
- **`BASELINE_NOT_FOUND`.** The baseline archive is missing the target build.
- **`file: null` from `patch`.** The signer is missing or holds another key —
  check the `FLUTTER_PATCHER_KEYS` secret.
- **`BASELINE_INVALID: interface_detailed.json`.** A bytecode host hit the
  64 MB interface cap (see "Why the `so` strategy" above). Build with
  `--strategy so`.
- **A patch trips the circuit breaker.** `lastBootDiagnostic.status` is
  `droppedCircuitBreaker`; the app clears the local blacklist and runs a silent
  recovery check on the same cold start. A missing file or transient failure is
  repaired in place; if the same sequence genuinely crashed three times, native
  flutter_patcher keeps its accepted-sequence high-water mark, so publish a
  fixed patch with a higher sequence (withdrawn/broken patches should not be
  re-run). The diagnostics card shows the persisted boot/recovery reason.

The gate itself lives in **`tool/check_ota_gate.sh`**, so the release job and the
self-test run the same code — a rule you cannot demonstrate is a rule you are only
trusting. Prove it any time with:

```bash
gh workflow run ci.yml -f drill_ota_gate=true   # seconds; builds nothing
```

That runs the `ota_gate_self_test` job, which feeds the gate a catalog with
`ota: false` and **requires it to refuse**, then a patchable one and requires it
to pass. The release job is skipped outright during a drill, so a drill can never
publish anything.

