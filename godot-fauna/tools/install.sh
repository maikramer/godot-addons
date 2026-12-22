#!/usr/bin/env bash
set -eu
dst="$(cd "${1:?destino do projeto Godot}" && pwd)"
cd "$(dirname "$0")/.."
test -f "$dst/project.godot"
test -s addons/godot_fauna/bin/libgodot_fauna.so
mkdir -p "$dst/addons/godot_fauna" "$dst/.godot"
cp -R --remove-destination addons/godot_fauna/. "$dst/addons/godot_fauna/"
list="$dst/.godot/extension_list.cfg"
path=res://addons/godot_fauna/fauna.gdextension
grep -qxF "$path" "$list" 2>/dev/null || printf '%s\n' "$path" >>"$list"
# Present after tools/windows.sh at the root of godot-addons.
if [ -f addons/godot_fauna/bin/libgodot_fauna.dll ]; then
    cp addons/godot_fauna/bin/libgodot_fauna.dll "$dst/addons/godot_fauna/bin/"
fi
