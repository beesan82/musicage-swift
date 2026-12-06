#!/bin/sh
# Turns the working tree into three local commits, one per BRIEF item.
# The implementing session could not run `git add` / `git commit` (not
# permitted there), so it left this script instead. Run from the repo root:
#
#   sh .work-notes/stages/commit-stages.sh
#
# It only writes to the index and creates commits; working files are not
# touched, and nothing is pushed.
#   1  = .work-notes/stages/01-clock.patch applied to the index
#   2  = the files under .work-notes/stages/02-files/ as they were when
#        item 2 was finished
#   3  = everything else in the working tree (except .work-notes)
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages
NAME="Muse (aibou)"
EMAIL="hachibader@gmail.com"

if [ "$(git rev-parse --short HEAD)" != "5e5878c" ]; then
  echo "HEAD is not 5e5878c; stop and look before committing." >&2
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

# 1. One clock, positions computed at display time, re-anchoring.
git apply --cached "$STAGES/01-clock.patch"
commit "$STAGES/msg-1.txt"

# 2. No recognize button: listen and read automatically.
( cd "$STAGES/02-files" && find . -type f | sed 's|^\./||' ) | while read -r path; do
  blob=$(git hash-object -w "$STAGES/02-files/$path")
  git update-index --add --cacheinfo "100644,$blob,$path"
done
commit "$STAGES/msg-2.txt"

# 3. Inventory against the Expo app, and the parts that could be ported.
git add -A -- . ':(exclude).work-notes'
commit "$STAGES/msg-3.txt"

git status --short
