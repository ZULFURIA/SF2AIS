import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { createServer } from "node:http";
import { once } from "node:events";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";
import path from "node:path";
import test from "node:test";

const here = path.dirname(fileURLToPath(import.meta.url));
const bridgePath = path.resolve(here, "../server.mjs");
const imageData = Buffer.from("sf2ais-test-image").toString("base64");

async function fakeApi(enabled = true) {
  const calls = [];
  const server = createServer(async (req, res) => {
    const url = new URL(req.url, "http://127.0.0.1");
    let body = "";
    for await (const chunk of req) body += chunk;
    const payload = body ? JSON.parse(body) : {};
    calls.push({ method: req.method, path: url.pathname, body: payload });
    const send = (value, status = 200) => {
      res.writeHead(status, { "content-type": "application/json" });
      res.end(JSON.stringify(value));
    };
    if (url.pathname === "/api/workspace/status") return send({
      read_enabled: true, write_enabled: true, cli_enabled: true,
      ide_enabled: true, git_permissions: { git_stage: true, git_commit: true, git_push: false },
      computer_use_enabled: enabled, computer_use_observe_enabled: enabled,
      computer_use_control_enabled: enabled
    });
    if (url.pathname === "/api/computer-use/status") return send({
      provider: { available: enabled, version: "test" }, enabled,
      observe_allowed: enabled, control_allowed: enabled, exposed_tools: []
    });
    if (url.pathname === "/api/computer-use/sessions" && req.method === "POST") return send({
      session_id: "sf2ais-" + "a".repeat(32), state: "active", control_allowed: payload.allow_control
    }, 201);
    if (url.pathname.endsWith("/observe") && req.method === "POST") return send({
      content: [
        { type: "image", data: imageData, mimeType: "image/png" },
        { type: "text", text: "desktop screenshot 1280x800" }
      ]
    });
    if (url.pathname.endsWith("/action") && req.method === "POST") return send({ content: [{ type: "text", text: "action accepted" }] });
    if (url.pathname.startsWith("/api/computer-use/sessions/") && req.method === "DELETE") return send({ state: "ended" });
    return send({ detail: "not found" }, 404);
  });
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  return { server, calls, baseUrl: `http://127.0.0.1:${server.address().port}` };
}

async function bridgeClient(baseUrl) {
  const child = spawn(process.execPath, [bridgePath], {
    cwd: path.dirname(bridgePath),
    env: { ...process.env, SF2AIS_BASE_URL: baseUrl, SF2AIS_MCP_TEST_MODE: "1", SF2AIS_TEST_TOKEN: "test-token-value-0123456789abcdef" },
    stdio: ["pipe", "pipe", "pipe"]
  });
  const lines = createInterface({ input: child.stdout });
  const pending = new Map();
  let readyResolve;
  let readyReject;
  const ready = new Promise((resolve, reject) => { readyResolve = resolve; readyReject = reject; });
  child.stderr.on("data", (chunk) => {
    if (String(chunk).includes("authenticated project share ready")) readyResolve();
    if (String(chunk).includes("Startup failed")) readyReject(new Error(String(chunk)));
  });
  lines.on("line", (line) => {
    const message = JSON.parse(line);
    const resolve = pending.get(message.id);
    if (resolve) { pending.delete(message.id); resolve(message); }
  });
  let nextId = 1;
  const rpc = (method, params = {}) => new Promise((resolve, reject) => {
    const id = nextId++;
    pending.set(id, resolve);
    child.stdin.write(JSON.stringify({ jsonrpc: "2.0", id, method, params }) + "\n", (error) => {
      if (error) { pending.delete(id); reject(error); }
    });
  });
  await ready;
  await rpc("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "test", version: "1" } });
  return { child, rpc, close: () => child.kill() };
}

test("local MCP exposes and routes owner-gated computer-use sessions", async (t) => {
  const api = await fakeApi(true);
  const client = await bridgeClient(api.baseUrl);
  t.after(() => { client.close(); api.server.close(); });
  const list = await client.rpc("tools/list");
  const names = new Set(list.result.tools.map((tool) => tool.name));
  for (const name of ["sf2ais_computer_use_status", "sf2ais_computer_use_start_session", "sf2ais_computer_use_observe", "sf2ais_computer_use_action", "sf2ais_computer_use_end_session"]) assert.ok(names.has(name), name);

  const denied = await client.rpc("tools/call", { name: "sf2ais_computer_use_start_session", arguments: { confirm: "START", allow_control: true } });
  assert.equal(denied.result.isError, true);

  const started = await client.rpc("tools/call", { name: "sf2ais_computer_use_start_session", arguments: { confirm: "START", allow_control: true, control_confirm: "ENABLE_CONTROL" } });
  const sessionId = started.result.structuredContent.session_id;
  assert.match(sessionId, /^sf2ais-[0-9a-f]{32}$/);
  const startCall = api.calls.find((call) => call.path === "/api/computer-use/sessions" && call.method === "POST");
  assert.deepEqual(startCall.body, { confirm: "START", allow_control: true });

  const observed = await client.rpc("tools/call", { name: "sf2ais_computer_use_observe", arguments: { session_id: sessionId, tool: "get_desktop_state", arguments: {} } });
  assert.equal(observed.result.content[0].type, "image");
  assert.equal(observed.result.content[0].data, imageData);
  assert.equal(observed.result.content[1].text, "desktop screenshot 1280x800");
  const observeCall = api.calls.find((call) => call.path.endsWith("/observe"));
  assert.equal(observeCall.body.arguments.max_image_dimension, 1280);

  const actionDenied = await client.rpc("tools/call", { name: "sf2ais_computer_use_action", arguments: { session_id: sessionId, tool: "move_cursor", arguments: { x: 10, y: 10 } } });
  assert.equal(actionDenied.result.isError, true);
  const action = await client.rpc("tools/call", { name: "sf2ais_computer_use_action", arguments: { session_id: sessionId, tool: "move_cursor", arguments: { x: 10, y: 10 }, confirm: "ACTION" } });
  assert.equal(action.result.isError, undefined);
  assert.ok(api.calls.some((call) => call.path.endsWith("/action")));

  const ended = await client.rpc("tools/call", { name: "sf2ais_computer_use_end_session", arguments: { session_id: sessionId } });
  assert.ok(ended.result.structuredContent);
  assert.ok(api.calls.some((call) => call.method === "DELETE" && call.path.endsWith("/" + sessionId)));
});

test("local MCP hides observation and control tools when the share is disabled", async (t) => {
  const api = await fakeApi(false);
  const client = await bridgeClient(api.baseUrl);
  t.after(() => { client.close(); api.server.close(); });
  const list = await client.rpc("tools/list");
  const names = new Set(list.result.tools.map((tool) => tool.name));
  assert.ok(names.has("sf2ais_computer_use_status"));
  for (const name of ["sf2ais_computer_use_start_session", "sf2ais_computer_use_observe", "sf2ais_computer_use_action", "sf2ais_computer_use_end_session"]) assert.ok(!names.has(name), name);
});
