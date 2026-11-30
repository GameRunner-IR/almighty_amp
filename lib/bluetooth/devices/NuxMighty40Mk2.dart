import 'NuxMighty20Mk2.dart';
import 'presets/Mighty40Mk2Preset.dart';

/// NUX Mighty 40 MKII.
///
/// Shares the complete Mighty 20 MKII family implementation. Only the model
/// identity is overridden here. The BLE name follows the family pattern
/// (`NUX NGA-20` -> `NUX NGA-40`); QR identifiers remain inherited.
class NuxMighty40Mk2 extends NuxMighty20Mk2 {
  NuxMighty40Mk2(super.devControl);

  // Placeholder for future Mighty 40 MKII-specific behavior.

  @override
  String get productName => "NUX Mighty 40 MKII";

  @override
  String get productNameShort => "Mighty 40 MKII";

  @override
  String get productStringId => "mighty_40_mk2";

  @override
  String get productIconLabel => "40 MKII";

  @override
  String get productNameForQR => "Mighty 40 MKII";

  @override
  List<String> get productBLENames => const ["NUX NGA-40"];

  @override
  Mighty40Mk2Preset createPatchPreset(int channel, String channelName) {
    return Mighty40Mk2Preset(
        device: this, channel: channel, channelName: channelName);
  }

  @override
  Mighty40Mk2Preset getCustomPreset(int channel) =>
      createPatchPreset(channel, "");
}
