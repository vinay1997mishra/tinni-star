// Email login is gone (Google-only login): there is no password to
// reset, so the reset-password screen must not exist and no email-auth
// entry point may remain in the app. This test locks the removal in:
// if any email login piece comes back, CI goes red.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('forgot password is gone: no reset screen, no email auth', () {
    expect(
      File('lib/screens/reset_password_screen.dart').existsSync(),
      isFalse,
    );
    final login = File('lib/screens/login_screen.dart').readAsStringSync();
    expect(login, isNot(contains('ResetPasswordScreen')));
    expect(login, isNot(contains('Email / Gmail Login')));
    expect(login, isNot(contains('signInWithEmail')));
    expect(login, isNot(contains('_emailLogin')));
    final state = File('lib/app/app_state.dart').readAsStringSync();
    expect(state, isNot(contains('signInWithEmail')));
    expect(state, isNot(contains('completeEmailSignup')));
    final api = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(api, isNot(contains('startEmailOtp')));
    expect(api, isNot(contains('verifyEmailOtp')));
    expect(api, isNot(contains('completeEmailPassword')));
    expect(api, isNot(contains('startEmailSession')));
  });
}
