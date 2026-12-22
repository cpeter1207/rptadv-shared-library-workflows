# rptadv-shared-library-workflows

Reusable quality and Debian 13 release jobs for the radio core, GPIO adapter,
FFmpeg adapter, RNNoise adapter, and IAX2 library. Each source repository
supplies its versioned Makefile and source-owned Dockerfile; workflows run native
amd64 and arm64 jobs and preserve
production coverage requirements. Releases include Debian packages, source
archives, and SHA256SUMS and require a passing merged pull request.

The RNNoise caller selects `release-packages` to include the official RNNoise
companion packages already built by its quality image. Other callers use the
default `debian-package-check` target. The native test launcher may expose the
Docker socket for source-owned autopkgtest checks.

The public `rpt-advanced-media` caller can set `native_media: true` for both
quality and release. Leave `quality_image` empty and `native_docker_socket`
disabled. The pinned workflow tools build from committed Cargo inputs.
The native job runs without networking as a non-root user. It checks for
loopback only, the single public Amy model and absence of the Docker and
system bus sockets before authorizing the offline media fixture. The
release job packages without repeating those tests. Existing callers keep
their original image selection.

Full media checks on hosted AMD64 require a KVM device. When the runner
lacks direct access and the device belongs to the kvm group, only the
non-root speech test process and its children inherit that extra group.
The job installs QEMU from the Ubuntu archive if needed. It never changes
accounts or device permissions and requires hardware acceleration. Three isolated
boots provide the checked speech profiles for one native suite. The same
container verifies coverage from those results. Only the final report set
is eligible for upload. ARM64 and package-only releases keep their existing
commands.

New functional-library callers pass `APT_INDEX_DISPATCH_TOKEN` to the reusable
release workflow. After GitHub publishes its Debian 13 release assets, the
workflow dispatches that repository and tag to USBRadioPlus's signed package
index. Existing callers without the secret keep their current release behavior.
The token needs only `Contents: write` on `cpeter1207/USBRadioPlus`.
When the secret is absent, the release reports that index publication was skipped.

The reusable `documentation.yml(code_ref)` publishes source-owned `make docs`
output to the source repository's GitHub Pages site after confirming that the
revision is merged into `main` and its pull-request quality gate passed. Thin
main-push callers grant `contents: read`, `pull-requests: read`, `checks: read`,
`pages: write`, and `id-token: write`. Documentation publication does not repeat
the full quality gate.

## Unreleased ABI validation

`actions/install-candidate-dependencies` reads an optional ordered
`.github/dependencies.json` in the calling source checkout. Each entry names a
project repository, an exact 40-character commit SHA, and its runtime/development
Debian packages. Dependencies are built and installed in list order on native
Debian 13. Use this only when a consumer needs an unreleased shared ABI; ordinary
released dependencies continue to use verified release artifacts.

Candidate sources stay in disposable build directories. Consumers link the
resulting shared objects, never a copied source or static implementation. Explicit
reinstallation uses the selected archive even when the CI image already
contains the same version or a newer one. This action does not tag or publish
a release.

Callers may place verified released runtime prerequisites in the package
directory's `bootstrap/` subdirectory. The native builder installs those packages
before building pinned source candidates, including when invoked from an Ubuntu
host through the disposable Debian 13 container. Other package archives in the
output directory are not bootstrap inputs.

The reviewed radio candidate `83c715249516b176fca0297bffb2b145e98c8d27`
uses an isolated, checksum-verified Rust 1.87.0 compiler on its native Debian
architecture. Debian checks still reject every missing non-compiler build
dependency. Other radio revisions use their ordinary package build path.
