#!/bin/sh
# Usage: verify-debian-package.sh FILE PACKAGE ARCH [RELATION VERSION]
set -eu
case $# in 3|5) ;; *) exit 2 ;; esac
test "$(dpkg-deb -f "$1" Package)" = "$2"
test "$(dpkg-deb -f "$1" Architecture)" = "$3"
if [ "$#" -eq 5 ]; then
    dpkg --compare-versions "$(dpkg-deb -f "$1" Version)" "$4" "$5"
fi
