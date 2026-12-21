# SF2AiS Unified Installer, Probe Provisioning & Update Manager

Status: implementation specification and acceptance contract
Date: 2026-12-14
Scope: Windows first, with equivalent Linux/macOS package contracts

Current implementation note (2026-12-14): the baseline section below records the original inspection and is historical, not current state. The desktop package is now 1.1.7; the manual probe-token UI has been removed; Windows installer startup choice and per-device enrollment have been implemented locally; signed Ed25519 release-manifest verification is now implemented locally for desktop and browser downloads. This work remains uncommitted and is not a production release. See the dated implementation-progress sections at the end for verified details and outstanding gates.


## Product decision

SF2AiS must be delivered as one supported installation experience. A user downloads one platform installer and receives the local backend, web workspace, desktop application, probe/agent, and update-management capability as one coordinated product. The installer detects fresh install versus upgrade/repair, preserves user data, and never asks the user to copy a probe token.

The existing Electron package already embeds the backend payload and invokes `Scripts/Install-Backend.ps1` from its NSIS install hook. This is the correct foundation, but it is not yet a complete unified installation: backend provisioning currently has independent startup registration, while the Electron probe still exposes gateway URL and probe-token fields and still has a separate manual probe configuration workflow.

## Non-negotiable design constraints

1. The installer's application files are replaceable; runtime configuration, credentials, logs, shares, and user data remain outside the installation directory.
2. Fresh install, upgrade, repair, and uninstall are distinct, explicit paths. Upgrade/repair must not erase data or credentials.
3. The backend service starts independently of the desktop window. Desktop exit/minimise must not stop the backend or scheduled probe.
4. Startup is an installer choice. Backend service startup is enabled by default; desktop launch-at-login is optional and must be changeable later in Settings. Probe scheduling is managed by the installer and must not create duplicate tasks.
5. No long-lived admin password or reusable global probe token is embedded in an installer, command line, URL, log, or release artifact.
6. Probe enrollment is authenticated, one-time, device-scoped, revocable, and auditable. The server stores a verifier/hash where feasible; the client stores the issued credential using OS-protected storage. Credentials must support rotation and revocation.
7. Remote enrollment and update traffic requires HTTPS. Loopback HTTP is permitted only for the local backend.
8. Update manifests and packages must be cryptographically verified before installation. A version string or HTTPS alone is not package authenticity.
9. Updates are transactional: stage, verify, stop only managed processes, apply, health-check, and roll back on failure. User data is never part of rollback.
10. Browser UI may display update state but cannot perform privileged local installation. The desktop updater/service owns privileged changes.

## Current baseline observed in the repository

- `probe-app/package.json` is version 1.1.6 and builds Electron NSIS plus portable packages.
- NSIS `customInstall` invokes `resources/backend/Scripts/Install-Backend.ps1`.
- The backend installer copies application files to `%LOCALAPPDATA%/SF2AiS/server`, creates a Python environment, installs requirements, applies data-directory ACLs, registers the backend in HKCU Run, and starts it.
- The Electron app stores its probe configuration under `~/.sf2ais-probe/config.json`; its settings page still exposes a gateway URL and manual probe token.
- Electron has an existing optional Windows startup toggle and a separate Task Scheduler registration action. These need consolidation into one idempotent startup manager.
- The backend currently uses a single configured `network.probe_token` for `POST /api/ip-update`. The setup wizard generates that token and the legacy downloaded-probe flow requires manual distribution.
- Electron has authenticated server connectivity for desktop administration, but no complete signed update manifest / transactional update manager was found in the inspected desktop package.
- The current branch is `feat/sf2ais-probe-download-security`, tracking its origin and clean at inspection. PR #30's security hardening remains the dependency for the legacy download path; do not bypass repository review/approval rules.

## Target installation flow

### Installer experience

1. Detect platform, architecture, existing installation, running managed services, and current data/config locations.
2. Present a concise setup screen:
   - Install/upgrade/repair (auto-selected based on detection).
   - Launch desktop app at sign-in (optional; default off).
   - Start backend and probe services at sign-in (default on).
   - Optional public access/DDNS setup can be completed later; it is not a prerequisite for local workspace use.
3. Install backend, frontend/static assets, desktop client, probe runtime, scheduler/service integration, and update manager.
4. Generate a per-install identity and one-time enrollment challenge using a cryptographically secure random generator.
5. Start and health-check the loopback backend.
6. Enroll the probe using a short-lived, one-time bootstrap exchange authenticated by the local installer and/or administrator session. Bind the issued credential to the local install identity.
7. Store the client credential with Windows DPAPI / Credential Manager, macOS Keychain, or Linux Secret Service. Never render it in the UI.
8. Register exactly one managed backend startup entry and one probe schedule/service. Verify both are present and healthy.
9. Open the desktop app and show a clear completion summary, versions, and health status.

### Existing install upgrade/repair

- Back up only managed configuration metadata before mutation; do not copy secrets into ordinary logs.
- Preserve `%LOCALAPPDATA%/SF2AiS/data`, credentials, shares, DDNS settings, and user workspaces.
- Stop only processes whose executable path and command line prove they belong to SF2AiS.
- Stage new files separately; validate package signatures and manifest compatibility before switching.
- Reconcile startup tasks idempotently; remove obsolete duplicate SF2AiS startup entries only after confirming their identity.
- Run health checks and roll back application files if they fail.
- Never reset or silently rotate an existing probe identity during a routine upgrade.

### Uninstall

- Stop and unregister only SF2AiS-managed services/tasks.
- Remove application binaries and managed virtual environments.
- Preserve user data and credentials by default, with a clearly labelled separate option for full data removal.
- Revoke the device identity when connected; queue revocation for the next server connection if offline.

## Probe enrollment protocol

The existing global token model is not sufficient for a multi-install product. Replace it with a device registry:

- `device_id`: random UUID generated locally.
- `bootstrap_nonce`: one-time, short-lived challenge; accepted once.
- `credential_id`: server-issued random identifier.
- `credential_secret`: high-entropy secret returned once over authenticated HTTPS/loopback; client stores it in OS credential storage.
- Server record: credential verifier/hash, device ID, created/last-seen timestamps, status, and rotation/revocation metadata.
- Report request: credential ID in a dedicated authorization header and public IP in the JSON body; never put secrets in URLs.
- Server validates credential using constant-time comparison and rejects revoked/expired credentials.
- Admin UI lists enrolled devices and offers revoke/rotate actions. Do not expose the credential secret after enrollment.
- Migrate the existing single `network.probe_token` into a legacy credential during upgrade; keep it working until the new client is enrolled and verified, then allow explicit retirement. Do not break existing users during the transition.

The desktop app should attempt local enrollment automatically after backend health succeeds. If setup is remote or local administrator credentials are not yet available, present a guided sign-in/authorization step rather than asking the user to paste a token.

## Startup and scheduler model

- Backend: managed per-user service/startup entry, enabled by default; health check on boot.
- Probe: one managed scheduled task/service, independent from desktop UI, with configurable cadence and a missed-run recovery policy.
- Desktop: optional launch-at-login, user controlled in installer and Settings.
- Do not use both registry Run and Task Scheduler for the same component.
- Use a stable task/service name and a single idempotent reconciliation script.
- Linux: systemd user service/timer where available, with a documented non-systemd fallback.
- macOS: LaunchAgent with a stable label.
- Surface last run, last successful report, next scheduled run, and failure reason in the desktop status panel.

## Update manager

A signed release manifest must declare:
- product/channel, manifest schema version, release version, publication time;
- minimum supported updater version and component compatibility;
- per-component version, platform, architecture, package URL, byte size, SHA-256, and signing identity;
- release notes, severity/security marker, restart requirements, and minimum supported version.

Update sequence:
1. Fetch manifest over HTTPS.
2. Verify manifest signature against a pinned public key.
3. Validate schema, channel, platform, architecture, compatibility, and downgrade policy.
4. Download to a staging directory; enforce size bounds and verify SHA-256 plus platform code signature.
5. Show release notes and whether restart is required.
6. Apply using the component-specific updater/service.
7. Health-check backend API, desktop launch, probe registration, and scheduler state.
8. Commit update state only after checks pass; otherwise roll back and record a redacted diagnostic.

Component ownership:
- Desktop: Electron updater or a dedicated signed updater helper.
- Backend/frontend: managed backend updater, with atomic staged directory switch.
- Probe: updated as part of managed probe component; never update itself while running without a safe handoff.
- Installer: recovery/fresh-install package and supported major-version migration path.

## Desktop and web UI requirements

Desktop footer/status area:
- Installed desktop version and backend version.
- Backend connection and probe/scheduler health.
- Update status: up to date / update available / downloading / installing / restart required / failed.
- Check for updates action and visible release notes.
- Security updates clearly marked; allow postponing non-critical updates.
- Tray menu mirrors update availability and offers open/restart actions.
- Do not use an animated effect as the only update indicator; provide text and accessible status.

System Settings component manager:
- Backend, web workspace, desktop, probe, scheduler, update manager.
- Installed version, latest compatible version, health, last update.
- Check updates, repair, restart, reconfigure startup, view redacted logs.
- Destructive removal and credential revocation require explicit confirmation.

## Delivery phases and gates

### Phase A — baseline and contract
- Confirm current release/PR dependencies and record existing startup/task names.
- Add protocol schemas, threat model, migration and rollback design.
- Add tests for device credential issuance, one-time enrollment, rotation, revocation, and legacy-token compatibility.

### Phase B — device-scoped probe enrollment
- Add backend device registry and authenticated enrollment endpoints.
- Add client-side enrollment and OS credential storage.
- Remove manual probe-token input only after enrollment is proven end-to-end.
- Verify old installations migrate without interruption.

### Phase C — unified installer and startup
- Refactor NSIS install/uninstall hooks to call one idempotent lifecycle manager.
- Add installer startup choices and preserve-data repair/upgrade paths.
- Consolidate backend/probe scheduler registration; add Linux/macOS equivalents.
- Validate fresh install, upgrade from 1.1.6, repair, reboot, offline install failure, and uninstall-preserve-data.

### Phase D — signed update manager
- Define and sign release manifest.
- Add download verification, staged install, health checks, rollback, and update history.
- Integrate desktop, backend, frontend, and probe component versions.

### Phase E — user-facing update and health UI
- Show versions and component health in desktop and web settings.
- Add release notes, restart-required messaging, tray notification, and accessible update controls.
- Keep browser privilege boundaries intact.

### Phase F — release acceptance
- Clean Windows x64 install and upgrade from 1.1.6.
- Windows ARM64 package validation where hardware/runner is available.
- Linux/macOS package build and startup integration validation.
- Verify credential isolation across two different installs.
- Verify invalid signature, hash mismatch, expired enrollment, revoked credential, interrupted update, rollback, and downgrade rejection.
- Verify no secrets in logs, URLs, process arguments, installer artifacts, crash reports, or exported diagnostics.
- Publish signed release artifacts and operational guide only after all applicable gates pass.

## Acceptance criteria

The experience is not complete until a non-technical user can download one installer, install without copying tokens or running scripts, choose desktop startup, reboot, use the local workspace, and update all installed components from one place. A clean install alone is insufficient: upgrade, repair, rollback, credential revocation, and uninstall preservation must also pass.

## Current implementation status

This section is the current status as of 2026-12-14. The Windows x64 NSIS installer packages the backend, web workspace, Electron desktop app, and embedded probe; it offers an optional desktop-at-sign-in preference and provisions a revocable device-scoped probe credential after the administrator connects the desktop to the server. Signed Ed25519 manifest verification, artifact hash/size checks, and update availability checks are implemented for desktop and browser downloads. The backend installer now restarts the managed Python service after replacing its files, and the workbench snapshot synchronizer has a same-timestamp content-comparison regression fix. Transactional staged installation and rollback, code signing, live install/upgrade/repair/uninstall acceptance, cross-platform startup integration, and release publication remain outstanding. See the dated implementation-progress entries below for exact verification results and limitations.


## Implementation progress — 2026-12-14 follow-up

### Completed locally
- Desktop app retrieves its installed Electron version through a narrow IPC method and displays it in the footer. The renderer cannot choose an arbitrary version value.
- The authenticated web workspace now retrieves the server's packaged desktop release version from /api/desktop/version and displays it alongside the web workspace badge.
- Windows desktop startup now uses the existing per-user Task Scheduler manager as the single registration mechanism instead of writing a parallel HKCU Run entry.
- The startup manager is idempotent: repeated enable requests replace the same named task; disable removes it; both paths clean up the legacy `Sf2AiSProbe` Run-key value.
- Removed the separate “Create Windows task” control and IPC path so users have one startup control in Settings.
- Settings persist non-startup preferences separately; the startup preference is saved only after the platform startup operation succeeds.

### Verification
- Node syntax checks passed for Electron main, preload, and renderer scripts.
- PowerShell parser accepted the revised startup manager script.
- Git diff whitespace validation passed.
- Windows x64 Electron unpacked build completed successfully.
- Full repository Python test suite passed after the authenticated desktop-version endpoint was added: 142 passed, 1 third-party deprecation warning, 11 subtests passed in 93.42 seconds. Final focused enrollment tests also passed.

### Still outstanding
- Real fresh-install, upgrade-from-1.1.6, repair, reboot, and uninstall-preserve-data acceptance on Windows.
- Linux/macOS startup integration and boot-time recovery validation.
- Short-lived bootstrap nonce hardening and live-server enrollment/migration verification.
- Signed update manifest, pinned-key verification, transactional component updater, rollback, and frontend/desktop update flow.
- Linux startup integration and end-to-end acceptance on clean/upgrade/repair installations.
- Code signing and signed release packaging.

These changes remain local and uncommitted pending the existing PR dependency/review process.


### Installer startup choice implementation
- Added an assisted Windows installer page with a “Start SF2AiS when I sign in to Windows” checkbox; new installs default to off.
- The page checks the existing scheduled task and legacy Run-key entry so upgrades retain the user's current preference by default.
- The installer reconciles the selected state after backend installation: enable registers the single managed task; disable removes it and the legacy entry. If backend installation fails, startup reconciliation is skipped and the installer reports the backend setup issue.
- The desktop settings checkbox uses the same startup manager. The old separate “Create Windows task” button and IPC handler were removed.
- An x64 NSIS installer build completed successfully with the custom startup page included. The build used a temporary x64-only target override; the original `package.json` was restored afterwards.
- The installer is still unsigned. The generated build is a validation artifact, not a publishable release. Do not distribute it until code signing, upgrade testing, and the remaining acceptance gates pass.

- Uninstall now invokes the same startup manager in disable mode before removing the backend service, so the per-user probe startup task and legacy Run-key entry are removed while user configuration/data remain preserved.

- Lifecycle note: electron-builder runs the previously installed uninstaller during an upgrade. Therefore the new uninstall cleanup hook is guaranteed on fresh installs of this build and subsequent uninstalls after this build has been installed; the 1.1.6 uninstaller cannot retroactively gain the new cleanup hook. The installer itself reconciles the selected startup state during upgrade.


### Device-scoped probe enrollment implementation — 2026-12-14

- Added POST /api/probe/enroll, protected by the existing administrator HTTP Basic authentication. The authenticated desktop client submits a locally generated UUID and host name; the server issues a high-entropy credential once and stores only its SHA-256 verifier.
- Re-enrollment of the same device ID rotates/replaces its previous credential. The registry is capped at 25 enrolled devices to avoid unbounded config growth.
- Added GET /api/probe/devices and DELETE /api/probe/devices/{device_id} for administrator inventory and revocation. Responses never expose verifier hashes or credential secrets.
- POST /api/ip-update now accepts a device credential in the Bearer authorization header and updates last-seen metadata. The legacy JSON token remains accepted during migration so older probes are not broken.
- Electron enrolls after authenticated server connection and retries enrollment on a later probe check if the server was unavailable at first connection. After enrollment, the probe loop starts immediately and resumes whenever the user opens the desktop app; the separate Windows sign-in choice controls whether the desktop itself is launched at logon. The credential is encrypted with Electron safeStorage in a separate file; the device ID and non-secret preferences remain in config JSON.
- Added an enrolled-device inventory/revocation panel to desktop Settings and the authenticated browser workspace. The desktop IPC allowlist permits only the exact inventory GET route and DELETE on a canonical UUID path. The desktop API allowlist exposes only GET on the inventory route and DELETE for a strictly validated UUID device path.
- The manual probe-token field has been removed from the desktop settings UI. The legacy token is removed from local config only after successful device enrollment. Disconnect attempts server-side revocation and always clears the local credential; if the server is unreachable, the log clearly records that revocation could not be confirmed.
- Added focused tests for enrollment, hash-only persistence, authenticated reporting, legacy compatibility, revoked credentials, malformed IDs, and administrator-only listing/revocation.

#### Verification for this phase
- Focused Python tests: 25 passed, 1 third-party deprecation warning across probe enrollment, probe download security, and workspace API tests; final focused enrollment rerun: 4 passed.
- Full repository Python suite: 142 passed, 1 third-party deprecation warning, 11 subtests passed in the final run (93.42 seconds).
- Node syntax checks passed for Electron main/preload/renderer.
- Python compile check passed for main.py; git diff --check passed.
- This is a partial enrollment implementation, not full lifecycle acceptance. No real device enrollment/revocation was run against a production server. The 1.1.7 installer was rebuilt after the final enrollment and legacy-migration changes, but it has not been executed against the existing working installation.
- Current design uses the existing authenticated administrator session as the enrollment authority rather than a separate bootstrap nonce. The credential is one-time returned and stored hashed server-side; explicit short-lived nonce support and a web UI for device management remain future hardening items.


### Desktop installer distribution path

- The backend bundle now includes probe-app/package.json so the authenticated installer-download endpoint can identify the exact desktop version after installation.
- Install-Backend.ps1 creates the persistent runtime release directory at %LOCALAPPDATA%/SF2AiS/releases. The backend serves version-matched installer artifacts from that directory; SF2AIS_DESKTOP_RELEASES_DIR can override the location.
- Development builds continue to fall back to probe-app/dist when the runtime release directory is not present.
- Both the desktop client and authenticated web workspace already expose platform/architecture installer downloads. This is a download-and-run update path, not a silent self-updater.
- The unsigned 1.1.7 validation artifact has deliberately not been copied into the runtime release directory. Do not publish it. The release directory should receive only signed, approved artifacts after the signed manifest/update work and release gates are complete.


## Signed release-manifest implementation progress — 2026-12-14

### Implemented locally

- Added an Ed25519 public-key pin to the desktop release verifier. The pinned public-key SHA-256 key ID is 6e6f0004a29c184a8221019bccdeb639dce202776f72a11e39182e386804ad66; the signed manifest must declare this exact key ID. The matching private key is stored outside the repository at C:\CreoDevo\.AI\SF2AIS-release-signing\manifest-private.pem; Windows ACLs restrict the directory to the current user and SYSTEM.
- Added tools/sign-release-manifest.js. It reads the desktop package version, enumerates only version-matched installer artifacts, records platform, architecture, exact filename, byte size and SHA-256, and signs the exact manifest bytes using the external Ed25519 private key. It refuses a private key stored inside the repository and writes manifest/signature through temporary files.
- Added administrator-authenticated endpoints /api/desktop/release-manifest and /api/desktop/release-manifest.sig. They serve the exact detached manifest/signature bytes from the configured release directory with no-store and nosniff headers. Missing manifests fail closed.
- Electron installer downloads now require a valid, non-expired, pinned-key Ed25519 signature, a matching platform/architecture entry, exact filename, exact byte count and SHA-256 before presenting a save dialog.
- Browser workspace downloads perform the same signature, manifest, filename, byte-count and SHA-256 checks using WebCrypto Ed25519. Browsers without the required cryptographic support fail closed instead of offering an unverified installer.
- Manifest and installer redirects to a different origin are rejected.
- Added nine Node tests covering valid signatures, manifest tampering, expiry, duplicate platform/architecture entries, artifact hash/size mismatch, malformed signatures, semantic-version comparison and key-ID mismatch.
- Added two Python tests for authenticated manifest endpoint delivery and fail-closed missing-manifest behaviour.
- Added a Downloads-page signed update check. The desktop compares the verified latest version against its installed version and confirms platform/architecture availability; the web workspace reports the latest verified desktop release. The UI reports up-to-date, update-available, unavailable-architecture and verification-failure states.

### Key custody and release operation

The private signing key is never included in the repository, installer, runtime release directory or public manifest. Only the public key is pinned in client code. Keep an offline backup of the private key in an approved secure location; loss requires a deliberate client key-rotation release. Compromise requires revocation by shipping a new pinned key in a trusted application update.

To sign a release after all platform installers are built and copied to the intended release directory, set SF2AIS_RELEASE_SIGNING_KEY to the protected external PEM path and run node tools/sign-release-manifest.js with the release directory as its argument. Remove the environment variable immediately afterwards.

The generated sf2ais-release-manifest.json and sf2ais-release-manifest.sig must be deployed beside the matching installers. The client rejects expired manifests and any mismatch between signed metadata and downloaded bytes.

Important distinction: the Ed25519 manifest signature proves that the metadata and artifact bytes match the release signer. It does not replace Windows Authenticode, Apple Developer ID/notarization or Linux package signing. The current 1.1.7 Windows validation installer remains unsigned and must not be distributed as a production release. No stable manifest has been published to the runtime release directory.

### Verification

- node --test probe-app/test/release-verifier.test.js: 6 passed.
- Release-signing smoke test: generated a signed manifest using the protected external private key and verified it using the exact public key pinned in the desktop client.
- Focused Python tests for workspace and probe enrollment: 20 passed, 1 third-party deprecation warning.
- Full repository Python suite: 144 passed, 1 third-party deprecation warning, 11 subtests passed in 93.53 seconds. Node release-verifier suite: 9 passed. Windows x64 NSIS build completed after the signed-download, key-ID pinning and update-check UI changes.

### Still outstanding

- Transactional installer application, health check, rollback and downgrade prevention.
- Release notes and one-click transactional installation after a verified update download.
- Authenticode / Apple Developer ID / notarization and package signing.
- Actual signed stable release artifacts for every supported platform and architecture.
- Clean-install, upgrade, repair, interrupted-update, rollback and uninstall acceptance.
- Live runtime manifest deployment and download acceptance.


### Final local validation — 2026-12-14

- Full repository Python suite: 144 passed, 1 third-party deprecation warning, 11 subtests passed in 93.53 seconds.
- Node release-verifier suite: 9 passed, including SemVer precedence, malformed-version rejection and pinned key-ID mismatch.
- Ed25519 signer smoke test: manifest generated with the external private key and accepted by the pinned-key Node verifier and WebCrypto verifier.
- Windows x64 NSIS build completed successfully after the signed download and update-check UI changes. The packaged Electron archive contains release-verifier.js; the packaged backend contains the release-manifest routes and package metadata.
- Latest local installer artifact: SF2AiS-Desktop-Setup-1.1.7-x64.exe; 146,941,396 bytes; SHA-256 e8b76d45a80853a35dfc6641c6788c4a7f229bdf7cd3a08c0a958cf40be0a403.
- The installer is still unsigned by Windows Authenticode. No manifest or installer was published to the live runtime release directory, and no installation was performed over the existing working installation.


### Managed backend upgrade activation fix — 2026-12-14

- Fixed an upgrade lifecycle defect in which `Install-Backend.ps1` copied new backend files and then called `Start-Backend.ps1`, but the start script detected the already-running managed backend as healthy and exited without restarting it. The old Python process could therefore continue serving the previously loaded application modules after an installer upgrade.
- Added an explicit `-RestartManaged` mode to `Start-Backend.ps1`. The mode only terminates a listener after verifying that its executable is the managed SF2AiS virtual-environment Python and its command line is the expected `uvicorn main:app` process. It waits for port 8000 to be released, removes the stale PID file, and starts a fresh process from the installed backend directory.
- The backend installer now invokes this restart mode after copying application files and installing dependencies. Normal startup calls retain the existing no-op-if-healthy behavior.
- Validation: both modified PowerShell scripts parse successfully with the Windows PowerShell language parser. This change has not been run against the live backend; no running service was stopped and no user data was changed during this work.
- Remaining: the installer still lacks a fully transactional staged deployment and automatic rollback if dependency installation or the post-upgrade health check fails. The current change ensures successful upgrades activate the new backend, but does not close that rollback gate.


### Workspace snapshot sync regression fix — 2026-12-14

- The full regression suite exposed a Windows filesystem edge case in the isolated workbench snapshot synchronizer: it skipped copying a changed file when source and destination had equal size and equal modification timestamps. A same-length edit can retain the copied timestamp on filesystems with coarse timestamp granularity, causing the user's explicit workspace sync to silently discard the edit.
- `_sync_stage` now uses metadata only to reject different-size files; for equal-size files it compares contents in bounded 1 MiB chunks before deciding the files are identical. The copy remains atomic through a temporary file and `os.replace`.
- Strengthened the scoped snapshot test to deliberately restore the staged file's original modification timestamp after a same-length edit. This reproduces the problematic condition deterministically and confirms the edit is synced without touching sibling files outside the selected scope.
- The sandbox runner test module passes: 7 passed. The initial full-suite run before the fix had 143 passed and this single failure; the full suite is being rerun after the correction.


### Post-fix full validation and installer rebuild — 2026-12-14

- Full repository test suite after the workspace snapshot fix: 144 passed, 1 third-party pytest configuration warning, 11 subtests passed in 85.91 seconds.
- Focused sandbox runner tests: 7 passed, including the forced same-size/same-timestamp regression case.
- Focused probe enrollment, signed-download security, and web workspace tests: 24 passed, 1 third-party pytest configuration warning.
- Node signed-release verifier tests: 9 passed.
- PowerShell parser validation passed for `Scripts/Start-Backend.ps1`, `Scripts/Install-Backend.ps1`, and `probe-app/scripts/Startup-win.ps1`.
- Rebuilt the Windows x64 NSIS validation installer after bundling the managed backend restart fix. The packaged `Install-Backend.ps1` invokes `Start-Backend.ps1 -RestartManaged`, and the packaged start script contains the guarded restart implementation.
- Latest validation artifact: `probe-app/dist/SF2AiS-Desktop-Setup-1.1.7-x64.exe`; 146,942,711 bytes; SHA-256 `0d51f542c6d681e097b1c9a4c15bd8d1be69b1f6dad32ff42f6d3e36f426d346`.
- The build log explicitly reports code signing skipped because no certificate is configured. This remains an unsigned validation build and has not been installed or published. Existing runtime installation was not touched.
- `git diff --check` passes. All work remains local and uncommitted; no stage, commit, push, PR merge, live-server enrollment, or destructive installation test was performed.


### Latest packaged validation artifact — 2026-12-14

After the final timestamp-aware sync optimization and correction of the current implementation status section, the x64 NSIS installer was rebuilt again so the package contains the current repository code and documentation.

- Artifact: `probe-app/dist/SF2AiS-Desktop-Setup-1.1.7-x64.exe`
- Size: 146,943,225 bytes
- SHA-256: `78a77dcb2bc2c719b34a5155ae030cfd0935a38cc538786fd6f1bfdd559c281f`
- Verified in the unpacked package: managed backend restart implementation, timestamp-safe workbench sync implementation, and current unified installer documentation.
- Authenticode remains unsigned. This is still a local validation artifact only; it has not been installed, signed, published, or placed in the runtime release directory.


### Managed backend process-tree detection correction — 2026-12-14

- A read-only inspection of the currently running local backend exposed an important Windows process detail: the listener is the base Python executable spawned by the managed virtual-environment Python launcher. The previous process check only recognized a listener whose own executable path was the venv Python, so an upgrade could incorrectly classify this valid managed listener as an unrelated process and refuse to continue.
- Updated `Start-Backend.ps1` to recognize both direct managed listeners and a tightly verified managed-child pattern. The child must be running the expected `uvicorn main:app` command on loopback port 8000, and its parent must be the exact SF2AiS venv Python process running the same Uvicorn command. Only then may the restart path stop the listener and its launcher. Unverified listeners remain untouched and block the installer safely.
- Read-only live classification against the currently running process returned `managedChild=True` for the observed listener/parent pair. The live backend was not stopped or restarted.
- PowerShell parser validation and `git diff --check` passed after the correction. The installer must be rebuilt again so this final process-tree detection fix is included.


### Final installer rebuild after managed-child process detection — 2026-12-14

- Rebuilt the Windows x64 NSIS validation installer after adding the verified managed-child process detection described above.
- Artifact: `probe-app/dist/SF2AiS-Desktop-Setup-1.1.7-x64.exe`
- Size: 146,944,668 bytes
- SHA-256: `53ec361541e935069cae7b9a5229de93d67d9c6f3a3b9e23c2fca7ad7d18ae93`
- Verified that the unpacked package contains the `$managedChild` process-tree detection logic.
- The build remains unsigned and must not be distributed. No live backend restart or installer execution was performed.


### Uninstall process-tree correction — 2026-12-14

- Applied the same verified managed-child detection to `Scripts/Uninstall-Backend.ps1`. The previous uninstall script searched only for a process whose executable path was the venv Python; on this Windows runtime the listener is a base-Python child, so uninstall could leave the backend listening after the desktop app was removed.
- The updated uninstaller verifies the loopback Uvicorn command, port 8000 and exact venv parent before stopping the listener and its launcher. It also supports the explicitly known legacy `C:\SF2AIS\.venv` process tree. Unverified port owners are left running and reported; runtime data, credentials, shares, audit data and logs remain preserved.
- PowerShell parser checks passed for install, start and uninstall scripts. A read-only match against the currently running backend returned `True`; no process was stopped.
- This change must be included in the final Windows installer rebuild. Live uninstall acceptance remains intentionally unperformed.


### Final validation package including uninstall process-tree fix — 2026-12-14

- Rebuilt the x64 NSIS installer after correcting uninstall to stop the verified managed Python listener and its venv launcher, while preserving runtime user data and leaving unverified port owners untouched.
- Artifact: `probe-app/dist/SF2AiS-Desktop-Setup-1.1.7-x64.exe`
- Size: 146,945,560 bytes
- SHA-256: `062f9bfc5deb9574b05d479a91e68921eeaa695223f9657f9e1722d312a60675`
- Confirmed the unpacked package contains the updated `Uninstall-Backend.ps1` process-tree logic.
- Still unsigned; no live uninstall or installer execution was performed. This artifact is not for distribution.


## Follow-up audit — 2026-12-17

- Reconnected to the canonical repository at C:\\CreoDevo\\SF2AIS and confirmed the existing uncommitted implementation set is still present. No existing work was reset, staged, committed or pushed.
- Re-ran the full Python suite: 144 passed, 11 subtests passed, with one existing pytest configuration warning (asyncio_default_fixture_loop_scope is not recognized by the installed pytest version).
- Re-ran the desktop release-verifier suite: 9 passed.
- Code review found an artifact-selection consistency defect: the release signer selected the first matching macOS/Linux artifact in filesystem enumeration order, while the authenticated download endpoint uses a fixed preference (DMG before ZIP; AppImage before DEB). When both variants existed, the signed manifest could describe a different artifact from the one the endpoint served, causing the client to reject a valid download.
- Corrected the signer to use the same deterministic artifact preference as the download endpoint. Node syntax and git diff --check passed. A temporary-fixture signing test containing both variants confirmed DMG and AppImage are selected. Temporary test files and generated signatures were removed; no production manifest or runtime release directory was changed.
- This closes only the artifact-selection mismatch. The desktop still verifies and saves a signed installer for manual execution; it does not apply updates transactionally. Staging, rollback, health-check recovery, downgrade/replay policy, clean install/upgrade/repair/uninstall acceptance, Authenticode signing, stable publication, current CI and independent AI-client acceptance remain open.


### Backend installer failure rollback — 2026-12-17

- The Windows backend installer now snapshots the existing managed backend code directory and Python virtual environment before replacing files or installing dependencies. Snapshots are stored under `%LOCALAPPDATA%\\SF2AiS\\rollback` and the three most recent snapshots are retained after a successful run.
- If a later installer step throws, the catch path restores the prior backend and virtual environment, restores the prior SF2AiS backend/Caddy per-user Run entries, and restarts the restored managed backend when both previous components existed. Rollback failures are reported with the snapshot/log paths; the original failure is still returned.
- The snapshot excludes the separate runtime data/configuration, shares, audit records, logs and release directory. If a legacy .env is present inside the backend code directory, it is included in the snapshot and protected by the rollback-directory ACL. A disposable fixture test using the same Robocopy snapshot/restore flags confirmed restoration of prior code/environment, removal of partial-update files, and preservation of a separate config sentinel.
- PowerShell parser validation and `git diff --check` passed. The installer was not executed against the active runtime.
- Boundary: this is caught-error rollback for the backend installer, not yet a complete transactional unified update. An abrupt power loss/process termination during file replacement is not yet automatically recovered; desktop install rollback, backend staged atomic activation, startup health-check recovery and end-to-end installer lifecycle acceptance remain open.


- Follow-up hardening: the backend installer now calls a new `Start-Backend.ps1 -StopManaged` mode after the snapshot and before replacing files. The mode stops only a process tree whose executable, command line and managed venv relationship match the existing SF2AiS backend checks; unknown port owners are never terminated. After the copy and dependency update, the installer starts and health-checks the new backend. If a later step fails, it restores the saved backend/venv and restarts the prior version.
- Parser validation passed for both PowerShell scripts, and a static ordering check confirmed snapshot → verified stop → file/dependency mutation → restart. The active backend was not stopped during validation.

- Additional rollback safety: the snapshot directory receives explicit current-user, SYSTEM and local Administrators ACLs before any backup files are copied, because the backend snapshot can contain the existing `.env`. First-install failure cleanup removes only newly created backend-code/venv directories and restores startup registry entries; the separate runtime data/config/log directories remain untouched. A disposable `icacls` fixture passed. No production runtime was modified.

- Existing-state detection was tightened before the final package build: a pre-existing backend directory is now recognized even if it lacks main.py, provided it contains a legacy .env or other files. This prevents first-install cleanup from deleting a partial prior configuration. A disposable empty-directory/.env/partial-file fixture passed.

- Rollback now also checks for a partially started new backend and invokes the same verified stop-only controller before restoring/removing files. If the process cannot be stopped safely, it preserves the current files and rollback snapshot rather than deleting files underneath a running service. First-install cleanup follows the same rule. Both PowerShell scripts parse cleanly; this path has not been exercised against the live service.


### Latest Windows x64 validation package — 17 December 2026

- Rebuilt `probe-app/dist/SF2AiS-Desktop-Setup-1.1.7-x64.exe` after the backend rollback, verified stop-only controller, ACL and partial-install preservation changes.
- Size: **146,950,269 bytes**. SHA-256: `0304491b2d96e91d1fda4d65ebb4919f017ca7c11ffe84e95efe4b532b8689f6`.
- Inspected the unpacked package and confirmed it contains the latest backend installer rollback safeguards, `Start-Backend.ps1 -StopManaged`, and the updated unified installer documentation.
- Electron Builder explicitly skipped code signing because no Authenticode certificate is configured. This is an unsigned local validation artifact only; it has not been installed over the working runtime, signed, or published.


### Desktop NSIS rollback integration discovery — 17 December 2026

- Inspected the exact electron-builder 26.18.1 NSIS templates used by this repository. The installer calls `initMultiUser` and then `customInit` from `.onInit`; the install section subsequently runs `uninstallOldVersion`, installs the new application files, and only then invokes `customInstall`.
- This establishes the intended desktop transaction integration points: capture the existing install directory in `customInit` before `uninstallOldVersion`, then perform new-app startup/health verification and commit or restore from `customInstall`. The existing install location is loaded from the prior install registry record before `customInit`; custom `/D` overrides and per-user/per-machine modes still need explicit handling and tests.
- No desktop rollback hook was added in this phase. The current installer still replaces the desktop app without a verified rollback if desktop installation or startup fails. The next implementation must coordinate the desktop snapshot with the backend rollback snapshot rather than treating the two components as independently committed.


## Local Administrator PowerShell option — 18 December 2026

The Windows desktop app exposes a separate **Open Administrator PowerShell** action on the **Sandbox & CLI** page. The action requires a first confirmation in SF2AiS and then the standard Windows UAC consent prompt. It opens an interactive PowerShell window; SF2AiS does not run commands in it. The preload bridge exposes only a zero-argument action, not a command-execution API, and browser/AI-client access is excluded. The Docker sandbox remains the default AI execution boundary. See probe-app/OPERATING_GUIDE.md for operator steps. This feature still requires manual UAC acceptance/cancellation testing on a Windows desktop before release.


### Windows desktop installer rollback implementation — 2026-12-18

The NSIS installer now creates a local desktop rollback transaction before the previous-version uninstaller can remove the old desktop files or startup entries. The helper is embedded in the installer, snapshots the selected install directory with Robocopy, secures the snapshot directory with explicit current-user/SYSTEM/Administrators ACLs, and records the prior HKCU Run values and scheduled-task XML in a persistent journal under `%LOCALAPPDATA%\\SF2AiS\\rollback`.

The transaction actions are:

- `Begin`: recover an unfinished prior journal, validate the target path, capture the desktop tree and startup state, then persist the journal.
- `Rollback`: restore the old desktop tree and startup registrations, or remove the new desktop directory on a failed first install. A missing/corrupt snapshot leaves the journal and current files in place for manual recovery.
- `Commit`: clear the pending journal after backend setup and startup preference reconciliation; retain the three newest desktop snapshots.
- `Cancel`: discard a prepared snapshot when the selected target is changed before installation begins.

The NSIS failure callback and backend-provisioning failure path invoke rollback. A new installer invocation also attempts to recover an interrupted desktop transaction before preparing its own snapshot. Upgrade redirection to a different install folder is rejected when the existing SF2AiS application tree is detected, because moving the install target would otherwise discard the only known-good rollback copy.

Local verification on 2026-12-18: the Windows PowerShell helper passed disposable fixture tests for existing-install restoration, failed first-install cleanup, commit, and interrupted-journal recovery. Three Node regression tests were added for installer hook order and journal safeguards; the full desktop release suite passed 15/15. No live desktop installation was modified.

**Known limitations — not yet a fully atomic unified transaction:** the backend runtime under `%LOCALAPPDATA%\\SF2AiS` remains separately managed by `Scripts/Install-Backend.ps1`; its rollback snapshot is not linked to the desktop journal. A power loss during backend mutation, or a desktop rollback after backend provisioning has already succeeded, may leave desktop/backend versions inconsistent. The helper does not yet restart a backend that the old uninstaller stopped before an early desktop failure. A desktop app launch health check, Caddy process restoration, and full lifecycle/reboot/cancel acceptance remain outstanding. Do not treat this milestone as release approval.
