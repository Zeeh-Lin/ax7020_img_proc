"""Read existing implementation results and audit current sources independently."""
from collections import Counter
from pathlib import Path
import re
import subprocess


def check(ok, message, severity="WARN"):
    print("[PASS]" if ok else f"[{severity}]", message)


def read(name):
    return Path(name).read_text(errors="replace")


rtl = ["rtl/img_proc_top.v", *sorted(Path("rtl/third_party").glob("*.v"))]
lint = subprocess.run(["verilator","--lint-only","-Wall","-Irtl","-Irtl/third_party",
                       "--top-module","img_proc_top",*rtl], text=True,
                      stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
Path("build/verify/lint.log").write_text(lint.stdout)
warnings = Counter(re.findall(r"^%Warning-(\w+):",lint.stdout,re.M))
errors = [line for line in lint.stdout.splitlines() if line.startswith("%Error")]
if lint.returncode and (not warnings or errors != [f"%Error: Exiting due to {sum(warnings.values())} warning(s)"]):
    raise RuntimeError(lint.stdout[-1500:])
suppressed = re.findall(r"-Wno-(\w+)",read("sim/run_verilator.sh"))
check(not warnings, f"strict lint {dict(warnings)} runner suppressions={ {k:warnings[k] for k in suppressed} }")

pl = read("scripts/pl_config.tcl")
check(not re.search(r"LOCKED_O.*img_proc_0/rst_n",pl),"require synchronized reset release (check LOCKED_O -> rst_n)")
build = read("scripts/build_vivado.tcl")
check(re.search(r"get_timing_paths|SLACK|WNS",build),"require build slack gate")
xdc = read("constr/ax7020_img_proc.xdc")
check(not re.search(r"set_false_path -to \[get_cells -quiet",xdc),"require checked false-path matches")
jtag = read("scripts/run_jtag.tcl")
check(re.search(r"file isfile.*fpga -file.*\n\s*ps7_init\s+ps7_post_config.*dow \$elf\s+con",jtag,re.S),
      "JTAG artifact guard and PS launch order")
vhd = read("ip/rgb2dvi_v1_3/src/rgb2dvi.vhd")
check(all(f"pDataOut({i}) <= vid_pData({8*i+7} downto {8*i})" in vhd for i in range(3)),
      "RGB lanes 2/1/0")
check("RBG order" not in vhd,"require RGB lane comment (check stale RBG)")
main = read("sw/src/main.c")
check(not re.search(r"c == 'h'.*?menu\(\);\s*else if.*?update\(\);",main,re.S),
      "require help to skip update")

base = Path("build/vivado")
timing = base/"reports/timing_summary.rpt"
if timing.exists():
    report = read(timing)
    fields = re.search(r"^\s*WNS\(ns\).*\n.*\n(.*)",report,re.M)[1].split()
    slack = [float(fields[i]) for i in (0,4,8)]
    check(min(slack)>=0, f"routed WNS/WHS/WPWS ns={slack}")
    count = int(re.search(r"checking generated_clocks \((\d+)\)",report)[1])
    check(count==0,f"checking generated_clocks issues={count}", "BUG")
else:
    print("[SKIP] no timing summary")
log = base/"vivado.log"
if log.exists():
    text = read(log)
    hits = re.findall(r"Timing 38-249.*SerialClk",text)
    check(not hits,f"Timing 38-249 invalid SerialClk occurrences={len(hits)}", "BUG")
    reports = list(base.glob("*/*.runs/impl_1/*methodology_drc_routed.rpt"))
    if reports:
        text = read(max(reports,key=lambda p:p.stat().st_mtime))
    for code,description in [("TIMING-36","invalid generated clock"),
                             ("TIMING-30", "sub-optimal generated clock source"),
                             ("TIMING-9","unknown CDC"),
                             ("TIMING-18","missing IO delays"),("DPIR-1","asynchronous driver")]:
        row = re.search(rf"\| {code}\s*\|[^\n]+?\|\s*(\d+)\s*\|",text)
        count = int(row[1]) if row else len(re.findall(rf"\b{code}\b",text))
        check(count==0,f"{code} {description} reported={count}",
              "BUG" if code in ("TIMING-36", "TIMING-30") else "WARN")
else:
    print("[SKIP] no Vivado log")
