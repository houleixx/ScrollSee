#!/usr/bin/env bash
# A release-intended merge still needs full validation on the tagged SHA.
# Defer only a verified same-repo merge whose exact PR tree passed Apple CI.
set -euo pipefail
sha=$(git rev-parse HEAD)
read -r -a parents <<< "$(git rev-list --parents -n 1 "$sha")"
fallback() {
    echo "No verified PR merge to defer ($1); run normal main validation."
    echo 'mode=test' >> "$GITHUB_OUTPUT"
    exit 0
}
[[ "${#parents[@]}" == 3 ]] || fallback 'not a two-parent merge'
[[ "$(git show -s --format=%s "$sha")" == '[testflight-next] '* ]] || fallback 'no release intent'
pr_head=${parents[2]}
pr_base=${parents[1]}
api="repos/$GITHUB_REPOSITORY"
# GitHub clears workflow_run.pull_requests after a PR is merged.
# Instead resolve the PR from the merge commit and verify both parent SHAs.
prs=$(gh api "$api/commits/$sha/pulls")
candidate=$(jq -ce --arg sha "$sha" --arg head "$pr_head" --arg base "$pr_base" --arg repo "$GITHUB_REPOSITORY" '
    [.[] | select(.state=="closed" and .merged_at!=null and .merge_commit_sha==$sha and
        .head.sha==$head and .base.sha==$base and .head.repo.full_name==$repo and
        .base.repo.full_name==$repo and .base.ref=="main")] |
    if length==1 then .[0] else empty end' <<< "$prs") || fallback 'missing unique merged PR'
pr=$(jq -er '.number' <<< "$candidate")
details=$(gh api "$api/pulls/$pr")
jq -e --arg sha "$sha" --arg head "$pr_head" --arg base "$pr_base" --arg repo "$GITHUB_REPOSITORY" '
    .merged==true and .merge_commit_sha==$sha and .head.sha==$head and .base.sha==$base and
    .head.repo.full_name==$repo and .base.repo.full_name==$repo and .base.ref=="main"' <<< "$details" >/dev/null || fallback 'PR metadata mismatch'
# Stronger than a mutable run association: the tested PR head contains the
# exact merge base, and the merge tree is identical to that tested head.
git merge-base --is-ancestor "$pr_base" "$pr_head" || fallback 'PR head does not contain merge base'
[[ "$(git rev-parse "$sha^{tree}")" == "$(git rev-parse "$pr_head^{tree}")" ]] || fallback 'merge tree differs from PR head'
branch=$(jq -er '.head.ref' <<< "$details")
merged_at=$(jq -er '.merged_at' <<< "$details")
runs=$(gh api "$api/actions/workflows/validate.yml/runs?event=pull_request&head_sha=$pr_head&per_page=100")
id=$(jq -er --arg head "$pr_head" --arg repo "$GITHUB_REPOSITORY" --arg branch "$branch" --arg merged "$merged_at" '
    [.workflow_runs[] | select(.head_sha==$head and .head_branch==$branch and
        .head_repository.full_name==$repo and .repository.full_name==$repo and
        .event=="pull_request" and .path==".github/workflows/validate.yml" and
        .status=="completed" and .conclusion=="success" and .updated_at<=$merged)] |
    first.id' <<< "$runs") || fallback 'no successful PR run before merge'
jobs=$(gh api "$api/actions/runs/$id/jobs?filter=latest")
jq -e --arg head "$pr_head" 'any(.jobs[]; .name=="apple" and .head_sha==$head and .conclusion=="success")' <<< "$jobs" >/dev/null || fallback 'missing successful Apple job'
echo 'mode=defer' >> "$GITHUB_OUTPUT"
printf 'PR #%s (run %s) was validated; full main SHA validation is deferred to the explicit TestFlight release job, not skipped.\n' "$pr" "$id" | tee -a "$GITHUB_STEP_SUMMARY"
