/**
 * How a thrown blade travels:
 * - straight:  flies straight, then comes back to its orbit slot
 * - boomerang: flies straight like the others but can hit again on the way back
 * - chain:     short throw on a chain that yanks a hit target closer
 * - shuriken:  ninja star, flies straight and whirls very fast
 * - slap:      Ottoman slap: the arm shoots out and the open hand knocks one
 *              target flying backwards
 */
export type BladeKind = 'straight' | 'boomerang' | 'chain' | 'shuriken' | 'slap';
/** Chain: speed the hit target is yanked towards the thrower (units/s). */
export const CHAIN_PULL_SPEED = 520;
/** Slap: speed the hit target is knocked away from the thrower (units/s). */
export const SLAP_PUSH_SPEED = 900;
/**
 * Chain and slap stay attached to the thrower, point along their flight and
 * hit only one target per throw.
 */
export function isTethered(kind: BladeKind): boolean {
  return kind === 'chain' || kind === 'slap';
}
/**
 * Every blade, whatever its kind or range, takes the same time to fly out
 * and come back. Catalog throw speeds are set so that
 * (range - orbitRadius) / throwSpeed == this many seconds.
 */
export const THROW_OUT_TIME = 0.36;
/** Return speed relative to the throw speed. */
export const RETURN_MULT = 1.18;
/** Spin rate (rad/s) of a thrown blade; a chain blade points along its flight instead. */
export function flightSpinFor(kind: BladeKind): number {
  switch (kind) {
    case 'boomerang':
      return 26;
    case 'shuriken':
      return 34;
    case 'chain':
    case 'slap':
      return 0;
    default:
      return 18;
  }
}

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
    throwSpeed: 672,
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
    throwSpeed: 728,
    range: 310,
    speedMult: 1.0,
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
    throwSpeed: 853,
    range: 355,
    speedMult: 1.0,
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
    throwSpeed: 811,
    range: 340,
    speedMult: 1.0,
    orbitRadius: 48,
    rx: 48,
    ry: 48,
  },
  {
    id: 'shuriken',
    kind: 'shuriken',
    name: 'Ninja Yıldızı',
    price: 300,
    bladeColor: '#cbd5e1',
    edgeColor: '#14b8a6',
    trailColor: 'rgba(20, 184, 166, 0.5)',
    damage: 40,
    orbitSpeed: 3.4,
    throwSpeed: 922,
    range: 380,
    speedMult: 1.0,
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
    throwSpeed: 783,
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
    throwSpeed: 589,
    range: 260,
    speedMult: 1.0,
    orbitRadius: 48,
    rx: 48,
    ry: 48,
  },
  {
    id: 'ottoman_slap',
    kind: 'slap',
    name: 'Osmanlı Tokadı',
    price: 500,
    bladeColor: '#f5c9a0',
    edgeColor: '#dc2626',
    trailColor: 'rgba(220, 38, 38, 0.5)',
    damage: 52,
    orbitSpeed: 3.4,
    throwSpeed: 533,
    range: 240,
    speedMult: 1.0,
    orbitRadius: 48,
    rx: 48,
    ry: 48,
  },
];

export function getBladeSpec(id: string): BladeSpec {
  return BLADE_CATALOG.find((b) => b.id === id) || BLADE_CATALOG[0];
}
