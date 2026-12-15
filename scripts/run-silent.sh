#!/usr/bin/env bash
# Тихий раннер команд для backpressure без шума в контексте ИИ.
# При rc == 0 печатает 1 строку `✓ <метка> (время)`; при ошибке или VERBOSE=1 — полный вывод.
set -euo pipefail

if [[ $# -lt 2 ]]; then
    echo "Usage: $0 <label> <command> [args...]" >&2
    exit 64
fi

label="$1"
shift

if [[ "${VERBOSE:-0}" == "1" ]]; then
    exec "$@"
fi

tmp_log=$(mktemp "${TMPDIR:-/tmp}/run-silent.XXXXXX")
trap 'rm -f "$tmp_log"' EXIT

start_ts=$(python3 -c 'import time; print(f"{time.time():.6f}")')
set +e
"$@" >"$tmp_log" 2>&1
rc=$?
set -e
elapsed=$(python3 -c "import time; print(f'{max(0.0, time.time() - float(\"$start_ts\")):.2f}s')")

if [[ "$rc" -eq 0 ]]; then
    printf '✓ %s (%s)\n' "$label" "$elapsed"
else
    printf '✗ %s (rc=%d, %s)\n' "$label" "$rc" "$elapsed" >&2
    cat "$tmp_log" >&2
    exit "$rc"
fi
