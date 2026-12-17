#!/usr/bin/env bash
set -eo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
if ! command -v vivado >/dev/null; then
    source "$root/.envrc"
fi
mkdir -p "$root/build/vivado"
cd "$root/build/vivado"
vivado -mode batch -nojournal -nolog -source "$root/scripts/build_vivado.tcl" "$@" 2>&1 | tee vivado.log
