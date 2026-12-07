import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/core/nav_guard.dart';

// Single-page + navigation-lock rule (Mr. Wrong, 2026-12-07):
// - Koi bhi tab karne par ek hi page khulna chahiye; 10 baar lagatar tab
//   karne par bhi sirf 1 page.
// - Ek page khulne ke baad, jab tak wo page band nahi hota, tab tak dusra
//   page nahi khulega.
// - Kisi bhi tab me same time ek ka hi response hoga.
// Game bet is EXCLUDED: bet handlers never use NavGuard, so rapid bet
// taps keep working (see the source checks at the bottom).
void main() {
  Future<BuildContext> pumpHome(WidgetTester tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            captured = context;
            return const Scaffold(body: Text('home'));
          },
        ),
      ),
    );
    await tester.pump();
    return captured;
  }

  testWidgets('double push from the same context opens only one page',
      (tester) async {
    final context = await pumpHome(tester);
    NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('second')),
      ),
    );
    NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('second')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);
  });

  testWidgets('double sheet open shows only one sheet', (tester) async {
    final context = await pumpHome(tester);
    NavGuard.showSheet<void>(
      context: context,
      builder: (_) => const Text('gift-sheet'),
    );
    NavGuard.showSheet<void>(
      context: context,
      builder: (_) => const Text('gift-sheet'),
    );
    await tester.pumpAndSettle();
    expect(find.text('gift-sheet'), findsOneWidget);
  });

  testWidgets('double dialog open shows only one dialog', (tester) async {
    final context = await pumpHome(tester);
    NavGuard.showPopup<void>(
      context: context,
      builder: (_) => const Text('ask-dialog'),
    );
    NavGuard.showPopup<void>(
      context: context,
      builder: (_) => const Text('ask-dialog'),
    );
    await tester.pumpAndSettle();
    expect(find.text('ask-dialog'), findsOneWidget);
  });

  testWidgets('after the page closes, the next page may open',
      (tester) async {
    final context = await pumpHome(tester);
    NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('second')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    NavGuard.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('second')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);
  });

  testWidgets('a page opened from the visible sheet may open',
      (tester) async {
    final context = await pumpHome(tester);
    late BuildContext sheetContext;
    NavGuard.showSheet<void>(
      context: context,
      builder: (sheetCtx) {
        sheetContext = sheetCtx;
        return const Text('gift-sheet');
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('gift-sheet'), findsOneWidget);
    NavGuard.push<void>(
      sheetContext,
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('detail')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('detail'), findsOneWidget);
  });

  test('gift box open has an in-flight guard', () {
    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(room, contains('_giftBoxOpening'));
    expect(room, contains('_sendGiftToSeatUserImpl'));
    expect(room, contains('NavGuard.showSheet'));
  });

  test('game bet taps are not guarded (unlimited taps)', () {
    final greedy =
        File('lib/screens/greedy_girl_screen.dart').readAsStringSync();
    expect(
      greedy,
      contains('onTap: bettingOpen ? () => unawaited(_placeBet(key)) : null'),
    );
    final fruit =
        File('lib/screens/fruit_party_screen.dart').readAsStringSync();
    expect(
      fruit,
      contains(
        'onTap: _bettingOpen ? () => unawaited(_placeBet(key)) : null',
      ),
    );
  });
}
