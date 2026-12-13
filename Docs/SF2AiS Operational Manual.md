# SF2AiS Operational Manual

**A practical guide to installing, configuring, connecting and operating SF2AiS**
**Audience:** Home users, technicians, developers and administrators
**Applies to:** The current SF2AiS server, browser workspace and Windows desktop administration client

> This manual is written for normal operation, not software development. Follow the steps in order. Menu names may vary slightly between releases; if a control is not visible, check that the server and desktop client are running the same release.

---

## 1. What SF2AiS does

SF2AiS is a self-hosted gateway between your computer's project folders and the AI tools or people you choose to trust. It lets you share a specific folder without giving every connected AI access to your whole computer.

SF2AiS has four main parts:

1. **SF2AiS server** – runs on the computer that stores the folders. It checks every request and applies permissions.
2. **Administration workspace** – the browser or desktop interface used by the owner to manage folders, identities, permissions, network settings and activity.
3. **AI/user identity** – a separate account-like identity for each AI application, agent or person. It uses its own token.
4. **Optional Computer Use (CUA)** – lets an approved AI observe the desktop and, if separately authorised, use the mouse and keyboard through a restricted computer-use provider.

### What SF2AiS is not

- It is not a replacement for your normal computer login or antivirus.
- An AI client token is not your administrator password.
- Connecting an AI does not automatically give it access to every folder.
- Remote MCP file access does not automatically include desktop control.
- Starting the server does not automatically publish it to the internet.

## 2. Before you begin

### Recommended equipment and software

For a Windows host, prepare:

- Windows 10 or Windows 11 (or a supported Windows Server installation).
- PowerShell. PowerShell 7 (`pwsh`) is recommended; Windows PowerShell can also be used by the startup script.
- Python 3.12 or later.
- Git, if you are installing from the source repository.
- Node.js/npm only if you intend to build the Electron desktop application yourself.
- A stable internet connection for remote access and updates.
- A folder containing only the files you intend to share.

For remote access, also prepare a domain/DDNS hostname, a correctly configured TLS reverse proxy and router/firewall access. Do not expose the application directly to the internet on port 8000.

### Choose your installation method

Use the official SF2AiS installer/package supplied by the project when one is available. If you are installing from the source repository, use the steps below. Do not download unofficial repackaged binaries.

## 3. Install SF2AiS on Windows from the repository

1. Install Python 3.12+ and Git if they are not already installed.
2. Download or clone the SF2AiS repository from its official project source.
3. Place the repository in a folder that your Windows account can access, for example `C:\SF2AiS`.
4. Open PowerShell.
5. Change to the repository folder. Example:

   ```powershell
   Set-Location 'C:\SF2AiS'
   ```

6. Create a Python virtual environment:

   ```powershell
   python -m venv .venv
   ```

7. Install the server requirements:

   ```powershell
   .\.venv\Scripts\python.exe -m pip install --upgrade pip
   .\.venv\Scripts\python.exe -m pip install -r requirements.txt
   ```

8. Start the server using the supplied startup helper:

   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\Scripts\Startup.ps1
   ```

   If PowerShell 7 is not installed, try `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Scripts\Startup.ps1`.

9. The startup helper starts the API on the local computer at `127.0.0.1:8000` and opens the browser workspace. It also offers the optional desktop probe unless `-NoProbe` is specified.
10. Keep the PowerShell window or managed server process running while you use SF2AiS.

**Alternative start command:**

```powershell
.\.venv\Scripts\python.exe -m uvicorn main:app --host 127.0.0.1 --port 8000 --proxy-headers --forwarded-allow-ips 127.0.0.1
```

Use the startup helper for ordinary operation. The manual command is mainly useful for troubleshooting or foreground development.

## 4. First-time setup wizard

On the first visit, SF2AiS guides you through the initial administrator and network setup.

1. Open `http://127.0.0.1:8000` on the computer running SF2AiS.
2. Choose **Create your dashboard login** if the setup wizard appears.
3. Enter an administrator username of at least three characters.
4. Create a strong password. The wizard requires at least 12 characters, including lowercase, uppercase, a number and a special character.
5. Confirm the password and continue.
6. Select the network option that describes your situation:
   - **Custom domain** – you already own a domain pointed at this computer.
   - **Dynamic DNS** – you use a changing-IP hostname such as DuckDNS or No-IP.
   - **Static IP** – your public IP address does not change.
   - **Current IP/probe** – you want the optional updater to keep your address current.
7. If asked, enter your hostname or IP and the intended HTTPS port. The usual public HTTPS port is `443`.
8. Choose the folder or folders that you want to register. Select project folders only. Do not select an entire drive, your Windows profile, Desktop, Documents root or a folder containing passwords/private keys.
9. Leave optional command execution and network tunnels off unless you understand why a particular trusted client needs them.
10. Finish the wizard and sign in to the administration workspace.

The first-run wizard may create legacy shares for compatibility. For new AI connections, prefer the token-based identity workflow described in section 7. You can create and manage project shares in the workspace.

### Protect the administrator account

- Use a unique password that you do not use on another service.
- Never give the administrator password to an AI client, contractor or other user.
- Do not store passwords or client tokens in a project folder shared with an AI.
- Keep the runtime `data` directory private and out of Git or cloud-synced public folders.

## 5. Start, open and stop SF2AiS

### Open the browser workspace

On the host computer, open:

```text
http://127.0.0.1:8000/workspace
```

Sign in with the administrator account. A protected API returning `401 Unauthorized` when opened without credentials is normal; it does not necessarily mean the server is offline.

### Open the desktop administration application

If the SF2AiS desktop application is installed, open it from the Windows Start menu. Connect it to the server address shown in your setup, normally `http://127.0.0.1:8000` for local administration, and sign in as the administrator.

The desktop app provides local Windows controls in addition to the shared administration workspace. The browser workspace is suitable for managing projects and connected identities.

### Stop SF2AiS safely

- If the server is running in a PowerShell window, press `Ctrl+C` in that window.
- If it was started as a managed process, use the supplied stop/management procedure for that release. Verify the process belongs to SF2AiS before stopping it.
- Close the desktop application normally from its window or system tray.

Do not terminate a process just because it is listening on port 8000. First confirm that it is the SF2AiS process.

## 6. Create a project workspace (share)

A **share** is the specific folder boundary an AI or user is allowed to access.

1. Sign in to the workspace as administrator.
2. Open **Access & Permissions**.
3. Find the **Workspace share** selector and choose an existing share, or use the workspace's share-management controls to add a project folder.
4. When adding a share, enter the full path to the folder on the SF2AiS host. Example: `C:\Projects\WebsiteA`.
5. Give the share a clear name if the interface asks for one.
6. Select the narrowest folder that contains the files required for the task.
7. Save the share.
8. Select it in the **Workspace share** selector and review its capability switches.

### Workspace write switch

The **Workspace write** switch is a master gate for file changes and uploads. It does not, by itself, grant every AI identity write access. The individual client must also receive the corresponding project permission.

For a first connection, prefer read-only access. Enable Workspace write only when the task genuinely requires creating or editing files.

## 7. Register an AI or user identity

Create one identity per AI application, agent, person or integration. Do not reuse one token across unrelated clients.

1. Open **Access & Permissions**.
2. Select the correct **Workspace share**.
3. Find **Register connected user / AI**.
4. Enter a descriptive **Connection name**, for example `ChatGPT - Laptop`, `Hermes - Workshop` or `Technician - Alex`.
5. Select only the capabilities that the identity needs. Leave CLI, IDE, tunnel and Git capabilities off unless required.
6. If the identity needs computer interaction, read section 11 first. Do not enable CUA casually.
7. Select **Create scoped client token**.
8. SF2AiS displays the token once. Copy it immediately into the intended AI application's secure credential store or the operating system's protected credential store.
9. Do not paste the token into a chat, email, issue, source file, URL or screenshot.
10. Return to the workspace. Select the new identity under **Connected identity permissions**.

The server stores a hash of the token, not a recoverable plaintext copy. If you lose it, revoke that identity and issue a new one.

## 8. Grant project file permissions

New client identities start with no project-file access. You must grant access deliberately.

### Understand the permissions

| Permission | What it allows |
|---|---|
| Read | Browse allowed folders and read allowed files. |
| Write | Create, edit and move allowed project files. The server enforces its own path and operation rules. |
| Upload | Send files from the client into an allowed project folder. |
| Download | Retrieve files from an allowed project folder. |
| Deny | Block a selected path and everything below it, even if a parent folder allows access. |

### Set the root permissions

1. Open **Connected identity permissions**.
2. Choose the identity you just created in **Connected user / AI**.
3. For a read-only connection, grant **Read** and leave Write, Upload and Download off unless downloads are needed.
4. For a working development connection, grant only the combination required. If Write or Upload is needed, the share's Workspace write switch must also be enabled.
5. Save the identity's project access.

### Add a path-specific rule

1. In **Specific file / folder override**, select **Choose file / folder**.
2. Browse inside the selected share.
3. Use **Open** to enter a folder, or **Use** to choose the current file/folder.
4. Tick the rights that should apply to that path.
5. Select **Add path permission**.
6. Repeat for any other paths, then select **Save identity project access**.

A more-specific rule can narrow inherited rights. **Deny always wins** and blocks that path and its descendants. Review the final permissions before connecting an AI.

### Important capability warnings

- CLI jobs run in an isolated Docker snapshot. By default, a job can access the selected share; pass a validated `scope_path` to confine a job to one subfolder. CLI scope is not a file-only permission boundary, so use project file permissions when access must be limited to individual files.
- Git operations can affect repository-wide state. Grant Git stage/commit/push only to a trusted client and only when needed.
- IDE access is separate from ordinary file access.
- A network tunnel can expose a local development service. Leave it disabled unless a specific, approved task needs it.

## 9. Connect an AI client

SF2AiS supports two different connection patterns. Choose the one your AI application actually supports.

### A. Remote MCP connection (recommended for remote file access)

Use this when the AI application supports **MCP Streamable HTTP** over HTTPS.

1. Confirm the SF2AiS host is reachable using a trusted HTTPS certificate.
2. Open the AI application's connector or MCP settings.
3. Add a remote MCP server with this endpoint:

   ```text
   https://YOUR_HOSTNAME/mcp
   ```

4. Choose **Streamable HTTP** as the transport if the application asks.
5. Configure bearer-token authentication using the dedicated client token. The expected header is:

   ```text
   Authorization: Bearer YOUR_CLIENT_TOKEN
   ```

6. Save the connection and complete any approval step required by the AI provider.
7. Ask the AI to list the shared project folder, then read a harmless test file.
8. If Write/Upload is permitted, create a disposable test file, read it back and remove it using the normal file-management interface. Do not use a valuable project file as the first test.
9. Check the SF2AiS activity/audit view to confirm the identity and operations were recorded.

The remote MCP service provides scoped workspace file operations. It does **not** currently expose host CLI, Git writes, IDE process control, tunnels or CUA desktop control. A client connected only to `/mcp` cannot assume it can control the desktop.

### B. Direct authenticated SF2AiS API

Use this only when the AI application or agent can make authenticated HTTP requests to the SF2AiS API. The client token is sent in the `X-Sf2AiS-Token` header for the share-scoped API.

Do not put the token in a query string or URL. Use HTTPS for remote requests. The loopback HTTP endpoint is for local host administration and development.

## 10. Configure remote access safely

Remote access is optional. If you only use SF2AiS on the same computer, you do not need public DNS, router forwarding or a public HTTPS endpoint.

For remote access:

1. Choose a hostname you control (custom domain or DDNS).
2. Configure DNS/DDNS so the hostname resolves to the correct public IP.
3. Configure a TLS reverse proxy such as Caddy with a valid trusted certificate.
4. Forward external HTTPS traffic to the reverse proxy's internal listener only after reviewing the router and firewall rules.
5. Configure the reverse proxy to forward requests to the SF2AiS backend at `127.0.0.1:8000`.
6. Keep port `8000` private. Never forward public internet traffic directly to Uvicorn on port 8000.
7. Set the allowed web origins to the actual public HTTPS origin.
8. Test from a separate network, such as a phone with Wi-Fi disabled.
9. Open the public HTTPS OpenAPI page and verify the `/mcp` endpoint is reachable.
10. Connect a dedicated AI identity and perform the remote acceptance checks before relying on the service.

**Do not** change router mappings, firewall rules, DNS records or public exposure unless you own the network and understand the effect. Router discovery does not itself create a port mapping. Do not use public plain HTTP.

## 11. Enable and use Computer Use (CUA)

Computer Use allows an authorised AI client to inspect the host desktop and, if separately approved, perform mouse and keyboard actions. This is more sensitive than file access: the AI may see information displayed on the screen and may interact with open applications.

### 11.1 Understand the three permission layers

CUA requires all of the following:

1. **Provider installed** – the CUA Driver binary must be present on the SF2AiS host.
2. **Share permission** – the selected share must allow Computer use, Observe screen and/or Control input.
3. **Client permission** – the specific AI identity must have Computer use and the matching Observe/Control scopes.

All three layers must allow the requested operation. If any layer denies it, the request is blocked.

### 11.2 Check whether the provider is installed

1. Open the SF2AiS desktop application.
2. Select **Computer Use** from the left navigation.
3. Review **Provider Status**.
4. The provider should report that it is installed/available. Opening this page does not start a control session.
5. If the provider is unavailable, use the optional installation procedure below and then restart the SF2AiS server.

**Windows source-install procedure (optional):**

Open PowerShell in the SF2AiS repository root and run:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Scripts\install-cua-driver.ps1
```

The installer downloads the version pinned by the script, verifies its SHA-256 checksum, installs it under `resources\cua-driver`, creates a private runtime directory and disables driver telemetry. If the checksum check fails, stop; do not bypass it or run an unverified binary. Restart the SF2AiS server after installation so the provider manager can discover the driver. The repository may also contain a development virtual-environment driver; do not mix arbitrary driver versions or replace a working installation without checking the release notes.

### 11.3 Enable CUA for one share

1. Sign in as the SF2AiS administrator.
2. Open **Access & Permissions**.
3. Select the intended **Workspace share**. Confirm the folder path is the one you want the AI to work with.
4. In the share capability switches, enable **Computer use provider**.
5. Enable **Observe screen** if the AI needs to inspect the desktop.
6. Enable **Control input** only if the AI must click, type, scroll or drag.
7. For an initial trial, enable Observe screen first and leave Control input off. Save the share permissions.
8. Revisit the page and confirm the saved switches show the intended state.

Control input depends on Computer use provider being enabled. Observe and Control are separate: enabling observation does not authorise mouse/keyboard control.

### 11.4 Create a dedicated CUA identity

1. Stay on the same selected share in **Access & Permissions**.
2. Under **Register connected user / AI**, enter a name such as `ChatGPT CUA - Office PC`.
3. Tick **Computer use**.
4. Tick **Observe screen** if screen observation is required.
5. Tick **Control input** only if you have deliberately authorised mouse and keyboard actions.
6. Leave CLI, IDE, Git and Network tunnel off unless the client separately needs them.
7. Select **Create scoped client token**.
8. Copy the one-time token into a protected local credential store. Do not paste it into ChatGPT or another public conversation.
9. Confirm the identity appears in the connected identity list and that its permissions match the intended scope.

The client needs its own token. A normal file-only token without CUA permissions cannot use CUA.

### 11.5 Start and operate a CUA session

CUA uses the authenticated SF2AiS computer-use API. The AI client must be able to send HTTP requests to the SF2AiS API and process the returned observation data. A remote MCP connection to `/mcp` by itself is not sufficient for CUA.

Use the same API base address as the SF2AiS server:

- Local host: `http://127.0.0.1:8000`
- Remote host: `https://YOUR_HOSTNAME`

Every request below must include the dedicated identity's `X-Sf2AiS-Token` header. Use HTTPS for remote access.

**Step 1 – Check CUA status**

```http
GET /api/computer-use/status
X-Sf2AiS-Token: YOUR_CLIENT_TOKEN
```

Check that `provider.available` is true. Check `enabled`, `observe_allowed` and `control_allowed`. The API lists the observation/action tools currently exposed to that identity.

**Step 2 – Start a session only when ready**

```http
POST /api/computer-use/sessions
Content-Type: application/json
X-Sf2AiS-Token: YOUR_CLIENT_TOKEN

{"confirm":"START","allow_control":false}
```

For observation-only work, keep `allow_control` set to `false`. To request input control, set it to `true` only if both the share and client have Control input permission and the administrator has approved that task.

The response contains a `session_id`. Sessions expire automatically (the current server returns a 30-minute maximum lifetime).

**Step 3 – Observe before acting**

```http
POST /api/computer-use/sessions/SESSION_ID/observe
Content-Type: application/json
X-Sf2AiS-Token: YOUR_CLIENT_TOKEN

{"tool":"get_desktop_state","arguments":{}}
```

Other permitted observation tools include `list_apps`, `list_windows`, `get_window_state`, `get_screen_size` and `verify_state`. Use the returned information to understand what is on screen before requesting any action.

**Step 4 – Perform one small approved action at a time**

Only when the session was started with `allow_control:true` and the status confirms control permission, the client may call:

```http
POST /api/computer-use/sessions/SESSION_ID/action
Content-Type: application/json
X-Sf2AiS-Token: YOUR_CLIENT_TOKEN

{"tool":"click","arguments":{"x":500,"y":300}}
```

Other permitted input actions include `double_click`, `right_click`, `type_text`, `press_key`, `hotkey`, `scroll`, `drag` and `move_cursor`. Tool argument formats depend on the action and should be checked against the current provider/tool schema. Text input is limited to 1,000 characters per action.

Use this safe operating rhythm:

1. Observe the screen.
2. Identify the intended window and control.
3. Explain or confirm the next consequential action with the computer owner where appropriate.
4. Perform one action.
5. Observe again and verify the result.
6. Stop if the screen differs from what was expected.

Do not use CUA to bypass login, security prompts, consent dialogs, access controls or another person's privacy. Do not leave an unattended control session running.

**Step 5 – End the session**

```http
DELETE /api/computer-use/sessions/SESSION_ID
X-Sf2AiS-Token: YOUR_CLIENT_TOKEN
```

End the session as soon as the task is complete. The server also records session start, observation, action and end events in its audit trail.

### 11.6 Disable CUA

1. Open **Access & Permissions**.
2. Select the relevant share.
3. Turn off **Control input** first if you want to stop mouse/keyboard use but keep observation.
4. Turn off **Observe screen** if observation is no longer required.
5. Turn off **Computer use provider** to disable CUA completely for that share. This closes its active sessions.
6. If the client is no longer trusted, revoke its identity as described in section 13.

## 12. Monitor activity and troubleshoot

### AI Realtime Monitor

1. Open **AI Realtime Monitor**.
2. Select **Refresh now** if you need an immediate update.
3. Review connected identities, capability information, last activity and recent events.
4. Use **Activity & Logs** for the audit history.

The monitor displays session metadata and activity. It does not grant permissions or start a CUA session.

### Common problems

| What you see | What to check |
|---|---|
| Browser says it cannot connect | Confirm the server is running and that `127.0.0.1:8000` is the correct local address. |
| HTTP 401 | The route requires authentication. Sign in or check that the client token is valid and sent in the correct header. |
| HTTP 403 | The share or client does not have the required permission. Check both layers and the correct selected share. |
| HTTP 404 for a file | Check the share root, relative path and whether the file exists. |
| Remote HTTPS does not open | Check DNS/DDNS, TLS certificate, router forwarding, reverse proxy and allowed origins. Keep port 8000 private. |
| AI can list files but cannot edit | Check Workspace write and the client's Write permission. Also check Upload separately for uploads. |
| CUA provider unavailable | Confirm the driver binary is installed, restart the server and check the Computer Use page. |
| CUA status says observe is false | Check share-level Computer use and Observe screen, plus the client's Computer use and Observe screen scopes. |
| CUA status says control is false | Check share-level Control input and the client's Control input scope. Start the session with `allow_control:true` only after approval. |
| CUA session start fails | Confirm provider availability, observation permission, exact `START` confirmation and valid client token. |
| CUA action is forbidden | The session may be observation-only, the client may lack Control input, or the share may have disabled it. Do not try to bypass the denial. |
| Port 8000 is already in use | Identify the process before taking action. Do not terminate an unrelated service. |

## 13. Revoke a client or rotate a token

Revoke a client immediately if a device is lost, a token may have been exposed, a contractor no longer needs access or an AI integration is no longer trusted.

1. Sign in as administrator.
2. Open **Access & Permissions** and select the correct share.
3. Find the identity under the connected clients/identities list.
4. Select **Revoke** and confirm.
5. The server invalidates that identity's token and closes its associated sessions, including CUA sessions.
6. If the same AI needs access later, create a new identity and token with the minimum required permissions.
7. Remove the old token from the AI application's secure credential store.

Do not try to recover or reuse an exposed token.

## 14. Back up and restore

Back up these items securely:

- The SF2AiS runtime configuration under `data` (contains security-sensitive configuration and token hashes).
- Audit records under `data`.
- Your actual project folders, using your normal backup process.
- TLS certificates and reverse-proxy configuration if SF2AiS does not manage them.
- Any required local CUA driver installation/package and its version information.

Store backups encrypted and restrict access to administrators. Never commit runtime configuration, credentials, tokens, private keys, audit data or private project files to a public repository.

For restore to a replacement computer:

1. Install the same or a compatible SF2AiS release.
2. Restore the protected configuration and audit data to the correct private runtime location.
3. Restore project folders to their intended paths.
4. Confirm the share paths and permissions still point to the correct folders.
5. Verify local login and local workspace access.
6. Recheck TLS, DNS, reverse-proxy and firewall configuration before enabling remote access.
7. Verify each AI identity and revoke/reissue any token whose security is uncertain.
8. Test backups and restores periodically; a backup that has never been restored is not a proven recovery plan.

## 15. Security rules every operator must follow

1. Keep the administrator password private.
2. Issue a separate token to every AI client and user.
3. Grant the smallest folder scope and permissions needed.
4. Start with read-only access; enable writes only when needed.
5. Keep CLI, IDE, Git, tunnels and CUA disabled unless there is a specific approved reason.
6. Never expose port 8000 directly to the public internet.
7. Use trusted HTTPS for remote access.
8. Never put tokens in URLs, source code, screenshots, public chat or Git.
9. Revoke identities immediately when no longer trusted or required.
10. Review audit activity and test backups.
11. For CUA, observe before acting, use one action at a time and end the session when finished.
12. Never bypass a permission denial by editing runtime configuration or weakening the security policy.

## 16. Quick start checklist

Use this checklist when setting up a new computer or a new project:

- [ ] Install SF2AiS and its server requirements.
- [ ] Start the server and complete the administrator setup wizard.
- [ ] Sign in to `/workspace`.
- [ ] Create or select a narrowly scoped project share.
- [ ] Create one dedicated identity for the AI/user.
- [ ] Store the one-time token securely.
- [ ] Grant only the required project-file permissions.
- [ ] Connect using remote MCP over trusted HTTPS, or the supported authenticated API.
- [ ] Test read access with a harmless file.
- [ ] Test write/upload only if those permissions are required.
- [ ] Confirm activity appears in the monitor/audit view.
- [ ] Configure and test remote access only if needed.
- [ ] For CUA, install/check the provider, enable share and client scopes separately, start an explicitly confirmed session and end it when finished.
- [ ] Record who owns the share and who is authorised to revoke access.

---

## 17. Further help

The repository contains more technical reference material:

- `README.md` – project overview and supported connection methods.
- `Docs/STARTUP_GUIDE.md` – server startup, shutdown and deployment notes.
- `Docs/OPERATIONS_GUIDE.md` – detailed permissions, monitoring, backup and recovery.
- `Docs/CONNECTION_GUIDE.md` – authentication and connection details.
- `Docs/REMOTE_MCP_ACCEPTANCE.md` – external remote MCP acceptance checks.
- `Docs/SECURITY.md` and `Docs/Security Architecture.md` – security controls and boundaries.
- `integrations/remote-mcp/README.md` – remote MCP identity provisioning.
- `probe-app/OPERATING_GUIDE.md` – desktop application operating instructions.

**Remember:** SF2AiS gives each connection only the access you deliberately grant. If a feature is not required for the task, leave it disabled.


## Connect a local ChatGPT Desktop / Codex client

SF2AiS provides a local STDIO MCP bridge for desktop clients. It is designed for local execution and does not expose the CUA driver as a network listener.

### Provision the dedicated workspace identity

Run this command in PowerShell on the SF2AiS host (replace the example folder with the approved workspace root):

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\SF2AIS\integrations\chatgpt-sf2ais\provision-chatgpt-client.ps1" -Folder "C:\YourWorkspace" -ProfileId "workspace-chatgpt" -BaseUrl "http://127.0.0.1:8000"
```

The script asks for the explicit provisioning phrase, a separate desktop-control approval phrase, and the SF2AiS administrator credentials. Enter the password only at the secure PowerShell prompt; never paste it into a chat, command-line argument, configuration file, or Git repository. The client token is stored using Windows DPAPI under the current Windows user's local application data. The server stores only its token hash.

The share API and CLI staging layer filter protected directories and files, including `.AI`, `.env` files, private keys, credential stores, Git metadata, and the shared datastore. Review the protected-path policy before granting a new workspace root. Computer-use control is broader: it controls the approved desktop session and must be granted only when required.

### Configure the local MCP client

The local MCP server is `C:\SF2AIS\integrations\chatgpt-sf2ais\server.mjs`. The user's Codex configuration is `%USERPROFILE%\.codex\config.toml`; ChatGPT Desktop and Codex clients that share this configuration can use the same local STDIO server. The configuration entry must point to the runtime path, set `SF2AIS_BASE_URL` to `http://127.0.0.1:8000` and `SF2AIS_PROFILE_ID` to the same profile ID used during provisioning (for example, `workspace-chatgpt`), and remain disabled until that DPAPI token profile has been provisioned. Then enable the `sf2ais` server and restart the desktop client. Use `/mcp` to inspect the connected tools.

Hosted ChatGPT in a browser does not read the local Codex configuration and cannot directly connect to a localhost MCP server. It requires a supported remote HTTPS MCP connection or Secure MCP Tunnel, subject to the account's available features and policies.

### CLI prerequisites

CLI jobs run in an isolated Docker snapshot of the approved workspace, with protected paths omitted. The runner deliberately fails closed when Docker Engine is unavailable; it never falls back to unrestricted host PowerShell. Start Docker Desktop and confirm Docker Engine is ready, then build the sandbox image from the runtime installation:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\SF2AIS\Scripts\build-sandbox.ps1"
```

After the image is built, verify `sandbox_status` reports `available: true` before enabling CLI use. Each CLI job requires an explicit run confirmation; successful changes are synchronised back from the filtered snapshot.

### Computer-use permissions

Computer-use observation is separate from mouse/keyboard control. Start an owner-scoped session for observation first. Grant control only when needed; every action requires a separate confirmation. End the session when finished. The CUA provider runs privately over local STDIO and does not open a network listener.
