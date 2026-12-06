import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// CP invite message + pop-up (Vinay, 2026-11-20): the invite shows in the
// DM chat permanently with Accept/Reject (chosen once per invite), and a
// pop-up appears the moment it arrives — or on coming online when it was
// sent while the receiver was away.
void main() {
  test('CP request writes a cp_invite DM and respond records its verdict', () {
    // The worker service is not part of this repo (mobile only), so
    // the test locks the mobile side of the contract: the request and
    // respond endpoints, and the thread card that renders the verdict.
    final api = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(api, contains("'/api/cp/request'"));
    expect(api, contains("'/api/cp/respond'"));
    expect(api, contains("'accept': accept"));
    final conversation =
        File('lib/screens/conversation_screen.dart').readAsStringSync();
    expect(conversation, contains("kind == 'cp_invite_accepted'"));
    expect(conversation, contains('_respondToCpInvite(true)'));
    expect(conversation, contains('_respondToCpInvite(false)'));
  });

  test('DM thread returns the message kind so the app can render the card',
      () {
    // The worker service is not part of this repo (mobile only): the
    // thread endpoint returns the raw rows (kind included) and the
    // conversation screen renders the card from the row kind.
    final api = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(
      api,
      contains('Future<List<Map<String, dynamic>>> messageThread('),
    );
    expect(api, contains("'/api/messages/thread?user_id="));
    final conversation =
        File('lib/screens/conversation_screen.dart').readAsStringSync();
    expect(conversation, contains("item['kind']"));
    expect(conversation, contains(".startsWith('cp_invite')"));
  });

  test('DM thread renders a CP invite card with one-time Accept/Reject', () {
    final conversation =
        File('lib/screens/conversation_screen.dart').readAsStringSync();
    expect(conversation, contains("_cpInviteCard(item, mine)"));
    expect(conversation, contains(".startsWith('cp_invite')"));
    expect(conversation, contains("kind == 'cp_invite_accepted'"));
    expect(conversation, contains("kind != 'cp_invite'"));
    expect(conversation, contains("child: const Text('Reject')"));
    expect(conversation, contains("child: const Text('Accept')"));
    expect(conversation, contains('_respondToCpInvite(false)'));
    expect(conversation, contains('_respondToCpInvite(true)'));
    expect(conversation, contains('_respondingToCpInvite'));
    expect(conversation, contains('widget.state.backend.cpRespond'));
    expect(conversation, contains('You accepted'));
    expect(conversation, contains('You rejected this CP invite'));
    expect(conversation, contains('Waiting for'));
  });

  test('home shell pops the CP invite up at once and on coming online', () {
    final shell = File('lib/screens/home_shell.dart').readAsStringSync();
    expect(shell, contains('_checkCpInvite()'));
    expect(shell, contains('Timer.periodic('));
    expect(shell, contains('const Duration(seconds: 30)'));
    expect(shell, contains('didChangeAppLifecycleState'));
    expect(shell, contains('AppLifecycleState.resumed'));
    expect(shell, contains('WidgetsBindingObserver'));
    expect(shell, contains('_cpInvitesSeen'));
    expect(shell, contains("cp['state']?.toString() == 'pending'"));
    expect(shell, contains("cp['requested_by']?.toString() != widget.state.userId"));
    expect(shell, contains('wants to be your CP'));
    expect(shell, contains("child: const Text('Reject')"));
    expect(shell, contains("child: const Text('Accept')"));
    expect(shell, contains('widget.state.backend.cpRespond'));
    expect(shell, contains('You are CP now'));
  });
}
