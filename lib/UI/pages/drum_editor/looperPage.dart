import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:almighty_amp/UI/widgets/thickSlider.dart';

import '../../../bluetooth/NuxDeviceControl.dart';
import '../../../bluetooth/devices/features/looper.dart';
import '../../../modules/tempo_trainer.dart';
import '../../widgets/circular_button.dart';
import '../../widgets/common/modeControlRegular.dart';
import '../../theme.dart';

class LooperControl extends StatefulWidget {
  final VoidCallback onStateChanged;
  final bool smallControls;
  const LooperControl(
      {super.key, required this.onStateChanged, required this.smallControls});

  @override
  State<LooperControl> createState() => _LooperControlState();
}

class _LooperControlState extends State<LooperControl> {
  static const fontSize = TextStyle(fontSize: 18);
  late Looper _looper;
  late LooperData _data = LooperData();
  Timer? _blinkTimer;
  StreamSubscription? _subscription;
  bool _blinkOn = true;

  @override
  void initState() {
    super.initState();
    _looper = NuxDeviceControl().device as Looper;
    _subscription = _looper.getLooperDataStream().listen(_onData);
    _looper.requestLooperSettings();

    _blinkTimer = Timer.periodic(const Duration(milliseconds: 400), _onBlink);
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _blinkTimer?.cancel();
    super.dispose();
  }

  void _onData(LooperData data) {
    _data = data;
    widget.onStateChanged();
    setState(() {});
  }

  void _onBlink(timer) {
    _blinkOn = !_blinkOn;
    setState(() {});
  }

  IconData getRecordButtonIcon() {
    switch (_data.loopState) {
      case 0:
      case 1:
        return Icons.fiber_manual_record;
      case 2:
      case 4:
        return Icons.play_arrow;
      case 3:
        return Icons.fiber_smart_record;
      case 9:
        return Icons.pause;
      default:
        return Icons.fiber_manual_record;
    }
  }

  Color _getRecordButtonColor() {
    if (!_blinkOn && _data.loopState > 0 && _data.loopState < 4) {
      return AppColors.textDisabled;
    }
    switch (_data.loopState) {
      case 0:
      case 1:
        return AppColors.error;
      case 2:
      case 4:
        return AppColors.success;
      case 3:
        return AppColors.warning;
      case 9:
        return AppColors.success;
      default:
        return AppColors.error;
    }
  }

  IconData getUndoButtonIcon() {
    if (_data.loopUndoState == 2) return Icons.redo;
    return Icons.undo;
  }

  Color _getUndoButtonColor() {
    if (_data.loopUndoState == 2) return Colors.purple[700]!;
    return AppColors.accent;
  }

  bool getStopEnabled() {
    switch (_data.loopState) {
      case 2:
      case 3:
        return true;
      default:
        return false;
    }
  }

  bool getClearEnabled() {
    if (_data.loopState > 0 && _data.loopState < 5) return true;
    return false;
  }

  bool getUndoEnabled() {
    return _data.loopUndoState > 0;
  }

  @override
  Widget build(BuildContext context) {
    var looper = (NuxDeviceControl().device as Looper);
    var connected = NuxDeviceControl().isConnected;

    return Column(children: [
      const SizedBox(
        height: 8,
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12.0),
        child: LayoutBuilder(
          builder: (content, constraints) {
            double width = constraints.maxWidth;
            double size = min((width - 28 * 4) / 8, 20);
            return Row(
                mainAxisSize: MainAxisSize.max,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  CircularButton(
                      icon: getRecordButtonIcon(),
                      iconPadding: size,
                      backgroundColor: _getRecordButtonColor(),
                      onPressed: connected
                          ? () {
                              if (TempoTrainer.instance().enable == true) {
                                TempoTrainer.instance().enable = false;
                              }
                              looper.looperRecordPlay();
                            }
                          : null),
                  CircularButton(
                      icon: Icons.stop,
                      iconPadding: size,
                      backgroundColor: AppColors.warning,
                      onPressed: getStopEnabled() ? looper.looperStop : null),
                  CircularButton(
                      icon: Icons.clear,
                      iconPadding: size,
                      backgroundColor: AppColors.warning,
                      onPressed: getClearEnabled() ? looper.looperClear : null),
                  CircularButton(
                      iconPadding: size,
                      icon: getUndoButtonIcon(),
                      backgroundColor: _getUndoButtonColor(),
                      onPressed:
                          getUndoEnabled() ? looper.looperUndoRedo : null),
                ]);
          },
        ),
      ),
      const SizedBox(height: 8),
      ListTile(
        enabled: connected,
        title: const Text("Recording", style: fontSize),
        trailing: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 40),
          child: ModeControlRegular(
            options: const ["Normal", "Auto"],
            textStyle: fontSize,
            selected: looper.loopRecordMode,
            onSelected: connected
                ? (index) {
                    looper.looperNrAr(index == 1);
                    setState(() {});
                  }
                : null,
          ),
        ),
      ),
      const SizedBox(
        height: 8,
      ),
      ThickSlider(
        enabled: connected,
        min: 0,
        max: 100,
        maxHeight: widget.smallControls ? 40 : null,
        activeColor: AppColors.accent,
        label: "Looper Level",
        value: looper.loopLevel.toDouble(),
        labelFormatter: (val) => val.toInt().toString(),
        onChanged: (value, skip) {
          looper.looperLevel(value.toInt());
          setState(() {});
        },
        onDragEnd: (value) {
          looper.looperLevel(value.toInt());
          setState(() {});
        },
      )
    ]);
  }
}
