-- Bey Rivals Hub v2026-12-29.1 (2026-12-29)
-- Earned rewards only. Rung 6: native claim packets; server sees category/id.
-- Lower rungs cannot grant inventory. No purchases, stats, physics or combat hooks.
-- Proof: capture 2026-11-02, 0136:840-890,1975-2008,2111-2120,2261-2267;
-- 0131:282-305; 0138:1654-1659,1808-1820; 0119:559-575; 0092:2973-3077.
-- File-only logs; native claim builders have no print/warn. Error telemetry:
-- 0028:168-177; moderation UI describes delayed shadow bans (0122:1863-1878).
-- Saved claims resume once the Rivals save has replicated. No live acceptance proof.
-- Re-inject safe: self-teardown; K unload; Delete panic. Hub owns RightShift.
-- OFF/unload cancels unsent work, not requests already accepted by the server.
-- Changelog: .3 Disarm on malformed/missing save; finite bounded integral tier gate.
-- .2 Initial serial claims; reload-safe ledger and explicit save markers.
local BUILD_VERSION = "2026-12-29.1"
local EXPECTED_GAME = 10770254650
local EXPECTED_PLACE = 79726149410614
local GKEY = "__BEY_RIVALS_HUB"
local CONFIG_FILE = "bey_rivals_hub_config.json"
if game.GameId ~= EXPECTED_GAME and game.PlaceId ~= EXPECTED_PLACE then return end
local G = getgenv()
local Log = loadfile("log.lua")()("bey_rivals_hub", { print = false })
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
local HOST = G.__R3ST_HOST
if not (HOST and HOST.ui and HOST.host and HOST.host.Parent) then
    Log.info("Hub host required; open hub.lua")
    return
end
local Kit = HOST.ui
assert(Kit.SHELL_CONTRACT == "1", "R3ST shell contract mismatch")
local Http = game:GetService("HttpService")
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local World = game:GetService("Workspace")

-- CORE BEGIN: pure eligibility planner; no remote calls or mutation of saved data.
local Core = {}
local function tbl(value)
    return type(value) == "table" and getmetatable(value) == nil and value or {}
end
local function number(value, fallback)
    return type(value) == "number" and value == value and math.abs(value) < math.huge and value or fallback
end
function Core.config(saved)
    saved = tbl(saved)
    local known = saved.schema == 1
    return { schema = 1, claims = known and saved.claims == true, events = known and saved.events == true }
end
function Core.validSave(saved, catalog)
    if type(saved) ~= "table" or getmetatable(saved) ~= nil then return false end
    local tier = number(saved.Tier, nil)
    return tier ~= nil and tier % 1 == 0 and tier >= 1 and tier <= catalog.MAX_TIER
end
function Core.plan(saved, deps, now)
    local C, Shop = deps.Catalog, deps.Shop
    if not Core.validSave(saved, C) then return {} end
    local out = {}
    local function add(category, id, revision, packet)
        table.insert(out, { category = category, id = id, packet = packet or "RivalsClaim",
            key = (packet or "RivalsClaim") .. ":" .. category .. ":" .. id .. ":" .. tostring(revision) })
    end
    local tier = saved.Tier
    local claimed, premium = tbl(saved.Claimed), tbl(saved.ClaimedP)
    local freeMissing, paidMissing = {}, {}
    for i = 1, tier do
        if not claimed[tostring(i)] then table.insert(freeMissing, tostring(i)) end
        if not premium[tostring(i)] then table.insert(paidMissing, tostring(i)) end
    end
    if #freeMissing > 0 then add("levels", "", table.concat(freeMissing, ",")) end
    if tbl(saved.Passes)[Shop.PREMIUM] == true and #paidMissing > 0 then
        add("premiums", "", table.concat(paidMissing, ","))
    end
    for _, group in ipairs({ { "Quests", "quest", C.quest }, { "Weekly", "weekly", C.weekly } }) do
        local state = tbl(saved[group[1]])
        local list = tbl(state.list)
        local allClaimed = #list > 0
        for _, item in ipairs(list) do
            item = tbl(item)
            local def = type(item.id) == "string" and group[3](item.id)
            if def and number(item.prog, 0) >= def.need and item.claimed ~= true then
                add(group[2], item.id, tostring(state.day or state.week or "current"))
            end
            if item.claimed ~= true then allClaimed = false end
        end
        -- Native bonus requires every quest already CLAIMED, not just complete.
        if allClaimed and state.bonus ~= true then
            add(group[2] == "quest" and "questbonus" or "weeklybonus", "", tostring(state.day or state.week or "current"))
        end
    end
    local season = tbl(saved.SeasonQ)
    if season.id == C.SEASON then
        for _, def in ipairs(C.SEASON_QUESTS) do
            if number(tbl(season.prog)[def.id], 0) >= def.need and tbl(season.claimed)[def.id] ~= true then
                add("season", def.id, C.SEASON)
            end
        end
    end
    -- Bulk achievements advance all eligible tiers. Revision records current tiers.
    local achReady, achRevision = false, {}
    for _, def in ipairs(C.ACHIEVEMENTS) do
        local n = math.max(0, math.floor(number(tbl(saved.Ach)[def.id], 0)))
        local nextTier = def.tiers[n + 1]
        if nextTier and C.achHave(saved, def) >= nextTier.need then achReady = true end
        table.insert(achRevision, def.id .. "=" .. tostring(n))
    end
    if achReady then
        add("achs", "", table.concat(achRevision, ","))
        local expected = {}
        for _, def in ipairs(C.ACHIEVEMENTS) do
            local n = math.max(0, math.floor(number(tbl(saved.Ach)[def.id], 0)))
            local nextTier = def.tiers[n + 1]
            if nextTier and C.achHave(saved, def) >= nextTier.need then expected[def.id] = n + 1 end
        end
        out[#out].expected = expected
    end
    local name = tbl(saved.Name)
    for _, rarity in ipairs(deps.Names.RARITIES) do
        local members = deps.Names.ByRarity[rarity.id] or {}
        local complete = #members > 0
        for _, member in ipairs(members) do
            if tbl(name.seen)[member.id] ~= true then complete = false end
        end
        if complete and deps.Names.BOOK[rarity.id] and not tbl(name.book)[rarity.id] then
            add("book", rarity.id, "page")
        end
    end
    local _, giftReady = Shop.giftState(saved.Gift, now)
    if giftReady then add("gift", "", math.floor(now / 86400), "RivalsGift") end
    if deps.events then
        local pre = deps.PreLaunch
        local day = pre.day(now)
        if day >= 1 and day <= pre.DAYS and pre.state(saved.Codes, day, now) == "claim" then
            add("prelaunch", tostring(day), pre.mark(day))
        end
        local hw = deps.Halloween
        -- Honour replicated event extension, never change a date or locked flag.
        if not hw.LOCKED and hw.active(now, nil, deps.halloweenEnds) then
            local state = hw.clean(tbl(saved.Event)[hw.SAVE])
            local today = hw.day(now)
            for _, def in ipairs(hw.QUESTS) do
                local _, ready = hw.questState(state, def, today)
                if ready then add("claim", def.id, def.daily and today or hw.week(now), "HalloweenAct") end
            end
        end
    end
    return out
end
function Core.confirm(saved, item, deps)
    -- Eligibility disappearing (date rollover, setting OFF) is NOT a claim receipt.
    saved = tbl(saved)
    local cat, id = item.category, item.id
    if cat == "levels" or cat == "premiums" then
        local marks = tbl(saved[cat == "levels" and "Claimed" or "ClaimedP"])
        local revision = item.key:match(":([^:]*)$") or ""
        for n in revision:gmatch("%d+") do if marks[n] ~= true then return false end end
        return revision ~= ""
    elseif cat == "quest" or cat == "weekly" then
        local state = tbl(saved[cat == "quest" and "Quests" or "Weekly"])
        if tostring(state.day or state.week or "current") ~= item.key:match(":([^:]*)$") then return false end
        for _, quest in ipairs(tbl(state.list)) do
            if quest.id == id then return quest.claimed == true end
        end
    elseif cat == "questbonus" or cat == "weeklybonus" then
        local state = tbl(saved[cat == "questbonus" and "Quests" or "Weekly"])
        return state.bonus == true and tostring(state.day or state.week or "current") == item.key:match(":([^:]*)$")
    elseif cat == "season" then
        local state = tbl(saved.SeasonQ)
        return tostring(state.id) == item.key:match(":([^:]*)$") and tbl(state.claimed)[id] == true
    elseif cat == "achs" then
        for key, expected in pairs(item.expected) do
            if number(tbl(saved.Ach)[key], 0) < expected then return false end
        end
        return true
    elseif cat == "book" then
        return tbl(tbl(saved.Name).book)[id] == true
    elseif cat == "gift" then
        return tostring(tbl(saved.Gift).day) == item.key:match(":([^:]*)$")
    elseif cat == "prelaunch" then
        return deps.PreLaunch.claimed(saved.Codes, tonumber(id)) == true
    elseif item.packet == "HalloweenAct" then
        local state = deps.Halloween.clean(tbl(saved.Event)[deps.Halloween.SAVE])
        local def = deps.Halloween.quest(id)
        if not def then return false end
        local period = tonumber(item.key:match(":([^:]*)$"))
        if def.daily then return state.q[id] == period end
        return state.wk == period and state.q[id] == true
    end
    return false
end
-- CORE END

local CFG = Core.config(nil)
do
    local ok, raw = pcall(readfile, CONFIG_FILE)
    if ok then
        local decoded, saved = pcall(Http.JSONDecode, Http, raw)
        if decoded then CFG = Core.config(saved) end
    end
end
-- Session ledger survives code reload, so an old yielding request cannot overlap
-- a newly armed module. It contains only public reward keys, never player data.
local LEDGER_KEY = "__BEY_RIVALS_CLAIM_LEDGER"
local ledger = G[LEDGER_KEY] or { issued = {}, flight = nil, pending = nil }
G[LEDGER_KEY] = ledger
local S = { alive = true, build = BUILD_VERSION, embedded = true, cfg = CFG,
    conns = {}, generation = 0, busy = false, issued = ledger.issued, synced = 0,
    status = CFG.claims and "Waiting for reward data" or "Claims OFF", ready = false, loaded = false }
local Shell, writer, deps, Data
local function writeConfig()
    if not S.alive or G[GKEY] ~= S then return false, "owner expired" end
    local ok, payload = pcall(Http.JSONEncode, Http, CFG)
    if not ok then return false, "encode failed" end
    local wrote = pcall(writefile, CONFIG_FILE, payload)
    return wrote, wrote and nil or "write failed"
end
writer = Kit.configWriter({ write = writeConfig, delay = 0.5 })
local function save() return writer.save(true) end
local function disarm(message)
    CFG.claims = false
    S.generation += 1
    S.pending = nil
    S.status = message or "Claims OFF"
end
function S.setClaims(value)
    if value and not S.ready then return false, "Reward data adapter unavailable" end
    S.generation += 1
    CFG.claims = value == true
    S.pending = nil
    S.status = CFG.claims and "Armed; checking earned rewards" or "Claims OFF"
    writer.save()
    return true
end
function S.destroy()
    if not S.alive then return end
    writer.flush()
    writer.close()
    disarm("Unloaded")
    S.alive = false
    for _, c in ipairs(S.conns) do c:Disconnect() end
    if Shell then Shell.destroy() end
    if G[GKEY] == S then G[GKEY] = nil end
end
G[GKEY] = S

local function resolve(parent, path)
    for _, name in ipairs(path) do
        parent = parent and parent:FindFirstChild(name)
    end
    assert(parent and parent:IsA("ModuleScript"), "reward dependency unavailable")
    return require(parent)
end
local function attach()
    local ps = Players.LocalPlayer:FindFirstChild("PlayerScripts")
    local d = {
        Catalog = resolve(RS, { "Rivals", "Catalog" }),
        Shop = resolve(RS, { "Rivals", "Shop" }),
        Names = resolve(RS, { "Rivals", "Names" }),
        Packets = resolve(RS, { "Packets" }),
        PreLaunch = resolve(RS, { "Rivals", "PreLaunch" }),
        Halloween = resolve(RS, { "Rivals", "Halloween" }),
    }
    local data = resolve(ps, { "Controllers", "DataController" })
    assert(type(data.Get) == "function", "reward data reader missing")
    -- require may yield: never publish an adapter for a departing inject.
    if not S.alive or G[GKEY] ~= S then return end
    Data, deps = data, d
end
local function scan()
    local saved = Data:Get({ "Rivals" })
    if not Core.validSave(saved, deps.Catalog) then
        S.ready = false
        if CFG.claims and S.loaded then
            disarm("Invalid/missing replicated Rivals save; claims OFF")
            writer.save()
        else
            S.status = "Waiting for valid replicated Rivals save"
        end
        return nil
    end
    S.ready, S.loaded = true, true
    deps.events = CFG.events
    deps.halloweenEnds = World:GetAttribute("HalloweenEnds")
    return Core.plan(saved, deps, math.floor(World:GetServerTimeNow())), saved
end
local function step()
    if not S.alive then return end
    if not deps then attach() end
    if not S.alive or G[GKEY] ~= S then return end
    local generation = S.generation
    local list, saved = scan()
    -- Data:Get is native code; it may yield across OFF/reinject.
    if not S.alive or G[GKEY] ~= S or S.generation ~= generation or not list then return end
    if not CFG.claims or S.busy then return end
    if ledger.flight then
        S.status = "Waiting for an existing native claim call to return"
        return
    end
    if ledger.pending then
        if not Core.confirm(saved, ledger.pending, deps) then
            S.status = "Accepted reply; waiting for replicated eligibility to clear"
            return
        end
        S.synced += 1
        ledger.pending = nil
        S.pending = nil
    end
    local candidate
    for _, item in ipairs(list) do
        if not S.issued[item.key] then candidate = item; break end
    end
    if not candidate then
        S.status = #list == 0 and ("No earned rewards pending; confirmed " .. S.synced)
            or "Waiting for a new eligibility revision; no duplicate retries"
        return
    end
    S.busy = true
    ledger.flight = candidate
    S.issued[candidate.key] = true
    S.status = "Requesting " .. candidate.category
    -- Exactly one pending call; nil/rejection/exception disarms, never retry-spams.
    local ok, accepted = pcall(function()
        local packet = deps.Packets[candidate.packet]
        if candidate.packet == "RivalsGift" then return packet:Fire() end
        return packet:Fire(candidate.category, candidate.id)
    end)
    S.busy = false
    if ledger.flight == candidate then
        ledger.flight = nil
        -- Preserve the receipt even if OFF/unload happened during the call.
        if ok and accepted == true then ledger.pending = candidate end
    end
    if not S.alive or G[GKEY] ~= S or generation ~= S.generation or not CFG.claims then return end
    if not ok or accepted ~= true then
        disarm("Claim declined/unanswered; stopped. Check native reward screen")
        writer.save()
        Log.info("claim stopped category=" .. candidate.category .. " accepted=false")
        return
    end
    S.pending = candidate
    S.status = "Accepted reply; awaiting save sync"
    Log.info("claim reply category=" .. candidate.category .. " accepted=true; result pending sync")
end

local ok, err = pcall(function()
    Shell = Kit.moduleShell({ id = "bey-rivals", title = "Bey Rivals", version = BUILD_VERSION,
        subtitle = "Earned rewards; combat automation blocked pending live state probe",
        gameId = EXPECTED_GAME, placeId = EXPECTED_PLACE, tabs = { "Rewards", "Status" },
        live = S, conns = S.conns, cfg = CFG, save = save, onUnload = S.destroy,
        onSettings = function() Shell.show("Status") end })
    local W = Shell.W
    local page = Shell.page("Rewards")
    W.section(page, "Eligible rewards only")
    W.toggle(page, { label = "Claim earned rewards", key = "claims",
        desc = "Pass, quests, bonuses, achievements, completed surname pages and daily gift.",
        get = function() return CFG.claims end, set = S.setClaims,
        ready = function() return S.ready, "Waiting for replicated reward data" end })
    W.toggle(page, { label = "Include active event rewards", key = "events",
        desc = "Only current eligible Prelaunch/Halloween claims. No date skipping or purchases.",
        get = function() return CFG.events end,
        set = function(value) CFG.events = value == true; writer.save(); return true end })
    W.statusRow(page, function() return S.status end)
    W.section(Shell.page("Status"), "Gameplay requires a live probe")
    W.statusRow(Shell.page("Status"), function()
        return "Autoparry, launch, autoattack, tactical battle and farming: BLOCKED; no live observer binding."
    end)
    W.statusRow(Shell.page("Status"), function()
        return "No hitbox/stat edits. Native requeue unchanged. Delete: panic; K: unload. LIVE_UNVERIFIED."
    end)
    table.insert(S.conns, UIS.InputBegan:Connect(function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.Delete then
            disarm("Panic: claims OFF")
            writer.save()
        elseif input.KeyCode == Enum.KeyCode.K then
            task.spawn(S.destroy)
        end
    end))
    Shell.ready()
end)
if not ok then
    Log.err("mount failed", tostring(err))
    S.destroy()
    return
end
Log.info("boot " .. BUILD_VERSION .. " resumed: claims=" .. tostring(CFG.claims) .. " events=" .. tostring(CFG.events))
-- Calls into game closures occur only after ready, never on the shell load/paint thread.
task.spawn(function()
    while S.alive and G[GKEY] == S do
        local worked = pcall(step)
        if not worked and S.alive then
            local wasArmed = CFG.claims
            S.ready = false
            disarm("Reward adapter fault; claims stopped")
            if wasArmed then writer.save() end
        end
        task.wait(1)
    end
end)
return S
