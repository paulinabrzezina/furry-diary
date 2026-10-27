import 'package:device_calendar/device_calendar.dart' as dc;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

/// A calendar on the device the user can write to (a Google account's
/// calendar is synced to Google Calendar by Android).
@immutable
class DeviceCalendar {
  const DeviceCalendar({
    required this.id,
    required this.name,
    this.accountName,
  });

  final String id;
  final String name;

  /// The account the calendar belongs to, e.g. an e-mail address.
  final String? accountName;
}

/// An event as stored in a device calendar.
@immutable
class DeviceCalendarEvent {
  const DeviceCalendarEvent({
    this.id,
    required this.title,
    required this.description,
    required this.start,
    required this.end,
  });

  /// Null for an event that hasn't been created yet.
  final String? id;
  final String title;
  final String description;
  final DateTime start;
  final DateTime end;
}

/// The device calendar (Android CalendarContract) – an interface, so the
/// sync logic is unit-testable without the plugin.
abstract class CalendarGateway {
  Future<bool> hasPermission();

  /// Asks for calendar access; true when granted.
  Future<bool> requestPermission();

  /// Calendars the app may add events to.
  Future<List<DeviceCalendar>> writableCalendars();

  /// Events of [calendarId] that overlap [from]–[to].
  Future<List<DeviceCalendarEvent>> events(
      String calendarId, DateTime from, DateTime to);

  /// Creates the event (null [DeviceCalendarEvent.id]) or updates it.
  Future<void> save(String calendarId, DeviceCalendarEvent event);

  Future<void> delete(String calendarId, String eventId);
}

/// [CalendarGateway] backed by the `device_calendar` plugin.
class PluginCalendarGateway implements CalendarGateway {
  PluginCalendarGateway([dc.DeviceCalendarPlugin? plugin])
      : _plugin = plugin ?? dc.DeviceCalendarPlugin();

  final dc.DeviceCalendarPlugin _plugin;

  /// Unwraps a plugin result – it reports failures as data, not exceptions.
  T _value<T>(dc.Result<T>? result, String action) {
    if (result == null || !result.isSuccess || result.data == null) {
      final errors = result?.errors
          .map((e) => '${e.errorCode}: ${e.errorMessage}')
          .join(', ');
      throw StateError('Calendar $action failed: $errors');
    }
    return result.data as T;
  }

  @override
  Future<bool> hasPermission() async =>
      _value(await _plugin.hasPermissions(), 'permission check');

  @override
  Future<bool> requestPermission() async =>
      _value(await _plugin.requestPermissions(), 'permission request');

  @override
  Future<List<DeviceCalendar>> writableCalendars() async {
    final calendars = _value(await _plugin.retrieveCalendars(), 'listing');
    return [
      for (final c in calendars)
        if (c.isReadOnly != true && c.id != null)
          DeviceCalendar(
            id: c.id!,
            name: c.name ?? '',
            accountName: c.accountName,
          ),
    ];
  }

  @override
  Future<List<DeviceCalendarEvent>> events(
      String calendarId, DateTime from, DateTime to) async {
    final events = _value(
      await _plugin.retrieveEvents(
        calendarId,
        dc.RetrieveEventsParams(startDate: from, endDate: to),
      ),
      'reading',
    );
    return [
      for (final e in events)
        if (e.eventId != null && e.start != null && e.end != null)
          DeviceCalendarEvent(
            id: e.eventId,
            title: e.title ?? '',
            description: e.description ?? '',
            start: e.start!.toLocal(),
            end: e.end!.toLocal(),
          ),
    ];
  }

  @override
  Future<void> save(String calendarId, DeviceCalendarEvent event) async {
    // Absolute instants – the calendar app shows them in the local zone.
    _value(
      await _plugin.createOrUpdateEvent(dc.Event(
        calendarId,
        eventId: event.id,
        title: event.title,
        description: event.description,
        start: tz.TZDateTime.from(event.start, tz.UTC),
        end: tz.TZDateTime.from(event.end, tz.UTC),
      )),
      'saving',
    );
  }

  @override
  Future<void> delete(String calendarId, String eventId) async {
    _value(await _plugin.deleteEvent(calendarId, eventId), 'deleting');
  }
}

final calendarGatewayProvider =
    Provider<CalendarGateway>((ref) => PluginCalendarGateway());
