#!/usr/bin/env python3
"""Exercise the release build step's package handoff to artifact upload."""

import os
import re
import subprocess
import tempfile
import textwrap
from pathlib import Path

from stage_test_image_packages import ASTERISK_PACKAGES, PACKAGES


def main():
    """Verify release uploads and installed-image package staging."""
    installed_image = Path("containers/test.Dockerfile").read_text()
    assert "app-rpt-advanced" not in PACKAGES and "app-rpt-advanced" in ASTERISK_PACKAGES, (
        "only the exact dual-host historic source can stage the Asterisk adapter"
    )
    assert "librptadv-control-standalone-adapter1" in PACKAGES, (
        "installed image must stage the standalone control adapter dependency"
    )
    assert "librptadv-resolver-adapter1" in PACKAGES, (
        "installed image must stage the standalone resolver dependency"
    )
    assert (
        "COPY --from=runtime-packages /test-packages/ /tmp/packages/" in installed_image
    )
    workflow = Path(".github/workflows/controller-release.yml").read_text()
    package_job = workflow.split("  packages:\n", 1)[1].split("  publish:\n", 1)[0]
    assert "actions/restore-debian-build@" in package_job
    assert "dpkg-buildpackage" not in package_job
    step = package_job.split("      - name: Recover the qualified Sofia package inventory", 1)[1]
    run = textwrap.dedent(step.split("        run: |\n", 1)[1].split("      - uses:", 1)[0])
    upload = workflow.split("uses: actions/upload-artifact@", 1)[1]
    pattern = re.search(r"^\s+path: (.+)$", upload, re.MULTILINE).group(1)
    with tempfile.TemporaryDirectory() as temporary:
        root = Path(temporary)
        workspace = root / "workspace"
        workspace.mkdir()
        qualified = workspace / "release"
        qualified.mkdir()
        (qualified / "libsofia-sip-ua0_test_amd64.deb").write_text("sofia")
        (qualified / "sofia.tar.gz").write_text("source")
        (qualified / "rpt-advanced_test_amd64.deb").write_text("package")
        subprocess.run(
            ["bash", "-ec", run], cwd=workspace,
            env={**os.environ, "ARCH": "amd64", "GITHUB_OUTPUT": str(root / "output")}, check=True,
        )
        assert (workspace / "sofia-packages/sofia.tar.gz").read_text() == "source"
        assert not ({".", ".."} & set(pattern.split("/"))), "unsafe upload path"
        packages = list(workspace.glob(pattern))
        assert {package.read_text() for package in packages} == {"package", "sofia"}
    print("Release artifact path regression passed")


if __name__ == "__main__":
    main()
