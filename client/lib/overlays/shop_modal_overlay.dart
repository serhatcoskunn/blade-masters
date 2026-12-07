import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../game/art.dart';
import '../game/orbit_blade_game.dart';
import '../models/blade_catalog.dart';
import '../models/character_catalog.dart';
import '../services/storage_service.dart';

class ShopModalOverlay extends StatefulWidget {
  final OrbitBladeGame game;
  final VoidCallback onClose;

  const ShopModalOverlay({
    super.key,
    required this.game,
    required this.onClose,
  });

  @override
  State<ShopModalOverlay> createState() => _ShopModalOverlayState();
}

class _ShopModalOverlayState extends State<ShopModalOverlay> with SingleTickerProviderStateMixin {
  late List<String> _ownedBlades;
  late String _equippedBladeId;
  late String _selectedId;
  late int _gold;
  late final AnimationController _spin;

  /// false: blades tab, true: characters tab.
  bool _charTab = false;
  late List<String> _ownedChars;
  late String _equippedCharId;
  late String _selectedCharId;

  @override
  void initState() {
    super.initState();
    _ownedBlades = StorageService.getOwnedBlades();
    _equippedBladeId = StorageService.getEquippedBlade();
    _selectedId = _equippedBladeId;
    _gold = StorageService.getGold();
    _ownedChars = StorageService.getOwnedCharacters();
    _equippedCharId = StorageService.getEquippedCharacter();
    _selectedCharId = _equippedCharId;
    _spin = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  Future<void> _handleAction(BladeSpec blade) async {
    if (_ownedBlades.contains(blade.id)) {
      await StorageService.setEquippedBlade(blade.id);
      widget.game.updateActiveSpec(blade);
      setState(() => _equippedBladeId = blade.id);
      return;
    }
    if (_gold < blade.price) return;
    if (!await StorageService.spendGold(blade.price)) return;
    await StorageService.addOwnedBlade(blade.id);
    await StorageService.setEquippedBlade(blade.id);
    widget.game.updateActiveSpec(blade);
    widget.game.goldNotifier.value = StorageService.getGold();
    setState(() {
      _gold = StorageService.getGold();
      _ownedBlades = StorageService.getOwnedBlades();
      _equippedBladeId = blade.id;
    });
  }

  Future<void> _handleCharAction(CharacterSpec ch) async {
    if (!_ownedChars.contains(ch.id)) {
      if (_gold < ch.price) return;
      if (!await StorageService.spendGold(ch.price)) return;
      await StorageService.addOwnedCharacter(ch.id);
      widget.game.goldNotifier.value = StorageService.getGold();
    }
    await StorageService.setEquippedCharacter(ch.id);
    setState(() {
      _gold = StorageService.getGold();
      _ownedChars = StorageService.getOwnedCharacters();
      _equippedCharId = ch.id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = getBladeSpecById(_selectedId);
    return Container(
      color: const Color(0xD20F172A),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(12),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 470),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF243352), Color(0xFF151E33)],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.black, width: 4),
          boxShadow: const [BoxShadow(color: Colors.black, offset: Offset(0, 8))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(),
            const SizedBox(height: 12),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 5, child: _charTab ? _charShowcase(getCharacterById(_selectedCharId)) : _showcase(selected)),
                  const SizedBox(width: 12),
                  Expanded(flex: 7, child: _charTab ? _charGrid() : _grid()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        _TabButton(label: 'BIÇAKLAR', active: !_charTab, onTap: () => setState(() => _charTab = false)),
        const SizedBox(width: 8),
        _TabButton(label: 'KARAKTERLER', active: _charTab, onTap: () => setState(() => _charTab = true)),
        const SizedBox(width: 14),
        _GoldChip(gold: _gold),
        const Spacer(),
        _ChunkyButton(
          label: 'KAPAT',
          colors: const [Color(0xFF38BDF8), Color(0xFF0284C7)],
          onTap: widget.onClose,
        ),
      ],
    );
  }

  /// Big spinning preview of the selected blade with its stats.
  Widget _showcase(BladeSpec blade) {
    final owned = _ownedBlades.contains(blade.id);
    final equipped = _equippedBladeId == blade.id;
    final affordable = _gold >= blade.price;
    final maxDamage = kBladeCatalog.map((b) => b.damage).reduce(math.max);
    final maxRange = kBladeCatalog.map((b) => b.range).reduce(math.max);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black, width: 3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: AnimatedBuilder(
              animation: _spin,
              builder: (context, _) => CustomPaint(
                painter: _PedestalPainter(blade, _spin.value * math.pi * 2),
              ),
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              blade.name,
              style: TextStyle(
                fontFamily: 'LilitaOne',
                fontSize: 20,
                color: blade.bladeColor,
                shadows: _kBrawlShadows,
              ),
            ),
          ),
          if (blade.ability != null)
            Text(
              '★ ${blade.ability}',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Nunito',
                color: blade.edgeColor,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          const SizedBox(height: 8),
          _StatBar(label: 'HASAR', value: blade.damage, max: maxDamage, color: const Color(0xFFF87171)),
          const SizedBox(height: 5),
          _StatBar(label: 'MENZİL', value: blade.range, max: maxRange, color: const Color(0xFF38BDF8)),
          const SizedBox(height: 10),
          _ChunkyButton(
            label: equipped
                ? 'KUŞANILDI'
                : owned
                    ? 'KUŞAN'
                    : '${blade.price} ALTIN AL',
            colors: equipped
                ? const [Color(0xFFFDE047), Color(0xFFF59E0B)]
                : owned
                    ? const [Color(0xFF4ADE80), Color(0xFF16A34A)]
                    : affordable
                        ? const [Color(0xFF38BDF8), Color(0xFF0284C7)]
                        : const [Color(0xFF64748B), Color(0xFF475569)],
            darkText: equipped,
            onTap: equipped ? null : () => _handleAction(blade),
          ),
        ],
      ),
    );
  }

  /// Big turning preview of the selected character.
  Widget _charShowcase(CharacterSpec ch) {
    final owned = _ownedChars.contains(ch.id);
    final equipped = _equippedCharId == ch.id;
    final affordable = _gold >= ch.price;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black, width: 3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: AnimatedBuilder(
              animation: _spin,
              builder: (context, _) => CustomPaint(
                painter: _CharacterPedestalPainter(ch, _spin.value * math.pi * 2),
              ),
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              ch.name,
              style: TextStyle(fontFamily: 'LilitaOne', fontSize: 20, color: ch.accent, shadows: _kBrawlShadows),
            ),
          ),
          Text(
            '★ ${ch.tagline}',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: 'Nunito', color: Color(0xFFCBD5E1), fontSize: 11, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Sadece görünüş, güç farkı yok',
            textAlign: TextAlign.center,
            style: TextStyle(fontFamily: 'Nunito', color: Color(0xFF64748B), fontSize: 10, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          _ChunkyButton(
            label: equipped
                ? 'SEÇİLDİ'
                : owned
                    ? 'SEÇ'
                    : '${ch.price} ALTIN AL',
            colors: equipped
                ? const [Color(0xFFFDE047), Color(0xFFF59E0B)]
                : owned
                    ? const [Color(0xFF4ADE80), Color(0xFF16A34A)]
                    : affordable
                        ? const [Color(0xFF38BDF8), Color(0xFF0284C7)]
                        : const [Color(0xFF64748B), Color(0xFF475569)],
            darkText: equipped,
            onTap: equipped ? null : () => _handleCharAction(ch),
          ),
        ],
      ),
    );
  }

  Widget _charGrid() {
    return LayoutBuilder(builder: (context, box) {
      const cols = 3;
      final rows = (kCharacterCatalog.length / cols).ceil();
      final tileW = (box.maxWidth - (cols - 1) * 10) / cols;
      final tileH = math.max(110.0, (box.maxHeight - 6 - (rows - 1) * 10) / rows);
      return GridView.builder(
        padding: const EdgeInsets.only(bottom: 6),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: tileW / tileH,
        ),
        itemCount: kCharacterCatalog.length,
        itemBuilder: (context, index) {
          final ch = kCharacterCatalog[index];
          return _CharacterTile(
            character: ch,
            owned: _ownedChars.contains(ch.id),
            equipped: _equippedCharId == ch.id,
            selected: _selectedCharId == ch.id,
            affordable: _gold >= ch.price,
            onTap: () => setState(() => _selectedCharId = ch.id),
          );
        },
      );
    });
  }

  Widget _grid() {
    return LayoutBuilder(builder: (context, box) {
      final cols = box.maxWidth > 400 ? 4 : 3;
      final rows = (kBladeCatalog.length / cols).ceil();
      // Size tiles so every blade is visible without scrolling when possible
      final tileW = (box.maxWidth - (cols - 1) * 10) / cols;
      final tileH = math.max(110.0, (box.maxHeight - 6 - (rows - 1) * 10) / rows);
      return GridView.builder(
        padding: const EdgeInsets.only(bottom: 6),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: tileW / tileH,
        ),
        itemCount: kBladeCatalog.length,
        itemBuilder: (context, index) {
          final blade = kBladeCatalog[index];
          return _BladeTile(
            blade: blade,
            owned: _ownedBlades.contains(blade.id),
            equipped: _equippedBladeId == blade.id,
            selected: _selectedId == blade.id,
            affordable: _gold >= blade.price,
            onTap: () => setState(() => _selectedId = blade.id),
          );
        },
      );
    });
  }
}

const List<Shadow> _kBrawlShadows = [
  Shadow(offset: Offset(0, 2), color: Colors.black),
  Shadow(offset: Offset(-1.5, -1.5), color: Colors.black),
  Shadow(offset: Offset(1.5, -1.5), color: Colors.black),
  Shadow(offset: Offset(-1.5, 1.5), color: Colors.black),
  Shadow(offset: Offset(1.5, 1.5), color: Colors.black),
];

class _BladeTile extends StatelessWidget {
  final BladeSpec blade;
  final bool owned;
  final bool equipped;
  final bool selected;
  final bool affordable;
  final VoidCallback onTap;

  const _BladeTile({
    required this.blade,
    required this.owned,
    required this.equipped,
    required this.selected,
    required this.affordable,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 7),
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.25),
            radius: 0.9,
            colors: [
              Color.lerp(const Color(0xFF0F172A), blade.edgeColor, selected ? 0.42 : 0.22)!,
              const Color(0xFF0F172A),
            ],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? Colors.white : (equipped ? const Color(0xFFFACC15) : Colors.black),
            width: 3,
          ),
          boxShadow: [
            const BoxShadow(color: Colors.black, offset: Offset(0, 4)),
            if (selected) BoxShadow(color: blade.edgeColor.withValues(alpha: 0.55), blurRadius: 14),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Opacity(
                      opacity: owned ? 1 : 0.85,
                      child: CustomPaint(painter: _BladeIconPainter(blade, -0.5)),
                    ),
                  ),
                  if (equipped)
                    const Positioned(top: 0, right: 0, child: _Badge(Icons.check_rounded, Color(0xFFFACC15), Colors.black)),
                  if (!owned)
                    const Positioned(top: 0, right: 0, child: _Badge(Icons.lock_rounded, Color(0xFF334155), Color(0xFFCBD5E1))),
                ],
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                blade.name,
                style: TextStyle(
                  fontFamily: 'LilitaOne',
                  fontSize: 13,
                  color: blade.bladeColor,
                  shadows: _kBrawlShadows,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 2),
              decoration: BoxDecoration(
                color: equipped
                    ? const Color(0xFFFACC15)
                    : owned
                        ? const Color(0xFF16A34A)
                        : const Color(0xFF020617),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.black, width: 2),
              ),
              alignment: Alignment.center,
              child: Text(
                equipped ? 'KUŞANILDI' : (owned ? 'SENİN' : '${blade.price} ALTIN'),
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontWeight: FontWeight.w900,
                  fontSize: 10.5,
                  color: equipped
                      ? Colors.black
                      : owned
                          ? Colors.white
                          : (affordable ? const Color(0xFFFACC15) : const Color(0xFF94A3B8)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color iconColor;
  const _Badge(this.icon, this.color, this.iconColor);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black, width: 2),
      ),
      child: Icon(icon, size: 12, color: iconColor),
    );
  }
}

class _StatBar extends StatelessWidget {
  final String label;
  final double value;
  final double max;
  final Color color;
  const _StatBar({required this.label, required this.value, required this.max, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 56,
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: 'Nunito',
              fontWeight: FontWeight.w900,
              fontSize: 10.5,
              color: Color(0xFFCBD5E1),
            ),
          ),
        ),
        Expanded(
          child: Container(
            height: 11,
            decoration: BoxDecoration(
              color: const Color(0xFF020617),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Colors.black, width: 2),
            ),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: (value / max).clamp(0.05, 1.0),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [color, Color.lerp(color, Colors.white, 0.35)!]),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 32,
          child: Text(
            value.toInt().toString(),
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontFamily: 'Nunito',
              fontWeight: FontWeight.w900,
              fontSize: 11,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}

class _GoldChip extends StatelessWidget {
  final int gold;
  const _GoldChip({required this.gold});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFFACC15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.black, width: 2.5),
        boxShadow: const [BoxShadow(color: Colors.black, offset: Offset(0, 2))],
      ),
      child: Text(
        '$gold ALTIN',
        style: const TextStyle(
          fontFamily: 'Nunito',
          color: Colors.black,
          fontWeight: FontWeight.w900,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _ChunkyButton extends StatelessWidget {
  final String label;
  final List<Color> colors;
  final VoidCallback? onTap;
  final bool darkText;

  const _ChunkyButton({required this.label, required this.colors, this.onTap, this.darkText = false});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.black, width: 3),
          boxShadow: const [BoxShadow(color: Colors.black, offset: Offset(0, 4))],
        ),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'LilitaOne',
              color: darkText ? Colors.black : Colors.white,
              fontSize: 14,
              shadows: darkText ? null : _kBrawlShadows,
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws a blade's in-game art, scaled to fit and centred on its spin axis.
class _BladeIconPainter extends CustomPainter {
  final BladeSpec blade;
  final double rotation;
  _BladeIconPainter(this.blade, this.rotation);

  @override
  void paint(Canvas canvas, Size size) {
    paintBladeAt(canvas, blade, Offset(size.width / 2, size.height / 2), math.min(size.width, size.height) * 0.9, rotation);
  }

  @override
  bool shouldRepaint(_BladeIconPainter old) => old.blade.id != blade.id || old.rotation != rotation;
}

/// Paints [blade] so its 64-unit-wide art box spans [extent] pixels, rotated
/// about its spin axis at [center].
void paintBladeAt(Canvas canvas, BladeSpec blade, Offset center, double extent, double rotation) {
  final s = extent / GameArt.bladeBox.width;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.rotate(rotation);
  canvas.scale(s);
  // The painters draw around (30, 22) inside the box
  canvas.translate(-30, -22);
  GameArt.paintBlade(canvas, blade);
  canvas.restore();
}

/// Glowing pedestal with the selected blade turning slowly above it.
class _PedestalPainter extends CustomPainter {
  final BladeSpec blade;
  final double angle;
  _PedestalPainter(this.blade, this.angle);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.46);
    final r = math.min(size.width, size.height) * 0.48;

    // Halo
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(colors: [
          blade.edgeColor.withValues(alpha: 0.45),
          blade.edgeColor.withValues(alpha: 0.0),
        ]).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    // Pedestal disc
    final disc = Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.72), width: r * 1.5, height: r * 0.34);
    canvas.drawOval(disc.shift(const Offset(0, 4)), Paint()..color = Colors.black);
    canvas.drawOval(
      disc,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [const Color(0xFF475569), const Color(0xFF1E293B)],
        ).createShader(disc),
    );
    canvas.drawOval(
      disc.deflate(r * 0.08),
      Paint()
        ..color = blade.edgeColor.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // Orbit ring (as it circles the player in game)
    canvas.drawOval(
      Rect.fromCenter(center: c, width: r * 1.5, height: r * 0.5),
      Paint()
        ..color = blade.trailColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // Gentle bob and turn
    final bob = math.sin(angle * 2) * r * 0.04;
    final rot = isTethered(blade.kind) ? -0.45 + math.sin(angle) * 0.15 : angle;
    paintBladeAt(canvas, blade, c.translate(0, bob), r * 1.35, rot);
  }

  @override
  bool shouldRepaint(_PedestalPainter old) => old.angle != angle || old.blade.id != blade.id;
}

class _TabButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _TabButton({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: active ? const Color(0xFFFACC15) : const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.black, width: 3),
          boxShadow: active ? const [BoxShadow(color: Colors.black, offset: Offset(0, 3))] : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'LilitaOne',
            fontSize: 16,
            color: active ? Colors.black : const Color(0xFF94A3B8),
          ),
        ),
      ),
    );
  }
}

class _CharacterTile extends StatelessWidget {
  final CharacterSpec character;
  final bool owned;
  final bool equipped;
  final bool selected;
  final bool affordable;
  final VoidCallback onTap;

  const _CharacterTile({
    required this.character,
    required this.owned,
    required this.equipped,
    required this.selected,
    required this.affordable,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ch = character;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 7),
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.25),
            radius: 0.9,
            colors: [
              Color.lerp(const Color(0xFF0F172A), ch.accent, selected ? 0.38 : 0.18)!,
              const Color(0xFF0F172A),
            ],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? Colors.white : (equipped ? const Color(0xFFFACC15) : Colors.black),
            width: 3,
          ),
          boxShadow: [
            const BoxShadow(color: Colors.black, offset: Offset(0, 4)),
            if (selected) BoxShadow(color: ch.accent.withValues(alpha: 0.5), blurRadius: 14),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Opacity(
                      opacity: owned ? 1 : 0.85,
                      child: CustomPaint(painter: _CharacterIconPainter(ch.id)),
                    ),
                  ),
                  if (equipped)
                    const Positioned(top: 0, right: 0, child: _Badge(Icons.check_rounded, Color(0xFFFACC15), Colors.black)),
                  if (!owned)
                    const Positioned(top: 0, right: 0, child: _Badge(Icons.lock_rounded, Color(0xFF334155), Color(0xFFCBD5E1))),
                ],
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                ch.name,
                style: TextStyle(fontFamily: 'LilitaOne', fontSize: 13, color: ch.accent, shadows: _kBrawlShadows),
              ),
            ),
            const SizedBox(height: 3),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 2),
              decoration: BoxDecoration(
                color: equipped
                    ? const Color(0xFFFACC15)
                    : owned
                        ? const Color(0xFF16A34A)
                        : const Color(0xFF020617),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.black, width: 2),
              ),
              alignment: Alignment.center,
              child: Text(
                equipped ? 'SEÇİLDİ' : (owned ? 'SENİN' : '${ch.price} ALTIN'),
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontWeight: FontWeight.w900,
                  fontSize: 10.5,
                  color: equipped
                      ? Colors.black
                      : owned
                          ? Colors.white
                          : (affordable ? const Color(0xFFFACC15) : const Color(0xFF94A3B8)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Paints a character (in the player's own blue) so its 64-unit art box
/// spans [extent] pixels, rotated about its centre. Rotation 0 faces right;
/// -pi/2 faces up, which shows the headgear best in the shop.
void paintCharacterAt(Canvas canvas, String characterId, Offset center, double extent, double rotation) {
  final s = extent / 64;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.rotate(rotation);
  canvas.scale(s);
  canvas.translate(-32, -32);
  GameArt.paintBody(canvas, kMyPalette, characterId);
  canvas.restore();
}

class _CharacterIconPainter extends CustomPainter {
  final String characterId;
  _CharacterIconPainter(this.characterId);

  @override
  void paint(Canvas canvas, Size size) {
    paintCharacterAt(canvas, characterId, Offset(size.width / 2, size.height / 2), math.min(size.width, size.height) * 1.05, -math.pi / 2);
  }

  @override
  bool shouldRepaint(_CharacterIconPainter old) => old.characterId != characterId;
}

/// Pedestal with the selected character glancing left and right above it.
class _CharacterPedestalPainter extends CustomPainter {
  final CharacterSpec character;
  final double angle;
  _CharacterPedestalPainter(this.character, this.angle);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.46);
    final r = math.min(size.width, size.height) * 0.48;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(colors: [
          character.accent.withValues(alpha: 0.35),
          character.accent.withValues(alpha: 0.0),
        ]).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    final disc = Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.72), width: r * 1.5, height: r * 0.34);
    canvas.drawOval(disc.shift(const Offset(0, 4)), Paint()..color = Colors.black);
    canvas.drawOval(
      disc,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF475569), Color(0xFF1E293B)],
        ).createShader(disc),
    );
    canvas.drawOval(
      disc.deflate(r * 0.08),
      Paint()
        ..color = character.accent.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final bob = math.sin(angle * 2) * r * 0.04;
    // Faces the viewer (down), glancing side to side
    final rot = math.pi / 2 + math.sin(angle) * 0.5;
    paintCharacterAt(canvas, character.id, c.translate(0, bob), r * 1.5, rot);
  }

  @override
  bool shouldRepaint(_CharacterPedestalPainter old) => old.angle != angle || old.character.id != character.id;
}
