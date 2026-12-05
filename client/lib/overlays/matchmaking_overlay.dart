import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../game/art.dart';
import '../network/network_service.dart';
import 'hud_overlay.dart' show kBrawlShadows;

const _kOutline = Color(0xFF0B0F1A);

/// "Looking for players" panel shown over the slowly panning arena until the
/// room has six players.
class MatchmakingOverlay extends StatefulWidget {
  final NetworkService network;
  final String mapName;
  final String myName;
  final VoidCallback onCancel;

  const MatchmakingOverlay({
    super.key,
    required this.network,
    required this.mapName,
    required this.myName,
    required this.onCancel,
  });

  @override
  State<MatchmakingOverlay> createState() => _MatchmakingOverlayState();
}

class _MatchmakingOverlayState extends State<MatchmakingOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _spin;
  late final Timer _clock;
  int _elapsed = 0;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _elapsed++));
  }

  @override
  void dispose() {
    _spin.dispose();
    _clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0xB30B1020),
        child: SafeArea(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Container(
                width: 560,
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 18),
                decoration: BoxDecoration(
                  color: const Color(0xF0121829),
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: _kOutline, width: 4),
                  boxShadow: const [
                    BoxShadow(color: _kOutline, offset: Offset(0, 7)),
                    BoxShadow(color: Color(0x553B82F6), blurRadius: 40),
                  ],
                ),
                child: ValueListenableBuilder<List<String>>(
                  valueListenable: widget.network.lobbyPlayers,
                  builder: (context, names, _) {
                    final count = names.length.clamp(0, kMaxPlayers);
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            RotationTransition(
                              turns: _spin,
                              child: const Icon(Icons.autorenew_rounded, color: Color(0xFFFACC15), size: 30, shadows: kBrawlShadows),
                            ),
                            const SizedBox(width: 10),
                            const Text(
                              'RAKİPLER ARANIYOR',
                              style: TextStyle(fontFamily: 'LilitaOne', fontSize: 28, color: Colors.white, shadows: kBrawlShadows),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.mapName.toUpperCase()}  •  ${_fmt(_elapsed)}',
                          style: const TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w900, fontSize: 13, color: Color(0xFF8EA0C8)),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            for (int i = 0; i < kMaxPlayers; i++)
                              _Slot(
                                key: ValueKey(i < names.length ? names[i] : 'empty_$i'),
                                name: i < names.length ? names[i] : null,
                                isMe: i < names.length && names[i] == widget.myName,
                                palette: i < names.length && names[i] == widget.myName ? kMyPalette : kEnemyPalettes[(i * 3) % kEnemyPalettes.length],
                                spin: _spin,
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        // Progress bar
                        Container(
                          height: 22,
                          decoration: BoxDecoration(
                            color: const Color(0xFF0B1020),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: _kOutline, width: 3),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: Stack(
                              children: [
                                AnimatedFractionallySizedBox(
                                  duration: const Duration(milliseconds: 350),
                                  curve: Curves.easeOutBack,
                                  widthFactor: count / kMaxPlayers,
                                  heightFactor: 1,
                                  child: const DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [Color(0xFF6EE79A), Color(0xFF16A34A)],
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                      ),
                                    ),
                                  ),
                                ),
                                Center(
                                  child: Text(
                                    '$count / $kMaxPlayers OYUNCU',
                                    style: const TextStyle(fontFamily: 'LilitaOne', fontSize: 13, color: Colors.white, shadows: kBrawlShadows),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Arena dolunca maç otomatik başlar',
                          style: TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w800, fontSize: 12, color: Color(0xFF64748B)),
                        ),
                        const SizedBox(height: 12),
                        GestureDetector(
                          onTap: widget.onCancel,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 8),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFFB7185), Color(0xFFE11D48)],
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                              ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: _kOutline, width: 3),
                              boxShadow: const [BoxShadow(color: _kOutline, offset: Offset(0, 4))],
                            ),
                            child: const Text('İPTAL', style: TextStyle(fontFamily: 'LilitaOne', fontSize: 18, color: Colors.white, shadows: kBrawlShadows)),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _fmt(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

class _Slot extends StatelessWidget {
  final String? name;
  final bool isMe;
  final TeamPalette palette;
  final Animation<double> spin;

  const _Slot({super.key, required this.name, required this.isMe, required this.palette, required this.spin});

  @override
  Widget build(BuildContext context) {
    final filled = name != null;
    return SizedBox(
      width: 82,
      child: Column(
        children: [
          if (filled)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.3, end: 1.0),
              duration: const Duration(milliseconds: 420),
              curve: Curves.elasticOut,
              builder: (_, s, child) => Transform.scale(scale: s, child: child),
              child: Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(center: const Alignment(-0.3, -0.4), colors: [palette.light, palette.base, palette.dark]),
                  border: Border.all(color: isMe ? const Color(0xFFFACC15) : _kOutline, width: isMe ? 4 : 3),
                  boxShadow: const [BoxShadow(color: _kOutline, offset: Offset(0, 4))],
                ),
                alignment: Alignment.center,
                child: Text(
                  name!.characters.first.toUpperCase(),
                  style: const TextStyle(fontFamily: 'LilitaOne', fontSize: 28, color: Colors.white, shadows: kBrawlShadows),
                ),
              ),
            )
          else
            AnimatedBuilder(
              animation: spin,
              builder: (_, _) {
                final a = 0.35 + 0.25 * math.sin(spin.value * math.pi * 2);
                return Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF0B1020),
                    border: Border.all(color: Color.fromRGBO(148, 163, 184, a), width: 3),
                  ),
                  alignment: Alignment.center,
                  child: Text('?', style: TextStyle(fontFamily: 'LilitaOne', fontSize: 26, color: Color.fromRGBO(148, 163, 184, a))),
                );
              },
            ),
          const SizedBox(height: 6),
          Text(
            filled ? (isMe ? 'SEN' : name!) : 'bekleniyor',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Nunito',
              fontWeight: FontWeight.w900,
              fontSize: 12,
              color: filled ? (isMe ? const Color(0xFF7DD3FC) : Colors.white) : const Color(0xFF475569),
            ),
          ),
        ],
      ),
    );
  }
}

/// Big 3-2-1 before the match and a short "SAVAŞ!" when it starts.
class CountdownOverlay extends StatelessWidget {
  final NetworkService network;
  final bool showFight;

  const CountdownOverlay({super.key, required this.network, required this.showFight});

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: ValueListenableBuilder<int>(
          valueListenable: network.countdown,
          builder: (context, n, _) {
            final text = showFight ? 'SAVAŞ!' : '${n.clamp(1, 9)}';
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!showFight)
                    const Text(
                      'HAZIR OL',
                      style: TextStyle(fontFamily: 'LilitaOne', fontSize: 26, color: Colors.white, shadows: kBrawlShadows),
                    ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    transitionBuilder: (child, anim) => ScaleTransition(
                      scale: Tween(begin: 2.2, end: 1.0).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutBack)),
                      child: FadeTransition(opacity: anim, child: child),
                    ),
                    child: Text(
                      text,
                      key: ValueKey(text),
                      style: TextStyle(
                        fontFamily: 'LilitaOne',
                        fontSize: showFight ? 84 : 110,
                        height: 1.0,
                        color: showFight ? const Color(0xFFFACC15) : Colors.white,
                        shadows: const [
                          Shadow(color: _kOutline, offset: Offset(0, 6)),
                          Shadow(color: _kOutline, offset: Offset(-3, -3)),
                          Shadow(color: _kOutline, offset: Offset(3, -3)),
                          Shadow(color: _kOutline, offset: Offset(-3, 3)),
                          Shadow(color: _kOutline, offset: Offset(3, 3)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Shown when the local player is knocked out: no respawn, so they can
/// watch the rest of the match or go back to the lobby.
class EliminatedOverlay extends StatelessWidget {
  final int place;
  final int kills;
  final bool collapsed;
  final VoidCallback onWatch;
  final VoidCallback onLobby;

  const EliminatedOverlay({
    super.key,
    required this.place,
    required this.kills,
    required this.collapsed,
    required this.onWatch,
    required this.onLobby,
  });

  @override
  Widget build(BuildContext context) {
    if (collapsed) {
      return Positioned(
        left: 0,
        right: 0,
        bottom: 18,
        child: SafeArea(
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xE6121829),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: _kOutline, width: 3),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.visibility_rounded, color: Color(0xFF7DD3FC), size: 20),
                  const SizedBox(width: 6),
                  const Text('İZLİYORSUN', style: TextStyle(fontFamily: 'LilitaOne', fontSize: 16, color: Colors.white, shadows: kBrawlShadows)),
                  const SizedBox(width: 12),
                  GestureDetector(
                    onTap: onLobby,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF475569),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: _kOutline, width: 2),
                      ),
                      child: const Text('LOBİ', style: TextStyle(fontFamily: 'LilitaOne', fontSize: 14, color: Colors.white)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0x990B1020),
        child: SafeArea(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.5, end: 1.0),
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOutBack,
                builder: (_, s, child) => Transform.scale(scale: s, child: child),
                child: Container(
                  width: 420,
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 18),
                  decoration: BoxDecoration(
                    color: const Color(0xF0121829),
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(color: _kOutline, width: 4),
                    boxShadow: const [
                      BoxShadow(color: _kOutline, offset: Offset(0, 7)),
                      BoxShadow(color: Color(0x55E11D48), blurRadius: 40),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('ELENDİN!', style: TextStyle(fontFamily: 'LilitaOne', fontSize: 40, color: Color(0xFFFB7185), shadows: kBrawlShadows)),
                      const SizedBox(height: 4),
                      Text(
                        '#$place sırada bitirdin  •  $kills leş',
                        style: const TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w900, fontSize: 16, color: Colors.white),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Bu maçta yeniden doğma yok. Sonuçlar maç bitince gelir.',
                        style: TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w800, fontSize: 12, color: Color(0xFF8EA0C8)),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(child: _pill('LOBİ', const [Color(0xFF94A3B8), Color(0xFF475569)], onLobby)),
                          const SizedBox(width: 10),
                          Expanded(flex: 2, child: _pill('İZLE', const [Color(0xFF7DD3FC), Color(0xFF2563EB)], onWatch)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill(String text, List<Color> colors, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors, begin: Alignment.topCenter, end: Alignment.bottomCenter),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _kOutline, width: 3),
          boxShadow: const [BoxShadow(color: _kOutline, offset: Offset(0, 4))],
        ),
        child: Text(text, style: const TextStyle(fontFamily: 'LilitaOne', fontSize: 20, color: Colors.white, shadows: kBrawlShadows)),
      ),
    );
  }
}
