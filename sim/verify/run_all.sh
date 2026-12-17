#!/usr/bin/env bash
set -eo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
out=$root/build/verify
mkdir -p "$out"/{verilator,xsim}
if [[ -f .envrc ]]; then source .envrc || echo "Environment setup incomplete"; fi
sims=(verilator)
if command -v xvlog && command -v xelab && command -v xsim; then
    sims+=(xsim)
else
    echo "[SKIP] xsim unavailable"
fi
rtl=("$root"/rtl/third_party/*.v "$root"/rtl/img_proc_top.v)
simulate() (
    cd "$out/$1"
    top=tb_$2
    tb=$root/sim/verify/$top.v
    trap 'tail -30 "$top.build"; exit 2' ERR
    if [[ $1 == verilator ]]; then
        verilator --binary --timing -j 4 -Wno-fatal --top-module "$top" --Mdir "$top.obj" "${rtl[@]}" "$tb" >"$top.build" 2>&1
        "$top.obj/V$top" >"$top.log"
    else
        xvlog -sv "${rtl[@]}" "$tb" >"$top.build" 2>&1
        xelab "$top" -s "$top" >>"$top.build" 2>&1
        xsim "$top" -runall >"$top.log"
    fi
    grep -q "DONE $2" "$top.log" || { tail "$top.log"; exit 2; }
    echo "[PASS] $1 $2 completed"
    if [[ $2 == stress ]]; then grep -E '^\[(BUG|WARN|PASS)\]|^Histogram sample' "$top.log"; fi
)
run_suite() {
    python3 sim/verify/check_functional.py generate
    for sim in "${sims[@]}"; do simulate "$sim" functional; done
    python3 sim/verify/check_functional.py "${sims[@]}"
    for sim in "${sims[@]}"; do simulate "$sim" stress; done
    gcc -I sim/verify/sw_stubs -I sw/src -I sw/src/display_ctrl -I sw/src/dynclk -Wall -Wextra -Wno-pointer-to-int-cast sim/verify/test_sw.c sw/src/{dynclk/dynclk,display_ctrl/display_ctrl}.c -lm -o "$out/test_sw"
    timeout 10 "$out/test_sw"
    python3 sim/verify/audit_hw_build.py
}
run_suite | tee "$out/report.txt"
summary=$(awk '/^\[PASS\]/{p++} /^\[BUG\]/{b++} /^\[WARN\]/{w++}
    END{printf "PASS   BUG    WARN\n%-7d%-7d%d\n",p,b,w}' "$out/report.txt")
printf '%s\n' "$summary" | tee -a "$out/report.txt"
if [[ ${1:-} == --strict ]] && grep -q '^\[BUG\]' "$out/report.txt"; then exit 1; fi
