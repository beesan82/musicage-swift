#!/bin/sh
# Turns the BRIEF12 change (the 45 s follow patrol from Expo acc7be9)
# into one local commit. The implementing session did not run git (asked
# not to), so it left this script instead. Run from anywhere inside the
# repo:
#
#   sh .work-notes/stages12/commit-stages12.sh
#
# One commit of whole files; nothing is patched. Nothing is pushed.
# .work-notes/ is left as it is (not staged here).
# Before it (optional): python3 .work-notes/stages12/simulate_patrol.py
# should end with "N/N passed" (it was not run by the implementing
# session: running scripts was blocked there).
# If earlier stage scripts (stages11 and before) have not been run yet,
# run them first, so that their changes do not ride along in this commit.
# This script has not been run (no git here): read its output.
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages12
NAME="Muse (aibou)"
EMAIL="hachibader@gmail.com"

if ! git diff --cached --quiet; then
  echo "The index already has staged changes; stop." >&2
  exit 1
fi

git add -- \
  Packages/MusicageCore/Sources/MusicageCore/Recognition/SongFollow.swift \
  Packages/MusicageCore/Sources/MusicageCore/Recognition/RecognitionController.swift \
  Packages/MusicageCore/Tests/MusicageCoreTests/SongFollowTests.swift \
  Packages/MusicageCore/Tests/MusicageCoreTests/RecognitionTests.swift \
  App/MusicageSpike/Stage/StageModel.swift \
  SPIKE.md

if git diff --cached --quiet; then
  echo "Nothing to commit (already committed?); skipped." >&2
  exit 0
fi
git diff --cached --stat
git -c user.name="$NAME" -c user.email="$EMAIL" commit -q -F "$STAGES/msg-1.txt"
git log --oneline -1
git status --short
