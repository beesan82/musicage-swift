#!/bin/sh
# Turns the BRIEF7 change (the complication's bundle ID) into one local
# commit. The implementing session could not run git in this repository
# (the harness refused every git command), so it left this script instead.
# Run from anywhere inside the repo:
#
#   sh .work-notes/stages7/commit-stages7.sh
#
# It stages only project.yml, codemagic.yaml and WATCH.md and creates one
# commit; nothing else in the working tree is touched, and nothing is pushed.
# This script has not been run (no git here): read its output.
# The --stat lines show what goes into the commit. If those three files
# held earlier uncommitted changes (for instance because
# .work-notes/stages6/commit-stages6.sh has not been run yet), they go in
# too: run the stages6 script first in that case.
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages7
NAME="Muse (aibou)"
EMAIL="hachibader@gmail.com"
OLD_ID="com.musicage.app.swift.watchkitapp.complication"

if ! git diff --cached --quiet; then
  echo "The index already has staged changes; stop." >&2
  exit 1
fi

if grep -n "$OLD_ID" project.yml codemagic.yaml WATCH.md; then
  echo "The old bundle ID is still present; stop." >&2
  exit 1
fi

git diff --stat -- project.yml codemagic.yaml WATCH.md
git add -- project.yml codemagic.yaml WATCH.md
git -c user.name="$NAME" -c user.email="$EMAIL" commit -q -F "$STAGES/msg-1.txt"
git log --oneline -1

git status --short
