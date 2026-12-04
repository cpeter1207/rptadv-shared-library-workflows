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
      packages+=(librptadvctcss{2,-dev}":$architecture=0.1.0~alpha3-1"
        librptadvdcs{1,-dev}":$architecture=0.1.0~alpha1-1"
        librptadvsquelch{2,-dev}":$architecture=0.1.0~alpha3-1"
        librptadv-samplerate-adapter{2,-dev}":$architecture=0.2.0~alpha3-1")
      ;;
    gpio)
      packages+=(librptadvsignaling{1,-dev}":$architecture=0.1.0~alpha2-1")
      ;;
    *) exit 1 ;;
  esac
done
(( ${#packages[@]} > 0 ))
temporary=$(mktemp -d)
trap 'rm -rf -- "$temporary"' EXIT
chmod 0755 "$temporary"
repository=https://cpeter1207.github.io/USBRadioPlus
curl --fail --location --silent --show-error --retry 3 --retry-all-errors \
  "$repository/usbradioplus-archive-keyring.gpg" --output "$temporary/key.gpg"
fingerprints=$(gpg --batch --quiet --show-keys --with-colons "$temporary/key.gpg" |
  awk -F: '$1 == "pub" { primary = 1; next }
    $1 == "fpr" && primary { print $10; primary = 0 }')
test "$fingerprints" = A0D5A79E0F5C45E9E63679950951502BAC795E55
printf 'deb [arch=%s signed-by=%s] %s trixie main\n' \
  "$architecture" "$temporary/key.gpg" "$repository" > "$temporary/sources.list"
mkdir "$temporary/lists" "$temporary/download"
options=(-o "Dir::Etc::sourcelist=$temporary/sources.list"
  -o Dir::Etc::sourceparts=- -o "Dir::State::lists=$temporary/lists"
  -o "APT::Architecture=$architecture" -o Dir::Cache::pkgcache= -o Dir::Cache::srcpkgcache=
  -o Acquire::http::No-Cache=true -o Acquire::https::No-Cache=true)
for attempt in 1 2 3; do
  if LC_ALL=C apt-get "${options[@]}" -o APT::Update::Error-Mode=any update \
    > "$temporary/update.log" 2>&1; then
    cat "$temporary/update.log"
    break
  else
    update_status=$?
  fi
  cat "$temporary/update.log" >&2
  # Pages can briefly serve a signed release and index from different publications.
  if [[ "$attempt" == 3 ]] ||
    ! grep -Eq '^E: Failed to fetch .* (File has unexpected size|Hash Sum mismatch)' \
      "$temporary/update.log"; then
    exit "$update_status"
  fi
  sleep "$((attempt * 10))"
done
(
  cd "$temporary/download"
  apt-get "${options[@]}" download "${packages[@]}"
)
mkdir -p "$destination"
cp "$temporary"/download/*.deb "$destination/"
