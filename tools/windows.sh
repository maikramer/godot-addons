#!/usr/bin/env bash
# Cross-compiles every native module (and the game's terrain library) for Windows x86-64.
# Usage: tools/windows.sh [game folder]. The toolchain is a portable llvm-mingw, kept in .build.
set -eu
cd "$(dirname "$0")/.."
game=$(cd "${1:-../VaelGo}" && pwd)
version=20261215
kit=$PWD/.build/llvm-mingw
if [ ! -x "$kit/bin/x86_64-w64-mingw32-clang++" ]; then
    name=llvm-mingw-$version-ucrt-ubuntu-22.04-x86_64
    curl -fL -o ".build/$name.tar.xz" "https://github.com/mstorsjo/llvm-mingw/releases/download/$version/$name.tar.xz"
    echo "7f4e94c4c3a22644d55d161c15c3c0cb4aae2373a83af87e460bb8c0af7058be  .build/$name.tar.xz" | sha256sum -c -
    mkdir -p "$kit"
    tar xf ".build/$name.tar.xz" -C "$kit" --strip-components=1
fi

build() { # source folder, target, output folder
    cmake -S "$1" -B "$1/.build/windows" -DCMAKE_BUILD_TYPE=Release -DCMAKE_SYSTEM_NAME=Windows \
        -DCMAKE_SYSTEM_PROCESSOR=x86_64 -DCMAKE_CXX_COMPILER="$kit/bin/x86_64-w64-mingw32-clang++" \
        -DCMAKE_RC_COMPILER="$kit/bin/x86_64-w64-mingw32-windres" -DCMAKE_SHARED_LINKER_FLAGS=-static \
        -DCMAKE_RUNTIME_OUTPUT_DIRECTORY="$3" > "$1/.build/windows.log"
    cmake --build "$1/.build/windows" -j "${JOBS:-8}" --target "$2" >> "$1/.build/windows.log"
    "$kit/bin/llvm-strip" "$3/lib$2.dll"
    echo "$2 ok"
}

for package in godot-*/; do
    [ -f "$package/CMakeLists.txt" ] || continue
    id=$(basename "$package")
    id=${id#godot-}
    build "$PWD/godot-$id" "godot_$id" "$PWD/godot-$id/addons/godot_$id/bin"
    mkdir -p "$game/addons/godot_$id/bin"
    cp "godot-$id/addons/godot_$id/bin/libgodot_$id.dll" "$game/addons/godot_$id/bin/"
done
build "$game" vael_terrain "$game/bin"
