import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'auth/auth_gate.dart';
import 'firebase_options.dart';
import 'screens/main_navigation.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // FCM and local notifications are initialized only on Android.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    FirebaseMessaging.onBackgroundMessage(
      firebaseMessagingBackgroundHandler,
    );

    try {
      await NotificationService.initialize();
    } catch (error, stackTrace) {
      debugPrint('Inisialisasi notifikasi Android gagal: $error');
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
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Smart Customer',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1565C0),
        ),
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
      ),
      routes: {
        '/': (_) => _protected(const MainNavigation()),
      },
      initialRoute: '/',
    );
  }
}
