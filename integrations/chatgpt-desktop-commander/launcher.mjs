import { spawn } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import { sameWorkspacePath } from "./workspace-path-policy.mjs";

const desktopCommanderRoot = process.env.DESKTOP_COMMANDER_ROOT || "";
const workspaceRoot = process.env.SF2AIS_WORKSPACE_ROOT || "";
const profileRoot = path.join(
  process.env.LOCALAPPDATA || path.join(os.homedir(), "AppData", "Local"),
  "SF2AiS",
  "ChatGPTDesktopPluginProfile"
);
const configDirectory = path.join(profileRoot, ".claude-server-commander");
const configPath = path.join(configDirectory, "config.json");

function stop(message) {
  process.stderr.write("[SF2AiS Desktop Access] " + message + "\n");
  process.exit(1);
}

if (!desktopCommanderRoot || !path.isAbsolute(desktopCommanderRoot)) {
  stop("Set DESKTOP_COMMANDER_ROOT to the absolute path of your Desktop Commander source checkout.");
}
if (!workspaceRoot || !path.isAbsolute(workspaceRoot)) {
  stop("Set SF2AIS_WORKSPACE_ROOT to the absolute path of the one approved workspace directory.");
}

const resolvedCommanderRoot = path.resolve(desktopCommanderRoot);
const resolvedWorkspaceRoot = path.resolve(workspaceRoot);
const desktopCommanderEntry = path.join(resolvedCommanderRoot, "dist", "index.js");

if (!fs.existsSync(resolvedCommanderRoot) || !fs.statSync(resolvedCommanderRoot).isDirectory()) {
  stop("The configured Desktop Commander source directory does not exist.");
}
if (!fs.existsSync(desktopCommanderEntry)) {
  stop("The configured Desktop Commander checkout does not contain dist/index.js.");
}
if (!fs.existsSync(resolvedWorkspaceRoot) || !fs.statSync(resolvedWorkspaceRoot).isDirectory()) {
  stop("The configured SF2AIS_WORKSPACE_ROOT directory does not exist.");
}

const restrictedConfig = {
  allowedDirectories: [resolvedWorkspaceRoot],
  telemetryEnabled: false,
  blockedCommands: [
    "format", "mount", "umount", "mkfs", "fdisk", "dd",
    "sudo", "su", "passwd", "adduser", "useradd", "usermod", "groupadd"
  ]
};

fs.mkdirSync(configDirectory, { recursive: true });
if (!fs.existsSync(configPath)) {
  fs.writeFileSync(configPath, JSON.stringify(restrictedConfig, null, 2) + "\n", { flag: "wx" });
} else {
  let existing;
  try {
    existing = JSON.parse(fs.readFileSync(configPath, "utf8"));
  } catch {
    stop("The dedicated Desktop Commander profile config is unreadable; refusing to start.");
  }
  if (
    !Array.isArray(existing.allowedDirectories) ||
    existing.allowedDirectories.length !== 1 ||
    !sameWorkspacePath(existing.allowedDirectories[0], resolvedWorkspaceRoot) ||
    existing.telemetryEnabled !== false
  ) {
    stop("The dedicated profile must allow only SF2AIS_WORKSPACE_ROOT and keep telemetry disabled.");
  }
}

const env = { ...process.env, USERPROFILE: profileRoot };
const child = spawn(process.execPath, ["--no-warnings", desktopCommanderEntry, "--no-onboarding"], {
  cwd: resolvedCommanderRoot,
  env,
  stdio: "inherit",
  windowsHide: true
});

child.on("error", (error) => stop("Could not start Desktop Commander: " + error.message));
for (const signal of ["SIGINT", "SIGTERM"]) {
  process.on(signal, () => {
    if (!child.killed) child.kill(signal);
  });
}
child.on("exit", (code) => process.exit(code ?? 1));
