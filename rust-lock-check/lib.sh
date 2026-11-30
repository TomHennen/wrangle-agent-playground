#!/bin/bash
# Shared helpers for the rust-lock-check evidence scripts.

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADAPTER="$HERE/../wrangle/tools/cargo-lock-check/adapter.sh"
CRATES_IO='registry+https://github.com/rust-lang/crates.io-index'
FAILED=0

summary() {
    printf '%s\n' "$*" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
}

# rules <sarif> — comma-joined sorted rule ids, one per result.
rules() {
    jq -r '[.runs[].results[].ruleId] | sort | join(",")' "$1"
}

show_findings() {
    jq -r '.runs[].results[] | "  [\(.level)] \(.ruleId) \(.locations[0].physicalLocation.artifactLocation.uri):\(.locations[0].physicalLocation.region.startLine) \(.message.text)"' "$1"
}

# expect <label> <want_exit> <want_rules> <src_dir> — run the real adapter.
expect() {
    local label="$1" want_exit="$2" want_rules="$3" src="$4" out got_exit=0 got_rules verdict=PASS
    out="$(mktemp -d)"
    printf '\n=== %s ===\n' "$label"
    "$ADAPTER" "$src" "$out" || got_exit=$?
    got_rules="$(rules "$out/output.sarif" 2>/dev/null || printf 'no-sarif')"
    show_findings "$out/output.sarif" 2>/dev/null || true
    if [[ "$got_exit" -ne "$want_exit" || "$got_rules" != "$want_rules" ]]; then
        verdict=FAIL
        FAILED=1
    fi
    summary "| $label | exit $want_exit, rules \`${want_rules:-none}\` | exit $got_exit, rules \`${got_rules:-none}\` | $verdict |"
}

# lock_with <dir> <name> <version> <source> [checksum] — a one-dependency
# Cargo.lock. The checksum defaults to the one the live index lists, as Cargo
# would record; `none` omits the line.
lock_with() {
    local sum="${5:-}"
    mkdir -p "$1"
    if [[ -z "$sum" && "$4" == "$CRATES_IO" ]]; then
        sum="$(python3 -I "$HERE/index_cksum.py" "$2" "$3")"
    fi
    printf 'version = 4\n\n[[package]]\nname = "app"\nversion = "0.1.0"\ndependencies = ["%s"]\n\n[[package]]\nname = "%s"\nversion = "%s"\nsource = "%s"\n' \
        "$2" "$2" "$3" "$4" > "$1/Cargo.lock"
    if [[ -n "$sum" && "$sum" != none ]]; then
        printf 'checksum = "%s"\n' "$sum" >> "$1/Cargo.lock"
    fi
}
