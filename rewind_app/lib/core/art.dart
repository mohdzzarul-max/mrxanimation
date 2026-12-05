import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'theme.dart';

class ArtPalette {
  final Color backdrop, tint, label;
  const ArtPalette(this.backdrop, this.tint, this.label);
}

const artPalettes = <ArtPalette>[
  ArtPalette(Color(0xFF302B26), Color(0xFF3A2A22), Color(0xFFC8B78F)),
  ArtPalette(Color(0xFF4A3A2A), Color(0xFF8A5A1F), Color(0xFFD8C49A)),
  ArtPalette(Color(0xFF2F3A33), Color(0xFF3E6B4B), Color(0xFFBFCBA8)),
  ArtPalette(Color(0xFF43322F), Color(0xFF8C4A4A), Color(0xFFE0C2B4)),
  ArtPalette(Color(0xFF2B3440), Color(0xFF3A5B7C), Color(0xFFC3CBD3)),
  ArtPalette(Color(0xFF3B2A2E), Color(0xFF6E2B3A), Color(0xFFD2B7A6)),
  ArtPalette(Color(0xFF3E4036), Color(0xFF6A6B3A), Color(0xFFCFC9A0)),
  ArtPalette(Color(0xFF4A4338), Color(0xFFA28A5A), Color(0xFFE4D9BE)),
];

enum ArtView { bottle, closeup, box }

/// Original vector bottle illustration. Placeholder until owner-approved
/// photography is supplied; it is always labelled ILLUSTRATION on the label.
class BottleArt extends StatelessWidget {
  final String name;
  final int paletteIndex;
  final int sizeMl;
  final ArtView view;
  final bool showShadow;
  const BottleArt({super.key, required this.name, required this.paletteIndex, this.sizeMl = 50, this.view = ArtView.bottle, this.showShadow = true});

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: view == ArtView.bottle ? 110 / 170 : 1,
        child: CustomPaint(painter: _BottlePainter(name, artPalettes[paletteIndex % artPalettes.length], sizeMl, view, showShadow)),
      );
}

class _BottlePainter extends CustomPainter {
  final String name;
  final ArtPalette pal;
  final int ml;
  final ArtView view;
  final bool shadow;
  _BottlePainter(this.name, this.pal, this.ml, this.view, this.shadow);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (view == ArtView.bottle) {
      canvas.scale(size.width / 110, size.height / 170);
      _bottle(canvas);
    } else if (view == ArtView.closeup) {
      // zoom on label area
      final s = size.width / 110 * 1.9;
      canvas.translate(size.width / 2, size.height / 2);
      canvas.scale(s);
      canvas.translate(-55, -100);
      _bottle(canvas);
    } else {
      _box(canvas, size);
    }
    canvas.restore();
  }

  void _bottle(Canvas c) {
    if (shadow) {
      c.drawOval(const Rect.fromLTWH(14, 156, 86, 10), Paint()..color = const Color(0x55000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
    }
    final stroke = Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = const Color(0xFF454440);
    // cap
    final cap = RRect.fromRectAndRadius(const Rect.fromLTWH(30, 5, 50, 32), const Radius.circular(3));
    c.drawRRect(cap, Paint()..color = const Color(0xFF171716));
    c.drawRRect(cap, stroke..color = const Color(0xFF41413E));
    c.drawRect(const Rect.fromLTWH(40, 35, 30, 9), Paint()..color = const Color(0xFF141413));
    // body
    final body = RRect.fromRectAndRadius(const Rect.fromLTWH(12, 42, 86, 118), const Radius.circular(8));
    c.drawRRect(
        body,
        Paint()
          ..shader = const LinearGradient(colors: [Color(0xFF10100F), Color(0xFF30302D), Color(0xFF151514), Color(0xFF191918), Color(0xFF363532)], stops: [0, .16, .28, .85, 1])
              .createShader(const Rect.fromLTWH(12, 42, 86, 118)));
    // liquid tint
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(15, 62, 80, 95), const Radius.circular(6)), Paint()..color = pal.tint.withValues(alpha: .55));
    c.drawRRect(body, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = const Color(0xFF454440));
    // glass highlight
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(17, 48, 4, 106), const Radius.circular(2)), Paint()..color = const Color(0x14FFFFFF));
    // label
    final label = RRect.fromRectAndRadius(const Rect.fromLTWH(22, 66, 66, 73), const Radius.circular(2));
    c.drawRRect(label, Paint()..color = pal.label);
    // rewind glyph
    final g = Path()
      ..moveTo(65, 77)..lineTo(44, 88)..lineTo(65, 99)..close()
      ..moveTo(49, 77)..lineTo(28, 88)..lineTo(49, 99)..close();
    c.drawPath(g, Paint()..color = const Color(0xFF25211B));
    _text(c, name.toUpperCase(), const Offset(55, 112), 58, 7.4, FontWeight.w800);
    _text(c, 'REWIND', const Offset(55, 122.5), 58, 4.6, FontWeight.w700, spacing: 1.4);
    _text(c, 'ILLUSTRATION · $ml ML', const Offset(55, 131), 58, 3.8, FontWeight.w600, spacing: .4);
  }

  void _text(Canvas c, String t, Offset center, double maxW, double fs, FontWeight w, {double spacing = 0}) {
    var size = fs;
    TextPainter tp;
    do {
      tp = TextPainter(
        text: TextSpan(text: t, style: TextStyle(fontFamily: RW.display, fontSize: size, fontWeight: w, color: const Color(0xFF26221B), letterSpacing: spacing)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      size -= .4;
    } while (tp.width > maxW && size > 2);
    tp.paint(c, center - Offset(tp.width / 2, tp.height / 2));
  }

  void _box(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final r = Rect.fromCenter(center: Offset(w / 2, h / 2), width: w * .46, height: h * .66);
    canvas.drawRRect(RRect.fromRectAndRadius(r.shift(const Offset(8, 10)), const Radius.circular(4)), Paint()..color = const Color(0x55000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12));
    canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(4)), Paint()..color = const Color(0xFF191918));
    canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(4)), Paint()..style = PaintingStyle.stroke..color = const Color(0xFF454440));
    final lab = Rect.fromCenter(center: r.center, width: r.width * .72, height: r.height * .3);
    canvas.drawRect(lab, Paint()..color = pal.label);
    final tp = TextPainter(
      text: TextSpan(text: name.toUpperCase(), style: TextStyle(fontFamily: RW.display, fontSize: w * .045, fontWeight: FontWeight.w800, color: const Color(0xFF26221B))),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: lab.width - 8);
    tp.paint(canvas, lab.center - Offset(tp.width / 2, tp.height / 2));
    final tp2 = TextPainter(
      text: TextSpan(text: 'REWIND · ILLUSTRATION', style: TextStyle(fontFamily: RW.display, fontSize: w * .024, fontWeight: FontWeight.w700, color: const Color(0xFF26221B), letterSpacing: 1)),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: lab.width - 8);
    tp2.paint(canvas, Offset(lab.center.dx - tp2.width / 2, lab.bottom - tp2.height - 5));
    canvas.save();
    canvas.translate(r.center.dx, r.top + r.height * .17);
    canvas.rotate(-math.pi / 40);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BottlePainter o) => o.name != name || o.pal != pal || o.ml != ml || o.view != view || o.shadow != shadow;
}

/// Subtle film-grain overlay (procedural, no asset).
class GrainPainter extends CustomPainter {
  final double opacity;
  const GrainPainter({this.opacity = .06});
  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random(7);
    final p = Paint();
    final n = (size.width * size.height / 90).clamp(200, 5000).toInt();
    for (var i = 0; i < n; i++) {
      p.color = (r.nextBool() ? Colors.white : Colors.black).withValues(alpha: opacity * r.nextDouble());
      canvas.drawRect(Rect.fromLTWH(r.nextDouble() * size.width, r.nextDouble() * size.height, 1.2, 1.2), p);
    }
  }

  @override
  bool shouldRepaint(covariant GrainPainter o) => false;
}
