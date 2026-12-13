from pathlib import Path

from computer_use_manager import CuaDriverBridge


def test_new_computer_use_session_defaults_to_desktop_capture_scope(tmp_path: Path, monkeypatch):
    bridge = CuaDriverBridge(tmp_path, binary_path=str(tmp_path / "missing-cua-driver.exe"))
    captured = {}

    monkeypatch.setattr(bridge, "start", lambda: {})

    def record_call(name, arguments):
        captured["name"] = name
        captured["arguments"] = arguments
        return {}

    monkeypatch.setattr(bridge, "_call_tool", record_call)
    session_id = bridge.create_session("share:client", allow_control=True)

    assert captured["name"] == "start_session"
    assert captured["arguments"]["session"] == session_id
    assert captured["arguments"]["capture_scope"] == "desktop"
    assert bridge._sessions[session_id] == {"owner": "share:client", "control_allowed": True}
