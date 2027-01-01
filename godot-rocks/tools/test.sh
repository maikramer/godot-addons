#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
godot=${GODOT:-godot}
host=$(mktemp -d)
trap 'rm -rf "$host"' EXIT
printf 'config_version=5\n' > "$host/project.godot"
tools/install.sh "$host"
if [[ -f "$host/addons/godot_rocks/rocks.gdextension" ]]; then
    mkdir -p "$host/.godot"
    echo res://addons/godot_rocks/rocks.gdextension > "$host/.godot/extension_list.cfg"
fi
cp tests/rocks.gd "$host/"
"$godot" --headless --path "$host" --import
"$godot" --headless --path "$host" -s rocks.gd
