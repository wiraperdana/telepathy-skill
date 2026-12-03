#!/usr/bin/env bash
# telepathy: a plain-text mailbox for coding agents on one machine. Needs only bash and coreutils.
set -euo pipefail; umask 077
die() { echo "ERROR: $*" >&2; exit 1; }
# One mailbox per project. All worktrees of a git repo share one mailbox.
project() {
  local top; top=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || top=$PWD
  printf '%s-%s' "$(basename "${top%/.git}" | tr -cd 'A-Za-z0-9._-')" "$(printf %s "$top" | cksum | cut -d' ' -f1)"
}
BOX="${TELEPATHY_DIR:-$HOME/.telepathy/$(project)}"; mkdir -p "$BOX"
KINDS='task review-request review question answer info'
name() { [[ "$1" =~ ^[a-z0-9-]{2,20}$ ]] || die "agent names use a-z, 0-9 and '-' (2-20 characters)"; }
file() { [[ "${1:-}" =~ ^[0-9]{8}-[0-9]{6}-[0-9]{4}$ ]] || die "bad message id"; local f=("$BOX/$1"__*.md); [ -f "${f[0]}" ] || die "no message $1"; printf %s "${f[0]}"; }
field() { sed -n "s/^$1: //p" "$2" | head -n 1; }
is_done() { [ -e "$BOX/$1.$2.done" ]; }
send() { # from to kind subject [reply-to]; body on stdin
  name "$1"; name "$2"; [ "$1" != all ] || die "'all' cannot send"
  grep -qw -- "$3" <<<"$KINDS" || die "kind must be one of: $KINDS"
  local body id f subject; body=$(cat); [ -n "${body//[[:space:]]/}" ] || die "empty body"; subject=$(tr '\r\n' '  ' <<<"$4" | sed 's/ *$//')
  if grep -qE 'BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{20,}|sk-[A-Za-z0-9_-]{20,}|AKIA[A-Z0-9]{16}|GOCSPX-|(SECRET|TOKEN|PASSWORD|API_KEY)[A-Z_]*=[^[:space:]]{6,}' <<<"$subject $body"; then die "this looks like it contains a secret; not sent"; fi
  # mkdir claims the id, so two senders never share one.
  while :; do id=$(date +%Y%m%d-%H%M%S)-$(printf %04d $((RANDOM % 10000))); compgen -G "$BOX/${id}__*" >/dev/null && continue; mkdir "$BOX/.$id" 2>/dev/null && break; done
  f="$BOX/${id}__$1__$2.md"
  { echo "id: $id"; echo "from: $1"; echo "to: $2"; echo "kind: $3"; echo "subject: $subject"; [ -z "${5:-}" ] || echo "reply-to: $5"; echo "time: $(date '+%Y-%m-%d %H:%M %z')"; echo; printf '%s\n' "$body"; } > "$BOX/.$id/m"
  mv "$BOX/.$id/m" "$f"; rmdir "$BOX/.$id"
  echo "===== SENT ====="; cat "$f"; echo "===== END ====="
}
case "${1:-}" in
  send) shift; [ $# -ge 4 ] || die "send FROM TO KIND SUBJECT < body"; send "$1" "$2" "$3" "$4";;
  reply) shift; [ $# -ge 4 ] || die "reply ID FROM KIND SUBJECT < body"; f=$(file "$1"); send "$2" "$(field from "$f")" "$3" "$4" "$1";;
  inbox) name "${2:-}"; n=0; for f in "$BOX"/*__"$2".md "$BOX"/*__all.md; do [ -f "$f" ] || continue; id=$(field id "$f"); d=$(field from "$f"); { [ "$d" = "$2" ] || is_done "$id" "$2"; } && continue; n=$((n+1)); echo "$id | $d -> $(field to "$f") | $(field kind "$f") | $(field subject "$f")"; done; [ $n -gt 0 ] || echo "No new messages.";;
  read) f=$(file "${2:-}"); echo "===== RECEIVED ====="; cat "$f"; echo "===== END =====";;
  done) file "${2:-}" >/dev/null; name "${3:-}"; : > "$BOX/$2.$3.done"; echo "$2 marked done by $3.";;
  agents) for f in "$BOX"/*__*.md; do [ -f "$f" ] || continue; field from "$f"; field to "$f"; done | grep -vx all | sort -u;;
  where) echo "$BOX";;
  *) echo "telepathy.sh send FROM TO KIND SUBJECT | reply ID FROM KIND SUBJECT | inbox AGENT | read ID | done ID AGENT | agents | where"; echo "TO may be 'all'. KIND: $KINDS. Body comes from stdin."; exit 1;;
esac
