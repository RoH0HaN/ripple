import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/ripple_theme.dart';
import 'features/home/home_shell.dart';
import 'features/library/library_providers.dart';
import 'features/settings/settings_provider.dart';
import 'features/welcome/welcome_screen.dart';

class RippleApp extends ConsumerWidget {
  const RippleApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return MaterialApp(
      title: 'Ripple',
      debugShowCheckedModeBanner: false,
      theme: RippleTheme.light(settings.accent),
      darkTheme: RippleTheme.dark(settings.accent),
      themeMode: settings.themeMode,
      // iOS-style scrolling everywhere: lists bounce at the ends instead of
      // Android's stretch effect, which bent the glass cards out of shape.
      scrollBehavior: const _RippleScrollBehavior(),
      home: const _StartGate(),
    );
  }
}

class _RippleScrollBehavior extends MaterialScrollBehavior {
  const _RippleScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child; // no stretch / glow: the bounce is the feedback
}

/// Shows Welcome until music access is granted, then the app.
class _StartGate extends ConsumerWidget {
  const _StartGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(mediaAccessProvider);
    return access.when(
      loading: () => const Scaffold(body: SizedBox.shrink()),
      error: (_, _) => const WelcomeScreen(),
      data: (a) =>
          a == MediaAccess.granted ? const HomeShell() : const WelcomeScreen(),
    );
  }
}
