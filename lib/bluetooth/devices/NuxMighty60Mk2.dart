import 'NuxMighty20Mk2.dart';
import 'presets/Mighty60Mk2Preset.dart';

/// NUX Mighty 60 MKII.
///
/// Shares the complete Mighty 20 MKII family implementation. Only the model
/// identity is overridden here. The BLE name follows the family pattern
/// (`NUX NGA-20` -> `NUX NGA-60`); QR identifiers remain inherited.
class NuxMighty60Mk2 extends NuxMighty20Mk2 {
  NuxMighty60Mk2(super.devControl);

  // Placeholder for future Mighty 60 MKII-specific behavior.

  @override
  String get productName => "NUX Mighty 60 MKII";

  @override
  String get productNameShort => "Mighty 60 MKII";

  @override
  String get productStringId => "mighty_60_mk2";

  @override
  String get productIconLabel => "60 MKII";

  @override
  String get productNameForQR => "Mighty 60 MKII";

  @override
  List<String> get productBLENames => const ["NUX NGA-60"];

  @override
  Mighty60Mk2Preset createPatchPreset(int channel, String channelName) {
    return Mighty60Mk2Preset(
        device: this, channel: channel, channelName: channelName);
  }

  @override
  Mighty60Mk2Preset getCustomPreset(int channel) =>
      createPatchPreset(channel, "");
}
