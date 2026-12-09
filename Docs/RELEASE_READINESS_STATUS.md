# SF2AiS Release Readiness Status

_Updated: 2026-11-13_

## Current implementation

- Electron desktop package version: 1.1.3.
- FastAPI backend and shared desktop/web renderer are in the repository.
- Project shares created by the desktop app use per-client token authentication; legacy Basic-auth shares remain supported for compatibility.
- Each connected AI/user identity has its own revocable token and starts with no project-file access.
- Read, Write, Upload, Download and Deny are separately configurable at project root and through relative file/folder overrides.
- Server-side checks protect workspace and IDE file operations, browser workspace operations, uploads and downloads.
- CLI requires unrestricted root permissions and no path overrides; repository-wide Git operations are blocked when path-specific rules exist.
- The legacy administrator-managed connection/session API is separate from per-project client-token issuance. Passkeys, biometric approval, TOTP authenticator apps, recovery codes and trusted-device auto-accept are not integrated.
- Startup and operations documentation has been updated to describe the current behavior and known limitations.

## Verification completed

- Full backend test suite: **108 passed, 2 warnings, 11 subtests passed**.
- Python compile check: main.py, project_access.py, workspace.py and computer_use_manager.py passed.
- JavaScript syntax checks: probe-app/main.js, probe-app/preload.js and probe-app/renderer/app.js passed.
- Electron packaging: npm run build:dir and npm run build:win completed successfully with electron-builder 24.13.3 / Electron 31.7.7, product version 1.1.3. Windows x64 and ARM64 unpacked builds, NSIS installers and portable executables were generated.
- The current packaged Electron app launched successfully from the isolated test profile and rendered the current interface.
- Fresh desktop and server interface screenshots were captured under Docs/Images and referenced near the top of README.md.
- Older generated installers and unpacked builds were removed from probe-app/dist before the current rebuild. Only 1.1.3 Windows installers and portable executables remain there. The installed Windows application was not touched.

## Warnings

- pytest reports an unknown asyncio_default_fixture_loop_scope configuration option in the currently selected Python environment.
- Starlette reports that its TestClient integration with httpx is deprecated and recommends httpx2.

## Remaining release gates

1. Complete a manual visual and functional acceptance review of project creation, per-identity root permissions, path overrides, Deny inheritance, save/reload and revocation.
2. Complete external HTTPS testing from a genuinely separate network; local loopback checks do not prove public reachability.
3. Repeat the live CLI sandbox smoke test after any final backend changes. Docker Engine 29.9.2 and the sf2ais-workbench:latest linux/amd64 image are currently available; prior live sandbox acceptance is recorded in the acceptance report.
4. Complete a production security review of configuration, token lifecycle, reverse proxy/TLS, sandbox isolation, backups and audit retention.
5. Review the final Git staging area for secrets, local data, virtual environments, generated installers and accidental backup files before commit.

## Repository presentation

- README.md places the project banner and two interface screenshots before the main description and documentation.
- GitHub repository social-preview artwork is a separate repository setting and is not changed by README content alone.

## Release assessment

**Not yet declared production-ready.** Automated tests, source syntax checks, Windows packaging and an isolated packaged-app launch pass. Manual acceptance, live sandbox validation, external-network validation and the remaining security review are still required before a production release.

No commit or push is recorded in this status document until the final Git operations are verified.


## ChatGPT Desktop local MCP bridge — 2026-11-25

- Added `integrations/chatgpt-sf2ais/`, a local stdio MCP client for the loopback SF2AiS REST API. It replaces the Desktop Commander process dependency for its own tool surface.
- Local tools cover project-scoped file read/write/search/move, Git review and explicitly confirmed Git writes, bounded transfers, Docker-sandboxed CLI jobs and read-only capability status. There is no delete tool, host shell, arbitrary host process control or CUA control.
- Dedicated per-client token storage uses Windows DPAPI. Loopback is the default and remote endpoints are rejected unless explicit HTTPS opt-in is configured.
- MCP bridge validation: syntax/manifests/PowerShell parsing passed; smoke tests 3/3 passed. SF2AiS backend suite passed 108 tests with one deprecation warning and 11 subtests.
- The package has been copied to `%USERPROFILE%\\.agents\\plugins\\sf2ais-local-tools` and added first in the personal local marketplace manifest supported by ChatGPT Desktop and Codex. The legacy Desktop Commander-backed plugin is retained as a fallback; no files were deleted.
- **Not yet end-to-end operational:** the current test share has no client identity and project capabilities are disabled. A dedicated Robotics Studio share and per-client token must be created in the SF2AiS admin interface; the one-time token must then be stored with `store-token.ps1 -ProfileId robotics-studio`. The local plugin must be installed/accepted from the personal `~/.agents/plugins/marketplace.json` source in ChatGPT Desktop (or Codex). Local MCP plugins do not provide tools to ChatGPT web/mobile, and no tunnel/public listener was enabled.

**Assessment:** Bridge implementation is locally smoke-tested and staged, but remains pending owner-scoped token provisioning and ChatGPT Desktop acceptance. SF2AiS remains NOT PRODUCTION READY.


### 2026-11-25 provisioning and least-privilege follow-up

- Added `provision-chatgpt-client.ps1`, syntax-checked only. It is restricted to `C:\\CreoDevo\\CreoDevo-Personality-Robotics-Studio` and `127.0.0.1:8000`, prompts for administrator credentials locally, creates a per-client token and stores it with DPAPI. It does not enable any tunnel or computer-use capability.
- The provisioning helper intentionally leaves Git stage/commit/push disabled pending explicit owner approval. The MCP server now filters its advertised tools against the authenticated share's read/write/CLI and Git permissions and rejects direct calls to tools outside those scopes.
- The MCP smoke suite now passes **4/4**; the latest package has been synchronized to the local `.agents/plugins` directory and is first in the personal local marketplace manifest supported by ChatGPT Desktop and Codex. The plugin is not yet installed/accepted in the ChatGPT Desktop UI. The legacy Desktop Commander-backed plugin remains preserved as rollback.
- No real client token has been issued, and the ChatGPT Desktop UI has not installed/accepted the plugin. The integration is staged, not yet operational. ChatGPT web/mobile cannot invoke the local stdio process; no public tunnel was created.


### Live API contract revalidation — 2026-11-25
- SF2AiS local API: `/openapi.json` 200 (121 paths), `/api/capabilities/system` 200; protected workspace and desktop-state endpoints return 401 without a client token.
- The staged MCP bridge's workspace, CLI job, IDE and capability routes match the live OpenAPI/source. Provisioning payloads match the current backend contract; Git write, tunnel and computer-use scopes remain disabled.
- No admin credential was entered and no token was provisioned. The plugin is staged, not yet authenticated or accepted by the local Codex/ChatGPT Desktop client.


### OpenAI local-plugin installation check — 2026-11-25
- The personal marketplace source at `%USERPROFILE%\.agents\plugins\marketplace.json` is supported by ChatGPT Desktop and Codex. The package's root `mcp.json` uses stdio transport with `${PLUGIN_ROOT}` and `cwd`.
- No `sf2ais-local-tools` installation cache entry exists yet. The package is staged only. After the owner runs the local credential provisioning helper, restart ChatGPT Desktop, open Plugins Directory, choose **CreoDevo Local Tools**, and install **SF2AiS Local Tools**. Local MCP tools are unavailable in ChatGPT web/mobile.


### Replacement scope boundary
- SF2AiS Local Tools replaces project-scoped repository/file/search and sandboxed CLI workflows only. It is not full Desktop Commander parity: arbitrary host PowerShell, host process control, GUI automation, file deletion, Git write operations and physical-device control remain intentionally unavailable. Retain Desktop Commander for authorized host-level tasks until any additional scopes are separately designed and reviewed.
