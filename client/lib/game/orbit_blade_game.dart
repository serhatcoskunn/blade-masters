import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flame/events.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/blade_catalog.dart';
import '../models/game_models.dart';
import '../models/map_config.dart';
import '../network/network_service.dart';
import '../services/sfx_service.dart';
import '../services/storage_service.dart';
import 'art.dart';
import 'sim.dart';

const int kMaxParticles = 160;
const int kMaxFloatingTexts = 24;
const int kMaxTrailPoints = 14;
const double kTrailLife = 0.2;

/// How far behind the server timeline remote entities are drawn (ms). Gives
/// the interpolator two snapshots or more to blend between at 20 Hz.
const double kInterpDelayMs = 120;

/// Visible arena area every player gets, in world units (≈ 1150 × 560).
const double kViewWorldW = 1150;
const double kViewWorldH = 560;

class _PredSample {
  double t;
  double x;
  double y;
  _PredSample(this.t, this.x, this.y);
}

class OrbitBladeGame extends FlameGame with KeyboardEvents {
  final NetworkService network;

  OrbitBladeGame({required this.network});

  MapConfigData currentMap = kMapConfigs[0];

  String mySessionId = 'local_player';
  PlayerStateModel? localPlayer;
  BladeSpec activeSpec = kBladeCatalog[0];

  final Map<String, PlayerStateModel> players = {};
  final List<PowerUpStateModel> powerUps = [];
  final List<ParticleEffect> particles = [];
  final List<ShockwaveEffect> shockwaves = [];
  final List<FloatingCombatText> floatingTexts = [];
  final List<KillFeedEntry> _killFeed = [];

  // Camera (world units) and zoom (screen px per world unit)
  double cameraX = kWorldWidth / 2;
  double cameraY = kWorldHeight / 2;
  double zoom = 1.0;

  /// Camera centre actually used by the last frame (after clamping).
  double _renderCamX = kWorldWidth / 2;
  double _renderCamY = kWorldHeight / 2;

  /// True if a player or a flying blade is currently drawn inside
  /// [screenRect] (logical screen pixels). The HUD uses it to fade panels
  /// that would otherwise hide the action.
  bool isScreenAreaBusy(Rect screenRect) {
    if (size.x <= 0) return false;
    final halfW = size.x / 2;
    final halfH = size.y / 2;
    Offset toScreen(double wx, double wy) => Offset((wx - _renderCamX) * zoom + halfW, (wy - _renderCamY) * zoom + halfH);
    for (final p in players.values) {
      if (!p.alive) continue;
      final r = screenRect.inflate(p.radius * zoom);
      if (r.contains(toScreen(p.renderX, p.renderY))) return true;
      if (p.bladeState != BladeCombatState.orbit && screenRect.inflate(14 * zoom).contains(toScreen(p.renderBladeX, p.renderBladeY))) {
        return true;
      }
    }
    return false;
  }
  double _lookX = 0;
  double _lookY = 0;

  double globalTime = 0.0;
  double screenShakeTimer = 0.0;
  double screenShakeMag = 0.0;
  double hitStopTimer = 0.0;
  double _damageFlash = 0.0;

  // HUD notifiers
  final ValueNotifier<double> hpNotifier = ValueNotifier(1.0);
  final ValueNotifier<int> goldNotifier = ValueNotifier(0);
  final ValueNotifier<int> killsNotifier = ValueNotifier(0);
  final ValueNotifier<String> buffsNotifier = ValueNotifier('');
  final ValueNotifier<int> matchTimeNotifier = ValueNotifier(0);
  final ValueNotifier<bool> bladeInOrbitNotifier = ValueNotifier(true);

  /// Our blade's state last frame — detects the catch for its sound.
  BladeCombatState _lastMyBladeState = BladeCombatState.orbit;
  final ValueNotifier<List<LeaderboardEntry>> leaderboardNotifier = ValueNotifier([]);
  final ValueNotifier<List<KillFeedEntry>> killFeedNotifier = ValueNotifier([]);
  final ValueNotifier<String> connectionNotifier = ValueNotifier('');

  /// Players still in the match (no respawns — last one standing wins).
  final ValueNotifier<int> aliveNotifier = ValueNotifier(0);

  /// Bumped when the match drops to the last 2 survivors (showdown banner).
  final ValueNotifier<int> showdownNotifier = ValueNotifier(0);

  /// True once the local player has been knocked out (spectating).
  final ValueNotifier<bool> eliminatedNotifier = ValueNotifier(false);

  /// Who the camera follows after we are knocked out.
  String? _spectateId;

  // Input
  double joystickDx = 0.0;
  double joystickDy = 0.0;
  final Set<LogicalKeyboardKey> _pressedKeys = {};
  final math.Random _random = math.Random();
  double _lastSentMx = 0.0;
  double _lastSentMy = 0.0;
  double _resendTimer = 0.0;

  // Online client-side prediction of the local player
  final List<_PredSample> _predHistory = [];
  bool _wasOffline = false;
  double _hudTimer = 0;

  GameArt? _art;

  // Text cache (LRU via insertion order)
  final Map<String, TextPainter> _textCache = {};
  static const int _maxTextCacheSize = 128;

  // Reusable buffers for batched particle drawing
  final Float32List _atlasXform = Float32List(kMaxParticles * 4);
  final Float32List _atlasRects = Float32List(kMaxParticles * 4);
  final Int32List _atlasColors = Int32List(kMaxParticles);
  final Float32List _aimPoints = Float32List(128);
  final List<_RenderItem> _renderables = [];

  // Paints (allocated once)
  static final Paint _spritePaint = Paint()..filterQuality = FilterQuality.low;
  static final Paint _tintPaint = Paint()..filterQuality = FilterQuality.low;
  static final Paint _atlasPaint = Paint()..filterQuality = FilterQuality.low;
  static final Paint _fill = Paint();
  static final Paint _stroke = Paint()..style = PaintingStyle.stroke;
  static final Paint _trailPaint = Paint();
  static final Paint _aimPaint = Paint()
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 5.0;
  Paint? _vignettePaint;
  Paint? _hurtPaint;
  Size _vignetteSize = Size.zero;

  @override
  Color backgroundColor() => const Color(0xFF14161F);

  @override
  Future<void> onLoad() async {
    await super.onLoad();

    goldNotifier.value = StorageService.getGold();
    activeSpec = getBladeSpecById(StorageService.getEquippedBlade());
    currentMap = getMapConfigById(network.activeMapId ?? StorageService.getSelectedMap());

    network.onStateSync = _handleStateSync;
    network.onHit = _handleHit;
    network.onKill = _handleKill;
    network.onPowerUp = _handlePowerUp;

    _art = GameArt();
    _ensureMapArt();
    SfxService.init();
    network.phase.addListener(_onPhaseChanged);
    _onPhaseChanged();
  }

  /// Battle music plays only while the match is on.
  void _onPhaseChanged() {
    if (network.phase.value == MatchPhase.playing) {
      MusicService.startMatch();
    } else {
      MusicService.stop();
    }
  }

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    // Every screen shows the same amount of arena (same visible area in
    // world units), whatever its size or resolution — nobody gets to see
    // more of the map just by having a bigger display.
    zoom = math.sqrt((size.x * size.y) / (kViewWorldW * kViewWorldH));
  }

  double get _floorScale {
    final views = ui.PlatformDispatcher.instance.views;
    final dpr = views.isEmpty ? 2.0 : views.first.devicePixelRatio;
    return (dpr * zoom).clamp(1.25, 2.0);
  }

  void _ensureMapArt() {
    _art?.ensureMap(currentMap, _floorScale);
  }

  void updateActiveSpec(BladeSpec spec) {
    activeSpec = spec;
  }

  void switchMap(String mapId) {
    currentMap = getMapConfigById(mapId);
    if (_art != null) _ensureMapArt();
  }

  @override
  void onRemove() {
    network.phase.removeListener(_onPhaseChanged);
    MusicService.stop();
    for (final tp in _textCache.values) {
      tp.dispose();
    }
    _textCache.clear();
    _art?.dispose();
    _art = null;
    super.onRemove();
  }

  void setJoystickInput(double dx, double dy) {
    joystickDx = dx;
    joystickDy = dy;
  }

  void triggerThrow() {
    final me = localPlayer;
    if (me == null || !me.alive || me.bladeState != BladeCombatState.orbit || !network.isPlaying) return;
    final angle = me.bladeAngle;
    if (!network.isOfflinePractice) {
      // Predict the throw locally so it leaves the instant the button is hit
      ArenaSim.throwBlade(me, angle);
    }
    network.sendThrow(angle);
    SfxService.playThrow(getBladeSpecById(me.bladeId).kind);
    _lastMyBladeState = BladeCombatState.out;
    bladeInOrbitNotifier.value = false;
    HapticFeedback.selectionClick();
  }

  void triggerShake(double mag, double duration) {
    screenShakeMag = math.max(screenShakeMag, mag);
    screenShakeTimer = math.max(screenShakeTimer, duration);
  }

  // ===========================================================================
  // EFFECTS
  // ===========================================================================

  void _spawnBurst(double x, double y, Color color, int count, {double speed = 1.0, bool debris = true}) {
    for (int i = 0; i < count; i++) {
      if (particles.length >= kMaxParticles) break;
      final a = (math.pi * 2 * i) / count + _random.nextDouble() * 0.6;
      final spd = (140.0 + _random.nextDouble() * 260.0) * speed;
      final isGlow = !debris || i.isEven;
      final life = 0.25 + _random.nextDouble() * 0.25;
      particles.add(ParticleEffect(
        x: x,
        y: y,
        vx: math.cos(a) * spd,
        vy: math.sin(a) * spd,
        life: life,
        maxLife: life,
        size: isGlow ? 10.0 + _random.nextDouble() * 10.0 : 3.0 + _random.nextDouble() * 3.0,
        color: isGlow ? color : Color.lerp(color, Colors.white, 0.35)!,
        glow: isGlow,
        drag: isGlow ? 5.0 : 2.5,
      ));
    }
  }

  void _addShockwave(double x, double y, Color color, double radius, [double life = 0.35]) {
    if (shockwaves.length > 12) shockwaves.removeAt(0);
    shockwaves.add(ShockwaveEffect(x: x, y: y, maxRadius: radius, color: color, life: life, maxLife: life));
  }

  void _addFloatingText(double x, double y, String text, Color color, {double size = 16}) {
    if (floatingTexts.length >= kMaxFloatingTexts) floatingTexts.removeAt(0);
    floatingTexts.add(FloatingCombatText(
      x: x + (_random.nextDouble() - 0.5) * 14,
      y: y,
      text: text,
      color: color,
      size: size,
    ));
  }

  @override
  KeyEventResult onKeyEvent(KeyEvent event, Set<LogicalKeyboardKey> keysPressed) {
    _pressedKeys
      ..clear()
      ..addAll(keysPressed);
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.space) {
      triggerThrow();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ===========================================================================
  // NETWORK EVENTS
  // ===========================================================================

  void _handleStateSync(List<PlayerStateModel> serverPlayers, List<PowerUpStateModel> serverPowerUps, int matchTime, double serverT) {
    matchTimeNotifier.value = matchTime;
    final offline = network.isOfflinePractice;

    if (offline != _wasOffline || mySessionId != network.mySessionId) {
      // Mode or session changed (e.g. fell back to practice): start clean
      _wasOffline = offline;
      mySessionId = network.mySessionId;
      players.clear();
      localPlayer = null;
      _predHistory.clear();
      final mapId = network.activeMapId;
      if (mapId != null && mapId != currentMap.id) switchMap(mapId);
    }

    if (offline) {
      // The practice sim hands us its live objects; draw them directly
      if (players.length != serverPlayers.length) {
        players.clear();
        for (final sp in serverPlayers) {
          players[sp.id] = sp;
        }
      }
    } else {
      final received = <String>{};
      for (final sp in serverPlayers) {
        received.add(sp.id);
        final existing = players[sp.id];
        if (sp.id == mySessionId) {
          if (existing == null) {
            players[sp.id] = sp;
            cameraX = sp.x;
            cameraY = sp.y;
          } else {
            _reconcileLocal(existing, sp);
          }
          continue;
        }
        if (existing == null) {
          players[sp.id] = sp;
          sp.snaps.add(NetSnap(serverT, sp.x, sp.y, sp.bladeX, sp.bladeY, sp.facing, sp.bladeSpin));
        } else {
          _copyServerState(existing, sp);
          final snaps = existing.snaps;
          if (snaps.isNotEmpty) {
            final last = snaps.last;
            final jump = hypot(sp.x - last.x, sp.y - last.y);
            if (jump > 180) {
              // Respawn: teleport instead of sliding across the arena
              snaps.clear();
              existing.renderX = sp.x;
              existing.renderY = sp.y;
              existing.displayHp = sp.hp;
              existing.trail.clear();
            } else if (serverT <= last.t) {
              continue;
            }
          }
          snaps.add(NetSnap(serverT, sp.x, sp.y, sp.bladeX, sp.bladeY, sp.facing, sp.bladeSpin));
          if (snaps.length > 12) snaps.removeAt(0);
        }
      }
      players.removeWhere((id, _) => !received.contains(id));
    }

    powerUps
      ..clear()
      ..addAll(serverPowerUps);

    final me = players[mySessionId];
    localPlayer = me;
    if (me != null) {
      hpNotifier.value = (me.hp / me.maxHp).clamp(0.0, 1.0);
      killsNotifier.value = me.kills;
      bladeInOrbitNotifier.value = me.bladeState == BladeCombatState.orbit;
      final buffs = <String>[];
      if (me.powerTimer > 0) buffs.add('2X GÜÇ ${me.powerTimer.ceil()}s');
      if (me.shieldHits > 0) buffs.add('KALKAN');
      final b = buffs.join(' • ');
      if (b != buffsNotifier.value) buffsNotifier.value = b;
    }
    int alive = 0;
    for (final p in players.values) {
      if (p.alive) alive++;
    }
    final prevAlive = aliveNotifier.value;
    if (alive != prevAlive) {
      if (alive == 2 && prevAlive > 2 && network.isPlaying) showdownNotifier.value++;
      aliveNotifier.value = alive;
    }
    if (me != null && !me.alive && !eliminatedNotifier.value) eliminatedNotifier.value = true;

    _updateLeaderboard();
  }

  void _copyServerState(PlayerStateModel dst, PlayerStateModel src) {
    dst.name = src.name;
    dst.hp = src.hp;
    dst.maxHp = src.maxHp;
    dst.kills = src.kills;
    dst.speed = src.speed;
    dst.radius = src.radius;
    dst.bladeId = src.bladeId;
    dst.characterId = src.characterId;
    dst.bladeState = src.bladeState;
    dst.bladeAngle = src.bladeAngle;
    dst.frozenAngle = src.frozenAngle;
    dst.orbitRadius = src.orbitRadius;
    dst.powerTimer = src.powerTimer;
    dst.shieldHits = src.shieldHits;
    dst.shieldTimer = src.shieldTimer;
    dst.isHidden = src.isHidden;
    dst.inBush = src.inBush;
    dst.alive = src.alive;
    dst.x = src.x;
    dst.y = src.y;
    dst.facing = src.facing;
    dst.bladeX = src.bladeX;
    dst.bladeY = src.bladeY;
    dst.bladeSpin = src.bladeSpin;
  }

  /// Gently pulls the predicted local player towards the server position it
  /// had one round trip ago; snaps on respawn.
  void _reconcileLocal(PlayerStateModel me, PlayerStateModel sp) {
    me.name = sp.name;
    me.hp = sp.hp;
    me.maxHp = sp.maxHp;
    me.kills = sp.kills;
    me.alive = sp.alive;
    me.speed = sp.speed;
    me.radius = sp.radius;
    me.orbitRadius = sp.orbitRadius;
    me.powerTimer = sp.powerTimer;
    me.shieldHits = sp.shieldHits;
    me.shieldTimer = sp.shieldTimer;
    me.bladeId = sp.bladeId;
    me.characterId = sp.characterId;

    if (!network.isPlaying) {
      me.x = sp.x;
      me.y = sp.y;
      me.facing = sp.facing;
      me.bladeState = sp.bladeState;
      me.bladeAngle = sp.bladeAngle;
      me.bladeX = sp.bladeX;
      me.bladeY = sp.bladeY;
      me.bladeSpin = sp.bladeSpin;
      _predHistory.clear();
      return;
    }

    final now = network.nowMs;
    final past = _historyAt(now - network.rttMs - 16);
    final hx = past?.x ?? me.x;
    final hy = past?.y ?? me.y;
    final ex = sp.x - hx;
    final ey = sp.y - hy;
    final err = hypot(ex, ey);

    if (err > 160) {
      // Respawned or badly desynced: jump to the server's truth
      me.x = sp.x;
      me.y = sp.y;
      me.renderX = sp.x;
      me.renderY = sp.y;
      me.displayHp = sp.hp;
      me.bladeState = BladeCombatState.orbit;
      me.bladeAngle = sp.bladeAngle;
      me.trail.clear();
      _predHistory.clear();
      cameraX = sp.x;
      cameraY = sp.y;
      return;
    }
    if (err < 0.5) return;

    const k = 0.2;
    final cx = ex * k;
    final cy = ey * k;
    final moved = resolveWallCollision(me.x + cx, me.y + cy, me.radius, currentMap);
    me.x = moved.x;
    me.y = moved.y;
    for (final s in _predHistory) {
      s.x += cx;
      s.y += cy;
    }
  }

  _PredSample? _historyAt(double t) {
    if (_predHistory.isEmpty) return null;
    if (t <= _predHistory.first.t) return _predHistory.first;
    for (int i = _predHistory.length - 1; i >= 0; i--) {
      final s = _predHistory[i];
      if (s.t <= t) {
        if (i == _predHistory.length - 1) return s;
        final n = _predHistory[i + 1];
        final f = ((t - s.t) / math.max(0.001, n.t - s.t)).clamp(0.0, 1.0);
        return _PredSample(t, s.x + (n.x - s.x) * f, s.y + (n.y - s.y) * f);
      }
    }
    return _predHistory.first;
  }

  void _updateLeaderboard() {
    final board = players.values
        .map((p) => LeaderboardEntry(
              name: p.id == mySessionId ? 'SEN' : p.name,
              kills: p.kills,
              isMe: p.id == mySessionId,
              alive: p.alive,
            ))
        .toList()
      ..sort((a, b) => b.kills.compareTo(a.kills));
    board.sort((a, b) => (a.alive == b.alive) ? 0 : (a.alive ? -1 : 1));

    final top = board.length > 4 ? board.sublist(0, 4) : board;
    if (!top.any((e) => e.isMe)) {
      final mine = board.where((e) => e.isMe);
      if (mine.isNotEmpty && top.isNotEmpty) top[top.length - 1] = mine.first;
    }

    final current = leaderboardNotifier.value;
    bool changed = current.length != top.length;
    if (!changed) {
      for (int i = 0; i < top.length; i++) {
        if (current[i].name != top[i].name || current[i].kills != top[i].kills || current[i].alive != top[i].alive) {
          changed = true;
          break;
        }
      }
    }
    if (changed) leaderboardNotifier.value = top;
  }

  static Color _parseHex(String hex) {
    try {
      var h = hex.replaceAll('#', '');
      if (h.length == 6) h = 'FF$h';
      return Color(int.parse(h, radix: 16));
    } catch (_) {
      return const Color(0xFFFACC15);
    }
  }

  void _handleHit(double x, double y, double damage, String targetId, String attackerId, String colorHex) {
    final mine = attackerId == mySessionId;
    final onMe = targetId == mySessionId;

    if (damage == 0 && targetId == 'wall') {
      // Our own blade's bounce is shown by the local prediction instead
      if (mine && !network.isOfflinePractice) return;
      _spawnBurst(x, y, const Color(0xFFFFE7A3), 6, speed: 0.6);
      return;
    }

    final target = players[targetId];
    final tx = target?.renderX ?? x;
    final ty = target?.renderY ?? y;
    target?.flashTimer = 0.16;

    final attacker = players[attackerId];
    final attackKind = attacker == null ? BladeKind.straight : getBladeSpecById(attacker.bladeId).kind;

    // Only our own blade is heard; a slap is loud enough for both sides
    if (attackKind == BladeKind.slap) {
      if (mine || onMe) SfxService.playSlap();
    } else if (mine) {
      SfxService.playHit();
    }

    if (attacker != null && isTethered(attackKind)) {
      if (target != null) {
        if (attackKind == BladeKind.slap) {
          _addShockwave(tx, ty, const Color(0xFFFCA5A5), 58, 0.22);
          _addFloatingText(tx, ty - 52, 'ŞAAK!', const Color(0xFFFFE4C4), size: 24);
        } else {
          _addShockwave(tx, ty, const Color(0xFFC084FC), 34, 0.18);
        }
      }
      if (!network.isOfflinePractice) {
        // Our blade is predicted locally: pull the chain / arm back on a hit
        final me = localPlayer;
        if (mine && me != null && me.bladeState == BladeCombatState.out) {
          me.bladeState = BladeCombatState.returning;
        }
        // ...and feel the yank / the slap right away when it is us
        if (onMe && me != null) ArenaSim.applyHitImpulse(attackKind, me, attacker.x, attacker.y);
      }
    }

    if (damage == 0) {
      _spawnBurst(tx, ty, const Color(0xFF38BDF8), 12);
      _addShockwave(tx, ty, const Color(0xFF7DD3FC), 46);
      _addFloatingText(tx, ty - 34, 'BLOK!', const Color(0xFF7DD3FC));
      if (mine || onMe) {
        hitStopTimer = 0.035;
        triggerShake(5, 0.12);
      }
      return;
    }

    final col = _parseHex(colorHex);
    _spawnBurst(tx, ty, col, 14);
    _spawnBurst(tx, ty, const Color(0xFFFFF3C4), 4, speed: 0.5, debris: false);
    _addShockwave(tx, ty, Colors.white, 40, 0.22);
    _addFloatingText(
      tx,
      ty - 36,
      '-${damage.toInt()}',
      onMe ? const Color(0xFFFF5A5A) : const Color(0xFFFFE066),
      size: mine ? 22 : 17,
    );
    if (mine) {
      hitStopTimer = 0.05;
      triggerShake(7, 0.16);
      HapticFeedback.lightImpact();
    } else if (onMe) {
      hitStopTimer = 0.04;
      triggerShake(10, 0.22);
      _damageFlash = 1.0;
      HapticFeedback.mediumImpact();
    }
  }

  void _handleKill(String killerId, String victimId, String killerName, String victimName, int goldAwarded) {
    final victim = players[victimId];
    if (victim != null) {
      final pal = GameArt.paletteFor(victim, victimId == mySessionId);
      _spawnBurst(victim.renderX, victim.renderY, pal.base, 22, speed: 1.3);
      _spawnBurst(victim.renderX, victim.renderY, Colors.white, 8, speed: 0.8, debris: false);
      _addShockwave(victim.renderX, victim.renderY, pal.light, 90, 0.45);
    }

    if (killerId == mySessionId && goldAwarded > 0) {
      StorageService.addGold(goldAwarded);
      goldNotifier.value += goldAwarded;
      final me = localPlayer;
      _addFloatingText(
        me?.renderX ?? kWorldWidth / 2,
        (me?.renderY ?? kWorldHeight / 2) - 54,
        '+$goldAwarded ALTIN',
        const Color(0xFFFACC15),
        size: 20,
      );
      HapticFeedback.heavyImpact();
    }
    if (victimId == mySessionId) {
      triggerShake(14, 0.3);
      _damageFlash = 1.0;
      _spectateId = killerId;
    }
    victim?.trail.clear();

    _killFeed.add(KillFeedEntry(
      killer: killerId == mySessionId ? 'SEN' : killerName,
      victim: victimId == mySessionId ? 'SEN' : victimName,
      involvesMe: killerId == mySessionId || victimId == mySessionId,
      time: globalTime,
    ));
    while (_killFeed.length > 4) {
      _killFeed.removeAt(0);
    }
    killFeedNotifier.value = List.of(_killFeed);
  }

  void _handlePowerUp(String playerId, PowerType type, double x, double y) {
    final Color col;
    final String txt;
    switch (type) {
      case PowerType.damage:
        col = const Color(0xFFFB923C);
        txt = '2X GÜÇ!';
        break;
      case PowerType.heal:
        col = const Color(0xFF4ADE80);
        txt = '+45 CAN';
        break;
      case PowerType.shield:
        col = const Color(0xFF38BDF8);
        txt = 'KALKAN';
        break;
    }
    _spawnBurst(x, y, col, 16, debris: false);
    _addShockwave(x, y, col, 70, 0.4);
    _addFloatingText(x, y - 34, txt, col, size: 18);
  }

  // ===========================================================================
  // UPDATE
  // ===========================================================================

  @override
  void update(double dt) {
    super.update(dt);
    // Flame runs one zero-length update while the widget is being built;
    // touching HUD notifiers then would rebuild widgets mid-build.
    if (dt <= 0) return;
    dt = math.min(dt, 0.1);
    globalTime += dt;

    if (screenShakeTimer > 0) {
      screenShakeTimer = math.max(0.0, screenShakeTimer - dt);
      if (screenShakeTimer == 0) screenShakeMag = 0;
    }
    if (_damageFlash > 0) _damageFlash = math.max(0, _damageFlash - dt * 2.5);
    if (hitStopTimer > 0) {
      hitStopTimer = math.max(0.0, hitStopTimer - dt);
      return;
    }

    // 1. Input (joystick + WASD / arrows)
    final canAct = network.isPlaying && (localPlayer?.alive ?? false);
    double mx = canAct ? joystickDx : 0;
    double my = canAct ? joystickDy : 0;
    if (canAct) {
      if (_pressedKeys.contains(LogicalKeyboardKey.keyW) || _pressedKeys.contains(LogicalKeyboardKey.arrowUp)) my -= 1.0;
      if (_pressedKeys.contains(LogicalKeyboardKey.keyS) || _pressedKeys.contains(LogicalKeyboardKey.arrowDown)) my += 1.0;
      if (_pressedKeys.contains(LogicalKeyboardKey.keyA) || _pressedKeys.contains(LogicalKeyboardKey.arrowLeft)) mx -= 1.0;
      if (_pressedKeys.contains(LogicalKeyboardKey.keyD) || _pressedKeys.contains(LogicalKeyboardKey.arrowRight)) mx += 1.0;
    }
    final mag = hypot(mx, my);
    if (mag > 1.0) {
      mx /= mag;
      my /= mag;
    } else if (mag < 0.05) {
      mx = 0;
      my = 0;
    }

    _resendTimer += dt;
    // The server simulates at 30 Hz, so steering changes go out at most that
    // often (a 120 Hz screen would otherwise send 120 a second). Stopping is
    // sent right away.
    final stopped = mx == 0 && my == 0 && (_lastSentMx != 0 || _lastSentMy != 0);
    final steered = ((mx - _lastSentMx).abs() > 0.02 || (my - _lastSentMy).abs() > 0.02) && _resendTimer >= 1 / 30;
    if (stopped || steered || (_resendTimer > 0.5 && (mx != 0 || my != 0))) {
      _lastSentMx = mx;
      _lastSentMy = my;
      _resendTimer = 0;
      network.sendMove(mx, my);
    }

    // 2. Simulation / prediction / interpolation
    final offline = network.isOfflinePractice;
    if (offline) {
      network.tickOffline(dt);
      for (final p in players.values) {
        _followSim(p, dt);
      }
    } else {
      final me = localPlayer;
      if (me != null && canAct) {
        if (me.flashTimer > 0) me.flashTimer = math.max(0, me.flashTimer - dt);
        ArenaSim.movePlayer(me, mx, my, dt, currentMap);
        if (me.bladeId != activeSpec.id) activeSpec = getBladeSpecById(me.bladeId);
        if (ArenaSim.stepBlade(me, activeSpec, dt, currentMap)) {
          _spawnBurst(me.bladeX, me.bladeY, const Color(0xFFFFE7A3), 6, speed: 0.6);
        }
        bladeInOrbitNotifier.value = me.bladeState == BladeCombatState.orbit;
        _followSim(me, dt);

        final now = network.nowMs;
        _predHistory.add(_PredSample(now, me.x, me.y));
        while (_predHistory.isNotEmpty && now - _predHistory.first.t > 1500) {
          _predHistory.removeAt(0);
        }
      } else if (me != null) {
        // Countdown: stand still on the spawn the server gave us
        _followSim(me, dt);
      }

      final renderT = network.serverNow() - kInterpDelayMs;
      for (final p in players.values) {
        if (identical(p, me)) continue;
        if (p.flashTimer > 0) p.flashTimer = math.max(0, p.flashTimer - dt);
        _interpolateRemote(p, renderT, dt);
      }

      for (final b in currentMap.bushes) {
        if (b.rustle > 0) b.rustle = math.max(0.0, b.rustle - dt * 2.5);
      }
      for (final p in players.values) {
        if (!p.inBush || p.moveAmount < 0.2 || identical(p, me)) continue;
        for (final b in currentMap.bushes) {
          final dx = p.renderX - b.x;
          final dy = p.renderY - b.y;
          if (dx * dx + dy * dy < b.r * b.r) b.rustle = math.min(1.0, b.rustle + dt * 5);
        }
      }
    }

    // Catch sound when our blade lands back in its orbit slot
    final myBlade = localPlayer;
    if (myBlade != null) {
      final st = myBlade.bladeState;
      if (st == BladeCombatState.orbit && _lastMyBladeState == BladeCombatState.returning && myBlade.alive) {
        SfxService.playCatch(getBladeSpecById(myBlade.bladeId).kind);
      }
      _lastMyBladeState = st;
    }

    // 3. Per-entity visual state
    for (final p in players.values) {
      final hpDiff = p.displayHp - p.hp;
      if (hpDiff > 0) {
        p.displayHp = math.max(p.hp, p.displayHp - math.max(40.0, hpDiff * 3.0) * dt);
      } else {
        p.displayHp = p.hp;
      }
      p.walkPhase += dt * 14.0 * p.moveAmount;
      _updateTrail(p, dt);

      // Green sparkles while health regenerates
      if (p.prevHp >= 0 && p.hp > p.prevHp && p.hp - p.prevHp < 15 && p.hp < p.maxHp && !_isHiddenFromMe(p)) {
        p.regenFxTimer -= dt;
        if (p.regenFxTimer <= 0 && particles.length < kMaxParticles) {
          p.regenFxTimer = 0.18;
          final a = _random.nextDouble() * math.pi * 2;
          particles.add(ParticleEffect(
            x: p.renderX + math.cos(a) * 18,
            y: p.renderY + math.sin(a) * 12,
            vx: 0,
            vy: -45,
            life: 0.7,
            maxLife: 0.7,
            size: 8,
            color: const Color(0xFF4ADE80),
            drag: 0.5,
          ));
        }
      }
      p.prevHp = p.hp;
    }

    // 4. FX
    for (int i = particles.length - 1; i >= 0; i--) {
      final p = particles[i];
      final damp = math.max(0.0, 1.0 - p.drag * dt);
      p.vx *= damp;
      p.vy *= damp;
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.life -= dt;
      if (p.life <= 0) {
        particles[i] = particles.last;
        particles.removeLast();
      }
    }
    for (int i = shockwaves.length - 1; i >= 0; i--) {
      final s = shockwaves[i];
      s.life -= dt;
      if (s.life <= 0) shockwaves.removeAt(i);
    }
    for (int i = floatingTexts.length - 1; i >= 0; i--) {
      final f = floatingTexts[i];
      f.y -= 38.0 * dt;
      f.life -= dt;
      if (f.life <= 0) floatingTexts.removeAt(i);
    }

    // 5. Camera: follow with a little look-ahead in the move direction
    var me = localPlayer;
    if (me != null && !me.alive) {
      // Knocked out: watch the player who got us (or anyone still standing)
      var target = players[_spectateId];
      if (target == null || !target.alive) {
        target = null;
        for (final p in players.values) {
          if (p.alive) {
            target = p;
            _spectateId = p.id;
            break;
          }
        }
      }
      me = target;
    }
    if (me == null) {
      // Matchmaking: slow cinematic pan over the arena
      cameraX = kWorldWidth / 2 + math.sin(globalTime * 0.15) * 260;
      cameraY = kWorldHeight / 2 + math.cos(globalTime * 0.11) * 160;
    } else {
      final la = math.min(1.0, dt * 3.0);
      _lookX += (mx * 70 - _lookX) * la;
      _lookY += (my * 50 - _lookY) * la;
      final f = math.min(1.0, dt * 9.0);
      cameraX += (me.renderX + _lookX - cameraX) * f;
      cameraY += (me.renderY + _lookY - cameraY) * f;
    }

    // 6. Low-frequency HUD bits
    _hudTimer += dt;
    if (_hudTimer > 0.5) {
      _hudTimer = 0;
      if (_killFeed.isNotEmpty && globalTime - _killFeed.first.time > 4.5) {
        _killFeed.removeWhere((e) => globalTime - e.time > 4.5);
        killFeedNotifier.value = List.of(_killFeed);
      }
      final conn = offline ? 'PRATİK • ÇEVRİMDIŞI' : 'ONLINE • ${network.rttMs.round()} ms';
      if (conn != connectionNotifier.value) connectionNotifier.value = conn;
    }
  }

  /// Render state for an entity whose position is simulated locally.
  void _followSim(PlayerStateModel p, double dt) {
    final dx = p.x - p.renderX;
    final dy = p.y - p.renderY;
    final speed = hypot(dx, dy) / math.max(dt, 0.001);
    p.renderX = p.x;
    p.renderY = p.y;
    p.renderBladeX = p.bladeX;
    p.renderBladeY = p.bladeY;
    p.renderBladeSpin = p.bladeSpin;
    _smoothFacing(p, p.facing, dt);
    final target = (speed / math.max(1.0, p.speed)).clamp(0.0, 1.0);
    p.moveAmount += (target - p.moveAmount) * math.min(1.0, dt * 12);
  }

  void _interpolateRemote(PlayerStateModel p, double renderT, double dt) {
    final snaps = p.snaps;
    if (snaps.isEmpty) return;

    // Drop snapshots that are entirely in the past
    while (snaps.length > 2 && snaps[1].t <= renderT) {
      snaps.removeAt(0);
    }

    final prevX = p.renderX;
    final prevY = p.renderY;
    double x, y, bx, by, facing, spin;

    final a = snaps.first;
    if (snaps.length == 1 || renderT <= a.t) {
      x = a.x;
      y = a.y;
      bx = a.bladeX;
      by = a.bladeY;
      facing = a.facing;
      spin = a.bladeSpin;
    } else {
      final b = snaps[1];
      final span = math.max(1.0, b.t - a.t);
      // Allow a short extrapolation (up to 80 ms) if packets are late
      final f = ((renderT - a.t) / span).clamp(0.0, 1.0 + 80 / span);
      x = a.x + (b.x - a.x) * f;
      y = a.y + (b.y - a.y) * f;
      bx = a.bladeX + (b.bladeX - a.bladeX) * f;
      by = a.bladeY + (b.bladeY - a.bladeY) * f;
      facing = _lerpAngle(a.facing, b.facing, f.clamp(0.0, 1.0));
      spin = _lerpAngle(a.bladeSpin, b.bladeSpin, f.clamp(0.0, 1.0));
    }

    p.renderX = x;
    p.renderY = y;
    p.renderBladeX = bx;
    p.renderBladeY = by;
    if (p.bladeState == BladeCombatState.orbit) {
      p.renderBladeSpin = spin;
    } else {
      final kind = getBladeSpecById(p.bladeId).kind;
      if (isTethered(kind)) {
        p.renderBladeSpin = spin; // points along its flight
      } else {
        p.renderBladeSpin += flightSpinFor(kind) * dt;
      }
    }
    _smoothFacing(p, facing, dt);

    final speed = hypot(x - prevX, y - prevY) / math.max(dt, 0.001);
    final target = (speed / math.max(1.0, p.speed)).clamp(0.0, 1.0);
    p.moveAmount += (target - p.moveAmount) * math.min(1.0, dt * 10);
  }

  static double _lerpAngle(double a, double b, double t) {
    final d = math.atan2(math.sin(b - a), math.cos(b - a));
    return a + d * t;
  }

  void _smoothFacing(PlayerStateModel p, double target, double dt) {
    final d = math.atan2(math.sin(target - p.renderFacing), math.cos(target - p.renderFacing));
    p.renderFacing += d * math.min(1.0, dt * 18);
  }

  void _updateTrail(PlayerStateModel p, double dt) {
    final trail = p.trail;
    for (int i = trail.length - 1; i >= 0; i--) {
      trail[i].age += dt;
      if (trail[i].age > kTrailLife) trail.removeAt(i);
    }
    if (p.bladeState != BladeCombatState.orbit) {
      if (trail.isNotEmpty) {
        final last = trail.last;
        if (hypot(last.x - p.renderBladeX, last.y - p.renderBladeY) < 4) return;
      }
      trail.add(TrailPoint(p.renderBladeX, p.renderBladeY, 0));
      if (trail.length > kMaxTrailPoints) trail.removeAt(0);
    }
  }

  // ===========================================================================
  // RENDER
  // ===========================================================================

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    final art = _art;
    if (art == null) return;
    _ensureMapArt();

    final halfW = size.x / 2;
    final halfH = size.y / 2;
    final viewHalfW = halfW / zoom;
    final viewHalfH = halfH / zoom;

    double sx = 0, sy = 0;
    if (screenShakeTimer > 0) {
      sx = (_random.nextDouble() - 0.5) * 2.0 * screenShakeMag;
      sy = (_random.nextDouble() - 0.5) * 2.0 * screenShakeMag;
    }

    // Keep the camera inside the arena (or centred if the arena is smaller)
    final camX = kWorldWidth <= viewHalfW * 2 ? kWorldWidth / 2 : cameraX.clamp(viewHalfW, kWorldWidth - viewHalfW);
    final camY = kWorldHeight <= viewHalfH * 2 ? kWorldHeight / 2 : cameraY.clamp(viewHalfH, kWorldHeight - viewHalfH);

    _renderCamX = camX;
    _renderCamY = camY;

    canvas.save();
    canvas.translate(halfW + sx, halfH + sy);
    canvas.scale(zoom);
    canvas.translate(-camX, -camY);

    const margin = 120.0;
    final visL = camX - viewHalfW - margin;
    final visR = camX + viewHalfW + margin;
    final visT = camY - viewHalfH - margin;
    final visB = camY + viewHalfH + margin;

    // 1. Pre-rendered arena floor
    final floor = art.floor;
    if (floor != null) {
      _spritePaint.color = const Color(0xFFFFFFFF);
      canvas.drawImageRect(floor.image, floor.src, const Rect.fromLTWH(0, 0, kWorldWidth, kWorldHeight), _spritePaint);
    }

    // 2. Power-ups
    _renderPowerUps(canvas, art, visL, visT, visR, visB);

    // 3. Aim guide
    _renderAim(canvas);

    // 4. Depth-sorted walls, bushes and heroes
    _renderScene(canvas, art, visL, visT, visR, visB);

    // 5. Blades and their slash ribbons
    _renderBlades(canvas, art, visL, visT, visR, visB);

    // 6. FX
    _renderShockwaves(canvas);
    _renderParticles(canvas, art);
    _renderFloatingTexts(canvas, visL, visT, visR, visB);

    canvas.restore();

    // 7. Screen-space grading
    _renderVignette(canvas);
  }

  bool _isHiddenFromMe(PlayerStateModel p) {
    final me = localPlayer;
    if (identical(p, me) || !p.inBush || me == null) return false;
    final dx = p.renderX - me.renderX;
    final dy = p.renderY - me.renderY;
    return dx * dx + dy * dy > 115.0 * 115.0;
  }

  void _renderPowerUps(Canvas canvas, GameArt art, double l, double t, double r, double b) {
    for (final p in powerUps) {
      if (!p.active) continue;
      if (p.x < l || p.x > r || p.y < t || p.y > b) continue;
      final phase = globalTime * 3.2 + p.x * 0.01;
      final bob = math.sin(phase) * 4.0;

      // Pulsing ground glow
      _tintPaint.colorFilter = ColorFilter.mode(p.color.withValues(alpha: 0.55 + math.sin(phase * 1.3) * 0.15), BlendMode.modulate);
      _tintPaint.blendMode = BlendMode.plus;
      art.glow.draw(canvas, p.x, p.y + 2, _tintPaint, 1.5);
      _tintPaint.blendMode = BlendMode.srcOver;

      // Rotating dashed halo
      _stroke
        ..color = p.color.withValues(alpha: 0.8)
        ..strokeWidth = 2.5;
      final rot = globalTime * 1.6;
      for (int i = 0; i < 6; i++) {
        final a = rot + i * math.pi / 3;
        canvas.drawArc(Rect.fromCircle(center: Offset(p.x, p.y + 2), radius: 27), a, 0.6, false, _stroke);
      }

      // Shadow + gem
      _spritePaint.color = const Color(0xFFFFFFFF);
      art.shadow.draw(canvas, p.x, p.y + 12, _spritePaint, 0.55 - bob * 0.01);
      art.gems[p.type]!.draw(canvas, p.x, p.y - 8 + bob, _spritePaint, 0.9);
    }
  }

  void _renderAim(Canvas canvas) {
    final p = localPlayer;
    // Eliminated: no throw guide or return slot left on the ground
    if (p == null || !p.alive) return;
    final spec = activeSpec;
    final inOrbit = p.bladeState == BladeCombatState.orbit;
    final angle = inOrbit ? p.bladeAngle : p.frozenAngle;
    final cosA = math.cos(angle);
    final sinA = math.sin(angle);
    final slotX = p.renderX + cosA * p.orbitRadius;
    final slotY = p.renderY + sinA * p.orbitRadius;

    if (inOrbit) {
      // Dotted throw path plus the landing marker
      final len = spec.range - p.orbitRadius;
      const step = 18.0;
      final n = math.min(_aimPoints.length ~/ 2, (len / step).floor());
      for (int i = 0; i < n; i++) {
        final d = 20 + i * step;
        _aimPoints[i * 2] = slotX + cosA * d;
        _aimPoints[i * 2 + 1] = slotY + sinA * d;
      }
      _aimPaint.color = const Color(0xCCFFFFFF);
      canvas.drawRawPoints(ui.PointMode.points, Float32List.sublistView(_aimPoints, 0, n * 2), _aimPaint);

      final ex = p.renderX + cosA * spec.range;
      final ey = p.renderY + sinA * spec.range;
      _stroke
        ..color = const Color(0xB3FFFFFF)
        ..strokeWidth = 3;
      canvas.drawCircle(Offset(ex, ey), 9, _stroke);
    } else {
      final pulse = 1.0 + math.sin(globalTime * 14.0) * 0.16;
      _fill.color = const Color(0x55FACC15);
      canvas.drawCircle(Offset(slotX, slotY), 12.0 * pulse, _fill);
      _stroke
        ..color = const Color(0xFFFACC15)
        ..strokeWidth = 2.5;
      canvas.drawCircle(Offset(slotX, slotY), 12.0 * pulse, _stroke);
    }
  }

  void _renderScene(Canvas canvas, GameArt art, double l, double t, double r, double b) {
    _renderables.clear();
    final walls = currentMap.walls;
    for (int i = 0; i < walls.length && i < art.walls.length; i++) {
      final w = walls[i];
      if (w.x + w.w < l || w.x > r || w.y + w.h < t || w.y > b) continue;
      _renderables.add(_RenderItem(w.y + w.h, 0, i, null));
    }
    final bushes = currentMap.bushes;
    for (int i = 0; i < bushes.length && i < art.bushes.length; i++) {
      final bu = bushes[i];
      if (bu.x + bu.r < l || bu.x - bu.r > r || bu.y + bu.r < t || bu.y - bu.r > b) continue;
      _renderables.add(_RenderItem(bu.y + bu.r * 0.35, 1, i, null));
    }
    for (final p in players.values) {
      if (!p.alive) continue;
      if (p.renderX < l || p.renderX > r || p.renderY < t || p.renderY > b) continue;
      _renderables.add(_RenderItem(p.renderY, 2, 0, p));
    }
    _renderables.sort((a, b) => a.sortY.compareTo(b.sortY));

    for (final item in _renderables) {
      switch (item.kind) {
        case 0:
          final w = walls[item.index];
          _spritePaint.color = const Color(0xFFFFFFFF);
          art.walls[item.index].draw(canvas, w.x, w.y, _spritePaint);
          break;
        case 1:
          _renderBush(canvas, bushes[item.index], art.bushes[item.index]);
          break;
        default:
          _renderHero(canvas, art, item.player!);
      }
    }
  }

  void _renderBush(Canvas canvas, BushData b, Sprite sprite) {
    final me = localPlayer;
    bool inside = false;
    if (me != null) {
      final dx = me.renderX - b.x;
      final dy = me.renderY - b.y;
      final th = b.r * 0.9;
      inside = dx * dx + dy * dy < th * th;
    }
    _spritePaint.color = inside ? const Color(0x8CFFFFFF) : const Color(0xFFFFFFFF);
    if (b.rustle > 0.001) {
      // Sway from the base like leaves being pushed
      final sway = math.sin(globalTime * 16.0) * b.rustle * 0.08;
      canvas.save();
      canvas.translate(b.x, b.y + b.r * 0.6);
      canvas.transform(Float64List.fromList([1, 0, 0, 0, sway, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]));
      sprite.draw(canvas, 0, -b.r * 0.6, _spritePaint);
      canvas.restore();
    } else {
      sprite.draw(canvas, b.x, b.y, _spritePaint);
    }
    _spritePaint.color = const Color(0xFFFFFFFF);
  }

  void _renderHero(Canvas canvas, GameArt art, PlayerStateModel p) {
    if (_isHiddenFromMe(p)) return;
    final isMe = p.id == mySessionId;
    final x = p.renderX;
    final y = p.renderY;
    final alpha = p.inBush ? 0.6 : 1.0;
    final bob = math.sin(p.walkPhase).abs() * 2.6 * p.moveAmount;
    final squash = 1.0 + math.sin(p.walkPhase * 2) * 0.035 * p.moveAmount;

    // Ground shadow + my team marker
    _spritePaint.color = Color.fromRGBO(255, 255, 255, alpha);
    art.shadow.draw(canvas, x, y + 15, _spritePaint, 0.8 - bob * 0.02);
    if (isMe) {
      _stroke
        ..color = const Color(0xCC38BDF8)
        ..strokeWidth = 3;
      canvas.drawOval(Rect.fromCenter(center: Offset(x, y + 6), width: 66, height: 46), _stroke);
    }

    // Power aura
    if (p.powerTimer > 0) {
      _tintPaint.colorFilter = const ColorFilter.mode(Color(0xFFFF7A1A), BlendMode.modulate);
      _tintPaint.blendMode = BlendMode.plus;
      art.glow.draw(canvas, x, y, _tintPaint, 1.6 + math.sin(globalTime * 10) * 0.12);
      _tintPaint.blendMode = BlendMode.srcOver;
    }

    // Body (rotates with facing) + fixed lighting overlay
    final body = art.body(p, isMe);
    canvas.save();
    canvas.translate(x, y - bob);
    canvas.rotate(p.renderFacing);
    canvas.scale(squash, 1 / squash);
    body.draw(canvas, 0, 0, _spritePaint);
    if (p.flashTimer > 0) {
      _tintPaint.colorFilter = ColorFilter.mode(
        Color.fromRGBO(255, 255, 255, (p.flashTimer / 0.16).clamp(0.0, 1.0) * 0.9),
        BlendMode.srcATop,
      );
      body.draw(canvas, 0, 0, _tintPaint);
    }
    canvas.restore();
    art.bodyShade.draw(canvas, x, y - bob, _spritePaint);
    _spritePaint.color = const Color(0xFFFFFFFF);

    // Shield bubble
    if (p.shieldHits > 0) {
      _fill.color = const Color(0x2238BDF8);
      canvas.drawCircle(Offset(x, y), 34, _fill);
      _stroke
        ..color = const Color(0xCC7DD3FC)
        ..strokeWidth = 2.5;
      canvas.drawCircle(Offset(x, y), 34, _stroke);
      _stroke
        ..color = const Color(0xFFFFFFFF)
        ..strokeWidth = 3;
      canvas.drawArc(Rect.fromCircle(center: Offset(x, y), radius: 34), globalTime * 3, 0.7, false, _stroke);
    }

    // Name + HP bar at constant screen size
    canvas.save();
    canvas.translate(x, y - 34);
    canvas.scale(1 / zoom);
    _drawHpBar(canvas, p, isMe);
    canvas.restore();
  }

  void _drawHpBar(Canvas canvas, PlayerStateModel p, bool isMe) {
    const w = 50.0;
    const h = 8.0;
    final ratio = (p.hp / p.maxHp).clamp(0.0, 1.0);
    final chunk = (p.displayHp / p.maxHp).clamp(0.0, 1.0);

    final bg = RRect.fromRectAndRadius(const Rect.fromLTWH(-w / 2 - 2, -h - 2, w + 4, h + 4), const Radius.circular(5));
    _fill.color = const Color(0xE60B0F1A);
    canvas.drawRRect(bg, _fill);
    if (chunk > ratio) {
      _fill.color = const Color(0xFFFFFFFF);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-w / 2, -h, w * chunk, h), const Radius.circular(3)), _fill);
    }
    if (ratio > 0) {
      _fill.color = isMe ? const Color(0xFF34D058) : const Color(0xFFF23B3B);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-w / 2, -h, math.max(3.0, w * ratio), h), const Radius.circular(3)), _fill);
      _fill.color = const Color(0x4DFFFFFF);
      canvas.drawRect(Rect.fromLTWH(-w / 2 + 2, -h + 1, math.max(0.0, w * ratio - 4), 2.5), _fill);
    }
    _stroke
      ..color = const Color(0x66000000)
      ..strokeWidth = 1;
    for (int i = 1; i < 4; i++) {
      final tx = -w / 2 + w * i / 4;
      canvas.drawLine(Offset(tx, -h), Offset(tx, 0), _stroke);
    }

    _drawOutlinedText(
      canvas,
      isMe ? '${p.hp.toInt()}' : p.name,
      Offset(0, -h - 10),
      isMe ? const Color(0xFFFFFFFF) : const Color(0xFFFFE4E4),
      fontSize: 12,
    );
  }

  void _renderBlades(Canvas canvas, GameArt art, double l, double t, double r, double b) {
    for (final p in players.values) {
      if (!p.alive) continue;
      if (p.bladeState == BladeCombatState.orbit && _isHiddenFromMe(p)) continue;
      final bx = p.renderBladeX;
      final by = p.renderBladeY;
      final visible = bx >= l && bx <= r && by >= t && by <= b;
      if (!visible && p.trail.isEmpty) continue;
      final spec = getBladeSpecById(p.bladeId);

      if (spec.kind == BladeKind.chain && p.bladeState != BladeCombatState.orbit) {
        _drawChain(canvas, p);
      } else if (spec.kind == BladeKind.slap && p.bladeState != BladeCombatState.orbit) {
        _drawArm(canvas, p, spec);
      } else {
        _drawTrail(canvas, p, spec);
      }
      if (!visible) continue;

      if (p.bladeState == BladeCombatState.orbit) {
        // Motion arc behind the orbiting blade
        final a = math.atan2(by - p.renderY, bx - p.renderX);
        _stroke
          ..color = spec.edgeColor.withValues(alpha: 0.3)
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round;
        canvas.drawArc(Rect.fromCircle(center: Offset(p.renderX, p.renderY), radius: p.orbitRadius), a - 0.85, 0.75, false, _stroke);
        _stroke.strokeCap = StrokeCap.butt;
      }

      // Glow
      _tintPaint.colorFilter = ColorFilter.mode(
        p.powerTimer > 0 ? const Color(0xFFFF7A1A) : spec.edgeColor.withValues(alpha: 0.7),
        BlendMode.modulate,
      );
      _tintPaint.blendMode = BlendMode.plus;
      art.glow.draw(canvas, bx, by, _tintPaint, p.bladeState == BladeCombatState.orbit ? 0.8 : 1.05);
      _tintPaint.blendMode = BlendMode.srcOver;

      canvas.save();
      canvas.translate(bx, by);
      canvas.rotate(p.renderBladeSpin);
      _spritePaint.color = const Color(0xFFFFFFFF);
      art.blade(spec).draw(canvas, 0, 0, _spritePaint, 0.95);
      canvas.restore();
    }
  }

  /// Chain links from the thrower's hand to the kunai's ring. Taut on the
  /// way out, sagging a little while it is reeled back in.
  void _drawChain(Canvas canvas, PlayerStateModel p) {
    const ringBack = 18.0; // ring offset behind the blade centre (sprite units * scale)
    final ex = p.renderBladeX - math.cos(p.renderBladeSpin) * ringBack;
    final ey = p.renderBladeY - math.sin(p.renderBladeSpin) * ringBack;
    var dx = ex - p.renderX;
    var dy = ey - p.renderY;
    final full = hypot(dx, dy);
    if (full < 4) return;
    dx /= full;
    dy /= full;
    // Start at the edge of the body
    final sx = p.renderX + dx * p.radius * 0.8;
    final sy = p.renderY + dy * p.radius * 0.8;
    final len = full - p.radius * 0.8;
    if (len < 6) return;

    final sag = p.bladeState == BladeCombatState.returning ? math.min(14.0, len * 0.08) : 0.0;
    final wiggle = p.bladeState == BladeCombatState.returning ? math.sin(globalTime * 30) * 2.0 : 0.0;
    final angle = math.atan2(dy, dx);
    const linkLen = 9.0;
    final count = (len / linkLen).ceil();

    // Soft shadow under the links
    _stroke
      ..color = const Color(0x55111827)
      ..strokeWidth = 4.2;
    canvas.drawLine(Offset(sx + 2, sy + 3), Offset(ex + 2, ey + 3), _stroke);

    for (int i = 0; i < count; i++) {
      final t = (i + 0.5) / count;
      final off = (sag + wiggle) * math.sin(math.pi * t);
      final cx = sx + dx * len * t - dy * off;
      final cy = sy + dy * len * t + dx * off;
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(angle);
      if (i.isEven) {
        final r = Rect.fromCenter(center: Offset.zero, width: 10, height: 6.4);
        _stroke
          ..color = const Color(0xFF1F2937)
          ..strokeWidth = 3.4;
        canvas.drawOval(r, _stroke);
        _stroke
          ..color = const Color(0xFFCBD5E1)
          ..strokeWidth = 1.8;
        canvas.drawOval(r, _stroke);
      } else {
        // Link seen edge-on
        _fill.color = const Color(0xFF1F2937);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 11, height: 3.6), const Radius.circular(1.8)), _fill);
        _fill.color = const Color(0xFF94A3B8);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 9, height: 1.6), const Radius.circular(0.8)), _fill);
      }
      canvas.restore();
    }
  }

  /// Stretchy arm from the thrower's shoulder to the slapping hand, in a
  /// red Ottoman sleeve with a gold cuff near the wrist.
  void _drawArm(Canvas canvas, PlayerStateModel p, BladeSpec spec) {
    const wristBack = 14.0; // wrist offset behind the hand's centre
    final ex = p.renderBladeX - math.cos(p.renderBladeSpin) * wristBack;
    final ey = p.renderBladeY - math.sin(p.renderBladeSpin) * wristBack;
    var dx = ex - p.renderX;
    var dy = ey - p.renderY;
    final full = hypot(dx, dy);
    if (full < 4) return;
    dx /= full;
    dy /= full;
    final sx = p.renderX + dx * p.radius * 0.7;
    final sy = p.renderY + dy * p.radius * 0.7;
    final len = full - p.radius * 0.7;
    if (len < 4) return;

    // A little wobble while the arm springs back
    final wob = p.bladeState == BladeCombatState.returning ? math.sin(globalTime * 34) * math.min(6.0, len * 0.05) : 0.0;
    final mid = Offset(sx + dx * len * 0.5 - dy * wob, sy + dy * len * 0.5 + dx * wob);
    final path = Path()
      ..moveTo(sx, sy)
      ..quadraticBezierTo(mid.dx, mid.dy, ex, ey);

    _stroke.strokeCap = StrokeCap.round;
    // Shadow, ink outline, sleeve, highlight
    _stroke
      ..color = const Color(0x44111827)
      ..strokeWidth = 13;
    canvas.save();
    canvas.translate(2, 4);
    canvas.drawPath(path, _stroke);
    canvas.restore();
    _stroke
      ..color = const Color(0xFF1F1A17)
      ..strokeWidth = 14;
    canvas.drawPath(path, _stroke);
    _stroke
      ..color = spec.edgeColor
      ..strokeWidth = 10;
    canvas.drawPath(path, _stroke);
    _stroke
      ..color = const Color(0x55FFFFFF)
      ..strokeWidth = 3;
    canvas.drawPath(path.shift(Offset(-dy * 2, dx * 2 - 1)), _stroke);

    // Gold cuff just before the wrist
    final cx = ex - dx * 5;
    final cy = ey - dy * 5;
    _stroke
      ..color = const Color(0xFF1F1A17)
      ..strokeWidth = 16;
    canvas.drawLine(Offset(cx - dx * 3, cy - dy * 3), Offset(cx + dx * 3, cy + dy * 3), _stroke);
    _stroke
      ..color = const Color(0xFFFACC15)
      ..strokeWidth = 12;
    canvas.drawLine(Offset(cx - dx * 2, cy - dy * 2), Offset(cx + dx * 2, cy + dy * 2), _stroke);
    _stroke.strokeCap = StrokeCap.butt;
  }

  void _drawTrail(Canvas canvas, PlayerStateModel p, BladeSpec spec) {
    final pts = p.trail;
    final n = pts.length;
    if (n < 2) return;
    final pos = Float32List(n * 4);
    final cols = Int32List(n * 2);
    final base = spec.edgeColor.toARGB32() & 0x00FFFFFF;
    for (int i = 0; i < n; i++) {
      final cur = pts[i];
      final prev = pts[i == 0 ? 0 : i - 1];
      final next = pts[i == n - 1 ? n - 1 : i + 1];
      var dx = next.x - prev.x;
      var dy = next.y - prev.y;
      final len = math.max(0.001, math.sqrt(dx * dx + dy * dy));
      dx /= len;
      dy /= len;
      final life = (1.0 - cur.age / kTrailLife).clamp(0.0, 1.0);
      final along = (i + 1) / n;
      final hw = 13.0 * along * life;
      pos[i * 4] = cur.x - dy * hw;
      pos[i * 4 + 1] = cur.y + dx * hw;
      pos[i * 4 + 2] = cur.x + dy * hw;
      pos[i * 4 + 3] = cur.y - dx * hw;
      final a = ((along * life) * 0.75 * 255).round().clamp(0, 255);
      cols[i * 2] = (a << 24) | base;
      cols[i * 2 + 1] = (a << 24) | base;
    }
    final v = ui.Vertices.raw(ui.VertexMode.triangleStrip, pos, colors: cols);
    canvas.drawVertices(v, BlendMode.dst, _trailPaint);
    v.dispose();
  }

  void _renderShockwaves(Canvas canvas) {
    for (final s in shockwaves) {
      final t = 1.0 - (s.life / s.maxLife);
      final ease = 1 - (1 - t) * (1 - t);
      _stroke
        ..color = s.color.withValues(alpha: (1 - t) * 0.85)
        ..strokeWidth = 6 * (1 - t) + 1;
      canvas.drawCircle(Offset(s.x, s.y), 8 + s.maxRadius * ease, _stroke);
    }
  }

  void _renderParticles(Canvas canvas, GameArt art) {
    if (particles.isEmpty) return;
    // Pass 1: additive glowing sparks; pass 2: solid debris. One draw each.
    for (int pass = 0; pass < 2; pass++) {
      final glowPass = pass == 0;
      final sprite = glowPass ? art.glow : art.dot;
      final half = sprite.w / 2;
      int n = 0;
      for (final p in particles) {
        if (p.glow != glowPass) continue;
        final lifeT = (p.life / p.maxLife).clamp(0.0, 1.0);
        final scale = (p.size * (glowPass ? (0.5 + lifeT * 0.5) : lifeT)) / sprite.w * 2;
        _atlasXform[n * 4] = scale;
        _atlasXform[n * 4 + 1] = 0;
        _atlasXform[n * 4 + 2] = p.x - half * scale;
        _atlasXform[n * 4 + 3] = p.y - half * scale;
        _atlasRects[n * 4] = 0;
        _atlasRects[n * 4 + 1] = 0;
        _atlasRects[n * 4 + 2] = sprite.w;
        _atlasRects[n * 4 + 3] = sprite.h;
        final a = (lifeT * 255).round().clamp(0, 255);
        _atlasColors[n] = (a << 24) | (p.color.toARGB32() & 0x00FFFFFF);
        n++;
      }
      if (n == 0) continue;
      _atlasPaint.blendMode = glowPass ? BlendMode.plus : BlendMode.srcOver;
      canvas.drawRawAtlas(
        sprite.image,
        Float32List.sublistView(_atlasXform, 0, n * 4),
        Float32List.sublistView(_atlasRects, 0, n * 4),
        Int32List.sublistView(_atlasColors, 0, n),
        BlendMode.modulate,
        null,
        _atlasPaint,
      );
    }
    _atlasPaint.blendMode = BlendMode.srcOver;
  }

  void _renderFloatingTexts(Canvas canvas, double l, double t, double r, double b) {
    for (final ft in floatingTexts) {
      if (ft.x < l || ft.x > r || ft.y < t || ft.y > b) continue;
      final age = ft.maxLife - ft.life;
      final alpha = (ft.life / 0.3).clamp(0.0, 1.0);
      final q = (alpha * 8).round() / 8.0;
      if (q <= 0) continue;
      final pop = age < 0.12 ? 1.0 + (1 - age / 0.12) * 0.6 : 1.0;
      canvas.save();
      canvas.translate(ft.x, ft.y);
      canvas.scale(pop / zoom);
      _drawOutlinedText(canvas, ft.text, Offset.zero, ft.color.withValues(alpha: q), fontSize: ft.size);
      canvas.restore();
    }
  }

  void _renderVignette(Canvas canvas) {
    final s = Size(size.x, size.y);
    if (_vignettePaint == null || s != _vignetteSize) {
      _vignetteSize = s;
      final rect = Offset.zero & s;
      _vignettePaint = Paint()
        ..shader = const RadialGradient(
          radius: 0.85,
          colors: [Color(0x00000000), Color(0x00000000), Color(0x59000000)],
          stops: [0.0, 0.55, 1.0],
        ).createShader(rect);
      _hurtPaint = Paint()
        ..shader = const RadialGradient(
          radius: 0.8,
          colors: [Color(0x00FF0000), Color(0x00FF0000), Color(0xFFD10000)],
          stops: [0.0, 0.5, 1.0],
        ).createShader(rect);
    }
    final rect = Offset.zero & s;
    canvas.drawRect(rect, _vignettePaint!);

    final me = localPlayer;
    final lowHp = me == null || !me.alive ? 0.0 : (1.0 - (me.hp / me.maxHp) / 0.3).clamp(0.0, 1.0);
    final hurt = math.max(_damageFlash * 0.55, lowHp * (0.25 + 0.12 * math.sin(globalTime * 6)));
    if (hurt > 0.01) {
      _hurtPaint!.color = Color.fromRGBO(0, 0, 0, hurt.clamp(0.0, 1.0));
      canvas.drawRect(rect, _hurtPaint!);
    }
  }

  // ===========================================================================
  // TEXT
  // ===========================================================================

  void _drawOutlinedText(Canvas canvas, String text, Offset center, Color fill, {double fontSize = 14}) {
    final sizeKey = (fontSize * 2).round();
    final outline = _cachedText('o|$text|$sizeKey', text, fontSize, null);
    outline.paint(canvas, Offset(center.dx - outline.width / 2, center.dy - outline.height / 2));
    final body = _cachedText('f|$text|$sizeKey|${fill.toARGB32()}', text, fontSize, fill);
    body.paint(canvas, Offset(center.dx - body.width / 2, center.dy - body.height / 2));
  }

  TextPainter _cachedText(String key, String text, double fontSize, Color? fill) {
    final cached = _textCache.remove(key);
    if (cached != null) {
      _textCache[key] = cached;
      return cached;
    }
    while (_textCache.length >= _maxTextCacheSize) {
      _textCache.remove(_textCache.keys.first)?.dispose();
    }
    final style = fill == null
        ? TextStyle(
            fontFamily: 'LilitaOne',
            fontSize: fontSize,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3.5
              ..strokeJoin = StrokeJoin.round
              ..color = const Color(0xFF0B0F1A),
          )
        : TextStyle(fontFamily: 'LilitaOne', fontSize: fontSize, color: fill);
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();
    _textCache[key] = tp;
    return tp;
  }
}

class _RenderItem {
  final double sortY;
  final int kind; // 0 wall, 1 bush, 2 hero
  final int index;
  final PlayerStateModel? player;

  const _RenderItem(this.sortY, this.kind, this.index, this.player);
}
