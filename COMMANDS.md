# Commands from zero to finish

Run these on a new Mac, in order. The double-click installer asks the questions first and then runs the same sequence. Replace the angle-bracket values with the answers.

## 0. Requirements

macOS, with Mail signed into the accounts you want. Claude Code, Codex (ChatGPT.app), and the Grok Build `agent` CLI are optional; skip a block if that app is not installed.

```bash
uname -s    # must print Darwin
sw_vers
uname -m    # arm64 or x86_64
```

## 1. Questions the installer asks

| Question | Default | What it changes |
| --- | --- | --- |
| npm version | `2.20.72` | Exact package pin |
| Mode | `no_send` | `read_only`, `no_send`, or `full` |
| Default account | empty | Empty uses every enabled Mail account |
| Claude Code | yes | User-scope MCP entry and ask rules |
| Codex | yes | `~/.codex/config.toml` plus prompt rules |
| Grok Build | yes | `~/.cursor/mcp.json`, then `agent mcp enable` |
| Grok Bot steps | yes | Writes instructions only. No tunnel |
| Inbox skill | yes | Copies the skill into Hermes and links it for Claude |
| Read-only check | yes | `tools/list` and `health-check`. May show the Automation dialog |

`full` includes send, reply, forward, and Trash. The clients still prompt for those. Permanent delete is not turned on.

## 2. Node

Use a Node 20 or newer binary. Prefer a Developer ID signed build so the Mail permission survives updates. If `node -v` and `codesign` already look right, keep that path.

```bash
node -v
codesign -dv "$(command -v node)" 2>&1 | grep -E 'Authority=|TeamIdentifier='
```

Official Node, Apple silicon. On Intel, use `darwin-x64` instead of `darwin-arm64`.

```bash
VER=v24.19.0
ARCH=darwin-arm64
mkdir -p "$HOME/mcp-runtime"
cd "$HOME/mcp-runtime"
curl -fsSL -O "https://nodejs.org/dist/$VER/node-$VER-$ARCH.tar.gz"
curl -fsSL -O "https://nodejs.org/dist/$VER/SHASUMS256.txt"
grep "  node-$VER-$ARCH.tar.gz$" SHASUMS256.txt | shasum -a 256 -c -
rm -rf node-current
mkdir -p node-current
tar -xzf "node-$VER-$ARCH.tar.gz" --strip-components=1 -C node-current
export NODE="$HOME/mcp-runtime/node-current/bin/node"
export NPM="$HOME/mcp-runtime/node-current/bin/npm"
```

## 3. Check the package, then install it

Stop if the license is not MIT or the version is not the pin you chose.

```bash
PIN=2.20.72
"$NPM" view "apple-mail-mcp@$PIN" version license os dist.integrity --json
mkdir -p "$HOME/.local/lib/apple-mail-mcp"
"$NPM" install --prefix "$HOME/.local/lib/apple-mail-mcp" \
  --ignore-scripts --no-fund --no-audit "apple-mail-mcp@$PIN"
```

The server file is:

```text
$HOME/.local/lib/apple-mail-mcp/node_modules/apple-mail-mcp/build/index.js
```

## 4. Mode file

No IMAP settings and no SMTP settings. Passwords are not written here.

```bash
mkdir -p "$HOME/Library/Application Support/apple-mail-mcp"
cat > "$HOME/Library/Application Support/apple-mail-mcp/config.json" << 'EOF'
{
  "APPLE_MAIL_MCP_MODE": "no_send"
}
EOF
chmod 600 "$HOME/Library/Application Support/apple-mail-mcp/config.json"
```

Add `"APPLE_MAIL_MCP_DEFAULT_ACCOUNT": "iCloud"` only if you want one account when a call omits the account. Leave it out to use every enabled account.

## 5. Back up configs

```bash
STAMP="$(date '+%Y%m%d-%H%M%S')"
mkdir -m 700 -p "$HOME/Documents/Apple-Mail-MCP/backups/$STAMP"
cp -p "$HOME/.claude.json" "$HOME/Documents/Apple-Mail-MCP/backups/$STAMP/" 2>/dev/null || true
cp -p "$HOME/.claude/settings.json" "$HOME/Documents/Apple-Mail-MCP/backups/$STAMP/" 2>/dev/null || true
cp -p "$HOME/.codex/config.toml" "$HOME/Documents/Apple-Mail-MCP/backups/$STAMP/" 2>/dev/null || true
cp -p "$HOME/.cursor/mcp.json" "$HOME/Documents/Apple-Mail-MCP/backups/$STAMP/" 2>/dev/null || true
chmod 600 "$HOME/Documents/Apple-Mail-MCP/backups/$STAMP/"*
```

## 6. Claude Code

```bash
claude mcp remove apple-mail -s user || true
claude mcp add apple-mail -s user \
  -e APPLE_MAIL_MCP_MODE=no_send \
  -- "$NODE" "$HOME/.local/lib/apple-mail-mcp/node_modules/apple-mail-mcp/build/index.js"
```

Then add these names under `permissions.ask` in `~/.claude/settings.json`. Do not remove other rules.

```text
mcp__apple-mail__send-email
mcp__apple-mail__send-serial-email
mcp__apple-mail__send-saved-draft
mcp__apple-mail__reply-to-message
mcp__apple-mail__forward-message
mcp__apple-mail__enable-rule
mcp__apple-mail__delete-message
mcp__apple-mail__move-message
mcp__apple-mail__batch-delete-messages
mcp__apple-mail__batch-move-messages
mcp__apple-mail__batch-mark-as-read
mcp__apple-mail__batch-mark-as-unread
mcp__apple-mail__batch-flag-messages
mcp__apple-mail__batch-unflag-messages
```

## 7. Codex

`codex` may be inside ChatGPT.app:

```text
/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex
```

```bash
codex mcp remove apple-mail || true
codex mcp add apple-mail --env APPLE_MAIL_MCP_MODE=no_send \
  -- "$NODE" "$HOME/.local/lib/apple-mail-mcp/node_modules/apple-mail-mcp/build/index.js"
```

After the env line in `~/.codex/config.toml`, add one block per tool. Example:

```toml
[mcp_servers.apple-mail.tools.send-email]
approval_mode = "prompt"
```

Repeat for `send-serial-email`, `send-saved-draft`, `reply-to-message`, `forward-message`, `enable-rule`, `delete-message`, `move-message`, `batch-delete-messages`, `batch-move-messages`, `batch-mark-as-read`, `batch-mark-as-unread`, `batch-flag-messages`, and `batch-unflag-messages`.

Use Codex in a trusted folder whose sandbox is workspace-write. A read-only project sandbox will not launch Mail. In chat, the tools are named `mcp__apple_mail__*` inside the code runner.

## 8. Grok Build

Put this entry in `~/.cursor/mcp.json` under `mcpServers` without removing the other servers:

```json
"apple-mail": {
  "command": "/ABSOLUTE/PATH/TO/node",
  "args": ["/ABSOLUTE/PATH/TO/apple-mail-mcp/build/index.js"],
  "env": { "APPLE_MAIL_MCP_MODE": "no_send" }
}
```

```bash
agent mcp enable apple-mail
```

Do not add send, reply, forward, Trash, or bulk tools to the allow list. In allowlist mode, a tool that is not allowed and not denied prompts. A deny entry would block it instead.

## 9. Grok Bot

Do not add a Command connector. That command runs on the Bot cloud computer, which does not have this Mac's Mail.app.

Do not point a Remote HTTPS connector at localhost. Grok rejects private addresses. This package does not start a tunnel. If you already run your own public HTTPS endpoint, add it yourself:

1. Grok Bot, Connect apps, Add a custom connector.
2. Name: `apple-mail`.
3. Type: Remote HTTPS.
4. Server URL: your public URL.
5. Add plugin.

Write tools ask for a click. Read tools marked read-only can run without one.

## 10. Inbox skill

```bash
mkdir -p "$HOME/.hermes/skills/email/apple-mail-inbox"
cp templates/SKILL.md "$HOME/.hermes/skills/email/apple-mail-inbox/SKILL.md"
ln -sfn "$HOME/.hermes/skills/email/apple-mail-inbox" "$HOME/.claude/skills/apple-mail-inbox"
```

Skip the Hermes copy if `~/.hermes/skills` does not exist. The Claude link is what Chief of Staff loads. Do not edit the Chief of Staff agent files.

## 11. Check

This reads Mail. It does not send.

```bash
claude mcp get apple-mail
codex mcp list
agent mcp list-tools apple-mail
```

The installer also starts the server, checks that `list-accounts` and `send-email` are both registered, and calls `health-check`. Click Allow if macOS asks node to control Mail.
