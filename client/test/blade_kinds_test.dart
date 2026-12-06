import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_blade_client/game/sim.dart';
import 'package:orbit_blade_client/models/blade_catalog.dart';
import 'package:orbit_blade_client/models/game_models.dart';
import 'package:orbit_blade_client/models/map_config.dart';

void main() {
  // Empty arena so walls don't interfere
  final map = MapConfigData(id: 'test', name: 'test', desc: '', walls: const [], bushes: const []);

  PlayerStateModel player(String blade) =>
      PlayerStateModel(id: 'p', name: 'p', x: 400, y: 520, bladeId: blade);

  test('boomerang flies straight, comes back and cuts on the way back', () {
    final p = player('boomerang');
    final spec = getBladeSpecById('boomerang');
    ArenaSim.throwBlade(p, 0); // throw along +x
    double maxSide = 0;
    double maxFwd = 0;
    var sawReturn = false;
    for (int i = 0; i < 400 && (i == 0 || p.bladeState != BladeCombatState.orbit); i++) {
      ArenaSim.stepBlade(p, spec, 1 / 60, map);
      maxSide = math.max(maxSide, (p.bladeY - p.y).abs());
      maxFwd = math.max(maxFwd, p.bladeX - p.x);
      if (p.bladeState == BladeCombatState.returning) sawReturn = true;
    }
    expect(sawReturn, isTrue);
    expect(p.bladeState, BladeCombatState.orbit);
    expect(maxSide, lessThan(0.001)); // straight out and back like the rest
    expect(maxFwd, closeTo(spec.range, 20));
    expect(ArenaSim.bladeCanHit(p..bladeState = BladeCombatState.returning, spec), isTrue);
  });

  test('shuriken flies straight and takes the same time as the others', () {
    int flightFrames(String id) {
      final p = player(id);
      final spec = getBladeSpecById(id);
      ArenaSim.throwBlade(p, 0);
      int n = 0;
      while (n == 0 || p.bladeState != BladeCombatState.orbit) {
        ArenaSim.stepBlade(p, spec, 1 / 60, map);
        expect((p.bladeY - p.y).abs(), lessThan(0.001));
        n++;
      }
      return n;
    }

    final steel = flightFrames('steel');
    expect(flightFrames('shuriken'), closeTo(steel, 2));
    expect(flightFrames('boomerang'), closeTo(steel, 2));
  });

  test('chain pull moves the target towards the thrower', () {
    final target = PlayerStateModel(id: 't', name: 't', x: 700, y: 520);
    ArenaSim.applyChainPull(target, 500, 520);
    for (int i = 0; i < 60; i++) {
      ArenaSim.movePlayer(target, 0, 0, 1 / 60, map);
    }
    expect(target.x, lessThan(700 - 50));
    expect(target.pullVx, 0);
  });

  test('straight blades still fly straight', () {
    final p = player('steel');
    ArenaSim.throwBlade(p, 0);
    for (int i = 0; i < 10; i++) {
      ArenaSim.stepBlade(p, getBladeSpecById('steel'), 1 / 60, map);
    }
    expect((p.bladeY - p.y).abs(), lessThan(0.001));
  });
}
