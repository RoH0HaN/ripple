import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// One icon from the design's icon set: SVG path data on a 24×24 grid.
@immutable
class RippleIconData {
  const RippleIconData(this.path, {this.filled = false});
  final String path;
  final bool filled; // playback icons are solid; everything else is a 2px line

  String get svg => filled
      ? '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">'
            '<path d="$path" fill="#000"/></svg>'
      : '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" '
            'stroke="#000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
            '<path d="$path"/></svg>';
}

/// The Ripple icon set.
/// Circles are drawn as two arcs ("a r r 0 1 0 ..."); rounded corners use arcs too.
class RippleIcons {
  RippleIcons._();

  // ---------- Playback (filled) ----------
  // Play sits slightly right of centre on purpose: a triangle's visual weight
  // is on its flat side, so true-centred looks off in a round button.
  static const play = RippleIconData(
    'M7.5 5.8c0-1 1.1-1.6 2-1.1l9.40 5.80c.9.5.9 1.8 0 2.3L9.5 19.299999999999997c-.9.5-2-.1-2-1.1z',
    filled: true,
  );
  static const pause = RippleIconData(
    'M7.4 4.8h1.4a1.4 1.4 0 0 1 1.4 1.4v11.6a1.4 1.4 0 0 1 -1.4 1.4h-1.4a1.4 1.4 0 0 1 -1.4 -1.4v-11.6a1.4 1.4 0 0 1 1.4 -1.4zM15.2 4.8h1.4a1.4 1.4 0 0 1 1.4 1.4v11.6a1.4 1.4 0 0 1 -1.4 1.4h-1.4a1.4 1.4 0 0 1 -1.4 -1.4v-11.6a1.4 1.4 0 0 1 1.4 -1.4z',
    filled: true,
  );
  static const previous = RippleIconData(
    'M19 6.4c0-1-1.1-1.6-2-1.1L9.50 10.85c-.9.5-.9 1.8 0 2.3L17 18.7c.9.5 2-.1 2-1.1zM6 5h0.4a1.2 1.2 0 0 1 1.2 1.2v11.6a1.2 1.2 0 0 1 -1.2 1.2h-0.4a1.2 1.2 0 0 1 -1.2 -1.2v-11.6a1.2 1.2 0 0 1 1.2 -1.2z',
    filled: true,
  );
  static const next = RippleIconData(
    'M5 6.4c0-1 1.1-1.6 2-1.1l7.50 5.20c.9.5.9 1.8 0 2.3L7 18.7c-.9.5-2-.1-2-1.1zM17.6 5h0.4a1.2 1.2 0 0 1 1.2 1.2v11.6a1.2 1.2 0 0 1 -1.2 1.2h-0.4a1.2 1.2 0 0 1 -1.2 -1.2v-11.6a1.2 1.2 0 0 1 1.2 -1.2z',
    filled: true,
  );
  static const heartFilled = RippleIconData(
    'M12 20.3s-7.4-4.5-9.2-9.1C1.5 7.9 3.4 4.4 6.9 4.4c2.1 0 3.6 1.1 5.1 3c1.5-1.9 3-3 5.1-3 3.5 0 5.4 3.5 4.1 6.8-1.8 4.6-9.2 9.1-9.2 9.1z',
    filled: true,
  );
  static const more = RippleIconData(
    'M3.1 12a1.9 1.9 0 1 0 3.8 0a1.9 1.9 0 1 0 -3.8 0M10.1 12a1.9 1.9 0 1 0 3.8 0a1.9 1.9 0 1 0 -3.8 0M17.1 12a1.9 1.9 0 1 0 3.8 0a1.9 1.9 0 1 0 -3.8 0',
    filled: true,
  );

  // ---------- Line icons (2px stroke) ----------
  static const heart = RippleIconData(
    'M12 20.3s-7.4-4.5-9.2-9.1C1.5 7.9 3.4 4.4 6.9 4.4c2.1 0 3.6 1.1 5.1 3c1.5-1.9 3-3 5.1-3 3.5 0 5.4 3.5 4.1 6.8-1.8 4.6-9.2 9.1-9.2 9.1z',
  );
  static const shuffle = RippleIconData(
    'M16 4h4v4M4 20 20 4M20 16v4h-4M14.5 14.5 20 20M4 4l5 5',
  );
  static const repeat = RippleIconData(
    'M17 2.5 20.5 6 17 9.5M3.5 11V9.5a3.5 3.5 0 0 1 3.5-3.5h13.5M7 21.5 3.5 18 7 14.5M20.5 13v1.5a3.5 3.5 0 0 1-3.5 3.5H3.5',
  );
  static const repeatOne = RippleIconData(
    'M17 2.5 20.5 6 17 9.5M3.5 11V9.5a3.5 3.5 0 0 1 3.5-3.5h13.5M7 21.5 3.5 18 7 14.5M20.5 13v1.5a3.5 3.5 0 0 1-3.5 3.5H3.5M11 10.6l1.3-.9v4.8',
  );
  static const together = RippleIconData(
    'M10.4 12a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0 -3.2 0M8.4 8.4a5.1 5.1 0 0 0 0 7.2M15.6 8.4a5.1 5.1 0 0 1 0 7.2M5.3 5.3a9.5 9.5 0 0 0 0 13.4M18.7 5.3a9.5 9.5 0 0 1 0 13.4',
  );
  static const lyrics = RippleIconData('M4 6.5h16M4 12h12M4 17.5h8');
  static const upNext = RippleIconData(
    'M4 6.5h13M4 12h13M4 17.5h7M15.5 15v5l4.5-2.5z',
  );
  static const library = RippleIconData(
    'M9 17.5V5.5l11-2v12M3.4 17.5a2.8 2.8 0 1 0 5.6 0a2.8 2.8 0 1 0 -5.6 0M14.4 15.5a2.8 2.8 0 1 0 5.6 0a2.8 2.8 0 1 0 -5.6 0',
  );
  static const search = RippleIconData(
    'M4 10.8a6.8 6.8 0 1 0 13.6 0a6.8 6.8 0 1 0 -13.6 0M15.8 15.8 20.5 20.5',
  );
  static const settings = RippleIconData(
    'M10.27 4.80L10.42 2.53 13.58 2.53 13.73 4.80 15.87 5.69 17.58 4.19 19.81 6.42 18.31 8.13 19.20 10.27 21.47 10.42 21.47 13.58 19.20 13.73 18.31 15.87 19.81 17.58 17.58 19.81 15.87 18.31 13.73 19.20 13.58 21.47 10.42 21.47 10.27 19.20 8.13 18.31 6.42 19.81 4.19 17.58 5.69 15.87 4.80 13.73 2.53 13.58 2.53 10.42 4.80 10.27 5.69 8.13 4.19 6.42 6.42 4.19 8.13 5.69zM9 12a3 3 0 1 0 6 0a3 3 0 1 0 -6 0',
  );
  static const back = RippleIconData('M15 5 8 12l7 7');
  static const chevronDown = RippleIconData('M5.5 9 12 15.5 18.5 9');
  static const chevronRight = RippleIconData('M9 5.5 15.5 12 9 18.5');
  static const close = RippleIconData('M6 6l12 12M18 6 6 18');
  static const add = RippleIconData('M12 5v14M5 12h14');
  static const remove = RippleIconData(
    'M3 12a9 9 0 1 0 18 0a9 9 0 1 0 -18 0M8 12h8',
  );
  static const dragHandle = RippleIconData('M5 9.5h14M5 14.5h14');
  static const folder = RippleIconData(
    'M3 7.2A2.2 2.2 0 0 1 5.2 5h3.6l2.2 2.2h7.8A2.2 2.2 0 0 1 21 9.4v7.4a2.2 2.2 0 0 1-2.2 2.2H5.2A2.2 2.2 0 0 1 3 16.8z',
  );
  static const refresh = RippleIconData(
    'M19.5 12A7.5 7.5 0 0 0 6 7.5M4.5 4v4h4M4.5 12A7.5 7.5 0 0 0 18 16.5M19.5 20v-4h-4',
  );
  static const bell = RippleIconData(
    'M6.5 9a5.5 5.5 0 0 1 11 0c0 6 2.5 8 2.5 8H4s2.5-2 2.5-8M10.2 20.5a2 2 0 0 0 3.6 0',
  );
  static const share = RippleIconData(
    'M12 3.5v12M7.5 8 12 3.5 16.5 8M5 13v5.5A2.5 2.5 0 0 0 7.5 21h9a2.5 2.5 0 0 0 2.5-2.5V13',
  );
  static const delete = RippleIconData(
    'M4 6.5h16M9 6.5V4.5h6v2M6.5 6.5l.9 12.6A2 2 0 0 0 9.4 21h5.2a2 2 0 0 0 2-1.9l.9-12.6',
  );
  static const check = RippleIconData('M5 12.5 9.5 17 19 7');
  static const playlistAdd = RippleIconData(
    'M4 6.5h13M4 12h13M4 17.5h7M17.5 15v6M14.5 18h6',
  );
  static const album = RippleIconData(
    'M3 12a9 9 0 1 0 18 0a9 9 0 1 0-18 0M9.5 12a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0-5 0',
  );
  static const artist = RippleIconData(
    'M8 8a4 4 0 1 0 8 0a4 4 0 1 0-8 0M4.5 20.5a7.5 7.5 0 0 1 15 0',
  );
  static const edit = RippleIconData('M4 20h4L19 9l-4-4L4 16v4z');
}

/// Drop-in replacement for Icon(). Inside an IconButton it automatically
/// picks up the button's colour and size (from IconTheme), just like Icon.
class RippleIcon extends StatelessWidget {
  const RippleIcon(this.icon, {super.key, this.size, this.color});

  final RippleIconData icon;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final s = size ?? theme.size ?? 24;
    final col = color ?? theme.color ?? Theme.of(context).colorScheme.onSurface;
    return SvgPicture.string(
      icon.svg,
      width: s,
      height: s,
      // Paint the black SVG in our colour.
      colorFilter: ColorFilter.mode(col, BlendMode.srcIn),
    );
  }
}
