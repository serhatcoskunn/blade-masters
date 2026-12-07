import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/blade_catalog.dart';

/// One preloaded sound effect.
abstract class _Sfx {
  Future<void> play(double volume);
}

/// iOS / web: a small AudioPool (works smoothly there).
class _PoolSfx implements _Sfx {
  final AudioPool pool;
  _PoolSfx(this.pool);

  @override
  Future<void> play(double volume) => pool.start(volume: volume);
}

/// Android: plays through the app's own SoundPool (MainActivity.kt) on a
/// background platform thread.
///
/// The audioplayers plugin runs every audio call on Android's main thread.
/// On some devices those calls block for 200+ ms while music is playing,
/// and since Flutter takes vsync and touch input from that thread, the game
/// froze on every throw. Here the calls never touch the main thread.
class _NativeSfx implements _Sfx {
  static const _channel = MethodChannel('orbitblade/sfx');
  final int id;
  _NativeSfx(this.id);

  static Future<_NativeSfx> load(String file) async {
    final id = await _channel.invokeMethod<int>('load', {'asset': 'assets/audio/$file'});
    return _NativeSfx(id ?? 0);
  }

  @override
  Future<void> play(double volume) => _channel.invokeMethod<void>('play', {'id': id, 'volume': volume});
}

/// Blade sound effects. Only the local player's own blade makes sound —
/// enemy throws stay silent so the arena doesn't turn into noise.
class SfxService {
  SfxService._();

  static final Map<String, _Sfx> _sounds = {};
  static bool _loading = false;

  static const _files = [
    'throw_straight.wav',
    'throw_boomerang.wav',
    'throw_chain.wav',
    'catch.wav',
    'catch_chain.wav',
    'hit.wav',
    'countdown_tick.wav',
    'throw_slap.wav',
    'slap.wav',
    'countdown_go.wav',
  ];

  static bool get _useNative => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Preloads every effect so playback starts instantly.
  static Future<void> init() async {
    if (_loading) return;
    _loading = true;
    FlameAudio.audioCache.prefix = 'assets/audio/';
    MusicService._init();
    for (final f in _files) {
      try {
        _sounds[f] = _useNative
            ? await _NativeSfx.load(f)
            : _PoolSfx(await FlameAudio.createPool(f, minPlayers: 1, maxPlayers: 3));
      } catch (e) {
        debugPrint('SFX load failed for $f: $e');
      }
    }
  }

  static void _play(String file, double volume) {
    final sfx = _sounds[file];
    if (sfx == null) return;
    sfx.play(volume).catchError((Object e) => debugPrint('SFX play failed for $file: $e'));
  }

  static void playThrow(BladeKind kind) {
    switch (kind) {
      case BladeKind.boomerang:
      case BladeKind.shuriken:
        _play('throw_boomerang.wav', 0.75);
      case BladeKind.chain:
        _play('throw_chain.wav', 0.7);
      case BladeKind.slap:
        _play('throw_slap.wav', 0.75);
      case BladeKind.straight:
        _play('throw_straight.wav', 0.7);
    }
  }

  static void playCatch(BladeKind kind) =>
      _play(kind == BladeKind.chain ? 'catch_chain.wav' : 'catch.wav', 0.45);

  static void playHit() => _play('hit.wav', 0.8);

  /// The Ottoman slap landing: a loud, fleshy "ŞAAK!".
  static void playSlap() => _play('slap.wav', 0.95);

  /// One beat of the pre-match 3-2-1.
  static void playCountdownTick() => _play('countdown_tick.wav', 0.8);

  /// The "SAVAŞ!" moment when the match starts.
  static void playCountdownGo() => _play('countdown_go.wav', 0.9);
}

/// Looping battle music, played only while a match is in progress.
///
/// Track: "Fast Fight / Battle Music (looped)" — CC0, from OpenGameArt
/// (see assets/AUDIO_CREDITS.md). The loop seam was cross-faded so it
/// repeats without a click.
///
/// On Android the music runs on a native MediaPlayer (MainActivity.kt):
/// audioplayers looped it on the main thread and the game froze each time
/// the track wrapped around. iOS / web keep using FlameAudio.bgm.
class MusicService {
  MusicService._();

  static const MethodChannel _channel = MethodChannel('orbitblade/sfx');
  static const String _track = 'battle_loop.wav';
  static const double _volume = 0.32;
  static bool _ready = false;
  static bool _playing = false;
  static Future<void>? _nativeLoad;

  static bool get _useNative => SfxService._useNative;

  static Future<void> _init() async {
    if (_ready) return;
    _ready = true;
    if (_useNative) {
      _nativeLoad = _channel
          .invokeMethod<void>('musicLoad', {'asset': 'assets/audio/$_track'})
          .catchError((Object e) => debugPrint('Music preload failed: $e'));
      return;
    }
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
    if (_useNative) {
      (_nativeLoad ?? Future<void>.value()).then((_) {
        // Stopped again before the track finished loading
        if (!_playing) return null;
        return _channel.invokeMethod<void>('musicPlay', {'volume': _volume});
      }).catchError((Object e) {
        _playing = false;
        debugPrint('Music play failed: $e');
      });
      return;
    }
    FlameAudio.bgm.play(_track, volume: _volume).catchError((Object e) {
      _playing = false;
      debugPrint('Music play failed: $e');
    });
  }

  static void stop() {
    if (!_playing) return;
    _playing = false;
    if (_useNative) {
      _channel.invokeMethod<void>('musicStop').catchError((Object e) => debugPrint('Music stop failed: $e'));
      return;
    }
    FlameAudio.bgm.stop().catchError((Object e) => debugPrint('Music stop failed: $e'));
  }
}
