import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/format.dart';
import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/surfaces.dart';
import '../library/collection_screen.dart';
import '../library/library_providers.dart';
import '../library/playlist_screen.dart';
import '../library/song_options_sheet.dart';
import 'mix_logic.dart';
import 'mix_providers.dart';
import 'mix_widgets.dart';

/// Your mix: like a playlist page, but it changes through the day until you
/// save it as a real playlist.
class MixScreen extends ConsumerStatefulWidget {
  const MixScreen({super.key});

  static Route<void> route() =>
      CupertinoPageRoute(builder: (_) => const MixScreen());

  @override
  ConsumerState<MixScreen> createState() => _MixScreenState();
}

class _MixScreenState extends ConsumerState<MixScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    _busy = true;
    try {
      await job();
    } catch (e) {
      debugPrint('Mix: $e');
      if (mounted) {
        showToast(context, 'That didn\'t work', icon: RippleIcons.error);
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _save(String name) => _run(() async {
    HapticFeedback.mediumImpact();
    final id = await ref.read(mixProvider.notifier).save();
    if (id == null || !mounted) return;
    showToast(context, 'Saved "$name" to your playlists');
  });

  Future<void> _another([MixKind? kind]) => _run(() async {
    if (kind == null) HapticFeedback.lightImpact();
    final made = await ref.read(mixProvider.notifier).another(kind);
    if (made || !mounted) return;
    showToast(context, switch (kind) {
      MixKind.missed => 'You haven\'t been away from any songs long enough',
      MixKind.fresh => 'You already know nearly everything here',
      _ => 'There are too few songs for that one yet',
    }, icon: RippleIcons.sparkles);
  });

  void _menu() => showActionSheet(
    context,
    title: 'Your mix',
    message: 'Made on this phone, from what you play here',
    actions: [
      sheetAction(RippleIcons.refresh, 'Start over', () async {
        final ok = await confirm(
          context,
          title: 'Forget your listening habits?',
          message:
              'Ripple starts getting to know you from the beginning. Your '
              'favourites and saved playlists stay.',
          action: 'Forget',
        );
        if (!ok || !mounted) return;
        final notifier = ref.read(mixProvider.notifier);
        Navigator.of(context).pop();
        await notifier.startOver();
      }, destructive: true),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final mix = ref.watch(mixProvider).value;
    if (mix == null) return const Scaffold(); // closing after "Start over"
    final c = context.colors;

    // Saved, and that playlist is still there?
    final id = mix.playlistId;
    final saved =
        id != null &&
        (ref.watch(playlistsProvider).value ?? const []).any((p) => p.id == id);

    final about = switch (mix.kind) {
      MixKind.now => 'Your ${mix.part.label} mix',
      MixKind.loved => 'The songs you love most',
      MixKind.missed => 'Loved, but not heard in a while',
      MixKind.fresh => 'Songs you\'ve never really played',
    };

    return CollectionScreen(
      coverSongId: mix.songs.first.id,
      title: mix.name,
      subtitle: '$about · ${songCount(mix.songs.length)}',
      songs: mix.songs,
      cover: (size) =>
          MixCover(name: mix.name, songs: mix.songs, size: size, radius: 28),
      topAction: GlassTapButton(
        onTap: _menu,
        width: 44,
        height: 44,
        semanticLabel: 'More',
        child: Center(
          child: RippleIcon(RippleIcons.more, size: 20, color: c.textPrimary),
        ),
      ),
      below: Column(
        children: [
          const SizedBox(height: 14),
          // Which mix? Tapping the one you're on makes no change.
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final kind in MixKind.values)
                // (A chip fills its row unless it's told not to.)
                IntrinsicWidth(
                  child: FilterChipPill(
                    label: kind.label,
                    selected: kind == mix.kind,
                    onTap: () {
                      if (kind != mix.kind) _another(kind);
                    },
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: CollectionPill(
                  icon: saved ? RippleIcons.check : RippleIcons.playlistAdd,
                  label: saved ? 'Saved' : 'Save',
                  onTap: saved
                      ? () =>
                            Navigator.of(context).push(PlaylistScreen.route(id))
                      : () => _save(mix.name),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: CollectionPill(
                  icon: RippleIcons.sparkles,
                  label: 'New mix',
                  onTap: _another,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            saved
                ? 'It\'s in your playlists now. Tap Saved to open it, where '
                      'you can rename it.'
                : [
                    // What's in it, when it's made of several things.
                    if (mix.counts.length > 1) '${mixRecipe(mix.counts)}.',
                    'It changes by itself through the day. Save it to keep it.',
                  ].join(' '),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}
