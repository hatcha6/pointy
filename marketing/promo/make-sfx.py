"""
Synthesises the sound effects for the «دفتر كروت» ad films into
public/cards/sfx/. Every sound is generated here from sine waves and noise, so
there is no licence to track. Run: python3 make-sfx.py (needs numpy).
"""
import os
import wave

import numpy as np

SR = 48000
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'public', 'cards', 'sfx')
rng = np.random.default_rng(7)


def t(sec):
    return np.arange(int(SR * sec)) / SR


def env(n, a=0.005, r=0.05):
    """Linear attack, exponential-ish release, so nothing clicks."""
    e = np.ones(n)
    ai, ri = int(SR * a), int(SR * r)
    if ai:
        e[:ai] = np.linspace(0, 1, ai)
    if ri:
        e[-ri:] *= np.linspace(1, 0, ri) ** 2
    return e


def tone(freqs, sec, a=0.005, r=0.05, decay=0.0):
    x = t(sec)
    s = sum(np.sin(2 * np.pi * f * x) for f in freqs) / len(freqs)
    if decay:
        s *= np.exp(-x * decay)
    return s * env(len(x), a, r)


def lowpass(x, k):
    """Cheap one-pole low-pass; k in (0, 1], smaller = darker."""
    y = np.empty_like(x)
    acc = 0.0
    for i, v in enumerate(x):
        acc += k * (v - acc)
        y[i] = acc
    return y


def silence(sec):
    return np.zeros(int(SR * sec))


def save(name, x, gain=0.8):
    x = x / (np.max(np.abs(x)) + 1e-9) * gain
    st = np.stack([x, x], axis=1)
    data = (st * 32767).astype('<i2').tobytes()
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data)
    print('✓', name)


def whoosh(sec=0.5, up=True):
    n = int(SR * sec)
    noise = rng.standard_normal(n)
    # Sweep a low-pass cutoff to make the air move past.
    ks = np.linspace(0.02, 0.35, n) if up else np.linspace(0.35, 0.02, n)
    y = np.empty(n)
    acc = 0.0
    for i in range(n):
        acc += ks[i] * (noise[i] - acc)
        y[i] = acc
    shape = np.sin(np.linspace(0, np.pi, n)) ** 1.6
    return y * shape


os.makedirs(OUT, exist_ok=True)

# Ringback: one ring of two close tones, the sound of a call going out.
ring = np.concatenate([tone([400, 450], 0.9, 0.02, 0.08) * (0.75 + 0.25 * np.sin(2 * np.pi * 25 * t(0.9))), silence(0.15)])
save('ring', ring, 0.5)

# Call failed: the three rising "number can't be reached" tones, then a glitch burst.
sit = np.concatenate([tone([913.8], 0.16, 0.003, 0.02), tone([1370.6], 0.16, 0.003, 0.02), tone([1776.7], 0.26, 0.003, 0.06)])
glitch_n = int(SR * 0.22)
crush = np.round(rng.standard_normal(glitch_n) * 3) / 3
crush = np.repeat(crush[::40], 40)[:glitch_n] * np.exp(-np.linspace(0, 6, glitch_n))
fail = np.zeros(max(len(sit), glitch_n))
fail[:glitch_n] += crush * 0.6
fail[: len(sit)] += sit * 0.7
save('fail', fail, 0.6)

# Whip: the phone spinning between scenes.
save('whoosh', whoosh(0.5), 0.75)

# Tap: a soft glassy tick.
click = rng.standard_normal(int(SR * 0.004)) * np.linspace(1, 0, int(SR * 0.004))
tick = np.concatenate([click, np.zeros(int(SR * 0.04))])
tick[: int(SR * 0.044)] += tone([2400], 0.044, 0.001, 0.03, decay=90) * 0.5
save('tap', tick, 0.45)

# Payment confirmed / purchase done: two bright notes.
chime = np.concatenate([tone([1318.5, 2637], 0.12, 0.003, 0.05, decay=10), tone([1975.5, 3951], 0.45, 0.003, 0.3, decay=6)])
save('success', chime, 0.55)

# Card flip: short airy swish.
save('flip', whoosh(0.22, up=False), 0.5)

# Credit lands: a coin-like sparkle.
coin = tone([988, 1976], 0.08, 0.002, 0.03, decay=20)
coin = np.concatenate([coin, tone([1319, 2638, 3957], 0.5, 0.002, 0.35, decay=7)])
save('credit', coin, 0.5)

# Dialling the code: fast DTMF keypresses.
DTMF = {'1': (697, 1209), '2': (697, 1336), '3': (697, 1477), '4': (770, 1209), '5': (770, 1336),
        '6': (770, 1477), '7': (852, 1209), '8': (852, 1336), '9': (852, 1477), '0': (941, 1336)}
digits = '1204827193055612208'
dial = np.concatenate([np.concatenate([tone(DTMF[d], 0.045, 0.002, 0.01), silence(0.012)]) for d in digits])
save('dial', dial, 0.35)

# Call connects: a warm rising pair.
save('connect', np.concatenate([tone([523.3, 1046.5], 0.1, 0.004, 0.03), tone([784, 1568], 0.35, 0.004, 0.25, decay=5)]), 0.5)

# Message arrives: a soft "pop".
x = t(0.12)
pop = np.sin(2 * np.pi * (600 + 900 * np.exp(-x * 40)) * x) * np.exp(-x * 30)
save('message', pop, 0.5)

# End card: a low swell under the logo.
x = t(1.4)
swell = (np.sin(2 * np.pi * 110 * x) + 0.5 * np.sin(2 * np.pi * 165 * x)) * np.sin(np.linspace(0, np.pi, len(x))) ** 2
swell += lowpass(rng.standard_normal(len(x)), 0.02) * 0.6 * np.sin(np.linspace(0, np.pi, len(x)))
save('swell', swell, 0.5)
