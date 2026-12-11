import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from fastapi.testclient import TestClient
import main
import workspace_api


class AccessRequestAndMonitorTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        (self.root / "src").mkdir()
        (self.root / "src" / "hello.py").write_text("print('hello')\n", encoding="utf-8")
        self.token = "sf2ais-test-" + ("x" * 48)
        self.client_record = {
            "id": "client-1", "name": "Test AI", "token_hash": hashlib.sha256(self.token.encode()).hexdigest(),
            "created_at": "2026-12-11T00:00:00+00:00", "last_used_at": None, "revoked_at": None,
            "permissions": {"project_access": {"read": True, "write": False, "upload": False, "download": True, "deny": False, "rules": []}},
            "project_access": {"read": True, "write": False, "upload": False, "download": True, "deny": False, "rules": []},
        }
        self.share = {"id": "share-1", "name": "Test Share", "folder": str(self.root),
                      "workspace_write_enabled": False, "clients": [self.client_record]}
        self.config = {"admin": {"username": "admin", "password_hash": main.bcrypt.hash("Admin-Pass-123!")},
                       "shares": [self.share], "access_requests": []}
        self.load_patch = patch.object(main, "load_config", side_effect=lambda: self.config)
        self.save_patch = patch.object(main, "save_config")
        self.audit_patch = patch.object(workspace_api, "AUDIT_PATH", self.root / "audit.jsonl")
        self.state_patch = patch.object(main, "_load_state", return_value={"sessions": {}})
        self.load_patch.start(); self.save_patch.start(); self.audit_patch.start(); self.state_patch.start()
        self.http = TestClient(main.app)
        self.headers = {"Authorization": "Bearer " + self.token}

    def tearDown(self):
        self.http.close()
        self.load_patch.stop(); self.save_patch.stop(); self.audit_patch.stop(); self.state_patch.stop()
        self.temp.cleanup()

    def mcp(self, method, params=None, request_id=1):
        return self.http.post("/mcp", headers=self.headers,
                              json={"jsonrpc": "2.0", "id": request_id, "method": method, "params": params or {}})

    def test_read_only_ai_can_request_access_but_cannot_self_grant(self):
        listed = self.mcp("tools/list")
        self.assertEqual(listed.status_code, 200)
        names = {tool["name"] for tool in listed.json()["result"]["tools"]}
        self.assertIn("sf2ais_request_access", names)
        self.assertNotIn("sf2ais_write_file", names)

        requested = self.mcp("tools/call", {"name": "sf2ais_request_access",
            "arguments": {"path": "src", "permissions": ["write"], "reason": "I need to update the source file requested by the owner."}})
        self.assertEqual(requested.status_code, 200)
        payload = requested.json()["result"]["structuredContent"]
        self.assertEqual(payload["status"], "pending")
        self.assertFalse((self.root / "src" / "new.py").exists())

        pending = self.http.get("/api/desktop/access-requests", auth=("admin", "Admin-Pass-123!"))
        self.assertEqual(pending.status_code, 200)
        self.assertEqual(len(pending.json()["requests"]), 1)
        request_id = pending.json()["requests"][0]["id"]

        blocked_approval = self.http.post(f"/api/desktop/access-requests/{request_id}/decision",
            json={"decision": "approve"}, auth=("admin", "Admin-Pass-123!"))
        self.assertEqual(blocked_approval.status_code, 409)
        self.assertFalse(self.client_record["project_access"]["rules"])

        self.share["workspace_write_enabled"] = True
        approved = self.http.post(f"/api/desktop/access-requests/{request_id}/decision",
            json={"decision": "approve"}, auth=("admin", "Admin-Pass-123!"))
        self.assertEqual(approved.status_code, 200, approved.text)
        self.assertTrue(self.client_record["project_access"]["rules"][0]["write"])

        listed_after = self.mcp("tools/list", request_id=2)
        names_after = {tool["name"] for tool in listed_after.json()["result"]["tools"]}
        self.assertIn("sf2ais_write_file", names_after)
        written = self.mcp("tools/call", {"name": "sf2ais_write_file",
            "arguments": {"path": "src/new.py", "content": "print('created')\n"}}, request_id=3)
        self.assertFalse(written.json()["result"].get("isError", False), written.text)
        self.assertEqual((self.root / "src" / "new.py").read_text(encoding="utf-8"), "print('created')\n")

    def test_monitor_includes_project_token_clients_and_audit_events(self):
        self.mcp("tools/call", {"name": "sf2ais_project_status", "arguments": {}}, request_id=4)
        sessions = self.http.get("/api/monitor/sessions", auth=("admin", "Admin-Pass-123!"))
        self.assertEqual(sessions.status_code, 200)
        row = next(item for item in sessions.json()["sessions"] if item["client_id"] == "client-1")
        self.assertEqual(row["identity"], "Test AI")
        events = self.http.get("/api/monitor/events?limit=100&session_id=client%3Aclient-1",
                               auth=("admin", "Admin-Pass-123!"))
        self.assertEqual(events.status_code, 200)
        self.assertTrue(any(item["action"] == "mcp_status" for item in events.json()["events"]))

    def test_request_validation_and_deny_decision(self):
        bad = self.mcp("tools/call", {"name": "sf2ais_request_access",
            "arguments": {"permissions": ["host_shell"], "reason": "I need this permission for work."}})
        self.assertTrue(bad.json()["result"].get("isError"))
        good = self.mcp("tools/call", {"name": "sf2ais_request_access",
            "arguments": {"path": "", "permissions": ["write"], "reason": "Please allow a controlled source update."}}, request_id=5)
        self.assertEqual(good.json()["result"]["structuredContent"]["status"], "pending")
        request_id = good.json()["result"]["structuredContent"]["request_id"]
        denied = self.http.post(f"/api/desktop/access-requests/{request_id}/decision",
            json={"decision": "deny"}, auth=("admin", "Admin-Pass-123!"))
        self.assertEqual(denied.status_code, 200)
        self.assertEqual(denied.json()["request"]["status"], "denied")
        self.assertFalse(self.client_record["project_access"]["write"])


    def test_live_http_mcp_acceptance_uses_no_desktop_commander_client(self):
        import base64
        import socket
        import threading
        import time
        import httpx
        import uvicorn

        self.share["workspace_write_enabled"] = False
        with socket.socket() as probe:
            probe.bind(("127.0.0.1", 0))
            port = probe.getsockname()[1]
        server = uvicorn.Server(uvicorn.Config(main.app, host="127.0.0.1", port=port,
                                               log_level="critical", lifespan="off"))
        thread = threading.Thread(target=server.run, daemon=True)
        with patch.object(main, "load_config", side_effect=lambda: self.config), \
             patch.object(main, "save_config"), \
             patch.object(main, "_load_state", return_value={"sessions": {}}), \
             patch.object(main, "audit_event"), \
             patch.object(workspace_api, "AUDIT_PATH", self.root / "live-http-audit.jsonl"):
            thread.start()
            try:
                deadline = time.time() + 10
                while not server.started and time.time() < deadline:
                    time.sleep(0.05)
                self.assertTrue(server.started, "Uvicorn HTTP acceptance server did not start.")
                url = f"http://127.0.0.1:{port}"
                with httpx.Client(base_url=url, timeout=5.0) as http:
                    headers = {"Authorization": "Bearer " + self.token}
                    def mcp(method, params=None, request_id=1):
                        return http.post("/mcp", headers=headers,
                            json={"jsonrpc": "2.0", "id": request_id, "method": method, "params": params or {}})

                    self.assertEqual(mcp("initialize").status_code, 200)
                    self.assertEqual(mcp("ping", request_id=2).status_code, 200)
                    listed = mcp("tools/list", request_id=3).json()["result"]["tools"]
                    names = {tool["name"] for tool in listed}
                    self.assertIn("sf2ais_request_access", names)
                    self.assertNotIn("sf2ais_write_file", names)

                    read = mcp("tools/call", {"name": "sf2ais_read_file",
                        "arguments": {"path": "src/hello.py"}}, request_id=4).json()
                    self.assertIn("hello", read["result"]["structuredContent"]["content"])

                    request_result = mcp("tools/call", {"name": "sf2ais_request_access",
                        "arguments": {"path": "src", "permissions": ["write", "upload"],
                                      "reason": "Please permit a controlled source update and test upload."}}, request_id=5).json()
                    request_id = request_result["result"]["structuredContent"]["request_id"]
                    admin = ("admin", "Admin-Pass-123!")
                    pending = http.get("/api/desktop/access-requests", params={"status": "pending"}, auth=admin)
                    self.assertEqual(pending.status_code, 200)
                    self.assertEqual(len(pending.json()["requests"]), 1)

                    # Simulate the owner enabling the share-level master gate, then approve through the admin HTTP API.
                    self.share["workspace_write_enabled"] = True
                    approved = http.post(f"/api/desktop/access-requests/{request_id}/decision",
                                         json={"decision": "approve"}, auth=admin)
                    self.assertEqual(approved.status_code, 200, approved.text)
                    listed = mcp("tools/list", request_id=6).json()["result"]["tools"]
                    names = {tool["name"] for tool in listed}
                    self.assertIn("sf2ais_write_file", names)
                    self.assertIn("sf2ais_upload_file", names)

                    written = mcp("tools/call", {"name": "sf2ais_write_file",
                        "arguments": {"path": "src/new.py", "content": "print('live-http')\n"}}, request_id=7).json()
                    self.assertFalse(written["result"].get("isError", False), written)
                    created = mcp("tools/call", {"name": "sf2ais_create_directory",
                        "arguments": {"path": "src/newdir"}}, request_id=8).json()
                    self.assertFalse(created["result"].get("isError", False), created)

                    binary = base64.b64encode(b"sf2ais-live-http").decode("ascii")
                    uploaded = mcp("tools/call", {"name": "sf2ais_upload_file",
                        "arguments": {"path": "src/newdir/payload.bin", "filename": "payload.bin",
                                      "content_base64": binary}}, request_id=9).json()
                    self.assertFalse(uploaded["result"].get("isError", False), uploaded)
                    downloaded = mcp("tools/call", {"name": "sf2ais_download_file",
                        "arguments": {"path": "src/newdir/payload.bin"}}, request_id=10).json()
                    self.assertEqual(downloaded["result"]["structuredContent"]["content_base64"], binary)

                    moved = mcp("tools/call", {"name": "sf2ais_move_path",
                        "arguments": {"source": "src/new.py", "destination": "src/moved.py"}}, request_id=11).json()
                    self.assertFalse(moved["result"].get("isError", False), moved)
                    readback = mcp("tools/call", {"name": "sf2ais_read_file",
                        "arguments": {"path": "src/moved.py"}}, request_id=12).json()
                    self.assertIn("live-http", readback["result"]["structuredContent"]["content"])

                    protected = mcp("tools/call", {"name": "sf2ais_read_file",
                        "arguments": {"path": ".env"}}, request_id=13).json()
                    self.assertTrue(protected["result"].get("isError"))
                    traversal = mcp("tools/call", {"name": "sf2ais_read_file",
                        "arguments": {"path": "../outside.txt"}}, request_id=14).json()
                    self.assertTrue(traversal["result"].get("isError"))

                    sessions = http.get("/api/monitor/sessions", auth=admin).json()["sessions"]
                    self.assertTrue(any(row["client_id"] == "client-1" for row in sessions))
                    events = http.get("/api/monitor/events", params={"limit": 100, "session_id": "client:client-1"},
                                       auth=admin).json()["events"]
                    actions = {event["action"] for event in events}
                    self.assertIn("mcp_write_file", actions)
                    self.assertIn("mcp_upload_file", actions)
                    self.assertIn("access_request_approved", actions)
            finally:
                server.should_exit = True
                thread.join(timeout=10)


if __name__ == "__main__":
    unittest.main()
