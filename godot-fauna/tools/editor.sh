#!/usr/bin/env bash
# Standalone upstream authoring environment. Isolate its build and all project writes.
set -euo pipefail
module="$(cd "$(dirname "$0")/.." && pwd)"
src="${NOETIC_SRC:-$module/../../bevy_extensions/vendor/noetic}"
export CARGO_TARGET_DIR="$module/.build/author"
mkdir -p "$CARGO_TARGET_DIR"
touch "$module/.build/.gdignore"
export CARGO_PROFILE_DEV_DEBUG=0 CARGO_PROFILE_DEV_INCREMENTAL=false
args=(--manifest-path "$src/Cargo.toml" --locked -p noetic_editor -j "${JOBS:-6}" --config 'profile.dev.package."*".opt-level=0')
case "${1:-}" in
  --build) exec cargo build "${args[@]}";;
  --test) exec cargo test "${args[@]}";;
esac
exe="$CARGO_TARGET_DIR/debug/noetic_editor"
if [[ ! -x "$exe" ]]; then "$module/tools/editor.sh" --build; fi
cd "${1:-$PWD}"
exec "$exe"
