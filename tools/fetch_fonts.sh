#!/bin/sh
# Fetch the 7 bundled OFL fonts into Fonts/ from the Expo repository,
# where the identical files already live (verified byte-identical,
# Expo commit 63e4e68, assets/fonts/).
#
# The .ttf files are NOT tracked in this repository: the agent-side
# GitHub push route cannot carry binary files, and the fonts are large
# (33 MB total). Run this once after cloning, and in CI before building
# (codemagic.yaml does). Existing files are left untouched.
set -eu

REF="${MUSICAGE_FONTS_REF:-master}"
BASE="https://raw.githubusercontent.com/beesan82/musicage/${REF}/assets/fonts"
cd "$(dirname "$0")/.."
mkdir -p Fonts

for name in \
  DelaGothicOne-Regular.ttf \
  ShipporiMincho-Regular.ttf \
  YujiSyuku-Regular.ttf \
  ZenKakuGothicNew-Bold.ttf \
  ZenKakuGothicNew-Regular.ttf \
  ZenMaruGothic-Regular.ttf \
  ZenOldMincho-Regular.ttf
do
  if [ -s "Fonts/$name" ]; then
    echo "fonts: $name already present, skipping"
  else
    echo "fonts: downloading $name ($REF)"
    curl -fsSL "$BASE/$name" -o "Fonts/$name.tmp"
    mv "Fonts/$name.tmp" "Fonts/$name"
  fi
done
echo "fonts: done"
