import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/foundation.dart';

import '../models/blade_catalog.dart';

/// Blade sound effects. Only the local player's own blade makes sound —
/// enemy throws stay silent so the arena doesn't turn into noise.
class SfxService {
  SfxService._();

  static final Map<String, AudioPool> _pools = {};
  static bool _loading = false;

  static const _files = [
    'throw_straight.wav',
    'throw_boomerang.wav',
    'throw_chain.wav',
    'catch.wav',
    'catch_chain.wav',
    'hit.wav',
  ];

  /// Preloads every effect into a small pool so playback starts instantly.
  static Future<void> init() async {
    if (_loading) return;
    _loading = true;
    FlameAudio.audioCache.prefix = 'assets/audio/';
    MusicService._init();
    for (final f in _files) {
      try {
        _pools[f] = await FlameAudio.createPool(f, minPlayers: 1, maxPlayers: 3);
      } catch (e) {
        debugPrint('SFX load failed for $f: $e');
      }
    }
  }

  static void _play(String file, double volume) {
    final pool = _pools[file];
    if (pool == null) return;
    pool.start(volume: volume).catchError((Object e) {
      debugPrint('SFX play failed for $file: $e');
      return () async {};
    });
  }

  static void playThrow(BladeKind kind) {
    switch (kind) {
      case BladeKind.boomerang:
        _play('throw_boomerang.wav', 0.75);
      case BladeKind.chain:
        _play('throw_chain.wav', 0.7);
      case BladeKind.straight:
        _play('throw_straight.wav', 0.7);
    }
  }

  static void playCatch(BladeKind kind) =>
      _play(kind == BladeKind.chain ? 'catch_chain.wav' : 'catch.wav', 0.45);

  static void playHit() => _play('hit.wav', 0.8);
}

/// Looping battle music, played only while a match is in progress.
///
/// Track: "Fast Fight / Battle Music (looped)" — CC0, from OpenGameArt
/// (see assets/AUDIO_CREDITS.md). The loop seam was cross-faded so it
/// repeats without a click.
class MusicService {
  MusicService._();

  static const String _track = 'battle_loop.wav';
  static const double _volume = 0.32;
  static bool _ready = false;
  static bool _playing = false;

  static Future<void> _init() async {
    if (_ready) return;
    _ready = true;
    // Pauses with the app in the background and resumes on return
    FlameAudio.bgm.initialize();
    try {
      await FlameAudio.audioCache.load(_track);
    } catch (e) {
      debugPrint('Music preload failed: $e');
    }
  }

  static void startMatch() {
    if (_playing) return;
    _playing = true;
    FlameAudio.bgm.play(_track, volume: _volume).catchError((Object e) {
      _playing = false;
      debugPrint('Music play failed: $e');
    });
  }

  static void stop() {
    if (!_playing) return;
    _playing = false;
    FlameAudio.bgm.stop().catchError((Object e) => debugPrint('Music stop failed: $e'));
  }
}
