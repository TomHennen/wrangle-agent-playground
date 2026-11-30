#!/bin/bash
set -uo pipefail

# Measures what Cargo does with a lockfile whose checksums sit under
# [metadata], or that has a stray [metadata] checksum key. Prints; never
# fails on a cargo result.

TOOLCHAIN=1.100.0
rustup toolchain install "$TOOLCHAIN" --profile minimal >/dev/null 2>&1
CARGO=(cargo "+$TOOLCHAIN")
"${CARGO[@]}" --version

summary() {
    printf '%s\n' "$*" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
}

WORK="$(mktemp -d)"
cd "$WORK" || exit 1
"${CARGO[@]}" new --quiet app
cd app || exit 1
printf 'cfg-if = "=1.0.0"\n' >> Cargo.toml
"${CARGO[@]}" generate-lockfile
cp Cargo.lock "$WORK/L0.lock"
printf '\n--- L0: lockfile as Cargo wrote it ---\n'
cat "$WORK/L0.lock"

SRC='registry+https://github.com/rust-lang/crates.io-index'
SUM="$(sed -n 's/^checksum = "\(.*\)"/\1/p' "$WORK/L0.lock")"
ZERO=0000000000000000000000000000000000000000000000000000000000000000

# L1: correct [[package]] checksums plus a stray [metadata] checksum key.
{ cat "$WORK/L0.lock"; printf '\n[metadata]\n"checksum other 9.9.9 (%s)" = "%s"\n' "$SRC" "$ZERO"; } > "$WORK/L1.lock"
# L2: version marker, no [[package]] checksum, the real value under [metadata].
{ grep -v '^checksum = ' "$WORK/L0.lock"; printf '\n[metadata]\n"checksum cfg-if 1.0.0 (%s)" = "%s"\n' "$SRC" "$SUM"; } > "$WORK/L2.lock"
# L3: genuine format 1: no version marker, checksum under [metadata].
grep -v '^version = [0-9]*$' "$WORK/L2.lock" > "$WORK/L3.lock"

locked_sum() {
    sed -n 's/^checksum = "\(.*\)"/pkg:\1/p; s/^"checksum cfg-if 1.0.0 .*= "\(.*\)"/metadata:\1/p' Cargo.lock | tr '\n' ' '
}

measure() {
    local label="$1" lock="$2" locked_rc plain_rc changed after
    cp "$WORK/$lock.lock" Cargo.lock
    rm -rf target
    printf '\n=== %s / %s: cargo build --locked ===\n' "$label" "$lock"
    "${CARGO[@]}" build --locked $OFFLINE 2>&1 | tail -6
    locked_rc="${PIPESTATUS[0]}"
    cp "$WORK/$lock.lock" Cargo.lock
    rm -rf target
    printf '=== %s / %s: cargo build ===\n' "$label" "$lock"
    "${CARGO[@]}" build $OFFLINE 2>&1 | tail -6
    plain_rc="${PIPESTATUS[0]}"
    changed=unchanged
    cmp -s Cargo.lock "$WORK/$lock.lock" || changed=rewritten
    after="$(locked_sum)"
    diff "$WORK/$lock.lock" Cargo.lock || true
    summary "| $label | $lock | $locked_rc | $plain_rc | $changed | ${after:-none} |"
}

summary "### Cargo and \`[metadata]\` checksums ($("${CARGO[@]}" --version))"
summary ''
summary "crates.io checksum of cfg-if 1.0.0: \`$SUM\`. L0 = as Cargo wrote it; L1 = L0 plus a stray \`[metadata]\` checksum key; L2 = \`version = 4\`, checksum only under \`[metadata]\`; L3 = L2 without the \`version\` line (format 1)."
summary ''
summary '| Source | Lockfile | `build --locked` exit | `build` exit | Lockfile after `build` | cfg-if checksum after `build` |'
summary '|---|---|---|---|---|---|'

OFFLINE=''
for lock in L0 L1 L2 L3; do
    measure 'crates.io' "$lock"
done

# A replaced source serving different bytes under a different checksum.
cp "$WORK/L0.lock" Cargo.lock
"${CARGO[@]}" vendor vendor >/dev/null 2>&1
printf '\n// tampered\n' >> vendor/cfg-if/src/lib.rs
python3 -I - vendor/cfg-if <<'EOF'
import hashlib, json, sys
d = sys.argv[1]
p = d + "/.cargo-checksum.json"
c = json.load(open(p))
c["files"]["src/lib.rs"] = hashlib.sha256(open(d + "/src/lib.rs", "rb").read()).hexdigest()
c["package"] = "1" * 64
json.dump(c, open(p, "w"))
EOF
mkdir -p .cargo
printf '[source.crates-io]\nreplace-with = "shadow"\n\n[source.shadow]\ndirectory = "vendor"\n' > .cargo/config.toml
printf '\nreplaced source: vendor/cfg-if with one appended line, package checksum 1111...\n'

OFFLINE='--offline'
for lock in L0 L1 L2 L3; do
    measure 'replaced source, different bytes' "$lock"
done
exit 0
