#!/bin/bash
set -euo pipefail

# WL007 and WL008 each fire on a minimal fixture and stay quiet on the paved
# path. Each fixture is a repository root holding a Dependabot config and one
# workflow; only WL007/WL008 results are compared.

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
WORK="$(mktemp -d)"

summary '### wrangle-lint WL007 / WL008'
summary ''
summary '| Fixture | Expected | Got (all rules) | Verdict |'
summary '|---|---|---|---|'

check() {
    local fixture="$1" want="$2" got all verdict=PASS
    printf '\n=== %s ===\n' "$fixture"
    wrangle-lint "$HERE/fixtures/$fixture" "$WORK/$fixture.sarif"
    show_findings "$WORK/$fixture.sarif"
    all="$(rules "$WORK/$fixture.sarif")"
    got="$(jq -r '[.runs[].results[].ruleId | select(. == "WL007" or . == "WL008")] | unique | join(",")' "$WORK/$fixture.sarif")"
    if [[ "$got" != "$want" ]]; then
        verdict=FAIL
        FAILED=1
    fi
    summary "| \`$fixture\` | \`${want:-none}\` | \`${all:-none}\` | $verdict |"
}

check wl007 WL007
check wl008 WL008
check wl008-handrolled WL008
check paved ''

exit "$FAILED"
