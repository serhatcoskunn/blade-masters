/// Non-web platforms: the app is already fullscreen (immersive mode).
bool get fullscreenSupported => false;
bool get isFullscreen => false;
Future<void> enterFullscreen() async {}
Future<void> exitFullscreen() async {}
void onFullscreenChange(void Function() callback) {}
