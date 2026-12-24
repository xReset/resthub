-- Link Start Hub v2026-12-14.10 (2026-12-14)
-- Rungs 1/2: replicated state and owned overlays. Automation calls native client
-- functions (rung 6 indirectly); all automation boots OFF each session.
-- Capture 126607615038559 / 2026-12-07T09:43:13Z, collection PASS:
-- 0035:179,4108,4303,5440; 0144:4067,6472; 0090:2230,2460,2596,2792;
-- 0076:1530,1704,1802; 0173:18,1060; 0175:480; 0089:438,1240.
-- Server sees native block/sprint/gather/fishing/prompt actions, not new protocols.
-- No movement tolerance is established: no speed/CFrame writes or remote travel.
-- Re-inject safe: owned cleanup; End = unload, F8 = panic.
local BUILD_VERSION = "2026-12-14.10"
if game.GameId ~= 10773025436 or game.PlaceId ~= 126607615038559 then return end
local G, GKEY = getgenv(), "__LINK_START_HUB"
local HOST = G.__R3ST_HOST
if not (HOST and HOST.ui and HOST.ui.SHELL_CONTRACT == "1") then return end
local Kit = HOST.ui
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("link_start_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then G[GKEY].destroy() end
local Players = game:GetService("Players")
local LP = Players.LocalPlayer
local PS = LP:FindFirstChild("PlayerScripts")
local Rep = game:GetService("ReplicatedStorage")
local CS = game:GetService("CollectionService")
local RS = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local CFG = {Mobs = true, QuestPriority = true, Nodes = false, Players = false, Locations = true, Forges = false, ForgesRedOnly = true,
    AutoParry = false, AutoCollect = false, AutoStrike = false, AutoSprint = false,
    AutoFish = false, AutoClash = false, AutoDodge = false, BossOpenings = true, Distance = 1500, Lead = 100, Jitter = 20, MaxLabels = 60}
local sessionKeys = {AutoParry = true, AutoDodge = true, AutoCollect = true, AutoStrike = true,
    AutoSprint = true, AutoFish = true, AutoClash = true}
local FILE = "link_start_config.json"
local okSaved, saved = pcall(function() return Http:JSONDecode(readfile(FILE)) end)
if okSaved and type(saved) == "table" then
    for key, default in pairs(CFG) do
        if type(default) == "boolean" and type(saved[key]) == "boolean" then
            CFG[key] = saved[key]
        end
    end
    for key, bounds in pairs({Distance = {50, 2500}, Lead = {30, 160}, Jitter = {0, 60}, MaxLabels = {10, 100}}) do
        local value = saved[key]
        if type(value) == "number" and value == value then CFG[key] = math.clamp(value, bounds[1], bounds[2]) end
    end
end
local writer = Kit.configWriter({delay = 0.5, write = function()
    return pcall(function() writefile(FILE, Http:JSONEncode(CFG)) end)
end})
local M = {build = BUILD_VERSION, cfg = CFG, ready = false, closed = false}
local conns, live, adapters, visuals, threats = {}, {}, {}, {}, {}
local SafeArea
local Shell, layer, MobState, QuestState, QuestData, MobData, LifeState, LifeData, CombatConfig, SkillData, CombatRequest
local CombatHUD, clashState, clashToken, clashIndex
local setClashGuard
local beat, ownedBlock, sprintOwned, fishInput, fishState, fishKeys, fishPanel, heldPrompt
local gates = {}
local shownGates = {}
local travelStatus = "Move within reach of a teleport gate, then open its native destination menu."
local lastParry, nextCollect, nextSprint, nextHook, refreshAt = -math.huge, 0, 0, 0, 0
local status = "Resolving native client functions"
M.status = function() return status end
local BLUE, GOLD, GREEN = Color3.fromRGB(100, 185, 255), Color3.fromRGB(255, 205, 75), Color3.fromRGB(100, 225, 150)

local function connect(signal, fn) conns[#conns + 1] = signal:Connect(fn) end
local function module(parent, name, timeout)
    local object = parent and parent:FindFirstChild(name)
    if not object or not object:IsA("ModuleScript") then return nil end
    -- Game modules can yield while the place is still loading; never let one hold the Hub mount lock.
    local done, ok, result = false, false, nil
    task.spawn(function() ok, result = pcall(require, object); done = true end)
    local deadline = os.clock() + (timeout or 8)
    while not done and os.clock() < deadline do task.wait(0.1) end
    if not done then Log.warn("require timed out: " .. name) end
    return done and ok and type(result) == "table" and result or nil
end
local function call(owner, name, ...)
    local fn = adapters[owner] and adapters[owner][name]
    if not fn then return false end
    local ok, result = pcall(fn, ...)
    if not ok then
        local note = owner .. "." .. name .. " failed: " .. tostring(result)
        if status ~= note then status = note; Log.err(note) end
    end
    return ok, result
end
local function character()
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if char and hum and root and hum.Health > 0 then return char, hum, root end
end
local function available()
    return character() ~= nil and UIS:GetFocusedTextBox() == nil
        and not LP:GetAttribute("TalkingToVillager") and not LP:GetAttribute("Riding")
end
local function releaseBlock()
    if ownedBlock then
        ownedBlock = nil
        if not CombatConfig or not UIS:IsKeyDown(CombatConfig.Keys.Block) then
            -- Native tap (0035:4304): stopBlock(true) inside parryWindow+tapBlock sends Block "tap".
            if not call("CombatClient", "stopBlock", true) and CombatRequest then
                pcall(function() CombatRequest:FireServer("Block", false) end)
            end
        end
    end
end
local function releaseFish()
    if fishKeys then rawset(fishKeys, "r3st_link_start", nil) end
    fishInput = false
end
local function stopSprint()
    if sprintOwned and LP:GetAttribute("Sprinting") then call("CombatClient", "toggleSprint") end
    sprintOwned = nil
end
local function clearRuntime()
    beat = nil; clashToken = nil; clashIndex = nil; nextHook = 0; table.clear(threats)
    if setClashGuard then setClashGuard(false) end
    releaseBlock(); releaseFish(); stopSprint()
    if heldPrompt then pcall(function() heldPrompt:InputHoldEnd() end); heldPrompt = nil end
end
local function panic()
    for key in pairs(sessionKeys) do CFG[key] = false end
    clearRuntime()
    writer.save(true)
end

-- LINK_LOGIC_BEGIN
local function questNeeds(state, data)
    local needs, items = {}, {}
    for id, row in pairs(state.quests) do
        local def = data[id]
        if row.state == "active" and def then
            local step = state.currentStep(id)
            for index, objective in ipairs(def.objectives or {}) do
                local count = row.counts and row.counts[index] or 0
                if (not step or step == index) and count < (objective.count or 1) then
                    if objective.kind == "kill" and type(objective.mob) == "string" then
                        needs[objective.mob] = def.main and 2 or math.max(needs[objective.mob] or 0, 1)
                    elseif (objective.kind == "collect" or objective.kind == "gather" or objective.kind == "deliver")
                        and type(objective.item) == "string" then
                        items[objective.item] = def.main and 2 or math.max(items[objective.item] or 0, 1)
                    end
                end
            end
        end
    end
    if type(state.hunt) == "string" then needs[state.hunt] = math.max(needs[state.hunt] or 0, 1) end
    return needs, items
end
local function reelHold(state, data)
    -- Brake before overshoot; release while a running fish raises tension.
    if state.run and state.tension > 0.65 then return false end
    local accel = data.Reel.accel
    local braking = state.speed * math.abs(state.speed) / math.max(2 * accel, 0.001)
    return state.fish - state.at > braking
end
-- Player swings: flat distance expected at contact, closing at the relative approach speed over the
-- remaining time plus the attacker's view lag. X#1934 (flat 18.9) and X#1989 (flat 26.0) were
-- rejected at reach 9 and then hit; a static distance check misses running players.
-- Boss opening: a basic swing locks ~0.9 s (windup .48 + motion .12 + postDelay .05 + endlag .24,
-- CombatConfig 0669:215) and startBlock refuses while it runs (1521:6141). Illfang's fastest next
-- impact after `recover` is .55 s (AxeChopAgain, MobData 1306); combo attacks may chain after
-- gap .1, so wait .35 s for a follow-up telegraph first. Returns the window a swing may START in.
local SWING_LOCK, NEXT_TELL, PRESS_LEAD = 0.9, 0.55, 0.1
local function bossOpening(hitAt, recover, combo)
    local from = hitAt + (combo and 0.35 or 0.05)
    local to = hitAt + (recover or 0) + NEXT_TELL - SWING_LOCK - PRESS_LEAD
    if to <= from then return nil end
    return from, to
end
local function playerContactFlat(flat, closing, window)
    return flat - math.max(closing, 0) * math.max(window, 0)
end
local function parryDue(now, due, last, cooldown, lead)
    return now >= due - lead and now <= due + 0.06 and now - last >= cooldown
end
local function parryJitter(jitterMs, rollMiss, rollOffset)
    if not jitterMs or jitterMs <= 0 then return 0, false end
    local miss = (rollMiss or math.random()) < 0.05
    local offset = ((rollOffset or math.random()) * 2 - 1) * (jitterMs / 1000)
    return offset, miss
end
-- CombatConfig.tellOf (0669:2805): aoe and leap without a known tell are unblockable.
local function attackTell(attack)
    if attack.deathblow then return "deathblow" end
    local tell = attack.tell
    if tell == "normal" or tell == "unblockable" or tell == "deathblow" then return tell end
    return (attack.kind == "aoe" or attack.kind == "leap") and "unblockable" or "normal"
end
-- Mob timeline (MobData 1306; Telegraph windup+hold drives the native strike star, 0183:6676).
-- Leap/ricochet/throw strike at windup+hold, then travel for `duration` before contact.
local TRAVEL = {leap = true, ricochet = true, throw = true, axeToss = true}
-- MobData kinds whose contact is not windup+hold (+duration). 1306 kinds outside the
-- evidenced melee/charge/leap/aoe/throw paths that strike away from the mob or over time.
local EVENT_TIMED = {}
for _, kind in ipairs({"ricochet", "hammerThrow", "icicles", "storm", "presents", "stomps", "tempest",
    "whiteout", "frostBreath", "frostGust", "stalks", "snore", "volley", "call", "web", "spores",
    "pollen", "roots", "sap", "static", "growth", "roof", "ensnare"}) do EVENT_TIMED[kind] = true end
local function mobPlan(attack, windup, hold)
    local base = windup + (hold or 0)
    if type(attack) ~= "table" then return {kind = "unknown", times = {base}, reach = 14} end
    if attack.feint then return nil, "feint" end
    -- jumpOnly quakes can only be jumped (no dodge evidence); leave them to the player.
    if attack.jumpOnly then return nil, "jump-only" end
    -- Displaced/area kinds land after the strike star (ricochet dives, hammer flights, rains,
    -- storms). Their real contact comes from server AoE/RicochetMark/throw events (zoneEvent).
    if EVENT_TIMED[tostring(attack.kind)] then return nil, "event-timed " .. tostring(attack.kind) end
    local tell = attackTell(attack)
    local dodge = attack.parryable == false or attack.unblockable == true or tell ~= "normal"
    local kind = tostring(attack.kind)
    local function num(v) return type(v) == "number" and v == v and v or nil end
    local reach = math.min(num(attack.range) or num(attack.radius) or num(attack.maxRange) or 14, 40)
    -- Leaps/throws land on the target from up to maxRange; melee mobs walk in during windup
    -- (MobData `walk`) and render ~0.21 s behind (CombatConfig.MobLag).
    if TRAVEL[kind] then reach = math.min(math.max(reach, num(attack.maxRange) or 0), 40) end
    reach = reach + math.min((num(attack.walk) or 0) * (windup + 0.25), 8)
    local plan = {kind = kind, reach = reach, noAuto = attack.noAutoParry == true, defense = dodge and "dodge" or "parry", tell = tell,
        auto = num(attack.autoParry), anyFacing = attack.anyFacing == true,
        recover = num(attack.recover), combo = type(attack.combo) == "table"}
    if kind == "charge" then
        plan.start = base; plan.speed = num(attack.speed) or 40; plan.duration = num(attack.duration) or 0.6
        plan.reach = (num(attack.width) or 4) / 2 + 2.5; plan.times = {}
        return plan
    end
    local first = base + (TRAVEL[kind] and num(attack.duration) or 0)
    local hits = num(attack.hits) and math.clamp(math.floor(attack.hits), 1, 12) or 1
    local interval = num(attack.interval) or 0.3
    plan.times = {}
    for i = 1, hits do plan.times[i] = first + (i - 1) * interval end
    return plan
end
-- Player/bot move: each hit lands at windup + hits[i].at (CombatConfig.Combos 0669:147, SkillData 1342).
local function movePlan(move, windupOverride)
    if type(move) ~= "table" then return nil, "unknown-move" end
    local dodge = move.unblockable or move.deathblow
    if dodge and move.dodgeable == false then return nil, "undodgeable" end
    local windup = windupOverride or (type(move.windup) == "number" and move.windup or 0.22)
    local plan = {kind = "player", times = {}, reach = 0, defense = dodge and "dodge" or "parry"}
    if type(move.hits) == "table" and #move.hits > 0 then
        for i, hit in ipairs(move.hits) do
            plan.times[i] = windup + (type(hit) == "table" and type(hit.at) == "number" and hit.at or 0)
            local range = type(hit) == "table" and type(hit.range) == "number" and hit.range or 8
            -- Leap skills land an area (hit range 0, leap.radius; CombatConfig.leapFor 0669:2288).
            if range <= 0 and type(move.leap) == "table" and type(move.leap.radius) == "number" then range = move.leap.radius end
            plan.reach = math.max(plan.reach, range)
        end
        table.sort(plan.times)
        -- Dash/leap skills close distance before contact (SkillData 1342 dash.speed*duration, leap).
        local dash = type(move.dash) == "table" and move.dash
        if dash and type(dash.speed) == "number" and type(dash.duration) == "number" then
            plan.reach += math.min(dash.speed * dash.duration, 30)
        end
        if type(move.leap) == "table" then plan.reach = math.max(plan.reach, 30); plan.flat = true end
    else
        plan.times[1] = windup
        plan.reach = type(move.range) == "number" and move.range or 12
    end
    return plan
end
-- One scheduled hit: covered by the server auto-parry after a landed parry (Block.autoParry,
-- 0048:439), a real parry press, or a held block (Block.damageMultiplier 0, 0669:2544).
local function hitMode(at, lastParried, autoWindow, noAuto, parryReady, miss)
    if lastParried and not noAuto and at - lastParried <= autoWindow then return "auto" end
    if parryReady and not miss then return "parry" end
    return "block"
end
-- Charge contact: travel from the charge start at `speed` until our body, bounded by duration.
local function chargeImpact(start, speed, duration, reach, dist)
    local t = math.max(0, dist - reach) / math.max(speed, 1)
    if t > duration + 0.05 then return nil end
    return start + t
end
-- Per-attack timing offset learned from Hit arrivals (both events share the one-way delay).
local function calibrate(offset, n, err)
    if math.abs(err) > 0.3 then return offset, n end
    n = math.min(n + 1, 20)
    return math.clamp(offset + (err - offset) / n, -0.15, 0.15), n
end
local clashAim = {} -- [token .. ":" .. index] = offset inside the arc, human spread
local function clashReady(state, now)
    if not state.on or state.missed or now < state.start then return nil end
    for index = state.from, #state.arcs do
        local arc = state.arcs[index]
        if state.marks[index] == nil then
            -- Native hit test: pass - half <= t <= pass + half (0038:1548). Aim inside the
            -- middle 70% of the arc at a random point so presses are not frame-perfect centres.
            local key = tostring(state.token) .. ":" .. index
            local aim = clashAim[key]
            if not aim then aim = (math.random() * 2 - 1) * 0.35 * arc.half; clashAim[key] = aim end
            if now >= arc.pass + aim and now <= arc.pass + arc.half * 0.9 then return index end
            return nil
        end
    end
end
-- LINK_LOGIC_END

local function findFishPanel()
    if fishPanel and fishPanel.Parent then return fishPanel end
    local gui = LP:FindFirstChild("PlayerGui")
    local fishingGui = gui and gui:FindFirstChild("Fishing")
    fishPanel = fishingGui and fishingGui:FindFirstChild("ReelBar", true) or fishPanel
    return fishPanel
end

local function resolveAdapters()
    local wanted = {
        CombatClient = {startBlock = true, stopBlock = true, toggleSprint = true, attackDown = true, cancelSwing = true, tryDodge = true, tryFeintM1 = true},
        GatherClient = {findTarget = true, start = true, strike = true},
        MobClient = {attackOf = true},
        FishingClient = {press = true, release = true, stepReel = true},
    }
    local needed, found = 0, 0
    for _, names in pairs(wanted) do
        for _ in pairs(names) do needed += 1 end
    end
    if type(getgc) ~= "function" then status = "Native function discovery unavailable"; return end
    local values = getgc(false)
    local slice = os.clock()
    for index, fn in ipairs(values) do
        if M.closed then return end
        if type(fn) == "function" then
            local ok, env = pcall(getfenv, fn)
            local scr = ok and type(env) == "table" and rawget(env, "script")
            if typeof(scr) == "Instance" and scr.Parent == PS and wanted[scr.Name] then
                local named, name = pcall(debug.info, fn, "n")
                if named and wanted[scr.Name][name] then
                    adapters[scr.Name] = adapters[scr.Name] or {}
                    if not adapters[scr.Name][name] then
                        adapters[scr.Name][name] = fn
                        found += 1
                        if found >= needed then break end
                    end
                end
            end
        end
        if index % 2000 == 0 and os.clock() - slice > 0.008 then task.wait(); slice = os.clock() end
    end
    if CombatHUD and type(debug.getupvalues) == "function" then
        local ok, values2 = pcall(debug.getupvalues, CombatHUD.clashPress)
        if ok then
            for _, value in next, values2 do
                if type(value) == "table" and not getmetatable(value)
                    and type(rawget(value, "arcs")) == "table" and type(rawget(value, "marks")) == "table" then
                    clashState = value; break
                end
            end
        end
    end
    local fn = adapters.FishingClient and adapters.FishingClient.stepReel
    if fn and type(debug.getupvalues) == "function" then
        local ok, values2 = pcall(debug.getupvalues, fn)
        if ok then
            for _, value in next, values2 do
                if type(value) == "table" and not getmetatable(value) then
                    if type(rawget(value, "fish")) == "number" and type(rawget(value, "tension")) == "number" then
                        fishState = value
                    end
                elseif typeof(value) == "Instance" and value:IsA("Frame") and value.Name == "ReelBar" then fishPanel = value end
            end
            -- The native consumer's second upvalue is its input set (0076:1803).
            local keys = values2[2]
            if type(keys) == "table" and not getmetatable(keys) then fishKeys = keys end
        end
    end
    findFishPanel()
    local missing = {}
    for owner, names in pairs(wanted) do
        for name in pairs(names) do
            if not (adapters[owner] and adapters[owner][name]) then missing[#missing + 1] = owner .. "." .. name end
        end
    end
    if #missing == 0 then
        status = string.format("Native adapters ready (%d/%d); automation OFF until enabled", found, needed)
    else
        table.sort(missing)
        status = string.format("Adapters %d/%d; missing: %s", found, needed, table.concat(missing, ", "))
    end
    Log.info(status)
end

local function clearVisual(object)
    local row = visuals[object]
    if row then row.tag:Destroy(); if row.highlight then row.highlight:Destroy() end; visuals[object] = nil end
end
local function visual(object, part, title, color, highlight)
    local row = visuals[object]
    if not row then
        local tag = Instance.new("BillboardGui")
        tag.Name = "LinkStartLabel"; tag.Size = UDim2.fromOffset(260, 56)
        tag.AlwaysOnTop = true; tag.LightInfluence = 0; tag.StudsOffsetWorldSpace = Vector3.new(0, 3.5, 0)
        tag.Parent = layer
        local text = Instance.new("TextLabel")
        text.Size = UDim2.fromScale(1, 1); text.BackgroundTransparency = 1
        text.Font = Enum.Font.GothamSemibold; text.TextSize = 13; text.TextStrokeTransparency = 0.3; text.Parent = tag
        row = {tag = tag, text = text}; visuals[object] = row
        if highlight then
            local h = Instance.new("Highlight")
            h.Adornee = object; h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            h.FillTransparency = 0.82; h.OutlineTransparency = 0.15; h.Parent = layer; row.highlight = h
        end
    end
    row.tag.Adornee = part; row.text.Text = title; row.text.TextColor3 = color
    if row.highlight then
        -- "outline": white edge only (player ESP); otherwise tinted fill + outline.
        local outline = highlight == "outline"
        row.highlight.FillColor = color; row.highlight.FillTransparency = outline and 1 or 0.82
        row.highlight.OutlineColor = outline and Color3.new(1, 1, 1) or color
    end
end
local function partOf(object)
    if object:IsA("BasePart") then return object end
    if object:IsA("Model") then return object.PrimaryPart or object:FindFirstChildWhichIsA("BasePart", true) end
end
local nodeNote, visualError = nil, nil
local RARE = Color3.fromRGB(200, 110, 255)
local bossOpen, bossGuardOn = {}, false
local function updateVisuals(root)
    local candidates, seen = {}, {}
    local needs, items = questNeeds(QuestState, QuestData)
    local function add(object, part, name, priority, color, highlight)
        if not part then return end
        local position = part:IsA("Attachment") and part.WorldPosition or part.Position
        local distance = (position - root.Position).Magnitude
        if distance <= CFG.Distance then
            candidates[#candidates + 1] = {object = object, part = part, name = name,
                priority = priority, color = color, highlight = highlight, distance = distance}
        end
    end
    if MobState and (CFG.Mobs or CFG.QuestPriority) then
        for _, handle in ipairs(MobState.handles()) do
            local model = MobState.modelOf(handle)
            local id = handle:GetAttribute("MobId") or (model and model:GetAttribute("MobId"))
            local priority = CFG.QuestPriority and needs[id] or 0
            if model and (CFG.Mobs or priority > 0) and handle:GetAttribute("Dead") ~= true then
                local def = MobData[id]
                local name = def and def.name or id or "Mob"
                local hp = handle:GetAttribute("Health")
                if type(hp) == "number" then name ..= "  " .. math.ceil(hp) .. " HP" end
                if priority > 0 then name = (priority == 2 and "MAIN QUEST · " or "QUEST · ") .. name end
                local color = priority > 0 and GOLD or BLUE
                if type(def) == "table" and def.boss then
                    -- Boss state from the live threat plan (MobData attack via telegraph), the
                    -- opening window and StunnedUntil: tells when to respect vs punish.
                    local row, open = threats[handle], bossOpen[handle]
                    local now = os.clock()
                    local stun = handle:GetAttribute("StunnedUntil") or model:GetAttribute("StunnedUntil")
                    local state
                    if row and row.plan and row.hits and row.hits[1] and not row.hits[#row.hits].result and now <= row.untilAt then
                        if row.plan.defense == "dodge" then state, color = "DANGER " .. row.label .. ": dodge", Color3.fromRGB(255, 60, 60)
                        elseif row.plan.start then state, color = "RUSH " .. row.label .. ": hold block", Color3.fromRGB(255, 140, 40)
                        else state, color = "PARRY " .. row.label, Color3.fromRGB(255, 220, 60) end
                    elseif type(stun) == "number" and stun > workspace:GetServerTimeNow() then
                        state, color = "STUNNED: free hits", Color3.fromRGB(80, 255, 120)
                    elseif open and now >= open.from and now <= open.to then
                        state, color = "OPENING: M1 now", Color3.fromRGB(80, 255, 120)
                    else
                        state, color = "NEUTRAL: wait", Color3.fromRGB(220, 220, 220)
                    end
                    name = state .. "\n" .. name
                    priority = math.max(priority, 2)
                end
                add(model, partOf(model), name, priority, color, true)
            end
        end
    end
    if CFG.Nodes or CFG.QuestPriority then
        local priorityNodes = {}
        if CFG.QuestPriority then
            for id, def in pairs(LifeData.Nodes) do
                local item, weight = nil, -1
                for _, yield in ipairs(def.yields or {}) do
                    if type(yield.item) == "string" and (yield.weight or 0) > weight then
                        item = yield.item; weight = yield.weight or 0
                    end
                end
                if item then priorityNodes[id] = items[item] end
            end
        end
        -- GatherClient indexes GatherNode Models by GetPivot (1579:175); streamed-out nodes stay tagged
        -- outside workspace, so filter like QuestWaypoint (1702:210).
        local tagged, live, noPart, before = 0, 0, 0, #candidates
        for _, node in ipairs(CS:GetTagged("GatherNode")) do
            tagged += 1
            local id = node:GetAttribute("Node")
            local priority = priorityNodes[id] or 0
            if (CFG.Nodes or priority > 0) and node:GetAttribute("Depleted") ~= true and node:IsDescendantOf(workspace) then
                live += 1
                local part = partOf(node)
                if not part then noPart += 1 end
                -- Rare: node proficiency >= 40 (LifeSkillData node defs 0745:4633).
                local def = LifeData and LifeData.node and id and LifeData.node(id)
                local rare = type(def) == "table" and (def.proficiency or 0) >= 40
                local name = (priority > 0 and "QUEST · " or "") .. (rare and "★ " or "") .. (def and def.name or id or node.Name)
                add(node, part, name, priority, priority > 0 and GOLD or rare and RARE or GREEN, false)
            end
        end
        local note = string.format("nodes tagged=%d live=%d noPart=%d inRange=%d", tagged, live, noPart, #candidates - before)
        if note ~= nodeNote and (tagged == 0 or live == 0 or #candidates == before or nodeNote == nil) then Log.info(note) end
        nodeNote = note
    end
    if CFG.Players then
        for _, plr in ipairs(Players:GetPlayers()) do
            local char = plr ~= LP and plr.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if hrp and hum and hum.Health > 0 then
                -- Player attributes Level/MaxHealth/Karma/WeaponId (attributes_catalog). Label tint:
                -- green = lower level than us, red = higher, white = within 2.
                local lvl, my = plr:GetAttribute("Level"), LP:GetAttribute("Level")
                local maxHp = plr:GetAttribute("MaxHealth") or hum.MaxHealth
                local tint = Color3.new(1, 1, 1)
                if type(lvl) == "number" and type(my) == "number" then
                    tint = lvl > my + 2 and Color3.fromRGB(255, 90, 90) or lvl < my - 2 and Color3.fromRGB(110, 255, 140) or tint
                end
                local karma = plr:GetAttribute("Karma")
                local text = string.format("%s  Lv%s%s\n%d/%d HP · %s", plr.DisplayName, tostring(lvl or "?"),
                    karma == "red" and " · RED" or "", math.ceil(hum.Health), math.ceil(maxHp), tostring(plr:GetAttribute("WeaponId") or "?"))
                add(char, hrp, text, 0, tint, "outline")
            end
        end
    end
    if CFG.Forges then
        -- Forges: CraftStation tag with Skill "Smithing" (nearestForge 0056:927). Red karma is walled
        -- out of a floor's town unless the wall is red-welcome (SafeArea.wall/insideWall 1333:39,80;
        -- barrier 0213:1586). Shown at any distance so a red player can route to one.
        local wall = SafeArea and SafeArea.wall and select(2, pcall(SafeArea.wall)) or nil
        local red = LP:GetAttribute("Karma") == "red"
        for _, station in ipairs(CS:GetTagged("CraftStation")) do
            local part = station:GetAttribute("Skill") == "Smithing" and station:IsDescendantOf(workspace) and partOf(station)
            if part then
                local walled = type(wall) == "table" and wall.red ~= true and SafeArea.insideWall(wall, part.Position)
                local name = walled and "Forge · town (red blocked)" or "Forge · red OK"
                local color = walled and Color3.fromRGB(150, 150, 150) or Color3.fromRGB(255, 80, 60)
                if not (red and walled) or not CFG.ForgesRedOnly then
                    candidates[#candidates + 1] = {object = station, part = part, name = name, priority = walled and 0 or 1,
                        color = color, highlight = false, distance = (part.Position - root.Position).Magnitude}
                end
            end
        end
    end
    if CFG.Locations then
        local waypoint = workspace.Terrain:FindFirstChild("QuestWaypoint")
        if waypoint and waypoint:IsA("Attachment") then
            local gui = LP.PlayerGui:FindFirstChild("QuestWaypoint")
            if gui and gui:IsA("BillboardGui") and gui.Enabled then
                add(waypoint, waypoint, "Tracked quest destination", 3, GOLD, false)
            end
        end
        for prompt in pairs(gates) do
            if prompt.Parent then
                local part = prompt.Parent:IsA("Attachment") and prompt.Parent or partOf(prompt.Parent)
                add(prompt, part, prompt.ObjectText ~= "" and prompt.ObjectText or "Teleport Gate", 0, BLUE, false)
            else gates[prompt] = nil end
        end
    end
    table.sort(candidates, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        return a.distance < b.distance
    end)
    for index, row in ipairs(candidates) do
        if index > CFG.MaxLabels then break end
        seen[row.object] = true
        visual(row.object, row.part, row.name .. string.format("\n%d studs", row.distance), row.color, row.highlight)
    end
    for object in pairs(visuals) do if not seen[object] then clearVisual(object) end end
end

local function parryCooldown()
    -- Native parry press re-arms after Block.parryCooldown (0038:6177); earlier presses become plain blocks.
    local block = CombatConfig and CombatConfig.Block
    return (block and type(block.parryCooldown) == "number" and block.parryCooldown or 1.2) + 0.05
end
local function autoWindow(plan)
    -- After a landed parry the server parries this attacker's follow-ups for Block.autoParry (0669:2553).
    local block = CombatConfig and CombatConfig.Block
    return (plan.auto or (block and type(block.autoParry) == "number" and block.autoParry) or 0.45) - 0.05
end
local function pingLead()
    -- Telegraph and Hit arrive one-way late; the press needs another one-way to reach the server.
    local ok, rtt = pcall(function() return LP:GetNetworkPing() end)
    return ok and type(rtt) == "number" and math.clamp(rtt, 0, 0.3) or 0
end
-- Telemetry: T telegraph/plan, P press, A server block ack, R result, U unplanned hit,
-- W native NPCSwing vs plan, S periodic summary, C learned offset. One threat = one #id.
local CAL_FILE = "link_start_parry_cal.json"
local cal, calDirty, stats, statsDirty, nextSummary = {}, false, {}, false, 0
local threatSeq, lastTele, lastParried, lastPress = 0, {}, {}, nil
pcall(function()
    local data = Http:JSONDecode(readfile(CAL_FILE))
    if type(data) == "table" then
        for label, row in pairs(data) do
            if type(row) == "table" and type(row.o) == "number" and type(row.n) == "number" then
                cal[label] = {o = math.clamp(row.o, -0.15, 0.15), n = math.clamp(row.n, 0, 20)}
            end
        end
    end
end)
local function bump(label, field)
    local row = stats[label] or {}
    stats[label] = row
    row[field] = (row[field] or 0) + 1
    statsDirty = true
end
local function summary(force)
    if not statsDirty or (not force and os.clock() < nextSummary) then return end
    nextSummary = os.clock() + 120; statsDirty = false
    local total, parts = {}, {}
    for label, row in pairs(stats) do
        for field, n in pairs(row) do total[field] = (total[field] or 0) + n end
        local bits = {}
        for _, field in ipairs({"parried", "blocked", "hit", "dodged", "evaded", "none", "auto", "skip", "unplanned"}) do
            if row[field] then bits[#bits + 1] = field:sub(1, 1) .. row[field] end
        end
        parts[#parts + 1] = label .. "=" .. table.concat(bits, "/")
    end
    table.sort(parts)
    Log.info(string.format("S parried=%d blocked=%d hit=%d none=%d auto=%d skip=%d unplanned=%d | %s",
        total.parried or 0, total.blocked or 0, total.hit or 0, total.none or 0, total.auto or 0,
        total.skip or 0, total.unplanned or 0, table.concat(parts, " ")))
    if calDirty then
        calDirty = false
        pcall(function() writefile(CAL_FILE, Http:JSONEncode(cal)) end)
    end
end
local function positionOf(row)
    if row.zone then
        local z = row.zone
        if z.follow then
            local char = LP.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            return hrp and hrp.Position
        end
        if z.offset and row.handle then
            local cf = MobState.cframeOf(row.handle)
            if cf then local p = cf * z.offset; return Vector3.new(p.X, z.center.Y, p.Z) end
        end
        return z.center
    end
    if row.isPlayer then
        local hrp = row.model and row.model:FindFirstChild("HumanoidRootPart")
        return hrp and hrp.Position
    end
    local cf = MobState.cframeOf(row.handle)
    return cf and cf.Position
end
local function offsetFor(label)
    local row = cal[label]
    return row and row.o or 0
end
local function addThreat(key, row, plan, reason)
    threatSeq += 1
    row.id = threatSeq; row.recv = os.clock(); row.key = key
    local _, _, root = character()
    local pos = positionOf(row)
    local d = root and pos and (pos - root.Position).Magnitude or -1
    if not plan then
        bump(row.label, "skip")
        if d >= 0 and d <= 40 then Log.info(string.format("T#%d %s skip %s d=%.1f", row.id, row.label, tostring(reason), d)) end
        return
    end
    local off = offsetFor(row.label)
    row.plan = plan; row.hits = {}
    for i, t in ipairs(plan.times) do row.hits[i] = {at = row.recv + t + off, raw = row.recv + t} end
    if plan.start then row.chargeStart = row.recv + plan.start + off end
    row.untilAt = row.recv + (plan.start and plan.start + plan.duration or plan.times[#plan.times] or 0) + 0.4
    threats[key] = row
    if d >= 0 and d <= plan.reach + 25 then
        Log.info(string.format("T#%d %s %s/%s hits=%d due=%dms reach=%.1f d=%.1f cal=%+dms", row.id, row.label, plan.kind, plan.defense or "parry",
            math.max(#plan.times, 1), math.floor(((plan.start or plan.times[1] or 0)) * 1000), plan.reach, d, math.floor(off * 1000)))
    end
end
local function facingDot(root, pos)
    local flat = Vector3.new(pos.X - root.Position.X, 0, pos.Z - root.Position.Z)
    if flat.Magnitude < 0.01 then return 1 end
    return root.CFrame.LookVector:Dot(flat.Unit)
end
-- startBlock's first upvalue is its blocking flag (0038:6080 upvalue list: u56 first).
local function nativeBlocking()
    local fn = adapters.CombatClient and adapters.CombatClient.startBlock
    if not fn or not debug or not debug.getupvalues then return nil end
    local ok, ups = pcall(debug.getupvalues, fn)
    if ok and type(ups) == "table" and type(ups[1]) == "boolean" then return ups[1] end
    return nil
end
local function onHitResult(a)
    local now = os.clock()
    local attacker = a.attacker
    local key = attacker
    if MobState and attacker and not (typeof(attacker) == "Instance" and Players:GetPlayerFromCharacter(attacker)) then
        key = MobState.resolve(attacker) or attacker
    end
    local result = tostring(a.result)
    local row = key and threats[key]
    if result == "parried" then lastParry = -math.huge; lastParried[key or 0] = now end
    if not row then
        local tele = key and lastTele[key]
        local label = tele and tele.label or "?"
        bump(label, "unplanned")
        Log.info(string.format("U %s -> %s%s since=%s", label, result, a.perfect and " perfect" or "",
            tele and string.format("%dms %s", math.floor((now - tele.at) * 1000), tele.note) or "no-telegraph"))
        return
    end
    -- Match the scheduled hit closest to this arrival.
    local best, bestErr
    for i, hit in ipairs(row.hits) do
        if not hit.result then
            local err = now - hit.raw
            if not best or math.abs(err) < math.abs(bestErr) then best, bestErr = i, err end
        end
    end
    if not best then
        Log.info(string.format("R#%d %s extra %s", row.id, row.label, result))
        bump(row.label, result)
        return
    end
    local hit = row.hits[best]
    hit.result = result
    bump(row.label, result)
    local c = cal[row.label] or {o = 0, n = 0}
    c.o, c.n = calibrate(c.o, c.n, bestErr)
    cal[row.label] = c; calDirty = true
    Log.info(string.format("R#%d %s h%d %s%s%s mode=%s err=%+dms%s cal=%+dms", row.id, row.label, best, result,
        a.perfect and " perfect" or "", (a.guardBreak and " guardBreak" or "") .. (a.knocked and " knocked" or "")
        .. string.format(" nativeBlock=%s", tostring(nativeBlocking())), tostring(hit.mode or "unpressed"), math.floor(bestErr * 1000),
        hit.pressAt and string.format(" press=%+dms", math.floor((now - hit.pressAt) * 1000)) or "", math.floor(c.o * 1000)))
end
-- Admin `phantom` (Cmdr 0453) swings an invisible copy of a character at a player; two answered
-- swings post to #possible-exploits. Only answer attackers a human could see: a live player
-- character or a CombatBot in Workspace, not Invisible/HiddenUntil (StatSkills 1349:997,1008),
-- with a visible body part. Anything else is logged (Q line) and ignored.
local untrustedSeen = setmetatable({}, {__mode = "k"})
local function trustedAttacker(model)
    if typeof(model) ~= "Instance" or not model:IsA("Model") or not model:IsDescendantOf(workspace) then return false, "detached" end
    local plr = Players:GetPlayerFromCharacter(model)
    if plr then
        if plr.Character ~= model then return false, "stale-character" end
        if plr:GetAttribute("Invisible") == true or model:GetAttribute("Invisible") == true then return false, "invisible" end
    elseif not CS:HasTag(model, "CombatBot") then
        return false, "not-player-or-bot"
    end
    local hidden = model:GetAttribute("HiddenUntil")
    if type(hidden) == "number" and hidden > workspace:GetServerTimeNow() then return false, "hidden" end
    for _, name in ipairs({"Head", "Torso", "UpperTorso", "LowerTorso"}) do
        local part = model:FindFirstChild(name)
        if part and part:IsA("BasePart") and part.Transparency < 0.9 and part.LocalTransparencyModifier < 0.9 then
            return true
        end
    end
    return false, "no-visible-body"
end
local function untrusted(model, label, why)
    local now = os.clock()
    if (untrustedSeen[model] or 0) > now then return end
    untrustedSeen[model] = now + 2
    local _, _, root = character()
    local pp = typeof(model) == "Instance" and model:IsA("Model") and model.PrimaryPart
    local d = root and pp and (pp.Position - root.Position).Magnitude or -1
    Log.info(string.format("Q ignored %s from %s (%s) d=%.1f", tostring(label), typeof(model) == "Instance" and model:GetFullName() or tostring(model), why, d))
end
local function telegraph(kind, a, b, c, d, e)
    if kind == "Hit" and type(a) == "table" and a.target == LP.Character then
        if CFG.AutoParry or CFG.AutoDodge then onHitResult(a) end
        return
    end
    if kind == "Block" and a == LP.Character then
        if lastPress and not lastPress.ack and b == true then
            lastPress.ack = true
            Log.info(string.format("A#%d ack parry=%s +%dms", lastPress.id, tostring(c == true),
                math.floor((os.clock() - lastPress.at) * 1000)))
        end
        -- A parry ack ends our tap; the server keeps the window (native tap, 0038:6275).
        if c == true and ownedBlock and ownedBlock.mode == "parry" then releaseBlock() end
        return
    end
    if not (CFG.AutoParry or CFG.AutoDodge) then return end
    if kind == "Feint" or kind == "NPCFeint" then
        local key = a
        if kind == "NPCFeint" and MobState then key = MobState.resolve(a) or a end
        local row = key and threats[key]
        if row then Log.info(string.format("T#%d %s feinted", row.id, row.label)); threats[key] = nil end
        return
    end
    if kind == "NPCSwing" and MobState then
        local resolved = MobState.resolve(a)
        local row = resolved and threats[resolved]
        if row and row.hits then
            local now = os.clock()
            local nearest
            for _, hit in ipairs(row.hits) do
                if not nearest or math.abs(now - hit.raw) < math.abs(now - nearest.raw) then nearest = hit end
            end
            if nearest and not row.swingLogged then
                row.swingLogged = true
                Log.info(string.format("W#%d %s swing %+dms vs plan", row.id, row.label, math.floor((now - nearest.raw) * 1000)))
            end
        elseif resolved and not row then
            -- No telegraph seen (joined mid-windup): native swing precedes contact; learned per label.
            local model = (MobState.modelOf and MobState.modelOf(resolved)) or resolved
            addThreat(resolved, {handle = resolved, model = model, label = "NPCSwing"},
                {kind = "swing", times = {0.25}, reach = 10})
        end
        return
    end
    if kind == "NPCCharge" and MobState then
        local resolved = MobState.resolve(a)
        local row = resolved and threats[resolved]
        if row and row.plan and row.plan.start then
            row.chargeStart = os.clock() + offsetFor(row.label)
            if type(b) == "number" then row.plan.duration = b; row.untilAt = os.clock() + b + 0.4 end
        end
        return
    end
    if kind == "Action" then
        local attacker, actionKind, moveId, weaponType, timedAs = a, b, c, d, e
        if typeof(attacker) ~= "Instance" or not attacker:IsA("Model") or attacker == LP.Character then return end
        local okA, whyA = trustedAttacker(attacker)
        if not okA then untrusted(attacker, "Action:" .. tostring(actionKind) .. ":" .. tostring(moveId), whyA); return end
        local plr = Players:GetPlayerFromCharacter(attacker)
        local weaponId = plr and plr:GetAttribute("WeaponId")
        local move
        local ok, list = false, nil
        if actionKind == "Combo" and CombatConfig then
            if type(timedAs) == "string" and not plr and CombatConfig.comboTimedAs then
                ok, list = pcall(CombatConfig.comboTimedAs, weaponType, timedAs)
            elseif CombatConfig.comboFor then
                ok, list = pcall(CombatConfig.comboFor, weaponType, weaponId,
                    CombatConfig.hasteOf and CombatConfig.hasteOf(plr), CombatConfig.shieldOf and CombatConfig.shieldOf(plr))
            end
        elseif actionKind == "Move" and CombatConfig and CombatConfig.movesFor then
            ok, list = pcall(CombatConfig.movesFor, weaponType, weaponId, false,
                CombatConfig.shieldOf and CombatConfig.shieldOf(plr))
        elseif actionKind == "Skill" and SkillData then
            ok, list = true, SkillData
        end
        move = ok and type(list) == "table" and list[moveId] or nil
        local label = tostring(actionKind) .. ":" .. tostring(moveId)
        if actionKind == "Skill" and move then
            -- Skill Action only plays the windup tell (windupVisuals, 0038:8300); the swing starts
            -- on SkillMotion with windup 0 (0038:8659) after a server-decided delay (dash, hold).
            lastTele[attacker] = {label = label, at = os.clock(), note = "await-motion"}
            threats[attacker] = nil
            return
        end
        local plan, reason = movePlan(move)
        if not move then plan = {kind = "player", times = {0.25}, reach = 12} end
        lastTele[attacker] = {label = label, at = os.clock(), note = plan and "player" or tostring(reason)}
        addThreat(attacker, {model = attacker, isPlayer = true, label = label}, plan, reason)
        return
    end
    if (kind == "SkillMotion" or kind == "SkillLunge" or kind == "SkillChain" or kind == "SkillFinish")
        and typeof(a) == "Instance" and a ~= LP.Character and SkillData and CombatConfig then
        local model = a:IsA("Model") and a or a:FindFirstAncestorOfClass("Model")
        local skill = type(b) == "string" and SkillData[b] or nil
        if not model or model == LP.Character or type(skill) ~= "table" then return end
        local okS, whyS = trustedAttacker(model)
        if not okS then untrusted(model, kind .. ":" .. tostring(b), whyS); return end
        local follow = type(skill.followUp) == "table" and skill.followUp or nil
        local stage, windup, label = nil, nil, "Skill:" .. b
        if kind == "SkillMotion" then
            stage, windup = skill, 0
            if skill.leap and type(c) == "number" and CombatConfig.leapFor then
                local ok, leap = pcall(CombatConfig.leapFor, skill, c)
                if ok and type(leap) == "table" then stage = leap end
            end
        elseif kind == "SkillLunge" then
            stage = follow and type(follow.stance) == "table" and follow.stance.lunge; label ..= ":lunge"
        elseif kind == "SkillChain" then
            local chain = follow and (follow.chain or follow.volley)
            stage = type(chain) == "table" and type(chain.steps) == "table" and type(c) == "number" and chain.steps[c] or nil
            label ..= ":step" .. tostring(c)
        else
            stage = follow and follow.finish; label ..= ":finish"
        end
        if type(stage) ~= "table" then return end
        if stage.unblockable == nil and stage.deathblow == nil then
            stage = table.clone(stage); stage.unblockable, stage.deathblow = skill.unblockable, skill.deathblow
        end
        local plan, reason = movePlan(stage, windup or (type(stage.windup) == "number" and stage.windup or 0))
        lastTele[model] = {label = label, at = os.clock(), note = plan and "skill-motion" or tostring(reason)}
        addThreat(model, {model = model, isPlayer = true, label = label}, plan, reason)
        return
    end
    if kind ~= "Telegraph" or not MobState then return end
    local handle, windup, hold, attackId = a, b, d, e
    local resolved = MobState.resolve(handle)
    if not resolved or type(windup) ~= "number" then return end
    local model = (MobState.modelOf and MobState.modelOf(resolved)) or resolved
    threats[resolved] = nil; bossOpen[resolved] = nil
    local ok, attack = call("MobClient", "attackOf", model, attackId)
    if (not ok or not attack) and model ~= resolved then
        ok, attack = call("MobClient", "attackOf", resolved, attackId)
    end
    local plan, reason = mobPlan(ok and attack or nil, windup, type(hold) == "number" and hold or 0)
    local label = tostring(attackId or "mob")
    lastTele[resolved] = {label = label, at = os.clock(), note = string.format("%s/%s", ok and attack and tostring(attack.kind) or "?",
        ok and attack and attackTell(attack) or "?")}
    if plan then
        -- Big mobs stand high: root sits hipHeight above the floor (Illfang 12.6, MobData 1306),
        -- and leapers are airborne at contact. Height gate grows with the mob; travel kinds go flat.
        local id = (model and model:GetAttribute("MobId")) or resolved:GetAttribute("MobId")
        local def = id and MobData and MobData[id]
        local hip = type(def) == "table" and type(def.hipHeight) == "number" and def.hipHeight or 0
        plan.yTol = 12 + hip
        plan.flat = TRAVEL[plan.kind] == true
        plan.boss = type(def) == "table" and def.boss ~= nil
        -- A server zone already scheduled for this mob at the same moment is this attack.
        for key, row in pairs(threats) do
            if row.zone and row.handle == resolved and row.hits[1] and not row.hits[1].result
                and math.abs(row.hits[1].raw - (os.clock() + (plan.start or plan.times[1] or 0))) <= 0.35 then
                Log.info(string.format("T %s covered by zone T#%d", label, row.id)); return
            end
        end
    end
    addThreat(resolved, {handle = resolved, model = model, label = label}, plan, reason)
end
local lastDodge = -math.huge
-- tryDodge upvalues start LocalPlayer, u65 (cooldown deadline), u66, StatSkills, u67 (dodge start)
-- (0038:6388). A real dodge rewrites u67; a refused call leaves it unchanged.
local function dodgeStamp()
    local fn = adapters.CombatClient and adapters.CombatClient.tryDodge
    if not fn or not debug or not debug.getupvalues then return nil end
    local ok, ups = pcall(debug.getupvalues, fn)
    if ok and type(ups) == "table" then return ups[5] end
    return nil
end
-- Native dodge key action; returns true only when the dodge actually started.
local function nativeDodge()
    local before = dodgeStamp()
    if not call("CombatClient", "tryDodge") then return false end
    local after = dodgeStamp()
    if type(before) == "number" and type(after) == "number" then return after ~= before end
    return true -- state unreadable: trust the call (logged as unverified)
end
local function dodgeCooldown()
    local dodge = CombatConfig and CombatConfig.Dodge
    return (dodge and type(dodge.cooldown) == "number" and dodge.cooldown or 1.8) + 0.05
end
-- Server-timed danger zones (0183 CombatEvent handlers). Each gives a place and a time:
--   AoE(center, radius, fill, color, mob, linger, followOffset, attackId, shape): the warning
--     ring fills over `fill` s, then detonates (showArea tween 0183:2694, AoEBurst after).
--   RicochetMark(mob, player, t): the dive lands on that player after t s (markTarget 0183:3994).
--   NPCThrow(mob, from, to, sides, curve, flight): ring reaches `to` at `flight` (ThrownRing 0264:69).
--   NPCHammerThrow(mob, from, to, out, back, catch, radius): hammer lands at `to` after `out`.
-- Zones always dodge. A zone near an already-planned hit of the same mob is the same attack.
local zoneSeq = 0
local function zoneCovered(handle, due)
    local row = handle and threats[handle]
    if not row or not row.hits then return false end
    for _, hit in ipairs(row.hits) do
        if not hit.result and math.abs(hit.raw - due) <= 0.35 then return true end
    end
    return false
end
local function addZone(mob, label, delay, zone, reach)
    if type(delay) ~= "number" or delay ~= delay or delay < 0 or delay > 8 then return end
    local handle = mob and MobState and MobState.resolve(mob) or nil
    if zoneCovered(handle, os.clock() + delay) then return end
    zoneSeq += 1
    local model = handle and MobState.modelOf and MobState.modelOf(handle) or nil
    addThreat({zone = zoneSeq}, {handle = handle, model = model, label = label, zone = zone},
        {kind = "zone", times = {delay}, reach = reach, defense = "dodge", tell = "zone", anyFacing = true})
end
local function zoneEvent(kind, ...)
    if not (CFG.AutoDodge and MobState) then return end
    local _, _, root = character()
    if not root then return end
    if kind == "AoE" then
        local center, radius, fill, _, mob, linger, offset, attackId, shape = ...
        if typeof(center) ~= "Vector3" or type(radius) ~= "number" or linger == "linger" then return end
        local delta = root.Position - center
        local d = shape == "sphere" and delta.Magnitude or Vector3.new(delta.X, 0, delta.Z).Magnitude
        -- Only rings we stand in or can drift into before they fill.
        if d > radius + 6 then return end
        addZone(mob, tostring(attackId or "AoE"), fill,
            {center = center, offset = typeof(offset) == "Vector3" and offset or nil}, radius + 1.5)
    elseif kind == "RicochetMark" then
        local mob, player, t = ...
        if player ~= LP then return end
        local handle = mob and MobState.resolve(mob)
        local tele = handle and lastTele[handle]
        addZone(mob, tele and tele.label or "Ricochet", t, {follow = true}, 1e6)
    elseif kind == "NPCThrow" then
        local mob, _, to, _, _, flight = ...
        if typeof(to) ~= "Vector3" or (root.Position - to).Magnitude > 10 then return end
        addZone(mob, "Throw", flight, {center = to}, 8)
    elseif kind == "NPCHammerThrow" then
        local mob, _, to, out, _, _, radius = ...
        radius = type(radius) == "number" and radius or 10
        if typeof(to) ~= "Vector3" or (root.Position - to).Magnitude > radius + 6 then return end
        addZone(mob, "HammerThrow", out, {center = to}, radius + 1.5)
    end
end
local function pressBlock(row, hit, mode, now, root, pos, early)
    if UIS:IsKeyDown(CombatConfig.Keys.Block) then hit.mode = "user"; return end
    if ownedBlock then
        -- Already holding/tapping for this or another threat: extend a held block over this hit.
        if ownedBlock.mode == "block" then ownedBlock.at = math.max(ownedBlock.at, hit.at + 0.15) end
        hit.mode = ownedBlock.mode .. "-held"; hit.pressAt = now
        return
    end
    -- Same call as the Block key (0038:7717); native cooldown decides parry vs plain block.
    local ok = call("CombatClient", "startBlock", true)
    if not ok then hit.mode = "unavailable"; return end
    local engaged = nativeBlocking()
    if engaged == false and not hit.feintTried and adapters.CombatClient and adapters.CombatClient.tryFeintM1 then
        -- Own M1 windup refuses the guard. Native M2-during-M1 feint (heavyDown -> tryFeintM1,
        -- 0038:5745) cancels the swing (Feint.m1Cooldown 1 s, recovery <= 0.2 s, 0669:2901);
        -- startBlock accepts the "feint" state (0038:6076). Same inputs as M2 then F.
        hit.feintTried = true
        if call("CombatClient", "tryFeintM1") then
            call("CombatClient", "startBlock", true)
            engaged = nativeBlocking()
            if engaged ~= false then
                Log.info(string.format("P#%d %s feinted own M1 into guard early=%dms", row.id, row.label, math.floor(early * 1000)))
            end
        end
    end
    if engaged == false then
        -- Mid-swing/stun: native queues the press. Retry like a held key until contact.
        if not hit.refused then
            hit.refused = now
            Log.info(string.format("P#%d %s refused by native (own swing/stun) early=%dms", row.id, row.label, math.floor(early * 1000)))
        end
        if mode == "parry" then lastParry = now end
        hit.nextTry = now + 0.03 + math.random() * 0.03
        -- Own swing/skill blocks the guard; native tryDodge may cancel it (basic after its
        -- cancel point, skills with SP, 0038:6450). Same call as the Dodge key.
        if CFG.AutoDodge and hit.at - now <= 0.1 + pingLead() + 0.04 and now - lastDodge >= dodgeCooldown() then
            if nativeDodge() then
                lastDodge = now; hit.mode = "dodge"; hit.pressAt = now
                Log.info(string.format("P#%d %s rescue dodge (block refused) early=%dms", row.id, row.label, math.floor((hit.at - now) * 1000)))
            elseif not hit.dodgeRefusedLogged then
                hit.dodgeRefusedLogged = true
                Log.info(string.format("P#%d %s rescue dodge refused by native too (swing before cancel point / no SP) early=%dms",
                    row.id, row.label, math.floor((hit.at - now) * 1000)))
            end
        end
        return
    end
    hit.mode = mode; hit.pressAt = now
    if mode == "parry" then
        lastParry = now
        -- Human key tap: 70-140 ms hold, well inside parryWindow + tapBlock (0669:2549).
        ownedBlock = {at = now + 0.07 + math.random() * 0.07, mode = "parry"}
    else
        local last = hit.at
        for _, other in ipairs(row.hits) do if not other.result and other.at > last then last = other.at end end
        ownedBlock = {at = last + (row.plan.start and 0.3 or 0.15), mode = "block"}
    end
    lastPress = {id = row.id, at = now}
    Log.info(string.format("P#%d %s h%d %s early=%dms rtt=%dms d=%.1f face=%.2f native=%s%s", row.id, row.label,
        table.find(row.hits, hit) or 0, mode, math.floor(early * 1000), math.floor(pingLead() * 1000),
        (pos - root.Position).Magnitude, facingDot(root, pos), tostring(engaged),
        hit.refused and string.format(" after-refuse=%dms", math.floor((now - hit.refused) * 1000)) or ""))
end
local function dodgeHit(row, hit, now, root, hum, pos)
    if not CFG.AutoDodge then hit.mode = "off"; return end
    -- iFrames from an earlier dodge still cover this hit (follow-up of the same attack).
    local dodge = CombatConfig and CombatConfig.Dodge
    local iframes = dodge and type(dodge.iFrames) == "number" and dodge.iFrames or 0.3
    if hit.at <= lastDodge + iframes + pingLead() * 0.5 then hit.mode = "covered"; return end
    if now - lastDodge < dodgeCooldown() then hit.mode = "dodge-cd"; bump(row.label, "skip"); return end
    -- No direction: identical to the Dodge key (0038:7724) - dash along MoveDirection, else step back.
    if not nativeDodge() then
        if not hit.dodgeRefusedLogged then
            hit.dodgeRefusedLogged = true
            Log.info(string.format("P#%d %s dodge refused by native (own swing/stun), retrying early=%dms", row.id, row.label,
                math.floor((hit.at - now) * 1000)))
        end
        hit.nextTry = now + 0.03 + math.random() * 0.02
        return
    end
    lastDodge = now; hit.mode = "dodge"; hit.pressAt = now
    lastPress = {id = row.id, at = now}
    Log.info(string.format("P#%d %s h%d dodge %s early=%dms rtt=%dms d=%.1f", row.id, row.label,
        table.find(row.hits, hit) or 0, tostring(row.plan.tell or "?"), math.floor((hit.at - now) * 1000),
        math.floor(pingLead() * 1000), (pos - root.Position).Magnitude))
end
-- Boss stunned (posture break/parry stun) long enough for a full swing: free to attack.
local function bossStunned(handle, model)
    local t = workspace:GetServerTimeNow() + SWING_LOCK
    for _, inst in ipairs({handle, model}) do
        local v = inst and inst:GetAttribute("StunnedUntil")
        if type(v) == "number" and v >= t then return true end
    end
    return false
end
local function bossGuard(now, root)
    -- R#3962/4473/4563/4570/4577: Illfang hits landed while our own M1 refused the block.
    -- Near a boss, M1 is sunk except inside an opening after its attack, or while it is stunned.
    if not (CFG.BossOpenings and CFG.AutoParry and MobState and MobData) then return false end
    for _, handle in ipairs(MobState.handles()) do
        local model = MobState.modelOf(handle)
        local id = handle:GetAttribute("MobId") or (model and model:GetAttribute("MobId"))
        local def = id and MobData[id]
        if type(def) == "table" and def.boss and handle:GetAttribute("Dead") ~= true then
            local part = model and partOf(model)
            if part and (part.Position - root.Position).Magnitude <= 70 then
                local open = bossOpen[handle]
                if not (open and now >= open.from and now <= open.to) and not bossStunned(handle, model) then
                    if not bossGuardOn then bossGuardOn = true; Log.info("B boss guard on " .. tostring(def.name or id)) end
                    return true
                end
            end
        end
    end
    if bossGuardOn then bossGuardOn = false; Log.info("B boss guard off (opening/stun/out of range)") end
    return false
end
local function combatStep(now, root, hum)
    if ownedBlock and now >= ownedBlock.at then releaseBlock() end
    -- True while a parry/block is due within one M1 cycle: new swings would make startBlock refuse.
    local guard = false
    -- Sink M1 for a full swing lock before contact, not .6 s: P#592/609/640 (due 1010 ms) were
    -- refused because a swing started between telegraph and contact-.6 s still locked at press.
    summary(false)
    local lead = CFG.Lead / 1000 + pingLead()
    -- Contact ~100 ms into the 0.3 s iFrames (CombatConfig.Dodge 0669:2812), after one round trip.
    local dodgeLead = 0.1 + pingLead()
    for key, row in pairs(threats) do
        local pos = positionOf(row)
        if now > row.untilAt or (row.model and not row.model.Parent) or not pos then
            local last = row.hits[#row.hits]
            if row.plan and row.plan.boss and row.handle and last then
                local from, to = bossOpening(last.at, row.plan.recover, row.plan.combo)
                if from then bossOpen[row.handle] = {from = from, to = to} end
            end
            for i, hit in ipairs(row.hits) do
                if hit.pressAt and not hit.result then
                    local outcome = hit.mode == "dodge" and "evaded" or "none"
                    bump(row.label, outcome)
                    Log.info(string.format("R#%d %s h%d %s mode=%s", row.id, row.label, i, outcome, hit.mode))
                end
            end
            threats[key] = nil
        elseif CFG.AutoParry or CFG.AutoDodge then
            local plan = row.plan
            local delta = pos - root.Position
            if plan.start and #row.hits == 0 then
                local at = chargeImpact(row.chargeStart, plan.speed, plan.duration, plan.reach, delta.Magnitude)
                if at then
                    row.projected = at
                    if now >= at - lead - 0.3 then
                        row.hits[1] = {at = at, raw = at - offsetFor(row.label)}
                    end
                end
            end
            for _, hit in ipairs(row.hits) do
                if (plan.defense == "dodge" and CFG.AutoDodge or plan.defense ~= "dodge" and CFG.AutoParry) and not hit.result and now >= hit.at - (SWING_LOCK + PRESS_LEAD + 0.05) and now <= hit.at + 0.05
                    and (plan.start ~= nil or delta.Magnitude <= plan.reach + 8) then guard = true end
                if not hit.mode and not hit.earlyFeint and plan.defense ~= "dodge" and CFG.AutoParry
                    and now >= hit.at - 0.6 and delta.Magnitude <= plan.reach + 14
                    and adapters.CombatClient and adapters.CombatClient.tryFeintM1 then
                    -- R#456/479/877/1017: our own M1 had passed its hit frame by press time, so the
                    -- feint (allowed only before it, 1521:5749) failed. Feint at telegraph instead.
                    hit.earlyFeint = true
                    -- tryFeintM1 returns nothing; it is a no-op unless mid-M1 before the hit frame.
                    call("CombatClient", "tryFeintM1")
                end
                if not hit.mode then
                    if hit.jitter == nil then hit.jitter, hit.miss = parryJitter(CFG.Jitter) end
                    -- Charges landed 109-209 ms before projection (R#4075/4363/4493/4533 Rush): press .2 s earlier and hold.
                    local hitLead = math.clamp((plan.defense == "dodge" and dodgeLead or lead) + hit.jitter + (plan.start and 0.2 or 0), 0.01, 0.45)
                    if now > hit.at + 0.06 then
                        hit.mode = "late"
                    elseif now >= hit.at - hitLead and now >= (hit.nextTry or 0) then
                        -- Mobs render ~0.21 s behind (MobLag); charges are already gated by chargeImpact.
                        local flat = Vector3.new(delta.X, 0, delta.Z).Magnitude
                        local inRange = (plan.flat or math.abs(delta.Y) <= (plan.yTol or 12))
                        if plan.start ~= nil then
                            -- Charges: chargeImpact gates timing; still refuse presses the dash cannot reach.
                            inRange = inRange and flat <= plan.reach + (plan.speed or 40) * math.max(hit.at - now, 0) + 6
                        elseif row.isPlayer then
                            local hrp = row.model and row.model:FindFirstChild("HumanoidRootPart")
                            local rel = (hrp and hrp.AssemblyLinearVelocity or Vector3.zero) - (root.AssemblyLinearVelocity or Vector3.zero)
                            local closing = flat > 0.01 and -(rel.X * delta.X + rel.Z * delta.Z) / flat or 0
                            local window = math.max(hit.at - now, 0) + 2 * pingLead() + 0.15
                            hit.contact = playerContactFlat(flat, closing, window)
                            -- X#931 RunSlash contact=21.5 at reach 9 still hit: running swings lunge.
                            inRange = inRange and hit.contact <= plan.reach + 14
                        else
                            inRange = inRange and flat <= plan.reach + 8
                        end
                        if not inRange then
                            hit.mode = "out"
                            if flat <= 60 then
                                Log.info(string.format("X#%d %s h%d out flat=%.1f dy=%.1f reach=%.1f ytol=%.1f%s", row.id, row.label,
                                    table.find(row.hits, hit) or 0, flat, delta.Y, plan.reach, plan.yTol or 12,
                                    hit.contact and string.format(" contact=%.1f", hit.contact) or ""))
                            end
                        elseif LifeState.gathering or LifeState.fishing then
                            hit.mode = "busy"
                        elseif plan.defense == "dodge" then
                            dodgeHit(row, hit, now, root, hum, pos)
                        elseif not CFG.AutoParry then
                            hit.mode = "off"
                        else
                            local mode = hitMode(hit.at, lastParried[key], autoWindow(plan), plan.noAuto,
                                now - lastParry >= parryCooldown(), hit.miss)
                            if plan.start and mode == "parry" then mode = "block" end
                            if mode == "auto" then
                                hit.mode = "auto"; bump(row.label, "auto")
                            else
                                pressBlock(row, hit, mode, now, root, pos, hit.at - now)
                            end
                        end
                    end
                end
            end
        end
    end
    return guard
end
-- Recast = native cast key: press() starts the charge, release() casts at power
-- (t - .15)/.75 along the facing (FishingClient 1564:1100,1064,976). Armed by the player's own Cast.
local fishCast = {armed = false, at = 0, pos = nil, refused = 0, releaseAt = nil}
local function recastStep(now)
    local _, hum, root = character()
    if not (fishCast.armed and root) then fishCast.releaseAt = nil; return end
    if fishCast.pos and (root.Position - fishCast.pos).Magnitude > 6 or (hum and hum.MoveDirection.Magnitude > 0.1) then
        fishCast.armed = false; fishCast.releaseAt = nil; Log.info("F recast disarmed: moved"); return
    end
    if fishCast.releaseAt then
        if now >= fishCast.releaseAt then fishCast.releaseAt = nil; call("FishingClient", "release") end
    elseif fishCast.at > 0 and now >= fishCast.at and not LifeState.fishing and not LifeState.gathering then
        fishCast.at = 0
        if call("FishingClient", "press") then fishCast.releaseAt = now + 0.15 + 0.75 * (0.8 + math.random() * 0.2) end
    end
end
local function fishingStep(now)
    if CFG.AutoFish then recastStep(now) else fishCast.armed = false; fishCast.releaseAt = nil end
    if not CFG.AutoFish or not LifeState.fishing then nextHook = 0; releaseFish(); return end
    local panel = findFishPanel()
    if fishState and fishKeys and panel and panel.Visible then
        fishInput = reelHold(fishState, LifeData)
        rawset(fishKeys, "r3st_link_start", fishInput and true or nil)
    else
        releaseFish()
        -- Native press only hooks during the bite state. Do not call it while
        -- waiting: that path cancels the cast. Bite event schedules one press.
        if nextHook > 0 and now >= nextHook then nextHook = 0; call("FishingClient", "press") end
    end
end
-- While auto clash or a parry window owns the mouse, a ContextActionService sink makes
-- M1 gameProcessed, and CombatClient's letThrough drops processed mouse input (0038:3856),
-- so a stray user click cannot mark an arc early or start a swing that refuses the block.
-- No GUI: the old full-screen TextButton sat under the LockCenter cursor and stole focus
-- from the game's ShiftLock (0049:165), unlocking the camera on every parry window.
local CAS = game:GetService("ContextActionService")
local CLASH_GUARD_ACTION = "R3STLinkStartClashGuard"
local clashGuard, clashLoggedToken = false, nil
setClashGuard = function(on)
    on = on and true or false
    if on == clashGuard then return end
    clashGuard = on
    if on then
        pcall(function()
            CAS:BindActionAtPriority(CLASH_GUARD_ACTION, function()
                return Enum.ContextActionResult.Sink
            end, false, Enum.ContextActionPriority.High.Value + 10, Enum.UserInputType.MouseButton1)
        end)
    else
        pcall(function() CAS:UnbindAction(CLASH_GUARD_ACTION) end)
    end
end
local function step()
    local now = os.clock()
    local char, hum, root = character()
    if not char then
        beat = nil; nextHook = 0; table.clear(threats); releaseBlock(); releaseFish(); stopSprint(); setClashGuard(false); return
    end
    if beat and CFG.AutoStrike and workspace:GetServerTimeNow() >= beat.at then
        local current = beat; beat = nil
        if current.char == char and current.node and current.node.Parent
            and workspace:GetServerTimeNow() - current.at <= 0.25 then call("GatherClient", "strike") end
    end
    if not available() then
        nextHook = 0; table.clear(threats); releaseBlock(); releaseFish(); stopSprint(); setClashGuard(false); return
    end
    local parryGuard = combatStep(now, root, hum)
    if bossGuard(now, root) then parryGuard = true end
    local ringOn = CFG.AutoClash and CombatHUD and clashState and CombatHUD.ringOn() or false
    setClashGuard(ringOn or parryGuard)
    if ringOn and clashLoggedToken ~= clashState.token then
        clashLoggedToken = clashState.token
        table.clear(clashAim)
        Log.info("clash ring " .. tostring(clashState.token) .. " arcs=" .. #clashState.arcs .. "; mouse blocked")
    end
    if ringOn then
        local serverNow = workspace:GetServerTimeNow()
        local index = clashReady(clashState, serverNow)
        if index and (clashToken ~= clashState.token or clashIndex ~= index) then
            clashToken, clashIndex = clashState.token, index
            local arc = clashState.arcs[index]
            if CombatRequest then
                -- Server first: clashPress marks the arc, then its ringMark require()s Feedback,
                -- which throws on executor threads (0038:1276). That error used to eat the send.
                CombatRequest:FireServer("ClashPress", serverNow)
                local ok, err = pcall(CombatHUD.clashPress, serverNow)
                Log.info(string.format("clash press arc %d/%d off=%+dms%s", index, #clashState.arcs,
                    math.floor((serverNow - arc.pass) * 1000), ok and "" or " (local fx: " .. tostring(err):sub(1, 60) .. ")"))
            else
                call("CombatClient", "attackDown")
            end
        end
    end
    if CFG.AutoSprint and not LifeState.gathering and not LifeState.fishing then
        if hum.MoveDirection.Magnitude > 0.1 and not LP:GetAttribute("Sprinting") and now >= nextSprint then
            nextSprint = now + 0.15
            local ok = call("CombatClient", "toggleSprint")
            sprintOwned = ok and LP:GetAttribute("Sprinting") == true
        end
    end
    if CFG.AutoCollect and now >= nextCollect and not LifeState.gathering and not LifeState.fishing and not LifeState.promptOnE() then
        nextCollect = now + 2.5
        local ok, target = call("GatherClient", "findTarget", root, nil)
        if ok and target then call("GatherClient", "start", target) end
    end
    fishingStep(now)
    if now >= refreshAt then refreshAt = now + 0.2; 
        local ok, err = pcall(updateVisuals, root)
        local note = not ok and tostring(err) or nil
        if note ~= visualError then visualError = note; if note then Log.err("ESP update failed: " .. note) end end
    end
end
local function indexGate(object)
    if object:IsA("ProximityPrompt") and object.Name == "Teleport"
        and object.Parent and object.Parent.Name == "GatePrompt" then gates[object] = true end
end
local function openGate()
    if heldPrompt or not available() then return end
    local char, _, root = character()
    local best, distance = nil, math.huge
    for prompt in pairs(gates) do
        local parent = prompt.Parent
        local part = parent and (parent:IsA("Attachment") and parent or partOf(parent))
        if part and prompt.Enabled and shownGates[prompt] then
            local position = part:IsA("Attachment") and part.WorldPosition or part.Position
            local d = (position - root.Position).Magnitude
            if d <= prompt.MaxActivationDistance and d < distance then best = prompt; distance = d end
        end
    end
    if not best then travelStatus = "No loaded teleport gate within its normal activation distance."; return end
    heldPrompt = best
    best:InputHoldBegin()
    task.delay(best.HoldDuration + 0.05, function()
        if heldPrompt ~= best then return end
        heldPrompt = nil
        pcall(function() best:InputHoldEnd() end)
        if M.closed or LP.Character ~= char then return end
        travelStatus = "Choose an unlocked destination in the native Teleport Gate menu."
    end)
end
function M.destroy()
    if M.closed then return end
    -- Stop first, then clean up step by step: a throwing save must never leave a live
    -- controller behind (that was how an old instance kept running after unmount).
    M.closed = true; M.ready = false
    for _, connection in ipairs(conns) do pcall(function() connection:Disconnect() end) end
    pcall(clearRuntime)
    pcall(summary, true)
    if Shell then pcall(Shell.W.flush) end
    pcall(writer.flush); pcall(writer.close)
    for object in pairs(visuals) do pcall(clearVisual, object) end
    if layer then pcall(function() layer:Destroy() end) end
    if Shell then pcall(Shell.destroy) end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end
local function boot()
    Log.info("mounting " .. BUILD_VERSION)
    local shared = Rep:WaitForChild("Shared", 15)
    MobState = module(PS, "MobState"); QuestState = module(PS, "QuestState"); LifeState = module(PS, "LifeSkillState")
    QuestData = module(shared, "QuestData"); MobData = module(shared, "MobData"); SafeArea = module(shared, "SafeArea", 5)
    LifeData = module(shared, "LifeSkillData"); CombatConfig = module(shared, "CombatConfig")
    SkillData = module(shared, "SkillData")
    CombatHUD = module(PS and PS:FindFirstChild("CombatClient"), "CombatHUD")
    assert(MobState and QuestState and LifeState and QuestData and MobData and LifeData and CombatConfig, "Required game modules unavailable")
    for _, parent in ipairs({LP:FindFirstChild("PlayerGui"), game:GetService("CoreGui")}) do
        local stale = parent and parent:FindFirstChild("R3STLinkStartESP")
        if stale then pcall(function() stale:Destroy() end) end
    end
    layer = Instance.new("Folder"); layer.Name = "R3STLinkStartESP"
    layer.Parent = LP:FindFirstChild("PlayerGui") or game:GetService("CoreGui")
    G[GKEY] = M
    Shell = Kit.moduleShell({id = "link-start", title = "Link Start", version = BUILD_VERSION,
        gameId = 10773025436, placeId = 126607615038559, tabs = {"Combat", "Awareness", "Life Skills", "Travel"},
        keep = {layer}, cfg = CFG, save = function() return writer.save(true) end,
        live = live, conns = conns, onUnload = M.destroy,
        onSettings = function() Shell.show("Awareness") end})
    local W = Shell.W
    local function toggle(page, key, label, desc)
        local opts = {key = key, label = label, desc = desc, get = function() return CFG[key] end,
            set = function(value)
                CFG[key] = value
                if (key == "AutoParry" or key == "AutoDodge") and not value and not (CFG.AutoParry or CFG.AutoDodge) then table.clear(threats); releaseBlock() end
                if key == "AutoSprint" then
                    if value then nextSprint = 0 else stopSprint() end
                end
                if key == "AutoStrike" and not value then beat = nil end
                if key == "AutoFish" and not value then releaseFish(); nextHook = 0; fishCast.armed = false; fishCast.releaseAt = nil end
                if not sessionKeys[key] then refreshAt = 0 end
                Log.info(key .. "=" .. tostring(value)); return true
            end}
        if sessionKeys[key] then
            opts.ready = function()
                local required = {AutoParry = {CombatClient = {"startBlock", "stopBlock"}, MobClient = {"attackOf"}},
                    AutoDodge = {CombatClient = {"tryDodge"}, MobClient = {"attackOf"}}, AutoSprint = {CombatClient = {"toggleSprint"}}, AutoCollect = {GatherClient = {"findTarget", "start"}},
                    AutoStrike = {GatherClient = {"strike"}}, AutoFish = {FishingClient = {"press"}}, AutoClash = {CombatClient = {"attackDown"}}}
                for owner, names in pairs(required[key] or {}) do
                    for _, name in ipairs(names) do
                        if not (adapters[owner] and adapters[owner][name]) then return false, "Native adapter not available" end
                    end
                end
                if key == "AutoFish" and not (fishState and fishKeys) then return false, "Reel state not available" end
                if key == "AutoClash" and not (CombatHUD and clashState) then return false, "Clash state not available" end
                return true
            end
        end
        W.toggle(page, opts)
    end
    local combat = Shell.page("Combat")
    W.section(combat, "Timed defense")
    toggle(combat, "AutoParry", "Auto parry", "Every parryable mob and player hit; held block when the parry is on cooldown.")
    toggle(combat, "AutoDodge", "Auto dodge unblockables", "Native dodge key action for red/purple tells, timed into the i-frames.")
    toggle(combat, "BossOpenings", "Boss: swing only in openings", "Near a boss, M1 only goes out right after its attack or while it is stunned, so your swing never blocks the next parry.")
    toggle(combat, "AutoClash", "Auto clash skill checks", "Press once at each native ring arc; no attack spam outside the ring.")
    W.slider(combat, {key = "Lead", label = "Parry lead (ms)", min = 30, max = 160, step = 5,
        get = function() return CFG.Lead end, set = function(v) CFG.Lead = v end})
    W.slider(combat, {key = "Jitter", label = "Parry jitter (ms)", min = 0, max = 60, step = 5,
        get = function() return CFG.Jitter end, set = function(v) CFG.Jitter = v end})
    toggle(combat, "AutoSprint", "Autosprint in all directions", "Native sprint with its normal speed, combat and gathering restrictions.")
    W.statusRow(combat, function() return status end)
    W.button(combat, "Panic OFF (F8)", "Stop all automation.", panic)
    local esp = Shell.page("Awareness")
    W.section(esp, "Targets and objectives")
    toggle(esp, "Mobs", "Mob ESP", "Names, observed health and distance.")
    toggle(esp, "QuestPriority", "Quest priority ESP", "Unfinished active objectives; main quests rank first.")
    toggle(esp, "Nodes", "Resource and loot node ESP", "Loaded, non-depleted gathering nodes.")
    toggle(esp, "Players", "Player ESP", "White outline, name and health on other players.")
    toggle(esp, "Forges", "Forge ESP", "Every smithing forge on this floor, any distance. Red = usable with a red name (outside the town wall); grey = inside the town wall.")
    toggle(esp, "ForgesRedOnly", "Forges: hide red-blocked", "While your name is red, hide forges inside the town wall.")
    toggle(esp, "Locations", "Quest destination", "Follows the game's current tracked destination.")
    W.slider(esp, {key = "Distance", label = "ESP range", min = 50, max = 10000, step = 50,
        get = function() return CFG.Distance end, set = function(v) CFG.Distance = v end})
    W.slider(esp, {key = "MaxLabels", label = "Maximum visible labels", min = 10, max = 100, step = 5,
        get = function() return CFG.MaxLabels end, set = function(v) CFG.MaxLabels = v end})
    local skills = Shell.page("Life Skills")
    W.section(skills, "Gathering and fishing")
    toggle(skills, "AutoCollect", "Auto collect nearby nodes", "Uses native reach, tools and requirements; includes Looting nodes.")
    toggle(skills, "AutoStrike", "Auto gathering skill checks", "Strike once per server beat for mining, lumbering and gathering.")
    toggle(skills, "AutoFish", "Auto fish", "Cast once yourself; hooks, reels, and recasts from the same spot until you move or the game refuses.")
    W.statusRow(skills, function() return LifeState.gathering and "Gathering" or LifeState.fishing and "Fishing" or "Ready for nearby resources" end)
    local travel = Shell.page("Travel")
    W.section(travel, "Teleport gates")
    W.button(travel, "Open nearby teleport gate", "Uses normal activation distance and unlock requirements.", openGate)
    W.statusRow(travel, function() return travelStatus end)
    local floors = module(shared, "FloorData")
    if floors then
        for _, floor in ipairs(floors.Floors) do
            if not floor.hidden then
                local text = "Floor " .. floor.floor .. ": " .. floor.town .. (floor.closed and " (closed)" or " · native unlock required")
                W.statusRow(travel, function() return text end)
            end
        end
    end
    local remotes = Rep:WaitForChild("Remotes", 15)
    assert(remotes, "Remotes folder unavailable")
    CombatRequest = remotes:FindFirstChild("CombatRequest")
    connect(remotes.CombatEvent.OnClientEvent, function(kind, ...)
        local ok, err = pcall(zoneEvent, kind, ...)
        if not ok then Log.err("zone " .. tostring(kind) .. ": " .. tostring(err)) end
        telegraph(kind, ...)
    end)
    connect(remotes.LifeSkillEvent.OnClientEvent, function(kind, char, node, at)
        if kind == "Refused" and fishCast.armed then
            fishCast.refused += 1
            Log.info("F refused: " .. tostring(char) .. " (" .. fishCast.refused .. ")")
            if fishCast.refused >= 2 then fishCast.armed = false; Log.info("F recast disarmed: refused twice") end
        end
        if char ~= LP.Character then return end
        if kind == "Cast" and CFG.AutoFish then
            local _, _, root = character()
            fishCast.armed = true; fishCast.refused = 0; fishCast.pos = root and root.Position
        elseif kind == "Caught" then
            Log.info(string.format("F caught %s perfect=%s", tostring(node), tostring(type(at) == "table" and at.perfect == true)))
        end
        if (kind == "Caught" or kind == "Stop") and CFG.AutoFish and fishCast.armed then
            if kind == "Stop" then Log.info("F lost/stopped") end
            fishCast.at = os.clock() + 1.6 + math.random() * 0.6
        end
        if kind == "Beat" and type(at) == "number" and CFG.AutoStrike then beat = {at = at, char = char, node = node}
        elseif kind == "Bite" and CFG.AutoFish then nextHook = os.clock() + 0.12
        elseif kind == "Hooked" then nextHook = 0
        elseif kind == "GatherEnd" or kind == "GatherStop" or kind == "GatherRefused" then beat = nil
        elseif kind == "Stop" or kind == "Caught" or kind == "Refused" then nextHook = 0; releaseFish() end
    end)
    connect(LP.CharacterRemoving, function() clearRuntime() end)
    connect(LP.OnTeleport, function() panic() end)
    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then panic()
        elseif input.KeyCode == Enum.KeyCode.End then M.destroy() end
    end)
    local lastStepErr
    connect(RS.Heartbeat, function()
        if M.closed or not M.ready then return end
        local ok, err = pcall(step)
        if not ok then
            local note = "Step error: " .. tostring(err)
            if note ~= lastStepErr then lastStepErr = note; status = note; Log.err(note) end
        end
    end)
    Shell.ready(); M.ready = true
    Log.info("boot " .. BUILD_VERSION .. "; automation OFF")
    task.spawn(function()
        local ok, err = pcall(resolveAdapters)
        if not ok then status = "Native discovery failed: " .. tostring(err); Log.err(status) end
        for index, object in ipairs(workspace:GetDescendants()) do
            if M.closed then return end
            indexGate(object)
            if index % 500 == 0 then task.wait() end
        end
    end)
    connect(workspace.DescendantAdded, indexGate)
    local prompts = game:GetService("ProximityPromptService")
    connect(prompts.PromptShown, function(prompt)
        indexGate(prompt)
        if gates[prompt] then shownGates[prompt] = true end
    end)
    connect(prompts.PromptHidden, function(prompt) shownGates[prompt] = nil end)
end
local ok, err = xpcall(boot, function(value) return tostring(value) end)
if not ok then Log.err("mount failed: " .. err); M.destroy() end
return M
