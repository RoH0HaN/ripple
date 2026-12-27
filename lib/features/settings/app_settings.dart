import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import '../library/data/song.dart' show SongSort;

/// The accent colours, around the colour wheel. Each has a shade for dark mode
/// and a deeper one for light mode, so it's readable on both. Saved by name:
/// never rename one.
enum AccentChoice {
  lavender('Lavender', Color(0xFFB9A8FF), Color(0xFF6B5BEF)),
  blue('Blue', Color(0xFF7896FF), Color(0xFF2B55D9)),
  sky('Sky', Color(0xFF7CC4FF), Color(0xFF1F78C8)),
  aqua('Aqua', Color(0xFF6FE0F5), Color(0xFF0B87A3)),
  mint('Mint', Color(0xFF7FE7D6), Color(0xFF0E9E8A)),
  leaf('Leaf', Color(0xFF8EE59A), Color(0xFF2E8B45)),
  lime('Lime', Color(0xFFC8EC7A), Color(0xFF64851A)),
  honey('Honey', Color(0xFFFFD76B), Color(0xFFA87400)),
  peach('Peach', Color(0xFFFFB38A), Color(0xFFD9652B)),
  coral('Coral', Color(0xFFFF8A85), Color(0xFFC93A3A)),
  rose('Rose', Color(0xFFFF8FB8), Color(0xFFD6336C)),
  orchid('Orchid', Color(0xFFE9A0FF), Color(0xFFA53CC4));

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
    this.songSort = SongSort.title,
  });

  final ThemeMode themeMode;
  final AccentChoice accent;
  final bool hideShortAudio;
  final bool followArt; // glows follow the current song's cover

  /// Listen Together may use the relay when a direct connection is blocked
  /// (Premium). Off = direct connections only.
  final bool longDistance;

  /// The order of the Songs tab.
  final SongSort songSort;

  AppSettings copyWith({
    ThemeMode? themeMode,
    AccentChoice? accent,
    bool? hideShortAudio,
    bool? followArt,
    bool? longDistance,
    SongSort? songSort,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      accent: accent ?? this.accent,
      hideShortAudio: hideShortAudio ?? this.hideShortAudio,
      followArt: followArt ?? this.followArt,
      longDistance: longDistance ?? this.longDistance,
      songSort: songSort ?? this.songSort,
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
      songSort: byName(
        SongSort.values,
        await db.readValue('settings.songSort'),
        SongSort.title,
      ),
    );
  }
}
