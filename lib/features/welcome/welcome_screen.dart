import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/ripple_logo.dart';
import '../library/library_providers.dart';

class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  // When the user comes back from Android Settings, check the permission again.
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () => ref.invalidate(mediaAccessProvider),
  );

  @override
  void initState() {
    super.initState();
    _lifecycle; // starts listening
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final access = ref.watch(mediaAccessProvider).value;
    final blocked = access == MediaAccess.permanentlyDenied;

    return Scaffold(
      body: GlowBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 56, 24, 24),
            child: Column(
              children: [
                const RippleLogo(size: 140),
                const SizedBox(height: 34),
                Text('Ripple', style: t.headlineLarge?.copyWith(fontSize: 40)),
                const SizedBox(height: 12),
                Text(
                  'Your music, played beautifully — and shared with the one you love, wherever they are.',
                  textAlign: TextAlign.center,
                  style: t.bodyLarge?.copyWith(
                    color: c.textSecondary,
                    fontSize: 17,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 34),
                // Design: one glass card, two rows (music files · notifications).
                Glass(
                  radius: 24,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Column(
                    children: [
                      _PermissionRow(
                        icon: RippleIcons.library,
                        title: 'Your music files',
                        subtitle: blocked
                            ? 'Turn on "Music and audio" for Ripple in Settings'
                            : 'To find the songs on this phone',
                      ),
                      Container(
                        height: 1,
                        color: c.textPrimary.withValues(alpha: 0.12),
                      ),
                      const _PermissionRow(
                        icon: RippleIcons.bell,
                        title: 'Notifications',
                        subtitle: 'For controls on your lock screen',
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: c.solid,
                      foregroundColor: c.onSolid,
                      shape: const StadiumBorder(),
                      textStyle: t.titleMedium,
                    ),
                    onPressed: () => blocked
                        ? openAppSettings()
                        : ref.read(mediaAccessProvider.notifier).request(),
                    child: Text(blocked ? 'Open settings' : 'Allow access'),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Your songs stay on your phone. They only leave it when you play them in a room.',
                  textAlign: TextAlign.center,
                  style: t.bodyMedium?.copyWith(color: c.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });
  final RippleIconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.textPrimary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: RippleIcon(icon, color: c.textPrimary, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    color: c.textPrimary.withValues(alpha: 0.72),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
