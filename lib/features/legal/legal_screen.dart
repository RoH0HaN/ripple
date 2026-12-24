import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/glow_background.dart';
import '../../core/widgets/ripple_icons.dart';
import '../../core/widgets/surfaces.dart';
import '../player/glow_providers.dart';
import 'legal_texts.dart';

enum LegalDoc { privacy, terms }

/// Privacy Policy or Terms of Service, inside the app.
/// The text comes from PRIVACY.md / TERMS.md (see legal_texts.dart).
class LegalScreen extends ConsumerWidget {
  const LegalScreen(this.doc, {super.key});
  final LegalDoc doc;

  static Route<void> route(LegalDoc doc) =>
      CupertinoPageRoute(builder: (_) => LegalScreen(doc));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final title = doc == LegalDoc.privacy
        ? 'Privacy Policy'
        : 'Terms of Service';
    final text = doc == LegalDoc.privacy
        ? privacyPolicyText
        : termsOfServiceText;

    return Scaffold(
      body: GlowBackground(
        glows: ref.watch(appGlowsProvider),
        child: Stack(
          children: [
            ListView(
              primary: false,
              padding: EdgeInsets.fromLTRB(24, top + 72, 24, bottom + 40),
              children: [
                Text(title, style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 8),
                ..._MarkdownLite.parse(context, text),
              ],
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: EdgeFade.top(height: top + 64),
            ),
            Positioned(
              top: top + 10,
              left: 16,
              child: GlassTapButton(
                width: 44,
                height: 44,
                semanticLabel: 'Back',
                onTap: () => Navigator.of(context).pop(),
                child: const Center(
                  child: RippleIcon(RippleIcons.back, size: 22),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Just enough Markdown for our legal pages: "## " headings, "- " bullets,
/// paragraphs, and **bold**. The "# " title line is skipped (the screen
/// shows its own title).
class _MarkdownLite {
  static List<Widget> parse(BuildContext context, String md) {
    final c = context.colors;
    final body = TextStyle(
      fontSize: 15,
      height: 1.5,
      color: c.textPrimary.withValues(alpha: 0.86),
    );
    final heading = TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w700,
      height: 1.3,
      color: c.textPrimary,
    );
    final out = <Widget>[];
    final para = <String>[];

    void flush() {
      if (para.isEmpty) return;
      out.add(
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text.rich(_inline(para.join(' '), body)),
        ),
      );
      para.clear();
    }

    for (final raw in md.split('\n')) {
      final line = raw.trimRight();
      if (line.startsWith('# ')) continue;
      if (line.isEmpty) {
        flush();
      } else if (line.startsWith('## ')) {
        flush();
        out.add(
          Padding(
            padding: const EdgeInsets.only(top: 26),
            child: Text(line.substring(3), style: heading),
          ),
        );
      } else if (line.startsWith('- ')) {
        flush();
        out.add(
          Padding(
            padding: const EdgeInsets.only(top: 8, left: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 9, right: 10),
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: c.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(child: Text.rich(_inline(line.substring(2), body))),
              ],
            ),
          ),
        );
      } else {
        para.add(line);
      }
    }
    flush();
    return out;
  }

  /// "**bold** text" → spans.
  static TextSpan _inline(String s, TextStyle style) {
    final parts = s.split('**');
    return TextSpan(
      style: style,
      children: [
        for (var i = 0; i < parts.length; i++)
          TextSpan(
            text: parts[i],
            style: i.isOdd
                ? const TextStyle(fontWeight: FontWeight.w700)
                : null,
          ),
      ],
    );
  }
}

/// "By continuing, you agree to the Terms of Service and Privacy Policy."
/// Both titles open the full text. Shown under "Continue with Google".
class LegalConsent extends StatelessWidget {
  const LegalConsent({super.key, this.align = WrapAlignment.center});
  final WrapAlignment align;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final plain = TextStyle(fontSize: 12, height: 1.5, color: c.textSecondary);
    final link = plain.copyWith(color: c.accent, fontWeight: FontWeight.w600);
    Widget open(String label, LegalDoc doc) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(LegalScreen.route(doc)),
      child: Text(label, style: link),
    );
    return Wrap(
      alignment: align,
      children: [
        Text('By continuing, you agree to the ', style: plain),
        open('Terms of Service', LegalDoc.terms),
        Text(' and ', style: plain),
        open('Privacy Policy', LegalDoc.privacy),
        Text('.', style: plain),
      ],
    );
  }
}
