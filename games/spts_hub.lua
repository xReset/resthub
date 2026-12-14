-- Super Power Training Simulator Hub v2026-12-06.7 (2026-12-06)
-- Changelog: .7 Custom flight speed 1-500 studs/s: rescales FlyBodyVel on Stepped (0025:655-700).
--   .6 Disable flight: holds local Settings.ToggleFlight false (0025:722), restores on OFF/unload.
--   .5 Player chams: clear red fill, white outline, white names with distance/power;
--   owned CoreGui layer (game X-Ray deletes character Highlights, 0025:5120-5126).
--   .4 Rotate mode (one stat per phase), live gains/s meter, meditation sent
--   only on state change (was re-sent every 5 s).
--   .3 Players tab: own full stat breakdown + server list sorted by the game's
--   power index (SPTS_CP/SPTS_MK, 0025:5112-5117); others' exact stats are admin-only.
--   .2 Burst requests (interval 0 = every frame); stat keys FistStrength/BodyToughness/
--   PsychicPower fix Best-zone + READY marks; ground-raycast teleports; removed FS/BT tool stacking,
--   weight tiers and Places teleports (user live report 2026-12-06: no effect / void).
--   .1 Background MS/JF/PP training, free movement, zone teleports with requirements, anti-AFK.
-- Rung 6 (remotes / replicated tool equips) boots OFF every session:
--   AutoMS, AutoJF, AutoPP. Client-only toggles resume saved state.
-- Proof: dump 2202352383/2026-12-06T20-48-29Z (PASS):
--   0025:5028-5070 Add_MS_Request; 0025:797-812 Add_JF_Request;
--   0004:104-150 Meditation_Request + Heartbeat WalkSpeed/JumpPower lock;
--   _G.ClientPlrData.FistStrength/BodyToughness/PsychicPower (0025, 0112 field reads);
--   0111:235-308 + 0112:213-228,1573-1610 zone Req tables, BT req = Damage*2 / weight;
--   gui_text.txt:1340-1360 Training_WarnBbGuis requirement labels.
-- Server tick rates and server-side gates are not visible in client dumps.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-12-06.7"
local G, GKEY = getgenv(), "__SPTS_HUB"
local HOST = G.__R3ST_HOST
local GAME_ID, PLACE_ID = 767752328, 2202352383
if game.GameId ~= GAME_ID and game.PlaceId ~= PLACE_ID then return end
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local LP = Players.LocalPlayer
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("spts_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end
local RG = (type(getrenv) == "function" and getrenv()._G) or _G

local DEFAULTS = {AutoMS = false, AutoJF = false, AutoPP = false, PPHoldTool = false,
    RemoteInterval = 0, RequestBurst = 5, FreeMove = true, MoveSpeed = 16, MoveJump = 50,
    HoldZone = false, AntiAFK = true, Rotate = false, PhaseSeconds = 6,
    Chams = false, ChamNames = true, ChamFill = 0.75, ThroughWalls = true, NoFlight = false,
    CustomFly = false, FlySpeed = 50}
local SESSION_OFF = {"AutoMS", "AutoJF", "AutoPP"}
local LIMITS = {RemoteInterval = {0, 2, 0.05}, RequestBurst = {1, 30, 1}, MoveSpeed = {16, 120, 1},
    MoveJump = {50, 200, 1}, PhaseSeconds = {2, 60, 1}, ChamFill = {0, 1, 0.05}, FlySpeed = {1, 500, 1}}
local CFG = table.clone(DEFAULTS)
local FILE = "spts_hub_config.json"
local function valid(key, value)
    if type(value) ~= type(DEFAULTS[key]) then return nil end
    if type(value) == "number" then
        if value ~= value or math.abs(value) == math.huge then return nil end
        local lim = LIMITS[key]
        return math.clamp(math.floor(value / lim[3] + 0.5) * lim[3], lim[1], lim[2])
    end
    return value
end
local okConfig, data = pcall(function() return Http:JSONDecode(readfile(FILE)) end)
if okConfig and type(data) == "table" then
    for key in pairs(DEFAULTS) do local value = valid(key, data[key]); if value ~= nil then CFG[key] = value end end
end
for _, key in ipairs(SESSION_OFF) do CFG[key] = false end

local M = {build = BUILD_VERSION, cfg = CFG, ready = false, closed = false, fired = {}, lastError = nil}
local conns, live = {}, {}
local Shell
local owned = {}            -- tool -> {script = LocalScript?, enabled = bool}
local wroteMove = false
local meditating = false
local holdTarget = nil
local remoteAge, toolAge, labelAge = 0, 0, 0

local function saveConfig()
    local ok, err = pcall(function() writefile(FILE, Http:JSONEncode(CFG)) end)
    if not ok then Log.err("config save failed"); return false, tostring(err) end
    return true
end
local function connect(signal, fn) local c = signal:Connect(fn); table.insert(conns, c); return c end
local function character() return LP.Character end
local function humanoid() local c = character(); return c and c:FindFirstChildOfClass("Humanoid") end
local function rootPart() local c = character(); return c and c:FindFirstChild("HumanoidRootPart") end
local function alive() local h = humanoid(); return h ~= nil and h.Health > 0 end

local function fire(verb, ...)
    local remote = RS:FindFirstChild("RemoteEvent")
    if not remote then M.lastError = "RemoteEvent missing"; return false end
    local args = {verb, ...}
    local ok, err = pcall(function() remote:FireServer(args) end)
    if not ok then M.lastError = "Remote failed; see file log"; Log.err(verb .. ": " .. tostring(err)); return false end
    M.fired[verb] = (M.fired[verb] or 0) + 1
    return true
end

-- Numbers -----------------------------------------------------------------
local SUFFIX = {"K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc", "Ud", "Dd", "Td", "Qad", "Qid",
    "Sxd", "Spd", "Ocd", "Nod", "Vg"}
local SUFFIX_POW = {}
for i, s in ipairs(SUFFIX) do SUFFIX_POW[s] = 10 ^ (i * 3) end
local function short(n)
    if type(n) ~= "number" then return "?" end
    for i = #SUFFIX, 1, -1 do
        local p = 10 ^ (i * 3)
        if n >= p then
            local v = n / p
            local text = (v >= 100 or v == math.floor(v)) and string.format("%d", math.floor(v)) or string.format("%.1f", v)
            return text .. SUFFIX[i]
        end
    end
    return tostring(math.floor(n))
end
local function parseAmount(text)
    if type(text) ~= "string" then return nil end
    local num, suf = text:match("([%d%.,]+)%s*(%a*)%+")
    if not num then return nil end
    local n = tonumber((num:gsub(",", "")))
    if not n then return nil end
    if suf ~= "" then
        local mult = SUFFIX_POW[suf]
        if not mult then return nil end
        n = n * mult
    end
    return n
end
M.parseAmount, M.short = parseAmount, short

-- Zones -------------------------------------------------------------------
-- folder/part names from Workspace.Map.Training_Collisions; fallback reqs from
-- Training_WarnBbGuis (gui_text.txt:1340-1360). Live text/module values win.
local STAT_NAME = {FS = "Fist Strength", BT = "Body Toughness", PP = "Psychic Power"}
local STAT_KEY = {FS = "FistStrength", BT = "BodyToughness", PP = "PsychicPower"}
local FOLDER = {FS = "FistStrength", BT = "BodyToughness", PP = "PsychicPower"}
local ZONES = {
    {stat = "FS", part = "TrainingArea_2", name = "Rock", index = 2},
    {stat = "FS", part = "TrainingArea_3", name = "Crystal", index = 3},
    {stat = "FS", part = "StarFSTraining1", name = "Blue Sky Orb", index = 4, req = 1e9},
    {stat = "FS", part = "StarFSTraining2", name = "Green Sky Orb", index = 5, req = 1e11},
    {stat = "FS", part = "StarFSTraining3", name = "Red Sky Orb", index = 6, req = 1e13},
    {stat = "BT", part = "Water", name = "Ice Bath", index = 1, req = 1e2},
    {stat = "BT", part = "FirePart", name = "Fire Pit", index = 2, req = 1e4},
    {stat = "BT", part = "IcePart", name = "Iceberg", index = 3, req = 1e5},
    {stat = "BT", part = "TornadoTouchPart", name = "Tornado", index = 4, req = 1e6},
    {stat = "BT", part = "LavaPart", name = "Volcano", index = 5, req = 1e7},
    {stat = "BT", part = "GreenFirePart", name = "Hellfire Pit", index = 6, req = 1e9},
    {stat = "BT", part = "AcidPart", name = "Green Acid Pool", index = 7, req = 1e11},
    {stat = "BT", part = "LavaPart2", name = "Red Acid Pool", index = 8, req = 1e13},
    {stat = "PP", part = "PPTrainingPart1", name = "First Lawn", index = 3, req = 1e6},
    {stat = "PP", part = "PPTrainingPart2", name = "Second Lawn", index = 4, req = 1e9},
    {stat = "PP", part = "PPTrainingPart3", name = "Bridge", index = 5, req = 1e12},
    {stat = "PP", part = "PPTrainingPart4", name = "Waterfall", index = 6, req = 1e15},
    {stat = "PP", part = "TrainingArea_7", name = "Spirit Lantern", index = 7, req = 1e17},
    {stat = "PP", part = "TrainingArea_8", name = "Ying Yang Lawn", index = 8, req = 1e19},
    {stat = "PP", part = "TrainingArea_9", name = "Life Tree", index = 9, req = 1e21},
    {stat = "PP", part = "TrainingArea_10", name = "Mind Moai", index = 10, req = 2.5e23},
    {stat = "PP", part = "TrainingArea_11", name = "Spirit Gate", index = 11, req = 6e25},
    {stat = "PP", part = "TrainingArea_12", name = "Crescent Moon", index = 12, req = 1.5e28},
}
M.zones = ZONES
local dataModule
local function storage()
    if dataModule then return dataModule end
    local mods = RS:FindFirstChild("Modules")
    local mod = mods and mods:FindFirstChild("ClientDataStorage_Module")
    if not mod then return nil end
    local ok, value = pcall(require, mod)
    if ok and type(value) == "table" then dataModule = value end
    return dataModule
end
local function liveEntry(zone)
    local store = storage()
    local list = store and store[zone.stat .. "_Training"]
    local entry = type(list) == "table" and rawget(list, zone.index) or nil
    return type(entry) == "table" and entry or nil
end
local function zonePart(zone)
    local entry = liveEntry(zone)
    local req = entry and type(entry.Req) == "table" and entry.Req or nil
    if req and typeof(req.BeInPart) == "Instance" and req.BeInPart.Parent then return req.BeInPart end
    local map = workspace:FindFirstChild("Map")
    local tc = map and map:FindFirstChild("Training_Collisions")
    local folder = tc and tc:FindFirstChild(FOLDER[zone.stat])
    return folder and folder:FindFirstChild(zone.part) or nil
end
local function zoneReq(zone)
    -- 1) the game's own billboard (already weight-adjusted for BT, 0112:213-228)
    local map = workspace:FindFirstChild("Map")
    local wb = map and map:FindFirstChild("Training_WarnBbGuis")
    local folder = wb and wb:FindFirstChild(FOLDER[zone.stat])
    local holder = folder and folder:FindFirstChild(zone.part)
    local gui = holder and holder:FindFirstChild("WarnBBGui")
    local label = gui and gui:FindFirstChild("TextLabel")
    if label then
        local raw = label:GetAttribute("NumRaw")
        if type(raw) == "number" then return raw end
        local n = parseAmount(label.Text)
        if n then return n end
    end
    -- 2) replicated Req table (0112:1583-1600) or BT damage rule (0112:1573-1581)
    local entry = liveEntry(zone)
    local req = entry and type(entry.Req) == "table" and entry.Req or nil
    local reqValue = req and (req[STAT_KEY[zone.stat]] or req[zone.stat])
    if type(reqValue) == "number" then return reqValue end
    if zone.stat == "BT" and entry and type(entry.Damage) == "number" then return entry.Damage * 2 end
    return zone.req
end
local function statValue(stat)
    local d = RG.ClientPlrData
    local v = type(d) == "table" and d[STAT_KEY[stat]] or nil
    return type(v) == "number" and v or nil
end
local function zoneLabel(zone)
    local req, have = zoneReq(zone), statValue(zone.stat)
    local reqText = req and (short(req) .. "+") or "req loads in-game"
    local mark = ""
    if req and have then mark = have >= req and "  - READY" or "  - locked" end
    return string.format("[%s %s] %s%s", zone.stat, reqText, zone.name, mark)
end
M.zoneLabel, M.zoneReq = zoneLabel, zoneReq

local function teleportPart(part)
    local root = rootPart()
    if not (root and part and part.Parent) then M.lastError = "Teleport target or character missing"; return false end
    local pos = part.Position
    local target = pos + Vector3.new(0, part.CanCollide and (part.Size.Y / 2 + 3) or 0, 0)
    -- Land on real ground inside the zone instead of its centre (big zones sit in terrain).
    local ok, hit = pcall(function()
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = {character()}
        local top = pos + Vector3.new(0, part.Size.Y / 2 + 40, 0)
        return workspace:Raycast(top, Vector3.new(0, -(part.Size.Y + 120), 0), params)
    end)
    if ok and hit and hit.Position then target = hit.Position + Vector3.new(0, 3, 0) end
    local cf = CFrame.new(target)
    root.AssemblyLinearVelocity = Vector3.zero
    root.CFrame = cf
    holdTarget = cf
    M.lastTeleport = part:GetFullName()
    return true
end
local function teleportZone(zone)
    local part = zonePart(zone)
    if not part then M.lastError = zone.name .. " part not streamed"; return false end
    return teleportPart(part)
end
local function bestZone(stat)
    local have, best = statValue(stat), nil
    if not have then return nil end
    for _, zone in ipairs(ZONES) do
        if zone.stat == stat then
            local req = zoneReq(zone)
            if req and have >= req and (not best or req >= (zoneReq(best) or 0)) then best = zone end
        end
    end
    return best
end
M.bestZone = bestZone

-- Tool training -----------------------------------------------------------
local function toolNames()
    return (CFG.AutoPP and CFG.PPHoldTool) and {"Meditate"} or {}
end
local function releaseTool(tool)
    local info = owned[tool]
    owned[tool] = nil
    if not info or not tool.Parent then return end
    local bp = LP:FindFirstChildOfClass("Backpack")
    if bp and tool.Parent == character() then pcall(function() tool.Parent = bp end) end
    if info.script and info.script.Parent then info.script.Enabled = info.enabled end
end
local function releaseAllTools() for tool in pairs(owned) do releaseTool(tool) end end
local function holdTool(name)
    local char = character()
    local bp = LP:FindFirstChildOfClass("Backpack")
    if not char then return false end
    local tool = char:FindFirstChild(name) or (bp and bp:FindFirstChild(name))
    if not (tool and tool:IsA("Tool")) then return false end
    if not owned[tool] then
        -- Disable the tool's own LocalScript: it zeroes WalkSpeed/JumpPower on
        -- Heartbeat (0004:62-77, 0005:139-151) and resets weights on unequip.
        local ls = tool:FindFirstChildOfClass("LocalScript")
        owned[tool] = {script = ls, enabled = ls and ls.Enabled}
        if ls then ls.Enabled = false end
    end
    if tool.Parent ~= char then tool.Parent = char end
    return true
end
local function toolTick()
    local want = toolNames()
    local keep = {}
    if alive() then
        for _, name in ipairs(want) do
            if holdTool(name) then
                local char = character()
                keep[char:FindFirstChild(name)] = true
            end
        end
    end
    for tool in pairs(owned) do if not keep[tool] then releaseTool(tool) end end
    M.holding = {}
    for tool in pairs(owned) do table.insert(M.holding, tool.Name) end
end
local function setMeditating(on)
    if meditating == on then return end
    meditating = on
    RG.Meditating = on
    fire("Meditation_Request", on)
end

-- Free movement (client-only) --------------------------------------------
local function moveTick()
    local hum = humanoid()
    if not (CFG.FreeMove and hum and hum.Health > 0) then return end
    if hum.WalkSpeed < CFG.MoveSpeed then hum.WalkSpeed = CFG.MoveSpeed; wroteMove = true end
    if hum.JumpPower < CFG.MoveJump and not RG.Flying then hum.JumpPower = CFG.MoveJump; wroteMove = true end
end
local function restoreMove()
    if not wroteMove then return end
    wroteMove = false
    local hum = humanoid()
    if not (hum and hum.Health > 0) then return end
    local d = type(RG.ClientPlrData) == "table" and RG.ClientPlrData or {}
    hum.WalkSpeed = d.WalkSpeed or 16
    hum.JumpPower = d.JumpPower or 50
end

-- Anti-AFK (client-only; game rejoins after RejoinLoopTime idle, 0025:5679-5683)
local function antiAfk()
    if not CFG.AntiAFK then return end
    local ok, vu = pcall(function() return game:GetService("VirtualUser") end)
    if ok and vu then pcall(function() vu:CaptureController(); vu:ClickButton2(Vector2.new()) end) end
end

local layer, clearChams
local chams = {}
-- No flight (client-only): onJumpRequest starts flight only when
-- _G.ClientPlrData.Settings.ToggleFlight is true (0025:722). We hold that local flag false
-- and restore the user's own value; no "Setting" remote is sent.
local flightOriginal = nil
local function flightTick()
    local d = RG.ClientPlrData
    local settings = type(d) == "table" and d.Settings
    if type(settings) ~= "table" then return end
    if CFG.NoFlight then
        if settings.ToggleFlight ~= false then
            if flightOriginal == nil then flightOriginal = settings.ToggleFlight end
            settings.ToggleFlight = false
        end
    elseif flightOriginal ~= nil then
        settings.ToggleFlight = flightOriginal
        flightOriginal = nil
    end
end
M.flightTick = flightTick
-- Flight speed: the game sets FlyBodyVel.Velocity = look * Storage.FlySpeed on RenderStepped
-- (0025:655-700). Stepped runs after RenderStepped and before physics, so rescaling here wins.
local function flySpeedTick()
    if not CFG.CustomFly then return end
    local root = rootPart()
    local bv = root and root:FindFirstChild("FlyBodyVel")
    if not (bv and bv:IsA("BodyVelocity")) then return end
    local v = bv.Velocity
    if v.Magnitude > 1e-3 then bv.Velocity = v.Unit * CFG.FlySpeed end
end
M.flySpeedTick = flySpeedTick

local function stopTraining()
    releaseAllTools()
    setMeditating(false)
end
local function panic()
    for key, value in pairs(DEFAULTS) do if type(value) == "boolean" then CFG[key] = false end end
    holdTarget = nil; clearChams(); pcall(flightTick)
    stopTraining(); restoreMove(); saveConfig()
end
M.panic = panic

function M.destroy()
    if M.closed then return end
    M.closed = true; M.ready = false
    if Shell then Shell.W.flush() end
    for _, c in ipairs(conns) do c:Disconnect() end
    stopTraining(); restoreMove()
    pcall(function()
        local d = RG.ClientPlrData
        if flightOriginal ~= nil and type(d) == "table" and type(d.Settings) == "table" then d.Settings.ToggleFlight = flightOriginal end
        flightOriginal = nil
    end)
    clearChams()
    if layer then layer:Destroy(); layer = nil end
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end

-- Player list -------------------------------------------------------------
-- Own stats: _G.ClientPlrData (0026:910 Total Power = FS+BT+MS+JF+PP).
-- Others: exact stats go to admins only (AdminESP_Stats, 0026:3924-3960). The only
-- public power signal is the game's XRay index on the character (0025:5112-5117):
-- SPTS_CP.Value - sqrt(SPTS_MK.Value) / 24; higher is stronger.
local SELF_KEYS = {{"FistStrength", "FS"}, {"BodyToughness", "BT"}, {"PsychicPower", "PP"},
    {"MovementSpeed", "MS"}, {"JumpForce", "JF"}}
local MAX_ROWS = 20
local playerRows = {}
local function powerIndex(player)
    local char = player.Character
    local cp = char and char:FindFirstChild("SPTS_CP")
    local mk = char and char:FindFirstChild("SPTS_MK")
    if not (cp and mk and type(cp.Value) == "number" and type(mk.Value) == "number" and mk.Value >= 0) then return nil end
    return cp.Value - math.sqrt(mk.Value) / 24
end
local function selfLine(which)
    local d = RG.ClientPlrData
    if type(d) ~= "table" then return "Stats not loaded yet" end
    local function n(key) return type(d[key]) == "number" and d[key] or 0 end
    if which == 1 then
        return string.format("FS %s | BT %s | PP %s", short(n("FistStrength")), short(n("BodyToughness")), short(n("PsychicPower")))
    elseif which == 2 then
        local total = 0
        for _, k in ipairs(SELF_KEYS) do total += n(k[1]) end
        return string.format("MS %s | JF %s | Total Power %s", short(n("MovementSpeed")), short(n("JumpForce")), short(total))
    end
    local idx = powerIndex(LP)
    return string.format("Tokens %s | Rank %s | Hero/Villain kills %d/%d | Rep %s%s", short(n("Token")), tostring(d.Rank or "?"),
        n("HeroKilled"), n("VillainKilled"), tostring(LP:GetAttribute("Reputation") or 0),
        idx and string.format(" | Power index %.2f", idx) or "")
end
local function refreshPlayers()
    local mine = powerIndex(LP)
    local myRoot = rootPart()
    local list = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP then table.insert(list, {player = p, idx = powerIndex(p)}) end
    end
    table.sort(list, function(a, b)
        if a.idx and b.idx then return a.idx > b.idx end
        if a.idx or b.idx then return a.idx ~= nil end
        return a.player.Name < b.player.Name
    end)
    for i = 1, MAX_ROWS do
        local row = list[i]
        if not row then playerRows[i] = "" else
            local p, char = row.player, row.player.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            local root = char and char:FindFirstChild("HumanoidRootPart")
            local ls = p:FindFirstChild("leaderstats")
            local status = ls and ls:FindFirstChild("Status")
            local power = "power hidden"
            if row.idx then
                power = string.format("power %.2f", row.idx)
                if mine then power ..= string.format(" (%+.2f vs you)", row.idx - mine) end
            end
            local dist = (root and myRoot) and string.format(" | %d st", math.floor((root.Position - myRoot.Position).Magnitude)) or ""
            playerRows[i] = string.format("%d. %s | %s | %s | Rep %s%s%s", i, p.DisplayName ~= p.Name and (p.DisplayName .. " (@" .. p.Name .. ")") or p.Name,
                power, status and tostring(status.Value) or "?", tostring(p:GetAttribute("Reputation") or 0),
                hum and string.format(" | HP %d/%d", math.floor(hum.Health), math.floor(hum.MaxHealth)) or "", dist)
        end
    end
    M.playerRows = playerRows
end
M.refreshPlayers, M.selfLine = refreshPlayers, selfLine

-- Chams (client-only): owned Highlights/Billboards under a CoreGui folder, never under
-- the character; the game's X-Ray loop destroys character "Highlight" children (0025:5120-5126).
local RED, WHITE = Color3.fromRGB(255, 40, 40), Color3.fromRGB(255, 255, 255)
clearChams = function()
    for player, e in pairs(chams) do e.hl:Destroy(); e.bb:Destroy(); chams[player] = nil end
end
local function updateChams()
    if not (CFG.Chams and layer) then clearChams(); return end
    local myRoot = rootPart()
    local seen = {}
    for _, p in ipairs(Players:GetPlayers()) do
        local char = p ~= LP and p.Character
        local anchorPart = char and (char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart"))
        if anchorPart then
            seen[p] = true
            local e = chams[p]
            if not e then
                local hl = Instance.new("Highlight")
                hl.Name = "SPTS_Cham"; hl.FillColor = RED; hl.OutlineColor = WHITE
                hl.OutlineTransparency = 0; hl.Parent = layer
                local bb = Instance.new("BillboardGui")
                bb.Name = "SPTS_Name"; bb.Size = UDim2.fromOffset(220, 34)
                bb.StudsOffsetWorldSpace = Vector3.new(0, 2.5, 0); bb.Parent = layer
                local label = Instance.new("TextLabel")
                label.Size = UDim2.fromScale(1, 1); label.BackgroundTransparency = 1
                label.Font = Enum.Font.GothamBold; label.TextSize = 13; label.TextColor3 = WHITE
                label.TextStrokeColor3 = RED; label.TextStrokeTransparency = 0.2; label.Parent = bb
                e = {hl = hl, bb = bb, label = label}; chams[p] = e
            end
            e.hl.Adornee = char; e.hl.FillTransparency = CFG.ChamFill
            e.hl.DepthMode = CFG.ThroughWalls and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
            e.bb.Adornee = anchorPart; e.bb.AlwaysOnTop = CFG.ThroughWalls; e.bb.Enabled = CFG.ChamNames
            local idx = powerIndex(p)
            local root = char:FindFirstChild("HumanoidRootPart")
            local dist = (root and myRoot) and string.format(" [%dm]", math.floor((root.Position - myRoot.Position).Magnitude)) or ""
            local text = p.DisplayName .. dist .. (idx and string.format("\npower %.2f", idx) or "")
            if e.label.Text ~= text then e.label.Text = text end
        end
    end
    for p, e in pairs(chams) do
        if not seen[p] then e.hl:Destroy(); e.bb:Destroy(); chams[p] = nil end
    end
end
M.updateChams = updateChams

-- Gain meter: per-second deltas of the real stats, averaged over ~5 s.
local GAIN_KEYS = {MS = "MovementSpeed", JF = "JumpForce", PP = "PsychicPower"}
local gainLast, gainRate, gainAge = {}, {MS = 0, JF = 0, PP = 0}, 0
local function sampleGains()
    local d = RG.ClientPlrData
    if type(d) ~= "table" then return end
    for stat, key in pairs(GAIN_KEYS) do
        local v = d[key]
        if type(v) == "number" then
            local prev = gainLast[stat]
            if prev and v >= prev then gainRate[stat] = gainRate[stat] * 0.8 + (v - prev) * 0.2 end
            gainLast[stat] = v
        end
    end
end
M.gainRate = gainRate
local phaseIdx, phaseAge = 1, 0
local function activeStats()
    local on = {MS = CFG.AutoMS, JF = CFG.AutoJF, PP = CFG.AutoPP}
    if not CFG.Rotate then return on end
    local order = {}
    for _, stat in ipairs({"MS", "JF", "PP"}) do if on[stat] then table.insert(order, stat) end end
    if #order <= 1 then return on end
    phaseIdx = ((phaseIdx - 1) % #order) + 1
    local cur = order[phaseIdx]
    M.phase = cur
    return {MS = cur == "MS", JF = cur == "JF", PP = cur == "PP"}
end
M.activeStats = activeStats

local function tick(dt)
    remoteAge += dt; toolAge += dt; labelAge += dt; gainAge += dt; phaseAge += dt
    if gainAge >= 1 then gainAge = 0; sampleGains() end
    if CFG.Rotate and phaseAge >= CFG.PhaseSeconds then phaseAge = 0; phaseIdx += 1 end
    local on = activeStats()
    if remoteAge >= CFG.RemoteInterval then
        remoteAge = 0
        if alive() then
            for _ = 1, CFG.RequestBurst do
                if on.MS then fire("Add_MS_Request") end
                if on.JF then fire("Add_JF_Request") end
            end
        end
    end
    if toolAge >= 0.5 then toolAge = 0; toolTick() end
    -- Meditation is a server-side state: send it only on change (native 0004:155-201);
    -- respawn clears `meditating` so it is re-sent once.
    if on.PP and alive() then setMeditating(true)
    elseif meditating then setMeditating(false) end
end
M.tick = tick

local function boot()
    layer = Instance.new("Folder"); layer.Name = "SPTS_Chams"; layer.Parent = game:GetService("CoreGui")
    Shell = Kit.moduleShell({id = "super-power-training-simulator", title = "Super Power Training Simulator",
        version = BUILD_VERSION, subtitle = "Train every stat in the background", gameId = GAME_ID,
        placeId = PLACE_ID, tabs = {"Training", "Movement", "Teleports", "Players", "Settings"}, cfg = CFG,
        save = saveConfig, live = live, conns = conns, onUnload = M.destroy, keep = {layer},
        onSettings = function() Shell.show("Settings") end})
    local W = Shell.W
    local function toggle(page, label, key, desc, after)
        W.toggle(page, {label = label, key = key, desc = desc, set = function(value)
            CFG[key] = value
            if after then after(value) end
        end})
    end
    local function slider(page, label, key, after)
        local lim = LIMITS[key]
        W.slider(page, {label = label, key = key, min = lim[1], max = lim[2], step = lim[3],
            get = function() return CFG[key] end, set = function(value) CFG[key] = value; if after then after(value) end end})
    end

    local train = Shell.page("Training")
    W.section(train, "Train in the background")
    toggle(train, "Movement Speed", "AutoMS", "Sends Add_MS_Request without moving.")
    toggle(train, "Jump Force", "AutoJF", "Sends Add_JF_Request without jumping.")
    toggle(train, "Psychic Power", "AutoPP", "Sends the meditation request without equipping Meditate. Move and play normally.", function(v)
        if not v then setMeditating(false) end; toolTick()
    end)
    toggle(train, "Also hold Meditate", "PPHoldTool", "Use this only if Psychic Power does not rise from the request alone.", toolTick)
    W.section(train, "Request power")
    slider(train, "Request interval (s)", "RemoteInterval")
    slider(train, "Requests per send", "RequestBurst")
    W.note(train, "Interval 0 sends every frame. Each send fires the chosen number of requests. The server's limit is unknown: if gains stop or you get kicked, lower the burst first.")
    W.section(train, "Combine or rotate")
    toggle(train, "Rotate stats", "Rotate", "Train one stat at a time in turns. Use this if the gain meter shows a stat stalls while the others run.")
    slider(train, "Seconds per stat", "PhaseSeconds")
    W.statusRow(train, function()
        local g = gainRate
        return string.format("Gains/s: MS %s | JF %s | PP %s%s", short(g.MS), short(g.JF), short(g.PP),
            (CFG.Rotate and M.phase) and (" | now: " .. M.phase) or "")
    end)
    W.statusRow(train, function()
        local f = M.fired
        return string.format("Sent: MS %d  JF %d  PP %d%s", f.Add_MS_Request or 0, f.Add_JF_Request or 0,
            f.Meditation_Request or 0, M.lastError and (" | " .. M.lastError) or "")
    end)

    local move = Shell.page("Movement")
    W.section(move, "Move freely")
    toggle(move, "Ignore movement locks", "FreeMove", "Keeps walk speed and jump power up while Meditate or weights would slow you.", function(v)
        if not v then restoreMove() end
    end)
    toggle(move, "Disable flight", "NoFlight", "Jump never starts flight. If you are flying, press jump once to land.", flightTick)
    toggle(move, "Custom flight speed", "CustomFly", "Use the slider below instead of the game's flight speed.")
    slider(move, "Flight speed (studs/s)", "FlySpeed")
    slider(move, "Minimum walk speed", "MoveSpeed")
    slider(move, "Minimum jump power", "MoveJump")

    local tp = Shell.page("Teleports")
    local buttons = {}
    W.section(tp, "Best zone for your stats")
    for _, stat in ipairs({"FS", "BT", "PP"}) do
        W.button(tp, "Best " .. STAT_NAME[stat] .. " zone", "Highest zone your current stat unlocks.", function()
            local zone = bestZone(stat)
            if zone then teleportZone(zone) else M.lastError = "No unlocked " .. stat .. " zone yet" end
        end, true)
    end
    toggle(tp, "Stay in zone", "HoldZone", "Pulls you back if you drift out of the last teleport spot (sky orbs).")
    W.statusRow(tp, function()
        local parts = {}
        for _, stat in ipairs({"FS", "BT", "PP"}) do table.insert(parts, stat .. " " .. short(statValue(stat))) end
        return table.concat(parts, " | ") .. (M.lastError and (" | " .. M.lastError) or "")
    end)
    for _, stat in ipairs({"FS", "BT", "PP"}) do
        W.section(tp, STAT_NAME[stat] .. " zones")
        for _, zone in ipairs(ZONES) do
            if zone.stat == stat then
                buttons[zone] = W.button(tp, zoneLabel(zone), nil, function() teleportZone(zone) end, true)
            end
        end
    end
    local pl = Shell.page("Players")
    W.section(pl, "You")
    for i = 1, 3 do W.statusRow(pl, function() return selfLine(i) end) end
    W.section(pl, "Server (strongest first)")
    W.note(pl, "The game sends other players' exact stats to admins only. Power is the game's own strength index (the one its X-Ray mode uses): higher is stronger, and the vs-you number shows who beats you.")
    W.section(pl, "Chams")
    toggle(pl, "Player chams", "Chams", "Clear red fill with a white outline on every other player.", updateChams)
    toggle(pl, "Names", "ChamNames", "White name, distance and power above each player.", updateChams)
    toggle(pl, "Through walls", "ThroughWalls", "Show chams and names through walls.", updateChams)
    slider(pl, "Fill transparency", "ChamFill", updateChams)
    for i = 1, MAX_ROWS do W.statusRow(pl, function() return playerRows[i] or "" end) end

    local settings = Shell.page("Settings")
    W.section(settings, "Session")
    toggle(settings, "Anti-AFK", "AntiAFK", "Stops the game's idle rejoin while you farm.")
    W.note(settings, "Training toggles that talk to the server start OFF every session. F8 turns everything off. End unloads.")
    W.button(settings, "Panic OFF", "Stop all training, return tools and restore movement.", panic)

    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then panic() elseif input.KeyCode == Enum.KeyCode.End then M.destroy() end
    end)
    connect(LP.Idled, antiAfk)
    connect(LP.CharacterAdded, function()
        for tool in pairs(owned) do owned[tool] = nil end
        meditating = false; holdTarget = nil; wroteMove = false
    end)
    connect(RunService.Stepped, function()
        if M.closed then return end
        moveTick()
        flySpeedTick()
        if CFG.HoldZone and holdTarget then
            local root = rootPart()
            if root and (root.Position - holdTarget.Position).Magnitude > 6 then
                root.AssemblyLinearVelocity = Vector3.zero; root.CFrame = holdTarget
            end
        end
    end)
    local chamAge = 0
    connect(RunService.Heartbeat, function(dt)
        if M.closed then return end
        chamAge += dt
        if chamAge >= 0.25 then chamAge = 0; local okC, errC = pcall(updateChams); if not okC then Log.err("chams: " .. tostring(errC)) end end
        local ok, err = pcall(tick, dt)
        if not ok then M.lastError = "Update failed; see file log"; Log.err(tostring(err)); panic() end
        if labelAge >= 2 then
            pcall(refreshPlayers)
            pcall(flightTick)
            labelAge = 0
            for zone, b in pairs(buttons) do local text = zoneLabel(zone); if b.Text ~= text then b.Text = text end end
        end
    end)
    G[GKEY] = M; M.ready = true
    Shell.ready()
    Log.info("boot " .. BUILD_VERSION .. " freeMove=" .. tostring(CFG.FreeMove) .. " antiAfk=" .. tostring(CFG.AntiAFK)
        .. " training=OFF (rung 6 per session)")
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed: " .. tostring(err)); M.destroy(); return end
return M
