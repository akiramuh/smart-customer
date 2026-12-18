import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mengelola pilihan tampilan aplikasi dan menyimpannya secara lokal.
class AppThemeController extends ChangeNotifier {
  AppThemeController._();

  static final AppThemeController instance = AppThemeController._();

  static const String _storageKey = 'app_theme_mode';

  // Lazy initialization lets screens and widget tests read the current theme
  // without requiring the SharedPreferences platform plugin to be initialized.
  late final SharedPreferencesAsync _preferences = SharedPreferencesAsync();

  ThemeMode _themeMode = ThemeMode.system;

  ThemeMode get themeMode => _themeMode;

  String get themeModeLabel => labelFor(_themeMode);

  static String labelFor(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => 'Terang',
      ThemeMode.dark => 'Gelap',
      ThemeMode.system => 'Otomatis',
    };
  }

  static String descriptionFor(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => 'Menggunakan tampilan terang setiap saat.',
      ThemeMode.dark => 'Menggunakan tampilan gelap setiap saat.',
      ThemeMode.system => 'Mengikuti pengaturan tampilan perangkat.',
    };
  }

  static IconData iconFor(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => Icons.light_mode_outlined,
      ThemeMode.dark => Icons.dark_mode_outlined,
      ThemeMode.system => Icons.brightness_auto_rounded,
    };
  }

  Future<void> load() async {
    try {
      final storedMode = await _preferences.getString(_storageKey);
      _themeMode = switch (storedMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
    } catch (error) {
      // Jika penyimpanan lokal tidak tersedia, gunakan mode otomatis.
      debugPrint('Gagal memuat preferensi tema: $error');
      _themeMode = ThemeMode.system;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;

    final previousMode = _themeMode;
    _themeMode = mode;
    notifyListeners();

    try {
      final storedMode = switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };
      await _preferences.setString(_storageKey, storedMode);
    } catch (error) {
      _themeMode = previousMode;
      notifyListeners();
      debugPrint('Gagal menyimpan preferensi tema: $error');
      rethrow;
    }
  }
}
