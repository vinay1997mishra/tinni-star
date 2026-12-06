import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/ui/tinni_style.dart';

void main() {
  test('feature logos use distinct semantic accent colours', () {
    final party = TinniStarIconPalette.forIcon(Icons.groups_rounded);
    final discover = TinniStarIconPalette.forIcon(Icons.explore_rounded);
    final inbox = TinniStarIconPalette.forIcon(Icons.mail_rounded);
    final profile = TinniStarIconPalette.forIcon(Icons.person_rounded);

    expect(party.primary, TinniStarIconPalette.cyan);
    expect(discover.primary, TinniStarIconPalette.violet);
    expect(inbox.primary, TinniStarIconPalette.electricBlue);
    expect(profile.primary, TinniStarIconPalette.pink);
    expect(
      <Color>{
        party.primary,
        discover.primary,
        inbox.primary,
        profile.primary,
      }.length,
      4,
    );
  });

  testWidgets('glow icon renders its semantic colour', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TinniGlowIcon(icon: Icons.favorite_rounded),
        ),
      ),
    );

    final icon = tester.widget<Icon>(find.byIcon(Icons.favorite_rounded));
    expect(icon.color, TinniStarIconPalette.pink);
  });
}
