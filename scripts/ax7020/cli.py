import argparse
import platform
import shutil
import sys
from pathlib import Path
from . import vivado, vitis, jtag, sim, verify
from .env import REPO_ROOT, find_tool, find_verilator, find_c_compiler

TARGETS = ("sim", "verify", "vivado", "vitis")


def doctor(args):
    print(platform.platform(), "Python", platform.python_version(), REPO_ROOT)
    missing = False
    for family, names in [
        ("vivado", ("vivado", "xvlog", "xelab", "xsim")),
        ("vitis", ("vitis", "xsdb")),
    ]:
        for name in names:
            path = find_tool(
                name, tool_family=family, custom_dir=getattr(args, family + "_dir")
            )
            print(name, path or "[MISSING]")
            missing |= path is None
    print("verilator", find_verilator() or "[SKIP] optional")
    print("C compiler", find_c_compiler() or "[SKIP] optional")
    return int(missing)


def clean(args):
    build = REPO_ROOT / "build"
    targets = TARGETS if args.target == "all" else (args.target,)
    for target in targets:
        path = build / target
        if target not in TARGETS or path.is_symlink() or path.resolve() != path:
            raise RuntimeError(f"Unsafe clean target {path}")
        if path.exists():
            shutil.rmtree(path)


def main(argv=None):
    parser = argparse.ArgumentParser(prog="ax7020")
    commands = parser.add_subparsers(required=True)
    for name, handler in [
        ("doctor", doctor),
        ("sim", sim.run),
        ("build-vivado", vivado.run),
        ("build-vitis", vitis.run),
        ("verify", verify.run),
        ("jtag", jtag.run),
        ("clean", clean),
    ]:
        sub = commands.add_parser(name)
        sub.set_defaults(handler=handler)
        if name in ("doctor", "sim", "verify", "build-vivado"):
            sub.add_argument("--vivado-dir", type=Path)
        if name in ("doctor", "build-vitis", "jtag"):
            sub.add_argument("--vitis-dir", type=Path)
        if name == "build-vivado":
            sub.add_argument("--validate", action="store_true")
            sub.add_argument("--jobs", type=int, default=8)
        if name == "sim":
            sub.add_argument(
                "--simulator", choices=("xsim", "verilator", "both"), default="xsim"
            )
        if name == "verify":
            sub.add_argument("--require-all", action="store_true")
            sub.add_argument("--strict", action="store_true")
        if name == "clean":
            sub.add_argument("--target", choices=("all", *TARGETS), default="all")
    args = parser.parse_args(argv)
    if getattr(args, "jobs", 1) < 1:
        parser.error("--jobs must be positive")
    try:
        return args.handler(args) or 0
    except (OSError, RuntimeError, ValueError) as exc:
        print(f"ax7020: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
