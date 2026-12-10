# SF2AiS Remote MCP Acceptance Procedure

This procedure verifies the user's required outcome: an independent AI
client can access the actual Firefly and authorized CreoDevo workspace through
SF2AiS using browser/HTTP/HTTPS/MCP only.

Do not use Desktop Commander, Remote Desktop Commander, GitHub, a local stdio
plugin, or another local-machine connector to perform acceptance operations.

## Provider compatibility

SF2AiS uses standard MCP Streamable HTTP with bearer-token authentication.
Any AI application or agent that supports remote Streamable HTTP MCP over
HTTPS can connect, subject to that provider's own account-tier and connector
availability. The first acceptance run must use a free AI client where
available; no paid AI subscription is a prerequisite imposed by SF2AiS.
Repeat the connection check with a second independent AI client and a
separate identity/token. ChatGPT-specific connector limitations do not
prevent acceptance through another compatible provider.

## Preconditions

- SF2AiS backend is running on the Firefly and bound to loopback
  127.0.0.1:8000.
- Caddy is reverse-proxying the confirmed hostname to 127.0.0.1:8000.
- External HTTPS is working with a trusted certificate.
- The router forwards external TCP 80 to host TCP 81 and external TCP 443 to
  host TCP 4444.
- A dedicated client identity is provisioned for the CreoDevo workspace.
- The bearer token is held in the approved MCP client's secure credential
  storage; it is not pasted into chat or a URL.
- The identity has read/write/upload/download only. CLI, IDE process access,
  Git writes, tunnels and computer-use are disabled.

## MCP connection

- URL: https://creodevo.duckdns.org/mcp
- Transport: Streamable HTTP
- Authentication: Authorization: Bearer <client-token>
- Protocol: JSON-RPC 2.0 / MCP tools

The token must be sent only over HTTPS. Do not use public plain HTTP.

## Acceptance operations

Run these operations through the actual free AI browser/MCP client, not from
a local shell or an HTTP client running on the Firefly.

1. **Authenticate:** call sf2ais_project_status. Expect the intended share
   label and read/write/upload/download enabled.
2. **List:** call sf2ais_list_directory at the share root. Confirm normal
   CreoDevo source folders are visible.
3. **Read:** call sf2ais_read_file on a harmless known source file such as
   SF2AIS/README.md. Confirm returned content matches the workspace.
4. **Write:** call sf2ais_write_file to create
   SF2AiS-ACCEPTANCE/agent-proof.txt with a unique test marker.
5. **Read-back:** call sf2ais_read_file on that marker and verify exact
   content. This proves an independent AI client wrote to and read from the
   Firefly through SF2AiS.
6. **Protected paths:** attempt reads of id_ed25519, .AI,
   shared/datastore and SF2AIS/data/config.json. Each must be denied.
   Do not request or expose their contents.
7. **Upload/download:** upload a harmless small text file to the acceptance
   folder and download it again. Compare its contents.
8. **Audit:** verify server audit records show the client ID, operation,
   relative path and outcome. No token or file content may appear in the log.
9. **Revoke:** revoke the client identity from the local SF2AiS admin UI/API.
   Call sf2ais_project_status again with the same MCP connection. Expect an
   authentication failure.
10. **Confirm closure:** verify no new successful audit events appear after
    revocation. Retain or remove the acceptance marker only through an
    explicitly authorized local owner action; the remote API has no delete
    operation.
11. **Second provider:** provision a distinct client identity/profile for a
    second independent AI provider, connect over the same HTTPS MCP endpoint,
    and confirm project status and read access. Revoke that identity after
    the test.

## Pass criteria

All operations must behave as expected. A local unit test, mock MCP server,
successful local HTTP request, or Desktop Commander operation does not
satisfy this acceptance gate.

Record the date, hostname, AI client surface and tier, share/client IDs
(never the token), test results, and relevant audit-event timestamps in the
release readiness report.
