import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../game/orbit_blade_game.dart';

/// Floating joystick on the left part of the screen. Uses raw pointer events
/// so it reacts on the very first touch (no drag slop) and supports
/// multi-touch alongside the throw button.
class VirtualJoystickOverlay extends StatefulWidget {
  final OrbitBladeGame game;

  const VirtualJoystickOverlay({super.key, required this.game});

  @override
  State<VirtualJoystickOverlay> createState() => _VirtualJoystickOverlayState();
}

class _VirtualJoystickOverlayState extends State<VirtualJoystickOverlay> {
  final _JoystickNotifier _joystick = _JoystickNotifier();
  static const double _radius = 58.0;
  static const double _deadZone = 5.0;
  int? _pointer;

  @override
  void dispose() {
    _joystick.dispose();
    super.dispose();
  }

  void _update(Offset pos) {
    final offset = pos - _joystick.basePos;
    final dist = offset.distance;
    if (dist > _radius * 1.6) {
      // Drag the base along so the stick never feels "stuck" at the edge
      _joystick.basePos = pos - offset / dist * _radius * 1.6;
    }
    final rel = pos - _joystick.basePos;
    final d = rel.distance;
    final clamped = math.min(d, _radius);
    final dir = d > 0 ? rel / d : Offset.zero;
    _joystick.updateKnob(_joystick.basePos + dir * clamped);

    if (d > _deadZone) {
      final norm = ((clamped - _deadZone) / (_radius - _deadZone)).clamp(0.0, 1.0);
      // Slight curve: small pushes stay precise, full push is full speed
      final out = math.min(1.0, norm * 1.15);
      widget.game.setJoystickInput(dir.dx * out, dir.dy * out);
    } else {
      widget.game.setJoystickInput(0, 0);
    }
  }

  void _release(int pointer) {
    if (pointer != _pointer) return;
    _pointer = null;
    _joystick.reset();
    widget.game.setJoystickInput(0, 0);
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final areaW = screen.width * 0.5;
    final areaH = screen.height * 0.78;
    _joystick.defaultPos = Offset(padding.left + 110, areaH - 95);

    return Align(
      alignment: Alignment.bottomLeft,
      child: SizedBox(
        width: areaW,
        height: areaH,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (_pointer != null) return;
            _pointer = e.pointer;
            _joystick.start(e.localPosition);
            widget.game.setJoystickInput(0, 0);
          },
          onPointerMove: (e) {
            if (e.pointer == _pointer) _update(e.localPosition);
          },
          onPointerUp: (e) => _release(e.pointer),
          onPointerCancel: (e) => _release(e.pointer),
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size(areaW, areaH),
              painter: _JoystickPainter(state: _joystick, radius: _radius),
            ),
          ),
        ),
      ),
    );
  }
}

class _JoystickNotifier extends ChangeNotifier {
  bool active = false;
  Offset basePos = const Offset(110, 110);
  Offset knobPos = const Offset(110, 110);
  Offset defaultPos = const Offset(110, 200);

  void start(Offset pos) {
    active = true;
    basePos = pos;
    knobPos = pos;
    notifyListeners();
  }

  void updateKnob(Offset pos) {
    knobPos = pos;
    notifyListeners();
  }

  void reset() {
    if (!active) return;
    active = false;
    notifyListeners();
  }
}

class _JoystickPainter extends CustomPainter {
  final _JoystickNotifier state;
  final double radius;

  static final Paint _baseFill = Paint()..color = const Color(0x4D0B0F1A);
  static final Paint _baseRing = Paint()
    ..color = const Color(0x99FFFFFF)
    ..strokeWidth = 3
    ..style = PaintingStyle.stroke;
  static final Paint _baseOutline = Paint()
    ..color = const Color(0x990B0F1A)
    ..strokeWidth = 6
    ..style = PaintingStyle.stroke;
  static final Paint _knobOutline = Paint()
    ..color = const Color(0xFF0B0F1A)
    ..strokeWidth = 3
    ..style = PaintingStyle.stroke;
  static final Paint _knobShadow = Paint()..color = const Color(0x55000000);
  static final Paint _arrow = Paint()..color = const Color(0x80FFFFFF);
  static final Paint _knobFill = Paint();

  _JoystickPainter({required this.state, required this.radius}) : super(repaint: state);

  @override
  void paint(Canvas canvas, Size size) {
    final base = state.active ? state.basePos : state.defaultPos;
    final knob = state.active ? state.knobPos : state.defaultPos;
    final idleAlpha = state.active ? 1.0 : 0.55;

    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, idleAlpha));
    canvas.drawCircle(base, radius, _baseFill);
    canvas.drawCircle(base, radius, _baseOutline);
    canvas.drawCircle(base, radius, _baseRing);

    // Direction arrows on the ring
    for (int i = 0; i < 4; i++) {
      final a = i * math.pi / 2;
      final c = base + Offset(math.cos(a), math.sin(a)) * (radius - 13);
      final path = Path()
        ..moveTo(c.dx + math.cos(a) * 6, c.dy + math.sin(a) * 6)
        ..lineTo(c.dx + math.cos(a + 2.3) * 6, c.dy + math.sin(a + 2.3) * 6)
        ..lineTo(c.dx + math.cos(a - 2.3) * 6, c.dy + math.sin(a - 2.3) * 6)
        ..close();
      canvas.drawPath(path, _arrow);
    }

    const kr = 26.0;
    canvas.drawCircle(knob + const Offset(0, 4), kr, _knobShadow);
    _knobFill.shader = RadialGradient(
      center: const Alignment(-0.35, -0.45),
      colors: const [Color(0xFFBFE6FF), Color(0xFF38A3F5), Color(0xFF1557B8)],
      stops: const [0.0, 0.55, 1.0],
    ).createShader(Rect.fromCircle(center: knob, radius: kr));
    canvas.drawCircle(knob, kr, _knobFill);
    canvas.drawCircle(knob, kr, _knobOutline);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _JoystickPainter oldDelegate) => oldDelegate.state != state || oldDelegate.radius != radius;
}
