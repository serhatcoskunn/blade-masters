import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/blade_catalog.dart';
import '../models/character_catalog.dart';
import '../models/game_models.dart';
import '../models/map_config.dart';

/// A vector drawing baked once into a GPU image. Drawing it each frame costs a
/// single textured quad instead of dozens of path/circle draw calls.
class Sprite {
  final ui.Image image;

  /// Size in world units.
  final double w;
  final double h;

  /// Anchor point in world units, measured from the sprite's top-left.
  final double ax;
  final double ay;
  final Rect src;

  Sprite(this.image, this.w, this.h, this.ax, this.ay)
      : src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());

  void draw(Canvas c, double x, double y, Paint p, [double scale = 1.0]) {
    c.drawImageRect(
      image,
      src,
      Rect.fromLTWH(x - ax * scale, y - ay * scale, w * scale, h * scale),
      p,
    );
  }

  void dispose() => image.dispose();
}

class TeamPalette {
  final Color base;
  final Color dark;
  final Color light;

  const TeamPalette(this.base, this.dark, this.light);

  Color get outline => Color.lerp(dark, const Color(0xFF0B0F1A), 0.6)!;
}

const TeamPalette kMyPalette = TeamPalette(Color(0xFF2F9BFF), Color(0xFF1557B8), Color(0xFFA5DAFF));

const List<TeamPalette> kEnemyPalettes = [
  TeamPalette(Color(0xFFF2484B), Color(0xFFA81E2A), Color(0xFFFFA3A3)),
  TeamPalette(Color(0xFFFF8A1F), Color(0xFFB4520A), Color(0xFFFFCB91)),
  TeamPalette(Color(0xFFA35BFF), Color(0xFF6427B8), Color(0xFFD9BBFF)),
  TeamPalette(Color(0xFFFF4FA3), Color(0xFFB21E68), Color(0xFFFFB1D6)),
  TeamPalette(Color(0xFFFFC81F), Color(0xFFB88300), Color(0xFFFFE88F)),
  TeamPalette(Color(0xFF3BCB5A), Color(0xFF1B7F33), Color(0xFFA9F2B8)),
  TeamPalette(Color(0xFF1FC8B8), Color(0xFF0C7F75), Color(0xFFA0F3EB)),
  TeamPalette(Color(0xFF6670FF), Color(0xFF2F37B8), Color(0xFFBCC1FF)),
];

/// Visual theme of an arena.
class ArenaTheme {
  final Color outside;
  final Color wallTopLight;
  final Color wallTopDark;
  final Color wallFront;
  final Color wallLine;
  final Color wallOutline;
  final bool crates;

  const ArenaTheme({
    required this.outside,
    required this.wallTopLight,
    required this.wallTopDark,
    required this.wallFront,
    required this.wallLine,
    required this.wallOutline,
    this.crates = false,
  });
}

ArenaTheme themeFor(String mapId) {
  switch (mapId) {
    case 'maze':
      return const ArenaTheme(
        outside: Color(0xFF1C222C),
        wallTopLight: Color(0xFFC3CCD6),
        wallTopDark: Color(0xFF98A4B2),
        wallFront: Color(0xFF5A6577),
        wallLine: Color(0x55303A48),
        wallOutline: Color(0xFF1B2230),
      );
    case 'forest':
      return const ArenaTheme(
        outside: Color(0xFF14261A),
        wallTopLight: Color(0xFFE0A45C),
        wallTopDark: Color(0xFFC07F3C),
        wallFront: Color(0xFF85501F),
        wallLine: Color(0x88663A14),
        wallOutline: Color(0xFF3A220E),
        crates: true,
      );
    default:
      return const ArenaTheme(
        outside: Color(0xFF2A1E14),
        wallTopLight: Color(0xFFF1D49A),
        wallTopDark: Color(0xFFD5AE6B),
        wallFront: Color(0xFFA6713A),
        wallLine: Color(0x66704A20),
        wallOutline: Color(0xFF3B2A17),
      );
  }
}

/// Builds and owns every pre-rendered image used by the game.
class GameArt {
  /// Pixels per world unit for small sprites (characters, blades).
  static const double spriteScale = 3.0;

  final Map<String, Sprite> _bodies = {};
  late final Sprite bodyShade;
  late final Sprite shadow;
  late final Sprite glow;
  late final Sprite dot;
  final Map<String, Sprite> _blades = {};
  final Map<PowerType, Sprite> gems = {};

  // Per-map assets
  String? _mapId;
  Sprite? floor;
  final List<Sprite> walls = [];
  final List<Sprite> bushes = [];
  ArenaTheme theme = themeFor('temple');

  GameArt() {
    bodyShade = _bake(48, 48, spriteScale, 24, 24, _paintBodyShade);
    shadow = _bake(76, 44, 2, 38, 22, (c) {
      c.drawOval(
        const Rect.fromLTWH(10, 8, 56, 28),
        Paint()
          ..color = const Color(0x59000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    });
    glow = _bakePx(64, (c) {
      c.drawCircle(
        const Offset(32, 32),
        32,
        Paint()
          ..shader = const RadialGradient(
            colors: [Color(0xFFFFFFFF), Color(0x99FFFFFF), Color(0x22FFFFFF), Color(0x00FFFFFF)],
            stops: [0.0, 0.25, 0.6, 1.0],
          ).createShader(const Rect.fromLTWH(0, 0, 64, 64)),
      );
    });
    dot = _bakePx(32, (c) {
      c.drawCircle(const Offset(16, 16), 14.5, Paint()..color = const Color(0xFFFFFFFF));
    });
    for (final t in PowerType.values) {
      gems[t] = _bake(48, 48, spriteScale, 24, 24, (c) => _paintGem(c, t));
    }
  }

  void dispose() {
    for (final s in _bodies.values) {
      s.dispose();
    }
    bodyShade.dispose();
    shadow.dispose();
    glow.dispose();
    dot.dispose();
    for (final s in _blades.values) {
      s.dispose();
    }
    for (final s in gems.values) {
      s.dispose();
    }
    _disposeMap();
  }

  void _disposeMap() {
    floor?.dispose();
    floor = null;
    for (final s in walls) {
      s.dispose();
    }
    walls.clear();
    for (final s in bushes) {
      s.dispose();
    }
    bushes.clear();
  }

  // ---------------------------------------------------------------------------
  // Baking helpers
  // ---------------------------------------------------------------------------

  static Sprite _bake(double w, double h, double scale, double ax, double ay, void Function(Canvas) paint) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(scale);
    paint(c);
    final pic = rec.endRecording();
    final img = pic.toImageSync((w * scale).ceil(), (h * scale).ceil());
    pic.dispose();
    return Sprite(img, w, h, ax, ay);
  }

  /// Raw pixel-space sprite (used as an atlas texture for particles).
  static Sprite _bakePx(int size, void Function(Canvas) paint) {
    final rec = ui.PictureRecorder();
    paint(Canvas(rec));
    final pic = rec.endRecording();
    final img = pic.toImageSync(size, size);
    pic.dispose();
    return Sprite(img, size.toDouble(), size.toDouble(), size / 2, size / 2);
  }

  // ---------------------------------------------------------------------------
  // Characters
  // ---------------------------------------------------------------------------

  Sprite body(PlayerStateModel p, bool isMe) {
    final ch = getCharacterById(p.characterId).id;
    final idx = isMe ? -1 : p.colorIndex % kEnemyPalettes.length;
    return _bodies['$ch|$idx'] ??= _bake(64, 64, spriteScale, 32, 32, (c) => paintBody(c, paletteFor(p, isMe), ch));
  }

  static TeamPalette paletteFor(PlayerStateModel p, bool isMe) =>
      isMe ? kMyPalette : kEnemyPalettes[p.colorIndex % kEnemyPalettes.length];

  /// Top-down hero facing +x, centred at (32, 32) of a 64x64 box. The body
  /// wears the team palette; [characterId] picks the head / outfit.
  static void paintBody(Canvas c, TeamPalette pal, String characterId) {
    c.translate(32, 32);
    final outline = Paint()
      ..color = pal.outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeJoin = StrokeJoin.round;

    // Backpack (reads the facing direction at a glance)
    final pack = RRect.fromRectAndRadius(const Rect.fromLTWH(-27, -11, 13, 22), const Radius.circular(5));
    c.drawRRect(pack, Paint()..color = pal.dark);
    c.drawRRect(pack, outline);

    // Shoulder pads
    for (final sy in const [-1.0, 1.0]) {
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(-1, sy * 21.5), width: 20, height: 12),
        const Radius.circular(6),
      );
      c.drawRRect(
        r,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [pal.light, pal.dark],
          ).createShader(r.outerRect),
      );
      c.drawRRect(r, outline);
    }

    // Fists, slightly forward
    for (final sy in const [-1.0, 1.0]) {
      final o = Offset(12, sy * 19);
      c.drawCircle(o, 5.2, Paint()..color = _skin);
      c.drawCircle(o, 5.2, outline..strokeWidth = 2.2);
    }
    outline.strokeWidth = 2.6;

    // Main body / head
    c.drawCircle(
      Offset.zero,
      21,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.25, -0.2),
          radius: 0.9,
          colors: [pal.light, pal.base, pal.dark],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: 21)),
    );

    switch (characterId) {
      case 'ninja':
        _paintNinjaHead(c, pal);
      case 'pirate':
        _paintPirateHead(c, pal);
      case 'viking':
        _paintVikingHead(c, pal);
        _paintVikingHorns(c);
      case 'janissary':
        _paintJanissaryHead(c, pal);
      case 'sultan':
        _paintSultanHead(c, pal);
      default:
        _paintKnightHead(c, pal, outline);
    }

    c.drawCircle(Offset.zero, 21, outline);
  }

  static const Color _skin = Color(0xFFFFD7B0);
  static const Color _hair = Color(0xFF2B1B12);

  static Paint _inkLine(TeamPalette pal, [double w = 2.0]) => Paint()
    ..color = pal.outline
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  /// Two eyes looking forward (+x).
  static void _eyes(Canvas c, double x, {double gap = 5.6, bool left = true, bool right = true}) {
    for (final sy in const [-1.0, 1.0]) {
      if (sy < 0 && !left) continue;
      if (sy > 0 && !right) continue;
      c.drawOval(Rect.fromCenter(center: Offset(x, sy * gap), width: 6.0, height: 7.0), Paint()..color = Colors.white);
      c.drawCircle(Offset(x + 1.6, sy * gap), 2.0, Paint()..color = const Color(0xFF0B0F1A));
    }
  }

  /// Curled moustache at the front of the face.
  static void _moustache(Canvas c, double x, Color color, TeamPalette pal) {
    for (final sy in const [-1.0, 1.0]) {
      final m = Path()
        ..moveTo(x + 1, 0)
        ..quadraticBezierTo(x + 4, sy * 7, x - 1, sy * 13)
        ..quadraticBezierTo(x - 5, sy * 16, x - 8, sy * 12.5)
        ..quadraticBezierTo(x - 3, sy * 11.5, x - 2.5, sy * 3)
        ..close();
      c.drawPath(m, Paint()..color = color);
      c.drawPath(m, _inkLine(pal, 1.4));
    }
  }

  // --- Şövalye: the original crested helmet with a visor ---
  static void _paintKnightHead(Canvas c, TeamPalette pal, Paint outline) {
    final crest = RRect.fromRectAndRadius(const Rect.fromLTWH(-19, -3.2, 22, 6.4), const Radius.circular(3.2));
    c.drawRRect(crest, Paint()..color = pal.light.withValues(alpha: 0.9));

    final visor = RRect.fromRectAndRadius(const Rect.fromLTWH(3, -12.5, 15, 25), const Radius.circular(7.5));
    c.drawRRect(visor, Paint()..color = const Color(0xFF1C2333));
    c.drawRRect(visor, outline..strokeWidth = 2.0);
    outline.strokeWidth = 2.6;
    _eyes(c, 11.5);
    c.drawLine(
      const Offset(6, -9),
      const Offset(6, -3),
      Paint()
        ..color = const Color(0x66FFFFFF)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  // --- Ninja: dark hood with an eye slit, team-coloured headband ---
  static void _paintNinjaHead(Canvas c, TeamPalette pal) {
    // Headband tails flutter behind, over the backpack
    for (final sy in const [-1.0, 1.0]) {
      final tail = Path()
        ..moveTo(-17, sy * 2)
        ..quadraticBezierTo(-28, sy * 2, -34, sy * 9)
        ..lineTo(-37, sy * 6.5)
        ..quadraticBezierTo(-30, sy * 0.5, -17, sy * -1.5)
        ..close();
      c.drawPath(tail, Paint()..color = pal.base);
      c.drawPath(tail, _inkLine(pal, 1.6));
    }
    c.drawCircle(Offset.zero, 18.5, Paint()..color = const Color(0xFF1E2030));
    c.drawCircle(const Offset(-4, -5), 8, Paint()..color = const Color(0x22FFFFFF));
    // Eye slit
    final slit = RRect.fromRectAndRadius(const Rect.fromLTWH(7, -12, 9, 24), const Radius.circular(4.5));
    c.drawRRect(slit, Paint()..color = _skin);
    c.drawRRect(slit, _inkLine(pal, 1.4));
    // Narrow, focused eyes
    for (final sy in const [-1.0, 1.0]) {
      c.drawOval(Rect.fromCenter(center: Offset(12, sy * 5.6), width: 4.2, height: 6.4), Paint()..color = Colors.white);
      c.drawCircle(Offset(13, sy * 5.6), 1.7, Paint()..color = const Color(0xFF0B0F1A));
    }
    // Headband across the brow, knot at the back
    final band = RRect.fromRectAndRadius(const Rect.fromLTWH(-1, -18.5, 5.5, 37), const Radius.circular(2.5));
    c.drawRRect(band, Paint()..color = pal.base);
    c.drawRRect(band, _inkLine(pal, 1.4));
    c.drawCircle(const Offset(-17, 0), 3.6, Paint()..color = pal.dark);
    c.drawCircle(const Offset(-17, 0), 3.6, _inkLine(pal, 1.4));
  }

  // --- Korsan: red dotted bandana, eye patch, gold earring ---
  static void _paintPirateHead(Canvas c, TeamPalette pal) {
    const red = Color(0xFFDC2626);
    // Bandana tails at the back
    for (final sy in const [-1.0, 1.0]) {
      final tail = Path()
        ..moveTo(-16, sy * 3)
        ..quadraticBezierTo(-26, sy * 5, -31, sy * 11)
        ..lineTo(-26, sy * 12)
        ..quadraticBezierTo(-22, sy * 6, -15, sy * 6)
        ..close();
      c.drawPath(tail, Paint()..color = red);
      c.drawPath(tail, _inkLine(pal, 1.5));
    }
    // Face
    c.drawCircle(Offset.zero, 18.5, Paint()..color = _skin);
    c.drawCircle(const Offset(5, 6), 10, Paint()..color = const Color(0x22000000));
    // Bandana over the back of the head
    final cap = Path()
      ..moveTo(4, -18)
      ..quadraticBezierTo(7, 0, 4, 18)
      ..lineTo(-19, 18)
      ..lineTo(-19, -18)
      ..close();
    c.save();
    c.clipPath(Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 18.5)));
    c.drawPath(cap, Paint()..color = red);
    for (final d in const [Offset(-10, -9), Offset(-3, 4), Offset(-12, 8), Offset(-2, -12), Offset(-14, -1)]) {
      c.drawCircle(d, 1.6, Paint()..color = Colors.white);
    }
    c.drawPath(cap, _inkLine(pal, 1.6));
    c.restore();
    // Knot
    c.drawCircle(const Offset(-16, 0), 4, Paint()..color = const Color(0xFFB91C1C));
    c.drawCircle(const Offset(-16, 0), 4, _inkLine(pal, 1.4));
    // One good eye, one patch with its strap
    _eyes(c, 12, left: false);
    c.drawLine(const Offset(12, -5.6), const Offset(2, -17.5), Paint()
      ..color = const Color(0xFF111111)
      ..strokeWidth = 1.8);
    c.drawCircle(const Offset(12, -5.6), 4.2, Paint()..color = const Color(0xFF111111));
    // Stubble beard
    final beard = Path()
      ..moveTo(15, -9)
      ..quadraticBezierTo(21, 0, 15, 9)
      ..quadraticBezierTo(18, 0, 15, -9);
    c.drawPath(beard, Paint()..color = _hair.withValues(alpha: 0.75));
    // Gold earring
    c.drawCircle(const Offset(1, 18.5), 2.6, Paint()
      ..color = const Color(0xFFFACC15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6);
  }

  // --- Viking: horned helmet (horns under the shoulders) and a big beard ---
  static void _paintVikingHorns(Canvas c) {
    for (final sy in const [-1.0, 1.0]) {
      final horn = Path()
        ..moveTo(-8, sy * 10)
        ..quadraticBezierTo(-12, sy * 27, 6, sy * 30)
        ..lineTo(10, sy * 29)
        ..quadraticBezierTo(-1, sy * 22, 2, sy * 11)
        ..close();
      c.drawPath(
        horn,
        Paint()
          ..shader = LinearGradient(
            colors: const [Color(0xFFF5E9D3), Color(0xFFC9B48E)],
          ).createShader(horn.getBounds()),
      );
      c.drawPath(
        horn,
        Paint()
          ..color = const Color(0xFF3B2A17)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  static void _paintVikingHead(Canvas c, TeamPalette pal) {
    const beardC = Color(0xFFE07A2C);
    // Bushy beard poking out in front
    final beard = Path()
      ..moveTo(8, -14)
      ..quadraticBezierTo(22, -14, 27, -4)
      ..quadraticBezierTo(29, 0, 27, 4)
      ..quadraticBezierTo(22, 14, 8, 14)
      ..close();
    c.drawPath(beard, Paint()..color = beardC);
    c.drawPath(beard, _inkLine(pal, 1.8));
    final strand = Paint()
      ..color = const Color(0xFFB45309)
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    for (final y in const [-8.0, -3.0, 2.0, 7.0]) {
      c.drawLine(Offset(16, y), Offset(23, y * 1.1), strand);
    }
    // Steel helmet dome with a riveted ridge
    c.drawCircle(
      const Offset(-2, 0),
      16,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.35),
          colors: [Color(0xFFE2E8F0), Color(0xFF94A3B8), Color(0xFF475569)],
          stops: [0.0, 0.5, 1.0],
        ).createShader(Rect.fromCircle(center: const Offset(-2, 0), radius: 16)),
    );
    c.drawCircle(const Offset(-2, 0), 16, _inkLine(pal, 1.8));
    final ridge = RRect.fromRectAndRadius(const Rect.fromLTWH(-18, -2.6, 30, 5.2), const Radius.circular(2.6));
    c.drawRRect(ridge, Paint()..color = const Color(0xFF64748B));
    c.drawRRect(ridge, _inkLine(pal, 1.2));
    for (final x in const [-12.0, -4.0, 4.0]) {
      c.drawCircle(Offset(x, 0), 1.2, Paint()..color = const Color(0xFFE2E8F0));
    }
    // Eyes peek out under the helmet rim
    _eyes(c, 15, gap: 6.2);
  }

  // --- Yeniçeri: tall white börk with the cloth falling down the back,
  // gold spoon holder at the front, curled moustache ---
  static void _paintJanissaryHead(Canvas c, TeamPalette pal) {
    const felt = Color(0xFFF8F5EE);
    const feltShade = Color(0xFFD6D0C2);
    const gold = Color(0xFFFACC15);
    // Face at the front
    c.drawCircle(Offset.zero, 18.5, Paint()..color = _skin);
    // The long flap (yatırtma) draped down the back
    final flap = Path()
      ..moveTo(-6, -10)
      ..quadraticBezierTo(-26, -12, -38, -6)
      ..quadraticBezierTo(-41, 0, -38, 6)
      ..quadraticBezierTo(-26, 12, -6, 10)
      ..close();
    c.drawPath(
      flap,
      Paint()
        ..shader = const LinearGradient(colors: [feltShade, felt]).createShader(flap.getBounds()),
    );
    c.drawPath(flap, _inkLine(pal, 1.8));
    c.drawLine(const Offset(-14, 0), const Offset(-36, 0), Paint()
      ..color = feltShade
      ..strokeWidth = 1.4);
    // Börk crown seen from above, with a gold band
    c.drawCircle(
      const Offset(-6, 0),
      12.5,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.3),
          colors: [Colors.white, felt, feltShade],
          stops: [0.0, 0.6, 1.0],
        ).createShader(Rect.fromCircle(center: const Offset(-6, 0), radius: 12.5)),
    );
    c.drawCircle(const Offset(-6, 0), 12.5, Paint()
      ..color = gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4);
    c.drawCircle(const Offset(-6, 0), 13.8, _inkLine(pal, 1.4));
    // Gold spoon holder (kaşıklık) on the front of the börk
    final holder = RRect.fromRectAndRadius(const Rect.fromLTWH(2, -4, 7, 8), const Radius.circular(2));
    c.drawRRect(holder, Paint()..color = gold);
    c.drawRRect(holder, _inkLine(pal, 1.2));
    c.drawOval(Rect.fromCenter(center: const Offset(1, 0), width: 5, height: 3.4), Paint()..color = const Color(0xFFCA8A04));
    _eyes(c, 12.5, gap: 5.4);
    _moustache(c, 20, _hair, pal);
  }

  // --- Sultan: big white turban, ruby with a feather plume, black beard ---
  static void _paintSultanHead(Canvas c, TeamPalette pal) {
    const cloth = Color(0xFFFFFBEB);
    const clothShade = Color(0xFFE7DCC0);
    const gold = Color(0xFFFACC15);
    // Face and beard at the front
    c.drawCircle(Offset.zero, 18.5, Paint()..color = _skin);
    final beard = Path()
      ..moveTo(14, -10)
      ..quadraticBezierTo(24, -6, 25, 0)
      ..quadraticBezierTo(24, 6, 14, 10)
      ..quadraticBezierTo(18, 0, 14, -10);
    c.drawPath(beard, Paint()..color = _hair);
    c.drawPath(beard, _inkLine(pal, 1.2));
    // Turban: a fat round wrap with folds spiralling around it
    const tc = Offset(-3, 0);
    c.drawCircle(tc, 17.5, Paint()..color = clothShade);
    c.drawCircle(
      tc,
      16.5,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.35),
          colors: [Colors.white, cloth, clothShade],
          stops: [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: tc, radius: 16.5)),
    );
    final fold = Paint()
      ..color = const Color(0xFFCFC2A0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 4; i++) {
      final r = 5.0 + i * 3.2;
      c.drawArc(Rect.fromCircle(center: tc, radius: r), -2.4 + i * 0.6, 2.6, false, fold);
    }
    c.drawCircle(tc, 17.5, _inkLine(pal, 1.6));
    // Feather plume (sorguç) sweeping back over the turban
    final plume = Path()
      ..moveTo(9, 0)
      ..quadraticBezierTo(0, -12, -14, -10)
      ..quadraticBezierTo(-4, -6, 9, 2)
      ..close();
    c.drawPath(plume, Paint()..color = pal.light);
    c.drawPath(plume, _inkLine(pal, 1.2));
    // Ruby in a gold setting at the front
    c.drawCircle(const Offset(10, 0), 4.6, Paint()..color = gold);
    c.drawCircle(const Offset(10, 0), 4.6, _inkLine(pal, 1.2));
    c.drawCircle(const Offset(10, 0), 2.6, Paint()..color = const Color(0xFFDC2626));
    c.drawCircle(const Offset(9.2, -0.9), 0.9, Paint()..color = Colors.white);
    _eyes(c, 15.5, gap: 5.0);
  }

  /// Fixed lighting drawn un-rotated over the body: highlight top-left,
  /// shade bottom-right, so the light source stays put while turning.
  static void _paintBodyShade(Canvas c) {
    c.translate(24, 24);
    const rect = Rect.fromLTWH(-21, -21, 42, 42);
    c.drawCircle(
      Offset.zero,
      19.8,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.45, -0.5),
          radius: 1.15,
          colors: [Color(0x55FFFFFF), Color(0x00FFFFFF), Color(0x00000000), Color(0x40000000)],
          stops: [0.0, 0.35, 0.6, 1.0],
        ).createShader(rect),
    );
    c.save();
    c.translate(-8, -10);
    c.rotate(-0.6);
    c.drawOval(const Rect.fromLTWH(-5, -2.6, 10, 5.2), Paint()..color = const Color(0x8CFFFFFF));
    c.restore();
  }

  // ---------------------------------------------------------------------------
  // Blades
  // ---------------------------------------------------------------------------

  Sprite blade(BladeSpec spec) => _blades[spec.id] ??= _bake(64, 44, spriteScale, 30, 22, (c) => paintBlade(c, spec));

  /// Size of the box [paintBlade] draws into; the spin axis sits at (30, 22).
  static const Size bladeBox = Size(64, 44);

  /// Paints [spec]'s blade into a [bladeBox]-sized box (also used by the shop).
  static void paintBlade(Canvas c, BladeSpec spec) {
    switch (spec.kind) {
      case BladeKind.boomerang:
        _paintBoomerang(c, spec);
      case BladeKind.chain:
        _paintKunai(c, spec);
      case BladeKind.shuriken:
        _paintShuriken(c, spec);
      case BladeKind.slap:
        _paintSlapHand(c, spec);
      case BladeKind.straight:
        _paintBlade(c, spec);
    }
  }

  /// Four-pointed ninja star centred on its spin axis.
  static void _paintShuriken(Canvas c, BladeSpec spec) {
    c.translate(30, 22);
    const outer = 19.5;
    const inner = 6.2;
    final star = Path();
    for (int i = 0; i < 8; i++) {
      final a = i * math.pi / 4 - math.pi / 2;
      // Tips swept slightly so the star reads as spinning
      final r = i.isEven ? outer : inner;
      final sweep = i.isEven ? 0.0 : 0.22;
      final p = Offset(math.cos(a + sweep) * r, math.sin(a + sweep) * r);
      if (i == 0) {
        star.moveTo(p.dx, p.dy);
      } else {
        star.lineTo(p.dx, p.dy);
      }
    }
    star.close();
    final rect = star.getBounds();
    c.drawPath(
      star,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, spec.bladeColor, Color.lerp(spec.bladeColor, const Color(0xFF334155), 0.55)!],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(rect),
    );
    // Sharpened edges: a coloured bevel along one side of each point
    final bevel = Paint()
      ..color = spec.edgeColor
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 4; i++) {
      final a = i * math.pi / 2 - math.pi / 2;
      c.drawLine(
        Offset(math.cos(a) * (outer - 3), math.sin(a) * (outer - 3)),
        Offset(math.cos(a + 0.5) * (inner + 1), math.sin(a + 0.5) * (inner + 1)),
        bevel,
      );
    }
    c.drawPath(
      star,
      Paint()
        ..color = _ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round,
    );
    // Centre hole
    c.drawCircle(Offset.zero, 3.6, Paint()..color = spec.edgeColor);
    c.drawCircle(Offset.zero, 2.0, Paint()..color = _ink);
    c.drawCircle(
      Offset.zero,
      3.6,
      Paint()
        ..color = _ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  static const Color _ink = Color(0xFF111827);

  /// Two-armed boomerang centred on its spin axis.
  static void _paintBoomerang(Canvas c, BladeSpec spec) {
    c.translate(30, 22);
    final body = Path()
      ..moveTo(14, -19)
      ..quadraticBezierTo(-8, -18, -17, 0)
      ..quadraticBezierTo(-8, 18, 14, 19)
      ..quadraticBezierTo(22, 14, 12, 7.5)
      ..quadraticBezierTo(2, 5.5, -2, 0)
      ..quadraticBezierTo(2, -5.5, 12, -7.5)
      ..quadraticBezierTo(22, -14, 14, -19)
      ..close();
    final hsl = HSLColor.fromColor(spec.edgeColor);
    final light = hsl.withLightness((hsl.lightness + 0.2).clamp(0.0, 0.9)).toColor();
    final dark = hsl.withLightness((hsl.lightness - 0.2).clamp(0.05, 1.0)).toColor();
    c.drawPath(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light, spec.edgeColor, dark],
        ).createShader(body.getBounds()),
    );
    // Painted stripes across each arm
    final stripe = Paint()
      ..color = spec.bladeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    c.drawLine(const Offset(5, -15.5), const Offset(7, -8.5), stripe);
    c.drawLine(const Offset(5, 15.5), const Offset(7, 8.5), stripe);
    c.drawLine(const Offset(-8, -10.5), const Offset(-3, -4.5), stripe);
    c.drawLine(const Offset(-8, 10.5), const Offset(-3, 4.5), stripe);
    // Highlight along the leading edge
    c.drawPath(
      Path()
        ..moveTo(11, -16.5)
        ..quadraticBezierTo(-5, -15, -13, -1),
      Paint()
        ..color = const Color(0x99FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
    c.drawPath(
      body,
      Paint()
        ..color = _ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round,
    );
  }

  /// Open slapping hand seen from above: fingers point along +x, the wrist
  /// (where the stretchy arm attaches) is at the back, thumb to one side.
  static void _paintSlapHand(Canvas c, BladeSpec spec) {
    c.translate(30, 22);
    final skin = spec.bladeColor;
    final hsl = HSLColor.fromColor(skin);
    final shade = hsl.withLightness((hsl.lightness - 0.16).clamp(0.05, 1.0)).toColor();
    final ink = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color.lerp(skin, Colors.white, 0.35)!, skin, shade],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(const Rect.fromLTWH(-16, -16, 44, 32));

    // Four fingers, slightly fanned, longest in the middle
    const fingers = [
      (y: -9.0, len: 15.0, a: -0.14),
      (y: -3.0, len: 18.0, a: -0.04),
      (y: 3.0, len: 17.0, a: 0.05),
      (y: 8.6, len: 13.0, a: 0.15),
    ];
    for (final f in fingers) {
      c.save();
      c.translate(6, f.y);
      c.rotate(f.a);
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(-2, -2.9, f.len + 2, 5.8), const Radius.circular(2.9));
      c.drawRRect(r, fill);
      c.drawRRect(r, ink);
      c.restore();
    }
    // Thumb, sticking out sideways
    c.save();
    c.translate(-2, -9);
    c.rotate(-0.95);
    final thumb = RRect.fromRectAndRadius(const Rect.fromLTWH(-1, -3.1, 13, 6.2), const Radius.circular(3.1));
    c.drawRRect(thumb, fill);
    c.drawRRect(thumb, ink);
    c.restore();
    // Palm over the finger roots
    final palm = RRect.fromRectAndRadius(const Rect.fromLTWH(-9, -11, 18, 22), const Radius.circular(7));
    c.drawRRect(palm, fill);
    c.drawRRect(palm, ink);
    // Knuckle creases
    final crease = Paint()
      ..color = shade
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    c.drawLine(const Offset(5, -7), const Offset(5, 7), crease);
    // Red-hot glow on the palm: this hand means business
    c.drawCircle(const Offset(0, 0), 5, Paint()..color = spec.edgeColor.withValues(alpha: 0.35));
  }

  /// Chain kunai: the tip points along +x, the chain ring sits at the back.
  static void _paintKunai(Canvas c, BladeSpec spec) {
    c.translate(30, 22);
    final head = Path()
      ..moveTo(27, 0)
      ..quadraticBezierTo(14, -9, 2, -8)
      ..lineTo(-1, 0)
      ..lineTo(2, 8)
      ..quadraticBezierTo(14, 9, 27, 0)
      ..close();
    final hsl = HSLColor.fromColor(spec.edgeColor);
    final dark = hsl.withLightness((hsl.lightness - 0.22).clamp(0.05, 1.0)).toColor();
    c.drawPath(
      head,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, spec.bladeColor, Color.lerp(spec.bladeColor, const Color(0xFF475569), 0.5)!],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(head.getBounds()),
    );
    // Centre ridge
    c.drawLine(
      const Offset(24, 0),
      const Offset(1, 0),
      Paint()
        ..color = spec.edgeColor
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
    c.drawPath(
      head,
      Paint()
        ..color = _ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round,
    );
    // Wrapped grip
    final grip = RRect.fromRectAndRadius(const Rect.fromLTWH(-14, -3.4, 14, 6.8), const Radius.circular(2));
    c.drawRRect(grip, Paint()..color = dark);
    final wrap = Paint()
      ..color = spec.edgeColor
      ..strokeWidth = 1.6;
    for (double x = -12; x < 0; x += 3.5) {
      c.drawLine(Offset(x, -3.2), Offset(x + 2, 3.2), wrap);
    }
    c.drawRRect(
      grip,
      Paint()
        ..color = _ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
    // Pommel ring the chain hooks into
    c.drawCircle(
      const Offset(-19, 0),
      4.6,
      Paint()
        ..color = const Color(0xFFCBD5E1)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2,
    );
    c.drawCircle(
      const Offset(-19, 0),
      4.6,
      Paint()
        ..color = _ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  static void _paintBlade(Canvas c, BladeSpec spec) {
    c.translate(30, 22);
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
    final bounds = edge.getBounds();
    final hsl = HSLColor.fromColor(spec.edgeColor);
    final edgeLight = hsl.withLightness((hsl.lightness + 0.22).clamp(0.0, 0.92)).toColor();
    final edgeDark = hsl.withLightness((hsl.lightness - 0.18).clamp(0.05, 1.0)).toColor();

    c.drawPath(
      edge,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [edgeLight, spec.edgeColor, edgeDark],
        ).createShader(bounds),
    );
    c.drawPath(
      core,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, spec.bladeColor, Color.lerp(spec.bladeColor, const Color(0xFF475569), 0.45)!],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(core.getBounds()),
    );
    c.drawPath(
      edge,
      Paint()
        ..color = const Color(0xFF111827)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round,
    );
    // Sharp-edge glint
    c.drawPath(
      Path()
        ..moveTo(20, -2.5)
        ..quadraticBezierTo(6, -12.5, -10, -9),
      Paint()
        ..color = const Color(0xB3FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
    // Grip rivet
    c.drawCircle(const Offset(-6, 0), 4.2, Paint()..color = const Color(0xFFFACC15));
    c.drawCircle(const Offset(-7, -1), 1.5, Paint()..color = const Color(0xCCFFFFFF));
    c.drawCircle(
      const Offset(-6, 0),
      4.2,
      Paint()
        ..color = const Color(0xFF111827)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
  }

  // ---------------------------------------------------------------------------
  // Power-up gems
  // ---------------------------------------------------------------------------

  static void _paintGem(Canvas c, PowerType t) {
    c.translate(24, 24);
    final Color base;
    switch (t) {
      case PowerType.damage:
        base = const Color(0xFFFF7A1A);
        break;
      case PowerType.heal:
        base = const Color(0xFF22C55E);
        break;
      case PowerType.shield:
        base = const Color(0xFF38BDF8);
        break;
    }
    final hsl = HSLColor.fromColor(base);
    final light = hsl.withLightness((hsl.lightness + 0.25).clamp(0.0, 0.95)).toColor();
    final dark = hsl.withLightness((hsl.lightness - 0.2).clamp(0.05, 1.0)).toColor();

    // Hexagonal crystal
    final hex = Path();
    for (int i = 0; i < 6; i++) {
      final a = -math.pi / 2 + i * math.pi / 3;
      final p = Offset(math.cos(a) * 18, math.sin(a) * 18);
      if (i == 0) {
        hex.moveTo(p.dx, p.dy);
      } else {
        hex.lineTo(p.dx, p.dy);
      }
    }
    hex.close();
    c.drawPath(
      hex,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.4),
          colors: [light, base, dark],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(const Rect.fromLTWH(-18, -18, 36, 36)),
    );
    // Facets
    final facet = Paint()
      ..color = const Color(0x33FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (int i = 0; i < 6; i++) {
      final a = -math.pi / 2 + i * math.pi / 3;
      c.drawLine(Offset.zero, Offset(math.cos(a) * 18, math.sin(a) * 18), facet);
    }
    c.drawPath(
      hex,
      Paint()
        ..color = const Color(0xFF111827)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeJoin = StrokeJoin.round,
    );

    // White icon with dark outline
    final icon = Path();
    switch (t) {
      case PowerType.damage: // lightning bolt
        icon
          ..moveTo(2.5, -11)
          ..lineTo(-6.5, 1.5)
          ..lineTo(-0.5, 1.5)
          ..lineTo(-3, 11)
          ..lineTo(6.5, -2)
          ..lineTo(0.5, -2)
          ..close();
        break;
      case PowerType.heal: // plus
        icon.addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-3.2, -10, 6.4, 20), const Radius.circular(2)));
        icon.addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-10, -3.2, 20, 6.4), const Radius.circular(2)));
        break;
      case PowerType.shield:
        icon
          ..moveTo(0, -11)
          ..lineTo(9, -7)
          ..quadraticBezierTo(9, 6, 0, 11)
          ..quadraticBezierTo(-9, 6, -9, -7)
          ..close();
        break;
    }
    c.drawPath(
      icon,
      Paint()
        ..color = const Color(0xFF111827)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeJoin = StrokeJoin.round,
    );
    c.drawPath(icon, Paint()..color = Colors.white);
    // Gloss
    c.drawOval(const Rect.fromLTWH(-11, -14, 10, 6), Paint()..color = const Color(0x66FFFFFF));
  }

  // ---------------------------------------------------------------------------
  // Arena (floor, walls, bushes) — rebuilt only when the map changes
  // ---------------------------------------------------------------------------

  void ensureMap(MapConfigData map, double floorScale) {
    if (_mapId == map.id && floor != null) return;
    _disposeMap();
    _mapId = map.id;
    theme = themeFor(map.id);

    floor = _bake(kWorldWidth, kWorldHeight, floorScale, 0, 0, (c) => _paintFloor(c, map, theme));

    final wallScale = math.min(floorScale * 1.25, 2.5);
    for (final w in map.walls) {
      walls.add(_bake(w.w + 16, w.h + 16, wallScale, 8, 8, (c) {
        c.translate(8, 8);
        _paintWall(c, w.w, w.h, theme, w.x.toInt() * 31 + w.y.toInt());
      }));
    }
    for (final b in map.bushes) {
      final s = b.r + 14;
      bushes.add(_bake(s * 2, s * 2, wallScale, s, s, (c) {
        c.translate(s, s);
        _paintBush(c, b, map.id);
      }));
    }
  }

  static final Map<String, ui.Image> _previews = {};

  /// Whole-arena picture (floor, walls, bushes) [width] pixels wide, used as
  /// the lobby backdrop and on the arena tiles. Cached per map.
  static ui.Image mapPreview(MapConfigData map, {double width = 1024}) {
    final key = '${map.id}@${width.round()}';
    final cached = _previews[key];
    if (cached != null) return cached;
    final scale = width / kWorldWidth;
    final theme = themeFor(map.id);
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(scale);
    _paintFloor(c, map, theme);
    for (final w in map.walls) {
      c.save();
      c.translate(w.x, w.y);
      _paintWall(c, w.w, w.h, theme, w.x.toInt() * 31 + w.y.toInt());
      c.restore();
    }
    for (final b in map.bushes) {
      c.save();
      c.translate(b.x, b.y);
      _paintBush(c, b, map.id);
      c.restore();
    }
    final pic = rec.endRecording();
    final img = pic.toImageSync(width.ceil(), (kWorldHeight * scale).ceil());
    pic.dispose();
    return _previews[key] = img;
  }

  static void _paintFloor(Canvas c, MapConfigData map, ArenaTheme theme) {
    final rnd = math.Random(map.id.hashCode);
    const world = Rect.fromLTWH(0, 0, kWorldWidth, kWorldHeight);

    switch (map.id) {
      case 'forest':
        _paintGrass(c, rnd);
        break;
      case 'maze':
        _paintTiles(
          c,
          rnd,
          base: const Color(0xFF8B96A3),
          a: const Color(0xFF99A5B2),
          b: const Color(0xFF7B8794),
          grout: const Color(0x66323B47),
          speck: const Color(0x22000000),
        );
        _paintMoss(c, rnd);
        break;
      default:
        _paintTiles(
          c,
          rnd,
          base: const Color(0xFFE3C48A),
          a: const Color(0xFFEDD39F),
          b: const Color(0xFFD7B676),
          grout: const Color(0x5A9A6B33),
          speck: const Color(0x228A5A22),
        );
        _paintSandDrift(c, rnd);
    }

    _paintCenterpiece(c, map.id);

    // Soft contact shadows under walls and bushes (ambient occlusion)
    final ao = Paint()
      ..color = const Color(0x55000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);
    for (final w in map.walls) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w.x - 2, w.y + 8, w.w + 10, w.h + 6), const Radius.circular(14)), ao);
    }
    final bushAo = Paint()
      ..color = const Color(0x4D000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    for (final b in map.bushes) {
      c.drawOval(Rect.fromCenter(center: Offset(b.x + 4, b.y + b.r * 0.35), width: b.r * 2.1, height: b.r * 1.5), bushAo);
    }

    _paintPerimeter(c, theme, rnd);

    // Gentle edge darkening so the arena reads as a lit stage
    c.drawRect(
      world,
      Paint()
        ..shader = const RadialGradient(
          radius: 0.75,
          colors: [Color(0x00000000), Color(0x00000000), Color(0x26000000)],
          stops: [0.0, 0.6, 1.0],
        ).createShader(world),
    );
  }

  static void _paintTiles(
    Canvas c,
    math.Random rnd, {
    required Color base,
    required Color a,
    required Color b,
    required Color grout,
    required Color speck,
  }) {
    c.drawRect(const Rect.fromLTWH(0, 0, kWorldWidth, kWorldHeight), Paint()..color = base);
    const t = kTileSize;
    final cols = (kWorldWidth / t).ceil();
    final rows = (kWorldHeight / t).ceil();
    final fill = Paint();
    final hl = Paint()
      ..color = const Color(0x40FFFFFF)
      ..strokeWidth = 2;
    final sh = Paint()
      ..color = const Color(0x22000000)
      ..strokeWidth = 2;
    final groutP = Paint()
      ..color = grout
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final crack = Paint()
      ..color = const Color(0x40000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    for (int r = 0; r < rows; r++) {
      for (int col = 0; col < cols; col++) {
        final x = col * t;
        final y = r * t;
        final checker = ((r + col) & 1) == 1 ? 0.35 : 0.0;
        fill.color = Color.lerp(a, b, (rnd.nextDouble() * 0.65 + checker).clamp(0.0, 1.0))!;
        final rect = Rect.fromLTWH(x + 1.5, y + 1.5, t - 3, t - 3);
        c.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)), fill);
        // Bevel
        c.drawLine(Offset(rect.left + 3, rect.top + 1), Offset(rect.right - 3, rect.top + 1), hl);
        c.drawLine(Offset(rect.left + 1, rect.top + 3), Offset(rect.left + 1, rect.bottom - 3), hl);
        c.drawLine(Offset(rect.left + 3, rect.bottom - 1), Offset(rect.right - 3, rect.bottom - 1), sh);
        c.drawLine(Offset(rect.right - 1, rect.top + 3), Offset(rect.right - 1, rect.bottom - 3), sh);
        c.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)), groutP);

        if (rnd.nextDouble() < 0.14) {
          final path = Path();
          var px = x + 10 + rnd.nextDouble() * (t - 20);
          var py = y + 10 + rnd.nextDouble() * (t - 20);
          path.moveTo(px, py);
          for (int i = 0; i < 3; i++) {
            px += (rnd.nextDouble() - 0.5) * 22;
            py += (rnd.nextDouble() - 0.5) * 22;
            path.lineTo(px.clamp(x + 4, x + t - 4), py.clamp(y + 4, y + t - 4));
          }
          c.drawPath(path, crack);
        }
      }
    }

    final sp = Paint()..color = speck;
    for (int i = 0; i < 1100; i++) {
      c.drawCircle(
        Offset(rnd.nextDouble() * kWorldWidth, rnd.nextDouble() * kWorldHeight),
        0.6 + rnd.nextDouble() * 1.1,
        sp,
      );
    }
  }

  static void _paintSandDrift(Canvas c, math.Random rnd) {
    final light = Paint()
      ..color = const Color(0x24FFF4D6)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22);
    final dark = Paint()
      ..color = const Color(0x1C8A5A22)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26);
    for (int i = 0; i < 34; i++) {
      c.drawOval(
        Rect.fromCenter(
          center: Offset(rnd.nextDouble() * kWorldWidth, rnd.nextDouble() * kWorldHeight),
          width: 80 + rnd.nextDouble() * 160,
          height: 40 + rnd.nextDouble() * 80,
        ),
        i.isEven ? light : dark,
      );
    }
    // Small pebbles
    final pebble = Paint()..color = const Color(0xFFB99A68);
    final pebbleHl = Paint()..color = const Color(0x88FFF1D0);
    for (int i = 0; i < 70; i++) {
      final o = Offset(60 + rnd.nextDouble() * (kWorldWidth - 120), 60 + rnd.nextDouble() * (kWorldHeight - 120));
      final r = 2.0 + rnd.nextDouble() * 3;
      c.drawOval(Rect.fromCenter(center: o, width: r * 2.2, height: r * 1.6), pebble);
      c.drawCircle(o.translate(-r * 0.3, -r * 0.3), r * 0.35, pebbleHl);
    }
  }

  static void _paintMoss(Canvas c, math.Random rnd) {
    final moss = Paint()
      ..color = const Color(0x553E8E3A)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14);
    final wet = Paint()
      ..color = const Color(0x22101820)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20);
    for (int i = 0; i < 40; i++) {
      c.drawOval(
        Rect.fromCenter(
          center: Offset(rnd.nextDouble() * kWorldWidth, rnd.nextDouble() * kWorldHeight),
          width: 40 + rnd.nextDouble() * 110,
          height: 25 + rnd.nextDouble() * 60,
        ),
        i % 3 == 0 ? wet : moss,
      );
    }
    final tuft = Paint()
      ..color = const Color(0xFF4F9A3E)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 160; i++) {
      final x = rnd.nextDouble() * kWorldWidth;
      final y = rnd.nextDouble() * kWorldHeight;
      c.drawLine(Offset(x, y), Offset(x - 2, y - 5), tuft);
      c.drawLine(Offset(x, y), Offset(x + 2.5, y - 4.5), tuft);
    }
  }

  static void _paintGrass(Canvas c, math.Random rnd) {
    c.drawRect(const Rect.fromLTWH(0, 0, kWorldWidth, kWorldHeight), Paint()..color = const Color(0xFF5FAE41));
    final light = Paint()
      ..color = const Color(0x3398E070)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28);
    final dark = Paint()
      ..color = const Color(0x332B6B1E)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 30);
    for (int i = 0; i < 70; i++) {
      final r = 30 + rnd.nextDouble() * 70;
      c.drawCircle(Offset(rnd.nextDouble() * kWorldWidth, rnd.nextDouble() * kWorldHeight), r, i.isEven ? light : dark);
    }

    // Grass blades
    final bladeA = Paint()
      ..color = const Color(0xFF4A9632)
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round;
    final bladeB = Paint()
      ..color = const Color(0xFF86CF5E)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 900; i++) {
      final x = rnd.nextDouble() * kWorldWidth;
      final y = rnd.nextDouble() * kWorldHeight;
      final p = i % 3 == 0 ? bladeB : bladeA;
      c.drawLine(Offset(x, y), Offset(x - 2.5, y - 6), p);
      c.drawLine(Offset(x, y), Offset(x + 0.5, y - 7.5), p);
      c.drawLine(Offset(x, y), Offset(x + 3, y - 5.5), p);
    }

    // Flowers
    const petals = [Color(0xFFFFFFFF), Color(0xFFFDE047), Color(0xFFF9A8D4), Color(0xFFC4B5FD)];
    for (int i = 0; i < 110; i++) {
      final o = Offset(rnd.nextDouble() * kWorldWidth, rnd.nextDouble() * kWorldHeight);
      final col = Paint()..color = petals[rnd.nextInt(petals.length)];
      for (int k = 0; k < 5; k++) {
        final a = k * math.pi * 2 / 5;
        c.drawCircle(o.translate(math.cos(a) * 2.6, math.sin(a) * 2.6), 2.1, col);
      }
      c.drawCircle(o, 1.6, Paint()..color = const Color(0xFFF59E0B));
    }
  }

  static void _paintCenterpiece(Canvas c, String mapId) {
    const center = Offset(kWorldWidth / 2, kWorldHeight / 2);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = const Color(0x55000000);

    if (mapId == 'forest') {
      // Trodden dirt clearing
      c.drawCircle(
        center,
        150,
        Paint()
          ..color = const Color(0xFFB88D57)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      );
      c.drawCircle(center, 128, Paint()..color = const Color(0xFFC39A63));
      final rnd = math.Random(7);
      final pebble = Paint()..color = const Color(0xFF9C7A4C);
      for (int i = 0; i < 60; i++) {
        final a = rnd.nextDouble() * math.pi * 2;
        final d = rnd.nextDouble() * 120;
        c.drawCircle(center.translate(math.cos(a) * d, math.sin(a) * d), 1.2 + rnd.nextDouble() * 2, pebble);
      }
      return;
    }

    final isMaze = mapId == 'maze';
    final ringA = isMaze ? const Color(0xFF5E7BA0) : const Color(0xFFC2703D);
    final ringB = isMaze ? const Color(0xFF3F5878) : const Color(0xFF3E9C93);
    final gold = isMaze ? const Color(0xFF9FB8D8) : const Color(0xFFE8B84A);
    final plate = isMaze ? const Color(0xFF768392) : const Color(0xFFD1A869);

    c.drawCircle(center, 122, Paint()..color = plate);
    c.drawCircle(center, 122, line);
    c.drawCircle(
      center,
      104,
      Paint()
        ..color = ringA
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12,
    );
    // Mosaic tesserae on the ring
    final tess = Paint()..color = const Color(0x40FFFFFF);
    for (int i = 0; i < 36; i++) {
      final a = i * math.pi * 2 / 36;
      c.drawCircle(center.translate(math.cos(a) * 104, math.sin(a) * 104), 2.2, tess);
    }
    c.drawCircle(center, 80, Paint()..color = ringB);
    // Sun rays
    final ray = Path();
    for (int i = 0; i < 16; i++) {
      final a = i * math.pi * 2 / 16;
      final r = i.isEven ? 76.0 : 56.0;
      final p = center.translate(math.cos(a) * r, math.sin(a) * r);
      final a1 = a + math.pi / 16;
      final p1 = center.translate(math.cos(a1) * 34, math.sin(a1) * 34);
      if (i == 0) {
        ray.moveTo(p.dx, p.dy);
      } else {
        ray.lineTo(p.dx, p.dy);
      }
      ray.lineTo(p1.dx, p1.dy);
    }
    ray.close();
    c.drawPath(ray, Paint()..color = gold);
    c.drawPath(ray, line..strokeWidth = 1.5);
    c.drawCircle(center, 30, Paint()..color = ringA);
    c.drawCircle(center, 30, line..strokeWidth = 2.5);
    c.drawCircle(center, 80, line);
  }

  static void _paintPerimeter(Canvas c, ArenaTheme th, math.Random rnd) {
    const t = kBoundaryPad;
    const w = kWorldWidth;
    const h = kWorldHeight;
    final top = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [th.wallTopLight, th.wallTopDark],
      ).createShader(const Rect.fromLTWH(0, 0, w, t));
    final side = Paint()..color = th.wallTopDark;
    final front = Paint()..color = th.wallFront;
    final joint = Paint()
      ..color = th.wallLine
      ..strokeWidth = 2;
    final outline = Paint()
      ..color = th.wallOutline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    // Inner shadow cast onto the floor by the north wall
    c.drawRect(
      const Rect.fromLTWH(t, t, w - t * 2, 26),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x55000000), Color(0x00000000)],
        ).createShader(const Rect.fromLTWH(t, t, w - t * 2, 26)),
    );

    // Top/bottom/left/right caps
    c.drawRect(const Rect.fromLTWH(0, 0, w, t - 14), top);
    c.drawRect(const Rect.fromLTWH(0, t - 14, w, 14), front); // north wall front face
    c.drawRect(const Rect.fromLTWH(0, h - t, w, t), side);
    c.drawRect(const Rect.fromLTWH(0, 0, t, h), side);
    c.drawRect(const Rect.fromLTWH(w - t, 0, t, h), side);
    c.drawRect(const Rect.fromLTWH(0, h - t, w, 5), Paint()..color = const Color(0x33FFFFFF));

    // Brick joints
    for (double x = 0; x < w; x += 46) {
      c.drawLine(Offset(x, 0), Offset(x, t - 14), joint);
      c.drawLine(Offset(x + 23, t - 14), Offset(x + 23, t), joint);
      c.drawLine(Offset(x + 23, h - t), Offset(x + 23, h), joint);
    }
    for (double y = 0; y < h; y += 46) {
      c.drawLine(Offset(0, y), Offset(t, y), joint);
      c.drawLine(Offset(w - t, y), Offset(w, y), joint);
    }

    c.drawRect(const Rect.fromLTWH(t, t, w - t * 2, h - t * 2), outline);
    c.drawLine(const Offset(0, t - 14), const Offset(w, t - 14), outline..strokeWidth = 2);
  }

  static void _paintWall(Canvas c, double w, double h, ArenaTheme th, int seed) {
    final rnd = math.Random(seed);
    const bevel = 20.0;
    final topH = math.max(16.0, h - bevel);
    final body = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), const Radius.circular(10));
    final topRect = Rect.fromLTWH(0, 0, w, topH);
    final topFace = RRect.fromRectAndCorners(
      topRect,
      topLeft: const Radius.circular(10),
      topRight: const Radius.circular(10),
      bottomLeft: const Radius.circular(4),
      bottomRight: const Radius.circular(4),
    );

    // Front face with vertical shading
    c.drawRRect(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [th.wallFront, Color.lerp(th.wallFront, Colors.black, 0.35)!],
        ).createShader(Rect.fromLTWH(0, topH, w, bevel)),
    );
    final joint = Paint()
      ..color = th.wallLine
      ..strokeWidth = 2;
    for (double x = 18; x < w - 6; x += 26) {
      c.drawLine(Offset(x, topH + 3), Offset(x, h - 3), joint);
    }

    // Top face
    c.drawRRect(
      topFace,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [th.wallTopLight, th.wallTopDark],
        ).createShader(topRect),
    );

    if (th.crates) {
      // Wooden crate: planks and a cross brace
      final plank = Paint()
        ..color = th.wallLine
        ..strokeWidth = 2;
      for (double y = 16; y < topH - 4; y += 16) {
        c.drawLine(Offset(6, y), Offset(w - 6, y), plank);
      }
      final frame = Paint()
        ..color = Color.lerp(th.wallFront, Colors.black, 0.1)!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7;
      c.drawRRect(RRect.fromRectAndRadius(topRect.deflate(4.5), const Radius.circular(6)), frame);
      c.drawLine(Offset(9, 9), Offset(w - 9, topH - 9), frame);
      final nail = Paint()..color = const Color(0xFF5B5146);
      for (final o in [Offset(8, 8), Offset(w - 8, 8), Offset(8, topH - 8), Offset(w - 8, topH - 8)]) {
        c.drawCircle(o, 2.2, nail);
      }
    } else {
      // Stone blocks with staggered joints
      for (double y = 22; y < topH - 4; y += 22) {
        c.drawLine(Offset(4, y), Offset(w - 4, y), joint);
      }
      int row = 0;
      for (double y = 0; y < topH - 4; y += 22) {
        final off = row.isEven ? 0.0 : 17.0;
        for (double x = 34 + off; x < w - 8; x += 34) {
          c.drawLine(Offset(x, y + 3), Offset(x, math.min(y + 19, topH - 3)), joint);
        }
        row++;
      }
      // Chips and cracks
      final chip = Paint()
        ..color = const Color(0x33000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      for (int i = 0; i < 2; i++) {
        final x = 8 + rnd.nextDouble() * (w - 16);
        final y = 6 + rnd.nextDouble() * (topH - 12);
        c.drawPath(
          Path()
            ..moveTo(x, y)
            ..lineTo(x + 5, y + 4)
            ..lineTo(x + 3, y + 10),
          chip,
        );
      }
      if (th.wallTopLight.toARGB32() == 0xFFC3CCD6) {
        // Mossy tops on the maze stones
        final moss = Paint()..color = const Color(0xCC4E9A3E);
        for (int i = 0; i < 5; i++) {
          final x = rnd.nextDouble() * w;
          c.drawCircle(Offset(x, 3 + rnd.nextDouble() * 4), 3 + rnd.nextDouble() * 4, moss);
        }
      }
    }

    // Top edge highlight and seam
    c.drawLine(
      const Offset(8, 2.5),
      Offset(w - 8, 2.5),
      Paint()
        ..color = const Color(0x80FFFFFF)
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
    c.drawLine(
      Offset(3, topH),
      Offset(w - 3, topH),
      Paint()
        ..color = th.wallOutline
        ..strokeWidth = 2.2,
    );
    c.drawRRect(
      body,
      Paint()
        ..color = th.wallOutline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  static void _paintBush(Canvas c, BushData b, String mapId) {
    final rnd = math.Random((b.x * 13 + b.y * 7).toInt());
    final outline = Paint()..color = const Color(0xFF123D22);
    final darkLeaf = Paint()..color = const Color(0xFF17803D);
    final hl = Paint()..color = const Color(0xFF5BE38A);

    for (final p in b.puffs) {
      c.drawCircle(Offset(p.dx, p.dy), p.r + 3.2, outline);
    }
    for (final p in b.puffs) {
      c.drawCircle(Offset(p.dx, p.dy + 2.5), p.r, darkLeaf);
    }
    for (final p in b.puffs) {
      final o = Offset(p.dx, p.dy - 1.5);
      final r = p.r * 0.92;
      c.drawCircle(
        o,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.45),
            colors: const [Color(0xFF4ADE80), Color(0xFF22B455), Color(0xFF178A40)],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(Rect.fromCircle(center: o, radius: r)),
      );
    }
    for (final p in b.puffs) {
      c.drawCircle(Offset(p.dx - p.r * 0.22, p.dy - p.r * 0.3), p.r * 0.34, hl..color = const Color(0x8C7CF0A2));
    }
    // Leaf specks
    final leafA = Paint()..color = const Color(0x5514532D);
    final leafB = Paint()..color = const Color(0x66B6F7C8);
    for (int i = 0; i < (b.r * 0.9).toInt(); i++) {
      final a = rnd.nextDouble() * math.pi * 2;
      final d = rnd.nextDouble() * b.r * 0.85;
      final o = Offset(math.cos(a) * d, math.sin(a) * d);
      c.save();
      c.translate(o.dx, o.dy);
      c.rotate(rnd.nextDouble() * math.pi);
      c.drawOval(const Rect.fromLTWH(-3, -1.4, 6, 2.8), i.isEven ? leafA : leafB);
      c.restore();
    }
    if (mapId == 'forest') {
      // A few berries
      final berry = Paint()..color = const Color(0xFFE11D48);
      for (int i = 0; i < 4; i++) {
        final a = rnd.nextDouble() * math.pi * 2;
        final d = rnd.nextDouble() * b.r * 0.6;
        c.drawCircle(Offset(math.cos(a) * d, math.sin(a) * d), 2.6, berry);
      }
    }
  }
}
