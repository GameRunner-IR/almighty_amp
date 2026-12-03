# Almighty Amp 2.0 — Migration Notes

> **Archived (2026-12-03):** superseded by the `open_blue_plus 1.1.0` BLE migration. FlutterBluePlus and `mighty_ble` references below describe earlier stages and are kept for history only.

These notes record technical decisions, package version choices, API changes, audit evidence, and deviations from the original plan. They are updated after every completed phase.

---

## Strategy revision (2026-11-28)

The original split between a toolchain-only Phase 2 and a dependency-upgrade Phase 3 has been merged. Phase 2 is now **Toolchain and Dependency Modernization**: Flutter/Dart upgrade, Android toolchain modernization, Windows compatibility, required app API changes, and incremental dependency upgrades in one controlled phase. The direct `media_kit` migration remains a separate later phase (new Phase 4).

The temporary Pub-cache compatibility probes were diagnostic only. No permanent Pub-cache patch will be used; compatibility findings are being resolved through maintained dependency upgrades.

---

## Dependency batch 1 — Windows blockers and Plus plugins (2026-11-28)

| Package | Old | New | Reason | Breaking changes / app impact | Files affected | Tests | Risk |
|---|---:|---:|---|---|---|---|---:|
| `screenshot` | 2.5.0 | 3.0.0 | 2.5.0 declares `flutter <3.22.0` and uses removed `ViewConfiguration(size:)`; 3.0.0 declares `flutter >=3.22.0`. | API used by app (`capture()`, `captureAndSave()`) unchanged. | `pubspec.yaml`, `pubspec.lock` | build, analyze | Low |
| `device_info_plus` | 8.2.2 | 12.4.0 | Removes old win32 4.x dependency; 13.x raises Android minSdk to 21, so 12.4.0 is the newest compatible release. | `androidInfo.version.sdkInt` usage unchanged. | `pubspec.yaml`, `pubspec.lock` | build, analyze | Low |
| `package_info_plus` | 4.2.0 | 8.3.1 | 4.2.0 fails Kotlin 2.4 null-safety checks; 8.3.1 is the newest release allowed by `wakelock_plus 1.3.3`. | `PackageInfo.fromPlatform()` usage unchanged. | `pubspec.yaml`, `pubspec.lock` | build, analyze | Low |
| `share_plus` | 7.2.2 | 12.0.2 | Updates Android plugin metadata/win32; 13.x raises Android minSdk to 21. | `Share.shareXFiles()` usage unchanged. | `pubspec.yaml`, `pubspec.lock` | build, analyze | Low |
| `wakelock_plus` | 1.1.6 | 1.3.3 (exact) | 1.4.0+ raises Android minSdk to 21 or `flutter.minSdkVersion` (24); exact pin keeps the package's own declared minSdk at 19. The app-level minSdk gate is separate. | `WakelockPlus.toggle()` usage unchanged; Pigeon channel names and codec are private in newer platform interface. | `pubspec.yaml`, `pubspec.lock`, three test files | build, analyze, 3 affected test files | Medium |
| `win32` (transitive) | 4.1.4 | 5.15.0 | Resolved through upgraded Plus plugins; 4.1.4 uses `UnmodifiableUint8ListView`, removed in Dart 3.14. | No app code imports `win32` directly. | `pubspec.lock` | Windows build | Low |

Validation: `flutter pub get` passed; `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings lib test plugins/drag_and_drop_list/lib` returned to baseline (`errors=1` pre-existing `MyApp`, `warnings=12`); `flutter build windows --debug --no-pub` passed in 81.1s and produced `build\windows\x64\runner\Debug\AlmightyAmp.exe`; three affected MKII test files passed (16 tests). Logs: `phase2_batch1_pub_get.log`, `phase2_batch1_analyze2.log`, `phase2_batch1_windows_debug.log`, `phase2_batch1_tests.log`.

Test compatibility fix: `wakelock_plus_platform_interface 1.7.0` no longer exposes `WakelockPlusApi.codec` and prefixes Pigeon channels with `dev.flutter.pigeon.wakelock_plus_platform_interface.`. Three test mocks now use `StandardMessageCodec()` and the new channel names.

---

## Dependency batch 2 — Android plugin blockers (2026-11-28)

| Package | Old | New | Reason | Breaking changes / app impact | Files affected | Tests | Risk |
|---|---:|---:|---|---|---|---|---:|
| `path_provider` | 2.1.4 | 2.1.6 | Updates host plugin to a Flutter 3.50-compatible release. | `getApplicationDocumentsDirectory()`/`getTemporaryDirectory()` usage unchanged. | `pubspec.yaml`, `pubspec.lock` | analyze, Android build | Low |
| `path_provider_android` (override) | 2.2.4 | 2.2.16 | 2.2.4 uses removed v1 embedding; newest 2.3.1 raises minSdk to 24. | No direct app API. | `pubspec.yaml`, `pubspec.lock` | Android build | Medium |
| `url_launcher` | 6.3.0 | 6.3.3 | Current maintained release compatible with Flutter 3.50. | `launchUrlString()` usage unchanged. | `pubspec.yaml`, `pubspec.lock` | analyze, Android build | Low |
| `url_launcher_android` (override) | 6.3.2 | 6.3.15 | 6.3.2 uses removed v1 embedding; releases after 6.3.16 raise minSdk to 21/24. | No direct app API. | `pubspec.yaml`, `pubspec.lock` | Android build | Medium |
| `permission_handler` | 10.4.5 | 12.0.3 | 10.4.5 pulls `permission_handler_android 10.3.6` with removed v1 embedding; 13.x pulls Android 14.x requiring minSdk 24. | `Permission.*` usage unchanged; Bluetooth/storage permission constants still present. | `pubspec.yaml`, `pubspec.lock` | analyze, Android build | Medium |

Validation: `flutter pub get` passed; scoped analyzer remained at baseline (`errors=1` pre-existing `MyApp`, `warnings=12`). Android build no longer fails on v1 embedding APIs; it now reaches the known `audio_session 0.1.21` AAR metadata blocker, which is handled in batch 3. Logs: `phase2_batch2_pub_get.log`, `phase2_batch2_analyze.log`, `phase2_batch2_android_debug6.log`.

The environment-only Gradle mirror init script was adjusted to prepend Aliyun repositories while preserving Flutter's local Maven repository. No mirror or repository override was written into the project.

---

## Dependency batch 3 — Audio session compatibility (2026-11-28)

| Package | Old | New | Reason | Breaking changes / app impact | Files affected | Tests | Risk |
|---|---:|---:|---|---|---|---|---:|
| `just_audio` | 0.9.42 | 0.9.46 | 0.9.46 depends on `audio_session ^0.1.24`, avoiding the minSdk 24 `audio_session 0.2.x` line pulled by `just_audio 0.10.x`. | Playback API used by the app is unchanged; no playback logic was rewritten. | `pubspec.yaml`, `pubspec.lock` | analyze, tests, Windows build | Medium |
| `audio_session` (transitive) | 0.1.21 | 0.1.25 | 0.1.21 compiles against Android API 33 while its AndroidX dependencies require API 34+; 0.1.25 compiles against API 34 and still declares minSdk 19. | Platform-session behavior may differ slightly on Android, but the app's configuration calls are unchanged; hardware verification remains for Phase 5. | `pubspec.lock` | Android build, tests | Medium |

Validation: `flutter pub get` resolved `audio_session 0.1.25` and `just_audio 0.9.46`; scoped analyzer remained at baseline (`errors=1` pre-existing `MyApp`, `warnings=12`); all 58 tests other than the pre-existing broken `widget_test.dart` passed; `flutter build windows --debug --no-pub` passed in 68.9s. Android build moved past the `audio_session` AAR metadata blocker and now stops at `flutter_keyboard_visibility 5.4.1`, which is compiled against android-31 while its AndroidX dependencies require compileSdk 34+. Logs: `phase2_batch3_pub_get.log`, `phase2_batch3_analyze.log`, `phase2_batch3_tests.log`, `phase2_batch3_windows_debug.log`, `phase2_batch3_android_debug.log`.

---

## Toolchain gate — Android minSdk (2026-11-28)

Flutter 3.50.1's `FlutterExtension.kt` defines `minSdkVersion = 24`, and `DependencyVersionChecker.kt` registers a `MinSdkCheck` task that rejects values below 23. An attempted explicit `minSdk = 19` in `android/app/build.gradle.kts` was automatically rewritten by the Flutter toolchain to `minSdk = flutter.minSdkVersion` during the next build (`Upgrading build.gradle.kts`); the effective value is therefore 24, not the baseline 19.

This was a toolchain-level conflict with the original “keep minSdk 19 initially” constraint. No `skipDependencyChecks` property or other compatibility override was introduced. After approval, batch 4 upgraded `flutter_keyboard_visibility` to `7.0.1`, whose Android build uses `flutter.compileSdkVersion` and `flutter.minSdkVersion`.

**Status: approved by the user on 2026-11-28 to raise the effective Android minSdk from 19 to 24. No `skipDependencyChecks` property or other compatibility override was introduced.**

---

## Dependency batch 4 — Android compileSdk normalization (2026-11-28)

| Package | Old | New | Reason | Breaking changes / app impact | Files affected | Tests | Risk |
|---|---:|---:|---|---|---|---|---:|
| `flutter_keyboard_visibility` (override) | 5.4.1 | 7.0.1 | 5.4.1 is compiled against android-31 while its AndroidX dependencies require compileSdk 34+. 7.0.1 uses `flutter.compileSdkVersion` and `flutter.minSdkVersion`; the Dart API used by `flutter_typeahead` is unchanged. | Host package moves from the 5.x to the 7.x line; direct app code does not import it. Public widget/controller signatures are unchanged. | `pubspec.yaml`, `pubspec.lock` | analyze, tests, Windows + Android builds | Medium |
| `flutter_keyboard_visibility_*` platform packages | 1.x / 2.x | 2.x / 3.x | Required by the 7.0.1 host override. | No direct app API. | `pubspec.lock` | builds | Low |
| `on_audio_query` / `on_audio_query_android` | 2.9.0 / 1.1.0 | unchanged | Both are already the newest versions available from the configured mirror and the exported Pub archive API. `on_audio_query_android 1.1.0` is compiled against android-33 and has no maintained newer release to upgrade to. | No Dart API change. Its metadata compileSdk is normalized to 36 by the app's root Gradle script instead of patching the Pub cache. | `android/build.gradle.kts` | Android build | Medium |

The root Gradle script now calls `finalizeDsl` for Android library subprojects and normalizes `compileSdk` to at least 36. This is a repository-side build configuration, not a Pub-cache or Gradle-user-home patch; `minSdk` and `targetSdk` are not changed. It was necessary because AGP 9's AAR metadata check compares plugin compileSdk against its resolved AndroidX dependencies.

Validation: `flutter pub get` resolved the override; scoped analyzer remained at baseline (`errors=1` pre-existing `MyApp`, `warnings=12`); 58 tests passed after rerun (one intermittent pre-existing async-ordering failure in `mighty20mk2_plugpro_qr_volume_test.dart` passed when run alone and on the full rerun); `flutter build windows --debug --no-pub` passed in 70.1s; `flutter build apk --debug --no-pub` passed from repository state in 5.9s incremental and produced `build\app\outputs\flutter-apk\app-debug.apk`. Logs: `phase2_batch4_pub_get.log`, `phase2_batch4_analyze.log`, `phase2_batch4_tests.log`, `phase2_batch4_tests_rerun.log`, `phase2_batch4_plugpro_test_alone.log`, `phase2_batch4_windows_debug.log`, `phase2_batch4_android_debug4.log`, `phase2_batch4_android_debug_confirm.log`.

---

## Phase 2 implementation notes (2026-11-28)

### Toolchain and dependency resolution

- Flutter SDK: `C:\flutter3501`, version `3.50.1`, framework `ae9b586f34`, engine `4d35714800`, Dart `3.14.0`. Baseline SDK `C:\flutter316` was preserved.
- `C:\flutter3501\bin\flutter.bat doctor -v` passed with Android SDK `36.0.0` and VS Build Tools `2022 17.14.45`.
- `flutter pub get --enforce-lockfile` initially failed after the SDK switch because `.dart_tool/package_graph.json` was missing; a normal `flutter pub get` succeeded.
- The initial SDK-only lockfile update has been superseded by the dependency batches recorded above. Direct dependencies are now edited only where a batch documents the reason.
- Flutter auto-added `analyzer.exclude` entries for `build/**`, `android/**`, `ios/**`, `web/**`, `windows/**`, `linux/**` to `analysis_options.yaml`.
- `pub get` regenerated Windows/Linux plugin registrant and CMake files and created untracked `ios/Flutter/ephemeral/`.

### In-scope Dart API fixes

| Location | Old API | New API |
|---|---|---|
| `lib/UI/theme.dart:88` | `DialogTheme(` | `DialogThemeData(` |
| `lib/audio/setlistPage.dart:269` | `textTheme.bodyText1` | `textTheme.bodyLarge` |
| `lib/audio/tracksPage.dart:469` | `textTheme.bodyText1` | `textTheme.bodyLarge` |
| `lib/UI/widgets/deviceList.dart:35` | `textTheme.headline6` | `textTheme.headlineSmall` |
| `lib/UI/widgets/common/numberPicker.dart:179-182` | `bodyText2`, `headline5`, `ThemeData.backgroundColor` | `bodyMedium`, `headlineMedium`, `colorScheme.background` |
| `lib/UI/widgets/common/customPopupMenu.dart:419` | `textTheme.subtitle1` | `textTheme.titleLarge` |
| `lib/UI/widgets/scrollPicker.dart:54-56,125,127` | `bodyText2`, `headline5`, `ThemeData.backgroundColor` | `bodyMedium`, `headlineMedium`, `colorScheme.background` |
| `lib/UI/widgets/presets/EffectChainButton.dart:75` | `textTheme.caption` | `textTheme.bodySmall` |
| `plugins/drag_and_drop_list/lib/programmatic_expansion_tile.dart:250` | `textTheme.subtitle1` | `textTheme.titleLarge` |

Verification: `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings lib test plugins/drag_and_drop_list/lib` returned 12 pre-existing warnings and one pre-existing error (`test/widget_test.dart`: `MyApp` is not a class). No new application-level errors remain.

### Android configuration migration

- Replaced Groovy root/app settings with `settings.gradle.kts`, `build.gradle.kts`, and `app/build.gradle.kts`.
- Gradle wrapper `9.5.0-all`; AGP `9.3.1`; Kotlin `2.4.20`; Java/Kotlin JVM target `17`.
- `settings.gradle.kts` uses `dev.flutter.flutter-plugin-loader` and `dev.flutter.flutter-gradle-plugin`; root script redirects build output to the shared `build/` directory.
- App keeps `namespace`/`applicationId` `ir.gamerunner.almightyamp`, `targetSdk = 34`, multiDex, debug/profile `.debug` suffix, conditional release signing, minify/shrink, and legacy ABI filters. The Gradle file uses `minSdk = flutter.minSdkVersion`; under Flutter 3.50.1 that resolves to 24, not the baseline 19. See the toolchain gate above.
- `MainActivity.kt`: removed obsolete `ShimPluginRegistry` and `FlutterMain` imports; all custom channel registration is unchanged.
- Root script injects an Android library `namespace` from each plugin manifest when missing, so hosted and vendored plugins work with AGP 9 without editing the Pub cache.
- Vendored Android plugin build scripts were modernized for Gradle 9: removed `jcenter()` and obsolete AGP/Kotlin buildscript classpaths, added namespaces, compileSdk 36, Java 17, and upgraded `protobuf-gradle-plugin` from `0.8.17` to `0.9.5` for `flutter_blue_plus`.
- Vendored `audio_picker` was migrated to embedding-v2 `FlutterPlugin`/`ActivityAware`, and its `pubspec.yaml` now uses a `platforms:` mapping. This is required because v1 `PluginRegistry.Registrar` was removed in Flutter 3.50.1.
- Vendored `qr_utils` was migrated to `FlutterPlugin`/`ActivityAware`; stale `Registrar` references were removed from `audio_waveform`, and a dead `registerWith` compatibility shim was removed from `flutter_midi_command`. Active MIDI and BLE implementations were not changed.
- `qr_utils` Dexter was raised from `5.0.0` to `6.2.3`, and the app forces `androidx.vectordrawable:vectordrawable-animated:1.1.0`, resolving an AGP 9 “namespace used in multiple modules” manifest error caused by old AndroidX 1.0.0 artifacts.
- `kotlin.jvm.target.validation.mode=warning` was added to `android/gradle.properties`. A broad JavaCompile/JVM-target override was attempted and reverted because it stripped Android's bootclasspath and broke `audio_session` compilation; the property avoids changing compilation inputs.

### Android compatibility findings from the probe

- Hosted `path_provider_android 2.2.4`, `url_launcher_android 6.3.2`, and `permission_handler_android 10.3.6` still reference the removed v1 embedding API. These block the real build before Dart compilation.
- With those three classes temporarily patched in the Pub cache, AGP 9 metadata checks then exposed `audio_session 0.1.21` compiling against API 33 while its AndroidX dependencies require API 34+, and `just_audio 0.9.42` compiling against API 34 while patched `audio_session` declared API 36.
- Hosted `package_info_plus 4.2.0` fails with Kotlin 2.4 null-safety errors (`ApplicationInfo?`, nullable `versionName`, nullable signature array).
- A combined temporary Pub-cache probe—Windows Dart packages, hosted Android v1-embedding classes, all hosted Android library compileSdk values normalized to 36, and the `package_info_plus` null-safety fixes—built `build\app\outputs\flutter-apk\app-debug.apk` in 12.6s. Every file was restored immediately afterward.
- These findings are now inputs to the merged phase's dependency-upgrade batches; they are not permanent repository workarounds.

### Environment setup performed for Android validation

- Android NDK `28.2.13676358` was downloaded from the Tencent Android SDK mirror (SHA1 `086bba43ff2f5eb0e387b15c8278bb4e0d89ba1d`) and installed at `C:\Android\sdk\ndk\28.2.13676358`.
- This machine could not resolve several Maven Google artifacts from `dl.google.com`. Validation therefore used a temporary Gradle init script under `GRADLE_USER_HOME` adding Aliyun mirrors. No mirror configuration was added to the repository.

### Windows blockers

- `win32 4.1.4` (transitive, constrained to `<5.0.0` by `device_info_plus 8.2.2`) uses `UnmodifiableUint8ListView`, which no longer exists in Dart 3.14. No `win32 4.x` release fixes this.
- `screenshot 2.5.0` (from direct `screenshot: ^2.1.0`) calls Flutter's removed `ViewConfiguration(size:)` named parameter. No compatible patch exists in `2.x`; `screenshot 3.0.0` is outside the current constraint.
- Application call sites for `screenshot` are limited to `lib/UI/popups/exportQRCode.dart` (`Screenshot`, `capture()`, `captureAndSave()`).
- These blockers require an explicit decision: dependency override/major upgrades, a local vendored patch, or an application-level workaround/refactor. None was applied without approval.
- Validation-only probe: temporary compatibility edits were applied directly in the Pub cache (`Guid.bytes` → `Uint8List` with `asUnmodifiableView()`, and `ViewConfiguration(size:)` → tight logical/physical constraints). With those temporary edits, `flutter build windows --debug --no-pub` passed in 68.2s and produced `build\windows\x64\runner\Debug\AlmightyAmp.exe`. Both cache files were restored from backups immediately afterward. No repository file was changed by this probe.
- A later combined probe added the Android compatibility edits described above. With all temporary cache patches active, `flutter build apk --debug --no-pub` also passed and produced `build\app\outputs\flutter-apk\app-debug.apk`. All files were restored. These probes prove the app code itself is ready for Flutter 3.50.1; under the revised strategy the remaining work is proper dependency modernization.

---

## Phase 0/1 audit evidence

### Git

- Baseline: `master` @ `d3d7d79571c7f0ee89759c7889286e147d099364`, `disconnect before close - windows`, 2026-11-26T20:03:03+03:30.
- Existing tag: `archive-main-2026-11-26`; untouched.
- New branch: `migration/v2-modernization`, created from baseline.
- Six files show `M` in `git status` because of CRLF/LF normalization. `git diff --exit-code` returned `0`; blob hashes are identical. No stash, reset, discard, or checkout overwrite was performed.
- No commits were made during Phase 0/1.

### Toolchain sources

- Current local: Flutter `3.16.9` / Dart `3.2.6`, framework `41456452f2`, engine `f40e976bed`.
- Current stable manifest (`https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json`): Flutter `3.50.1` / Dart `3.14.0`, released 2026-11-20, stable hash `ae9b586f34a8443573f82ef57c3bf914a908cbf7`.
- Flutter 3.50.1 Android template/source values verified from raw GitHub source:
  - `templateDefaultGradleVersion = '9.5.0'`
  - `templateAndroidGradlePluginVersion = '9.3.1'`
  - `templateKotlinGradlePluginVersion = '2.4.20'`
  - `compileSdkVersionInt = 36`, `minSdkVersionInt = 24`, `targetSdkVersion = '36'`
  - `ndkVersion = '28.2.13676358'`
  - `compileOptions`: Java 17
  - settings template uses `dev.flutter.flutter-plugin-loader`, AGP, and Kotlin plugins.
- Windows template still uses `cmake_minimum_required(VERSION 3.14)`.

### Pub mirror

- Configured mirror: `https://mirror-flutter.runflare.com`.
- All hosted direct dependencies in `pubspec.yaml` are served except `audio_waveform` (404; successor is `audio_waveforms`).
- `media_kit_core` is not a real package; the Windows audio library is `media_kit_libs_windows_audio`.
- The comment in `pubspec.yaml` saying the mirror only serves `just_audio_windows 0.2.3` is stale: the mirror serves `0.2.4`.
- The local `just_audio_windows 0.2.3+1` fork’s only upstream patch is the platform-thread event-sink fix, already present in hosted `0.2.4`. This is useful for rollback but irrelevant to the final Windows architecture.

---

## Audio architecture map

### Player instances

| # | Owner | Purpose | Source | Lifecycle |
|---:|---|---|---|---|
| 1 | `lib/audio/automationController.dart:52-61` | Jam-track playback + automation; also used by editor | `ProgressiveAudioSource(Uri)` from `SourceResolver` paths/URLs (`:117-124`) | `dispose()` at `:424-431`; global instance owned by `SetlistPlayerState` |
| 2 | `lib/UI/pages/calibration.dart:31` | Bluetooth latency calibration | `setAsset('assets/audio/calibration.wav')` + `LoopMode.one` (`:32-34`) | disposed in `NestedWillPopScope.onWillPop` (`:65-74`) |
| 3 | `lib/audio/widgets/online_source/search_screen.dart:104` | YouTube/online preview | `ProgressiveAudioSource(Uri.parse(url))` (`:99-105`) | `closeTrack()` (`:84-89`), preview switch, selection, `onWillPop` |

Instance #1 is created by:

- `lib/audio/audioEditor.dart:71,82` — editor player per route;
- `lib/audio/setlist_player/setlistPlayerState.dart:92-96` — global jam-track player singleton.

`lib/UI/pages/jamTracks.dart:29-30,220` uses `AutomaticKeepAliveClientMixin`, so the global player can remain loaded while stopped. Up to three players can be live simultaneously.

### API usage

| API | Actual use |
|---|---|
| `AudioPlayer` | `automationController.dart:55,59`; `calibration.dart:31`; `search_screen.dart:104` |
| `ProgressiveAudioSource` | `automationController.dart:123`; `search_screen.dart:103` |
| `setAsset` | `calibration.dart:32` |
| `setAudioSource` | `automationController.dart:124`; `search_screen.dart:105` |
| `setLoopMode` | `calibration.dart:33` only |
| `setSpeed` | `automationController.dart:132,265-267`; from `audioEditor.dart:455-459` and `setlistPlayer.dart:151-155` |
| `setPitch` | `automationController.dart:133,269-273`; skipped on iOS (`:270`); from `audioEditor.dart:461-465` and `setlistPlayer.dart:146-150` |
| `seek` | `automationController.dart:165,230,244,247,277,284-297,413`; `search_screen.dart:211`; `setlistPlayerState.dart:196,204` |
| `createPositionStream` | `automationController.dart:136-141` (steps 1, 5 ms/5 ms); `calibration.dart:35-40` (steps 99999999, 1–100 ms) |
| `positionStream` | `search_screen.dart:107-109` |
| `durationStream` | `audioEditor.dart:149-151` |
| `playerStateStream` | `audioEditor.dart:85`, re-exported at `automationController.dart:71` |
| `player.position` | `automationController.dart:158,247,306,406,411`; `setlistPlayerState.dart:135`; `search_screen.dart:209` |
| `player.duration` | `automationController.dart:69,158`; `setlistPlayerState.dart:185`; `audioEditor.dart:147,175,189,226`; `setlistPlayer.dart:299,336`; `search_screen.dart:208`; waveform widgets |
| `processingState` | `automationController.dart:243,251-252,260`; `audioEditor.dart:196-199,378-380`; `setlistPlayerState.dart:112` |
| `play` / `pause` / `stop` | `automationController.dart:242-263`; `calibration.dart:34,67`; `search_screen.dart:106`; `setlistPlayerState.dart:102-125` |
| `dispose` | `automationController.dart:424-431`; `calibration.dart:69`; `search_screen.dart:85,97` |
| `AndroidLoudnessEnhancer` | `automationController.dart:20-21,53-65`; gain UI in `setlistPlayer.dart:159-181` |

No app usage of `SilenceAudioSource`, `ClippingAudioSource`, concatenating sources, shuffle APIs, or `setUrl`/`setFilePath` was found.

### Precision and behavior details that constrain the abstraction

- `automationController.dart:135-141` requests a 5 ms position stream (`steps: 1`, `minPeriod = maxPeriod = 5.ms`).
- `playPositionUpdate()` (`:151-205`) fires on every tick; UI throttling is separate: editor ~20 ms (`resolution = 4`), setlist ~350 ms (`resolution = 70`).
- Preset switching: `eventTime <= position - latency * (1 / _speed)` (`:178-189`).
- `_speed` is `final int _speed = 1` (`:76-77`), so latency compensation currently ignores actual track speed. Pre-existing; do not fix opportunistically.
- Loop/completion detection uses exact `position == player.duration` (`:158`), not `processingState.completed`. Pre-existing fragility; preserve unless a verified migration defect requires a change.
- `_updateActiveEvent()` (`:304-336`) uses the synchronous `player.position` getter after seek/play to reapply the correct preset to hardware.
- `play()` calls `player.play()` then `seek(player.position)` (`:242-248`); this was part of the earlier first-playback behavior investigation and must be regression-tested.
- Whole-track loop, two-point loop, AB repeat, and “Cancel Loop” are implemented manually in `AutomationController`, not via `LoopMode`.
- `SetlistPlayerState.previous()` uses `player.position.inSeconds > 3` (`:133-146`).
- Calibration toggles the amp channel at `500 ms + delay` and saves `SettingsKeys.latency` (`:44-61`, `:110-112`).
- Windows native `setPitch` is a no-op (`plugins/just_audio_windows/windows/player.hpp:349-350`); `setSpeed` maps to `PlaybackRate` (`:339-348`). media_kit uses `scaletempo` with `PlayerConfiguration(pitch: true)`. This is a behavior difference requiring an explicit decision during Phase 4/5.
- `AndroidLoudnessEnhancer` has no media_kit equivalent; non-Windows `just_audio` path must retain it.

### Component dependency map

```text
main.dart / MainTabs
  ├─ UI/pages/jamTracks.dart (keep-alive)
  │    └─ SetlistPlayerState → AutomationController → AudioPlayer #1
  ├─ audio/setlistPage.dart → new AutomationController per track
  ├─ audio/tracksPage.dart
  │    ├─ editor → AutomationController/player #1
  │    ├─ online search → preview player #3
  │    └─ TrackData/AudioPicker/on_audio_query → source paths only
  ├─ UI/pages/settings_advanced.dart → Calibration → player #2
  └─ midi/controllers/ControllerHotkey.dart → global transport controls
```

---

## BLE / native decisions to preserve

- Vendored `plugins/bluetooth_low_energy_windows` version `6.0.0+almighty.1`:
  - GATT teardown: revoke CCCD only for manager-enabled characteristics, then close `GattSession`, `GattDeviceService`, and `BluetoothLEDevice`; emit `disconnected` once.
  - Pigeon patch for async native `Disconnect`.
  - WinRT → Flutter event marshalling via `BlePlatformThreadDispatcher`, following the `just_audio_windows` PR #63 pattern.
  - `MaintainConnection=true` deliberately not set.
- Bounded write queue in `lib/bluetooth/ble_controllers/BLEController.dart`:
  - `maxWriteAttempts = 3`;
  - backoff 50–500 ms;
  - dropped-packet cap 20;
  - queue cleared on device change/disconnect;
  - no recursive retry.
- Settings disconnect must remain exactly `BLEMidiHandler.instance().disconnectDevice()`; no `connectedDevice` guard and no direct `WindowsBleController` call in the close handler.
- Close channel constants: `almighty_amp/window_close`, `requestClose`, native timeout `2000ms`.
- Native window close intercept: `WM_CLOSE` → async disconnect request → private `WM_APP + 1` → `DestroyWindow`; duplicate close requests share one disconnect; Dart always replies even on timeout/error; never create a close-event loop.
- Keep `cabinetSupport=false`; no Plug Pro CAB block on MKII.
- Do not replace `bluetooth_low_energy_windows`, `flutter_blue_plus`, `mighty_ble`, or `flutter_midi_command` with upstream versions until their local patches and behavior are ported and hardware-verified.

---

## Phase 1 native / platform audit details

### Android configuration evidence

- `android/local.properties`: SDK `C:\Android\sdk`, Flutter SDK `C:\flutter316`, version `1.0.17` / code `67`.
- `android/gradle/wrapper/gradle-wrapper.properties:6`: Gradle `7.4-all`.
- `android/build.gradle:2,9`: Kotlin `1.8.22`, AGP `7.3.0`.
- `android/gradle.properties:1-4`: `-Xmx1536M`, R8 on, AndroidX on, Jetifier on.
- `android/app/build.gradle`:
  - `compileSdkVersion 34` (`:37`), `minSdkVersion 19` (`:49,68,72`), `targetSdkVersion 34` (`:50`), `multiDexEnabled true` (`:53`);
  - conditional keystore/signing (`:29-34,55-64,75-80`);
  - release `minifyEnabled`/`shrinkResources` (`:81-82`);
  - release ABI filters `armeabi-v7a`, `x86_64`, `arm64-v8a` (`:83-85`);
  - **no `ndkVersion` declaration anywhere under `android/`**.
- `android/app/src/main/AndroidManifest.xml`:
  - BLE feature required (`:10`), `BLUETOOTH_SCAN` with `neverForLocation` (`:12`);
  - `READ_EXTERNAL_STORAGE` (`:13`), `WAKE_LOCK` (`:14`), `ACCESS_FINE_LOCATION` maxSdk 30 (`:15-16`), `READ_MEDIA_IMAGES`/`READ_MEDIA_AUDIO` minSdk 33 attributes (`:17-20`), `INTERNET` (`:21`);
  - `.MainActivity`, `singleTop`, cleartext traffic, exported activity, Flutter embedding v2 metadata (`:27-61`), HTTP/HTTPS `<queries>` (`:65-75`).
- `MainActivity.kt:43-47` calls `GeneratedPluginRegistrant.registerWith(flutterEngine)` and registers a custom file-save API.
- Generated registrant includes `audio_picker`, `audio_waveform`, `file_picker`, `flutter_blue_plus`, `flutter_midi_command`, `just_audio`, `mighty_ble`, `on_audio_query_android`, and `qr_utils`.
- Vendored Android plugin config is old and must be reviewed during Android migration:
  - `flutter_blue_plus/android/build.gradle`: AGP `7.1.0`, compileSdk 31, Java 1.8, minSdk 19.
  - `mighty_ble/android/build.gradle`: AGP `7.1.2`, compileSdk 33, minSdk 16.
  - `flutter_midi_command` manifest still uses legacy Bluetooth/location permissions.
  - `audio_picker`, `file_picker`, `audio_waveform` manifests are empty.
  - `qr_utils` manifest declares `CAMERA` and optional camera feature.

### Windows configuration evidence

- `windows/CMakeLists.txt`: CMake 3.14, C++17, `/W4 /WX /wd"4100"`, `/EHsc`, `_HAS_EXCEPTIONS=0`, plugin CMake include.
- `windows/flutter/generated_plugins.cmake:5-12`: `bluetooth_low_energy_windows`, `file_selector_windows`, `just_audio_windows`, `permission_handler_windows`, `share_plus`, `url_launcher_windows`; no FFI plugins.
- `windows/flutter/generated_plugin_registrant.cc:16-28`: corresponding registrations.
- `windows/runner/main.cpp`: COM `COINIT_APARTMENTTHREADED` (`:18`), window creation (`:27-30`), `SetQuitOnClose(true)` (`:33`), message loop (`:35-39`), `CoUninitialize()` (`:41`).
- `windows/runner/flutter_window.cpp`:
  - `kFinishCloseMessage = WM_APP + 1` (`:12`), `kCloseTimerId = 1` (`:13`), `kCloseTimeoutMilliseconds = 2000` (`:14`);
  - `WM_CLOSE` returns 0 and calls `RequestClose()` (`:66-72`);
  - dedupe (`:104-109,150-154`), result callbacks post finish message (`:116-132`), `requestClose` invoked (`:134-137`), 2s fallback timer (`:139-141`), `DestroyWindow` (`:156-161`).
- `windows/runner/win32_window.cpp:158-164`: `WM_DESTROY` clears handle, destroys, and posts quit when enabled.

### Windows BLE native evidence

- Plugin registers central and peripheral managers in `plugins/bluetooth_low_energy_windows/windows/bluetooth_low_energy_windows_plugin.cpp:6-24`.
- `windows/CMakeLists.txt` uses NuGet for `Microsoft.Windows.CppWinRT`, generates projections with `cppwinrt.exe`, compiles `platform_thread_dispatcher.hpp`, C++20 + `/await`.
- `my_central_manager.cpp:1` deliberately `#undef _HAS_EXCEPTIONS` for that translation unit.
- Dispatcher evidence:
  - `platform_thread_dispatcher.hpp:11-32` rationale and message-only window;
  - constructor/destructor `:35-66`, `available()`/`on_platform_thread()` `:72-82`, `Post()` `:84-99`, `WndProc()`/`Drain()` `:107-131`.
- Central manager ownership and marshalling:
  - `my_central_manager.h:58-64,68-87,91-118`;
  - `MarshalResultWithDispatcher` `my_central_manager.cpp:7-19`; constructor/destructor `:24-38`;
  - replies for Initialize and Connect/Disconnect `:40-43,119-140`, other async calls `:837-841`;
  - `EmitOnPlatformThread` `:843-850`, `EmitConnectionState` `:852-859`.
- GATT teardown and disconnect:
  - `Connect()` duplicate guards `:119-134`; `ConnectAsync()` `:325-445`;
  - `BeginDisconnect()`/`FinishDisconnect()` `:867-898`;
  - `CleanupConnectionAsync()` `:900-997`: revoke handlers, move/clear maps, disable CCCD only for manager-enabled characteristics (`:950-971`), close session/services/device (`:973-990`);
  - `DisconnectAsync()` waits for cleanup before emitting disconnected/reply `:1000-1027`;
  - remote disconnect uses same cleanup `:1029-1047`.
- Pigeon surface:
  - `my_api.dart:241-302` central `@HostApi`, `connect` `@async` (`:248-249`), `disconnect` (`:250`);
  - generated Dart `disconnect` awaits reply `lib/src/my_api.g.dart:677-697`;
  - generated C++ reply callback `windows/my_api.g.cpp:1020-1048`;
  - Dart `disconnect()` `lib/src/my_central_manager.dart:102-110`.
- **Peripheral-manager caveat:** `my_peripheral_manager.cpp:307-315,590-599,623-632,664-673` still calls Pigeon directly from WinRT callbacks with TODO thread-safety comments. The app uses the central path; do not “fix” the peripheral path as part of audio migration.

### Dart BLE / MIDI / shutdown evidence

- `lib/bluetooth/bleMidiHandler.dart:61-78`: platform selection — Android/iOS `FlutterBluePlusController`, web `WebBleController`, Windows `WindowsBleController`, other `DummyBLEController`.
- Android runtime permissions: SDK >=31 Bluetooth scan/connect (`:85-107`), older location loop (`:108-123`).
- Disconnect delegation: Windows awaits `WindowsBleController.disconnectDevice()` (`:172-181`); other platforms call without awaiting.
- `BLEController.dart`: retry constants (`:91-94`), queue/drop state (`:96-102`), clear/retry/drop (`:148-179`), sender (`:193-287`); tests in `test/ble_queue_retry_test.dart:85-140`.
- `WindowsBleController.dart`: init/subscriptions (`:49-69`), 5s availability poll (`:109-139`), connection readiness deferral until MIDI characteristic usable (`:154-180`), connect guards/discovery (`:192-284`), failed cleanup (`:286-297`), awaited native teardown and state reset (`:332-353`), write path (`:362-379`).
- Close handler:
  - constants `lib/platform/window_close_handler.dart:15-18`;
  - default disconnect exactly `BLEMidiHandler.instance().disconnectDevice()` (`:48-52`);
  - Windows-only registration (`:54-62`), dedupe (`:64-77`), timeout/error completion (`:79-88`);
  - initialized from `lib/main.dart:32`;
  - exit confirmation in `lib/UI/mainTabs.dart:215-229`;
  - settings disconnect in `lib/UI/pages/settings.dart:276-284`.
- MIDI layer: `BleMidiManager.dart:25-34`, `BleMidiController.dart:30-62`, `MidiControllerManager.dart:21-29`, `UsbMidiManager.dart:24-36,55-69`.
- Android BLE workaround to preserve: `FlutterBluePlusController.dart:189-203` calls `clearGattCache()` then `disconnect()` on Android disconnected events.
- Android `flutter_blue_plus` native: permission checks before scan/disconnect/connect, cached-GATT reconnect, GATT close on disconnect callback.

### Vendored plugin modification evidence

- Most plugin trees were imported in initial commit `dfdb3e2 Improve Mighty 20 MKII support`.
- Relevant later commits:
  - `1ce6fee` — GATT teardown;
  - `a170fff` — platform-thread marshalling;
  - `2d4ac56` — bounded write retries;
  - `d3d7d79` — disconnect before close;
  - `d4f5604` — vendored `just_audio_windows` platform-thread fix;
  - `56e29a4` — `qr_utils` changes.
- `just_audio_windows/CHANGELOG.md:1-5` confirms the local `0.2.3+1` patch is upstream PR #63, already in hosted `0.2.4`.
- `bluetooth_low_energy_windows/CHANGELOG.md:1-6` documents GATT teardown, async disconnect, and concurrency guards.
- `audio_picker` audit observation: the root pubspec comment says the iOS version lacks multi-file selection, but the inspected Swift source contains multiple-selection methods/flags. This is pre-existing and was not changed.
- `mighty_ble` is a local path dependency but is **not** selected by `BLEMidiHandler`; `lib/bluetooth/ble_controllers/MightyBle.dart` references it, while platform selection uses `FlutterBluePlusController`, `WebBleController`, `WindowsBleController`, or `DummyBLEController`. Do not rewrite it speculatively.
- `on_audio_query` has a root comment saying it was modified, but `pubspec.lock:576-583` resolves it as a hosted package from the mirror, not a local path.
- Git has `core.autocrlf=true`, explaining the six EOL-only modified statuses.

---

## just_audio → media_kit API mapping (verify again at Phase 4)

These mappings are for design planning, not implemented changes. They must be re-verified against the actual `media_kit 1.2.6` source before Phase 5.

| just_audio usage | media_kit direct equivalent | Notes |
|---|---|---|
| `AudioPlayer()` | `Player(PlayerConfiguration(...))` | One native mpv player per Dart player. |
| `setAsset('assets/audio/calibration.wav')` | `open(Media('asset://assets/audio/calibration.wav'), play: false)` | Windows asset resolution maps `asset://<key>` to `<exe dir>/data/flutter_assets/<key>`. |
| `ProgressiveAudioSource(Uri.parse(url))` | `Media(uri.toString())` | Local file URIs and HTTPS URLs need validation. |
| `setAudioSource(..., preload: true)` | `open(..., play: false)` | Duration/ready semantics differ. |
| `play()` / `pause()` / `stop()` | `play()` / `pause()` / `stop()` | Stop/dispose semantics differ; native cleanup is high risk. |
| `seek(Duration)` | `seek(Duration)` | Verify behavior before ready and after completion. |
| `createPositionStream(steps: 1, minPeriod: 5.ms, maxPeriod: 5.ms)` | `stream.position` / `state.position` | No direct 5 ms configurable equivalent. Automation timing needs special care. |
| `durationStream` | `stream.duration` | Initial duration availability differs. |
| `playerStateStream` / `processingState` | `stream.playing`, `stream.completed`, `stream.buffering`, `stream.error` | State model is different; map explicitly. |
| `setSpeed(double)` | `setRate(double)` | Verify range and behavior. |
| `setPitch(double)` | `PlayerConfiguration(pitch: true)` + `setPitch(double)` | Uses `scaletempo`; Windows baseline was a no-op. Requires explicit validation. |
| `LoopMode.one` | `PlaylistMode.single` | Only used by calibration. |
| `dispose()` | `Player.dispose()` | Blocked by open COM/dispose issue #1449 until patched. |
| `AndroidLoudnessEnhancer` | none | Keep Android `just_audio`. |

---

## media_kit Windows investigation

### Selected versions

| Package | Version | Constraint source |
|---|---:|---|
| `media_kit` | 1.2.6 | Pub mirror metadata: `>=3.1.0 <4.0.0` |
| `media_kit_libs_windows_audio` | 1.0.9 | Pub mirror metadata: `>=2.17.0 <4.0.0`, Flutter `>=3.0.0` |

Earlier notes claimed `media_kit 1.2.6` requires Dart `^3.6.0`. That claim is superseded by the actual mirror metadata checked during Phase 1. Package source and changelog must still be re-checked before pinning in `pubspec.yaml`.

### Native path

- `media_kit_libs_windows_audio` bundles `libmpv-2.dll` and downloads `mpv-dev-x86_64-20230924-git-652a1dd.7z` from GitHub at build time (MD5 checked).
- Restricted/offline build environments are a risk.
- libmpv build is old (2023-era); no package release since 2023-09-27.
- Output goes through WASAPI, unlike the current WinRT `Windows.Media.Playback.MediaPlayer` in `plugins/just_audio_windows/windows/player.hpp`.

### Open/known issues

- **#1449 OPEN:** `Player.dispose()` calls `CoUninitialize` on the platform thread without matching `CoInitializeEx`; repeated disposals can break OLE drag-and-drop and crash COM-holding plugins at exit. PR **#1479 OPEN** moves `mpv_terminate_destroy` to `Isolate.run`. Need local patch or verified workaround before Phase 5.
- **#1482 OPEN:** `_setPropertyFlag` allocates `calloc<Bool>` (1 byte) while `MPV_FORMAT_FLAG` expects a 4-byte C `int`; `pause=false` can be read as `true`. Fix is `calloc<Int32>`.
- **#1444 CLOSED by reporter:** hard process crash in `ao/wasapi thread_reset` on first unpause; reproduced with a Bluetooth headset. Closed without a package fix. Treat as unresolved risk.
- No evidence that switching to libmpv/WASAPI fixes the NUX NGA-20 BLE + Bluetooth Audio coexistence issue. Phase 6 must measure.

### Why not `just_audio_media_kit`

`just_audio_media_kit` 2.0.6 would keep most Dart code unchanged and is compatible with the older SDK, but the target architecture explicitly requires direct media_kit control and removal of the just_audio abstraction on Windows. It may still be useful as a throwaway A/B experiment, but not as the final backend.

---

## Deviations from the original plan

1. **Phase 0/1 only:** per the final instruction, no implementation, dependency, platform, or Git-history changes were made in this initial run. The migration branch was created because Phase 0 acceptance criteria require it; no commits were made.
2. **Line-ending noise:** six files appear modified in `git status` but have no textual diff. They were left exactly as found.
3. **media_kit SDK constraint correction:** Phase 1 research supersedes the earlier `^3.6.0` assumption with verified mirror metadata `>=3.1.0 <4.0.0`.
4. **Android minSdk:** Flutter 3.50.1 resolves `flutter.minSdkVersion` to 24 and rejects values below 23; the baseline application declared 19. An explicit 19 was auto-rewritten back to `flutter.minSdkVersion` by the toolchain. The user approved the raised value before dependency work continued.
5. **BLE upgrades deferred:** `flutter_blue_plus`, `mighty_ble`, `flutter_midi_command`, and `bluetooth_low_energy_windows` are not included in early dependency groups because their local patches and API churn make them dedicated high-risk work items.
6. **Merged Phase 2:** the original toolchain-only Phase 2 and dependency-upgrade Phase 3 were merged. Dependency upgrades are now in scope for this phase, but audio architecture, BLE/MIDI implementation rewrites, and `media_kit` remain out of scope.

---

## Source URLs used for Phase 1

- Flutter release manifest: `https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json`
- Flutter 3.50.1 Android template/source: `https://raw.githubusercontent.com/flutter/flutter/3.50.1/...`
- Pub mirror API: `https://mirror-flutter.runflare.com/api/packages/<package>`
- media_kit issues: `https://github.com/media-kit/media-kit/issues/1449`, `/issues/1482`, `/issues/1444`, `/pull/1479`
- just_audio_windows platform-thread fix context: upstream PR #63
- Earlier media_kit API research: `https://raw.githubusercontent.com/media-kit/media-kit/...` for `Media`, asset loader, native library, and player APIs.

Update this section with exact source paths/commit hashes when versions are pinned in Phase 2/3.
