#!/usr/bin/env bash
# telepathy: a plain-text mailbox + kinesis runner for coding agents on one machine.
# Needs only bash, standard coreutils, and (for kinesis/watch) the target agent CLI.
set -euo pipefail; umask 077
die() { echo "ERROR: $*" >&2; exit 1; }

# One mailbox per project. All worktrees of a git repo share one mailbox.
project() {
  local top; top=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || top=$PWD
  printf '%s-%s' "$(basename "${top%/.git}" | tr -cd 'A-Za-z0-9._-')" "$(printf %s "$top" | cksum | cut -d' ' -f1)"
}

BOX="${TELEPATHY_DIR:-$HOME/.telepathy/$(project)}"; mkdir -p "$BOX"
KINDS='task review-request review question answer info'
POLL="${TELEPATHY_POLL:-0.2}"

name() { [[ "$1" =~ ^[a-z0-9-]{2,20}$ ]] || die "agent names use a-z, 0-9 and '-' (2-20 characters)"; }
file() {
  [[ "${1:-}" =~ ^[0-9]{8}-[0-9]{6}-[0-9]{4}$ ]] || die "bad message id"
  local f=("$BOX/$1"__*.md)
  [ -f "${f[0]}" ] || die "no message $1"
  printf %s "${f[0]}"
}
field() { sed -n "s/^$1: //p" "$2" | head -n 1; }
body_of() { awk 'seen{print} /^$/{seen=1}' "$1"; }
is_done() { [ -e "$BOX/$1.$2.done" ]; }
check_secret() {
  if grep -qE 'BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{20,}|sk-[A-Za-z0-9_-]{20,}|AKIA[A-Z0-9]{16}|GOCSPX-|(SECRET|TOKEN|PASSWORD|API_KEY)[A-Z_]*=[^[:space:]]{6,}' <<<"$1"; then
    die "this looks like it contains a secret; not sent"
  fi
}

send() { # from to kind subject [reply-to]; body on stdin
  name "$1"; name "$2"; [ "$1" != all ] || die "'all' cannot send"
  [[ " $KINDS " == *" $3 "* ]] || die "kind must be one of: $KINDS"
  local body id f subject
  body=$(cat); [ -n "${body//[[:space:]]/}" ] || die "empty body"
  subject=$(tr '\r\n' '  ' <<<"$4" | sed 's/ *$//')
  check_secret "$subject $body"
  # mkdir claims the id, so two senders never share one.
  while :; do
    id=$(date +%Y%m%d-%H%M%S)-$(printf %04d $((RANDOM % 10000)))
    compgen -G "$BOX/${id}__*" >/dev/null && continue
    mkdir "$BOX/.$id" 2>/dev/null && break
  done
  f="$BOX/${id}__$1__$2.md"
  {
    echo "id: $id"
    echo "from: $1"
    echo "to: $2"
    echo "kind: $3"
    echo "subject: $subject"
    [ -z "${5:-}" ] || echo "reply-to: $5"
    echo "time: $(date '+%Y-%m-%d %H:%M %z')"
    echo
    printf '%s\n' "$body"
  } > "$BOX/.$id/m"
  mv "$BOX/.$id/m" "$f"; rmdir "$BOX/.$id"
  echo "===== SENT ====="; cat "$f"; echo "===== END ====="
}

find_reply() { # id agent
  local f rto to from mid
  for f in "$BOX"/*__"$2".md "$BOX"/*__all.md; do
    [ -f "$f" ] || continue
    rto=$(field reply-to "$f")
    [ "$rto" = "$1" ] || continue
    from=$(field from "$f")
    [ "$from" != "$2" ] || continue
    mid=$(field id "$f")
    is_done "$mid" "$2" && continue
    printf %s "$f"
    return 0
  done
  return 1
}

wait_reply() { # id agent [timeout_sec]
  file "$1" >/dev/null; name "$2"
  local timeout="${3:-120}" start now rf
  [[ "$timeout" =~ ^[0-9]+$ ]] || die "timeout must be a whole number of seconds"
  start=$(date +%s)
  while :; do
    if rf=$(find_reply "$1" "$2"); then
      echo "===== RECEIVED ====="; cat "$rf"; echo "===== END ====="
      return 0
    fi
    now=$(date +%s)
    if (( now - start >= timeout )); then
      echo "ERROR: timed out waiting for reply to $1 after ${timeout}s" >&2
      return 124
    fi
    sleep "$POLL"
  done
}

watcher_alive() { # agent
  local wf="$BOX/.watch.$1" pid ts now
  [ -f "$wf" ] || return 1
  read -r pid ts < "$wf" || return 1
  [[ "$pid" =~ ^[0-9]+$ && "$ts" =~ ^[0-9]+$ ]] || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  now=$(date +%s)
  (( now - ts <= 15 ))
}

run_agent() { # target mode; prompt on stdin
  local target="$1" mode="$2"
  if [ -n "${TELEPATHY_RUNNER:-}" ]; then
    "$TELEPATHY_RUNNER" "$target" "$mode"
    return $?
  fi
  case "$target" in
    claude|claude-*)
      command -v claude >/dev/null 2>&1 || die "claude CLI not found in PATH"
      if [ "$mode" = "write" ]; then
        claude -p --permission-mode acceptEdits
      else
        claude -p --permission-mode plan
      fi
      ;;
    codex|codex-*)
      command -v codex >/dev/null 2>&1 || die "codex CLI not found in PATH"
      if [ "$mode" = "write" ]; then
        codex exec -s workspace-write -
      else
        codex exec -s read-only -
      fi
      ;;
    *)
      die "no built-in runner for '$target'; set TELEPATHY_RUNNER or run 'telepathy.sh watch $target'"
      ;;
  esac
}

execute_task_file() { # msg_file target mode
  local mf="$1" target="$2" mode="$3" id from subject body prompt out rc=0
  id=$(field id "$mf")
  from=$(field from "$mf")
  subject=$(field subject "$mf")
  body=$(body_of "$mf")
  prompt=$(printf 'Task from agent "%s" via telepathy (message %s, mode: %s).\nSubject: %s\n\n%s\n\nRespond concisely with your concrete findings or execution result.' "$from" "$id" "$mode" "$subject" "$body")
  set +e
  out=$(printf '%s' "$prompt" | run_agent "$target" "$mode" 2>&1)
  rc=$?
  set -e
  if [ -z "${out//[[:space:]]/}" ]; then
    out="(runner exited with code $rc and produced no output)"
  elif [ $rc -ne 0 ]; then
    out=$(printf '[exit %d]\n%s' "$rc" "$out")
  fi
  # Sanitize accidental secret patterns in automated runner output before saving.
  if grep -qE 'BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{20,}|sk-[A-Za-z0-9_-]{20,}|AKIA[A-Z0-9]{16}|GOCSPX-|(SECRET|TOKEN|PASSWORD|API_KEY)[A-Z_]*=[^[:space:]]{6,}' <<<"$out"; then
    out="[redacted: runner output matched telepathy secret filter]"
  fi
  send "$target" "$from" answer "Re: $subject" "$id" <<<"$out" >/dev/null
  : > "$BOX/$id.$target.done"
  find_reply "$id" "$from"
}

cmd_watch() { # agent [--allow-write] [--interval SEC] [--once]
  [ $# -ge 1 ] || die "watch AGENT [--allow-write] [--interval SEC] [--once]"
  local agent="$1" mode="readonly" interval="$POLL" once=0
  name "$agent"; [ "$agent" != all ] || die "'all' cannot watch"
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --allow-write) mode="write"; shift;;
      --interval) shift; [ $# -ge 1 ] || die "--interval needs a value"; interval="$1"; shift;;
      --once) once=1; shift;;
      *) die "unknown watch option: $1";;
    esac
  done
  local wf="$BOX/.watch.$agent"
  trap 'rm -f "$wf"' EXIT
  trap 'rm -f "$wf"; exit 0' INT TERM
  echo "[watch] listening as '$agent' (mode: $mode) in $BOX" >&2
  while :; do
    printf '%s %s\n' "$$" "$(date +%s)" > "$wf"
    local f id from kind rf handled=0
    for f in "$BOX"/*__"$agent".md; do
      [ -f "$f" ] || continue
      id=$(field id "$f")
      from=$(field from "$f")
      kind=$(field kind "$f")
      [ "$from" != "$agent" ] || continue
      [ "$kind" = "task" ] || continue
      is_done "$id" "$agent" && continue
      echo "[watch] executing $id from $from ($mode)..." >&2
      rf=$(execute_task_file "$f" "$agent" "$mode")
      echo "[watch] replied via $(field id "$rf")" >&2
      handled=1
      [ $once -eq 1 ] && return 0
    done
    [ $once -eq 1 ] && [ $handled -eq 1 ] && return 0
    sleep "$interval"
  done
}

cmd_kinesis() { # [--allow-write] [--timeout SEC] FROM TO SUBJECT < body
  local mode="readonly" timeout=120
  while [ $# -gt 0 ]; do
    case "$1" in
      --allow-write) mode="write"; shift;;
      --timeout) shift; [ $# -ge 1 ] || die "--timeout needs a value"; timeout="$1"; shift;;
      --) shift; break;;
      -*) die "unknown kinesis option: $1";;
      *) break;;
    esac
  done
  [ $# -ge 3 ] || die "kinesis [--allow-write] [--timeout SEC] FROM TO SUBJECT < body"
  local from="$1" to="$2" subject="$3" sent id mf rf
  [ "$to" != all ] || die "kinesis requires a single target agent, not 'all'"
  sent=$(send "$from" "$to" task "$subject")
  printf '%s\n' "$sent"
  id=$(sed -n 's/^id: //p' <<<"$sent" | head -n 1)
  mf=$(file "$id")
  if watcher_alive "$to"; then
    echo "[kinesis] active watcher detected for '$to' (running in target environment); waiting up to ${timeout}s..." >&2
    wait_reply "$id" "$from" "$timeout"
  else
    echo "[kinesis] running '$to' directly in headless mode ($mode)..." >&2
    rf=$(execute_task_file "$mf" "$to" "$mode")
    echo "===== RECEIVED ====="; cat "$rf"; echo "===== END ====="
  fi
}

case "${1:-}" in
  send) shift; [ $# -ge 4 ] || die "send FROM TO KIND SUBJECT < body"; send "$1" "$2" "$3" "$4";;
  reply) shift; [ $# -ge 4 ] || die "reply ID FROM KIND SUBJECT < body"; f=$(file "$1"); send "$2" "$(field from "$f")" "$3" "$4" "$1";;
  inbox) name "${2:-}"; n=0; for f in "$BOX"/*__"$2".md "$BOX"/*__all.md; do [ -f "$f" ] || continue; id=$(field id "$f"); d=$(field from "$f"); { [ "$d" = "$2" ] || is_done "$id" "$2"; } && continue; n=$((n+1)); echo "$id | $d -> $(field to "$f") | $(field kind "$f") | $(field subject "$f")"; done; [ $n -gt 0 ] || echo "No new messages.";;
  read) f=$(file "${2:-}"); echo "===== RECEIVED ====="; cat "$f"; echo "===== END =====";;
  done) file "${2:-}" >/dev/null; name "${3:-}"; : > "$BOX/$2.$3.done"; echo "$2 marked done by $3.";;
  wait) shift; [ $# -ge 2 ] || die "wait ID AGENT [TIMEOUT]"; wait_reply "$1" "$2" "${3:-120}";;
  watch) shift; cmd_watch "$@";;
  kinesis) shift; cmd_kinesis "$@";;
  agents) for f in "$BOX"/*__*.md; do [ -f "$f" ] || continue; field from "$f"; field to "$f"; done | grep -vx all | sort -u;;
  where) echo "$BOX";;
  *)
    echo "telepathy.sh send FROM TO KIND SUBJECT | reply ID FROM KIND SUBJECT | inbox AGENT | read ID | done ID AGENT"
    echo "             wait ID AGENT [TIMEOUT] | watch AGENT [--allow-write] | kinesis [--allow-write] [--timeout SEC] FROM TO SUBJECT"
    echo "             agents | where"
    echo "TO may be 'all' (except for kinesis/watch). KIND: $KINDS. Body comes from stdin."
    exit 1
    ;;
esac
