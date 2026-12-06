/**
 * How a thrown blade travels:
 * - straight:  flies straight, then comes back to its orbit slot
 * - boomerang: curves along an arc and can hit again on the way back
 * - chain:     fast, short throw on a chain that yanks a hit target closer
 */
export type BladeKind = 'straight' | 'boomerang' | 'chain';

/** Boomerang: total heading change over the outward flight (radians). */
export const BOOMERANG_TURN = Math.PI * 0.6;
/** Chain: speed the hit target is yanked towards the thrower (units/s). */
export const CHAIN_PULL_SPEED = 520;
/** Chain: how fast the chain reels back in, relative to its throw speed. */
export const CHAIN_REEL_MULT = 1.7;

export interface BladeSpec {
  id: string;
  kind: BladeKind;
  name: string;
  price: number;
  bladeColor: string;
  edgeColor: string;
  trailColor: string;
  damage: number;
  orbitSpeed: number; // radians per second
  throwSpeed: number; // units per second
  range: number;      // max throw travel distance
  speedMult: number;
  orbitRadius: number;
  rx: number;
  ry: number;
}

export const BLADE_CATALOG: BladeSpec[] = [
  {
    id: 'steel',
    kind: 'straight',
    name: 'Çelik Hançer',
    price: 0,
    bladeColor: '#e2e8f0',
    edgeColor: '#38bdf8',
    trailColor: 'rgba(56, 189, 248, 0.45)',
    damage: 38,
    orbitSpeed: 3.4,
    throwSpeed: 680,
    range: 290,
    speedMult: 1.0,
    orbitRadius: 48,
    rx: 48,
    ry: 48,
  },
  {
    id: 'crimson',
    kind: 'straight',
    name: 'Kızıl Hilal',
    price: 100,
    bladeColor: '#fca5a5',
    edgeColor: '#ef4444',
    trailColor: 'rgba(239, 68, 68, 0.48)',
    damage: 48,
    orbitSpeed: 3.4,
    throwSpeed: 680,
    range: 310,
    speedMult: 0.96,
    orbitRadius: 48,
    rx: 48,
    ry: 48,
  },
  {
    id: 'emerald',
    kind: 'straight',
    name: 'Zümrüt Orak',
    price: 180,
    bladeColor: '#86efac',
    edgeColor: '#22c55e',
    trailColor: 'rgba(34, 197, 94, 0.48)',
    damage: 44,
    orbitSpeed: 3.4,
    throwSpeed: 680,
    range: 355,
    speedMult: 1.12,
    orbitRadius: 48,
    rx: 48,
    ry: 48,
  },
  {
    id: 'lightning',
    kind: 'straight',
    name: 'Yıldırım Kılıcı',
    price: 260,
    bladeColor: '#fef08a',
    edgeColor: '#eab308',
    trailColor: 'rgba(250, 204, 21, 0.55)',
    damage: 58,
    orbitSpeed: 3.4,
    throwSpeed: 680,
    range: 340,
    speedMult: 1.24,
    orbitRadius: 48,
    rx: 48,
    ry: 48,
  },
  {
    id: 'boomerang',
    kind: 'boomerang',
    name: 'Kavisli Bumerang',
    price: 340,
    bladeColor: '#fed7aa',
    edgeColor: '#f97316',
    trailColor: 'rgba(249, 115, 22, 0.5)',
    damage: 34,
    orbitSpeed: 3.4,
    throwSpeed: 620,
    range: 330,
    speedMult: 1.0,
    orbitRadius: 48,
    rx: 48,
    ry: 48,
  },
  {
    id: 'chain',
    kind: 'chain',
    name: 'Zincirli Kama',
    price: 420,
    bladeColor: '#e9d5ff',
    edgeColor: '#a855f7',
    trailColor: 'rgba(168, 85, 247, 0.5)',
    damage: 46,
    orbitSpeed: 3.4,
    throwSpeed: 900,
    range: 260,
    speedMult: 1.0,
    orbitRadius: 48,
    rx: 48,
    ry: 48,
  },
];

export function getBladeSpec(id: string): BladeSpec {
  return BLADE_CATALOG.find((b) => b.id === id) || BLADE_CATALOG[0];
}
