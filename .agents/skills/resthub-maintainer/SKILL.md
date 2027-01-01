---
name: resthub-maintainer
description: Mandatory gate for any resthub change: public-repo security, canonical sync, immutable loader releases, telemetry, validation, and publishing.
---

# Resthub maintainer

## 0. Stop conditions

This repo is public executable distribution. Stop if a diff contains credentials, private endpoints, enrollment maps, collected logs, usernames/IDs, `.env`, `.mcp.json`, or telemetry service state. Do not read secret files. Inspect staged content before every push.

## 1. Source ownership

RoDev is canonical; resthub is a generated distribution. `tools/sync-from-rodev.ps1`
copies `scripts/{hub,r3st_runtime,r3st_ui,r3st_errors,r3st_art,anims,admin,shaders}.lua`, `lib/log.lua` and every module in the
canonical Hub registry (via `tools/registry.py`) into `games/`, and prunes mirrored modules that
left the registry. There is no hand-maintained file list. A game that reads data files lists them in
RoDev's `games/<game>/release_data.json`; they become `data` of its manifest row and the loader caches them.

For mirrored Luau: load RoDev's required skills, edit canonical source, pass `ship-luau`, then run `tools/sync-from-rodev.ps1`. Never fix only the mirror.

## 2. Loader invariants

- Stable one-line entry point fetches `loader.lua` from `main`.
- `main/manifest.json` is only a release pointer.
- Executables are fetched from `manifest.revision`, a full immutable commit SHA.
- Every executable has a SHA-256 pin; acquire and compile all mandatory files before cache writes or execution.
- Retry network failures; fallback only to cache matching the current hash.
- Match `game.GameId` before `game.PlaceId`; fetch only the matching game module.
- Bound response sizes and reject unsafe paths/schema/duplicate identity matches.
- Telemetry failure never blocks Hub startup.

## 3. Telemetry gate

`r3st_errors.lua` (synced from RoDev) is the Hub error log. Its intake address is
the one approved public endpoint and `gate.ps1` allows that exact line only. It is an
optional file: a missing or broken copy never blocks the Hub. The rules below cover
`telemetry.lua`.

Read `docs/TELEMETRY.md` before telemetry work. It is the common evidence plane for local MCP agents, repo agents, and remote friend support.

Required: explicit ignored local opt-in; HTTPS; per-install random UUID/auth;
metadata-only schema 3; build/game context; strict field/enum allowlists;
size/rate bounds; validated disk queue/retry; revocation; no Roblox identity.
Never upload raw logs, arbitrary nested data, free-form messages, executor
fingerprints or JobId. `collect()` is a non-reading compatibility stub. Old
queues are not replayed or deleted. Endpoint, credentials, stored events and
enrollment records stay private. A private service must support schema 3;
publishing the client does not authorize service changes or live uploads.

Live MCP loop:

```lua
local T=getgenv().__RESTHUB_TELEMETRY
return T and T.status()
```

Use `status()`/`snapshot()` for metadata. `collect()` never reads logs. For exact
checks, `emit("agent.verification", "agent", {check="privacy", result="pass"}, "info")`
uses only documented enums, never free-form evidence. Emit only measured facts.
Runtime inspection/upload still needs session authorization. Do not read private
telemetry configs, queues or enrollment files while developing this repo.

## 4. Immutable publish sequence

`powershell -File tools/publish.ps1 -Push` runs the whole sequence: sync, commit the
executable state as `REV`, regenerate the manifest pinned to `REV`, run `gate.ps1`,
commit `manifest.json`, push, then fetch every manifest file from the `REV` raw URL and
compare SHA-256. Omit `-Push` to stop before publishing. Review the staged diff for
secrets before pushing. Never set `manifest.revision` to the manifest commit.

## 5. Done

`tools/gate.ps1` passes; staged secret review is clean; immutable files/hashes match; commits are pushed; raw URLs respond; loader is tested in Potassium or Wave. If in-client testing is unavailable, say so—do not claim runtime success.
