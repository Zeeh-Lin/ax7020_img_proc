#!/usr/bin/env bash
set -eo pipefail
cd "$(dirname "$0")/.."
if ! command -v xvlog >/dev/null; then source .envrc; fi
python3 sim/gen_test_img.py
mkdir -p build/sim/xsim_work
cd build/sim/xsim_work
cp ../test_input.hex .
xvlog ../../../rtl/third_party/*.v ../../../rtl/img_proc_top.v ../../../sim/tb_img_proc.v
xelab tb_img_proc -s img_sim
xsim img_sim -runall | tee run.log
grep -q 'PASS timing' run.log
cp out_{bypass,gray,equ,sobel,split_sobel}.hex ..
python3 -B ../../../sim/check_results.py
