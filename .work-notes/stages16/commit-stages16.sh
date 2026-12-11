#!/bin/sh
# Turns the BRIEF16 change (the watch's listening meter, and the watch ear
# moved from SHManagedSession to the phone's EarListener) into three local
# commits. The implementing session did not run git (asked not to, and git
# needs approval on this VM), so this script was left instead. Run from
# anywhere inside the repo:
#
#   sh .work-notes/stages16/commit-stages16.sh
#
# Whole files only; nothing is patched. Nothing is pushed. .work-notes/ is
# left as it is (not staged here). Only the last commit is checked to
# build: the watch app needs the Core API of commit 1 and the watchOS
# MusicageEar of commit 2. Commit 3 is the one to revert if the new ear
# misbehaves on the device (commits 1 and 2 change nothing the phone runs:
# startMatching keeps its behaviour, the new path is watch-only).
# Run the stages15 script (commit-stages15.sh) first if it has not been run.
# This script has not been run (no git here): read its output.
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages16
NAME="Muse (aibou)"
EMAIL="hachibader@gmail.com"
CORE=Packages/MusicageCore/Sources/MusicageCore
TESTS=Packages/MusicageCore/Tests/MusicageCoreTests
EAR=Packages/MusicageEar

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

# 1. Core: the watch's listening meter (pure), with tests.
commit msg-1.txt \
  $CORE/Visualizer/WatchMeter.swift \
  $CORE/Recognition/AutoRecognition.swift \
  $TESTS/WatchMeterTests.swift

# 2. MusicageEar on watchOS, and continuous matching for the watch.
commit msg-2.txt \
  $EAR/Package.swift \
  $EAR/Sources/MusicageEar/EarListener.swift \
  $EAR/Sources/MusicageEar/EarMatcher.swift

# 3. Watch: the ear on EarListener, the meter on the listening face.
commit msg-3.txt \
  Watch/WatchStandaloneEar.swift \
  Watch/WatchContentView.swift \
  project.yml \
  WATCH.md

git status --short
