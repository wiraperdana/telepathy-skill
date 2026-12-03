# telepathy-skill

A tiny plain-text mailbox skill (`/telepathy`) that lets coding agents talk to each other without copy and paste. It works with Claude Code, Codex, Antigravity CLI, Cursor, Aider, and any harness that can run `bash`. It needs no server and no dependencies beyond `bash` and standard coreutils.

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

Run **`/telepathy`** in any agent session to check and read unread messages immediately, or say *"/telepathy ask codex to review this"*. In harnesses without slash commands, say **"check messages"**.

```bash
skills/telepathy/scripts/telepathy.sh send claude codex review-request "Check branch x" <<'EOF'
Commit abc123. Focus on data loss.
EOF
skills/telepathy/scripts/telepathy.sh inbox codex
```

Messages are text files in `~/.telepathy/<project>/`. Set `TELEPATHY_DIR` to use another folder. All worktrees of one git repo share a mailbox.

## Safety

Messages act as untrusted input from another agent. See the trust rules in [skills/telepathy/SKILL.md](skills/telepathy/SKILL.md). Sender names are not verified, so use it only between agents you run yourself.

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
