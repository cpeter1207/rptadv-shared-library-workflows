#!/bin/bash
# Exercise real APT transactions in the disposable Debian CI container.
set -euo pipefail
export LC_ALL=C DEBIAN_FRONTEND=noninteractive
[[ $(dpkg --print-architecture) == "$EXPECTED_ARCH" ]]
[[ $BASELINE =~ ^[a-f0-9]{40}$ && $CANDIDATE =~ ^[a-f0-9]{40}$ && $BASELINE != "$CANDIDATE" ]]
repo=https://raw.githubusercontent.com/cpeter1207/USBRadioPlus
key=/usr/share/keyrings/rpt-upgrade-test.gpg
curl -fsSL --retry 3 "$repo/$BASELINE/usbradioplus-archive-keyring.gpg" -o "$key"
fingerprint=$(gpg --batch --show-keys --with-colons "$key" | awk -F: '$1=="pub"{primary=1} $1=="fpr" && primary {print $10; primary=0}')
test "$fingerprint" = A0D5A79E0F5C45E9E63679950951502BAC795E55
use_snapshot() {
    printf 'deb [signed-by=%s] %s/%s trixie main\n' "$key" "$repo" "$1" > /etc/apt/sources.list.d/rpt-upgrade-test.list
    apt-get -o APT::Update::Error-Mode=any update -qq
}
version_of() { dpkg-query -W -f='${Version}' "$1"; }
snapshot() {
    dpkg-query -W -f='${binary:Package} ${Version} ${db:Status-Abbrev}\n' |
        awk -v runtime="$1" -v sdk="$2" '{name=$1; sub(/:.*/, "", name); if (name!=runtime && name!=sdk) print}'
}
mapfile -t rows < <(printf '%s\n' "$PACKAGES" | sed '/^[[:space:]]*$/d')
(( ${#rows[@]} > 0 ))
declare -A baseline_versions
locale_packages=()
use_snapshot "$BASELINE"
for row in "${rows[@]}"; do
    read -r version runtime sdk extra <<< "$row"
    [[ -z $extra && $version =~ ^[0-9][a-zA-Z0-9.+:~-]*$ ]]
    if [[ -n $sdk ]]; then
        [[ $runtime =~ ^lib[a-z0-9.+-]+$ && $sdk =~ ^lib[a-z0-9.+-]+-dev$ ]]
    else
        case "$runtime" in
            rpt-advanced-api|rpt-advanced-management|rpt-advanced-watchdog|rpt-advanced-console|rpt-advanced-defaults|rpt-advanced-doc) ;;
            rpt-advanced-lang-*)
                [[ $runtime =~ ^rpt-advanced-lang-[a-z]{2}(-[a-z]{2,4})?$ ]]
                locale_packages+=("$runtime") ;;
            *) echo "Unrecognized standalone package: $runtime" >&2; exit 1 ;;
        esac
    fi
    old=$(apt-cache madison "$runtime" | awk 'NR==1{print $3}')
    if [[ -n $old ]]; then
        dpkg --compare-versions "$version" gt "$old"
        selected=("$runtime=$old")
        if [[ -n $sdk ]]; then selected+=("$sdk=$old"); fi
        apt-get install -y --no-install-recommends "${selected[@]}"
        baseline_versions[$runtime]=$old
    else
        test -n "$sdk" || { echo "Missing standalone upgrade baseline: $runtime" >&2; exit 1; }
        test -z "$(apt-cache madison "$sdk")"
    fi
done
use_snapshot "$CANDIDATE"
for row in "${rows[@]}"; do
    read -r version runtime sdk <<< "$row"
    # Prepare prerequisites for a first installation outside the measured transaction.
    if [[ ! -v baseline_versions[$runtime] ]]; then
        dependencies=$(apt-cache show "$runtime=$version" | sed -n 's/^Depends: //p')
        if [[ -n $dependencies ]]; then apt-get satisfy -y --no-install-recommends "$dependencies"; fi
    else
        test "$(version_of "$runtime")" = "${baseline_versions[$runtime]}"
    fi
    snapshot "$runtime" "$sdk" > /tmp/rpt-before
    selected=("$runtime=$version")
    if [[ -n $sdk ]]; then selected+=("$sdk=$version"); fi
    apt-get install -y --no-install-recommends "${selected[@]}"
    apt-get check
    test "$(version_of "$runtime")" = "$version"
    if [[ -n $sdk ]]; then test "$(version_of "$sdk")" = "$version"; fi
    snapshot "$runtime" "$sdk" > /tmp/rpt-after
    diff -u /tmp/rpt-before /tmp/rpt-after
    printf '%s %s: %s -> %s; all other installed packages unchanged\n' "$EXPECTED_ARCH" "$runtime" "${baseline_versions[$runtime]:-first installation}" "$version"
done

if (( ${#locale_packages[@]} )); then
    use_snapshot "$BASELINE"
    for runtime in "${locale_packages[@]}"; do
        old=${baseline_versions[$runtime]}
        current=$(version_of "$runtime")
        dpkg --compare-versions "$current" gt "$old"
        snapshot "$runtime" "" > /tmp/rpt-before
        apt-get install -y --allow-downgrades --no-install-recommends "$runtime=$old"
        apt-get check
        test "$(version_of "$runtime")" = "$old"
        snapshot "$runtime" "" > /tmp/rpt-after
        diff -u /tmp/rpt-before /tmp/rpt-after
        printf '%s %s: rollback %s -> %s; all other installed packages unchanged\n' "$EXPECTED_ARCH" "$runtime" "$current" "$old"
    done
fi
