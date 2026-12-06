// Renders the app icon PNGs into tool/icon/out/.
//   flutter test tool/icon/render_icon_test.dart
// Then: dart run flutter_launcher_icons
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const double S = 1024;
const Color ink = Color(0xFF0B1020);

// Hero palette (same family as the in-game local player)
const Color heroLight = Color(0xFFA5DAFF);
const Color heroBase = Color(0xFF2F9BFF);
const Color heroDark = Color(0xFF1557B8);

// Golden blade
const Color bladeCore = Color(0xFFFEF08A);
const Color bladeEdge = Color(0xFFF59E0B);

const Offset center = Offset(S / 2, S / 2 + 8);
const double orbitR = 318;
const double bladeAngle = -math.pi / 4; // up-right

void paintBackground(Canvas c) {
  const rect = Rect.fromLTWH(0, 0, S, S);
  c.drawRect(
    rect,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(0, -0.15),
        radius: 0.85,
        colors: [Color(0xFF4C2BB0), Color(0xFF26186B), Color(0xFF0D0A2E)],
        stops: [0.0, 0.55, 1.0],
      ).createShader(rect),
  );
  // Soft light rays from behind the hero
  final rays = Paint()..blendMode = BlendMode.plus;
  for (int i = 0; i < 12; i++) {
    final a = i * math.pi / 6 + 0.12;
    final path = Path()
      ..moveTo(center.dx, center.dy)
      ..lineTo(center.dx + math.cos(a - 0.09) * 760, center.dy + math.sin(a - 0.09) * 760)
      ..lineTo(center.dx + math.cos(a + 0.09) * 760, center.dy + math.sin(a + 0.09) * 760)
      ..close();
    rays.shader = RadialGradient(
      colors: [const Color(0x226C8CFF), const Color(0x00000000)],
    ).createShader(Rect.fromCircle(center: center, radius: 620));
    c.drawPath(path, rays);
  }
  // Arena floor ring
  c.drawCircle(
    center,
    orbitR + 70,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 36
      ..color = const Color(0x1AFFFFFF),
  );
  // Sparkles
  final rnd = math.Random(4);
  for (int i = 0; i < 26; i++) {
    final p = Offset(rnd.nextDouble() * S, rnd.nextDouble() * S);
    if ((p - center).distance < orbitR + 40) continue;
    star(c, p, 4 + rnd.nextDouble() * 9, Color.fromARGB((90 + rnd.nextInt(120)), 255, 255, 255));
  }
}

void star(Canvas c, Offset p, double r, Color col) {
  final path = Path()
    ..moveTo(p.dx, p.dy - r)
    ..quadraticBezierTo(p.dx, p.dy, p.dx + r, p.dy)
    ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy + r)
    ..quadraticBezierTo(p.dx, p.dy, p.dx - r, p.dy)
    ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy - r)
    ..close();
  c.drawPath(path, Paint()..color = col);
}

void paintOrbit(Canvas c) {
  // Dashed orbit guide
  final dash = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 9
    ..strokeCap = StrokeCap.round
    ..color = const Color(0x55FFFFFF);
  const dashes = 36;
  for (int i = 0; i < dashes; i++) {
    final a = i * 2 * math.pi / dashes;
    // No dashes under the slash trail (top-left to the blade)
    final rel = ((a - (bladeAngle - 2.5)) % (2 * math.pi) + 2 * math.pi) % (2 * math.pi);
    if (rel < 2.55) continue;
    c.drawArc(Rect.fromCircle(center: center, radius: orbitR), a, 0.07, false, dash);
  }

  // Glowing slash trail behind the blade (blade travels clockwise):
  // one tapered ribbon filled with a sweep gradient, plus a blurred halo.
  const sweep = 2.5;
  const a1 = bladeAngle + 0.05;
  const a0 = a1 - sweep;
  const n = 120;
  final outer = <Offset>[];
  final inner = <Offset>[];
  for (int i = 0; i <= n; i++) {
    final t = i / n;
    final a = a0 + sweep * t;
    final w = 2 + 118 * math.pow(t, 1.4).toDouble();
    final d = Offset(math.cos(a), math.sin(a));
    outer.add(center + d * (orbitR + w * 0.55));
    inner.add(center + d * (orbitR - w * 0.45));
  }
  final ribbon = Path()..addPolygon([...outer, ...inner.reversed], true);
  Shader sweepShader(List<Color> colors) => SweepGradient(
        center: Alignment(
          (center.dx - S / 2) / (S / 2),
          (center.dy - S / 2) / (S / 2),
        ),
        startAngle: 0,
        endAngle: sweep,
        colors: colors,
        tileMode: TileMode.decal,
        transform: const GradientRotation(a0),
      ).createShader(const Rect.fromLTWH(0, 0, S, S));

  c.drawPath(
    ribbon,
    Paint()
      ..shader = sweepShader(const [Color(0x00F59E0B), Color(0x66F59E0B), Color(0xCCFFC94D)])
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26)
      ..blendMode = BlendMode.plus,
  );
  c.drawPath(
    ribbon,
    Paint()..shader = sweepShader(const [Color(0x00FFB020), Color(0xAAFFB020), Color(0xFFFFF7D6)]),
  );
  // Bright inner streak
  final streak = Path();
  for (int i = n ~/ 3; i <= n; i++) {
    final t = i / n;
    final a = a0 + sweep * t;
    final p = center + Offset(math.cos(a), math.sin(a)) * (orbitR + 10 * t);
    if (i == n ~/ 3) {
      streak.moveTo(p.dx, p.dy);
    } else {
      streak.lineTo(p.dx, p.dy);
    }
  }
  c.drawPath(
    streak,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..shader = sweepShader(const [Color(0x00FFFFFF), Color(0x00FFFFFF), Color(0xEEFFFFFF)]),
  );
}

void paintHero(Canvas c) {
  // Drop shadow
  c.drawOval(
    Rect.fromCenter(center: center + const Offset(18, 34), width: 330, height: 300),
    Paint()
      ..color = const Color(0x66000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
  );

  c.save();
  c.translate(center.dx, center.dy);
  c.rotate(bladeAngle); // look towards the blade
  c.scale(7.4);

  final outline = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.6
    ..strokeJoin = StrokeJoin.round;

  final pack = RRect.fromRectAndRadius(const Rect.fromLTWH(-27, -11, 13, 22), const Radius.circular(5));
  c.drawRRect(pack, Paint()..color = heroDark);
  c.drawRRect(pack, outline);

  for (final sy in const [-1.0, 1.0]) {
    final r = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(-1, sy * 21.5), width: 20, height: 12),
      const Radius.circular(6),
    );
    c.drawRRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [heroLight, heroDark],
        ).createShader(r.outerRect),
    );
    c.drawRRect(r, outline);
  }
  for (final sy in const [-1.0, 1.0]) {
    final o = Offset(12, sy * 19);
    c.drawCircle(o, 5.2, Paint()..color = const Color(0xFFFFD7B0));
    c.drawCircle(o, 5.2, outline..strokeWidth = 2.2);
  }
  outline.strokeWidth = 2.6;

  c.drawCircle(
    Offset.zero,
    21,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.25, -0.2),
        radius: 0.9,
        colors: [heroLight, heroBase, heroDark],
        stops: [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: 21)),
  );
  final crest = RRect.fromRectAndRadius(const Rect.fromLTWH(-19, -3.2, 22, 6.4), const Radius.circular(3.2));
  c.drawRRect(crest, Paint()..color = heroLight.withValues(alpha: 0.9));

  final visor = RRect.fromRectAndRadius(const Rect.fromLTWH(3, -12.5, 15, 25), const Radius.circular(7.5));
  c.drawRRect(visor, Paint()..color = const Color(0xFF1C2333));
  c.drawRRect(visor, outline..strokeWidth = 2.0);
  outline.strokeWidth = 2.6;
  for (final sy in const [-1.0, 1.0]) {
    c.drawOval(Rect.fromCenter(center: Offset(11.5, sy * 5.6), width: 6.4, height: 7.4), Paint()..color = Colors.white);
    c.drawCircle(Offset(13.2, sy * 5.6), 2.1, Paint()..color = const Color(0xFF0B0F1A));
  }
  c.drawCircle(Offset.zero, 21, outline);
  c.restore();

  // Fixed top-left light on the helmet
  c.drawCircle(
    center,
    21 * 7.4 - 4,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.45, -0.5),
        radius: 1.15,
        colors: [Color(0x55FFFFFF), Color(0x00FFFFFF), Color(0x00000000), Color(0x33000000)],
        stops: [0.0, 0.35, 0.6, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: 21 * 7.4)),
  );
}

void paintBlade(Canvas c) {
  final pos = center + Offset(math.cos(bladeAngle), math.sin(bladeAngle)) * orbitR;

  // Big warm glow
  c.drawCircle(
    pos,
    150,
    Paint()
      ..shader = RadialGradient(
        colors: [const Color(0xCCFFE29A), bladeEdge.withValues(alpha: 0.25), const Color(0x00000000)],
        stops: const [0.0, 0.4, 1.0],
      ).createShader(Rect.fromCircle(center: pos, radius: 150))
      ..blendMode = BlendMode.plus,
  );

  c.save();
  c.translate(pos.dx, pos.dy);
  // Tip leads along the orbit, tilted a little outwards
  c.rotate(bladeAngle + math.pi / 2 - 0.12);
  c.scale(7.4);

  final edge = Path()
    ..moveTo(26, 0)
    ..quadraticBezierTo(6, -18, -18, -11)
    ..quadraticBezierTo(-13, -4, -11, 0)
    ..quadraticBezierTo(-13, 4, -18, 11)
    ..quadraticBezierTo(6, 18, 26, 0)
    ..close();
  final core = Path()
    ..moveTo(19, 0)
    ..quadraticBezierTo(4, -10, -12, -6)
    ..lineTo(-7.5, 0)
    ..lineTo(-12, 6)
    ..quadraticBezierTo(4, 10, 19, 0)
    ..close();
  c.drawPath(
    edge,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFD166), bladeEdge, Color(0xFFB45309)],
      ).createShader(edge.getBounds()),
  );
  c.drawPath(
    core,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Colors.white, bladeCore, Color(0xFFCA8A04)],
        stops: [0.0, 0.45, 1.0],
      ).createShader(core.getBounds()),
  );
  c.drawPath(
    edge,
    Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeJoin = StrokeJoin.round,
  );
  c.drawPath(
    Path()
      ..moveTo(20, -2.5)
      ..quadraticBezierTo(6, -12.5, -10, -9),
    Paint()
      ..color = const Color(0xCCFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round,
  );
  c.drawCircle(const Offset(-6, 0), 4.2, Paint()..color = const Color(0xFF38BDF8));
  c.drawCircle(const Offset(-7, -1), 1.5, Paint()..color = const Color(0xCCFFFFFF));
  c.drawCircle(
    const Offset(-6, 0),
    4.2,
    Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8,
  );
  c.restore();

  // Glints around the blade
  star(c, pos + const Offset(118, -70), 26, const Color(0xFFFFFFFF));
  star(c, pos + const Offset(-70, -96), 12, const Color(0xDDFFF3C4));
  star(c, pos + const Offset(110, 50), 10, const Color(0xBBFFF3C4));
}

Future<void> save(void Function(Canvas) paint, String name) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  paint(c);
  final img = await rec.endRecording().toImage(S.toInt(), S.toInt());
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  final dir = Directory('tool/icon/out')..createSync(recursive: true);
  File('${dir.path}/$name').writeAsBytesSync(png!.buffer.asUint8List());
}

void paintForeground(Canvas c) {
  paintOrbit(c);
  paintHero(c);
  paintBlade(c);
}

Future<ui.Image> _load(String path) async {
  final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
  return (await codec.getNextFrame()).image;
}

void main() {
  testWidgets('render app icon', (tester) async {
    await tester.runAsync(() async {
      // Full icon (iOS, web, legacy Android)
      await save((c) {
        paintBackground(c);
        c.translate(S / 2, S / 2);
        c.scale(1.12);
        c.translate(-S / 2, -S / 2);
        paintForeground(c);
      }, 'icon.png');

      // Android adaptive icon: background + foreground kept in the safe zone
      await save(paintBackground, 'icon_bg.png');
      await save((c) {
        c.translate(S / 2, S / 2);
        c.scale(0.8);
        c.translate(-S / 2, -S / 2);
        paintForeground(c);
      }, 'icon_fg.png');

      // Preview sheet: iOS rounded square at several sizes + Android circle mask
      final full = await _load('tool/icon/out/icon.png');
      final bg = await _load('tool/icon/out/icon_bg.png');
      final fg = await _load('tool/icon/out/icon_fg.png');
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      c.drawRect(const Rect.fromLTWH(0, 0, 900, 300), Paint()..color = const Color(0xFFE5E7EB));
      double x = 30;
      for (final size in const [180.0, 120.0, 60.0, 40.0]) {
        final r = Rect.fromLTWH(x, 150 - size / 2, size, size);
        c.save();
        c.clipRRect(RRect.fromRectAndRadius(r, Radius.circular(size * 0.225)));
        c.drawImageRect(full, const Rect.fromLTWH(0, 0, S, S), r, Paint()..filterQuality = FilterQuality.high);
        c.restore();
        x += size + 30;
      }
      final r = Rect.fromLTWH(x + 20, 60, 180, 180);
      // Adaptive icon is 108dp of which 72dp shows: crop the middle 2/3
      const crop = Rect.fromLTWH(S / 6, S / 6, S * 2 / 3, S * 2 / 3);
      c.save();
      c.clipPath(Path()..addOval(r));
      c.drawImageRect(bg, crop, r, Paint()..filterQuality = FilterQuality.high);
      c.drawImageRect(fg, crop, r, Paint()..filterQuality = FilterQuality.high);
      c.restore();
      final img = await rec.endRecording().toImage(900, 300);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('tool/icon/out/preview.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
