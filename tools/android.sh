#!/usr/bin/env bash
# Cross-compiles every native module (and the game's terrain library) for Android arm64.
# Usage: tools/android.sh [game folder]. Set ANDROID_NDK_HOME to choose the NDK.
set -eu
cd "$(dirname "$0")/.."
game=$(cd "${1:-../VaelGo}" && pwd)
ndk=${ANDROID_NDK_HOME:-$(ls -d "${ANDROID_HOME:-$HOME/Android/Sdk}"/ndk/28.* | tail -1)}
strip=$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip

build() { # source folder, target, output folder
    cmake -S "$1" -B "$1/.build/android" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
        -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-24 -DANDROID_STL=c++_static > "$1/.build/android.log"
    cmake --build "$1/.build/android" -j "${JOBS:-8}" --target "$2" >> "$1/.build/android.log"
    mkdir -p "$3/android"
    "$strip" -o "$3/android/lib$2.so" "$1/.build/android/lib$2.so"
    echo "$2 ok"
}

for package in godot-*/; do
    [ -f "$package/CMakeLists.txt" ] || continue
    id=$(basename "$package")
    id=${id#godot-}
    build "$PWD/godot-$id" "godot_$id" "$PWD/godot-$id/addons/godot_$id/bin"
    mkdir -p "$game/addons/godot_$id/bin/android"
    cp "godot-$id/addons/godot_$id/bin/android/libgodot_$id.so" "$game/addons/godot_$id/bin/android/"
done
build "$game" vael_terrain "$game/bin"
