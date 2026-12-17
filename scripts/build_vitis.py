"""Rebuild the standalone Cortex-A9 application with vitis -s."""
from pathlib import Path
import shutil
import vitis

root = Path(__file__).resolve().parents[1]
out = root / "build/vitis"
ws = out / "ws"
xsa = root / "build/vivado/design_1_wrapper.xsa"
if not xsa.is_file():
    raise FileNotFoundError(xsa)
out.mkdir(parents=True, exist_ok=True)
elf = out / "ax7020_img_proc.elf"
init = out / "ps7_init.tcl"
for artifact in (elf, init):
    artifact.unlink(missing_ok=True)
if ws.exists():
    try:
        shutil.rmtree(ws)
    except OSError as exc:
        raise RuntimeError(f"Cannot remove {ws}. Close Vitis and any processes locking workspace files.") from exc

client = vitis.create_client()
try:
    client.set_workspace(path=ws.as_posix())
    platform = client.create_platform_component(
        name="ax7020_plat", hw_design=xsa.as_posix(), cpu="ps7_cortexa9_0",
        os="standalone", domain_name="standalone_a9_0")
    platform.build()
    plat = ws / "ax7020_plat"
    xpfm, = (plat / "export").rglob("ax7020_plat.xpfm")
    name = "ax7020_img_proc_app"
    app = client.create_app_component(name=name, platform=xpfm.as_posix(),
                                      domain="standalone_a9_0")
    # The 2026.2 importer drops subdirectories in USER_COMPILE_SOURCES.
    src = root / "sw/src"
    shutil.copytree(src, ws / name / "src", dirs_exist_ok=True)
    nested = [p.relative_to(src).as_posix() for p in sorted(src.glob("*/*.c"))]
    app.set_app_config(key="USER_COMPILE_SOURCES", values=nested)
    app.set_app_config(key="USER_LINK_LIBRARIES", values="m")
    app.build()
    binary, = (ws / name).rglob(name + ".elf")
    setup, = (plat / "hw").rglob("ps7_init.tcl")
    shutil.copy2(setup, init)
    shutil.copy2(binary, elf)
finally:
    vitis.dispose()
