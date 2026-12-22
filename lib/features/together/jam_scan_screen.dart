import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/widgets/glass.dart';
import '../../core/widgets/ripple_icons.dart';

/// What a Jam QR code holds: "ripple-jam:K7P3QX".
const kJamQrPrefix = 'ripple-jam:';

/// The 6-letter code in a scanned QR, or null if it isn't a Jam code.
String? jamCodeFromQr(String? raw) {
  if (raw == null) return null;
  var s = raw.trim();
  if (s.toLowerCase().startsWith(kJamQrPrefix)) {
    s = s.substring(kJamQrPrefix.length);
  }
  s = s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  return s.length == 6 ? s : null;
}

/// Camera view that returns the Jam code it finds (Navigator.pop(code)).
class JamScanScreen extends StatefulWidget {
  const JamScanScreen({super.key});

  static Route<String> route() => CupertinoPageRoute<String>(
    builder: (_) => const JamScanScreen(),
    fullscreenDialog: true,
  );

  @override
  State<JamScanScreen> createState() => _JamScanScreenState();
}

class _JamScanScreenState extends State<JamScanScreen> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _done = false;
  String? _hint;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final code = jamCodeFromQr(b.rawValue);
      if (code != null) {
        _done = true;
        HapticFeedback.mediumImpact();
        Navigator.of(context).pop(code);
        return;
      }
    }
    if (_hint == null) setState(() => _hint = 'That\'s not a Jam code');
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    const window = 250.0;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          // Darken everything outside the scan window.
          ColorFiltered(
            colorFilter: const ColorFilter.mode(
              Color(0x99000000),
              BlendMode.srcOut,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                const DecoratedBox(
                  decoration: BoxDecoration(color: Colors.black),
                ),
                Center(
                  child: Container(
                    width: window,
                    height: window,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(32),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Center(
            child: Container(
              width: window,
              height: window,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(32),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.9),
                  width: 3,
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: MediaQuery.sizeOf(context).height / 2 + window / 2 + 24,
            child: Text(
              _hint ?? 'Point at the QR on the host\'s phone.\nNo camera? Go back and type the code.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Positioned(
            top: top + 10,
            left: 16,
            child: GlassTapButton(
              width: 44,
              height: 44,
              semanticLabel: 'Close',
              onTap: () => Navigator.of(context).pop(),
              child: const Center(
                child: RippleIcon(
                  RippleIcons.close,
                  size: 20,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
