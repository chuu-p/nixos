# AIRI companion + OpenCode bridge

Setup for AIRI desktop (`moeru-ai/airi`) as the voice/avatar/memory layer for
OpenCode on g14.

## What is managed by Nix

- `airi` desktop package (flake input) on g14
- local Caddy proxy `http://127.0.0.1:8787` -> OpenCode Go with the required
  `x-opencode-session` / `User-Agent` headers and the API key from
  `secrets/opencode-go.env`
- OpenCode plugin `~/.config/opencode/plugins/airi-bridge/index.ts`
- `airi-media-duck` user service: pauses playing media while AIRI speaks and
  resumes it afterwards
- AIRI WebSocket auth token is read automatically from AIRI's
  `server-channel-config.json` (override with `AIRI_WS_TOKEN`)

## One-time GUI setup

1. Start AIRI (`airi` or from the desktop menu) and finish onboarding.
2. `Settings -> Providers -> Chat -> OpenAI Compatible`:
   - Base URL: `http://127.0.0.1:8787/inference/go/openai/v1`
   - API Key: any placeholder (the local proxy injects the real key)
   - Test connection / Ping API, then select model `deepseek-v4.1-flash`
     under `Settings -> Modules -> Consciousness`.
3. `Settings -> Modules -> Speech`: choose local Kokoro TTS (or another TTS
   provider) and a voice.
4. `Settings -> Modules -> Hearing`: optional STT provider / microphone.
5. `Settings -> Memory`: enable long-term memory. Add a persona/system prompt
   rule: keep short spoken replies, remember stable preferences and project
   facts, never store API keys/tokens/secrets.
6. `Settings -> System -> Connection`: leave host `127.0.0.1` and keep the
   generated auth token. The bridge reads it from the app config file.

## Shared OpenCode key

`secrets/opencode-go.env` already holds `OPENCODE_GO_API_KEY`. To update it:

```sh
cd ~/git/nixos
sops secrets/opencode-go.env
# set OPENCODE_GO_API_KEY=oc_sk_...
```

## Verify

- `systemctl status caddy` and `curl -s http://127.0.0.1:8787/inference/go/openai/v1/models -H 'Authorization: Bearer dummy'`
- After rebuilding, restart OpenCode (`opencode service restart`) so the
  `airi-bridge` plugin loads.
- OpenCode completion summaries should appear in AIRI's chat, be spoken, and
  pause/resume media via `airi-media-duck`.
- Remove/disable the old CLI TTS wrapper so only AIRI speaks.
