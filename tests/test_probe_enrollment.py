from fastapi.testclient import TestClient
import hashlib
import main


def _configured(monkeypatch):
    config = {
        "admin": {
            "username": "admin",
            "password_hash": main.bcrypt.hash("Admin-Pass-123!"),
        },
        "network": {"probe_token": "legacy-token"},
        "shares": [],
    }
    monkeypatch.setattr(main, "load_config", lambda: config)
    monkeypatch.setattr(main, "save_config", lambda _config: None)
    return config


def test_probe_enrollment_issues_device_scoped_hashed_credential(monkeypatch):
    config = _configured(monkeypatch)
    client = TestClient(main.app)
    response = client.post(
        "/api/probe/enroll",
        json={"device_id": "14494ef5-6390-496f-83d4-ce1593200b15", "device_name": "MasterFireFly-nb"},
        auth=("admin", "Admin-Pass-123!"),
    )
    assert response.status_code == 200, response.text
    credential = response.json()["credential"]
    assert len(credential) >= 40
    record = config["network"]["probe_devices"][0]
    assert record["token_hash"] == hashlib.sha256(credential.encode()).hexdigest()
    assert credential not in str(record)
    assert record["device_name"] == "MasterFireFly-nb"


def test_probe_device_credential_reports_ip_and_legacy_remains_compatible(monkeypatch):
    config = _configured(monkeypatch)
    credential = "device-secret-value"
    config["network"]["probe_devices"] = [{
        "device_id": "14494ef5-6390-496f-83d4-ce1593200b15",
        "device_name": "MasterFireFly-nb",
        "token_hash": hashlib.sha256(credential.encode()).hexdigest(),
        "revoked_at": None,
    }]
    client = TestClient(main.app)
    response = client.post("/api/ip-update", json={"ip": "8.8.8.8"},
                           headers={"Authorization": "Bearer " + credential})
    assert response.status_code == 200, response.text
    assert config["network"]["last_public_ip"] == "8.8.8.8"
    assert config["network"]["probe_devices"][0]["last_seen_at"]

    legacy = client.post("/api/ip-update", json={"token": "legacy-token", "ip": "1.1.1.1"})
    assert legacy.status_code == 200, legacy.text


def test_probe_device_credential_rejects_revoked_and_invalid_devices(monkeypatch):
    config = _configured(monkeypatch)
    credential = "revoked-secret-value"
    config["network"]["probe_devices"] = [{
        "device_id": "14494ef5-6390-496f-83d4-ce1593200b15",
        "device_name": "MasterFireFly-nb",
        "token_hash": hashlib.sha256(credential.encode()).hexdigest(),
        "revoked_at": "2026-12-14T00:00:00+00:00",
    }]
    client = TestClient(main.app)
    rejected = client.post("/api/ip-update", json={"ip": "8.8.8.8"},
                           headers={"Authorization": "Bearer " + credential})
    assert rejected.status_code == 401
    malformed = client.post("/api/probe/enroll",
                            json={"device_id": "bad-id", "device_name": "test"},
                            auth=("admin", "Admin-Pass-123!"))
    assert malformed.status_code == 400
    unauthenticated = client.post(
        "/api/probe/enroll",
        json={"device_id": "14494ef5-6390-496f-83d4-ce1593200b15", "device_name": "test"},
    )
    assert unauthenticated.status_code == 401



def test_probe_device_list_and_revoke_are_admin_only(monkeypatch):
    config = _configured(monkeypatch)
    config["network"]["probe_devices"] = [{
        "device_id": "14494ef5-6390-496f-83d4-ce1593200b15",
        "device_name": "MasterFireFly-nb",
        "token_hash": hashlib.sha256(b"private-token").hexdigest(),
        "created_at": "2026-12-14T00:00:00+00:00",
        "last_seen_at": None,
        "revoked_at": None,
    }]
    client = TestClient(main.app)
    denied = client.get("/api/probe/devices")
    assert denied.status_code == 401
    listed = client.get("/api/probe/devices", auth=("admin", "Admin-Pass-123!"))
    assert listed.status_code == 200
    assert "token_hash" not in listed.text
    revoked = client.delete("/api/probe/devices/14494ef5-6390-496f-83d4-ce1593200b15",
                            auth=("admin", "Admin-Pass-123!"))
    assert revoked.status_code == 200
    assert config["network"]["probe_devices"][0]["revoked_at"]
