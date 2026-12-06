import { monitorEventLoopDelay } from 'perf_hooks';

/**
 * Process-wide load counters, exposed on GET /metrics. Rates are computed
 * over a rolling WINDOW_S-second window so the numbers stay cheap to read.
 */
const WINDOW_S = 10;

const LOOP_RESOLUTION_MS = 10;
const loop = monitorEventLoopDelay({ resolution: LOOP_RESOLUTION_MS });
loop.enable();

let bytesOut = 0;
let msgsOut = 0;
let bytesIn = 0;
let msgsIn = 0;
let tickCount = 0;
let tickTotalMs = 0;
let tickMaxMs = 0;

let lastCpu = process.cpuUsage();
let lastAt = performance.now();

export interface WindowStats {
  outKBps: number;
  inKBps: number;
  msgsOutPerSec: number;
  msgsInPerSec: number;
  /** CPU used by this process, percent of ONE core (Node runs on one). */
  cpuPercentOfOneCore: number;
  tickAvgMs: number;
  tickMaxMs: number;
  ticksPerSec: number;
  eventLoopLagMs: { p50: number; p99: number; max: number };
}

let window: WindowStats = {
  outKBps: 0,
  inKBps: 0,
  msgsOutPerSec: 0,
  msgsInPerSec: 0,
  cpuPercentOfOneCore: 0,
  tickAvgMs: 0,
  tickMaxMs: 0,
  ticksPerSec: 0,
  eventLoopLagMs: { p50: 0, p99: 0, max: 0 },
};

export const metrics = {
  sent(bytes: number) {
    bytesOut += bytes;
    msgsOut++;
  },
  received(bytes: number) {
    bytesIn += bytes;
    msgsIn++;
  },
  tick(ms: number) {
    tickCount++;
    tickTotalMs += ms;
    if (ms > tickMaxMs) tickMaxMs = ms;
  },
  get window(): WindowStats {
    return window;
  },
};

const r1 = (v: number) => Math.round(v * 10) / 10;
// The histogram includes its own sampling interval; report only the delay beyond it
const ms = (ns: number) => r1(Math.max(0, ns / 1e6 - LOOP_RESOLUTION_MS));

setInterval(() => {
  const now = performance.now();
  const secs = Math.max(0.001, (now - lastAt) / 1000);
  const cpu = process.cpuUsage(lastCpu);
  window = {
    outKBps: r1(bytesOut / 1024 / secs),
    inKBps: r1(bytesIn / 1024 / secs),
    msgsOutPerSec: Math.round(msgsOut / secs),
    msgsInPerSec: Math.round(msgsIn / secs),
    cpuPercentOfOneCore: r1(((cpu.user + cpu.system) / 1000 / (secs * 1000)) * 100),
    tickAvgMs: tickCount ? Math.round((tickTotalMs / tickCount) * 100) / 100 : 0,
    tickMaxMs: Math.round(tickMaxMs * 100) / 100,
    ticksPerSec: Math.round(tickCount / secs),
    eventLoopLagMs: {
      p50: ms(loop.percentile(50)),
      p99: ms(loop.percentile(99)),
      max: ms(loop.max),
    },
  };
  bytesOut = msgsOut = bytesIn = msgsIn = 0;
  tickCount = 0;
  tickTotalMs = tickMaxMs = 0;
  lastCpu = process.cpuUsage();
  lastAt = now;
  loop.reset();
}, WINDOW_S * 1000).unref();
