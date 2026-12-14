import ast

from fastapi.testclient import TestClient

import main


def test_probe_download_rejects_unmatched_token(monkeypatch):
    config = {"network": {"probe_token": "expected-private-token"}}
    monkeypatch.setattr(main, "load_config", lambda: config)
    client = TestClient(main.app)

    response = client.post(
        "/probe/download",
        data={"token": "attacker-controlled-token", "platform": "windows"},
    )

    assert response.status_code == 401
    assert "attacker-controlled-token" not in response.text


def test_probe_download_uses_stored_token_and_safe_python_literals(monkeypatch):
    expected = "safe-token\"\\\n__import__('os').system('not-executed')"
    config = {"network": {"probe_token": expected}}
    monkeypatch.setattr(main, "load_config", lambda: config)
    monkeypatch.setattr(main, "build_share_link", lambda cfg: "https://gateway.example.test")
    client = TestClient(main.app)

    response = client.post(
        "/probe/download",
        data={"token": expected, "platform": "linux"},
    )

    assert response.status_code == 200
    assert response.headers["cache-control"] == "no-store"
    assert response.headers["referrer-policy"] == "no-referrer"
    parsed = ast.parse(response.text)
    assignments = {
        node.targets[0].id: ast.literal_eval(node.value)
        for node in parsed.body
        if isinstance(node, ast.Assign)
        and len(node.targets) == 1
        and isinstance(node.targets[0], ast.Name)
        and node.targets[0].id in {"GATEWAY_URL", "PROBE_TOKEN"}
    }
    assert assignments == {
        "GATEWAY_URL": "https://gateway.example.test",
        "PROBE_TOKEN": expected,
    }


def test_probe_download_rejects_unsupported_platform(monkeypatch):
    config = {"network": {"probe_token": "expected-private-token"}}
    monkeypatch.setattr(main, "load_config", lambda: config)
    client = TestClient(main.app)

    response = client.post(
        "/probe/download",
        data={"token": "expected-private-token", "platform": "unknown"},
    )

    assert response.status_code == 400


def test_probe_download_no_longer_accepts_secret_in_get_query(monkeypatch):
    client = TestClient(main.app)

    response = client.get("/probe/download?token=should-not-be-in-a-url")

    assert response.status_code == 405
