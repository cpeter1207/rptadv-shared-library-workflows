#!/bin/bash
set -euo pipefail
case "$ARCH" in amd64|arm64) ;; *) exit 1;; esac
test "$(dpkg --print-architecture)" = "$ARCH"
tree=$(git -C "$CHECKOUT" rev-parse 'HEAD^{tree}')
test "$tree" = "$(git -C "$CHECKOUT" rev-parse "$GITHUB_SHA^{tree}")"
git -C "$CHECKOUT" diff --quiet HEAD --
stage=$(mktemp -d "$RUNNER_TEMP/verified-debs.XXXXXXXX")
shopt -s nullglob
packages=("$PACKAGES"/*.deb)
(( ${#packages[@]} > 0 ))
for deb in "${packages[@]}"; do
    test -f "$deb" && test ! -L "$deb"
    pkg_arch=$(dpkg-deb -f "$deb" Architecture)
    [[ $pkg_arch == "$ARCH" || $pkg_arch == all ]]
    cp -- "$deb" "$stage/"
done
(
    cd "$stage"
    sha256sum -- *.deb > SHA256SUMS
    printf '%s\n' "$GITHUB_REPOSITORY" "$tree" "$ARCH" "$GITHUB_RUN_ID" > build-origin
)
printf 'name=verified-debs-%s-%s\npath=%s\n' "$tree" "$ARCH" "$stage" >> "$GITHUB_OUTPUT"
