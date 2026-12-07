import 'package:material_ui/material_ui.dart';
import '../core/nav_guard.dart';

import '../app/app_state.dart';
import '../infra/backend_api.dart';

/// In-app Tinni Star Terms & Privacy (audit fix 2026-12-06, §5.3 #23):
/// the old STUB text is replaced with the real Tinni Star terms and
/// privacy notice, plus an in-app account-deletion control that calls
/// POST /api/account/delete. The operator should still have the text
/// reviewed for their jurisdiction before a public launch — this file
/// is the product's own statement of how the app works, not a
/// substitute for legal review.
class LegalPolicyScreen extends StatefulWidget {
  const LegalPolicyScreen({super.key, this.showAgreement = false, this.state});

  final bool showAgreement;

  /// Passed by Settings / login / room so a deleted account can be
  /// signed out immediately. Null (e.g. a bare open) still deletes on
  /// the server and tells the user to sign out.
  final AppState? state;

  static const terms = <(String, String)>[
    (
      'Using Tinni Star',
      'Tinni Star is a free social voice-room app for adults aged 21 and over. You must use your own account, follow the law, and keep your sign-in details secure. You are responsible for activity from your account. If you are under 21, do not create an account.',
    ),
    (
      'Room chat and conduct',
      'Do not post threats, hate, harassment, sexual content involving minors, scams, impersonation, spam, or unlawful material. Do not share another person’s private information without permission. Room owners and moderators may manage room access and remove content.',
    ),
    (
      'Voice, photos and messages',
      'Only share voice, photos and messages that you have the right to share. Other room participants may hear, view, or save content shown to them. Do not assume that room conversations are private. Room chat is not stored on the server; direct messages are stored so the recipient can read them.',
    ),
    (
      'Virtual items and balances',
      'Coins, diamonds, gifts and other in-app items are virtual app features. They are not cash, have no cash value, and cannot be withdrawn or transferred as real money through Tinni Star. The app does not promise a real-money payout.',
    ),
    (
      'Refunds',
      'Coin purchases are final once any coins have been used. If you bought coins and have not used any of them anywhere in the app, you may request a refund for the unused coins still in your wallet. Once any coins from a purchase have been spent on gifts, games, or any other coin feature, that purchase cannot be refunded.',
    ),
    (
      'Safety and enforcement',
      'We may restrict access to rooms or accounts when needed to protect users, enforce these rules, or respond to legal requirements. You can leave a room or stop using the app at any time.',
    ),
    (
      'Deleting your account',
      'You can delete your account from this screen (Delete My Account below). Deleting removes your profile and signs you out on this device. Some safety records may be kept as described in the Privacy notice. If deletion does not work in the app, contact the app operator through the support channel provided with your app distribution.',
    ),
    (
      'Changes and support',
      'Features and these terms may change as the free app develops. The current in-app version applies when you use the app. Contact the app operator through the support channel provided with your app distribution.',
    ),
  ];

  static const privacy = <(String, String)>[
    (
      'Information used',
      'The app may process your Tinni Star user ID, display name, profile and room photos, room membership and seat status, messages you send, and settings needed to operate the features you use. When you sign in with Google, the app uses the account identity returned for sign-in.',
    ),
    (
      'How it is used',
      'This information is used to sign you in, show your profile and room, deliver messages, operate voice rooms, maintain balances and safety controls, and troubleshoot service problems.',
    ),
    (
      'Service providers',
      'Information may pass through the server, database, image storage, and voice provider configured for Tinni Star. The app only needs microphone or camera access when you choose the corresponding room feature.',
    ),
    (
      'Sharing and visibility',
      'Room messages and room activity can be seen by room participants. Direct messages are available to their sender and recipient. Profile and room photos are visible where those profiles or rooms appear. Do not send information you do not want other participants to see.',
    ),
    (
      'Retention and control',
      'Information is kept as needed to operate the service and its safety records. Room chat is not stored on the server. You can stop using the app and sign out. You can delete your account from this screen (Delete My Account below); deletion removes your profile, while safety records needed to enforce these rules may be kept for a limited time.',
    ),
    (
      'Policy changes',
      'This notice describes the app features currently implemented and may be updated when data handling changes. Check this screen for the current notice.',
    ),
  ];

  @override
  State<LegalPolicyScreen> createState() => _LegalPolicyScreenState();
}

class _LegalPolicyScreenState extends State<LegalPolicyScreen> {
  bool _deleting = false;

  Future<void> _deleteAccount() async {
    final confirmed = await NavGuard.showPopup<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'This permanently deletes your Tinni Star account and profile. '
          'Your coins, diamonds, gifts, Family membership and VIP progress '
          'will be lost. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete my account'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    Map<String, dynamic>? result;
    try {
      result = await const BackendApi().deleteAccount();
    } catch (_) {
      result = null;
    }
    if (!mounted) return;
    setState(() => _deleting = false);

    if (result?['ok'] == true) {
      final state = widget.state;
      if (state != null) await state.signOut();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Your account has been deleted.')),
      );
      Navigator.of(context).pop();
      return;
    }

    if (result == null) {
      // No response at all — network/server unreachable, not a 404.
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not reach the server. Check your connection and try again.',
          ),
        ),
      );
      return;
    }

    // The server answered but did not delete (e.g. 404 / endpoint not
    // available yet): fall back to contacting support, and say so
    // plainly instead of claiming the account was deleted.
    await NavGuard.showPopup<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Account deletion is not available yet'),
        content: const Text(
          'The app could not delete your account right now. Please '
          'contact the app operator through the support channel '
          'provided with your app distribution and ask for your '
          'account to be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Terms & Privacy'),
          bottom: const TabBar(tabs: [
            Tab(text: 'Terms'),
            Tab(text: 'Privacy'),
          ]),
        ),
        body: Column(
          children: [
            Expanded(
              child: TabBarView(children: [
                _PolicyPage(
                  sections: LegalPolicyScreen.terms,
                  intro: 'Tinni Star • Free voice and chat app • 21+ only',
                ),
                _PolicyPage(
                  sections: LegalPolicyScreen.privacy,
                  intro: 'Privacy notice • Tinni Star',
                ),
              ]),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('legal-delete-account'),
                    onPressed: _deleting ? null : _deleteAccount,
                    icon: const Icon(Icons.delete_forever_rounded),
                    label: Text(
                      _deleting ? 'Deleting…' : 'Delete My Account',
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PolicyPage extends StatelessWidget {
  const _PolicyPage({required this.sections, required this.intro});

  final List<(String, String)> sections;
  final String intro;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(intro, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          for (final section in sections)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(section.$1, style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Text(section.$2),
                  ],
                ),
              ),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('This in-app notice is a product description, not a substitute for legal review by the app operator.'),
          ),
        ],
      );
}
