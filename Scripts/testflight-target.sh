#!/usr/bin/env bash
# Select the last code commit on main, ignoring only consecutive single-parent
# commits that change exactly the release request file. No PR or test-result
# trust is introduced: validate.yml still verifies the exact target SHA.
set -euo pipefail
request=.github/testflight-request.txt
exclude=':(exclude,top,literal).github/testflight-request.txt'
head=$(git rev-parse --verify "${1:?main commit required}^{commit}")
target=$head
git merge-base --is-ancestor "$head" refs/remotes/origin/main

while true; do
    read -r -a commits <<< "$(git rev-list --parents -n 1 "$target")"
    # Never skip merge commits or a root commit.
    [[ ${#commits[@]} -eq 2 ]] || break
    parent=${commits[1]}
    if git diff --quiet --no-ext-diff --ignore-submodules=none "$parent" "$target" -- . "$exclude"; then
        # Require an actual change to the request file, not an empty commit.
        if git diff --quiet --no-ext-diff "$parent" "$target" -- "$request"; then
            break
        else
            status=$?
            [[ "$status" -eq 1 ]] || exit "$status"
        fi
        target=$parent
    else
        status=$?
        [[ "$status" -eq 1 ]] || exit "$status"
        break
    fi
done

if [[ "$target" == "$head" ]]; then
    echo '::error::Commit the TestFlight request separately from all other changes.' >&2
    exit 1
fi
# Defense in depth: compare all tracked build/test inputs, including CI scripts.
git diff --quiet --no-ext-diff --ignore-submodules=none "$target" "$head" -- . "$exclude"
printf '%s\n' "$target"
