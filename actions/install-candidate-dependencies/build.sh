#!/usr/bin/env bash
# Native Debian-only setup: no candidate source or static archive enters a consumer.
set -euo pipefail
manifest=$1
destination=$2
. /etc/os-release
[[ "$ID" == debian && "$VERSION_ID" == 13 ]]
export PATH="/opt/cargo/bin:/opt/rpt-advanced-quality/bin:/opt/usbradioplus-quality/bin:$PATH"
export DEBIAN_FRONTEND=noninteractive DEB_BUILD_OPTIONS=nocheck CARGO_BUILD_JOBS=2
apt-get update
apt-get install -y ca-certificates curl git gnupg jq build-essential devscripts equivs
# Pins are data, not shell: reject moving refs, unexpected repositories and package names.
action_directory=$(cd "$(dirname "$0")" && pwd)
jq -e -f "$action_directory/manifest.jq" "$manifest" >/dev/null
workspace=$(mktemp -d)
trap 'rm -rf -- "$workspace"' EXIT
groups=()
if jq -e 'any(.[]; .repository == "librptadvradio")' "$manifest" >/dev/null; then
  groups+=(radio)
fi
if jq -e 'any(.[]; .repository == "rptadv-gpio-adapter")' "$manifest" >/dev/null; then
  groups+=(gpio)
fi
if (( ${#groups[@]} )); then
  bash "$action_directory/bootstrap-radio.sh" "$destination/bootstrap" "$(dpkg --print-architecture)" "${groups[@]}"
fi
architecture=$(dpkg --print-architecture)
# Callers may supply trusted released runtimes needed to install a source candidate.
bootstrap_packages=("$destination"/bootstrap/*.deb)
if [[ -f "${bootstrap_packages[0]}" ]]; then
  apt-get install --reinstall --allow-downgrades -y "${bootstrap_packages[@]}"
fi
while IFS= read -r dependency; do
  repository=$(jq -r .repository <<< "$dependency")
  revision=$(jq -r .sha <<< "$dependency")
  directory="$workspace/$repository"
  mkdir -p "$directory"
  git -C "$directory" init -q
  # Imported provider histories retain the original standalone commit and tree.
  case "$repository" in
    rptadv-samplerate-adapter|rptadv-ffmpeg-adapter|librptadvdtmf) origin=rpt-advanced-DSP ;;
    librptadvradio|librptadvremote|rptadv-hamlib-adapter|rptadv-portaudio-alsa-adapter|rptadv-gpio-adapter)
      origin=rpt-advanced-hardware ;;
    librptadviax2|librptadvecholink) origin=rpt-advanced-network-services ;;
    librptadvschedule|rate_adjusting_pcm_ring) origin=rpt_advanced ;;
    USBRadioPlus|rptadv-codec-adapters) origin=$repository ;;
    *) exit 1 ;;
  esac
  git -C "$directory" fetch -q --depth=1 "https://github.com/cpeter1207/$origin.git" "$revision"
  git -C "$directory" checkout -q --detach FETCH_HEAD
  [[ "$(git -C "$directory" rev-parse HEAD)" == "$revision" ]]
  (
    cd "$directory"
    if [[ "$repository" == librptadvschedule && -f rust-toolchain.toml ]] &&
      grep -Fxq 'channel = "1.93.0"' rust-toolchain.toml; then
      bash "$action_directory/build-schedule.sh" "$architecture" "$workspace"
    elif [[ "$repository" == librptadvradio && -f rust-toolchain.toml ]] &&
      grep -Fxq 'channel = "1.87.0"' rust-toolchain.toml; then
      bash "$action_directory/build-radio.sh" "$architecture" "$workspace"
    else
      mk-build-deps --install --remove --tool 'apt-get -y --no-install-recommends' debian/control
      dpkg-buildpackage -us -uc -b
    fi
  )
  packages=()
  while IFS= read -r package; do
    matches=("$workspace/${package}"_*_"$architecture".deb)
    [[ ${#matches[@]} == 1 && -f "${matches[0]}" ]]
    [[ "$(dpkg-deb -f "${matches[0]}" Package)" == "$package" ]]
    [[ "$(dpkg-deb -f "${matches[0]}" Architecture)" == "$architecture" ]]
    cp "${matches[0]}" "$destination/"
    packages+=("${matches[0]}")
  done < <(jq -r '.packages[]' <<< "$dependency")
  apt-get install --reinstall --allow-downgrades -y "${packages[@]}"
  ldconfig
done < <(jq -c '.[]' "$manifest")
