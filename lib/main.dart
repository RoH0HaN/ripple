import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';

import 'app.dart';
import 'core/database/app_database.dart';
import 'core/database/database_provider.dart';
import 'features/player/audio_handler.dart';
import 'features/player/player_providers.dart';
import 'features/settings/app_settings.dart';
import 'features/settings/settings_provider.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  final db = AppDatabase();
  final settings = await AppSettings.load(db);

  final handler = await AudioService.init(
    builder: () => RippleAudioHandler(db),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.rohandebnath.ripple.channel.audio',
      androidNotificationChannelName: 'Music playback',
      androidStopForegroundOnPause: false,
      androidNotificationIcon: 'drawable/ic_stat_ripple', // ← new
    ),
  );

  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        audioHandlerProvider.overrideWithValue(handler),
        initialSettingsProvider.overrideWithValue(settings),
      ],
      child: const RippleApp(),
    ),
  );
}
