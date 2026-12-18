import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../firebase_options.dart';

const String smartCustomerAlertTopic = 'smart_customer_alerts';

const AndroidNotificationChannel notificationChannel =
    AndroidNotificationChannel(
  smartCustomerAlertTopic,
  'Notifikasi Smart Customer',
  description: 'Notifikasi ketika minimarket mencapai ambang ramai.',
  importance: Importance.max,
);

final FlutterLocalNotificationsPlugin localNotifications =
    FlutterLocalNotificationsPlugin();

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
}

class NotificationService {
  static bool _initialized = false;
  static bool _foregroundListenerRegistered = false;

  /// Push notification tersedia pada Android dan iOS. Web membutuhkan
  /// konfigurasi service worker dan VAPID key tersendiri.
  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Status switch mencerminkan preferensi FCM sekaligus izin OS.
  static Future<bool> getNotificationsEnabled() async {
    if (!isSupported) return false;

    final messaging = FirebaseMessaging.instance;
    if (!messaging.isAutoInitEnabled) return false;

    final settings = await messaging.getNotificationSettings();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  static Future<void> initialize() async {
    if (!isSupported || _initialized) return;

    const initializationSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );

    await localNotifications.initialize(
      settings: initializationSettings,
    );

    if (defaultTargetPlatform == TargetPlatform.android) {
      await localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(notificationChannel);
    }

    final messaging = FirebaseMessaging.instance;

    // iOS normally suppresses foreground banners unless these presentation
    // options are explicitly enabled. Android uses a local notification below.
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
    }

    // Jangan meminta izin lagi bila pengguna sebelumnya sudah mematikan
    // notifikasi dari dalam aplikasi.
    if (messaging.isAutoInitEnabled) {
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      final authorized =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;

      if (authorized) {
        await messaging.setAutoInitEnabled(true);
        await messaging.subscribeToTopic(smartCustomerAlertTopic);
      } else {
        // Simpan status nonaktif agar aplikasi tidak terus meminta izin
        // setiap kali dibuka. Pengguna dapat mengaktifkannya kembali dari Akun.
        await messaging.setAutoInitEnabled(false);
      }
    }

    if (!_foregroundListenerRegistered) {
      FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
        final notification = message.notification;
        if (notification == null) return;

        if (defaultTargetPlatform != TargetPlatform.android) return;

        await localNotifications.show(
          id: notification.hashCode,
          title: notification.title ?? 'Smart Customer',
          body: notification.body ?? '',
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              smartCustomerAlertTopic,
              'Notifikasi Smart Customer',
              channelDescription:
                  'Notifikasi ketika minimarket mencapai ambang ramai.',
              importance: Importance.max,
              priority: Priority.high,
              playSound: true,
            ),
          ),
        );
      });
      _foregroundListenerRegistered = true;
    }

    _initialized = true;
  }

  /// Mengaktifkan atau menonaktifkan notifikasi pada perangkat ini.
  static Future<void> setNotificationsEnabled(bool enabled) async {
    if (!isSupported) {
      throw UnsupportedError(
        'Notifikasi push hanya tersedia pada aplikasi Android dan iOS.',
      );
    }

    final messaging = FirebaseMessaging.instance;

    if (!enabled) {
      await messaging.unsubscribeFromTopic(smartCustomerAlertTopic);
      await messaging.setAutoInitEnabled(false);
      return;
    }

    final settings = await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    final authorized =
        settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;

    if (!authorized) {
      await messaging.setAutoInitEnabled(false);
      throw StateError(
        'Izin notifikasi belum diberikan. Periksa izin notifikasi di pengaturan perangkat.',
      );
    }

    await messaging.setAutoInitEnabled(true);
    await messaging.subscribeToTopic(smartCustomerAlertTopic);
  }
}
