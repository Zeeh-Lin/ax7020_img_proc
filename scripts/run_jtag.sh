#!/usr/bin/env bash
set -eo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
if ! command -v xsdb >/dev/null; then
    source /opt/xilinx/2026.2/Vitis/settings64.sh
fi
cd "$root"
exec xsdb scripts/run_jtag.tcl
