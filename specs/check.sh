#!/usr/bin/env bash
# Model-checks every spec in specs/ with TLC. Each <Spec>.cfg must pass; each <Spec>-<variant>.cfg is a broken
# variant of the code and must fail (it proves the check can catch the bug it guards against).
# Usage: specs/check.sh [Spec]   Needs Java 11+ and tla2tools.jar (mise: java, http-tla2tools; or set JAVA, TLA2TOOLS).
set -uo pipefail
cd "$(dirname "$0")"
JAVA="${JAVA:-$(ls -d ~/.local/share/mise/installs/java/temurin-2*/bin/java 2>/dev/null | tail -1)}"
TLA2TOOLS="${TLA2TOOLS:-$(ls ~/.local/share/mise/installs/http-tla2tools/*/tla2tools.jar 2>/dev/null | tail -1)}"
[ -x "$JAVA" ] && [ -f "$TLA2TOOLS" ] || { echo "needs Java 11+ and tla2tools.jar: set JAVA and TLA2TOOLS"; exit 2; }
results=$(mktemp -d)
run() { # cfg spec expect(pass|fail)
    # Each run in a copy of its own, its temporary files too (TLC unpacks its own modules there): runs side by side
    # sometimes failed to parse.
    local dir; dir=$(mktemp -d); cp ./*.tla "$1" "$dir/"
    local out; out=$(cd "$dir" && "$JAVA" -XX:+UseParallelGC -Djava.io.tmpdir="$dir" -cp "$TLA2TOOLS" tlc2.TLC -workers auto -metadir states -config "$1" "$2" 2>&1)
    rm -rf "$dir"
    local got=fail; grep -q "No error has been found" <<<"$out" && got=pass
    local why; why=$(grep -m1 -E "Invariant .* is violated|Temporal properties were violated|^Error: [^T]" <<<"$out")
    if [ "$got" = "$3" ]; then echo "ok    ${1%.cfg} ($got${why:+: $why})"
    else echo "WRONG ${1%.cfg}: expected $3, got $got ${why}"; [ "$got" = fail ] && grep -A200 "behavior up to this point" <<<"$out" | head -120; fi
}
if [ $# -gt 0 ]; then specs=("$1.tla"); else specs=(*.tla); fi
for tla in "${specs[@]}"; do
    spec="${tla%.tla}"
    [ -f "$spec.cfg" ] && { run "$spec.cfg" "$tla" pass > "$results/$spec" & }
    for v in "$spec"-*.cfg; do [ -f "$v" ] && { run "$v" "$tla" fail > "$results/${v%.cfg}" & }; done
done
wait
cat "$results"/*
! grep -q "^WRONG" "$results"/*; status=$?
rm -rf "$results"
exit $status
