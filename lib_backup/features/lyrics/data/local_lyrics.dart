import 'dart:io';
import 'dart:isolate';

import 'lrc_parser.dart';
import 'lyrics.dart';
import 'ttml_parser.dart';

/// Looks next to the audio file for lyrics:
///   /Music/suno-na.opus → /Music/suno-na.ttml, then /Music/suno-na.lrc
Future<Lyrics?> loadLocalLyrics(String audioPath) async {
  if (audioPath.isEmpty) return null;
  final base = audioPath.replaceAll(RegExp(r'\.[^./]+$'), '');

  try {
    final ttml = File('$base.ttml');
    if (await ttml.exists()) {
      final text = await ttml.readAsString();
      // Parse in a background isolate so big files never stutter the UI
      final parsed = await Isolate.run(() => parseTtml(text));
      if (parsed != null) return parsed;
    }

    final lrc = File('$base.lrc');
    if (await lrc.exists()) {
      final text = await lrc.readAsString();
      return await Isolate.run(() => parseLrc(text));
    }
  } catch (_) {
    // No permission, unreadable file, bad encoding… → just "no local lyrics"
  }
  return null;
}
