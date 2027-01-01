#!/bin/sh
# Populate only the offline fixture's Debian systemd prerequisites.
set -eu
directory=${1:?directory for exact signed Debian packages}
shift
mkdir -p "$directory/partial"
# Keep D-Bus and the broader FFmpeg closure private to the ordinary sibling.
if [ "${directory##*/}" = phone-systemd ] && [ -f "$directory/../managed-media/SHA256SUMS" ]; then
    sh "$0" "$directory/../managed-systemd" "$@" \
        dbus dbus-bin dbus-daemon dbus-session-bus-common dbus-system-bus-common libdbus-1-3 \
        libopus0 ffmpeg libavcodec61 libavutil59 libavfilter10 libswresample5
fi
# The shared invocation already includes libgsm1. EchoLink also needs Speex
# for its codec and SpeexDSP for the signed jitter adapter.
if [ -f "$directory/../echo-fixture/SHA256SUMS" ]; then
    set -- "$@" libspeex1 libspeexdsp1
fi
# The managed fixture uses a mapped native systemd supervisor on both architectures.
if [ "${directory##*/}" = managed-systemd ]; then
    set -- "$@" systemd-sysv systemd-container libfdisk1
fi
# The quality image's apt configuration uses Debian's signed archive keyring.
# Fail on unsigned input, and never start any services in the CI job container.
# Include iproute2 RPC and netlink dependencies even when the outer build
# container already has them. The isolated guest cannot download missing libraries.
apt-get -o "Dir::Cache::archives=$directory" -o APT::Get::AllowUnauthenticated=false \
    --download-only --reinstall -y --no-install-recommends install \
    systemd libsystemd-shared libapparmor1 adduser iproute2 libmnl0 libxtables12 libtirpc3t64 libtirpc-common "$@"
# The controller's transitional packages depend on these signed provider
# runtimes. The offline guest uses dpkg and cannot obtain them itself.
packages="$directory/.."
providers=librptadv-system-jitter1
if [ "${directory##*/}" = managed-systemd ]; then
    providers="$providers librptadv-system-resolver1"
fi
for package in $providers; do
    if [ -f "$packages/.signed-controller-sdk-pairs" ] &&
        grep -Fxq "$package" "$packages/.signed-controller-sdk-pairs"; then
        set -- "$packages/${package}_"*.deb
        test "$#" -eq 1 && test -f "$1" || exit 1
        test "$(dpkg-deb -f "$1" Package)" = "$package"
        test "$(dpkg-deb -f "$1" Architecture)" = "$(dpkg --print-architecture)"
        cp "$1" "$directory/"
    fi
done
cd "$directory"
sha256sum ./*.deb >SHA256SUMS
