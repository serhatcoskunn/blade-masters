"""Synthesises the blade sound effects into assets/audio/ (pure Python, no deps).

Run from the client folder:  python3 tool/gen_sfx.py

Design notes: everything is built from soft (pink/brown) noise shaped by
proper biquad filters and smooth envelopes, then gently saturated and
normalised with headroom. No tonal "beeps": those read as cheap synth.
"""
import math
import os
import random
import struct
import wave

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'audio')


# ---------------------------------------------------------------- utilities

def write(name, samples, peak_db=-3.0):
    # Fade the last 8 ms so nothing clicks, then normalise
    fade = int(SR * 0.008)
    for i in range(fade):
        samples[-1 - i] *= i / fade
    peak = max(1e-9, max(abs(s) for s in samples))
    k = (10 ** (peak_db / 20)) / peak
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b''.join(struct.pack('<h', int(max(-1.0, min(1.0, s * k)) * 32767)) for s in samples))


def pink(n, rnd):
    """Paul Kellet's pink-noise filter: soft, airy, not hissy."""
    b0 = b1 = b2 = b3 = b4 = b5 = b6 = 0.0
    out = []
    for _ in range(n):
        w = rnd.uniform(-1, 1)
        b0 = 0.99886 * b0 + w * 0.0555179
        b1 = 0.99332 * b1 + w * 0.0750759
        b2 = 0.96900 * b2 + w * 0.1538520
        b3 = 0.86650 * b3 + w * 0.3104856
        b4 = 0.55000 * b4 + w * 0.5329522
        b5 = -0.7616 * b5 - w * 0.0168980
        out.append((b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362) * 0.11)
        b6 = w * 0.115926
    return out


def white(n, rnd):
    return [rnd.uniform(-1, 1) for _ in range(n)]


class Biquad:
    """RBJ cookbook biquad whose cutoff can change every sample."""

    def __init__(self, kind, q=0.707):
        self.kind = kind
        self.q = q
        self.x1 = self.x2 = self.y1 = self.y2 = 0.0

    def run(self, x, freq):
        freq = max(20.0, min(freq, SR * 0.45))
        w0 = 2 * math.pi * freq / SR
        cw = math.cos(w0)
        alpha = math.sin(w0) / (2 * self.q)
        if self.kind == 'lp':
            b0 = b2 = (1 - cw) / 2
            b1 = 1 - cw
        elif self.kind == 'hp':
            b0 = b2 = (1 + cw) / 2
            b1 = -(1 + cw)
        else:  # band-pass, constant 0 dB peak
            b0 = alpha
            b1 = 0.0
            b2 = -alpha
        a0 = 1 + alpha
        a1 = -2 * cw
        a2 = 1 - alpha
        y = (b0 * x + b1 * self.x1 + b2 * self.x2 - a1 * self.y1 - a2 * self.y2) / a0
        self.x2, self.x1 = self.x1, x
        self.y2, self.y1 = self.y1, y
        return y


def filt(signal, kind, freq_fn, q=0.707):
    f = Biquad(kind, q)
    return [f.run(x, freq_fn(i / SR)) for i, x in enumerate(signal)]


def swell(t, dur, peak_at=0.4):
    """Smooth rise and fall (no hard edges) — the shape of a passing whoosh."""
    if t <= 0 or t >= dur:
        return 0.0
    p = peak_at * dur
    if t < p:
        return math.sin(0.5 * math.pi * t / p) ** 2
    return math.cos(0.5 * math.pi * (t - p) / (dur - p)) ** 2


def soft_clip(samples, drive=1.5):
    return [math.tanh(s * drive) for s in samples]


def mix(*tracks):
    n = max(len(t) for t in tracks)
    return [sum(t[i] for t in tracks if i < len(t)) for i in range(n)]


def silence(dur):
    return [0.0] * int(SR * dur)


# ---------------------------------------------------------------- sounds

def whoosh(rnd, dur, f_lo, f_hi, peak_at=0.38, q=0.9):
    """Air displaced by a fast blade: band-passed pink noise whose centre
    rises to f_hi at the loudest moment and falls again (doppler feel)."""
    n = int(SR * dur)
    src = pink(n, rnd)

    def centre(t):
        return f_lo + (f_hi - f_lo) * swell(t, dur, peak_at)

    body = filt(src, 'bp', centre, q)
    air = filt(white(n, rnd), 'bp', lambda t: centre(t) * 2.6, 1.4)
    return [(b + a * 0.12) * swell(i / SR, dur, peak_at) for i, (b, a) in enumerate(zip(body, air))]


def throw_straight(rnd):
    w = whoosh(rnd, 0.30, 380, 1900, peak_at=0.33)
    return soft_clip(w, 2.0)


def throw_boomerang(rnd):
    dur = 0.55
    w = whoosh(rnd, dur, 260, 1300, peak_at=0.28, q=1.1)
    out = []
    for i, s in enumerate(w):
        t = i / SR
        # The spinning arms chop the air: "vum-vum-vum", accelerating
        rate = 11 + 9 * t / dur
        chop = 0.45 + 0.55 * (0.5 + 0.5 * math.cos(2 * math.pi * rate * t)) ** 1.5
        out.append(s * chop)
    return soft_clip(out, 2.2)


def rattle(rnd, dur, start, count, spread, level):
    """Tiny metal-on-metal ticks: short high band-passed noise bursts."""
    n = int(SR * dur)
    out = [0.0] * n
    t = start
    for k in range(count):
        t += rnd.uniform(0.4, 1.6) * spread
        i0 = int(t * SR)
        if i0 >= n:
            break
        length = int(SR * rnd.uniform(0.004, 0.009))
        f = Biquad('bp', rnd.uniform(2.5, 4.5))
        fc = rnd.uniform(2800, 6200)
        amp = level * rnd.uniform(0.5, 1.0) * (1 - k / (count + 2))
        for j in range(min(length * 4, n - i0)):
            e = math.exp(-j / max(1, length))
            out[i0 + j] += f.run(rnd.uniform(-1, 1), fc) * e * amp
    return out


def throw_chain(rnd):
    dur = 0.42
    w = whoosh(rnd, 0.26, 600, 2600, peak_at=0.3)
    links = rattle(rnd, dur, 0.015, 16, 0.016, 2.2)
    return soft_clip(mix([s * 0.9 for s in w], links), 1.6)


def thump(dur, f_start, f_end, decay):
    out = []
    phase = 0.0
    for i in range(int(SR * dur)):
        t = i / SR
        f = f_end + (f_start - f_end) * math.exp(-t * 30)
        phase += 2 * math.pi * f / SR
        out.append(math.sin(phase) * math.exp(-t * decay))
    return out


def catch(rnd):
    """Soft 'tk' of the blade settling back into its slot."""
    dur = 0.09
    n = int(SR * dur)
    click = filt(white(n, rnd), 'bp', lambda t: 2400, 1.2)
    click = [c * math.exp(-i / (SR * 0.006)) for i, c in enumerate(click)]
    body = [s * 0.35 for s in thump(dur, 420, 260, 70)]
    return mix(click, body)


def catch_chain(rnd):
    """Chain piling up as it is reeled in, ending in a small clack."""
    dur = 0.2
    links = rattle(rnd, dur, 0.0, 7, 0.012, 1.0)
    end = silence(0.075) + catch(rnd)
    return mix(links, [s * 0.9 for s in end])


def hit(rnd):
    """Meaty impact: low body thump + short filtered crack + a quick slice."""
    dur = 0.24
    n = int(SR * dur)
    body = thump(dur, 170, 52, 16)
    crack_src = white(n, rnd)
    crack = filt(crack_src, 'lp', lambda t: 5200 * math.exp(-t * 25) + 400)
    crack = [c * math.exp(-i / (SR * 0.018)) for i, c in enumerate(crack)]
    slice_ = filt(white(n, rnd), 'bp', lambda t: 4500 - 2500 * min(1.0, t / 0.05), 1.3)
    slice_ = [s * swell(i / SR, 0.06, 0.15) for i, s in enumerate(slice_)]
    return soft_clip(mix([b * 1.0 for b in body], [c * 0.9 for c in crack], [s * 0.6 for s in slice_]), 1.8)


def bell(dur, freq, decay, partials=((1, 1.0), (2, 0.35), (3, 0.12), (4.2, 0.06))):
    """Rounded mallet/bell tone: a few partials, 4 ms attack, exp decay."""
    out = []
    attack = SR * 0.004
    for i in range(int(SR * dur)):
        t = i / SR
        env = min(1.0, i / attack) * math.exp(-t * decay)
        s = 0.0
        for mult, amp in partials:
            # Higher partials die faster, so the tone mellows as it rings
            s += amp * math.sin(2 * math.pi * freq * mult * t) * math.exp(-t * decay * (mult - 1) * 0.6)
        out.append(s * env)
    return out


def countdown_tick(rnd):
    """The '3', '2', '1' beat: a punchy mallet tone with a soft knock."""
    tone = bell(0.32, 784, 11)  # G5
    knock = catch(rnd)
    return soft_clip(mix(tone, [k * 0.5 for k in knock]), 1.3)


def countdown_go(rnd):
    """'SAVAŞ!': an octave-up major chord stab with a rising whoosh."""
    dur = 0.75
    chord = mix(bell(dur, 1568, 5),           # G6
                [s * 0.7 for s in bell(dur, 1976, 5)],   # B6
                [s * 0.6 for s in bell(dur, 2349, 5)],   # D7
                [s * 0.8 for s in bell(dur, 784, 4)])    # G5 body
    w = whoosh(rnd, 0.35, 500, 2600, peak_at=0.7)
    return soft_clip(mix(chord, [s * 0.6 for s in w], [s * 0.6 for s in thump(0.3, 160, 60, 14)]), 1.5)


def throw_slap(rnd):
    """Arm winding out: a fat low whoosh with a sleeve flapping in it."""
    dur = 0.32
    w = whoosh(rnd, dur, 220, 1100, peak_at=0.45, q=0.8)
    out = []
    for i, s in enumerate(w):
        t = i / SR
        flap = 0.7 + 0.3 * math.sin(2 * math.pi * 38 * t)
        out.append(s * flap)
    return soft_clip(out, 2.0)


def slap(rnd):
    """Open palm on a cheek: a very sharp broadband crack, a fleshy
    mid-range 'pap' under it and a short room ring."""
    dur = 0.34
    n = int(SR * dur)
    crack = filt(white(n, rnd), 'hp', lambda t: 1800)
    crack = [c * math.exp(-i / (SR * 0.0045)) for i, c in enumerate(crack)]
    flesh = filt(white(n, rnd), 'bp', lambda t: 1100 - 500 * min(1.0, t / 0.03), 1.6)
    flesh = [f * math.exp(-i / (SR * 0.016)) for i, f in enumerate(flesh)]
    body = thump(dur, 260, 120, 30)
    # Two quick reflections make it sound like it echoes off the arena
    room = [0.0] * n
    for delay, gain in ((0.031, 0.32), (0.067, 0.18)):
        d = int(SR * delay)
        for i in range(n - d):
            room[i + d] += (crack[i] * 0.8 + flesh[i]) * gain
    return soft_clip(mix([c * 1.3 for c in crack], [f * 1.2 for f in flesh], [b * 0.55 for b in body], room), 2.4)


if __name__ == '__main__':
    rnd = random.Random(11)
    write('throw_straight.wav', throw_straight(rnd), -4)
    write('throw_boomerang.wav', throw_boomerang(rnd), -4)
    write('throw_chain.wav', throw_chain(rnd), -4)
    write('catch.wav', catch(rnd), -10)
    write('catch_chain.wav', catch_chain(rnd), -8)
    write('hit.wav', hit(rnd), -2)
    write('countdown_tick.wav', countdown_tick(rnd), -4)
    write('countdown_go.wav', countdown_go(rnd), -3)
    write('throw_slap.wav', throw_slap(rnd), -4)
    write('slap.wav', slap(rnd), -1)
    print('written to', os.path.abspath(OUT))
