import io
import os
import runpy
import sys
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from ax7020 import cli, env


class CliTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()

    def tool(self, name):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.touch()
        path.chmod(0o755)
        return path

    def test_linux(self):
        self.tool("Vivado/2024.1/bin/vivado")
        latest = self.tool("Vivado/2026.2/bin/vivado")
        settings = {"XILINX_HOME": str(self.root)}
        self.assertEqual(
            env.find_tool("vivado", env=settings, platform="linux"), latest
        )
        custom = self.tool("my installation/bin/vivado")
        self.assertEqual(
            env.find_tool(
                "vivado", env=settings, custom_dir=custom.parents[1], platform="linux"
            ),
            custom,
        )

    def test_windows(self):
        path = self.tool("bin/xsdb.bat")
        self.tool("bin/xsdb.exe")
        self.assertEqual(
            env.find_tool(
                "xsdb",
                tool_family="vitis",
                platform="win32",
                env={"XILINX_VIVADO": str(self.root)},
            ),
            path,
        )

    def test_build(self):
        with (
            patch.object(cli.vivado, "REPO_ROOT", self.root),
            patch.object(cli.vivado, "require_tool"),
            patch.object(cli.vivado, "invoke") as run,
        ):
            self.assertEqual(cli.main(["build-vivado", "--validate", "--jobs", "3"]), 0)
            self.assertEqual(run.call_args.args[1][-2:], ["-tclargs", "validate"])
            self.assertEqual(run.call_args.kwargs["extra"], {"VIVADO_JOBS": "3"})

    def test_clean(self):
        file = self.tool("build/sim/file")
        other = self.tool("build/vitis/file")
        with patch.object(cli, "REPO_ROOT", self.root):
            self.assertEqual(cli.main(["clean", "--target", "sim"]), 0)
        self.assertFalse(file.exists())
        self.assertTrue(other.exists())

    @unittest.skipIf(os.name == "nt", "symlinks may require privileges")
    def test_clean_link(self):
        outside = self.tool("other/sim/file")
        (self.root / "build").symlink_to(outside.parents[1])
        with patch.object(cli, "REPO_ROOT", self.root), self.assertRaises(RuntimeError):
            cli.clean(cli.argparse.Namespace(target="sim"))
        self.assertTrue(outside.exists())

    def test_host_tools(self):
        path = {"PATH": str(self.root)}
        self.assertIsNone(env.find_verilator(env=path))
        self.assertIsNone(env.find_c_compiler(env=path))
        gcc = self.tool("gcc.exe")
        verilator = self.tool("verilator.exe")
        self.assertEqual(env.find_c_compiler(env=path, platform="win32"), gcc)
        self.assertEqual(env.find_verilator(env=path, platform="win32"), verilator)
        custom = self.tool("custom")
        self.assertEqual(env.find_c_compiler(env=dict(path, CC=str(custom))), custom)
        self.assertEqual(
            env.find_verilator(env=dict(path, VERILATOR=str(custom))), custom
        )
        self.assertEqual(
            env.find_verilator(env={"VERILATOR": str(self.root)}, platform="win32"),
            verilator,
        )
        self.tool("clang")
        gcc = self.tool("gcc")
        self.assertEqual(env.find_c_compiler(env=path, platform="linux"), gcc)

    def test_timeout(self):
        with self.assertRaisesRegex(RuntimeError, "timed out"):
            env.run_command(
                [sys.executable, "-c", "import time; time.sleep(5)"], timeout=0.1
            )

    def test_audit(self):
        audit = runpy.run_path(str(env.REPO_ROOT / "sim/verify/audit_hw_build.py"))
        with (
            patch("shutil.which", return_value=None),
            redirect_stdout(io.StringIO()) as log,
        ):
            audit["run_audit"]()
        self.assertIn("[SKIP] verilator", log.getvalue())
        self.assertIn("[SKIP] xvlog", log.getvalue())
        self.assertIn("JTAG artifact guard", log.getvalue())

    def test_strict(self):
        with (
            patch.object(cli.verify, "REPO_ROOT", self.root),
            patch.object(
                cli.verify, "suite", side_effect=lambda *_: print("[BUG] example")
            ),
            redirect_stdout(io.StringIO()),
        ):
            self.assertEqual(cli.main(["verify", "--strict"]), 1)
            self.assertEqual(cli.main(["verify"]), 0)

    def test_require_all(self):
        with (
            patch.object(cli.verify, "REPO_ROOT", self.root),
            patch.object(
                cli.verify,
                "suite",
                side_effect=lambda *_: print("[PASS] ok\n[WARN] issue\n[SKIP] missing"),
            ),
            redirect_stdout(io.StringIO()),
        ):
            self.assertEqual(cli.main(["verify", "--strict"]), 0)
            self.assertEqual(cli.main(["verify", "--require-all"]), 1)
            report = (self.root / "build/verify/report.txt").read_text(encoding="utf-8")
            self.assertTrue(
                report.endswith("PASS   BUG    WARN   SKIP\n1      0      1      1\n")
            )

    def test_log(self):
        log = self.root / "log.txt"
        result = env.run_command(
            [sys.executable, "-c", "print(123)"], log_file=log, stream=False
        )
        self.assertEqual(log.read_text(encoding="utf-8"), result.stdout)
        self.assertEqual(result.stdout, "123\n")
