import 'package:flutter/material.dart';

import '../game/orbit_blade_game.dart';
import 'hud_overlay.dart';

/// Big throw button. Fires on finger *down* (not on release) so throws land
/// exactly when the player taps, and it has a generous invisible hit area.
class ThrowButtonOverlay extends StatefulWidget {
  final OrbitBladeGame game;

  const ThrowButtonOverlay({super.key, required this.game});

  @override
  State<ThrowButtonOverlay> createState() => _ThrowButtonOverlayState();
}

class _ThrowButtonOverlayState extends State<ThrowButtonOverlay> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return Positioned(
      right: padding.right + 8,
      bottom: 8,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {
          widget.game.triggerThrow();
          setState(() => _pressed = true);
        },
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: HudAutoFade(
            game: widget.game,
            idleOpacity: _pressed ? 1.0 : 0.82,
            busyOpacity: _pressed ? 0.8 : 0.45,
            child: ValueListenableBuilder<bool>(
              valueListenable: widget.game.bladeInOrbitNotifier,
              builder: (context, ready, _) {
                return AnimatedScale(
                  scale: _pressed ? 0.9 : 1.0,
                  duration: const Duration(milliseconds: 70),
                  child: Container(
                    width: 104,
                    height: 104,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        center: const Alignment(-0.3, -0.45),
                        radius: 0.9,
                        colors: ready
                            ? const [Color(0xFFFFF08A), Color(0xFFFF8A1F), Color(0xFFD9261C)]
                            : const [Color(0xFFA8B3C2), Color(0xFF64748B), Color(0xFF334155)],
                        stops: const [0.0, 0.5, 1.0],
                      ),
                      border: Border.all(color: const Color(0xFF0B0F1A), width: 4),
                      boxShadow: [
                        const BoxShadow(color: Color(0xFF0B0F1A), offset: Offset(0, 5)),
                        if (ready) const BoxShadow(color: Color(0x80FF6A00), blurRadius: 22),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          ready ? Icons.rotate_right_rounded : Icons.hourglass_bottom_rounded,
                          color: Colors.white,
                          size: 30,
                          shadows: kBrawlShadows,
                        ),
                        const Text(
                          'FIRLAT',
                          style: TextStyle(
                            fontFamily: 'LilitaOne',
                            color: Colors.white,
                            fontSize: 17,
                            letterSpacing: 0.6,
                            shadows: kBrawlShadows,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
