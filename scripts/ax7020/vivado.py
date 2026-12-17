from .env import REPO_ROOT, invoke, require_tool


def run(args):
    tool = require_tool("vivado", custom_dir=args.vivado_dir)
    out = REPO_ROOT / "build/vivado"
    out.mkdir(parents=True, exist_ok=True)
    options = [
        "-mode",
        "batch",
        "-nojournal",
        "-log",
        out / "vivado.log",
        "-source",
        REPO_ROOT / "scripts/build_vivado.tcl",
    ]
    if args.validate:
        options.extend(["-tclargs", "validate"])
    invoke(tool, options, out, extra={"VIVADO_JOBS": str(args.jobs)})
