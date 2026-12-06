import 'package:flutter/material.dart';

import '../../../popups/alertDialogs.dart';
import '../../../theme.dart';
import '../../../../bluetooth/NuxDeviceControl.dart';
import '../../../../bluetooth/devices/NuxDevice.dart';
import '../../../../midi/MidiControllerManager.dart';
import '../../../../midi/controllers/MidiController.dart';
import '../../../../platform/midi_banks_storage.dart';
import '../../../../platform/presetsStorage.dart';

class MidiBanksPanel extends StatefulWidget {
  const MidiBanksPanel({super.key});

  @override
  State<MidiBanksPanel> createState() => _MidiBanksPanelState();
}

class _MidiBanksPanelState extends State<MidiBanksPanel> {
  NuxDevice get _device => NuxDeviceControl.instance().device;
  MidiBanksStorage get _store => MidiBanksStorage();

  @override
  void initState() {
    super.initState();
    _store.addListener(_refresh);
    NuxDeviceControl.instance().addListener(_refresh);
    PresetsStorage().addListener(_refresh);
  }

  @override
  void dispose() {
    _store.removeListener(_refresh);
    NuxDeviceControl.instance().removeListener(_refresh);
    PresetsStorage().removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  String get _productId => _device.productStringId;
  List<Map<String, dynamic>> get _banks => _store.banksForDevice(_productId);
  Map<String, dynamic>? get _selectedBank =>
      _store.selectedBankForDevice(_productId);

  Widget _deviceIcon(NuxDevice dev, {double size = 28}) {
    final items = dev.productIconLabel.split('|');
    final color = AppColors.textSecondary;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 1.2),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: items
                .map((e) => Text(e,
                    style: TextStyle(color: color, fontSize: 8, height: 1.0)))
                .toList(),
          ),
        ),
      ),
    );
  }

  Future<void> _createBank() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New MIDI bank'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Bank name'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Create')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    _store.createBank(name: name, productId: _productId);
  }

  Future<void> _renameBank(Map<String, dynamic> bank) async {
    final controller =
        TextEditingController(text: bank['name']?.toString() ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename bank'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Bank name'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Save')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    _store.renameBank(bank['id'] as String, name);
  }

  Future<void> _confirmDeleteBank(Map<String, dynamic> bank) async {
    AlertDialogs.showConfirmDialog(context,
        title: 'Delete bank',
        description: 'Delete "${bank['name']}"?',
        cancelButton: 'Cancel',
        confirmButton: 'Delete',
        confirmColor: AppColors.error, onConfirm: (ok) {
      if (ok) _store.deleteBank(bank['id'] as String);
    });
  }

  Future<void> _selectBank(Map<String, dynamic> bank) async {
    _store.selectBankForDevice(_productId, bank['id'] as String);
    final missing = _store.missingPresetsForBank(bank);
    if (missing.isNotEmpty && mounted) {
      final names = missing
          .map((m) => (m['presetName']?.toString().isNotEmpty == true)
              ? m['presetName'].toString()
              : 'Unknown preset')
          .toSet()
          .join(', ');
      AlertDialogs.showInfoDialog(context,
          title: 'Missing presets',
          description:
              'Some presets used by this bank are missing and their buttons will do nothing:\n$names',
          confirmButton: 'OK');
    }
  }

  Future<_CapturedHotkey?> _captureHotkey() async {
    return showDialog<_CapturedHotkey>(
      context: context,
      builder: (context) => const _BankHotkeyCaptureDialog(),
    );
  }

  Future<Map<String, dynamic>?> _pickPreset() async {
    Map<String, dynamic>? selected;
    await showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          contentPadding: EdgeInsets.zero,
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Select preset'),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            height: 520,
            child: _DevicePresetPicker(
              productId: _device.presetClass,
              onTap: (preset) {
                selected = Map<String, dynamic>.from(preset as Map);
                Navigator.pop(context);
              },
            ),
          ),
        );
      },
    );
    return selected;
  }

  Future<void> _addMapping(Map<String, dynamic> bank) async {
    final hk = await _captureHotkey();
    if (hk == null || !mounted) return;
    final preset = await _pickPreset();
    if (preset == null || !mounted) return;
    final presetUuid = preset['uuid']?.toString() ?? '';
    if (presetUuid.isEmpty) return;
    _store.upsertMapping(bank['id'] as String, {
      'controllerId': hk.controllerId,
      'controllerName': hk.controllerName,
      'hotkeyCode': hk.hotkeyCode,
      'hotkeyName': hk.hotkeyName,
      'presetUuid': presetUuid,
      'presetName': preset['name']?.toString() ?? 'Preset',
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedBank;
    final banks = _banks;
    return Column(
      children: [
        CheckboxListTile(
          title: const Text('Use MIDI banks'),
          subtitle: const Text(
              'When enabled, mapped hotkeys use the selected bank instead of the main hotkey settings.'),
          value: _store.enabled,
          onChanged: (v) => _store.setEnabled(v ?? false),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text('Banks for ${_device.productNameShort}',
                    style: Theme.of(context).textTheme.titleSmall),
              ),
              TextButton.icon(
                onPressed: _createBank,
                icon: const Icon(Icons.add),
                label: const Text('New bank'),
              )
            ],
          ),
        ),
        if (banks.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('No banks for this device yet.'),
          )
        else
          Expanded(
            child: ListView(
              children: [
                for (final bank in banks) _buildBankTile(bank, selected),
                if (selected != null) ...[
                  const Divider(),
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('Mappings (${selected['name']})',
                              style: Theme.of(context).textTheme.titleSmall),
                        ),
                        TextButton.icon(
                          onPressed: () => _addMapping(selected),
                          icon: const Icon(Icons.add),
                          label: const Text('Add mapping'),
                        )
                      ],
                    ),
                  ),
                  _buildMappings(selected),
                ]
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildBankTile(
      Map<String, dynamic> bank, Map<String, dynamic>? selected) {
    final isSelected = selected != null && selected['id'] == bank['id'];
    final bankDevice = NuxDeviceControl()
            .getDeviceFromId(bank['productId']?.toString() ?? '') ??
        _device;
    return ListTile(
      leading: _deviceIcon(bankDevice),
      title: Text(bank['name']?.toString() ?? 'Bank'),
      subtitle: Text(bankDevice.productNameShort),
      selected: isSelected,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Rename',
            onPressed: () => _renameBank(bank),
          ),
          IconButton(
            icon: const Icon(Icons.delete, color: Colors.red),
            tooltip: 'Delete',
            onPressed: () => _confirmDeleteBank(bank),
          ),
        ],
      ),
      onTap: () => _selectBank(bank),
    );
  }

  Widget _buildMappings(Map<String, dynamic> bank) {
    final mappings =
        ((bank['mappings'] as List?) ?? []).cast<Map<String, dynamic>>();
    if (mappings.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('No mappings. Add a hotkey mapping for this bank.'),
      );
    }
    return Column(
      children: [
        for (final m in mappings)
          ListTile(
            leading: IconButton(
              icon: const Icon(Icons.delete, color: Colors.red),
              tooltip: 'Delete mapping',
              onPressed: () {
                _store.removeMapping(
                    bank['id'] as String,
                    m['controllerId']?.toString() ?? '',
                    (m['hotkeyCode'] as num?)?.toInt() ?? 0);
              },
            ),
            title: Text(m['hotkeyName']?.toString().isNotEmpty == true
                ? m['hotkeyName'].toString()
                : 'Hotkey'),
            subtitle: Text(
                '${m['controllerName'] ?? ''} → ${m['presetName'] ?? 'Preset'}'),
          )
      ],
    );
  }
}

class _CapturedHotkey {
  final String controllerId;
  final String controllerName;
  final int hotkeyCode;
  final String hotkeyName;
  _CapturedHotkey({
    required this.controllerId,
    required this.controllerName,
    required this.hotkeyCode,
    required this.hotkeyName,
  });
}

/// Capture dialog modeled after the Settings hotkey dialog.
class _BankHotkeyCaptureDialog extends StatefulWidget {
  const _BankHotkeyCaptureDialog();

  @override
  State<_BankHotkeyCaptureDialog> createState() =>
      _BankHotkeyCaptureDialogState();
}

class _BankHotkeyCaptureDialogState extends State<_BankHotkeyCaptureDialog> {
  final TextEditingController _nameCtrl = TextEditingController();
  int? _code;
  String? _controllerId;
  String? _controllerName;

  @override
  void initState() {
    super.initState();
    MidiControllerManager().overrideOnData(_onData);
  }

  void _onData(MidiController ctrl, int code, int? sliderValue, String name) {
    if (!mounted) return;
    setState(() {
      _code = code;
      _controllerId = ctrl.id;
      _controllerName = ctrl.name;
      _nameCtrl.text = name;
    });
  }

  @override
  void dispose() {
    MidiControllerManager().cancelOnDataOverride();
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      autofocus: true,
      onKey: (node, event) {
        if (event.runtimeType.toString() == 'RawKeyDownEvent' &&
            event.logicalKey.keyId != 0x100001005) {
          MidiControllerManager().onHIDData(event);
        }
        return KeyEventResult.skipRemainingHandlers;
      },
      child: AlertDialog(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        title: Row(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            IconButton(
                icon: Icon(
                  Icons.adaptive.arrow_back,
                  color: AppColors.textPrimary,
                ),
                onPressed: () {
                  MidiControllerManager().cancelOnDataOverride();
                  Navigator.of(context).pop();
                }),
            const Text('Set hotkey'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Press the control you wish to map to this bank preset'),
            AbsorbPointer(
              child: TextField(
                controller: _nameCtrl,
                readOnly: true,
                autofocus: false,
                decoration: const InputDecoration(
                  labelText: 'Waiting for MIDI/keyboard input...',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              setState(() {
                _code = null;
                _controllerId = null;
                _controllerName = null;
                _nameCtrl.clear();
              });
            },
            child: const Text('Clear'),
          ),
          TextButton(
            onPressed: () {
              MidiControllerManager().cancelOnDataOverride();
              Navigator.of(context).pop();
            },
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: _code == null
                ? null
                : () {
                    MidiControllerManager().cancelOnDataOverride();
                    Navigator.pop(
                      context,
                      _CapturedHotkey(
                        controllerId: _controllerId ?? '',
                        controllerName: _controllerName ?? '',
                        hotkeyCode: _code!,
                        hotkeyName: _nameCtrl.text,
                      ),
                    );
                  },
            child: Text('OK',
                style: TextStyle(color: Theme.of(context).hintColor)),
          ),
        ],
        actionsAlignment: MainAxisAlignment.spaceBetween,
      ),
    );
  }
}

class _DevicePresetPicker extends StatelessWidget {
  final String productId;
  final void Function(dynamic preset) onTap;
  const _DevicePresetPicker({required this.productId, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final categories = PresetsStorage().presetsData;
    final tiles = <Widget>[];
    for (final cat in categories) {
      final presets = (cat['presets'] as List?) ?? [];
      final matching = presets
          .where((p) => p is Map && p['product_id'] == productId)
          .toList();
      if (matching.isEmpty) continue;
      tiles.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(cat['name']?.toString() ?? '',
            style: Theme.of(context).textTheme.titleSmall),
      ));
      for (final p in matching) {
        final preset = Map<String, dynamic>.from(p as Map);
        tiles.add(ListTile(
          title: Text(preset['name']?.toString() ?? 'Preset'),
          onTap: () => onTap(preset),
        ));
      }
    }
    if (tiles.isEmpty) {
      return const Center(child: Text('No presets for this device.'));
    }
    return ListView(children: tiles);
  }
}
