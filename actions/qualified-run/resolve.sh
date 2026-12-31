#!/bin/bash
set -euo pipefail
if [[ -n $TAG ]]; then
    git check-ref-format "refs/tags/$TAG"
    commit=$(git rev-parse --verify "refs/tags/$TAG^{commit}")
else
    [[ $GITHUB_EVENT_NAME == push && $GITHUB_REF == refs/heads/main ]]
    commit=$(git rev-parse --verify "$GITHUB_SHA^{commit}")
fi
git merge-base --is-ancestor "$commit" origin/main
tree=$(git rev-parse "$commit^{tree}")
head=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/commits/$commit/pulls" |
    jq -er --arg sha "$commit" '[.[][] | select(.base.ref == "main" and .merged_at and .merge_commit_sha == $sha)] |
        if length == 1 then .[0].head.sha else error("expected one merged main PR") end')
test "$(gh api "repos/$GITHUB_REPOSITORY/git/commits/$head" --jq .tree.sha)" = "$tree"
run=$(gh run list --workflow "${WORKFLOW:-quality.yml}" --event pull_request --commit "$head" --limit 1 \
    --json databaseId,conclusion --jq '.[] | select(.conclusion == "success") | .databaseId')
test -n "$run"
printf 'run-id=%s\nhead=%s\n' "$run" "$head" >> "$GITHUB_OUTPUT"
