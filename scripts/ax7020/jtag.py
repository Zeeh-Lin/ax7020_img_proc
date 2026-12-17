from .env import REPO_ROOT, invoke, require_tool


def run(args):
    tool = require_tool("xsdb", tool_family="vitis", custom_dir=args.vitis_dir)
    invoke(tool, ["scripts/run_jtag.tcl"], REPO_ROOT)
