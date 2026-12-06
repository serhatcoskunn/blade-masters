/**
 * Bot difficulty — the single place to tune how bots fight online.
 *
 * Offline practice mode runs its own copy of these values in
 * client/lib/models/bot_config.dart; keep the two in step.
 *
 * Ranges are [min, max]: a fresh random value is picked in between each time.
 */
export const BOT_CONFIG = {
  // --- Body ------------------------------------------------------------------
  /** Bot health (players have 130). */
  maxHp: 105,
  /** Movement speed in units/s (players have 245). */
  moveSpeed: 185,
  /** Bots' thrown blades fly at this fraction of the blade's own speed. */
  throwSpeedFactor: 0.82,

  // --- Seeing & thinking -----------------------------------------------------
  /** Seconds between movement decisions. Higher = clumsier, slower to react. */
  thinkInterval: [0.35, 0.8] as [number, number],
  /** A target hiding in a bush is only seen closer than this (units). */
  bushSightRange: 110,
  /** Bots prefer real players: a bot's distance is multiplied by this. */
  preferPlayersBias: 1.3,

  // --- Attacking -------------------------------------------------------------
  /** Only throws at targets closer than this (units). */
  throwRange: 310,
  /** Seconds a target must be in sight and range before the first throw. */
  reactionTime: [0.35, 0.8] as [number, number],
  /**
   * Aim mistake in radians, rolled anew for every throw (0 = perfect aim).
   * 0.2 rad ≈ 11°, roughly 50 units off at 250 units distance.
   */
  aimError: 0.22,
  /** How close the orbiting blade must line up with the aim before throwing (radians). */
  throwAlignTolerance: 0.18,
  /** Pause after the blade is back before the next throw (seconds). */
  throwCooldown: [0.4, 1.1] as [number, number],

  // --- Movement --------------------------------------------------------------
  /** Runs away to regenerate below this share of its health (0..1). */
  retreatHpRatio: 0.4,
  /** ...but only when the target is closer than this (units). */
  retreatDistance: 320,
  /** Walks towards the target when farther than this (units). */
  chaseDistance: 230,
  /** Backs off when the target is closer than this (units). */
  keepAwayDistance: 145,
  /** How much bots weave sideways while moving (0 = straight lines). */
  strafeAmount: 1.3,
};

export function randomIn([min, max]: [number, number]): number {
  return min + Math.random() * (max - min);
}
