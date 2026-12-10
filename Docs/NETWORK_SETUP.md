# SF2AiS Network and HTTPS Setup

This guide is deployment-neutral. Each operator supplies their own DNS name,
LAN address, router settings and credentials. Never commit a host-specific
Caddyfile, runtime config, token or router detail.

## Dynamic DNS

DuckDNS is optional. Create a DuckDNS subdomain in your own account, then run
the setup script from the repository root:

```powershell
.\Scripts\configure-duckdns.ps1 -Domain your-subdomain
```

The script prompts for the token using hidden input, updates the chosen record,
and stores the credential only in the ignored local `data/config.json` file
with a restricted Windows ACL. Do not pass the token as a command argument or
paste it into chat.

After the server is running, register the local IP probe:

```powershell
.\Scripts\register-probe-task.ps1
```

The task runs as the current Windows user and reports to
`http://127.0.0.1:8000/api/ip-update`. It does not require an inbound rule for
port 8000.

## Caddy reverse proxy

Copy `Caddyfile.example` to the ignored local `Caddyfile`. Replace the
placeholder hostname and sample LAN bind address with values belonging to
your deployment. Keep the completed file local; it is deliberately excluded
from Git.

The example uses Caddy listeners TCP 81 (HTTP challenge) and TCP 4444 (HTTPS),
reverse-proxying to the loopback-only backend at `127.0.0.1:8000`.

Validate before starting:

```powershell
caddy validate --config .\Caddyfile --adapter caddyfile
```

Do not start public access until your DNS record resolves to the correct
public IP, your router forwards to the correct host, and the local firewall
allows only the intended Caddy listener ports.

## Router rules

If your router supports manual port forwarding, configure:

| External port | Internal host | Internal port | Protocol |
|---|---|---|---|
| TCP 80 | Your reserved server LAN address | 81 | TCP |
| TCP 443 | Your reserved server LAN address | 4444 | TCP |

Reserve the server's LAN address in DHCP or configure a stable address. Never
forward backend port 8000, Docker, SSH or router administration. The FastAPI
application must remain loopback-only; only the TLS reverse proxy receives
internet traffic.

If your router is behind another router or carrier-grade NAT, inbound
forwarding may require upstream configuration or may not be available.

## External verification

After DNS and router forwarding are configured:

1. Confirm your hostname resolves to the expected public IP.
2. Start Caddy and confirm it obtains a trusted TLS certificate.
3. Open `https://YOUR_HOSTNAME/openapi.json` from a separate network.
4. Connect an independent MCP client to `https://YOUR_HOSTNAME/mcp`.
5. Follow `Docs/REMOTE_MCP_ACCEPTANCE.md`.

Do not use public plain HTTP or expose port 8000. A successful local request
does not prove external reachability.

## Persistent startup and firewall

Only after DNS, router forwarding and TLS prerequisites are verified:

1. Run `Scripts/register-caddy-firewall.ps1` from an elevated PowerShell
   window and explicitly confirm the scoped Caddy listener rules.
2. Run `Scripts/register-caddy-task.ps1` and type `REGISTER-CADDY`.
3. Run `Scripts/register-probe-task.ps1` to maintain your DDNS record.

Review existing scheduled tasks before registering a new one. Keep only one
Caddy startup task and ensure it references the local ignored Caddyfile.
