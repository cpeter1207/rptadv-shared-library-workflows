"""The hosted media job checks isolated KVM access and publishes only final reports."""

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

    def preflight(
        self, expected, *, runner="github-hosted", arch="x86_64", uid=1001,
        device="char", access="rw", group="kvm", setpriv=True, qemu=True,
    ):
        command = self.script("Check hosted AMD64 speech prerequisites")
        # Keep the step's decisions, but never use the host's tools, devices or users.
        command = command.replace("uname -m", f"echo {arch}").replace("id -u", f"echo {uid}")
        command = command.replace("/usr/bin/stat -c %G /dev/kvm", f"echo {group}")
        command = command.replace("test -x /usr/bin/setpriv", "true" if setpriv else "false")
        command = command.replace("test -x /usr/bin/qemu-system-x86_64", "true" if qemu else "false")
        if device in ("char", "link"):
            command = command.replace("test -c /dev/kvm", "true")
        for bit in "rw":
            command = command.replace(f"test -{bit} /dev/kvm", "true" if bit in access else "false")
        command = command.replace("/dev/kvm", "./device")
        self.assertNotIn("/usr/bin/", command)
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            if device == "file":
                (root / "device").touch()
            elif device == "link":
                (root / "device").symlink_to("missing")
            output = root / "output"
            output.touch()
            result = subprocess.run(
                ["/bin/bash", "-ec", 'sudo() { echo "$*" >> called; }' + "\n" + command],
                cwd=work,
                env=dict(PATH=work, RUNNER_ENVIRONMENT=runner, GITHUB_OUTPUT=str(output)),
                capture_output=True, text=True,
            )
            self.assertEqual((root / "called").exists(), expected == "qemu", result.stderr)
            if expected in ("direct", "kvm"):
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(output.read_text().splitlines(), [f"access={expected}"])
            else:
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f"::error::speech preflight {expected}", result.stderr.splitlines())
                self.assertEqual(output.read_text(), "")

    def test_no_install_without_kvm(self):
        command = self.script("Check hosted AMD64 speech prerequisites")
        for flag in ("-c", "! -L", "-r", "-w"):
            self.assertIn(f"test {flag} /dev/kvm", command)
        self.assertIn("/usr/bin/qemu-system-x86_64", command)
        self.assertNotRegex(
            command, r"\b(chmod|usermod|setfacl|modprobe|chown|chgrp|groupadd|gpasswd)\b"
        )
        for device in ("missing", "file", "link"):
            with self.subTest(device=device):
                self.preflight("device", device=device, uid=0, qemu=False)

    def test_runner_arch_and_user_rejected_before_install(self):
        self.preflight("runner", runner="self-hosted", arch="aarch64", qemu=False)
        self.preflight("arch", arch="aarch64", device="missing", qemu=False)
        self.preflight("user", uid=0, access="", group="other", qemu=False)

    def test_temporary_group_only_when_direct_access_is_missing(self):
        self.preflight("direct", group="other", setpriv=False)
        for access in ("r", "w", ""):
            with self.subTest(access=access):
                self.preflight("kvm", access=access)
        self.preflight("group", access="", group="other", setpriv=False, qemu=False)
        self.preflight("setpriv", access="", setpriv=False, qemu=False)

    def test_failed_qemu_install_never_reports_access(self):
        self.preflight("qemu", qemu=False)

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
