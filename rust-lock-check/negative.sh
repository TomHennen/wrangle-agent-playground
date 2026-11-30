#!/bin/bash
set -euo pipefail

# Negative fixtures and their controls, through the real adapter.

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

# A crates.io entry the index does not list: a version never published, and a
# crate that does not exist. A yanked version (serde 1.0.95) is still listed.
lock_with "$WORK/absent-version" serde 0.0.999 "$CRATES_IO"
lock_with "$WORK/absent-crate" zz-no-such-crate-wrangle-test 1.0.0 "$CRATES_IO"
lock_with "$WORK/yanked" serde 1.0.95 "$CRATES_IO"
printf 'live index entry for serde 1.0.95: %s\n' "$(curl -sSf -A 'wrangle-cargo-lock-check-evidence' https://index.crates.io/se/rd/serde | jq -c 'select(.vers == "1.0.95") | {vers, yanked, pubtime}')"
expect 'version never published (serde 0.0.999)' 1 CLC006 "$WORK/absent-version"
expect 'crate not on crates.io' 1 CLC006 "$WORK/absent-crate"
expect 'yanked version (serde 1.0.95)' 0 '' "$WORK/yanked"
mkdir -p "$WORK/absent-version/.wrangle"
printf '{"exemptions": [{"package": "serde@0.0.999", "justification": "evidence run"}]}\n' > "$WORK/absent-version/.wrangle/cargo-lock-check.json"
expect 'version never published, exempted' 0 '' "$WORK/absent-version"

# Lockfile checksum against the index: the real one passes; a different one, or
# none, fails. A yanked version is compared like any other.
WRONG=0000000000000000000000000000000000000000000000000000000000000000
lock_with "$WORK/sum-ok" serde 1.0.100 "$CRATES_IO"
lock_with "$WORK/sum-wrong" serde 1.0.100 "$CRATES_IO" "$WRONG"
lock_with "$WORK/sum-none" serde 1.0.100 "$CRATES_IO" none
lock_with "$WORK/sum-yanked-wrong" serde 1.0.95 "$CRATES_IO" "$WRONG"
grep -H checksum "$WORK/sum-ok/Cargo.lock"
expect 'checksum as the index lists it (serde 1.0.100)' 0 '' "$WORK/sum-ok"
expect 'checksum differs from the index' 1 CLC007 "$WORK/sum-wrong"
expect 'crates.io entry with no checksum' 1 CLC007 "$WORK/sum-none"
expect 'yanked version, checksum differs' 1 CLC007 "$WORK/sum-yanked-wrong"
# Cargo discards every checksum in a lockfile with a [metadata] checksum key.
cp -r "$WORK/sum-ok" "$WORK/sum-stray-metadata"
printf '\n[metadata]\n"checksum other 9.9.9 (%s)" = "%s"\n' "$CRATES_IO" "$WRONG" >> "$WORK/sum-stray-metadata/Cargo.lock"
lock_with "$WORK/sum-in-metadata" serde 1.0.100 "$CRATES_IO" none
printf '\n[metadata]\n"checksum serde 1.0.100 (%s)" = "%s"\n' "$CRATES_IO" "$(python3 -I "$HERE/index_cksum.py" serde 1.0.100)" >> "$WORK/sum-in-metadata/Cargo.lock"
expect 'correct checksums plus a stray [metadata] checksum key' 1 CLC007 "$WORK/sum-stray-metadata"
expect 'checksum only under [metadata]' 1 CLC007 "$WORK/sum-in-metadata"
mkdir -p "$WORK/sum-wrong/.wrangle"
printf '{"exemptions": [{"package": "serde@1.0.100", "justification": "evidence run"}]}\n' > "$WORK/sum-wrong/.wrangle/cargo-lock-check.json"
expect 'checksum differs, version exempted (not exemptable)' 1 CLC007 "$WORK/sum-wrong"

# 2. A version published within the last hours, picked now from crates.io's
# update feed (see pick_fresh.py). The tool has no age check: it must look
# the version up and report no error-level finding.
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
"$ADAPTER" "$WORK/fresh" "$out" 2> "$WORK/fresh.log" && fresh_exit=0 || fresh_exit=$?
cat "$WORK/fresh.log"
show_findings "$out/output.sarif"
errors="$(jq '[.runs[].results[] | select(.level == "error")] | length' "$out/output.sarif")"
if [[ "$errors" -eq 0 ]] && grep -q ': 1 crate with a version published in the last 30 days' "$WORK/fresh.log"; then
    summary "| version published hours ago | seen as recent, no error-level finding | exit $fresh_exit, rules \`$(rules "$out/output.sarif")\` | PASS |"
else
    summary "| version published hours ago | seen as recent, no error-level finding | exit $fresh_exit, rules \`$(rules "$out/output.sarif")\` | FAIL |"
    FAILED=1
fi

mkdir -p "$WORK/fresh/.wrangle"
# 4. An exemption with no justification is refused.
jq -n --arg p "$FRESH_NAME@$FRESH_VERSION" '{exemptions: [{package: $p, justification: ""}]}' \
    > "$WORK/fresh/.wrangle/cargo-lock-check.json"
expect 'exemption without a justification' 2 'no-sarif' "$WORK/fresh"

exit "$FAILED"
