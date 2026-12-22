#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
touch .build/.gdignore
sha256sum --quiet -c compute/SHA256SUMS || { echo "Recompile compute shaders with godot -s tools/bake_compute.gd" >&2; exit 1; }
if [ ! -d .build/godot-cpp ]; then
    git clone --depth 1 --branch 10.0.1-stable https://github.com/godotengine/godot-cpp.git .build/godot-cpp
fi
test "$(git -C .build/godot-cpp rev-parse HEAD)" = 7d69bf214ce5f4bd2a75ce9047f606bdd536e679
cmake -S . -B .build/out -DCMAKE_BUILD_TYPE=Release
cmake --build .build/out -j "${JOBS:-8}" --target godot_elements
# Avoid unloading a late-loaded library on the first headless import.
mkdir -p .godot
if [ ! -e .godot/extension_list.cfg ]; then
    printf '%s\n' res://addons/godot_elements/elements.gdextension > .godot/extension_list.cfg
fi
