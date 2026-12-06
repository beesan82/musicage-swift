#!/bin/sh
# Turns the BRIEF9 change (the reformatting of LrclibClient.swift) into one
# local commit. The implementing session could not run git in this
# repository (the harness refused every git command), so it left this
# script instead. Run from anywhere inside the repo:
#
#   sh .work-notes/stages9/commit-stages9.sh
#
# Before committing it checks that the change is whitespace-only:
#   - `git diff -w` against HEAD is empty for the file, and
#   - the line count is the same as in HEAD.
# If either check fails it stops without staging anything.
# It stages only LrclibClient.swift and creates one commit; nothing else in
# the working tree is touched, and nothing is pushed.
# This script has not been run (no git here): read its output.
# The checks compare against HEAD, so if the file held earlier uncommitted
# changes (for instance because .work-notes/stages8/commit-stages8.sh has
# not been run yet), run that script first: otherwise the -w check fails
# here, correctly, because those changes are not whitespace.
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages9
NAME="Muse (aibou)"
EMAIL="hachibader@gmail.com"
FILE=Packages/MusicageCore/Sources/MusicageCore/Recognition/LrclibClient.swift

if ! git diff --cached --quiet; then
  echo "The index already has staged changes; stop." >&2
  exit 1
fi

if git diff --quiet HEAD -- "$FILE"; then
  echo "$FILE has no changes against HEAD; nothing to commit." >&2
  exit 1
fi

if [ -n "$(git diff -w HEAD -- "$FILE")" ]; then
  echo "The change is not whitespace-only (git diff -w is not empty); stop." >&2
  git diff -w HEAD -- "$FILE" >&2
  exit 1
fi

OLD_LINES=$(git show "HEAD:$FILE" | wc -l)
NEW_LINES=$(wc -l < "$FILE")
if [ "$OLD_LINES" -ne "$NEW_LINES" ]; then
  echo "Line count changed ($OLD_LINES -> $NEW_LINES); stop." >&2
  exit 1
fi
echo "whitespace-only: git diff -w is empty, $NEW_LINES lines before and after"

git diff --stat HEAD -- "$FILE"
git add -- "$FILE"
git -c user.name="$NAME" -c user.email="$EMAIL" commit -q -F "$STAGES/msg-1.txt"
git log --oneline -1

git status --short
