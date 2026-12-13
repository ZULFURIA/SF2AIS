<p align="center">
  <img src="Docs/Images/sf2ais-banner.png" alt="SF2AiS Secure AI Workspace" width="100%">
</p>

<h1 align="center">SF2AiS Secure AI Workspace</h1>
<p align="center">A self-hosted, permission-scoped workspace for people, AI agents and development tools.</p>

<p align="center">
  <img src="Docs/Images/desktop-interface.png" alt="SF2AiS desktop interface" width="49%">
  <img src="Docs/Images/server-interface.png" alt="SF2AiS server interface" width="49%">
</p>

SF2AiS is a self-hosted workspace gateway. It lets an owner expose selected project folders to individually authenticated people and AI clients without handing out a shared machine login or unrestricted access to the computer. The server enforces identity-specific permissions at the API boundary and records security-relevant activity.

The product combines a Python/FastAPI backend, a browser workspace, an Electron desktop administration client, and optional MCP, IDE, Git, isolated CLI and computer-use integrations. It is designed to work with different AI providers rather than requiring one paid model or vendor.

## What SF2AiS does

- **Share selected project folders:** register a folder as a workspace boundary instead of exposing an entire drive or user profile.
- **Give every connection its own identity:** issue a separate revocable client token to each AI agent, application or person.
- **Set granular permissions:** control Read, Write, Upload, Download and Deny at the project root and at individual files or folders.
- **Use path-specific overrides:** grant or deny access to narrower paths. More-specific rules inherit unspecified permissions; an explicit Deny takes precedence.
- **Handle access requests safely:** an AI client can request additional path-scoped permissions when blocked. Requests remain pending until an owner approves or denies them; a client cannot approve its own request.
- **Keep capabilities separate:** file access does not automatically grant CLI, Git, IDE, network, tunnel or computer-use access.
- **Review activity:** inspect identity, share, operation and path metadata without writing client tokens or file contents to the audit log.
- **Use a desktop control client:** manage shares, identities, permissions, network settings, live AI sessions, activity and appearance from the Electron application.
- **Connect through MCP:** use the local stdio bridge with compatible desktop MCP hosts, or the remote Streamable HTTP MCP endpoint with compatible HTTPS clients.
- **Use optional developer tools:** Docker-isolated command execution, Git workflows, IDE integration and computer-use actions are separately permission-gated.

## Architecture

| Component | Purpose |
|---|---|
| **SF2AiS backend** | Python 3.12+ and FastAPI service. Owns authentication, workspace boundaries, access decisions, API routes, audit events and integrations. |
| **Browser workspace** | Web interface served by the backend for workspace access and administration. |
| **Desktop application** | Electron client for server administration, identity and permission management, network configuration, monitoring, activity and the local IP probe. |
| **Local MCP bridge** | Optional stdio MCP server for compatible local AI applications. It authenticates to SF2AiS and exposes only the tools allowed by the connected identity. |
| **Remote MCP endpoint** | Optional HTTPS Streamable HTTP endpoint at `/mcp`. Its remote tool surface is deliberately narrower than the local bridge. |
| **Optional integrations** | Docker sandbox, VS Code extension, Git workflow, CUA provider/driver, DDNS and HTTPS reverse proxy. |

The backend is the authority for access decisions. The desktop UI and AI clients do not get to grant themselves permissions.

## Identity and permission model

A typical setup works like this:

1. The owner registers a project folder as a workspace share.
2. The owner creates an identity for each AI client, agent or user that needs access.
3. SF2AiS issues a unique token for that identity. The token is shown once and can be revoked.
4. The owner selects the identity in **Access & Permissions** and grants only the required project-level permissions.
5. The owner can add more-specific file or folder rules. Unspecified rights inherit from the parent; explicit Deny rules override inherited grants.
6. The client sends its token with each request. SF2AiS authenticates the identity, resolves the path and checks the requested operation before accessing the file.

| Permission | Allows |
|---|---|
| **Read** | Browse permitted folders and read permitted files. |
| **Write** | Create, edit and move permitted project files. AI client identities cannot delete paths. |
| **Upload** | Upload files into permitted project paths. |
| **Download** | Download permitted project files. |
| **Deny** | Block access at a path and all descendants, overriding inherited grants. |

The project-level **Workspace write** switch is an additional owner-controlled gate for writes and uploads. Identity-level Write or Upload grants cannot bypass it.

### Important security boundaries

- New shares created through the desktop workflow use per-identity tokens. Existing legacy shares may still use their older HTTP Basic credentials.
- The desktop administrator credential is separate from AI client tokens and is stored using the operating system's secure credential storage.
- AI identities cannot delete project paths through the file API.
- CLI execution is not equivalent to file access. It is available only when the identity has unrestricted root Read, Write, Upload and Download permissions and no path overrides, so a sandbox command cannot bypass narrower file rules.
- Git operations are repository-wide and are disabled for identities with path-specific overrides. Git writes remain subject to explicit confirmation.
- IDE and computer-use permissions are independent capability gates. Computer-use sessions must be explicitly approved; the optional CUA provider/driver must be installed and available.
- AI permission requests are requests only. They do not change policy until an owner approves them.
- Protected paths and runtime secrets are excluded from workspace exposure and must not be committed or shared.

## AI and developer integrations

### MCP connectivity

SF2AiS has two distinct MCP connection patterns:

**Local stdio bridge**

- Runs locally and authenticates using a provisioned SF2AiS client identity.
- Intended for compatible desktop AI applications and coding agents that can launch local stdio MCP servers.
- Exposes the tools enabled for that identity, including the applicable project, file, CLI, Git, IDE and computer-use operations.
- Host-application support varies by product, app mode and account entitlement. Do not assume that a local MCP configuration automatically appears in every ChatGPT Chat, Work or Codex surface.

**Remote Streamable HTTP MCP**

- Endpoint: `https://YOUR_HOSTNAME/mcp`
- Authentication: `Authorization: Bearer <client-token>`
- Transport: MCP Streamable HTTP over HTTPS.
- Intended for AI clients that support remote HTTPS MCP connections.
- The remote tool surface is intentionally limited to project status, directory listing, search, file read/write, directory creation, file move, upload and download. It does not expose host CLI, Git writes, IDE process access, tunnels or computer-use control.

Remote access requires an operator-configured HTTPS reverse proxy and DNS/network setup. SF2AiS does not make a new installation publicly accessible merely because the backend starts. Keep the FastAPI listener on loopback behind a reviewed TLS reverse proxy; do not expose port 8000 directly to the internet.

### Isolated CLI

The CLI integration runs commands inside a Docker workbench snapshot rather than falling back to a host shell. The selected project subtree is staged into the isolated environment, protected paths are filtered, and permitted changes are written back only to the selected scope. Docker Desktop/Engine and the SF2AiS workbench image are required. CLI remains unavailable when the identity's file permissions are too narrow to safely support repository-wide command execution.

### Git, IDE and computer use

- Git operations are exposed through authenticated workflows and operate on a validated repository inside the selected share. Stage, commit and push actions retain confirmation gates.
- The VS Code integration uses the SF2AiS workspace API; it does not implicitly grant a host shell, debugger or task runner.
- Computer use is an optional provider integration. Observation and control are separate capabilities, and individual sessions/actions require the configured approval policy.

### Network and remote access

The backend includes network diagnostics and optional DDNS, router-discovery, mapping and Cloudflare tunnel integrations. These are administrative features, not automatic public exposure. Router mappings, firewall changes, DNS changes and remote tunnels must be deliberately configured and approved by the operator. A Caddy example is included for HTTPS reverse-proxy deployments.

## Installation and first run

### Windows

The repository includes a combined NSIS installer build for the Electron desktop client, Python backend, browser workspace and supporting integrations. The guided setup provisions a Python 3.12+ environment, installs the pinned backend dependencies, registers a per-user backend startup entry, migrates supported legacy configuration and audit data without overwriting it, and builds the isolated Docker workbench when Docker Desktop is already available. Runtime configuration and audit data are kept outside the application installation folder so application upgrades do not replace them.

Docker Desktop and computer-use drivers are optional capabilities. A fresh installation does not expose the backend to the public internet or change router/firewall settings. The installer build must pass its release acceptance checks before a downloadable release binary is published. See the [Windows Setup Guide](Docs/WINDOWS_SETUP.md) for the end-user installation and upgrade process.

### Developer setup (Windows)

Requirements:
- Windows 10/11.
- Python 3.12 or newer.
- Node.js/npm only when building or running the Electron desktop client.
- Docker Desktop/Engine for isolated CLI execution.
- The optional CUA driver/provider for computer-use functionality.

From the repository root:

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
python -m pip install -r requirements.txt
Copy-Item .env.example .env
```

Review `.env` and configure only the optional integrations you intend to use. Do not commit `.env`, runtime configuration, database files, tokens, certificates or private keys.

Start the backend:

```powershell
python -m uvicorn main:app --host 127.0.0.1 --port 8000 --proxy-headers --forwarded-allow-ips 127.0.0.1
```

Open `http://127.0.0.1:8000/workspace` and complete the administrator setup/sign-in flow. Keep the backend bound to loopback unless a reviewed TLS reverse proxy is configured.

### Build the desktop client

```powershell
Set-Location .\probe-app
npm ci
npm run build:dir
```

The unpacked Windows test build is written to `probe-app\dist\win-unpacked\`. Use the `build:win` script to produce the Windows installer. Do not commit generated build folders or installers.

### Linux and macOS

The backend can be run on Linux/macOS with Python 3.12+:

```bash
python3 -m venv .venv
. .venv/bin/activate
python -m pip install --upgrade pip
python -m pip install -r requirements.txt
python -m uvicorn main:app --host 127.0.0.1 --port 8000 --proxy-headers --forwarded-allow-ips 127.0.0.1
```

Use the platform's service manager for persistent operation. Desktop packaging and optional integrations have separate platform requirements; check the documentation before assuming Windows-only functionality is available.

## Verification and current acceptance status

The repository includes Python regression tests, integration tests, Electron syntax/build checks and CI workflows. The latest full local regression run for the current development work completed with **133 passed, 1 warning and 11 subtests passed**. Local acceptance has also exercised authenticated MCP initialization/tool discovery, scoped Docker CLI, nested-repository Git status and CUA desktop observation/control.

These results do not mean every third-party AI host has been certified. The actual ChatGPT desktop tool-picker handoff and independent external AI-client acceptance remain separate release checks. Host-app support, account-tier restrictions and remote connector availability are controlled by the respective AI provider.

Run the main checks from the repository root:

```powershell
python -m pip install -r requirements-dev.txt
python -m py_compile main.py project_access.py sandbox_runner.py git_workflow.py
python -m pytest tests -q
node --check probe-app\renderer\app.js
node --check integrations\chatgpt-sf2ais\server.mjs
```

For a release build, also run the Electron dependency audit, SBOM generation, Windows installer build and the applicable end-to-end acceptance procedures.

## Documentation

- [Startup and Shutdown Guide](Docs/STARTUP_GUIDE.md)
- [Windows Setup Guide](Docs/WINDOWS_SETUP.md)
- [Operations Guide](Docs/OPERATIONS_GUIDE.md)
- [Security](Docs/SECURITY.md)
- [Security Architecture](Docs/Security%20Architecture.md)
- [Architecture](Docs/Architecture.md)
- [Connection Guide](Docs/CONNECTION_GUIDE.md)
- [HTTP API Reference](Docs/HTTP%20API%20Reference.md)
- [Remote MCP Acceptance](Docs/REMOTE_MCP_ACCEPTANCE.md)
- [Operational Manual](Docs/SF2AiS%20Operational%20Manual.md)
- [Desktop Operating Guide](probe-app/OPERATING_GUIDE.md)

## License

SF2AiS is source-available under a proprietary personal/noncommercial and commercial licensing model; it is **not OSI-approved open source**. Free personal and noncommercial development use is permitted. Commercial use requires an effective commercial license. See [the license](LICENSE.md), [full terms](Docs/LICENSE.md) and [commercial licensing policy](Docs/COMMERCIAL_LICENSING.md).

---

SF2AiS is built to give people and AI tools useful access without giving them more authority than the owner intends.
