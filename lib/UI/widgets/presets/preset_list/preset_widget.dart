import 'package:flutter/material.dart';
import 'package:almighty_amp/bluetooth/devices/NuxDevice.dart';

import '../../../../audio/trackdata/trackData.dart';
import '../../../../bluetooth/NuxDeviceControl.dart';
import '../../../../platform/presetsStorage.dart';
import '../../../popups/alertDialogs.dart';
import '../../../popups/changeCategory.dart';
import '../../../theme.dart';
import 'presetItem.dart';
import 'presetListMethods.dart';
import 'presets_popup_menus.dart';

class PresetWidget extends StatefulWidget {
  final bool simplified;
  final bool noneSelected;
  final NuxDevice device;
  final bool hideNonApplicable;
  final Map<String, dynamic> preset;
  final void Function(dynamic)? onTap;

  const PresetWidget(
      {super.key,
      required this.simplified,
      this.noneSelected = false,
      required this.device,
      required this.hideNonApplicable,
      required this.preset,
      this.onTap});

  @override
  State<PresetWidget> createState() => _PresetWidgetState();
}

class _PresetWidgetState extends State<PresetWidget> {
  Widget _presetWidget(Map<String, dynamic> item, bool hideNonApplicable) {
    return PresetItem(
      device: widget.device,
      item: item,
      hideNotApplicable: hideNonApplicable,
      simplified: widget.simplified,
      forceNotSelected: widget.noneSelected,
      onTap: () {
        //remove the new marker if exists
        if (!widget.simplified) {
          PresetsStorage().clearNewFlag(item);
        }

        if (widget.onTap != null) {
          widget.onTap!(item);
        } else {
          var dev = widget.device;
          if (dev.isPresetSupported(item)) {
            widget.device.presetFromJson(item, null);
          }
        }
        setState(() {});
      },
      onPopupMenuTap: (action, item) {
        switch (action) {
          case PresetItemActions.Delete:
            _deletePreset(item);
            break;
          case PresetItemActions.Rename:
            _renamePreset(item);
            break;
          case PresetItemActions.ChangeChannel:
            _changePresetChannel(item);
            break;
          case PresetItemActions.Duplicate:
            _duplicatePreset(item);
            break;
          case PresetItemActions.Export:
            PresetListMethods.exportPreset(item, context);
            break;
          case PresetItemActions.ChangeCategory:
            _changePresetCategory(item);
            break;
          case PresetItemActions.ExportQR:
            PresetListMethods.exportQR(item, context);
            break;
        }
      },
    );
  }

  void _deletePreset(Map<String, dynamic> preset) {
    bool inUse = TrackData().isPresetInUse(preset["uuid"]!);
    String description = "Are you sure you want to delete ${preset["name"]}?";
    if (inUse) {
      description += "\n\nThe preset is used in one or more Jamtracks!";
    }

    AlertDialogs.showConfirmDialog(context,
        title: "Confirm",
        description: description,
        cancelButton: "Cancel",
        confirmButton: "Delete",
        confirmColor: AppColors.error, onConfirm: (delete) {
      if (delete) {
        String uuid = preset["uuid"] ?? "";
        TrackData().removePresetInstances(uuid);
        PresetsStorage().deletePreset(preset).then((value) => setState(() {}));
      }
    });
  }

  void _renamePreset(Map<String, dynamic> preset) {
    var category = PresetsStorage().findCategoryOfPreset(preset);
    if (category != null) {
      AlertDialogs.showInputDialog(context,
          title: "Rename",
          description: "Enter preset name:",
          cancelButton: "Cancel",
          confirmButton: "Rename",
          value: preset["name"],
          validationErrorMessage: "Name already taken!",
          validation: (newName) {
            return !PresetsStorage().presetExists(newName, category["name"]);
          },
          confirmColor: AppColors.accent,
          onConfirm: (newName) {
            PresetsStorage()
                .renamePreset(preset, newName)
                .then((value) => setState(() {}));
          });
    }
  }

  void _changePresetChannel(Map<String, dynamic> preset) {
    int nuxChannel = preset["channel"] ?? 0;
    var d = NuxDeviceControl.instance()
        .getDeviceFromPresetClass(preset["product_id"]);

    if (d == null) return;

    // MKII (and any multi-scene device): choose physical channel + Pro Scene.
    if (d.proScenesCount > 1) {
      final maxPatch = d.channelsCount * d.proScenesCount;
      int selectedPatch = (nuxChannel >= 0 && nuxChannel < maxPatch)
          ? nuxChannel
          : d.colorChannelIndex(nuxChannel) * d.proScenesCount;
      final colors = d.getPreset(0).channelColorsList;

      Widget sceneDot({
        required bool selected,
        required Color color,
        required String label,
        required VoidCallback onTap,
      }) {
        final borderColor = selected ? color : Colors.grey;
        final textColor = selected ? color : Colors.grey[400];
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: borderColor, width: 2),
                color: selected
                    ? color.withValues(alpha: 0.18)
                    : Colors.transparent,
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                ),
              ),
            ),
          ),
        );
      }

      showDialog(
        context: context,
        builder: (BuildContext context) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                title: const Text("Select Channel"),
                contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (int ch = 0; ch < d.channelsCount; ch++)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 52,
                                child: Text(
                                  "CH${ch + 1}",
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: colors[ch % colors.length],
                                  ),
                                ),
                              ),
                              for (int scene = 0;
                                  scene < d.proScenesCount;
                                  scene++)
                                sceneDot(
                                  selected: selectedPatch ==
                                      ch * d.proScenesCount + scene,
                                  color: colors[ch % colors.length],
                                  label: "${scene + 1}",
                                  onTap: () {
                                    setDialogState(() {
                                      selectedPatch =
                                          ch * d.proScenesCount + scene;
                                    });
                                  },
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    child: const Text("Cancel"),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  TextButton(
                    style:
                        TextButton.styleFrom(foregroundColor: AppColors.accent),
                    child: const Text("Change"),
                    onPressed: () {
                      setState(() {
                        PresetsStorage().changeChannel(preset, selectedPatch);
                      });
                      Navigator.of(context).pop();
                    },
                  ),
                ],
              );
            },
          );
        },
      );
      return;
    }

    // Single-scene devices: keep the original flat channel picker.
    List<String> channelList = [];
    nuxChannel = d.colorChannelIndex(nuxChannel);
    for (int i = 0; i < d.channelsCount; i++) {
      channelList.add(d.channelName(i));
    }
    var dialog = AlertDialogs.showOptionDialog(context,
        confirmButton: "Change",
        cancelButton: "Cancel",
        title: "Select Channel",
        confirmColor: AppColors.accent,
        options: channelList,
        value: nuxChannel, onConfirm: (changed, newValue) {
      if (changed) {
        setState(() {
          PresetsStorage().changeChannel(preset, newValue);
        });
      }
    });
    showDialog(
      context: context,
      builder: (BuildContext context) => dialog,
    );
  }

  void _duplicatePreset(Map<String, dynamic> preset) {
    var category = PresetsStorage().findCategoryOfPreset(preset);
    if (category != null) {
      PresetsStorage()
          .duplicatePreset(category["name"], preset["name"])
          .then((value) {
        setState(() {});
      });
    }
  }

  void _changePresetCategory(Map<String, dynamic> preset) {
    var category = PresetsStorage().findCategoryOfPreset(preset);
    if (category != null) {
      var categoryDialog = ChangeCategoryDialog(
          category: category["name"],
          name: preset["name"],
          confirmColor: AppColors.accent,
          onCategoryChange: (newCategory) {
            setState(() {
              PresetsStorage().changePresetCategory(
                  category["name"], preset["name"], newCategory);
            });
          });
      showDialog(
        context: context,
        builder: (BuildContext context) => categoryDialog.buildDialog(context),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return _presetWidget(widget.preset, widget.hideNonApplicable);
  }
}
