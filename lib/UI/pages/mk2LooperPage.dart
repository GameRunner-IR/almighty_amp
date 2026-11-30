import 'dart:async';

import 'package:flutter/material.dart';

import '../../bluetooth/NuxDeviceControl.dart';
import '../../bluetooth/devices/NuxDevice.dart';
import '../../bluetooth/devices/NuxMighty20Mk2.dart';
import '../../bluetooth/devices/features/looper.dart';
import '../../bluetooth/devices/features/mk2Looper.dart';
import '../widgets/common/modeControlRegular.dart';
import '../widgets/thickSlider.dart';

/// Dedicated Looper page shared by Mighty 20/40/60 MKII.
///
/// Only local NR/AR and level state is displayed. The amplifier's Looper
/// notifications have no established state meaning, so no transport state is
/// inferred from them.
class MightyMk2LooperPage extends StatefulWidget {
  const MightyMk2LooperPage({super.key});

  @override
  State<MightyMk2LooperPage> createState() => _MightyMk2LooperPageState();
}

class _MightyMk2LooperPageState extends State<MightyMk2LooperPage> {
  late final NuxDeviceControl _deviceControl;
  Mk2LooperController? _looper;
  StreamSubscription<LooperData>? _subscription;
  String? _boundDeviceId;

  int _level = 50;
  int _recordMode = 0;

  @override
  void initState() {
    super.initState();
    _deviceControl = NuxDeviceControl.instance();
    _bindDevice(_deviceControl.device,
        notify: false, resetLocalState: false);
    _deviceControl.addListener(_onDeviceChanged);
  }

  @override
  void dispose() {
    _deviceControl.removeListener(_onDeviceChanged);
    _subscription?.cancel();
    super.dispose();
  }

  void _onDeviceChanged() {
    if (_deviceIdFor(_deviceControl.device) == _boundDeviceId) return;
    _bindDevice(_deviceControl.device);
  }

  String? _deviceIdFor(NuxDevice device) =>
      device is NuxMighty20Mk2 ? device.productStringId : null;

  /// Rebinds to the current MKII model's controller.
  ///
  /// The newly bound controller is reset to local defaults before the new
  /// stream subscription is created, so neither the page nor the controller
  /// carries a previous model's local values. The old subscription is always
  /// cancelled first to avoid duplicate listeners.
  void _bindDevice(NuxDevice device,
      {bool notify = true, bool resetLocalState = true}) {
    final nextDevice = device is NuxMighty20Mk2 ? device : null;
    final nextDeviceId = nextDevice?.productStringId;
    if (nextDeviceId == _boundDeviceId) return;

    _subscription?.cancel();
    _subscription = null;

    _looper = nextDevice?.mk2Looper;
    if (resetLocalState) _looper?.resetLocalState();
    _boundDeviceId = nextDeviceId;
    _level = _looper?.level ?? 50;
    _recordMode = _looper?.recordMode ?? 0;

    final looper = _looper;
    if (looper != null) {
      _subscription = looper.stateStream.listen(_onLooperState);
    }

    if (notify && mounted) setState(() {});
  }

  void _onLooperState(LooperData data) {
    if (!mounted) return;
    setState(() {
      _level = data.loopLevel.round().clamp(0, 100);
      _recordMode = data.loopRecordMode;
    });
  }

  void _setRecordMode(bool auto) {
    final looper = _looper;
    if (looper == null) return;
    looper.setRecordMode(auto);
    setState(() => _recordMode = auto ? 1 : 0);
  }

  Widget _commandButton({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback? onPressed,
  }) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: ElevatedButton.icon(
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label),
          style: ElevatedButton.styleFrom(
            backgroundColor: color,
            foregroundColor: Colors.white,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final connected = NuxDeviceControl.instance().isConnected;
    final looper = _looper;

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            "Looper",
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 16),
          ListTile(
            enabled: connected,
            title: const Text("Recording Mode"),
            trailing: ModeControlRegular(
              options: const ["NR", "AR"],
              selected: _recordMode,
              onSelected: connected && looper != null
                  ? (index) => _setRecordMode(index == 1)
                  : null,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _commandButton(
                label: "REC",
                icon: Icons.fiber_manual_record,
                color: Colors.red,
                onPressed: connected && looper != null ? looper.record : null,
              ),
              _commandButton(
                label: "STOP",
                icon: Icons.stop,
                color: Colors.amber.shade700,
                onPressed: connected && looper != null ? looper.stop : null,
              ),
              _commandButton(
                label: "CLEAR",
                icon: Icons.clear,
                color: Colors.amber.shade700,
                onPressed: connected && looper != null ? looper.clear : null,
              ),
              _commandButton(
                label: "UNDO",
                icon: Icons.undo,
                color: Colors.blue,
                onPressed: connected && looper != null ? looper.undo : null,
              ),
            ],
          ),
          const SizedBox(height: 24),
          ThickSlider(
            enabled: connected,
            min: 0,
            max: 100,
            activeColor: Colors.blue,
            label: "Looper Level",
            value: _level.toDouble(),
            skipEmitting: Mk2LooperController.levelSkipEmitting,
            labelFormatter: (value) => value.round().toString(),
            onChanged: (value, skip) {
              final newLevel = value.round().clamp(0, 100);
              setState(() => _level = newLevel);
              if (!skip) looper?.setLevel(newLevel);
            },
            onDragEnd: (value) =>
                looper?.setLevel(value.round().clamp(0, 100)),
          ),
        ],
      ),
    );
  }
}
