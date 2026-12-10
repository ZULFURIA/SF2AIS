# SF2AiS Release Readiness Status

_Repository-level status template. Deployment-specific values and credentials
must remain in each operator's ignored local configuration._

## Release decision

**NOT READY FOR BETA RELEASE.** The repository contains the core project
access controls, provider-independent remote MCP implementation, Docker
hardening and local acceptance tests. Each deployment still requires its own
external HTTPS, independent AI-client acceptance, recovery and security
verification. Legal and commercial publication requirements also remain.

## Implemented and locally verified in development

- Per-identity project tokens stored as SHA-256 hashes and revocable.
- Read, Write, Upload and Download permissions with path-specific allow/deny
  rules and a share-level write master gate.
- Protected-path handling for credentials, private keys, hidden agent state,
  shared/datastore and application runtime configuration.
- Remote Streamable HTTP MCP endpoint with bearer-token authentication and
  JSON-RPC 2.0 request handling.
- Project status, listing, search, file read/write, directory creation, move,
  upload and download tools.
- No remote MCP tools for deletion, host CLI, Git writes, IDE process access,
  tunnels, computer use or GUI control.
- Metadata-only audit events; tokens and file contents are not returned.
- Windows DPAPI client provisioning and secure local token storage.
- Provider-independent AI client provisioning with distinct identities.
- Personal/noncommercial and commercial licensing policy documents.
- DuckDNS updater, recurring local IP probe and Caddy example configuration.
- Docker Compose backend published on loopback only, dedicated bridge
  networking, explicit trusted proxy gateway, dropped capabilities and
  no-new-privileges.

## Verification record

| Check | Development result |
|---|---|
| Full Python suite | 120 passed; 11 subtests passed; one Starlette TestClient deprecation warning remains (10 Dec 2026) |
| Python compilation | Passed |
| Remote MCP Node syntax | Passed |
| Remote MCP Node mock tests | 4/4 passed |
| PowerShell syntax | 15 project scripts parsed successfully |
| Caddy example validation | Passed |
| Docker image build | Passed |
| Isolated Docker Compose runtime | Healthy; proxy trust, MCP initialize, least-privilege tool list, read/write/read-back and protected-path denial verified |
| Git whitespace/diff checks | Passed |
| GitHub Actions | Workflow submitted for review; CI execution must be confirmed in Actions |

These are development-machine results, not a certification of any operator's
deployment or public endpoint.

## Deployment acceptance gates

Every deployment owner must verify and record the following privately:

1. Configure a unique administrator credential and private runtime config.
2. Configure the operator's own DDNS hostname and token, if DDNS is used.
3. Configure the operator's own Caddyfile, LAN address and router forwarding.
4. Keep backend port 8000 private; expose only the TLS reverse proxy.
5. Verify trusted external TLS from a separate network.
6. Provision a dedicated AI identity with minimum required permissions.
7. Complete the independent free AI-client acceptance procedure.
8. Repeat with a second provider and separate identity.
9. Revoke test identities and verify access denial and audit behaviour.
10. Verify restart, backup and restore, persistence and log rotation.
11. Review the host OS, firewall, Docker boundaries and third-party components.

Do not put hostnames, LAN/public IPs, Windows account names, share paths,
tokens, passwords or runtime configuration into tracked files.

## Remaining project-level work

- Confirm CI workflow execution and required repository checks.
- Complete legal review of the custom licence under South African and relevant
  international law.
- Publish the Standard Commercial License schedule and pricing before
  accepting self-service commercial orders.
- Confirm contributor ownership/assignment or contributor licence terms.
- Pin runtime dependencies and generate/review an SBOM.
- Review upstream computer-use and third-party vendor payloads separately.
- Complete independent external security review before broad public exposure.
- Reconcile desktop installer version metadata and release artifacts.

## Acceptance boundary

The beta release criterion is an independent AI client accessing an
authorized project share through the actual deployed HTTPS/MCP endpoint,
without Desktop Commander, Remote Desktop Commander, a local stdio plugin or
another local-machine connector. Unit tests and local requests do not satisfy
this criterion.

Until every required gate has evidence, retain the **NOT READY** release
status.
