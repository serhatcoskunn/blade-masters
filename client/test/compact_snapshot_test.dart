import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_blade_client/models/game_models.dart';
import 'package:orbit_blade_client/network/compact_snapshot.dart';

void main() {
  // Captured from the server (trimmed to two players and one power-up)
  const raw = '{"type":"s","data":[1796591260309,180,"playing",0,['
      '["cli_0jalm3k","Grab",680.5,910,-1.57,97.5,130,2,"shuriken",1,1.49,7.3,684,958,1.49,3.2,0,1,3,25,48,245],'
      '["bot_jsz7gl","NinjaTR",680,130,1.57,0,105,0,"emerald",0,0.17,0.17,727,138,0,0,0,0,0,25,48,185]'
      '],[["pw_1",680,520,2]]]}';

  test('compact snapshot expands to the legacy sync shape', () {
    final msg = jsonDecode(raw) as Map<String, dynamic>;
    final data = expandCompactSnapshot(msg['data'])!;
    expect(data['t'], 1796591260309);
    expect(data['matchTime'], 180);
    expect(data['phase'], 'playing');

    final players = (data['players'] as List).cast<Map<String, dynamic>>();
    final me = PlayerStateModel.fromJson(players[0]);
    expect(me.id, 'cli_0jalm3k');
    expect(me.name, 'Grab');
    expect(me.x, 680.5);
    expect(me.hp, 97.5);
    expect(me.kills, 2);
    expect(me.bladeId, 'shuriken');
    expect(me.bladeState, BladeCombatState.out);
    expect(me.bladeSpin, 7.3);
    expect(me.powerTimer, 3.2);
    expect(me.shieldHits, 1);
    expect(me.alive, isTrue);
    expect(me.inBush, isTrue);
    expect(me.isHidden, isFalse);
    expect(me.speed, 245);

    final bot = PlayerStateModel.fromJson(players[1]);
    expect(bot.alive, isFalse);
    expect(bot.bladeState, BladeCombatState.orbit);

    final pw = PowerUpStateModel.fromJson((data['powerUps'] as List).first as Map<String, dynamic>);
    expect(pw.type, PowerType.shield);
  });

  test('malformed compact data is rejected', () {
    expect(expandCompactSnapshot('nope'), isNull);
    expect(expandCompactSnapshot([1, 2]), isNull);
  });
}
