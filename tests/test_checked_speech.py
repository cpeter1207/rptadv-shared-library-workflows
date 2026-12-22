"""Exercise the checked speech caller with isolated guest and launcher stubs."""

import os
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path

QUALITY = (
    Path(__file__).resolve().parents[1] / ".github/workflows/quality.yml"
).read_text()
CHECKED = "Run checked speech in isolated AMD64 guests"
PIN = "ac12" * 16

PREPARE = """\
set -eu
echo prepare >> "$CALLS"
test "$#" = 1
case "$1" in "$RUNNER_TEMP"/*) ;; *) exit 1 ;; esac
mkdir -p "$1"
printf '%s\\n' "$1" > "$1/boot.sha256"
printf '%s\\n' "$TEST_PIN"
"""

LAUNCH = """\
set -eu
echo launch >> "$CALLS"
test "$#" = 3
test "$1" = shared-quality:local
test "$2" = "$GITHUB_WORKSPACE/production"
test "$3" = --checked-speech
test "$RPTADV_CONTAINER_PROFILE" = media
test "$RPTADV_CONTAINER_PULL" = 0
test "$RPTADV_CONTAINER_DOCKER_SOCKET" = 0
test "$RPTADV_SPEECH_BASE_SHA256" = "$TEST_PIN"
test "$(cat "$RPTADV_SPEECH_BASE/boot.sha256")" = "$RPTADV_SPEECH_BASE"
echo admitted >> "$CALLS"
exit "$LAUNCH_STATUS"
"""


class CheckedSpeech(unittest.TestCase):
    def step(self, name):
        header = f"      - name: {name}\n"
        self.assertEqual(QUALITY.count(header), 1, f"expected one {name} step")
        return QUALITY.partition(header)[2].partition("      - name:")[0]

    def test_replaces_only_the_media_amd64_suite_and_report(self):
        checked = self.step(CHECKED)
        self.assertIn("        if: inputs.native_media && matrix.arch == 'amd64'\n", checked)
        self.assertIn(
            "        if: ${{ !inputs.native_media || matrix.arch != 'amd64' }}\n",
            self.step("Build, test, package, and verify staged installation"),
        )
        self.assertIn(
            "        if: matrix.arch == 'amd64' && !inputs.native_media\n",
            self.step("Require full production line and branch coverage"),
        )
        self.assertEqual(QUALITY.count("--checked-speech"), 1)
        self.assertEqual(QUALITY.count("make platform-verify"), 1)
        self.assertEqual(QUALITY.count("make coverage"), 1)

    def test_one_launch_only_after_valid_preparation_and_cleanup_on_failure(self):
        step = self.step(CHECKED)
        self.assertIn(
            "  RPTADV_CONTAINER_PROFILE: ${{ inputs.native_media && 'media' || 'default' }}\n",
            QUALITY,
        )
        self.assertIn("          QUALITY_IMAGE: shared-quality:local\n", step)
        self.assertIn("          RPTADV_CONTAINER_PULL: '0'\n", step)
        self.assertIn("        run: |\n", step)
        script = textwrap.dedent(step.partition("        run: |\n")[2])
        for pin, status in ((PIN, 0), ("z" * 64, 0), (PIN[:-1], 0), (PIN, 23)):
            with self.subTest(pin=pin, status=status), tempfile.TemporaryDirectory() as work:
                root = Path(work)
                tools = root / "workflow-tools/tools"
                tools.mkdir(parents=True)
                (tools / "prepare-speech-guest.sh").write_text(PREPARE)
                (tools / "run-in-quality-container.sh").write_text(LAUNCH)
                (root / "production").mkdir()
                scratch = root / "runner temp"
                scratch.mkdir()
                calls = root / "calls"
                result = subprocess.run(
                    ["bash", "-eo", "pipefail", "-c", script],
                    cwd=root,
                    env=dict(
                        PATH=os.defpath, GITHUB_WORKSPACE=work, RUNNER_TEMP=str(scratch),
                        QUALITY_IMAGE="shared-quality:local", RPTADV_CONTAINER_PROFILE="media",
                        RPTADV_CONTAINER_PULL="0", TEST_PIN=pin, LAUNCH_STATUS=str(status),
                        CALLS=str(calls),
                    ),
                    capture_output=True, text=True,
                )
                self.assertEqual(result.returncode == 0, pin == PIN and status == 0, result.stderr)
                expected = ["prepare", "launch", "admitted"] if pin == PIN else ["prepare"]
                self.assertTrue(calls.exists(), result.stderr)
                self.assertEqual(calls.read_text().splitlines(), expected, result.stderr)
                self.assertEqual(list(scratch.iterdir()), [])
