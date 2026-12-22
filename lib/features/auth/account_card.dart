import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassProgressIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../legal/legal_screen.dart';
import '../../core/widgets/ripple_icons.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/avatar.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/surfaces.dart';
import '../together/pairing_providers.dart';
import '../together/together_screen.dart';
import 'auth_providers.dart';

/// Top of Settings: who you are, who you're linked with, sign in / out.
class AccountCard extends ConsumerStatefulWidget {
  const AccountCard({super.key});

  @override
  ConsumerState<AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends ConsumerState<AccountCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, String failMessage) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      debugPrint('Auth: $e');
      if (mounted) showToast(context, failMessage);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authUserProvider).value;
    final auth = ref.read(authServiceProvider);
    return Glass(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: user == null
          ? _SignedOut(
              busy: _busy,
              onSignIn: () =>
                  _run(auth.signInWithGoogle, 'Sign-in failed. Try again.'),
            )
          : _SignedIn(
              user: user,
              busy: _busy,
              onSignOut: () => _run(auth.signOut, 'Couldn\'t sign out'),
            ),
    );
  }
}

class _SignedOut extends StatelessWidget {
  const _SignedOut({required this.busy, required this.onSignIn});
  final bool busy;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Listen Together',
          style: t.titleMedium?.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Sign in to listen in sync with someone far away. Your music stays on your phone.',
          style: t.bodyMedium?.copyWith(fontSize: 13, color: c.textSecondary),
        ),
        const SizedBox(height: 14),
        PrimaryButton(
          label: 'Continue with Google',
          width: double.infinity,
          height: 48,
          radius: 24,
          busy: busy,
          onTap: onSignIn,
          leading: Text(
            'G',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: c.accent,
            ),
          ),
        ),
        const SizedBox(height: 10),
        const LegalConsent(align: WrapAlignment.start),
      ],
    );
  }
}

class _SignedIn extends ConsumerWidget {
  const _SignedIn({
    required this.user,
    required this.busy,
    required this.onSignOut,
  });
  final User user;
  final bool busy;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final pairing = ref.watch(pairingProvider).value;
    final name = user.displayName ?? 'You';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // You
        Row(
          children: [
            Avatar(name: name, photo: user.photoURL, size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.titleMedium?.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Signed in with Google',
                    style: t.bodyMedium?.copyWith(
                      fontSize: 13,
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(height: 1, color: c.divider),
        const SizedBox(height: 12),

        // Partner
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).push(TogetherScreen.route()),
          child: Row(
            children: [
              if (pairing != null)
                Avatar(
                  name: pairing.partner.name,
                  photo: pairing.partner.photo,
                  size: 28,
                )
              else
                SizedBox(
                  width: 28,
                  height: 28,
                  child: Icon(
                    RippleIcons.link,
                    size: 20,
                    color: c.textSecondary,
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  pairing == null
                      ? 'Not linked yet'
                      : 'Linked with ${pairing.partner.name.split(' ').first}',
                  style: t.bodyLarge?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                pairing == null ? 'Link' : 'Manage',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: c.accent,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Sign out
        GestureDetector(
          onTap: busy ? null : onSignOut,
          child: Inset(
            tone: InsetTone.danger,
            radius: 22,
            height: 44,
            child: busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: GlassProgressIndicator.circular(
                      size: 18,
                      strokeWidth: 2,
                    ),
                  )
                : Text(
                    'Sign out',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: dangerText(context),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
