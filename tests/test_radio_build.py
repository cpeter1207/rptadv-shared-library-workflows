"""Pinned radio candidates need their declared native compiler, not Debian 1.85."""

import json
import os
import subprocess
import tempfile

import test_schedule_build as schedule
import unittest
from pathlib import Path

ACTION = Path(__file__).resolve().parents[1] / "actions/install-candidate-dependencies"
PIN = "83c715249516b176fca0297bffb2b145e98c8d27"
SPEAKER = "9447081cccb62c4a46e53e174be56777b255c870"
GPIO = "66726ead2d43945d9e6e090d369288d950bba754"


class RadioBuild(unittest.TestCase):
    def test_radio_bootstrap_is_installed_before_candidate_builds(self):
        source = (ACTION / "build.sh").read_text()
        setup = source.split('trap \'rm -rf -- "$workspace"\' EXIT\n', 1)[1]
        setup = setup.split("while IFS= read -r dependency;", 1)[0]
        mocks = """
bash() {
  test "$1" = "$action_directory/bootstrap-radio.sh" && test "$2" = "$destination/bootstrap"
  mkdir -p "$2"
  touch "$2/radio-prerequisite.deb"
  printf '%s\n' "${@:4}" > "$destination/groups"
}
apt-get() { echo "$*"; }
"""
        for rows, expected in (
            ([("librptadvradio", PIN)], ["radio"]),
            ([("librptadvradio", SPEAKER)], ["radio"]),
            ([("rptadv-gpio-adapter", GPIO)], ["gpio"]),
            ([("librptadvradio", SPEAKER), ("rptadv-gpio-adapter", GPIO)], ["radio", "gpio"]),
            ([("librptadvradio", "0" * 40)], []),
            ([("USBRadioPlus", PIN), ("rptadv-gpio-adapter", PIN)], []),
        ):
            with self.subTest(rows=rows), tempfile.TemporaryDirectory() as work:
                manifest = Path(work) / "manifest.json"
                manifest.write_text(json.dumps([{"repository": repo, "sha": sha} for repo, sha in rows]))
                result = subprocess.run(
                    ["bash", "-ec", mocks + setup],
                    env=dict(os.environ, manifest=str(manifest), destination=work, action_directory=str(ACTION)),
                    capture_output=True, text=True, check=True,
                )
                selector = Path(work) / "groups"
                self.assertEqual(selector.read_text().splitlines() if selector.exists() else [], expected)
                self.assertEqual(
                    result.stdout.strip(),
                    f"install --reinstall --allow-downgrades -y {work}/bootstrap/radio-prerequisite.deb"
                    if expected else "",
                )

    def test_only_reviewed_radio_pin_selects_native_compiler_builder(self):
        source = (ACTION / "build.sh").read_text()
        pins = source[source.index("radio_external_tone="):source.index("groups=()")]
        script = pins + source.split('    cd "$directory"\n', 1)[1].split("\n  )", 1)[0]
        mocks = """
bash() { echo "$*"; }
mk-build-deps() { echo normal; }
dpkg-buildpackage() { echo package; }
"""
        for repo, revision, arch, expected in (
            ("librptadvradio", PIN, "amd64", "/action/build-radio.sh amd64 /tmp"),
            ("librptadvradio", PIN, "arm64", "/action/build-radio.sh arm64 /tmp"),
            ("librptadvradio", SPEAKER, "amd64", "/action/build-radio.sh amd64 /tmp"),
            ("librptadvradio", SPEAKER, "arm64", "/action/build-radio.sh arm64 /tmp"),
            ("rptadv-gpio-adapter", GPIO, "amd64", "normal\npackage"),
            ("librptadvradio", "0" * 40, "amd64", "normal\npackage"),
            ("USBRadioPlus", PIN, "amd64", "normal\npackage"),
        ):
            with self.subTest(repo=repo, revision=revision, arch=arch):
                result = subprocess.run(
                    ["bash", "-ec", mocks + script],
                    env=dict(
                        os.environ,
                        repository=repo,
                        revision=revision,
                        action_directory="/action",
                        architecture=arch,
                        workspace="/tmp",
                    ),
                    check=True,
                    capture_output=True,
                    text=True,
                )
                self.assertEqual(result.stdout.strip(), expected)

    def test_signed_signaling_pair_for_each_gpio_architecture(self):
        source = (ACTION / "bootstrap-radio.sh").read_text()
        selection = source.split("temporary=$(mktemp -d)", 1)[0]
        for arch in ("amd64", "arm64"):
            for groups in (["gpio"], ["radio", "gpio"]):
                with self.subTest(arch=arch, groups=groups):
                    result = subprocess.run(
                        ["bash", "-ec", selection + 'printf "%s\n" "${packages[@]}"', "test", "/tmp", arch, *groups],
                        capture_output=True, text=True, check=True,
                    )
                    packages = result.stdout.splitlines()
                    self.assertEqual(len(packages), 2 if groups == ["gpio"] else 10)
                    self.assertEqual(packages[-2:], [
                        f"librptadvsignaling1:{arch}=0.1.0~alpha1-1",
                        f"librptadvsignaling-dev:{arch}=0.1.0~alpha1-1",
                    ])

    def test_verified_native_compiler_and_original_dependency_fences(self):
        non_rust = (
            "debhelper-compat (= 13), librptadvctcss-dev (>= 0.1.0~alpha2-1), "
            "librptadvdcs-dev (>= 0.1.0~alpha1-1), "
            "librptadvsquelch-dev (>= 0.1.0~alpha2-1), "
            "librptadv-samplerate-adapter-dev (>= 0.2.0~alpha2-1), pkg-config"
        )
        config = {
            "script": "build-radio.sh",
            "release": "1.87.0",
            "date": "2025-05-15",
            "dependencies": "cargo (>= 1.87), " + non_rust + ", rustc (>= 1.87)",
            "packages": {
                "debhelper-compat": "13",
                "librptadvctcss-dev": "0.1.0~alpha2-1",
                "librptadvdcs-dev": "0.1.0~alpha1-1",
                "librptadvsquelch-dev": "0.1.0~alpha2-1",
                "librptadv-samplerate-adapter-dev": "0.2.0~alpha2-1",
                "pkg-config": "1",
            },
            "non_rust": non_rust,
            "temporary": "radio-rust.*",
        }
        for arch, target, version, host_ok, db, corrupt, expected in (
            ("amd64", "x86_64", "1.87.0", True, "missing-rust", False, "-us -uc -b -d"),
            ("arm64", "aarch64", "1.87.0", True, "complete", False, "-us -uc -b"),
            ("arm64", "aarch64", "1.87.0", True, "missing-nonrust", False, None),
            ("amd64", "x86_64", "1.85.0", True, "missing-rust", False, None),
            ("amd64", "x86_64", "bad-cargo", True, "missing-rust", False, None),
            ("arm64", "aarch64", "1.87.0", False, "missing-rust", False, None),
            ("amd64", "x86_64", "1.87.0", True, "complete", True, None),
        ):
            with self.subTest(arch=arch, version=version, host_ok=host_ok, db=db, corrupt=corrupt), tempfile.TemporaryDirectory() as work:
                schedule.ScheduleBuild.run_fixture(
                    self, Path(work), arch, target + "-unknown-linux-gnu", version,
                    host_ok, db, corrupt, expected, config=config,
                )
