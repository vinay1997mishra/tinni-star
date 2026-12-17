import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// LP luxury money pouch (Mr. Wrong preview v6, 2026-12-15): gehra
/// laal velvet bag, bandha gathered munh, sunehri dori + ruby gaanth
/// + tassel, gold coins, beech me gold LP medallion.
class LpPouchArt extends StatelessWidget {
  const LpPouchArt({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size * 1.08,
      child: CustomPaint(painter: _LpPouchPainter()),
    );
  }
}

class _LpPouchPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 200;
    final cx = size.width / 2;
    final cy = size.height * 0.54;
    Offset o(double dx, double dy) => Offset(cx + dx * u, cy + dy * u);
    Paint fill(Color c) => Paint()..color = c;
    Paint stroke(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * u
      ..strokeCap = StrokeCap.round;

    const gold = Color(0xFFFFCD50);
    const goldLight = Color(0xFFFFF5BE);
    const goldDark = Color(0xFFBE7300);

    // Glow
    for (final (r, a) in [(96.0, 0.10), (80.0, 0.16), (64.0, 0.22)]) {
      canvas.drawCircle(o(0, 0), r * u, fill(gold.withValues(alpha: a)));
    }
    canvas.drawCircle(o(0, 0), 86 * u, stroke(gold.withValues(alpha: 0.45), 2));

    void coin(double dx, double dy, double r, {bool dollar = true}) {
      canvas.drawCircle(o(dx, dy), r * u, fill(const Color(0xFFFFC42D)));
      canvas.drawCircle(o(dx, dy), r * u, stroke(goldLight, 2));
      canvas.drawCircle(o(dx, dy), r * 0.62 * u, stroke(goldDark, 1.6));
      if (dollar) {
        final tp = TextPainter(
          text: TextSpan(
            text: '\$',
            style: TextStyle(
              color: const Color(0xFF965500),
              fontSize: r * 1.25 * u,
              fontWeight: FontWeight.w900,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, o(dx, dy) - Offset(tp.width / 2, tp.height / 2));
      }
    }

    // Peeche gold coins
    coin(-64, -32, 14);
    coin(64, -36, 15);
    coin(-70, 22, 12);
    coin(70, 18, 13);
    coin(-58, 54, 11);
    coin(58, 54, 11);

    // Velvet bag body
    final body = Path();
    for (var i = 0; i <= 72; i++) {
      final t = i / 72 * 2 * math.pi;
      final rx = math.sin(t) > -0.25 ? 58.0 : 44.0;
      final px = cx + math.cos(t) * rx * u;
      final py = cy + (20 + math.sin(t) * 56) * u;
      if (i == 0) {
        body.moveTo(px, py);
      } else {
        body.lineTo(px, py);
      }
    }
    body.close();
    final grad = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [Color(0xFFEB1C37), Color(0xFF8C1225)],
      ).createShader(Rect.fromLTWH(cx - 58 * u, cy - 36 * u, 116 * u, 112 * u));
    canvas.drawPath(body, grad);
    canvas.drawPath(body, stroke(gold, 4));
    // Velvet folds
    for (final dx in [-38.0, -20.0, 20.0, 38.0]) {
      canvas.drawArc(
        Rect.fromCenter(center: o(dx, 25), width: 34 * u, height: 94 * u),
        math.pi * 0.72,
        math.pi * 0.56,
        false,
        stroke(const Color(0xB4780519), 3),
      );
    }
    // Kadhai dots
    for (final (dx, dy) in [
      (-44.0, 8.0),
      (-46.0, 34.0),
      (44.0, 8.0),
      (46.0, 34.0),
      (-30.0, 60.0),
      (30.0, 60.0),
    ]) {
      canvas.drawCircle(o(dx, dy), 3.6 * u, fill(const Color(0xFFFFD75A)));
    }
    // Niche gold patti + gems
    canvas.drawArc(
      Rect.fromCenter(center: o(0, 36), width: 104 * u, height: 84 * u),
      math.pi * 0.14,
      math.pi * 0.72,
      false,
      stroke(const Color(0xFFFFBE28), 6),
    );
    for (final (dx, dy, col) in [
      (-34.0, 58.0, const Color(0xFF00DCC8)),
      (0.0, 70.0, const Color(0xFFFF465A)),
      (34.0, 58.0, const Color(0xFF5AAAFF)),
    ]) {
      final gem = Path()
        ..moveTo(cx + dx * u, cy + (dy - 9) * u)
        ..lineTo(cx + (dx + 8) * u, cy + dy * u)
        ..lineTo(cx + dx * u, cy + (dy + 9) * u)
        ..lineTo(cx + (dx - 8) * u, cy + dy * u)
        ..close();
      canvas.drawPath(gem, fill(col));
      canvas.drawPath(gem, stroke(const Color(0xFFFFF0B4), 1.4));
    }

    // Bandha gathered munh
    for (final (dx, hh) in [
      (-34.0, 34.0),
      (-22.0, 50.0),
      (-9.0, 58.0),
      (5.0, 58.0),
      (18.0, 50.0),
      (31.0, 36.0),
    ]) {
      final rect = Rect.fromCenter(
        center: o(dx, -27 - hh / 2),
        width: 26 * u,
        height: (hh + 6) * u,
      );
      canvas.drawOval(rect, fill(const Color(0xFFDE1E34)));
      canvas.drawOval(rect, stroke(gold, 2));
      canvas.drawLine(
        o(dx, -26 - hh),
        o(dx, -30),
        stroke(const Color(0xC88C081E), 2),
      );
    }
    // Munh se jhaankte coins
    coin(-16, -66, 13);
    coin(14, -70, 15);
    coin(0, -80, 12);

    // Sunehri dori + ruby gaanth + tassel
    final rope = RRect.fromRectAndRadius(
      Rect.fromCenter(center: o(0, -33), width: 80 * u, height: 22 * u),
      Radius.circular(11 * u),
    );
    canvas.drawRRect(rope, fill(const Color(0xFFFFBE28)));
    canvas.drawRRect(rope, stroke(goldLight, 2));
    for (var dx = -34.0; dx <= 34; dx += 9) {
      canvas.drawLine(
        o(dx, -43),
        o(dx + 5, -23),
        stroke(const Color(0xDCBE7300), 2),
      );
    }
    canvas.drawCircle(o(0, -32), 14 * u, fill(const Color(0xFFFFD746)));
    canvas.drawCircle(o(0, -32), 14 * u, stroke(const Color(0xFFAA6400), 2));
    final ruby = Path()
      ..moveTo(cx, cy - 41 * u)
      ..lineTo(cx + 8 * u, cy - 32 * u)
      ..lineTo(cx, cy - 23 * u)
      ..lineTo(cx - 8 * u, cy - 32 * u)
      ..close();
    canvas.drawPath(ruby, fill(const Color(0xFFDC143C)));
    canvas.drawPath(ruby, stroke(const Color(0xFFFFF0BE), 1.4));
    for (final side in [-1.0, 1.0]) {
      canvas.drawLine(o(side * 10, -30), o(side * 48, -4), stroke(gold, 5));
      canvas.drawCircle(o(side * 48, -4), 9 * u, fill(const Color(0xFFFFD746)));
      canvas.drawCircle(o(side * 48, -4), 9 * u, stroke(goldLight, 2));
      for (final k in [-6.0, 0.0, 6.0]) {
        canvas.drawLine(
          o(side * 48 + k, 3),
          o(side * 48 + k * 1.7, 24),
          stroke(const Color(0xFFFFBE28), 3),
        );
      }
    }

    // Crown + LP medallion
    for (final dx in [-14.0, 0.0, 14.0]) {
      final spike = Path()
        ..moveTo(cx + (dx - 7) * u, cy - 2 * u)
        ..lineTo(cx + dx * u, cy - 16 * u)
        ..lineTo(cx + (dx + 7) * u, cy - 2 * u)
        ..close();
      canvas.drawPath(spike, fill(gold));
      canvas.drawPath(spike, stroke(goldLight, 1.4));
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: o(0, -1), width: 48 * u, height: 13 * u),
        Radius.circular(3 * u),
      ),
      fill(gold),
    );
    canvas.drawCircle(o(0, 32), 30 * u, fill(gold));
    canvas.drawCircle(o(0, 32), 30 * u, stroke(goldLight, 3.4));
    canvas.drawCircle(o(0, 32), 22 * u, stroke(goldDark, 2.6));
    for (var a = 0; a < 360; a += 30) {
      final rad = a * math.pi / 180;
      canvas.drawCircle(
        o(26 * math.cos(rad), 32 + 26 * math.sin(rad)),
        2.4 * u,
        fill(const Color(0xFFAA6400)),
      );
    }
    final lp = TextPainter(
      text: TextSpan(
        text: 'LP',
        style: TextStyle(
          color: const Color(0xFF8C4600),
          fontSize: 27 * u,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    lp.paint(canvas, o(0, 32) - Offset(lp.width / 2, lp.height / 2));
    // Sheen + sparkles
    canvas.drawOval(
      Rect.fromCenter(center: o(-33, 20), width: 30 * u, height: 56 * u),
      fill(Colors.white.withValues(alpha: 0.16)),
    );
    for (final (dx, dy) in [
      (-76.0, -62.0),
      (76.0, -58.0),
      (-78.0, 52.0),
      (78.0, 56.0),
      (0.0, -98.0),
    ]) {
      final c = o(dx, dy);
      final r = 8 * u;
      final star = Path()
        ..moveTo(c.dx, c.dy - r)
        ..lineTo(c.dx + r * 0.28, c.dy - r * 0.28)
        ..lineTo(c.dx + r, c.dy)
        ..lineTo(c.dx + r * 0.28, c.dy + r * 0.28)
        ..lineTo(c.dx, c.dy + r)
        ..lineTo(c.dx - r * 0.28, c.dy + r * 0.28)
        ..lineTo(c.dx - r, c.dy)
        ..lineTo(c.dx - r * 0.28, c.dy - r * 0.28)
        ..close();
      canvas.drawPath(star, fill(const Color(0xFFFFEB96)));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
