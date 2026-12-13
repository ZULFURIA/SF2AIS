# SF2AiS Local Tools — ChatGPT Desktop MCP bridge

This is the local STDIO MCP bridge for the ChatGPT Desktop app. It connects to the SF2AiS API on loopback and retrieves a dedicated per-client token from Windows DPAPI. The token is never placed in this repository, MCP config, process arguments, or tool output.

The canonical source repository remains `C:\CreoDevo\SF2AIS`. The running SF2AiS application/server is deployed separately at `C:\SF2AIS`. Keep runtime configuration, share definitions, audit data, token profiles, and Caddy configuration outside the public repository.

## Capabilities

- Project file listing, search, read/write, create-directory, move, upload and download. SF2AiS enforces the selected share and path permissions; binary transfers are limited to 2 MB.
- CLI jobs run in an isolated Docker snapshot mounted to the selected share. They are not unrestricted host PowerShell/CMD sessions and have no outbound network.
- Git status/diff/log/branches/staged inspection; explicit stage and commit tools. Git push is not granted by the ChatGPT provisioner.
- Computer-use status, observation, screenshots, and mouse/keyboard actions through the local Cua Driver provider. Desktop control requires an explicitly approved control session, and each action requires `confirm="ACTION"`.
- No shell-execute or script-execute CUA tool, clipboard read/write, network tunnel, or unrestricted host process endpoint is exposed.

## 1. Requirements

- SF2AiS server running from `C:\SF2AIS` at `http://127.0.0.1:8000`.
- Node.js available as `node` in PATH.
- The Cua Driver binary installed at `C:\SF2AIS\resources\cua-driver\cua-driver.exe`; telemetry is disabled by the SF2AiS bridge.
- Docker available if you intend to use the isolated CLI tools.
- ChatGPT Desktop with MCP servers support.

## 2. Provision a dedicated ChatGPT identity

Run PowerShell as the Windows account that runs ChatGPT Desktop:

```powershell
Set-Location C:\SF2AIS
.\integrations\chatgpt-sf2ais\provision-chatgpt-client.ps1 -Folder C:\CreoDevo -ProfileId project-client -BaseUrl http://127.0.0.1:8000
```

The script asks you to confirm the exact workspace, separately confirm desktop control, and enter the SF2AiS administrator credentials through a secure prompt. It creates or reuses a share for `C:\CreoDevo`, grants project read/write/upload/download, isolated CLI, IDE file access, computer-use observation, and (only after the separate confirmation) mouse/keyboard control. It leaves tunnels and Git push disabled.

The client token is encrypted with Windows DPAPI and stored under:

```text
%LOCALAPPDATA%\SF2AiS\AIClientProfiles\project-client.dpapi
```

The file and directory ACLs are restricted to the current Windows user, SYSTEM, and local Administrators. Do not copy this file into the repository or upload it to GitHub. If the token profile already exists, revoke/rotate it deliberately before provisioning again.

**Workspace scope warning:** granting `C:\CreoDevo` means the AI identity can access all non-protected files below that folder according to the share policy. Keep private credentials outside the share or add explicit deny rules for them. GitHub ignores and local runtime files must remain untracked.

## 3. Add the local MCP server to ChatGPT Desktop

In ChatGPT Desktop:

1. Open **Settings → MCP servers**.
2. Select **Add server** and choose **STDIO**.
3. Set command to `node`.
4. Set arguments to `C:\SF2AIS\integrations\chatgpt-sf2ais\server.mjs`.
5. Set the working directory to `C:\SF2AIS\integrations\chatgpt-sf2ais`.
6. Add these environment variables:
   - `SF2AIS_BASE_URL` = `http://127.0.0.1:8000`
   - `SF2AIS_PROFILE_ID` = `project-client`
7. Save the server and select **Restart**. In a chat, use `/mcp` to confirm the `sf2ais` server and its tools are available.

The desktop app, Codex CLI, and IDE extension share the local MCP configuration at `%USERPROFILE%\.codex\config.toml`. A sample block is provided in `chatgpt-mcp-config.toml.example`.

## 4. Session and action controls

- Start an observation-only session with `confirm="START"`.
- To grant mouse/keyboard control for that session, also set `allow_control=true` and `control_confirm="ENABLE_CONTROL"`.
- Each mouse/keyboard action requires `confirm="ACTION"` and is checked again by the SF2AiS server against the share and client grants.
- End the session when finished. SF2AiS records session start, observation, action, and end events in its local audit log.
- The MCP server only exposes tools allowed by the authenticated client's current permissions. Revoking the client or disabling the share closes its owned CUA sessions.

## 5. Remote AI providers

This local bridge is only for clients that support local STDIO MCP. Other providers should use the separate HTTPS remote-MCP integration and its own dedicated client token. Do not reuse the ChatGPT Desktop DPAPI profile for remote providers.
