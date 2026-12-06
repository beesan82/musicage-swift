#!/bin/sh
# Turns the BRIEF6 changes into four local commits, one per item.
# The implementing session could not run git in this repository (the
# harness refused every git command), so it left this script instead.
# Run from anywhere inside the repo:
#
#   sh .work-notes/stages6/commit-stages6.sh
#
# It stages only the files named below and creates commits; nothing else
# in the working tree is touched, and nothing is pushed.
#   1 = the complication: WatchComplication/ (code and Info.plist)
#   2 = project.yml: the extension target, embedded in the watch app
#   3 = codemagic.yaml: the profile for the extension's bundle ID
#   4 = WATCH.md
# Commit 1 alone builds as before (no target compiles the new folder yet).
# This script has not been run (no git here): read the output of each step.
# The --stat lines show what goes into each commit; if project.yml,
# codemagic.yaml or WATCH.md held earlier uncommitted changes, they go in too.
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages6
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

# 1. The complication itself.
git add -- WatchComplication/MusicageComplication.swift WatchComplication/Info.plist
commit "$STAGES/msg-1.txt"

# 2. The target.
git diff --stat -- project.yml
git add -- project.yml
commit "$STAGES/msg-2.txt"

# 3. Signing.
git diff --stat -- codemagic.yaml
git add -- codemagic.yaml
commit "$STAGES/msg-3.txt"

# 4. The notes.
git diff --stat -- WATCH.md
git add -- WATCH.md
commit "$STAGES/msg-4.txt"

git status --short
