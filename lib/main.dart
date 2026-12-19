import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'auth/auth_gate.dart';
import 'firebase_options.dart';
import 'screens/main_navigation.dart';
import 'services/app_theme_controller.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await AppThemeController.instance.load();

  // Firebase is currently configured only for Android and Web.
  // Show a clear message on targets that still need Firebase app registration.
  final firebasePlatformConfigured = kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android;
  if (!firebasePlatformConfigured) {
    runApp(const _UnsupportedFirebasePlatformApp());
    return;
  }

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // FCM is enabled on native mobile platforms. Web push has a separate
  // service-worker/VAPID setup and is intentionally not enabled here.
  final supportsMobilePush = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  if (supportsMobilePush) {
    FirebaseMessaging.onBackgroundMessage(
      firebaseMessagingBackgroundHandler,
    );

    try {
      await NotificationService.initialize();
    } catch (error, stackTrace) {
      debugPrint('Inisialisasi notifikasi mobile gagal: $error');
      debugPrintStack(stackTrace: stackTrace);
      // Smart Customer tetap dapat dibuka meskipun notifikasi gagal dimulai.
    }
  }

  runApp(const SmartCustomerApp());
}

class SmartCustomerApp extends StatelessWidget {
  const SmartCustomerApp({super.key});

  Widget _protected(Widget child) => AuthGate(child: child);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppThemeController.instance,
      builder: (context, _) {
        final lightScheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFF1565C0),
          brightness: Brightness.light,
        );
        final darkScheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFF1565C0),
          brightness: Brightness.dark,
        ).copyWith(
          surface: const Color(0xFF182230),
          onSurface: const Color(0xFFF2F4F7),
          onSurfaceVariant: const Color(0xFFB8C1D1),
          primaryContainer: const Color(0xFF19345C),
          onPrimaryContainer: const Color(0xFFD6E4FF),
          outlineVariant: const Color(0xFF344054),
        );

        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Smart Customer',
          themeMode: AppThemeController.instance.themeMode,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: lightScheme,
            scaffoldBackgroundColor: const Color(0xFFF5F7FB),
            appBarTheme: AppBarTheme(
              backgroundColor: const Color(0xFFF5F7FB),
              foregroundColor: lightScheme.onSurface,
              elevation: 0,
              scrolledUnderElevation: 0,
            ),
            dividerTheme: const DividerThemeData(
              color: Color(0xFFEEF1F5),
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: darkScheme,
            scaffoldBackgroundColor: const Color(0xFF101828),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFF101828),
              foregroundColor: Color(0xFFF2F4F7),
              elevation: 0,
              scrolledUnderElevation: 0,
            ),
            dividerTheme: const DividerThemeData(
              color: Color(0xFF344054),
            ),
          ),
          routes: {
            '/': (_) => _protected(const MainNavigation()),
          },
          initialRoute: '/',
        );
      },
    );
  }
}


class _UnsupportedFirebasePlatformApp extends StatelessWidget {
  const _UnsupportedFirebasePlatformApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Smart Customer',
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.phonelink_erase_outlined, size: 48),
                  const SizedBox(height: 18),
                  Text(
                    'Platform belum dikonfigurasi',
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Firebase Smart Customer saat ini dikonfigurasi untuk Android dan Web. Untuk menjalankan aplikasi di iOS atau desktop, daftarkan aplikasi Firebase pada platform tersebut melalui FlutterFire CLI dan lengkapi konfigurasi native-nya.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
