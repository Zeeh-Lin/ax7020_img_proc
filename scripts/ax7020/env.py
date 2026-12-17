import os
import shutil
import sys
import subprocess
from contextlib import nullcontext
from pathlib import Path
from typing import Mapping, Sequence

REPO_ROOT = Path(__file__).resolve().parents[2]


def is_windows(platform: str | None = None) -> bool:
    return (platform or sys.platform).startswith("win")


def version_bins(roots, family):
    bins = {}
    for root in roots:
        for path in root.glob(f"*/{family}/bin"):
            bins[path] = path.parents[1].name
        for path in root.glob(f"{family}/*/bin"):
            bins[path] = path.parent.name
    return sorted(bins, key=bins.get, reverse=True)


def find_tool(
    name: str,
    *,
    tool_family: str = "vivado",
    custom_dir: Path | None = None,
    env: Mapping[str, str] | None = None,
    platform: str | None = None,
) -> Path | None:
    env = os.environ if env is None else env
    windows = is_windows(platform)
    names = [
        name + suffix for suffix in ((".bat", ".exe", ".cmd", "") if windows else ("",))
    ]
    family = tool_family.capitalize()

    def search(dirs):
        for directory in dirs:
            for exe in names:
                path = directory / exe
                if path.is_file() and (windows or os.access(path, os.X_OK)):
                    return path.absolute()
        return None

    def configured():
        if custom_dir:
            yield Path(custom_dir)
            yield Path(custom_dir) / "bin"
        home = env.get("XILINX_" + tool_family.upper())
        if home:
            yield Path(home) / "bin"
        for key in ("XILINX_HOME", "XILINX_ROOT"):
            if env.get(key):
                root = Path(env[key])
                yield root / family / "bin"
                yield from version_bins([root], family)
        if name == "xsdb" and env.get("XILINX_VIVADO"):
            yield Path(env["XILINX_VIVADO"]) / "bin"

    found = search(configured())
    if found:
        return found
    for exe in names:
        match = shutil.which(exe, path=env.get("PATH", ""))
        if match:
            return Path(match).absolute()
    if windows and os.name != "nt" and env.get("PATH"):
        found = search(map(Path, env["PATH"].split(os.pathsep)))
        if found:
            return found
    roots = (
        ("C:/Xilinx", "C:/AMD", "D:/Xilinx")
        if windows
        else ("/opt/xilinx", "/opt/Xilinx", "/tools/Xilinx")
    )
    return search(version_bins(map(Path, roots), family))


def _host_tool(key, names, env, platform):
    env = os.environ if env is None else env
    search_path = env.get("PATH", "")
    if env.get(key):
        override = Path(env[key])
        if override.is_file():
            return override.absolute()
        if override.is_dir():
            for name in names:
                if (override / name).is_file():
                    return (override / name).absolute()
        else:
            names = (str(override), *names)
    for name in names:
        match = shutil.which(name, path=search_path)
        if match:
            return Path(match).absolute()
        if is_windows(platform) and os.name != "nt" and search_path:
            for directory in search_path.split(os.pathsep):
                candidate = Path(directory) / name
                if candidate.is_file():
                    return candidate.absolute()
    return None


def find_verilator(*, env=None, platform=None) -> Path | None:
    names = ("verilator.exe", "verilator") if is_windows(platform) else ("verilator",)
    return _host_tool("VERILATOR", names, env, platform)


def find_c_compiler(*, env=None, platform=None) -> Path | None:
    names = (
        ("gcc.exe", "clang.exe", "cl.exe", "gcc", "clang", "cl")
        if is_windows(platform)
        else ("gcc", "clang", "cc")
    )
    return _host_tool("CC", names, env, platform)


def require_tool(name, **kwargs) -> Path:
    path = find_tool(name, **kwargs)
    if not path:
        raise FileNotFoundError(
            f"{name} missing. Source settings64.sh on Linux, use the Vivado/Vitis Command Prompt on Windows, or set XILINX_VIVADO / XILINX_VITIS."
        )
    return path


def build_tool_env(
    tool_path: Path,
    base_env: Mapping[str, str] | None = None,
    extra: Mapping[str, str] | None = None,
) -> dict[str, str]:
    env = dict(os.environ if base_env is None else base_env)
    env.update(extra or {})
    env["PATH"] = os.pathsep.join(
        filter(None, [str(tool_path.parent), env.get("PATH")])
    )
    return env


def run_command(
    cmd: Sequence[str | Path],
    *,
    cwd: Path | None = None,
    env: Mapping[str, str] | None = None,
    log_file: Path | None = None,
    stream: bool = True,
    timeout: float | None = None,
) -> subprocess.CompletedProcess[str]:
    args = list(map(str, cmd))
    lines = []
    if log_file:
        log_file.parent.mkdir(parents=True, exist_ok=True)
    with (
        log_file.open("w", encoding="utf-8", newline="\n")
        if log_file
        else nullcontext()
    ) as log:
        with subprocess.Popen(
            args,
            cwd=cwd,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            encoding="utf-8",
            errors="replace",
        ) as proc:
            try:
                output = (
                    proc.stdout
                    if timeout is None
                    else [proc.communicate(timeout=timeout)[0]]
                )
            except subprocess.TimeoutExpired as exc:
                proc.kill()
                proc.stdout.close()
                raise RuntimeError(f"{args[0]} timed out after {timeout}s") from exc
            for line in output:
                lines.append(line)
                if stream:
                    print(line, end="", flush=True)
                if log:
                    log.write(line)
    return subprocess.CompletedProcess(args, proc.returncode, "".join(lines))


def invoke(tool, args, cwd, *, extra=None, log_file=None, stream=True):
    result = run_command(
        [tool, *args],
        cwd=cwd,
        env=build_tool_env(tool, extra=extra),
        log_file=log_file,
        stream=stream,
    )
    if result.returncode:
        tail = "" if stream else result.stdout[-1500:]
        raise RuntimeError(f"{tool.name} exited with {result.returncode}\n{tail}")
    return result.stdout
