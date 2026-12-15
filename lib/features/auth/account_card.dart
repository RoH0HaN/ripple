import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ripple_colors.dart';
import '../../core/widgets/dialogs.dart';
import '../../core/widgets/glass.dart';
import 'auth_providers.dart';

/// Top of Settings: "Sign in with Google", or who you're signed in as.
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
      radius: 22,
      padding: const EdgeInsets.all(16),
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
          style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          'Sign in to listen in sync with someone far away. '
          'Your music stays on your phone.',
          style: t.bodyMedium?.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: 14),
        GestureDetector(
          onTap: busy ? null : onSignIn,
          child: Glass(
            strong: true,
            radius: 20,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Text(
                    'G',
                    style: t.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: c.accent,
                    ),
                  ),
                const SizedBox(width: 10),
                Text(
                  'Sign in with Google',
                  style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SignedIn extends StatelessWidget {
  const _SignedIn({
    required this.user,
    required this.busy,
    required this.onSignOut,
  });
  final User user;
  final bool busy;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final name = user.displayName ?? 'Signed in';
    final photo = user.photoURL;

    return Row(
      children: [
        ClipOval(
          child: SizedBox(
            width: 48,
            height: 48,
            child: photo == null
                ? ColoredBox(
                    color: c.accent,
                    child: Center(
                      child: Text(
                        name.characters.first.toUpperCase(),
                        style: t.titleLarge?.copyWith(color: Colors.white),
                      ),
                    ),
                  )
                : Image.network(photo, fit: BoxFit.cover),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
              Text(
                user.email ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodyMedium?.copyWith(color: c.textSecondary),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: busy ? null : onSignOut,
          child: Text('Sign out', style: TextStyle(color: c.accent)),
        ),
      ],
    );
  }
}
