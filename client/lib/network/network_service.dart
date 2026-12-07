import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../game/sim.dart';
import 'compact_snapshot.dart';
import '../models/blade_catalog.dart';
import '../models/character_catalog.dart';
import '../models/bot_config.dart';
import '../models/game_models.dart';
import '../models/map_config.dart';

/// Players list is a fresh list of parsed models online, and the live
/// simulation objects offline. [serverTime] is in server milliseconds.
typedef OnStateSyncCallback = void Function(
    List<PlayerStateModel> players, List<PowerUpStateModel> powerUps, int matchTime, double serverTime);
typedef OnHitCallback = void Function(double x, double y, double damage, String targetId, String attackerId, String colorHex);
typedef OnKillCallback = void Function(String killerId, String victimId, String killerName, String victimName, int gold);
typedef OnPowerUpCallback = void Function(String playerId, PowerType type, double x, double y);

const int kMaxPlayers = 6;
const int kMatchDuration = 180;

/// Names used for practice-mode opponents (they look like real players).
const List<String> kBotNames = [
  'kral_06', 'xXGolgeXx', 'Mert34', 'ayse.k', 'NinjaTR', 'efe2011', 'Zehra_77', 'Baran.exe',
  'kurtadam', 'ShadowAli', 'Deniz_K', 'CanBey', 'BoraPro', 'elifcik', 'YusufTR', 'KaanX',
  'melis99', 'Emir_Gamer', 'Atlas35', 'tunahan', 'SelinG', 'Kuzey.07', 'BurakGG', 'nehir_s',
];

class NetworkService {
  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _pingTimer;
  bool _isConnected = false;
  bool _isOfflinePractice = false;
  String _mySessionId = 'local_player';
  String? _serverMapId;
  int _connectGen = 0;

  // Callbacks
  OnStateSyncCallback? onStateSync;
  OnHitCallback? onHit;
  OnKillCallback? onKill;
  OnPowerUpCallback? onPowerUp;
  VoidCallback? onConnected;
  VoidCallback? onDisconnected;

  // --- Match state (drives matchmaking, countdown and results screens) ---
  final ValueNotifier<MatchPhase> phase = ValueNotifier(MatchPhase.connecting);
  final ValueNotifier<List<String>> lobbyPlayers = ValueNotifier(const []);
  final ValueNotifier<int> countdown = ValueNotifier(3);
  final ValueNotifier<int> matchTimeLeft = ValueNotifier(kMatchDuration);
  final ValueNotifier<List<MatchResult>?> results = ValueNotifier(null);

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
  final math.Random _random = math.Random();
  double _offlineInputDx = 0.0;
  double _offlineInputDy = 0.0;
  String _offlineName = 'SEN';
  String _offlineBlade = 'steel';
  String _offlineCharacter = kDefaultCharacterId;
  double _offWaitTimer = 0;
  double _offCountdown = 3;
  double _offMatchTime = kMatchDuration.toDouble();
  int _offElimCounter = 0;

  bool get isConnected => _isConnected;
  bool get isOfflinePractice => _isOfflinePractice;
  String get mySessionId => _mySessionId;
  bool get isPlaying => phase.value == MatchPhase.playing;

  /// Map the server put us on (online) or the practice map (offline).
  String? get activeMapId => _isOfflinePractice ? _activeMap.id : _serverMapId;

  /// Converts the local clock to the server timeline.
  double serverNow() => nowMs - (_clockOffset ?? 0);

  void _resetMatchState() {
    phase.value = MatchPhase.connecting;
    lobbyPlayers.value = const [];
    countdown.value = 3;
    matchTimeLeft.value = kMatchDuration;
    results.value = null;
  }

  Future<bool> connect({
    required String serverUrl,
    required String playerName,
    required String bladeId,
    String characterId = kDefaultCharacterId,
    required String mapId,
  }) async {
    disconnect();
    _resetMatchState();
    final gen = ++_connectGen;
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
    void fallback() {
      if (gen != _connectGen || _isOfflinePractice) return;
      _fallbackToOfflineSimulation(playerName, bladeId, characterId, mapId);
    }

    try {
      final uri = Uri.parse('$wsUrl/arena?map=${Uri.encodeQueryComponent(mapId)}&v=$kProtocolVersion');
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
            send('join', {'name': playerName, 'bladeId': bladeId, 'characterId': characterId, 'mapId': mapId});
            _startPing();
          }
          _handleServerMessage(message);
          if (_serverMapId != null && !completer.isCompleted) completer.complete(true);
        },
        onError: (err) {
          debugPrint('[NetworkService] WebSocket error: $err');
          fallback();
          if (!completer.isCompleted) completer.complete(true);
        },
        onDone: () {
          debugPrint('[NetworkService] WebSocket disconnected');
          final midGame = _isConnected && !_isOfflinePractice && phase.value != MatchPhase.ended;
          _isConnected = false;
          if (midGame) onDisconnected?.call();
          if (!completer.isCompleted) {
            fallback();
            completer.complete(true);
          }
        },
      );

      Timer(const Duration(milliseconds: 2500), () {
        if (!completer.isCompleted) {
          debugPrint('[NetworkService] Server not reached, starting practice arena');
          fallback();
          completer.complete(true);
        }
      });
    } catch (e) {
      debugPrint('[NetworkService] Connect exception: $e');
      fallback();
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

      var type = decoded['type']?.toString();
      var data = decoded['data'];
      if (type == 's') {
        // Compact v2 snapshot: expand it and handle it like 'sync'
        data = expandCompactSnapshot(data);
        type = 'sync';
      }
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

          final ph = data['phase'];
          if (ph is String) _setPhase(parseMatchPhase(ph));
          final cd = (data['countdown'] as num?)?.toInt();
          if (cd != null) countdown.value = cd;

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
          matchTimeLeft.value = matchTime;
          onStateSync?.call(playersList, powerUpsList, matchTime, serverT);
          break;
        case 'lobby':
          final names = <String>[];
          final pl = data['players'];
          if (pl is List) {
            for (final n in pl) {
              names.add(n.toString());
            }
          }
          lobbyPlayers.value = names;
          final cd = (data['countdown'] as num?)?.toInt();
          if (cd != null) countdown.value = cd;
          _setPhase(parseMatchPhase(data['phase']?.toString()));
          break;
        case 'match_end':
          final list = <MatchResult>[];
          final rs = data['results'];
          if (rs is List) {
            for (final r in rs) {
              if (r is Map) {
                list.add(MatchResult(
                  id: r['id']?.toString() ?? '',
                  name: r['name']?.toString() ?? '',
                  kills: (r['kills'] as num?)?.toInt() ?? 0,
                  deaths: (r['deaths'] as num?)?.toInt() ?? 0,
                  alive: r['alive'] != false,
                ));
              }
            }
          }
          results.value = list;
          _setPhase(MatchPhase.ended);
          break;
        case 'init':
          _mySessionId = data['sessionId']?.toString() ?? _mySessionId;
          _serverMapId = data['mapId']?.toString() ?? _activeMap.id;
          if (phase.value == MatchPhase.connecting) _setPhase(MatchPhase.waiting);
          break;
        case 'pong':
          final sent = (data['clientTime'] as num?)?.toDouble();
          if (sent != null) {
            final s = (nowMs - sent).clamp(1.0, 2000.0);
            rttMs = rttMs * 0.75 + s * 0.25;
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

  void _setPhase(MatchPhase p) {
    // Never go backwards once a match has ended
    if (phase.value == MatchPhase.ended && p != MatchPhase.ended) return;
    if (phase.value != p) phase.value = p;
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
      if (me != null && isPlaying) ArenaSim.throwBlade(me, angle);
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
    _connectGen++;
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
  // LOCAL OFFLINE PRACTICE (same flow as the server: wait → fill → play → end)
  // ===========================================================================

  PlayerStateModel? get _localSimPlayer {
    for (final p in _simPlayers) {
      if (p.id == _mySessionId) return p;
    }
    return null;
  }

  void _fallbackToOfflineSimulation(String playerName, String bladeId, String characterId, String mapId) {
    disconnect();
    _isOfflinePractice = true;
    _isConnected = true;
    _mySessionId = 'local_player';
    _activeMap = getMapConfigById(mapId);
    _offlineName = playerName.isEmpty ? 'SEN' : playerName;
    _offlineBlade = bladeId;
    _offlineCharacter = characterId;
    _offlineInputDx = 0;
    _offlineInputDy = 0;
    _offWaitTimer = 2.0;
    _offCountdown = 3;
    _offMatchTime = kMatchDuration.toDouble();
    _simPlayers.clear();
    _simPowerUps.clear();
    for (final b in _activeMap.bushes) {
      b.rustle = 0.0;
    }

    lobbyPlayers.value = [_offlineName];
    countdown.value = 3;
    matchTimeLeft.value = kMatchDuration;
    _setPhase(MatchPhase.waiting);
    onConnected?.call();
  }

  void _startOfflineMatch() {
    _offElimCounter = 0;
    final spots = List.of(startSpawns())..shuffle(_random);
    final names = lobbyPlayers.value;
    final blades = kBladeCatalog.map((b) => b.id).toList();
    final characters = kCharacterCatalog.map((c) => c.id).toList();
    _simPlayers.clear();
    for (int i = 0; i < names.length; i++) {
      final s = spots[i % spots.length];
      final isMe = i == 0;
      final angle = _random.nextDouble() * math.pi * 2;
      final p = PlayerStateModel(
        id: isMe ? _mySessionId : 'bot_$i',
        name: names[i],
        x: s.dx,
        y: s.dy,
        facing: math.atan2(kWorldHeight / 2 - s.dy, kWorldWidth / 2 - s.dx),
        hp: isMe ? 130 : BotConfig.maxHp,
        maxHp: isMe ? 130 : BotConfig.maxHp,
        speed: isMe ? 245 : BotConfig.moveSpeed,
        isBot: !isMe,
        bladeId: isMe ? _offlineBlade : blades[_random.nextInt(blades.length)],
        characterId: isMe ? _offlineCharacter : characters[_random.nextInt(characters.length)],
        bladeAngle: angle,
        bladeSpin: angle,
        orbitRadius: isMe ? getBladeSpecById(_offlineBlade).orbitRadius : 48,
        aiThinkTimer: BotConfig.randomIn(BotConfig.thinkInterval, _random),
      );
      if (!isMe) _rollBotAim(p);
      p.bladeX = p.x + math.cos(angle) * p.orbitRadius;
      p.bladeY = p.y + math.sin(angle) * p.orbitRadius;
      p.renderX = p.x;
      p.renderY = p.y;
      _simPlayers.add(p);
    }

    _simPowerUps.clear();
    for (final def in const [
      (PowerType.damage, '2X GÜÇ', Color(0xFFF97316)),
      (PowerType.heal, '+45 CAN', Color(0xFF22C55E)),
      (PowerType.shield, 'KALKAN', Color(0xFF38BDF8)),
    ]) {
      final pow = PowerUpStateModel(id: 'pow_${def.$1.index}', x: 0, y: 0, type: def.$1, label: def.$2, color: def.$3);
      _placePowerUp(pow);
      _simPowerUps.add(pow);
    }
  }

  void _placePowerUp(PowerUpStateModel pow) {
    final others = [
      for (final o in _simPowerUps)
        if (!identical(o, pow)) Offset(o.x, o.y),
    ];
    final people = [for (final p in _simPlayers) Offset(p.x, p.y)];
    final spot = findPowerUpSpot(_activeMap, others, people, _random);
    pow.x = spot.dx;
    pow.y = spot.dy;
  }

  /// Advances the practice match by one display frame (split into sub-steps
  /// of at most 1/60 s), so motion is smooth at 60, 90 or 120 Hz.
  void tickOffline(double dt) {
    if (!_isOfflinePractice) return;
    final total = math.min(dt, 0.1);

    switch (phase.value) {
      case MatchPhase.connecting:
      case MatchPhase.waiting:
        _offWaitTimer -= total;
        if (_offWaitTimer <= 0) {
          final names = List.of(lobbyPlayers.value);
          if (names.length < kMaxPlayers) {
            final free = kBotNames.where((n) => !names.contains(n)).toList();
            names.add(free[_random.nextInt(free.length)]);
            lobbyPlayers.value = names;
            _offWaitTimer = 0.7 + _random.nextDouble() * 1.4;
          }
          if (names.length >= kMaxPlayers) {
            _startOfflineMatch();
            _offCountdown = 3;
            countdown.value = 3;
            _setPhase(MatchPhase.countdown);
          }
        }
        return;
      case MatchPhase.countdown:
        // Blades keep circling their owners while the countdown runs
        for (final p in _simPlayers) {
          if (p.bladeState == BladeCombatState.orbit) {
            ArenaSim.stepBlade(p, getBladeSpecById(p.bladeId), total, _activeMap);
          }
        }
        _offCountdown -= total;
        countdown.value = math.max(1, _offCountdown.ceil());
        if (_offCountdown <= 0) _setPhase(MatchPhase.playing);
        break;
      case MatchPhase.playing:
        final steps = math.max(1, (total * 60).ceil());
        final step = total / steps;
        for (int i = 0; i < steps; i++) {
          _stepOffline(step);
        }
        _offMatchTime = math.max(0, _offMatchTime - total);
        matchTimeLeft.value = _offMatchTime.ceil();
        if (_offMatchTime <= 0 || _simPlayers.where((p) => p.alive).length <= 1) _endOfflineMatch();
        break;
      case MatchPhase.ended:
        return;
    }
    onStateSync?.call(_simPlayers, _simPowerUps, matchTimeLeft.value, nowMs);
  }

  void _endOfflineMatch() {
    // Survivors first (kills, then health), then knocked-out players from
    // the last one standing to the first one out.
    final sorted = List.of(_simPlayers)
      ..sort((a, b) {
        if (a.alive != b.alive) return a.alive ? -1 : 1;
        if (a.alive) return b.kills != a.kills ? b.kills - a.kills : b.hp.compareTo(a.hp);
        return b.elimOrder - a.elimOrder;
      });
    final list = sorted
        .map((p) => MatchResult(id: p.id, name: p.name, kills: p.kills, deaths: p.deathCount, alive: p.alive))
        .toList();
    results.value = list;
    _setPhase(MatchPhase.ended);
  }

  void _stepOffline(double dt) {
    for (final b in _activeMap.bushes) {
      if (b.rustle > 0) b.rustle = math.max(0.0, b.rustle - dt * 2.5);
    }

    final me = _localSimPlayer ?? _simPlayers.first;

    for (final ent in _simPlayers) {
      if (!ent.alive) continue;
      if (ent.flashTimer > 0) ent.flashTimer = math.max(0, ent.flashTimer - dt);
      if (ent.powerTimer > 0) ent.powerTimer = math.max(0, ent.powerTimer - dt);

      double mx, my;
      if (ent.isBot) {
        _updateBotAI(ent, _botTarget(ent), dt);
        mx = ent.aiMoveX;
        my = ent.aiMoveY;
      } else {
        mx = _offlineInputDx;
        my = _offlineInputDy;
      }
      ArenaSim.movePlayer(ent, mx, my, dt, _activeMap);

      // Health slowly comes back after 3 s without damage (faster standing still)
      ent.sinceDamage += dt;
      if (ent.sinceDamage >= 3 && ent.hp < ent.maxHp) {
        final still = hypot(mx, my) < 0.05 ? 1.6 : 1.0;
        ent.hp = math.min(ent.maxHp, ent.hp + ent.maxHp * 0.06 * still * dt);
      }

      final spec = getBladeSpecById(ent.bladeId);
      if (ArenaSim.stepBlade(ent, spec, dt, _activeMap)) {
        onHit?.call(ent.bladeX, ent.bladeY, 0, 'wall', ent.id, '#ffffff');
      }
      if (ArenaSim.bladeCanHit(ent, spec)) _checkBladeHits(ent, spec, me);
    }

    _updatePowerUps(dt);
  }

  PlayerStateModel _botTarget(PlayerStateModel bot) {
    PlayerStateModel? best;
    double bestScore = double.infinity;
    for (final p in _simPlayers) {
      if (p.id == bot.id || !p.alive) continue;
      final d = hypot(p.x - bot.x, p.y - bot.y);
      final score = p.isBot ? d * BotConfig.preferPlayersBias : d;
      if (score < bestScore) {
        bestScore = score;
        best = p;
      }
    }
    return best ?? bot;
  }

  /// Picks the reaction delay and aim mistake for the bot's next throw.
  void _rollBotAim(PlayerStateModel bot) {
    bot.aiReaction = BotConfig.randomIn(BotConfig.reactionTime, _random);
    bot.aiAimOffset = (_random.nextDouble() * 2 - 1) * BotConfig.aimError;
  }

  void _updateBotAI(PlayerStateModel bot, PlayerStateModel target, double dt) {
    if (identical(bot, target)) return;
    bot.aiThinkTimer -= dt;
    final distToTarget = hypot(target.x - bot.x, target.y - bot.y);
    final canSee = !target.inBush || distToTarget < BotConfig.bushSightRange;
    final lowHp = bot.hp < bot.maxHp * BotConfig.retreatHpRatio;
    final targetX = canSee ? target.x : kWorldWidth / 2;
    final targetY = canSee ? target.y : kWorldHeight / 2;

    if (bot.aiThinkTimer <= 0) {
      bot.aiThinkTimer = BotConfig.randomIn(BotConfig.thinkInterval, _random);
      final dx = targetX - bot.x;
      final dy = targetY - bot.y;
      final dist = math.max(1.0, hypot(dx, dy));
      final strafe = (_random.nextDouble() - 0.5) * BotConfig.strafeAmount;
      final baseAngle = math.atan2(dy, dx);

      if (lowHp && dist < BotConfig.retreatDistance) {
        bot.aiMoveX = -math.cos(baseAngle + strafe * 0.5);
        bot.aiMoveY = -math.sin(baseAngle + strafe * 0.5);
      } else if (dist > BotConfig.chaseDistance) {
        bot.aiMoveX = math.cos(baseAngle + strafe * 0.4);
        bot.aiMoveY = math.sin(baseAngle + strafe * 0.4);
      } else if (dist < BotConfig.keepAwayDistance) {
        bot.aiMoveX = -math.cos(baseAngle) + math.cos(baseAngle + math.pi / 2) * strafe;
        bot.aiMoveY = -math.sin(baseAngle) + math.sin(baseAngle + math.pi / 2) * strafe;
      } else {
        final side = strafe >= 0 ? 1.0 : -1.0;
        bot.aiMoveX = math.cos(baseAngle + math.pi / 2) * side;
        bot.aiMoveY = math.sin(baseAngle + math.pi / 2) * side;
      }
    }

    // Throwing: needs a moment to react, waits out a cooldown, and aims a bit off
    if (bot.bladeState != BladeCombatState.orbit) return;
    if (bot.aiCooldown > 0) bot.aiCooldown -= dt;
    if (!canSee || distToTarget >= BotConfig.throwRange) {
      bot.aiSeen = 0;
      return;
    }
    bot.aiSeen += dt;
    if (bot.aiSeen < bot.aiReaction || bot.aiCooldown > 0) return;

    final desired = math.atan2(target.y - bot.y, target.x - bot.x) + bot.aiAimOffset;
    final diff = math.atan2(math.sin(bot.bladeAngle - desired), math.cos(bot.bladeAngle - desired));
    if (diff.abs() < BotConfig.throwAlignTolerance) {
      ArenaSim.throwBlade(bot);
      bot.aiCooldown = BotConfig.randomIn(BotConfig.throwCooldown, _random);
      _rollBotAim(bot);
    }
  }

  void _checkBladeHits(PlayerStateModel ent, BladeSpec spec, PlayerStateModel me) {
    for (final target in _simPlayers) {
      if (identical(target, ent) || !target.alive) continue;
      if (target.hp <= 0 || ent.hitTargets.contains(target.id)) continue;
      final dx = ent.bladeX - target.x;
      final dy = ent.bladeY - target.y;
      final hitR = target.radius + 18.0;
      if (dx * dx + dy * dy > hitR * hitR) continue;

      ent.hitTargets.add(target.id);
      target.flashTimer = 0.16;
      target.sinceDamage = 0;

      final chain = isTethered(spec.kind);
      if (chain) {
        // Hooked (yanked closer) or slapped (knocked away); the chain / arm
        // then comes straight back
        ArenaSim.applyHitImpulse(spec.kind, target, ent.x, ent.y);
        if (ent.bladeState == BladeCombatState.out) ent.bladeState = BladeCombatState.returning;
      }

      if (target.shieldHits > 0) {
        target.shieldHits -= 1;
        onHit?.call(target.x, target.y, 0, target.id, ent.id, '#38bdf8');
        if (chain) return;
        continue;
      }

      final mult = ent.powerTimer > 0 ? 1.65 : 1.0;
      final dmg = (spec.damage * mult).roundToDouble();
      target.hp = math.max(0, target.hp - dmg);
      final hexColor = '#${spec.edgeColor.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
      onHit?.call(target.x, target.y, dmg, target.id, ent.id, hexColor);

      if (target.hp <= 0) {
        ent.kills += 1;
        target.deathCount += 1;
        onKill?.call(ent.id, target.id, ent.name, target.name, identical(ent, me) ? 35 : 0);

        // Knocked out for the rest of the match
        target.alive = false;
        target.elimOrder = ++_offElimCounter;
        target.powerTimer = 0;
        target.shieldHits = 0;
        target.bladeState = BladeCombatState.orbit;
        target.trail.clear();
        target.pullVx = target.pullVy = 0;
        if (identical(target, me)) {
          _offlineInputDx = 0;
          _offlineInputDy = 0;
        }
      }
      // A chain blade or a slap hits only one target per throw
      if (chain) return;
    }
  }

  void _updatePowerUps(double dt) {
    for (final p in _simPowerUps) {
      if (!p.active) {
        p.respawn -= dt;
        if (p.respawn <= 0) {
          _placePowerUp(p);
          p.active = true;
        }
        continue;
      }

      for (final ent in _simPlayers) {
        if (!ent.alive) continue;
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
