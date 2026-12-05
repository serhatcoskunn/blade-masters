import 'package:flutter/material.dart';

import '../game/orbit_blade_game.dart';
import '../models/game_models.dart';
import 'fullscreen_button.dart';

const _kOutline = Color(0xFF0B0F1A);
const _kPanel = Color(0xCC101626);

const List<Shadow> kBrawlShadows = [
  Shadow(offset: Offset(0, 2), color: _kOutline),
  Shadow(offset: Offset(-1.2, -1.2), color: _kOutline),
  Shadow(offset: Offset(1.2, -1.2), color: _kOutline),
  Shadow(offset: Offset(-1.2, 1.2), color: _kOutline),
  Shadow(offset: Offset(1.2, 1.2), color: _kOutline),
];

/// Compact in-game HUD laid out for a landscape phone: player card on the
/// left, kill feed in the middle, ranking and menu buttons on the right.
class HudOverlay extends StatelessWidget {
  final OrbitBladeGame game;
  final VoidCallback onToggleTuning;
  final VoidCallback onLeaveMatch;

  const HudOverlay({super.key, required this.game, required this.onToggleTuning, required this.onLeaveMatch});

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: SafeArea(
        minimum: const EdgeInsets.all(10),
        child: Stack(
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(child: _PlayerCard(game: game)),
            ),
            Align(
              alignment: Alignment.topCenter,
              child: RepaintBoundary(child: _CenterInfo(game: game)),
            ),
            Align(
              alignment: const Alignment(0, -0.35),
              child: IgnorePointer(child: _ShowdownBanner(game: game)),
            ),
            Align(
              alignment: Alignment.topRight,
              child: RepaintBoundary(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _RoundIconButton(icon: Icons.close_rounded, color: const Color(0xFFE11D48), onTap: onLeaveMatch),
                        const SizedBox(height: 8),
                        _RoundIconButton(icon: Icons.tune_rounded, color: const Color(0xFF7C3AED), onTap: onToggleTuning),
                        const SizedBox(height: 8),
                        const FullscreenButton(),
                      ],
                    ),
                    const SizedBox(width: 8),
                    _Leaderboard(game: game),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "HESAPLAŞMA – Son 2 kişi": pops in when only 2 players are left, then fades.
class _ShowdownBanner extends StatefulWidget {
  final OrbitBladeGame game;
  const _ShowdownBanner({required this.game});

  @override
  State<_ShowdownBanner> createState() => _ShowdownBannerState();
}

class _ShowdownBannerState extends State<_ShowdownBanner> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void initState() {
    super.initState();
    widget.game.showdownNotifier.addListener(_play);
  }

  void _play() => _c.forward(from: 0);

  @override
  void dispose() {
    widget.game.showdownNotifier.removeListener(_play);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) {
        final t = _c.value * 2.6;
        if (!_c.isAnimating || t <= 0) return const SizedBox.shrink();
        final inT = (t / 0.3).clamp(0.0, 1.0);
        final outT = ((2.6 - t) / 0.5).clamp(0.0, 1.0);
        return Opacity(
          opacity: inT < outT ? inT : outT,
          child: Transform.scale(scale: 0.6 + 0.4 * Curves.easeOutBack.transform(inT), child: child),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xE6101626),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFF59E0B), width: 3),
          boxShadow: const [BoxShadow(color: Color(0x99000000), offset: Offset(0, 4))],
        ),
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'HESAPLAŞMA',
              style: TextStyle(fontFamily: 'LilitaOne', fontSize: 34, letterSpacing: 2, color: Color(0xFFFBBF24), shadows: kBrawlShadows),
            ),
            Text(
              'Son 2 kişi',
              style: TextStyle(fontFamily: 'LilitaOne', fontSize: 18, color: Colors.white, shadows: kBrawlShadows),
            ),
          ],
        ),
      ),
    );
  }
}

BoxDecoration _panel([double radius = 14]) => BoxDecoration(
  color: _kPanel,
  borderRadius: BorderRadius.circular(radius),
  border: Border.all(color: _kOutline, width: 2.5),
  boxShadow: const [BoxShadow(color: Color(0x99000000), offset: Offset(0, 3))],
);

class _PlayerCard extends StatelessWidget {
  final OrbitBladeGame game;
  const _PlayerCard({required this.game});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 7, 12, 8),
      decoration: _panel(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Avatar
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                center: Alignment(-0.3, -0.4),
                colors: [Color(0xFFA5DAFF), Color(0xFF2F9BFF), Color(0xFF1557B8)],
              ),
              border: Border.all(color: _kOutline, width: 2.5),
            ),
            alignment: Alignment.center,
            child: const Text(
              'SEN',
              style: TextStyle(fontFamily: 'LilitaOne', fontSize: 12, color: Colors.white, shadows: kBrawlShadows),
            ),
          ),
          const SizedBox(width: 9),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ValueListenableBuilder<int>(
                    valueListenable: game.goldNotifier,
                    builder: (_, gold, _) =>
                        _Chip(icon: Icons.monetization_on_rounded, text: '$gold', color: const Color(0xFFFACC15), dark: true),
                  ),
                  const SizedBox(width: 6),
                  ValueListenableBuilder<int>(
                    valueListenable: game.killsNotifier,
                    builder: (_, kills, _) =>
                        _Chip(icon: Icons.local_fire_department_rounded, text: '$kills', color: const Color(0xFFFB7185)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ValueListenableBuilder<double>(
                valueListenable: game.hpNotifier,
                builder: (_, ratio, _) => _HpBar(ratio: ratio),
              ),
              ValueListenableBuilder<String>(
                valueListenable: game.buffsNotifier,
                builder: (_, buffs, _) {
                  if (buffs.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final b in buffs.split(' • '))
                          Container(
                            margin: const EdgeInsets.only(right: 5),
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                            decoration: BoxDecoration(
                              color: b.startsWith('2X') ? const Color(0xFFF97316) : const Color(0xFF0EA5E9),
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(color: _kOutline, width: 2),
                            ),
                            child: Text(
                              b,
                              style: const TextStyle(fontFamily: 'Nunito', color: Colors.white, fontWeight: FontWeight.w900, fontSize: 10),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HpBar extends StatelessWidget {
  final double ratio;
  const _HpBar({required this.ratio});

  @override
  Widget build(BuildContext context) {
    final r = ratio.clamp(0.0, 1.0);
    final low = r < 0.3;
    return Container(
      width: 150,
      height: 14,
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: _kOutline, width: 2.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: Align(
          alignment: Alignment.centerLeft,
          child: AnimatedFractionallySizedBox(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            widthFactor: r,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: low ? const [Color(0xFFFF7A7A), Color(0xFFDC2626)] : const [Color(0xFF6EE79A), Color(0xFF16A34A)],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;
  final bool dark;
  const _Chip({required this.icon, required this.text, required this.color, this.dark = false});

  @override
  Widget build(BuildContext context) {
    final fg = dark ? const Color(0xFF1F1300) : Colors.white;
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 1, 9, 1),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: _kOutline, width: 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 3),
          Text(
            text,
            style: TextStyle(fontFamily: 'Nunito', color: fg, fontWeight: FontWeight.w900, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _CenterInfo extends StatelessWidget {
  final OrbitBladeGame game;
  const _CenterInfo({required this.game});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<int>(
          valueListenable: game.network.matchTimeLeft,
          builder: (_, secs, _) {
            final low = secs <= 30;
            return Container(
              padding: const EdgeInsets.fromLTRB(10, 2, 14, 3),
              margin: const EdgeInsets.only(bottom: 5),
              decoration: BoxDecoration(
                color: low ? const Color(0xE6B91C1C) : _kPanel,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _kOutline, width: 2.5),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.timer_rounded, size: 18, color: Colors.white),
                  const SizedBox(width: 4),
                  Text(
                    '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}',
                    style: const TextStyle(fontFamily: 'LilitaOne', fontSize: 20, color: Colors.white, shadows: kBrawlShadows),
                  ),
                  const SizedBox(width: 12),
                  const Icon(Icons.person_rounded, size: 18, color: Color(0xFF86EFAC)),
                  ValueListenableBuilder<int>(
                    valueListenable: game.aliveNotifier,
                    builder: (_, n, _) => Text(
                      '$n',
                      style: const TextStyle(fontFamily: 'LilitaOne', fontSize: 20, color: Color(0xFF86EFAC), shadows: kBrawlShadows),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        ValueListenableBuilder<String>(
          valueListenable: game.connectionNotifier,
          builder: (_, text, _) {
            if (text.isEmpty) return const SizedBox.shrink();
            final online = text.startsWith('ONLINE');
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
              decoration: BoxDecoration(color: const Color(0x99101626), borderRadius: BorderRadius.circular(99)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: online ? const Color(0xFF4ADE80) : const Color(0xFFFBBF24)),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    text,
                    style: const TextStyle(fontFamily: 'Nunito', color: Color(0xFFE2E8F0), fontWeight: FontWeight.w800, fontSize: 10),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        ValueListenableBuilder<List<KillFeedEntry>>(
          valueListenable: game.killFeedNotifier,
          builder: (_, feed, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in feed)
                Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: e.involvesMe ? const Color(0xD9B45309) : const Color(0xB3101626),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _kOutline, width: 1.5),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(e.killer, style: _feedName(e.killer == 'SEN')),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Icon(Icons.flash_on_rounded, size: 13, color: Color(0xFFFDE047)),
                      ),
                      Text(e.victim, style: _feedName(e.victim == 'SEN')),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  static TextStyle _feedName(bool me) =>
      TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w900, fontSize: 11, color: me ? const Color(0xFF7DD3FC) : Colors.white);
}

class _Leaderboard extends StatelessWidget {
  final OrbitBladeGame game;
  const _Leaderboard({required this.game});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 150,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 7),
      decoration: _panel(),
      child: ValueListenableBuilder<List<LeaderboardEntry>>(
        valueListenable: game.leaderboardNotifier,
        builder: (_, entries, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'SIRALAMA',
              style: TextStyle(fontFamily: 'LilitaOne', fontSize: 12, color: Color(0xFFFACC15), shadows: kBrawlShadows),
            ),
            const SizedBox(height: 3),
            for (int i = 0; i < entries.length; i++)
              Opacity(
                opacity: entries[i].alive ? 1.0 : 0.4,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 16,
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontFamily: 'LilitaOne',
                            fontSize: 11,
                            color: i == 0 ? const Color(0xFFFACC15) : const Color(0xFF94A3B8),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          entries[i].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Nunito',
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: entries[i].isMe ? const Color(0xFF7DD3FC) : Colors.white,
                          ),
                        ),
                      ),
                      if (!entries[i].alive)
                        const Padding(
                          padding: EdgeInsets.only(right: 4),
                          child: Icon(Icons.close_rounded, size: 12, color: Color(0xFFFB7185)),
                        ),
                      Text(
                        '${entries[i].kills}',
                        style: TextStyle(
                          fontFamily: 'Nunito',
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: entries[i].isMe ? const Color(0xFF7DD3FC) : Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  const _RoundIconButton({required this.icon, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(color: _kOutline, width: 2.5),
          boxShadow: const [BoxShadow(color: _kOutline, offset: Offset(0, 3))],
        ),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
    );
  }
}
