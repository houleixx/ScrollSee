#!/usr/bin/env bash
# A release-intended merge still needs full validation on the tagged SHA.
# Deferral is allowed only after the exact same-repo PR's tests passed.
set -euo pipefail
sha=$(git rev-parse HEAD)
read -r -a parents <<< "$(git rev-list --parents -n 1 "$sha")"
fallback() {
    echo 'No verified PR merge to defer; run normal main validation.'
    echo 'mode=test' >> "$GITHUB_OUTPUT"
    exit 0
}
[[ "${#parents[@]}" == 3 ]] || fallback
[[ "$(git show -s --format=%s "$sha")" == '[testflight-next] '* ]] || fallback
pr_head=${parents[2]}
pr_base=${parents[1]}
api="repos/$GITHUB_REPOSITORY"
# PR run must be from this repo, on the precise head and merge base.
runs=$(gh api "$api/actions/workflows/validate.yml/runs?event=pull_request&head_sha=$pr_head&per_page=100")
candidate=$(jq -cr --arg head "$pr_head" --arg base "$pr_base" --arg repo "$GITHUB_REPOSITORY" '
    [.workflow_runs[] | select(.head_sha==$head and .head_repository.full_name==$repo and
        .repository.full_name==$repo and .event=="pull_request" and
        .path==".github/workflows/validate.yml" and .status=="completed" and .conclusion=="success") |
        . as $run | .pull_requests[]? | select(.head.sha==$head and .base.sha==$base and
        .base.ref=="main" and .head.repo.id==.base.repo.id) |
        {id:$run.id,pr:.number}] | first // empty' <<< "$runs")
[[ -n "$candidate" ]] || fallback
id=$(jq -er '.id' <<< "$candidate")
pr=$(jq -er '.pr' <<< "$candidate")
details=$(gh api "$api/pulls/$pr")
jq -e --arg sha "$sha" --arg head "$pr_head" --arg repo "$GITHUB_REPOSITORY" '
    .merged == true and .merge_commit_sha==$sha and .head.sha==$head and
    .head.repo.full_name==$repo and .base.repo.full_name==$repo and .base.ref=="main"' <<< "$details" >/dev/null || fallback
jobs=$(gh api "$api/actions/runs/$id/jobs?filter=latest")
jq -e --arg head "$pr_head" 'any(.jobs[]; .name=="apple" and .head_sha==$head and .conclusion=="success")' <<< "$jobs" >/dev/null || fallback
echo 'mode=defer' >> "$GITHUB_OUTPUT"
printf 'PR #%s was validated; full main SHA validation is deferred to the explicit TestFlight release job, not skipped.\n' "$pr" >> "$GITHUB_STEP_SUMMARY"
