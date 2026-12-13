import readline from "node:readline";
import { spawnSync } from "node:child_process";
import path from "node:path";
import { fileURLToPath } from "node:url";

const VERSION = "0.2.0";
const ROOT = path.dirname(fileURLToPath(import.meta.url));
const BASE_URL = process.env.SF2AIS_BASE_URL || "http://127.0.0.1:8000";
const TEST_MODE = process.env.SF2AIS_MCP_TEST_MODE === "1";
const MAX_TEXT_BYTES = 1_000_000;
const MAX_BINARY_BYTES = 2_000_000;
const REQUEST_TIMEOUT_MS = 20_000;

function isLoopback(hostname) {
  const host = String(hostname || "").toLowerCase().replace(/^\[|\]$/g, "");
  return host === "127.0.0.1" || host === "::1" || host === "localhost";
}

function resolveBaseUrl(value) {
  const url = new URL(value);
  if (!["http:", "https:"].includes(url.protocol) || url.username || url.password) {
    throw new Error("SF2AiS base URL must be an HTTP(S) URL without embedded credentials.");
  }
  if (!isLoopback(url.hostname) && !(process.env.SF2AIS_ALLOW_REMOTE === "1" && url.protocol === "https:")) {
    throw new Error("Remote SF2AiS URLs are disabled. Use loopback or explicitly configure an HTTPS endpoint.");
  }
  if (url.pathname !== "/" || url.search || url.hash) {
    throw new Error("SF2AiS base URL must contain only the server origin.");
  }
  return url;
}

function loadToken() {
  if (TEST_MODE) {
    const testToken = process.env.SF2AIS_TEST_TOKEN || "";
    if (testToken.length < 8) throw new Error("Test mode requires SF2AIS_TEST_TOKEN.");
    return testToken;
  }

  const script = path.join(ROOT, "read-token.ps1");
  const result = spawnSync("powershell.exe", [
    "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", script
  ], {
    encoding: "utf8",
    windowsHide: true,
    timeout: 8_000,
    maxBuffer: 16_384
  });
  if (result.error || result.status !== 0) {
    throw new Error("No SF2AiS client token is available. Run store-token.ps1 after creating a dedicated client token in SF2AiS.");
  }
  const token = String(result.stdout || "").trim();
  if (token.length < 32 || /[\r\n]/.test(token)) {
    throw new Error("The stored SF2AiS client token is invalid.");
  }
  return token;
}

const BASE = resolveBaseUrl(BASE_URL);
const TOKEN = loadToken();

function relativePath(value, allowRoot = false) {
  if (typeof value !== "string" || value.length > 500 || value.includes("\0")) {
    throw new Error("Project path must be a relative string of at most 500 characters.");
  }
  const normalised = value.replace(/\\/g, "/").replace(/^\.\/+/, "");
  if (!normalised && allowRoot) return "";
  if (!normalised || normalised.startsWith("/") || /^[A-Za-z]:/.test(normalised)) {
    throw new Error("Project path must be relative to the SF2AiS share root.");
  }
  const segments = normalised.split("/");
  if (segments.some((part) => !part || part === "." || part === ".." || part.includes(":"))) {
    throw new Error("Project path contains an invalid segment.");
  }
  return normalised;
}

function requiredString(value, label, maxLength = 500) {
  if (typeof value !== "string" || !value.trim() || value.length > maxLength) {
    throw new Error(label + " must be a non-empty string of at most " + maxLength + " characters.");
  }
  return value;
}

function gitRepoQuery(args) {
  const repoPath = args.repo_path ? relativePath(args.repo_path, false) : "";
  return repoPath ? "?" + new URLSearchParams({ repo_path: repoPath }) : "";
}

async function apiRequest(route, options = {}) {
  const url = new URL(route, BASE);
  if (url.origin !== BASE.origin) throw new Error("Refusing an API request outside the configured SF2AiS origin.");
  const headers = {
    "Accept": "application/json",
    "X-Sf2AiS-Token": TOKEN,
    ...(options.headers || {})
  };
  let body = options.body;
  if (body !== undefined && !(body instanceof FormData)) {
    headers["Content-Type"] = "application/json";
    body = JSON.stringify(body);
  }
  let response;
  try {
    response = await fetch(url, {
      method: options.method || "GET",
      headers,
      body,
      signal: AbortSignal.timeout(options.timeoutMs || REQUEST_TIMEOUT_MS)
    });
  } catch (error) {
    throw new Error("SF2AiS API is unavailable: " + String(error.message || error).slice(0, 240));
  }

  if (!response.ok) {
    let detail = "HTTP " + response.status;
    try {
      const payload = await response.json();
      detail = String(payload.detail || payload.message || detail);
    } catch {
      try { detail = (await response.text()).slice(0, 400); } catch {}
    }
    throw new Error("SF2AiS rejected the request (" + response.status + "): " + detail);
  }

  if (options.responseType === "bytes") {
    const data = Buffer.from(await response.arrayBuffer());
    if (data.length > MAX_BINARY_BYTES) throw new Error("Downloaded file exceeds the 2 MB MCP transfer limit.");
    return {
      contentDisposition: response.headers.get("content-disposition") || "",
      contentType: response.headers.get("content-type") || "application/octet-stream",
      size: data.length,
      base64: data.toString("base64")
    };
  }

  const contentType = response.headers.get("content-type") || "";
  if (contentType.includes("application/json")) return response.json();
  return response.text();
}

function textResponse(value) {
  const text = typeof value === "string" ? value : JSON.stringify(value, null, 2);
  return { content: [{ type: "text", text }], structuredContent: value };
}

function errorResponse(error) {
  return {
    isError: true,
    content: [{ type: "text", text: String(error.message || error).slice(0, 1200) }]
  };
}

const toolDefinitions = [
  {
    name: "sf2ais_project_status",
    description: "Read the status and granted capabilities of this authenticated SF2AiS project share.",
    inputSchema: { type: "object", properties: {}, additionalProperties: false }
  },
  {
    name: "sf2ais_list_directory",
    description: "List a directory inside the authenticated SF2AiS project share. Paths are relative to the share root; SF2AiS enforces identity permissions.",
    inputSchema: {
      type: "object",
      properties: {
        path: { type: "string", description: "Relative project path; empty string means the share root." },
        depth: { type: "integer", minimum: 1, maximum: 5, default: 2 }
      },
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_search_project",
    description: "Search project file paths or UTF-8 file contents through the scoped SF2AiS API. Search is literal and bounded by file/result limits; protected paths are filtered server-side.",
    inputSchema: {
      type: "object",
      properties: {
        query: { type: "string", minLength: 1, maxLength: 200 },
        search_type: { type: "string", enum: ["files", "content"], default: "content" },
        path: { type: "string", description: "Optional relative directory root." },
        file_pattern: { type: "string", description: "Optional filename filter such as *.rs or *.md." },
        max_files: { type: "integer", minimum: 1, maximum: 100, default: 50 },
        max_results: { type: "integer", minimum: 1, maximum: 100, default: 50 },
        context_lines: { type: "integer", minimum: 0, maximum: 3, default: 1 }
      },
      required: ["query"],
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_read_file",
    description: "Read a UTF-8 text file inside the authenticated project share. Protected files and paths are denied by SF2AiS.",
    inputSchema: {
      type: "object",
      properties: { path: { type: "string", description: "Relative path to the text file." } },
      required: ["path"],
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_write_file",
    description: "Create or replace a UTF-8 text file inside the authenticated project share. Requires the identity's Write permission and the share-level Workspace write gate.",
    inputSchema: {
      type: "object",
      properties: {
        path: { type: "string" },
        content: { type: "string", description: "UTF-8 file contents; maximum 1 MB." }
      },
      required: ["path", "content"],
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_create_directory",
    description: "Create a directory inside the authenticated project share. Requires Write permission.",
    inputSchema: {
      type: "object",
      properties: { path: { type: "string" } },
      required: ["path"],
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_move_path",
    description: "Move or rename a file or directory within the authenticated project share. This tool does not delete data and can move only within the authenticated share. Cross-share archive moves require a separately configured archive share.",
    inputSchema: {
      type: "object",
      properties: {
        source: { type: "string" },
        destination: { type: "string" }
      },
      required: ["source", "destination"],
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_download_file",
    description: "Download a file from the authenticated share as base64. Maximum transfer size is 2 MB; requires Download permission.",
    inputSchema: {
      type: "object",
      properties: { path: { type: "string" } },
      required: ["path"],
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_upload_file",
    description: "Upload a base64-encoded file to the authenticated share. Maximum transfer size is 2 MB; requires Upload permission and the share-level Workspace write gate.",
    inputSchema: {
      type: "object",
      properties: {
        path: { type: "string" },
        content_base64: { type: "string" },
        filename: { type: "string" }
      },
      required: ["path", "content_base64"],
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_git_status",
    description: "Read Git branch and working-tree status for this share or a validated nested repository_path. Protected paths are excluded by SF2AiS.",
    inputSchema: { type: "object", properties: { repo_path: { type: "string", maxLength: 500, description: "Optional repository directory relative to the share root." } }, additionalProperties: false }
  },
  {
    name: "sf2ais_git_diff",
    description: "Read the current unstaged Git diff. Optionally scope to a relative file path.",
    inputSchema: {
      type: "object",
      properties: {
        path: { type: "string" },
        repo_path: { type: "string", maxLength: 500, description: "Optional repository directory relative to the share root." }
      },
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_git_log",
    description: "Read recent Git commits for this share.",
    inputSchema: {
      type: "object",
      properties: {
        limit: { type: "integer", minimum: 1, maximum: 50, default: 20 },
        repo_path: { type: "string", maxLength: 500, description: "Optional repository directory relative to the share root." }
      },
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_git_branches",
    description: "Read local and remote branch metadata without changing checkout state.",
    inputSchema: { type: "object", properties: { repo_path: { type: "string", maxLength: 500 } }, additionalProperties: false }
  },
  {
    name: "sf2ais_git_staged",
    description: "Read staged paths and their patch before committing.",
    inputSchema: { type: "object", properties: { repo_path: { type: "string", maxLength: 500 } }, additionalProperties: false }
  },
  {
    name: "sf2ais_git_stage",
    description: "Stage explicit project-relative file paths. Requires confirm='STAGE', the Git stage capability and Write permission.",
    inputSchema: {
      type: "object",
      properties: {
        repo_path: { type: "string", maxLength: 500, description: "Optional repository directory relative to the share root." },
        paths: { type: "array", minItems: 1, maxItems: 100, items: { type: "string" } },
        confirm: { type: "string", enum: ["STAGE"] }
      },
      required: ["paths", "confirm"],
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_git_commit",
    description: "Commit already-staged changes. Requires confirm='COMMIT' and the Git commit capability.",
    inputSchema: {
      type: "object",
      properties: {
        repo_path: { type: "string", maxLength: 500, description: "Optional repository directory relative to the share root." },
        message: { type: "string", minLength: 1, maxLength: 200 },
        confirm: { type: "string", enum: ["COMMIT"] }
      },
      required: ["message", "confirm"],
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_git_push",
    description: "Push the current HEAD to an existing HTTPS Git remote. Requires confirm='PUSH' and the Git push capability.",
    inputSchema: {
      type: "object",
      properties: {
        repo_path: { type: "string", maxLength: 500, description: "Optional repository directory relative to the share root." },
        remote: { type: "string", default: "origin" },
        branch: { type: "string" },
        confirm: { type: "string", enum: ["PUSH"] }
      },
      required: ["branch", "confirm"],
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_cli_run",
    description: "Run a command in SF2AiS's isolated Docker sandbox, mounted only to this project share. Only sh/bash are supported; this is not a host PowerShell/CMD terminal and has no outbound network. Requires confirm='RUN' and the CLI capability.",
    inputSchema: {
      type: "object",
      properties: {
        command: { type: "string", minLength: 1, maxLength: 20000 },
        cwd: { type: "string", maxLength: 500, default: "" },
        scope_path: { type: "string", maxLength: 500, default: "", description: "Optional share-relative directory to snapshot. The container can access only this directory and its descendants." },
        shell: { type: "string", enum: ["auto", "bash", "sh"], default: "auto" },
        confirm: { type: "string", enum: ["RUN"] }
      },
      required: ["command", "confirm"],
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_cli_job_status",
    description: "Read the status and bounded output of a previously started SF2AiS Docker-sandboxed CLI job.",
    inputSchema: {
      type: "object",
      properties: { job_id: { type: "string", minLength: 1, maxLength: 80 } },
      required: ["job_id"],
      additionalProperties: false
    }
  },
  {
    name: "sf2ais_cli_list_jobs",
    description: "List recent CLI jobs for this authenticated share.",
    inputSchema: { type: "object", properties: {}, additionalProperties: false }
  },
  {
    name: "sf2ais_ide_status",
    description: "Read whether scoped IDE file access is enabled for this share. Host terminal and arbitrary host process execution are not exposed.",
    inputSchema: { type: "object", properties: {}, additionalProperties: false }
  },
  {
    name: "sf2ais_computer_use_status",
    description: "Read this authenticated client's computer-use permissions and local provider status. Does not start capture or control input.",
    inputSchema: { type: "object", properties: {}, additionalProperties: false },
    annotations: { readOnlyHint: true, destructiveHint: false, idempotentHint: true }
  },
  {
    name: "sf2ais_computer_use_start_session",
    description: "Start an owner-scoped desktop session. Observation is the default. Mouse/keyboard control requires allow_control=true and the separate control_confirm='ENABLE_CONTROL' acknowledgement.",
    inputSchema: {
      type: "object",
      properties: {
        allow_control: { type: "boolean", default: false },
        confirm: { type: "string", enum: ["START"] },
        control_confirm: { type: "string", enum: ["ENABLE_CONTROL"] }
      },
      required: ["confirm"],
      additionalProperties: false
    },
    annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: false }
  },
  {
    name: "sf2ais_computer_use_observe",
    description: "Observe the approved desktop session: list apps/windows, inspect a window, capture a screenshot, or read screen size. Screenshots are returned as image content.",
    inputSchema: {
      type: "object",
      properties: {
        session_id: { type: "string", minLength: 40, maxLength: 64 },
        tool: { type: "string", enum: ["list_apps", "list_windows", "get_window_state", "get_desktop_state", "get_screen_size", "verify_state"], default: "get_desktop_state" },
        arguments: { type: "object", default: {} }
      },
      required: ["session_id"],
      additionalProperties: false
    },
    annotations: { readOnlyHint: true, destructiveHint: false, idempotentHint: true }
  },
  {
    name: "sf2ais_computer_use_action",
    description: "Perform one mouse/keyboard action in an approved desktop-control session. Every action requires confirm='ACTION'; the server also checks the client's control grant and session consent.",
    inputSchema: {
      type: "object",
      properties: {
        session_id: { type: "string", minLength: 40, maxLength: 64 },
        tool: { type: "string", enum: ["click", "double_click", "right_click", "type_text", "press_key", "hotkey", "scroll", "drag", "move_cursor"] },
        arguments: { type: "object" },
        confirm: { type: "string", enum: ["ACTION"] }
      },
      required: ["session_id", "tool", "arguments", "confirm"],
      additionalProperties: false
    },
    annotations: { readOnlyHint: false, destructiveHint: true, idempotentHint: false }
  },
  {
    name: "sf2ais_computer_use_end_session",
    description: "End this client's approved desktop session and release screen/input control.",
    inputSchema: {
      type: "object",
      properties: { session_id: { type: "string", minLength: 40, maxLength: 64 } },
      required: ["session_id"],
      additionalProperties: false
    },
    annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true }
  }
];
let activeToolDefinitions = toolDefinitions;

function filterToolsForPermissions(status) {
  const git = status.git_permissions || {};
  const readTools = new Set([
    "sf2ais_list_directory", "sf2ais_search_project", "sf2ais_read_file",
    "sf2ais_download_file", "sf2ais_git_status", "sf2ais_git_diff",
    "sf2ais_git_log", "sf2ais_git_branches", "sf2ais_git_staged"
  ]);
  const writeTools = new Set([
    "sf2ais_write_file", "sf2ais_create_directory", "sf2ais_move_path", "sf2ais_upload_file"
  ]);
  const cliTools = new Set(["sf2ais_cli_run", "sf2ais_cli_job_status", "sf2ais_cli_list_jobs"]);
  const observeTools = new Set(["sf2ais_computer_use_start_session", "sf2ais_computer_use_observe", "sf2ais_computer_use_end_session"]);
  const actionTools = new Set(["sf2ais_computer_use_action"]);
  return toolDefinitions.filter((tool) => {
    if (readTools.has(tool.name) && !status.read_enabled) return false;
    if (writeTools.has(tool.name) && !status.write_enabled) return false;
    if (cliTools.has(tool.name) && !status.cli_enabled) return false;
    if (tool.name === "sf2ais_git_stage" && (!status.write_enabled || !git.git_stage)) return false;
    if (tool.name === "sf2ais_git_commit" && !git.git_commit) return false;
    if (tool.name === "sf2ais_git_push" && !git.git_push) return false;
    if (observeTools.has(tool.name) && !(status.computer_use_enabled && status.computer_use_observe_enabled && status.cua_provider_available)) return false;
    if (actionTools.has(tool.name) && !(status.computer_use_enabled && status.computer_use_control_enabled && status.cua_provider_available)) return false;
    return true;
  });
}

async function searchProject(args) {
  const query = requiredString(args.query, "query", 200);
  const searchType = args.search_type || "content";
  if (!["files", "content"].includes(searchType)) throw new Error("search_type must be files or content.");
  const root = relativePath(args.path ?? "", true);
  const filePattern = String(args.file_pattern || "").trim().toLowerCase();
  const maxFiles = Number(args.max_files ?? 50);
  const maxResults = Number(args.max_results ?? 50);
  const contextLines = Number(args.context_lines ?? 1);
  if (!Number.isInteger(maxFiles) || maxFiles < 1 || maxFiles > 100) throw new Error("max_files must be from 1 to 100.");
  if (!Number.isInteger(maxResults) || maxResults < 1 || maxResults > 100) throw new Error("max_results must be from 1 to 100.");
  if (!Number.isInteger(contextLines) || contextLines < 0 || contextLines > 3) throw new Error("context_lines must be from 0 to 3.");

  const queryParams = new URLSearchParams({ path: root, depth: "5" });
  const tree = await apiRequest("/api/workspace/tree?" + queryParams);
  const allFiles = (tree.entries || []).filter((entry) => entry.type === "file");
  const matchingFiles = allFiles.filter((entry) => {
    if (!filePattern || filePattern === "*") return true;
    if (filePattern.startsWith("*.")) return String(entry.name).toLowerCase().endsWith(filePattern.slice(1));
    return String(entry.name).toLowerCase() === filePattern;
  });
  const selected = matchingFiles.slice(0, maxFiles);
  const matches = [];
  let searchedFiles = 0;
  let skippedFiles = 0;
  let totalBytesRead = 0;
  const maxSearchBytes = 10_000_000;
  const needle = query.toLocaleLowerCase();

  for (const entry of selected) {
    if (searchType === "files") {
      if (String(entry.path).toLocaleLowerCase().includes(needle)) {
        matches.push({ path: entry.path, type: "file" });
        if (matches.length >= maxResults) break;
      }
      continue;
    }
    if (typeof entry.size === "number" && entry.size > 2_097_152) {
      skippedFiles += 1;
      continue;
    }
    if (typeof entry.size === "number" && totalBytesRead + entry.size > maxSearchBytes) {
      skippedFiles += 1;
      continue;
    }
    try {
      const file = await apiRequest("/api/workspace/file?" + new URLSearchParams({ path: entry.path }));
      searchedFiles += 1;
      totalBytesRead += Number(file.size || entry.size || 0);
      const lines = String(file.content || "").split(/\r?\n/);
      for (let index = 0; index < lines.length; index += 1) {
        if (!lines[index].toLocaleLowerCase().includes(needle)) continue;
        const start = Math.max(0, index - contextLines);
        const end = Math.min(lines.length, index + contextLines + 1);
        matches.push({
          path: entry.path,
          line: index + 1,
          snippet: lines.slice(start, end).map((line, offset) => ({ line: start + offset + 1, text: line }))
        });
        if (matches.length >= maxResults) break;
      }
    } catch {
      skippedFiles += 1;
    }
    if (matches.length >= maxResults) break;
  }

  return {
    root,
    search_type: searchType,
    query,
    files_available: matchingFiles.length,
    files_considered: selected.length,
    files_searched: searchedFiles,
    files_skipped: skippedFiles,
    match_count: matches.length,
    matches,
    truncated: Boolean(tree.truncated) || matchingFiles.length > maxFiles || matches.length >= maxResults
  };
}

async function callTool(name, args) {
  switch (name) {
    case "sf2ais_project_status":
      return apiRequest("/api/workspace/status");
    case "sf2ais_list_directory": {
      const pathValue = relativePath(args.path ?? "", true);
      const depth = Number(args.depth ?? 2);
      if (!Number.isInteger(depth) || depth < 1 || depth > 5) throw new Error("depth must be an integer from 1 to 5.");
      const query = new URLSearchParams({ path: pathValue, depth: String(depth) });
      return apiRequest("/api/workspace/tree?" + query);
    }
    case "sf2ais_search_project":
      return searchProject(args);
    case "sf2ais_read_file": {
      const pathValue = relativePath(requiredString(args.path, "path"), false);
      return apiRequest("/api/workspace/file?" + new URLSearchParams({ path: pathValue }));
    }
    case "sf2ais_write_file": {
      const pathValue = relativePath(requiredString(args.path, "path"), false);
      if (typeof args.content !== "string") throw new Error("content must be a UTF-8 string.");
      const content = args.content;
      if (Buffer.byteLength(content, "utf8") > MAX_TEXT_BYTES) throw new Error("File content exceeds the 1 MB limit.");
      return apiRequest("/api/workspace/file", { method: "PUT", body: { path: pathValue, content } });
    }
    case "sf2ais_create_directory": {
      const pathValue = relativePath(requiredString(args.path, "path"), false);
      return apiRequest("/api/workspace/directory", { method: "POST", body: { path: pathValue } });
    }
    case "sf2ais_move_path": {
      const source = relativePath(requiredString(args.source, "source"), false);
      const destination = relativePath(requiredString(args.destination, "destination"), false);
      return apiRequest("/api/workspace/move", { method: "POST", body: { source, destination } });
    }
    case "sf2ais_download_file": {
      const pathValue = relativePath(requiredString(args.path, "path"), false);
      return apiRequest("/api/workspace/download?" + new URLSearchParams({ path: pathValue }), { responseType: "bytes" });
    }
    case "sf2ais_upload_file": {
      const pathValue = relativePath(requiredString(args.path, "path"), false);
      const encoded = requiredString(args.content_base64, "content_base64", Math.ceil(MAX_BINARY_BYTES * 4 / 3) + 8);
      const bytes = Buffer.from(encoded, "base64");
      if (!bytes.length || bytes.length > MAX_BINARY_BYTES || bytes.toString("base64").replace(/=+$/, "") !== encoded.replace(/=+$/, "")) {
        throw new Error("content_base64 must be valid base64 for a non-empty file no larger than 2 MB.");
      }
      const filename = String(args.filename || path.posix.basename(pathValue)).slice(0, 200);
      const form = new FormData();
      form.append("path", pathValue);
      form.append("file", new Blob([bytes]), filename);
      return apiRequest("/api/workspace/upload", { method: "POST", body: form });
    }
    case "sf2ais_git_status":
      return apiRequest("/api/workspace/git/status" + gitRepoQuery(args));
    case "sf2ais_git_diff": {
      const params = new URLSearchParams();
      if (args.path) params.set("path", relativePath(args.path, false));
      if (args.repo_path) params.set("repo_path", relativePath(args.repo_path, false));
      const query = params.size ? "?" + params.toString() : "";
      return apiRequest("/api/workspace/git/diff" + query);
    }
    case "sf2ais_git_log": {
      const limit = Number(args.limit ?? 20);
      if (!Number.isInteger(limit) || limit < 1 || limit > 50) throw new Error("limit must be an integer from 1 to 50.");
      const query = new URLSearchParams({ limit: String(limit) });
      if (args.repo_path) query.set("repo_path", relativePath(args.repo_path, false));
      return apiRequest("/api/workspace/git/log?" + query.toString());
    }
    case "sf2ais_git_branches":
      return apiRequest("/api/workspace/git/branches" + gitRepoQuery(args));
    case "sf2ais_git_staged":
      return apiRequest("/api/workspace/git/staged" + gitRepoQuery(args));
    case "sf2ais_git_stage": {
      if (args.confirm !== "STAGE") throw new Error("Explicit confirmation required: confirm='STAGE'.");
      if (!Array.isArray(args.paths) || args.paths.length < 1 || args.paths.length > 100) throw new Error("Provide between 1 and 100 file paths.");
      const paths = args.paths.map((item) => relativePath(requiredString(item, "path"), false));
      const repo_path = args.repo_path ? relativePath(args.repo_path, false) : "";
      return apiRequest("/api/workspace/git/stage", { method: "POST", body: { repo_path, paths, confirm: "STAGE" } });
    }
    case "sf2ais_git_commit": {
      if (args.confirm !== "COMMIT") throw new Error("Explicit confirmation required: confirm='COMMIT'.");
      const message = requiredString(args.message, "message", 200);
      const repo_path = args.repo_path ? relativePath(args.repo_path, false) : "";
      return apiRequest("/api/workspace/git/commit", { method: "POST", body: { repo_path, message, confirm: "COMMIT" } });
    }
    case "sf2ais_git_push": {
      if (args.confirm !== "PUSH") throw new Error("Explicit confirmation required: confirm='PUSH'.");
      const remote = String(args.remote || "origin");
      const branch = requiredString(args.branch, "branch", 128);
      const repo_path = args.repo_path ? relativePath(args.repo_path, false) : "";
      return apiRequest("/api/workspace/git/push", { method: "POST", body: { repo_path, remote, branch, confirm: "PUSH" } });
    }
    case "sf2ais_cli_run": {
      if (args.confirm !== "RUN") throw new Error("Explicit confirmation required: confirm='RUN'.");
      const command = requiredString(args.command, "command", 20_000);
      const cwd = args.cwd ? relativePath(args.cwd, true) : "";
      const scopePath = args.scope_path ? relativePath(args.scope_path, false) : "";
      const shell = args.shell || "auto";
      if (!["auto", "bash", "sh"].includes(shell)) throw new Error("Only the isolated sh/bash runner is supported.");
      return apiRequest("/cli/jobs", { method: "POST", body: { command, cwd, scope_path: scopePath, shell } });
    }
    case "sf2ais_cli_job_status": {
      const jobId = requiredString(args.job_id, "job_id", 80);
      if (!/^[0-9a-f-]{16,80}$/i.test(jobId)) throw new Error("job_id format is invalid.");
      return apiRequest("/cli/jobs/" + encodeURIComponent(jobId));
    }
    case "sf2ais_cli_list_jobs":
      return apiRequest("/cli/jobs");
    case "sf2ais_ide_status":
      return apiRequest("/api/ide/status");
    case "sf2ais_computer_use_status":
      return apiRequest("/api/computer-use/status");
    case "sf2ais_computer_use_start_session": {
      if (args.confirm !== "START") throw new Error("Explicit session confirmation required: confirm='START'.");
      const allowControl = Boolean(args.allow_control);
      if (allowControl && args.control_confirm !== "ENABLE_CONTROL") throw new Error("Desktop control requires the separate control_confirm='ENABLE_CONTROL' acknowledgement.");
      return apiRequest("/api/computer-use/sessions", { method: "POST", body: { confirm: "START", allow_control: allowControl } });
    }
    case "sf2ais_computer_use_observe": {
      const sessionId = requiredString(args.session_id, "session_id", 64);
      if (!/^sf2ais-[0-9a-f]{32}$/i.test(sessionId)) throw new Error("session_id format is invalid.");
      const allowed = new Set(["list_apps", "list_windows", "get_window_state", "get_desktop_state", "get_screen_size", "verify_state"]);
      const tool = args.tool || "get_desktop_state";
      if (!allowed.has(tool)) throw new Error("Only approved observation tools are available.");
      const toolArgs = args.arguments && typeof args.arguments === "object" && !Array.isArray(args.arguments) ? { ...args.arguments } : {};
      if ((tool === "get_desktop_state" || tool === "get_window_state") && !toolArgs.max_image_dimension) toolArgs.max_image_dimension = 1280;
      return apiRequest("/api/computer-use/sessions/" + encodeURIComponent(sessionId) + "/observe", { method: "POST", body: { tool, arguments: toolArgs } });
    }
    case "sf2ais_computer_use_action": {
      if (args.confirm !== "ACTION") throw new Error("Explicit confirmation required: confirm='ACTION'.");
      const sessionId = requiredString(args.session_id, "session_id", 64);
      if (!/^sf2ais-[0-9a-f]{32}$/i.test(sessionId)) throw new Error("session_id format is invalid.");
      const allowed = new Set(["click", "double_click", "right_click", "type_text", "press_key", "hotkey", "scroll", "drag", "move_cursor"]);
      if (!allowed.has(args.tool)) throw new Error("This desktop action is not exposed by SF2AiS.");
      if (!args.arguments || typeof args.arguments !== "object" || Array.isArray(args.arguments)) throw new Error("arguments must be an object.");
      return apiRequest("/api/computer-use/sessions/" + encodeURIComponent(sessionId) + "/action", { method: "POST", body: { tool: args.tool, arguments: args.arguments } });
    }
    case "sf2ais_computer_use_end_session": {
      const sessionId = requiredString(args.session_id, "session_id", 64);
      if (!/^sf2ais-[0-9a-f]{32}$/i.test(sessionId)) throw new Error("session_id format is invalid.");
      return apiRequest("/api/computer-use/sessions/" + encodeURIComponent(sessionId), { method: "DELETE" });
    }
    default:
      throw new Error("Unknown SF2AiS tool: " + name);
  }
}

function jsonRpcResult(id, result) {
  return { jsonrpc: "2.0", id, result };
}

function jsonRpcError(id, code, message) {
  return { jsonrpc: "2.0", id, error: { code, message } };
}

async function handleMessage(message) {
  if (!message || message.jsonrpc !== "2.0" || typeof message.method !== "string") return null;
  const id = message.id;
  if (message.method === "notifications/initialized" || message.method.startsWith("notifications/")) return null;
  if (message.method === "initialize") {
    return jsonRpcResult(id, {
      protocolVersion: message.params?.protocolVersion || "2025-06-18",
      capabilities: { tools: { listChanged: false } },
      serverInfo: { name: "sf2ais-local-tools", version: VERSION }
    });
  }
  if (message.method === "ping") return jsonRpcResult(id, {});
  if (message.method === "tools/list") return jsonRpcResult(id, { tools: activeToolDefinitions });
  if (message.method === "resources/list") return jsonRpcResult(id, { resources: [] });
  if (message.method === "prompts/list") return jsonRpcResult(id, { prompts: [] });
  if (message.method === "tools/call") {
    const name = message.params?.name;
    const args = message.params?.arguments || {};
    if (typeof name !== "string" || !args || typeof args !== "object" || Array.isArray(args)) {
      return jsonRpcResult(id, errorResponse(new Error("Invalid tool call arguments.")));
    }
    try {
      if (!activeToolDefinitions.some((tool) => tool.name === name)) {
        throw new Error("This tool is not enabled by the authenticated SF2AiS identity.");
      }
      const value = await callTool(name, args);
      if (name === "sf2ais_computer_use_observe" && value && Array.isArray(value.content)) {
        const content = value.content.filter((item) => item && typeof item === "object").map((item) => {
          if (item.type === "image" && typeof item.data === "string") return { type: "image", data: item.data, mimeType: item.mimeType || "image/png" };
          if (item.type === "text") return { type: "text", text: String(item.text || "") };
          return { type: "text", text: JSON.stringify(item).slice(0, 1200) };
        });
        return jsonRpcResult(id, { content });
      }
      return jsonRpcResult(id, textResponse(value));
    } catch (error) {
      return jsonRpcResult(id, errorResponse(error));
    }
  }
  return jsonRpcError(id, -32601, "Method not found: " + message.method);
}

async function main() {
  const status = await apiRequest("/api/workspace/status");
  let cuaStatus = null;
  try { cuaStatus = await apiRequest("/api/computer-use/status"); } catch {}
  const effectiveStatus = {
    ...status,
    cua_provider_available: Boolean(cuaStatus && cuaStatus.provider && cuaStatus.provider.available),
    computer_use_enabled: Boolean(status.computer_use_enabled && cuaStatus && cuaStatus.enabled),
    computer_use_observe_enabled: Boolean(status.computer_use_observe_enabled && cuaStatus && cuaStatus.observe_allowed),
    computer_use_control_enabled: Boolean(status.computer_use_control_enabled && cuaStatus && cuaStatus.control_allowed)
  };
  activeToolDefinitions = filterToolsForPermissions(effectiveStatus);
  process.stderr.write("[SF2AiS Local Tools] Connected to " + BASE.origin + "; authenticated project share ready. Enabled tools: " + activeToolDefinitions.length + ".\n");
  const input = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
  for await (const line of input) {
    if (!line.trim()) continue;
    let message;
    try {
      message = JSON.parse(line);
    } catch {
      process.stderr.write("[SF2AiS Local Tools] Ignored malformed JSON-RPC input.\n");
      continue;
    }
    try {
      const response = await handleMessage(message);
      if (response) process.stdout.write(JSON.stringify(response) + "\n");
    } catch (error) {
      if (message.id !== undefined) {
        process.stdout.write(JSON.stringify(jsonRpcError(message.id, -32603, String(error.message || error))) + "\n");
      }
    }
  }
}

main().catch((error) => {
  process.stderr.write("[SF2AiS Local Tools] Startup failed: " + String(error.message || error).slice(0, 500) + "\n");
  process.exitCode = 1;
});
