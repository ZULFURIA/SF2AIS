# SF2AiS Network and HTTPS Setup

## Current hostname and DNS status

The active hostname is `creodevo.duckdns.org`. On 10 December 2026 its DuckDNS
A record matched the Firefly's current public IPv4 address. The local ignored
runtime config contains the DDNS and probe tokens, and the `SF2AiS IP Probe`
scheduled task is registered with a successful latest run. DNS is therefore
verified; Caddy is not running, router forwarding is not confirmed, and
external HTTPS/TLS has not yet been verified.

## Update DuckDNS locally

Do not send the DuckDNS token in chat or put it in a command argument.

From an elevated or normal PowerShell window under the Windows account that
runs SF2AiS:

```powershell
cd C:\CreoDevo\SF2AIS
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Scripts\configure-duckdns.ps1
```

The script prompts for the token with hidden input, updates the existing
`creodevo` DuckDNS record to the Firefly's current public IP, stores the
token in the gitignored local `data/config.json`, and restricts that file's
Windows ACL to the current user, SYSTEM and Administrators.

After the server is running, register the five-minute probe:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Scripts\register-probe-task.ps1
```

The task runs as the current Windows user and reports the current public IP
to `http://127.0.0.1:8000/api/ip-update`. It does not require or create an
inbound port 8000 rule.

## Caddy reverse proxy

Create a local Caddyfile by copying Caddyfile.example and replacing the
hostname with the confirmed DuckDNS name. Keep this host-specific Caddyfile
local; it is gitignored.

The example intentionally uses the placeholder hostname
`your-subdomain.duckdns.org`; replace it with `creodevo.duckdns.org` for this
deployment. Its sample `bind 192.168.1.100` address must also be replaced
with the Firefly's reserved LAN IPv4 (`192.168.1.84` at the last check).

The configured values for this deployment are:

- Hostname: `creodevo.duckdns.org`
- Caddy HTTP listener: TCP 81
- Caddy HTTPS listener: TCP 4444
- Reverse proxy target: `127.0.0.1:8000`

Validate the local Caddyfile from the repository root:

```powershell
caddy validate --config .\Caddyfile --adapter caddyfile
```

Start Caddy only after DNS and router forwarding are corrected:

```powershell
caddy run --config .\Caddyfile --adapter caddyfile
```

## Router rules required

The Firefly's current Wi-Fi IPv4 address was detected as
`192.168.1.84`. Confirm it remains stable or reserve it in the router's DHCP
settings.

On the Zyxel router, configure these manual inbound rules:

| External | Internal target | Protocol |
|---|---|---|
| TCP 80 | `192.168.1.84:81` | TCP |
| TCP 443 | `192.168.1.84:4444` | TCP |

Do **not** forward port 8000, SSH, Docker, or router administration. The
FastAPI application remains loopback-only; only Caddy receives internet
traffic.

The older recorded router target was `192.168.1.79`, so check for stale
rules and update them to the current Firefly address and the Caddy listener
ports above. UPnP previously did not create the forwarding rules; use the
router's manual port-forwarding page.

## External verification

After DuckDNS and router rules are updated:

1. Confirm `creodevo.duckdns.org` resolves to the Firefly's current public
   IP.
2. Confirm Caddy obtains a trusted TLS certificate.
3. Open `https://creodevo.duckdns.org/openapi.json` from an external
   network. Do not use port 8000 in the public URL.
4. Connect the independent MCP client to
   `https://creodevo.duckdns.org/mcp`.
5. Run the remote MCP acceptance procedure in
   `Docs/REMOTE_MCP_ACCEPTANCE.md`.

Until DNS, router forwarding and the certificate all pass, do not expose the
workspace API publicly and do not claim remote MCP acceptance.


## Persistent startup and firewall

After DNS and router forwarding are correct:

1. Run `Scripts/register-caddy-firewall.ps1` from an elevated PowerShell
   window and type `ALLOW-CADDY`. It opens only TCP 81 and 4444; it does not
   open port 8000.
2. Run `Scripts/register-caddy-task.ps1` and type `REGISTER-CADDY`. Caddy
   starts at the current Windows user's logon.
3. Run `Scripts/register-probe-task.ps1` to keep the DuckDNS A record current.

A legacy `SF2AiS Public Gateway` logon task currently remains enabled under
`C:\Users\HP\.sf2ais-probe` and still points to the old
`sf2ais-test.duckdns.org` Caddyfile. Its last task result is 1. Do not rely on
that stale task. Before public activation, migrate it to the validated
`C:\CreoDevo\SF2AIS\Caddyfile` or retire it, and ensure only one Caddy process
is started.

Do not register or start the current Caddy task until the DuckDNS record
resolves to the current public IP and the router forwards to the current
Firefly LAN IP.
