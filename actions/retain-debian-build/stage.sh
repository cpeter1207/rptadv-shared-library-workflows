#!/bin/bash
set -euo pipefail
case "$ARCH" in amd64|arm64) ;; *) exit 1;; esac
test "$(dpkg --print-architecture)" = "$ARCH"
checkout=$(realpath -- "$CHECKOUT")
# A container runner can mount the checkout under a different UID.
tree=$(git -c safe.directory="$checkout" -C "$checkout" rev-parse 'HEAD^{tree}')
git -c safe.directory="$checkout" -C "$checkout" diff --quiet HEAD --
source_dir=$(realpath "${SOURCE_DIRECTORY:-$CHECKOUT/build}")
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
    if [[ $ARCH == amd64 ]]; then
        sources=("$source_dir"/*.tar.gz)
        if [[ ${SOURCE_POLICY:-required} == optional ]]; then (( ${#sources[@]} <= 1 )); else (( ${#sources[@]} == 1 )); fi
        if (( ${#sources[@]} )); then cp -- "${sources[0]}" .; fi
    fi
    sha256sum -- *.deb *.tar.gz > SHA256SUMS
    printf '%s\n' "$GITHUB_REPOSITORY" "$tree" "$ARCH" "$GITHUB_RUN_ID" > build-origin
)
printf 'name=verified-debs-%s-%s\npath=%s\n' "$tree" "$ARCH" "$stage" >> "$GITHUB_OUTPUT"
