import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// The app's one time picker: a 24-hour wheel in a bottom sheet. Every time
/// field uses it (the event form, "done earlier", correcting the completion
/// time) – the Material clock dialog looked and worked differently.
/// Returns null when cancelled.
Future<TimeOfDay?> showWheelTimePicker(
    BuildContext context, TimeOfDay initial) async {
  TimeOfDay result = initial;
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    builder: (ctx) {
      final labels = MaterialLocalizations.of(ctx);
      return SafeArea(
        child: SizedBox(
          height: 260,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(labels.cancelButtonLabel),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(labels.okButtonLabel),
                  ),
                ],
              ),
              Expanded(
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.time,
                  use24hFormat: true,
                  initialDateTime:
                      DateTime(2000, 1, 1, initial.hour, initial.minute),
                  onDateTimeChanged: (dt) {
                    result = TimeOfDay(hour: dt.hour, minute: dt.minute);
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  return confirmed == true ? result : null;
}
