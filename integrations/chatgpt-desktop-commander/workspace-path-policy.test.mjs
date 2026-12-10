import test from "node:test";
import assert from "node:assert/strict";
import os from "node:os";
import path from "node:path";
import { sameWorkspacePath } from "./workspace-path-policy.mjs";

const approved = path.join(os.tmpdir(), "SF2AiS-Approved-Workspace");
const differentlyCased = path.join(os.tmpdir(), "sf2ais-approved-workspace");

test("identical approved workspace paths match on every platform", () => {
  assert.equal(sameWorkspacePath(approved, approved, "win32"), true);
  assert.equal(sameWorkspacePath(approved, approved, "linux"), true);
  assert.equal(sameWorkspacePath(approved, approved, "darwin"), true);
});

test("Windows workspace comparison follows case-insensitive path rules", () => {
  assert.equal(sameWorkspacePath(approved, differentlyCased, "win32"), true);
});

test("POSIX workspace comparison preserves case-sensitive path rules", () => {
  assert.equal(sameWorkspacePath(approved, differentlyCased, "linux"), false);
  assert.equal(sameWorkspacePath(approved, differentlyCased, "darwin"), false);
});
