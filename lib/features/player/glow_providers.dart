import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/glow_colors.dart';
import '../../core/widgets/default_cover.dart';
import '../library/artwork_providers.dart';
import '../settings/settings_provider.dart';
import 'player_providers.dart';

/// Glow colours for one song. The key is a record of id + title:
/// records compare by value, so ref.watch(glowColorsProvider((id: 5, title: 'x')))
/// finds the same cached result every time.
final glowColorsProvider =
    FutureProvider.family<List<Color>, ({int id, String title})>((
      ref,
      song,
    ) async {
      final bytes = await ref.watch(artworkProvider(song.id).future);
      if (bytes == null) {
        // No cover: glow in the colours of its default cover.
        return completeGlows(DefaultCover.paletteFor(song.title));
      }
      return extractGlows(bytes);
    });

/// The glows the app should show right now.
final appGlowsProvider = Provider<List<Color>>((ref) {
  final follow = ref.watch(settingsProvider.select((s) => s.followArt));
  if (!follow) return defaultGlows;

  final item = ref.watch(currentItemProvider).value;
  final id = item?.extras?['songId'] as int?;
  if (item == null || id == null) return defaultGlows;

  return ref.watch(glowColorsProvider((id: id, title: item.title))).value ??
      defaultGlows;
});
