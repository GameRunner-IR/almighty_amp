# Almighty Amp 2.0 — Migration Status

> **Archived (2026-12-03):** superseded by the `open_blue_plus 1.1.0` BLE migration. FlutterBluePlus and `mighty_ble` references below describe earlier stages and are kept for history only.

Last updated: Phase 2 — Toolchain and Dependency Modernization complete, 2026-11-28.
Baseline commit: `d3d7d79571c7f0ee89759c7889286e147d099364`.  
Migration branch: `migration/v2-modernization`.

---

## Current phase

**Phase 2 — Toolchain and Dependency Modernization: COMPLETE (stopped for Phase 3 approval).**
Original Phases 2 and 3 are merged. Direct `media_kit` migration remains a separate later phase.

Completed so far:

- Flutter `3.50.1` / Dart `3.14.0` installed and verified (`C:\flutter3501`); `C:\flutter316` preserved.
- `flutter doctor -v` passes with Android SDK 36 and VS Build Tools 2022.
- Android Gradle/Kotlin DSL, Gradle `9.5.0`, AGP `9.3.1`, Kotlin `2.4.20`, JVM 17, namespace injection, and vendored Android plugin build-script compatibility are in place.
- Required Material/Theme API and vendored Android plugin registration fixes applied; active BLE/MIDI implementation code untouched.
- Application-level analysis is back to baseline: one pre-existing `test/widget_test.dart` `MyApp` error, 12 warnings, and infos only.
- NDK `28.2.13676358` installed locally.
- Diagnostic-only Pub-cache probes produced both `AlmightyAmp.exe` and `app-debug.apk`, proving there are no project-code blockers. All temporary cache files were restored.
- Compatibility findings have been translated into dependency-upgrade batches. The user approved the Flutter 3.50.1 effective Android minSdk of 24 after the toolchain auto-restored `flutter.minSdkVersion` from an explicit 19.
- Dependency batch 1 complete: `screenshot 3.0.0`, `device_info_plus 12.4.0`, `package_info_plus 8.3.1`, `share_plus 12.0.2`, exact `wakelock_plus 1.3.3`; transitive `win32` moved from `4.1.4` to `5.15.0`.
- Dependency batch 2 complete: `path_provider 2.1.6`, `url_launcher 6.3.3`, `permission_handler 12.0.3`, with overrides for `path_provider_android 2.2.16` and `url_launcher_android 6.3.15`. Removed v1 embedding blockers are gone from the Android build.
- Dependency batch 3 complete: `just_audio 0.9.46` / `audio_session 0.1.25`. The `audio_session` AAR metadata blocker is gone.
- Dependency batch 4 complete: `flutter_keyboard_visibility 7.0.1` override plus root Gradle `compileSdk` normalization for unmaintained library plugins. Both Windows and Android debug builds now pass from repository state without Pub-cache patches.

Status:

- Phase 2 acceptance criteria are met: both Windows and Android debug builds pass from repository state without Pub-cache patches, and the scoped analyzer remains at baseline.
- One batch 4 full-suite attempt had an intermittent async-ordering failure in `mighty20mk2_plugpro_qr_volume_test.dart`; it passed alone and on the full rerun without a code change.
- Android now uses the approved effective `minSdk 24` from Flutter 3.50.1. No `skipDependencyChecks` or other fragile minimum-SDK override was introduced.
- No audio architecture, playback logic, BLE, or MIDI implementation was changed.
- `just_audio` is still the active player on all current platforms; `media_kit` has not been introduced.

Next action: **stop before Phase 3 (audio abstraction design) and request approval to proceed.**

---

## Completed phases

### Phase 0 — Baseline and safety: COMPLETE

- Original branch: `master`.
- Baseline commit: `d3d7d79571c7f0ee89759c7889286e147d099364` (`disconnect before close - windows`, 2026-11-26T20:03:03+03:30).
- Existing tag: `archive-main-2026-11-26`; not modified.
- Working tree: six files reported as modified due to CRLF/LF normalization. `git diff --exit-code` returned `0` and blob hashes were identical, so there are no textual user changes to preserve beyond the line-ending state. No stash/reset/discard was performed.
- Created branch `migration/v2-modernization` from the baseline commit. The six line-ending-only statuses remain unchanged on the new branch.
- Migration commits are made in small, scoped batches on `migration/v2-modernization`; the archive tag is untouched.

### Phase 1 — Dependency and toolchain audit: COMPLETE

- Audited current Flutter/Dart versions, pub constraints, resolved versions, Android/Windows configuration, vendored plugins, audio architecture, BLE architecture, and media_kit Windows risks.
- Read-only native/BLE audit completed with exact Android/Windows config, close-path, GATT teardown, platform-thread dispatcher, Dart BLE/MIDI shutdown flow, and vendored-plugin modification evidence. All findings are recorded in `MIGRATION_NOTES.md`.
- Proposed target versions and classification are in `MIGRATION_PLAN.md`.
- Technical decisions, API mapping, and source notes are in `MIGRATION_NOTES.md`.
- No application source, dependency version, platform configuration, or Git history was changed.

---

### Phase 2 — Flutter and Dart toolchain upgrade: COMPLETE

- Installed Flutter `3.50.1` (`ae9b586f34a8443573f82ef57c3bf914a908cbf7`) and Dart `3.14.0` at `C:\flutter3501`; preserved `C:\flutter316`.
- `C:\flutter3501\bin\flutter.bat doctor -v` passed with Android SDK `36.0.0` and Visual Studio Build Tools `2022 17.14.45`.
- Ran `flutter pub get --enforce-lockfile` then `flutter pub get` with Flutter 3.50.1. `pubspec.yaml` direct dependencies were not changed; `pubspec.lock` contains SDK/transitive updates only.
- Flutter auto-added analyzer excludes for generated platform directories in `analysis_options.yaml`.
- Regenerated Windows/Linux plugin registrant and CMake files; created untracked `ios/Flutter/ephemeral/`.
- Removed obsolete `ShimPluginRegistry` and `FlutterMain` imports from `MainActivity.kt`.
- Migrated Android configuration to Kotlin DSL: `settings.gradle.kts`, `build.gradle.kts`, `app/build.gradle.kts`, Gradle `9.5.0`, AGP `9.3.1`, Kotlin `2.4.20`, JVM 17, `dev.flutter.flutter-gradle-plugin`, plugin loader, and namespace handling. `targetSdk` remains `34`; `minSdk` is `flutter.minSdkVersion`, which resolves to the approved value 24 under Flutter 3.50.1.
- Updated vendored Android plugin build scripts for Gradle 9 / AGP 9 compatibility: removed `jcenter()` and obsolete buildscript AGP/Kotlin classpaths, added namespaces, set compileSdk 36 and Java 17, and upgraded the protobuf Gradle plugin to `0.9.5` for `flutter_blue_plus`.
- Migrated vendored `audio_picker` and `qr_utils` Android entry points from the removed v1 `Registrar` API to embedding-v2 `FlutterPlugin`/`ActivityAware`; removed the stale `Registrar` import from `audio_waveform` and a dead compatibility shim from `flutter_midi_command`. Active MIDI/BLE implementation code was not changed.
- Added a modern `platforms:` mapping to the vendored `audio_picker/pubspec.yaml`, and raised vendored `qr_utils` Dexter from `5.0.0` to `6.2.3` plus an app-level `androidx.vectordrawable:vectordrawable-animated:1.1.0` resolution force to resolve an AGP 9 namespace conflict.
- Set `kotlin.jvm.target.validation.mode=warning` to handle stale JVM-target metadata in hosted Kotlin plugins without changing Java compilation inputs.
- Installed Android NDK `28.2.13676358` locally because Flutter 3.50.1 declares it and it was absent.
- Fixed in-scope Material/Theme API incompatibilities in app and vendored drag-and-drop code; see `MIGRATION_NOTES.md`.
- Final scoped analyzer run: exit `1` only because of the pre-existing `test/widget_test.dart` `MyApp` error; `errors=1`, `warnings=12`, all other findings are infos.
- Windows debug build after API fixes fails only in `win32 4.1.4` and `screenshot 2.5.0`; no application-level compile errors remain.
- Android debug build reaches third-party hosted-plugin compile failures; with temporary Pub-cache-only compatibility edits, it builds `build\app\outputs\flutter-apk\app-debug.apk`. No repository-side third-party patches were kept.

---

## Remaining phases

| Phase | Status |
|---|---|
| Phase 2 — Toolchain and Dependency Modernization | Complete; Windows and Android debug builds pass from repository state |
| Phase 3 — Audio abstraction design | Not started |
| Phase 4 — Direct media_kit implementation on Windows | Not started |
| Phase 5 — Audio regression and Bluetooth interaction testing | Not started |
| Phase 6 — Cleanup and removal of obsolete audio dependencies | Not started |
| Phase 7 — Final validation and Version 2 preparation | Not started |

---

## Current blockers and gates

1. **Resolved Windows transitive blockers (historical):** `win32 4.1.4` used `UnmodifiableUint8ListView`, removed in Dart 3.14; `screenshot 2.5.0` called Flutter's removed `ViewConfiguration(size:)` parameter. Batch 1 resolved both through maintained upgrades.
2. **Resolved Android plugin/audio/keyboard blockers (historical):** `path_provider_android 2.2.4`, `url_launcher_android 6.3.2`, and `permission_handler_android 10.3.6` used removed v1 embedding APIs; `audio_session 0.1.21`/`just_audio 0.9.42` had compileSdk metadata conflicts; `package_info_plus 4.2.0` failed under Kotlin 2.4; `flutter_keyboard_visibility 5.4.1` was compiled against android-31; `on_audio_query_android 1.1.0` is compiled against android-33 and has no maintained newer release. Batches 1–4 resolved or normalized these, so the Android debug build now passes from repository state.
3. **Android mirror/NDK environment:** this machine cannot resolve several Maven Google artifacts from `dl.google.com`; validation used a temporary Gradle init script pointing at Aliyun mirrors, with no mirror configuration written into the repository. NDK `28.2.13676358` was installed locally.
4. **Phase 3 approval gate:** Phase 2 is complete; do not start audio abstraction design without explicit approval.
5. **media_kit runtime risk:** open upstream issues #1449 (COM/dispose) and #1482 (FFI flag), plus closed-but-unfixed #1444 WASAPI resume crash report. Direct media_kit Windows backend requires local patches or verified equivalents before Phase 4.
6. **No NUX NGA-20 / NUX Mighty 20 MKII hardware in this environment:** Phase 5 BLE + A2DP measurement cannot be completed here. Manual hardware validation remains mandatory.
7. **minSdk decision resolved:** Flutter 3.50.1 resolves `flutter.minSdkVersion` to 24 and registers a `MinSdkCheck` task that rejects values below 23. An explicit `minSdk = 19` was auto-rewritten by the toolchain. The user explicitly approved the effective minSdk of 24; no `skipDependencyChecks` override was introduced.
8. **Baseline analyzer is not clean:** 14,490 issues exist before migration. Future analyzer results must be compared against this baseline, not against zero.
9. **Windows release build not re-verified:** historical `LNK1104` occurred while `AlmightyAmp.exe` was running. Retry only after closing the executable.

---

## Build/test evidence

Baseline commands executed in Phase 0/1:

| Command | Result | Notes |
|---|---|---|
| `flutter build windows --debug` | **Passed** | `build\windows\x64\runner\Debug\AlmightyAmp.exe`; ~96.6s. |
| `flutter build apk --debug` | **Passed** | `build\app\outputs\flutter-apk\app-debug.apk`; ~108.3s. Pre-existing Kotlin `FlutterMain` deprecation warning; exit code `0`. |
| `flutter test` | **Failed** | Exit `1`; 58 passed, 1 failed/compile error. Pre-existing failure: `test/widget_test.dart` tries `const MyApp()` but `MyApp` does not exist. |
| `flutter analyze --no-pub` | **Failed** | Exit `1`; 14,490 issues: 36 errors, 57 warnings, 14,397 infos. Most errors are in vendored plugins (Pigeon API files). Application-level: 1 error (`test/widget_test.dart`), 11 warnings, 913 infos. |

Phase 2 commands executed with Flutter 3.50.1:

| Command | Result | Notes |
|---|---|---|
| `flutter doctor -v` | **Passed** | Android SDK 36.0.0, VS Build Tools 2022 17.14.45. |
| `flutter pub get --enforce-lockfile` | Failed then superseded | Missing `.dart_tool/package_graph.json` after SDK change. |
| `flutter pub get` | **Passed** | Initial SDK/transitive lockfile update; subsequent dependency-upgrade batches are documented in `MIGRATION_NOTES.md`. |
| Dependency batch 1 `flutter pub get` | **Passed** | `screenshot`, Plus plugins, and transitive `win32` upgraded. |
| Dependency batch 1 scoped analyzer | **Failed only on pre-existing test** | Exit `1`; `errors=1` (`MyApp`), `warnings=12`, infos only otherwise. |
| Dependency batch 1 affected tests | **Passed** | Three MKII test files, 16 tests. Pigeon mocks updated for `wakelock_plus_platform_interface 1.7.0`. |
| Dependency batch 1 `flutter build windows --debug --no-pub` | **Passed** | `build\windows\x64\runner\Debug\AlmightyAmp.exe`; 81.1s. No Pub-cache patches. |
| Dependency batch 2 `flutter pub get` | **Passed** | Android plugin upgrades plus two platform overrides selected to avoid newer Android minimums. |
| Dependency batch 2 scoped analyzer | **Failed only on pre-existing test** | Exit `1`; `errors=1` (`MyApp`), `warnings=12`, infos only otherwise. |
| Dependency batch 2 `flutter build apk --debug --no-pub` | **Advanced, then failed on next known blocker** | No v1 embedding errors; reached `audio_session 0.1.21` AAR metadata conflict. |
| Dependency batch 3 `flutter pub get` | **Passed** | `just_audio 0.9.46`, `audio_session 0.1.25`. |
| Dependency batch 3 scoped analyzer | **Failed only on pre-existing test** | Exit `1`; `errors=1` (`MyApp`), `warnings=12`, infos only otherwise. |
| Dependency batch 3 tests (excluding `widget_test.dart`) | **Passed** | 58 tests passed. |
| Dependency batch 3 `flutter build windows --debug --no-pub` | **Passed** | `build\windows\x64\runner\Debug\AlmightyAmp.exe`; 68.9s. |
| Dependency batch 3 `flutter build apk --debug --no-pub` | **Advanced, then failed on next blocker** | No `audio_session` AAR metadata conflict; stopped at `flutter_keyboard_visibility 5.4.1` compiled against android-31. |
| `debugMinSdkCheck` with explicit `minSdk = 19` | **Toolchain-rewritten** | Flutter printed `Upgrading build.gradle.kts` and restored `flutter.minSdkVersion` (24). |
| Dependency batch 4 `flutter pub get` | **Passed** | `flutter_keyboard_visibility 7.0.1` override and platform packages 2.x/3.x resolved. |
| Dependency batch 4 scoped analyzer | **Failed only on pre-existing test** | Exit `1`; `errors=1` (`MyApp`), `warnings=12`, infos only otherwise. |
| Dependency batch 4 tests (excluding `widget_test.dart`) | **Passed after rerun** | 58 tests passed. First run had one intermittent async-ordering failure in `mighty20mk2_plugpro_qr_volume_test.dart`; it passed alone and on the full rerun. |
| Dependency batch 4 `flutter build windows --debug --no-pub` | **Passed** | `build\windows\x64\runner\Debug\AlmightyAmp.exe`; 70.1s. |
| Dependency batch 4 `flutter build apk --debug --no-pub` | **Passed** | `build\app\outputs\flutter-apk\app-debug.apk`; 5.9s incremental, confirmed from repository state. |
| Initial `flutter build windows --debug --no-pub` | **Failed** | Historical: only third-party errors `win32 4.1.4` and `screenshot 2.5.0`. |
| `flutter build windows --debug --no-pub` with temporary Pub-cache compatibility patches | **Passed** | `build\windows\x64\runner\Debug\AlmightyAmp.exe`; 68.2s. Patches were reverted immediately; this proves no further Windows blockers exist in project code. |
| `flutter build apk --debug --no-pub` with current dependency set | **Failed** | Hosted plugin blockers: removed v1 embedding APIs, compileSdk metadata conflicts, and Kotlin 2.4 null-safety errors. |
| `flutter build apk --debug --no-pub` with temporary Pub-cache compatibility patches | **Passed** | `build\app\outputs\flutter-apk\app-debug.apk`; 12.6s incremental. All cache files restored; this proves no remaining project-code blockers. |

Logs from this audit were written outside the repository:

- `C:\Users\amir\AppData\Local\Temp\opencode\almighty_phase0_tests.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\almighty_phase0_analyze.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\almighty_phase0_doctor.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\almighty_phase0_android_debug.log`

Phase 2 logs:

- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_doctor_3501.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_analyze_after_api_fixes.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_windows_debug_after_api_fixes.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_windows_debug_patched_cache.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_android_debug_mirror_repos7.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_android_gradle_refresh.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_android_debug_after_registrar_fixes.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_android_debug_after_kotlin_validation.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_android_debug_patched_cache_combined_final.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_final_analyze.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch1_pub_get.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch1_analyze2.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch1_windows_debug.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch1_tests.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch2_pub_get.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch2_analyze.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch2_android_debug6.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch3_pub_get.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch3_analyze.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch3_tests.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch3_windows_debug.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch3_android_debug.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_minsdk19_android_debug.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_minsdk19_check.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch4_pub_get.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch4_analyze.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch4_tests.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch4_tests_rerun.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch4_plugpro_test_alone.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch4_windows_debug.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch4_android_debug4.log`
- `C:\Users\amir\AppData\Local\Temp\opencode\phase2_batch4_android_debug_confirm.log`

---

## Known regressions

**No regressions introduced by Phase 0/1/2.** Phase 2 introduced no new application-level analyzer errors and did not change audio, BLE, or MIDI implementation code.

Pre-existing issues recorded separately:

- `test/widget_test.dart` compile failure (`MyApp` missing).
- Vendored plugin analyzer errors, especially `plugins/bluetooth_low_energy_windows/my_api.dart` missing Pigeon imports/types.
- Android debug build emits a Kotlin `FlutterMain` deprecation warning.
- Windows native `setPitch` is a no-op while pitch UI is visible on Windows.
- Jam-track completion/loop detection uses exact `position == duration` on a 5 ms stream.
- Latency compensation uses `_speed = 1` and does not scale with actual track speed.
- Some player disposal paths are tied to `onWillPop`, not `State.dispose`; direct `Navigator.pop()` can leak players.
- Search preview position subscription is not stored/cancelled.
- Historical Windows release build failure due to a running `AlmightyAmp.exe` (`LNK1104`); not re-tested in this audit.
- BLE peripheral manager still has direct Pigeon calls from WinRT callbacks with TODO thread-safety comments; the app uses the central path, and this is out of scope for audio migration.
- `audio_picker` root comment says iOS lacks multi-file selection, but the inspected Swift source contains multiple-selection methods/flags.
- `on_audio_query` root comment says it was modified, but the lockfile resolves it as a hosted mirror package, not a local path.

None of these were changed during Phase 0/1/2.

---

## Working-tree / uncommitted state

Migration commits so far on `migration/v2-modernization`: `174872f` (toolchain/config/API compatibility), `af81de5` (dependency batch 1), `40f607f` (dependency batch 2), `fed639a` (dependency batch 3 and minSdk gate record), plus a separate batch 4 commit on this branch. The archive tag is untouched. Six pre-existing EOL-only file statuses remain unchanged and are deliberately excluded from commits.

Phase 2 modifications:

- `analysis_options.yaml` — Flutter-generated analyzer excludes.
- `android/settings.gradle.kts`, `android/build.gradle.kts`, `android/app/build.gradle.kts` — new Kotlin DSL configuration.
- Deleted legacy `android/settings.gradle`, `android/build.gradle`, `android/app/build.gradle`.
- `android/gradle.properties`, `android/gradle/wrapper/gradle-wrapper.properties`.
- `android/local.properties` — now points to `C:\flutter3501` (local, not committed).
- `android/app/src/main/kotlin/ir/gamerunner/almightyamp/MainActivity.kt` — obsolete imports removed.
- Vendored Android plugin build scripts: `audio_picker`, `audio_waveform`, `file_picker`, `flutter_blue_plus`, `flutter_midi_command`, `mighty_ble`, `qr_utils`.
- Material/Theme API fixes: `lib/UI/theme.dart`, `lib/audio/setlistPage.dart`, `lib/audio/tracksPage.dart`, `lib/UI/widgets/deviceList.dart`, `lib/UI/widgets/common/numberPicker.dart`, `lib/UI/widgets/common/customPopupMenu.dart`, `lib/UI/widgets/scrollPicker.dart`, `lib/UI/widgets/presets/EffectChainButton.dart`, `plugins/drag_and_drop_list/lib/programmatic_expansion_tile.dart`.
- `pubspec.yaml` / `pubspec.lock` — direct dependency upgrades and resolved transitive versions across batches 1–4.
- `android/build.gradle.kts` — repository-side `compileSdk` normalization for library plugins in batch 4.
- Regenerated `windows/flutter/generated_plugin_registrant.cc`, `windows/flutter/generated_plugins.cmake`, `linux/flutter/generated_plugin_registrant.cc`, `linux/flutter/generated_plugins.cmake`.
- Untracked `ios/Flutter/ephemeral/`.
- Migration documents: `MIGRATION_PLAN.md`, `MIGRATION_STATUS.md`, `MIGRATION_NOTES.md`.

Pre-existing line-ending-only modified files were preserved; `git diff --exit-code` for those six files remains `0`:

- `lib/UI/mainTabs.dart`
- `lib/bluetooth/ble_controllers/BLEController.dart`
- `lib/platform/window_close_handler.dart`
- `plugins/bluetooth_low_energy_windows/windows/platform_thread_dispatcher.hpp`
- `plugins/just_audio_windows/windows/just_audio_windows_plugin.cpp`
- `plugins/just_audio_windows/windows/player.hpp`

No audio architecture, BLE implementation, MIDI implementation, tags, commits, or Git history were changed.

---

## Next phase

**Phase 3 approval gate.** Phase 2 is complete and both Windows and Android debug builds pass from repository state without Pub-cache patches. Stop and request explicit approval before starting Phase 3 (audio abstraction design).

