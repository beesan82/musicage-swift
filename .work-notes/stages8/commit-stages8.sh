#!/bin/sh
# Turns the BRIEF8 changes into four local commits, one per item. The
# implementing session could not run git in this repository (the harness
# asked for approval on every git command), so it left this script instead.
# Run from anywhere inside the repo:
#
#   sh .work-notes/stages8/commit-stages8.sh
#
# Nothing is pushed, and files outside the lists below are not touched.
# This script has not been run: read its output. The --stat lines show what
# goes into each commit.
#
# Order: if .work-notes/stages6/commit-stages6.sh or
# .work-notes/stages7/commit-stages7.sh have not been run yet, run them
# first. WATCH.md and WatchComplication/MusicageComplication.swift carry
# their changes too, and would otherwise land in the commits made here.
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages8
NAME="Muse (aibou)"
EMAIL="hachibader@gmail.com"

if ! git diff --cached --quiet; then
  echo "The index already has staged changes; stop." >&2
  exit 1
fi

commit_item() {
  msg="$1"
  shift
  git diff --stat -- "$@"
  git add -- "$@"
  if git diff --cached --quiet; then
    echo "Nothing to commit for $msg; skipped." >&2
    return 0
  fi
  git -c user.name="$NAME" -c user.email="$EMAIL" commit -q -F "$STAGES/$msg"
  git log --oneline -1
}

# 1. Plain lyrics are no longer dressed as followed lines (the cause of
#    "stuck on the first line"), plus the position small print.
commit_item msg-1.txt \
  Packages/MusicageCore/Sources/MusicageCore/Sync/LyricFollowSession.swift \
  Packages/MusicageCore/Sources/MusicageCore/Sync/LyricWindow.swift \
  Packages/MusicageCore/Tests/MusicageCoreTests/LyricFollowSessionTests.swift \
  Packages/MusicageCore/Tests/MusicageCoreTests/LyricWindowTests.swift \
  Watch/WatchStandaloneEar.swift \
  Watch/WatchContentView.swift

# 2. The lookup asks the search for timed lines when the exact match has
#    none.
commit_item msg-2.txt \
  Packages/MusicageCore/Sources/MusicageCore/Recognition/LrclibClient.swift \
  Packages/MusicageCore/Tests/MusicageCoreTests/RecognitionTests.swift

# 3. The complication's mark: meter bars instead of the letter M.
commit_item msg-3.txt \
  WatchComplication/MusicageComplication.swift

# 4. WATCH.md follows items 1 to 3.
commit_item msg-4.txt \
  WATCH.md

git status --short
