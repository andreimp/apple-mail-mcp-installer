#!/bin/bash
# One-click installer for apple-mail MCP on a new Mac.
# Asks the setup questions, then runs the command sequence in COMMANDS.md.
# Does not send, move, or delete mail. Does not open a tunnel.
set -euo pipefail

PIN_DEFAULT="2.20.72"
ROOT="$(cd "$(dirname "$0")" && pwd)"
DRY=0
ASSUME_YES=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY=1 ;;
    --yes) ASSUME_YES=1 ;;
    -h|--help)
      echo "Usage: bash install.sh [--dry-run] [--yes]"
      echo "  --dry-run  ask questions and print commands, change nothing"
      echo "  --yes      accept the defaults without prompting"
      exit 0
      ;;
    *) echo "Unknown argument: $arg" >&2; exit 2 ;;
  esac
done

say() { printf '%s\n' "$*"; }
run() {
  say "+ $*"
  if [[ "$DRY" -eq 0 ]]; then
    "$@"
  fi
}

ask() {
  local prompt="$1" default="$2" reply
  if [[ "$ASSUME_YES" -eq 1 ]]; then
    printf '%s\n' "$default"
    return
  fi
  read -r -p "$prompt [$default]: " reply
  if [[ -z "$reply" ]]; then
    printf '%s\n' "$default"
  else
    printf '%s\n' "$reply"
  fi
}

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Apple Mail MCP only runs on macOS." >&2
  exit 1
fi

say ""
say "Apple Mail MCP installer"
say "Pinned package default: apple-mail-mcp@${PIN_DEFAULT}"
say "This will not send mail and will not open a network tunnel."
say ""

PIN="$(ask "npm version to install" "$PIN_DEFAULT")"
if [[ ! "$PIN" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Version must look like 2.20.72" >&2
  exit 1
fi

say ""
say "Mode controls which tools the server registers."
say "  read_only  reads only"
say "  no_send    reads, drafts, and filing; no send"
say "  full       includes send, reply, forward, and Trash; clients still prompt"
MODE="$(ask "Mode (read_only, no_send, or full)" "no_send")"
case "$MODE" in
  read_only|no_send|full) ;;
  *) echo "Mode must be read_only, no_send, or full" >&2; exit 1 ;;
esac

DEFAULT_ACCOUNT="$(ask "Default Mail account name, or empty for every enabled account" "")"

say ""
say "Which apps should be configured?"
DO_CLAUDE="$(ask "Claude Code (y/n)" "y")"
DO_CODEX="$(ask "Codex / ChatGPT.app (y/n)" "y")"
DO_GROK="$(ask "Grok Build agent CLI (y/n)" "y")"
DO_BOT="$(ask "Write Grok Bot connector steps only, no tunnel (y/n)" "y")"
DO_SKILL="$(ask "Install the inbox skill for Hermes and Claude (y/n)" "y")"
DO_CHECK="$(ask "After install, list tools and run a read-only Mail health check (y/n)" "y")"

NODE_BIN=""
if command -v node >/dev/null 2>&1; then
  NODE_BIN="$(python3 -c 'import os,shutil; print(os.path.realpath(shutil.which("node")))')"
  NODE_VER="$("$NODE_BIN" -v 2>/dev/null || true)"
  NODE_TEAM="$(codesign -dv "$NODE_BIN" 2>&1 | awk -F= '/^TeamIdentifier=/{print $2}' || true)"
  say ""
  say "Found node $NODE_VER at $NODE_BIN (team ${NODE_TEAM:-unsigned})"
fi
USE_NODE="$(ask "Node binary to use, or 'download' for official Node in ~/mcp-runtime" "${NODE_BIN:-download}")"

PREFIX="$HOME/.local/lib/apple-mail-mcp"
INDEX="$PREFIX/node_modules/apple-mail-mcp/build/index.js"
STAMP="$(date '+%Y%m%d-%H%M%S')"
BACKUP="$HOME/Documents/Apple-Mail-MCP/backups/$STAMP"

need() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing command: $1" >&2
    exit 1
  fi
}

say ""
say "Resolved plan"
say "  version   apple-mail-mcp@$PIN"
say "  mode      $MODE"
say "  account   ${DEFAULT_ACCOUNT:-all enabled}"
say "  node      $USE_NODE"
say "  prefix    $PREFIX"
say "  backup    $BACKUP"
say "  dry-run   $DRY"
CONFIRM="$(ask "Continue (y/n)" "y")"
if [[ "$CONFIRM" != "y" && "$CONFIRM" != "Y" ]]; then
  say "Stopped."
  exit 0
fi

need python3
need curl

if [[ "$USE_NODE" == "download" ]]; then
  ARCH="$(uname -m)"
  case "$ARCH" in
    arm64) NODE_ARCH="darwin-arm64" ;;
    x86_64) NODE_ARCH="darwin-x64" ;;
    *) echo "Unsupported architecture: $ARCH" >&2; exit 1 ;;
  esac
  NODE_VER="$(ask "Official Node version to download" "v24.19.0")"
  RUNTIME="$HOME/mcp-runtime/node-current"
  say "Downloading Node $NODE_VER ($NODE_ARCH) into $RUNTIME"
  if [[ "$DRY" -eq 0 ]]; then
    work="$(mktemp -d)"
    curl -fsSL -o "$work/node.tar.gz" "https://nodejs.org/dist/$NODE_VER/node-$NODE_VER-$NODE_ARCH.tar.gz"
    curl -fsSL -o "$work/SHASUMS256.txt" "https://nodejs.org/dist/$NODE_VER/SHASUMS256.txt"
    (cd "$work" && grep "  node-$NODE_VER-$NODE_ARCH.tar.gz$" SHASUMS256.txt | shasum -a 256 -c -)
    mkdir -p "$HOME/mcp-runtime"
    rm -rf "$RUNTIME"
    mkdir -p "$RUNTIME"
    tar -xzf "$work/node.tar.gz" -C "$RUNTIME" --strip-components=1
    rm -rf "$work"
  fi
  NODE_BIN="$HOME/mcp-runtime/node-current/bin/node"
  NPM_BIN="$HOME/mcp-runtime/node-current/bin/npm"
else
  NODE_BIN="$USE_NODE"
  NPM_BIN="$(dirname "$NODE_BIN")/npm"
fi

if [[ "$DRY" -eq 0 && ! -x "$NODE_BIN" ]]; then
  echo "Node is not executable: $NODE_BIN" >&2
  exit 1
fi

ENV_ARGS=(-e "APPLE_MAIL_MCP_MODE=$MODE")
if [[ -n "$DEFAULT_ACCOUNT" ]]; then
  ENV_ARGS+=(-e "APPLE_MAIL_MCP_DEFAULT_ACCOUNT=$DEFAULT_ACCOUNT")
fi

say ""
say "Check the registry before install"
if [[ "$DRY" -eq 1 ]]; then
  say "+ $NPM_BIN view apple-mail-mcp@$PIN version license os --json"
else
  META="$("$NPM_BIN" view "apple-mail-mcp@$PIN" version license os --json)"
  python3 - "$META" "$PIN" << 'PY'
import json, sys
raw, pin = sys.argv[1], sys.argv[2]
data = json.loads(raw)
version = data.get("version")
license_name = data.get("license")
oses = data.get("os") or []
if version != pin or license_name != "MIT" or (oses and "darwin" not in oses):
    raise SystemExit(f"Registry check failed: version={version} license={license_name} os={oses}")
print(f"registry ok {version} {license_name} {oses}")
PY
fi

run mkdir -p "$PREFIX" "$BACKUP" "$HOME/Library/Application Support/apple-mail-mcp" "$HOME/Documents/Apple-Mail-MCP"
if [[ "$DRY" -eq 0 ]]; then chmod 700 "$BACKUP"; fi

backup_file() {
  local src="$1"
  if [[ -f "$src" ]]; then
    local base
    base="$(basename "$src")"
    run cp -p "$src" "$BACKUP/$base"
    if [[ "$DRY" -eq 0 ]]; then chmod 600 "$BACKUP/$base"; fi
    say "backed up $src"
  fi
}

backup_file "$HOME/.claude.json"
backup_file "$HOME/.claude/settings.json"
backup_file "$HOME/.codex/config.toml"
backup_file "$HOME/.cursor/mcp.json"

say "+ $NPM_BIN install --prefix $PREFIX --ignore-scripts --no-fund --no-audit apple-mail-mcp@$PIN"
if [[ "$DRY" -eq 0 ]]; then
  "$NPM_BIN" install --prefix "$PREFIX" --ignore-scripts --no-fund --no-audit "apple-mail-mcp@$PIN"
  python3 - "$PREFIX/node_modules/apple-mail-mcp/package.json" "$PIN" << 'PY'
import json, sys
data = json.load(open(sys.argv[1]))
if data.get("version") != sys.argv[2] or data.get("license") != "MIT":
    raise SystemExit("Installed package does not match the requested version or MIT license")
print("installed", data["version"], data["license"])
PY
fi

MODE_FILE="$HOME/Library/Application Support/apple-mail-mcp/config.json"
say "+ write $MODE_FILE"
if [[ "$DRY" -eq 0 ]]; then
  python3 - "$MODE_FILE" "$MODE" "$DEFAULT_ACCOUNT" << 'PY'
import json, sys
path, mode, account = sys.argv[1:]
data = {"APPLE_MAIL_MCP_MODE": mode}
if account:
    data["APPLE_MAIL_MCP_DEFAULT_ACCOUNT"] = account
open(path, "w").write(json.dumps(data, indent=2) + "\n")
import os
os.chmod(path, 0o600)
PY
fi

PROMPT_TOOLS=(
  send-email send-serial-email send-saved-draft
  reply-to-message forward-message enable-rule
  delete-message move-message
  batch-delete-messages batch-move-messages
  batch-mark-as-read batch-mark-as-unread
  batch-flag-messages batch-unflag-messages
)

if [[ "$DO_CLAUDE" == "y" || "$DO_CLAUDE" == "Y" ]]; then
  if ! command -v claude >/dev/null 2>&1; then
    say "Claude Code CLI not found. Skipping Claude. Install Claude Code, then re-run."
  else
    say "+ claude mcp remove apple-mail -s user (ignore if absent)"
    if [[ "$DRY" -eq 0 ]]; then claude mcp remove apple-mail -s user || true; fi
    run claude mcp add apple-mail -s user "${ENV_ARGS[@]}" -- "$NODE_BIN" "$INDEX"
    say "+ merge Claude ask rules into ~/.claude/settings.json"
    if [[ "$DRY" -eq 0 ]]; then
      python3 - "$HOME/.claude/settings.json" << 'PY'
import json, os, sys
path = sys.argv[1]
tools = """send-email send-serial-email send-saved-draft reply-to-message forward-message enable-rule delete-message move-message batch-delete-messages batch-move-messages batch-mark-as-read batch-mark-as-unread batch-flag-messages batch-unflag-messages""".split()
rules = [f"mcp__apple-mail__{name}" for name in tools]
data = {}
if os.path.exists(path):
    data = json.load(open(path))
perms = data.setdefault("permissions", {})
ask = list(perms.get("ask") or [])
for rule in rules:
    if rule not in ask:
        ask.append(rule)
perms["ask"] = ask
open(path, "w").write(json.dumps(data, indent=2) + "\n")
os.chmod(path, 0o600)
print("claude ask rules", len(ask))
PY
    fi
  fi
fi

if [[ "$DO_CODEX" == "y" || "$DO_CODEX" == "Y" ]]; then
  CODEX_BIN=""
  if command -v codex >/dev/null 2>&1; then
    CODEX_BIN="$(command -v codex)"
  elif [[ -x "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex" ]]; then
    CODEX_BIN="/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
  fi
  if [[ -z "$CODEX_BIN" ]]; then
    say "Codex CLI not found. Skipping Codex. Install ChatGPT.app or put codex on PATH, then re-run."
  else
    say "+ $CODEX_BIN mcp remove apple-mail (ignore if absent)"
    if [[ "$DRY" -eq 0 ]]; then "$CODEX_BIN" mcp remove apple-mail || true; fi
    CODEX_ENV=(--env "APPLE_MAIL_MCP_MODE=$MODE")
    if [[ -n "$DEFAULT_ACCOUNT" ]]; then
      CODEX_ENV+=(--env "APPLE_MAIL_MCP_DEFAULT_ACCOUNT=$DEFAULT_ACCOUNT")
    fi
    run "$CODEX_BIN" mcp add apple-mail "${CODEX_ENV[@]}" -- "$NODE_BIN" "$INDEX"
    say "+ add Codex per-tool approval_mode=prompt"
    if [[ "$DRY" -eq 0 ]]; then
      python3 - "$HOME/.codex/config.toml" << 'PY'
import os, sys
path = sys.argv[1]
tools = """send-email send-serial-email send-saved-draft reply-to-message forward-message enable-rule delete-message move-message batch-delete-messages batch-move-messages batch-mark-as-read batch-mark-as-unread batch-flag-messages batch-unflag-messages""".split()
text = open(path).read()
marker = '[mcp_servers.apple-mail.env]\n'
if marker not in text and 'APPLE_MAIL_MCP_MODE' not in text:
    raise SystemExit("Codex config is missing the apple-mail env block")
if 'approval_mode = "prompt"' not in text.split("[mcp_servers.apple-mail]", 1)[-1][:4000]:
    block = "\n"
    for name in tools:
        block += f'[mcp_servers.apple-mail.tools.{name}]\napproval_mode = "prompt"\n\n'
    # Insert after the env assignment line.
    lines = text.splitlines(keepends=True)
    out = []
    inserted = False
    for i, line in enumerate(lines):
        out.append(line)
        if (not inserted) and line.startswith("APPLE_MAIL_MCP_MODE"):
            out.append("\n")
            out.append(block)
            inserted = True
    if not inserted:
        raise SystemExit("Could not find APPLE_MAIL_MCP_MODE in Codex config")
    open(path, "w").write("".join(out))
os.chmod(path, 0o600)
print("codex prompt tables written")
PY
    fi
  fi
fi

if [[ "$DO_GROK" == "y" || "$DO_GROK" == "Y" ]]; then
  say "+ merge apple-mail into ~/.cursor/mcp.json"
  if [[ "$DRY" -eq 0 ]]; then
    python3 - "$HOME/.cursor/mcp.json" "$NODE_BIN" "$INDEX" "$MODE" "$DEFAULT_ACCOUNT" << 'PY'
import json, os, sys
path, node, index, mode, account = sys.argv[1:]
data = {"mcpServers": {}}
if os.path.exists(path):
    data = json.load(open(path))
servers = data.setdefault("mcpServers", {})
env = {"APPLE_MAIL_MCP_MODE": mode}
if account:
    env["APPLE_MAIL_MCP_DEFAULT_ACCOUNT"] = account
servers["apple-mail"] = {"command": node, "args": [index], "env": env}
os.makedirs(os.path.dirname(path), exist_ok=True)
open(path, "w").write(json.dumps(data, indent=2) + "\n")
os.chmod(path, 0o600)
print("grok build servers", len(servers))
PY
  fi
  if command -v agent >/dev/null 2>&1; then
    run agent mcp enable apple-mail
    say "Grok Build allowlist was not changed. Send and Trash stay off the allow list, so they prompt."
  else
    say "agent CLI not found. ~/.cursor/mcp.json was updated. Install the Grok Build CLI, then run: agent mcp enable apple-mail"
  fi
fi

if [[ "$DO_BOT" == "y" || "$DO_BOT" == "Y" ]]; then
  NOTE="$HOME/Documents/Apple-Mail-MCP/grok-bot-connector.txt"
  say "+ write $NOTE"
  if [[ "$DRY" -eq 0 ]]; then
    cat > "$NOTE" << EOF
Grok Bot connector steps for apple-mail. No tunnel was started.

Grok Bot's Command connector runs on the Bot cloud computer. That computer
does not have this Mac's Mail.app, so do not add a Command of node or npx.

A Remote HTTPS connector needs a public URL. This installer does not create one.
If you already host the server yourself, use that URL. Do not point Grok at
localhost or a private LAN address. Grok rejects those.

In Grok Bot: Connect apps, Add a custom connector.
  Name: apple-mail
  Type: Remote HTTPS
  Server URL: the public URL you operate
  Mode expected by this install: $MODE

Write tools on this server set destructiveHint. Grok Bot asks for a click
before those calls. Read tools marked readOnlyHint can run without a click.
Permanent delete is not part of this setup.

Local clients configured by this installer:
  command: $NODE_BIN
  args: $INDEX
  APPLE_MAIL_MCP_MODE=$MODE
EOF
    chmod 600 "$NOTE"
  fi
fi

if [[ "$DO_SKILL" == "y" || "$DO_SKILL" == "Y" ]]; then
  if [[ -d "$HOME/.hermes/skills" ]]; then
    run mkdir -p "$HOME/.hermes/skills/email/apple-mail-inbox"
    run cp "$ROOT/templates/SKILL.md" "$HOME/.hermes/skills/email/apple-mail-inbox/SKILL.md"
  else
    say "No ~/.hermes/skills directory. Skipping the Hermes copy."
  fi
  if [[ -d "$HOME/.claude/skills" && -f "$HOME/.hermes/skills/email/apple-mail-inbox/SKILL.md" ]]; then
    say "+ link ~/.claude/skills/apple-mail-inbox"
    if [[ "$DRY" -eq 0 ]]; then
      ln -sfn "$HOME/.hermes/skills/email/apple-mail-inbox" "$HOME/.claude/skills/apple-mail-inbox"
    fi
  elif [[ -d "$HOME/.claude/skills" ]]; then
    run mkdir -p "$HOME/.claude/skills/apple-mail-inbox"
    run cp "$ROOT/templates/SKILL.md" "$HOME/.claude/skills/apple-mail-inbox/SKILL.md"
  fi
fi

if [[ "$DO_CHECK" == "y" || "$DO_CHECK" == "Y" ]]; then
  say "Read-only check. macOS may ask to allow node to control Mail. Click Allow if it appears."
  if [[ "$DRY" -eq 1 ]]; then
    say "+ $NODE_BIN /tmp/apple-mail-install-check.mjs"
  else
    python3 - "$PREFIX" "$NODE_BIN" "$INDEX" "$MODE" << 'PY'
import json, sys
prefix, node, index, mode = sys.argv[1:]
sdk = prefix + "/node_modules/@modelcontextprotocol/sdk/dist/esm/client/index.js"
stdio = prefix + "/node_modules/@modelcontextprotocol/sdk/dist/esm/client/stdio.js"
open("/tmp/apple-mail-install-check.mjs", "w").write(f"""
import {{ Client }} from {json.dumps(sdk)};
import {{ StdioClientTransport }} from {json.dumps(stdio)};
const env = {{ ...process.env, APPLE_MAIL_MCP_MODE: {json.dumps(mode)} }};
for (const key of Object.keys(env)) {{
  if (key.startsWith("APPLE_MAIL_MCP_") && key !== "APPLE_MAIL_MCP_MODE" && key !== "APPLE_MAIL_MCP_DEFAULT_ACCOUNT") delete env[key];
}}
const transport = new StdioClientTransport({{ command: {json.dumps(node)}, args: [{json.dumps(index)}], env, stderr: "pipe" }});
const client = new Client({{ name: "install-check", version: "1.0.0" }});
const timer = setTimeout(() => {{ console.error("TIMEOUT"); process.exit(2); }}, 30000);
await client.connect(transport);
const listed = await client.listTools();
const names = listed.tools.map((t) => t.name);
if (!names.includes("list-accounts") || !names.includes("send-email")) {{
  console.error("unexpected tool list");
  process.exit(1);
}}
console.log("tools", names.length);
const health = await client.callTool({{ name: "health-check", arguments: {{}} }});
const text = (health.content || []).filter((c) => c.type === "text").map((c) => c.text).join("\\n");
console.log(health.isError ? "FAIL health-check" : "health-check ok");
for (const line of text.split("\\n")) if (line.length < 200) console.log(line);
clearTimeout(timer);
await client.close();
if (health.isError) process.exit(1);
""")
PY
    "$NODE_BIN" /tmp/apple-mail-install-check.mjs
    rm -f /tmp/apple-mail-install-check.mjs
  fi
fi

say ""
say "Done."
say "Backups: $BACKUP"
say "Server: $NODE_BIN $INDEX"
say "Mode: $MODE"
if [[ "$DO_CODEX" == "y" || "$DO_CODEX" == "Y" ]]; then
  say "Codex: ask in a trusted workspace-write chat. Tools are named mcp__apple_mail__*."
  say "Do not use a project whose .codex/config.toml forces read-only."
fi
if [[ "$DO_BOT" == "y" || "$DO_BOT" == "Y" ]]; then
  say "Grok Bot steps: $HOME/Documents/Apple-Mail-MCP/grok-bot-connector.txt"
fi
