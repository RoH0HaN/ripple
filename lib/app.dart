import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/ripple_theme.dart';
import 'core/theme/theme_mode_provider.dart';
import 'features/library/library_providers.dart';
import 'features/library/library_screen.dart';
import 'features/welcome/welcome_screen.dart';

class RippleApp extends ConsumerWidget {
  const RippleApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'Ripple',
      debugShowCheckedModeBanner: false,
      theme: RippleTheme.light(),
      darkTheme: RippleTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      home: const _StartGate(),
    );
  }
}

/// Shows Welcome until music access is granted, then the Library.
class _StartGate extends ConsumerWidget {
  const _StartGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(mediaAccessProvider);
    return access.when(
      loading: () => const Scaffold(body: SizedBox.shrink()),
      error: (_, _) => const WelcomeScreen(),
      data: (a) => a == MediaAccess.granted
          ? const LibraryScreen()
          : const WelcomeScreen(),
    );
  }
}
