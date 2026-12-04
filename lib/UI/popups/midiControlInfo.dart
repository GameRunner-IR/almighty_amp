// (c) 2020-2021 Dian Iliev (Tuntorius)
// This code is licensed under MIT license (see LICENSE.md for details)

import 'package:flutter/material.dart';
import 'package:almighty_amp/bluetooth/devices/effects/Processor.dart';

import '../../bluetooth/devices/effects/MidiControllerHandles.dart';
import '../theme.dart';

class MidiControlInfoDialog {
  Widget buildDialog(BuildContext context,
      {required List<Processor> effects,
      required ControllerHandleId handleId}) {
    return AlertDialog(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      title: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          IconButton(
              icon: Icon(
                Icons.adaptive.arrow_back,
                color: AppColors.textPrimary,
              ),
              onPressed: () => Navigator.of(context).pop()),
          const Text('Control Info'),
        ],
      ),
      content: Container(
        height: 400,
        width: 300,
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.outline),
        ),
        child: ListView.builder(
          itemBuilder: (context, index) {
            String paramName = "N/A";
            for (var param in effects[index].parameters) {
              if (param.midiControllerHandle != null &&
                  param.midiControllerHandle!.id == handleId) {
                paramName = param.name;
              }
            }

            return ListTile(
              title: Text(effects[index].name),
              trailing: Text(paramName),
            );
          },
          itemCount: effects.length,
        ),
      ),
    );
  }
}
