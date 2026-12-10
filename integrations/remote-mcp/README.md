# SF2AiS Remote MCP — provider-independent AI access

SF2AiS exposes a standards-based remote MCP Streamable HTTP endpoint. It is
designed to work with any AI application or agent that supports remote
Streamable HTTP MCP and bearer-token authentication. The AI provider may be
free or paid, cloud-hosted or local; SF2AiS does not require a provider-specific
API key or subscription.

Provider account features and connector availability are controlled by each
provider. Choose a client that supports remote MCP over HTTPS for the
acceptance test. Do not purchase an AI subscription solely to test SF2AiS.

## Connection

- Local backend: http://127.0.0.1:8000
- Remote MCP endpoint: https://YOUR_HOSTNAME/mcp
- Transport: MCP Streamable HTTP / JSON-RPC 2.0
- Authentication: Authorization: Bearer <client-token>
- Credential storage on Firefly: Windows DPAPI, current user profile
- Workspace scope: one explicitly authorized CreoDevo share per client identity

Never send a client token over public HTTP, put it in a URL, commit it, or
paste it into a chat message.

## Provision a dedicated AI client identity

Run locally on the Firefly:

```powershell
cd C:\CreoDevo\SF2AIS
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\integrations\remote-mcp\provision-ai-client.ps1 -ProfileId creodevo-workspace
```

The script defaults to the C:\CreoDevo workspace root and requires the
explicit confirmation phrase PROVISION-CREODEVO. It prompts for local SF2AiS
administrator credentials and uses them only against loopback
127.0.0.1:8000.

Each AI provider/client must have its own profile ID and token. The provisioner
can add separate client identities to the same existing share, provided that
share already has the safe write gate and no CLI, IDE, tunnel or computer-use
capabilities enabled. Example second profile:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\integrations\remote-mcp\provision-ai-client.ps1 -ProfileId second-ai-client
```

The token is stored under
%LOCALAPPDATA%\SF2AiS\AIClientProfiles\<profile-id>.dpapi using Windows
DPAPI and restrictive ACLs. Tokens are never displayed by the provisioner.

## Permissions

The remote identity receives only:
- Project Read
- Project Write
- Upload
- Download

The provisioner explicitly disables:
- Host CLI and process execution
- IDE process access
- Git stage, commit and push
- Network tunnels
- Computer-use observation and control
- File deletion (there is no remote delete tool)

The share remains bounded by SF2AiS protected-path rules. Paths such as .AI,
.hermes, credential files, private keys, shared/datastore and SF2AiS/data
are not exposed.

## Use the token in an approved MCP client

Retrieve a token locally without printing it:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Scripts\copy-mcp-token-to-clipboard.ps1 -ProfileId creodevo-workspace
```

Paste it only into the client's secure HTTPS bearer-token field, then clear
the clipboard. Do not paste the token into this conversation.

## Remote MCP tool surface

- sf2ais_project_status
- sf2ais_list_directory
- sf2ais_search_project
- sf2ais_read_file
- sf2ais_write_file
- sf2ais_create_directory
- sf2ais_move_path
- sf2ais_upload_file
- sf2ais_download_file

The remote endpoint does not advertise Git, CLI, IDE, GUI/computer-use,
tunnel or delete tools. Permission checks are repeated server-side for every
operation.

## Acceptance

Follow Docs/REMOTE_MCP_ACCEPTANCE.md after public HTTPS is available. Perform
the acceptance through a free AI client that supports remote MCP, without
Desktop Commander, Remote Desktop Commander, local stdio plugins or another
local-machine connector. Then repeat the connection check with a second
independent AI client using a distinct identity and token.
