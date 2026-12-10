# SF2AiS Desktop Access — ChatGPT Desktop local plugin

This optional package provides a local stdio MCP connection to a separately
installed Desktop Commander source tree.

## Configure the local installation

Set these user environment variables before launching the ChatGPT desktop
client:

- `DESKTOP_COMMANDER_ROOT`: absolute path to the Desktop Commander source
  checkout containing `dist/index.js`.
- `SF2AIS_WORKSPACE_ROOT`: absolute path to the single directory that the
  dedicated Desktop Commander profile may access.

The launcher refuses to start if either path is missing, not absolute or does
not exist. It creates a dedicated profile under the current user's local
application data, limits filesystem tools to the configured workspace root,
and disables optional telemetry for that profile.

## Important security boundary

Desktop Commander's `allowedDirectories` setting restricts filesystem tools,
**not terminal commands**. The MCP server includes terminal/process tools; a
command can therefore access locations outside the filesystem allowlist.
This plugin is not a sandbox. Treat command execution as privileged and use
SF2AiS Docker sandboxing for untrusted or AI-generated commands.

The dedicated profile refuses to start if its filesystem allowlist or
telemetry setting has been weakened.

## Install as a private local plugin

Copy this directory into the ChatGPT Desktop personal plugin marketplace
using the installation instructions for your ChatGPT client. The manifest
uses the Node executable available on the user's PATH.

This is a desktop-only local plugin. It does not provide access from ChatGPT
web or mobile, and successful local MCP startup does not prove account-plan
availability. Verify discovery and invocation in the actual desktop client.

Public submission of desktop-only local MCP plugins is a separate process
and may be limited to approved partners. This package is intended for private
local testing.
