# Apple Mail MCP installer

This is a macOS installer for the existing [apple-mail-mcp](https://github.com/sweetrb/apple-mail-mcp) server. It does not contain that server. It downloads the pinned npm package `apple-mail-mcp` and registers it with the assistants you choose.

## What it sets up

- Claude Code
- Codex, including the Codex CLI inside ChatGPT.app
- Grok Build (`agent` CLI and `~/.cursor/mcp.json`)
- An inbox skill for Hermes and Claude, if you say yes

Send, reply, forward, Trash, and batch changes stay behind each client's own prompt. The installer does not send mail and does not open a tunnel. Grok Bot's cloud computer cannot see Mail.app, so the installer only writes the connector steps.

## Run it

Double-click `Install Apple Mail MCP.command`, or:

```bash
bash install.sh
```

`bash install.sh --dry-run` asks the questions and prints the commands without changing the Mac. The same steps are written out in [COMMANDS.md](COMMANDS.md).

The default mode is `no_send`. Choose `full` only if you want send, reply, forward, and Trash registered. The prompts still apply. Permanent delete is not turned on.

A read-only check at the end can show one macOS dialog: node wants to control Mail. Click Allow.

## Requirements

macOS, with Mail signed in. Node 20 or newer. A Developer ID signed Node binary keeps the Mail permission across updates. If you do not have one, the installer can download the official Node build into `~/mcp-runtime`.

## License

The installer is [MIT](LICENSE). The server it installs is the MIT package from [sweetrb/apple-mail-mcp](https://github.com/sweetrb/apple-mail-mcp).
