#!/bin/sh
# Turns the BRIEF11 change (drop com.apple.developer.shazamkit from the
# entitlements) into one local commit. The implementing session did not
# run git (asked not to), so it left this script instead. Run from
# anywhere inside the repo:
#
#   sh .work-notes/stages11/commit-stages11.sh
#
# One commit of whole files; nothing is patched. Nothing is pushed.
# .work-notes/ is left as it is (not staged here).
# Before it: python3 .work-notes/stages11/check_config.py should print
# only "ok" lines (it was not run by the implementing session).
# If earlier stage scripts (stages10 and before) have not been run yet,
# run them first, so that their changes do not ride along in this commit.
# This script has not been run (no git here): read its output.
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages11
NAME="Muse (aibou)"
EMAIL="hachibader@gmail.com"

if ! git diff --cached --quiet; then
  echo "The index already has staged changes; stop." >&2
  exit 1
fi

git add -- \
  App/MusicageSpike/MusicageSpike.entitlements \
  Watch/MusicageWatch.entitlements \
  project.yml \
  codemagic.yaml \
  WATCH.md \
  SPIKE.md

if git diff --cached --quiet; then
  echo "Nothing to commit (already committed?); skipped." >&2
  exit 0
fi
git diff --cached --stat
git -c user.name="$NAME" -c user.email="$EMAIL" commit -q -F "$STAGES/msg-1.txt"
git log --oneline -1
git status --short
