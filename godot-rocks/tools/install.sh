#!/usr/bin/env bash
set -eu
dst=$(cd "${1:?destino do projeto Godot}" && pwd -P)
cd "$(dirname "$0")/.."
if [[ ! -f $dst/project.godot || $dst == "$(pwd -P)" ]]; then
    echo 'Indique outro projeto com project.godot.' >&2
    exit 1
fi
mkdir -p "$dst/addons/godot_rocks"
cp -R --remove-destination addons/godot_rocks/. "$dst/addons/godot_rocks/"
if ! compgen -G "$dst/addons/godot_rocks/bin/*.*" > /dev/null && [[ ! -f $dst/addons/godot_rocks/bin/android/libgodot_rocks.so ]]; then
    rm -f "$dst/addons/godot_rocks/rocks.gdextension" "$dst/addons/godot_rocks/rocks.gdextension.uid"
fi
