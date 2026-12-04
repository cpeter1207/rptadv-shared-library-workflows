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
RELEASED_GPIO = "da8ef4e7470c804f17423c66ff86e09db0b99d38"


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
            ([("rptadv-gpio-adapter", RELEASED_GPIO)], ["gpio"]),
            ([("librptadvradio", SPEAKER), ("rptadv-gpio-adapter", GPIO)], ["radio", "gpio"]),
            ([("librptadvradio", SPEAKER), ("rptadv-gpio-adapter", RELEASED_GPIO)], ["radio", "gpio"]),
            ([("librptadvradio", "0" * 40)], ["radio"]),
            ([("USBRadioPlus", PIN), ("rptadv-gpio-adapter", PIN)], ["gpio"]),
            ([("USBRadioPlus", PIN)], []),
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

    def test_radio_selects_its_pinned_compiler_from_fetched_source(self):
        source = (ACTION / "build.sh").read_text()
        script = source.split('    cd "$directory"\n', 1)[1].split("\n  )", 1)[0]
        mocks = """
bash() { echo "$*"; }
mk-build-deps() { echo normal; }
dpkg-buildpackage() { echo package; }
"""
        for repo, channel, arch, expected in (
            ("librptadvradio", "1.87.0", "amd64", "/action/build-radio.sh amd64 /tmp"),
            ("librptadvradio", "1.87.0", "arm64", "/action/build-radio.sh arm64 /tmp"),
            ("rptadv-gpio-adapter", "1.87.0", "amd64", "normal\npackage"),
            ("librptadvradio", "1.88.0", "amd64", "normal\npackage"),
            ("librptadvradio", None, "amd64", "normal\npackage"),
            ("USBRadioPlus", "1.87.0", "amd64", "normal\npackage"),
        ):
            with self.subTest(repo=repo, channel=channel, arch=arch), tempfile.TemporaryDirectory() as work:
                if channel:
                    (Path(work) / "rust-toolchain.toml").write_text(f'[toolchain]\nchannel = "{channel}"\n')
                result = subprocess.run(
                    ["bash", "-ec", mocks + script],
                    cwd=work,
                    env=dict(
                        os.environ,
                        repository=repo,
                        action_directory="/action",
                        architecture=arch,
                        workspace="/tmp",
                    ),
                    check=True,
                    capture_output=True,
                    text=True,
                )
                self.assertEqual(result.stdout.strip(), expected)

    def test_signed_release_pairs_for_each_architecture(self):
        source = (ACTION / "bootstrap-radio.sh").read_text()
        selection = source.split("temporary=$(mktemp -d)", 1)[0]
        required = {
            "radio": [
                ("librptadvctcss2", "0.1.0~alpha3-1"),
                ("librptadvctcss-dev", "0.1.0~alpha3-1"),
                ("librptadvdcs1", "0.1.0~alpha1-1"),
                ("librptadvdcs-dev", "0.1.0~alpha1-1"),
                ("librptadvsquelch2", "0.1.0~alpha3-1"),
                ("librptadvsquelch-dev", "0.1.0~alpha3-1"),
                ("librptadv-samplerate-adapter2", "0.2.0~alpha3-1"),
                ("librptadv-samplerate-adapter-dev", "0.2.0~alpha3-1"),
            ],
            "gpio": [
                ("librptadvsignaling1", "0.1.0~alpha2-1"),
                ("librptadvsignaling-dev", "0.1.0~alpha2-1"),
            ],
        }
        for arch in ("amd64", "arm64"):
            for groups in (["radio"], ["gpio"], ["radio", "gpio"]):
                with self.subTest(arch=arch, groups=groups):
                    result = subprocess.run(
                        ["bash", "-ec", selection + 'printf "%s\n" "${packages[@]}"', "test", "/tmp", arch, *groups],
                        capture_output=True, text=True, check=True,
                    )
                    expected = [
                        f"{name}:{arch}={version}"
                        for group in groups
                        for name, version in required[group]
                    ]
                    self.assertEqual(result.stdout.splitlines(), expected)

    def test_signed_index_retries_only_transient_hash_and_size_mismatches(self):
        mocks = r"""
curl() { touch "${@: -1}"; }
gpg() {
  printf '%s\n' 'pub:' 'fpr:::::::::A0D5A79E0F5C45E9E63679950951502BAC795E55:'
}
sleep() { printf 'sleep:%s\n' "$1" >> "$trace"; }
apt-get() {
  if [[ "${*: -1}" != update ]]; then
    printf 'download\n' >> "$trace"
    touch prerequisite.deb
    return
  fi
  printf 'update\n' >> "$trace"
  if [[ "$mode" == signature ]]; then
    printf 'E: The repository is not signed. BADSIG\n' >&2
    return 100
  fi
  if [[ "$mode" == persistent || "$(grep -c '^update$' "$trace")" == 1 ]]; then
    printf 'E: Failed to fetch https://archive/Packages.gz  %s\n' "$failure" >&2
    return 100
  fi
}
"""
        for mode, failure, calls in (
            ("transient", "File has unexpected size", ["update", "sleep:10", "update", "download"]),
            ("transient", "Hash Sum mismatch", ["update", "sleep:10", "update", "download"]),
            ("persistent", "Hash Sum mismatch", ["update", "sleep:10", "update", "sleep:20", "update"]),
            ("signature", "BADSIG", ["update"]),
        ):
            with self.subTest(mode=mode, failure=failure), tempfile.TemporaryDirectory() as work:
                root = Path(work)
                stub = root / "bash-env"
                stub.write_text(mocks)
                trace = root / "trace"
                destination = root / "deps"
                result = subprocess.run(
                    ["bash", str(ACTION / "bootstrap-radio.sh"), str(destination), "amd64", "radio"],
                    env=dict(os.environ, BASH_ENV=str(stub), trace=str(trace), mode=mode, failure=failure),
                    capture_output=True,
                    text=True,
                )
                self.assertEqual(trace.read_text().splitlines(), calls)
                self.assertEqual(result.returncode, 0 if mode == "transient" else 100)
                self.assertEqual((destination / "prerequisite.deb").exists(), mode == "transient")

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
