#!/bin/bash
set -euo pipefail

# False-positive corpus: run cargo-lock-check with default settings against the
# current Cargo.lock of well-known projects and tabulate findings per check.
# Findings are expected and reported, not failed on; only a tool error fails.

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
OUT="$RUNNER_TEMP/corpus"
mkdir -p "$OUT"

PROJECTS=(
    BurntSushi/ripgrep sharkdp/bat sharkdp/fd astral-sh/uv cargo-bins/cargo-binstall
    helix-editor/helix tokio-rs/axum tokio-rs/console nushell/nushell starship/starship
    denoland/deno zed-industries/zed
)

summary '### False-positive corpus (default config: no allowlist, no exemptions)'
summary ''
summary '| Project | Commit | Lockfile format | crates.io packages | Recent (API lookups) | CLC001 foreign source | CLC007 checksum | CLC006 not in index | CLC003 regression | Skipped-lookup notifications (not results) | Seconds |'
summary '|---|---|---|---|---|---|---|---|---|---|---|'

count() {
    jq --arg rule "$2" --arg re "$3" \
        '[.runs[].results[] | select(.ruleId == $rule and (.message.text | test($re)))] | length' "$1"
}

for project in "${PROJECTS[@]}"; do
    name="${project##*/}"
    dir="$OUT/$name"
    mkdir -p "$dir/src"
    sha="$(git ls-remote "https://github.com/$project" HEAD | cut -f1)"
    curl -sSf -o "$dir/src/Cargo.lock" "https://raw.githubusercontent.com/$project/$sha/Cargo.lock"

    printf '\n=== %s @ %s ===\n' "$project" "$sha"
    start="$SECONDS"
    rc=0
    cargo-lock-check "$dir/src" "$dir/output.sarif" 2> "$dir/log.txt" || rc=$?
    cat "$dir/log.txt"
    if [[ "$rc" -ne 0 ]]; then
        summary "| $project | \`${sha:0:10}\` | | tool error (exit $rc) | | | | | | | $((SECONDS - start)) |"
        FAILED=1
        continue
    fi
    show_findings "$dir/output.sarif"
    packages="$(sed -n 's/.* \([0-9]*\) crates.io package.*/\1/p' "$dir/log.txt")"
    recent="$(sed -n 's/.*: \([0-9]*\) crates\{0,1\} with a version published.*/\1/p' "$dir/log.txt")"
    summary "| $project | \`${sha:0:10}\` | $(sed -n 's/^version = \([0-9]*\)$/\1/p' "$dir/src/Cargo.lock" | grep . || printf 1) | $packages | $recent | $(count "$dir/output.sarif" CLC001 .) | $(count "$dir/output.sarif" CLC007 .) | $(count "$dir/output.sarif" CLC006 .) | $(count "$dir/output.sarif" CLC003 .) | $(jq '[.runs[].invocations[]?.toolExecutionNotifications[]?] | length' "$dir/output.sarif") | $((SECONDS - start)) |"
done

summary ''
summary '<details><summary>Every finding</summary>'
summary ''
summary '```'
for project in "${PROJECTS[@]}"; do
    name="${project##*/}"
    [[ -f "$OUT/$name/output.sarif" ]] || continue
    summary "## $project"
    summary "$(jq -r '.runs[].results[] | "[\(.level)] \(.ruleId) \(.message.text | split(". ")[0])"' "$OUT/$name/output.sarif")"
done
summary '```'
summary '</details>'

exit "$FAILED"
