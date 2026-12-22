#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
touch .build/.gdignore
if [ ! -d .build/godot-cpp ]; then
    git clone --depth 1 --branch 10.0.1-stable https://github.com/godotengine/godot-cpp.git .build/godot-cpp
fi
test "$(git -C .build/godot-cpp rev-parse HEAD)" = 7d69bf214ce5f4bd2a75ce9047f606bdd536e679
if [ ! -e .build/out/CMakeCache.txt ] || [ native/profile.json -nt .build/out/CMakeCache.txt ]; then
    cmake -S . -B .build/out -DCMAKE_BUILD_TYPE=Release
fi
cmake --build .build/out -j "${JOBS:-8}" --target godot_puppet
# Avoid unloading a late-loaded library on the first headless import.
mkdir -p .godot
if [ ! -e .godot/extension_list.cfg ]; then
    printf '%s\n' res://addons/godot_puppet/puppet.gdextension > .godot/extension_list.cfg
fi
