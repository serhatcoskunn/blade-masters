import 'package:flutter/material.dart';

/// How a thrown blade travels (mirrors server/src/shared/BladeCatalog.ts).
/// - straight:  flies straight, then comes back to its orbit slot
/// - boomerang: flies straight like the others but can hit again on the way back
/// - chain:     short throw on a chain that yanks a hit target closer
/// - shuriken:  ninja star, flies straight and whirls very fast
/// - slap:      Ottoman slap: the arm shoots out, the open hand smacks one
///              target and sends it flying backwards
enum BladeKind { straight, boomerang, chain, shuriken, slap }

/// Chain and slap stay attached to the thrower (chain links / a stretched
/// arm), point along their flight and hit only one target per throw.
bool isTethered(BladeKind kind) => kind == BladeKind.chain || kind == BladeKind.slap;

/// Chain: speed the hit target is yanked towards the thrower (units/s).
const double kChainPullSpeed = 520;

/// Slap: speed the hit target is knocked away from the thrower (units/s).
const double kSlapPushSpeed = 900;

/// Every blade, whatever its kind or range, takes the same time to fly out
/// and come back. Catalog throw speeds are set so that
/// (range - orbitRadius) / throwSpeed == this many seconds.
const double kThrowOutTime = 0.36;

/// Return speed relative to the throw speed.
const double kReturnMult = 1.18;

/// Spin rate (rad/s) of a thrown blade, by kind. A chain blade does not
/// spin: it points along its flight.
double flightSpinFor(BladeKind kind) => switch (kind) {
      BladeKind.boomerang => 26.0,
      BladeKind.shuriken => 34.0,
      BladeKind.chain => 0.0,
      BladeKind.slap => 0.0,
      BladeKind.straight => 18.0,
    };

/// Decay rate of a chain yank (per second).
const double kPullDecay = 8;

class BladeSpec {
  final String id;
  final BladeKind kind;
  final String name;
  /// Short line describing the blade's special move (shop card).
  final String? ability;
  final int price;
  final Color bladeColor;
  final Color edgeColor;
  final Color trailColor;
  double damage;
  double orbitSpeed;
  double throwSpeed;
  double range;
  double speedMult;
  double orbitRadius;

  BladeSpec({
    required this.id,
    this.kind = BladeKind.straight,
    required this.name,
    this.ability,
    required this.price,
    required this.bladeColor,
    required this.edgeColor,
    required this.trailColor,
    required this.damage,
    required this.orbitSpeed,
    required this.throwSpeed,
    required this.range,
    this.speedMult = 1.0,
    this.orbitRadius = 48.0,
  });

  // Backward compatibility getters
  Color get color => bladeColor;
  Color get glowColor => trailColor;
  double get rx => orbitRadius;
  double get ry => orbitRadius;
  set rx(double val) => orbitRadius = val;
  set ry(double val) => orbitRadius = val;

  BladeSpec copyWith({
    double? damage,
    double? orbitSpeed,
    double? throwSpeed,
    double? range,
    double? speedMult,
    double? orbitRadius,
    double? rx,
    double? ry,
  }) {
    return BladeSpec(
      id: id,
      kind: kind,
      name: name,
      ability: ability,
      price: price,
      bladeColor: bladeColor,
      edgeColor: edgeColor,
      trailColor: trailColor,
      damage: damage ?? this.damage,
      orbitSpeed: orbitSpeed ?? this.orbitSpeed,
      throwSpeed: throwSpeed ?? this.throwSpeed,
      range: range ?? this.range,
      speedMult: speedMult ?? this.speedMult,
      orbitRadius: orbitRadius ?? rx ?? this.orbitRadius,
    );
  }
}

final List<BladeSpec> kBladeCatalog = [
  BladeSpec(
    id: 'steel',
    name: 'Çelik Hançer',
    price: 0,
    damage: 38,
    range: 290,
    speedMult: 1.0,
    bladeColor: const Color(0xFFE2E8F0),
    edgeColor: const Color(0xFF38BDF8),
    trailColor: const Color(0x7338BDF8),
    orbitSpeed: 3.4,
    throwSpeed: 672,
    orbitRadius: 48,
  ),
  BladeSpec(
    id: 'crimson',
    name: 'Kızıl Hilal',
    price: 100,
    damage: 48,
    range: 310,
    speedMult: 1.0,
    bladeColor: const Color(0xFFFCA5A5),
    edgeColor: const Color(0xFFEF4444),
    trailColor: const Color(0x7AEF4444),
    orbitSpeed: 3.4,
    throwSpeed: 728,
    orbitRadius: 48,
  ),
  BladeSpec(
    id: 'emerald',
    name: 'Zümrüt Orak',
    price: 180,
    damage: 44,
    range: 355,
    speedMult: 1.0,
    bladeColor: const Color(0xFF86EFAC),
    edgeColor: const Color(0xFF22C55E),
    trailColor: const Color(0x7A22C55E),
    orbitSpeed: 3.4,
    throwSpeed: 853,
    orbitRadius: 48,
  ),
  BladeSpec(
    id: 'lightning',
    name: 'Yıldırım Kılıcı',
    price: 260,
    damage: 58,
    range: 340,
    speedMult: 1.0,
    bladeColor: const Color(0xFFFEF08A),
    edgeColor: const Color(0xFFEAB308),
    trailColor: const Color(0x8DFACC15),
    orbitSpeed: 3.4,
    throwSpeed: 811,
    orbitRadius: 48,
  ),
  BladeSpec(
    id: 'shuriken',
    kind: BladeKind.shuriken,
    name: 'Ninja Yıldızı',
    ability: 'En uzun menzil, durmadan döner',
    price: 300,
    damage: 40,
    range: 380,
    speedMult: 1.0,
    bladeColor: const Color(0xFFCBD5E1),
    edgeColor: const Color(0xFF14B8A6),
    trailColor: const Color(0x8014B8A6),
    orbitSpeed: 3.4,
    throwSpeed: 922,
    orbitRadius: 48,
  ),
  BladeSpec(
    id: 'boomerang',
    kind: BladeKind.boomerang,
    name: 'Kavisli Bumerang',
    ability: 'Dönüş yolunda da keser',
    price: 340,
    damage: 34,
    range: 330,
    speedMult: 1.0,
    bladeColor: const Color(0xFFFED7AA),
    edgeColor: const Color(0xFFF97316),
    trailColor: const Color(0x80F97316),
    orbitSpeed: 3.4,
    throwSpeed: 783,
    orbitRadius: 48,
  ),
  BladeSpec(
    id: 'chain',
    kind: BladeKind.chain,
    name: 'Zincirli Kama',
    ability: 'Vurduğunu kendine çeker',
    price: 420,
    damage: 46,
    range: 260,
    speedMult: 1.0,
    bladeColor: const Color(0xFFE9D5FF),
    edgeColor: const Color(0xFFA855F7),
    trailColor: const Color(0x80A855F7),
    orbitSpeed: 3.4,
    throwSpeed: 589,
    orbitRadius: 48,
  ),
  BladeSpec(
    id: 'ottoman_slap',
    kind: BladeKind.slap,
    name: 'Osmanlı Tokadı',
    ability: 'El uzanır, tokadı yiyen uçar',
    price: 500,
    damage: 52,
    range: 240,
    speedMult: 1.0,
    bladeColor: const Color(0xFFF5C9A0),
    edgeColor: const Color(0xFFDC2626),
    trailColor: const Color(0x80DC2626),
    orbitSpeed: 3.4,
    // (240 - 48) / kThrowOutTime
    throwSpeed: 533,
    orbitRadius: 48,
  ),
];

BladeSpec getBladeSpecById(String id) {
  return kBladeCatalog.firstWhere(
    (b) => b.id == id,
    orElse: () => kBladeCatalog[0],
  );
}
