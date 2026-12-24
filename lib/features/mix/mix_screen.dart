import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';
import '../library/collection_screen.dart';
import '../library/library_providers.dart';
import '../library/playlist_screen.dart';
import '../library/song_options_sheet.dart';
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

  Future<void> _another() => _run(() async {
    HapticFeedback.lightImpact();
    await ref.read(mixProvider.notifier).another();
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

    return CollectionScreen(
      coverSongId: mix.songs.first.id,
      title: mix.name,
      subtitle: 'Your ${mix.part.label} mix · ${mix.songs.length} songs',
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
          const SizedBox(height: 12),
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
                : 'It changes by itself through the day. Save it to keep it.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}
