import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../game/art.dart';
import '../models/blade_catalog.dart';
import '../models/character_catalog.dart';
import '../models/game_models.dart';
import '../models/map_config.dart';
import '../services/storage_service.dart';
import 'fullscreen_button.dart';
import 'hud_overlay.dart' show kBrawlShadows;

const _kOutline = Color(0xFF0B0F1A);

/// Landscape title screen: logo and animated hero on the left, name, arena
/// choice, blade and the big PLAY button on the right.
class MainLobbyOverlay extends StatefulWidget {
  final VoidCallback onPlay;
  final VoidCallback onOpenShopModal;

  const MainLobbyOverlay({
    super.key,
    required this.onPlay,
    required this.onOpenShopModal,
  });

  @override
  State<MainLobbyOverlay> createState() => _MainLobbyOverlayState();
}

class _MainLobbyOverlayState extends State<MainLobbyOverlay> with SingleTickerProviderStateMixin {
  final TextEditingController _nameController = TextEditingController();
  late final AnimationController _anim;
  GameArt? _art;

  @override
  void initState() {
    super.initState();
    final nick = StorageService.getNickname();
    _nameController.text = nick.isEmpty || nick == 'SEN' ? 'Oyuncu${math.Random().nextInt(900) + 100}' : nick;
    _anim = AnimationController(vsync: this, duration: const Duration(seconds: 12))..repeat();
    _art = GameArt();
  }

  @override
  void dispose() {
    _anim.dispose();
    _nameController.dispose();
    _art?.dispose();
    super.dispose();
  }

  void _handleStart() {
    final nick = _nameController.text.trim();
    if (nick.isNotEmpty) StorageService.setNickname(nick);
    widget.onPlay();
  }

  Future<void> _openSettings() async {
    final ctrl = TextEditingController(text: StorageService.getServerUrl());
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151B2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: _kOutline, width: 3)),
        title: const Text('SUNUCU', style: TextStyle(fontFamily: 'LilitaOne', color: Colors.white, shadows: kBrawlShadows)),
        content: TextField(
          controller: ctrl,
          style: const TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w800, color: Colors.white),
          decoration: const InputDecoration(hintText: 'wss://sunucu-adresi', hintStyle: TextStyle(color: Color(0xFF64748B))),
        ),
        actions: [
          TextButton(
            onPressed: () {
              StorageService.setServerUrl(ctrl.text.trim());
              Navigator.pop(ctx);
            },
            child: const Text('KAYDET', style: TextStyle(fontFamily: 'LilitaOne', color: Color(0xFFFACC15), fontSize: 16)),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gold = StorageService.getGold();
    final blade = getBladeSpecById(StorageService.getEquippedBlade());
    final character = getCharacterById(StorageService.getEquippedCharacter());
    final mapId = StorageService.getSelectedMap();

    return Stack(
      fit: StackFit.expand,
      children: [
        // The chosen arena fills the background and cross-fades on change
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 550),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
          child: RepaintBoundary(
            key: ValueKey(mapId),
            child: CustomPaint(painter: _MapBackdropPainter(_anim, GameArt.mapPreview(getMapConfigById(mapId)))),
          ),
        ),
        RepaintBoundary(child: CustomPaint(painter: _LobbyBackgroundPainter(_anim))),
        SafeArea(
          child: Center(
            child: FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 860,
                height: 420,
                child: Row(
                  children: [
                    // ---------------- Left: logo + hero ----------------
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const _Logo(),
                          const SizedBox(height: 4),
                          const Text(
                            'Bıçağını fırlat, arenaya hükmet!',
                            style: TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w900, fontSize: 15, color: Color(0xFFB8C4E0)),
                          ),
                          SizedBox(
                            width: 300,
                            height: 215,
                            child: RepaintBoundary(
                              child: CustomPaint(painter: _HeroPreviewPainter(_anim, _art, blade, character.id)),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xCC101626),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: blade.edgeColor, width: 2.5),
                            ),
                            child: Text(
                              '${character.name.toUpperCase()} · ${blade.name.toUpperCase()}',
                              style: TextStyle(fontFamily: 'LilitaOne', fontSize: 15, color: blade.bladeColor, shadows: kBrawlShadows),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    // ---------------- Right: controls ----------------
                    Container(
                      width: 370,
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                      decoration: BoxDecoration(
                        color: const Color(0xE6121829),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: _kOutline, width: 4),
                        boxShadow: const [
                          BoxShadow(color: _kOutline, offset: Offset(0, 7)),
                          BoxShadow(color: Color(0x553B82F6), blurRadius: 40),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              _GoldBadge(gold: gold),
                              const Spacer(),
                              _SmallRoundButton(icon: Icons.settings_rounded, color: const Color(0xFF475569), onTap: _openSettings),
                              const SizedBox(width: 8),
                              const FullscreenButton(size: 36),
                            ],
                          ),
                          const SizedBox(height: 12),
                          const _Label('OYUNCU ADI'),
                          const SizedBox(height: 5),
                          _NameField(controller: _nameController),
                          const SizedBox(height: 12),
                          const _Label('ARENA'),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              for (int i = 0; i < kMapConfigs.length; i++) ...[
                                if (i > 0) const SizedBox(width: 8),
                                Expanded(
                                  child: _MapTile(
                                    map: kMapConfigs[i],
                                    selected: kMapConfigs[i].id == mapId,
                                    onTap: () => setState(() => StorageService.setSelectedMap(kMapConfigs[i].id)),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
                          _ShopButton(blade: blade, onTap: widget.onOpenShopModal),
                          const SizedBox(height: 12),
                          _PlayButton(anim: _anim, onTap: _handleStart),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Pieces
// -----------------------------------------------------------------------------

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    const base = TextStyle(fontFamily: 'LilitaOne', fontSize: 64, height: 1.0, letterSpacing: 1.5);
    return Stack(
      children: [
        Text(
          'ORBITBLADE',
          style: base.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 10
              ..strokeJoin = StrokeJoin.round
              ..color = _kOutline,
            shadows: const [Shadow(color: _kOutline, offset: Offset(0, 7))],
          ),
        ),
        ShaderMask(
          shaderCallback: (r) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFF3A3), Color(0xFFFACC15), Color(0xFFF97316)],
            stops: [0.0, 0.5, 1.0],
          ).createShader(r),
          child: Text('ORBITBLADE', style: base.copyWith(color: Colors.white)),
        ),
      ],
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(fontFamily: 'LilitaOne', fontSize: 13, letterSpacing: 1, color: Color(0xFF8EA0C8)),
      );
}

class _GoldBadge extends StatelessWidget {
  final int gold;
  const _GoldBadge({required this.gold});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(5, 3, 12, 3),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFFFDE047), Color(0xFFF59E0B)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: _kOutline, width: 2.5),
        boxShadow: const [BoxShadow(color: _kOutline, offset: Offset(0, 3))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.monetization_on_rounded, size: 20, color: Color(0xFF7C4A03)),
          const SizedBox(width: 4),
          Text('$gold', style: const TextStyle(fontFamily: 'LilitaOne', fontSize: 17, color: Color(0xFF3B2402))),
        ],
      ),
    );
  }
}

class _SmallRoundButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  const _SmallRoundButton({required this.icon, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(color: _kOutline, width: 2.5),
          boxShadow: const [BoxShadow(color: _kOutline, offset: Offset(0, 3))],
        ),
        child: Icon(icon, color: Colors.white, size: 21),
      ),
    );
  }
}

class _NameField extends StatelessWidget {
  final TextEditingController controller;
  const _NameField({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1020),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF2A3656), width: 2.5),
      ),
      child: Row(
        children: [
          const Icon(Icons.person_rounded, color: Color(0xFF38BDF8), size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              maxLength: 16,
              style: const TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w900, fontSize: 16, color: Colors.white),
              cursorColor: const Color(0xFFFACC15),
              decoration: const InputDecoration(border: InputBorder.none, counterText: '', isDense: true),
            ),
          ),
          const Icon(Icons.edit_rounded, color: Color(0xFF475569), size: 18),
        ],
      ),
    );
  }
}

class _MapTile extends StatelessWidget {
  final MapConfigData map;
  final bool selected;
  final VoidCallback onTap;
  const _MapTile({required this.map, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 150),
        scale: selected ? 1.0 : 0.94,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 70,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? const Color(0xFFFACC15) : _kOutline, width: selected ? 4 : 2.5),
            boxShadow: [
              const BoxShadow(color: _kOutline, offset: Offset(0, 3)),
              if (selected) const BoxShadow(color: Color(0x88FACC15), blurRadius: 14),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(selected ? 10 : 11.5),
            child: Stack(
              fit: StackFit.expand,
              children: [
                RawImage(
                  image: GameArt.mapPreview(map, width: 320),
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                  color: selected ? null : const Color(0x66000000),
                  colorBlendMode: BlendMode.darken,
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xAA000000)],
                      stops: [0.4, 1.0],
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 4,
                  child: Text(
                    map.name.split(' ').first.toUpperCase(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontFamily: 'LilitaOne', fontSize: 14, color: Colors.white, shadows: kBrawlShadows),
                  ),
                ),
                if (selected)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFFACC15),
                        shape: BoxShape.circle,
                        border: Border.all(color: _kOutline, width: 1.5),
                      ),
                      padding: const EdgeInsets.all(1),
                      child: const Icon(Icons.check_rounded, size: 14, color: _kOutline),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShopButton extends StatelessWidget {
  final BladeSpec blade;
  final VoidCallback onTap;
  const _ShopButton({required this.blade, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFC084FC), Color(0xFF7C3AED)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _kOutline, width: 3),
          boxShadow: const [BoxShadow(color: _kOutline, offset: Offset(0, 4))],
        ),
        child: Row(
          children: [
            const Icon(Icons.storefront_rounded, color: Colors.white, size: 24, shadows: kBrawlShadows),
            const SizedBox(width: 8),
            const Text('MARKET', style: TextStyle(fontFamily: 'LilitaOne', fontSize: 17, color: Colors.white, shadows: kBrawlShadows)),
            const Spacer(),
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(color: blade.edgeColor, shape: BoxShape.circle, border: Border.all(color: _kOutline, width: 2)),
            ),
            const SizedBox(width: 6),
            Text(blade.name, style: const TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w900, fontSize: 12, color: Color(0xFFF3E8FF))),
          ],
        ),
      ),
    );
  }
}

class _PlayButton extends StatefulWidget {
  final Animation<double> anim;
  final VoidCallback onTap;
  const _PlayButton({required this.anim, required this.onTap});

  @override
  State<_PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<_PlayButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap();
      },
      child: AnimatedBuilder(
        animation: widget.anim,
        builder: (context, child) {
          final pulse = 1.0 + math.sin(widget.anim.value * math.pi * 2 * 6) * 0.025;
          return Transform.scale(scale: _down ? 0.95 : pulse, child: child);
        },
        child: Container(
          height: 80,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFA3F06A), Color(0xFF34C04A), Color(0xFF1C8A33)],
              stops: [0.0, 0.5, 1.0],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _kOutline, width: 4),
            boxShadow: const [
              BoxShadow(color: _kOutline, offset: Offset(0, 6)),
              BoxShadow(color: Color(0x6634C04A), blurRadius: 24),
            ],
          ),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('OYNA', style: TextStyle(fontFamily: 'LilitaOne', fontSize: 32, height: 1.0, color: Colors.white, shadows: kBrawlShadows)),
              Text(
                '6 OYUNCU • SON KALAN KAZANIR',
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontWeight: FontWeight.w900,
                  fontSize: 11,
                  color: Color(0xFFE7FFDF),
                  shadows: [Shadow(color: _kOutline, offset: Offset(0, 1))],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Painters
// -----------------------------------------------------------------------------

class _LobbyBackgroundPainter extends CustomPainter {
  final Animation<double> anim;
  _LobbyBackgroundPainter(this.anim) : super(repaint: anim);

  static final _rnd = math.Random(3);
  static final List<List<double>> _sparks = List.generate(60, (_) => [_rnd.nextDouble(), _rnd.nextDouble(), _rnd.nextDouble()]);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // Dark tint over the arena backdrop: lighter in the middle so the map
    // reads, darker at the edges and under the panels
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.2, -0.1),
          radius: 1.1,
          colors: [Color(0x660F1430), Color(0xCC0A0F26)],
        ).createShader(rect),
    );

    final t = anim.value * math.pi * 2;
    void blob(double cx, double cy, double r, Color c) {
      final center = Offset(cx * size.width, cy * size.height);
      final radius = r * size.shortestSide;
      canvas.drawCircle(
        center,
        radius,
        Paint()..shader = RadialGradient(colors: [c, c.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    blob(0.25 + math.sin(t) * 0.05, 0.45 + math.cos(t) * 0.05, 0.75, const Color(0x333B82F6));
    blob(0.8 + math.cos(t) * 0.04, 0.25 + math.sin(t * 2) * 0.04, 0.6, const Color(0x2AA855F7));

    // Diagonal speed stripes
    final stripe = Paint()
      ..color = const Color(0x08FFFFFF)
      ..strokeWidth = 26;
    final off = anim.value * 160;
    for (double x = -size.height; x < size.width + size.height; x += 80) {
      canvas.drawLine(Offset(x + off, 0), Offset(x + off - size.height * 0.6, size.height), stripe);
    }

    // Rising sparks
    final dot = Paint();
    for (final s in _sparks) {
      final y = (s[1] - anim.value * (0.3 + s[2] * 0.5)) % 1.0;
      dot.color = Color.fromRGBO(255, 230, 150, 0.15 + s[2] * 0.45);
      canvas.drawCircle(Offset(s[0] * size.width, y * size.height), 1 + s[2] * 2.2, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _LobbyBackgroundPainter oldDelegate) => false;
}

/// The selected arena drawn to cover the screen, drifting slowly.
class _MapBackdropPainter extends CustomPainter {
  final Animation<double> anim;
  final ui.Image image;
  _MapBackdropPainter(this.anim, this.image) : super(repaint: anim);

  @override
  void paint(Canvas canvas, Size size) {
    final iw = image.width.toDouble();
    final ih = image.height.toDouble();
    // Cover the screen with some slack for the drift
    final scale = math.max(size.width / iw, size.height / ih) * 1.18;
    final t = anim.value * math.pi * 2;
    final slackX = iw * scale - size.width;
    final slackY = ih * scale - size.height;
    final dx = -slackX / 2 + math.sin(t) * slackX * 0.45;
    final dy = -slackY / 2 + math.cos(t) * slackY * 0.45;
    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(scale);
    canvas.drawImage(image, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MapBackdropPainter oldDelegate) => oldDelegate.image != image;
}

/// The player's hero idling on a glowing pedestal with its blade orbiting.
class _HeroPreviewPainter extends CustomPainter {
  final Animation<double> anim;
  final GameArt? art;
  final BladeSpec blade;
  final String characterId;
  _HeroPreviewPainter(this.anim, this.art, this.blade, this.characterId) : super(repaint: anim);

  static final PlayerStateModel _dummy = PlayerStateModel(id: 'preview', name: '');

  @override
  void paint(Canvas canvas, Size size) {
    final a = art;
    if (a == null) return;
    final c = Offset(size.width / 2, size.height / 2 + 4);
    final t = anim.value * 12; // seconds
    const scale = 1.75;

    // Pedestal
    final pedestal = Rect.fromCenter(center: c.translate(0, 42), width: 220, height: 66);
    canvas.drawOval(
      pedestal,
      Paint()..shader = const RadialGradient(colors: [Color(0x8838BDF8), Color(0x0038BDF8)]).createShader(pedestal),
    );
    canvas.drawOval(
      Rect.fromCenter(center: c.translate(0, 42), width: 176, height: 48),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0x997DD3FC),
    );

    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(scale);

    final angle = t * blade.orbitSpeed * 0.8;
    final bob = math.sin(t * 2.4) * 2.0;
    final p = Paint()..filterQuality = FilterQuality.medium;

    a.shadow.draw(canvas, 0, 15, p, 0.8);

    // Orbit drawn as a tilted ellipse for a little depth
    final bx = math.cos(angle) * 50;
    final by = math.sin(angle) * 50 * 0.55;
    void drawBlade() {
      canvas.drawArc(
        Rect.fromCenter(center: const Offset(0, -6), width: 100, height: 100 * 0.55),
        angle - 0.9,
        0.85,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round
          ..color = blade.edgeColor.withValues(alpha: 0.35),
      );
      canvas.save();
      canvas.translate(bx, by - 6);
      canvas.rotate(angle + math.pi / 2);
      a.glow.draw(
        canvas,
        0,
        0,
        Paint()
          ..colorFilter = ColorFilter.mode(blade.edgeColor.withValues(alpha: 0.6), BlendMode.modulate)
          ..blendMode = BlendMode.plus,
        0.9,
      );
      a.blade(blade).draw(canvas, 0, 0, p, 0.95);
      canvas.restore();
    }

    if (by < 0) drawBlade();
    canvas.save();
    canvas.translate(0, -bob);
    // Looks towards the viewer, glancing left and right
    canvas.rotate(math.pi * 0.42 + math.sin(t * 0.9) * 0.45);
    _dummy.characterId = characterId;
    a.body(_dummy, true).draw(canvas, 0, 0, p);
    canvas.restore();
    a.bodyShade.draw(canvas, 0, -bob, p);
    if (by >= 0) drawBlade();

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HeroPreviewPainter oldDelegate) => oldDelegate.blade.id != blade.id || oldDelegate.characterId != characterId || oldDelegate.art != art;
}
