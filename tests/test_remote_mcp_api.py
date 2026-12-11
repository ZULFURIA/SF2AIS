import hashlib
import json
import os

import pytest
from fastapi.testclient import TestClient

os.environ.setdefault("CONFIG_PATH", "data/test-config-unused.json")
import main
import workspace_api


@pytest.fixture()
def sf2ais_client(tmp_path, monkeypatch):
    root = tmp_path / "CreoDevo"
    root.mkdir()
    (root / "README.md").write_text("# test workspace\n", encoding="utf-8")
    (root / ".env").write_text("SECRET=never-visible\n", encoding="utf-8")
    (root / ".AI").mkdir()
    (root / ".AI" / "private.txt").write_text("private", encoding="utf-8")
    (root / ".hermes").mkdir()
    (root / ".hermes" / "session.json").write_text("private", encoding="utf-8")
    (root / "id_ed25519").write_text("private key", encoding="utf-8")
    (root / "gitssh").write_text("private key", encoding="utf-8")
    (root / "shared").mkdir()
    (root / "shared" / "datastore").mkdir()
    (root / "shared" / "datastore" / "private.db").write_text("private", encoding="utf-8")
    (root / "SF2AIS" / "data").mkdir(parents=True)
    (root / "SF2AIS" / "data" / "config.json").write_text("private config", encoding="utf-8")

    token = "test-token-" + ("x" * 48)
    client_record = {
        "id": "client-test-0001",
        "name": "pytest",
        "token_hash": hashlib.sha256(token.encode()).hexdigest(),
         "permissions": {"cli": False, "ide": False, "git_stage": False, "git_commit": False, "git_push": False,
                        "project_access": {"read": True, "write": True, "upload": True, "download": True, "deny": False, "rules": []}},
        "project_access": {"read": True, "write": True, "upload": True, "download": True, "deny": False, "rules": []},
        "revoked_at": None,
    }
    share = {
        "id": "share-test-0001",
        "name": "test-workspace",
        "folder": str(root),
        "username": "test-client",
        "password_hash": "not-used",
        "workspace_write_enabled": True,
        "ide_enabled": False,
        "cli_enabled": False,
        "tunnel_enabled": False,
        "clients": [client_record],
    }
    config_path = tmp_path / "config.json"
    config_path.write_text(json.dumps({"admin": {}, "shares": [share]}), encoding="utf-8")
    monkeypatch.setattr(main, "CONFIG_PATH", config_path)
    monkeypatch.setattr(workspace_api, "AUDIT_PATH", tmp_path / "audit.jsonl")
    return TestClient(main.app), token, root, config_path


def auth(token):
    return {"X-Sf2AiS-Token": token}


def test_workspace_status_and_tree_filter_sensitive_paths(sf2ais_client):
    client, token, root, _ = sf2ais_client
    status = client.get("/api/workspace/status", headers=auth(token))
    assert status.status_code == 200
    assert status.json()["read_enabled"] is True
    tree = client.get("/api/workspace/tree?path=&depth=3", headers=auth(token))
    assert tree.status_code == 200
    paths = {entry["path"] for entry in tree.json()["entries"]}
    assert "README.md" in paths
    assert ".env" not in paths
    assert ".AI" not in paths
    assert ".hermes" not in paths
    assert "id_ed25519" not in paths
    assert "gitssh" not in paths
    assert "shared/datastore" not in paths
    assert "SF2AIS" in paths


def test_read_write_and_path_traversal_protection(sf2ais_client):
    client, token, root, _ = sf2ais_client
    read = client.get("/api/workspace/file", params={"path": "README.md"}, headers=auth(token))
    assert read.status_code == 200
    assert read.json()["content"].replace("\r\n", "\n") == "# test workspace\n"
    write = client.put("/api/workspace/file", headers=auth(token), json={"path": "acceptance/result.txt", "content": "SF2AiS write/read verified"})
    assert write.status_code == 200
    verify = client.get("/api/workspace/file", params={"path": "acceptance/result.txt"}, headers=auth(token))
    assert verify.status_code == 200
    assert verify.json()["content"] == "SF2AiS write/read verified"
    assert client.get("/api/workspace/file", params={"path": "../outside.txt"}, headers=auth(token)).status_code in (400, 403)
    (root / "folder").mkdir()
    (root / "folder" / ".env").write_text("hidden-secret", encoding="utf-8")
    moved = client.post("/api/workspace/move", headers=auth(token), json={"source": "folder", "destination": "folder-renamed"})
    assert moved.status_code == 403
    assert (root / "folder" / ".env").exists()
    deleted = client.delete("/api/workspace/path", params={"path": "README.md"}, headers=auth(token))
    assert deleted.status_code == 403
    assert (root / "README.md").exists()
    for protected in [".env", ".AI/private.txt", ".hermes/session.json", "id_ed25519", "gitssh", "SF2AIS/data/config.json"]:
        assert client.get("/api/workspace/file", params={"path": protected}, headers=auth(token)).status_code == 403


def test_mcp_initialize_list_read_upload_and_download(sf2ais_client):
    import base64
    client, token, root, _ = sf2ais_client
    headers = {**auth(token), "Accept": "application/json, text/event-stream"}
    init = client.post("/mcp", headers=headers, json={"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18"}})
    assert init.status_code == 200
    assert init.json()["result"]["serverInfo"]["name"] == "sf2ais-remote"
    listed = client.post("/mcp", headers=headers, json={"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
    assert listed.status_code == 200
    names = {tool["name"] for tool in listed.json()["result"]["tools"]}
    assert {"sf2ais_read_file", "sf2ais_upload_file", "sf2ais_download_file"} <= names
    assert not any(any(blocked in name for blocked in ("delete", "git", "cli", "computer", "tunnel")) for name in names)
    blocked = client.post("/mcp", headers=headers, json={"jsonrpc": "2.0", "id": 30, "method": "tools/call",
                         "params": {"name": "sf2ais_read_file", "arguments": {"path": ".AI/private.txt"}}})
    assert blocked.status_code == 200
    assert blocked.json()["result"]["isError"] is True

    read = client.post("/mcp", headers=headers, json={"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "sf2ais_read_file", "arguments": {"path": "README.md"}}})
    assert read.status_code == 200
    assert "test workspace" in read.json()["result"]["structuredContent"]["content"]

    encoded = base64.b64encode(b"upload-via-mcp").decode()
    upload = client.post("/mcp", headers=headers, json={"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "sf2ais_upload_file", "arguments": {"path": "uploads/sample.bin", "content_base64": encoded}}})
    assert upload.status_code == 200
    assert upload.json()["result"]["structuredContent"]["uploaded"] is True
    download = client.post("/mcp", headers=headers, json={"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {"name": "sf2ais_download_file", "arguments": {"path": "uploads/sample.bin"}}})
    assert download.json()["result"]["structuredContent"]["content_base64"] == encoded


def test_multipart_upload_route(sf2ais_client):
    client, token, root, _ = sf2ais_client
    response = client.post("/api/workspace/upload", data={"path": "incoming/probe.txt"}, files={"file": ("probe.txt", b"upload-ok")}, headers=auth(token))
    assert response.status_code == 200
    assert (root / "incoming" / "probe.txt").read_bytes() == b"upload-ok"


def test_missing_and_revoked_tokens_are_rejected(sf2ais_client):
    client, token, root, config_path = sf2ais_client
    assert client.get("/api/workspace/status").status_code == 401
    assert client.get("/api/workspace/status", headers=auth("z" * 64)).status_code == 401
    config = json.loads(config_path.read_text(encoding="utf-8"))
    config["shares"][0]["clients"][0]["revoked_at"] = "2026-12-09T00:00:00+00:00"
    config_path.write_text(json.dumps(config), encoding="utf-8")
    assert client.get("/api/workspace/status", headers=auth(token)).status_code == 401
    mcp = client.post("/mcp", headers={**auth(token), "Accept": "application/json, text/event-stream"},
                      json={"jsonrpc": "2.0", "id": 90, "method": "initialize"})
    assert mcp.status_code == 401


def test_write_gate_and_read_only_identity(sf2ais_client):
    client, token, root, config_path = sf2ais_client
    config = json.loads(config_path.read_text(encoding="utf-8"))
    config["shares"][0]["workspace_write_enabled"] = False
    config_path.write_text(json.dumps(config), encoding="utf-8")
    response = client.put("/api/workspace/file", headers=auth(token), json={"path": "blocked.txt", "content": "no"})
    assert response.status_code == 403
    assert not (root / "blocked.txt").exists()



def test_granular_path_deny_rule_is_enforced(sf2ais_client):
    client, token, root, config_path = sf2ais_client
    (root / "restricted").mkdir()
    (root / "restricted" / "secret.txt").write_text("not allowed", encoding="utf-8")
    config = json.loads(config_path.read_text(encoding="utf-8"))
    deny_rules = [{"path": "restricted", "deny": True}]
    config["shares"][0]["clients"][0]["project_access"]["rules"] = deny_rules
    config["shares"][0]["clients"][0]["permissions"]["project_access"]["rules"] = deny_rules
    config_path.write_text(json.dumps(config), encoding="utf-8")
    assert client.get("/api/workspace/file", params={"path": "restricted/secret.txt"}, headers=auth(token)).status_code == 403
    tree = client.get("/api/workspace/tree?path=&depth=3", headers=auth(token))
    assert "restricted/secret.txt" not in {entry["path"] for entry in tree.json()["entries"]}


def test_admin_can_issue_and_revoke_a_hashed_client_token(sf2ais_client, monkeypatch):
    import hashlib
    client, _, root, config_path = sf2ais_client
    monkeypatch.setitem(client.app.dependency_overrides, main.admin_auth, lambda: "admin")
    created = client.post("/api/desktop/shares/share-test-0001/clients", json={"name": "acceptance-test"})
    assert created.status_code == 201
    body = created.json()
    token = body["token"]
    assert len(token) >= 32
    config = json.loads(config_path.read_text(encoding="utf-8"))
    record = config["shares"][0]["clients"][-1]
    assert record["token_hash"] == hashlib.sha256(token.encode()).hexdigest()
    assert token not in config_path.read_text(encoding="utf-8")
    assert client.get("/api/workspace/status", headers=auth(token)).status_code == 200
    revoked = client.delete("/api/desktop/shares/share-test-0001/clients/" + body["client"]["id"])
    assert revoked.status_code == 200
    assert client.get("/api/workspace/status", headers=auth(token)).status_code == 401


def test_symlink_escape_is_rejected_when_platform_allows_symlinks(sf2ais_client, tmp_path):
    client, token, root, _ = sf2ais_client
    outside = tmp_path / "outside-secret.txt"
    outside.write_text("outside", encoding="utf-8")
    link = root / "escape.txt"
    try:
        link.symlink_to(outside)
    except (OSError, NotImplementedError):
        pytest.skip("Symlink creation is not permitted in this Windows environment.")
    response = client.get("/api/workspace/file", params={"path": "escape.txt"}, headers=auth(token))
    assert response.status_code == 403



def test_admin_audit_view_contains_metadata_not_credentials(sf2ais_client, monkeypatch):
    client, token, root, _ = sf2ais_client
    initialized = client.post("/mcp", headers={**auth(token), "Accept": "application/json, text/event-stream"},
                              json={"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                                    "params": {"name": "sf2ais_project_status", "arguments": {}}})
    assert initialized.status_code == 200
    monkeypatch.setitem(client.app.dependency_overrides, main.admin_auth, lambda: "admin")
    response = client.get("/api/desktop/audit?limit=20")
    assert response.status_code == 200
    body = json.dumps(response.json())
    assert "status" in body
    assert token not in body
    assert "test workspace" not in body


def test_multiple_ai_client_identities_share_one_workspace_with_independent_revocation(sf2ais_client, monkeypatch):
    client, _, _, _ = sf2ais_client
    monkeypatch.setitem(client.app.dependency_overrides, main.admin_auth, lambda: "admin")
    first = client.post("/api/desktop/shares/share-test-0001/clients", json={"name": "free-ai-provider"})
    second = client.post("/api/desktop/shares/share-test-0001/clients", json={"name": "paid-ai-provider"})
    assert first.status_code == 201
    assert second.status_code == 201
    first_body, second_body = first.json(), second.json()
    first_token, second_token = first_body["token"], second_body["token"]
    assert first_token != second_token
    assert first_body["client"]["id"] != second_body["client"]["id"]
    assert client.get("/api/workspace/status", headers=auth(first_token)).status_code == 200
    assert client.get("/api/workspace/status", headers=auth(second_token)).status_code == 200

    revoked = client.delete(
        "/api/desktop/shares/share-test-0001/clients/" + first_body["client"]["id"]
    )
    assert revoked.status_code == 200
    assert client.get("/api/workspace/status", headers=auth(first_token)).status_code == 401
    assert client.get("/api/workspace/status", headers=auth(second_token)).status_code == 200


def test_admin_share_creation_rejects_filesystem_roots_and_root_aliases(sf2ais_client, monkeypatch, tmp_path):
    client, token, _, _ = sf2ais_client
    monkeypatch.setitem(client.app.dependency_overrides, main.admin_auth, lambda: "admin")

    direct = client.post("/api/desktop/shares", json={"folder": os.path.abspath(os.sep)})
    assert direct.status_code == 400
    assert "Filesystem roots cannot be shared" in direct.json()["detail"]

    alias = tmp_path / "filesystem-root-alias"
    try:
        alias.symlink_to(os.path.abspath(os.sep), target_is_directory=True)
    except (OSError, NotImplementedError):
        pytest.skip("Directory symlink creation is not permitted in this environment.")

    via_alias = client.post("/api/desktop/shares", json={"folder": str(alias)})
    assert via_alias.status_code == 400
    assert "Filesystem roots cannot be shared" in via_alias.json()["detail"]

    # Fail closed for legacy or manually edited configuration entries too.
    _, _, _, config_path = sf2ais_client
    config = json.loads(config_path.read_text(encoding="utf-8"))
    config["shares"][0]["folder"] = os.path.abspath(os.sep)
    config_path.write_text(json.dumps(config), encoding="utf-8")
    existing_root_share = client.get("/api/workspace/tree?path=&depth=1", headers=auth(token))
    assert existing_root_share.status_code == 403


def test_openapi_operation_ids_are_unique():
    schema = main.app.openapi()
    operation_ids = [
        operation["operationId"]
        for path_item in schema["paths"].values()
        for method, operation in path_item.items()
        if method in {"get", "post", "put", "patch", "delete", "options", "head"}
        and isinstance(operation, dict)
        and operation.get("operationId")
    ]
    assert len(operation_ids) == len(set(operation_ids))
