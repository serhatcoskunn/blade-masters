import 'dart:async';

import 'package:flame/game.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'game/orbit_blade_game.dart';
import 'network/network_service.dart';
import 'overlays/hud_overlay.dart';
import 'overlays/main_lobby_overlay.dart';
import 'models/game_models.dart';
import 'models/map_config.dart';
import 'overlays/matchmaking_overlay.dart';
import 'overlays/match_results_overlay.dart';
import 'overlays/shop_modal_overlay.dart';
import 'overlays/throw_button.dart';
import 'overlays/tuning_drawer_overlay.dart';
import 'overlays/victory_overlay.dart';
import 'overlays/virtual_joystick.dart';
import 'services/sfx_service.dart';
import 'services/storage_service.dart';
import 'services/fullscreen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Force Landscape Orientation for optimal arena gameplay across mobile devices
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  // Hide system status & navigation bars for immersive fullscreen gameplay
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  // Initialize Persistent Local Storage
  await StorageService.init();

  runApp(const OrbitBladeApp());
}

class OrbitBladeApp extends StatelessWidget {
  const OrbitBladeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OrbitBlade.io',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF090D16),
      ),
      home: const GameScreen(),
    );
  }
}

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  final NetworkService _network = NetworkService();
  OrbitBladeGame? _game;

  bool _inLobby = true;
  bool _showShopModal = false;
  bool _showTuningDrawer = false;
  bool _showFight = false;
  int? _lastBeep;
  Timer? _fightTimer;
  // Winner's moment alone in the arena before the results screen
  Timer? _victoryTimer;
  bool _celebrating = false;
  bool _lastStanding = false;
  int _placementBonus = 0;
  int _goldAtStart = 0;
  String _myName = '';
  String _mapName = '';
  bool _eliminated = false;
  bool _watching = false;
  int _elimPlace = 0;

  @override
  void initState() {
    super.initState();
    _game = OrbitBladeGame(network: _network);
    _network.phase.addListener(_onPhase);
    _network.countdown.addListener(_onCountdown);
  }

  void _disposeGameNotifiers(OrbitBladeGame? game) {
    if (game == null) return;
    game.hpNotifier.dispose();
    game.goldNotifier.dispose();
    game.killsNotifier.dispose();
    game.buffsNotifier.dispose();
    game.matchTimeNotifier.dispose();
    game.bladeInOrbitNotifier.dispose();
    game.leaderboardNotifier.dispose();
    game.killFeedNotifier.dispose();
    game.connectionNotifier.dispose();
    game.aliveNotifier.dispose();
    game.eliminatedNotifier.removeListener(_onEliminated);
    game.eliminatedNotifier.dispose();
  }

  void _onEliminated() {
    final game = _game;
    if (!mounted || game == null || !game.eliminatedNotifier.value) return;
    setState(() {
      _eliminated = true;
      _watching = false;
      // Everyone still standing finishes ahead of us
      _elimPlace = game.aliveNotifier.value + 1;
      _showTuningDrawer = false;
    });
  }

  @override
  void dispose() {
    _fightTimer?.cancel();
    _victoryTimer?.cancel();
    _network.phase.removeListener(_onPhase);
    _network.countdown.removeListener(_onCountdown);
    _network.disconnect();
    _disposeGameNotifiers(_game);
    super.dispose();
  }

  /// Plays a beat for each new number of the 3-2-1, once per number.
  void _beepCountdown() {
    if (_network.phase.value != MatchPhase.countdown) return;
    final n = _network.countdown.value.clamp(1, 9);
    if (n == _lastBeep) return;
    _lastBeep = n;
    SfxService.playCountdownTick();
  }

  void _onCountdown() {
    if (!mounted || _inLobby) return;
    _beepCountdown();
  }

  void _onPhase() {
    if (!mounted || _inLobby) return;
    final ph = _network.phase.value;
    if (ph == MatchPhase.countdown) {
      // The countdown notifier may already hold 3, so beep on entering too
      _lastBeep = null;
      _beepCountdown();
    } else if (ph == MatchPhase.playing) {
      if (_lastBeep != null) SfxService.playCountdownGo();
      _lastBeep = null;
      _fightTimer?.cancel();
      _fightTimer = Timer(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _showFight = false);
      });
      _showFight = true;
    } else if (ph == MatchPhase.ended) {
      final standings = _network.results.value ?? const [];
      final rank = standings.indexWhere((r) => r.id == _network.mySessionId) + 1;
      _placementBonus = switch (rank) { 1 => 100, 2 => 60, 3 => 40, _ => 20 };
      StorageService.addGold(_placementBonus);
      _showTuningDrawer = false;
      if (rank == 1 && standings.first.alive) {
        _celebrating = true;
        _lastStanding = standings.where((r) => r.alive).length == 1;
        _victoryTimer?.cancel();
        _victoryTimer = Timer(const Duration(milliseconds: 2600), () {
          if (mounted) setState(() => _celebrating = false);
        });
      }
    }
    setState(() {});
  }

  Future<void> _startGame() async {
    // Called from the Play tap, so the browser accepts the fullscreen request
    if (kIsWeb) enterFullscreen();
    final nick = StorageService.getNickname();
    final mapId = StorageService.getSelectedMap();

    _disposeGameNotifiers(_game);
    final game = OrbitBladeGame(network: _network);
    game.eliminatedNotifier.addListener(_onEliminated);
    _game = game;
    _eliminated = false;
    _watching = false;
    _myName = nick.isEmpty ? 'SEN' : nick;
    _mapName = getMapConfigById(mapId).name;
    _goldAtStart = StorageService.getGold();
    _placementBonus = 0;
    _showFight = false;
    _victoryTimer?.cancel();
    _celebrating = false;

    setState(() {
      _inLobby = false;
      _showTuningDrawer = false;
    });

    // Connect to the server (or the local practice arena); the matchmaking
    // panel is shown meanwhile and follows the room's phase.
    await _network.connect(
      serverUrl: StorageService.getServerUrl(),
      playerName: _myName,
      bladeId: StorageService.getEquippedBlade(),
      characterId: StorageService.getEquippedCharacter(),
      mapId: mapId,
    );
  }

  void _returnToLobby() {
    _network.disconnect();
    _fightTimer?.cancel();
    _victoryTimer?.cancel();
    _celebrating = false;
    setState(() {
      _inLobby = true;
      _showShopModal = false;
      _showTuningDrawer = false;
      _showFight = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_inLobby) {
      return Scaffold(
        body: Stack(
          children: [
            MainLobbyOverlay(
              onPlay: _startGame,
              onOpenShopModal: () => setState(() => _showShopModal = true),
            ),
            if (_showShopModal && _game != null)
              ShopModalOverlay(
                game: _game!,
                onClose: () => setState(() => _showShopModal = false),
              ),
          ],
        ),
      );
    }

    final game = _game!;
    final phase = _network.phase.value;
    final waiting = phase == MatchPhase.connecting || phase == MatchPhase.waiting;

    return Scaffold(
      body: Stack(
        children: [
          GameWidget(game: game),
          if (phase == MatchPhase.playing && !_eliminated) ...[
            VirtualJoystickOverlay(game: game),
            ThrowButtonOverlay(game: game),
          ],
          if (phase == MatchPhase.playing || phase == MatchPhase.countdown)
            HudOverlay(
              game: game,
              onToggleTuning: () => setState(() => _showTuningDrawer = !_showTuningDrawer),
              onLeaveMatch: _returnToLobby,
            ),
          if (_showTuningDrawer && phase == MatchPhase.playing)
            TuningDrawerOverlay(
              game: game,
              onClose: () => setState(() => _showTuningDrawer = false),
            ),
          if (waiting)
            MatchmakingOverlay(
              network: _network,
              mapName: _mapName,
              myName: _myName,
              onCancel: _returnToLobby,
            ),
          if (phase == MatchPhase.countdown || _showFight)
            CountdownOverlay(network: _network, showFight: _showFight),
          if (_eliminated && phase == MatchPhase.playing)
            EliminatedOverlay(
              place: _elimPlace,
              kills: game.killsNotifier.value,
              collapsed: _watching,
              onWatch: () => setState(() => _watching = true),
              onLobby: _returnToLobby,
            ),
          if (phase == MatchPhase.ended && _celebrating) VictoryOverlay(lastStanding: _lastStanding),
          if (phase == MatchPhase.ended && !_celebrating)
            MatchResultsOverlay(
              standings: _network.results.value ?? const [],
              myId: _network.mySessionId,
              goldEarned: StorageService.getGold() - _goldAtStart,
              onPlayAgain: _startGame,
              onLobby: _returnToLobby,
            ),
        ],
      ),
    );
  }
}
