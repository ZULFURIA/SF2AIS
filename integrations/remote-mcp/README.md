# SF2AiS Remote MCP Client Provisioning

This integration provisions a separate bearer-token identity for one existing
project folder. Each provider/client should receive its own profile and token.

## Preconditions

- SF2AiS is running locally on the target machine.
- The administrator has created or selected the intended project share.
- The selected project folder exists on the server.
- The remote HTTPS endpoint is configured and externally verified before an
  AI client uses it over the internet.

## Provision a dedicated identity

Run from the repository root. Supply the exact project folder on the server:

```powershell
.\integrations\remote-mcp\provision-ai-client.ps1 -Folder "C:\Path\To\Your\Project" -ProfileId project-client
```

The script requires the explicit confirmation phrase
`PROVISION-PROJECT`, prompts for administrator credentials, and uses those
credentials only against the local loopback API. The token is stored with
Windows DPAPI under the current user's local application data.

Each AI provider/client must have its own profile ID and token. The provisioner
enables the share write gate only when safe, disables host CLI, IDE, Git writes,
tunnels and computer-use, and grants the identity Read, Write, Upload and
Download. Review the final permissions in the SF2AiS administrator interface.

## Connect

Use the public HTTPS MCP endpoint:

```text
https://YOUR_HOSTNAME/mcp
```

Configure the client to use Streamable HTTP and bearer-token authentication.
Never send the token over public HTTP, place it in a URL, commit it, or paste
it into a chat message.

## Revoke

Revoke the client identity in the SF2AiS administrator interface. The token
must stop working immediately. Remove the corresponding local DPAPI profile
only after the server-side identity has been revoked.
