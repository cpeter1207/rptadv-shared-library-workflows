#!/bin/bash
set -euo pipefail
name=${1:?component}
dest=${2:?empty destination}
[[ $name =~ ^[a-z][a-z0-9-]+$ && ! -e $dest ]]
tree=$(git rev-parse "HEAD:components/$name")
git init -q "$dest"
# The component's dist target may archive HEAD. Give it just its own Git tree.
printf '%s\n' "$tree" | git pack-objects --revs --stdout | git -C "$dest" unpack-objects -q
source=$(git rev-parse HEAD)
date=$(git show -s --format=%cI HEAD)
commit=$(GIT_AUTHOR_DATE="$date" GIT_COMMITTER_DATE="$date" git -C "$dest" \
    -c user.name=CI -c user.email=ci@localhost commit-tree "$tree" -m "$name from $source")
git -C "$dest" checkout -q --detach "$commit"
test "$(git -C "$dest" rev-parse 'HEAD^{tree}')" = "$tree"
