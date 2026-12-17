#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 sim/gen_test_img.py
verilator --binary --timing -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
    -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-BLKSEQ -Wno-LATCH \
    -Wno-CASEINCOMPLETE -Mdir build/sim/obj_dir --top-module tb_img_proc \
    rtl/third_party/*.v rtl/img_proc_top.v sim/tb_img_proc.v
cd build/sim
./obj_dir/Vtb_img_proc | tee verilator.log
grep -q 'PASS timing' verilator.log
python3 -B ../../sim/check_results.py
