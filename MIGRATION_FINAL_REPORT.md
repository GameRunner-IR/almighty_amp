# Almighty Amp v2 Modernization — Final Migration Report

> **Archived (2026-12-03):** superseded by the `open_blue_plus 1.1.0` BLE migration. The FlutterBluePlus details below describe an earlier stage and are kept for history only.

Prepared: 2026-11-30  
Repository branch: `migration/v2-modernization`  
Final HEAD at Phase K: `874d62bc3a91718e8fa58a9c017c5aeeb53f3412`  
Toolchain: Flutter `3.50.1` / Dart `3.14.0`

This report consolidates the completed Audio, MIDI, BLE, and project-wide integration work. It is documentation only: it does not change application code, dependencies, platform configuration, tests, or generated files.

## A. Migration overview

### Purpose and scope

The v2 modernization moved the project from the older Flutter/Dart toolchain and legacy plugin forks onto Flutter `3.50.1` / Dart `3.14.0`, while preserving the app's existing behavior and local platform patches. Work was performed in small, checked batches on `migration/v2-modernization`, starting from baseline commit `d3d7d79571c7f0ee89759c7889286e147d099364`. The archive tag `archive-main-2026-11-26` was left untouched.

Earlier repository documentation records the toolchain and incremental dependency work:

- `MIGRATION_PLAN.md` — target versions, phase plan, and risk notes.
- `MIGRATION_STATUS.md` — completed batches and known gates.
- `MIGRATION_NOTES.md` — technical audit and API mapping.

The subsystem phases summarized here are:

- Audio migration: `just_audio` to `0.10.6` and the local `just_audio_windows` integration.
- Phase I (BLE migration): `flutter_blue_plus` to federated `2.3.16`, local WinRT and Linux adjustments, and controller rewrite.
- Phase J (MIDI migration): `flutter_midi_command` to federated `1.4.0` and app API adaptations.
- Phase K (integration/stabilization): full dependency audit, project-wide analysis, test suite, and Windows/Web/Android build matrix.

Phase I/J/K completion logs were retained locally during the work and are used here as supporting evidence; this file is the repository-ready summary.

### Major subsystems migrated

| Subsystem | Before | Final |
|---|---|---|
| Toolchain | Flutter `3.16.9` / Dart `3.2.6` | Flutter `3.50.1` / Dart `3.14.0` |
| Audio | Older `just_audio` line with local Windows fork | `just_audio 0.10.6`, local `just_audio_windows 0.2.4+1` |
| MIDI | Older local `flutter_midi_command` fork | Federated `flutter_midi_command 1.4.0` local packages |
| BLE | Legacy BLE stack and older `flutter_blue_plus` | Federated `flutter_blue_plus 2.3.16` local packages |
| Windows BLE | `bluetooth_low_energy_windows` stack | Local `flutter_blue_plus_winrt 0.0.20+almighty.1` |
| Android | Gradle/Groovy-era plugin setup | Kotlin DSL, AGP `9.3.1`, Gradle `9.5.0`, Kotlin `2.4.20` |

The direct `media_kit` audio-backend migration was not part of this effort. `just_audio` remains the active player abstraction.

## B. Audio migration

### Dependencies and local integration

- `just_audio` is resolved at **`0.10.6`** (hosted).
- Windows uses a local path package, **`just_audio_windows 0.2.4+1`**, at `plugins/just_audio_windows`.
- The local package is the upstream `0.2.4` line plus the retained platform-thread dispatch integration from upstream PR #63, preserved alongside the PR #70 shutdown handling. Its `CHANGELOG.md` documents this explicitly.
- No audio backend replacement was introduced: `AudioPlayer`, `setAudioSource`, `ConcatenatingAudioSource`, and the Android `AudioPipeline` enhancer path remain in use.

### Windows native integration and validation

- `windows/flutter/generated_plugins.cmake` and `generated_plugin_registrant.cc` include and register `just_audio_windows`.
- `flutter build windows --debug` succeeded during the audio work and again in Phase K, producing `build\windows\x64\runner\Debug\AlmightyAmp.exe`.
- Scoped analysis of `plugins/just_audio_windows` reported **no issues**.
- Focused audio tests (`youtube_source_test.dart` and `mighty20mk2_automation_color_test.dart`) passed in the audio validation run.
- `flutter build web --debug` also succeeded; Wasm dry-run warnings from `on_audio_query_web` are unrelated to the audio migration.

No audio playback or Bluetooth interaction hardware testing was performed.

## C. MIDI migration

### Federated package structure

The app now resolves **`flutter_midi_command 1.4.0`** from local path packages:

- `plugins/flutter_midi_command/flutter_midi_command-1.4.0`
- `flutter_midi_command_android-1.4.0`
- `flutter_midi_command_darwin-1.4.0`
- `flutter_midi_command_linux-1.4.0`
- `flutter_midi_command_platform_interface-1.4.0`
- `flutter_midi_command_web-1.4.0`
- `flutter_midi_command_windows-1.4.0`

The optional `flutter_midi_command_ble` transport was not wired in; BLE MIDI continues to use the app's own `BLEMidiHandler` and FBP controller path.

### App-level API adaptations

The `1.4.0` API changes were adapted at the existing call sites:

- `UsbMidiManager` now handles `MidiSetupChange` enum values instead of parsing setup strings: `deviceAppeared`, `deviceDisappeared`, `deviceDisconnected`, `deviceConnected`, and `deviceStateChanged`.
- Incoming MIDI data now reads `MidiDataReceivedEvent.message.data`.
- `UsbMidiController.connect()` now `await`s `MidiCommand().connectToDevice(device)` inside a `try`/`catch`, replacing the old polling loop with the completion contract of the new API.

### Platform status

| Platform | Status |
|---|---|
| Windows | Local `flutter_midi_command_windows 1.4.0` registered and compiled in the successful Windows debug build. |
| Android | Local `flutter_midi_command_android 1.4.0` present and registered in `GeneratedPluginRegistrant.java`; the debug APK build passed in post-Phase K verification. |
| Linux | Local Dart-only federated implementation; no Linux build was validated in Phase K. |
| Web | Local `flutter_midi_command_web 1.4.0` present; web debug build succeeded. No Web MIDI hardware validation was performed. |

Phase J scoped analysis of the MIDI packages produced informational findings only; Phase K project-wide analysis found no MIDI-related errors. MIDI program-change and Mighty 20 MK2 Bluetooth EQ regression tests passed in the final suite.

## D. BLE migration

### Federated FBP migration and local packages

The app now resolves **`flutter_blue_plus 2.3.16`** and its federated platform implementations as local path packages:

- `flutter_blue_plus` — `2.3.16`
- `flutter_blue_plus_android` — `9.0.5`
- `flutter_blue_plus_darwin` — `9.0.5`
- `flutter_blue_plus_linux` — `9.0.6`
- `flutter_blue_plus_platform_interface` — `9.0.4`
- `flutter_blue_plus_web` — `9.0.4`
- `flutter_blue_plus_winrt` — `0.0.20+almighty.1`

Because nested `pubspec_overrides.yaml` files do not apply when the packages are consumed by the app, the root `pubspec.yaml` contains explicit `dependency_overrides` for the local federated packages. No `bluetooth_low_energy*` package or source reference remains. Android ProGuard rules were updated to the `com.jmx.flutter_blue_plus.**` package prefix, and native plugin registrants/CMake files were regenerated.

### Windows WinRT fork and deterministic teardown

The local `flutter_blue_plus_winrt` fork preserves the project's Windows GATT teardown fix. Its native plugin adds serialized disconnect state (`BeginDisconnect` / `FinishDisconnect`), waiter results, explicit service/session/device closes, and waits for the native disconnect path before completing the method result. `WindowsBleController.disconnectDevice()` awaits that contract, and `BLEMidiHandler.disconnectDevice()` awaits it only on Windows. `WindowCloseHandler` wraps the same disconnect call with a timeout and error containment so the window can still close.

### Linux BlueZ compatibility

`plugins/flutter_blue_plus/flutter_blue_plus_linux/pubspec.yaml` relaxes the BlueZ constraint to `bluez: '>=0.7.8 <0.10.0'`. This allows FBP Linux and the app's existing `wakelock_plus 1.8.2` dependency to resolve on a shared `dbus ^0.8.0` range.

### Controller API adaptations

Both BLE controllers were rewritten onto the FBP `2.x` static API:

- Static `FlutterBluePlus` calls for `isSupported`, log level, scan start/stop, scan results, adapter state, and scanning state.
- `BluetoothAdapterState` and `BluetoothConnectionState` enums replace older state strings.
- Device connect uses `license: License.nonprofit`.
- Service discovery, notification subscription, writes, and disconnect are awaited explicitly.
- Characteristic notifications use `lastValueStream`, not `onValueReceived`, so cached values, reads/writes, notifications, and initial values keep their prior behavior.
- Write style uses `characteristic.write(data, withoutResponse: noResponse)`.

### Attribution and licensing

FlutterBluePlus is distributed under the upstream **FlutterBluePlus License, Version 1.6**. It is not a permissive open-source license: it provides open-use terms for personal, nonprofit, and educational users, and requires a commercial license for for-profit use. The app selects `License.nonprofit`, consistent with this project's personal, non-commercial context; no broader legal claim is made here.

Upstream attribution is retained in the vendored tree, including `LICENSE`, `LICENSE.md`, `NOTICE.md`, and the Android `license_ping.gradle` hook.

### Relevant results

- Phase I `flutter pub get`, `flutter pub deps`, Windows debug build, and Web debug build passed.
- Phase I scoped analysis of `lib/bluetooth` had no errors; FBP and `mighty_ble` package analysis produced no errors.
- `window_close_handler_test.dart` passed in Phase I and Phase K, covering the awaited Windows disconnect path.
- `ble_queue_retry_test.dart` is unmodified; its transient retry failure was observed historically and in one Phase K run, but passed in the final Phase K run.
- Phase K confirmed Windows and Web debug builds still pass.

## E. Integration and validation

### Validation results

| Validation | Result |
|---|---|
| `flutter pub get` | Passed |
| `flutter pub deps` | Passed |
| `flutter build windows --debug` | Passed |
| `flutter build web --debug` | Passed |
| `flutter build apk --debug` | Passed (post-Phase K verification) |
| `flutter analyze` | One existing error and 13 warnings |
| `flutter test` | 63 passed, one existing failure |

### Historical Phase K Android result and post-Phase K resolution

During Phase K itself, `flutter build apk --debug` was blocked at Gradle settings evaluation because the `com.android.application` `9.3.1` plugin artifact could not be resolved from the configured repositories. After Phase K, the local Gradle environment was corrected by removing obsolete explicit SOCKS proxy settings and Flutter mirror environment variables, then running `flutter precache`. The full Android debug APK build then succeeded. The intermediate `.\gradlew.bat :app:processDebugNavigationResources --refresh-dependencies --info` task also succeeded and confirmed that the AndroidX AAR dependencies were available locally with matching checksums. No application source code, dependency versions, Gradle files, or generated files were changed to achieve this result.

Additional Phase K details:

- `flutter analyze` exit `1`: `errors=1`, `warnings=13`, `infos=1374`.
- The sole error is `test/widget_test.dart:16` — `MyApp` is not a class.
- `flutter test` exit `1`; final run was `+63 -1`, with only `test/widget_test.dart` failing.
- Windows artifact: `build\windows\x64\runner\Debug\AlmightyAmp.exe`.
- Web artifact: `build\web\index.html`.
- Android artifact: `build\app\outputs\flutter-apk\app-debug.apk`, regenerated by the successful post-Phase K verification; the Phase K attempt did not produce a new APK.

### Relevant migration regression tests

All of the following passed in the final Phase K suite:

- `mighty20mk2_program_change_test.dart` — MIDI program-change mapping and exact outgoing packets.
- `mighty20mk2_bt_eq_test.dart` — Mighty 20 MK2 Bluetooth EQ configuration and writes.
- `youtube_source_test.dart` — audio source selection and URL formats.
- `window_close_handler_test.dart` — awaited disconnect, timeout, and error paths.
- `pocketbase_auth_store_test.dart` — legacy auth-store payload compatibility.

### Evidence classification

- **Successful compilation:** Windows and Web debug builds in Phase K, plus the Android debug APK build in post-Phase K verification; native Windows plugin registration and C++ compilation completed.
- **Static analysis:** Project-wide analyzer completed with the known historical `widget_test.dart` error and 13 warnings in unmodified files. No migration-caused error or necessary warning was found.
- **Automated tests:** 63 tests passed; one pre-existing widget-test compilation failure remains.
- **Hardware/runtime validation:** Not performed. No BLE, MIDI, or audio behavior was tested against physical NUX hardware or a live Android device.

## F. Known limitations and deferred issues

1. `test/widget_test.dart` references a nonexistent `MyApp` class and fails to load. The file is unmodified.
2. The 13 analyzer warnings are in unmodified files and were not introduced by the migration.
3. iOS, macOS, and Linux builds were not validated in Phase K. iOS/macOS builds were not attempted on Windows.
4. No hardware/runtime BLE, MIDI, or audio validation was performed.

Historical Android blocker (resolved after Phase K): the `9.3.1` resolution failure was caused by local Gradle environment configuration — obsolete explicit SOCKS proxy settings and Flutter mirror environment variables — not by repository source or dependency changes. See Section E for the successful post-Phase K verification.

Historical NUX NGA-20 / Mighty 20 MKII A2DP and BLE coexistence behavior investigations, and unrelated application bugs, were outside this modernization scope and were not reopened.

## G. Final status

- Audio, MIDI, BLE, and project integration phases are complete.
- Phase K identified **no migration-introduced integration failure**.
- Windows and Web debug builds succeeded during Phase K, and the Android debug APK build succeeded in post-Phase K verification.
- No application source, dependency, or Gradle changes were needed for the post-Phase K Android result; the earlier blocker was local Gradle environment configuration.
- The migration did not include unrelated cleanup, broad lint/style refactoring, dependency upgrades beyond the scoped work, or historical bug investigations.
- Phase K made no source changes and left all pre-existing modified and untracked files untouched.
