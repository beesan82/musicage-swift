#!/usr/bin/env python3
"""BRIEF12: line-for-line model of SongFollower.push (SongFollow.swift, with
the patrol) and AutoRecognitionTrigger.pushReason (AutoRecognition.swift),
run against the behaviour cases of SongFollowTests and SongFollowPatrolTests
(SongFollowTests.swift; the constant and cue-sorting checks are left out). Not a substitute for the Swift tests: it checks the
logic and the expected values, not the compilation. There is no Swift
toolchain on the machine that wrote this.

Run: python3 .work-notes/stages12/simulate_patrol.py   (exit 0 = all pass)
"""
import math
import sys

SILENCE_REARM = 4_000
RETRY_DELAY = 5_000
GAP_MIN = 500
SETTLE = 20_000
BASE = 30_000
MAX = 480_000
PENDING = 30_000
PATROL = 45_000
STEP = 20
GUESSES = {"tail_gap", "gap", "shift", "outro_retry"}


class Trigger:
    def __init__(self, retry=None):
        self.retry = retry
        self.reset()

    def reset(self):
        self.prev_silence = True
        self.quiet_since = None
        self.armed = True
        self.prev_past_outro = False
        self.prev_recognizing = False
        self.last_attempt = None

    def push(self, now, silence, past_outro, has_result, recognizing, enabled):
        if silence:
            if self.quiet_since is None:
                self.quiet_since = now
            if now - self.quiet_since >= SILENCE_REARM:
                self.armed = True
        else:
            self.quiet_since = None
        if not has_result:
            self.armed = True
        if self.prev_recognizing and not recognizing:
            self.last_attempt = now
        self.prev_recognizing = recognizing
        sound_returned = self.armed and self.prev_silence and not silence
        outro_edge = past_outro and not self.prev_past_outro and not silence
        unconfirmed = (not has_result) or past_outro
        retry_due = False
        if self.retry is not None and unconfirmed and not silence:
            retry_due = True if self.last_attempt is None else now - self.last_attempt >= self.retry
        fire = enabled and not recognizing and (sound_returned or outro_edge or retry_due)
        if fire:
            self.armed = False
            self.quiet_since = None
            self.last_attempt = now
        self.prev_silence = silence
        self.prev_past_outro = past_outro
        if not fire:
            return None
        if sound_returned:
            return "soundReturned"
        if outro_edge:
            return "outro"
        return "unconfirmedRetry"


class Follower:
    def __init__(self, retry=None):
        self.sure = Trigger(retry)
        self.reset_own()

    def reset_own(self):
        self.track = None
        self.prev_past_outro = False
        self.prev_after_lyrics = False
        self.quiet_since = None
        self.seen_shift = 0
        self.pending = None
        self.tail_used = False
        self.interval = BASE
        self.next_guess = 0
        self.last_match = 0
        self.patrol = PATROL
        self.was_recognizing = False
        self.seen_answers = 0

    def reset(self):
        self.sure.reset()
        self.reset_own()

    def start_over(self, now):
        self.pending = None
        self.tail_used = False
        self.interval = BASE
        self.next_guess = now + SETTLE
        self.last_match = now
        self.patrol = PATROL

    def guess(self, cue, now):
        self.pending = None
        self.last_match = now
        self.next_guess = now + self.interval
        self.interval = min(self.interval * 2, MAX)
        return cue

    def push(self, i):
        now = i["now"]
        if i["trackId"] != self.track or (self.prev_after_lyrics and not i["afterLyrics"]):
            self.track = i["trackId"]
            self.start_over(now)
        self.prev_after_lyrics = i["afterLyrics"]
        has_result = self.track is not None
        outro_edge = i["pastOutro"] and not self.prev_past_outro
        self.prev_past_outro = i["pastOutro"]
        sure = self.sure.push(now, i["silence"], i["pastOutro"], has_result, i["recognizing"], i["enabled"])

        gap_ended = False
        if i["silence"]:
            if self.quiet_since is None:
                self.quiet_since = now
        elif self.quiet_since is not None:
            q = now - self.quiet_since
            gap_ended = GAP_MIN <= q < SILENCE_REARM
            self.quiet_since = None
        shifted = i["shiftCount"] > self.seen_shift
        self.seen_shift = i["shiftCount"]

        match_ended = self.was_recognizing and not i["recognizing"]
        if i["recognizing"] or match_ended:
            self.last_match = now
        if match_ended and i["enabled"] and has_result:
            self.patrol = PATROL if i["answers"] != self.seen_answers else min(self.patrol * 2, MAX)
        self.was_recognizing = i["recognizing"]
        self.seen_answers = i["answers"]

        if sure is not None:
            self.pending = None
            self.last_match = now
            self.next_guess = max(self.next_guess, now + SETTLE)
            if sure == "unconfirmedRetry":
                return "unconfirmedRetry"
            return "outro" if outro_edge else "soundReturned"
        if not i["enabled"] or not has_result or i["recognizing"]:
            self.pending = None
            return None
        if gap_ended:
            if i["afterLyrics"] and not self.tail_used:
                self.tail_used = True
                return self.guess("tailGap", now)
            self.pending = ("gap", now)
        elif shifted:
            self.pending = ("shift", now)
        if self.pending is not None and now - self.pending[1] > PENDING:
            self.pending = None
        if i["silence"]:
            return None
        if now >= self.next_guess:
            if self.pending is not None:
                return self.guess(self.pending[0], now)
            if i["pastOutro"]:
                return self.guess("outroRetry", now)
        if now - self.last_match >= self.patrol:
            self.pending = None
            self.last_match = now
            return "patrol"
        return None


def at(now, silence=False, pastOutro=False, afterLyrics=False, shiftCount=0,
       trackId="t1", answers=0, recognizing=False, enabled=True):
    return dict(now=now, silence=silence, pastOutro=pastOutro, afterLyrics=afterLyrics,
                shiftCount=shiftCount, trackId=trackId, answers=answers,
                recognizing=recognizing, enabled=enabled)


def drive(f, a, b, make=None):
    make = make or (lambda ms: at(ms))
    out, ms = [], a
    while ms < b:
        c = f.push(make(ms))
        if c is not None:
            out.append((ms, c))
        ms += STEP
    return out


def gap(f, a, quiet, make=None):
    make = make or (lambda ms, s: at(ms, silence=s))
    q = drive(f, a, a + quiet, lambda ms: make(ms, True))
    assert q == [], q
    return f.push(make(a + quiet, False))


def signs(fired):
    return [x for x in fired if x[1] != "patrol"]


def following(f=None):
    f = f or Follower()
    assert f.push(at(0, trackId=None)) == "soundReturned"
    assert f.push(at(STEP)) is None
    return f


SETTLED = STEP + SETTLE
CASES = []


def case(fn):
    CASES.append(fn)
    return fn


# ---- SongFollowTests (existing, with Expo's signs() where acc7be9 put it) ----

@case
def first_sound():
    f = Follower()
    assert f.push(at(0, silence=True, trackId=None)) is None
    assert f.push(at(20, trackId=None)) == "soundReturned"
    assert drive(f, 40, 600_000, lambda ms: at(ms, trackId=None)) == []


@case
def sound_returning():
    assert gap(following(), 40, SILENCE_REARM + 100) == "soundReturned"


@case
def outro_edge():
    f = following()
    assert f.push(at(40, pastOutro=True, afterLyrics=True)) == "outro"
    assert f.push(at(60, pastOutro=True, afterLyrics=True)) is None


@case
def disabled_or_busy():
    d = Follower()
    assert drive(d, 0, 5_000, lambda ms: at(ms, trackId=None, enabled=False)) == []
    b = following()
    assert drive(b, 40, 120_000, lambda ms: at(ms, pastOutro=True, afterLyrics=True,
                                               shiftCount=3, recognizing=True)) == []


@case
def gap_mid_song():
    f = following()
    assert drive(f, 40, 30_000) == []
    assert gap(f, 30_000, 1_000) == "gap"


@case
def rest_shorter():
    f = following()
    drive(f, 40, 30_000)
    assert gap(f, 30_000, GAP_MIN - STEP) is None
    assert signs(drive(f, 30_500, 90_000)) == []


@case
def no_song_sure_case():
    f = Follower()
    f.push(at(0, trackId=None))
    drive(f, 20, 30_000, lambda ms: at(ms, trackId=None))
    assert gap(f, 30_000, 1_000, lambda ms, s: at(ms, silence=s, trackId=None)) == "soundReturned"


@case
def gap_waits_settle():
    f = following()
    drive(f, 40, 5_000)
    assert gap(f, 5_000, 1_000) is None
    assert drive(f, 6_020, 40_000) == [(SETTLED, "gap")]


@case
def tail_gap():
    f = following()
    drive(f, 40, 25_000)
    assert gap(f, 25_000, 1_000) == "gap"
    drive(f, 26_020, 27_000, lambda ms: at(ms, afterLyrics=True))
    assert gap(f, 27_000, 800, lambda ms, s: at(ms, silence=s, afterLyrics=True)) == "tailGap"
    drive(f, 27_820, 29_000, lambda ms: at(ms, afterLyrics=True))
    assert gap(f, 29_000, 800, lambda ms, s: at(ms, silence=s, afterLyrics=True)) is None


@case
def shift_report():
    f = following()
    assert drive(f, 40, 40_000) == []
    assert f.push(at(40_000, shiftCount=1)) == "shift"
    assert signs(drive(f, 40_020, 200_000, lambda ms: at(ms, shiftCount=1))) == []


@case
def count_starting_over():
    f = following()
    drive(f, 40, 40_000)
    f.push(at(40_000, shiftCount=2))
    assert signs(drive(f, 40_020, 200_000, lambda ms: at(ms, shiftCount=0))) == []
    assert f.push(at(200_000, shiftCount=1)) == "shift"


@case
def outro_doubling():
    f = following()
    assert f.push(at(40, pastOutro=True, afterLyrics=True)) == "outro"
    fired = signs(drive(f, 60, 1_800_000, lambda ms: at(ms, pastOutro=True, afterLyrics=True)))
    assert all(c == "outroRetry" for _, c in fired), fired
    times = [ms for ms, _ in fired]
    assert times[0] == 40 + SETTLE, times
    assert [b - a for a, b in zip(times, times[1:])] == [30_000, 60_000, 120_000, 240_000, 480_000, 480_000]
    assert len([t for t in times if t < 600_000]) == 5


@case
def quiet_song():
    f = following()
    fired = drive(f, 40, 600_000, lambda ms: at(ms, silence=math.fmod(ms, 5_000) < 1_000))
    gaps = signs(fired)
    assert len(gaps) <= 5 and all(c == "gap" for _, c in gaps), gaps
    assert len(fired) <= 5 + math.ceil(600_000 / PATROL), fired


@case
def guess_waits_for_interval():
    f = following()
    drive(f, 40, 30_000)
    assert gap(f, 30_000, 1_000) == "gap"
    drive(f, 31_020, 40_000)
    assert gap(f, 40_000, 1_000) is None
    assert drive(f, 41_020, 70_000) == [(61_000, "gap")]


@case
def pending_forgotten():
    f = following()
    drive(f, 40, 30_000)
    gap(f, 30_000, 1_000)
    drive(f, 31_020, 61_000)
    f.push(at(61_000, shiftCount=1))
    drive(f, 61_020, 62_000, lambda ms: at(ms, shiftCount=1))
    assert gap(f, 62_000, 1_000, lambda ms, s: at(ms, silence=s, shiftCount=1)) is None
    assert signs(drive(f, 63_020, 300_000, lambda ms: at(ms, shiftCount=1))) == []


@case
def no_guess_in_silence():
    f = following()
    drive(f, 40, 30_000)
    gap(f, 30_000, 1_000)
    drive(f, 31_020, 50_000)
    assert f.push(at(50_000, shiftCount=1)) is None
    drive(f, 50_020, 60_000, lambda ms: at(ms, shiftCount=1))
    assert drive(f, 60_000, 63_000, lambda ms: at(ms, silence=True, shiftCount=1)) == []
    assert f.push(at(63_000, shiftCount=1)) == "gap"


@case
def new_song_starts_over():
    f = following()
    f.push(at(40, pastOutro=True, afterLyrics=True))
    drive(f, 60, 300_000, lambda ms: at(ms, pastOutro=True, afterLyrics=True))
    assert drive(f, 300_000, 300_000 + SETTLE, lambda ms: at(ms, trackId="t2")) == []
    fr = 300_000 + SETTLE
    assert f.push(at(fr, shiftCount=1, trackId="t2")) == "shift"
    drive(f, fr + STEP, fr + 10_000, lambda ms: at(ms, shiftCount=1, trackId="t2"))
    assert gap(f, fr + 10_000, 1_000, lambda ms, s: at(ms, silence=s, shiftCount=1, trackId="t2")) is None
    assert drive(f, fr + 11_020, fr + 60_000, lambda ms: at(ms, shiftCount=1, trackId="t2")) == [(fr + BASE, "gap")]


@case
def same_song_earlier_place():
    f = following()
    f.push(at(40, pastOutro=True, afterLyrics=True))
    drive(f, 60, 300_000, lambda ms: at(ms, pastOutro=True, afterLyrics=True))
    assert drive(f, 300_000, 300_000 + SETTLE) == []
    assert f.push(at(300_000 + SETTLE, shiftCount=1)) == "shift"


@case
def reset_forgets():
    f = following()
    drive(f, 40, 30_000)
    f.reset()
    assert f.push(at(30_000, silence=True, trackId=None)) is None
    assert f.push(at(30_020, trackId=None)) == "soundReturned"


@case
def retry_rule_unconfirmed():
    f = Follower(RETRY_DELAY)
    assert f.push(at(0, trackId=None)) == "soundReturned"
    assert drive(f, 20, 12_000, lambda ms: at(ms, trackId=None)) == [
        (RETRY_DELAY, "unconfirmedRetry"), (2 * RETRY_DELAY, "unconfirmedRetry")]


@case
def retry_rule_confirmed_guessed():
    f = Follower(RETRY_DELAY)
    assert f.push(at(0, trackId=None)) == "soundReturned"
    assert f.push(at(STEP)) is None
    assert drive(f, 40, 30_000) == []
    assert gap(f, 30_000, 1_000) == "gap"


# ---- SongFollowPatrolTests (new; acc7be9's cases plus two Swift ones) ----

MATCH = 4_000


def play(f, a, b, match_ms, outcome):
    fired, track, answers, match, ms = [], "t1", 0, None, a
    while ms < b:
        if match is not None and ms >= match[0]:
            if match[1] != "unanswered":
                answers += 1
            if match[1] not in ("unanswered", "same"):
                track = match[1]
            match = None
        c = f.push(at(ms, trackId=track, answers=answers, recognizing=match is not None))
        if c is not None:
            fired.append((ms, c))
            match = (ms + match_ms, outcome(ms))
        ms += STEP
    return fired, track


def waits(fired, match_ms):
    t = [ms for ms, _ in fired]
    return [b - (a + match_ms) for a, b in zip(t, t[1:])]


@case
def patrol_finds_change():
    f = following()
    fired, track = play(f, 40, 200_000, MATCH, lambda ms: "t2" if ms >= 100_000 else "same")
    assert fired and all(c == "patrol" for _, c in fired), fired
    assert track == "t2"
    found = next(ms for ms, _ in fired if ms >= 100_000)
    assert found - 100_000 <= PATROL + MATCH, found


@case
def patrol_first_after_confirmation():
    fired, _ = play(following(), 40, 60_000, MATCH, lambda ms: "same")
    assert fired == [(STEP + PATROL, "patrol")], fired


@case
def patrol_no_backoff_while_answered():
    fired, track = play(following(), 40, 600_000, MATCH, lambda ms: "same")
    assert track == "t1"
    t = [ms for ms, _ in fired]
    iv = [b - a for a, b in zip(t, t[1:])]
    assert iv and set(iv) == {MATCH + PATROL}, iv
    assert len(t) <= math.ceil(600_000 / PATROL)


@case
def patrol_doubles_unanswered():
    fired, _ = play(following(), 40, 1_800_000, 20_000, lambda ms: "unanswered")
    assert waits(fired, 20_000) == [PATROL * 2, PATROL * 4, PATROL * 8, MAX, MAX], waits(fired, 20_000)


@case
def patrol_answer_resets():
    n = [0]

    def outcome(ms):
        n[0] += 1
        return "unanswered" if n[0] == 1 else "same"
    fired, _ = play(following(), 40, 230_000, 20_000, outcome)
    assert waits(fired, 20_000) == [PATROL * 2, PATROL], waits(fired, 20_000)


@case
def patrol_pushed_back_by_other_match():
    f = following()
    assert drive(f, 40, 30_000) == []
    assert drive(f, 30_000, 34_000, lambda ms: at(ms, recognizing=True)) == []
    assert drive(f, 34_000, 34_000 + PATROL, lambda ms: at(ms, answers=1)) == []
    assert f.push(at(34_000 + PATROL, answers=1)) == "patrol"


@case
def patrol_not_silence_disabled_nosong():
    q = following()
    assert drive(q, 40, 45_000) == []
    assert drive(q, 45_000, 48_000, lambda ms: at(ms, silence=True)) == []
    d = following()
    assert drive(d, 40, 300_000, lambda ms: at(ms, enabled=False)) == []
    n = Follower()
    assert n.push(at(0, trackId=None)) == "soundReturned"
    assert drive(n, 20, 300_000, lambda ms: at(ms, trackId=None)) == []


@case
def patrol_not_while_matching():
    b = following()
    assert drive(b, 40, 120_000, lambda ms: at(ms, recognizing=True)) == []
    assert drive(b, 120_000, 120_000 + PATROL, lambda ms: at(ms, answers=1)) == []
    assert b.push(at(120_000 + PATROL, answers=1)) == "patrol"


@case
def patrol_sign_between():
    f = following()
    fired, _ = play(f, 40, 60_000, MATCH, lambda ms: "same")
    assert len(fired) == 1
    assert drive(f, 60_000, 60_020, lambda ms: at(ms, answers=1)) == []
    assert f.push(at(60_020, shiftCount=1, answers=1)) == "shift"


@case
def patrol_retry_rule_backoff():
    fired, _ = play(following(Follower(RETRY_DELAY)), 40, 1_800_000, 20_000, lambda ms: "unanswered")
    assert all(c == "patrol" for _, c in fired), fired
    assert waits(fired, 20_000) == [PATROL * 2, PATROL * 4, PATROL * 8, MAX, MAX], waits(fired, 20_000)


@case
def patrol_after_retry_rule_confirms():
    f = Follower(RETRY_DELAY)
    assert f.push(at(0, trackId=None)) == "soundReturned"
    assert drive(f, 20, RETRY_DELAY + STEP, lambda ms: at(ms, trackId=None)) == [(RETRY_DELAY, "unconfirmedRetry")]
    c = RETRY_DELAY + STEP
    assert drive(f, c, c + PATROL, lambda ms: at(ms, answers=1)) == []
    assert f.push(at(c + PATROL, answers=1)) == "patrol"


def main():
    failed = 0
    for fn in CASES:
        try:
            fn()
            print("ok   " + fn.__name__)
        except AssertionError as e:
            failed += 1
            print(f"FAIL {fn.__name__}: {e}")
    print(f"{len(CASES) - failed}/{len(CASES)} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
