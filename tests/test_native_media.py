"""Only the approved public media job can opt into its offline fixture."""

import os
import re
import socket
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path

WORKFLOWS = Path(__file__).resolve().parents[1] / ".github/workflows"
QUALITY = (WORKFLOWS / "quality.yml").read_text()
RELEASE = (WORKFLOWS / "release.yml").read_text()


class NativeMedia(unittest.TestCase):
    def test_only_public_media_selects_the_pinned_source_builder(self):
        pins = set()
        for workflow, count in ((QUALITY, 2), (RELEASE, 1)):
            self.assertRegex(
                workflow,
                r"native_media:\n        type: boolean\n"
                r"        description: [^\n]+\n        default: false",
            )
            self.assertIn("inputs.native_media && 'media' || 'default'", workflow)
            refs = re.findall(
                r"repository: cpeter1207/rptadv-shared-library-workflows\n"
                r"          ref: \$\{\{ inputs.native_media && '([a-f0-9]{40})' \|\| 'main' \}\}",
                workflow,
            )
            self.assertEqual(len(refs), count)
            pins.update(refs)
            self.assertEqual(
                workflow.count("persist-credentials: ${{ !inputs.native_media }}"),
                2 * count,
            )
            steps = workflow.split("      - name: Prepare signed media providers")[1:]
            self.assertEqual(len(steps), count)
            for section in steps:
                step = section.split("      - name:", 1)[0]
                self.assertIn("if: inputs.native_media", step)
                self.assertIn("github.repository == 'cpeter1207/rpt-advanced-media'", step)
                self.assertIn("github.event.repository.visibility == 'public'", step)
                if workflow == QUALITY:
                    self.assertIn("inputs.quality_image == '' && !inputs.native_docker_socket", step)
                self.assertIn(
                    'test "$PUBLIC_MEDIA" = true\n'
                    '          bash workflow-tools/tools/prepare-media-quality-image.sh',
                    step,
                )
        self.assertEqual(len(pins), 1)
        self.assertIn("NATIVE_MEDIA: ${{ inputs.native_media }}", QUALITY)
        self.assertEqual(QUALITY.count("make coverage\n"), 1)
        self.assertNotIn("make platform-verify", RELEASE)
        self.assertIn("DEB_BUILD_OPTIONS=nocheck", RELEASE)

    def test_native_job_checks_isolation_before_one_platform_run(self):
        step = QUALITY.split("      - name: Build, test, package, and verify staged installation\n", 1)[1]
        script = textwrap.dedent(step.split("        run: |\n", 1)[1].split("      - name:", 1)[0])
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            launcher = root / "workflow-tools/tools/run-in-quality-container.sh"
            launcher.parent.mkdir(parents=True)
            launcher.write_text('shift 2\nexec "$@"\n')
            for tool, body in {
                "dpkg": "echo amd64",
                "id": 'echo "$TEST_ID"',
                "ls": 'case "$2" in /sys/class/net) echo "$NET";; /usr/share/rpt-advanced/voices) echo "$VOICE";; *) exit 1;; esac',
                "make": 'echo "$* ${RPTADV_TEST_OFFLINE_PUBLIC_AMY_ONLY-unset}"',
            }.items():
                path = root / tool
                path.write_text("#!/bin/sh\n" + body + "\n")
                path.chmod(0o755)
            # Use isolated fixture paths even when the runner itself has a bus.
            script = script.replace("/run/docker.sock", "./docker.sock").replace(
                "/run/dbus/system_bus_socket", "./system_bus_socket"
            )
            base = dict(
                PATH=f"{root}:{os.defpath}", GITHUB_WORKSPACE=work, EXPECTED_ARCH="amd64",
                QUALITY_IMAGE="shared-quality:local", NATIVE_MEDIA="true",
                TEST_ID="1000", NET="lo", VOICE="amy-low",
            )
            for name in ("docker.sock", "system_bus_socket"):
                with self.subTest(socket=name), socket.socket(socket.AF_UNIX) as sock:
                    sock.bind(str(root / name))
                    result = subprocess.run(
                        ["bash", "-ec", script], cwd=root, env=base,
                        capture_output=True, text=True,
                    )
                    self.assertNotEqual(result.returncode, 0)
                    self.assertEqual(result.stdout, "")
                (root / name).unlink()

            for changes, permission in (
                ({}, "approved"),
                ({"NATIVE_MEDIA": "false", "NET": "eth0"}, "unset"),
                ({"NET": "lo eth0"}, None),
                ({"TEST_ID": "0"}, None),
                ({"VOICE": "amy-low other"}, None),
                ({"EXPECTED_ARCH": "wrong"}, None),
            ):
                with self.subTest(changes=changes):
                    run = subprocess.run(
                        ["bash", "-ec", script], cwd=root, env=base | changes,
                        capture_output=True, text=True,
                    )
                    if permission is None:
                        self.assertNotEqual(run.returncode, 0)
                        self.assertEqual(run.stdout, "")
                    else:
                        self.assertEqual(run.returncode, 0, run.stderr)
                        self.assertEqual(
                            run.stdout, f"platform-verify QUALITY_IMAGE=shared-quality:local {permission}\n"
                        )
