#!/bin/sh
# Turns the BRIEF5 changes (typography) into seven local commits, one per
# item. The implementing session could not run git in this repository (the
# harness refused every git command), so it left this script instead.
# Run from anywhere inside the repo:
#
#   sh .work-notes/stages5/commit-stages5.sh
#
# StageRenderer.swift and GlyphScene.swift change in more than one item, so
# the session kept a copy of them after each item (01-body, 02-emphasis,
# 03-stroke, 04-origin, 06-glow). Each step copies that state into place,
# stages only the files named, and commits. On exit (also on a failure) the
# final versions are copied back, so the working tree ends as the session
# left it. Nothing is pushed.
#   1 = item 5: gamma 2.2 colour mix (Core) — first, the others build on it
#   2 = item 1: the ink's body gradient
#   3 = item 2: accent colour of emphasized glyphs and its migration
#   4 = item 3: the stroke twin on heavy lines
#   5 = item 4: turn and scale about the baseline origin
#   6 = item 6: the beat-head glow follows its glyph (and the title's glow)
#   7 = SPIKE.md 8.10
# This script has not been run (no git here): read the output of each step.
set -eu

cd "$(git rev-parse --show-toplevel)"
S=.work-notes/stages5
NAME="Muse (aibou)"
EMAIL="hachibader@gmail.com"
R=App/MusicageSpike/Stage/StageRenderer.swift
G=App/MusicageSpike/Glyph/GlyphScene.swift
B=App/MusicageSpike/Stage/StageSceneBuilder.swift
CORE=Packages/MusicageCore/Sources/MusicageCore
TESTS=Packages/MusicageCore/Tests/MusicageCoreTests

if ! git diff --cached --quiet; then
  echo "The index already has staged changes; stop." >&2
  exit 1
fi

# The working files must still be the ones the session left.
for pair in "$R:$S/06-glow/StageRenderer.swift" "$G:$S/04-origin/GlyphScene.swift" "$B:$S/01-body/StageSceneBuilder.swift"; do
  work=${pair%%:*}
  kept=${pair#*:}
  if ! cmp -s "$work" "$kept"; then
    echo "$work differs from $kept (edited since?); stop." >&2
    exit 1
  fi
done

restore() {
  cp "$S/06-glow/StageRenderer.swift" "$R"
  cp "$S/04-origin/GlyphScene.swift" "$G"
}
trap restore EXIT

commit() {
  git -c user.name="$NAME" -c user.email="$EMAIL" commit -q -F "$1"
  git log --oneline -1
}

# 1. Item 5: the surge colours mix in gamma 2.2.
git add -- \
  "$CORE/Direction/ColorMix.swift" \
  "$CORE/Direction/Palettes.swift" \
  "$CORE/Direction/SurgePalette.swift" \
  "$TESTS/SurgeColorTests.swift"
commit "$S/msg-1.txt"

# 2. Item 1: the ink's body.
cp "$S/01-body/StageRenderer.swift" "$R"
cp "$S/01-body/GlyphScene.swift" "$G"
git add -- \
  "$CORE/Direction/GlyphBody.swift" \
  "$TESTS/GlyphBodyTests.swift" \
  "$R" "$G" "$B"
commit "$S/msg-2.txt"

# 3. Item 2: emphasis colour and its migration.
cp "$S/02-emphasis/StageRenderer.swift" "$R"
git add -- \
  "$CORE/Stage/GlyphInk.swift" \
  "$TESTS/EmphasisMigrationTests.swift" \
  "$R"
commit "$S/msg-3.txt"

# 4. Item 3: the stroke twin.
cp "$S/03-stroke/StageRenderer.swift" "$R"
git add -- \
  "$CORE/Stage/HeavyStroke.swift" \
  "$TESTS/HeavyStrokeTests.swift" \
  "$R"
commit "$S/msg-4.txt"

# 5. Item 4: the baseline origin.
cp "$S/04-origin/StageRenderer.swift" "$R"
cp "$S/04-origin/GlyphScene.swift" "$G"
git add -- "$R" "$G"
commit "$S/msg-5.txt"

# 6. Item 6: the glow follows its glyph.
cp "$S/06-glow/StageRenderer.swift" "$R"
git add -- "$R"
commit "$S/msg-6.txt"

# 7. The notes.
git add -- SPIKE.md
commit "$S/msg-7.txt"

git status --short
