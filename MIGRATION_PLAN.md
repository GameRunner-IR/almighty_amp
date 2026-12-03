# Almighty Amp 2.0 — Migration Plan

> **Archived (2026-12-03):** superseded by the `open_blue_plus 1.1.0` BLE migration. FlutterBluePlus references below describe earlier stages and are kept for history only.

Status: **Phase 2 — Toolchain and Dependency Modernization complete. Original Phases 2 and 3 are merged; awaiting approval for Phase 3.**
Baseline commit: `d3d7d79571c7f0ee89759c7889286e147d099364` (`master`, `disconnect before close - windows`).  
Migration branch: `migration/v2-modernization`, created from the baseline commit. Small scoped commits are recorded in `MIGRATION_STATUS.md`.

> Strategy revision: the original split between a toolchain-only Phase 2 and a dependency-upgrade Phase 3 was too restrictive. Toolchain and dependency upgrades are now one controlled, incremental phase. The direct `media_kit` migration remains a separate later phase.

---

## 0. Rules of engagement

1. Never do the entire migration in one operation.
2. Complete one phase, validate it, document it, then stop for approval.
3. Never combine unrelated upgrades or architectural changes into one commit.
4. Preserve the current working version as the fallback baseline.
5. Never overwrite, discard, reset, stash, or rewrite unrelated user changes.
6. Never force-push, rewrite history, or modify existing tags. Tag `archive-main-2026-11-26` must remain untouched.
7. Verify APIs against the actual selected package/source versions, not old tutorials or assumptions.
8. No speculative fixes, refactors, features, or optimizations.
9. Keep Windows changes isolated from Android/iOS/web/Linux unless a verified compatibility issue requires otherwise.
10. Keep the existing Windows BLE fixes. Do not replace the BLE plugin merely because a newer version exists.
11. No release publication or push without explicit authorization.

---

## 1. Baseline snapshot

### Git state

| Item | Value |
|---|---|
| Original branch | `master` |
| Migration branch | `migration/v2-modernization` |
| Baseline commit | `d3d7d79571c7f0ee89759c7889286e147d099364` |
| Baseline date | 2026-11-26T20:03:03+03:30 |
| Existing tag | `archive-main-2026-11-26` (not modified) |
| Working tree | Six files reported as modified, but `git diff --exit-code` returned `0`; blob hashes are identical. The difference is CRLF/LF normalization noise only. No content changes were overwritten. |

The six line-ending-only files are:

- `lib/UI/mainTabs.dart`
- `lib/bluetooth/ble_controllers/BLEController.dart`
- `lib/platform/window_close_handler.dart`
- `plugins/bluetooth_low_energy_windows/windows/platform_thread_dispatcher.hpp`
- `plugins/just_audio_windows/windows/just_audio_windows_plugin.cpp`
- `plugins/just_audio_windows/windows/player.hpp`

### Toolchain and environment

| Item | Current value |
|---|---|
| Flutter | 3.16.9, channel `[user-branch]`, framework `41456452f2`, engine `f40e976bed` |
| Dart | 3.2.6 |
| Root SDK constraint | `sdk: ">=3.0.0 <=4.0.0"` |
| Resolved lockfile SDK | `dart >=3.2.3 <4.0.0`, `flutter >=3.16.6` |
| Pub mirror | `https://mirror-flutter.runflare.com` |
| Flutter asset mirror | `https://mirror-gcs.runflare.com` |
| Windows | Windows 10+, VS Build Tools 2022 `17.14.37906.3`, Windows 10 SDK `10.0.26100.0` |
| Android | SDK 36.0.0, Android Studio 2026.1.1, all licenses accepted |
| Web | Chrome 158.0.8127.38 |

### Baseline build/test status (actually executed in this audit)

| Command | Result |
|---|---|
| `flutter build windows --debug` | Passed. `build\windows\x64\runner\Debug\AlmightyAmp.exe` produced in ~96.6s. |
| `flutter build apk --debug` | Passed. `build\app\outputs\flutter-apk\app-debug.apk` produced in ~108.3s. Pre-existing Kotlin `FlutterMain` deprecation warning was emitted and stored under `android\.gradle\kotlin\errors\`, but exit code was `0`. |
| `flutter test` | Exit `1`. 58 tests passed; 1 pre-existing failure: `test/widget_test.dart` cannot compile because `MyApp` does not exist. |
| `flutter analyze --no-pub` | Exit `1`. 14,490 issues: 36 errors, 57 warnings, 14,397 infos. Most errors originate in vendored plugins (notably Pigeon API files). Application-level baseline error: `test/widget_test.dart`. Application-level: 11 warnings, 913 infos. This is not clean at baseline and must not be attributed to migration without comparison. |
| Windows release build | Not re-run in this audit. Historical note: an earlier attempt failed with `LNK1104` while `AlmightyAmp.exe` was running. Retry only after closing the running executable. |

---

## 2. Target architecture

### Windows

```text
Application audio abstraction
  -> media_kit (direct API)
  -> libmpv / FFmpeg
  -> WASAPI audio output
```

`just_audio_media_kit` is **not** the final architecture. It was evaluated earlier as a low-effort bridge but is explicitly rejected here because the objective is direct control over media_kit features and lifecycle.

### Non-Windows

Android, iOS, web, and Linux keep the existing `just_audio` path initially. Android is the primary non-Windows target and must remain functional.

### Shared application layer

Introduce only the smallest platform-independent interface required by the actual code. It must not leak `AudioPlayer` or media_kit `Player` objects into shared code.

Minimum required surface, based on the audit:

- load local file / content URI / HTTPS URL / bundled asset
- play, pause, stop
- seek
- read duration and position
- observe position, duration, state, buffering, and completion
- set speed and pitch
- set looping (asset calibration only; jam-track looping is manual)
- dispose and release native resources
- report errors

---

## 3. Audio architecture audit summary

Three `AudioPlayer` construction sites exist:

| Owner | Purpose | Source | Notes |
|---|---|---|---|
| `lib/audio/automationController.dart` | Jam-track playback and automation; also instantiated by editor | `ProgressiveAudioSource(Uri)` from local path or URL | Owns a 5 ms `createPositionStream` and exact `position == duration` loop/completion detection. `play()` does `play()` then `seek(player.position)`. |
| `lib/UI/pages/calibration.dart` | Calibration loop | `setAsset('assets/audio/calibration.wav')` | Uses `LoopMode.one` and a 1–100 ms position stream; toggles amp channel at `500 ms + latency`. |
| `lib/audio/widgets/online_source/search_screen.dart` | Search/preview playback | `ProgressiveAudioSource(Uri.parse(url))` | Recreated per preview; uses `positionStream`, `player.position`, `player.duration`. |

`SetlistPlayerState` owns the global jam-track `AutomationController`; `JamTracks` tab is keep-alive, so that player can remain loaded while stopped. Editor and calibration/preview can coexist with it; up to three live players are possible.

No app usage exists for `SilenceAudioSource`, `ClippingAudioSource`, concatenating sources, or shuffle APIs. Jam-track looping is manual (whole-track loop, loop points, AB repeat), not `just_audio` `LoopMode`.

Critical precision dependencies:

- `automationController.dart` requests `createPositionStream(steps: 1, minPeriod: 5.ms, maxPeriod: 5.ms)`.
- Preset events switch when `eventTime <= position - latency * (1 / _speed)`.
- `_speed` is currently `final int _speed = 1`, so latency compensation ignores actual track speed. This is pre-existing and must not be “fixed” opportunistically.
- Seeking calls `_updateActiveEvent()` using the synchronous `player.position` getter.
- Loop/completion uses exact equality with `player.duration`; this is fragile and must be preserved or explicitly changed only if a verified migration defect requires it.
- Windows native `setPitch` is currently a no-op, while pitch UI is shown on Windows. media_kit uses `scaletempo` when `PlayerConfiguration(pitch: true)` is set. This is a behavior difference that needs explicit validation/decision.

Detailed file/line map is recorded in `MIGRATION_NOTES.md`.

---

## 4. BLE and native audit summary

Existing fixes that must be preserved:

- Vendored `plugins/bluetooth_low_energy_windows` version `6.0.0+almighty.1`:
  - deterministic GATT teardown: CCCD revocation only for manager-enabled characteristics, then close `GattSession` / `GattDeviceService` / `BluetoothLEDevice`;
  - WinRT-to-Flutter event marshalling via `BlePlatformThreadDispatcher`;
  - Pigeon patch for async native `Disconnect`;
  - `MaintainConnection=true` deliberately not set.
- Bounded BLE write queue in `lib/bluetooth/ble_controllers/BLEController.dart`:
  - `maxWriteAttempts = 3`;
  - backoff 50–500 ms;
  - dropped-packet cap 20;
  - queue cleared on device change/disconnect;
  - no recursive retry.
- Settings disconnect path must remain exactly `BLEMidiHandler.instance().disconnectDevice()`.
- Window close path:
  - native `almighty_amp/window_close` channel, method `requestClose`;
  - Dart always replies, even on timeout/error;
  - native waits up to 2000 ms;
  - private `WM_APP + 1` message triggers `DestroyWindow`;
  - duplicate close requests must share one disconnect;
  - no close-event loop.
- Keep `cabinetSupport=false`; do not introduce a Plug Pro CAB block on MKII.

The BLE plugin must remain pinned until any newer version has the GATT teardown and thread-dispatcher patches ported and hardware-verified. `flutter_blue_plus` 1.4.0 and `mighty_ble` 1.0.0 are also forks and must not be blindly replaced; `flutter_blue_plus` 2.x contains many breaking API changes and needs a dedicated sprint.

The detailed native/platform audit is recorded in `MIGRATION_NOTES.md`. Additional preservation items from that audit:

- Android currently uses Gradle 7.4, AGP 7.3.0, Kotlin 1.8.22, compileSdk 34, minSdk 19, targetSdk 34, and has no `ndkVersion` declaration. Its manifest and vendored plugin manifests contain legacy Bluetooth/location permissions that must not be changed speculatively.
- Windows runner initializes COM with `COINIT_APARTMENTTHREADED`, calls `SetQuitOnClose(true)`, and the close path uses `WM_APP + 1` plus `DestroyWindow`.
- The platform-thread dispatcher is applied to the central BLE manager path used by this app. The peripheral manager still has direct Pigeon calls from WinRT callbacks with TODO thread-safety comments; this is pre-existing and out of scope for audio migration.
- `mighty_ble` is a local path dependency but is not selected by `BLEMidiHandler`; rewriting it is not required for the current app path.

---

## 5. Dependency and toolchain audit

### 5.1 Target toolchain

Sources: official Flutter Windows release manifest and Flutter 3.50.1 template/source files.

| Item | Current | Proposed target | Rationale / risk |
|---|---:|---:|---|
| Flutter | 3.16.9 | **3.50.1** | Current stable as of 2026-11-20 (`ae9b586f34a8443573f82ef57c3bf914a908cbf7`). Large jump; requires staged validation. |
| Dart | 3.2.6 | **3.14.0** | Bundled with Flutter 3.50.1. Enables most current package versions. |
| Root SDK constraint | `>=3.0.0 <=4.0.0` | `>=3.2.3 <4.0.0` initially, then `^3.14.0` after Phase 2 | Current inclusive `<=4.0.0` is undesirable. Final value must match the chosen Flutter channel policy. |
| AGP | 7.3.0 | **9.3.1** | Flutter 3.50.1 template value (`templateAndroidGradlePluginVersion`). |
| Gradle | 7.4-all | **9.5.0-all** | Flutter 3.50.1 template value (`templateDefaultGradleVersion`). |
| Kotlin | 1.8.22 | **2.4.20** | Flutter 3.50.1 template value (`templateKotlinGradlePluginVersion`). |
| Java | legacy/default | **17** | Flutter 3.50.1 template requires Java 17. |
| compileSdk | 34 | **36** | Flutter 3.50.1 `gradle_utils.dart`. |
| targetSdk | 34 | **36** | Flutter 3.50.1 `gradle_utils.dart`. |
| minSdk | 19 | **24 (approved)** | Flutter 3.50.1 default is 24 and rejects values below 23. The user explicitly approved raising the effective value from 19 to 24 after the toolchain auto-restored `flutter.minSdkVersion`. |
| NDK | unset | **28.2.13676358** | Flutter 3.50.1 template value. |
| Gradle DSL | Groovy + legacy `flutter.gradle` / `app_plugin_loader.gradle` | Kotlin DSL + `dev.flutter.flutter-gradle-plugin` / plugin loader | Required/strongly expected by modern Flutter. High-risk Android config change. |
| Windows CMake | 3.14 minimum | 3.14 minimum | Flutter 3.50.1 Windows template still uses `cmake_minimum_required(VERSION 3.14)`. |
| Visual Studio | 2022 Build Tools 17.14.37906.3 | unchanged | Already satisfies modern Flutter Windows builds. |

### 5.2 Direct dependency plan

This table is now the working upgrade queue for the merged Phase 2, not a Phase 3 backlog. Upgrades must still be applied in small logical batches with resolution, analysis, tests, builds, diff inspection, and documentation after each batch. Prefer maintained releases over permanent compatibility workarounds.

Classification: **S** = safe minor/patch; **M** = major/API change; **A** = abandoned or unmaintained; **R** = requires replacement; **P** = pin temporarily; **H** = high-risk dedicated work item.

| Package | Locked | Proposed action | Class | Risk |
|---|---:|---|---|---:|
| `permission_handler` | 10.4.5 | 12.0.3 (13.x raises minSdk) | M | Medium |
| `path_provider` | 2.1.4 | 2.1.6 + `path_provider_android 2.2.16` override | S | Medium |
| `html` | 0.15.6 | 0.15.7 | S | Low |
| `just_audio` | 0.9.42 | 0.9.46 (0.10.x pulls audio_session requiring minSdk 24) | M | Medium |
| `just_audio_windows` | 0.2.3+1 fork | Keep for rollback until Phase 7; hosted 0.2.4 is available | P | Low/Medium |
| `file_selector` | 1.0.3 | 1.1.0 | S/M | Low/Medium |
| `tinycolor2` | 3.0.1 | Pin; replace with `Color`/`material_color_utilities` | A/R | Medium/High |
| `wakelock_plus` | 1.1.6 | 1.3.3 exact (newer releases raise minSdk) | M | Medium |
| `package_info_plus` | 4.2.0 | 8.3.1 (bounded by wakelock_plus and minSdk 19) | M | Medium |
| `device_info_plus` | 8.2.2 | 12.4.0 (13.x raises minSdk to 21) | M | Medium |
| `url_launcher` | 6.3.0 | 6.3.3 + `url_launcher_android 6.3.15` override | S | Medium |
| `drag_and_drop_lists` | 0.3.3 fork | 0.4.2, after reviewing fork diff | S | Low/Medium |
| `qr_utils` | 0.1.5 fork | Replace gallery QR scanning | R | High |
| `audio_waveform` | 0.1.0 fork | Replace with `audio_waveforms` 2.0.2 (renamed) | R | High |
| `youtube_explode_dart` | 2.5.3 | 3.1.0, with functional smoke tests | M | High |
| `audio_picker` | 1.0.0 fork | Replace multi-select with `file_picker(allowMultiple: true)` | R | High |
| `file_picker` | 0.0.1 fork | Hosted 13.4.1 | M/R | High |
| `on_audio_query` | 2.9.0 | Pin temporarily; plan replacement. Batch 4 normalizes the unmaintained Android library's compileSdk metadata in the root Gradle script. | A/P | Medium |
| `page_view_indicators` | 2.0.0 | Pin/vendor or replace | A/R | Medium |
| `uuid` | 3.0.7 | 4.6.0 | M | Low/Medium |
| `marquee_text` | 2.5.0+1 | Replace or vendor with relaxed SDK bound | A/R | Medium/High |
| `flutter_blue_plus` | 1.4.0 fork | 2.3.15 only in dedicated BLE sprint | M/H | High |
| `flutter_web_bluetooth` | 0.2.4 | 1.2.0 (web-only) | M | Medium |
| `mighty_ble` | 1.0.0 fork | Rewrite alongside FBP migration | H | High |
| `flutter_midi_command` | 0.3.7 fork | 1.4.0 in dedicated native sprint | M/H | High |
| `undo` | 1.5.0 | 1.6.0 | S | Low |
| `flutter_typeahead` | 4.8.0 | Keep 4.8.0; upgrade is deferred because 6.x/7.x require `TypeAheadField` API rewrite | M | Medium/High |
| `flutter_keyboard_visibility` (transitive) | 5.4.1 | 7.0.1 override in batch 4 | M | Medium |
| `screenshot` | 2.5.0 | 3.0.0 | M | Medium |
| `share_plus` | 7.2.2 | 12.0.2 (13.x raises minSdk to 21) | M | Medium |
| `convert` | 3.1.1 | 3.1.2 | S | Low |
| `pocketbase` | 0.16.0 | 0.26.0 | M | High |
| `bluetooth_low_energy_platform_interface` | 6.0.0 | 6.2.1, lockstep with Windows impl | S/M | Medium |
| `bluetooth_low_energy_windows` | 6.0.0+almighty.1 | Pin; port patches only in dedicated BLE sprint | P/H | High |
| `qr` | 3.0.1 | 4.0.1 | M | Medium/High |
| `zxing2` | 0.2.4 | No change | S | Low |
| `flutter_launcher_icons` (dev) | 0.11.0 | 0.14.4 | S | Low |
| `flutter_lints` (dev) | 2.0.3 | 6.0.0 | M | Low, analyzer churn only |
| `flutter_test` (dev) | SDK | No version change | S | Low |
| **New on Windows** | — | `media_kit 1.2.6` + `media_kit_libs_windows_audio 1.0.9` | H | High |

Transitive notes:

- `just_audio_platform_interface` 4.6.0 is current and supports both current and target SDKs.
- `audio_session` 0.1.21 is moved to 0.1.25 with `just_audio 0.9.46`; 0.2.x requires Android minSdk 24 and is deferred with the `just_audio 0.10.x` upgrade.
- `media_kit_libs_windows_audio` 1.0.9 has not been updated since 2023 and downloads a libmpv 7z from GitHub at build time; offline/restricted builds are a risk.
- The mirror does not serve `audio_waveform`; it serves the renamed `audio_waveforms`.

### 5.3 media_kit Windows risk findings

Version-compatible choices:

| Package | Version | Constraint |
|---|---:|---|
| `media_kit` | 1.2.6 | `>=3.1.0 <4.0.0` |
| `media_kit_libs_windows_audio` | 1.0.9 | `>=2.17.0 <4.0.0`, Flutter `>=3.0.0` |

Earlier notes that `media_kit 1.2.6` requires Dart `^3.6.0` are superseded by the actual mirror metadata checked in this audit.

Known open issues relevant to the target version family:

- **media-kit#1449 (OPEN):** `Player.dispose()` calls `CoUninitialize` on the platform thread without matching `CoInitializeEx`; after repeated disposals OLE drag-and-drop can break permanently and COM-holding plugins can fail at exit. PR **#1479 (OPEN, unmerged)** moves `mpv_terminate_destroy` to `Isolate.run`. A local patch/workaround is required before Phase 5.
- **media-kit#1482 (OPEN, Backlog):** flag properties use `calloc<Bool>` (1 byte) while libmpv reads a 4-byte `int`; `pause=false` can become `true`. Fix is `calloc<Int32>`. Must be patched/vendored or verified absent.
- **media-kit#1444 (CLOSED by reporter):** WASAPI `thread_reset` hard crash on first unpause, reproduced with a Bluetooth headset. Closed without a package fix; treat as unresolved risk.
- `media_kit_libs_windows_audio` bundles an old libmpv build and builds require GitHub DLL download with MD5 verification.

Therefore media_kit is SDK-compatible but **high runtime risk**. It is not assumed to fix the NUX NGA-20 BLE + A2DP coexistence issue; Phase 6 must measure it.

---

## 6. Phases, dependencies, risks, and acceptance criteria

### Phase 0 — Baseline and safety (COMPLETE)

Scope: read-only inspection, baseline identification, working-tree protection, branch preparation.

Acceptance criteria:

- baseline commit identified — yes;
- existing changes protected — yes (line-ending-only, no content changes touched);
- build status documented — yes;
- migration branch safely established — yes.

### Phase 1 — Dependency and toolchain audit (COMPLETE)

Scope: read-only audit of toolchain, dependencies, Android/Windows config, audio and BLE architecture, media_kit risks.

Acceptance criteria:

- complete justified dependency plan — this document plus `MIGRATION_NOTES.md`;
- target versions selected — yes, subject to approval;
- no source/dependency/config changes — yes.

### Phase 2 — Toolchain and Dependency Modernization

Scope: Flutter `3.50.1` / Dart `3.14.0`, Android toolchain modernization, Windows build configuration compatibility, required application API changes, and incremental dependency upgrades. This is the merged original Phase 2 + Phase 3. No audio backend migration, no media_kit, and no audio architecture rewrite.

Dependencies: Phase 1 approval.

Risks: Android DSL/AGP/Gradle/Kotlin jump; `minSdk` policy; deprecated APIs; plugin SDK constraints; dependency API churn; abandoned packages; line-ending noise in the working tree.

Upgrade policy:

- Inspect current version, maintenance status, changelog, breaking changes, target SDK compatibility, and required app changes before each upgrade.
- Upgrade in small logical batches; prioritize toolchain blockers, abandoned/obsolete packages, known incompatibilities, relevant fixes, then safe remaining upgrades.
- Prefer maintained package releases over permanent Pub-cache or Gradle workarounds.
- Audio packages may be upgraded for compatibility, but `just_audio` remains on all current platforms and no playback logic is rewritten.
- BLE/MIDI packages are upgraded only for verified compatibility or a concrete defect; vendored local fixes and Windows BLE behavior must be preserved.
- Keep Android `minSdk 19` initially. Stop and request approval if an upgrade requires a higher value. Flutter 3.50.1 itself resolves `flutter.minSdkVersion` to 24 and auto-restores it after an explicit 19; the user approved the effective value 24 before dependency work continued. No `skipDependencyChecks` override was introduced.

Acceptance:

- verified Flutter/Dart versions;
- Android debug build succeeds from repository state, without Pub-cache patches;
- Windows debug build succeeds from repository state, without Pub-cache patches;
- no unexplained new analyzer errors relative to baseline;
- no intentional audio, BLE, or MIDI behavior change;
- each dependency batch documented with old/new versions, reason, breaking changes, affected files, tests, and risk.

#### Phase 2 execution log (2026-11-28)

- Flutter `3.50.1` / Dart `3.14.0` installed at `C:\flutter3501`; `flutter doctor -v` passed. `C:\flutter316` was preserved.
- `pub get` completed; the initial SDK-only lockfile update has since been superseded by dependency upgrades.
- In-scope Material/Theme API fixes applied; the scoped analyzer is back to the baseline state: one pre-existing `MyApp` error, 12 warnings, and infos only.
- Android config migrated to Kotlin DSL, Gradle `9.5.0`, AGP `9.3.1`, Kotlin `2.4.20`, JVM 17; vendored Android plugin build scripts updated for Gradle 9; NDK `28.2.13676358` installed locally. `targetSdk` remains `34`; `minSdk` is `flutter.minSdkVersion`, which resolves to 24 under Flutter 3.50.1.
- Vendored `audio_picker` and `qr_utils` were migrated to embedding-v2 registration, and stale Registrar imports/shims were removed from `audio_waveform` and `flutter_midi_command`. BLE/MIDI implementation code was not touched.
- Windows debug build reaches Dart compilation and fails in the current dependency set on `win32 4.1.4` (`UnmodifiableUint8ListView` removed in Dart 3.14) and `screenshot 2.5.0` (`ViewConfiguration(size:)` removed in Flutter 3.50).
- Android debug build in the current dependency set fails on removed v1 embedding APIs in hosted `path_provider_android`, `url_launcher_android`, and `permission_handler_android`; after temporary cache-only patches, further blockers appeared in `audio_session`/`just_audio` AAR metadata, `package_info_plus` Kotlin null-safety, and stale Kotlin JVM-target validation metadata.
- Temporary Pub-cache-only compatibility probes produced both `build\windows\x64\runner\Debug\AlmightyAmp.exe` and `build\app\outputs\flutter-apk\app-debug.apk`, proving there are no remaining project-code blockers. All cache files were restored immediately; no permanent cache patch was kept.
- Under the revised strategy, these findings were resolved through maintained dependency upgrades where available; the unmaintained `on_audio_query_android` compileSdk metadata is normalized in the repository Gradle script. The merged phase was not complete until both builds passed from the repository state.
- Dependency batch 1 completed: `screenshot 2.5.0 → 3.0.0`, `device_info_plus 8.2.2 → 12.4.0`, `package_info_plus 4.2.0 → 8.3.1`, `share_plus 7.2.2 → 12.0.2`, `wakelock_plus 1.1.6 → 1.3.3` (exact), and transitive `win32 4.1.4 → 5.15.0`. Versions that would raise platform-plugin minimums above 19 were deliberately not selected. Pub get, scoped analyzer, three affected test files, and Windows debug build all passed; see `MIGRATION_NOTES.md` for the full record.
- Dependency batch 2 completed: `path_provider 2.1.4 → 2.1.6`, `url_launcher 6.3.0 → 6.3.3`, `permission_handler 10.4.5 → 12.0.3`, plus explicit platform overrides `path_provider_android 2.2.16` and `url_launcher_android 6.3.15`. Pub get and scoped analyzer passed; Android build no longer hits v1 embedding errors and advanced to the `audio_session` AAR metadata blocker.
- Dependency batch 3 completed: `just_audio 0.9.42 → 0.9.46` and transitive `audio_session 0.1.21 → 0.1.25`. Pub get, scoped analyzer, 58 non-`widget_test.dart` tests, and the Windows debug build passed; Android advanced past `audio_session` and stopped at `flutter_keyboard_visibility 5.4.1` (compiled against android-31).
- Execution stopped at the minSdk gate: Flutter 3.50.1 resolves `flutter.minSdkVersion` to 24, rejects values below 23, and auto-restores `flutter.minSdkVersion` after an explicit `minSdk = 19`. The user approved the effective value 24 before continuing.
- Dependency batch 4 completed: `flutter_keyboard_visibility 5.4.1 → 7.0.1` by override, with platform packages moved to 2.x/3.x, plus repository-side `compileSdk` normalization to 36 for Android library plugins with stale metadata. Pub get, scoped analyzer, tests, Windows debug build, and Android debug build passed from repository state; see `MIGRATION_NOTES.md` for full results and logs.
- Phase 2 acceptance is complete: both Windows and Android debug builds pass from repository state without Pub-cache patches, and the scoped analyzer remains at baseline. Execution is stopped before Phase 3 pending explicit approval.

### Phase 3 — Audio abstraction design

Scope: concrete design only; no implementation.

Must document: exact player instances, API usage, stream/event mapping, error handling, init/dispose, multiple-player lifecycle, position synchronization, asset/file/URL handling, and exact media_kit 1.2.6 APIs.

Dependencies: Phase 2 green; media_kit source inspected at the pinned version.

Risks: 5 ms position stream has no direct media_kit equivalent; duration/state semantics differ; COM/dispose issue; pitch behavior differs.

Acceptance: internally consistent design covering every actual use case; reviewed before code changes.

### Phase 4 — Direct media_kit implementation on Windows

Scope: implement Windows backend with media_kit directly. Keep Android/non-Windows just_audio. Keep old Windows backend available for comparison/rollback.

Dependencies: approved Phase 3 design; local media_kit patches for #1449 and #1482 or verified equivalents.

Risks: native DLL packaging; build-time download; COM lifecycle; multiple players; position/timing regressions; shutdown behavior.

Acceptance:

- Windows playback works through media_kit directly;
- all required source types, seeking, speed, pitch decision, looping, duration/position, disposal, and multiple players preserved;
- Android/non-Windows behavior unchanged.

### Phase 5 — Audio regression and Bluetooth interaction testing

Scope: reproducible A/B comparison of old `just_audio_windows` backend and new media_kit backend under identical conditions.

Conditions to measure:

- app open + BLE connected to NUX NGA-20 (known problematic);
- app closed + BLE connected (known good);
- app open + BLE disconnected (known good);
- Android with same device (known good).

Measure with timestamps:

- first playback;
- pause/resume;
- resume after silence;
- repeated pause/resume;
- seek while playing;
- speed change;
- pitch change;
- multiple players;
- disposal/recreation;
- app shutdown.

Dependencies: Phase 4 implementation.

Risks: hardware dependency; Bluetooth variability; no guarantee media_kit fixes the issue.

Acceptance: recorded comparison with measured results, not an assumption.

### Phase 6 — Cleanup and removal of obsolete audio dependencies

Scope: only after Phase 5 passes. Remove old Windows audio implementation and obsolete patches; keep just_audio where non-Windows uses it; remove unused imports/compatibility code; update docs.

Dependencies: Phase 5 acceptance.

Acceptance: no accidental dependency on the old Windows backend remains.

### Phase 7 — Final validation and Version 2 preparation

Scope: clean Android build, clean Windows build, analyze, tests, manual regression checklist, BLE and audio lifecycle validation, multiple-player validation, shutdown validation, dependency audit, release config review; update README/build docs/version. No publish or push.

Acceptance: all checklist items recorded with actual commands and results; blockers listed honestly.

---

## 7. Regression checklist

At minimum, preserve and verify:

### Audio

- app startup;
- jam-track first playback after fresh start;
- pause/resume;
- seek;
- position updates;
- preset event switching and latency compensation;
- whole-track loop, loop points, AB repeat, cancel loop;
- speed adjustment;
- pitch adjustment (with explicit Windows behavior decision);
- calibration asset loop and latency save;
- search/preview playback;
- multiple simultaneous players;
- player disposal and recreation;
- audio shutdown behavior;
- no audible clicks.

### BLE/MIDI

- BLE scanning;
- connect and reconnect without app restart;
- repeated connect/disconnect cycles;
- MIDI controls;
- preset loading;
- notifications;
- SysEx;
- disconnect from settings while audio continues;
- close with title-bar X while connected;
- Windows releases BLE after close;
- `cabinetSupport=false` and no MKII Plug Pro CAB block.

### Platform isolation

- Android build and core audio/BLE behavior unchanged;
- iOS/web/Linux code paths not altered except where Flutter/Dart upgrade requires compilation fixes.

---

## 8. Commit strategy

Suggested commit boundaries, one phase at a time. The merged Phase 2 is itself split into small commits; no single commit should mix unrelated dependency groups:

1. baseline migration setup (migration documents);
2. Flutter/Dart toolchain and Android/Windows configuration compatibility;
3. in-scope API compatibility fixes and vendored plugin registration fixes;
4. toolchain-blocking dependency batch (for example, `device_info_plus`, `screenshot`, `path_provider`, `url_launcher`, `permission_handler`);
5. Android compile/Kotlin dependency batch (for example, `package_info_plus`, `share_plus`, `wakelock_plus`, `just_audio`/`audio_session`);
6. remaining safe dependency batches, each separately;
7. audio abstraction design;
8. direct media_kit Windows backend;
9. audio regression fixes;
10. legacy backend removal;
11. Version 2 release preparation.

Before each commit: inspect `git diff`, inspect `git status`, exclude unrelated changes, confirm generated files are intentional, and confirm the commit contains only the current phase. Do not push without explicit approval.

---

## 9. Execution stop gates

- After Phase 1: **stop now** and wait for approval.
- After the merged Phase 2: **stop and request approval before Phase 3 (audio abstraction design)**. Summarize all dependency batches, build/test evidence, and unresolved items.
- After every later phase: summarize modifications, file list, dependency changes, commands, build/test results, unresolved issues, journal updates, and next phase; then stop and wait for approval.
- Any failure: stop the phase, identify smallest cause, classify migration-related vs pre-existing, propose minimal fix, and do not continue from a broken intermediate state unless explicitly approved.
