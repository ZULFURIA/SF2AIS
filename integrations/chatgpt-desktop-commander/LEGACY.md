# Legacy integration notice

This Desktop Commander-backed local MCP plugin is retained for rollback only. New ChatGPT Desktop integrations should use `integrations/chatgpt-sf2ais/`, which connects directly to the SF2AiS loopback API with a dedicated per-client token and does not launch Desktop Commander.

Do not remove this legacy directory until the SF2AiS-native plugin has been owner-authenticated and accepted in ChatGPT Desktop.