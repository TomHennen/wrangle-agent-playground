#!/bin/bash
set -euo pipefail

# Negative fixtures: each must fail the adapter (exit 1) for the stated rule,
# and the documented override must make it pass.

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
WORK="$(mktemp -d)"

summary '### Negative fixtures'
summary ''
summary '| Case | Expected | Got | Verdict |'
summary '|---|---|---|---|'

# 1. A git-sourced dependency.
cp -r "$HERE/fixtures/git-source" "$WORK/git"
expect 'git-sourced dependency' 1 CLC001 "$WORK/git"
mkdir -p "$WORK/git/.wrangle"
printf '{"allowed-sources": ["git+https://github.com/BurntSushi/memchr"]}\n' > "$WORK/git/.wrangle/cargo-lock-check.json"
expect 'git-sourced dependency, source allowlisted' 0 '' "$WORK/git"

# A manifest with no lockfile is not a clean scan; a tree with no Rust is.
mkdir -p "$WORK/nolock" "$WORK/norust"
printf '[package]\nname = "lib"\nversion = "0.1.0"\n' > "$WORK/nolock/Cargo.toml"
printf 'no Rust here\n' > "$WORK/norust/README.md"
expect 'Cargo.toml without a Cargo.lock' 1 CLC004 "$WORK/nolock"
expect 'no Rust in the tree' 0 '' "$WORK/norust"

# 2. A version published within the last 7 days, picked now from crates.io's
# update feed (see pick_fresh.py).
curl -sSf -A 'wrangle-cargo-lock-check-evidence' -o "$WORK/updates.xml" https://static.crates.io/rss/updates.xml
read -r FRESH_NAME FRESH_VERSION FRESH_DATE < <(python3 -I "$HERE/pick_fresh.py" "$WORK/updates.xml")
printf 'picked %s %s, published %s (now %s)\n' "$FRESH_NAME" "$FRESH_VERSION" "$FRESH_DATE" "$(date -u +%FT%TZ)"
summary ''
summary "Fresh version picked at run time: \`$FRESH_NAME@$FRESH_VERSION\`, published $FRESH_DATE."
summary ''
summary '| Case | Expected | Got | Verdict |'
summary '|---|---|---|---|'

lock_with "$WORK/fresh" "$FRESH_NAME" "$FRESH_VERSION" "$CRATES_IO"
out="$(mktemp -d)"
"$ADAPTER" "$WORK/fresh" "$out" && fresh_exit=0 || fresh_exit=$?
show_findings "$out/output.sarif"
# The cooldown must fire on the publish time itself, not on "no publish time".
if [[ "$fresh_exit" -eq 1 ]] && jq -e '[.runs[].results[] | select(.ruleId == "CLC002" and (.message.text | test("was published .* less than 7 days ago")))] | length == 1' "$out/output.sarif" >/dev/null; then
    summary "| version published in the last 7 days | exit 1, CLC002 naming the publish time | exit $fresh_exit, rules \`$(rules "$out/output.sarif")\` | PASS |"
else
    summary "| version published in the last 7 days | exit 1, CLC002 naming the publish time | exit $fresh_exit, rules \`$(rules "$out/output.sarif")\` | FAIL |"
    FAILED=1
fi

# 3. The same lockfile with a justified exemption.
mkdir -p "$WORK/fresh/.wrangle"
jq -n --arg p "$FRESH_NAME@$FRESH_VERSION" \
    '{exemptions: [{package: $p, justification: "evidence run: exemption must silence the cooldown"}]}' \
    > "$WORK/fresh/.wrangle/cargo-lock-check.json"
cat "$WORK/fresh/.wrangle/cargo-lock-check.json"
expect 'same lockfile, version exempted' 0 '' "$WORK/fresh"

# 4. An exemption with no justification is refused.
jq -n --arg p "$FRESH_NAME@$FRESH_VERSION" '{exemptions: [{package: $p, justification: ""}]}' \
    > "$WORK/fresh/.wrangle/cargo-lock-check.json"
expect 'exemption without a justification' 2 'no-sarif' "$WORK/fresh"

exit "$FAILED"
