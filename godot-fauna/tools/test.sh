#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
for suite in schema body runtime groups meadow remote panel population; do
    log=".build/$suite.log"
    timeout 40 godot --headless -s "tests/$suite.gd" 2>&1 | tee "$log"
    if grep -Eq '^(SCRIPT )?ERROR:' "$log"; then exit 1; fi
done
