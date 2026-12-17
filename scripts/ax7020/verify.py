import io
from contextlib import redirect_stdout
from runpy import run_path
from .env import REPO_ROOT, require_tool
from .sim import simulate


def suite(directory, work):
    src = REPO_ROOT / "sim/verify"
    functional = run_path(str(src / "check_functional.py"))
    functional["generate"]()
    for case in ("functional", "stress"):
        top = "tb_" + case
        log = work / f"{top}.log"
        output = simulate(directory, work, src / f"{top}.v", top, log, verify=True)
        if f"DONE {case}" not in output:
            raise RuntimeError(f"Incomplete {case}, see {log}")
        print(f"[PASS] xsim {case} completed")
        if case == "functional":
            functional["verify_simulators"](["xsim"])
        else:
            for line in output.splitlines():
                if line.startswith(("[PASS]", "[WARN]", "[BUG]", "Histogram sample")):
                    print(line)
    audit = run_path(str(src / "audit_hw_build.py"))
    audit["run_audit"](xvlog_path=require_tool("xvlog", custom_dir=directory))


def run(args):
    work = REPO_ROOT / "build/verify/xsim"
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
        passes, bugs, warnings = [
            sum(line.startswith(f"[{tag}]") for line in report.splitlines())
            for tag in ("PASS", "BUG", "WARN")
        ]
        report += f"PASS   BUG    WARN\n{passes:<7}{bugs:<7}{warnings}\n"
        (work.parent / "report.txt").write_text(report, encoding="utf-8", newline="\n")
        print(report, end="")
    return int(args.strict and bugs > 0)
