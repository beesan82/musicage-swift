#!/bin/sh
# Turns the BRIEF13 change (Expo build 15b: da8a87c, b537212, 35e31dd,
# 2b9a2cb — patterns, the line cut-out, the nameplate's presence) into five
# local commits, one per item. The implementing sessions did not run git
# (git and scripts needed approval there), so this script was left instead.
# Run from anywhere inside the repo:
#
#   sh .work-notes/stages13/commit-stages13.sh
#
# Whole files only; nothing is patched. Nothing is pushed. .work-notes/ is
# left as it is (not staged here).
# Only the last commit is checked to build: the files of one item refer to
# those of another (PatternRegistry needs every pattern, the app needs all
# of Core), so the middle commits may not compile on their own. They are
# split for reading, not for bisecting.
# If stages12 (or earlier) has not been run yet, run it first.
# This script has not been run (no git here): read its output.
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages13
NAME="Muse (aibou)"
EMAIL="hachibader@gmail.com"
CORE=Packages/MusicageCore/Sources/MusicageCore
VIZ=$CORE/Visualizer
TESTS=Packages/MusicageCore/Tests/MusicageCoreTests

if ! git diff --cached --quiet; then
  echo "The index already has staged changes; stop." >&2
  exit 1
fi

commit() {
  msg="$1"
  shift
  git add -- "$@"
  if git diff --cached --quiet; then
    echo "Nothing to commit for $msg (already committed?); skipped." >&2
    return 0
  fi
  git diff --cached --stat
  git -c user.name="$NAME" -c user.email="$EMAIL" commit -q -F "$STAGES/$msg"
  git log --oneline -1
}

# 1. The rules: tatewaku in curtain's place (rules v3), decision 5, the
#    presence type, the visualizer's follow.
commit msg-1.txt \
  $VIZ/Discipline.swift \
  $VIZ/Patterns.swift \
  $VIZ/SelectPattern.swift \
  $VIZ/Follow.swift \
  $TESTS/VisualizerTests.swift \
  $TESTS/SelectPatternTests.swift \
  $TESTS/PatternStoreTests.swift \
  $TESTS/VizFollowTests.swift

# 2. The five patterns, the registry and the frame/drawing layer.
commit msg-2.txt \
  $VIZ/Patterns/Wave.swift \
  $VIZ/Patterns/Ripple.swift \
  $VIZ/Patterns/Ring.swift \
  $VIZ/Patterns/Tatewaku.swift \
  $VIZ/Patterns/Landscape.swift \
  $VIZ/PatternRegistry.swift \
  $VIZ/PatternScene.swift \
  $TESTS/WaveTests.swift \
  $TESTS/RippleTests.swift \
  $TESTS/RingTests.swift \
  $TESTS/TatewakuTests.swift \
  $TESTS/LandscapeTests.swift \
  $TESTS/PatternSceneTests.swift \
  $TESTS/DisciplinePresenceTests.swift

# 3. The nameplate's presence and bars-bold's finish.
commit msg-3.txt \
  $VIZ/BandMeter.swift \
  $CORE/Stage/Nameplate.swift \
  $TESTS/NameplateTests.swift \
  $TESTS/NameplateMeterTests.swift \
  $TESTS/PlatePresenceTests.swift \
  $TESTS/BarsBoldTests.swift

# 4. The line's cut-out (decision 6: E3 soft edge, M3 close then open).
commit msg-4.txt \
  $VIZ/Cutout.swift \
  $TESTS/CutoutTests.swift

# 5. The app: the stage draws the patterns, the cut-out and decision 5.
commit msg-5.txt \
  App/MusicageSpike/Stage/StageModel.swift \
  App/MusicageSpike/Stage/StageRenderer.swift \
  SPIKE.md

git status --short
