import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/fullscreen.dart';

/// Round toggle shown only on the web, where the browser allows fullscreen.
class FullscreenButton extends StatefulWidget {
  final double size;
  const FullscreenButton({super.key, this.size = 38});

  @override
  State<FullscreenButton> createState() => _FullscreenButtonState();
}

class _FullscreenButtonState extends State<FullscreenButton> {
  @override
  void initState() {
    super.initState();
    onFullscreenChange(() {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || !fullscreenSupported) return const SizedBox.shrink();
    final full = isFullscreen;
    return GestureDetector(
      onTap: () => full ? exitFullscreen() : enterFullscreen(),
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF0EA5E9),
          border: Border.all(color: const Color(0xFF0B0F1A), width: 2.5),
          boxShadow: const [BoxShadow(color: Color(0xFF0B0F1A), offset: Offset(0, 3))],
        ),
        child: Icon(
          full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
          color: Colors.white,
          size: widget.size * 0.62,
        ),
      ),
    );
  }
}
