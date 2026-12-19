import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';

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
  });
  final String version; // "1.2.0"
  final String apkUrl;
  final int sizeBytes;
  final String notes; // release notes (markdown from GitHub)

  String get sizeLabel => '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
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

  final assets = (json['assets'] as List? ?? const []).cast<Map<String, dynamic>>();
  final apk = assets.where((a) => (a['name'] as String).endsWith('.apk')).firstOrNull;
  if (apk == null) return null; // release still building / no APK attached
  return AppUpdate(
    version: version,
    apkUrl: apk['browser_download_url'] as String,
    sizeBytes: (apk['size'] as num?)?.toInt() ?? 0,
    notes: (json['body'] as String? ?? '').trim(),
  );
});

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

// ---------------- Downloading and installing ----------------

enum UpdatePhase { idle, downloading, installing, failed }

@immutable
class UpdateProgress {
  const UpdateProgress(this.phase, {this.fraction = 0, this.error});
  final UpdatePhase phase;
  final double fraction; // 0..1 while downloading
  final String? error;
}

final updaterProvider = NotifierProvider<Updater, UpdateProgress>(Updater.new);

class Updater extends Notifier<UpdateProgress> {
  StreamSubscription<OtaEvent>? _sub;

  @override
  UpdateProgress build() {
    ref.onDispose(() => _sub?.cancel());
    return const UpdateProgress(UpdatePhase.idle);
  }

  /// Downloads the APK (with progress), then opens Android's installer.
  /// The first time, Android asks to allow "Install unknown apps" for Ripple.
  void install(AppUpdate update) {
    if (state.phase == UpdatePhase.downloading) return;
    state = const UpdateProgress(UpdatePhase.downloading);
    _sub?.cancel();
    try {
      _sub = OtaUpdate()
          .execute(
            update.apkUrl,
            destinationFilename: 'ripple-${update.version}.apk',
          )
          .listen(
            (e) {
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
                case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
                  _fail('Allow Ripple to install apps, then try again.');
                case OtaStatus.DOWNLOAD_ERROR:
                  _fail('Download failed. Check your internet.');
                default:
                  _fail('Couldn\'t install the update (${e.status.name}).');
              }
            },
            onError: (Object e) => _fail('Couldn\'t install the update.'),
          );
    } catch (e) {
      _fail('Couldn\'t install the update.');
    }
  }

  void _fail(String message) {
    debugPrint('Update: $message');
    state = UpdateProgress(UpdatePhase.failed, error: message);
  }
}
