#!/usr/bin/env bash
set -eu
dst="$(cd "${1:?destino do projeto Godot}" && pwd)"
cd "$(dirname "$0")/.."
test -f "$dst/project.godot"
test -s addons/godot_puppet/bin/libgodot_puppet.so
mkdir -p "$dst/addons/godot_puppet" "$dst/.godot"
cp -R --remove-destination addons/godot_puppet/. "$dst/addons/godot_puppet/"
list="$dst/.godot/extension_list.cfg"
path=res://addons/godot_puppet/puppet.gdextension
grep -qxF "$path" "$list" 2>/dev/null || printf '%s\n' "$path" >>"$list"
# Present after tools/windows.sh at the root of godot-addons.
if [ -f addons/godot_puppet/bin/libgodot_puppet.dll ]; then
    cp addons/godot_puppet/bin/libgodot_puppet.dll "$dst/addons/godot_puppet/bin/"
fi
