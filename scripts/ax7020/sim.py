import shutil
import sys
from .env import REPO_ROOT, invoke, require_tool, find_verilator, is_windows


def sources_for(tb):
    rtl = REPO_ROOT / "rtl"
    return [*sorted((rtl / "third_party").glob("*.v")), rtl / "img_proc_top.v", tb]


def simulate_verilator(verilator_path, work, tb, top, log, *, verify=False):
    obj = f"{top}.obj"
    invoke(
        verilator_path,
        [
            "--binary",
            "--timing",
            "-j",
            "4",
            "-Wno-fatal",
            "--top-module",
            top,
            "--Mdir",
            obj,
            *sources_for(tb),
        ],
        work,
        log_file=work / f"{top}.build",
        stream=not verify,
    )
    binary = work / obj / (f"V{top}.exe" if is_windows() else f"V{top}")
    return invoke(binary, [], work, log_file=log, stream=not verify)


def simulate(directory, work, tb, snapshot, log, *, verify=False):
    sources = sources_for(tb)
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
    sims = ("xsim", "verilator") if args.simulator == "both" else (args.simulator,)
    tb = REPO_ROOT / "sim/tb_img_proc.v"
    for name in sims:
        work = out / f"{name}_work"
        work.mkdir(exist_ok=True)
        shutil.copy2(out / "test_input.hex", work)
        log = out / f"{name}.log"
        if name == "verilator":
            tool = find_verilator()
            if not tool:
                raise RuntimeError("verilator unavailable")
            output = simulate_verilator(tool, work, tb, tb.stem, log)
        else:
            output = simulate(args.vivado_dir, work, tb, "img_sim", log)
        if "TIMING_PASS" not in output.splitlines():
            if "PASS timing" not in output.splitlines():
                raise RuntimeError(f"Timing check failed, see {log}")
            with log.open("a", encoding="utf-8") as handle:
                handle.write("\nTIMING_PASS\n")
        for mode in ("bypass", "gray", "equ", "sobel", "split_sobel"):
            shutil.copy2(work / f"out_{mode}.hex", out)
        check_results.main()
