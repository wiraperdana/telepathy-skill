#!/usr/bin/env bash
set -uo pipefail
T="$(cd "$(dirname "$0")/.." && pwd)/skills/telepathy/scripts/telepathy.sh"
export TELEPATHY_DIR TELEPATHY_POLL=0.05
TELEPATHY_DIR=$(mktemp -d)
MOCK_RUNNER="$TELEPATHY_DIR/mock-runner.sh"
cat > "$MOCK_RUNNER" <<'MOCK'
#!/usr/bin/env bash
target="$1"; mode="$2"
prompt=$(cat)
if grep -q "EMIT_SECRET" <<<"$prompt"; then
  echo "leaked API_KEY=supersecretvalue123"
  exit 0
fi
printf 'MOCK_OK target=%s mode=%s env=%s\n' "$target" "$mode" "${TARGET_ENV_TAG:-caller}"
MOCK
chmod +x "$MOCK_RUNNER"

WATCH_PID=""
cleanup() {
  [ -n "$WATCH_PID" ] && kill "$WATCH_PID" 2>/dev/null || true
  rm -rf "$TELEPATHY_DIR"
}
trap cleanup EXIT

fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
t() { bash "$T" "$@"; }

# Original 12 mailbox tests
ID=$(t send claude codex question "Hi" <<<'body `x` $HOME' | sed -n 's/^id: //p')
ok "inbox shows it" '[[ "$(t inbox codex)" == *"claude -> codex | question | Hi"* ]]'
ok "body is literal" '[[ "$(t read $ID)" == *"body \`x\` \$HOME"* ]]'
ok "reply goes to sender" '[[ "$(t reply $ID codex answer Re <<<yes)" == *"to: claude"*"reply-to: $ID"* ]]'
t done "$ID" codex >/dev/null; ok "done hides it" '[[ "$(t inbox codex)" == "No new messages." ]]'
t send aider all info News <<<x >/dev/null
ok "all reaches everyone but sender" '[[ "$(t inbox codex)" == *News* && "$(t inbox new-one)" == *News* && "$(t inbox aider)" == "No new messages." ]]'
ok "agents listed" '[[ "$(t agents | tr "\n" " ")" == "aider claude codex " ]]'
ok "secret refused" '! t send claude codex info x <<<"API_KEY=abcdefgh" 2>/dev/null'
ok "bad name refused" '! t send ../x codex info x <<<y 2>/dev/null'
ok "bad id refused" '! t read ../../etc/passwd 2>/dev/null'
ok "partial kind refused" '! t send claude codex "request" x <<<y 2>/dev/null'
ok "private files" '[[ -z "$(find "$TELEPATHY_DIR" -maxdepth 1 -name "*.md" \( -perm -040 -o -perm -020 -o -perm -010 -o -perm -004 -o -perm -002 -o -perm -001 \))" ]]'
for i in $(seq 20); do t send bot$i many info n$i <<<z >/dev/null & done; wait
ok "parallel sends all arrive" '[[ "$(t inbox many | grep -c bot)" == 20 ]]'

# New wait, kinesis, and target-environment watch tests
WID=$(t send alpha beta task "Wait test" <<<'check' | sed -n 's/^id: //p')
(sleep 0.15; t reply "$WID" beta answer "Done wait" <<<'wait-reply-ok' >/dev/null) &
WOUT=$(t wait "$WID" alpha 5)
ok "wait receives delayed reply" '[[ "$WOUT" == *"wait-reply-ok"* && "$WOUT" == *"reply-to: $WID"* ]]'

TOID=$(t send alpha beta task "Timeout test" <<<'nobody replies' | sed -n 's/^id: //p')
t wait "$TOID" alpha 1 >/dev/null 2>&1; WRC=$?
ok "wait exits 124 on timeout" '[[ $WRC -eq 124 ]]'
t done "$TOID" beta >/dev/null

KOUT=$(TELEPATHY_RUNNER="$MOCK_RUNNER" t kinesis antigravity claude "Direct headless" <<<'check code' 2>/dev/null)
ok "kinesis direct runs readonly and returns reply" '[[ "$KOUT" == *"===== SENT ====="* && "$KOUT" == *"===== RECEIVED ====="* && "$KOUT" == *"MOCK_OK target=claude mode=readonly env=caller"* ]]'

KWOUT=$(TELEPATHY_RUNNER="$MOCK_RUNNER" t kinesis --allow-write antigravity codex "Direct write" <<<'edit code' 2>/dev/null)
ok "kinesis --allow-write passes write mode" '[[ "$KWOUT" == *"MOCK_OK target=codex mode=write env=caller"* ]]'

KSEC=$(TELEPATHY_RUNNER="$MOCK_RUNNER" t kinesis antigravity claude "Secret check" <<<'EMIT_SECRET' 2>/dev/null)
ok "kinesis redacts secrets from runner output" '[[ "$KSEC" == *"[redacted: runner output matched telepathy secret filter]"* && "$KSEC" != *"supersecretvalue123"* ]]'

ok "kinesis refuses target all" '! TELEPATHY_RUNNER="$MOCK_RUNNER" t kinesis antigravity all "Bad" <<<x >/dev/null 2>&1'

# Start watcher in a distinct simulated target environment (readonly)
TARGET_ENV_TAG="target-terminal" TELEPATHY_RUNNER="$MOCK_RUNNER" bash "$T" watch gamma --interval 0.05 >/dev/null 2>&1 &
WATCH_PID=$!
sleep 0.25

# Caller passes --allow-write, but readonly watcher MUST keep readonly mode and run in target-terminal env!
KWO=$(TARGET_ENV_TAG="caller-sandbox" TELEPATHY_RUNNER="$MOCK_RUNNER" t kinesis --allow-write --timeout 5 antigravity gamma "Via watch" <<<'run in target env' 2>/dev/null)
ok "kinesis routes to active watch in target env without escalating mode" '[[ "$KWO" == *"MOCK_OK target=gamma mode=readonly env=target-terminal"* ]]'

kill "$WATCH_PID" 2>/dev/null || true
wait "$WATCH_PID" 2>/dev/null || true
WATCH_PID=""

exit $fail
