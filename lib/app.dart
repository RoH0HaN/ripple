import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/ripple_theme.dart';
import 'core/theme/theme_mode_provider.dart';
import 'features/dev/theme_preview_screen.dart';

class RippleApp extends ConsumerWidget {
  const RippleApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // ref.watch = rebuild this widget whenever the theme mode changes.
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      title: 'Ripple',
      debugShowCheckedModeBanner: false,
      theme: RippleTheme.light(),
      darkTheme: RippleTheme.dark(),
      themeMode: themeMode,
      home: const ThemePreviewScreen(),
    );
  }
}