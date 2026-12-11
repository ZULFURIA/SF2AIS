import { createRequire } from "node:module";
import path from "node:path";
import assert from "node:assert/strict";
import { fileURLToPath } from "node:url";

const pluginRoot = path.dirname(fileURLToPath(import.meta.url));
const desktopCommanderRoot = process.env.DESKTOP_COMMANDER_ROOT || "";
const workspaceRoot = process.env.SF2AIS_WORKSPACE_ROOT || "";
if (!path.isAbsolute(desktopCommanderRoot) || !path.isAbsolute(workspaceRoot)) {
  throw new Error("Set DESKTOP_COMMANDER_ROOT and SF2AIS_WORKSPACE_ROOT to absolute local paths.");
}
const resolvedWorkspaceRoot = path.resolve(workspaceRoot);
const require = createRequire(path.join(desktopCommanderRoot, "package.json"));
const { Client } = require("@modelcontextprotocol/sdk/client");
const { StdioClientTransport } = require("@modelcontextprotocol/sdk/client/stdio.js");

const launcher = path.join(pluginRoot, "launcher.mjs");
const client = new Client({ name: "sf2ais-local-plugin-smoke-test", version: "0.1.0" });
const transport = new StdioClientTransport({
  command: process.execPath,
  args: [launcher],
  cwd: pluginRoot
});

try {
  await client.connect(transport);
  const listed = await client.listTools();
  const names = new Set(listed.tools.map((tool) => tool.name));
  assert(names.has("list_directory"), "Desktop Commander list_directory tool was not exposed");
  assert(names.has("read_file"), "Desktop Commander read_file tool was not exposed");

  const inside = await client.callTool({
    name: "list_directory",
    arguments: { path: resolvedWorkspaceRoot, depth: 1 }
  });
  assert(!inside.isError, "Configured workspace root was rejected");

  const outsidePath = path.join(path.dirname(resolvedWorkspaceRoot), "sf2ais-outside-allowlist-test.txt");
  const outside = await client.callTool({
    name: "read_file",
    arguments: { path: outsidePath }
  });
  assert(outside.isError, "Filesystem allowlist did not reject a path outside the configured workspace root");

  process.stdout.write(JSON.stringify({
    status: "PASS",
    toolCount: listed.tools.length,
    allowedPathRead: "PASS",
    outsidePathDenied: "PASS",
    server: "Desktop Commander local stdio MCP"
  }, null, 2) + "\n");
} finally {
  await client.close();
}
