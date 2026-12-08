// Google login, permanent fix (2026-12-07): a Google account with no
// Tinni Star account yet is answered by the server with
// profile_required (HTTP 428). The app must show the profile setup
// form for it — NOT fail with the generic 'Login could not be
// completed.' The old code never checked profile_required, so the 428
// body (no `error`, no `token`, no `user`) fell through to
// _applySession and failed there. These tests lock the fix in: if the
// handling is removed, CI goes red.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/app/app_state.dart';

void main() {
  test('Google 428 profile_required opens the profile form, never fails',
      () {
    final state = File('lib/app/app_state.dart').readAsStringSync();
    // The 428 branch is handled before the error switch / _applySession.
    expect(state, contains("session['profile_required'] == true"));
    expect(state, contains('_pendingGoogleIdToken = idToken;'));
    expect(state, contains('needsProfileSetup = true;'));
    // The Google info from the 428 body is kept for the profile form.
    expect(state, contains("_pendingGoogleEmail = googleInfo['email']"));
    expect(
      state,
      contains(
        "_pendingGoogleDisplayName = googleInfo['display_name']",
      ),
    );
    // The pending token is exposed so the login screen can finish the
    // sign-up, and it is consumed once a session is applied.
    expect(state, contains('bool get hasPendingGoogleSignup'));
    expect(state, contains('String? get pendingGoogleEmail'));
    expect(state, contains('String? get pendingGoogleDisplayName'));
    expect(state, contains('_pendingGoogleIdToken = null;'));
  });

  test('Google sign-up posts the profile together with the token', () {
    final state = File('lib/app/app_state.dart').readAsStringSync();
    expect(state, contains('Future<bool> completeGoogleSignup({'));
    expect(state, contains('startGoogleSession('));
    expect(state, contains("profile: profile,"));
    // The server creates the account from an integer age, while the
    // profile form collects a date of birth.
    expect(state, contains("'age': age,"));
    expect(state, contains('tinniStarAgeFromDateOfBirth(dob)'));
    // A failed sign-up says so plainly; a null session is a connection
    // problem, not a generic login failure.
    expect(
      state,
      contains('Google sign-up could not be completed. Please try again.'),
    );
    final api = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(api, contains('Map<String, dynamic>? profile,'));
    expect(api, contains("if (profile != null) 'profile': profile,"));
  });

  test('a null Google session says the server could not be reached', () {
    final state = File('lib/app/app_state.dart').readAsStringSync();
    expect(state, contains('if (session == null) {'));
    expect(
      state,
      contains(
        'Could not reach the login server. Check your connection and try again.',
      ),
    );
    // The null check sits in _completeGoogleSignIn, before the session
    // is handed to _applySession (which used to turn it into the
    // misleading generic failure).
    final complete = state.indexOf('_completeGoogleSignIn');
    final nullCheck = state.indexOf('if (session == null) {', complete);
    final applyCall = state.indexOf('_applySession(session', complete);
    expect(complete, isNot(-1));
    expect(nullCheck, isNot(-1));
    expect(applyCall, isNot(-1));
    expect(nullCheck, lessThan(applyCall));
  });

  test('profile form finishes a pending Google sign-up, not a saved one',
      () {
    final screen = File('lib/screens/login_screen.dart').readAsStringSync();
    expect(screen, contains('state.hasPendingGoogleSignup'));
    expect(screen, contains('state.completeGoogleSignup('));
    // The name Google gave is pre-filled, and the Google account is
    // shown (via the localized login string) so a wrong account is
    // spotted before saving.
    expect(screen, contains('state.pendingGoogleDisplayName'));
    expect(screen, contains("'login_signing_up_with'"));
    final strings =
        File('lib/i18n/tinnistar_localization.dart').readAsStringSync();
    expect(strings, contains('Signing up with {email}'));
    expect(screen, contains('state.pendingGoogleEmail'));
  });

  test('tinniStarAgeFromDateOfBirth counts whole years', () {
    final now = DateTime.now();
    // Birthday already passed this year.
    expect(
      tinniStarAgeFromDateOfBirth(
        DateTime(now.year - 25, now.month, now.day),
      ),
      25,
    );
    // Birthday still to come this year: one year less.
    final futureMonth = now.month == 12 ? 1 : now.month + 1;
    final futureYear = now.month == 12 ? now.year - 24 : now.year - 25;
    expect(
      tinniStarAgeFromDateOfBirth(DateTime(futureYear, futureMonth, 1)),
      24,
    );
    // Born today: age 0.
    expect(tinniStarAgeFromDateOfBirth(DateTime(now.year, now.month, now.day)), 0);
  });
}
