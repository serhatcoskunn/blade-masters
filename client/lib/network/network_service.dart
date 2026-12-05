import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../game/sim.dart';
import '../models/blade_catalog.dart';
import '../models/game_models.dart';
import '../models/map_config.dart';

/// Players list is a fresh list of parsed models online, and the live
/// simulation objects offline. [serverTime] is in server milliseconds.
typedef OnStateSyncCallback = void Function(
    List<PlayerStateModel> players, List<PowerUpStateModel> powerUps, int matchTime, double serverTime);
typedef OnHitCallback = void Function(double x, double y, double damage, String targetId, String attackerId, String colorHex);
typedef OnKillCallback = void Function(String killerId, String victimId, String killerName, String victimName, int gold);
typedef OnPowerUpCallback = void Function(String playerId, PowerType type, double x, double y);

class NetworkService {
  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _pingTimer;
  bool _isConnected = false;
  bool _isOfflinePractice = false;
  String _mySessionId = 'local_player';
  String? _serverMapId;

  // Callbacks
  OnStateSyncCallback? onStateSync;
  OnHitCallback? onHit;
  OnKillCallback? onKill;
  OnPowerUpCallback? onPowerUp;
  VoidCallback? onConnected;
  VoidCallback? onDisconnected;

  // --- Timing (local monotonic clock in ms) ---
  final Stopwatch _clock = Stopwatch()..start();
  double get nowMs => _clock.elapsedMicroseconds / 1000.0;

  /// Smoothed round-trip time in ms.
  double rttMs = 80;

  /// Estimate of (localTime - serverTime). Tracks the fastest delivery seen,
  /// so jitter does not shift the interpolation timeline.
  double? _clockOffset;

  // Local Offline Simulation State (Practice Mode)
  final List<PlayerStateModel> _simPlayers = [];
  final List<PowerUpStateModel> _simPowerUps = [];
  MapConfigData _activeMap = kMapConfigs[0];
  double _simMatchTimeElapsed = 0.0;
  final math.Random _random = math.Random();
  double _offlineInputDx = 0.0;
  double _offlineInputDy = 0.0;

  bool get isConnected => _isConnected;
  bool get isOfflinePractice => _isOfflinePractice;
  String get mySessionId => _mySessionId;

  /// Map the server put us on (online) or the practice map (offline).
  String? get activeMapId => _isOfflinePractice ? _activeMap.id : _serverMapId;

  /// Converts the local clock to the server timeline.
  double serverNow() => nowMs - (_clockOffset ?? 0);

  Future<bool> connect({
    required String serverUrl,
    required String playerName,
    required String bladeId,
    required String mapId,
    int botCount = 3,
  }) async {
    disconnect();
    _activeMap = getMapConfigById(mapId);
    _serverMapId = null;
    _clockOffset = null;
    rttMs = 80;

    // Normalize URL
    String wsUrl = serverUrl.trim();
    if (wsUrl.isEmpty) {
      if (kIsWeb && Uri.base.host.isNotEmpty && Uri.base.host != 'localhost') {
        final scheme = Uri.base.scheme == 'https' ? 'wss' : 'ws';
        final port = Uri.base.hasPort && Uri.base.port != 80 && Uri.base.port != 443 ? ':${Uri.base.port}' : '';
        wsUrl = '$scheme://${Uri.base.host}$port';
      } else {
        wsUrl = 'ws://localhost:2567';
      }
    }
    if (wsUrl.startsWith('https://')) {
      wsUrl = wsUrl.replaceFirst('https://', 'wss://');
    } else if (wsUrl.startsWith('http://')) {
      wsUrl = wsUrl.replaceFirst('http://', 'ws://');
    } else if (!wsUrl.startsWith('ws://') && !wsUrl.startsWith('wss://')) {
      wsUrl = 'ws://$wsUrl';
    }
    while (wsUrl.endsWith('/')) {
      wsUrl = wsUrl.substring(0, wsUrl.length - 1);
    }

    final completer = Completer<bool>();

    try {
      final uri = Uri.parse('$wsUrl/arena?map=${Uri.encodeQueryComponent(mapId)}');
      final channel = WebSocketChannel.connect(uri);
      _channel = channel;
      // Connection failures are handled by the stream's onError below
      channel.ready.then((_) {}, onError: (_) {});

      _sub = channel.stream.listen(
        (dynamic message) {
          if (!_isConnected) {
            _isConnected = true;
            _isOfflinePractice = false;
            onConnected?.call();

            send('join', {
              'name': playerName,
              'bladeId': bladeId,
              'mapId': mapId,
              'botCount': botCount,
            });
            _startPing();
          }
          _handleServerMessage(message);
          // Wait for the init packet so the game knows its session and map
          if (_serverMapId != null && !completer.isCompleted) completer.complete(true);
        },
        onError: (err) {
          debugPrint('[NetworkService] WebSocket error: $err');
          if (!_isOfflinePractice) {
            _fallbackToOfflineSimulation(playerName, bladeId, mapId, botCount);
          }
          if (!completer.isCompleted) completer.complete(true);
        },
        onDone: () {
          debugPrint('[NetworkService] WebSocket disconnected');
          final wasOnline = _isConnected && !_isOfflinePractice;
          if (wasOnline) {
            // Keep the player in the game instead of freezing the arena
            _fallbackToOfflineSimulation(playerName, bladeId, mapId, botCount);
            onDisconnected?.call();
          }
          if (!completer.isCompleted) completer.complete(true);
        },
      );

      Timer(const Duration(milliseconds: 2500), () {
        if (!completer.isCompleted) {
          debugPrint('[NetworkService] Server not reached, starting practice arena');
          _fallbackToOfflineSimulation(playerName, bladeId, mapId, botCount);
          completer.complete(true);
        }
      });
    } catch (e) {
      debugPrint('[NetworkService] Connect exception: $e');
      _fallbackToOfflineSimulation(playerName, bladeId, mapId, botCount);
      if (!completer.isCompleted) completer.complete(true);
    }

    return completer.future;
  }

  void _startPing() {
    _pingTimer?.cancel();
    send('ping', {'t': nowMs});
    _pingTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      send('ping', {'t': nowMs});
    });
  }

  void _handleServerMessage(dynamic rawMessage) {
    try {
      final decoded = jsonDecode(rawMessage.toString());
      if (decoded is! Map<String, dynamic>) return;

      final type = decoded['type']?.toString();
      final data = decoded['data'];
      if (data is! Map<String, dynamic>) return;

      switch (type) {
        case 'sync':
          final recv = nowMs;
          final serverT = (data['t'] as num?)?.toDouble() ?? recv;
          final sample = recv - serverT;
          final off = _clockOffset;
          if (off == null || sample < off) {
            _clockOffset = sample;
          } else {
            // Drift slowly upwards so a single lucky packet doesn't pin us
            _clockOffset = off + (sample - off) * 0.02;
          }

          final playersList = <PlayerStateModel>[];
          final pl = data['players'];
          if (pl is List) {
            for (final pJson in pl) {
              if (pJson is Map<String, dynamic>) playersList.add(PlayerStateModel.fromJson(pJson));
            }
          }
          final powerUpsList = <PowerUpStateModel>[];
          final pw = data['powerUps'];
          if (pw is List) {
            for (final powJson in pw) {
              if (powJson is Map<String, dynamic>) powerUpsList.add(PowerUpStateModel.fromJson(powJson));
            }
          }
          final matchTime = (data['matchTime'] as num?)?.toInt() ?? 0;
          onStateSync?.call(playersList, powerUpsList, matchTime, serverT);
          break;
        case 'init':
          _mySessionId = data['sessionId']?.toString() ?? _mySessionId;
          _serverMapId = data['mapId']?.toString() ?? _activeMap.id;
          break;
        case 'pong':
          final sent = (data['clientTime'] as num?)?.toDouble();
          if (sent != null) {
            final sample = (nowMs - sent).clamp(1.0, 2000.0);
            rttMs = rttMs * 0.75 + sample * 0.25;
          }
          break;
        case 'hit':
          onHit?.call(
            (data['x'] as num?)?.toDouble() ?? 0.0,
            (data['y'] as num?)?.toDouble() ?? 0.0,
            (data['damage'] as num?)?.toDouble() ?? 0.0,
            data['targetId']?.toString() ?? '',
            data['attackerId']?.toString() ?? '',
            data['color']?.toString() ?? '#ffffff',
          );
          break;
        case 'kill':
          onKill?.call(
            data['killerId']?.toString() ?? '',
            data['victimId']?.toString() ?? '',
            data['killerName']?.toString() ?? '',
            data['victimName']?.toString() ?? '',
            (data['goldAwarded'] as num?)?.toInt() ?? 35,
          );
          break;
        case 'powerup':
          PowerType pType = PowerType.damage;
          final tStr = data['type']?.toString().toUpperCase() ?? 'DAMAGE';
          if (tStr == 'HEAL') pType = PowerType.heal;
          if (tStr == 'SHIELD') pType = PowerType.shield;
          onPowerUp?.call(
            data['playerId']?.toString() ?? '',
            pType,
            (data['x'] as num?)?.toDouble() ?? 0.0,
            (data['y'] as num?)?.toDouble() ?? 0.0,
          );
          break;
      }
    } catch (e) {
      debugPrint('[NetworkService] Parsing error: $e');
    }
  }

  void sendMove(double dx, double dy) {
    if (_isOfflinePractice) {
      _offlineInputDx = dx;
      _offlineInputDy = dy;
    } else if (_isConnected) {
      send('move', {'dx': _round3(dx), 'dy': _round3(dy)});
    }
  }

  /// Throws at [angle] — the exact orbit angle the player saw on screen.
  void sendThrow(double angle) {
    if (_isOfflinePractice) {
      final me = _localSimPlayer;
      if (me != null) ArenaSim.throwBlade(me, angle);
    } else if (_isConnected) {
      send('throw', {'angle': _round3(angle)});
    }
  }

  static double _round3(double v) => (v * 1000).roundToDouble() / 1000;

  void send(String type, Map<String, dynamic> data) {
    if (_channel != null && _isConnected && !_isOfflinePractice) {
      try {
        _channel!.sink.add(jsonEncode({'type': type, 'data': data}));
      } catch (e) {
        debugPrint('[NetworkService] Send error: $e');
      }
    }
  }

  void disconnect() {
    _pingTimer?.cancel();
    _pingTimer = null;
    _sub?.cancel();
    _sub = null;
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    _isConnected = false;
    _isOfflinePractice = false;
  }

  // ===========================================================================
  // LOCAL OFFLINE PRACTICE SIMULATION (ticked from the game loop)
  // ===========================================================================

  PlayerStateModel? get _localSimPlayer {
    for (final p in _simPlayers) {
      if (p.id == _mySessionId) return p;
    }
    return null;
  }

  void _fallbackToOfflineSimulation(String playerName, String bladeId, String mapId, [int botCount = 3]) {
    disconnect();
    _isOfflinePractice = true;
    _isConnected = true;
    _mySessionId = 'local_player';
    _activeMap = getMapConfigById(mapId);
    _simMatchTimeElapsed = 0.0;
    _offlineInputDx = 0;
    _offlineInputDy = 0;
    _simPlayers.clear();
    _simPowerUps.clear();

    for (final b in _activeMap.bushes) {
      b.rustle = 0.0;
    }

    final me = PlayerStateModel(
      id: _mySessionId,
      name: playerName.isEmpty ? 'SEN' : playerName,
      x: kWorldWidth / 2,
      y: kWorldHeight - 180,
      facing: -math.pi / 2,
      radius: 25,
      hp: 130,
      maxHp: 130,
      speed: 245,
      bladeId: bladeId,
      bladeX: kWorldWidth / 2 + 48,
      bladeY: kWorldHeight - 180,
      orbitRadius: getBladeSpecById(bladeId).orbitRadius,
    );
    _simPlayers.add(me);

    final botBlades = ['steel', 'crimson', 'emerald', 'lightning'];
    final botNames = [
      'Gölge Bıçak',
      'Fırtına TR',
      'Ejderha X',
      'Titan Pro',
      'Viper TR',
      'Ateş Kuşu',
      'Kaya Canavarı',
      'Siber Ninja',
      'Kurt Reis',
      'Şimşek 99',
    ];

    final effectiveBotCount = botCount.clamp(0, 10);
    for (int i = 0; i < effectiveBotCount; i++) {
      final sp = findSafeSpawn(me.x, me.y, _random);
      final bAngle = _random.nextDouble() * math.pi * 2;
      _simPlayers.add(PlayerStateModel(
        id: 'bot_$i',
        name: botNames[i % botNames.length],
        x: sp.dx,
        y: sp.dy,
        radius: 25,
        hp: 105,
        maxHp: 105,
        speed: 185,
        isBot: true,
        bladeId: botBlades[i % botBlades.length],
        bladeAngle: bAngle,
        bladeSpin: bAngle,
        bladeX: sp.dx + math.cos(bAngle) * 48,
        bladeY: sp.dy + math.sin(bAngle) * 48,
        orbitRadius: 48,
        aiThinkTimer: 0.4 + _random.nextDouble() * 0.6,
      ));
    }

    _simPowerUps.addAll([
      PowerUpStateModel(
        id: 'pow_1',
        x: kWorldWidth / 2,
        y: kWorldHeight / 2,
        type: PowerType.damage,
        label: '2X GÜÇ',
        color: const Color(0xFFF97316),
      ),
      PowerUpStateModel(
        id: 'pow_2',
        x: kWorldWidth / 2 - 190,
        y: kWorldHeight / 2,
        type: PowerType.heal,
        label: '+45 CAN',
        color: const Color(0xFF22C55E),
      ),
      PowerUpStateModel(
        id: 'pow_3',
        x: kWorldWidth / 2 + 190,
        y: kWorldHeight / 2,
        type: PowerType.shield,
        label: 'KALKAN',
        color: const Color(0xFF38BDF8),
      ),
    ]);

    onConnected?.call();
  }

  /// Advances the practice arena by exactly one display frame (split into
  /// sub-steps of at most 1/60 s), so motion is smooth at 60, 90 or 120 Hz.
  void tickOffline(double dt) {
    if (!_isOfflinePractice) return;
    final total = math.min(dt, 0.1);
    final steps = math.max(1, (total * 60).ceil());
    final step = total / steps;
    for (int i = 0; i < steps; i++) {
      _stepOffline(step);
    }
    onStateSync?.call(_simPlayers, _simPowerUps, _simMatchTimeElapsed.floor(), nowMs);
  }

  void _stepOffline(double dt) {
    _simMatchTimeElapsed += dt;

    for (final b in _activeMap.bushes) {
      if (b.rustle > 0) b.rustle = math.max(0.0, b.rustle - dt * 2.5);
    }

    final me = _localSimPlayer ?? _simPlayers.first;

    for (final ent in _simPlayers) {
      if (ent.flashTimer > 0) ent.flashTimer = math.max(0, ent.flashTimer - dt);
      if (ent.powerTimer > 0) ent.powerTimer = math.max(0, ent.powerTimer - dt);

      if (ent.isBot) {
        _updateBotAI(ent, _botTarget(ent), dt);
        ArenaSim.movePlayer(ent, ent.aiMoveX, ent.aiMoveY, dt, _activeMap);
      } else {
        ArenaSim.movePlayer(ent, _offlineInputDx, _offlineInputDy, dt, _activeMap);
      }

      final spec = getBladeSpecById(ent.bladeId);
      if (ArenaSim.stepBlade(ent, spec, dt, _activeMap)) {
        onHit?.call(ent.bladeX, ent.bladeY, 0, 'wall', ent.id, '#ffffff');
      }
      if (ent.bladeState == BladeCombatState.out) _checkBladeHits(ent, spec, me);
    }

    _updatePowerUps(dt);
  }

  PlayerStateModel _botTarget(PlayerStateModel bot) {
    PlayerStateModel? best;
    double bestScore = double.infinity;
    for (final p in _simPlayers) {
      if (p.id == bot.id) continue;
      final d = hypot(p.x - bot.x, p.y - bot.y);
      final score = p.isBot ? d * 1.6 : d;
      if (score < bestScore) {
        bestScore = score;
        best = p;
      }
    }
    return best ?? bot;
  }

  void _updateBotAI(PlayerStateModel bot, PlayerStateModel target, double dt) {
    if (identical(bot, target)) return;
    bot.aiThinkTimer -= dt;
    final canSee = !target.inBush || hypot(target.x - bot.x, target.y - bot.y) < 110;
    final targetX = canSee ? target.x : kWorldWidth / 2;
    final targetY = canSee ? target.y : kWorldHeight / 2;

    if (bot.aiThinkTimer <= 0) {
      bot.aiThinkTimer = 0.35 + _random.nextDouble() * 0.45;
      final dx = targetX - bot.x;
      final dy = targetY - bot.y;
      final dist = math.max(1.0, hypot(dx, dy));
      final strafe = (_random.nextDouble() - 0.5) * 1.3;
      final baseAngle = math.atan2(dy, dx);

      if (dist > 230) {
        bot.aiMoveX = math.cos(baseAngle + strafe * 0.4);
        bot.aiMoveY = math.sin(baseAngle + strafe * 0.4);
      } else if (dist < 145) {
        bot.aiMoveX = -math.cos(baseAngle) + math.cos(baseAngle + math.pi / 2) * strafe;
        bot.aiMoveY = -math.sin(baseAngle) + math.sin(baseAngle + math.pi / 2) * strafe;
      } else {
        final side = strafe >= 0 ? 1.0 : -1.0;
        bot.aiMoveX = math.cos(baseAngle + math.pi / 2) * side;
        bot.aiMoveY = math.sin(baseAngle + math.pi / 2) * side;
      }
    }

    // Bots throw when their orbiting blade lines up with the target
    if (bot.bladeState == BladeCombatState.orbit && canSee) {
      final dx = target.x - bot.x;
      final dy = target.y - bot.y;
      if (hypot(dx, dy) < 310) {
        final desired = math.atan2(dy, dx);
        final diff = math.atan2(math.sin(bot.bladeAngle - desired), math.cos(bot.bladeAngle - desired));
        if (diff.abs() < 0.18) ArenaSim.throwBlade(bot);
      }
    }
  }

  void _checkBladeHits(PlayerStateModel ent, BladeSpec spec, PlayerStateModel me) {
    for (final target in _simPlayers) {
      // Bots hit everyone but themselves; the player only hits bots
      if (ent.isBot ? identical(target, ent) : !target.isBot) continue;
      if (target.hp <= 0 || ent.hitTargets.contains(target.id)) continue;
      final dx = ent.bladeX - target.x;
      final dy = ent.bladeY - target.y;
      final hitR = target.radius + 18.0;
      if (dx * dx + dy * dy > hitR * hitR) continue;

      ent.hitTargets.add(target.id);
      target.flashTimer = 0.16;

      if (target.shieldHits > 0) {
        target.shieldHits -= 1;
        onHit?.call(target.x, target.y, 0, target.id, ent.id, '#38bdf8');
        continue;
      }

      final mult = ent.powerTimer > 0 ? 1.65 : 1.0;
      final dmg = (spec.damage * mult).roundToDouble();
      target.hp = math.max(0, target.hp - dmg);
      final hexColor = '#${spec.edgeColor.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
      onHit?.call(target.x, target.y, dmg, target.id, ent.id, hexColor);

      if (target.hp <= 0) {
        ent.kills += 1;
        onKill?.call(ent.id, target.id, ent.name, target.name, identical(ent, me) ? 35 : 0);

        final sp = target.isBot
            ? findSafeSpawn(me.x, me.y, _random)
            : findSafeSpawn(kWorldWidth / 2, kWorldHeight / 2, _random);
        target.x = sp.dx;
        target.y = sp.dy;
        target.hp = target.maxHp;
        target.powerTimer = 0;
        target.bladeState = BladeCombatState.orbit;
        if (!target.isBot) target.shieldHits = 1;
        // Teleport visuals as well, no sliding across the map
        target.renderX = target.x;
        target.renderY = target.y;
        target.displayHp = target.hp;
        target.trail.clear();
      }
    }
  }

  void _updatePowerUps(double dt) {
    for (final p in _simPowerUps) {
      if (!p.active) {
        p.respawn -= dt;
        if (p.respawn <= 0) p.active = true;
        continue;
      }

      for (final ent in _simPlayers) {
        if (hypot(ent.x - p.x, ent.y - p.y) <= ent.radius + 20) {
          p.active = false;
          p.respawn = 9.0;

          if (p.type == PowerType.damage) {
            ent.powerTimer = 7.0;
          } else if (p.type == PowerType.heal) {
            ent.hp = math.min(ent.maxHp, ent.hp + 45);
          } else if (p.type == PowerType.shield) {
            ent.shieldHits = 1;
          }
          onPowerUp?.call(ent.id, p.type, p.x, p.y);
          break;
        }
      }
    }
  }
}
