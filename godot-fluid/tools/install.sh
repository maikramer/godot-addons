#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
dest=${1:-../../VaelGo}
test -f "$dest/project.godot"
mkdir -p "$dest/addons/godot_fluid/bin"
shopt -s nullglob
cp addons/godot_fluid/*.{gd,gdshader,gdextension,uid} "$dest/addons/godot_fluid/"
cp LICENSE.bevy-fluid "$dest/addons/godot_fluid/"
install -m755 addons/godot_fluid/bin/libgodot_fluid.so "$dest/addons/godot_fluid/bin/libgodot_fluid.so"
