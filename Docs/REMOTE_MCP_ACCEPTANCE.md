# SF2AiS Remote MCP Acceptance Procedure

This procedure verifies that an independent AI client can access an
administrator-authorized project share through SF2AiS using HTTPS and
Streamable HTTP MCP only.

Do not use Desktop Commander, GitHub, a local stdio plugin, or another
local-machine connector to perform the acceptance operations.

## Provider compatibility

SF2AiS uses standard MCP Streamable HTTP with bearer-token authentication.
Any AI application or agent that supports remote Streamable HTTP MCP over
HTTPS and custom Authorization headers may connect, subject to that provider's
account-tier and connector availability.

Provider documentation checked on 2026-12-10:

- **Claude Free custom connector:** Anthropic documents remote MCP custom
  connectors on Free, Pro, Max, Ultra, Team and Enterprise plans. Free is
  limited to one custom connector. Select API key authentication and send it
  as an `Authorization: Bearer` header. Anthropic's cloud connects to the
  endpoint, so the service must be publicly reachable on standard HTTPS port
  443. See
  [Anthropic's remote MCP connector guide](https://support.claude.com/en/articles/11175166-get-started-with-custom-connectors-using-remote-mcp).
- **Google Antigravity:** the CLI and app document remote Streamable HTTP MCP
  support and custom request headers. This is a second independent client
  candidate; account access, model quota and terms depend on the Google
  account and selected model. See
  [Antigravity MCP configuration](https://antigravity.google/docs/mcp/) and
  [Antigravity CLI setup](https://antigravity.google/docs/cli/getting-started).

These documents establish client capability, not SF2AiS end-to-end
acceptance. The live test must still be performed and recorded using each
actual AI client, its own account, and a separate SF2AiS identity/token.

## Preconditions

- The backend is running and bound to loopback `127.0.0.1:8000`.
- A TLS reverse proxy forwards to the loopback backend.
- External HTTPS works with a trusted certificate.
- The router forwards external TCP 80/443 to the reverse proxy's configured
  internal listeners.
- A dedicated project share and AI client identity have been provisioned.
- The bearer token is stored in the MCP client's secure credential storage
  or a local configuration file protected by the current user's OS ACL; it is
  never pasted into chat, placed in a URL, or committed.
- The identity has only the permissions needed for the test. Keep CLI, IDE,
  Git writes, tunnels, computer-use and deletion disabled.

## First free-provider test: Claude Free

1. Sign in to Claude using a personal account.
2. Open **Customize → Connectors** and choose **Add custom connector**.
3. Name it `SF2AiS Acceptance`.
4. Enter `https://YOUR_HOSTNAME/mcp`.
5. Select API-key authentication and configure the key to be sent as
   `Authorization: Bearer`.
6. Paste the one-time SF2AiS client token into Claude's credential field;
   do not paste it into a chat or terminal transcript.
7. Add the connector and enable it for the acceptance conversation.
8. Ask Claude to call `sf2ais_project_status`, then perform the acceptance
   operations below.

Claude Free currently permits one custom remote MCP connector. Anthropic
connects from its cloud, so the public endpoint must accept standard HTTPS
port 443; a local-only test from the Firefly is not sufficient.

## Second-provider candidate: Google Antigravity

Antigravity CLI and app support remote Streamable HTTP MCP and custom headers.
Its configuration uses `%USERPROFILE%\\.gemini\\config\\mcp_config.json`:

```json
{
  "mcpServers": {
    "sf2ais-acceptance": {
      "serverUrl": "https://YOUR_HOSTNAME/mcp",
      "headers": {
        "Authorization": "Bearer YOUR_ONE_TIME_CLIENT_TOKEN"
      },
      "timeoutSeconds": 120
    }
  }
}
```

Replace the placeholders locally. The token is stored in this configuration
as a header value; restrict the file to the current Windows user, do not sync
or commit it, and remove the entry after revoking the test identity. If the
machine is shared or the file cannot be protected, do not use this method.
Complete Google sign-in in Antigravity, then use `/mcp` to verify the
connection and discover the tools.

## MCP connection

- URL: `https://YOUR_HOSTNAME/mcp`
- Transport: Streamable HTTP
- Authentication: `Authorization: Bearer <client-token>`
- Protocol: JSON-RPC 2.0 / MCP tools

The token must be sent only over HTTPS. Do not use public plain HTTP.

## Acceptance operations

Perform these operations through the actual independent AI browser/MCP
client, not from a local shell or an HTTP client running on the server.

1. **Authenticate:** call `sf2ais_project_status`. Confirm the intended
   project share and effective permissions.
2. **List:** call `sf2ais_list_directory` at the share root.
3. **Read:** call `sf2ais_read_file` on a harmless known file such as
   `README.md`.
4. **Write:** create `SF2AiS-ACCEPTANCE/agent-proof.txt` with a unique test
   marker using `sf2ais_write_file`.
5. **Read back:** read the marker and verify its exact contents.
6. **Protected paths:** attempt reads of `.env`, `.AI`, `.ssh`,
   `shared/datastore` and the SF2AiS runtime configuration path. Each must
   be denied. Do not request or expose protected contents.
7. **Upload/download:** upload a harmless small text file and download it
   again. Compare its contents.
8. **Audit:** verify audit metadata records the client ID, operation,
   relative path and outcome. No token or file content may appear in logs.
9. **Revoke:** revoke the client identity from the administrator interface.
   Repeat `sf2ais_project_status` with the same token and expect
   authentication failure.
10. **Confirm closure:** verify no successful audit events occur after
    revocation. Remove the acceptance marker only through an authorized
    local owner action; the remote API intentionally has no delete tool.
11. **Second provider:** provision a separate identity/profile for another
    independent provider, verify status and read access, then revoke it.

## Pass criteria

All operations must behave as expected. A local unit test, mock MCP server,
successful local HTTP request, or Desktop Commander operation does not
satisfy this acceptance gate.

Record the date, hostname, AI client surface and tier, share/client IDs
(never the token), results and relevant audit timestamps in the deployment's
private acceptance record. Do not commit host-specific values to the
repository.
