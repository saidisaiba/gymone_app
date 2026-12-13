import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_session.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';
import '../theme.dart';

/// Opens a web page (privacy policy, terms) in the browser.
Future<void> openWebPage(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) showMessage(context, 'Could not open $url', error: true);
}

/// The "⋮" menu on each home screen: legal pages, account deletion and sign out.
class AccountMenu extends StatelessWidget {
  final UserModel user;
  const AccountMenu({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: const ValueKey('account_menu'),
      tooltip: 'Account',
      icon: const Icon(Icons.more_vert),
      onSelected: (v) {
        switch (v) {
          case 'privacy':
            openWebPage(context, ApiService.privacyUrl);
          case 'terms':
            openWebPage(context, ApiService.termsUrl);
          case 'delete':
            confirmDeleteAccount(context, user);
          case 'signout':
            signOut();
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'privacy', child: ListTile(leading: Icon(Icons.privacy_tip_outlined), title: Text('Privacy Policy'))),
        const PopupMenuItem(value: 'terms', child: ListTile(leading: Icon(Icons.description_outlined), title: Text('Terms of Use'))),
        const PopupMenuItem(
          value: 'delete',
          child: ListTile(leading: Icon(Icons.delete_forever, color: AppColors.danger), title: Text('Delete My Account')),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'signout', child: ListTile(leading: Icon(Icons.logout), title: Text('Sign Out'))),
        PopupMenuItem(
          enabled: false,
          height: 40,
          child: Text('© ${DateTime.now().year} CrossFit 1000 Hills\nPowered by SaibaTech', style: const TextStyle(color: Colors.white38, fontSize: 11)),
        ),
      ],
    );
  }
}

/// Members delete their own account after confirming with their password.
/// Coach and admin accounts are removed by the gym.
Future<void> confirmDeleteAccount(BuildContext context, UserModel user) async {
  if (!user.isMember) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account'),
        content: const Text('Coach and admin accounts are removed by the gym. Please ask the gym manager, or email info@crossfit1000hills.com.'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
    return;
  }
  final deleted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _DeleteAccountDialog(),
  );
  if (deleted == true) {
    await signOut(reason: 'Your account has been deleted.');
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_password.text.isEmpty) {
      setState(() => _error = 'Enter your password to confirm.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await ApiService.deleteMyAccount(_password.text);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = ApiService.lastError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Delete My Account?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This permanently deletes your account, membership history, payments, bookings, results, personal records and activity. '
              'It cannot be undone.\n\nIt does not cancel or refund a membership you have already paid for: please speak to reception about that first.',
              style: TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('delete_password'),
              controller: _password,
              obscureText: true,
              enabled: !_busy,
              decoration: const InputDecoration(labelText: 'Your password'),
              onSubmitted: (_) => _delete(),
            ),
            if (_error != null && _error!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 13)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Keep My Account')),
        ElevatedButton(
          key: const ValueKey('delete_confirm'),
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
          onPressed: _busy ? null : _delete,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Delete Forever'),
        ),
      ],
    );
  }
}
