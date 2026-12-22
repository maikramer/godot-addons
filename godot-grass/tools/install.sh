#!/usr/bin/env bash
set -eu
dst="$(cd "${1:?destino do projeto Godot}" && pwd)"
cd "$(dirname "$0")/.."
test -f "$dst/project.godot"
test -s addons/godot_grass/bin/libgodot_grass.so
mkdir -p "$dst/addons/godot_grass" "$dst/.godot"
cp -R --remove-destination addons/godot_grass/. "$dst/addons/godot_grass/"
list="$dst/.godot/extension_list.cfg"
path=res://addons/godot_grass/grass.gdextension
grep -qxF "$path" "$list" 2>/dev/null || printf '%s\n' "$path" >>"$list"

# Shared editor controls and viewport input.
mkdir -p "$dst/addons/world_tools"
cp -R --remove-destination ../world_tools/. "$dst/addons/world_tools/"
# Present after tools/windows.sh at the root of godot-addons.
if [ -f addons/godot_grass/bin/libgodot_grass.dll ]; then
    cp addons/godot_grass/bin/libgodot_grass.dll "$dst/addons/godot_grass/bin/"
fi
