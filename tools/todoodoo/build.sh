#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)
mkdir -p "$root/build"
sh "$root/tools/odin.sh" build "$root/tools/todoodoo" \
    "-collection:rune=$root/rune" -o:size -define:RAYLIB_SHARED=false \
    -extra-linker-flags:-s "-out:$root/build/todoodoo"

odin_root=$(sh "$root/tools/odin.sh" root)
notices="$root/build/todoodoo-notices"
mkdir -p "$notices"
cp "$root/LICENSE" "$notices/Rune.txt"
cp "$root/third_party/clay/LICENSE.md" "$notices/Clay.txt"
cp "$root/examples/assets/fonts/OFL.txt" "$notices/Inter-OFL.txt"
cp "$odin_root/LICENSE" "$notices/Odin.txt"
cp "$odin_root/vendor/raylib/LICENSE" "$notices/raylib.txt"
