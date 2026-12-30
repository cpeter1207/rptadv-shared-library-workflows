#!/bin/bash
set -euo pipefail
[[ $GITHUB_REF_TYPE == tag && $GITHUB_REF_NAME =~ ^([a-z][a-z0-9-]*)/v[0-9] ]]
component=${BASH_REMATCH[1]}
commit=$(git rev-parse HEAD)
test "$(git rev-parse "$GITHUB_REF_NAME^{commit}")" = "$commit"
tree=$(git rev-parse 'HEAD^{tree}')
for arch in amd64 arm64; do
    gh run download "${QUALIFIED_RUN:?}" -n "packages-$component-$arch" -D "$arch"
    test "$(cat "$arch/source-tree")" = "$tree"
done
