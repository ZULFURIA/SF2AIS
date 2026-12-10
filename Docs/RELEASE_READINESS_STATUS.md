# SF2AiS Release Readiness Status

_Updated: 10 December 2026_

## Release decision

**NOT READY FOR BETA RELEASE.** The project-access branch and remote HTTP MCP
work are being integrated in the dedicated feature branch
`feat/sf2ais-beta-integration`. Local automated tests are passing, but the
user's required independent HTTPS/MCP access test has not yet been completed.

## Implemented and locally verified

- Per-identity project tokens with SHA-256 hashes at rest and revocation.
- Per-identity Read, Write, Upload and Download permissions, including
  path-specific allow/deny rules.
- Protected path handling for credentials, private keys, hidden agent state,
  shared/datastore and SF2AIS/data.
- Share-level write master gate plus per-identity permission enforcement.
- Remote Streamable HTTP MCP endpoint at `POST /mcp`.
- Remote MCP tools for project status, listing, search, file read/write,
  directory creation, file move, upload and download.
- No remote MCP tools for deletion, host CLI, Git writes, IDE process access,
  tunnels, computer use or GUI control.
- AI REST identities are also denied path deletion and directory moves.
  File moves remain share-scoped and permission-checked.
- Metadata-only audit events; tokens and file contents are not returned by
  the audit API.
- Windows DPAPI client provisioning, hidden local administrator credential
  prompt, secure token storage and local clipboard helper.
- DuckDNS update and recurring local IP probe scripts.
- Caddy example configured for host TCP 81/4444 and reverse proxy to
  loopback TCP 8000.
- Windows Firewall and logon startup task scripts for Caddy.
- Docker image allowlist includes the workspace API and project ACL modules.
- Docker Compose publishes port 8000 on loopback only and drops container
  capabilities.

## Verification results

| Check | Result |
|---|---|
| Full Python test suite | 118 passed, 11 subtests passed (10 Dec 2026) |
| Python compileall | PASS |
| Remote MCP Node syntax | PASS |
| Remote MCP Node mock tests | 4/4 passed |
| PowerShell syntax parsing | 8 scripts passed |
| Docker Compose configuration | PASS |
| Caddy example validation | PASS |
| Git whitespace/diff check | PASS |
| Docker image build/runtime | BLOCKED — Docker Desktop Linux engine is not running |
| GitHub Actions | NOT VERIFIED — prior workflow attempts were blocked by account billing/spending restrictions |
| External DNS/TLS | BLOCKED — existing DuckDNS A record is stale; token not present in local runtime configuration |
| Router forwarding | NOT VERIFIED — current Firefly LAN IP is 192.168.1.84; old router notes referenced 192.168.1.79 |
| Caddy service | NOT RUNNING — example validates, but public DNS and router forwarding are not ready |
| Remote MCP acceptance | NOT RUN — no public HTTPS endpoint or provisioned CreoDevo identity yet |

The 118-test suite includes the project-access tests, legacy workspace and
network tests, the remote MCP API tests, protected-path checks, token
revocation, upload/download and security battery. The four Node tests use a
mock HTTP server; they are not proof of real external Firefly access.

## Required P0 acceptance steps

1. **Update DuckDNS locally.** Run
   `Scripts/configure-duckdns.ps1` on the Firefly and enter the DuckDNS token
   at its hidden prompt. Never paste the token into chat or a command line.
2. **Verify router forwarding.** Reserve the Firefly's current LAN address
   `192.168.1.84`. Forward external TCP 80 to host TCP 81 and external TCP
   443 to host TCP 4444. Do not forward port 8000, SSH, Docker or router admin.
3. **Configure and start Caddy.** Copy `Caddyfile.example` to a local
   `Caddyfile`, confirm the hostname, validate it, register the narrowly
   scoped firewall rules, then start Caddy. Confirm a trusted certificate.
4. **Provision the CreoDevo identity.** Run
   `integrations/chatgpt-sf2ais/provision-chatgpt-client.ps1` locally. The
   default scope is `C:\CreoDevo` and requires the explicit
   `PROVISION-CREODEVO` confirmation. The identity receives only Read,
   Write, Upload and Download. Keep host CLI, IDE, Git writes, tunnels,
   computer-use and deletion disabled.
5. **Confirm ChatGPT MCP plan eligibility.** OpenAI's current Help Center
   lists native custom MCP server connections for Business and Enterprise/Edu
   workspaces on ChatGPT web. This account is currently Free, so native
   ChatGPT custom MCP setup is not available on the present plan. A separate
   MCP client can test protocol compatibility but does not satisfy the
   ChatGPT-as-client acceptance criterion. If a supported ChatGPT workspace
   is available, configure it with
   https://sf2ais-test.duckdns.org/mcp and the DPAPI-stored bearer token.
   Never paste the token into chat.
6. **Perform the acceptance procedure.** Follow
   `Docs/REMOTE_MCP_ACCEPTANCE.md` from the external ChatGPT browser/MCP
   surface. Do not use Desktop Commander, Remote Desktop Commander, a local
   stdio plugin, or another local-machine connector for acceptance operations.
7. **Revoke and retest.** Revoke the test identity and verify the same
   external MCP client receives an authentication failure. Inspect audit
   metadata and confirm no token or file contents were logged.
8. **Deployment test.** Start Docker Desktop and build/run the image, or
   document a tested native Windows service deployment. Verify restart and
   persistence before production.

## Remaining P1 work

- Validate Caddy's trusted-proxy handling against the actual Windows native
  service deployment and the optional Docker deployment.
- Run the Docker image build and container restart/persistence test.
- Pin runtime dependencies, generate an SBOM and review third-party licences.
- Review the CUA upstream submodule and vendor payload separately; do not
  expose computer-use capabilities through the remote MCP identity.
- Reconcile desktop installer version metadata and release artifacts.
- Restore/verify GitHub Actions after the account billing restriction is
  resolved.
- Complete backup/restore, audit rotation and concurrency tests.
- Perform an external security review before broad public exposure.

## Acceptance boundary

The required success criterion is ChatGPT accessing the actual Firefly and
CreoDevo workspace through SF2AiS over browser/HTTP/HTTPS/MCP only, with no
Desktop Commander or other local-machine plugin/connector. The current Free
plan cannot create a native custom MCP server connection; this is an external
ChatGPT plan limitation, not an SF2AiS server defect. Local tests and mock MCP
tests are necessary but do not satisfy that criterion.

Do not mark SF2AiS beta-ready until all P0 acceptance steps pass.
