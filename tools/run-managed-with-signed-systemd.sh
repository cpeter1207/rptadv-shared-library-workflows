#!/bin/bash
# Only the isolated sibling receives the selected controller's inside script.
set -euo pipefail
umask 022
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo MANAGED_STAGE_BOOT
[[ $EUID == 0 && $(cat /proc/1/comm) == systemd && $(ls -A /sys/class/net) == lo ]]
mapfile -t config </fixture/managed-config
[[ ${#config[@]} == 4 ]]
arch=${config[0]}
mode=${config[1]}
workspace=${config[2]}
export RPTADV_TEST_PARENT_NETNS=${config[3]}
[[ $arch == "$(dpkg --print-architecture)" ]]
case "$arch:$mode" in arm64:native|amd64:native|amd64:coverage) ;; *) exit 2 ;; esac
[[ $(readlink /proc/self/ns/net) != "$RPTADV_TEST_PARENT_NETNS" ]]
[[ $(readlink /proc/self/ns/net) == "$(readlink /proc/1/ns/net)" ]]
[[ ! -e /dev/kvm && ! -e /dev/snd && ! -e /dev/vda && ! -e /usr/bin/rpt-advanced ]]
[[ -z ${LD_LIBRARY_PATH:-} && -z ${LD_PRELOAD:-} ]]
cd /
sha256sum --strict --quiet -c /fixture/compiled.sha256
echo MANAGED_STAGE_PREREQUISITES
# The private IAX exchange uses only the quality image's loopback PBX.
multiarch=$(dpkg-architecture -qDEB_HOST_MULTIARCH)
test -x /usr/sbin/asterisk
for module in chan_iax2 pbx_config codec_ulaw app_echo res_clioriginate app_senddtmf app_playback format_pcm; do
    test -s "/usr/lib/$multiarch/asterisk/modules/$module.so"
done
for header in rptadv_portaudio_alsa_adapter rptadv_gpio_adapter; do
    test -r "/fixture/sdk/usr/include/$header/$header.h" ||
        test -r "/fixture/sdk/usr/include/$multiarch/$header/$header.h"
done
for cohort in managed-signed managed-media managed-sdk-compat; do
    (cd "/fixture/$cohort" && sha256sum --strict --quiet -c SHA256SUMS)
done
systemctl start dbus.service
test -S /run/dbus/system_bus_socket
systemctl is-active --quiet dbus.service
# The external ASL worker requires the controller's resolver DSO in this offline guest.
resolver=(/fixture/managed-sdk-compat/librptadv-resolver-adapter1_*.deb)
[[ ${#resolver[@]} == 1 && $(dpkg-deb -f "${resolver[0]}" Package) == librptadv-resolver-adapter1 ]]
dpkg -i "${resolver[0]}"
# Align stale development package pins in the disposable sibling, without
# changing the original controller's mandatory 34-archive transaction.
echo MANAGED_STAGE_SDK_COMPAT
compat=(/fixture/managed-sdk-compat/{librptadv-codec-dev,librptadv-iax2-client-dev}_*.deb)
product=(/fixture/managed-sdk-compat/librptadv-product3_*.deb)
archives=(/fixture/managed-signed/*.deb /fixture/managed-media/*.deb)
[[ ${#compat[@]} == 2 && ${#product[@]} == 1 && ${#archives[@]} == 34 ]]
installed_product=$(dpkg-query -W -f='${db:Status-Status} ${Version}' librptadv-product3 2>/dev/null || :)
product_version=$(dpkg-deb -f "${product[0]}" Version)
if [[ $installed_product == "installed "* && $installed_product != "installed $product_version" ]]; then
    compat+=("${product[0]}")
fi
codec=$(dpkg-deb -f /fixture/managed-sdk-compat/librptadv-codec-dev_*.deb Version)
iax=$(dpkg-deb -f /fixture/managed-sdk-compat/librptadv-iax2-client-dev_*.deb Version)
# Upgrade an installed radio runtime and any exact-pinned development package together.
for sdk in librptadv-gateway-pcm-dev librptadv-sip-adapter-dev librptadvradio5 librptadvradio-dev; do
    package=(/fixture/managed-sdk-compat/"${sdk}_"*.deb)
    [[ ${#package[@]} == 1 && $(dpkg-deb -f "${package[0]}" Package) == "$sdk" ]]
    installed=$(dpkg-query -W -f='${db:Status-Status} ${Version}' "$sdk" 2>/dev/null || :)
    if [[ $installed == "installed "* && $installed != "installed $(dpkg-deb -f "${package[0]}" Version)" ]]; then
        compat+=("${package[0]}")
    fi
done
if [[ ${#compat[@]} -gt 2 || $(dpkg-query -W -f='${db:Status-Abbrev} ${Version}' librptadv-codec-dev 2>/dev/null || :) != "ii  $codec" ||
      $(dpkg-query -W -f='${db:Status-Abbrev} ${Version}' librptadv-iax2-client-dev 2>/dev/null || :) != "ii  $iax" ]]; then
    dpkg -i "${archives[@]}" "${compat[@]}"
    [[ -z $(dpkg --audit) ]]
    apt-get check
fi
cd "$workspace"
echo MANAGED_STAGE_REVIEW
# Preserve the controller's script name, arguments and EXIT cleanup. Report only
# numeric locations, including the caller when a shared property check fails.
status=0
# shellcheck disable=SC2016 # References belong to the inner bash.
/bin/bash -c '
    set -E
    report_failure() {
        printf "MANAGED_STAGE_REVIEW_FAILURE line=%d caller=%d status=%d\n" "$1" "$2" "$3" >&2
    }
    trap "report_failure \$LINENO \"\${BASH_LINENO[0]:-0}\" \$?" ERR
    source "$0"
' tests/run_signed_managed_fixture_inside.sh "$arch" "$mode" "$workspace" \
    /fixture/reviewer /fixture/rpt-advanced-cli /fixture/managed-signed /fixture/profiles || status=$?
if (( status != 0 )); then
    # The reviewer removes the transient station at teardown. Its journal still
    # has the systemd exit status. Keep messages, paths and operator data private.
    journalctl -b -u rpt-advanced.service -n 50 -o cat --no-pager --quiet 2>/dev/null |
        awk '
            /Main process exited,/ && match($0, /status=[0-9]+/) {
                print "MANAGED_STATION_EXIT " substr($0, RSTART, RLENGTH)
            }
            /^rpt-advanced: cannot load required provider / { print "MANAGED_STATION_PROVIDER_LOAD" }
            /^rpt-advanced: cannot initialize required provider / { print "MANAGED_STATION_PROVIDER_INIT" }
            /^rpt-advanced: standalone product startup failed$/ { print "MANAGED_STATION_PRODUCT_START" }
            /error while loading shared libraries:/ { print "MANAGED_STATION_DYNAMIC_LOADER" }
            /symbol lookup error:/ { print "MANAGED_STATION_SYMBOL_LOOKUP" }
            /PermissionError: \[Errno 13\]/ { print "MANAGED_STATION_PERMISSION_ERROR" }
            /FileNotFoundError: \[Errno 2\]/ { print "MANAGED_STATION_MISSING_FILE" }
        ' || :
fi
exit "$status"
