#!/bin/sh
# Turns the BRIEF15 change (the device diagnostics: the numbers overlay,
# the pattern override, the switch that ignores the system's Reduce
# Motion) into two local commits. The implementing session did not run git
# (asked not to, and git needs approval on this VM), so this script was
# left instead. Run from anywhere inside the repo:
#
#   sh .work-notes/stages15/commit-stages15.sh
#
# Whole files only; nothing is patched. Nothing is pushed. .work-notes/ is
# left as it is (not staged here). Only the last commit is checked to
# build: the app needs the Core API of commit 1.
# Run the stages14 scripts (commit-stages14.sh, commit-fix.sh,
# commit-fix2.sh) first if they have not been run.
# This script has not been run (no git here): read its output.
set -eu

cd "$(git rev-parse --show-toplevel)"
STAGES=.work-notes/stages15
NAME="Muse (aibou)"
EMAIL="hachibader@gmail.com"
CORE=Packages/MusicageCore/Sources/MusicageCore
TESTS=Packages/MusicageCore/Tests/MusicageCoreTests
APP=App/MusicageSpike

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

# 1. Core: the override plan, the overlay's numbers, the observer's progress.
commit msg-1.txt \
  $CORE/Visualizer/StageDiagnostics.swift \
  $CORE/Visualizer/SelectPattern.swift \
  $TESTS/StageDiagnosticsTests.swift

# 2. The app: the overlay, the override, the Reduce Motion switch.
commit msg-2.txt \
  $APP/Stage/StageDiagnosticOverlay.swift \
  $APP/Stage/StageModel.swift \
  $APP/Stage/StageRenderer.swift \
  $APP/Stage/StageView.swift \
  $APP/Settings/SettingsView.swift

git status --short
