import 'package:flutter/foundation.dart';
import 'package:flutter_midi_command/flutter_midi_command.dart';
import 'package:almighty_amp/midi/controllers/MidiController.dart';

class UsbMidiController extends MidiController {
  MidiDevice device;
  @override
  ControllerType get type => ControllerType.MidiUsb;
  UsbMidiController(this.device, super.onHotkeyReceived);

  @override
  String get id => device.id;

  String? _name;

  @override
  String get name {
    if (_name == null) {
      _name = device.name;

      // Some androids are adding #XXX where XXX is a random number to the name
      // of the midi controller. This RegEx strips it from the name
      RegExp regex = RegExp(r'#\d+');
      _name = _name!.replaceAll(regex, '');
    }

    return _name!;
  }

  @override
  bool get connected => device.connected;

  @override
  Future<bool> connect() async {
    try {
      // 1.x completes only once the MIDI path is usable (or throws).
      await MidiCommand().connectToDevice(device);
    } catch (e) {
      debugPrint('USB MIDI connect failed for $id: $e');
      return false;
    }

    onStatus?.call(this, ControllerStatus.Connected);
    return true;
  }

  void checkForDisconnection() async {
    bool found = false;
    var devs = await MidiCommand().devices;
    if (devs != null) {
      for (var d in devs) {
        if (d.name == name && d.id == id) {
          device = d;
          found = true;
        }
      }
    }
    //a shitty hack to work around missing functionality
    if (found == false) device.connected = false;
    if (!device.connected) onStatus?.call(this, ControllerStatus.Disconnected);
  }

  void onDataReceivedLoopback(List<int> data) {
    if (data[0] != 248 && data[0] != 254) onDataReceived?.call(this, data);
  }
}
