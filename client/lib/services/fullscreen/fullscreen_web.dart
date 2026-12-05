import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// True where the browser lets a page go fullscreen (not iPhone Safari,
/// which only allows it for installed home-screen apps).
bool get fullscreenSupported => web.document.fullscreenEnabled;

bool get isFullscreen => web.document.fullscreenElement != null;

/// Must be called from a user gesture (tap / click / key press).
Future<void> enterFullscreen() async {
  if (!fullscreenSupported || isFullscreen) return;
  try {
    await web.document.documentElement?.requestFullscreen().toDart;
  } catch (_) {
    return;
  }
  // Android Chrome can also lock the orientation once fullscreen
  try {
    await web.window.screen.orientation.lock('landscape').toDart;
  } catch (_) {}
}

Future<void> exitFullscreen() async {
  if (!isFullscreen) return;
  try {
    await web.document.exitFullscreen().toDart;
  } catch (_) {}
}

void onFullscreenChange(void Function() callback) {
  web.document.addEventListener('fullscreenchange', ((web.Event _) => callback()).toJS);
}
