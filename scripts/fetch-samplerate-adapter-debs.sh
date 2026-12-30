#!/usr/bin/env bash
# Fetch one native runtime adapter ABI and the development package for a release.
set -euo pipefail

if [[ $# -ne 4 ]]; then
    printf '%s\n' "usage: $0 REPOSITORY TAG ARCHITECTURE DESTINATION" >&2
    exit 2
fi

repository=$1
tag=$2
architecture=$3
destination=$4

case "$architecture" in
    amd64 | arm64) ;;
    *)
        printf 'unsupported Debian architecture: %s\n' "$architecture" >&2
        exit 2
        ;;
esac

rm -rf "$destination"
mkdir -p "$destination"

gh release download "$tag" --repo "$repository" --dir "$destination" \
    --pattern "librptadv-samplerate-adapter[0-9]_*_${architecture}.deb" \
    --pattern "librptadv-samplerate-adapter-dev_*_${architecture}.deb"

runtime=("$destination"/librptadv-samplerate-adapter[0-9]_*_"$architecture".deb)
development=("$destination"/librptadv-samplerate-adapter-dev_*_"$architecture".deb)

if [[ ${#runtime[@]} -ne 1 || ! -f ${runtime[0]} ]]; then
    printf 'expected exactly one runtime adapter package for %s from %s %s\n' \
        "$architecture" "$repository" "$tag" >&2
    exit 1
fi

if [[ ${#development[@]} -ne 1 || ! -f ${development[0]} ]]; then
    printf 'expected exactly one development adapter package for %s from %s %s\n' \
        "$architecture" "$repository" "$tag" >&2
    exit 1
fi

# Verify the release's upload SHA-256 before any Debian package is consumed.
release=$(gh api "repos/$repository/releases/tags/$tag")
for package in "${runtime[0]}" "${development[0]}"; do
    name=${package##*/}
    sha256=$(jq -er --arg tag "$tag" --arg name "$name" '
        select(.tag_name == $tag and .draft == false) |
        [.assets[] | select(.name == $name) | .digest] |
        select(length == 1) | .[0] | select(test("^sha256:[0-9a-f]{64}$")) |
        sub("^sha256:"; "")
    ' <<< "$release")
    printf '%s  %s\n' "$sha256" "$package" | sha256sum --check --status
    test "$(dpkg-deb -f "$package" Architecture)" = "$architecture"
done
