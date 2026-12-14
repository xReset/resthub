-- Tower Defense Simulator Hub v2026-11-23.14 (2026-11-23)
-- Changelog: "Plan this map" (scan + PC engine plan with equipped towers, auto-selected); rename macros;
-- equipped towers parsed past the attribute's control byte.
-- 11-23.13 Lobby re-queue uses the Play menu matchmaking controller (elevators only as fallback);
-- intermission votes the macro map on its board, vetoes once if absent, then readies.
-- 11-23.12 Base HP shown in the Macro panel and match summary; engine records base health per wave.
-- 11-23.11 Enemy attrs read from the replicator folder; waves.json keeps start cash, towers, duration.
-- 11-23.10 Engine data quality: per-spawn modifiers/attributes, ModelName stats keys, enums.json,
-- refunds kept out of income, wave duration, spawn path distance, owned-tower stats.
-- 11-23.9 Engine waves merge across matches from any start wave (waves.json + coverage); scan keeps
-- buildable ground under existing towers.
-- 11-23.8 Read-only strategy-engine collector: map paths, native-check spot scan, waves/income, stats.
-- 11-23.7 Auto CTA chain resumes from saved ON like Play macro (F8/OFF clears).
-- 11-23.6 Mid-match resume adopts existing towers/levels; "$N more" waits for cash (never
-- nudges); upgrade price floor for path 0; step watchdog also needs 30s.
-- 11-23.5 Unattended loop: anti-AFK, end/step watchdogs, lobby re-queue + difficulty vote,
-- native price floor, nearby-spot placement fallback, lost-tower rebuild, ASAP timing, loadout
-- check, match summaries, pre-match record arming, auto-save at match end, misclick cleanup.
-- 11-23.4 Play macro stays armed across re-injects and server hops until OFF/F8 (user override
-- of the rung-6 boot-OFF default, 2026-11-23).
-- 11-23.3 Play macro restarts/rematches until stopped; option choices replay by name; rejected
-- non-purchase steps skip after 3 tries; Record run captures native Troops requests incl. ability Data.
-- 11-23.2 Loop until stopped during this session; no duration slider.
-- 11-23.1 Isolate replay replies, recover ambiguous cash gates, protect recording saves, and honor the native Ready? vote while armed.
-- 11-16.5 Macro captures targeting, tower options, manual abilities, game speed and in-wave timing.
-- 11-16.4 Macro library: named file per recording, Previous/Next/Delete, persisted selection; refuses other-map or removed-tower macros.
-- 11-16.3 Chain verdict log: graded CHAIN links (OK/GAP/OVERLAP/REPEAT + reason), CHAIN SUMMARY every 60s, OFF, match end, unload.
-- 11-16.2 CTA: never-used Commanders (no store entry) are ready; unconfirmed request rests that Commander 30s and rotates.
-- 11-16.1 Macro tab: record runs (rung 1), replay Troops Place/Upgrade/Sell (rung 6),
-- overnight loop (win Rematch / loss Restart vote). Proof: match dump 5591597781/2026-11-09T04-51-45Z.
-- .4 Auto latency lead (trained only on ready-Commander samples); same-tick coverage fix.
-- .3 Diagnostic log (status/roster/gap/overlap/latency), fire delay + duration options.
-- .2 Reserve a possible buff window when an unconfirmed requested tower is sold.
-- .1 Adaptive Commander CTA chain using native ability input and replicated cooldowns.
-- Rung 6: native UseAbility dispatch sends Troops/Abilities/Activate to the server.
-- Lower rungs cannot activate a server-owned ability. No hookfunction, physics or game-state writes.
-- Record run only: shadows the cached Troops channel's InvokeServer field to observe the native
-- request (args passed through unchanged); restored with an ownership check on stop/unload.
-- Proof: cancelled lobby dump 3260590327/2026-11-09T04-43-34Z, scripts/3320.lua:1437-1479;
-- read-only match recovery: logs/tds_commander_Stats.lua:27-28,80-87;
-- logs/tds_TowerReplicator.lua:760-789; logs/tds_ServerTicks.lua:12-39.
-- Broad policing coverage is unavailable in the cancelled capture; no bypass is attempted.
-- AutoCTA and Play resume from saved ON (user override 2026-11-23); F8 clears both. Native locks/callbacks remain intact.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-11-23.14"
local G, GKEY = getgenv(), "__TDS_HUB"
local GAME_ID, LOBBY, MATCH = 1176784616, 3260590327, 5591597781
if game.GameId ~= GAME_ID and game.PlaceId ~= LOBBY and game.PlaceId ~= MATCH then return end
local HOST = G.__R3ST_HOST
local RS = game:GetService("ReplicatedStorage")
local LP = game:GetService("Players").LocalPlayer
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Http = game:GetService("HttpService")
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("tower_defense_simulator_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then
    local ok, result = pcall(G[GKEY].destroy)
    if not ok or result == false then Log.err("Resident module could not flush; replacement refused"); return end
end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end
local FILE = "tower_defense_simulator_hub_config.json"
-- FireDelay: extra game-seconds after a window ends before the next request (latency margin).
-- Duration: buff length used for spacing; 10 is cited native, override if the game changes.
-- Verbose: per-request Commander timer snapshot in the log.
-- AutoLead: learn request->server-start latency and send that much earlier so windows abut.
-- AutoSkip votes on wave/cutscene skips. Play (with restart/rematch) persists until OFF/F8:
-- the user chose to keep it armed across re-injects and server hops (2026-11-23).
local CFG = {AutoCTA = false, FireDelay = 0, Duration = 10, Verbose = true, AutoLead = true,
    AutoSkip = false, Play = false, AntiAFK = true, Asap = false, LobbyQueue = true, Collect = true, Last = {}, Selected = {}}
local LIMITS = {FireDelay = {0, 3}, Duration = {5, 20}}
local okConfig, saved = pcall(function() return Http:JSONDecode(readfile(FILE)) end)
if okConfig and type(saved) == "table" then
    if type(saved.AutoCTA) == "boolean" then CFG.AutoCTA = saved.AutoCTA end
    if type(saved.Verbose) == "boolean" then CFG.Verbose = saved.Verbose end
    if type(saved.AutoLead) == "boolean" then CFG.AutoLead = saved.AutoLead end
    if type(saved.AutoSkip) == "boolean" then CFG.AutoSkip = saved.AutoSkip end
    if type(saved.Play) == "boolean" then CFG.Play = saved.Play end
    for _, key in ipairs({"AntiAFK", "Asap", "LobbyQueue", "Collect"}) do
        if type(saved[key]) == "boolean" then CFG[key] = saved[key] end
    end
    if type(saved.Last) == "table" then
        for _, key in ipairs({"map", "difficulty", "mode"}) do
            if type(saved.Last[key]) == "string" then CFG.Last[key] = saved.Last[key] end
        end
    end
    if type(saved.Selected) == "table" then
        for k, v in pairs(saved.Selected) do if type(k) == "string" and type(v) == "string" then CFG.Selected[k] = v end end
    end
    for key, range in pairs(LIMITS) do
        local v = saved[key]
        if type(v) == "number" and v == v and v >= range[1] and v <= range[2] then CFG[key] = v end
    end
end
-- Saved ON resumes after boot (user override of the rung-6 boot-OFF default, 2026-11-23): macros
-- leave CTA steps to the chain. F8 or toggling OFF clears it.
local resumeCTA = CFG.AutoCTA == true
CFG.AutoCTA = false
local M = {build = BUILD_VERSION, cfg = CFG, ready = false, closed = false, count = 0, eligible = 0,
    status = "Auto CTA OFF", coverageUntil = 0, lastUID = nil, pending = nil}
local conns, live = {}, {}
local Shell, api
local nextResolve, busy, age = 0, false, 0
local ABILITY, STORE_KEY = "Call Of Arms", "CallOfArms"
local PENDING_WARN = 3 -- game-seconds before an unconfirmed request is logged (never retried)
local diag = {statusKind = nil, roster = nil, gapFrom = nil, prevCoverage = 0, pendingWarned = false}
-- Lead is learned only from window-bound requests (a ready Commander waited on the window).
-- Target a small positive edge: an overlap wastes buff time, so err toward a hair of gap.
local LEAD_MAX, LEAD_TARGET, LEAD_GAIN = 0.6, 0.03, 0.5
local lead = 0
local readySince = {} -- uid -> first game time this Commander was seen ready
local backoff, BACKOFF = {}, 30 -- uid -> game time; unconfirmed Commander rests one native cooldown
local function duration() return CFG.Duration end
-- Chain verdict log. Every confirmed CTA is a graded link (OK / GAP / OVERLAP / REPEAT) and a
-- CHAIN SUMMARY is written every 60 game-s while ON, and on OFF, match end and unload.
-- Gap/overlap are measured on server time: confirmed start minus the previous window's end.
local CHAIN_TOL, SUMMARY_EVERY = 0.25, 60
local chain, chainSummary, chainLink
local function chainReset(now)
    chain = {from = now, links = 0, ok = 0, gaps = 0, gapTotal = 0, gapMax = 0, overlaps = 0,
        overlapTotal = 0, repeats = 0, unconfirmed = 0, uses = {}, order = {}, reasons = {},
        lastUid = chain and chain.lastUid, maxEligible = 0}
end
local function setStatus(kind, text)
    -- Last wait reason since the previous link; names the cause when a link is graded GAP.
    if kind ~= "window" and kind ~= "requested" and kind ~= "pending" then diag.gapReason = kind end
    M.status = text
    -- Log transitions only; countdown digits change every tick and would flood.
    if kind ~= diag.statusKind then diag.statusKind = kind; Log.info("status: " .. text) end
end
local function short(uid) return type(uid) == "string" and uid:sub(1, 8) or tostring(uid) end
local configOwner = Kit.configWriter({delay = 0.5, write = function()
    local ok, payload = pcall(Http.JSONEncode, Http, CFG)
    if not ok then return false, payload end
    return pcall(writefile, FILE, payload)
end})
local function connect(signal, fn)
    local c = signal:Connect(fn); table.insert(conns, c); return c
end
local function find(path)
    local node = RS
    for segment in path:gmatch("[^.]+") do node = node and node:FindFirstChild(segment) end
    return node
end
local function resolve()
    if api then return true end
    if os.clock() < nextResolve then return false end
    nextResolve = os.clock() + 1
    -- Never initialize the game's modules ahead of its own loader (Network/ServerTicks
    -- install listeners on first require). Only require modules already cached by Roblox.
    if type(getloadedmodules) ~= "function" then setStatus("noapi", "Waiting: loaded-module API unavailable"); return false end
    local cached = {}
    for _, module in ipairs(getloadedmodules()) do cached[module] = true end
    local store = find("Client.Interfaces.Stores.Game.AbilitiesStore")
    local ticks = find("Shared.Modules.ServerTicks")
    local towers = find("Client.Modules.Replicators.TowerReplicator")
    local handler = find("Client.Controllers.Game.LegacyGameInterfaceController.Upgrade.upgradeHandler")
    local gameState = find("Shared.Modules.GameState")
    local atoms = find("Shared.Modules.ClientAtoms")
    local locks = find("Client.Interfaces.Stores.Game.LockedAbilitiesStore")
    if not (store and ticks and towers and handler and gameState and atoms and locks
        and cached[store] and cached[ticks] and cached[towers] and cached[handler]
        and cached[gameState] and cached[atoms] and cached[locks]) then
        setStatus("resolve", "Waiting: native match ability controller"); return false
    end
    local s, t, r = require(store), require(ticks), require(towers)
    local gs, a, l = require(gameState), require(atoms), require(locks)
    if M.closed then return false end -- require may yield; a departed inject owns no work.
    if type(s.getState) ~= "function" or not s.UseAbility or type(t.getTime) ~= "function"
        or type(r.getTowerByModel) ~= "function" or type(a.cloneTowerAtom) ~= "function"
        or type(l.getState) ~= "function" then setStatus("unsupported", "Unsupported native ability API"); return false end
    api = {store = s, ticks = t, towers = r, gameState = gs, atoms = a, locks = l}
    Log.info("native ability adapter resolved")
    return true
end
local function number(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end
local function collect()
    local folder = workspace:FindFirstChild("Towers")
    local rows, total = {}, 0
    local states = api.store.getState()
    if not folder or type(states) ~= "table" then return rows, total end
    for _, model in ipairs(folder:GetChildren()) do
        local rep = model:FindFirstChild("TowerReplicator")
        if rep and rep:GetAttribute("Name") == "Commander" and rep:GetAttribute("OwnerId") == LP.UserId then
            total += 1
            local uid, level = rep:GetAttribute("UID"), rep:GetAttribute("Upgrade")
            local tower = api.towers.getTowerByModel(model)
            local unlocked = false
            if tower and type(tower.AvailableAbilities) == "table" then
                for _, ability in ipairs(tower.AvailableAbilities) do
                    if ability.Name == ABILITY then unlocked = true; break end
                end
            end
            local state = states[model] and states[model][STORE_KEY]
            -- Owner state arrives only after the server sends a cooldown for this tower
            -- (TowerReplicator queueAbilityStateUpdate); a never-used Commander has none.
            -- Native activation (0208.lua:1437-1480) does not read the store, so a missing
            -- entry on an unlocked tower is the native fresh state {0,0}.
            if state == nil and unlocked then state = {deltaTime = 0, maxDeltaTime = 0} end
            if type(uid) == "string" and number(level) and level >= 2 and unlocked and type(state) == "table"
                and number(state.deltaTime) and number(state.maxDeltaTime) then
                local disabled = tower.Replicator:Get("DisabledAbilities")
                local stuns = rep:FindFirstChild("Stuns")
                rows[#rows + 1] = {uid = uid, model = model, level = level, deadline = state.deltaTime,
                    cooldown = state.maxDeltaTime, blocked = type(disabled) == "table" and disabled[ABILITY] == true
                        or stuns ~= nil and next(stuns:GetAttributes()) ~= nil}
            end
        end
    end
    table.sort(rows, function(a, b) return a.uid < b.uid end)
    return rows, total
end
local function setEnabled(value)
    if api and chain then
        local now = api.ticks.getTime()
        -- The Hub toggle writes CFG before calling this setter, so track ON separately.
        if diag.chainOn and value ~= true then chainSummary(now, "off") elseif value == true and not diag.chainOn then chainReset(now) end
    end
    diag.chainOn = value == true
    CFG.AutoCTA = value == true
    -- Keep an outstanding request and its coverage across OFF/ON. Toggling must
    -- never turn an unconfirmed request into permission to spam another one.
    M.status = CFG.AutoCTA and "Auto CTA ON: waiting for native readiness" or "Auto CTA OFF"
    diag.statusKind = nil; diag.gapFrom = nil
    configOwner.save()
    Log.info(string.format("auto CTA=%s delay=%.1f duration=%.1f verbose=%s", tostring(CFG.AutoCTA),
        CFG.FireDelay, CFG.Duration, tostring(CFG.Verbose)))
end
local function setOption(key)
    return function(value)
        CFG[key] = value
        configOwner.save()
        Log.info("option " .. key .. "=" .. tostring(value))
    end
end
local function timers(rows, now)
    local parts = {}
    for _, row in ipairs(rows) do
        parts[#parts + 1] = string.format("%s:L%d:%s%s", short(row.uid), row.level,
            row.deadline <= now and "ready" or string.format("%.1fs", row.deadline - now), row.blocked and ":blocked" or "")
    end
    return table.concat(parts, " ")
end
local function logRoster(rows, total)
    local parts = {}
    for _, row in ipairs(rows) do parts[#parts + 1] = short(row.uid) .. ":L" .. row.level end
    local sig = total .. "|" .. table.concat(parts, ",")
    if sig ~= diag.roster then
        diag.roster = sig
        Log.info(string.format("roster: owned=%d eligible=%d [%s]", total, #rows, table.concat(parts, ",")))
    end
end
function chainSummary(now, why)
    if not chain or not number(now) then return end
    local elapsed = now - chain.from
    if chain.links == 0 and why == "periodic" then chain.from = now; return end
    local open = (diag.gapFrom and CFG.AutoCTA) and math.max(0, now - diag.gapFrom) or 0
    local uncovered = chain.gapTotal + open
    local uptime = elapsed > 0 and math.clamp(1 - uncovered / elapsed, 0, 1) * 100 or 0
    local uses = {}
    for uid, n in pairs(chain.uses) do uses[#uses + 1] = short(uid) .. ":" .. n end
    table.sort(uses)
    local reasons = {}
    for r, n in pairs(chain.reasons) do reasons[#reasons + 1] = r .. ":" .. n end
    table.sort(reasons)
    local verdict
    if chain.links == 0 then verdict = "IDLE (no CTA confirmed)"
    elseif chain.maxEligible < 3 then verdict = string.format("PARTIAL (%d eligible; 3 needed to cover 30s cooldown)", chain.maxEligible)
    elseif uptime >= 98 and chain.repeats == 0 and chain.unconfirmed == 0 then verdict = "CHAINING"
    else verdict = "BROKEN" end
    local line = string.format("CHAIN SUMMARY [%s] %.0fs: links=%d ok=%d gaps=%d (total %.2fs max %.2fs) overlaps=%d (%.2fs) repeats=%d unconfirmed=%d uptime=%.1f%% uses=[%s] gapReasons=[%s] order=[%s] verdict=%s",
        why, elapsed, chain.links, chain.ok, chain.gaps, chain.gapTotal, chain.gapMax, chain.overlaps,
        chain.overlapTotal, chain.repeats, chain.unconfirmed, uptime, table.concat(uses, ","),
        table.concat(reasons, ","), table.concat(chain.order, ">"), verdict)
    if verdict == "BROKEN" then Log.warn(line) else Log.info(line) end
    chainReset(now)
end
function chainLink(row, edge, latency, eligible)
    if not chain then return end
    chain.links += 1
    chain.maxEligible = math.max(chain.maxEligible, eligible)
    chain.uses[row.uid] = (chain.uses[row.uid] or 0) + 1
    if #chain.order < 12 then chain.order[#chain.order + 1] = short(row.uid):sub(1, 4) end
    local grade, reason = "OK", ""
    if eligible > 1 and chain.lastUid == row.uid then
        grade = "REPEAT"; chain.repeats += 1
    elseif edge > CHAIN_TOL then
        grade = "GAP"; chain.gaps += 1; chain.gapTotal += edge; chain.gapMax = math.max(chain.gapMax, edge)
        reason = diag.gapReason or "unknown"
        chain.reasons[reason] = (chain.reasons[reason] or 0) + 1
        reason = " reason=" .. reason
    elseif edge < -CHAIN_TOL then
        grade = "OVERLAP"; chain.overlaps += 1; chain.overlapTotal += -edge
    else
        chain.ok += 1
    end
    if edge > 0 and grade ~= "GAP" then chain.gapTotal += edge end
    diag.gapReason = nil
    chain.lastUid = row.uid
    local line = string.format("CHAIN #%d %s uid=%s %s=%.2fs latency=%.2fs eligible=%d%s",
        chain.links, grade, short(row.uid), edge >= 0 and "gap" or "overlap", math.abs(edge), latency, eligible, reason)
    if grade == "OK" then Log.info(line) else Log.warn(line) end
end
local function tick()
    if M.closed or not resolve() then return end
    local now = api.ticks.getTime()
    if not number(now) then setStatus("clock", "Waiting: native game clock"); return end
    local rows, total = collect()
    M.count, M.eligible = total, #rows
    logRoster(rows, total)
    if not chain then chainReset(now) end
    local over = api.gameState.GameOver == true
    if over and not diag.wasOver then chainSummary(now, "match end") end
    diag.wasOver = over
    if CFG.AutoCTA and now - chain.from >= SUMMARY_EVERY then chainSummary(now, "periodic") end
    local seen = {}
    for _, row in ipairs(rows) do
        seen[row.uid] = true
        if row.deadline <= now then readySince[row.uid] = readySince[row.uid] or now else readySince[row.uid] = nil end
    end
    for uid in pairs(readySince) do if not seen[uid] then readySince[uid] = nil end end
    for _, row in ipairs(rows) do
        if row.cooldown > 0 and row.deadline > 0 then
            local started = row.deadline - row.cooldown
            -- A future start (clock skew) still reserves its window.
            M.coverageUntil = math.max(M.coverageUntil, started + duration())
        end
    end
    if M.pending then
        local p, found = M.pending, false
        for _, row in ipairs(rows) do
            if row.model == p.model then
                found = true
                if row.deadline > p.before and row.cooldown > 0 then
                    M.lastUID = row.uid; M.pending = nil; diag.pendingWarned = false
                    local started = row.deadline - row.cooldown
                    -- Positive edge = gap since the previous window; negative = overlap (used early).
                    local edge = started - p.prevCoverage
                    -- Same-tick coverage: the scan above ran before confirmation was seen.
                    -- A future start (clock skew) still reserves its window.
            M.coverageUntil = math.max(M.coverageUntil, started + duration())
                    if p.windowBound and CFG.AutoLead then
                        lead = math.clamp(lead + (edge - LEAD_TARGET) * LEAD_GAIN, 0, LEAD_MAX)
                    end
                    Log.info(string.format("CTA cooldown confirmed; uid=%s eligible=%d duration=%.1f cooldown=%.1f latency=%.2f %s=%.2fs bound=%s lead=%.2f",
                        short(row.uid), #rows, duration(), row.cooldown, now - p.requestedAt,
                        edge >= 0 and "gap" or "overlap", math.abs(edge), tostring(p.windowBound), lead))
                    -- The first link of a session has no previous window to chain from.
                    chainLink(row, p.prevCoverage > 0 and edge or 0, now - p.requestedAt, #rows)
                end
                break
            end
        end
        -- Removal is observed state, not a timeout-based failure inference.
        if not p.model.Parent then
            -- Sale does not prove whether the server accepted the request before
            -- removal. Reserve its possible buff window rather than overlap it.
            M.coverageUntil = math.max(M.coverageUntil, p.requestedAt + duration())
            M.pending = nil; diag.pendingWarned = false
            Log.info("requested Commander removed before confirmation; reserving possible window")
        end
        if M.pending and now - p.requestedAt > PENDING_WARN then
            -- No cooldown came back: rest THIS Commander for a full native cooldown (never
            -- re-sent sooner than native allows) and reserve its possible buff window, then
            -- move on to the next Commander instead of stalling the chain.
            local uid = p.uid
            if uid then backoff[uid] = now + BACKOFF end
            if chain then chain.unconfirmed += 1 end
            M.coverageUntil = math.max(M.coverageUntil, p.requestedAt + duration())
            M.pending = nil; diag.pendingWarned = false
            Log.warn(string.format("CTA unconfirmed after %.1fs; uid=%s rested %ds, rotating; found=%s %s",
                now - p.requestedAt, short(uid), BACKOFF, tostring(found), timers(rows, now)))
        end
        if M.pending and not found then setStatus("pendinglost", "Waiting: requested Commander state") end
    end
    if not CFG.AutoCTA then setStatus("off", "Auto CTA OFF | " .. total .. " owned, " .. #rows .. " CTA-ready level"); return end
    if M.pending then
        setStatus("pending", "Waiting for native CTA cooldown confirmation (no retries)"); return
    end
    local activeLead = CFG.AutoLead and lead or 0
    local fireAt = M.coverageUntil + CFG.FireDelay - activeLead
    if now < fireAt then
        setStatus("window", string.format("CTA window: %.1fs | %d eligible", fireAt - now, #rows)); return
    end
    -- Coverage has ended; any time until the next request is an uncovered gap.
    if not diag.gapFrom and now >= M.coverageUntil then diag.gapFrom = math.max(M.coverageUntil, 0) end
    local selected, earliest
    -- Round-robin among READY towers; newly placed/upgraded/sold models are
    -- rediscovered every tick. One/two towers naturally wait their real cooldown.
    local start = 1
    if M.lastUID then
        for i, row in ipairs(rows) do if row.uid == M.lastUID then start = i % #rows + 1; break end end
    end
    for offset = 0, #rows - 1 do
        local row = rows[(start + offset - 1) % #rows + 1]
        if not row.blocked then
            local ready = math.max(row.deadline, backoff[row.uid] or 0)
            if ready <= now then selected = row; break end
            earliest = math.min(earliest or ready, ready)
        end
    end
    if not selected then
        if #rows == 0 then
            if total > 0 then setStatus("nolevel", "Upgrade Commander to level 2; waiting for native CTA state")
            else setStatus("none", "Place a Commander to begin") end
        elseif earliest then
            local text = string.format("Cooldown gap: %.1fs | %d eligible", math.max(0, earliest - now), #rows)
            if diag.statusKind ~= "cooldown" then setStatus("cooldown", text); Log.info("cooldown timers: " .. timers(rows, now))
            else M.status = text end
        else
            local first = diag.statusKind ~= "blocked"
            setStatus("blocked", "Waiting: native ability lock / stun")
            if first then Log.info("blocked timers: " .. timers(rows, now)) end
        end
        return
    end
    if api.gameState.GameStarted ~= true or api.gameState.GameOver == true
        or not number(api.gameState.TimeScale) or api.gameState.TimeScale <= 0 then
        setStatus("match", string.format("Waiting: match start / unpause (started=%s over=%s scale=%s)",
            tostring(api.gameState.GameStarted), tostring(api.gameState.GameOver), tostring(api.gameState.TimeScale))); return
    end
    if api.atoms.cloneTowerAtom().blockOtherAbilities == true or api.locks.getState()[ABILITY] then
        setStatus("lock", "Waiting: native reposition / ability lock"); return
    end
    if M.closed or not CFG.AutoCTA or not selected.model.Parent then return end
    -- Window-bound: sent within ~2 ticks of the planned send time, so the edge measures latency
    -- rather than a cooldown/lock wait. Only these samples train the lead.
    -- A Commander that only just came off cooldown measures its own cooldown, not latency
    -- (exactly 3 Commanders: 30s cooldown = 3 x 10s, so that gap cannot be led away).
    local since = readySince[selected.uid]
    local bound = M.coverageUntil > 0 and now - fireAt <= 0.25 and since ~= nil and since <= fireAt
    local request = {model = selected.model, uid = selected.uid, before = selected.deadline, requestedAt = now,
        prevCoverage = M.coverageUntil, windowBound = bound}
    M.pending = request -- Reserve before native Signal.Fire can yield or dispatch callbacks.
    setStatus("requested", "CTA requested; awaiting native cooldown")
    local gap = diag.gapFrom and now - diag.gapFrom or 0
    diag.gapFrom = nil
    Log.info(string.format("CTA requested; uid=%s eligible=%d now=%.2f uncovered=%.2fs windowLeft=%.2fs lead=%.2f readyFor=%s",
        short(selected.uid), #rows, now, gap, math.max(0, M.coverageUntil - now), activeLead,
        selected.deadline > 0 and string.format("%.2fs", now - selected.deadline) or "fresh")
        .. (CFG.Verbose and (" timers: " .. timers(rows, now)) or ""))
    -- This invokes the game's existing handler, preserving its locks and callback
    -- data. No remote serialization, native listener replacement or cooldown edit.
    api.store.UseAbility:Fire(selected.model, ABILITY)
end
-- ===== Macro: record / replay / overnight loop =====================================
-- Record is rung 1: observe own TowerReplicator attributes (Name, UID, Upgrade, Path,
-- Position) and own PlayerReplicator Cash. Replay is rung 6 with the native Troops payloads:
-- Place {Position, Rotation} + tower name (NewPlacementController 0213.lua:631),
-- Upgrade Set {Troop, Path} (upgradeHandler 0208.lua:1341), Sell {Troop} (0208.lua:1281).
-- Match end (Views.NewRewards 0741.lua:640-746): win -> NewNetwork GameManager
-- fireServer "Rematch" (party host only; PVP/Survival/Hardcore/Halloween2026, not story);
-- loss -> VoteReplicator "Restart?" answered with Voting InvokeServer "Skip" (useVote 0924.lua:51).
-- Playback includes restart/rematch and resumes on boot while saved ON (OFF/F8 clears it).
local MACRO_DIR = "tds_macros"
local targetName, gameClock
local MAC = {recording = false, playing = false, status = "Idle", steps = 0, index = 0,
    rec = nil, seen = {}, models = {}, busyNet = false, nextTry = 0, generation = 0, endHandled = false, voted = {},
    token = 0, endTries = 0, session = {}, lossWaves = {}}
local function resetPlayback()
    MAC.generation += 1
    MAC.macro, MAC.index, MAC.models, MAC.lastResult = nil, 0, {}, nil
    MAC.fails, MAC.nextTry, MAC.speedTries = 0, 0, 0
    MAC.repair, MAC.levels, MAC.names, MAC.uids, MAC.placeSteps, MAC.upgPaths, MAC.rebuildCount = {}, {}, {}, {}, {}, {}, {}
    MAC.nudge, MAC.nudgeN, MAC.stepSince, MAC.pendingStep, MAC.pendingRepair = nil, 0, nil, nil, nil
    MAC.stats = {skipped = 0, rebuilds = 0, wave = 0}
    MAC.lobbySent, MAC.diffVoted = nil, nil
end
resetPlayback()
local net
local function stateRep(name)
    local folder = RS:FindFirstChild("StateReplicators")
    return folder and folder:FindFirstChild(name)
end
local function gsAttr(key)
    local rep = stateRep("GameStateReplicator")
    return rep and rep:GetAttribute(key)
end
local function myPlayerRep()
    local folder = RS:FindFirstChild("StateReplicators")
    if not folder then return nil end
    for _, child in ipairs(folder:GetChildren()) do
        if child.Name == "PlayerReplicator" and child:GetAttribute("UserId") == LP.UserId then return child end
    end
end
local function cash()
    local rep = myPlayerRep()
    local v = rep and rep:GetAttribute("Cash")
    if type(v) ~= "number" then
        local obj = LP:FindFirstChild("Cash")
        v = obj and obj.Value
    end
    return type(v) == "number" and v or nil
end
local function wave() local w = gsAttr("Wave"); return type(w) == "number" and w or 0 end
local function macroKey()
    local map, diff = gsAttr("MapName"), gsAttr("Difficulty")
    if type(map) ~= "string" or map == "" then return nil end
    return ((map .. "_" .. tostring(diff or "Any")):gsub("[^%w_%-]", "_"))
end
local function macroPath(key) return MACRO_DIR .. "/" .. key .. ".json" end
local function resolveNet()
    if net then return true end
    if type(getloadedmodules) ~= "function" then return false end
    local legacy, newer = find("Shared.Modules.Network"), find("Shared.Modules.NewNetwork")
    local cached = {}
    for _, module in ipairs(getloadedmodules()) do cached[module] = true end
    if not (legacy and newer and cached[legacy] and cached[newer]) then return false end
    local a, b = require(legacy), require(newer)
    if M.closed or type(a.Channel) ~= "function" or type(b.Channel) ~= "function" then return false end
    net = {troops = a.Channel("Troops"), voting = a.Channel("Voting"), game = b.Channel("GameManager"),
        tickets = a.Channel("TicketsManager"), difficulty = a.Channel("Difficulty"),
        teleport = b.Channel("Teleport"), elevators = b.Channel("Elevators")}
    Log.info("macro network adapter resolved")
    return true
end
local function ownedTowers()
    local out, folder = {}, workspace:FindFirstChild("Towers")
    if not folder then return out end
    for _, model in ipairs(folder:GetChildren()) do
        local rep = model:FindFirstChild("TowerReplicator")
        local uid = rep and rep:GetAttribute("UID")
        if rep and rep:GetAttribute("OwnerId") == LP.UserId and type(uid) == "string" then
            out[uid] = {model = model, rep = rep}
        end
    end
    return out
end
local function yawOf(model)
    local ok, cf = pcall(model.GetPivot, model)
    if not ok then return 0 end
    local look = cf.LookVector
    local step = math.pi / 4 -- native placement rotates in 45 degree steps (0213.lua:522)
    return math.floor(math.atan2(-look.X, -look.Z) / step + 0.5) * step
end
-- Option choices: the native UI sends the choice Name while replicated Options hold its Value
-- (0709.lua:566 Callback -> OnOption(option, choice.Name, choice.Value); 0700.lua:156-187;
-- 0209.lua:404 Option Set). Map a stored Value back to its Name via Troops(name).UpgradeOptions
-- (0209.lua:231,339). An unknown shape returns the value unchanged.
local function loadedModule(path)
    local node = find(path)
    if not (node and type(getloadedmodules) == "function") then return nil end
    for _, module in ipairs(getloadedmodules()) do
        if module == node then
            local ok, value = pcall(require, node)
            return ok and value or nil
        end
    end
end
local function choiceName(towerName, optionName, value)
    local troops = loadedModule("Shared.Modules.Asset.Handlers.Troops")
    local ok, info = pcall(troops, towerName)
    local list = ok and type(info) == "table" and info.UpgradeOptions
    if type(list) ~= "table" then return value end
    for _, option in pairs(list) do
        if type(option) == "table" and option.Name == optionName and type(option.Values) == "table" then
            for _, choice in pairs(option.Values) do
                if type(choice) == "table" and choice.Name == value then return value end
            end
            for _, choice in pairs(option.Values) do
                if type(choice) == "table" and tostring(choice.Value) == tostring(value) then return choice.Name end
            end
        end
    end
    return value
end
local function towerIdOf(model)
    local rep = typeof(model) == "Instance" and model:FindFirstChild("TowerReplicator")
    local uid = rep and rep:GetAttribute("UID")
    local known = uid and MAC.seen[uid]
    return known and known.id, known
end
-- Ability Data (0209.lua:775-806 AbilityCallbacks result) as JSON: tables become key/value pairs,
-- own towers become recorded tower ids. Anything else is refused so it is never replayed wrong.
local function encodeData(v, depth)
    local kind = typeof(v)
    if kind == "boolean" or kind == "string" then return v end
    if kind == "number" and v == v then return v end
    if kind == "Vector3" then return {__t = "V3", v = {v.X, v.Y, v.Z}} end
    if kind == "Vector2" then return {__t = "V2", v = {v.X, v.Y}} end
    if kind == "CFrame" then return {__t = "CF", v = {v:GetComponents()}} end
    if kind == "EnumItem" then return {__t = "Enum", e = tostring(v.EnumType), n = v.Name} end
    if kind == "Instance" then
        local id = towerIdOf(v)
        if id then return {__t = "tower", id = id} end
        error("untracked instance " .. v:GetFullName())
    end
    if kind == "table" and depth < 6 then
        local entries = {}
        for key, value in pairs(v) do entries[#entries + 1] = {encodeData(key, depth + 1), encodeData(value, depth + 1)} end
        return {__t = "T", e = entries}
    end
    error("unsupported " .. kind)
end
local function decodeData(v)
    if type(v) ~= "table" then return v end
    if v.__t == "V3" then return Vector3.new(v.v[1], v.v[2], v.v[3]) end
    if v.__t == "V2" then return Vector2.new(v.v[1], v.v[2]) end
    if v.__t == "CF" then return CFrame.new(table.unpack(v.v)) end
    if v.__t == "Enum" then return Enum[v.e][v.n] end
    if v.__t == "tower" then
        local model = MAC.models[v.id]
        if not (model and model.Parent) then error("tower #" .. tostring(v.id) .. " missing") end
        return model
    end
    if v.__t == "T" then
        local out = {}
        for _, kv in ipairs(v.e) do out[decodeData(kv[1])] = decodeData(kv[2]) end
        return out
    end
    error("unknown data tag " .. tostring(v.__t))
end
-- Record tap: while Record run is ON, shadow the cached Troops channel's InvokeServer field
-- (Network.Channel caches per name: logs/tds_Network.lua Channel) to capture the exact native
-- Place, Option Set and Abilities Activate payloads. Arguments and results pass through unchanged.
local TAP = {channel = nil, queue = {}}
local function tapTroops(on)
    if not on then
        local channel = TAP.channel
        if channel and rawget(channel, "InvokeServer") == TAP.wrapper then
            pcall(rawset, channel, "InvokeServer", TAP.own)
        end
        TAP.channel, TAP.wrapper, TAP.own, TAP.queue = nil, nil, nil, {}
        return
    end
    if TAP.channel or not resolveNet() then return end
    local channel = net.troops
    local original = channel.InvokeServer
    if type(original) ~= "function" then return end
    local function wrapper(self, ...)
        local args = table.pack(...)
        local res = table.pack(original(self, ...))
        if MAC.recording and self == channel then
            pcall(function()
                local a1, a2, a3 = args[1], args[2], args[3]
                if a1 == "Place" and type(a2) == "table" and typeof(res[1]) == "Instance" then
                    table.insert(TAP.queue, {op = "place", model = res[1], pos = a2.Position, rot = a2.Rotation})
                elseif a1 == "Option" and a2 == "Set" and type(a3) == "table" and res[1] then
                    table.insert(TAP.queue, {op = "option", model = a3.Troop, name = a3.Name, value = a3.Value})
                elseif a1 == "Abilities" and a2 == "Activate" and type(a3) == "table" and res[1] ~= false then
                    table.insert(TAP.queue, {op = "ability", model = a3.Troop, name = a3.Name, data = a3.Data})
                end
            end)
        end
        return table.unpack(res, 1, res.n)
    end
    TAP.own = rawget(channel, "InvokeServer")
    if pcall(rawset, channel, "InvokeServer", wrapper) then
        TAP.channel, TAP.wrapper, TAP.queue = channel, wrapper, {}
        Log.info("macro record tap on Troops channel")
    end
end
-- Library: one file per recording in tds_macros/<Map>_<Difficulty>/<yyyymmdd-hhmmss>.json.
-- The older single file tds_macros/<Map>_<Difficulty>.json is listed as "legacy".
-- Each file carries its own name/map/difficulty/placeVersion so it stays meaningful after updates.
local LIB = {key = nil, list = {}, sel = 1}
local function libDir(key) return MACRO_DIR .. "/" .. key end
local function readMacro(path)
    local ok, data = pcall(function() return Http:JSONDecode(readfile(path)) end)
    if ok and type(data) == "table" and type(data.steps) == "table" then return data end
end
local function refreshLibrary(key)
    LIB.key, LIB.list, LIB.deletePath = key, {}, nil
    if not key then return end
    local okList, files = pcall(listfiles, libDir(key))
    if okList and type(files) == "table" then
        for _, path in ipairs(files) do
            path = tostring(path):gsub("\\", "/")
            if path:match("%.json$") then
                local data = readMacro(path)
                if data then LIB.list[#LIB.list + 1] = {path = path, name = data.name or path:match("([^/]+)%.json$"),
                    steps = #data.steps, recorded = data.recorded or 0} end
            end
        end
    end
    local legacy = macroPath(key)
    local data = isfile and isfile(legacy) and readMacro(legacy)
    if data then LIB.list[#LIB.list + 1] = {path = legacy, name = "legacy " .. key, steps = #data.steps, recorded = data.recorded or 0} end
    table.sort(LIB.list, function(a, b) return a.recorded > b.recorded end) -- newest first
    LIB.sel = 1
    local want = CFG.Selected[key]
    for i, entry in ipairs(LIB.list) do if entry.path == want then LIB.sel = i end end
end
local function selectedMacro()
    local key = macroKey()
    if key ~= LIB.key then refreshLibrary(key) end
    return LIB.list[LIB.sel]
end
local function stepSelection(delta)
    selectedMacro()
    if #LIB.list == 0 then return end
    LIB.sel = (LIB.sel - 1 + delta) % #LIB.list + 1
    CFG.Selected[LIB.key] = LIB.list[LIB.sel].path
    configOwner.save()
    LIB.deletePath = nil
    resetPlayback()
    Log.info("macro selected: " .. LIB.list[LIB.sel].path)
end
local function renameSelected(name)
    local entry = selectedMacro()
    name = type(name) == "string" and name:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if not entry or name == "" then MAC.status = "Rename: select a macro and type a name"; return end
    local data = readMacro(entry.path)
    if not data then MAC.status = "Rename: could not read " .. entry.path; return end
    data.name = name:sub(1, 60)
    local ok, err = pcall(writefile, entry.path, Http:JSONEncode(data))
    if not ok then MAC.status = "Rename failed: " .. tostring(err); return end
    entry.name = data.name
    MAC.status = "Renamed to " .. data.name
    Log.info("macro renamed: " .. entry.path .. " -> " .. data.name)
end
local function deleteSelected()
    local entry = selectedMacro()
    if not entry then return end
    if entry.path ~= LIB.deletePath or os.clock() > LIB.deleteUntil then
        LIB.deletePath, LIB.deleteUntil = entry.path, os.clock() + 4
        MAC.status = "Press Delete again within 4s to delete '" .. entry.name .. "'"; return
    end
    LIB.deletePath = nil
    local ok, err = pcall(delfile, entry.path)
    MAC.status = ok and ("Deleted '" .. entry.name .. "'") or ("Delete failed: " .. tostring(err))
    Log.info("macro " .. MAC.status .. " (" .. entry.path .. ")")
    CFG.Selected[LIB.key] = nil; configOwner.save()
    resetPlayback()
    refreshLibrary(LIB.key)
end
-- Before playing: the map must match and every tower must still exist in the game's tower list.
local function validateMacro(data)
    if data.map ~= gsAttr("MapName") then return false, "recorded on " .. tostring(data.map) end
    local towers = find("Content.Tower")
    if towers then
        for _, step in ipairs(data.steps) do
            if step.op == "place" and not towers:FindFirstChild(tostring(step.name)) then
                return false, "tower '" .. tostring(step.name) .. "' no longer exists"
            end
        end
    end
    if data.placeVersion and data.placeVersion ~= game.PlaceVersion and not MAC.versionWarned then
        MAC.versionWarned = true
        Log.warn(string.format("macro recorded on place version %s, now %s; positions/costs may have changed",
            tostring(data.placeVersion), tostring(game.PlaceVersion)))
    end
    return true
end
local TARGET_NAMES = {"First", "Last", "Strongest", "Weakest", "Closest", "Farthest", "Random"}
function targetName(v)
    local n = tonumber(v)
    return n and TARGET_NAMES[n] or (type(v) == "string" and v ~= "" and v or nil)
end
function gameClock()
    local ok, now = pcall(function() return api and api.ticks.getTime() end)
    return (ok and number(now)) and now or os.clock()
end
local function setRecording(on)
    if on then
        if MAC.recording then return true end
        if MAC.playing then return false, "stop playback first" end
        local key = macroKey()
        if not key then
            MAC.recordArmed = true
            MAC.status = "Record armed: starts when the match loads"
            Log.info("macro recording armed until MapName replicates")
            return true
        end
        MAC.recordArmed = nil
        MAC.recWave, MAC.recScale, MAC.recKey = nil, nil, key
        MAC.rec = {version = 3, name = string.format("%s %s %s", tostring(gsAttr("MapName")),
                tostring(gsAttr("Difficulty")), os.date("%m-%d %H:%M")),
            map = gsAttr("MapName"), difficulty = gsAttr("Difficulty"), mode = gsAttr("GameMode"),
            placeVersion = game.PlaceVersion, recorded = os.time(), steps = {}}
        -- Towers already standing become the first steps, so a late start keeps the board.
        MAC.seen, MAC.recIndex, MAC.lastCash, MAC.recording = {}, 0, cash(), true
        tapTroops(true)
        Log.info("macro recording started for " .. key .. (TAP.channel and "" or " (no tap: state diff only)"))
        return true
    end
    if MAC.recordArmed and not MAC.recording then
        MAC.recordArmed = nil; MAC.status = "Record disarmed"; return true
    end
    local rec, key = MAC.rec, MAC.recKey
    tapTroops(false)
    if rec then
        -- Misclick cleanup: a tower placed and sold within 5 game-seconds of the same wave, with no
        -- other step for it in between, never mattered to the run.
        local placeAt, touched, drop, kept = {}, {}, {}, {}
        for i, step in ipairs(rec.steps) do
            if step.op == "place" then placeAt[step.tower] = i
            elseif step.op == "sell" then
                local p = placeAt[step.tower]
                local placed = p and rec.steps[p]
                if placed and not touched[step.tower] and placed.wave == step.wave and (step.t or 0) - (placed.t or 0) <= 5 then
                    drop[p], drop[i] = true, true
                end
            else touched[step.tower] = true end
        end
        for i, step in ipairs(rec.steps) do if not drop[i] then kept[#kept + 1] = step end end
        if #kept < #rec.steps then
            Log.info(string.format("macro cleanup dropped %d misclick step(s)", #rec.steps - #kept))
            rec.steps = kept
        end
    end
    if not rec or #rec.steps == 0 then
        MAC.recording, MAC.rec, MAC.recKey = false, nil, nil
        MAC.status = "Recording discarded (no steps)"
        return true
    end
    local ok, path = pcall(function()
        pcall(makefolder, MACRO_DIR); pcall(makefolder, libDir(key))
        local stem = libDir(key) .. "/" .. os.date("%Y%m%d-%H%M%S", rec.recorded)
        local destination, suffix = stem .. ".json", 1
        while isfile(destination) do
            suffix += 1; destination = stem .. "-" .. suffix .. ".json"
        end
        local payload = Http:JSONEncode(rec)
        writefile(destination, payload)
        assert(readfile(destination) == payload, "recording readback mismatch")
        return destination
    end)
    if not ok then
        MAC.saveFailed = true
        MAC.status = "Save failed; recording kept in memory. Turn Record run OFF to retry."
        Log.err("macro save failed: " .. tostring(path))
        return false, "save failed; click to retry"
    end
    MAC.recording, MAC.rec, MAC.recKey, MAC.saveFailed = false, nil, nil, nil
    MAC.status = string.format("Saved '%s' (%d steps)", rec.name, #rec.steps)
    Log.info("macro " .. MAC.status .. " -> " .. path)
    CFG.Selected[key] = path; configOwner.save(); refreshLibrary(key)
    return true
end
local function recordTick()
    if MAC.saveFailed or macroKey() ~= MAC.recKey then return end
    local rec, now, c = MAC.rec, ownedTowers(), cash()
    local currentWave, clock = wave(), gameClock()
    local purchases, purchase = 0, nil
    -- All steps in a sample share one wave/time. Do not guess which purchase spent a batched drop.
    if currentWave ~= MAC.recWave then MAC.recWave, MAC.recWaveStart = currentWave, clock end
    local function push(step)
        step.wave = currentWave; step.t = math.max(0, math.floor((clock - MAC.recWaveStart) * 10 + 0.5) / 10)
        step.cost = 0; rec.steps[#rec.steps + 1] = step
        if step.op == "place" or step.op == "upgrade" then purchases += 1; purchase = step end
        return step
    end
    local tapped = TAP.channel ~= nil
    local scale = gsAttr("TimeScale")
    if number(scale) and scale > 0 and scale ~= MAC.recScale then
        if MAC.recScale ~= nil then
            push({op = "speed", tower = 0, value = scale})
            Log.info(string.format("rec speed x%s wave=%d", tostring(scale), wave()))
        end
        MAC.recScale = scale
    end
    for uid, t in pairs(now) do
        local rep, known = t.rep, MAC.seen[uid]
        local level, path = rep:GetAttribute("Upgrade"), rep:GetAttribute("Path")
        level = type(level) == "number" and level or 0
        if not known then
            MAC.recIndex += 1
            local pos = rep:GetAttribute("Position")
            if typeof(pos) ~= "Vector3" then
                local ok, cf = pcall(t.model.GetPivot, t.model); pos = ok and cf.Position or Vector3.zero
            end
            known = {id = MAC.recIndex, level = level}
            MAC.seen[uid] = known
            known.place = push({op = "place", tower = known.id, name = rep:GetAttribute("Name"), x = pos.X, y = pos.Y, z = pos.Z,
                rot = yawOf(t.model)})
            Log.info(string.format("rec place #%d %s wave=%d", known.id, tostring(rep:GetAttribute("Name")), wave()))
        end
        while level > known.level do
            known.level += 1
            push({op = "upgrade", tower = known.id, path = type(path) == "number" and path or 1})
            Log.info(string.format("rec upgrade #%d -> L%d path=%s wave=%d", known.id, known.level, tostring(path), wave()))
        end
        -- Targeting: replicated as the enum number (6672.lua:35-43); Target Set takes its name.
        local target = targetName(rep:GetAttribute("TargetingMode"))
        if known.target == nil then known.target = target
        elseif target and target ~= known.target then
            known.target = target
            push({op = "target", tower = known.id, value = target})
            Log.info(string.format("rec target #%d -> %s wave=%d", known.id, target, wave()))
        end
        local tower = api and api.towers.getTowerByModel(t.model)
        -- Options: native troopHandler reads Replicator "Options" (0209.lua:112); Option Set {Name, Value}.
        local options = tower and tower.Replicator and tower.Replicator:Get("Options")
        if type(options) == "table" then
            known.options = known.options or {}
            for name, value in pairs(options) do
                if type(name) == "string" and known.options[name] ~= value then
                    if known.optionsSeen and not tapped then
                        push({op = "option", tower = known.id, name = name,
                            value = choiceName(rep:GetAttribute("Name"), name, value)})
                        Log.info(string.format("rec option #%d %s=%s wave=%d", known.id, name, tostring(value), wave()))
                    end
                    known.options[name] = value
                end
            end
            known.optionsSeen = true
        end
        -- Manual abilities: a new owner cooldown (deadline moved forward) is one activation.
        local states = api and api.store.getState()
        if tower and type(states) == "table" then
            local mine, previous = states[t.model], known.cd
            known.cd = previous or {}
            for key, st in pairs(type(mine) == "table" and mine or {}) do
                local deadline = type(st) == "table" and (st.deadline or st.deltaTime)
                if number(deadline) then
                    local before = previous and previous[key]
                    if previous and not tapped and deadline > clock and (before == nil or deadline > before + 0.5) then
                        local full = key
                        for _, ab in ipairs(type(tower.AvailableAbilities) == "table" and tower.AvailableAbilities or {}) do
                            if tostring(ab.Name):gsub("[^%w]", "") == key then full = ab.Name end
                        end
                        push({op = "ability", tower = known.id, name = full, cta = full == ABILITY})
                        Log.info(string.format("rec ability #%d %s wave=%d", known.id, full, wave()))
                    end
                    known.cd[key] = deadline
                end
            end
        end
    end
    for uid, known in pairs(MAC.seen) do
        if not now[uid] then
            MAC.seen[uid] = nil
            push({op = "sell", tower = known.id})
            Log.info(string.format("rec sell #%d wave=%d", known.id, wave()))
        end
    end
    -- Tapped native requests: exact placement Position/Rotation (a flying Ace Pilot's pivot is not
    -- its placement), option choice names and ability Data. Unmatched entries retry for ~2s.
    local keep = {}
    for _, call in ipairs(TAP.queue) do
        local id, known = towerIdOf(call.model)
        if not known then
            call.tries = (call.tries or 0) + 1
            if call.tries < 20 then keep[#keep + 1] = call else Log.warn("rec " .. call.op .. " dropped: tower not tracked") end
        elseif call.op == "place" then
            local step = known.place
            if step and typeof(call.pos) == "Vector3" then step.x, step.y, step.z = call.pos.X, call.pos.Y, call.pos.Z end
            if step and typeof(call.rot) == "CFrame" then step.cf = {call.rot:GetComponents()} end
        elseif call.op == "option" then
            push({op = "option", tower = id, name = call.name, value = call.value})
            Log.info(string.format("rec option #%d %s=%s wave=%d", id, tostring(call.name), tostring(call.value), wave()))
        else
            local step = push({op = "ability", tower = id, name = call.name, cta = call.name == ABILITY})
            local data = call.data
            if data ~= nil and not (type(data) == "table" and next(data) == nil) then
                local ok, encoded = pcall(encodeData, data, 0)
                if ok then step.data = encoded else Log.warn("rec ability data not recordable (native replay): " .. tostring(encoded)) end
            end
            Log.info(string.format("rec ability #%d %s%s wave=%d", id, tostring(call.name), step.data and " +data" or "", wave()))
        end
    end
    TAP.queue = keep
    if purchases == 1 and MAC.lastCash and c then purchase.cost = math.max(0, MAC.lastCash - c) end
    MAC.lastCash, MAC.steps = c, #rec.steps
    MAC.status = string.format("Recording %s | wave %d | %d steps", tostring(rec.map), wave(), #rec.steps)
end
local function setPlaying(on)
    if on and MAC.recording then return false, "stop recording first" end
    MAC.playing = on == true
    if CFG.Play ~= MAC.playing then CFG.Play = MAC.playing; configOwner.save() end
    resetPlayback()
    MAC.status = MAC.playing and "Playback armed; waiting for match" or "Playback OFF"
    Log.info("macro playback=" .. tostring(MAC.playing))
    return true
end
-- One request at a time. A reply counts only for the request that is still current (token) in the
-- same playback generation, so a late reply can never advance a rewound or replaced macro.
local function invoke(label, fn, step, repair)
    local generation = MAC.generation
    MAC.busyNet = true
    if label ~= "vote" then MAC.token += 1; MAC.pendingStep, MAC.pendingRepair = step, repair end
    local token = MAC.token
    task.spawn(function()
        local ok, a, b = pcall(fn)
        MAC.busyNet = false
        if M.closed then return end
        if label == "vote" then
            if not ok then Log.warn("vote request failed: " .. tostring(a)) end
        elseif MAC.generation == generation and MAC.token == token then
            MAC.lastResult = {label = label, ok = ok, a = a, b = b}
        end
    end)
end
-- Native list prices from Content.Tower.<name>.Stats (logs/tds_commander_Stats.lua:7-72):
-- Stats.Default.Defaults.Price places, Stats.Default.Upgrades[n].Cost buys level n. Difficulty or
-- modifier multipliers are not modelled, so this is a floor: a native rejection still retries.
local PRICE = {}
local function nativePrice(name, level, path)
    -- Recorded Path is 0 or 1 on single-path towers (log 09:57 "path=0"); higher paths are unmodelled.
    if type(name) ~= "string" or (path and path > 1) then return nil end
    if PRICE[name] == nil then
        PRICE[name] = false
        local folder = find("Content.Tower")
        local module = folder and folder:FindFirstChild(name)
        module = module and module:FindFirstChild("Stats")
        local ok, data = pcall(function() return module and require(module) end)
        local skin = ok and type(data) == "table" and type(data.Stats) == "table" and data.Stats.Default
        if type(skin) == "table" then PRICE[name] = skin end
    end
    local skin = PRICE[name]
    if not skin then return nil end
    if level == 0 then
        local d = type(skin.Defaults) == "table" and skin.Defaults.Price
        return type(d) == "number" and d or nil
    end
    local up = type(skin.Upgrades) == "table" and skin.Upgrades[level]
    return type(up) == "table" and type(up.Cost) == "number" and up.Cost or nil
end
local function playbackCost(data, index, step)
    if step.op ~= "place" and step.op ~= "upgrade" then return 0 end
    local recorded = step.cost or 0
    if index and data.version == 2 and step.t ~= nil then
        -- v2 assigned a whole sample's spend to its first action. Equal timestamps are ambiguous.
        local prev, nextStep = data.steps[index - 1], data.steps[index + 1]
        if (prev and prev.wave == step.wave and prev.t == step.t)
            or (nextStep and nextStep.wave == step.wave and nextStep.t == step.t) then recorded = 0 end
    end
    local native
    if step.op == "place" then native = nativePrice(step.name, 0)
    else native = nativePrice(MAC.names[step.tower], (MAC.levels[step.tower] or 0) + 1, step.path) end
    return math.max(recorded, native or 0)
end
local function cashMessage(msg)
    local text = tostring(msg or ""):lower()
    return text:find("cash", 1, true) or text:find("money", 1, true) or text:find("afford", 1, true)
        or text:find("enough", 1, true) or text:find("need", 1, true) or text:find("$", 1, true)
end
-- Placement fallback: 8 directions on rings of 1, 2, 3 studs around the recorded spot.
local function nudgeOffset(n)
    if n < 1 or n > 24 then return nil end
    local ring, slot = math.floor((n - 1) / 8) + 1, (n - 1) % 8
    local angle = slot * math.pi / 4
    return Vector3.new(math.cos(angle) * ring, 0, math.sin(angle) * ring)
end
local function sameUidModel(id)
    local uid = MAC.uids[id]
    local found = uid and ownedTowers()[uid]
    return found and found.model
end
-- An owned, unbound tower of the step's type standing within 3 studs (XZ) of the recorded spot.
-- Position attribute first: a flying Ace Pilot's pivot is not its placement.
local function adoptTower(step)
    local bound = {}
    for _, model in pairs(MAC.models) do bound[model] = true end
    for uid, t in pairs(ownedTowers()) do
        if not bound[t.model] and t.rep:GetAttribute("Name") == step.name then
            local pos = t.rep:GetAttribute("Position")
            if typeof(pos) ~= "Vector3" then
                local ok, cf = pcall(t.model.GetPivot, t.model); pos = ok and cf.Position or nil
            end
            if pos and Vector3.new(pos.X - step.x, 0, pos.Z - step.z).Magnitude <= 3 then return t.model, uid end
        end
    end
end
-- Lost tower (destroyed by the game or a teammate): rebuild it and its upgrades before continuing.
local function checkLostTowers()
    if MAC.repair[1] then return end
    for id, model in pairs(MAC.models) do
        if model.Parent and not MAC.uids[id] then
            local rep = model:FindFirstChild("TowerReplicator")
            MAC.uids[id] = rep and rep:GetAttribute("UID")
        end
        if not model.Parent then
            local again = sameUidModel(id)
            if again then
                MAC.models[id] = again
            else
                MAC.models[id] = nil
                local p = MAC.placeSteps[id]
                MAC.rebuildCount[id] = (MAC.rebuildCount[id] or 0) + 1
                if p and MAC.rebuildCount[id] <= 3 then
                    MAC.repair = {{op = "place", tower = id, name = p.name, x = p.x, y = p.y, z = p.z, rot = p.rot, cf = p.cf}}
                    for _, path in ipairs(MAC.upgPaths[id] or {}) do
                        MAC.repair[#MAC.repair + 1] = {op = "upgrade", tower = id, path = path}
                    end
                    MAC.stats.rebuilds += 1
                    Log.warn(string.format("macro tower #%d %s lost; rebuilding with %d upgrade(s)", id,
                        tostring(p.name), #MAC.repair - 1))
                else
                    Log.warn(string.format("macro tower #%d lost; not rebuilt (limit or no placement)", id))
                end
                return
            end
        end
    end
end
local function stepDone(isRepair, note)
    if note then Log.info(string.format("macro step %s: %s", isRepair and "rebuild" or tostring(MAC.index), note)) end
    if isRepair then table.remove(MAC.repair, 1) else MAC.index += 1 end
    MAC.fails, MAC.nudge, MAC.nudgeN, MAC.speedTries, MAC.stepSince, MAC.cashGate = 0, nil, 0, 0, nil, nil
end
local function applyResult(res)
    local step, isRepair = MAC.pendingStep, MAC.pendingRepair
    MAC.pendingStep, MAC.pendingRepair = nil, nil
    if not step then return end
    local success = res.ok and (res.label == "place" and typeof(res.a) == "Instance"
        or res.label ~= "place" and res.a ~= nil and res.a ~= false)
    local where = isRepair and "rebuild" or tostring(MAC.index)
    if success then
        if res.label == "place" then
            MAC.models[step.tower], MAC.levels[step.tower], MAC.names[step.tower] = res.a, 0, step.name
            local rep = res.a:FindFirstChild("TowerReplicator")
            MAC.uids[step.tower] = rep and rep:GetAttribute("UID")
            if not isRepair then MAC.placeSteps[step.tower], MAC.upgPaths[step.tower] = step, {} end
            if MAC.nudge then Log.info(string.format("macro step %s placed %.0f studs from the recorded spot", where, MAC.nudge.Magnitude)) end
        elseif res.label == "upgrade" then
            MAC.levels[step.tower] = (MAC.levels[step.tower] or 0) + 1
            if not isRepair then table.insert(MAC.upgPaths[step.tower] or {}, step.path or 1) end
            Log.info(string.format("macro step %s upgrade accepted: tower #%d", where, step.tower))
        elseif res.label == "sell" then
            MAC.models[step.tower], MAC.placeSteps[step.tower] = nil, nil
        end
        stepDone(isRepair)
        return
    end
    -- Native rejection (cash, spot, limit): the user would click again; we wait 1.5s.
    MAC.fails += 1; MAC.nextTry = os.clock() + 1.5
    local msg = res.b or res.a
    -- "You need $256 more to place!" (log 10:07:34): wait for exactly that much more cash.
    local more = tostring(msg):match("%$%s*([%d,]+)%s+more")
    if more then MAC.cashGate = (cash() or 0) + (tonumber((more:gsub(",", ""))) or 0) end
    if MAC.fails == 1 or MAC.fails % 20 == 0 then
        Log.warn(string.format("macro step %s %s rejected x%d: %s", where, res.label, MAC.fails, tostring(msg)))
    end
    if res.label == "place" and MAC.fails >= 3 and not cashMessage(msg) then
        MAC.nudgeN += 1
        MAC.nudge = nudgeOffset(MAC.nudgeN)
        if MAC.nudgeN == 1 then Log.info(string.format("macro step %s: spot refused; trying nearby spots", where)) end
        if not MAC.nudge then MAC.nudgeN = 0 end
    elseif res.label ~= "place" and res.label ~= "upgrade" and MAC.fails >= 3 then
        -- Waiting cannot fix a rejected option/target/sell; skip it so the run continues.
        Log.warn(string.format("macro step %s %s skipped after %d rejections", where, res.label, MAC.fails))
        MAC.stats.skipped += 1
        stepDone(isRepair)
        MAC.nextTry = 0
    end
end
local function towerSet(value, out, depth)
    out = out or {}
    depth = depth or 0
    if type(value) == "string" then out[value] = true
    elseif type(value) == "table" and depth < 3 then
        for k, v in pairs(value) do
            if type(k) == "string" and (v == true or type(v) == "table") then out[k] = true end
            towerSet(v, out, depth + 1)
        end
    end
    return out
end
-- Pre-run check: Equipped.Troops from Client.Modules.Cache (LoadoutSelection 0604.lua:30 via useCache
-- 0783.lua). The value shape is PROBE-REQUIRED, so a mismatch warns and never blocks.
local function checkLoadout(data)
    local cache = loadedModule("Client.Modules.Cache")
    local ok, value = pcall(function() return cache("Equipped.Troops"):GetValue() end)
    if not ok or type(value) ~= "table" then return end
    local have, missing, seen = towerSet(value), {}, {}
    if next(have) == nil then return end
    for _, step in ipairs(data.steps) do
        if step.op == "place" and not have[step.name] and not seen[step.name] then
            seen[step.name] = true; missing[#missing + 1] = tostring(step.name)
        end
    end
    if #missing > 0 then
        MAC.loadoutWarn = "Loadout may be missing: " .. table.concat(missing, ", ")
        Log.warn("macro " .. MAC.loadoutWarn)
    end
end
local function loadMacro()
    local entry = selectedMacro()
    local data = entry and readMacro(entry.path)
    if not data then MAC.status = "No macro saved for " .. tostring(macroKey()); return false end
    local valid, why = validateMacro(data)
    if not valid then
        if MAC.invalid ~= entry.path then MAC.invalid = entry.path; Log.warn("macro refused: " .. why) end
        MAC.status = "Macro refused: " .. why; return false
    end
    MAC.macro, MAC.index, MAC.fails = data, 1, 0
    MAC.loadoutWarn = nil
    checkLoadout(data)
    local last = CFG.Last
    local mode = data.mode or gsAttr("GameMode")
    if last.map ~= data.map or last.difficulty ~= data.difficulty or last.mode ~= mode then
        CFG.Last = {map = data.map, difficulty = data.difficulty, mode = mode}; configOwner.save()
    end
    Log.info(string.format("macro loaded: '%s' %d steps (%s)", tostring(data.name), #data.steps, entry.path))
    return true
end
local function playTick()
    if gsAttr("GameStarted") ~= true or gsAttr("GameOver") == true then return end
    local currentWave, clock = wave(), gameClock()
    if currentWave ~= MAC.playWave then MAC.playWave, MAC.playWaveStart = currentWave, clock end
    MAC.stats.wave = math.max(MAC.stats.wave or 0, currentWave)
    if not resolveNet() then MAC.status = "Waiting: native Network modules"; return end
    if not MAC.macro and not loadMacro() then return end
    local steps = MAC.macro.steps
    if MAC.lastResult then
        local res = MAC.lastResult
        MAC.lastResult = nil
        applyResult(res)
    end
    if MAC.busyNet or os.clock() < MAC.nextTry then return end
    checkLostTowers()
    local isRepair = MAC.repair[1] ~= nil
    local step = isRepair and MAC.repair[1] or steps[MAC.index]
    if not step then MAC.status = string.format("Macro complete (%d steps); waiting for match end", #steps); return end
    local head = isRepair and string.format("Rebuild %s #%d", step.op, step.tower)
        or string.format("Step %d/%d %s #%d", MAC.index, #steps, step.op, step.tower)
    -- Watchdog: a step the server keeps rejecting for two waves is hopeless; skip it. A purchase
    -- that is only waiting for cash is never skipped (later steps depend on it).
    local key = tostring(isRepair) .. ":" .. MAC.index .. ":" .. #MAC.repair
    if not MAC.stepSince or MAC.stepSince.key ~= key then MAC.stepSince = {key = key, wave = currentWave, at = os.clock()} end
    if MAC.fails > 0 and MAC.stepSince.wave + 2 <= currentWave and os.clock() - MAC.stepSince.at >= 30 then
        MAC.stats.skipped += 1
        Log.warn(string.format("watchdog: %s pending since wave %d; skipped", head, MAC.stepSince.wave))
        return stepDone(isRepair)
    end
    if not isRepair then
        if currentWave < (step.wave or 0) then MAC.status = head .. ": waiting for wave " .. step.wave; return end
        if not CFG.Asap and currentWave == step.wave and step.t and clock - MAC.playWaveStart < step.t then
            MAC.status = string.format("%s: wave %d +%.1fs", head, step.wave, step.t); return
        end
    end
    -- Resume mid-match (re-inject, toggle): adopt our matching tower and count upgrades it already
    -- has instead of buying again (log 10:17:23 "You cannot place here!" on our own towers).
    if step.op == "place" and not MAC.nudge then
        local adopted, uid = adoptTower(step)
        if adopted then
            MAC.models[step.tower], MAC.levels[step.tower], MAC.names[step.tower], MAC.uids[step.tower] = adopted, 0, step.name, uid
            if not isRepair then MAC.placeSteps[step.tower], MAC.upgPaths[step.tower] = step, {} end
            return stepDone(isRepair, "adopted existing " .. tostring(step.name))
        end
    elseif step.op == "upgrade" then
        local model = MAC.models[step.tower]
        local rep = model and model.Parent and model:FindFirstChild("TowerReplicator")
        local actual, expected = rep and rep:GetAttribute("Upgrade"), (MAC.levels[step.tower] or 0) + 1
        if type(actual) == "number" and actual >= expected then
            MAC.levels[step.tower] = expected
            if not isRepair then table.insert(MAC.upgPaths[step.tower] or {}, step.path or 1) end
            return stepDone(isRepair)
        end
    end
    local have = cash() or 0
    local cost = math.max(playbackCost(MAC.macro, not isRepair and MAC.index or nil, step), MAC.cashGate or 0)
    if cost > have then MAC.status = string.format("%s: need $%d (have $%d)", head, cost, have); return end
    MAC.status = head
    if step.op == "place" then
        local pos = Vector3.new(step.x, step.y, step.z) + (MAC.nudge or Vector3.new(0, 0, 0))
        local rot = type(step.cf) == "table" and CFrame.new(table.unpack(step.cf)) or CFrame.Angles(0, step.rot or 0, 0)
        invoke("place", function() return net.troops:InvokeServer("Place", {Position = pos, Rotation = rot}, step.name) end, step, isRepair)
        return
    end
    if step.op == "speed" then
        -- Never unlock paid speed; only cycle an already-unlocked control (0715.lua:37-84).
        if gsAttr("TimeScale") == step.value then return stepDone(isRepair) end
        if gsAttr("TimeScaleLocked") == true or gsAttr("TimeScaleDisabled") == true then return stepDone(isRepair, "speed locked; skipped") end
        MAC.speedTries += 1
        if MAC.speedTries > 4 then return stepDone(isRepair, "speed never reached; skipped") end
        pcall(function() net.tickets:FireServer("CycleTimeScale") end)
        MAC.nextTry = os.clock() + 1
        return
    end
    local model = MAC.models[step.tower]
    if not (model and model.Parent) then
        Log.warn(string.format("macro step %d %s: tower #%d missing; skipped", MAC.index, step.op, step.tower))
        MAC.stats.skipped += 1
        return stepDone(isRepair)
    end
    if step.op == "upgrade" then
        invoke("upgrade", function() return net.troops:InvokeServer("Upgrade", "Set", {Troop = model, Path = step.path or 1}) end, step, isRepair)
    elseif step.op == "sell" then
        invoke("sell", function() return net.troops:InvokeServer("Sell", {Troop = model}) end, step, isRepair)
    elseif step.op == "target" then
        invoke("target", function() return net.troops:InvokeServer("Target", "Set", {Troop = model, Target = step.value}) end, step, isRepair)
    elseif step.op == "option" then
        local rep = model:FindFirstChild("TowerReplicator")
        local value = choiceName(rep and rep:GetAttribute("Name"), step.name, step.value)
        invoke("option", function() return net.troops:InvokeServer("Option", "Set", {Troop = model, Name = step.name, Value = value}) end, step, isRepair)
    elseif step.op == "ability" then
        if step.cta and CFG.AutoCTA then return stepDone(isRepair, "CTA left to Auto CTA chain") end
        if step.data ~= nil then
            -- Recorded callback Data (a chosen spot or rotation) is sent as the native client sent it
            -- (0209.lua:801 Abilities Activate {Name, Troop, Data}); replaying the callback would prompt.
            local ok, data = pcall(decodeData, step.data)
            if not ok then return stepDone(isRepair, "data not replayable (" .. tostring(data) .. "); skipped") end
            task.spawn(function()
                local sent, err = pcall(function()
                    return net.troops:InvokeServer("Abilities", "Activate", {Name = step.name, Troop = model, Data = data})
                end)
                if not sent then Log.warn("ability request failed: " .. tostring(err)) end
            end)
            return stepDone(isRepair, "sent " .. tostring(step.name) .. " with recorded data")
        end
        if not api then MAC.status = head .. ": waiting for native ability controller"; return end
        -- Native handler keeps its locks and callback data (0208.lua:1437-1480); no confirmation exists.
        api.store.UseAbility:Fire(model, step.name)
        return stepDone(isRepair, "fired " .. tostring(step.name))
    else
        return stepDone(isRepair, "unknown op; skipped")
    end
end
-- In-match difficulty vote (Views.Difficulty 0729.lua:124-130,227-231,327-339): while
-- HasDifficultyVote and not HasDifficultyVoteCompleted, Difficulty Vote <name> then Ready.
local function difficultyTick()
    if not MAC.playing or gsAttr("HasDifficultyVote") ~= true or gsAttr("HasDifficultyVoteCompleted") == true then
        if gsAttr("HasDifficultyVote") ~= true then MAC.diffVoted = nil end
        return
    end
    local last = CFG.Last
    if MAC.diffVoted or MAC.busyNet or type(last.difficulty) ~= "string" then return end
    local map = gsAttr("MapName")
    if last.map and map and map ~= last.map then return end
    if not resolveNet() then return end
    MAC.diffVoted = true
    Log.info("vote difficulty " .. last.difficulty .. " + Ready")
    invoke("vote", function()
        net.difficulty:InvokeServer("Vote", last.difficulty)
        return net.difficulty:InvokeServer("Ready")
    end)
end
local function voteTick()
    local rep = stateRep("VoteReplicator")
    if not (rep and rep:GetAttribute("Enabled") == true) then MAC.voteRep, MAC.voted = nil, {}; return end
    if rep ~= MAC.voteRep then MAC.voteRep, MAC.voted = rep, {} end
    local title = rep:GetAttribute("Title")
    if type(title) ~= "string" or MAC.voted[title] or MAC.busyNet then return end
    local allowed
    if title == "Restart?" then
        allowed = MAC.playing
    elseif title == "Ready?" then
        -- Native Ready calls Skip; native Unready calls Veto (1682.lua:158-160).
        if not MAC.playing or gsAttr("GameStarted") == true or gsAttr("GameOver") == true then return end
        local entry = selectedMacro()
        local data = entry and readMacro(entry.path)
        allowed = data and #data.steps > 0 and validateMacro(data)
    else
        allowed = CFG.AutoSkip
    end
    if not allowed or not resolveNet() then return end
    MAC.voted[title] = true
    Log.info("vote Skip on '" .. title .. "'")
    invoke("vote", function() return net.voting:InvokeServer("Skip") end)
end
-- Return to Lobby as the native rewards button does (Views.NewRewards 0742.lua:502-520):
-- Teleporting=true, wait up to 45s for ReadyToTeleport, wait 2s, Teleport fireServer "backToLobby".
local function goLobby(why)
    if MAC.lobbySent or not CFG.LobbyQueue or not resolveNet() then return false end
    MAC.lobbySent = os.clock()
    MAC.status = "Returning to lobby: " .. why
    Log.info("loop: " .. why .. " -> back to lobby")
    task.spawn(function()
        LP:SetAttribute("Teleporting", true)
        local deadline = os.clock() + 45
        while not LP:GetAttribute("ReadyToTeleport") and os.clock() < deadline and not M.closed do task.wait(0.25) end
        if M.closed then return end
        if not LP:GetAttribute("ReadyToTeleport") then
            LP:SetAttribute("Teleporting", nil); MAC.lobbySent = nil
            Log.warn("lobby return: progress still saving; will retry"); return
        end
        task.wait(2)
        local ok, err = pcall(function() net.teleport:fireServer("backToLobby") end)
        if not ok then Log.err("backToLobby failed: " .. tostring(err)) end
    end)
    return true
end
-- ===== Engine data collector (rung 1: reads and local raycasts only; never sends) =====
-- Feeds the offline strategy engine. Writes workspace/tds_engine/:
--   <Map>/map.json          path points per path (GameState.Paths[team][i].Points, 6785.lua:402-450)
--   <Map>/spots.json        valid spots per tower footprint group from the game's own placement check
--                           SharedGameFunctions.CheckTowerCollisions(name, pos, team, blockers)
--                           (6785.lua:297-386; preview caller 0214.lua:475-510; also the server's module)
--   <Map>_<Diff>/match-*.json  observed waves: enemies (NPCReplicator 1789.lua:333-347,694-702),
--                           positive cash per wave, our towers at each wave start, result
--   towers/<name>.json, enemies/<type>.json   Content.*.<name>.Stats as plain JSON
local ENGINE_DIR = "tds_engine"
local OBS = {seen = setmetatable({}, {__mode = "k"}), waves = {}, wrote = {}, scan = nil}
local function plain(v, depth, seen)
    local kind = typeof(v)
    if kind == "number" then return v == v and v or nil end
    if kind == "string" or kind == "boolean" then return v end
    if kind == "Vector3" then return {v.X, v.Y, v.Z} end
    if kind == "Vector2" then return {v.X, v.Y} end
    if kind == "EnumItem" then return tostring(v) end
    if kind ~= "table" or depth > 8 or seen[v] then return nil end
    seen[v] = true
    local count = 0
    for _ in pairs(v) do count += 1 end
    local out = {}
    if count > 0 and count == #v then
        for _, x in ipairs(v) do
            local px = plain(x, depth + 1, seen)
            if px ~= nil then out[#out + 1] = px end
        end
    else
        for k, x in pairs(v) do
            local px = plain(x, depth + 1, seen)
            if px ~= nil then out[tostring(k)] = px end
        end
    end
    seen[v] = nil
    return out
end
local function writeJson(path, data)
    local ok, err = pcall(function()
        local dir = ""
        for part in path:gmatch("([^/]+)/") do
            dir = dir == "" and part or (dir .. "/" .. part)
            pcall(makefolder, dir)
        end
        writefile(path, Http:JSONEncode(data))
    end)
    if not ok then Log.warn("engine write failed " .. path .. ": " .. tostring(err)) end
    return ok
end
local function safeKey(s) return (tostring(s):gsub("[^%w_%-]", "_")) end
local function exportStats(kind, folderPath, name)
    local key = kind .. "/" .. safeKey(name)
    if OBS.wrote[key] or OBS.wrote[folderPath .. "/" .. name] then return end
    OBS.wrote[folderPath .. "/" .. name] = true
    local folder = find(folderPath)
    local node = folder and folder:FindFirstChild(name)
    local module = node and node:FindFirstChild("Stats")
    if not module then return end
    OBS.wrote[key] = true
    local ok, data = pcall(require, module)
    if ok and type(data) == "table" then
        writeJson(ENGINE_DIR .. "/" .. key .. ".json", {name = name, placeVersion = game.PlaceVersion, stats = plain(data, 0, {})})
    end
end
local function localTeam()
    local reps = loadedModule("Client.Modules.Replicators.PlayerReplicator")
    local ok, raw = pcall(function() return reps.GetLocalPlayerRaw() end)
    return ok and type(raw) == "table" and raw.Team or nil
end
local function pathsFor(team)
    local gs = loadedModule("Shared.Modules.GameState")
    local all = type(gs) == "table" and type(gs.Paths) == "table" and gs.Paths
    if not all then return nil end
    local mine = all[team] or all[tostring(team)]
    if type(mine) ~= "table" then return nil end
    local out = {}
    for id, path in pairs(mine) do
        if tonumber(id) and type(path) == "table" and type(path.Points) == "table" then
            local pts = {}
            for _, p in ipairs(path.Points) do
                if typeof(p) == "Vector3" then pts[#pts + 1] = {p.X, p.Y, p.Z} end
            end
            if #pts > 1 then out[#out + 1] = {id = tonumber(id), points = pts} end
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return #out > 0 and out or nil
end
local function exportMap()
    local map = gsAttr("MapName")
    if type(map) ~= "string" or OBS.mapDone == map then return OBS.mapDone == map end
    local team = localTeam()
    local paths = team ~= nil and pathsFor(team)
    if not paths then return false end
    local lo, hi = {math.huge, math.huge, math.huge}, {-math.huge, -math.huge, -math.huge}
    for _, path in ipairs(paths) do
        for _, p in ipairs(path.points) do
            for i = 1, 3 do lo[i] = math.min(lo[i], p[i]); hi[i] = math.max(hi[i], p[i]) end
        end
    end
    OBS.mapDone, OBS.team, OBS.bounds = map, team, {lo = lo, hi = hi}
    -- Enum values decode stats (Modifier numbers in enemy Attributes, TowerType, StatusEffect keys).
    local enum = loadedModule("Shared.Modules.Enum")
    if type(enum) == "table" and not OBS.wrote.enums then
        OBS.wrote.enums = writeJson(ENGINE_DIR .. "/enums.json", {placeVersion = game.PlaceVersion, enums = plain(enum, 0, {})})
    end
    writeJson(ENGINE_DIR .. "/" .. safeKey(map) .. "/map.json", {map = map, team = plain(team, 0, {}),
        placeVersion = game.PlaceVersion, paths = paths, bounds = {lo = lo, hi = hi}})
    Log.info(string.format("engine: map %s exported (%d path(s))", map, #paths))
    return true
end
-- Tower names worth scanning: equipped (PlayerReplicator EquippedTowers string), owned, and the
-- selected macro's placements; only names that exist in Content.Tower.
local function equippedNames()
    local rep = myPlayerRep()
    local raw = rep and rep:GetAttribute("EquippedTowers")
    local out = {}
    if type(raw) ~= "string" then return out end
    local ok, list = pcall(Http.JSONDecode, Http, raw:match("%b[]") or "[]")
    if ok and type(list) == "table" then
        for _, n in ipairs(list) do if type(n) == "string" and n ~= "" then out[#out + 1] = n end end
    end
    return out
end
local function scanNames()
    local names, list = {}, {}
    local towers = find("Content.Tower")
    local function add(n) if type(n) == "string" and not names[n] and towers and towers:FindFirstChild(n) then names[n] = true; list[#list + 1] = n end end
    for _, n in ipairs(equippedNames()) do add(n) end
    for _, t in pairs(ownedTowers()) do add(t.rep:GetAttribute("Name")) end
    local entry = selectedMacro()
    local data = entry and readMacro(entry.path)
    for _, step in ipairs(data and data.steps or {}) do if step.op == "place" then add(step.name) end end
    return list
end
-- Grid scan with the native check, chunked so a frame never stalls. Footprints are grouped by
-- tower Class + BoundarySize (the only inputs the check reads from the tower, 6785.lua:300-303).
local function startScan(stepStuds)
    if OBS.scan then return false, "scan already running" end
    if not exportMap() then return false, "map paths not ready" end
    local shared = loadedModule("Shared.Modules.SharedGameFunctions")
    if type(shared) ~= "table" or type(shared.CheckTowerCollisions) ~= "function" then return false, "placement check not loaded" end
    local groups, order = {}, {}
    for _, name in ipairs(scanNames()) do
        exportStats("towers", "Content.Tower", name)
        local folder = find("Content.Tower")
        local ok, stats = pcall(require, folder[name]:FindFirstChild("Stats"))
        local props = ok and type(stats) == "table" and type(stats.Properties) == "table" and stats.Properties or {}
        local key = tostring(props.Class) .. ":" .. tostring(props.BoundarySize)
        if not groups[key] then groups[key] = {probe = name, towers = {}, class = tostring(props.Class), boundary = props.BoundarySize}; order[#order + 1] = key end
        table.insert(groups[key].towers, name)
    end
    if #order == 0 then return false, "no towers to scan" end
    local step = stepStuds or 2
    local b, margin = OBS.bounds, 60
    local top = b.hi[2] + 40
    OBS.scan = {done = 0, total = 0}
    local map = OBS.mapDone
    task.spawn(function()
        local out = {map = map, step = step, placeVersion = game.PlaceVersion, groups = {}}
        local budget = 0
        for _, key in ipairs(order) do
            local g = groups[key]
            local spots = {}
            for x = b.lo[1] - margin, b.hi[1] + margin, step do
                for z = b.lo[3] - margin, b.hi[3] + margin, step do
                    if M.closed then OBS.scan = nil; return end
                    local ok, valid, hit = pcall(shared.CheckTowerCollisions, g.probe, Vector3.new(x, top, z), OBS.team, {})
                    local p = ok and valid and hit and hit.Position
                    if typeof(p) == "Vector3" then
                        spots[#spots + 1] = {math.floor(p.X * 10 + 0.5) / 10, math.floor(p.Y * 10 + 0.5) / 10, math.floor(p.Z * 10 + 0.5) / 10}
                    elseif ok and valid == false and type(hit) == "table" then
                        -- (false, tower) is returned only after the terrain test passed (6785.lua:323-359):
                        -- buildable ground under an existing tower. Kept with a 4th field = 1 (occupied),
                        -- so a scan at any wave still yields the full map.
                        local part = hit.PrimaryPart
                        local y = part and typeof(part.Position) == "Vector3" and part.Position.Y or b.lo[2]
                        spots[#spots + 1] = {x, math.floor(y * 10 + 0.5) / 10, z, 1}
                    end
                    OBS.scan.done += 1
                    budget += 1
                    if budget >= 400 then budget = 0; task.wait() end
                end
            end
            out.groups[#out.groups + 1] = {class = g.class, boundary = g.boundary, towers = g.towers, spots = spots}
            Log.info(string.format("engine: %s footprint %s -> %d valid spots", map, key, #spots))
        end
        writeJson(ENGINE_DIR .. "/" .. safeKey(map) .. "/spots.json", out)
        OBS.scan = nil
        OBS.lastScan = string.format("%s: %d footprint group(s)", map, #out.groups)
        OBS.scannedMap = map
    end)
    return true
end
local mergeWaves
-- "Plan this map": scan spots if this map has none, export the equipped towers' stats, then write
-- tds_engine/requests/<Map_Diff>.json. tds-engine watch (PC) answers in <Map_Diff>.result.json and
-- writes the plan into the macro library; the module then selects it.
local PLAN = {}
local function planRequest()
    local key, map = macroKey(), gsAttr("MapName")
    if not key or type(map) ~= "string" then return false, "join a match first" end
    local towers = equippedNames()
    if #towers == 0 then return false, "no equipped towers found" end
    for _, n in ipairs(towers) do exportStats("towers", "Content.Tower", n) end
    exportMap()
    local spotsFile = ENGINE_DIR .. "/" .. safeKey(map) .. "/spots.json"
    if OBS.scannedMap ~= map and not (isfile and isfile(spotsFile)) then
        local ok, why = startScan(2)
        if not ok and not OBS.scan then return false, why end
        PLAN.stage, PLAN.key = "scan", key
        return true
    end
    PLAN.id = os.time() * 1000 + math.random(0, 999)
    PLAN.stage, PLAN.key, PLAN.sent = "wait", key, os.clock()
    writeJson(ENGINE_DIR .. "/requests/" .. key .. ".json", {id = PLAN.id, map = map, difficulty = gsAttr("Difficulty"),
        mode = gsAttr("GameMode"), towers = towers})
    Log.info("engine: plan requested for " .. key .. " with " .. table.concat(towers, ", "))
    return true
end
local function planTick()
    if PLAN.stage == "scan" then
        if OBS.scan then MAC.status = string.format("Engine: scanning spots (%d checks)", OBS.scan.done); return end
        PLAN.stage = nil
        local ok, why = planRequest()
        if not ok then MAC.status = "Engine: " .. tostring(why) end
        return
    end
    if PLAN.stage ~= "wait" then return end
    local ok, res = pcall(function() return Http:JSONDecode(readfile(ENGINE_DIR .. "/requests/" .. PLAN.key .. ".result.json")) end)
    if ok and type(res) == "table" and res.id == PLAN.id then
        PLAN.stage = nil
        if not res.ok then
            MAC.status = "Engine: " .. tostring(res.error)
            Log.warn("engine plan failed: " .. tostring(res.error))
            return
        end
        refreshLibrary(PLAN.key)
        for i, entry in ipairs(LIB.list) do
            if type(res.file) == "string" and entry.path:sub(-#res.file) == res.file then
                LIB.sel = i
                CFG.Selected[PLAN.key] = entry.path
                configOwner.save()
                resetPlayback()
            end
        end
        MAC.status = "Engine plan selected: " .. tostring(res.result)
        Log.info(string.format("engine plan ready in %.1fs: %s (%s steps; towers %s%s)", tonumber(res.seconds) or 0,
            tostring(res.result), tostring(res.steps), table.concat(res.towers or {}, ", "),
            (type(res.noStats) == "table" and #res.noStats > 0) and ("; no stats: " .. table.concat(res.noStats, ", ")) or ""))
        return
    end
    if os.clock() - PLAN.sent > 30 then
        PLAN.stage = nil
        MAC.status = "Engine: no answer in 30s (is tds-engine watch running?)"
        Log.warn("engine: no answer for " .. PLAN.key .. " in 30s")
    else
        MAC.status = "Engine: planning..."
    end
end
local function flushMatch(result)
    local key = macroKey()
    if not key or next(OBS.waves) == nil then return end
    local waves = {}
    for w, data in pairs(OBS.waves) do waves[tostring(w)] = data end
    local path = string.format("%s/%s/match-%s.json", ENGINE_DIR, key, OBS.started or os.date("%Y%m%d-%H%M%S"))
    writeJson(path, {map = gsAttr("MapName"), difficulty = gsAttr("Difficulty"), mode = gsAttr("GameMode"),
        placeVersion = game.PlaceVersion, result = result, macro = MAC.macro and MAC.macro.name, waves = waves})
    if result ~= "in progress" then mergeWaves(key, result) end
end
-- Merged wave table per map/difficulty (waves.json). Every match fills what it saw, from any start
-- wave and in any order: a complete observation (seen from its wave start) replaces a partial one;
-- between two complete ones the larger spawn list wins. Coverage says which waves are still missing.
function mergeWaves(key, result)
    local file = string.format("%s/%s/waves.json", ENGINE_DIR, key)
    local okRead, old = pcall(function() return Http:JSONDecode(readfile(file)) end)
    local merged = okRead and type(old) == "table" and type(old.waves) == "table" and old or {waves = {}}
    merged.map, merged.difficulty, merged.mode = gsAttr("MapName"), gsAttr("Difficulty"), gsAttr("GameMode")
    merged.placeVersion = game.PlaceVersion
    for w, slot in pairs(OBS.waves) do
        local k, prev = tostring(w), merged.waves[tostring(w)]
        local hp, shield = 0, 0
        for _, e in ipairs(slot.enemies) do hp += e.hp or 0; shield += e.shield or 0 end
        local cand = {complete = slot.complete == true, enemies = slot.enemies, income = slot.income,
            startCash = slot.startCash, towers = slot.towers, duration = slot.duration, refunds = slot.refunds,
            base = slot.base, baseEnd = slot.baseEnd, baseMax = slot.baseMax,
            count = #slot.enemies, totalHp = hp, totalShield = shield, seen = ((prev and prev.seen) or 0)}
        local better = prev == nil
            or (cand.complete and not prev.complete)
            or (cand.complete == prev.complete and cand.count > (prev.count or 0))
        if cand.count > 0 or prev == nil then
            if better then cand.seen += 1; merged.waves[k] = cand elseif prev then prev.seen = (prev.seen or 0) + 1 end
        end
    end
    local top = merged.lastWave or 0
    for k in pairs(merged.waves) do top = math.max(top, tonumber(k) or 0) end
    if result == "won" then merged.finalWave = math.max(merged.finalWave or 0, wave()) end
    merged.lastWave = math.max(top, merged.finalWave or 0)
    local missing, partial = {}, {}
    for w = 1, merged.lastWave do
        local slot = merged.waves[tostring(w)]
        if not slot then missing[#missing + 1] = w elseif not slot.complete then partial[#partial + 1] = w end
    end
    merged.missing, merged.partial = missing, partial
    OBS.coverage = string.format("waves 1-%d: %d missing, %d partial%s", merged.lastWave, #missing, #partial,
        merged.finalWave and "" or " (final wave unknown)")
    writeJson(file, merged)
end
local function observeTick()
    if not CFG.Collect or gsAttr("GameStarted") ~= true or gsAttr("GameOver") == true then return end
    local w = wave()
    if not OBS.started then
        -- Joined mid-match (inject or reload at wave 14): that first wave is partial; later ones are whole.
        OBS.started, OBS.waves, OBS.joinWave = os.date("%Y%m%d-%H%M%S"), {}, w
        exportMap()
        if w > 1 then Log.info(string.format("engine: observing from wave %d; a restart fills waves 1-%d", w, w - 1)) end
    end
    local slot = OBS.waves[w]
    if not slot then
        -- A wave is complete only once it has ended and was watched from its start.
        for _, older in pairs(OBS.waves) do if older.complete == nil then older.complete = older.whole end end
        local prev = OBS.waves[OBS.curWave]
        if prev and OBS.waveStart then prev.duration = math.floor((gameClock() - OBS.waveStart) * 10 + 0.5) / 10 end
        -- Base health (GameStateReplicator Health/MaxHealth; default 100, mode-adjusted, 6322.lua:24-30,282,322).
        local base = tonumber(gsAttr("Health"))
        if prev then prev.baseEnd = base end
        slot = {enemies = {}, income = 0, towers = {}, startCash = cash(), whole = not (w == OBS.joinWave and w > 1),
            base = base, baseMax = tonumber(gsAttr("MaxHealth"))}
        OBS.waves[w], OBS.waveStart, OBS.curWave = slot, gameClock(), w
        for _, t in pairs(ownedTowers()) do
            local name = t.rep:GetAttribute("Name")
            slot.towers[#slot.towers + 1] = {name, t.rep:GetAttribute("Upgrade") or 0}
            if type(name) == "string" then exportStats("towers", "Content.Tower", name) end
        end
        if w > 0 then flushMatch("in progress") end
    end
    -- Income excludes sell refunds: a tick where our tower count dropped is not counted.
    local c, owned = cash(), 0
    for _ in pairs(ownedTowers()) do owned += 1 end
    local sold = OBS.lastOwned ~= nil and owned < OBS.lastOwned
    if c and OBS.lastCash and c > OBS.lastCash then
        if sold then slot.refunds = (slot.refunds or 0) + c - OBS.lastCash else slot.income += c - OBS.lastCash end
    end
    OBS.lastCash, OBS.lastOwned = c, owned
    local now = os.clock()
    if OBS.nextNpc and now < OBS.nextNpc then return end
    OBS.nextNpc = now + 0.5
    local folder = workspace:FindFirstChild("NPCs")
    local npc = loadedModule("Client.Modules.Replicators.NPCReplicator")
    if not (folder and type(npc) == "table") then return end
    for _, child in ipairs(folder:GetChildren()) do
        if not OBS.seen[child] then
            local ok, e = pcall(function() return npc.GetNPCFromModel(child) or npc.GetNPCFromFolder(child) end)
            if ok and type(e) == "table" and type(e.MaxHealth) == "number" then
                OBS.seen[child] = true
                local rep = e.Replicator
                local function get(k) local okGet, v = pcall(function() return rep:Get(k) end); return okGet and v or nil end
                local kind = e.Type or get("ModelName") or child.Name
                local model = get("ModelName") or kind
                -- Per-spawn modifiers (Lead, Boss, immunities, Shield...) from the StatusEffects
                -- replicator (1789.lua:525, read like 1806.lua:105) plus every replicator attribute.
                local mods, attrs = {}, {}
                pcall(function()
                    for k, v in e.Modifiers:GetAllStates() do if v ~= nil and v ~= false then mods[#mods + 1] = tostring(k) end end
                end)
                table.sort(mods)
                pcall(function()
                    -- NPCReplicator attributes live on the replicator folder (u18.Folder, 1789.lua:141).
                    local holder = (rep and rep.Folder) or e.Folder or child
                    for k, v in holder:GetAttributes() do
                        local pv = plain(v, 0, {})
                        if pv ~= nil then attrs[k] = pv end
                    end
                end)
                slot.enemies[#slot.enemies + 1] = {type = tostring(kind), model = tostring(model), mods = mods, attrs = attrs,
                    hp = e.MaxHealth, shield = e.MaxShield or 0,
                    speed = get("BaseSpeed"), defense = get("Defense"), path = e.PathName,
                    dist = tonumber(e.PathDistance or get("PathDistance")),
                    t = math.floor((gameClock() - (OBS.waveStart or gameClock())) * 10 + 0.5) / 10}
                -- Stats are keyed by ModelName (Asset("NewEnemies", ModelName), 1789.lua:144).
                exportStats("enemies", "Content.NewEnemies", tostring(model))
                exportStats("enemies", "Content.Enemies", tostring(model))
            end
        end
    end
end
local function observeEnd(result)
    -- A lost final wave may not have finished spawning.
    local last = OBS.waves[wave()]
    if last then last.complete = result == "won" and last.whole; last.baseEnd = tonumber(gsAttr("Health")) end
    if OBS.started then
        flushMatch(result)
        Log.info("engine: match observation saved (" .. result .. "); " .. tostring(OBS.coverage))
    end
    OBS.started, OBS.waves, OBS.lastCash, OBS.lastOwned, OBS.curWave = nil, {}, nil, nil, nil
end
local REMATCH_MODES = {PVP = true, Survival = true, Hardcore = true, Halloween2026 = true}
local function matchSummary(result)
    local data, s = MAC.macro, MAC.stats
    MAC.session[result] = (MAC.session[result] or 0) + 1
    Log.info(string.format("match %s: wave %d, base %s/%s, steps %d/%d, skipped %d, rebuilds %d, %.0fs | session %dW %dL",
        result, s.wave or 0, tostring(gsAttr("Health") or "?"), tostring(gsAttr("MaxHealth") or "?"),
        math.max(0, MAC.index - 1), data and #data.steps or 0, s.skipped, s.rebuilds,
        os.clock() - (s.started or os.clock()), MAC.session.won or 0, MAC.session.lost or 0))
    if result == "lost" then
        MAC.lossWaves[#MAC.lossWaves + 1] = s.wave or 0
        local n = #MAC.lossWaves
        if n >= 3 and math.abs(MAC.lossWaves[n] - MAC.lossWaves[n - 2]) <= 2 then
            Log.warn(string.format("macro lost 3 times near wave %d; the recording may be too weak for this map", s.wave or 0))
        end
    else
        MAC.lossWaves = {}
    end
end
local function endTick()
    if gsAttr("GameOver") ~= true then
        if MAC.wasOver then
            -- Restart can arrive before the rewards delay ends. Reset before the first live tick.
            MAC.wasOver, MAC.endHandled, MAC.endAt, MAC.playWave, MAC.endTries, MAC.summarized = false, false, nil, nil, 0, false
            resetPlayback()
            Log.info("match reset observed; macro rewound")
        end
        return
    end
    MAC.wasOver = true
    local mode, me = gsAttr("GameMode"), myPlayerRep()
    local winner = gsAttr("WinningTeam")
    local won = mode == "PVP" or (winner ~= nil and me ~= nil and winner == me:GetAttribute("Team"))
    if OBS.started then observeEnd(won and "won" or "lost") end
    if not MAC.summarized and MAC.playing and MAC.macro then MAC.summarized = true; matchSummary(won and "won" or "lost") end
    if not MAC.playing then MAC.endAt = nil; MAC.status = won and "Match won" or "Match lost"; return end
    MAC.endAt = MAC.endAt or os.clock()
    local since = os.clock() - MAC.endAt
    if MAC.endHandled then
        -- Watchdog: the results screen should be gone ~30s after the vote/rematch.
        if since > 40 + 45 * MAC.endTries then
            MAC.endTries += 1
            if MAC.endTries <= 1 then
                Log.warn("watchdog: still on results; retrying the end-of-match action")
                MAC.endHandled, MAC.voted = false, {}
            else
                goLobby("results screen stuck")
            end
        end
        return
    end
    if since < 6 then MAC.status = "Match over (" .. (won and "won" or "lost") .. "); settling rewards"; return end
    if not resolveNet() then return end
    MAC.endHandled = true
    if not won then MAC.status = "Lost; voting Restart"; Log.info("loop: loss -> Restart? vote"); return end
    if not REMATCH_MODES[mode] or gsAttr("StoryChapter") then
        if not goLobby("won; mode " .. tostring(mode) .. " has no Play Again") then
            MAC.status = "Won; mode " .. tostring(mode) .. " has no Play Again (loop idle)"; Log.warn(MAC.status)
        end
        return
    end
    if LP:GetAttribute("IsPartyHost") == false then
        MAC.status = "Won; only the party leader can Play Again"; Log.warn(MAC.status); return
    end
    MAC.status = "Won; Play Again (Rematch) sent"
    Log.info("loop: win -> GameManager Rematch")
    local ok, err = pcall(function() net.game:fireServer("Rematch") end)
    if not ok then Log.err("Rematch failed: " .. tostring(err)) end
end
-- Lobby re-queue (lobby dump 3260590327/2026-11-09T04-43-34Z, FAIL with gaps): elevators carry the
-- Elevator tag and Map/Type/Players/Capacity attributes (tree.txt:185-547). Standing on an
-- elevator's Touch part lets the native ElevatorController send Enter (3341.lua:297-307).
-- Survival elevator attributes were not captured: PROBE-REQUIRED.
local function elevatorFits(model, want)
    if model:GetAttribute("Map") ~= want.map then return false end
    local kind = model:GetAttribute("Type")
    if kind ~= nil and want.mode ~= nil and tostring(kind):lower() ~= tostring(want.mode):lower() then return false end
    local players, cap = model:GetAttribute("Players"), model:GetAttribute("Capacity")
    if type(players) == "number" and type(cap) == "number" and players >= cap then return false end
    local touch = model:FindFirstChild("Touch", true)
    return touch and touch:IsA("BasePart") and touch or false
end
-- UI queue (lobby dump dumps/3260590327/2026-11-23T15-54-42Z, FAIL: time budget; matchmaking stack
-- captured): the Play menu calls MatchmakingController:createParty(true) when not in a party, then
-- startMatchmaking(mode:lower(), count, night, difficulty) (2296.lua:1830-1845,2337-2354;
-- controller 1580.lua:419-445; network 1581.lua:125-213, channel Multiplayer). The map is picked
-- later, in the match's intermission (see intermissionTick).
local function queueViaUI(want)
    local mm = loadedModule("Client.Interfaces.LegacyInterface.Controllers.MatchmakingController")
    if type(mm) ~= "table" or type(mm.startMatchmaking) ~= "function" then return nil, "matchmaking controller not loaded" end
    local store = loadedModule("Client.Interfaces.Stores.Lobby.MatchmakingStore")
    local okParty, inParty = pcall(function() return store.getIsInParty() end)
    if not (okParty and inParty) then
        local okCreate, created = pcall(mm.createParty, mm, true)
        if not (okCreate and created == true) then return false, "could not create a party" end
    end
    if type(mm.setCount) == "function" then pcall(mm.setCount, mm, 1) end
    local ok, started, why = pcall(mm.startMatchmaking, mm, tostring(want.mode or "survival"):lower(), 1, nil, want.difficulty)
    if not ok then return false, tostring(started) end
    return started == true, why
end
local function lobbyTick()
    local want = CFG.Last
    if not (MAC.playing and CFG.LobbyQueue and type(want.map) == "string") then return end
    if LP:GetAttribute("Teleporting") then MAC.status = "Lobby: teleporting to " .. want.map; return end
    local now = os.clock()
    if MAC.lobbyNext and now < MAC.lobbyNext then return end
    MAC.lobbyNext = now + 2
    if MAC.queuedAt then
        if now - MAC.queuedAt < 120 then MAC.status = string.format("Lobby: queued %s %s", tostring(want.mode), tostring(want.difficulty)); return end
        Log.warn("lobby: no match after 120s in queue; queueing again")
        MAC.queuedAt = nil
    end
    local started, why = queueViaUI(want)
    if started then
        MAC.queuedAt = now
        Log.info(string.format("lobby: queued %s %s through the Play menu (map %s is voted in intermission)",
            tostring(want.mode), tostring(want.difficulty), want.map))
        return
    elseif started == false then
        MAC.lobbyNext = now + 10
        MAC.status = "Lobby: queue failed: " .. tostring(why)
        Log.warn("lobby: queue failed: " .. tostring(why))
        return
    end
    -- Controller not loaded: fall back to elevators.
    if MAC.lobbyEntered then
        if now - MAC.lobbyEntered < 90 then MAC.status = "Lobby: in elevator for " .. want.map; return end
        Log.warn("lobby: no teleport after 90s; leaving the elevator and retrying")
        MAC.lobbyEntered = nil
        if resolveNet() then pcall(function() net.elevators:invokeServer("Leave") end) end -- 3341.lua:337-340
        return
    end
    local root = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
    if not root then MAC.status = "Lobby: waiting for character"; return end
    local tagged = game:GetService("CollectionService"):GetTagged("Elevator")
    for _, model in ipairs(tagged) do
        local touch = elevatorFits(model, want)
        if touch then
            root.CFrame = touch.CFrame + Vector3.new(0, 2, 0)
            if type(firetouchinterest) == "function" then
                pcall(firetouchinterest, root, touch, 0); pcall(firetouchinterest, root, touch, 1)
            end
            MAC.lobbyEntered = now
            Log.info(string.format("lobby: stepping into %s elevator for %s", tostring(model:GetAttribute("Type")), want.map))
            return
        end
    end
    MAC.status = string.format("Lobby: waiting for a %s elevator (%d seen)", want.map, #tagged)
end
-- Roblox disconnects a client after ~20 min without input; the match dump has no game AFK logic
-- (no Idled/AFK matches). VirtualUser input stays on this client.
local function antiIdle()
    if not CFG.AntiAFK then return end
    local ok, err = pcall(function()
        local vu = game:GetService("VirtualUser")
        vu:CaptureController(); vu:ClickButton2(Vector2.new(0, 0))
    end)
    Log.info("anti-AFK nudge " .. (ok and "sent" or ("failed: " .. tostring(err))))
end
-- Intermission (match dump dumps/5591597781/2026-11-23T16-01-18Z, incomplete: no 00_RESULT; scripts
-- captured): the IntermissionLobby-tagged model has Boards/Board<n>; board n shows
-- workspace:GetAttribute("Map"..n) and owns a client ProximityPrompt on Hitboxes.VotePlatform whose
-- trigger sends LobbyVoting "Vote", map, character position (LobbyBoard 1730.lua:104-160;
-- IntermissionLobbyReplicator 1783.lua:263-305). Ready/Veto are the IntermissionStore signals the
-- buttons fire (0725.lua:185-194 -> 1783.lua:426-433).
local function intermissionTick()
    local want = CFG.Last.map
    if not (MAC.playing and CFG.LobbyQueue and type(want) == "string") or gsAttr("GameStarted") == true then return end
    local okTag, tagged = pcall(function() return game:GetService("CollectionService"):GetTagged("IntermissionLobby") end)
    local lobby = okTag and type(tagged) == "table" and tagged[1]
    local boards = lobby and lobby:FindFirstChild("Boards")
    if not boards then MAC.inter = nil; return end
    local now = os.clock()
    MAC.inter = MAC.inter or {}
    local st = MAC.inter
    if st.next and now < st.next then return end
    st.next = now + 1
    local store = loadedModule("Client.Interfaces.Stores.Game.IntermissionStore")
    if st.voted then
        if not st.ready and now - st.voted >= 2 and type(store) == "table" and store.Ready then
            st.ready = true
            pcall(function() store.setIsReady(true); store.Ready:Fire() end)
            Log.info("intermission: ready")
        end
        return
    end
    local board
    for n = 1, 8 do
        if workspace:GetAttribute("Map" .. n) == want then board = boards:FindFirstChild("Board" .. n); if board then break end end
    end
    if not board then
        if not st.vetoed and type(store) == "table" and store.Veto then
            st.vetoed = true
            pcall(function() store.Veto:Fire() end)
            Log.info("intermission: " .. want .. " not offered; vetoed once")
        else
            MAC.status = "Intermission: " .. want .. " not offered"
        end
        return
    end
    local platform = board:FindFirstChild("VotePlatform", true)
    local prompt
    for _, d in ipairs(platform and platform:GetDescendants() or {}) do
        if d:IsA("ProximityPrompt") then prompt = d; break end
    end
    local root = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
    if not (prompt and root) then MAC.status = "Intermission: waiting for the vote board"; return end
    if (root.CFrame.Position - platform.CFrame.Position).Magnitude > 8 then
        root.CFrame = platform.CFrame + Vector3.new(0, 3, 0) -- prompt range is 10 (1730.lua:128)
        return
    end
    if type(fireproximityprompt) ~= "function" then MAC.status = "Intermission: no fireproximityprompt; vote manually"; return end
    if pcall(fireproximityprompt, prompt) then
        st.voted = now
        Log.info("intermission: voted " .. want .. " on " .. board.Name)
    end
end
local function macroTick()
    if game.PlaceId == LOBBY then return lobbyTick() end
    intermissionTick()
    planTick()
    if MAC.recordArmed and not MAC.recording and macroKey() then setRecording(true) end
    endTick()
    if MAC.recording then
        recordTick()
        -- Auto-save when the match ends, so a finished run is never lost to a teleport.
        if gsAttr("GameOver") == true and not MAC.saveFailed then
            Log.info("macro recording auto-saved at match end")
            setRecording(false)
        end
    end
    if MAC.playing then
        if not MAC.stats.started and gsAttr("GameStarted") == true then MAC.stats.started = os.clock() end
        playTick()
    end
    observeTick()
    difficultyTick()
    voteTick()
end
function M.destroy()
    if M.closed then return true end
    if MAC.recording then return false, "Stop Record run and verify it saved before unloading" end
    if Shell and Shell.W then
        local ok, reason = Shell.W.flush()
        if ok == false then return false, reason end
    end
    local savedOK, reason = configOwner.flush()
    if not savedOK then Log.err("unload deferred: config flush failed"); return false, reason end
    configOwner.close()
    if api and chain and CFG.AutoCTA then pcall(chainSummary, api.ticks.getTime(), "unload") end
    tapTroops(false)
    M.closed = true; M.ready = false; CFG.AutoCTA = false; MAC.playing = false; MAC.recording = false
    for _, c in ipairs(conns) do c:Disconnect() end
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION .. "; no future requests (existing buffs expire natively)")
    return true
end
local function boot()
    Shell = Kit.moduleShell({id = "tower-defense-simulator", title = "Tower Defense Simulator", version = BUILD_VERSION,
        subtitle = "Commander Call to Arms chain", gameId = GAME_ID, placeId = LOBBY,
        tabs = {"Commander", "Macro", "Settings"}, cfg = CFG, save = function() return configOwner.save(true) end,
        live = live, conns = conns, reloadSafe = true, onUnload = M.destroy, onSettings = function() Shell.show("Settings") end})
    local W, page = Shell.W, Shell.page("Commander")
    W.section(page, "Call to Arms")
    W.toggle(page, {label = "Auto CTA chain", key = "AutoCTA", set = setEnabled,
        ready = function() return api ~= nil, M.status end,
        desc = "Rotate your level 2+ Commanders without overlapping CTA windows. Stays ON across sessions until OFF or F8."})
    W.statusRow(page, function() return M.status end)
    W.statusRow(page, function() return configOwner.error and "Config save failed; retry before reload" or "Config: local / session OFF" end)
    W.statusRow(page, function() return string.format("Your Commanders: %d | CTA eligible: %d", M.count, M.eligible) end)
    W.section(page, "Timing")
    W.slider(page, {label = "Fire delay after window (game s)", key = "FireDelay", min = 0, max = 3, step = 0.1,
        set = setOption("FireDelay")})
    W.slider(page, {label = "Buff duration (game s)", key = "Duration", min = 5, max = 20, step = 0.5,
        set = setOption("Duration")})
    W.toggle(page, {label = "Auto latency lead", key = "AutoLead", set = setOption("AutoLead"),
        desc = "Send each CTA early by the measured server delay so buffs chain with no gap."})
    W.statusRow(page, function() return string.format("Learned lead: %.2fs", CFG.AutoLead and lead or 0) end)
    W.toggle(page, {label = "Verbose timing log", key = "Verbose", set = setOption("Verbose")})
    W.note(page, "10 game-seconds per CTA; 30s base cooldown. One or two Commanders wait through cooldown gaps; three can cover continuously. Game speed and actual replicated cooldowns drive timing.")
    W.note(page, "Place Commanders with overlapping ranges to buff the same towers. Teammate Commanders are never activated. Sold towers and new upgrades are detected automatically.")
    local mp = Shell.page("Macro")
    W.section(mp, "Record")
    W.toggle(mp, {label = "Record run", get = function() return MAC.recording or MAC.recordArmed == true end, set = setRecording,
        desc = "Arm any time; recording starts when the match loads and saves itself at match end."})
    W.section(mp, "Saved macros (this map)")
    W.statusRow(mp, function()
        local entry = selectedMacro()
        if not entry then return LIB.key and "No macros saved for this map yet" or "Join a match to see this map's macros" end
        return string.format("%d/%d  %s  (%d steps)", LIB.sel, #LIB.list, entry.name, entry.steps)
    end)
    W.button(mp, "Previous", nil, function() stepSelection(-1) end)
    W.button(mp, "Next", nil, function() stepSelection(1) end)
    W.button(mp, "Delete selected", "Press twice to confirm", deleteSelected)
    local nameRow = W.row(mp, 36)
    local nameBox = W.search(nameRow, {placeholder = "New name for the selected macro"})
    W.button(mp, "Rename selected", "Uses the name typed above", function() renameSelected(nameBox.Text) end)
    W.section(mp, "Playback")
    W.toggle(mp, {label = "Play macro", get = function() return MAC.playing end, set = setPlaying,
        desc = "Readies, plays the selected macro, then restarts (loss) or plays again (win) until OFF or F8."})
    W.toggle(mp, {label = "Auto skip votes", key = "AutoSkip", set = setOption("AutoSkip"),
        desc = "Vote Skip on wave/cutscene votes. The Restart? vote belongs to Play macro."})
    W.toggle(mp, {label = "Buy as soon as affordable", key = "Asap", set = setOption("Asap"),
        desc = "Ignore the recorded second within a wave; keep wave order. Use when replay feels slow."})
    W.section(mp, "Unattended")
    W.toggle(mp, {label = "Anti-AFK", key = "AntiAFK", set = setOption("AntiAFK"),
        desc = "Answer Roblox's 20-minute idle kick with a local click."})
    W.toggle(mp, {label = "Lobby re-queue", key = "LobbyQueue", set = setOption("LobbyQueue"),
        desc = "When a match cannot Play Again, return to the lobby, re-enter the last map and vote its difficulty."})
    W.statusRow(mp, function()
        local last, s = CFG.Last, MAC.session
        return string.format("Session %dW %dL | last map %s %s", s.won or 0, s.lost or 0, tostring(last.map or "-"), tostring(last.difficulty or ""))
    end)
    W.statusRow(mp, function() return MAC.loadoutWarn or "Loadout: OK or unknown" end)
    W.statusRow(mp, function()
        local hp, max = tonumber(gsAttr("Health")), tonumber(gsAttr("MaxHealth"))
        if not hp then return "Base HP: - (not in a match)" end
        return string.format("Base HP: %d / %d", hp, max or hp)
    end)
    W.section(mp, "Strategy engine data")
    W.toggle(mp, {label = "Collect engine data", key = "Collect", set = setOption("Collect"),
        desc = "Read-only: logs each wave's enemies and income and exports map paths and stats to tds_engine/."})
    W.button(mp, "Plan this map", "Scans if needed, then the PC engine plans with your equipped towers and selects the result", function()
        local ok, why = planRequest()
        if not ok then MAC.status = "Engine: " .. tostring(why) end
    end)
    W.button(mp, "Scan map spots", "Best at wave 0 before placing", function()
        local ok, why = startScan(2)
        MAC.status = ok and "Engine: scanning valid spots" or ("Engine scan: " .. tostring(why))
    end)
    W.statusRow(mp, function()
        if OBS.scan then return string.format("Engine scan: %d checks", OBS.scan.done) end
        local waves = 0
        for _ in pairs(OBS.waves) do waves += 1 end
        return string.format("Engine: map %s | spots %s | this match %d wave(s) | %s", OBS.mapDone and "saved" or "-",
            OBS.lastScan or "-", waves, OBS.coverage or "no merged waves yet")
    end)
    W.statusRow(mp, function() return MAC.status end)
    W.statusRow(mp, function()
        local key = macroKey() or "-"
        return string.format("Map key: %s | wave %d | playback %s", key, wave(), MAC.playing and "on" or "off")
    end)
    W.note(mp, "Macros live in workspace/tds_macros/<Map>_<Difficulty>/. Edit the \"name\" field in a file to rename it. Playback refuses a macro from another map or one using a tower the game removed. Use the same loadout you recorded with.")
    local settings = Shell.page("Settings")
    W.section(settings, "Session safety")
    W.note(settings, "F8: stop the chain. End: unload. Hiding this page does not stop it. No automatic purchases, upgrades, Support Caravan, cooldown bypass or teammate control.")
    W.note(settings, "A request without a replicated cooldown confirmation pauses the chain instead of retrying. Existing buffs expire normally after OFF/unload. Client data does not prove server acceptance or eliminate enforcement risk.")
    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then
            setEnabled(false); setPlaying(false)
        elseif input.KeyCode == Enum.KeyCode.End then M.destroy() end
    end)
    pcall(function() connect(LP.Idled, antiIdle) end)
    connect(RunService.Heartbeat, function(dt)
        if M.closed or busy then return end
        age += dt
        if age < 0.1 then return end
        age = 0; busy = true
        local ok, err = pcall(tick)
        local okMacro, errMacro = pcall(macroTick)
        if not okMacro and not M.closed and MAC.lastError ~= tostring(errMacro) then
            MAC.lastError = tostring(errMacro); MAC.status = "Macro error (see log)"
            Log.err("macro update failed: " .. tostring(errMacro))
        end
        busy = false
        if not ok and not M.closed then
            M.status = "Adapter error; waiting without retrying a pending request"
            if M.lastError ~= tostring(err) then M.lastError = tostring(err); Log.err("adapter update failed: " .. tostring(err)) end
        end
    end)
    G[GKEY] = M; M.ready = true; Shell.ready()
    tick() -- Read readiness once while OFF.
    if resumeCTA then setEnabled(true); Log.info("auto CTA resumed from saved ON") end
    if CFG.Play then setPlaying(true); Log.info("macro playback resumed from saved ON") end
    Log.info(string.format("boot %s auto CTA=%s delay=%.1f duration=%.1f verbose=%s",
        BUILD_VERSION, tostring(CFG.AutoCTA), CFG.FireDelay, CFG.Duration, tostring(CFG.Verbose)))
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed: " .. tostring(err)); M.destroy(); return end
return M
