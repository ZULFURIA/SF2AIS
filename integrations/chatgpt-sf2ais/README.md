# SF2AiS Remote MCP — ChatGPT and browser access

The supported acceptance path is the **remote Streamable HTTP MCP endpoint** served
by the SF2AiS FastAPI application. It does not require Desktop Commander, a
local stdio plugin, a desktop extension, or another local-machine connector.

## Connection

- Local backend: `http://127.0.0.1:8000`
- Remote MCP endpoint: `https://YOUR_HOSTNAME/mcp`
- Transport: MCP Streamable HTTP / JSON-RPC 2.0
- Authentication: `Authorization: Bearer <client-token>`
- Token storage on the Firefly: Windows DPAPI, current user profile
- Workspace share: a dedicated CreoDevo project share with protected-path
  exclusions enforced by the server

Never send a client token over public HTTP, put it in a URL, commit it, or
paste it into a chat message.

## ChatGPT plan requirement

ChatGPT plan requirement: OpenAI currently limits native custom MCP server
connections to ChatGPT Business and Enterprise/Edu workspaces on web. This
ChatGPT account is on Free, so it cannot currently create the required native
custom MCP connection. SF2AiS remains a standard Streamable HTTP MCP server
for other compatible clients, but testing with another client would not meet
the specific ChatGPT-as-client acceptance criterion.

## Provision a dedicated CreoDevo identity

Run locally on the Firefly from an elevated or normal PowerShell session:

```powershell
cd C:\CreoDevo\SF2AIS
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\integrations\chatgpt-sf2ais\provision-chatgpt-client.ps1
```

The script defaults to the `C:\CreoDevo` workspace root and requires the
explicit confirmation phrase `PROVISION-CREODEVO`. It prompts for local
SF2AiS administrator credentials and uses them only against loopback
`127.0.0.1:8000`.

It creates a dedicated share/client identity with only:

- Project Read
- Project Write
- Upload
- Download

It explicitly leaves disabled:

- Host CLI and process execution
- IDE process access
- Git stage, commit and push
- Network tunnels
- Computer-use observation and control
- File deletion (there is no remote delete tool)

The identity's token is stored in
`%LOCALAPPDATA%\SF2AiS\ChatGPTPluginProfile\creodevo-workspace.dpapi`.
The script does not display the token. If provisioning fails after the client
is created, it attempts to revoke the identity and remove the stored token.

The full workspace share is still bounded by SF2AiS protected-path rules.
Paths such as `.AI`, `.hermes`, credential files, private keys,
`shared/datastore` and `SF2AIS/data` are not exposed.

## Copy the token into an approved MCP credential field

If the MCP client supports a remote HTTP server with a bearer-token field,
retrieve the token locally without printing it:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Scripts\copy-mcp-token-to-clipboard.ps1 -ProfileId creodevo-workspace
```

Paste it only into the HTTPS MCP connector's secure credential field, then
clear the clipboard. Do not paste the token into this conversation.

The optional local `server.mjs` stdio bridge in this directory is not part of
the remote acceptance path and must not be used for the required test. The
remote test connects directly to `https://YOUR_HOSTNAME/mcp`.

## Remote MCP tool surface

- `sf2ais_project_status`
- `sf2ais_list_directory`
- `sf2ais_search_project`
- `sf2ais_read_file`
- `sf2ais_write_file`
- `sf2ais_create_directory`
- `sf2ais_move_path`
- `sf2ais_upload_file`
- `sf2ais_download_file`

The remote MCP endpoint does not advertise Git, CLI, IDE, GUI/computer-use,
tunnel, or delete tools. Permission checks are repeated server-side for every
operation.

## Validation

Local unit tests are not the end-to-end acceptance test. Follow
`Docs/REMOTE_MCP_ACCEPTANCE.md` only after the public HTTPS endpoint is
available. The required acceptance must be performed from ChatGPT's browser
or remote MCP surface, without Desktop Commander or another local-machine
connector.
