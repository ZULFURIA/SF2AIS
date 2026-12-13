import assert from "node:assert/strict";
import http from "node:http";
import { spawn } from "node:child_process";
import readline from "node:readline";
import { once } from "node:events";
import path from "node:path";
import { fileURLToPath } from "node:url";
import test from "node:test";

const ROOT = path.dirname(fileURLToPath(import.meta.url));
const SERVER = path.join(ROOT, "server.mjs");
const TEST_TOKEN = "unit-test-token-0123456789abcdef";
const state = { stageCalls: 0, commitCalls: 0, pushCalls: 0, writeCalls: 0, uploadCalls: 0, cliCalls: 0, requests: [], readEnabled: true, writeEnabled: true, cliEnabled: true, gitPermissions: { git_stage: true, git_commit: true, git_push: true } };

async function startMockApi() {
  const server = http.createServer(async (request, response) => {
    const chunks = [];
    for await (const chunk of request) chunks.push(chunk);
    const raw = Buffer.concat(chunks).toString("utf8");
    const url = new URL(request.url, "http://127.0.0.1");
    state.requests.push({ method: request.method, path: url.pathname, token: request.headers["x-sf2ais-token"] });

    if (request.headers["x-sf2ais-token"] !== TEST_TOKEN) {
      response.writeHead(401, { "content-type": "application/json" });
      response.end(JSON.stringify({ detail: "Invalid or revoked AI client token." }));
      return;
    }

    let payload = {};
    if (raw && (request.headers["content-type"] || "").includes("application/json")) {
      try { payload = JSON.parse(raw); } catch {}
    }

    response.setHeader("content-type", "application/json");
    if (url.pathname === "/api/workspace/status" && request.method === "GET") {
      response.end(JSON.stringify({
        workspace: true,
        read_enabled: state.readEnabled,
        write_enabled: state.writeEnabled,
        cli_enabled: state.cliEnabled,
        git_permissions: state.gitPermissions
      }));
      return;
    }
    if (url.pathname === "/api/computer-use/status" && request.method === "GET") {
      response.end(JSON.stringify({
        provider: { available: true, running: false },
        enabled: false,
        observe_allowed: false,
        control_allowed: false,
        session_start_requires_confirmation: true,
        exposed_tools: []
      }));
      return;
    }
    if (url.pathname === "/api/workspace/tree" && request.method === "GET") {
      response.end(JSON.stringify({ path: url.searchParams.get("path"), truncated: false, entries: [
        { name: "README.md", path: "README.md", type: "file", size: 40 },
        { name: "src", path: "src", type: "directory", size: null },
        { name: "main.py", path: "src/main.py", type: "file", size: 24 }
      ] }));
      return;
    }
    if (url.pathname === "/api/workspace/file" && request.method === "GET") {
      const filePath = url.searchParams.get("path");
      const content = filePath === "src/main.py" ? "def search(): pass" : "# Mock README";
      response.end(JSON.stringify({ path: filePath, content, size: Buffer.byteLength(content) }));
      return;
    }
    if (url.pathname === "/api/workspace/file" && request.method === "PUT") {
      state.writeCalls += 1;
      response.end(JSON.stringify({ path: payload.path, size: Buffer.byteLength(payload.content || "") }));
      return;
    }
    if (url.pathname === "/api/workspace/download" && request.method === "GET") {
      response.writeHead(200, { "content-type": "application/octet-stream", "content-disposition": "attachment; filename=sample.bin" });
      response.end(Buffer.from("abc"));
      return;
    }
    if (url.pathname === "/api/workspace/upload" && request.method === "POST") {
      state.uploadCalls += 1;
      response.end(JSON.stringify({ path: url.searchParams.get("path") || "Docs/upload.bin", size: 3 }));
      return;
    }
    if (url.pathname === "/api/workspace/git/commit" && request.method === "POST") {
      state.commitCalls += 1;
      response.end(JSON.stringify({ committed: true, commit: "abcd123" }));
      return;
    }
    if (url.pathname === "/api/workspace/git/push" && request.method === "POST") {
      state.pushCalls += 1;
      response.end(JSON.stringify({ pushed: true, remote: payload.remote, branch: payload.branch }));
      return;
    }
    if (url.pathname === "/api/workspace/git/stage" && request.method === "POST") {
      state.stageCalls += 1;
      response.end(JSON.stringify({ staged: payload.paths, output: "" }));
      return;
    }
    if (url.pathname === "/cli/jobs" && request.method === "POST") {
      state.cliCalls += 1;
      response.end(JSON.stringify({ job_id: "12345678-1234-1234-1234-123456789abc", status: "running" }));
      return;
    }
    if (url.pathname === "/cli/jobs/12345678-1234-1234-1234-123456789abc" && request.method === "GET") {
      response.end(JSON.stringify({ id: "12345678-1234-1234-1234-123456789abc", status: "completed", exit_code: 0, stdout: "ok", stderr: "" }));
      return;
    }
    response.writeHead(404);
    response.end(JSON.stringify({ detail: "Not found" }));
  });
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  return { server, port: server.address().port };
}

function startMcp(baseUrl, token = TEST_TOKEN) {
  const child = spawn(process.execPath, [SERVER], {
    cwd: ROOT,
    env: {
      ...process.env,
      SF2AIS_MCP_TEST_MODE: "1",
      SF2AIS_TEST_TOKEN: token,
      SF2AIS_BASE_URL: baseUrl
    },
    stdio: ["pipe", "pipe", "pipe"],
    windowsHide: true
  });
  let stdoutBuffer = "";
  let stderrText = "";
  const responses = [];
  const waiters = [];
  child.stdout.setEncoding("utf8");
  child.stderr.setEncoding("utf8");
  child.stdout.on("data", (chunk) => {
    stdoutBuffer += chunk;
    while (stdoutBuffer.includes("\n")) {
      const index = stdoutBuffer.indexOf("\n");
      const line = stdoutBuffer.slice(0, index);
      stdoutBuffer = stdoutBuffer.slice(index + 1);
      if (!line.trim()) continue;
      let value;
      try { value = JSON.parse(line); } catch { continue; }
      const waiter = waiters.shift();
      if (waiter) waiter(value);
      else responses.push(value);
    }
  });
  child.stderr.on("data", (chunk) => { stderrText += chunk; });
  return {
    child,
    get stderr() { return stderrText; },
    async request(id, method, params = {}) {
      const queued = responses.findIndex((item) => item.id === id);
      if (queued >= 0) return responses.splice(queued, 1)[0];
      const result = new Promise((resolve, reject) => {
        const timer = setTimeout(() => {
          const index = waiters.indexOf(resolve);
          if (index >= 0) waiters.splice(index, 1);
          reject(new Error("Timed out waiting for MCP response " + id));
        }, 5_000);
        waiters.push((value) => { clearTimeout(timer); resolve(value); });
      });
      child.stdin.write(JSON.stringify({ jsonrpc: "2.0", id, method, params }) + "\n");
      return result;
    },
    notify(method, params = {}) {
      child.stdin.write(JSON.stringify({ jsonrpc: "2.0", method, params }) + "\n");
    }
  };
}

test("SF2AiS MCP bridge enforces scope, confirmation and no-delete surface", async (t) => {
  state.stageCalls = 0;
  state.commitCalls = 0;
  state.pushCalls = 0;
  state.writeCalls = 0;
  state.uploadCalls = 0;
  state.cliCalls = 0;
  state.requests = [];
  state.readEnabled = true;
  state.writeEnabled = true;
  state.cliEnabled = true;
  state.gitPermissions = { git_stage: true, git_commit: true, git_push: true };
  const mock = await startMockApi();
  t.after(() => mock.server.close());

  const mcp = startMcp("http://127.0.0.1:" + mock.port);
  t.after(() => { if (!mcp.child.killed) mcp.child.kill(); });

  const init = await mcp.request(1, "initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "test", version: "1" } });
  assert.equal(init.result.serverInfo.name, "sf2ais-local-tools");
  mcp.notify("notifications/initialized");

  const listed = await mcp.request(2, "tools/list");
  const names = new Set(listed.result.tools.map((item) => item.name));
  assert(names.has("sf2ais_list_directory"));
  assert(names.has("sf2ais_search_project"));
  assert(names.has("sf2ais_write_file"));
  assert(names.has("sf2ais_cli_run"));
  assert(names.has("sf2ais_git_push"));
  assert(names.has("sf2ais_git_branches"));
  assert(names.has("sf2ais_upload_file"));
  assert(names.has("sf2ais_download_file"));
  assert(!names.has("sf2ais_delete_path"), "the no-delete policy must remain enforced");
  assert(!names.has("sf2ais_computer_use_action"), "computer-use control must not be exposed");

  const status = await mcp.request(31, "tools/call", { name: "sf2ais_computer_use_status", arguments: {} });
  assert.equal(status.result.isError, undefined);
  assert.equal(JSON.parse(status.result.content[0].text).provider.running, false);

  const tree = await mcp.request(3, "tools/call", { name: "sf2ais_list_directory", arguments: { path: "Docs", depth: 2 } });
  assert.equal(tree.result.isError, undefined);
  assert.equal(JSON.parse(tree.result.content[0].text).path, "Docs");

  const read = await mcp.request(4, "tools/call", { name: "sf2ais_read_file", arguments: { path: "README.md" } });
  assert.equal(JSON.parse(read.result.content[0].text).content, "# Mock README");

  const search = await mcp.request(41, "tools/call", { name: "sf2ais_search_project", arguments: { query: "search", search_type: "content", file_pattern: "*.py", path: "Docs" } });
  assert.equal(search.result.isError, undefined);
  const searchResult = JSON.parse(search.result.content[0].text);
  assert.equal(searchResult.match_count, 1);
  assert.equal(searchResult.matches[0].path, "src/main.py");
  assert.equal(searchResult.matches[0].line, 1);

  const traversal = await mcp.request(5, "tools/call", { name: "sf2ais_read_file", arguments: { path: "../outside.txt" } });
  assert.equal(traversal.result.isError, true);

  const write = await mcp.request(6, "tools/call", { name: "sf2ais_write_file", arguments: { path: "Docs/test.txt", content: "safe" } });
  assert.equal(write.result.isError, undefined);
  assert.equal(state.writeCalls, 1);

  const emptyWrite = await mcp.request(61, "tools/call", { name: "sf2ais_write_file", arguments: { path: "Docs/empty.txt", content: "" } });
  assert.equal(emptyWrite.result.isError, undefined, "empty files are valid text files");
  assert.equal(state.writeCalls, 2);

  const download = await mcp.request(62, "tools/call", { name: "sf2ais_download_file", arguments: { path: "Docs/sample.bin" } });
  assert.equal(JSON.parse(download.result.content[0].text).base64, Buffer.from("abc").toString("base64"));

  const upload = await mcp.request(63, "tools/call", { name: "sf2ais_upload_file", arguments: { path: "Docs/upload.bin", content_base64: Buffer.from("abc").toString("base64") } });
  assert.equal(upload.result.isError, undefined);
  assert.equal(state.uploadCalls, 1);

  const noStageConfirm = await mcp.request(7, "tools/call", { name: "sf2ais_git_stage", arguments: { paths: ["README.md"] } });
  assert.equal(noStageConfirm.result.isError, true);
  assert.equal(state.stageCalls, 0);

  const stage = await mcp.request(8, "tools/call", { name: "sf2ais_git_stage", arguments: { paths: ["README.md"], confirm: "STAGE" } });
  assert.equal(stage.result.isError, undefined);
  assert.equal(state.stageCalls, 1);

  const noCommitConfirm = await mcp.request(71, "tools/call", { name: "sf2ais_git_commit", arguments: { message: "test" } });
  assert.equal(noCommitConfirm.result.isError, true);
  assert.equal(state.commitCalls, 0);
  const commit = await mcp.request(72, "tools/call", { name: "sf2ais_git_commit", arguments: { message: "test", confirm: "COMMIT" } });
  assert.equal(commit.result.isError, undefined);
  assert.equal(state.commitCalls, 1);

  const noPushConfirm = await mcp.request(73, "tools/call", { name: "sf2ais_git_push", arguments: { branch: "main" } });
  assert.equal(noPushConfirm.result.isError, true);
  assert.equal(state.pushCalls, 0);
  const push = await mcp.request(74, "tools/call", { name: "sf2ais_git_push", arguments: { branch: "main", remote: "origin", confirm: "PUSH" } });
  assert.equal(push.result.isError, undefined);
  assert.equal(state.pushCalls, 1);

  const noRunConfirm = await mcp.request(9, "tools/call", { name: "sf2ais_cli_run", arguments: { command: "echo safe" } });
  assert.equal(noRunConfirm.result.isError, true);
  assert.equal(state.cliCalls, 0);

  const run = await mcp.request(10, "tools/call", { name: "sf2ais_cli_run", arguments: { command: "echo safe", cwd: "", shell: "sh", confirm: "RUN" } });
  assert.equal(run.result.isError, undefined);
  const job = JSON.parse(run.result.content[0].text);
  assert.equal(job.job_id, "12345678-1234-1234-1234-123456789abc");
  assert.equal(state.cliCalls, 1);

  const jobStatus = await mcp.request(11, "tools/call", { name: "sf2ais_cli_job_status", arguments: { job_id: job.job_id } });
  assert.equal(JSON.parse(jobStatus.result.content[0].text).status, "completed");

  assert(state.requests.every((item) => item.token === TEST_TOKEN), "every API call must carry the dedicated per-client token");
});

test("MCP tool list follows the authenticated share's least-privilege scopes", async (t) => {
  state.readEnabled = true;
  state.writeEnabled = false;
  state.cliEnabled = false;
  state.gitPermissions = { git_stage: false, git_commit: false, git_push: false };
  const mock = await startMockApi();
  t.after(() => mock.server.close());

  const mcp = startMcp("http://127.0.0.1:" + mock.port);
  t.after(() => { if (!mcp.child.killed) mcp.child.kill(); });
  await mcp.request(101, "initialize", { protocolVersion: "2025-06-18" });
  const listed = await mcp.request(102, "tools/list");
  const names = new Set(listed.result.tools.map((item) => item.name));

  assert(names.has("sf2ais_project_status"));
  assert(names.has("sf2ais_list_directory"));
  assert(names.has("sf2ais_read_file"));
  assert(names.has("sf2ais_git_status"));
  assert(names.has("sf2ais_computer_use_status"));
  for (const denied of [
    "sf2ais_write_file", "sf2ais_create_directory", "sf2ais_move_path",
    "sf2ais_upload_file", "sf2ais_cli_run", "sf2ais_cli_job_status",
    "sf2ais_git_stage", "sf2ais_git_commit", "sf2ais_git_push"
  ]) {
    assert(!names.has(denied), denied + " must be hidden without its capability.");
  }

  const directWrite = await mcp.request(103, "tools/call", {
    name: "sf2ais_write_file",
    arguments: { path: "blocked.txt", content: "no" }
  });
  assert.equal(directWrite.result.isError, true);
  assert.match(directWrite.result.content[0].text, /not enabled by the authenticated SF2AiS identity/);
});

test("remote SF2AiS endpoints are rejected unless explicit HTTPS opt-in is set", async (t) => {
  const child = spawn(process.execPath, [SERVER], {
    cwd: ROOT,
    env: {
      ...process.env,
      SF2AIS_MCP_TEST_MODE: "1",
      SF2AIS_TEST_TOKEN: TEST_TOKEN,
      SF2AIS_BASE_URL: "http://example.com"
    },
    stdio: ["ignore", "pipe", "pipe"],
    windowsHide: true
  });
  let stderr = "";
  child.stderr.setEncoding("utf8");
  child.stderr.on("data", (chunk) => { stderr += chunk; });
  const [code] = await once(child, "exit");
  assert.equal(code, 1);
  assert.match(stderr, /Remote SF2AiS URLs are disabled/);
});

test("invalid client tokens fail startup without revealing the token", async (t) => {
  const mock = await startMockApi();
  t.after(() => mock.server.close());
  const child = spawn(process.execPath, [SERVER], {
    cwd: ROOT,
    env: {
      ...process.env,
      SF2AIS_MCP_TEST_MODE: "1",
      SF2AIS_TEST_TOKEN: "invalid-test-token-000000000000",
      SF2AIS_BASE_URL: "http://127.0.0.1:" + mock.port
    },
    stdio: ["ignore", "pipe", "pipe"],
    windowsHide: true
  });
  let stderr = "";
  child.stderr.setEncoding("utf8");
  child.stderr.on("data", (chunk) => { stderr += chunk; });
  const [code] = await once(child, "exit");
  assert.equal(code, 1);
  assert.match(stderr, /SF2AiS rejected the request \(401\)/);
  assert(!stderr.includes("invalid-test-token"));
});
