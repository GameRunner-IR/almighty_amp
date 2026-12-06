import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:almighty_amp/UI/widgets/presets/preset_list/presetEffectPreview.dart';
import 'package:tinycolor2/tinycolor2.dart';
import '/bluetooth/NuxDeviceControl.dart';
import '/bluetooth/devices/NuxDevice.dart';
import '/UI/toneshare/share_preset.dart';
import '../../../theme.dart';
import '../../neon.dart';
import 'presets_popup_menus.dart';

class PresetItem extends StatelessWidget {
  final Map<String, dynamic> item;
  final NuxDevice device;
  final bool simplified;
  final bool forceNotSelected;
  final bool hideNotApplicable;
  final void Function()? onTap;
  final void Function(PresetItemActions, Map<String, dynamic>)? onPopupMenuTap;

  const PresetItem(
      {Key? key,
      required this.item,
      required this.device,
      required this.simplified,
      this.forceNotSelected = false,
      this.onTap,
      this.onPopupMenuTap,
      required this.hideNotApplicable})
      : super(key: key);

  Widget? _createPresetTrailingWidget(
      Map<String, dynamic> item, BuildContext context) {
    //create trailing widget based on whether the preset is new
    Widget? trailingWidget;
    late Widget pmb;
    if (!simplified) {
      pmb = PopupMenuButton(
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.0, vertical: 16),
          child: Icon(Icons.more_vert),
        ),
        itemBuilder: (context) {
          return PresetsPopupMenus.popupMenuPreset;
        },
        onSelected: (pos) {
          onPopupMenuTap?.call(pos as PresetItemActions, item);
        },
      );
    }

    if (simplified) {
      trailingWidget = null;
    } else if (kDebugMode && false) {
      trailingWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (context) => PresetForm()),
                );
              },
              icon: Icon(Icons.adaptive.share)),
          pmb
        ],
      );
    } else {
      trailingWidget = pmb;
    }

    return trailingWidget;
  }

  Widget _iconLabel(String label, Color color) {
    var items = label.split("|");
    List<Widget> widgets = [];
    for (var item in items) {
      if (item != '-') {
        widgets.add(Text(
          item,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: color),
        ));
      } else {
        widgets.add(SizedBox(
          width: 36,
          child: Divider(
            indent: 0,
            endIndent: 0,
            thickness: 2,
            height: 4,
            color: color,
          ),
        ));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: widgets,
    );
  }

  @override
  Widget build(BuildContext context) {
    var pVersion = item["version"] ?? 0;
    var devVersion = device.productVersion;
    bool enabled = true;
    enabled = item["product_id"] == device.presetClass;

    if (!enabled && hideNotApplicable) return const SizedBox.shrink();
    bool selected =
        !forceNotSelected && item["uuid"] == device.deviceControl.presetUUID;
    bool newItem = item.containsKey("new");

    var dev = NuxDeviceControl.instance()
            .getDeviceFromPresetClass(item["product_id"]) ??
        device;
    int ch = item["channel"] ?? 0;
    final colors = dev.getPreset(0).channelColorsList;
    if (dev.proScenesCount > 1) {
      ch = ch ~/ dev.proScenesCount;
    }
    if (ch < 0 || ch >= colors.length) {
      ch = colors.isNotEmpty ? ch % colors.length : 0;
    }
    Color color = colors.isNotEmpty ? colors[ch] : AppColors.textMuted;

    if (!enabled) color = TinyColor.fromColor(color).desaturate(90).color;

    final bool lit = selected && !simplified;

    return Container(
      decoration: lit
          ? BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppColors.accent.withValues(alpha: 0.16),
                  AppColors.accent.withValues(alpha: 0.03),
                ],
              ),
              boxShadow: Neon.glow(AppColors.accent, alpha: 0.20, blur: 12),
            )
          : null,
      foregroundDecoration: lit
          ? const BoxDecoration(
              border: Border(
                left: BorderSide(color: AppColors.accent, width: 3),
              ),
            )
          : null,
      child: ListTile(
          enabled: enabled,
          minLeadingWidth: 0,
          contentPadding: const EdgeInsets.fromLTRB(0, 0, 0, 0),
          leading: Container(
            margin: const EdgeInsets.only(left: 4),
            decoration: BoxDecoration(
                border: Border.all(color: color, width: 1.5),
                borderRadius: const BorderRadius.all(Radius.circular(5)),
                boxShadow:
                    lit ? Neon.glow(color, alpha: 0.58, blur: 12) : null),
            width: 45,
            height: 45,
            child: Stack(
              alignment: Alignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.fitWidth,
                  child: Padding(
                    padding: const EdgeInsets.all(3.0),
                    child: _iconLabel(dev.productIconLabel, color),
                  ),
                ),
                if (newItem)
                  Transform(
                    transform: Matrix4.translationValues(22, -20, 0),
                    child: const Icon(
                      Icons.circle,
                      color: AppColors.accent,
                      size: 16,
                    ),
                  ),
                if (enabled && pVersion != devVersion)
                  Transform(
                    transform: Matrix4.translationValues(18, 15, 0),
                    child: const Icon(
                      Icons.warning,
                      color: AppColors.warning,
                      size: 20,
                    ),
                  )
              ],
            ),
          ),
          title: Text(item["name"],
              style: TextStyle(
                  color: enabled
                      ? AppColors.textPrimary
                      : AppColors.textDisabled)),
          subtitle:
              PresetEffectPreview(device: dev, preset: item, enabled: enabled),
          trailing: _createPresetTrailingWidget(item, context),
          onTap: onTap),
    );
  }
}
