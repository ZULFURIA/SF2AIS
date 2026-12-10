# SF2AiS Local Tools — ChatGPT Desktop bridge

This folder contains the optional local stdio MCP bridge for ChatGPT Desktop.
It is separate from the provider-independent remote MCP server documented in
integrations/remote-mcp/README.md.

The local bridge is not required for remote browser/HTTPS/MCP acceptance and
must not be used during that acceptance. It talks to the loopback SF2AiS API
and uses a per-client DPAPI token profile. It is intended only for clients
that explicitly support local stdio MCP.

For remote AI providers, use integrations/remote-mcp/provision-ai-client.ps1
and connect directly to the HTTPS endpoint /mcp.
