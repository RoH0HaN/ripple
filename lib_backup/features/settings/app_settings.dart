import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';

/// The 4 accent colours from the design. Each has a dark- and a light-mode shade.
enum AccentChoice {
  lavender('Lavender', Color(0xFFB9A8FF), Color(0xFF6B5BEF)),
  mint('Mint', Color(0xFF7FE7D6), Color(0xFF0E9E8A)),
  peach('Peach', Color(0xFFFFB38A), Color(0xFFD9652B)),
  rose('Rose', Color(0xFFFF8FB8), Color(0xFFD6336C));

  const AccentChoice(this.label, this.dark, this.light);
  final String label;
  final Color dark;
  final Color light;
}

@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.accent = AccentChoice.lavender,
    this.hideShortAudio = true,
    this.followArt = true,
    this.longDistance = false,
  });

  final ThemeMode themeMode;
  final AccentChoice accent;
  final bool hideShortAudio;
  final bool followArt; // glows follow the current song's cover

  /// Listen Together may use the relay when a direct connection is blocked
  /// (Premium). Off = direct connections only.
  final bool longDistance;

  AppSettings copyWith({
    ThemeMode? themeMode,
    AccentChoice? accent,
    bool? hideShortAudio,
    bool? followArt,
    bool? longDistance,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      accent: accent ?? this.accent,
      hideShortAudio: hideShortAudio ?? this.hideShortAudio,
      followArt: followArt ?? this.followArt,
      longDistance: longDistance ?? this.longDistance,
    );
  }

  /// Read saved settings (falls back to defaults for anything not saved yet).
  static Future<AppSettings> load(AppDatabase db) async {
    T byName<T extends Enum>(List<T> values, String? name, T fallback) =>
        values.firstWhere((v) => v.name == name, orElse: () => fallback);

    return AppSettings(
      themeMode: byName(
        ThemeMode.values,
        await db.readValue('settings.theme'),
        ThemeMode.system,
      ),
      accent: byName(
        AccentChoice.values,
        await db.readValue('settings.accent'),
        AccentChoice.lavender,
      ),
      hideShortAudio: await db.readValue('settings.hideShort') != 'false',
      followArt: await db.readValue('settings.followArt') != 'false',
      longDistance: await db.readValue('settings.longDistance') == 'true',
    );
  }
}
