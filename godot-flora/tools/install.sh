#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
dest=${1:-../../VaelGo}
test -f "$dest/project.godot"
target="$dest/addons/godot_flora"
mkdir -p "$target/bin"
shopt -s nullglob
cp addons/godot_flora/*.{gd,gdshader,gdshaderinc,gdextension,cfg,uid,md,h} "$target/"
cp LICENSE.bevy_flora .build/godot-cpp/LICENSE.md "$target/"
for d in bark leaves; do
    mkdir -p "$target/$d"
    cp addons/godot_flora/$d/*.jpg "$target/$d/"
done
mkdir -p "$target/templates"
cp addons/godot_flora/templates/*.flora "$target/templates/"
install -m755 addons/godot_flora/bin/libgodot_flora.so "$target/bin/libgodot_flora.so.tmp"
mv -f "$target/bin/libgodot_flora.so.tmp" "$target/bin/libgodot_flora.so"
# Optional authored geometry belongs to the consuming project. An ordinary
# reinstall must never replace its data with the contents of another project.
if [ -n "${FLORA_AUTHORED_DATA:-}" ]; then
    test -f "$FLORA_AUTHORED_DATA/catalog.flora"
    mkdir -p "$dest/data/flora_templates"
    cp "$FLORA_AUTHORED_DATA"/*.flora "$dest/data/flora_templates/"
fi

# Shared editor controls and viewport input.
mkdir -p "$dest/addons/world_tools"
cp -R --remove-destination ../world_tools/. "$dest/addons/world_tools/"
# Present after tools/windows.sh at the root of godot-addons.
if [ -f addons/godot_flora/bin/libgodot_flora.dll ]; then
    cp addons/godot_flora/bin/libgodot_flora.dll "$dest/addons/godot_flora/bin/"
fi
