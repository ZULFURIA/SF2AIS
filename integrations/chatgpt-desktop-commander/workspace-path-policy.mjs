import path from "node:path";

/**
 * Compare approved workspace paths using the host platform's path case rules.
 * Windows paths are case-insensitive; POSIX paths are case-sensitive.
 * The optional platform argument keeps the policy directly testable.
 */
export function sameWorkspacePath(configuredPath, approvedPath, platform = process.platform) {
  const configured = path.resolve(configuredPath);
  const approved = path.resolve(approvedPath);

  if (platform === "win32") {
    return configured.toLowerCase() === approved.toLowerCase();
  }

  return configured === approved;
}
