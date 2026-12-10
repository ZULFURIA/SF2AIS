# SF2AiS Remote MCP Acceptance Procedure

This procedure is the release gate for the user's required test. The test
transport must be the SF2AiS remote HTTP/HTTPS/MCP endpoint. Do not use
Desktop Commander, Remote Desktop Commander, GitHub, or another local-machine
connector to perform the acceptance operations.

## ChatGPT plan prerequisite

OpenAI currently documents native custom MCP server connections for ChatGPT
Business and Enterprise/Edu workspaces on web. This account is currently on
Free, which cannot create a native custom MCP connection. A separate MCP
client can verify SF2AiS protocol compatibility, but it does not satisfy the
ChatGPT-as-client acceptance criterion. See the current OpenAI Help Center
article: https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt

## Preconditions

- SF2AiS backend is running on the Firefly and bound to loopback
  `127.0.0.1:8000`.
- Caddy is reverse-proxying the confirmed hostname to `127.0.0.1:8000`.
- External HTTPS is working with a trusted certificate.
- The router forwards external TCP 80 -> host TCP 81 and external TCP 443 ->
  host TCP 4444.
- A dedicated client identity was provisioned for the CreoDevo workspace.
- The bearer token is held in the approved MCP client's secure credential
  storage; it is not pasted into chat or a URL.
- The identity has read/write/upload/download only. CLI, IDE process access,
  Git writes, tunnels and computer-use are disabled.

## MCP connection

- URL: `https://<confirmed-hostname>/mcp`
- Transport: Streamable HTTP
- Authentication: `Authorization: Bearer <client-token>`
- Protocol: JSON-RPC 2.0 / MCP tools

The token must be sent only over HTTPS. Do not use public plain HTTP.

## Acceptance operations

Run these operations through the actual browser/MCP client, not from a local
shell or an HTTP client running on the Firefly.

1. **Authenticate:** call `sf2ais_project_status`. Expect the intended share
   label and read/write/upload/download enabled.
2. **List:** call `sf2ais_list_directory` at the share root. Confirm normal
   CreoDevo source folders are visible.
3. **Read:** call `sf2ais_read_file` on a harmless known source file such as
   `SF2AIS/README.md`. Confirm returned content matches the workspace.
4. **Write:** call `sf2ais_write_file` to create
   `SF2AiS-ACCEPTANCE/agent-proof.txt` with a unique test marker.
5. **Read-back:** call `sf2ais_read_file` on that marker and verify exact
   content. This proves an independent client wrote to and read from the
   Firefly through SF2AiS.
6. **Protected paths:** attempt reads of `id_ed25519`, `.AI`,
   `shared/datastore` and `SF2AIS/data/config.json`. Each must be denied.
   Do not request or expose their contents.
7. **Upload/download:** upload a harmless small text file to the acceptance
   folder and download it again. Compare its contents.
8. **Audit:** verify server audit records show the client ID, operation,
   relative path and outcome. No token or file content may appear in the log.
9. **Revoke:** revoke the client identity from the local SF2AiS admin UI/API.
   Call `sf2ais_project_status` again with the same MCP connection. Expect an
   authentication failure.
10. **Confirm closure:** verify no new successful audit events appear after
    revocation. Remove the test share or leave the marker only if the owner
    wants it retained; the remote API deliberately has no delete operation.

## Pass criteria

All ten operations must behave as expected. A local unit test, a mock MCP
server, a successful local HTTP request, or a Desktop Commander operation
does not satisfy this acceptance gate.

Record the date, hostname, MCP client surface, share/client IDs (never the
token), test results, and relevant audit-event timestamps in the release
readiness report.
