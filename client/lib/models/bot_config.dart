import 'dart:math' as math;

/// Bot difficulty for OFFLINE practice mode.
///
/// Online bots are tuned in server/src/shared/BotConfig.ts — that file is the
/// source of truth; mirror any change here so practice feels the same.
/// Ranges are (min, max): a fresh random value is picked in between each time.
class BotConfig {
  BotConfig._();

  // --- Body -------------------------------------------------------------------
  static const double maxHp = 105;
  static const double moveSpeed = 185;
  /// Bots' thrown blades fly at this fraction of the blade's own speed.
  static const double throwSpeedFactor = 0.82;

  // --- Seeing & thinking ------------------------------------------------------
  static const (double, double) thinkInterval = (0.35, 0.8);
  static const double bushSightRange = 110;
  static const double preferPlayersBias = 1.3;

  // --- Attacking --------------------------------------------------------------
  static const double throwRange = 310;
  static const (double, double) reactionTime = (0.35, 0.8);
  static const double aimError = 0.22;
  static const double throwAlignTolerance = 0.18;
  static const (double, double) throwCooldown = (0.4, 1.1);

  // --- Movement ---------------------------------------------------------------
  static const double retreatHpRatio = 0.4;
  static const double retreatDistance = 320;
  static const double chaseDistance = 230;
  static const double keepAwayDistance = 145;
  static const double strafeAmount = 1.3;

  static double randomIn((double, double) range, math.Random rnd) =>
      range.$1 + rnd.nextDouble() * (range.$2 - range.$1);
}
