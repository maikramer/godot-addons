#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CARGO_TARGET_DIR="$PWD/.build/author"
mkdir -p .build
output=$(mktemp "$PWD/.build/bevy.XXXXXXXX")
trap 'rm -f "$output"' EXIT
for scenario in trace groups; do
    cargo run --manifest-path ../../VaelGo/tools/export/fauna_reference/Cargo.toml --locked -j "${JOBS:-6}" -- "$output" "$scenario"
    mv "$output" "$PWD/.build/bevy-$scenario.jsonl"
    timeout 120 godot --headless -s tests/bevy_trace.gd -- "$scenario"
done
