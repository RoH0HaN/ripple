import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'features/player/audio_handler.dart';
import 'features/player/player_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Start the background audio service before the UI.
  final handler = await AudioService.init(
    builder: RippleAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.rohandebnath.ripple.channel.audio',
      androidNotificationChannelName: 'Music playback',
      // Stay in the foreground while paused, so Android 12+ can't block resuming.
      androidStopForegroundOnPause: false,
    ),
  );

  runApp(
    ProviderScope(
      overrides: [audioHandlerProvider.overrideWithValue(handler)],
      child: const RippleApp(),
    ),
  );
}
