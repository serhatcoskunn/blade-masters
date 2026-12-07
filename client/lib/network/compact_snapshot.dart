/// Decodes the compact (protocol v2) state snapshot the server sends as an
/// 's' message into the same map shape as the original 'sync' message, so
/// the rest of the client handles both alike.
///
/// Layout (keep in sync with server/src/rooms/ArenaEngine.ts compactSnapshot):
///   [t, matchTime, phase, countdown, players, powerUps]
///   player:  [id, name, x, y, facing, hp, maxHp, kills, bladeId, bladeState,
///             bladeAngle, bladeSpin, bladeX, bladeY, frozenAngle, dmgTimer,
///             shieldTimer, shieldHits, flags, radius, orbitRadius, speed,
///             characterId]   (characterId missing on older servers)
///            bladeState: 0 orbit, 1 out, 2 return
///            flags: 1 alive, 2 inBush, 4 isHidden
///   powerUp: [id, x, y, type]  type: 0 DAMAGE, 1 HEAL, 2 SHIELD
library;

/// Protocol version this client speaks; sent as ?v= when connecting.
const int kProtocolVersion = 2;

const _bladeStates = ['orbit', 'out', 'return'];
const _powerTypes = ['DAMAGE', 'HEAL', 'SHIELD'];

/// Returns null if [data] is not a well-formed compact snapshot.
Map<String, dynamic>? expandCompactSnapshot(Object? data) {
  if (data is! List || data.length < 6) return null;
  final players = <Map<String, dynamic>>[];
  final pl = data[4];
  if (pl is List) {
    for (final p in pl) {
      if (p is List && p.length >= 22) players.add(_player(p));
    }
  }
  final powerUps = <Map<String, dynamic>>[];
  final pw = data[5];
  if (pw is List) {
    for (final p in pw) {
      if (p is List && p.length >= 4) {
        final type = (p[3] as num?)?.toInt() ?? 0;
        powerUps.add({
          'id': p[0],
          'x': p[1],
          'y': p[2],
          'type': _powerTypes[type.clamp(0, _powerTypes.length - 1)],
        });
      }
    }
  }
  return {
    't': data[0],
    'matchTime': data[1],
    'phase': data[2],
    'countdown': data[3],
    'players': players,
    'powerUps': powerUps,
  };
}

Map<String, dynamic> _player(List p) {
  final state = (p[9] as num?)?.toInt() ?? 0;
  final flags = (p[18] as num?)?.toInt() ?? 1;
  return {
    'id': p[0],
    'name': p[1],
    'x': p[2],
    'y': p[3],
    'facing': p[4],
    'hp': p[5],
    'maxHp': p[6],
    'kills': p[7],
    'bladeId': p[8],
    'bladeState': _bladeStates[state.clamp(0, _bladeStates.length - 1)],
    'bladeAngle': p[10],
    'bladeSpin': p[11],
    'bladeX': p[12],
    'bladeY': p[13],
    'frozenAngle': p[14],
    'dmgTimer': p[15],
    'shieldTimer': p[16],
    'shieldHits': p[17],
    'alive': flags & 1 != 0,
    'inBush': flags & 2 != 0,
    'isHidden': flags & 4 != 0,
    'radius': p[19],
    'orbitRadius': p[20],
    'speed': p[21],
    'characterId': p.length > 22 ? p[22] : null,
    'isBot': false,
  };
}
