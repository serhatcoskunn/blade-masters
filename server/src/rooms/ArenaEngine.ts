import {
  getBladeSpec,
  BLADE_CATALOG,
  BladeKind,
  CHAIN_PULL_SPEED,
  SLAP_PUSH_SPEED,
  isTethered,
  RETURN_MULT,
  flightSpinFor,
} from '../shared/BladeCatalog';
import { CHARACTER_IDS, DEFAULT_CHARACTER, validCharacter } from '../shared/CharacterCatalog';
import { BOT_CONFIG, randomIn } from '../shared/BotConfig';
import { metrics } from '../metrics';
import {
  getMapConfig,
  MapConfig,
  resolveWallCollisions,
  bladeHitsWall,
  isInsideBush,
  findSafeSpawn,
  findPowerUpSpot,
  startSpawns,
  WORLD_W,
  WORLD_H,
} from '../shared/MapConfigs';
import {
  HitEvent,
  KillEvent,
  PowerUpEvent,
  PowerUpType,
  StateSnapshot,
  PlayerNetData,
  PowerUpNetData,
} from '../shared/NetworkTypes';

// Bots look like regular players to everyone else
const BOT_NAMES = [
  'kral_06', 'xXGolgeXx', 'Mert34', 'ayse.k', 'NinjaTR', 'efe2011', 'Zehra_77', 'Baran.exe',
  'kurtadam', 'ShadowAli', 'Deniz_K', 'CanBey', 'BoraPro', 'elifcik', 'YusufTR', 'KaanX',
  'melis99', 'Emir_Gamer', 'Atlas35', 'tunahan', 'SelinG', 'Kuzey.07', 'BurakGG', 'nehir_s',
];

export const MAX_PLAYERS = 6;
/** How long a room waits for real people before bots start "joining". */
const BOT_FILL_DELAY = 5;
const BOT_JOIN_MIN = 0.9;
const BOT_JOIN_MAX = 2.6;
const COUNTDOWN_SECONDS = 3;
export const MATCH_DURATION = 180;
/** Seconds without taking damage before health starts coming back. */
const REGEN_DELAY = 3;
/** Fraction of max HP regained per second (x1.6 while standing still). */
const REGEN_RATE = 0.06;
const POWERUP_RESPAWN = 9;
/** Decay rate of a chain yank (per second); total pull ≈ speed / decay. */
const PULL_DECAY = 8;

export type MatchPhase = 'waiting' | 'countdown' | 'playing' | 'ended';

export interface ClientConnection {
  sessionId: string;
  send: (type: string, data: any) => void;
  sendRaw?: (payload: string) => void;
  isOpen: () => boolean;
  /**
   * Protocol version the client asked for. 2+ gets compact 'sync' snapshots
   * ('s', arrays instead of objects) at SNAPSHOT_HZ; older clients keep the
   * original object snapshots every tick.
   */
  protocol?: number;
}

/** How often compact (v2) snapshots go out; the simulation runs at TICK_HZ. */
export const TICK_HZ = 30;
export const SNAPSHOT_HZ = 20;

/** Set ALLOW_TUNE=1 to let clients retune their blade (local testing only). */
const ALLOW_TUNE = process.env.ALLOW_TUNE === '1';

const BLADE_STATE_CODE: Record<string, number> = { orbit: 0, out: 1, return: 2 };
const POWER_CODE: Record<string, number> = { DAMAGE: 0, HEAL: 1, SHIELD: 2 };

export class EnginePlayer {
  id: string = '';
  name: string = '';
  x: number = 0;
  y: number = 0;
  vx: number = 0;
  vy: number = 0;
  facing: number = 0;
  radius: number = 25;
  hp: number = 130;
  maxHp: number = 130;
  speed: number = 245;
  kills: number = 0;
  deaths: number = 0;
  isBot: boolean = false;
  bladeId: string = 'steel';
  /** Cosmetic look, see shared/CharacterCatalog.ts. */
  characterId: string = DEFAULT_CHARACTER;
  dmgTimer: number = 0;
  shieldHits: number = 0;
  shieldTimer: number = 0;
  isHidden: boolean = false;
  inBush: boolean = false;
  flash: number = 0;
  sinceDamage: number = 99;
  /** Velocity from being yanked by a chain blade; decays every tick. */
  pullVx: number = 0;
  pullVy: number = 0;
  /** Eliminated players stay out until the match ends (no respawn). */
  alive: boolean = true;
  /** 1 for the first player knocked out, 2 for the next, ... */
  elimOrder: number = 0;

  blade = {
    state: 'orbit' as 'orbit' | 'out' | 'return',
    kind: 'straight' as BladeKind,
    angle: 0,
    frozenAngle: 0,
    spin: 0,
    x: 0,
    y: 0,
    dirX: 1,
    dirY: 0,
    traveled: 0,
    orbitRadius: 48,
    orbitSpeed: 3.4,
    throwSpeed: 680,
    range: 290,
    damage: 38,
    speedMult: 1.0,
    bladeColor: '#e2e8f0',
    edgeColor: '#38bdf8',
    hitTargets: new Set<string>(),
  };

  inputDx: number = 0;
  inputDy: number = 0;
  aiTimer: number = 0.5;
  aiMoveX: number = 0;
  aiMoveY: number = 0;
  /** Seconds the current target has been in sight and range. */
  aiSeen: number = 0;
  /** Sight time needed before throwing (rolled from BOT_CONFIG.reactionTime). */
  aiReaction: number = 0;
  /** Aim mistake for the next throw (radians). */
  aiAimOffset: number = 0;
  /** Time left before the bot may throw again. */
  aiCooldown: number = 0;
}

export class EnginePowerUp {
  id: string = '';
  x: number = 0;
  y: number = 0;
  type: PowerUpType = 'DAMAGE';
  active: boolean = true;
  respawn: number = 0;
}

let roomCounter = 0;

/**
 * One match: waits for players, fills empty slots with bots over time,
 * counts down, plays for MATCH_DURATION and reports the standings.
 */
export class ArenaEngine {
  public readonly id = `room_${++roomCounter}`;
  public mapConfig: MapConfig;
  public phase: MatchPhase = 'waiting';
  public matchTime: number = MATCH_DURATION;
  public players = new Map<string, EnginePlayer>();
  public powerUps: EnginePowerUp[] = [];
  public clients = new Map<string, ClientConnection>();
  /** Called once the room has no humans left (or long after it ended). */
  public onEmpty?: () => void;
  private elimCounter = 0;

  private simTimer: ReturnType<typeof setInterval> | null = null;
  private nextBotIn = BOT_FILL_DELAY;
  private countdown = COUNTDOWN_SECONDS;
  private endedFor = 0;
  private lobbyBroadcastTimer = 0;
  private usedNames = new Set<string>();

  constructor(mapId: string = 'temple') {
    this.mapConfig = getMapConfig(mapId);
  }

  get humanCount(): number {
    let n = 0;
    this.players.forEach((p) => {
      if (!p.isBot) n++;
    });
    return n;
  }

  /** A waiting room still has a seat for a real player (bots give way). */
  get canAcceptHuman(): boolean {
    return this.phase === 'waiting' && this.humanCount < MAX_PLAYERS;
  }

  // ---------------------------------------------------------------------------
  // Clients
  // ---------------------------------------------------------------------------

  public registerClient(client: ClientConnection) {
    this.clients.set(client.sessionId, client);

    // A real person takes the seat of the most recently "joined" bot
    if (this.players.size >= MAX_PLAYERS) {
      const bots = Array.from(this.players.values()).filter((p) => p.isBot);
      const last = bots[bots.length - 1];
      if (last) {
        this.players.delete(last.id);
        this.usedNames.delete(last.name);
      }
    }

    const player = new EnginePlayer();
    player.id = client.sessionId;
    player.name = 'Oyuncu';
    this.applyBlade(player, 'steel');
    this.players.set(client.sessionId, player);

    client.send('init', {
      sessionId: client.sessionId,
      mapId: this.mapConfig.id,
      arenaSize: this.mapConfig.size,
      maxPlayers: MAX_PLAYERS,
    });

    if (!this.simTimer) this.startSimulation();
    this.broadcastLobby();
  }

  public removeClient(sessionId: string) {
    this.clients.delete(sessionId);
    const p = this.players.get(sessionId);
    this.players.delete(sessionId);
    if (p && this.phase === 'playing' && p.alive) {
      // Leaving mid-match counts as being knocked out
      this.eliminate(p);
      this.players.set(p.id, p);
    }
    if (this.clients.size === 0) {
      this.stopSimulation();
      this.onEmpty?.();
      return;
    }
    this.broadcastLobby();
  }

  public handleMessage(sessionId: string, type: string, data: any) {
    const player = this.players.get(sessionId);
    if (!player) return;

    if (type === 'move') {
      const dx = Number(data?.dx) || 0;
      const dy = Number(data?.dy) || 0;
      const mag = Math.hypot(dx, dy);
      player.inputDx = mag > 1 ? dx / mag : dx;
      player.inputDy = mag > 1 ? dy / mag : dy;
    } else if (type === 'throw') {
      if (this.phase !== 'playing') return;
      const a = Number(data?.angle);
      this.throwBlade(player, Number.isFinite(a) ? a : undefined);
    } else if (type === 'join') {
      if (typeof data?.name === 'string' && data.name.trim()) {
        player.name = data.name.trim().substring(0, 16);
      }
      if (typeof data?.bladeId === 'string') this.applyBlade(player, data.bladeId);
      if (data?.characterId !== undefined) player.characterId = validCharacter(data.characterId);
      this.broadcastLobby();
    } else if (type === 'tune') {
      // Clients could otherwise give themselves any range or speed
      if (ALLOW_TUNE && data) {
        if (data.orbitSpeed) player.blade.orbitSpeed = Number(data.orbitSpeed) || player.blade.orbitSpeed;
        if (data.throwSpeed) player.blade.throwSpeed = Number(data.throwSpeed) || player.blade.throwSpeed;
        if (data.range) player.blade.range = Number(data.range) || player.blade.range;
      }
    } else if (type === 'ping') {
      this.clients.get(sessionId)?.send('pong', { clientTime: data?.t || 0, serverTime: Date.now() });
    }
  }

  public broadcast(type: string, data: any) {
    if (this.clients.size === 0) return;
    const payload = JSON.stringify({ type, data });
    this.clients.forEach((c) => {
      if (!c.isOpen()) return;
      if (c.sendRaw) c.sendRaw(payload);
      else c.send(type, data);
    });
  }

  private broadcastLobby() {
    const names: string[] = [];
    this.players.forEach((p) => names.push(p.name));
    this.broadcast('lobby', {
      phase: this.phase,
      players: names,
      max: MAX_PLAYERS,
      countdown: Math.ceil(this.countdown),
    });
  }

  // ---------------------------------------------------------------------------
  // Setup helpers
  // ---------------------------------------------------------------------------

  private applyBlade(player: EnginePlayer, bladeId: string) {
    const spec = getBladeSpec(bladeId);
    player.bladeId = spec.id;
    const b = player.blade;
    b.kind = spec.kind;
    b.orbitRadius = spec.orbitRadius;
    b.orbitSpeed = spec.orbitSpeed;
    b.throwSpeed = spec.throwSpeed;
    b.range = spec.range;
    b.damage = spec.damage;
    b.speedMult = spec.speedMult;
    b.bladeColor = spec.bladeColor;
    b.edgeColor = spec.edgeColor;
  }

  private pickBotName(): string {
    const free = BOT_NAMES.filter((n) => !this.usedNames.has(n));
    const name = free.length
      ? free[Math.floor(Math.random() * free.length)]
      : `oyuncu${Math.floor(Math.random() * 900 + 100)}`;
    this.usedNames.add(name);
    return name;
  }

  private addBot(spawnNow = false) {
    const bot = new EnginePlayer();
    bot.id = `bot_${Math.random().toString(36).substring(2, 8)}`;
    bot.name = this.pickBotName();
    bot.isBot = true;
    bot.hp = bot.maxHp = BOT_CONFIG.maxHp;
    bot.speed = BOT_CONFIG.moveSpeed;
    bot.aiTimer = randomIn(BOT_CONFIG.thinkInterval);
    this.rollBotAim(bot);
    const blades = BLADE_CATALOG.map((b) => b.id);
    this.applyBlade(bot, blades[Math.floor(Math.random() * blades.length)]);
    bot.characterId = CHARACTER_IDS[Math.floor(Math.random() * CHARACTER_IDS.length)];
    this.players.set(bot.id, bot);
    if (spawnNow) this.respawnPlayer(bot);
  }

  private startMatch() {
    this.phase = 'countdown';
    this.countdown = COUNTDOWN_SECONDS;
    this.matchTime = MATCH_DURATION;

    this.elimCounter = 0;
    const spots = startSpawns(this.mapConfig).sort(() => Math.random() - 0.5);
    let i = 0;
    this.players.forEach((p) => {
      const s = spots[i++ % spots.length];
      p.x = s.x;
      p.y = s.y;
      p.facing = Math.atan2(WORLD_H / 2 - s.y, WORLD_W / 2 - s.x);
      p.hp = p.maxHp;
      p.kills = 0;
      p.deaths = 0;
      p.alive = true;
      p.elimOrder = 0;
      p.inputDx = p.inputDy = 0;
      p.blade.state = 'orbit';
      p.blade.angle = Math.random() * Math.PI * 2;
      p.blade.x = p.x + p.blade.orbitRadius * Math.cos(p.blade.angle);
      p.blade.y = p.y + p.blade.orbitRadius * Math.sin(p.blade.angle);
      resolveWallCollisions(p, this.mapConfig);
    });

    const types: PowerUpType[] = ['DAMAGE', 'HEAL', 'SHIELD'];
    this.powerUps = [];
    types.forEach((type, idx) => {
      const pow = new EnginePowerUp();
      pow.id = `pow_${idx + 1}`;
      pow.type = type;
      this.placePowerUp(pow);
      this.powerUps.push(pow);
    });

    this.broadcastLobby();
  }

  private placePowerUp(pow: EnginePowerUp) {
    const others = this.powerUps.filter((o) => o !== pow).map((o) => ({ x: o.x, y: o.y }));
    const people = Array.from(this.players.values()).map((p) => ({ x: p.x, y: p.y }));
    const spot = findPowerUpSpot(this.mapConfig, others, people);
    pow.x = spot.x;
    pow.y = spot.y;
  }

  private endMatch() {
    this.phase = 'ended';
    // Survivors first (most kills, then most health), then the knocked-out
    // players from the last one standing to the first one out.
    const results = Array.from(this.players.values())
      .sort((a, b) => {
        if (a.alive !== b.alive) return a.alive ? -1 : 1;
        if (a.alive) return b.kills - a.kills || b.hp - a.hp;
        return b.elimOrder - a.elimOrder;
      })
      .map((p) => ({ id: p.id, name: p.name, kills: p.kills, deaths: p.deaths, alive: p.alive }));
    this.broadcast('match_end', { results });
  }

  // ---------------------------------------------------------------------------
  // Simulation loop
  // ---------------------------------------------------------------------------

  private startSimulation() {
    let last = performance.now();
    this.simTimer = setInterval(() => {
      const now = performance.now();
      // Real elapsed time, so a late timer tick does not slow the game down
      const dt = Math.min(0.1, Math.max(0.001, (now - last) / 1000));
      last = now;
      this.tick(dt);
      metrics.tick(performance.now() - now);
    }, 1000 / TICK_HZ);
  }

  public stopSimulation() {
    if (this.simTimer) {
      clearInterval(this.simTimer);
      this.simTimer = null;
    }
  }

  private tick(dt: number) {
    switch (this.phase) {
      case 'waiting':
        this.tickWaiting(dt);
        break;
      case 'countdown':
        this.spinIdleBlades(dt);
        this.countdown -= dt;
        if (this.countdown <= 0) {
          this.phase = 'playing';
          this.broadcastLobby();
        } else {
          this.lobbyBroadcastTimer += dt;
          if (this.lobbyBroadcastTimer > 0.25) {
            this.lobbyBroadcastTimer = 0;
            this.broadcastLobby();
          }
        }
        this.broadcastStateSnapshot();
        break;
      case 'playing':
        this.update(dt);
        this.matchTime = Math.max(0, this.matchTime - dt);
        this.broadcastStateSnapshot();
        if (this.matchTime <= 0 || this.aliveCount <= 1) this.endMatch();
        break;
      case 'ended':
        this.endedFor += dt;
        if (this.endedFor > 30) {
          this.stopSimulation();
          this.onEmpty?.();
        }
        break;
    }
  }

  /** Before the fight starts the blades keep circling their owners. */
  private spinIdleBlades(dt: number) {
    for (const player of this.players.values()) {
      const bb = player.blade;
      if (bb.state !== 'orbit') continue;
      bb.angle = (bb.angle + bb.orbitSpeed * dt) % (Math.PI * 2);
      bb.spin = bb.angle;
      bb.x = player.x + bb.orbitRadius * Math.cos(bb.angle);
      bb.y = player.y + bb.orbitRadius * Math.sin(bb.angle);
    }
  }

  private tickWaiting(dt: number) {
    if (this.players.size >= MAX_PLAYERS) {
      this.startMatch();
      return;
    }
    this.nextBotIn -= dt;
    if (this.nextBotIn <= 0) {
      this.addBot();
      this.nextBotIn = BOT_JOIN_MIN + Math.random() * (BOT_JOIN_MAX - BOT_JOIN_MIN);
      this.broadcastLobby();
    }
    this.lobbyBroadcastTimer += dt;
    if (this.lobbyBroadcastTimer > 1) {
      this.lobbyBroadcastTimer = 0;
      this.broadcastLobby();
    }
  }

  private eliminate(player: EnginePlayer) {
    player.alive = false;
    player.hp = 0;
    player.deaths++;
    player.elimOrder = ++this.elimCounter;
    player.inputDx = player.inputDy = 0;
    player.vx = player.vy = 0;
    player.pullVx = player.pullVy = 0;
    player.dmgTimer = 0;
    player.shieldHits = 0;
    player.blade.state = 'orbit';
    player.blade.hitTargets.clear();
  }

  private get aliveCount(): number {
    let n = 0;
    this.players.forEach((p) => {
      if (p.alive) n++;
    });
    return n;
  }

  private respawnPlayer(player: EnginePlayer, killer?: EnginePlayer) {
    const avoid = killer ?? { x: WORLD_W / 2, y: WORLD_H / 2 };
    const sp = findSafeSpawn(avoid.x, avoid.y);
    player.x = sp.x;
    player.y = sp.y;
    player.hp = player.maxHp;
    player.dmgTimer = 0;
    player.shieldTimer = 0;
    player.shieldHits = player.isBot ? 0 : 1;
    player.sinceDamage = 99;
    player.inputDx = 0;
    player.inputDy = 0;
    player.pullVx = player.pullVy = 0;
    player.blade.state = 'orbit';
    player.blade.hitTargets.clear();
    resolveWallCollisions(player, this.mapConfig);
  }

  private throwBlade(player: EnginePlayer, clientAngle?: number) {
    const b = player.blade;
    if (b.state !== 'orbit') return;

    b.state = 'out';
    if (clientAngle !== undefined) {
      const twoPi = Math.PI * 2;
      b.angle = ((clientAngle % twoPi) + twoPi) % twoPi;
    }
    b.frozenAngle = b.angle;
    b.dirX = Math.cos(b.frozenAngle);
    b.dirY = Math.sin(b.frozenAngle);
    b.x = player.x + b.dirX * b.orbitRadius;
    b.y = player.y + b.dirY * b.orbitRadius;
    b.traveled = b.orbitRadius;
    b.spin = b.frozenAngle;
    b.hitTargets.clear();
  }

  private update(dt: number) {
    // 1. Power-ups: respawn at a fresh random open spot
    this.powerUps.forEach((pow) => {
      if (!pow.active) {
        pow.respawn -= dt;
        if (pow.respawn <= 0) {
          this.placePowerUp(pow);
          pow.active = true;
          this.broadcast('powerup_spawn', { id: pow.id, x: pow.x, y: pow.y, type: pow.type });
        }
        return;
      }

      this.players.forEach((player) => {
        if (!pow.active || !player.alive) return;
        const dx = player.x - pow.x;
        const dy = player.y - pow.y;
        const pickupR = player.radius + 20;
        if (dx * dx + dy * dy <= pickupR * pickupR) {
          pow.active = false;
          pow.respawn = POWERUP_RESPAWN;

          if (pow.type === 'DAMAGE') player.dmgTimer = 7.0;
          else if (pow.type === 'HEAL') player.hp = Math.min(player.maxHp, player.hp + 45);
          else if (pow.type === 'SHIELD') player.shieldHits = 1;

          this.broadcast('powerup', { playerId: player.id, type: pow.type, x: pow.x, y: pow.y } as PowerUpEvent);
        }
      });
    });

    // 2. Players & bots
    this.players.forEach((player) => {
      if (!player.alive) return;
      if (player.dmgTimer > 0) player.dmgTimer = Math.max(0, player.dmgTimer - dt);
      if (player.flash > 0) player.flash = Math.max(0, player.flash - dt);

      let mx = 0;
      let my = 0;
      if (player.isBot) {
        const target = this.findBotTarget(player);
        if (target) this.updateBotAI(player, target, dt);
        mx = player.aiMoveX;
        my = player.aiMoveY;
      } else {
        mx = player.inputDx;
        my = player.inputDy;
      }

      const len = Math.hypot(mx, my);
      if (len > 0.01) {
        const norm = len > 1 ? 1 / len : 1;
        player.vx = mx * norm * player.speed;
        player.vy = my * norm * player.speed;
        player.facing = Math.atan2(player.vy, player.vx);
      } else {
        player.vx = 0;
        player.vy = 0;
      }

      player.x += (player.vx + player.pullVx) * dt;
      player.y += (player.vy + player.pullVy) * dt;
      if (player.pullVx !== 0 || player.pullVy !== 0) {
        const decay = Math.exp(-PULL_DECAY * dt);
        player.pullVx *= decay;
        player.pullVy *= decay;
        if (Math.abs(player.pullVx) + Math.abs(player.pullVy) < 4) player.pullVx = player.pullVy = 0;
      }
      resolveWallCollisions(player, this.mapConfig);

      player.inBush = isInsideBush(player.x, player.y, this.mapConfig);
      player.isHidden = player.inBush && player.blade.state === 'orbit';

      // Health slowly comes back after a few seconds without damage
      player.sinceDamage += dt;
      if (player.sinceDamage >= REGEN_DELAY && player.hp < player.maxHp) {
        const still = len < 0.05 ? 1.6 : 1.0;
        player.hp = Math.min(player.maxHp, player.hp + player.maxHp * REGEN_RATE * still * dt);
      }

      this.updateBladePhysics(player, dt);
    });
  }

  private findBotTarget(bot: EnginePlayer): EnginePlayer | undefined {
    let best: EnginePlayer | undefined;
    let bestScore = Infinity;
    for (const p of this.players.values()) {
      if (p.id === bot.id || !p.alive) continue;
      const d = Math.hypot(p.x - bot.x, p.y - bot.y);
      const score = p.isBot ? d * BOT_CONFIG.preferPlayersBias : d;
      if (score < bestScore) {
        bestScore = score;
        best = p;
      }
    }
    return best;
  }

  /** Picks the reaction delay and aim mistake for the bot's next throw. */
  private rollBotAim(bot: EnginePlayer) {
    bot.aiReaction = randomIn(BOT_CONFIG.reactionTime);
    bot.aiAimOffset = (Math.random() * 2 - 1) * BOT_CONFIG.aimError;
  }

  private updateBotAI(bot: EnginePlayer, player: EnginePlayer, dt: number) {
    const cfg = BOT_CONFIG;
    bot.aiTimer -= dt;
    const distToTarget = Math.hypot(player.x - bot.x, player.y - bot.y);
    const canSeePlayer = !player.inBush || distToTarget < cfg.bushSightRange;
    const lowHp = bot.hp < bot.maxHp * cfg.retreatHpRatio;
    const targetX = canSeePlayer ? player.x : WORLD_W / 2;
    const targetY = canSeePlayer ? player.y : WORLD_H / 2;

    if (bot.aiTimer <= 0) {
      bot.aiTimer = randomIn(cfg.thinkInterval);
      const dx = targetX - bot.x;
      const dy = targetY - bot.y;
      const dist = Math.hypot(dx, dy) || 1;
      const strafe = (Math.random() - 0.5) * cfg.strafeAmount;
      const baseAngle = Math.atan2(dy, dx);

      if (lowHp && dist < cfg.retreatDistance) {
        // Back off to regenerate, like a person would
        bot.aiMoveX = -Math.cos(baseAngle + strafe * 0.5);
        bot.aiMoveY = -Math.sin(baseAngle + strafe * 0.5);
      } else if (dist > cfg.chaseDistance) {
        bot.aiMoveX = Math.cos(baseAngle + strafe * 0.4);
        bot.aiMoveY = Math.sin(baseAngle + strafe * 0.4);
      } else if (dist < cfg.keepAwayDistance) {
        bot.aiMoveX = -Math.cos(baseAngle) + Math.cos(baseAngle + Math.PI / 2) * strafe;
        bot.aiMoveY = -Math.sin(baseAngle) + Math.sin(baseAngle + Math.PI / 2) * strafe;
      } else {
        bot.aiMoveX = Math.cos(baseAngle + Math.PI / 2) * (strafe >= 0 ? 1 : -1);
        bot.aiMoveY = Math.sin(baseAngle + Math.PI / 2) * (strafe >= 0 ? 1 : -1);
      }
    }

    // Throwing: needs a moment to react, waits out a cooldown, and aims a bit off
    if (bot.blade.state !== 'orbit') return;
    if (bot.aiCooldown > 0) bot.aiCooldown -= dt;
    if (!canSeePlayer || distToTarget >= cfg.throwRange) {
      bot.aiSeen = 0;
      return;
    }
    bot.aiSeen += dt;
    if (bot.aiSeen < bot.aiReaction || bot.aiCooldown > 0) return;

    const desiredAngle = Math.atan2(player.y - bot.y, player.x - bot.x) + bot.aiAimOffset;
    const diff = Math.abs(Math.atan2(Math.sin(bot.blade.angle - desiredAngle), Math.cos(bot.blade.angle - desiredAngle)));
    if (diff < cfg.throwAlignTolerance) {
      this.throwBlade(bot);
      bot.aiCooldown = randomIn(cfg.throwCooldown);
      this.rollBotAim(bot);
    }
  }

  private updateBladePhysics(player: EnginePlayer, dt: number) {
    const bb = player.blade;
    const speed = bb.throwSpeed * bb.speedMult * (player.isBot ? BOT_CONFIG.throwSpeedFactor : 1);

    if (bb.state === 'orbit') {
      bb.angle = (bb.angle + bb.orbitSpeed * dt) % (Math.PI * 2);
      bb.spin = bb.angle;
      bb.x = player.x + bb.orbitRadius * Math.cos(bb.angle);
      bb.y = player.y + bb.orbitRadius * Math.sin(bb.angle);
    } else if (bb.state === 'out') {
      // Every blade flies straight; a chain blade points where it flies
      if (isTethered(bb.kind)) bb.spin = Math.atan2(bb.dirY, bb.dirX);
      else bb.spin += flightSpinFor(bb.kind) * dt;

      const step = speed * dt;
      bb.x += bb.dirX * step;
      bb.y += bb.dirY * step;
      bb.traveled += step;

      if (bladeHitsWall(bb.x, bb.y, this.mapConfig, 12) || bb.traveled >= bb.range) {
        this.startReturn(player);
        this.broadcast('hit', {
          x: bb.x,
          y: bb.y,
          damage: 0,
          targetId: 'wall',
          attackerId: player.id,
          color: '#cbd5e1',
        } as HitEvent);
        return;
      }

      this.checkBladeHits(player);
    } else if (bb.state === 'return') {
      bb.spin += flightSpinFor(bb.kind) * dt;
      const slotX = player.x + bb.orbitRadius * Math.cos(bb.frozenAngle);
      const slotY = player.y + bb.orbitRadius * Math.sin(bb.frozenAngle);
      const dx = slotX - bb.x;
      const dy = slotY - bb.y;
      const dist = Math.hypot(dx, dy);
      const returnStep = speed * RETURN_MULT * dt;

      if (dist <= returnStep + 10) {
        bb.x = slotX;
        bb.y = slotY;
        bb.angle = bb.frozenAngle;
        bb.state = 'orbit';
        bb.hitTargets.clear();
      } else {
        bb.x += (dx / dist) * returnStep;
        bb.y += (dy / dist) * returnStep;
        // The chain blade keeps its tip pointing away from the thrower
        if (isTethered(bb.kind)) bb.spin = Math.atan2(-dy, -dx);
        // A boomerang can cut someone again on its way back
        if (bb.kind === 'boomerang') this.checkBladeHits(player);
      }
    }
  }

  private startReturn(player: EnginePlayer) {
    const bb = player.blade;
    bb.state = 'return';
    // Boomerang gets a fresh hit list for the way back
    if (bb.kind === 'boomerang') bb.hitTargets.clear();
  }

  private checkBladeHits(player: EnginePlayer) {
    const bb = player.blade;
    for (const target of this.players.values()) {
      if (target.id === player.id || !target.alive || target.hp <= 0 || bb.hitTargets.has(target.id)) continue;
      if (bb.state === 'orbit') return;

      const dx = bb.x - target.x;
      const dy = bb.y - target.y;
      const hitR = target.radius + 18;
      if (dx * dx + dy * dy > hitR * hitR) continue;

      bb.hitTargets.add(target.id);
      target.flash = 0.16;
      target.sinceDamage = 0;

      if (isTethered(bb.kind)) {
        // Chain: yank the target towards the thrower. Slap: knock it away.
        // Either way the chain / arm then comes straight back.
        const px = player.x - target.x;
        const py = player.y - target.y;
        const pd = Math.hypot(px, py) || 1;
        const impulse = bb.kind === 'slap' ? -SLAP_PUSH_SPEED : CHAIN_PULL_SPEED;
        target.pullVx = (px / pd) * impulse;
        target.pullVy = (py / pd) * impulse;
        if (bb.state === 'out') bb.state = 'return';
      }

      if (target.shieldHits > 0) {
        target.shieldHits -= 1;
        this.broadcast('hit', {
          x: target.x,
          y: target.y,
          damage: 0,
          targetId: target.id,
          attackerId: player.id,
          color: '#38bdf8',
        } as HitEvent);
        if (isTethered(bb.kind)) return;
        continue;
      }

      const mult = player.dmgTimer > 0 ? 1.65 : 1.0;
      const damage = Math.round(bb.damage * mult);
      target.hp = Math.max(0, target.hp - damage);
      this.broadcast('hit', {
        x: target.x,
        y: target.y,
        damage,
        targetId: target.id,
        attackerId: player.id,
        color: bb.edgeColor,
      } as HitEvent);

      if (target.hp <= 0) {
        player.kills++;
        this.eliminate(target);
        this.broadcast('kill', {
          killerId: player.id,
          victimId: target.id,
          killerName: player.name,
          victimName: target.name,
          goldAwarded: 35,
        } as KillEvent);
      }
      // A chain blade or a slap hits only one target per throw
      if (isTethered(bb.kind)) return;
    }
  }

  private snapshotClock = 0;

  private broadcastStateSnapshot() {
    if (this.clients.size === 0) return;
    let legacy = false;
    let compact = false;
    this.clients.forEach((c) => {
      if ((c.protocol ?? 1) >= 2) compact = true;
      else legacy = true;
    });

    // Compact snapshots go out at SNAPSHOT_HZ, legacy ones every tick
    this.snapshotClock += SNAPSHOT_HZ / TICK_HZ;
    const compactDue = compact && this.snapshotClock >= 1;
    if (compactDue) this.snapshotClock -= 1;
    if (this.snapshotClock > 1) this.snapshotClock = 1;
    if (!legacy && !compactDue) return;

    const legacyPayload = legacy ? JSON.stringify({ type: 'sync', data: this.legacySnapshot() }) : '';
    const compactPayload = compactDue ? JSON.stringify({ type: 's', data: this.compactSnapshot() }) : '';
    this.clients.forEach((c) => {
      if (!c.isOpen()) return;
      const v2 = (c.protocol ?? 1) >= 2;
      if (v2 && !compactDue) return;
      const payload = v2 ? compactPayload : legacyPayload;
      if (c.sendRaw) c.sendRaw(payload);
      else c.send(v2 ? 's' : 'sync', JSON.parse(payload).data);
    });
  }

  /**
   * v2 snapshot: [t, matchTime, phase, countdown, players, powerUps]
   * player:  [id, name, x, y, facing, hp, maxHp, kills, bladeId, bladeState,
   *           bladeAngle, bladeSpin, bladeX, bladeY, frozenAngle, dmgTimer,
   *           shieldTimer, shieldHits, flags, radius, orbitRadius, speed,
   *           characterId]
   *          bladeState: 0 orbit, 1 out, 2 return
   *          flags: 1 alive, 2 inBush, 4 isHidden
   * powerUp: [id, x, y, type]  type: 0 DAMAGE, 1 HEAL, 2 SHIELD
   * Keep in sync with client/lib/network/compact_snapshot.dart.
   */
  private compactSnapshot(): unknown[] {
    const r0 = (v: number) => Math.round(v);
    const r1 = (v: number) => Math.round(v * 10) / 10;
    const r2 = (v: number) => Math.round(v * 100) / 100;
    const players: unknown[] = [];
    this.players.forEach((p) => {
      players.push([
        p.id,
        p.name,
        r1(p.x),
        r1(p.y),
        r2(p.facing),
        r1(p.hp),
        p.maxHp,
        p.kills,
        p.bladeId,
        BLADE_STATE_CODE[p.blade.state] ?? 0,
        r2(p.blade.angle),
        r2(p.blade.spin),
        r0(p.blade.x),
        r0(p.blade.y),
        r2(p.blade.frozenAngle),
        r1(p.dmgTimer),
        r1(p.shieldTimer),
        p.shieldHits,
        (p.alive ? 1 : 0) | (p.inBush ? 2 : 0) | (p.isHidden ? 4 : 0),
        p.radius,
        p.blade.orbitRadius,
        p.speed,
        p.characterId,
      ]);
    });
    const powerUps: unknown[] = [];
    this.powerUps.forEach((pow) => {
      if (pow.active) powerUps.push([pow.id, r0(pow.x), r0(pow.y), POWER_CODE[pow.type] ?? 0]);
    });
    return [Date.now(), Math.ceil(this.matchTime), this.phase, Math.ceil(this.countdown), players, powerUps];
  }

  private legacySnapshot() {
    const r1 = (v: number) => Math.round(v * 10) / 10;
    const r3 = (v: number) => Math.round(v * 1000) / 1000;
    const playersList: PlayerNetData[] = [];

    this.players.forEach((p) => {
      playersList.push({
        id: p.id,
        name: p.name,
        x: r1(p.x),
        y: r1(p.y),
        facing: r3(p.facing),
        radius: p.radius,
        hp: r1(p.hp),
        maxHp: p.maxHp,
        kills: p.kills,
        // Bots are presented as regular players
        isBot: false,
        alive: p.alive,
        bladeId: p.bladeId,
        characterId: p.characterId,
        bladeState: p.blade.state,
        bladeAngle: r3(p.blade.angle),
        bladeSpin: r3(p.blade.spin),
        bladeX: r1(p.blade.x),
        bladeY: r1(p.blade.y),
        frozenAngle: r3(p.blade.frozenAngle),
        dmgTimer: r1(p.dmgTimer),
        shieldTimer: r1(p.shieldTimer),
        shieldHits: p.shieldHits,
        orbitRadius: p.blade.orbitRadius,
        speed: p.speed,
        inBush: p.inBush,
        isHidden: p.isHidden,
      });
    });

    const powerUpsList: PowerUpNetData[] = [];
    this.powerUps.forEach((pow) => {
      if (!pow.active) return;
      powerUpsList.push({ id: pow.id, x: r1(pow.x), y: r1(pow.y), type: pow.type });
    });

    const snapshot: StateSnapshot & { phase: MatchPhase; countdown: number } = {
      t: Date.now(),
      players: playersList,
      powerUps: powerUpsList,
      matchTime: Math.ceil(this.matchTime),
      phase: this.phase,
      countdown: Math.ceil(this.countdown),
    };
    return snapshot;
  }
}
