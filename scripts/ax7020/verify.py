import io
import os
import sys
from contextlib import redirect_stdout
from runpy import run_path
from .env import (
    REPO_ROOT,
    find_tool,
    find_verilator,
    find_c_compiler,
    is_windows,
    invoke,
    run_command,
)
from .sim import simulate, simulate_verilator


def print_checks(output):
    for line in output.splitlines():
        if line.startswith(
            ("[PASS]", "[WARN]", "[BUG]", "Histogram sample", "Color sample")
        ):
            print(line)


def host_tests(src, work):
    cc = find_c_compiler()
    if not cc:
        print("[SKIP] C compiler unavailable (host firmware tests skipped)")
        return
    sw = REPO_ROOT / "sw/src"
    binary = work / ("test_sw.exe" if is_windows() else "test_sw")
    sources = [
        src / "test_sw.c",
        sw / "dynclk/dynclk.c",
        sw / "display_ctrl/display_ctrl.c",
    ]
    msvc = cc.stem.lower() == "cl"
    includes = [
        arg
        for folder in (src / "sw_stubs", sw, sw / "display_ctrl", sw / "dynclk")
        for arg in ("/I" if msvc else "-I", folder)
    ]
    if msvc:
        args = ["/nologo", "/W3", *includes, *sources, f"/Fe:{binary}"]
    else:
        args = [
            *includes,
            "-Wall",
            "-Wextra",
            "-Wno-pointer-to-int-cast",
            *sources,
            "-lm",
            "-o",
            binary,
        ]
    invoke(cc, args, work, log_file=work / "test_sw.build", stream=False)
    result = run_command([binary], cwd=work, stream=False, timeout=10)
    print_checks(result.stdout)
    if result.returncode:
        print(f"[BUG] host firmware tests exited with {result.returncode}")


def suite(directory, work):
    src = REPO_ROOT / "sim/verify"
    verilator = find_verilator()
    xvlog = find_tool("xvlog", custom_dir=directory)
    sims = []
    for name, tool in (("verilator", verilator), ("xsim", xvlog)):
        if tool:
            sims.append(name)
        else:
            print(f"[SKIP] {name} unavailable")
    if not sims:
        raise RuntimeError(
            "No Verilog simulator found (need verilator and/or Vivado xsim)"
        )
    functional = run_path(str(src / "check_functional.py"))
    functional["generate"]()
    for case in ("functional", "stress"):
        top = "tb_" + case
        for name in sims:
            folder = work / name
            folder.mkdir(exist_ok=True)
            log = folder / f"{top}.log"
            runner, tool = (
                (simulate_verilator, verilator)
                if name == "verilator"
                else (simulate, directory)
            )
            output = runner(tool, folder, src / f"{top}.v", top, log, verify=True)
            if f"DONE {case}" not in output:
                raise RuntimeError(f"Incomplete {case}, see {log}")
            print(f"[PASS] {name} {case} completed")
            if case == "stress":
                print_checks(output)
        if case == "functional":
            functional["verify_simulators"](sims)
    host_tests(src, work)
    audit = run_path(str(src / "audit_hw_build.py"))
    audit["run_audit"](xvlog_path=xvlog, verilator_path=verilator)
    result = run_command(
        [sys.executable, "-m", "unittest", "discover", "-s", REPO_ROOT / "tests"],
        cwd=REPO_ROOT,
        env=dict(os.environ, PYTHONPATH=str(REPO_ROOT / "scripts")),
        timeout=30,
        stream=False,
        log_file=work / "unittest.log",
    )
    if result.returncode:
        print("[BUG] python CLI unit tests failed", result.stdout)
    else:
        print("[PASS] python CLI unit tests")


def run(args):
    work = REPO_ROOT / "build/verify"
    work.mkdir(parents=True, exist_ok=True)
    buffer = io.StringIO()
    try:
        with redirect_stdout(buffer):
            suite(args.vivado_dir, work)
    except (RuntimeError, OSError, ValueError) as exc:
        print(f"[ERROR] {exc}", file=buffer)
        raise
    finally:
        report = buffer.getvalue()
        passes, bugs, warnings, skips = [
            sum(line.startswith(f"[{tag}]") for line in report.splitlines())
            for tag in ("PASS", "BUG", "WARN", "SKIP")
        ]
        report += (
            f"PASS   BUG    WARN   SKIP\n{passes:<7}{bugs:<7}{warnings:<7}{skips}\n"
        )
        (work / "report.txt").write_text(report, encoding="utf-8", newline="\n")
        print(report, end="")
    return int((args.strict and bugs > 0) or (args.require_all and skips > 0))
