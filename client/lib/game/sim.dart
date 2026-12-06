import 'dart:math' as math;

import '../models/blade_catalog.dart';
import '../models/bot_config.dart';
import '../models/game_models.dart';
import '../models/map_config.dart';

/// Movement and blade physics shared by the offline practice simulation and
/// the online client-side prediction of the local player. Mirrors the server.
class ArenaSim {
  static const double twoPi = math.pi * 2;

  /// Moves [ent] with input (mx, my), resolves walls and updates bush flags.
  /// Returns true if the entity is inside a bush and moving (rustle).
  static void movePlayer(PlayerStateModel ent, double mx, double my, double dt, MapConfigData map) {
    final len = hypot(mx, my);
    if (len > 0.01) {
      final norm = len > 1.0 ? 1.0 / len : 1.0;
      ent.vx = mx * norm * ent.speed;
      ent.vy = my * norm * ent.speed;
      ent.facing = math.atan2(ent.vy, ent.vx);
    } else {
      ent.vx = 0;
      ent.vy = 0;
    }

    final moved = resolveWallCollision(
      ent.x + (ent.vx + ent.pullVx) * dt,
      ent.y + (ent.vy + ent.pullVy) * dt,
      ent.radius,
      map,
    );
    if (ent.pullVx != 0 || ent.pullVy != 0) {
      final decay = math.exp(-kPullDecay * dt);
      ent.pullVx *= decay;
      ent.pullVy *= decay;
      if (ent.pullVx.abs() + ent.pullVy.abs() < 4) ent.pullVx = ent.pullVy = 0;
    }
    ent.x = moved.x;
    ent.y = moved.y;

    bool insideBush = false;
    for (final b in map.bushes) {
      final dx = ent.x - b.x;
      final dy = ent.y - b.y;
      final r = b.r * 0.85;
      if (dx * dx + dy * dy < r * r) {
        insideBush = true;
        if (len > 0.1) b.rustle = math.min(1.0, b.rustle + dt * 5.0);
      }
    }
    ent.inBush = insideBush;
    ent.isHidden = insideBush && ent.bladeState == BladeCombatState.orbit;
  }

  static void throwBlade(PlayerStateModel ent, [double? angle]) {
    if (ent.bladeState != BladeCombatState.orbit) return;
    if (angle != null) ent.bladeAngle = ((angle % twoPi) + twoPi) % twoPi;
    ent.bladeState = BladeCombatState.out;
    ent.frozenAngle = ent.bladeAngle;
    ent.bladeDirX = math.cos(ent.frozenAngle);
    ent.bladeDirY = math.sin(ent.frozenAngle);
    ent.bladeX = ent.x + ent.bladeDirX * ent.orbitRadius;
    ent.bladeY = ent.y + ent.bladeDirY * ent.orbitRadius;
    ent.bladeDist = ent.orbitRadius;
    ent.bladeSpin = ent.frozenAngle;
    ent.hitTargets.clear();
  }

  /// Advances the blade. Returns true on the frame it bounces off a wall or
  /// reaches max range (the moment it turns around).
  static bool stepBlade(PlayerStateModel ent, BladeSpec spec, double dt, MapConfigData map) {
    if (ent.bladeState == BladeCombatState.orbit) {
      ent.bladeAngle = (ent.bladeAngle + spec.orbitSpeed * dt) % twoPi;
      ent.bladeX = ent.x + math.cos(ent.bladeAngle) * ent.orbitRadius;
      ent.bladeY = ent.y + math.sin(ent.bladeAngle) * ent.orbitRadius;
      ent.bladeSpin = ent.bladeAngle;
      return false;
    }

    final speed = (ent.isBot ? BotConfig.throwSpeed : spec.throwSpeed) * spec.speedMult;
    switch (spec.kind) {
      case BladeKind.boomerang:
        ent.bladeSpin += 26.0 * dt;
      case BladeKind.chain:
        break; // oriented along its flight below
      case BladeKind.straight:
        ent.bladeSpin += 18.0 * dt;
    }

    if (ent.bladeState == BladeCombatState.out) {
      final step = speed * dt;
      if (spec.kind == BladeKind.boomerang) {
        // Heading bends at a constant rate so the throw draws an arc
        final turn = kBoomerangTurn * step / math.max(1.0, spec.range - ent.orbitRadius);
        final c = math.cos(turn);
        final s = math.sin(turn);
        final nx = ent.bladeDirX * c - ent.bladeDirY * s;
        ent.bladeDirY = ent.bladeDirX * s + ent.bladeDirY * c;
        ent.bladeDirX = nx;
      } else if (spec.kind == BladeKind.chain) {
        ent.bladeSpin = math.atan2(ent.bladeDirY, ent.bladeDirX);
      }
      ent.bladeX += ent.bladeDirX * step;
      ent.bladeY += ent.bladeDirY * step;
      ent.bladeDist += step;
      if (pointHitsWall(ent.bladeX, ent.bladeY, 12, map) || ent.bladeDist >= spec.range) {
        startReturn(ent, spec);
        return true;
      }
      return false;
    }

    // Returning to the frozen slot on the orbit
    final slotX = ent.x + math.cos(ent.frozenAngle) * ent.orbitRadius;
    final slotY = ent.y + math.sin(ent.frozenAngle) * ent.orbitRadius;
    final dx = slotX - ent.bladeX;
    final dy = slotY - ent.bladeY;
    final dist = hypot(dx, dy);
    final returnStep = speed * (spec.kind == BladeKind.chain ? kChainReelMult : 1.18) * dt;
    if (dist <= returnStep + 10) {
      ent.bladeState = BladeCombatState.orbit;
      ent.bladeAngle = ent.frozenAngle;
      ent.bladeX = slotX;
      ent.bladeY = slotY;
      ent.hitTargets.clear();
    } else {
      ent.bladeX += (dx / dist) * returnStep;
      ent.bladeY += (dy / dist) * returnStep;
      // The chain blade keeps its tip pointing away from the thrower
      if (spec.kind == BladeKind.chain) ent.bladeSpin = math.atan2(-dy, -dx);
    }
    return false;
  }

  static void startReturn(PlayerStateModel ent, BladeSpec spec) {
    ent.bladeState = BladeCombatState.returning;
    // Boomerang gets a fresh hit list for the way back
    if (spec.kind == BladeKind.boomerang) ent.hitTargets.clear();
  }

  /// True while the blade can still cut someone this frame.
  static bool bladeCanHit(PlayerStateModel ent, BladeSpec spec) =>
      ent.bladeState == BladeCombatState.out ||
      (ent.bladeState == BladeCombatState.returning && spec.kind == BladeKind.boomerang);

  /// Chain hook: yanks [target] towards [thrower].
  static void applyChainPull(PlayerStateModel target, double fromX, double fromY) {
    final px = fromX - target.x;
    final py = fromY - target.y;
    final pd = math.max(1.0, hypot(px, py));
    target.pullVx = px / pd * kChainPullSpeed;
    target.pullVy = py / pd * kChainPullSpeed;
  }
}
