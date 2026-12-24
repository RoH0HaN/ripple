import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:audio_service/audio_service.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'app.dart';
import 'core/notifications/invite_notifications.dart';
import 'core/push/push.dart';
import 'core/utils/frame_log.dart';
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

  // Crash reports: any crash on any phone shows up in the Firebase console
  // (Crashlytics), with the line of code. Off while debugging on your laptop.
  await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(
    !kDebugMode,
  );
  FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
  PlatformDispatcher.instance.onError = (error, stack) {
    FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    return true;
  };

  // Listen Together invites by push, even when Ripple is closed.
  Push.init();
  // Liquid glass: shaders load when first used (it skips the eager
  // pre-warm on Android on purpose, so start-up isn't slowed down).
  await LiquidGlassWidgets.initialize();
  await InviteNotifications.init();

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

  FrameLog.start(); // only with --dart-define=FRAMES=true

  runApp(
    LiquidGlassWidgets.wrap(
      // Follow our own Light / Dark / System setting, not just the phone's.
      brightnessResolver: Theme.maybeBrightnessOf,
      // adaptiveQuality is OFF on purpose. It benchmarks the phone at every
      // launch and, on a slow debug build (or a warm phone while recording),
      // quietly drops to plain frosted glass, which is why the liquid look
      // came and went. Premium glass is now always on.
      child: ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          audioHandlerProvider.overrideWithValue(handler),
          initialSettingsProvider.overrideWithValue(settings),
        ],
        child: const RippleApp(),
      ),
    ),
  );

  // Get the glass lens (tab bar, theme switch) ready in the background, or
  // the first touch freezes while its shaders are prepared. A little after
  // the start, so it doesn't hold up the first screen and its covers.
  Timer(const Duration(seconds: 3), () {
    unawaited(
      LiquidGlassWidgets.initialize(
        enablePerformanceMonitor: false,
        warmUpMode: GlassWarmUpMode.always,
      ).catchError((Object e) => debugPrint('Glass warm-up failed: $e')),
    );
  });
}
