# SF2AiS Windows Setup Guide

This guide is for people installing SF2AiS on Windows 10 or Windows 11. The goal is to install and operate the workspace through the graphical installer and desktop application; routine setup should not require opening PowerShell or Command Prompt.

## What the installer sets up

The combined Windows installer:

1. Installs or upgrades the SF2AiS desktop application.
2. Installs the backend and browser workspace files alongside the desktop release.
3. Uses an existing Python 3.12+ installation or installs the official Python 3.12 runtime per-user.
4. Creates a private Python virtual environment and installs the pinned backend dependencies.
5. Creates the local runtime folders and restricts access to the signed-in Windows user, SYSTEM and local administrators.
6. Registers and starts a per-user Windows startup entry for the backend, then checks that the local API is healthy.
7. Migrates supported legacy SF2AiS configuration and audit history when found, leaving the original files in place.
8. Detects Docker Desktop and, when its engine is running, attempts to build the isolated command-execution workbench image.

The installer does not silently install Docker Desktop, enable computer control, open firewall ports, configure router forwarding, create a public tunnel or expose the backend directly to the internet.

## Install

1. Download the current SF2AiS-Desktop-Setup Windows installer from the project's GitHub Releases page when a release is published.
2. Close any running SF2AiS desktop windows if the installer asks you to.
3. Run the installer. Choose the installation folder if you do not want the suggested per-user location.
4. Leave the installer open while it prepares the backend. The first installation may take longer while Python and backend dependencies are installed.
5. When setup completes, open SF2AiS Secure AI Workspace from the desktop or Start menu. The local backend is available at http://127.0.0.1:8000.

The installer uses a per-user setup and normally does not need administrator elevation. Windows may show its normal application trust warning until the release is signed with a trusted code-signing certificate.

## First-time workspace setup

1. In the desktop app, connect to the local server at http://127.0.0.1:8000.
2. If this is a new installation, complete the administrator setup in the browser workspace.
3. Register the project folder or folders you intend to share.
4. Create a separate client identity for each AI application, agent or person that needs access.
5. Grant only the required permissions to each identity. Keep CLI, Git, IDE and computer-use capabilities disabled unless they are needed.
6. Configure a compatible AI client using the connection guide for that integration.

The desktop administrator account and AI client identities are separate. Do not give an AI client the desktop administrator password.

## Optional capabilities

### Isolated CLI

Install and start Docker Desktop if isolated command execution is required. Once Docker Engine is running, re-run the SF2AiS installer or use the desktop app's integration guidance to prepare the workbench image. CLI remains unavailable until Docker is healthy and the image is present.

### Computer use

Computer use requires a compatible CUA provider/driver and explicit permissions for the client identity. The installer can package supported driver resources, but it does not grant an AI identity permission to control the desktop automatically. Review each observation or control approval in the desktop app.

### Remote access

Remote access is optional. It requires a deliberately configured HTTPS reverse proxy and DNS/network setup. Do not forward the backend's port 8000 directly to the internet. The default backend listener is loopback-only.

## Upgrade and data preservation

Install a newer setup package over the existing SF2AiS installation. The desktop application is upgraded in place when the same installation location is selected. Backend application files are refreshed while runtime configuration, shares, identity credentials and audit history remain in the separate runtime data folder.

Supported legacy installations can migrate C:\SF2AIS\data\config.json and audit.jsonl into the managed runtime data folder. The installer copies these files; it does not delete or alter the original copies.

## Where SF2AiS stores files

| Location | Contents |
|---|---|
| %LOCALAPPDATA%\SF2AiS\server | Installed backend, browser assets and integrations |
| %LOCALAPPDATA%\SF2AiS\venv | Private Python environment and backend packages |
| %LOCALAPPDATA%\SF2AiS\data | Runtime configuration, shares, client identities and audit history |
| %LOCALAPPDATA%\SF2AiS\logs | Installer and backend logs |
| %USERPROFILE%\.sf2ais-probe | Desktop client settings and encrypted local administrator credential |

The runtime data folder is intentionally separate from the application files.

## Troubleshooting

- Desktop app opens but the backend is unavailable: restart Windows once, then reopen the desktop app. The SF2AiS Backend startup entry starts the local service at sign-in.
- Setup reports a dependency error: review %LOCALAPPDATA%\SF2AiS\logs\installer.log and backend-error.log.
- Docker is unavailable: the browser workspace and ordinary file-sharing features can still operate. Install and start Docker Desktop to enable isolated CLI.
- The local API cannot start: confirm another application is not already using port 8000. SF2AiS will not terminate an unrelated process.
- Remote access stops working: verify the reverse proxy and DNS configuration separately. A healthy local backend does not prove that the external HTTPS route is available.

## Uninstall

Uninstall the desktop application from Windows Installed apps. The uninstaller removes the per-user SF2AiS backend and Caddy startup entries and stops the managed backend and Caddy processes. It preserves runtime configuration, shares, credentials, audit history and logs. This is deliberate so an uninstall or reinstall does not silently destroy user data.

If you want to permanently remove your SF2AiS data as well, first export anything you need, then remove %LOCALAPPDATA%\SF2AiS and %USERPROFILE%\.sf2ais-probe using File Explorer.