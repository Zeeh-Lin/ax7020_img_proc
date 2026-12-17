#!/usr/bin/env bash
set -eo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
if ! command -v vitis >/dev/null; then
    source /opt/xilinx/2026.2/Vitis/settings64.sh
fi
mkdir -p "$root/build/vitis"
cd "$root/build/vitis"
export XILINX_VITIS_DATA_DIR="$PWD/.config"
mkdir -p "$XILINX_VITIS_DATA_DIR"
exec vitis -s "$root/scripts/build_vitis.py"
