#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tools/build.sh
cmake --build .build/out -j "${JOBS:-8}" --target puppet_math
ctest --test-dir .build/out --output-on-failure
check_godot() {
    local log=".build/$1.log"
    shift
    timeout 120 godot --headless "$@" 2>&1 | tee "$log"
    if grep -Eq 'SCRIPT ERROR:|^ERROR:|^FAIL ' "$log"; then
        exit 1
    fi
}
check_godot import --editor --import
check_godot demo --fixed-fps 60 --quit-after 15
check_godot kernel --fixed-fps 60 --quit-after 30 -s tests/kernel.gd
grep -Eq 'Kernel Puppet: [0-9]+ checks / 0 failures' .build/kernel.log
check_godot integration --fixed-fps 60 --quit-after 2500 -s tests/integration.gd
grep -Eq 'Godot Puppet: [0-9]+ checks / 0 failures' .build/integration.log
check_godot native --fixed-fps 60 --quit-after 3000 -s tests/native.gd
grep -Eq 'Native Puppet: [0-9]+ checks / 0 failures' .build/native.log
if [[ $# -gt 0 ]]; then
    check_godot imported --fixed-fps 60 -s tests/imported.gd -- "$(realpath "$1")"
fi
