import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The current time, refreshed at every full minute (and on app resume, see
/// `app.dart`). Providers that split events into overdue / upcoming watch it
/// – reading `DateTime.now()` once left those lists stale while the app
/// stayed open (a 10:00 event still "upcoming" at 15:00).
final clockProvider = Provider<DateTime>((ref) {
  final now = DateTime.now();
  final timer = Timer(
      Duration(seconds: 60 - now.second, milliseconds: -now.millisecond),
      ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return now;
});
