#!/bin/sh
# Turns the BRIEF4 changes into three local commits, one per item.
# The implementing session could not run git in this repository (the
# harness refused every git command), so it left this script instead.
# Run from anywhere inside the repo:
#
#   sh .work-notes/stages4/commit-stages4.sh
#
# It stages only the files named below and creates commits; nothing else
# in the working tree is touched (an uncommitted SongShift.swift from
# BRIEF3 stays as it is), and nothing is pushed.
#   1 = the rule: ListenPresenceGate in MusicageCore and its tests
#   2 = the watch: the ear and the view use the rule; the prepare() race
#   3 = WATCH.md
# This script has not been run (no git here): read the output of each step.
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages4
NAME="Muse (aibou)"
EMAIL="hachibader@gmail.com"

if ! git diff --cached --quiet; then
  echo "The index already has staged changes; stop." >&2
  exit 1
fi

commit() {
  git -c user.name="$NAME" -c user.email="$EMAIL" commit -q -F "$1"
  git log --oneline -1
}

# 1. The rule and its tests.
git add -- \
  Packages/MusicageCore/Sources/MusicageCore/Recognition/ListenPresence.swift \
  Packages/MusicageCore/Tests/MusicageCoreTests/ListenPresenceTests.swift
commit "$STAGES/msg-1.txt"

# 2. The watch uses it.
git diff --stat -- Watch/WatchStandaloneEar.swift Watch/WatchContentView.swift
git add -- Watch/WatchStandaloneEar.swift Watch/WatchContentView.swift
commit "$STAGES/msg-2.txt"

# 3. The notes.
git add -- WATCH.md
commit "$STAGES/msg-3.txt"

git status --short
