#!/usr/bin/env bash
set -eu
dst="$(cd "${1:?destino do projeto Godot}" && pwd)"
cd "$(dirname "$0")/.."
test -f "$dst/project.godot"
test -s addons/godot_fence/bin/libgodot_fence.so
mkdir -p "$dst/addons/godot_fence" "$dst/.godot"
cp -R --remove-destination addons/godot_fence/. "$dst/addons/godot_fence/"
list="$dst/.godot/extension_list.cfg"
path=res://addons/godot_fence/fence.gdextension
grep -qxF "$path" "$list" 2>/dev/null || printf '%s\n' "$path" >>"$list"

# Shared editor controls and viewport input.
mkdir -p "$dst/addons/world_tools"
cp -R --remove-destination ../world_tools/. "$dst/addons/world_tools/"
# Present after tools/windows.sh at the root of godot-addons.
if [ -f addons/godot_fence/bin/libgodot_fence.dll ]; then
    cp addons/godot_fence/bin/libgodot_fence.dll "$dst/addons/godot_fence/bin/"
fi
