"""Project-scoped SF2AiS workspace API and stateless Streamable HTTP MCP endpoint.

Authentication uses one-time-issued client tokens (SHA-256 hashes at rest).
All file operations are rooted in a single configured share and apply global
sensitive-path exclusions before resolving or touching the filesystem.
"""
from __future__ import annotations

import hashlib
import hmac
import json
import os
import re
import secrets
import shutil
import subprocess
import uuid
from collections import deque
from datetime import datetime, timezone
from pathlib import Path, PurePosixPath
from mimetypes import guess_type

from fastapi import APIRouter, Depends, File, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse, JSONResponse

import main as core
import workspace as workspace_fs
import project_access as project_access

router = APIRouter()
MAX_TEXT_BYTES = 1_000_000
MAX_BINARY_BYTES = 2_000_000
MAX_TREE_ENTRIES = 500
MAX_TREE_DEPTH = 5
TOKEN_HEADER = "X-Sf2AiS-Token"

READ_TOOLS = [
    {"name": "sf2ais_request_access", "description": "Ask the workspace owner to grant additional scoped permissions. Requests are never auto-approved; the owner must approve them in the SF2AiS desktop monitor.", "inputSchema": {"type": "object", "properties": {"path": {"type": "string", "description": "Project-relative path; empty means the project root."}, "permissions": {"type": "array", "items": {"type": "string", "enum": ["read", "write", "upload", "download"]}, "minItems": 1, "uniqueItems": True}, "reason": {"type": "string", "minLength": 10, "maxLength": 500}}, "required": ["permissions", "reason"], "additionalProperties": False}},
    {"name": "sf2ais_project_status", "description": "Read authenticated share capabilities.", "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False}},
    {"name": "sf2ais_list_directory", "description": "List files and directories inside the authenticated share. Protected paths are filtered.", "inputSchema": {"type": "object", "properties": {"path": {"type": "string"}, "depth": {"type": "integer", "minimum": 1, "maximum": 5}}, "additionalProperties": False}},
    {"name": "sf2ais_read_file", "description": "Read a UTF-8 file inside the authenticated share.", "inputSchema": {"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"], "additionalProperties": False}},
    {"name": "sf2ais_search_project", "description": "Search file names or bounded UTF-8 file contents in the authenticated share.", "inputSchema": {"type": "object", "properties": {"query": {"type": "string", "minLength": 1, "maxLength": 200}, "search_type": {"type": "string", "enum": ["files", "content"]}, "path": {"type": "string"}, "file_pattern": {"type": "string"}, "max_files": {"type": "integer", "minimum": 1, "maximum": 100}, "max_results": {"type": "integer", "minimum": 1, "maximum": 100}}, "required": ["query"], "additionalProperties": False}},
    {"name": "sf2ais_write_file", "description": "Create or replace a UTF-8 file inside the authenticated share; requires scoped Write permission.", "inputSchema": {"type": "object", "properties": {"path": {"type": "string"}, "content": {"type": "string"}}, "required": ["path", "content"], "additionalProperties": False}},
    {"name": "sf2ais_create_directory", "description": "Create a directory inside the authenticated share; requires scoped Write permission.", "inputSchema": {"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"], "additionalProperties": False}},
    {"name": "sf2ais_move_path", "description": "Move or rename a file within the authenticated share without overwriting. Directory moves are disabled for AI clients.", "inputSchema": {"type": "object", "properties": {"source": {"type": "string"}, "destination": {"type": "string"}}, "required": ["source", "destination"], "additionalProperties": False}},
    {"name": "sf2ais_download_file", "description": "Download a file (maximum 2 MB) from the authenticated share.", "inputSchema": {"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"], "additionalProperties": False}},
    {"name": "sf2ais_upload_file", "description": "Upload a base64-encoded file (maximum 2 MB) to the authenticated share; requires Upload permission.", "inputSchema": {"type": "object", "properties": {"path": {"type": "string"}, "content_base64": {"type": "string"}, "filename": {"type": "string"}}, "required": ["path", "content_base64"], "additionalProperties": False}},
]

WRITE_TOOL_NAMES = {"sf2ais_write_file", "sf2ais_create_directory", "sf2ais_move_path", "sf2ais_upload_file"}
AUDIT_PATH = core.BASE_DIR / "data" / "audit.jsonl"


def _audit(identity: dict, action: str, path: str = "", outcome: str = "success", detail: str = "") -> None:
    try:
        AUDIT_PATH.parent.mkdir(parents=True, exist_ok=True)
        event = {
            "at": datetime.now(timezone.utc).isoformat(),
            "share_id": identity["share"].get("id"),
            "client_id": identity["client"].get("id"),
            "action": action,
            "path": path[:500],
            "outcome": outcome,
            "detail": detail[:240],
        }
        with AUDIT_PATH.open("a", encoding="utf-8") as stream:
            stream.write(json.dumps(event, ensure_ascii=False) + "\n")
    except OSError:
        # Audit failure must fail closed for mutating actions; callers check below.
        raise HTTPException(status_code=503, detail="SF2AiS audit log is unavailable; operation was not accepted.")


def _config():
    config = core.load_config()
    if config is None:
        raise HTTPException(status_code=503, detail="SF2AiS is not configured.")
    return config


def client_auth(request: Request) -> dict:
    token = request.headers.get(TOKEN_HEADER, "")
    auth = request.headers.get("Authorization", "")
    if not token and auth.lower().startswith("bearer "):
        token = auth[7:].strip()
    if len(token) < 32 or len(token) > 512:
        raise HTTPException(status_code=401, detail="A valid SF2AiS client token is required.")
    candidate = hashlib.sha256(token.encode("utf-8")).hexdigest()
    config = _config()
    match = None
    for share in config.get("shares", []):
        for client in share.get("clients", []):
            stored = str(client.get("token_hash", ""))
            if stored and hmac.compare_digest(candidate, stored):
                match = (share, client)
    if not match:
        raise HTTPException(status_code=401, detail="Invalid or revoked SF2AiS client token.")
    share, client = match
    if client.get("revoked_at"):
        raise HTTPException(status_code=401, detail="This SF2AiS client identity has been revoked.")
    client["last_used_at"] = core.now_iso()
    share["last_seen"] = core.now_iso()
    core.save_config(config)
    return {"share": share, "client": client}


def _permission(identity: dict, name: str, path: str = "") -> None:
    share, client = identity["share"], identity["client"]
    permissions = {"project_access": client.get("project_access") or (client.get("permissions") or {}).get("project_access") or {}}
    try:
        allowed = project_access.is_allowed(permissions, path, name)
    except ValueError:
        allowed = False
    if not allowed:
        _audit(identity, name, path, outcome="denied", detail="Client project permission denied")
        raise HTTPException(status_code=403, detail=f"SF2AiS {name} permission is disabled for this path.")
    if name in ("write", "upload") and not share.get("workspace_write_enabled", False):
        _audit(identity, name, path, outcome="denied", detail="Share write gate disabled")
        raise HTTPException(status_code=403, detail="Workspace write access is disabled for this share.")


def _safe_relative(value: str, allow_root: bool = False) -> str:
    try:
        clean = workspace_fs._normalise_relative(value)
    except workspace_fs.WorkspaceError as exc:
        raise HTTPException(status_code=exc.status_code, detail=str(exc))
    if not clean and not allow_root:
        raise HTTPException(status_code=400, detail="A relative project path is required.")
    if clean and workspace_fs.is_protected_path(clean):
        raise HTTPException(status_code=403, detail="This protected project path is not available through SF2AiS.")
    return clean


def _resolve(identity: dict, relative: str, allow_root: bool = False) -> Path:
    clean = _safe_relative(relative, allow_root)
    try:
        return workspace_fs.resolve_path(identity["share"], clean, allow_root=allow_root)
    except workspace_fs.WorkspaceError as exc:
        raise HTTPException(status_code=exc.status_code, detail=str(exc))


def _has_any_permission(identity: dict, action: str) -> bool:
    client = identity["client"]
    access = client.get("project_access") or (client.get("permissions") or {}).get("project_access") or {}
    permissions = {"project_access": access}
    try:
        if project_access.is_allowed(permissions, "", action):
            return True
        return any(project_access.is_allowed(permissions, str(rule.get("path", "")), action)
                   for rule in access.get("rules", []))
    except (ValueError, TypeError):
        return False


def _status(identity: dict) -> dict:
    share, client = identity["share"], identity["client"]
    permissions = {"project_access": client.get("project_access") or (client.get("permissions") or {}).get("project_access") or {}}
    def allowed(action: str) -> bool:
        try:
            return project_access.is_allowed(permissions, "", action)
        except ValueError:
            return False
    perms = client.get("permissions") or {}
    return {
        "share_id": share.get("id"),
        "share_name": share.get("name") or Path(share["folder"]).name,
        "project_root_label": Path(share["folder"]).name,
        "read_enabled": allowed("read"),
        "write_enabled": bool(allowed("write") and share.get("workspace_write_enabled")),
        "upload_enabled": bool(allowed("upload") and share.get("workspace_write_enabled")),
        "download_enabled": allowed("download"),
        "cli_enabled": False,
        "ide_enabled": bool(share.get("ide_enabled") and perms.get("ide")),
        "git_permissions": {"git_stage": False, "git_commit": False, "git_push": False},
        "computer_use_enabled": False,
        "tunnel_enabled": False,
    }


def _tree(identity: dict, relative: str, depth: int) -> dict:
    if not 1 <= depth <= MAX_TREE_DEPTH:
        raise HTTPException(status_code=400, detail="depth must be between 1 and 5.")
    try:
        result = workspace_fs.list_directory(identity["share"], relative, depth=depth)
    except workspace_fs.WorkspaceError as exc:
        raise HTTPException(status_code=exc.status_code, detail=str(exc))
    permissions = {"project_access": identity["client"].get("project_access") or (identity["client"].get("permissions") or {}).get("project_access") or {}}
    visible = []
    for entry in result["entries"]:
        try:
            if project_access.is_allowed(permissions, entry["path"], "read"):
                visible.append(entry)
        except ValueError:
            continue
    return {"root": result["path"], "entries": visible, "truncated": result["truncated"]}


@router.get("/api/desktop/state")
def desktop_state(admin: str = Depends(core.admin_auth)):
    config = _config()
    shares = []
    for share in config.get("shares", []):
        safe = {k: v for k, v in share.items() if k not in {"password_hash", "clients"}}
        safe["clients"] = [
            {"id": c.get("id"), "name": c.get("name"), "permissions": c.get("permissions", {}),
             "project_access": c.get("project_access", {}), "created_at": c.get("created_at"),
             "last_used_at": c.get("last_used_at"), "revoked_at": c.get("revoked_at")}
            for c in share.get("clients", [])
        ]
        shares.append(safe)
    return {"shares": shares, "capabilities": {"sandbox": False, "remote_mcp": True, "workspace_api": True}}


@router.get("/api/desktop/audit")
def desktop_audit(limit: int = 100, admin: str = Depends(core.admin_auth)):
    limit = max(1, min(int(limit), 500))
    if not AUDIT_PATH.exists():
        return {"events": []}
    try:
        with AUDIT_PATH.open("r", encoding="utf-8") as stream:
            lines = list(deque(stream, maxlen=limit))
        events = []
        for line in lines:
            try:
                event = json.loads(line)
            except json.JSONDecodeError:
                continue
            # Audit records contain metadata only; never return tokens or file contents.
            events.append({key: event.get(key) for key in ("at", "share_id", "client_id", "action", "path", "outcome", "detail")})
        return {"events": events}
    except OSError:
        raise HTTPException(status_code=503, detail="Audit log is unavailable.")


def _record_access_request(identity: dict, path: str, permissions: list[str], reason: str) -> dict:
    config = _config()
    requests = config.setdefault("access_requests", [])
    client_id = identity["client"].get("id")
    share_id = identity["share"].get("id")
    for existing in requests:
        if (existing.get("status") == "pending" and existing.get("client_id") == client_id
                and existing.get("share_id") == share_id and existing.get("path", "") == path
                and existing.get("permissions") == permissions):
            return existing
    pending = [item for item in requests if item.get("status") == "pending"]
    if len(pending) >= 500:
        raise HTTPException(status_code=429, detail="Too many pending access requests; ask the owner to review the queue.")
    request_item = {
        "id": str(uuid.uuid4()), "share_id": share_id, "client_id": client_id,
        "client_name": identity["client"].get("name") or "AI client",
        "share_name": identity["share"].get("name") or Path(identity["share"]["folder"]).name,
        "path": path, "permissions": permissions, "reason": reason,
        "status": "pending", "created_at": core.now_iso(),
    }
    requests.append(request_item)
    # Keep the persistent queue bounded without discarding pending requests.
    if len(requests) > 1000:
        config["access_requests"] = pending + [item for item in requests if item.get("status") != "pending"][-500:]
    core.save_config(config)
    _audit(identity, "access_request_created", path, detail=json.dumps({"permissions": permissions, "reason": reason}))
    return request_item


@router.get("/api/desktop/access-requests")
def desktop_list_access_requests(status: str = "pending", admin: str = Depends(core.admin_auth)):
    config = _config()
    allowed = {"pending", "approved", "denied", "all"}
    if status not in allowed:
        raise HTTPException(status_code=400, detail="Unsupported access-request status.")
    rows = config.get("access_requests", [])
    if status != "all":
        rows = [item for item in rows if item.get("status") == status]
    return {"requests": rows[-500:]}


@router.post("/api/desktop/access-requests/{request_id}/decision")
async def desktop_decide_access_request(request_id: str, request: Request, admin: str = Depends(core.admin_auth)):
    data = await request.json()
    decision = data.get("decision") if isinstance(data, dict) else None
    if decision not in {"approve", "deny"}:
        raise HTTPException(status_code=400, detail="Decision must be approve or deny.")
    config = _config()
    item = next((row for row in config.get("access_requests", []) if row.get("id") == request_id), None)
    if not item:
        raise HTTPException(status_code=404, detail="Access request not found.")
    if item.get("status") != "pending":
        raise HTTPException(status_code=409, detail="Access request has already been decided.")
    share = next((row for row in config.get("shares", []) if row.get("id") == item.get("share_id")), None)
    client = next((row for row in (share or {}).get("clients", []) if row.get("id") == item.get("client_id")), None)
    if not share or not client or client.get("revoked_at"):
        raise HTTPException(status_code=409, detail="The requesting share or AI identity is no longer active.")
    if decision == "approve":
        requested = item.get("permissions") or []
        if any(value not in project_access.ACTIONS for value in requested):
            raise HTTPException(status_code=400, detail="The request contains an unsupported permission.")
        if any(value in {"write", "upload"} for value in requested) and not share.get("workspace_write_enabled", False):
            raise HTTPException(status_code=409, detail="Enable the share-level Workspace write switch before approving Write or Upload.")
        current = client.get("project_access") or (client.get("permissions") or {}).get("project_access") or {}
        access = project_access.validate_access_config(current)
        path = _safe_relative(str(item.get("path", "")), allow_root=True)
        if not path:
            if access.get("deny"):
                raise HTTPException(status_code=409, detail="An explicit project-root Deny must be removed by the owner first.")
            for permission in requested:
                access[permission] = True
        else:
            # Explicit deny at this path or an ancestor always wins; do not silently override it.
            effective = project_access.effective_permissions({"project_access": access}, path)
            if effective.get("deny"):
                raise HTTPException(status_code=409, detail="An explicit Deny applies to this path. The owner must remove it before approval.")
            rule = next((row for row in access["rules"] if row.get("path") == path), None)
            if rule is None:
                rule = {"path": path}
                access["rules"].append(rule)
            for permission in requested:
                rule[permission] = True
        access = project_access.validate_access_config(access)
        client["project_access"] = access
        client.setdefault("permissions", {})["project_access"] = access
        item["status"] = "approved"
    else:
        item["status"] = "denied"
    item["decided_at"] = core.now_iso()
    item["decision"] = decision
    core.save_config(config)
    _audit({"share": share, "client": client}, "access_request_" + item["status"], item.get("path", ""),
           detail=json.dumps({"request_id": request_id, "permissions": item.get("permissions", [])}))
    return {"request": item, "project_access": client.get("project_access")}


# Admin share creation is implemented by main.py; do not register a duplicate route.
async def desktop_create_share(request: Request, admin: str = Depends(core.admin_auth)):
    data = await request.json()
    folder = Path(str(data.get("folder", ""))).resolve()
    workspace_root = Path(os.environ.get("SF2AIS_WORKSPACE_ROOT") or Path.home()).expanduser().resolve()
    try:
        folder.relative_to(workspace_root)
    except ValueError:
        raise HTTPException(status_code=400, detail="Project shares must be inside the configured SF2AiS workspace root.")
    if folder == workspace_root and data.get("allow_workspace_root") is not True:
        raise HTTPException(status_code=400, detail="Sharing the entire configured workspace root requires explicit owner approval.")
    folder.mkdir(parents=True, exist_ok=True)
    config = _config()
    share = {
        "id": str(uuid.uuid4()), "name": folder.name, "folder": str(folder),
        "username": "mcp-" + secrets.token_hex(6), "password_hash": core.bcrypt.hash(secrets.token_urlsafe(48)),
        "last_seen": None, "clients": [], "workspace_write_enabled": bool(data.get("workspace_write_enabled", False)),
        "cli_enabled": False, "ide_enabled": bool(data.get("ide_enabled", False)),
        "tunnel_enabled": False, "computer_use_enabled": False,
        "computer_use_observe_enabled": False, "computer_use_control_enabled": False,
    }
    config.setdefault("shares", []).append(share)
    core.save_config(config)
    return {"share": {k: v for k, v in share.items() if k not in {"password_hash", "username"}}}


# Admin share updates are implemented by main.py; do not register a duplicate route.
async def desktop_patch_share(share_id: str, request: Request, admin: str = Depends(core.admin_auth)):
    data = await request.json()
    allowed = {"workspace_write_enabled", "cli_enabled", "ide_enabled", "tunnel_enabled", "computer_use_enabled",
               "computer_use_observe_enabled", "computer_use_control_enabled"}
    if set(data) - allowed:
        raise HTTPException(status_code=400, detail="Unsupported share setting.")
    config = _config()
    share = next((s for s in config.get("shares", []) if s.get("id") == share_id), None)
    if not share:
        raise HTTPException(status_code=404, detail="Share not found.")
    for key, value in data.items():
        share[key] = bool(value)
    # Never allow remote host CLI, tunnels or computer control through this API.
    share["cli_enabled"] = False
    share["tunnel_enabled"] = False
    share["computer_use_enabled"] = False
    share["computer_use_observe_enabled"] = False
    share["computer_use_control_enabled"] = False
    core.save_config(config)
    return {"share_id": share_id, "settings": {k: share.get(k) for k in allowed}}


# Admin client creation is implemented by main.py; do not register a duplicate route.
async def desktop_create_client(share_id: str, request: Request, admin: str = Depends(core.admin_auth)):
    data = await request.json()
    config = _config()
    share = next((s for s in config.get("shares", []) if s.get("id") == share_id), None)
    if not share:
        raise HTTPException(status_code=404, detail="Share not found.")
    token = secrets.token_urlsafe(48)
    client = {
        "id": str(uuid.uuid4()), "name": str(data.get("name") or "SF2AiS client")[:100],
        "token_hash": hashlib.sha256(token.encode()).hexdigest(), "created_at": core.now_iso(),
        "last_used_at": None, "revoked_at": None,
        "permissions": {
            "cli": False, "ide": False, "git_stage": False, "git_commit": False, "git_push": False,
            "tunnel": False, "computer_use": False, "computer_use_observe": False, "computer_use_control": False,
        },
        "project_access": {"read": True, "write": False, "upload": False, "download": True, "deny": False, "rules": []},
    }
    # No remote CLI, tunnel or computer-use scopes are granted.
    share.setdefault("clients", []).append(client)
    core.save_config(config)
    return {"client": {"id": client["id"], "name": client["name"], "permissions": client["permissions"]}, "token": token}


@router.patch("/api/desktop/shares/{share_id}/clients/{client_id}/project-access")
async def desktop_patch_project_access(share_id: str, client_id: str, request: Request, admin: str = Depends(core.admin_auth)):
    data = await request.json()
    if not isinstance(data, dict) or set(data) != {"project_access"}:
        raise HTTPException(status_code=400, detail="Supply only a project_access permission object.")
    try:
        access = project_access.validate_access_config(data["project_access"])
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    config = _config()
    share = next((s for s in config.get("shares", []) if s.get("id") == share_id), None)
    client = next((c for c in (share or {}).get("clients", []) if c.get("id") == client_id), None)
    if not client or client.get("revoked_at"):
        raise HTTPException(status_code=404, detail="Active client not found.")
    client.setdefault("permissions", {})["project_access"] = access
    client["project_access"] = access
    core.save_config(config)
    return {"project_access": access}


# Admin client revocation is implemented by main.py; do not register a duplicate route.
def desktop_revoke_client(share_id: str, client_id: str, admin: str = Depends(core.admin_auth)):
    config = _config()
    share = next((s for s in config.get("shares", []) if s.get("id") == share_id), None)
    client = next((c for c in (share or {}).get("clients", []) if c.get("id") == client_id), None)
    if not client:
        raise HTTPException(status_code=404, detail="Client not found.")
    client["revoked_at"] = core.now_iso()
    client["token_hash"] = secrets.token_hex(32)
    core.save_config(config)
    return {"client_id": client_id, "revoked": True}


# Existing authenticated REST route is implemented by main.py; do not register a duplicate. @router.get("/api/workspace/status")
def workspace_status(identity: dict = Depends(client_auth)):
    _permission(identity, "read")
    _audit(identity, "status")
    return _status(identity)


# Existing authenticated REST route is implemented by main.py; do not register a duplicate. @router.get("/api/workspace/tree")
def workspace_tree(path: str = "", depth: int = 2, identity: dict = Depends(client_auth)):
    _permission(identity, "read", path)
    result = _tree(identity, path, depth)
    _audit(identity, "list_directory", path)
    return result


# Existing authenticated REST route is implemented by main.py; do not register a duplicate. @router.get("/api/workspace/file")
def workspace_read_file(path: str, identity: dict = Depends(client_auth)):
    _permission(identity, "read", path)
    try:
        result = workspace_fs.read_text_file(identity["share"], path)
    except workspace_fs.WorkspaceError as exc:
        raise HTTPException(status_code=exc.status_code, detail=str(exc))
    if result["size"] > MAX_TEXT_BYTES:
        raise HTTPException(status_code=413, detail="Text file exceeds the 1 MB read limit.")
    _audit(identity, "read_file", path)
    return result


# Existing authenticated REST route is implemented by main.py; do not register a duplicate. @router.put("/api/workspace/file")
async def workspace_write_file(request: Request, identity: dict = Depends(client_auth)):
    data = await request.json()
    path = str(data.get("path", ""))
    content = data.get("content")
    if not isinstance(content, str) or len(content.encode("utf-8")) > MAX_TEXT_BYTES:
        raise HTTPException(status_code=413, detail="UTF-8 content must not exceed 1 MB.")
    _permission(identity, "write", path)
    try:
        result = workspace_fs.write_text_file(identity["share"], path, content)
    except workspace_fs.WorkspaceError as exc:
        raise HTTPException(status_code=exc.status_code, detail=str(exc))
    _audit(identity, "write_file", path)
    return {"path": path, "size": result["size"], "written": True}


# Existing authenticated REST route is implemented by main.py; do not register a duplicate. @router.post("/api/workspace/directory")
async def workspace_create_directory(request: Request, identity: dict = Depends(client_auth)):
    data = await request.json()
    path = str(data.get("path", ""))
    _permission(identity, "write", path)
    try:
        result = workspace_fs.create_directory(identity["share"], path)
    except workspace_fs.WorkspaceError as exc:
        raise HTTPException(status_code=exc.status_code, detail=str(exc))
    _audit(identity, "create_directory", path)
    return result


# Existing authenticated REST route is implemented by main.py; do not register a duplicate. @router.post("/api/workspace/move")
async def workspace_move(request: Request, identity: dict = Depends(client_auth)):
    data = await request.json()
    source_rel, dest_rel = str(data.get("source", "")), str(data.get("destination", ""))
    _permission(identity, "write", source_rel)
    _permission(identity, "write", dest_rel)
    try:
        result = workspace_fs.move_path(identity["share"], source_rel, dest_rel)
    except workspace_fs.WorkspaceError as exc:
        raise HTTPException(status_code=exc.status_code, detail=str(exc))
    _audit(identity, "move_path", source_rel + " -> " + dest_rel)
    return result


# Existing authenticated REST route is implemented by main.py; do not register a duplicate. @router.get("/api/workspace/download")
def workspace_download(path: str, identity: dict = Depends(client_auth)):
    _permission(identity, "download", path)
    target = _resolve(identity, path)
    if not target.is_file():
        raise HTTPException(status_code=404, detail="File not found.")
    if target.stat().st_size > MAX_BINARY_BYTES:
        raise HTTPException(status_code=413, detail="File exceeds the 2 MB download limit.")
    _audit(identity, "download_file", path)
    return FileResponse(target, filename=target.name, media_type=guess_type(str(target))[0] or "application/octet-stream")


# Existing authenticated REST route is implemented by main.py; do not register a duplicate. @router.post("/api/workspace/upload")
async def workspace_upload(request: Request, identity: dict = Depends(client_auth)):
    form = await request.form()
    path = str(form.get("path") or "")
    file = form.get("file")
    if file is None or not hasattr(file, "read") or not getattr(file, "filename", None):
        raise HTTPException(status_code=400, detail="Multipart field file is required.")
    filename = Path(file.filename).name
    if not path:
        raise HTTPException(status_code=400, detail="A relative destination path is required.")
    if PurePosixPath(path.replace(chr(92), "/")).name != filename:
        path = str(PurePosixPath(path.replace(chr(92), "/")).parent / filename)
    _permission(identity, "upload", path)
    data = await file.read(MAX_BINARY_BYTES + 1)
    if not data or len(data) > MAX_BINARY_BYTES:
        raise HTTPException(status_code=413, detail="Upload must be between 1 byte and 2 MB.")
    try:
        result = workspace_fs.write_binary_file(identity["share"], path, data)
    except workspace_fs.WorkspaceError as exc:
        raise HTTPException(status_code=exc.status_code, detail=str(exc))
    _audit(identity, "upload_file", path)
    return {"path": path, "size": result["size"], "uploaded": True}


# Existing authenticated REST route is implemented by main.py; do not register a duplicate. @router.get("/api/ide/status")
def ide_status(identity: dict = Depends(client_auth)):
    _audit(identity, "ide_status")
    return {"enabled": bool(identity["share"].get("ide_enabled") and identity["client"].get("permissions", {}).get("ide")), "host_terminal": False}


# Existing authenticated REST route is implemented by main.py; do not register a duplicate. @router.get("/api/capabilities/system")
def system_capabilities(identity: dict = Depends(client_auth)):
    _audit(identity, "capability_status")
    return {"computer_use": False, "screen_capture": False, "keyboard_control": False, "mouse_control": False, "host_process_execution": False}


def _mcp_error(request_id, code: int, message: str):
    return {"jsonrpc": "2.0", "id": request_id, "error": {"code": code, "message": message}}


@router.post("/mcp")
async def remote_mcp(request: Request, identity: dict = Depends(client_auth)):
    try:
        message = await request.json()
    except Exception:
        raise HTTPException(status_code=400, detail="Expected a JSON-RPC request.")
    if not isinstance(message, dict) or message.get("jsonrpc") != "2.0" or not isinstance(message.get("method"), str):
        return JSONResponse(_mcp_error(message.get("id") if isinstance(message, dict) else None, -32600, "Invalid JSON-RPC request."), status_code=400)
    request_id = message.get("id")
    method = message["method"]
    if method.startswith("notifications/"):
        return JSONResponse({}, status_code=202)
    if method == "initialize":
        _audit(identity, "mcp_initialize")
        return {"jsonrpc": "2.0", "id": request_id, "result": {
            "protocolVersion": message.get("params", {}).get("protocolVersion", "2025-06-18"),
            "capabilities": {"tools": {"listChanged": False}},
            "serverInfo": {"name": "sf2ais-remote", "version": "1.0.0"},
        }}
    if method == "ping":
        return {"jsonrpc": "2.0", "id": request_id, "result": {}}
    if method == "tools/list":
        _permission(identity, "read")
        _audit(identity, "mcp_tools_list")
        current = _status(identity)
        tools = []
        for tool in READ_TOOLS:
            name = tool["name"]
            if name in WRITE_TOOL_NAMES:
                action = "upload" if name == "sf2ais_upload_file" else "write"
                if not identity["share"].get("workspace_write_enabled", False) or not _has_any_permission(identity, action):
                    continue
            if name == "sf2ais_download_file" and not _has_any_permission(identity, "download"):
                continue
            tools.append(tool)
        return {"jsonrpc": "2.0", "id": request_id, "result": {"tools": tools}}
    if method == "tools/call":
        params = message.get("params") or {}
        name, args = params.get("name"), params.get("arguments") or {}
        if name not in {tool["name"] for tool in READ_TOOLS} or not isinstance(args, dict):
            return {"jsonrpc": "2.0", "id": request_id, "result": {"isError": True, "content": [{"type": "text", "text": "Unknown tool or invalid arguments."}]}}
        try:
            if name == "sf2ais_request_access":
                _permission(identity, "read")
                raw_permissions = args.get("permissions")
                reason = str(args.get("reason", "")).strip()
                if (not isinstance(raw_permissions, list) or not raw_permissions
                        or any(not isinstance(value, str) for value in raw_permissions)):
                    raise HTTPException(status_code=400, detail="Request at least one valid permission.")
                requested = sorted(set(raw_permissions))
                if any(value not in project_access.ACTIONS for value in requested):
                    raise HTTPException(status_code=400, detail="Only read, write, upload and download may be requested.")
                if len(reason) < 10 or len(reason) > 500:
                    raise HTTPException(status_code=400, detail="Explain why access is needed in 10-500 characters.")
                path = _safe_relative(str(args.get("path", "")), allow_root=True)
                request_item = _record_access_request(identity, path, requested, reason)
                value = {"request_id": request_item["id"], "status": request_item["status"],
                         "path": path, "permissions": requested,
                         "message": "Your request is awaiting explicit owner approval in the SF2AiS desktop AI Monitor. No permission has been granted yet."}
            elif name == "sf2ais_project_status":
                _permission(identity, "read")
                value = _status(identity)
                _audit(identity, "mcp_status")
            elif name == "sf2ais_list_directory":
                _permission(identity, "read", str(args.get("path", "")))
                value = _tree(identity, str(args.get("path", "")), int(args.get("depth", 2)))
                _audit(identity, "mcp_list_directory", str(args.get("path", "")))
            elif name == "sf2ais_read_file":
                _permission(identity, "read", str(args.get("path", "")))
                target = _resolve(identity, str(args.get("path", "")))
                if not target.is_file() or target.stat().st_size > MAX_TEXT_BYTES:
                    raise HTTPException(status_code=404, detail="File not found or exceeds the text-read limit.")
                value = {"path": str(args["path"]), "content": target.read_text(encoding="utf-8")}
                _audit(identity, "mcp_read_file", str(args["path"]))
            elif name == "sf2ais_search_project":
                _permission(identity, "read")
                query = str(args.get("query", "")).casefold()
                if not query or len(query) > 200:
                    raise HTTPException(status_code=400, detail="Search query must be 1-200 characters.")
                root_rel = str(args.get("path", ""))
                tree = _tree(identity, root_rel, MAX_TREE_DEPTH)
                selected = [e for e in tree["entries"] if e["type"] == "file"][:min(int(args.get("max_files", 50)), 100)]
                matches = []
                for entry in selected:
                    if args.get("search_type", "content") == "files":
                        if query in entry["path"].casefold():
                            matches.append({"path": entry["path"]})
                    else:
                        p = _resolve(identity, entry["path"])
                        if p.stat().st_size <= 256_000:
                            try:
                                for n, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
                                    if query in line.casefold():
                                        matches.append({"path": entry["path"], "line": n, "text": line[:1000]})
                                        if len(matches) >= min(int(args.get("max_results", 50)), 100):
                                            break
                            except (UnicodeDecodeError, OSError):
                                continue
                    if len(matches) >= min(int(args.get("max_results", 50)), 100):
                        break
                value = {"matches": matches, "match_count": len(matches), "truncated": tree["truncated"]}
                _audit(identity, "mcp_search", root_rel)
            elif name == "sf2ais_write_file":
                _permission(identity, "write", str(args.get("path", "")))
                content = args.get("content")
                if not isinstance(content, str) or len(content.encode("utf-8")) > MAX_TEXT_BYTES:
                    raise HTTPException(status_code=413, detail="File content exceeds the 1 MB limit.")
                rel = str(args.get("path", ""))
                try:
                    result = workspace_fs.write_text_file(identity["share"], rel, content)
                except workspace_fs.WorkspaceError as exc:
                    raise HTTPException(status_code=exc.status_code, detail=str(exc))
                value = {"path": rel, "written": True, "size": result["size"]}
                _audit(identity, "mcp_write_file", rel)
            elif name == "sf2ais_create_directory":
                _permission(identity, "write", str(args.get("path", "")))
                rel = str(args.get("path", ""))
                try:
                    value = workspace_fs.create_directory(identity["share"], rel)
                except workspace_fs.WorkspaceError as exc:
                    raise HTTPException(status_code=exc.status_code, detail=str(exc))
                _audit(identity, "mcp_create_directory", rel)
            elif name == "sf2ais_move_path":
                _permission(identity, "write", str(args.get("source", "")))
                src_rel, dst_rel = str(args.get("source", "")), str(args.get("destination", ""))
                _permission(identity, "write", dst_rel)
                source_path = _resolve(identity, src_rel)
                if source_path.is_dir():
                    raise HTTPException(status_code=403, detail="AI client identities may move files, not directories.")
                try:
                    value = workspace_fs.move_path(identity["share"], src_rel, dst_rel)
                except workspace_fs.WorkspaceError as exc:
                    raise HTTPException(status_code=exc.status_code, detail=str(exc))
                _audit(identity, "mcp_move_path", src_rel + " -> " + dst_rel)
            elif name == "sf2ais_download_file":
                _permission(identity, "download", str(args.get("path", "")))
                rel = str(args.get("path", ""))
                target = _resolve(identity, rel)
                if not target.is_file() or target.stat().st_size > MAX_BINARY_BYTES:
                    raise HTTPException(status_code=404, detail="File not found or exceeds the download limit.")
                value = {"path": rel, "content_base64": __import__("base64").b64encode(target.read_bytes()).decode("ascii")}
                _audit(identity, "mcp_download_file", rel)
            elif name == "sf2ais_upload_file":
                _permission(identity, "upload", str(args.get("path", "")))
                rel = str(args.get("path", ""))
                encoded = str(args.get("content_base64", ""))
                try:
                    data = __import__("base64").b64decode(encoded, validate=True)
                except Exception:
                    raise HTTPException(status_code=400, detail="content_base64 must be valid base64.")
                if not data or len(data) > MAX_BINARY_BYTES:
                    raise HTTPException(status_code=413, detail="Upload must be between 1 byte and 2 MB.")
                filename = Path(str(args.get("filename") or Path(rel).name)).name
                if filename in ("", ".", ".."):
                    raise HTTPException(status_code=400, detail="Invalid upload filename.")
                parent_rel = str(PurePosixPath(rel).parent)
                final_rel = filename if parent_rel == "." else parent_rel + "/" + filename
                _permission(identity, "upload", final_rel)
                try:
                    result = workspace_fs.write_binary_file(identity["share"], final_rel, data)
                except workspace_fs.WorkspaceError as exc:
                    raise HTTPException(status_code=exc.status_code, detail=str(exc))
                value = {"path": final_rel, "size": result["size"], "uploaded": True}
                _audit(identity, "mcp_upload_file", final_rel)
            else:
                raise HTTPException(status_code=404, detail="Unknown MCP tool.")
            text_value = value if isinstance(value, str) else json.dumps(value, ensure_ascii=False)
            return {"jsonrpc": "2.0", "id": request_id, "result": {"content": [{"type": "text", "text": text_value}], "structuredContent": value}}
        except HTTPException as exc:
            _audit(identity, "mcp_tool", str(name), outcome="denied" if exc.status_code in (401, 403) else "error", detail=exc.detail)
            return {"jsonrpc": "2.0", "id": request_id, "result": {"isError": True, "content": [{"type": "text", "text": str(exc.detail)}]}}
        except Exception as exc:
            _audit(identity, "mcp_tool", str(name), outcome="error", detail=type(exc).__name__)
            return {"jsonrpc": "2.0", "id": request_id, "result": {"isError": True, "content": [{"type": "text", "text": "SF2AiS tool failed safely: " + type(exc).__name__}]}}
    return JSONResponse(_mcp_error(request_id, -32601, "Method not found: " + method), status_code=404)
