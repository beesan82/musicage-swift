#!/usr/bin/env python3
"""Line-for-line model of SongShiftWatch.push (SongShift.swift) in the dB
domain, run against the nine SongShiftTests cases. Not a substitute for the
Swift tests: it checks the logic, not the compilation. guard=False is the
code before the fix."""
import math
import sys

REF, TAU, HOLD, BAL, LEV, MAXF = 20000, 4000, 6000, 6, 12, 100
FLOOR, CEIL = -72, -12
A = (-50, -55, -65, -50)
B = (-40, -57, -67, -50)
LOUD = (-34, -39, -49, -34)


class Watch:
    def __init__(self, guard):
        self.guard = guard
        self.reset()

    def reset(self):
        self.last = None
        self.ref = 0.0
        self.sum = [0.0] * 3
        self.recent = None
        self.held = 0.0

    def dev(self, v):
        if self.ref < REF:
            return False
        return (abs(v[0] - self.sum[0] / self.ref) >= BAL
                or abs(v[1] - self.sum[1] / self.ref) >= BAL
                or abs(v[2] - self.sum[2] / self.ref) >= LEV)

    def push(self, t, now):
        """now: None = silence, else [low - mid, high - mid, level]."""
        el = 0 if self.last is None else t - self.last
        dt = min(el, MAXF) if el > 0 else 0
        if math.isfinite(t):
            self.last = t
        if now is None:
            return False
        if self.recent is None:
            self.recent = list(now)
        else:
            a = 1 - math.exp(-dt / TAU)
            self.recent = [p + a * (n - p) for p, n in zip(self.recent, now)]
        if not self.dev(self.recent):
            self.held = 0
            if not (self.guard and self.dev(now)):
                self.sum = [x + n * dt for x, n in zip(self.sum, now)]
                self.ref += dt
            return False
        self.held += dt
        if self.held < HOLD:
            return False
        self.ref = 0.0
        self.sum = [0.0] * 3
        self.held = 0
        return True


def vec(snd):
    return None if snd is None else [snd[0] - snd[1], snd[2] - snd[1], snd[3]]


def play(w, snd, frm, dur):
    fired = []
    t = frm
    while t < frm + dur:
        if w.push(t, vec(snd)):
            fired.append(t)
        t += 20
    return fired


def run(guard):
    res = {}
    w = Watch(guard)
    res['steady'] = play(w, A, 0, 180000) == []

    w = Watch(guard)
    ok = play(w, A, 0, 30000) == []
    f = play(w, B, 30000, 60000)
    res['balance'] = ok and len(f) == 1 and HOLD <= f[0] - 30000 < 16000
    res['balance fired after ms'] = [x - 30000 for x in f]

    w = Watch(guard)
    play(w, A, 0, 30000)
    f = play(w, LOUD, 30000, 30000)
    res['level alone'] = len(f) == 1
    res['level fired after ms'] = [x - 30000 for x in f]

    w = Watch(guard)
    play(w, A, 0, 30000)
    res['not lasting'] = play(w, B, 30000, 3000) == [] and play(w, A, 33000, 60000) == []

    w = Watch(guard)
    play(w, A, 0, 5000)
    res['before reference'] = play(w, B, 5000, REF - 5000) == []

    w = Watch(guard)
    play(w, None, 0, 60000)
    play(w, A, 60000, 10000)
    ok = play(w, B, 70000, 9000) == []
    o = Watch(guard)
    play(o, A, 0, 30000)
    res['silence'] = ok and play(o, None, 30000, 30000) == [] and play(o, A, 60000, 30000) == []

    w = Watch(guard)
    play(w, A, 0, 30000)
    res['learns'] = (len(play(w, B, 30000, 20000)) == 1
                     and play(w, B, 50000, 120000) == []
                     and len(play(w, A, 170000, 30000)) == 1)

    w = Watch(guard)
    play(w, A, 0, 30000)
    w.reset()
    res['reset'] = play(w, B, 30000, 15000) == []

    w = Watch(guard)
    play(w, A, 0, 30000)
    # low = +inf -> ceiling, mid = -1 -> floor, high = NaN -> floor, energy = NaN -> floor
    broken = [CEIL - FLOOR, FLOOR - FLOOR, FLOOR]
    ok = not any(w.push(float('nan'), broken) for _ in range(2000))
    res['broken'] = ok and not w.push(900000, vec(B))
    return res


def main():
    bad = False
    for guard in (False, True):
        print('guard', guard)
        for k, v in run(guard).items():
            if isinstance(v, bool):
                print('  ', 'pass' if v else 'FAIL', k)
                bad |= guard and not v
            else:
                print('       ', k, v)
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
