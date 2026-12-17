from .env import REPO_ROOT, invoke, require_tool


def run(args):
    tool = require_tool("vitis", tool_family="vitis", custom_dir=args.vitis_dir)
    config = REPO_ROOT / "build/vitis/.config"
    config.mkdir(parents=True, exist_ok=True)
    invoke(
        tool,
        ["-s", REPO_ROOT / "scripts/build_vitis.py"],
        config.parent,
        extra={"XILINX_VITIS_DATA_DIR": str(config)},
    )
