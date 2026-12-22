"""The hosted media job keeps existing KVM access and publishes only final reports."""

import os
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path

WORKFLOW = (
    Path(__file__).resolve().parents[1] / ".github/workflows/quality.yml"
).read_text()
GUARD = "if: inputs.native_media && matrix.arch == 'amd64'"


class GuestRunner(unittest.TestCase):
    def script(self, title):
        prefix = f"      - name: {title}\n"
        self.assertEqual(WORKFLOW.count(prefix), 1)
        step = WORKFLOW.split(prefix)[1].split("      - name:")[0]
        self.assertIn(GUARD, step)
        self.assertIn("        run: |\n", step)
        return textwrap.dedent(step.split("        run: |\n")[1])

    def test_no_install_without_kvm(self):
        command = self.script("Check hosted AMD64 speech prerequisites")
        self.assertIn("test -c /dev/kvm", command)
        self.assertIn("test -r /dev/kvm", command)
        self.assertIn("test -w /dev/kvm", command)
        self.assertIn("/usr/bin/qemu-system-x86_64", command)
        self.assertNotRegex(command, r"\b(chmod|usermod|setfacl|modprobe|chown)\b")
        with tempfile.TemporaryDirectory() as work:
            tool = Path(work) / "sudo"
            tool.write_text("#!/bin/sh\ntouch called\nexit 1\n")
            tool.chmod(0o755)
            result = subprocess.run(
                ["bash", "-ec", command.replace("/dev/kvm", "./missing")],
                cwd=work,
                env=dict(PATH=f"{work}:{os.defpath}", RUNNER_ENVIRONMENT="github-hosted"),
                capture_output=True,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse((Path(work) / "called").exists())

    def test_no_raw_partial_or_aliased_artifacts(self):
        command = self.script("Verify checked media report inventory")
        self.assertIn(
            "always() && matrix.arch == 'amd64' && (!inputs.native_media || success())",
            WORKFLOW,
        )
        with tempfile.TemporaryDirectory() as work:
            coverage = Path(work) / "production/build/coverage"
            (coverage / "worker").mkdir(parents=True)
            reports = (
                "production.json", "production.txt", "verified.sha256",
                "fixture-digests.txt", "paired.sha256", "source.sha256",
                "worker/inputs.sha256", "worker/rust.commands.log",
                "worker/rust.json", "worker/verified.sha256",
            )
            for name in reports:
                (coverage / name).write_text("report")

            def verify():
                return subprocess.run(
                    ["bash", "-ec", command],
                    cwd=work,
                    env=dict(PATH=os.defpath, GITHUB_WORKSPACE=work),
                    capture_output=True,
                ).returncode

            self.assertEqual(verify(), 0)
            for extra in ("pair.tar", "worker/.partial.profraw", "worker/cache.tmp"):
                path = coverage / extra
                path.write_text("unexpected")
                self.assertNotEqual(verify(), 0)
                path.unlink()
            target = coverage / "worker/rust.json"
            target.unlink()
            self.assertNotEqual(verify(), 0)
            target.symlink_to(coverage / "production.json")
            self.assertNotEqual(verify(), 0)
