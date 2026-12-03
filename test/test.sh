#!/usr/bin/env bash
set -uo pipefail; T="$(cd "$(dirname "$0")/.." && pwd)/skills/telepathy/scripts/telepathy.sh"; export TELEPATHY_DIR; TELEPATHY_DIR=$(mktemp -d); trap 'rm -rf "$TELEPATHY_DIR"' EXIT; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
t() { bash "$T" "$@"; }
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
ok "partial kind refused" '! t send claude codex "" x <<<y 2>/dev/null'
ok "private files" '[[ -z "$(find "$TELEPATHY_DIR" -type f \( -perm -040 -o -perm -020 -o -perm -010 -o -perm -004 -o -perm -002 -o -perm -001 \))" ]]'
for i in $(seq 20); do t send bot$i many info n$i <<<z >/dev/null & done; wait; ok "parallel sends all arrive" '[[ "$(t inbox many | grep -c bot)" == 20 ]]'
exit $fail
