"""Local-only public-IP probe for the SF2AiS DDNS updater.

Reads the probe token from the gitignored local config and sends it only to
the loopback FastAPI server. Never prints credentials.
"""
import ipaddress
import json
import os
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "data" / "config.json"
LOCAL_URL = os.environ.get("SF2AIS_LOCAL_URL", "http://127.0.0.1:8000").rstrip("/")


def main() -> int:
    config = json.loads(CONFIG.read_text(encoding="utf-8"))
    token = str(config.get("network", {}).get("probe_token") or "")
    if len(token) < 24:
        raise RuntimeError("SF2AiS probe token is not configured.")
    with urllib.request.urlopen("https://api.ipify.org", timeout=10) as response:
        public_ip = response.read().decode("ascii").strip()
    ipaddress.ip_address(public_ip)
    payload = json.dumps({"token": token, "ip": public_ip}).encode("utf-8")
    request = urllib.request.Request(
        LOCAL_URL + "/api/ip-update",
        data=payload,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(request, timeout=10) as response:
        if response.status != 200:
            raise RuntimeError("SF2AiS rejected the IP update.")
    print("SF2AiS public IP probe succeeded: " + public_ip)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print("SF2AiS public IP probe failed: " + type(exc).__name__)
        raise SystemExit(1)
