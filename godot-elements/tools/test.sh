#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
export XDG_DATA_HOME="$PWD/.build/test-user"
run() {
    local log=".build/test-$1.log"
    shift
    timeout 90 godot "$@" 2>&1 | tee "$log"
    if grep -Eq '(^| )(SCRIPT ERROR|SHADER ERROR|ERROR):' "$log"; then exit 1; fi
}
run kernel --headless -s tests/kernel.gd
run editor --headless --editor demo/vale.tscn -- --elements-editor-test
for test in compute field motion atmosphere landscape sky; do
    run "$test" --display-driver x11 --disable-vsync --resolution 1280x800 --rendering-driver vulkan -s "tests/$test.gd"
done
python3 - <<'PY'
from pathlib import Path

def names(test, kind="DISPATCH"):
    log = Path(f".build/test-{test}.log").read_text()
    return set(next(line.split()[1] for line in log.splitlines() if line.startswith(kind + " ")).split(","))

catalog = names("compute", "KERNELS")
used = set().union(*(names(test) for test in ("field", "motion", "atmosphere")))
if used != catalog or len(catalog) != 56:
    raise SystemExit(f"Ausentes {catalog - used}, inesperados {used - catalog}, total {len(catalog)}")
print(f"GPU OK — {len(used)} de {len(catalog)} programas executados")
PY
