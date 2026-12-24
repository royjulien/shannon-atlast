#!/bin/zsh
# CPU and memory of Shannon Dev in each state of a long AI session, 5 s each (about a minute).
#
#   scripts/perf/run.sh <a long Codex rollout or Claude transcript .jsonl> [label] [--optimized]
#
# Replays the session through a stand-in Codex or Claude (scripts/perf/codex, scripts/perf/claude; the real
# CLIs never run), in a copy whose session id is changed, under a stand-in home (for Claude, a stand-in
# CLAUDE_CONFIG_DIR), so nothing touches your real sessions. Grok and Gemini go through the same reading and
# Chat as Codex (OtherAIWatcher, AIMirror, ConversationFeed), so a Codex run covers them. Dev
# opens behind your other apps. --optimized measures a release build (with the debug channel), closer
# to what ships; without it, the debug build (slower, for comparing before and after only).
# Results: printed, and in $TMPDIR/shannon-perf/<label>.txt. The system GPU line is for reference only:
# every app on the Mac draws there.
set -u
cd "$(dirname "$0")/../.."
ROOT=$PWD
SRC=${1:?a Codex rollout or Claude transcript .jsonl}
LABEL=${2:-run}
WORK=${TMPDIR:-/tmp}/shannon-perf; mkdir -p $WORK
out=$WORK/$LABEL.txt; : > $out

# The session, under another id: Dev must never resume (or fork) the real one.
AI=$(python3 - "$SRC" "$WORK/rollout.jsonl" <<'PY'
import json, re, sys
src, dst = sys.argv[1:]
data = open(src, errors="replace").read()
first = json.loads(data.split("\n", 1)[0])
if first.get("type") == "session_meta":
    ai, ids = "codex", {(first.get("payload") or {}).get("id", "")}
else:  # Claude Code: its lines carry the session id
    ai, ids = "claude", set(re.findall(r'"sessionId":"([0-9a-f-]{36})"', data[:5_000_000]))
for sid in ids - {""}:
    data = data.replace(sid, "perf0000-0000-0000-0000-000000000000")
open(dst, "w").write(data)
print(ai)
PY
)
# Dev and its shells look for Claude's files here, never in ~/.claude.
export CLAUDE_CONFIG_DIR=$WORK/claude

# A sender for the debug channel (scripts/debug.sh starts swift for each command: too slow here).
[ -x $WORK/send ] || cat > $WORK/send.swift <<'SW'
import Foundation
DistributedNotificationCenter.default().postNotificationName(.init("com.julienroy.shannon.debug.dev"),
    object: CommandLine.arguments.dropFirst().joined(separator: "\u{1F}"), userInfo: nil, deliverImmediately: true)
SW
[ -x $WORK/send ] || swiftc -O -o $WORK/send $WORK/send.swift
send() { $WORK/send "$@"; }

# Dev, behind your apps, with no saved AI session to resume (that would start the real AI).
pkill -f "$ROOT/scripts/perf/(codex|claude)" 2>/dev/null
old=$(pgrep -f "Shannon Dev.app/Contents/MacOS/Shannon")
[ -n "$old" ] && { send quitNow; for _ in {1..30}; do kill -0 $old 2>/dev/null || break; sleep .2; done; kill $old 2>/dev/null; sleep .5; }
# The stand-in's copies from earlier runs (hundreds of MB each).
rm -rf "${WORK:?}/home/.codex" "${WORK:?}/claude"; mkdir -p $WORK/home/.codex/sessions/2026/12/21 $WORK/claude
python3 - <<'PY'
import json
p = ".build/dev-support/layout.json"
try: d = json.load(open(p))
except FileNotFoundError: raise SystemExit
def strip(o):
    if isinstance(o, dict):
        o.pop("agentSession", None); [strip(v) for v in o.values()]
    elif isinstance(o, list): [strip(v) for v in o]
strip(d); json.dump(d, open(p, "w"))
PY
if [[ "${3:-}" == --optimized ]]; then
    swift build -c release --build-system native -Xswiftc -DDEBUG --scratch-path .build/perf >/dev/null || exit 1
    export SHANNON_BINARY=$ROOT/.build/perf/release/Shannon
fi
SHANNON_BACKGROUND=1 SHANNON_AI_HOME=$WORK/home scripts/dev-run.sh >/dev/null 2>&1
for _ in {1..90}; do
    P=$(pgrep -f "Shannon Dev.app/Contents/MacOS/Shannon")
    if [ -n "$P" ] && [ "$P" != "$old" ]; then rm -f $WORK/m.txt; send 'mode?' $WORK/m.txt; sleep .5; [ -s $WORK/m.txt ] && break; fi
    sleep .5
done
[ -s $WORK/m.txt ] || { echo "Dev didn't start"; exit 1; }

gpu() { ioreg -r -d 1 -w 0 -c IOAccelerator 2>/dev/null | grep -o '"Device Utilization %"=[0-9]*' | head -1 | cut -d= -f2; }
measure() {
    local g1=$(gpu)
    local line=$(top -l 2 -s 5 -pid $P -stats pid,cpu,mem,threads 2>/dev/null | awk -v p=$P '$1+0==p{l=$0} END{print l}')
    printf "%-34s cpu %5s%%  mem %6s  threads %3s | system gpu %s%%→%s%%\n" "$1" $(echo $line | awk '{print $2, $3, $4}') "$g1" "$(gpu)" | tee -a $out
}
start() { pkill -f "$ROOT/scripts/perf/$AI"; sleep .5; send type "clear; $1 FAKE_HOME=$WORK/home FAKE_SRC=$WORK/rollout.jsonl $ROOT/scripts/perf/$AI\n"; }
fake() { start "$1"; sleep 3; }
lines=$(wc -l < $WORK/rollout.jsonl)
[ -x $WORK/lag ] || swiftc -O -o $WORK/lag scripts/perf/lag.swift

echo "$AI session: $lines lines, $(( $(stat -f %z $WORK/rollout.jsonl) / 1000000 )) MB" | tee -a $out
send pickView chat; sleep .3
start "FAKE_IDLE=1 FAKE_ID=p$RANDOM"
printf "%-34s %s\n" "opening it (6 s)" "$($WORK/lag 6 $WORK)" | tee -a $out
fake "FAKE_IDLE=1 FAKE_ID=p$RANDOM";                     measure "chat, finished session, idle"
fake "FAKE_ID=p$RANDOM";                                 measure "chat, working (no new lines)"
fake "FAKE_DELAY=0.15 FAKE_START=$((lines - 400)) FAKE_ID=p$RANDOM"; measure "chat, working, lines arriving"
send showSteps; sleep 1;                                 measure "chat + steps, lines arriving"
send readerScroll top; sleep 1;                          measure "chat + steps, scrolled to top"
send showSteps; send pickView both; sleep 1
fake "FAKE_TUI=1 FAKE_ID=p$RANDOM";                      measure "terminal + page, TUI redrawing"
pkill -f "$ROOT/scripts/perf/$AI"; sleep 1;              measure "terminal + page, shell idle"
echo "memory footprint: $(footprint $P 2>/dev/null | grep -m1 -o 'phys_footprint: .*')" | tee -a $out
