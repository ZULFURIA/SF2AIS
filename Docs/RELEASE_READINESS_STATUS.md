# SF2AiS Release Readiness Status

_Updated: 10 December 2026_

## Release decision

**NOT READY FOR BETA RELEASE.** The project-access and provider-independent
remote MCP work is in the integration stage. Local automated tests pass, but
public HTTPS, external AI-client acceptance, and deployment verification
remain outstanding. The personal/noncommercial and commercial licensing
model has been updated to v1.1; legal review and publication of the standard
commercial offer are still required.

## Implemented and locally verified

- Per-identity project tokens with SHA-256 hashes at rest and revocation.
- Per-identity Read, Write, Upload and Download permissions, including
  path-specific allow/deny rules.
- Protected path handling for credentials, private keys, hidden agent state,
  shared/datastore and SF2AIS/data.
- Share-level write master gate plus per-identity permission enforcement.
- Remote Streamable HTTP MCP endpoint at POST /mcp with bearer-token
  authentication and standard JSON-RPC 2.0 request handling.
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
- Provider-independent AI client provisioner with distinct token profiles;
  multiple identities can share a safe, dedicated workspace share.
- Custom Sf2AiS Community and Commercial License v1.1: free personal/home
  and noncommercial development use; standard commercial licensing path;
  separate written rights for OEM, resale, white-label and redistribution.
- Root license pointer, commercial licensing policy, README and desktop/VS
  Code package license metadata aligned to the custom license identifier.
- DuckDNS update and recurring local IP probe scripts.
- Caddy configuration for host TCP 81/4444 and reverse proxy to loopback
  TCP 8000.
- Windows Firewall and logon startup task scripts for Caddy.
- Docker image allowlist includes the workspace API and project ACL modules.
- Docker Compose publishes port 8000 on loopback only, uses a dedicated
  bridge network with an explicit trusted host gateway for forwarded HTTPS,
  drops container capabilities and enables no-new-privileges.

## Verification results

| Check | Result |
|---|---|
| Full Python test suite | 120 passed, 11 subtests passed (10 Dec 2026) |
| Python compileall | PASS |
| Remote MCP Node syntax | PASS |
| Remote MCP Node mock tests | 4/4 passed |
| PowerShell syntax parsing | All 15 project PowerShell scripts parsed successfully |
| Package metadata JSON | PASS |
| Caddy example validation | PASS |
| Git whitespace/diff check | PASS |
| Licensing document consistency | PASS; legal review and pricing schedule remain open |
| Docker image build/runtime | PASS — image built; isolated Compose container healthy; HTTPS proxy trust, authenticated MCP initialize, 9-tool least-privilege list, read/write/read-back, protected .env denial and unique OpenAPI operation IDs verified |
| GitHub Actions | CI workflow prepared locally for Python, Node, Docker build/runtime proxy smoke tests and Windows PowerShell syntax; execution NOT VERIFIED because the current OAuth credential lacks workflow scope and prior runner use was blocked by account billing/spending restrictions |
| External DNS/TLS | PARTIAL — local DDNS/probe tokens are present; `SF2AiS IP Probe` task is registered and last run succeeded; DuckDNS A record matched current public IP on 10 Dec 2026; local Caddyfile validates for creodevo.duckdns.org; Caddy is not running, router forwarding is unverified, and TLS is not issued |
| Router forwarding | NOT VERIFIED — Firefly LAN address is 192.168.1.84; router rules are not confirmed |
| Caddy process | NOT RUNNING — two scoped inbound firewall rules for TCP 81/4444 are enabled; a legacy enabled `SF2AiS Public Gateway` logon task still points to the stale `sf2ais-test.duckdns.org` Caddyfile and its last result is 1; the current Caddy task is not registered; router forwarding/TLS remain unverified |
| Remote AI-client acceptance | NOT RUN — public HTTPS and a provisioned external AI identity are not ready |

The 120-test suite includes the project-access tests, legacy workspace and
network tests, remote MCP API tests, protected-path checks, token revocation,
upload/download and security battery. The four Node tests use a mock HTTP
server; they are not proof of real external Firefly access.

## Required P0 acceptance steps

1. **DuckDNS and recurring IP probe — VERIFIED.** The local ignored
   `data/config.json` contains the `creodevo` domain plus DDNS/probe tokens;
   the A record matched the current public IP on 10 Dec 2026. The
   `SF2AiS IP Probe` scheduled task is registered and its latest run returned
   success (0). No token re-entry is needed.
2. **Verify router forwarding.** Reserve the Firefly's current LAN address
   192.168.1.84. Forward external TCP 80 to host TCP 81 and external TCP
   443 to host TCP 4444. Do not forward port 8000, SSH, Docker or router admin.
3. **Resolve Caddy startup and verify TLS.** The current local Caddyfile
   validates for creodevo.duckdns.org. A legacy enabled `SF2AiS Public Gateway`
   task still points to the old sf2ais-test hostname; migrate or retire that
   task before activation. Only start Caddy after router forwarding is
   confirmed, then verify a trusted certificate from an external network.
4. **Provision an AI identity.** Run
   integrations/remote-mcp/provision-ai-client.ps1 locally. The default
   scope is C:\CreoDevo and requires the explicit PROVISION-CREODEVO
   confirmation. Give each provider/client a separate profile ID and token.
   The identity receives only Read, Write, Upload and Download. Keep host
   CLI, IDE, Git writes, tunnels, computer-use and deletion disabled.
5. **Connect a free AI client.** Choose an AI application or agent whose
   current free tier supports remote Streamable HTTP MCP over HTTPS with a
   bearer token. Connect to https://creodevo.duckdns.org/mcp using its
   secure credential field. Provider account restrictions are independent
   of SF2AiS; a paid AI plan is not a prerequisite imposed by this project.
6. **Perform the acceptance procedure.** Follow
   Docs/REMOTE_MCP_ACCEPTANCE.md from the independent AI browser/MCP surface.
   Do not use Desktop Commander, Remote Desktop Commander, a local stdio
   plugin, or another local-machine connector for acceptance operations.
7. **Repeat with a second provider.** Provision a second identity with a
   different profile ID and token. Verify status and read access through the
   same HTTPS endpoint, then revoke the second test identity.
8. **Revoke and retest.** Revoke the first test identity and verify the same
   external MCP client receives an authentication failure. Inspect audit
   metadata and confirm no token or file contents were logged.
9. **Deployment test.** The Docker image and isolated Compose/MCP runtime
   smoke test now pass. Still verify production restart/persistence, backup
   and restore, and the native Windows service path before production.

## Remaining P1 work

- Legal review of the custom license under South African and relevant
  international law.
- Publish the Standard Commercial License schedule and pricing before
  accepting self-service commercial orders; define support, updates, warranty,
  liability, renewal and cancellation terms.
- Confirm contributor ownership/assignment or contributor license terms.
- Validate Caddy's trusted-proxy handling against the actual Windows native
  service deployment and optional Docker deployment.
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

The required success criterion is that an independent free AI client can
access the actual Firefly and authorized CreoDevo workspace through SF2AiS
using browser/HTTP/HTTPS/MCP only, without Desktop Commander, Remote Desktop
Commander, a local stdio plugin or another local-machine connector. A second
independent AI client must also connect using its own identity and token.
ChatGPT's plan-specific custom connector availability is not a blocker to
this provider-independent acceptance objective.

Do not mark SF2AiS beta-ready until all P0 acceptance steps pass.
