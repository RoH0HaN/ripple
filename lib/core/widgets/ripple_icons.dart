import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';

/// One icon of the app: an iOS (SF Symbols style) Cupertino icon.
/// Needs the `cupertino_icons` package in pubspec.yaml.
typedef RippleIconData = IconData;

/// The Ripple icon set, iOS style. The names stay the same everywhere in
/// the app; only what they draw changed.
class RippleIcons {
  RippleIcons._();

  // ---------- Playback ----------
  static const play = CupertinoIcons.play_fill;
  static const pause = CupertinoIcons.pause_fill;
  static const previous = CupertinoIcons.backward_fill;
  static const next = CupertinoIcons.forward_fill;
  static const shuffle = CupertinoIcons.shuffle;
  static const repeat = CupertinoIcons.repeat;
  static const repeatOne = CupertinoIcons.repeat_1;

  // ---------- Your mix, what's new ----------
  static const sparkles = CupertinoIcons.sparkles;
  static const bolt = CupertinoIcons.bolt_fill;
  static const wrench = CupertinoIcons.wrench_fill;

  // ---------- Song ----------
  static const heart = CupertinoIcons.heart;
  static const heartFilled = CupertinoIcons.heart_fill;
  static const more = CupertinoIcons.ellipsis;
  static const lyrics = CupertinoIcons.quote_bubble;
  static const upNext = CupertinoIcons.list_bullet;
  static const sleep = CupertinoIcons.moon_zzz;
  static const equalizer = CupertinoIcons.slider_horizontal_3;
  static const jam = CupertinoIcons.person_3_fill;
  static const wifi = CupertinoIcons.wifi;
  static const qrScan = CupertinoIcons.qrcode_viewfinder;
  static const playlistAdd = CupertinoIcons.text_badge_plus;
  static const album = CupertinoIcons.music_albums;
  static const artist = CupertinoIcons.music_mic;
  static const folder = CupertinoIcons.folder;

  // ---------- Tabs (outline, and the filled look for the selected tab) ----------
  static const library = CupertinoIcons.music_albums;
  static const libraryFilled = CupertinoIcons.music_albums_fill;
  static const together = CupertinoIcons.dot_radiowaves_left_right;
  static const settings = CupertinoIcons.gear_alt;
  static const settingsFilled = CupertinoIcons.gear_alt_fill;

  // ---------- General ----------
  static const search = CupertinoIcons.search;
  static const sort = CupertinoIcons.arrow_up_arrow_down;
  static const back = CupertinoIcons.chevron_back;
  static const chevronDown = CupertinoIcons.chevron_down;
  static const chevronRight = CupertinoIcons.chevron_forward;
  static const close = CupertinoIcons.xmark;
  static const add = CupertinoIcons.plus;
  static const remove = CupertinoIcons.minus_circle;
  static const dragHandle = CupertinoIcons.line_horizontal_3;
  static const refresh = CupertinoIcons.arrow_clockwise;
  static const bell = CupertinoIcons.bell;
  static const share = CupertinoIcons.square_arrow_up;
  static const delete = CupertinoIcons.trash;
  static const check = CupertinoIcons.checkmark_alt;
  static const select = CupertinoIcons.checkmark_circle;
  static const edit = CupertinoIcons.pencil;

  // ---------- Listen Together ----------
  static const link = CupertinoIcons.link;
  static const copy = CupertinoIcons.doc_on_doc;
  static const waiting = CupertinoIcons.hourglass;
  static const syncing = CupertinoIcons.arrow_2_circlepath;
  static const listening = CupertinoIcons.waveform;
  static const error = CupertinoIcons.exclamationmark_circle;
  static const join = CupertinoIcons.arrow_right_circle;
}

/// Drop-in replacement for Icon(). Inside an IconButton or a tab bar it
/// picks up the colour and size from IconTheme, just like Icon.
class RippleIcon extends StatelessWidget {
  const RippleIcon(this.icon, {super.key, this.size, this.color});

  final RippleIconData icon;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Icon(icon, size: size, color: color);
}
