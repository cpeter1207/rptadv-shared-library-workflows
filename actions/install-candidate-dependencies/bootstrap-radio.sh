#!/usr/bin/env bash
# Stage signed release pairs required by the selected radio and GPIO source candidates.
set -euo pipefail
destination=$1
architecture=$2
case "$architecture" in amd64|arm64) ;; *) exit 1 ;; esac
shift 2
packages=()
for group in "$@"; do
  case "$group" in
    radio)
      packages+=(librptadvctcss{2,-dev}":$architecture"
        librptadvdcs{1,-dev}":$architecture"
        librptadvsquelch{2,-dev}":$architecture"
        librptadv-samplerate-adapter{2,-dev}":$architecture")
      ;;
    gpio)
      packages+=(librptadvsignaling{1,-dev}":$architecture")
      ;;
    *) exit 1 ;;
  esac
done
(( ${#packages[@]} > 0 ))
temporary=$(mktemp -d)
trap 'rm -rf -- "$temporary"' EXIT
chmod 0755 "$temporary"
archive=$(git ls-remote --exit-code https://github.com/cpeter1207/USBRadioPlus.git refs/heads/apt-repository)
snapshot_pattern=$'^([0-9a-f]{40})\trefs/heads/apt-repository$'
if [[ ! "$archive" =~ $snapshot_pattern ]]; then
  printf '%s\n' 'Unexpected APT archive revision' >&2
  exit 1
fi
# Use one tree for the key, release, indexes and packages while new releases publish.
repository="https://raw.githubusercontent.com/cpeter1207/USBRadioPlus/${BASH_REMATCH[1]}"
printf 'Using signed APT archive snapshot %s\n' "${BASH_REMATCH[1]}"
curl --fail --location --silent --show-error --retry 3 --retry-all-errors \
  "$repository/usbradioplus-archive-keyring.gpg" --output "$temporary/key.gpg"
fingerprints=$(gpg --batch --quiet --show-keys --with-colons "$temporary/key.gpg" |
  awk -F: '$1 == "pub" { primary = 1; next }
    $1 == "fpr" && primary { print $10; primary = 0 }')
test "$fingerprints" = A0D5A79E0F5C45E9E63679950951502BAC795E55
printf 'deb [arch=%s signed-by=%s] %s trixie main\n' \
  "$architecture" "$temporary/key.gpg" "$repository" > "$temporary/sources.list"
mkdir "$temporary/lists" "$temporary/download"
# Resolve the ABI package pairs from this snapshot. The source build checks their version floors.
options=(-o "Dir::Etc::sourcelist=$temporary/sources.list"
  -o Dir::Etc::sourceparts=- -o "Dir::State::lists=$temporary/lists"
  -o Dir::State::status=/dev/null
  -o "APT::Architecture=$architecture" -o Dir::Cache::pkgcache= -o Dir::Cache::srcpkgcache=
  -o Acquire::http::No-Cache=true -o Acquire::https::No-Cache=true)
apt-get "${options[@]}" -o APT::Update::Error-Mode=any update
(
  cd "$temporary/download"
  apt-get "${options[@]}" download "${packages[@]}"
)
mkdir -p "$destination"
cp "$temporary"/download/*.deb "$destination/"
