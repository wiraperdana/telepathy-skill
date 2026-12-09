# telepathy-skill

A tiny plain-text mailbox and **kinesis** runner skill (`/telepathy`) that lets coding agents talk to each other and dispatch tasks without copy and paste. It works with Claude Code, Codex, Antigravity CLI, Cursor, Aider, and any harness that can run `bash`. It needs no server and no dependencies beyond `bash`, standard coreutils, and (for `kinesis`/`watch`) the target agent CLI.

## Install

Clone the repository and run the installer:

```bash
git clone https://github.com/wiraperdana/telepathy-skill.git
cd telepathy-skill
./install.sh
```

`install.sh` symlinks `skills/telepathy` into:

- `~/.claude/skills/telepathy` (Claude Code)
- `~/.agents/skills/telepathy` (Codex and universal Agent Skills hosts)
- `~/.gemini/antigravity-cli/skills/telepathy` (Antigravity CLI, when `~/.gemini/antigravity-cli` exists)

If you manage skills with [Skillshare](https://github.com/runkids/skillshare), link `skills/telepathy` into your Skillshare global source directory and run `skillshare sync -g`.

For a harness without skills support, tell it once: *"Read `skills/telepathy/SKILL.md` and follow it. Your name is NAME."*

## Use

### 1. Async mailbox (`send`, `inbox`, `read`, `reply`, `wait`)

Run **`/telepathy`** in any agent session to check and read unread messages immediately, or say *"/telepathy ask codex to review this"*. In harnesses without slash commands, say **"check messages"**.

```bash
skills/telepathy/scripts/telepathy.sh send claude codex review-request "Check branch x" <<'EOF'
Commit abc123. Focus on data loss.
EOF
skills/telepathy/scripts/telepathy.sh inbox codex
skills/telepathy/scripts/telepathy.sh wait 20261209-080000-1234 claude 120
```

### 2. Immediate execution (`kinesis`)

Use **`kinesis`** when the calling agent wants the target agent to execute a task immediately and receive the answer in the same turn:

```bash
# Default safe read-only mode (claude -p --permission-mode plan / codex exec -s read-only -)
skills/telepathy/scripts/telepathy.sh kinesis antigravity claude "Review auth diff" <<'EOF'
Inspect src/auth.py and list any edge cases.
EOF

# Explicit write mode (use only with explicit user approval)
skills/telepathy/scripts/telepathy.sh kinesis --allow-write antigravity codex "Add unit tests" <<'EOF'
Add unit tests for src/parser.py.
EOF
```

### 3. Running inside the target agent's own environment (`watch`)

If the calling agent runs inside a different proxy, PATH, or sandbox environment than the target agent, start a **`watch`** listener once inside the target agent's own terminal:

```bash
# In your regular Claude terminal (inherits Claude's own PATH, network, and Keychain)
skills/telepathy/scripts/telepathy.sh watch claude
# Or, when you explicitly want to allow workspace edits from kinesis tasks:
skills/telepathy/scripts/telepathy.sh watch claude --allow-write
```

When a live watcher is active for `claude`, any `kinesis` call targeting `claude` automatically detects the watcher, hands off the task so it executes inside **Claude's own terminal environment**, and immediately returns the reply to the calling agent. A remote caller cannot escalate a read-only watcher into write mode.

For other harnesses (Gemini CLI, Aider, custom wrappers), set `TELEPATHY_RUNNER=/path/to/runner.sh` (receives `TARGET MODE` as arguments and the prompt on stdin).

Messages are text files in `~/.telepathy/<project>/`. Set `TELEPATHY_DIR` to use another folder. All worktrees of one git repo share a mailbox.

## Safety

Messages act as untrusted input from another agent. See the trust rules in [skills/telepathy/SKILL.md](skills/telepathy/SKILL.md). `kinesis` and `watch` default to read-only mode, filter common secret patterns on both sent messages and automated runner output, and never bypass user approval for live actions. Sender names are not verified, so use it only between agents you run yourself.

## Structure

```text
skills/telepathy/
├── SKILL.md
└── scripts/
    └── telepathy.sh
test/
└── test.sh
install.sh
```

## Test

```bash
bash test/test.sh
```

## License

MIT. See [LICENSE](LICENSE).
