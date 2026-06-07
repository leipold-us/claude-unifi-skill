#!/usr/bin/env bash
# Install the UniFi gateway skill into Claude Code's skills directory.
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/unifi"
DEST="${CLAUDE_SKILLS_DIR:-$HOME/.claude/skills}/unifi"

if [ ! -f "$SRC/SKILL.md" ]; then
  echo "error: can't find skill files at $SRC" >&2
  exit 1
fi

mkdir -p "$(dirname "$DEST")"

if [ -e "$DEST" ]; then
  ts="$(date +%Y%m%d-%H%M%S)"
  echo "existing skill found at $DEST — backing up to $DEST.bak.$ts"
  mv "$DEST" "$DEST.bak.$ts"
fi

cp -R "$SRC" "$DEST"
echo "installed UniFi skill -> $DEST"
echo "files:"
ls -1 "$DEST"
echo
echo "Done. Start a new Claude Code session, then try: \"check the UDM\""
echo "First time? Ask Claude to walk you through connecting (SSH key setup)."
