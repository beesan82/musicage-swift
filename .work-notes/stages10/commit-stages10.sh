#!/bin/sh
# Turns the BRIEF10 changes (the complication shows the title and the
# current lyric line) into five local commits, one per item. The
# implementing session could not run git in this repository (the harness
# refused every git command), so it left this script instead. Run from
# anywhere inside the repo:
#
#   sh .work-notes/stages10/commit-stages10.sh
#
# Every changed file belongs to exactly one commit, so each commit is a
# plain `git add` of whole files; nothing is patched. Order matters for
# the build: project.yml (commit 2) gives the complication its
# MusicageCore dependency before the complication's code (commit 4)
# imports it.
# Nothing is pushed. .work-notes/ is left as it is (not staged here).
# This script has not been run (no git here): read its output.
# If earlier stage scripts (stages8, stages9) have not been run yet, run
# them first, so that their changes do not ride along in these commits.
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages10
NAME="Muse (aibou)"
EMAIL="hachibader@gmail.com"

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

# 1. The shared snapshot, its store and the timeline rules (MusicageCore).
commit msg-1.txt \
  Packages/MusicageCore/Sources/MusicageCore/Sync/ComplicationSnapshot.swift \
  Packages/MusicageCore/Tests/MusicageCoreTests/ComplicationSnapshotTests.swift

# 2. App Group entitlements and project.yml.
commit msg-2.txt \
  project.yml \
  codemagic.yaml \
  Watch/MusicageWatch.entitlements \
  WatchComplication/MusicageComplication.entitlements

# 3. The watch app writes the snapshot and reloads the timelines.
commit msg-3.txt \
  Watch/WatchStandaloneEar.swift

# 4. The complication shows the title and the current line.
commit msg-4.txt \
  WatchComplication/MusicageComplication.swift

# 5. WATCH.md.
commit msg-5.txt \
  WATCH.md

git status --short
