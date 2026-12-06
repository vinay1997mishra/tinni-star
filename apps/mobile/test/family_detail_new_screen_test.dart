// Family detail page — NEW design (Mr. Wrong, 2026-11-24): single-scroll
// page, member search. Tinni Star: NO Lucky Wheel, NO Daily Tasks — the
// wheel card, records card, spin flow and tasks card are removed.
import 'package:tinnistar/app/app_state.dart';
import 'package:tinnistar/infra/backend_api.dart';
import 'package:tinnistar/screens/family_detail_screen.dart';
import 'package:tinnistar/ui/tinni_style.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _member(
  String userId,
  String name, {
  String role = 'member',
  int coins = 0,
  int? lastSeenAt,
  int value = 0,
}) => <String, dynamic>{
  'user_id': userId,
  'display_name': name,
  'avatar_key': '',
  'role': role,
  'received_coins': coins,
  'value': value,
  if (lastSeenAt != null) 'last_seen_at': lastSeenAt,
};

class _FakeBackend extends BackendApi {
  Map<String, dynamic> _family() => <String, dynamic>{
    'id': '10087',
    'name': 'ASTROPHILE',
    'tag': 'ASTRO',
    'logo_key': '',
    'leader_name': 'ReO',
    'is_member': true,
    'experience': 98527071416,
    'level': 16,
    'next_exp': 104700000000,
    'rank': 'Silver III',
    'rank_progress': 1920789350,
    'rank_need': 7380000000,
    'notice': 'One Family • One Vibe • One Starsphere',
    'my_contributed_exp': 8339840000,
    'check_ins_today': 75,
    'wallet_coins': 24813200,
  };

  @override
  Future<Map<String, dynamic>?> familyDetail({
    required String familyId,
  }) async => <String, dynamic>{
    'ok': true,
    'family': _family(),
    'members': <Map<String, dynamic>>[
      _member('user-reo', 'ReO', role: 'leader', coins: 8339840000),
      _member('user-sajid', 'Sajid', role: 'admin', coins: 1120720000),
      _member('user-zara', 'Zara Moon', coins: 500000),
    ],
    // Top members are different people from the member list, so
    // find.text on a member name matches exactly one widget.
    'top_members': <String, dynamic>{
      'charm': _member('user-luna', 'Luna Star', value: 1000),
      'wealth': _member('user-nova', 'NovaKing', value: 2000),
      'active': _member('user-celeste', 'Celeste', value: 3000),
    },
    'room': <String, dynamic>{
      'id': 'room-astro',
      'name': 'ASTROPHILE Family Room',
      'owner_user_id': 'user-reo',
      'live_count': 12,
      'seat_count': 12,
    },
  };
}

Future<void> _pumpPage(WidgetTester tester, _FakeBackend backend) async {
  final state = AppState()
    ..userId = 'user-1'
    ..vipLevel = 0;
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTinniStyleTheme(),
      home: FamilyDetailScreen(
        state: state,
        familyId: '10087',
        backend: backend,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
  state.dispose();
}

void main() {
  testWidgets('member search filters the list', (tester) async {
    final backend = _FakeBackend();
    await _pumpPage(tester, backend);
    expect(find.text('Zara Moon'), findsOneWidget);
    expect(find.text('Sajid'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('family-detail-member-search')),
      'zara',
    );
    await tester.pump();
    expect(find.text('Zara Moon'), findsOneWidget);
    expect(find.text('Sajid'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no wheel, no daily tasks on the family detail page', (
    tester,
  ) async {
    // Tinni Star: no Lucky Wheel, no Daily Tasks — neither may render.
    final backend = _FakeBackend();
    await _pumpPage(tester, backend);
    expect(find.text('Daily Lucky Wheel'), findsNothing);
    expect(find.text('SPIN FREE'), findsNothing);
    expect(find.text('Lucky Draw Records'), findsNothing);
    expect(find.text('Daily tasks'), findsNothing);
    expect(find.text('Stay in family room 20 min'), findsNothing);
    expect(find.text('Mic on 10 min'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
