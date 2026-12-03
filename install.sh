#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
skill_dir="$repo_dir/skills/telepathy"

targets=("$HOME/.claude/skills" "$HOME/.agents/skills")
if [[ -d "$HOME/.gemini/antigravity-cli" ]]; then
  targets+=("$HOME/.gemini/antigravity-cli/skills")
fi

for target_dir in "${targets[@]}"; do
  mkdir -p "$target_dir"
  target="$target_dir/telepathy"
  if [[ -e "$target" || -L "$target" ]]; then
    if [[ -L "$target" && "$(readlink "$target")" == "$skill_dir" ]]; then
      printf 'Already installed: %s\n' "$target"
      continue
    fi
    if [[ -L "$target" && ! -e "$target" ]]; then
      rm "$target"
      printf 'Removed broken symlink: %s\n' "$target"
    else
      printf 'Target already exists, please check manually: %s\n' "$target" >&2
      exit 1
    fi
  fi
  ln -s "$skill_dir" "$target"
  printf 'Installed: %s -> %s\n' "$target" "$skill_dir"
done
