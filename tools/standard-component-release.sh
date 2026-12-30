#!/bin/bash
set -euo pipefail
unit=${GITHUB_REF_NAME%/v*}
[[ $unit =~ ^[a-z][a-z0-9-]+$ ]]
directory=components/$unit/debian
version=$(dpkg-parsechangelog -l"$directory/changelog" -SVersion)
upstream=${version%-*}
test "${upstream/\~/-}" = "${GITHUB_REF_NAME#*/v}"
mapfile -t packages < <(sed -n 's/^Package: //p' "$directory/control")
test "${#packages[@]}" = 2
packages+=("${packages[0]}-dbgsym")
mkdir release
for arch in amd64 arm64; do
    for package in "${packages[@]}"; do
        file="$arch/${package}_${version}_${arch}.deb"
        test "$(dpkg-deb -f "$file" Package)" = "$package"
        test "$(dpkg-deb -f "$file" Architecture)" = "$arch"
        test "$(dpkg-deb -f "$file" Version)" = "$version"
        cp "$file" "release/${package}_${version//\~/.}_${arch}.deb"
    done
done
sources=(amd64/*.tar.gz)
test "${#sources[@]}" = 1
source=${sources[0]##*/}
cp "${sources[0]}" "release/${source//\~/.}"
