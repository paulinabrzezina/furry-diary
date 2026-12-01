abstract final class AppConstants {
  // Firestore collections
  static const String usersCollection = 'users';
  static const String petsCollection = 'pets';
  static const String eventsCollection = 'events';
  static const String weightsCollection = 'weights';
  static const String productsCollection = 'products';
  static const String clinicsCollection = 'clinics';

  // Storage
  static const String petPhotosPath = 'pet_photos';

  // Localization
  static const String defaultLocale = 'pl';

  // Sharing / in-app notifications
  static const String notificationsCollection = 'notifications';
  static const String authLogCollection = 'authLog';

  // App configuration
  static const String configCollection = 'config';
  static const String configAppDoc = 'app';

  // FCM tokens (push notifications) – array on the user document
  static const String fcmTokensField = 'fcmTokens';

  // Cloud Functions region – MUST match setGlobalOptions in functions/index.js
  static const String functionsRegion = 'europe-west1';

  // Notifications
  static const String notificationChannelId = 'furry_diary_channel';
  static const String notificationChannelName = 'FurryDiary';
}
