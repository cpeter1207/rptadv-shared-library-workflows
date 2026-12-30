#!/bin/bash
set -euo pipefail
[[ $GITHUB_REF_TYPE == tag && $GITHUB_REF_NAME =~ ^([a-z][a-z0-9-]*)/v[0-9] ]]
component=${BASH_REMATCH[1]}
commit=$(git rev-parse HEAD)
test "$(git rev-parse "$GITHUB_REF_NAME^{commit}")" = "$commit"
git merge-base --is-ancestor "$commit" origin/main
head=$(gh api "repos/$GITHUB_REPOSITORY/commits/$commit/pulls" | jq -er --arg sha "$commit" '
  [.[] | select(.base.ref == "main" and .merged_at and .merge_commit_sha == $sha)] |
  if length == 1 then .[0].head.sha else error("expected one merged PR") end')
run=$(gh run list --workflow quality.yml --event pull_request --commit "$head" --limit 1 \
      --json databaseId,conclusion --jq '.[] | select(.conclusion == "success") | .databaseId')
test -n "$run"
tree=$(git rev-parse 'HEAD^{tree}')
for arch in amd64 arm64; do
    gh run download "$run" -n "packages-$component-$arch" -D "$arch"
    test "$(cat "$arch/source-tree")" = "$tree"
done
