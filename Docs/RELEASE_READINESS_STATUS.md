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
| PowerShell syntax | 15 project scripts parsed successfully; drive-root provisioning regression checks passed |
| Caddy example validation | Passed |
| Docker image build | Passed |
| Isolated Docker Compose runtime | Healthy; proxy trust, MCP initialize, least-privilege tool list, read/write/read-back and protected-path denial verified; Compose now rebuilds from the current checkout instead of reusing a stale fixed tag |
| Git whitespace/diff checks | Passed |
| GitHub Actions | Run #13 passed all three jobs: Python/Node/Docker, Windows PowerShell and Electron desktop audit/build; the Compose stale-image regression is added in this review revision (10 Dec 2026) |
| External HTTPS deployment | DuckDNS matched current public IP; Let's Encrypt certificate trusted; external HTTP redirects to HTTPS; OpenAPI returned 200; unauthenticated MCP returned 401 (10 Dec 2026) |
| Persistent Caddy startup | Current Caddy logon task registered; obsolete legacy gateway task disabled |
| Clean-clone portability | Fresh separate Windows checkout installed pinned Python dev dependencies, passed 120 Python tests + 11 subtests, compileall, Node syntax checks and first-run setup smoke test |
| Python dependency lock | Runtime and dev dependencies pinned to the versions used by the passing Linux container and clean Windows test environment; pip check passed |
| Python dependency audit | pip-audit reported no known vulnerabilities in the locked runtime and development dependency set |
| CycloneDX SBOM | License-enriched Python environment SBOM validated with 30 components, zero missing license records and four embedded license texts; Electron SBOM has 258 components and complete license metadata. CI uploads both SBOMs as workflow artifacts |
| Electron clean install | Fresh clone completed npm ci with Electron 45.7.0 and electron-builder 26.18.1; top-level dependency check passed |
| Electron npm audit | Zero vulnerabilities at all severity levels in the locked clean-clone dependency tree; glob, minimatch and tar are explicitly overridden to audited versions |
| Electron Windows packaging | Windows x64 unpacked desktop build completed locally with Electron 45.7.0 and electron-builder 26.18.1; no code-signing certificate is configured, so signing is skipped |
| Electron startup smoke | Packaged app main process launched with an isolated empty profile and initialized its user-data directories without loading deployment credentials |
| Electron CI acceptance | Dedicated Windows CI job passed on run #13: locked npm ci, zero-vulnerability npm audit, Electron SBOM upload and Windows x64 packaging |

These are development-machine results, not a certification of any operator's
deployment or public endpoint. External MCP reachability and unauthenticated
rejection are not substitutes for independent AI-client acceptance.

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

- Complete independent AI-client acceptance with Claude Free and a second
  independent client using separate SF2AiS identities, including revocation.
- Confirm the required CI check is enforced on the default branch.
- Complete legal review of the custom licence under South African and relevant
  international law.
- Publish the Standard Commercial License schedule and pricing before
  accepting self-service commercial orders.
- Confirm contributor ownership/assignment or contributor licence terms.
- Re-review CycloneDX SBOMs on every dependency change and archive release-specific artifacts.
- Produce a signed Windows installer and preserve reproducible release artifacts once signing credentials are available.
- Keep the zero-vulnerability Electron dependency lock current and review advisories on every dependency update.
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


## Follow-up verification — 14 December 2026

The table above is a historical record from 10 December 2026. The following results supersede older local test counts where applicable; they do not close the deployment and external-client acceptance gates.

- Full repository Python suite: **144 passed**, 1 third-party pytest configuration warning, 11 subtests passed (14 Dec 2026).
- Focused probe enrollment, signed-download security and web workspace tests: **24 passed**.
- Node signed-release verifier tests: **9 passed**.
- PowerShell parser validation passed for the current backend installer, backend starter and Windows desktop startup manager.
- Windows x64 NSIS validation installer rebuilt at version 1.1.7. It packages the backend, web workspace, Electron desktop and embedded probe; installer startup choice, automatic device-scoped enrollment after authenticated connection, signed-manifest verification, and version/update status UI are present.
- Current local validation installer SHA-256: `062f9bfc5deb9574b05d479a91e68921eeaa695223f9657f9e1722d312a60675`. It is **not Authenticode-signed**, has not been installed over the working runtime, and must not be distributed as a production release.
- The release manifest uses Ed25519 signature verification and artifact hash/size validation, but no approved stable release manifest or installer has been published to the runtime release directory.
- Backend update activation now restarts the verified managed backend process after replacing its files. Full transactional staging/rollback is still not implemented.
- GitHub Actions remains an outstanding acceptance gate: the latest workflow attempts were blocked before runner execution by the account billing/spending restriction. Historical run #13 success remains historical evidence only; local tests do not replace current CI acceptance.
- No independent AI-client acceptance, clean-install/upgrade/repair/uninstall acceptance, external security review, or public beta approval has been recorded in this follow-up.

**Release decision remains NOT READY FOR BETA RELEASE.** The unsigned installer and local test results are development artifacts, not a releasable package.


## Follow-up verification — 17 December 2026

- Full repository Python suite re-run: **144 passed**, 11 subtests passed, one existing pytest configuration warning.
- Desktop signed-release verifier suite re-run: **9 passed**.
- Fixed a deterministic release-signing issue where macOS/Linux signer artifact selection could differ from the server download endpoint when both package formats were present. The signer now prefers DMG over ZIP and AppImage over DEB, matching the endpoint. Syntax, whitespace and temporary-fixture signing checks passed.
- The release-selection fix does not implement transactional updates. The desktop still downloads and verifies an installer for manual execution. Staged installation, health checks, rollback, downgrade/replay controls and real installer lifecycle acceptance remain outstanding.

**Release decision remains NOT READY FOR BETA RELEASE.**


## Follow-up implementation — 17 December 2026

- Added caught-error rollback to the Windows backend installer: it snapshots the existing backend files and Python virtual environment before mutation, restores both on installer failure, restores the previous SF2AiS backend/Caddy per-user Run entries, and attempts to restart the restored backend. Three recent executable snapshots are retained after success.
- The snapshot excludes the separate runtime data/configuration, shares, audit records, logs and release artifacts. A legacy .env inside the backend code directory is included in the snapshot and protected by the rollback-directory ACL. A disposable Robocopy fixture verified restoration of old backend/environment contents, removal of partial-update files and preservation of a separate runtime config sentinel.
- Windows PowerShell parser validation and `git diff --check` passed. The live backend and runtime installation were not touched.
- This is not full transactional update acceptance: abrupt power loss recovery, staged/atomic activation, desktop installer rollback, health-check recovery, clean install/upgrade/repair/uninstall tests, code signing, current CI and independent AI-client acceptance remain outstanding.

**Release decision remains NOT READY FOR BETA RELEASE.**

- Further hardened the backend update sequence: snapshot first, stop only the verified managed listener, then replace code/dependencies and restart/health-check. Unknown processes occupying port 8000 remain untouched. PowerShell parsing and transaction-order checks passed; no live backend process was stopped.

- Additional rollback safety: the snapshot directory receives explicit current-user, SYSTEM and local Administrators ACLs before any backup files are copied, because the backend snapshot can contain the existing `.env`. First-install failure cleanup removes only newly created backend-code/venv directories and restores startup registry entries; the separate runtime data/config/log directories remain untouched. A disposable `icacls` fixture passed. No production runtime was modified.

- Existing-state detection was tightened before the final package build: a pre-existing backend directory is now recognized even if it lacks main.py, provided it contains a legacy .env or other files. This prevents first-install cleanup from deleting a partial prior configuration. A disposable empty-directory/.env/partial-file fixture passed.

- Rollback now also checks for a partially started new backend and invokes the same verified stop-only controller before restoring/removing files. If the process cannot be stopped safely, it preserves the current files and rollback snapshot rather than deleting files underneath a running service. First-install cleanup follows the same rule. Both PowerShell scripts parse cleanly; this path has not been exercised against the live service.


### Latest Windows x64 validation package — 17 December 2026

- Rebuilt `probe-app/dist/SF2AiS-Desktop-Setup-1.1.7-x64.exe` after the backend rollback, verified stop-only controller, ACL and partial-install preservation changes.
- Size: **146,955,510 bytes**. SHA-256: `418223815d1ad9bf9d902c51f3426425c28d946010d24f5a98baacfc73255d1f`.
- Inspected the unpacked package and confirmed it contains the latest backend installer rollback safeguards, `Start-Backend.ps1 -StopManaged`, and the updated unified installer documentation.
- Electron Builder explicitly skipped code signing because no Authenticode certificate is configured. This is an unsigned local validation artifact only; it has not been installed over the working runtime, signed, or published.


### Desktop NSIS rollback integration discovery — 17 December 2026

- Inspected the exact electron-builder 26.18.1 NSIS templates used by this repository. The installer calls `initMultiUser` and then `customInit` from `.onInit`; the install section subsequently runs `uninstallOldVersion`, installs the new application files, and only then invokes `customInstall`.
- This establishes the intended desktop transaction integration points: capture the existing install directory in `customInit` before `uninstallOldVersion`, then perform new-app startup/health verification and commit or restore from `customInstall`. The existing install location is loaded from the prior install registry record before `customInit`; custom `/D` overrides and per-user/per-machine modes still need explicit handling and tests.
- No desktop rollback hook was added in this phase. The current installer still replaces the desktop app without a verified rollback if desktop installation or startup fails. The next implementation must coordinate the desktop snapshot with the backend rollback snapshot rather than treating the two components as independently committed.


### Local Administrator PowerShell option - 18 December 2026

- Added a Windows desktop-only **Open Administrator PowerShell** action under **Sandbox & CLI**. It opens a separate interactive PowerShell process through the normal Windows UAC RunAs consent flow; it does not execute or inject commands into that shell.
- The action is exposed through one fixed Electron IPC handler and a zero-argument preload method. It accepts no command text or arguments from the renderer. Browser-only workspace UI hides the option, and AI clients have no endpoint for invoking it.
- Added operator instructions to probe-app/OPERATING_GUIDE.md and included that guide in the packaged desktop application.
- Regression tests: **12 passed** (3 Administrator PowerShell boundary/UI tests and 9 existing signed-release tests). Node syntax checks and git diff --check passed.
- A Windows x64 NSIS installer was built locally. It is unsigned because no Authenticode certificate is configured. The package has not been installed over the live runtime. Actual UAC approval/cancellation interaction still requires a manual desktop acceptance test.
- This feature does not change the default Docker sandbox boundary and does not grant AI clients administrator access.

**Release decision remains NOT READY FOR BETA RELEASE.**


### Windows x64 NSIS validation artifact - 18 December 2026

- Built the updated 1.1.7 x64 NSIS installer at `probe-app/dist/SF2AiS-Desktop-Setup-1.1.7-x64.exe` after adding the Administrator PowerShell option and packaging the operating guide.
- Size: **146,955,510 bytes**. SHA-256: `418223815d1ad9bf9d902c51f3426425c28d946010d24f5a98baacfc73255d1f`.
- Inspected the packaged ASAR and confirmed the single elevated-shell IPC handler, zero-argument preload bridge, renderer action, Sandbox & CLI card, and operating guide are all present.
- Installer was not executed or installed over the active runtime. Electron Builder skipped Authenticode signing because no certificate is configured. The UAC accept/cancel flow still requires manual Windows desktop acceptance testing.


### Desktop installer rollback implementation — 18 December 2026

- Added a Windows NSIS transaction helper at `probe-app/scripts/Installer-Transaction.ps1`. The installer embeds it into its private plugin temp directory and prepares a protected snapshot before the old-version uninstaller is invoked. The snapshot covers the selected desktop install tree, the SF2AiS backend/Caddy/probe Run entries, and the `Sf2AiS Probe` scheduled-task definition.
- A persistent transaction journal records the install path and snapshot. The installer restores the previous desktop tree and startup registrations if the NSIS install section reports failure or backend provisioning fails. A first-install rollback removes only the newly created desktop install directory. Successful backend setup and startup-preference reconciliation commit the transaction and retain the three newest desktop snapshots.
- A subsequent installer invocation detects an unfinished journal and attempts recovery before beginning another transaction. An existing upgrade is prevented from being redirected to a different install folder, avoiding loss of the original rollback target. The helper refuses unsafe root/reparse-point targets and preserves its journal/snapshot if restoration fails.
- Added three Node regression checks for NSIS hook ordering and journal safeguards. Desktop release test suite: **15 passed**. A disposable Windows PowerShell fixture passed existing-install rollback, first-install rollback, commit, and interrupted-transaction recovery. PowerShell parser validation and `git diff --check` passed.
- Important boundary: the desktop snapshot does not include the separate backend runtime directory under `%LOCALAPPDATA%\\SF2AiS`. The backend installer retains its own caught-error rollback, but its snapshot is not yet linked to the desktop transaction journal. Abrupt interruption during backend mutation, or a desktop rollback after backend provisioning has already succeeded, can therefore leave backend and desktop versions out of sync. The rollback helper also does not yet restart a previously running backend service after an early desktop failure. Desktop launch health-check, coordinated backend recovery, Caddy process restoration, cancellation/reboot acceptance, and full fresh-install/upgrade/repair/uninstall acceptance remain open.
- This is an implementation and local-test milestone, not beta acceptance. The installer has not been run against the live installation. It remains unsigned until an Authenticode certificate is configured.

**Release decision remains NOT READY FOR BETA RELEASE.**


### Windows x64 installer with desktop rollback hooks — 18 December 2026

- NSIS compilation completed successfully after integrating the transaction helper. The unpacked Electron ASAR contains `scripts/Installer-Transaction.ps1` and `OPERATING_GUIDE.md`; the packaged backend documentation contains the rollback implementation status. The installer embeds the helper from the canonical source path during NSIS compilation.
- Artifact: `probe-app/dist/SF2AiS-Desktop-Setup-1.1.7-x64.exe`
- Size: **146,961,079 bytes**. SHA-256: `266905eec39548fa248a692bbb1c98dbeed5bd5c2998a3bbd14339a69ab8b202`.
- Electron Builder reports that Authenticode signing was skipped because no signing certificate is configured. The installer has not been run or installed over the active SF2AiS runtime. Manual install/upgrade/cancel/reboot acceptance remains outstanding.

**Release decision remains NOT READY FOR BETA RELEASE.**
