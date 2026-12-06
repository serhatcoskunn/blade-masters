import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import 'hud_overlay.dart' show kBrawlShadows;

/// Short "CHAMPION!" moment shown over the arena when the local player wins,
/// before the results screen takes over. The arena stays visible behind it.
class VictoryOverlay extends StatelessWidget {
  /// True when the player is the only one left (not a win on time).
  final bool lastStanding;

  const VictoryOverlay({super.key, required this.lastStanding});

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 650),
          builder: (_, t, child) => DecoratedBox(
            // Soft vignette so the text reads on any map, the centre stays clear
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: 1.1,
                colors: [Colors.transparent, Color.fromRGBO(11, 16, 32, 0.55 * t)],
              ),
            ),
            child: Opacity(
              opacity: t.clamp(0.0, 1.0),
              child: Transform.scale(scale: 0.5 + 0.5 * Curves.easeOutBack.transform(t), child: child),
            ),
          ),
          child: Align(
            alignment: const Alignment(0, -0.45),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.emoji_events_rounded, size: 54, color: Color(0xFFFACC15), shadows: kBrawlShadows),
                  Text(
                    L10n.champion,
                    style: const TextStyle(
                      fontFamily: 'LilitaOne',
                      fontSize: 52,
                      letterSpacing: 2,
                      color: Color(0xFFFACC15),
                      shadows: [...kBrawlShadows, Shadow(color: Color(0xAAF59E0B), blurRadius: 24)],
                    ),
                  ),
                  Text(
                    lastStanding ? L10n.lastStanding : L10n.topOfArena,
                    style: const TextStyle(fontFamily: 'LilitaOne', fontSize: 20, color: Colors.white, shadows: kBrawlShadows),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
