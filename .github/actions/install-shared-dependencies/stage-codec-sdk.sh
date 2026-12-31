#!/usr/bin/env bash
# Read a released codec cohort from its immutable signed Trixie snapshot.
set -euo pipefail
manifest=$1
temporary=$2
output=$3
[[ -f "$manifest" ]] || exit 0
entry=$(jq -ce '[.[] | select(.repository == "rptadv-codec-adapters")] |
  if length > 1 then error("duplicate codec entry") else .[0] // {} end' "$manifest")
snapshot=$(jq -r '.signed_archive // empty' <<< "$entry")
if [[ -z "$snapshot" ]]; then
  # Released alpha2 predates the signed_archive manifest field.
  [[ $(jq -r '.sha' <<< "$entry") == f8cb12dfb25595ab1e4c0a26dd548f5d833c7e01 ]] || exit 0
  snapshot=94a82a459714c8350ec152e8bd402e773645ed16
fi
[[ "$snapshot" =~ ^[0-9a-f]{40}$ ]]
names=$(jq -er '.packages | select(length == 14 and (unique | length) == 14) |
  .[] | select(test("^lib[a-z0-9+.-]+$"))' <<< "$entry")
mapfile -t packages <<< "$names"
[[ ${#packages[@]} == 14 ]]
mkdir "$temporary/codec-lists" "$output"
printf 'deb [signed-by=%s] https://raw.githubusercontent.com/cpeter1207/USBRadioPlus/%s trixie main\n' \
  "$temporary/key.gpg" "$snapshot" > "$temporary/codec.list"
options=(-o "Dir::Etc::sourcelist=$temporary/codec.list" -o Dir::Etc::sourceparts=-
  -o "Dir::State::lists=$temporary/codec-lists" -o Dir::State::status=/dev/null
  -o APT::Get::AllowUnauthenticated=false)
apt-get "${options[@]}" update
cd "$output"
apt-get "${options[@]}" download "${packages[@]}"
