#!/usr/bin/env bash
# Regression tests for selecting the exact main code commit; no network needed.
set -euo pipefail
selector="$(cd "$(dirname "$0")" && pwd)/testflight-target.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q -b main
git config user.name CI
git config user.email ci@example.invalid
mkdir -p .github
request=.github/testflight-request.txt
commit() {
    git add -A
    git commit -qm "$1"
    git update-ref refs/remotes/origin/main HEAD
}
select_target() { bash "$selector" "$(git rev-parse HEAD)"; }
reject() {
    if select_target >/dev/null 2>&1; then
        echo "Unexpected successful selection: $1" >&2
        exit 1
    fi
}
echo code > app.swift
commit 'initial code'
base=$(git rev-parse HEAD)
reject 'root'
echo testflight-20261229-1 > "$request"
commit 'first request'
[[ "$(select_target)" == "$base" ]]
echo testflight-20261229-2 > "$request"
commit 'second request'
[[ "$(select_target)" == "$base" ]]
echo changed >> app.swift
echo testflight-20261229-3 > "$request"
commit 'mixed code and request'
mixed=$(git rev-parse HEAD)
reject 'mixed changes'
echo testflight-20261229-4 > "$request"
commit 'request after changed code'
[[ "$(select_target)" == "$mixed" ]]
echo testflight-20261229-5 > "$request"
echo changed > .github/workflow.yml
commit 'mixed workflow and request'
reject 'mixed workflow changes'
git commit -qm 'empty commit' --allow-empty
git update-ref refs/remotes/origin/main HEAD
reject 'empty commit'
git switch -qc other
echo testflight-20261229-6 > "$request"
git add "$request"
git commit -qm 'unmerged branch request'
reject 'not on main'
git switch -q main
git merge --no-ff -qm 'merge request' other
git update-ref refs/remotes/origin/main HEAD
reject 'merge commit'
echo 'TestFlight target selection tests passed.'
