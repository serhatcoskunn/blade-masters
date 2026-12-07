import 'package:flutter/material.dart';

enum BladeCombatState { orbit, out, returning }

enum PowerType { damage, heal, shield }

enum MatchPhase { connecting, waiting, countdown, playing, ended }

MatchPhase parseMatchPhase(String? s) {
  switch (s) {
    case 'waiting':
      return MatchPhase.waiting;
    case 'countdown':
      return MatchPhase.countdown;
    case 'playing':
      return MatchPhase.playing;
    case 'ended':
      return MatchPhase.ended;
    default:
      return MatchPhase.connecting;
  }
}

class MatchResult {
  final String id;
  final String name;
  final int kills;
  final int deaths;
  final bool alive;

  const MatchResult({required this.id, required this.name, required this.kills, required this.deaths, this.alive = true});
}

/// One server snapshot of a remote entity, stamped with server time (ms).
class NetSnap {
  double t;
  double x;
  double y;
  double bladeX;
  double bladeY;
  double facing;
  double bladeSpin;

  NetSnap(this.t, this.x, this.y, this.bladeX, this.bladeY, this.facing, this.bladeSpin);
}

/// A point of the blade's slash ribbon (client-side visual only).
class TrailPoint {
  double x;
  double y;
  double age;

  TrailPoint(this.x, this.y, this.age);
}

class PlayerStateModel {
  final String id;
  String name;
  double x;
  double y;
  double vx;
  double vy;
  double facing;
  double radius;
  double hp;
  double maxHp;
  double speed;
  int kills;
  bool isBot;
  String bladeId;
  /// Cosmetic character look (see character_catalog.dart).
  String characterId;
  BladeCombatState bladeState;
  double bladeAngle;
  double bladeSpin;
  double bladeX;
  double bladeY;
  double bladeDist;
  double bladeDirX;
  double bladeDirY;
  double frozenAngle;
  double orbitRadius;
  double powerTimer;
  int shieldHits;
  double shieldTimer;
  bool isHidden;
  bool inBush;
  double flashTimer;
  double aiThinkTimer;
  double aiMoveX;
  double aiMoveY;
  final Set<String> hitTargets;

  /// Bot throwing state: sight time, reaction needed, aim mistake, cooldown.
  double aiSeen = 0;
  double aiReaction = 0;
  double aiAimOffset = 0;
  double aiCooldown = 0;

  /// Velocity from being yanked by a chain blade; decays every tick.
  double pullVx = 0;
  double pullVy = 0;

  /// Seconds since this entity last took a hit (drives HP regeneration).
  double sinceDamage = 99;
  int deathCount = 0;

  /// False once knocked out — there is no respawn within a match.
  bool alive = true;
  int elimOrder = 0;

  /// Client visuals for health regeneration sparkles.
  double prevHp = -1;
  double regenFxTimer = 0;

  // --- Client-side render state (what is actually drawn this frame) ---
  double renderX;
  double renderY;
  double renderFacing;
  double renderBladeX;
  double renderBladeY;
  double renderBladeSpin;

  /// Smoothed on-screen speed (0..1), drives the walk bob animation.
  double moveAmount = 0;
  double walkPhase = 0;

  /// Visual HP that drains towards [hp] (white "damage chunk" on the bar).
  double displayHp;

  /// Remote interpolation buffer (oldest first).
  final List<NetSnap> snaps = [];

  /// Slash ribbon points (newest last).
  final List<TrailPoint> trail = [];

  /// Palette slot for the body colour.
  final int colorIndex;

  PlayerStateModel({
    required this.id,
    required this.name,
    this.x = 0,
    this.y = 0,
    this.vx = 0,
    this.vy = 0,
    this.facing = 0,
    this.radius = 25,
    this.hp = 130,
    this.maxHp = 130,
    this.speed = 245,
    this.kills = 0,
    this.isBot = false,
    this.bladeId = 'steel',
    this.characterId = 'knight',
    this.bladeState = BladeCombatState.orbit,
    this.bladeAngle = 0,
    this.bladeSpin = 0,
    this.bladeX = 0,
    this.bladeY = 0,
    this.bladeDist = 0,
    this.bladeDirX = 1,
    this.bladeDirY = 0,
    this.frozenAngle = 0,
    this.orbitRadius = 48,
    this.powerTimer = 0,
    this.shieldHits = 0,
    this.shieldTimer = 0,
    this.isHidden = false,
    this.inBush = false,
    this.flashTimer = 0,
    this.aiThinkTimer = 0.5,
    this.aiMoveX = 0,
    this.aiMoveY = 0,
    Set<String>? hitTargets,
  })  : hitTargets = hitTargets ?? <String>{},
        renderX = x,
        renderY = y,
        renderFacing = facing,
        renderBladeX = bladeX,
        renderBladeY = bladeY,
        renderBladeSpin = bladeSpin,
        displayHp = hp,
        colorIndex = _stableHash(id);

  static int _stableHash(String s) {
    int h = 7;
    for (final c in s.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h;
  }

  factory PlayerStateModel.fromJson(Map<String, dynamic> json) {
    final p = PlayerStateModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Oyuncu',
      isBot: json['isBot'] == true,
    );
    p.applyJson(json);
    p.renderX = p.x;
    p.renderY = p.y;
    p.renderFacing = p.facing;
    p.renderBladeX = p.bladeX;
    p.renderBladeY = p.bladeY;
    p.renderBladeSpin = p.bladeSpin;
    p.displayHp = p.hp;
    return p;
  }

  /// Copies authoritative server values into this model.
  void applyJson(Map<String, dynamic> json) {
    double d(String k, double fallback) => (json[k] as num?)?.toDouble() ?? fallback;

    final bStr = json['bladeState']?.toString() ?? 'orbit';
    bladeState = bStr == 'out'
        ? BladeCombatState.out
        : (bStr == 'return' || bStr == 'returning')
            ? BladeCombatState.returning
            : BladeCombatState.orbit;

    name = json['name']?.toString() ?? name;
    x = d('x', x);
    y = d('y', y);
    facing = d('facing', facing);
    radius = d('radius', radius);
    hp = d('hp', isBot ? 105 : 130);
    maxHp = d('maxHp', isBot ? 105 : 130);
    speed = d('speed', isBot ? 185 : 245);
    kills = (json['kills'] as num?)?.toInt() ?? kills;
    bladeId = json['bladeId']?.toString() ?? bladeId;
    characterId = json['characterId']?.toString() ?? characterId;
    bladeAngle = d('bladeAngle', bladeAngle);
    bladeSpin = d('bladeSpin', bladeSpin);
    bladeX = d('bladeX', bladeX);
    bladeY = d('bladeY', bladeY);
    frozenAngle = d('frozenAngle', frozenAngle);
    orbitRadius = d('orbitRadius', orbitRadius);
    powerTimer = d('dmgTimer', 0);
    shieldHits = (json['shieldHits'] as num?)?.toInt() ?? 0;
    shieldTimer = d('shieldTimer', 0);
    isHidden = json['isHidden'] == true;
    alive = json['alive'] != false;
    inBush = json['inBush'] == true || isHidden;
  }
}

class PowerUpStateModel {
  final String id;
  double x;
  double y;
  final PowerType type;
  final String label;
  final Color color;
  bool active;
  double respawn;
  double pulse;

  PowerUpStateModel({
    required this.id,
    required this.x,
    required this.y,
    required this.type,
    required this.label,
    required this.color,
    this.active = true,
    this.respawn = 0.0,
    this.pulse = 0.0,
  });

  factory PowerUpStateModel.fromJson(Map<String, dynamic> json) {
    PowerType pType = PowerType.damage;
    String lbl = '2X GÜÇ';
    Color col = const Color(0xFFF97316);

    final tStr = json['type']?.toString().toUpperCase() ?? 'DAMAGE';
    if (tStr == 'HEAL') {
      pType = PowerType.heal;
      lbl = '+45 CAN';
      col = const Color(0xFF22C55E);
    } else if (tStr == 'SHIELD') {
      pType = PowerType.shield;
      lbl = 'KALKAN';
      col = const Color(0xFF38BDF8);
    }

    return PowerUpStateModel(
      id: json['id']?.toString() ?? '',
      x: (json['x'] as num?)?.toDouble() ?? 0.0,
      y: (json['y'] as num?)?.toDouble() ?? 0.0,
      type: pType,
      label: lbl,
      color: col,
    );
  }
}

class ParticleEffect {
  double x;
  double y;
  double vx;
  double vy;
  double life;
  final double maxLife;
  final double size;
  final Color color;

  /// Glowing (additive) spark vs. solid debris chunk.
  final bool glow;
  final double drag;

  ParticleEffect({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.life,
    required this.maxLife,
    this.size = 6.0,
    required this.color,
    this.glow = true,
    this.drag = 3.0,
  });
}

class ShockwaveEffect {
  final double x;
  final double y;
  final double maxRadius;
  double life;
  final double maxLife;
  final Color color;

  ShockwaveEffect({
    required this.x,
    required this.y,
    required this.maxRadius,
    required this.color,
    this.life = 0.35,
    this.maxLife = 0.35,
  });
}

class FloatingCombatText {
  final double x;
  double y;
  final String text;
  final Color color;
  final double size;
  double life;
  final double maxLife;

  FloatingCombatText({
    required this.x,
    required this.y,
    required this.text,
    required this.color,
    this.size = 16,
    this.life = 0.9,
    this.maxLife = 0.9,
  });
}

class LeaderboardEntry {
  final String name;
  final int kills;
  final bool isMe;
  final bool alive;

  LeaderboardEntry({
    required this.name,
    required this.kills,
    required this.isMe,
    this.alive = true,
  });
}

class KillFeedEntry {
  final String killer;
  final String victim;
  final bool involvesMe;
  final double time;

  KillFeedEntry({
    required this.killer,
    required this.victim,
    required this.involvesMe,
    required this.time,
  });
}
