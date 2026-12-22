#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
dest=${1:-../../VaelGo}
test -f "$dest/project.godot"
target="$dest/addons/godot_elements"
mkdir -p "$target/bin"
shopt -s nullglob
cp addons/godot_elements/*.{gd,gdshader,gdshaderinc,gdextension,cfg,uid,md} "$target/"
cp LICENSE-MIT LICENSE-APACHE .build/godot-cpp/LICENSE.md "$target/"
lib=libgodot_elements.so
install -m755 "addons/godot_elements/bin/$lib" "$target/bin/$lib.tmp"
mv "$target/bin/$lib.tmp" "$target/bin/$lib"
if [ -f "$dest/.godot/extension_list.cfg" ] && ! grep -qF res://addons/godot_elements/elements.gdextension "$dest/.godot/extension_list.cfg";then
    printf '%s\n' res://addons/godot_elements/elements.gdextension >> "$dest/.godot/extension_list.cfg"
fi

# Shared editor controls and viewport input.
mkdir -p "$dest/addons/world_tools"
cp -R --remove-destination ../world_tools/. "$dest/addons/world_tools/"
# Present after tools/windows.sh at the root of godot-addons.
if [ -f addons/godot_elements/bin/libgodot_elements.dll ]; then
    cp addons/godot_elements/bin/libgodot_elements.dll "$dest/addons/godot_elements/bin/"
fi
