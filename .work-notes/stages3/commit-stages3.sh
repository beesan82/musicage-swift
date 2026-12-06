#!/bin/sh
# Commits the BRIEF3 fix (SongShift.swift only) as one local commit.
# The implementing session could not run git in this repository (the
# harness refused every git command), so it left this script instead.
# Run from anywhere inside the repo:
#
#   sh .work-notes/stages3/commit-stages3.sh
#
# It stages one file and creates one commit; nothing else in the working
# tree is touched, and nothing is pushed.
# This script has not been run (no git here): read its output.
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages3
FILE=Packages/MusicageCore/Sources/MusicageCore/Recognition/SongShift.swift

if ! git diff --cached --quiet; then
  echo "The index already has staged changes; stop." >&2
  exit 1
fi
if git diff --quiet -- "$FILE"; then
  echo "$FILE has no change to commit; stop." >&2
  exit 1
fi

# The change should be the guard only: look at it before it is committed.
git diff --stat -- "$FILE"

git add -- "$FILE"
git -c user.name="Muse (aibou)" -c user.email="hachibader@gmail.com" \
  commit -q -F "$STAGES/msg-1.txt"
git log --oneline -1
git status --short
