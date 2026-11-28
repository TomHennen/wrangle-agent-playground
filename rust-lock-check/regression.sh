#!/bin/bash
set -euo pipefail

# Publishing regression (CLC003): a real crate whose history has both
# trustpub_data states, live while its token-published release is inside the
# 30-day window, and on recorded data regardless.

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
WORK="$(mktemp -d)"
UA='wrangle-cargo-lock-check-evidence'

history() {
    curl -sSf -A "$UA" "https://crates.io/api/v1/crates/$1/versions?per_page=12&sort=date" \
        | jq -r '.versions[] | "  \(.num)\t\(.created_at)\t\(if .trustpub_data then "trusted (\(.trustpub_data.repository))" else "token" end)"'
    sleep 1
}

summary '### Publishing regression'
summary ''
printf '\ncrates.io API, newest first — dugong:\n'
history dugong
printf '\ncrates.io API, newest first — bytesize:\n'
history bytesize

summary '| Case | Expected | Got | Verdict |'
summary '|---|---|---|---|'

# Live: dugong 0.9.4 was token-published on 2026-11-13, after trusted-published
# 0.10.0 (2026-11-12) and earlier. It ages out of the 30-day window on 2026-12-13.
lock_with "$WORK/token" dugong 0.9.4 "$CRATES_IO"
if [[ "$(date -u +%Y%m%d)" -lt 20261213 ]]; then
    expect 'live: token publish after trusted ones (dugong 0.9.4)' 1 CLC003 "$WORK/token"
else
    expect 'live: dugong 0.9.4 is past the 30-day window' 0 '' "$WORK/token"
fi

# Live control: jiff 1.0.1 (2026-11-18) is inside the window and trusted-published.
lock_with "$WORK/trusted" jiff 1.0.1 "$CRATES_IO"
expect 'live control: recent trusted-published version (jiff 1.0.1)' 0 '' "$WORK/trusted"

# Recorded: bytesize 2.7.0 (token, 2026-08-02) after 2.6.0 (trusted, 2026-07-31),
# replayed by the unit tests with the clock set inside the window.
printf '\n=== recorded data: go test ===\n'
if go -C "$HERE/../wrangle/tools" test ./cargo-lock-check/ -count=1 -v \
    -run 'TestChecks/(exactly_seven_days,_token_after_trusted|recent_trusted-published_version|exemption_silences)' \
    | tee "$WORK/gotest.log" && [[ "$(grep -c '^    --- PASS' "$WORK/gotest.log")" -eq 3 ]]; then
    summary '| recorded: bytesize 2.7.0 fires CLC003, 2.6.0 and an exempted 2.7.0 do not | 3 subtests pass | 3 subtests pass | PASS |'
else
    summary '| recorded: bytesize 2.7.0 fires CLC003, 2.6.0 and an exempted 2.7.0 do not | 3 subtests pass | see log | FAIL |'
    FAILED=1
fi

exit "$FAILED"
