# SF2AiS Local Tools — ChatGPT Desktop MCP plugin

This package replaces the previous Desktop Commander-backed local plugin with a native SF2AiS HTTP API client. It does not launch or depend on Desktop Commander.

## Architecture

- ChatGPT Desktop starts `server.mjs` through a private stdio MCP process.
- The MCP process calls the local SF2AiS HTTP API at `http://127.0.0.1:8000`.
- Authentication uses one dedicated, revocable SF2AiS per-client token.
- The token is stored encrypted with Windows DPAPI for the current Windows account. It is not placed in plugin JSON, source code, process arguments or logs.
- SF2AiS enforces share and per-identity file permissions on every API operation and records its audit events.
- CLI commands run only in SF2AiS's isolated Docker sandbox using sh/bash. The plugin does not expose a host PowerShell/CMD shell.
- Computer-use tools are not exposed. The status tool is read-only; no screen capture or input is started.

## Provision the Robotics Studio identity

Keep the backend bound to loopback at `127.0.0.1:8000`. Do not enable a tunnel, router mapping or public listener for this local plugin.

From this folder, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\provision-chatgpt-client.ps1
```

The helper:
- Prompts for SF2AiS administrator credentials locally; credentials are sent only to the loopback service and are not saved.
- Creates or reuses a dedicated share rooted at `C:\CreoDevo\CreoDevo-Personality-Robotics-Studio`. It refuses to modify a share that already has client identities.
- Creates a dedicated ChatGPT Desktop client with project read/write/upload/download, Docker CLI and IDE. Git stage/commit/push scopes remain disabled pending explicit owner approval.
- Keeps tunnel, computer-use observation and computer-use control disabled.
- Stores the one-time client token with Windows DPAPI under the current Windows account. The token is never displayed or written to the repository.

The credential profile is:

`%LOCALAPPDATA%\SF2AiS\ChatGPTPluginProfile\robotics-studio.dpapi`

If you already created a client manually, use:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\store-token.ps1 -ProfileId robotics-studio
```

Paste the one-time client token when prompted. Never paste a token into ChatGPT, a command line, source file or log.

## Local plugin staging and client surfaces

The package is staged at:

`%USERPROFILE%\.agents\plugins\sf2ais-local-tools`

The manifest at `%USERPROFILE%\.agents\plugins\marketplace.json` is the **personal local marketplace** supported by ChatGPT Desktop and Codex. It lists **SF2AiS Local Tools** first. The legacy Desktop Commander-backed plugin is retained as a rollback option until the replacement is installed and accepted.

Restart ChatGPT Desktop, open the Plugins Directory, choose **CreoDevo Local Tools**, and install **SF2AiS Local Tools**. The same personal marketplace is also available in Codex.

Local MCP plugins are not available in ChatGPT web or mobile. This local bridge cannot replace the remote Desktop Commander connector in the current browser chat.

## Tool surface

- Project status, directory listing, bounded file-name/content search, UTF-8 file read/write, directory creation, move/rename, bounded upload/download.
- Git status, branches, diff, log and staged diff.
- Git stage, commit and push are implemented with explicit confirmation strings and server-side capability checks, but the provisioning helper leaves all three scopes disabled until the owner explicitly authorizes Git writes.
- Docker-sandboxed CLI job start/status/list.
- Read-only IDE and computer-use capability status.

There is deliberately no file-delete tool. The Robotics Studio token can move files only inside its project share. Cross-share moves into `C:\CreoDevo\Shared\Archive` require a separately configured archive share/token; do not attempt a move outside the authenticated share.

## Security boundaries

- Only loopback HTTP is accepted by default. A remote URL is rejected unless an operator explicitly sets `SF2AIS_ALLOW_REMOTE=1` and configures HTTPS; do not do this without an approved secure deployment.
- The token is bound to one SF2AiS share. Create separate shares and client identities for separate projects; do not grant a token access to a broad company root.
- Path traversal, absolute paths and invalid path segments are rejected by the plugin and independently checked by SF2AiS.
- Write operations are limited by the identity's project permissions and the share-level Workspace write switch.
- Git stage/commit/push require separate SF2AiS capability grants and explicit confirmation values.
- CLI is an isolated Docker sh/bash runner with network disabled. It is not equivalent to Desktop Commander's unrestricted host terminal; Windows PowerShell, host processes and GUI automation are intentionally not exposed.
- The MCP process writes protocol messages only to stdout. Diagnostics go to stderr and never include the token.

## Test

From this folder:

```powershell
node --check .\server.mjs
node --test .\smoke-test.mjs
```

The smoke test uses a mock local SF2AiS HTTP server and a test-only token. It does not read the real DPAPI credential or modify any real project share.


## Replacement scope

This bridge replaces the **project-scoped repository workflow** (file/tree/search operations, sandboxed CLI jobs, and read-only Git inspection) rather than providing full Desktop Commander feature parity. It deliberately does not expose arbitrary host PowerShell, host process control, GUI automation, file deletion, Git stage/commit/push, or physical-device control. Keep Desktop Commander available for authorized host-level tasks until those capabilities are deliberately designed, permissioned and independently reviewed.