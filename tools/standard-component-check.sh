#!/bin/bash
set -euo pipefail
phase=$1
unit=$2
[[ $unit =~ ^[a-z][a-z0-9-]+$ ]]
if [[ $phase == setup ]]; then
    bash "$(dirname "$0")/stage-debian-component.sh" "$unit" production
    docker build --pull -t component-quality:local -f production/containers/quality.Dockerfile production/containers
    printf 'image=component-quality:local\ncheckout=production\n' >> "$GITHUB_OUTPUT"
    exit
fi
export RPTADV_CONTAINER_PULL=0 RPTADV_CONTAINER_DOCKER_SOCKET=0
bash workflow-tools/tools/run-in-quality-container.sh "$CACHED_QUALITY_IMAGE" "$PWD/production" bash -ec '
    git config --global --add safe.directory /workspace
    if [[ $1 == quality ]]; then exec make -j3 quality; fi
    test "$1" = native
    test "$(dpkg --print-architecture)" = "$2"
    make platform-verify
    if [[ $2 == amd64 ]]; then make coverage; fi
' bash "$phase" "$3"
if [[ $phase == native ]]; then
    mkdir qualified
    cp production/build/debian-source/*.deb qualified/
    if [[ $3 == amd64 ]]; then
        archives=(production/build/*.tar.gz)
        test "${#archives[@]}" = 1
        cp "${archives[0]}" qualified/
    fi
fi
