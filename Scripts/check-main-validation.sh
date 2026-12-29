#!/usr/bin/env bash
# Run on the unprivileged Linux job. Never trust a PR, a tag run or another SHA.
set -euo pipefail
[[ "$GITHUB_REF" =~ ^refs/tags/testflight-[0-9]{8}-[0-9]+$ ]]
git merge-base --is-ancestor HEAD refs/remotes/origin/main
sha=$(git rev-parse HEAD)
api="repos/$GITHUB_REPOSITORY/actions"
query="$api/workflows/validate.yml/runs?branch=main&event=push&head_sha=$sha&per_page=1"

while true; do
    runs=$(gh api "$query")
    if jq -e '.total_count == 0 and .workflow_runs == []' <<<"$runs" >/dev/null; then
        echo 'No main push validation found. Running full tests.'
        echo 'mode=test' >> "$GITHUB_OUTPUT"
        exit 0
    fi
    run=$(jq -ce --arg sha "$sha" '.workflow_runs[0] | select(
        .head_sha == $sha and .head_branch == "main" and .event == "push" and
        .path == ".github/workflows/validate.yml")' <<<"$runs")
    id=$(jq -er '.id | numbers' <<<"$run")
    case $(jq -er '.status' <<<"$run") in
        completed) break ;;
        queued|in_progress|pending|waiting|requested)
            echo "Waiting for main validation $id"
            sleep 30 ;;
        *) echo '::error::Unknown validation status.'; exit 1 ;;
    esac
done

url="$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$id"
if ! jq -e '.conclusion == "success"' <<<"$run" >/dev/null; then
    echo "::error::Main validation did not pass. Check $url before retrying."
    exit 1
fi

# Reuse only an actual successful main Apple job on this exact SHA.
jobs=$(gh api "$api/runs/$id/jobs?filter=latest")
if jq -e --arg sha "$sha" 'any(.jobs[]; .name == "apple" and
    .head_sha == $sha and .conclusion == "success")' <<<"$jobs" >/dev/null; then
    echo "Reusing [main validation]($url) for $sha." >> "$GITHUB_STEP_SUMMARY"
    echo 'mode=reuse' >> "$GITHUB_OUTPUT"
    exit 0
fi
# Explicitly deferred main validation is not successful testing. The release
# Runner must execute all tests on this exact SHA before signing/uploading.
if [[ "$(git show -s --format=%s "$sha")" == '[testflight-next] '* ]] &&
   jq -e --arg sha "$sha" 'any(.jobs[]; .name=="release_defer" and .head_sha==$sha and .conclusion=="success") and
       any(.jobs[]; .name=="apple" and .conclusion=="skipped")' <<<"$jobs" >/dev/null; then
    echo "Completing deferred main validation on the release Runner for $sha." >> "$GITHUB_STEP_SUMMARY"
    echo 'mode=test' >> "$GITHUB_OUTPUT"
    exit 0
fi
echo "::error::Missing successful apple job for $sha. Check $url."
exit 1
