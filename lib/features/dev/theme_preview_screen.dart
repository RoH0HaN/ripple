import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/theme/theme_mode_provider.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';

class ThemePreviewScreen extends ConsumerWidget {
  const ThemePreviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final mode = ref.watch(themeModeProvider);

    return Scaffold(
      body: GlowBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              Text('Ripple', style: t.headlineLarge),
              const SizedBox(height: 4),
              Text('Milestone 0 · theme check',
                  style: t.bodyMedium?.copyWith(color: c.textSecondary)),
              const SizedBox(height: 22),

              // A glass card, like "Now playing"
              Glass(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('PLAYING FROM',
                        style: t.labelSmall?.copyWith(color: c.textSecondary)),
                    const SizedBox(height: 6),
                    Text('Slow Tide', style: t.headlineSmall),
                    const SizedBox(height: 2),
                    Text('Kavya & The Hours',
                        style: t.bodyLarge?.copyWith(color: c.textSecondary)),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Solid button + glass button
              Row(
                children: [
                  Expanded(child: _SolidButton(label: 'Play', onTap: () {})),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Glass(
                      radius: 25,
                      child: SizedBox(
                        height: 50,
                        child: Center(child: Text('Shuffle', style: t.titleMedium)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 26),

              // Theme switch: System / Light / Dark
              Text('THEME', style: t.labelSmall?.copyWith(color: c.textSecondary)),
              const SizedBox(height: 8),
              Glass(
                radius: 20,
                padding: const EdgeInsets.all(4),
                child: Row(
                  children: [
                    for (final m in ThemeMode.values)
                      Expanded(
                        child: _ThemeChip(
                          label: m.name[0].toUpperCase() + m.name.substring(1),
                          selected: m == mode,
                          onTap: () =>
                              ref.read(themeModeProvider.notifier).set(m),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 26),

              // Colour check
              Text('COLOURS', style: t.labelSmall?.copyWith(color: c.textSecondary)),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final col in [c.accent, c.success, c.danger, RippleColors.glowPeach, RippleColors.glowTeal])
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: CircleAvatar(radius: 16, backgroundColor: col),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SolidButton extends StatelessWidget {
  const _SolidButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.solid,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: SizedBox(
          height: 50,
          child: Center(
            child: Text(label,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: c.onSolid)),
          ),
        ),
      ),
    );
  }
}

class _ThemeChip extends StatelessWidget {
  const _ThemeChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? c.solid : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
                color: selected ? c.onSolid : c.textPrimary,
              ),
        ),
      ),
    );
  }
}