abstract final class AppConstants {
  // Firestore kolekcje
  static const String usersCollection = 'users';
  static const String petsCollection = 'pets';
  static const String eventsCollection = 'events';
  static const String weightsCollection = 'weights';
  static const String productsCollection = 'products';

  // Storage
  static const String petPhotosPath = 'pet_photos';

  // Lokalizacja
  static const String defaultLocale = 'pl';

  // Udostępnianie / powiadomienia in-app
  static const String notificationsCollection = 'notifications';
  static const String authLogCollection = 'authLog';

  // Konfiguracja aplikacji
  static const String configCollection = 'config';
  static const String configAppDoc = 'app';

  // Powiadomienia
  static const String notificationChannelId = 'furry_diary_channel';
  static const String notificationChannelName = 'FurryDiary';
  static const String notificationChannelDesc =
      'Powiadomienia o wizytach i lekach';
}
