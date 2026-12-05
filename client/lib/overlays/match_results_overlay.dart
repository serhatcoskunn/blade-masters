import 'package:flutter/material.dart';

import '../models/game_models.dart';
import 'hud_overlay.dart' show kBrawlShadows;

const _kOutline = Color(0xFF0B0F1A);

/// End-of-match standings with the player's placement and rewards.
class MatchResultsOverlay extends StatelessWidget {
  final List<MatchResult> standings;
  final String myId;
  final int goldEarned;
  final VoidCallback onPlayAgain;
  final VoidCallback onLobby;

  const MatchResultsOverlay({
    super.key,
    required this.standings,
    required this.myId,
    required this.goldEarned,
    required this.onPlayAgain,
    required this.onLobby,
  });

  static String placeTitle(int rank) => switch (rank) {
        1 => 'ŞAMPİYON!',
        2 => 'HARİKA!',
        3 => 'İYİ İŞ!',
        _ => 'MAÇ BİTTİ',
      };

  @override
  Widget build(BuildContext context) {
    final myIndex = standings.indexWhere((r) => r.id == myId);
    final rank = myIndex + 1;
    final title = placeTitle(rank);
    final rankColor = switch (rank) {
      1 => const Color(0xFFFACC15),
      2 => const Color(0xFFE2E8F0),
      3 => const Color(0xFFF59E0B),
      _ => const Color(0xFF94A3B8),
    };

    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0xCC0B1020),
        child: SafeArea(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.6, end: 1.0),
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeOutBack,
                builder: (_, s, child) => Transform.scale(scale: s, child: child),
                child: Container(
                  width: 620,
                  padding: const EdgeInsets.fromLTRB(22, 16, 22, 18),
                  decoration: BoxDecoration(
                    color: const Color(0xF0121829),
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(color: _kOutline, width: 4),
                    boxShadow: [
                      const BoxShadow(color: _kOutline, offset: Offset(0, 7)),
                      BoxShadow(color: rankColor.withValues(alpha: 0.35), blurRadius: 40),
                    ],
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Placement badge
                      SizedBox(
                        width: 200,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(title, style: TextStyle(fontFamily: 'LilitaOne', fontSize: 26, color: rankColor, shadows: kBrawlShadows)),
                            const SizedBox(height: 8),
                            Container(
                              width: 112,
                              height: 112,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  center: const Alignment(-0.3, -0.4),
                                  colors: [Colors.white, rankColor, Color.lerp(rankColor, Colors.black, 0.45)!],
                                ),
                                border: Border.all(color: _kOutline, width: 4),
                                boxShadow: const [BoxShadow(color: _kOutline, offset: Offset(0, 5))],
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                rank > 0 ? '#$rank' : '-',
                                style: const TextStyle(fontFamily: 'LilitaOne', fontSize: 46, color: Colors.white, shadows: kBrawlShadows),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.fromLTRB(6, 4, 14, 4),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [Color(0xFFFDE047), Color(0xFFF59E0B)],
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                ),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(color: _kOutline, width: 3),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.monetization_on_rounded, color: Color(0xFF7C4A03), size: 22),
                                  const SizedBox(width: 4),
                                  Text('+$goldEarned ALTIN', style: const TextStyle(fontFamily: 'LilitaOne', fontSize: 17, color: Color(0xFF3B2402))),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      // Standings + buttons
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text('SIRALAMA', style: TextStyle(fontFamily: 'LilitaOne', fontSize: 16, color: Color(0xFF8EA0C8))),
                            const SizedBox(height: 6),
                            for (int i = 0; i < standings.length && i < 6; i++) _row(i, standings[i]),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(child: _button('LOBİ', const [Color(0xFF94A3B8), Color(0xFF475569)], onLobby)),
                                const SizedBox(width: 10),
                                Expanded(flex: 2, child: _button('TEKRAR OYNA', const [Color(0xFFA3F06A), Color(0xFF1C8A33)], onPlayAgain)),
                              ],
                            ),
                          ],
                        ),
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

  Widget _row(int i, MatchResult r) {
    final me = r.id == myId;
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: me ? const Color(0xFF1E3A5F) : const Color(0xFF0B1020),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: me ? const Color(0xFF38BDF8) : const Color(0xFF1E293B), width: 2),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: Text(
              '${i + 1}',
              style: TextStyle(
                fontFamily: 'LilitaOne',
                fontSize: 16,
                color: i == 0 ? const Color(0xFFFACC15) : const Color(0xFF94A3B8),
              ),
            ),
          ),
          Expanded(
            child: Text(
              me ? '${r.name} (SEN)' : r.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w900, fontSize: 14, color: me ? const Color(0xFF7DD3FC) : Colors.white),
            ),
          ),
          const Icon(Icons.local_fire_department_rounded, size: 16, color: Color(0xFFFB7185)),
          const SizedBox(width: 3),
          SizedBox(
            width: 26,
            child: Text('${r.kills}', style: const TextStyle(fontFamily: 'LilitaOne', fontSize: 15, color: Colors.white)),
          ),
          const Icon(Icons.close_rounded, size: 15, color: Color(0xFF64748B)),
          SizedBox(
            width: 22,
            child: Text('${r.deaths}', style: const TextStyle(fontFamily: 'LilitaOne', fontSize: 14, color: Color(0xFF94A3B8))),
          ),
        ],
      ),
    );
  }

  Widget _button(String text, List<Color> colors, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 50,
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
