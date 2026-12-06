#!/bin/sh
# Turns the working tree into four local commits, one per BRIEF2 item.
# The implementing session could not run git at all (the harness refused
# every git command in this repository), so it left this script instead.
# Run from the repo root:
#
#   sh .work-notes/stages2/commit-stages2.sh
#
# It only writes to the index and creates commits; working files are not
# touched, and nothing is pushed.
#   1 = the files under .work-notes/stages2/01-files/ : the import of the
#       Expo branch feat/auto-follow-sync as the first session left it
#       (its app files were changed again by item 3), with the reviewed
#       tests
#   2 = the typesetting ports in MusicageCore and their tests
#   3 = everything else in the working tree except SPIKE.md and .work-notes
#       (the stage's wiring)
#   4 = SPIKE.md
# This script has not been run (no git here): read the output of each step.
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages2
NAME="Muse (aibou)"
EMAIL="hachibader@gmail.com"

if [ "$(git rev-parse --short=7 HEAD)" != "f2a7859" ]; then
  echo "HEAD is not f2a7859; stop and look before committing." >&2
  exit 1
fi
if ! git diff --cached --quiet; then
  echo "The index already has staged changes; stop." >&2
  exit 1
fi

commit() {
  git -c user.name="$NAME" -c user.email="$EMAIL" commit -q -F "$1"
  git log --oneline -1
}

# 1. feat/auto-follow-sync: the song follower, the shift watch, the
#    transient controls.
( cd "$STAGES/01-files" && find . -type f | sed 's|^\./||' ) | while read -r path; do
  blob=$(git hash-object -w "$STAGES/01-files/$path")
  git update-index --add --cacheinfo "100644,$blob,$path"
done
commit "$STAGES/msg-1.txt"

# 2. The typesetting ports (pure layout in MusicageCore) and their tests.
CORE=Packages/MusicageCore/Sources/MusicageCore/Stage
TESTS=Packages/MusicageCore/Tests/MusicageCoreTests
git add -- \
  "$CORE/IdleComposition.swift" \
  "$CORE/Nameplate.swift" \
  "$CORE/PlainSheet.swift" \
  "$CORE/Ornaments.swift" \
  "$CORE/ContextLine.swift" \
  "$TESTS/IdleCompositionTests.swift" \
  "$TESTS/NameplateTests.swift" \
  "$TESTS/PlainSheetTests.swift" \
  "$TESTS/OrnamentContextTests.swift"
commit "$STAGES/msg-2.txt"

# 3. The stage draws them; the ear's `requesting` state and background stop.
git add -A -- . ':(exclude).work-notes' ':(exclude)SPIKE.md'
commit "$STAGES/msg-3.txt"

# 4. The inventory, redone against the Expo sources.
git add -- SPIKE.md
commit "$STAGES/msg-4.txt"

git status --short
