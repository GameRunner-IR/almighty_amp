import 'package:flutter/material.dart';
import 'package:almighty_amp/UI/popups/hotkeyInput.dart';
import 'package:almighty_amp/UI/popups/midiControlInfo.dart';
import 'package:almighty_amp/bluetooth/NuxDeviceControl.dart';
import 'package:almighty_amp/bluetooth/devices/effects/MidiControllerHandles.dart';
import 'package:almighty_amp/bluetooth/devices/effects/Processor.dart';
import 'package:almighty_amp/midi/ControllerConstants.dart';
import 'package:almighty_amp/midi/MidiControllerManager.dart';
import 'package:almighty_amp/midi/controllers/MidiController.dart';
import 'package:almighty_amp/platform/presetsStorage.dart';
import '../theme.dart';
import '../widgets/presets/preset_list/presetList.dart';

class HotkeysSetup extends StatefulWidget {
  final MidiController controller;
  final HotkeyCategory category;
  const HotkeysSetup(
      {Key? key, required this.controller, required this.category})
      : super(key: key);

  @override
  State createState() => _HotkeysSetupState();
}

class _HotkeysSetupState extends State<HotkeysSetup> {
  Widget buildWidget(String name, IconData? icon, Color? color,
      HotkeyControl ctrl, int ctrlIndex, int ctrlSubIndex, bool sliderMode,
      {Function()? infoButton, String? presetUuid, VoidCallback? onDelete}) {
    //sliders are not enabled in hid mode
    bool enabled =
        !(sliderMode && widget.controller.type == ControllerType.Hid);
    Widget trailing;
    var hk = widget.controller.getHotkeyByFunction(
        ctrl, ctrlIndex, ctrlSubIndex,
        presetUuid: presetUuid);
    String key = hk == null ? "None" : hk.hotkeyName;
    if (infoButton == null) {
      trailing = Text(key);
    } else {
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
              onPressed: infoButton, icon: const Icon(Icons.info_outline)),
          Text(key)
        ],
      );
    }

    return ListTile(
        enabled: enabled,
        leading: onDelete != null
            ? IconButton(
                icon: const Icon(Icons.delete, color: Colors.red),
                tooltip: 'Delete',
                onPressed: onDelete,
              )
            : Icon(
                icon,
                color: color,
              ),
        minLeadingWidth: 0,
        onTap: () {
          showDialog(
            context: context,
            builder: (BuildContext context) => HotkeyInputDialog().buildDialog(
                context,
                hotkeyName: name,
                midiController: widget.controller,
                ctrl: ctrl,
                ctrlIndex: ctrlIndex,
                ctrlSubIndex: ctrlSubIndex,
                presetUuid: presetUuid,
                sliderMode: sliderMode),
          ).then((value) {
            MidiControllerManager().cancelOnDataOverride();
            setState(() {});
          });
        },
        title: Text(name),
        subtitle: enabled ? null : const Text("Not supported in HID mode"),
        trailing: trailing);
  }

  List<Widget> _buildChannelWidgets() {
    List<Widget> widgets = [];
    final device = NuxDeviceControl.instance().device;
    final hasProScenes = device.proScenesCount > 1;

    widgets.add(buildWidget("Previous Channel", Icons.keyboard_arrow_left, null,
        HotkeyControl.PreviousChannel, 0, 0, false));
    widgets.add(buildWidget("Next Channel", Icons.keyboard_arrow_right, null,
        HotkeyControl.NextChannel, 0, 0, false));

    if (hasProScenes) {
      widgets.add(buildWidget("Previous Pro Scene", Icons.chevron_left, null,
          HotkeyControl.PreviousProScene, 0, 0, false));
      widgets.add(buildWidget("Next Pro Scene", Icons.chevron_right, null,
          HotkeyControl.NextProScene, 0, 0, false));

      final sceneHotkeys = widget.controller
          .getHotkeysByControl(HotkeyControl.ChannelByIndexScene);
      sceneHotkeys.sort((a, b) {
        final c = a.index.compareTo(b.index);
        if (c != 0) return c;
        return a.subIndex.compareTo(b.subIndex);
      });
      for (final hk in sceneHotkeys) {
        final colors = device.presets[0].channelColorsList;
        final color = hk.index < colors.length ? colors[hk.index] : null;
        widgets.add(buildWidget(
            "Channel ${hk.index + 1} / Scene ${hk.subIndex + 1}",
            Icons.grid_view,
            color,
            HotkeyControl.ChannelByIndexScene,
            hk.index,
            hk.subIndex,
            false, onDelete: () {
          widget.controller.removeHotkeyByFunction(
              HotkeyControl.ChannelByIndexScene, hk.index, hk.subIndex);
          MidiControllerManager().saveConfig();
          setState(() {});
        }));
      }
      widgets.add(ListTile(
        leading: const Icon(Icons.add),
        title: const Text("Add a channel hotkey"),
        onTap: _addChannelSceneHotkey,
      ));
    } else {
      final colors = device.presets[0].channelColorsList;
      for (int i = 0; i < device.channelsCount; i++) {
        widgets.add(buildWidget("Channel ${i + 1}", Icons.circle, colors[i],
            HotkeyControl.ChannelByIndex, i, 0, false));
      }
    }

    widgets.add(buildWidget("Previous Preset", Icons.keyboard_double_arrow_up,
        null, HotkeyControl.PreviousPresetGlobal, 0, 0, false));
    widgets.add(buildWidget("Next Preset", Icons.keyboard_double_arrow_down,
        null, HotkeyControl.NextPresetGlobal, 0, 0, false));
    widgets.add(buildWidget(
        "Previous Preset in Category",
        Icons.keyboard_arrow_up,
        null,
        HotkeyControl.PreviousPresetCategory,
        0,
        0,
        false));
    widgets.add(buildWidget(
        "Next Preset in Category",
        Icons.keyboard_arrow_down,
        null,
        HotkeyControl.NextPresetCategory,
        0,
        0,
        false));

    final presetHotkeys =
        widget.controller.getHotkeysByControl(HotkeyControl.PresetByUuid);
    for (final hk in presetHotkeys) {
      final uuid = hk.presetUuid ?? "";
      final preset =
          uuid.isNotEmpty ? PresetsStorage().findPresetByUuid(uuid) : null;
      final name = preset != null
          ? (preset["name"]?.toString() ?? hk.hotkeyName)
          : hk.hotkeyName;
      widgets.add(buildWidget(
        name.isNotEmpty ? name : "Missing preset",
        Icons.bookmark,
        null,
        HotkeyControl.PresetByUuid,
        0,
        0,
        false,
        presetUuid: uuid,
        onDelete: () {
          widget.controller.removeHotkeyByFunction(
              HotkeyControl.PresetByUuid, 0, 0,
              presetUuid: uuid);
          MidiControllerManager().saveConfig();
          setState(() {});
        },
      ));
    }
    widgets.add(ListTile(
      leading: const Icon(Icons.add),
      title: const Text("Add a preset hotkey"),
      onTap: _addPresetHotkey,
    ));
    return widgets;
  }

  Future<void> _addChannelSceneHotkey() async {
    final device = NuxDeviceControl.instance().device;
    int channel = device.selectedChannel;
    int scene = device.selectedProScene;
    final result = await showDialog<Map<String, int>>(
      context: context,
      builder: (context) {
        return StatefulBuilder(builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text("Select Channel & Pro Scene"),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  value: channel,
                  decoration: const InputDecoration(labelText: "Channel"),
                  items: List.generate(
                    device.channelsCount,
                    (i) => DropdownMenuItem(
                      value: i,
                      child: Text("Channel ${i + 1}"),
                    ),
                  ),
                  onChanged: (v) {
                    if (v == null) return;
                    setDialogState(() => channel = v);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  value: scene,
                  decoration: const InputDecoration(labelText: "Pro Scene"),
                  items: List.generate(
                    device.proScenesCount,
                    (i) => DropdownMenuItem(
                      value: i,
                      child: Text("Scene ${i + 1}"),
                    ),
                  ),
                  onChanged: (v) {
                    if (v == null) return;
                    setDialogState(() => scene = v);
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text("Cancel"),
              ),
              TextButton(
                onPressed: () => Navigator.of(context)
                    .pop({"channel": channel, "scene": scene}),
                child: const Text("Next"),
              ),
            ],
          );
        });
      },
    );
    if (result == null || !mounted) return;
    final ch = result["channel"]!;
    final sc = result["scene"]!;
    await showDialog(
      context: context,
      builder: (BuildContext context) => HotkeyInputDialog().buildDialog(
        context,
        hotkeyName: "Channel ${ch + 1} / Scene ${sc + 1}",
        midiController: widget.controller,
        ctrl: HotkeyControl.ChannelByIndexScene,
        ctrlIndex: ch,
        ctrlSubIndex: sc,
        sliderMode: false,
      ),
    );
    MidiControllerManager().cancelOnDataOverride();
    if (mounted) setState(() {});
  }

  Future<void> _addPresetHotkey() async {
    Map<String, dynamic>? selected;
    await showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          contentPadding: EdgeInsets.zero,
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text("Select preset"),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            height: 520,
            child: PresetList(
              simplified: true,
              noneSelected: true,
              onTap: (preset) {
                selected = Map<String, dynamic>.from(preset as Map);
                Navigator.of(context).pop();
              },
            ),
          ),
        );
      },
    );
    if (selected == null || !mounted) return;
    final uuid = selected!["uuid"]?.toString() ?? "";
    final name = selected!["name"]?.toString() ?? "Preset";
    if (uuid.isEmpty) return;
    await showDialog(
      context: context,
      builder: (BuildContext context) => HotkeyInputDialog().buildDialog(
        context,
        hotkeyName: name,
        midiController: widget.controller,
        ctrl: HotkeyControl.PresetByUuid,
        ctrlIndex: 0,
        ctrlSubIndex: 0,
        presetUuid: uuid,
        sliderMode: false,
      ),
    );
    MidiControllerManager().cancelOnDataOverride();
    if (mounted) setState(() {});
  }

  List<Widget> _buildEffectsWidgets() {
    List<Widget> widgets = [];
    var dev = NuxDeviceControl.instance().device;
    for (int i = 0; i < dev.processorList.length; i++) {
      var fxid = dev.processorList[i].nuxFXID;
      var slot = dev.getPreset(dev.selectedChannel).getSlotFromFXID(fxid)!;
      //var count =
      //    dev.getPreset(dev.selectedChannel).getEffectsForSlot(prc).length;
      //var index = fxid.toInt();

      var name = dev.processorList[i].longName;
      var icon = dev.processorList[i].icon;
      var color = dev.processorList[i].color;

      var switchable = dev.getPreset(dev.selectedChannel).slotSwitchable(slot);
      var effects = dev.getPreset(dev.selectedChannel).getEffectsForSlot(slot);
      var fx = effects[0];
      if (switchable) {
        widgets.add(buildWidget(
            "Switch $name on",
            icon,
            color,
            HotkeyControl.EffectSlotEnable,
            fx.midiControlOn!.id.index,
            0,
            false));
        widgets.add(buildWidget(
            "Switch $name off",
            icon,
            color,
            HotkeyControl.EffectSlotDisable,
            fx.midiControlOff!.id.index,
            0,
            false));
        widgets.add(buildWidget(
            "Toggle $name",
            icon,
            color,
            HotkeyControl.EffectSlotToggle,
            fx.midiControlToggle!.id.index,
            0,
            false));
      }
      if (effects.length > 1) {
        widgets.add(buildWidget(
            "Previous $name",
            icon,
            color,
            HotkeyControl.EffectDecrement,
            fx.midiControlPrev!.id.index,
            0,
            false));
        widgets.add(buildWidget(
            "Next $name",
            icon,
            color,
            HotkeyControl.EffectIncrement,
            fx.midiControlNext!.id.index,
            0,
            false));
      }
    }

    return widgets;
  }

  List<Widget> _buildParametersWidgets() {
    List<Widget> widgets = [];
    var dev = NuxDeviceControl.instance().device;

    //add master volume
    widgets.add(buildWidget("Volume", Icons.volume_up, AppColors.textPrimary,
        HotkeyControl.MasterVolumeSet, 0, 0, true,
        infoButton: null));

    List<MidiControllerHandle> effectHandles = [];
    //enumerate all the slots in the signal chain
    for (int i = 0; i < dev.processorList.length; i++) {
      effectHandles.clear();
      var fxid = dev.processorList[i].nuxFXID;
      var prc = dev.getPreset(dev.selectedChannel).getSlotFromFXID(fxid)!;
      var effects = dev.getPreset(dev.selectedChannel).getEffectsForSlot(prc);
      for (int p = 0; p < effects.length; p++) {
        for (var param in effects[p].parameters) {
          if (param.midiControllerHandle != null &&
              !effectHandles.contains(param.midiControllerHandle)) {
            effectHandles.add(param.midiControllerHandle!);
          }
        }
      }

      var name = dev.processorList[i].longName;
      var icon = dev.processorList[i].icon;
      var color = dev.processorList[i].color;
      for (var handle in effectHandles) {
        var title = "$name ${handle.label}";

        widgets.add(buildWidget(title, icon, color, HotkeyControl.ParameterSet,
            handle.id.index, 0, true,
            infoButton: () => _displayParameterInfo(effects, handle.id)));

        if (handle.id == ControllerHandleId.delayTime) {
          widgets.add(buildWidget("$name Tap Tempo", icon, color,
              HotkeyControl.DelayTapTempo, handle.id.index, 0, false,
              infoButton: null));
        }
      }
    }

    return widgets;
  }

  List<Widget> _buildWidgetsRange(HotkeyControl from, HotkeyControl to) {
    List<Widget> widgets = [];
    for (int i = from.index; i <= to.index; i++) {
      HotkeyControl cat = HotkeyControl.values[i];
      widgets.add(
          buildWidget(cat.label!, cat.icon, null, cat, 0, 0, cat.sliderMode));
    }

    return widgets;
  }

  _displayParameterInfo(List<Processor> effects, ControllerHandleId handleId) {
    showDialog(
      context: context,
      builder: (BuildContext context) => MidiControlInfoDialog()
          .buildDialog(context, effects: effects, handleId: handleId),
    );
  }

  @override
  Widget build(BuildContext context) {
    List<Widget> widgetList = [];
    String title = "";

    switch (widget.category) {
      case HotkeyCategory.Channels:
        widgetList = _buildChannelWidgets();
        title = "Channel Hotkeys";
        break;
      case HotkeyCategory.EffectSlots:
        widgetList = _buildEffectsWidgets();
        title = "Effect Hotkeys";
        break;
      case HotkeyCategory.EffectParameters:
        widgetList = _buildParametersWidgets();
        title = "Parameter Hotkeys";
        break;
      case HotkeyCategory.Drums:
        title = "Drums Hotkeys";
        widgetList = _buildWidgetsRange(
            HotkeyControl.DrumsStartStop, HotkeyControl.DrumsNextStyle);
        break;
      case HotkeyCategory.Looper:
        title = "Looper Hotkeys";
        widgetList = _buildWidgetsRange(
            HotkeyControl.LooperRecord, HotkeyControl.LooperLevel);
        break;
      case HotkeyCategory.JamTracks:
        title = "JamTracks Hotkeys";
        widgetList = _buildWidgetsRange(
            HotkeyControl.JamTracksPlayPause, HotkeyControl.JamTracksABRepeat);
        break;
      case HotkeyCategory.Misc:
        title = "Misc Hotkeys";
        widgetList = _buildWidgetsRange(
            HotkeyControl.ToggleTuner, HotkeyControl.ToggleTuner);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
      ),
      body: ListView(
        children: widgetList,
      ),
    );
  }
}
