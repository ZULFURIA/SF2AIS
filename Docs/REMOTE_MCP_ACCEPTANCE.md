# SF2AiS Remote MCP Acceptance Procedure

This procedure verifies that an independent AI client can access an
administrator-authorized project share through SF2AiS using HTTPS and
Streamable HTTP MCP only.

Do not use Desktop Commander, GitHub, a local stdio plugin, or another
local-machine connector to perform the acceptance operations.

## Provider compatibility

SF2AiS uses standard MCP Streamable HTTP with bearer-token authentication.
Any AI application or agent that supports remote Streamable HTTP MCP over
HTTPS may connect, subject to that provider's account-tier and connector
availability. Run the first acceptance with a free AI client where available,
then repeat with a second independent provider and a separate identity/token.

## Preconditions

- The backend is running and bound to loopback `127.0.0.1:8000`.
- A TLS reverse proxy forwards to the loopback backend.
- External HTTPS works with a trusted certificate.
- The router forwards external TCP 80/443 to the reverse proxy's configured
  internal listeners.
- A dedicated project share and AI client identity have been provisioned.
- The bearer token is stored in the MCP client's secure credential storage;
  it is not pasted into chat or placed in a URL.
- The identity has only the permissions needed for the test. Keep CLI, IDE,
  Git writes, tunnels, computer-use and deletion disabled.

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
