import shutil
import sys
from .env import REPO_ROOT, invoke, require_tool


def simulate(directory, work, tb, snapshot, log, *, verify=False):
    rtl = REPO_ROOT / "rtl"
    sources = [*sorted((rtl / "third_party").glob("*.v")), rtl / "img_proc_top.v", tb]
    if verify:
        sources.insert(0, "-sv")
    for name, args in [
        ("xvlog", sources),
        ("xelab", [tb.stem, "-s", snapshot]),
        ("xsim", [snapshot, "-runall"]),
    ]:
        tool = require_tool(name, custom_dir=directory)
        output = invoke(
            tool,
            args,
            work,
            log_file=log if name == "xsim" else work / f"{tb.stem}.{name}.log",
            stream=not verify,
        )
    return output


def run(args):
    sys.path.insert(0, str(REPO_ROOT))
    try:
        from sim import gen_test_img, check_results
    finally:
        sys.path.pop(0)
    gen_test_img.main()
    out = gen_test_img.OUT
    work = out / "xsim_work"
    work.mkdir(exist_ok=True)
    shutil.copy2(out / "test_input.hex", work)
    log = out / "xsim.log"
    output = simulate(
        args.vivado_dir, work, REPO_ROOT / "sim/tb_img_proc.v", "img_sim", log
    )
    if "TIMING_PASS" not in output.splitlines():
        if "PASS timing" not in output.splitlines():
            raise RuntimeError(f"Timing check failed, see {log}")
        with log.open("a", encoding="utf-8") as handle:
            handle.write("\nTIMING_PASS\n")
    for mode in ("bypass", "gray", "equ", "sobel", "split_sobel"):
        shutil.copy2(work / f"out_{mode}.hex", out)
    check_results.main()
