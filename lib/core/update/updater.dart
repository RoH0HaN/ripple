import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'update_file.dart';

/// Ripple updates itself from GitHub Releases: every tag like v1.2.0 that
/// GitHub Actions builds becomes a release with the APK attached. The app
/// compares that version with its own and, if newer, downloads the APK and
/// hands it to Android's installer.
const _latestReleaseUrl =
    'https://api.github.com/repos/RoH0HaN/ripple/releases/latest';

/// A release that is newer than this app.
@immutable
class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.apkUrl,
    required this.sizeBytes,
    required this.notes,
    this.sha256,
  });
  final String version; // "1.2.0"
  final String apkUrl;
  final int sizeBytes;
  final String? sha256; // GitHub's checksum of the APK
  final String notes; // release notes (markdown from GitHub)

  String get sizeLabel =>
      '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// This app's version, e.g. "1.0.0".
final appVersionProvider = FutureProvider<String>(
  (ref) async => (await PackageInfo.fromPlatform()).version,
);

/// The newest release if it's newer than this app, else null.
/// `ref.invalidate(updateCheckProvider)` checks again.
final updateCheckProvider = FutureProvider<AppUpdate?>((ref) async {
  final current = await ref.watch(appVersionProvider.future);
  final res = await http
      .get(
        Uri.parse(_latestReleaseUrl),
        headers: const {'Accept': 'application/vnd.github+json'},
      )
      .timeout(const Duration(seconds: 15));
  if (res.statusCode == 404) return null; // no release published yet
  if (res.statusCode != 200) {
    throw Exception('GitHub answered ${res.statusCode}');
  }
  final json = jsonDecode(res.body) as Map<String, dynamic>;
  final version = (json['tag_name'] as String? ?? '').replaceFirst(
    RegExp(r'^v'),
    '',
  );
  if (!isNewer(version, than: current)) return null;

  final assets = (json['assets'] as List? ?? const [])
      .cast<Map<String, dynamic>>();
  final apk = assets
      .where((a) => (a['name'] as String).endsWith('.apk'))
      .firstOrNull;
  if (apk == null) return null; // release still building / no APK attached
  return AppUpdate(
    version: version,
    apkUrl: apk['browser_download_url'] as String,
    sizeBytes: (apk['size'] as num?)?.toInt() ?? 0,
    notes: (json['body'] as String? ?? '').trim(),
    sha256: sha256Of(apk['digest']),
  );
});

/// The checksum in GitHub's "sha256:…", or null.
String? sha256Of(Object? digest) {
  if (digest is! String) return null;
  final found = RegExp(r'^sha256:([0-9a-fA-F]{64})$').firstMatch(digest);
  return found?.group(1);
}

/// "1.10.0" is newer than "1.9.3". Anything after "-" or "+" is ignored.
bool isNewer(String candidate, {required String than}) {
  List<int> parts(String v) => v
      .split(RegExp(r'[-+]'))
      .first
      .split('.')
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  final a = parts(candidate), b = parts(than);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// The lines of the release notes worth showing: they're made from commit
/// messages, so the ones about the project itself are left out.
List<String> updateHighlights(String notes) {
  final inside = RegExp(
    r'^(readme|docs?|ci|worker|build|chore|test|refactor)\b.*?:',
    caseSensitive: false,
  );
  final lines = <String>[];
  for (final raw in notes.split('\n')) {
    final bullet = RegExp(r'^\s*[-*•]\s+(.+)$').firstMatch(raw);
    if (bullet == null) continue; // headings, links, empty lines
    final line = bullet[1]!.replaceAll(RegExp(r'[*`]'), '').trim();
    if (line.isEmpty || inside.hasMatch(line) || lines.contains(line)) {
      continue;
    }
    lines.add(line);
  }
  // One release message that lists things ("New look, A-Z library, faster
  // dialogs"): each gets its own line.
  if (lines.length == 1 && !lines.first.contains(':')) {
    final parts = lines.first
        .split(RegExp(r',\s+(?:and\s+)?'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length >= 3) {
      return [
        for (final p in parts.take(6)) p[0].toUpperCase() + p.substring(1),
      ];
    }
  }
  return lines.take(6).toList();
}

/// Whether the update screen may open by itself for [version]. After
/// "Later" ([postponed] = "version|when"), it waits a day; a newer version
/// is news again.
bool mayOfferUpdate(String version, String? postponed, DateTime now) {
  final parts = postponed?.split('|');
  if (parts == null || parts.length != 2 || parts[0] != version) return true;
  final at = int.tryParse(parts[1]);
  if (at == null) return true;
  final since = now.difference(DateTime.fromMillisecondsSinceEpoch(at));
  return since.isNegative || since >= const Duration(days: 1);
}

// ---------------- Downloading and installing ----------------

/// [ready]: downloaded, but not installed yet. Android's installer was
/// closed, or Ripple was. Installing needs no download any more.
enum UpdatePhase { idle, downloading, installing, ready, failed }

@immutable
class UpdateProgress {
  const UpdateProgress(this.phase, {this.fraction = 0, this.error});
  final UpdatePhase phase;
  final double fraction; // 0..1 while downloading
  final String? error;

  /// Nothing has arrived yet: finding the server can take a while.
  bool get starting => phase == UpdatePhase.downloading && fraction < 0.01;

  /// Downloading, or in Android's installer.
  bool get busy =>
      phase == UpdatePhase.downloading || phase == UpdatePhase.installing;
}

final updaterProvider = NotifierProvider<Updater, UpdateProgress>(Updater.new);

class Updater extends Notifier<UpdateProgress> {
  StreamSubscription<OtaEvent>? _sub;
  Timer? _backCheck;

  @override
  UpdateProgress build() {
    // Back in Ripple while "installing" = the installer was closed. (An
    // update that does install closes Ripple.)
    final lifecycle = AppLifecycleListener(
      onResume: () => _checkInstaller(const Duration(milliseconds: 800)),
    );
    ref.onDispose(() {
      _sub?.cancel();
      _backCheck?.cancel();
      lifecycle.dispose();
    });
    return const UpdateProgress(UpdatePhase.idle);
  }

  /// GitHub answered: [update] is the newest version, or null if this is it.
  /// Deletes what earlier updates left behind, and sees whether this one was
  /// downloaded before.
  Future<void> look(AppUpdate? update) async {
    if (state.busy) return;
    await UpdateFile.tidy(keep: update);
    final here = update != null && await UpdateFile.ready(update, check: false);
    if (!ref.mounted) return;
    if (state.phase == UpdatePhase.idle || state.phase == UpdatePhase.ready) {
      state = UpdateProgress(here ? UpdatePhase.ready : UpdatePhase.idle);
    }
  }

  /// Opens Android's installer, after downloading the APK (with progress) if
  /// it isn't here yet. The first time, Android asks to allow "Install
  /// unknown apps" for Ripple.
  Future<void> install(AppUpdate update) async {
    if (state.busy) return;
    _backCheck?.cancel();
    _sub?.cancel();
    state = UpdateProgress(
      state.phase == UpdatePhase.ready
          ? UpdatePhase.installing
          : UpdatePhase.downloading,
    );
    if (await UpdateFile.ready(update)) {
      if (!ref.mounted) return;
      debugPrint('Update: ${update.version} is downloaded already');
      state = const UpdateProgress(UpdatePhase.installing);
      if (await UpdateFile.open(update)) {
        // In case the installer never shows up.
        if (ref.mounted) _checkInstaller(const Duration(seconds: 10));
        return;
      }
    }
    if (ref.mounted) _download(update);
  }

  void _download(AppUpdate update) {
    state = const UpdateProgress(UpdatePhase.downloading);
    try {
      _sub = OtaUpdate()
          .execute(
            update.apkUrl,
            destinationFilename: UpdateFile.nameOf(update),
          )
          .listen((e) {
            switch (e.status) {
              case OtaStatus.DOWNLOADING:
                final pct = double.tryParse(e.value ?? '') ?? 0;
                state = UpdateProgress(
                  UpdatePhase.downloading,
                  fraction: (pct / 100).clamp(0, 1),
                );
              case OtaStatus.INSTALLING:
              case OtaStatus.INSTALLATION_DONE:
                state = const UpdateProgress(UpdatePhase.installing);
                // In case the installer never shows up.
                _checkInstaller(const Duration(seconds: 10));
              case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
                _fail('Allow Ripple to install apps, then try again.');
              case OtaStatus.DOWNLOAD_ERROR:
                _fail('Download failed. Check your internet.');
              default:
                _fail('Couldn\'t install the update (${e.status.name}).');
            }
          }, onError: (Object e) => _fail('Couldn\'t install the update.'));
    } catch (e) {
      _fail('Couldn\'t install the update.');
    }
  }

  /// Soon after, still installing and still on Ripple's own screen? Then
  /// there's no installer open: let the button work again.
  void _checkInstaller(Duration after) {
    if (state.phase != UpdatePhase.installing) return;
    _backCheck?.cancel();
    _backCheck = Timer(after, () {
      if (state.phase != UpdatePhase.installing ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      _sub?.cancel();
      state = const UpdateProgress(UpdatePhase.ready);
    });
  }

  void _fail(String message) {
    debugPrint('Update: $message');
    state = UpdateProgress(UpdatePhase.failed, error: message);
  }
}
