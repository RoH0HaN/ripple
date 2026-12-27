import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassTabBarAccessoryPlacement, GlassTabBarAccessoryPlacementScope;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../together/together_pill.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/surfaces.dart';
import '../library/song_pick.dart';
import 'now_playing_screen.dart';
import 'player_providers.dart';
import '../together/jam_providers.dart';

/// Floating glass pill: cover, title, play/pause.
///
/// With [accessory] it lives on the tab bar (iOS 26 style): a full row
/// above the bar, and a compact pill next to the tab circle when the bar
/// shrinks on scroll. It animates between the two by itself.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key, this.accessory = false});
  final bool accessory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(currentItemProvider).value;
    if (item == null) return const SizedBox.shrink(); // nothing played yet

    final c = context.colors;
    final handler = ref.read(audioHandlerProvider);
    final playing = ref.watch(
      playbackStateProvider.select((s) => s.value?.playing ?? false),
    );
    // Beside the minimized tab bar there's only room for the essentials.
    final inline =
        accessory &&
        GlassTabBarAccessoryPlacementScope.of(context) ==
            GlassTabBarAccessoryPlacement.inline;
    final height = accessory ? 54.0 : 64.0;
    final art = inline ? 32.0 : (accessory ? 38.0 : 44.0);

    // In someone else's Jam the host runs the music: buttons are off.
    // (Except Play, when the music was stopped on this phone only.)
    final stopped = ref.watch(stoppedHereProvider);
    final locked = ref.watch(jamControlsLockedProvider) != null && !stopped;
    Widget control(IconData icon, VoidCallback onTap, {double size = 22}) =>
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: locked
              ? null
              : () {
                  HapticFeedback.lightImpact();
                  onTap();
                },
          child: SizedBox(
            width: 40,
            height: 44,
            child: Center(
              // The icon pops when it changes (play ⇄ pause).
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (child, a) => ScaleTransition(
                  scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                  child: child,
                ),
                child: Icon(
                  icon,
                  key: ValueKey(icon),
                  size: size,
                  color: c.textPrimary.withValues(alpha: locked ? 0.3 : 1),
                ),
              ),
            ),
          ),
        );

    // Frosted glass pill that squishes under your finger, then opens
    // Now Playing. The buttons inside just play/pause or skip.
    return LayoutBuilder(
      builder: (context, box) => GlassTapButton(
        strong: true,
        radius: height / 2,
        width: box.maxWidth,
        height: height,
        onTap: () => Navigator.of(context).push(NowPlayingScreen.route()),
        child: Padding(
          padding: EdgeInsets.only(left: inline ? 8 : 9, right: 6),
          child: Row(
            children: [
              // Cover, with your partner's photo on its corner while you're
              // listening together.
              Stack(
                clipBehavior: Clip.none,
                children: [
                  ArtworkImage(
                    songId: item.extras?['songId'] as int?,
                    fileUri: item.artUri,
                    seed: item.title,
                    size: art,
                    radius: art / 2,
                  ),
                  Positioned(
                    right: -4,
                    bottom: -4,
                    child: PartnerBadge(size: inline ? 14 : 18),
                  ),
                ],
              ),
              SizedBox(width: inline ? 8 : 11),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: inline ? 13 : 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (!inline) ...[
                      const SizedBox(height: 1),
                      Text(
                        item.artist ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: c.textPrimary.withValues(alpha: 0.72),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              control(
                playing ? RippleIcons.pause : RippleIcons.play,
                playing ? handler.pause : handler.play,
                size: inline ? 20 : 24,
              ),
              if (!inline) control(RippleIcons.next, handler.skipToNext),
            ],
          ),
        ),
      ),
    );
  }
}

/// Puts the mini-player at the bottom of a pushed screen (album, playlist…),
/// with the design's fade behind it.
class WithMiniPlayer extends StatelessWidget {
  const WithMiniPlayer({
    super.key,
    required this.child,
    required this.pick,
    required this.panel,
  });
  final Widget child;

  /// While you're selecting songs, [panel] takes the mini-player's place.
  final SongPick pick;
  final Widget panel;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Stack(
      children: [
        Positioned.fill(child: child),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: EdgeFade.top(height: MediaQuery.paddingOf(context).top + 8),
        ),
        const Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: EdgeFade.bottom(height: 150),
        ),
        Positioned(
          left: 14,
          right: 14,
          bottom: bottom + 16,
          child: PickAway(pick: pick, child: const MiniPlayer()),
        ),
        Positioned(left: 14, right: 14, bottom: bottom + 16, child: panel),
      ],
    );
  }
}
