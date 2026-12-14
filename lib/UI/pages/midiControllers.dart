import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:almighty_amp/UI/pages/hotkeysMainPage.dart';
import 'package:almighty_amp/UI/theme.dart';
import 'package:almighty_amp/UI/widgets/MidiDeviceTile.dart';
import 'package:almighty_amp/bluetooth/bleMidiHandler.dart';
import 'package:almighty_amp/midi/MidiControllerManager.dart';
import 'package:almighty_amp/midi/controllers/MidiController.dart';
import 'package:almighty_amp/midi/midiScanDiagnostics.dart';

import '../../bluetooth/ble_controllers/BLEController.dart';

class MidiControllers extends StatefulWidget {
  const MidiControllers({Key? key}) : super(key: key);

  @override
  State createState() => _MidiControllersState();
}

class _MidiControllersState extends State<MidiControllers> {
  final ctrl = MidiControllerManager();
  final midiHandler = BLEMidiHandler.instance();
  @override
  void initState() {
    super.initState();
    MidiControllerManager().addListener(onControllersUpdate);
    MidiScanDiagnostics().log(
      'UI',
      'Remote Control page opened '
      '(visible devices=${MidiControllerManager().controllers.length})',
    );
  }

  @override
  void dispose() {
    super.dispose();
    MidiControllerManager().removeListener(onControllersUpdate);
  }

  onControllersUpdate() {
    setState(() {});
  }

  _onControllerSettings(MidiController controller) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (context) => HotkeysMainPage(
              controller: controller,
            )));
  }

  void _showScanDiagnostics() {
    final diagnostics = MidiScanDiagnostics();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * 0.7,
          child: AnimatedBuilder(
            animation: diagnostics,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  title: const Text("MIDI/HID scan diagnostics"),
                  subtitle: Text(
                    diagnostics.entries.isEmpty
                        ? "No scan events yet. Press Start Scanning."
                        : "${diagnostics.entries.length} line(s) - newest first\n"
                            "Also printed as [MIDI-SCAN] in the console.",
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.copy_all_outlined),
                        tooltip: "Copy all",
                        onPressed: diagnostics.entries.isEmpty
                            ? null
                            : () {
                                Clipboard.setData(
                                  ClipboardData(text: diagnostics.report),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text("Diagnostics copied"),
                                  ),
                                );
                              },
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: "Clear",
                        onPressed: diagnostics.clear,
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(
                      diagnostics.report.isEmpty
                          ? "Start scanning to collect BLE/USB discovery logs."
                          : diagnostics.report,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("MIDI/HID Remote Control"),
        actions: [
          IconButton(
            icon: const Icon(Icons.bug_report_outlined),
            tooltip: "Scan diagnostics",
            onPressed: _showScanDiagnostics,
          ),
        ],
      ),
      body: StreamBuilder<MidiSetupStatus>(
          stream: midiHandler.status,
          builder: (context, snapshot) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ListTile(
                  title: Text("Available Devices",
                      style: AppThemeConfig.ListTileHeaderStyle),
                  dense: true,
                  trailing: !ctrl.isScanning
                      ? null
                      : const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator.adaptive()),
                ),
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 250),
                    child: ListView.builder(
                      itemBuilder: (context, index) {
                        var dev = ctrl.controllers[index];
                        return MidiControllerTile(
                          controller: dev,
                          onTap: () async {
                            if (!dev.connected) {
                              await dev.connect();
                              setState(() {});
                            } else {
                              _onControllerSettings(dev);
                            }
                          },
                          onSettings: () => _onControllerSettings(dev),
                        );
                      },
                      itemCount: ctrl.controllers.length,
                    ),
                  ),
                ),
                ElevatedButton(
                    onPressed: ctrl.isScanning ? ctrl.stopScan : ctrl.startScan,
                    child: !ctrl.isScanning
                        ? const Text("Start Scanning")
                        : const Text("Stop Scanning")),
                if (midiHandler.bleState == BleState.off)
                  const Text("Enable Bluetooth to discover BLE MIDI devices"),
                const Divider(),
              ],
            );
          }),
    );
  }
}
