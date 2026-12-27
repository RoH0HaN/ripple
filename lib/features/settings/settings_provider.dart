import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../library/data/song.dart' show SongSort;
import 'app_settings.dart';

/// Settings loaded in main.dart before the first frame, so the app
/// opens straight in your theme (no flash of the default one).
final initialSettingsProvider = Provider<AppSettings>(
  (ref) => const AppSettings(),
);

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => ref.read(initialSettingsProvider);

  AppDatabase get _db => ref.read(databaseProvider);

  void setThemeMode(ThemeMode mode) {
    state = state.copyWith(themeMode: mode);
    _db.writeValue('settings.theme', mode.name);
  }

  void setAccent(AccentChoice accent) {
    state = state.copyWith(accent: accent);
    _db.writeValue('settings.accent', accent.name);
  }

  void setHideShortAudio(bool hide) {
    state = state.copyWith(hideShortAudio: hide);
    _db.writeValue('settings.hideShort', '$hide');
  }

  void setFollowArt(bool follow) {
    state = state.copyWith(followArt: follow);
    _db.writeValue('settings.followArt', '$follow');
  }

  void setLongDistance(bool on) {
    state = state.copyWith(longDistance: on);
    _db.writeValue('settings.longDistance', '$on');
  }

  void setSongSort(SongSort sort) {
    state = state.copyWith(songSort: sort);
    _db.writeValue('settings.songSort', sort.name);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
