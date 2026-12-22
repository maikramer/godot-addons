#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tools/package.sh
temporary="$(mktemp -d .build/smoke.XXXXXX)"
trap 'rm -rf -- "$temporary"' EXIT
unzip -q dist/godot-puppet-4.8-linux-x86_64.zip -d "$temporary"
mkdir "$temporary/demo"
cp project.godot sandbox.gd sandbox.tscn "$temporary/demo"
for i in 1 2; do
    bash "$temporary/godot-puppet/tools/install.sh" "$temporary/demo"
done
test "$(wc -l < "$temporary/demo/.godot/extension_list.cfg")" = 1
godot --headless --path "$temporary/demo" --editor --import >.build/clean.log 2>&1
godot --headless --path "$temporary/demo" --fixed-fps 60 --quit-after 40 >>.build/clean.log 2>&1
if grep -E '^ERROR|SCRIPT ERROR' .build/clean.log; then
    exit 1
fi
echo "Package OK"
