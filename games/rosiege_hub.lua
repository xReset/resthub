-- RoSiege Hub v2026-12-06.4 (2026-12-06)
-- Changelog: .4 Recoil: pick the Recoil object for the weapon in HudAmmo (0004:502) and lock
--   onto the one whose shot time changes; fixes weapon swaps (old object was kept).
--   ESP every frame, off-screen edge arrows, default fill 0.5.
--   Mute own + teammate footsteps (silent SoundGroup; enemy FogNoise steps untouched).
--   .3 Recoil pull: rescan the Recoil object when it stops updating mid-spray
--   (weapon swap/respawn), no jump on switch, world-axis pull so lean roll no longer drifts.
--   .2 Early detection: footsteps (Combat.FogNoise, 0006:805-833,1333) and shots
--   (Combat.FogShot, 0006:1339) feed markers before a body is drawn; on-screen
--   spotted/heard/shooting alerts with distance and direction.
--   .1 Enemy chams (red fill, white outline, names, distance, health bar) from every
--   enemy source: fog-drawn bodies, real characters and last-known fog positions;
--   recoil reduction slider (human-like downward pull, no game table writes).
-- Proof: dump 125149437999491/2026-12-06T21-54-41Z (PASS):
--   Enemies are client-drawn fog clones: 0006:76-118,309-330 (random-named Folder in workspace,
--   CollectionService tag "Animated3P", BodyIndex.tag(model, userId)); 0055 BodyIndex.ownerOf.
--   Fog stream: Combat.FogUpdate(uid, CFrame, t) 0006:1176, Combat.FogGone(uid) 0006:1325.
--   Team rule: Player attr TeamId, else model attr TeamId; no own team = everyone (FFA)
--   (0004:1826-1845, 0158:113-121 isMate).
--   Enemy HP is not sent to the client: clone Humanoid is reset to MaxHealth (0006:1236) and
--   HitMark carries no target (0016:95). The bar shows the local Humanoid only.
--   Recoil: camera offset from Recoil:Angles (0160:42-55) applied at RenderStep Camera+1
--   (0004:3119-3566); Counter() honours the player pulling down (0004:3130-3140).
--   Tamper reporter (0004:136-226) checks frozen Recoil/fire tables, so we never write them.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-12-06.4"
local G, GKEY = getgenv(), "__ROSIEGE"
local HOST = G.__R3ST_HOST
local GAME_ID, PLACE_ID = 10775229467, 125149437999491
if game.GameId ~= GAME_ID and game.PlaceId ~= PLACE_ID then return end
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local CS = game:GetService("CollectionService")
local LP = Players.LocalPlayer
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("rosiege_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end

local DEFAULTS = {Chams = true, ChamNames = true, HealthBars = true, ThroughWalls = true,
    ChamFill = 0.5, LastSeen = true, LastSeenSeconds = 4, Recoil = 0, Alerts = true, AlertSound = true, Arrows = true, MuteFriendlySteps = false}
local LIMITS = {ChamFill = {0, 1, 0.05}, LastSeenSeconds = {1, 15, 1}, Recoil = {0, 100, 5}}
local CFG = table.clone(DEFAULTS)
local FILE = "rosiege_hub_config.json"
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

local M = {build = BUILD_VERSION, cfg = CFG, ready = false, closed = false, lastError = nil,
    counts = {fog = 0, char = 0, ghost = 0}, recoilFound = false}
local conns, live = {}, {}
local Shell, layer
local function saveConfig()
    local ok, err = pcall(function() writefile(FILE, Http:JSONEncode(CFG)) end)
    if not ok then Log.err("config save failed"); return false, tostring(err) end
    return true
end
local function connect(signal, fn) local c = signal:Connect(fn); table.insert(conns, c); return c end

-- Enemy sources ---------------------------------------------------------------
-- BodyIndex keeps model -> userId; the executor may or may not share the game's module cache,
-- so a fog-position match is the fallback owner lookup.
local BodyIndex
pcall(function() BodyIndex = require(RS:WaitForChild("Combat", 5):WaitForChild("BodyIndex", 5)) end)
local tracks = {}   -- uid -> {pos = Vector3, t = os.clock(), how = "seen"|"heard"|"shooting"}
local function ownerOf(model)
    local p = Players:GetPlayerFromCharacter(model)
    if p then return p, p.UserId end
    if BodyIndex and BodyIndex.idOf then
        local ok, id = pcall(BodyIndex.idOf, model)
        if ok and type(id) == "number" then return (id > 0 and Players:GetPlayerByUserId(id)) or nil, id end
    end
    local root = model:FindFirstChild("HumanoidRootPart")
    if not root then return nil, nil end
    local best, bestD = nil, 8
    for uid, tr in pairs(tracks) do
        local d = (tr.pos - root.Position).Magnitude
        if d < bestD then best, bestD = uid, d end
    end
    return best and best > 0 and Players:GetPlayerByUserId(best) or nil, best
end
local function isEnemy(player, model)
    local mine = LP:GetAttribute("TeamId")
    if mine == nil then return true end -- FFA / no team: game's isMate returns false
    local theirs = (player and player:GetAttribute("TeamId")) or (model and model:GetAttribute("TeamId"))
    return theirs ~= mine
end
M.isEnemy = isEnemy

-- Visuals ------------------------------------------------------------------------
local RED, WHITE = Color3.fromRGB(255, 40, 40), Color3.fromRGB(255, 255, 255)
local esp = {}       -- key -> entry
local alertGui, alertLabel, alertSound
local function newEntry()
    local hl = Instance.new("Highlight")
    hl.Name = "RS_Cham"; hl.FillColor = RED; hl.OutlineColor = WHITE; hl.OutlineTransparency = 0
    hl.Parent = layer
    local bb = Instance.new("BillboardGui")
    bb.Name = "RS_Tag"; bb.Size = UDim2.fromOffset(160, 40); bb.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
    bb.Parent = layer
    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, 0, 0, 30); label.BackgroundTransparency = 1
    label.Font = Enum.Font.GothamBold; label.TextSize = 13; label.TextColor3 = WHITE
    label.TextStrokeColor3 = Color3.new(0, 0, 0); label.TextStrokeTransparency = 0.3; label.Parent = bb
    local barBack = Instance.new("Frame")
    barBack.Position = UDim2.new(0.2, 0, 0, 32); barBack.Size = UDim2.new(0.6, 0, 0, 5)
    barBack.BackgroundColor3 = Color3.new(0, 0, 0); barBack.BorderSizePixel = 0; barBack.Parent = bb
    local bar = Instance.new("Frame")
    bar.Size = UDim2.fromScale(1, 1); bar.BorderSizePixel = 0; bar.Parent = barBack
    return {hl = hl, bb = bb, label = label, barBack = barBack, bar = bar}
end
local function dropEntry(key)
    local e = esp[key]
    if not e then return end
    e.hl:Destroy(); e.bb:Destroy(); if e.att then e.att:Destroy() end; if e.arrow then e.arrow:Destroy() end
    esp[key] = nil
end
local function clearEsp() for key in pairs(esp) do dropEntry(key) end end

local function myPos()
    local cam = workspace.CurrentCamera
    return cam and cam.CFrame.Position
end
local HOW_TEXT = {seen = "last seen", heard = "heard", shooting = "shooting"}
local function show(key, model, anchor, name, hum, ghostAge, how)
    local e = esp[key] or newEntry(); esp[key] = e
    e.hl.Adornee = model; e.hl.Enabled = model ~= nil
    e.hl.FillTransparency = CFG.ChamFill
    e.hl.DepthMode = CFG.ThroughWalls and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
    e.bb.Adornee = anchor; e.bb.AlwaysOnTop = CFG.ThroughWalls
    e.bb.Enabled = CFG.ChamNames or CFG.HealthBars
    local me = myPos()
    local pos = anchor:IsA("Attachment") and anchor.WorldPosition or anchor.Position
    local dist = me and string.format(" [%dm]", math.floor((pos - me).Magnitude * 0.28 + 0.5)) or ""
    local text = CFG.ChamNames and (name .. dist .. (ghostAge and string.format("\n%s %.1fs ago", HOW_TEXT[how] or "last seen", ghostAge) or "")) or ""
    if e.label.Text ~= text then e.label.Text = text end
    local frac = (hum and hum.MaxHealth > 0) and math.clamp(hum.Health / hum.MaxHealth, 0, 1) or 1
    e.barBack.Visible = CFG.HealthBars and not ghostAge
    e.bar.Size = UDim2.fromScale(frac, 1)
    e.bar.BackgroundColor3 = Color3.fromRGB(255 * (1 - frac), 255 * frac, 40)
    -- off-screen arrow at the screen edge, pointing toward the enemy
    local cam = workspace.CurrentCamera
    local onScreen = false
    if cam then local _; _, onScreen = cam:WorldToViewportPoint(pos) end
    local want = CFG.Arrows and cam ~= nil and not onScreen and alertGui ~= nil
    if want and not e.arrow then
        local a = Instance.new("TextLabel")
        a.Size = UDim2.fromOffset(120, 34); a.AnchorPoint = Vector2.new(0.5, 0.5)
        a.BackgroundTransparency = 1; a.Font = Enum.Font.GothamBold; a.TextSize = 14
        a.TextColor3 = RED; a.TextStrokeColor3 = WHITE; a.TextStrokeTransparency = 0.3
        a.Parent = alertGui; e.arrow = a
    end
    if e.arrow then
        e.arrow.Visible = want
        if want then
            local vp = cam.ViewportSize
            local rel = cam.CFrame:PointToObjectSpace(pos)
            local dir = Vector2.new(rel.X, -rel.Y)
            if rel.Z > 0 and math.abs(rel.X) < 1 then dir = Vector2.new(0, 1) end -- straight behind: bottom
            if dir.Magnitude < 1e-3 then dir = Vector2.new(0, 1) end
            dir = dir.Unit
            local half = vp / 2 - Vector2.new(70, 50)
            local kx = dir.X ~= 0 and math.abs(half.X / dir.X) or math.huge
            local ky = dir.Y ~= 0 and math.abs(half.Y / dir.Y) or math.huge
            local at = vp / 2 + dir * math.min(kx, ky)
            e.arrow.Position = UDim2.fromOffset(at.X, at.Y)
            local glyph = math.abs(dir.X) > math.abs(dir.Y) and (dir.X > 0 and ">>" or "<<") or (dir.Y > 0 and "vv" or "^^")
            local t = glyph .. " " .. name .. dist
            if e.arrow.Text ~= t then e.arrow.Text = t end
        end
    end
end

local function updateEsp()
    if not (CFG.Chams and layer) then clearEsp(); return end
    local seen, seenUid = {}, {}
    local counts = {fog = 0, char = 0, ghost = 0}
    local function consider(model, kind)
        if seen[model] or model == LP.Character or not model:IsDescendantOf(workspace) then return end
        local hum = model:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health <= 0 then return end
        local anchor = model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart")
        if not anchor then return end
        local player, uid = ownerOf(model)
        if player == LP then return end
        if not isEnemy(player, model) then return end
        seen[model] = true
        if uid then seenUid[uid] = true end
        counts[kind] += 1
        show(model, model, anchor, player and player.DisplayName or "Enemy", hum)
    end
    -- 1. fog-drawn bodies (the only enemy bodies most of the time)
    for _, model in ipairs(CS:GetTagged("Animated3P")) do
        if model:IsA("Model") then consider(model, "fog") end
    end
    -- 2. real characters, if the server ever replicates them
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character and not seenUid[p.UserId] then consider(p.Character, "char") end
    end
    -- 3. last-known fog positions for enemies the server stopped streaming
    local now = os.clock()
    for uid, tr in pairs(tracks) do
        local age = now - tr.t
        if age > 30 then tracks[uid] = nil
        elseif CFG.LastSeen and not seenUid[uid] and age <= CFG.LastSeenSeconds then
            local player = uid > 0 and Players:GetPlayerByUserId(uid) or nil
            if player ~= LP and isEnemy(player, nil) then
                local key = "ghost" .. uid
                local e = esp[key]
                if not (e and e.att) then
                    e = e or newEntry(); esp[key] = e
                    e.att = Instance.new("Attachment"); e.att.Name = "RS_Ghost"; e.att.Parent = workspace.Terrain
                end
                e.att.WorldPosition = tr.pos
                show(key, nil, e.att, player and player.DisplayName or "Enemy", nil, age, tr.how)
                seen[key] = true
                counts.ghost += 1
            end
        end
    end
    for key in pairs(esp) do if not seen[key] then dropEntry(key) end end
    M.counts = counts
end
M.updateEsp = updateEsp

-- Alerts ----------------------------------------------------------------------
-- One line per enemy the first time the fog stream reports them (again after 4 s of quiet).
local alertLines, lastHeard = {}, {}
local function direction(pos)
    local cam = workspace.CurrentCamera
    if not cam then return "" end
    local rel = cam.CFrame:PointToObjectSpace(pos)
    local ang = math.deg(math.atan2(rel.X, -rel.Z))
    if math.abs(ang) <= 30 then return "ahead" elseif math.abs(ang) >= 135 then return "behind" end
    return ang > 0 and "right" or "left"
end
local function alertFor(uid, pos, how)
    local now = os.clock()
    local quiet = not lastHeard[uid] or now - lastHeard[uid] > 4
    lastHeard[uid] = now
    if not (quiet and CFG.Alerts and CFG.Chams) then return end
    local player = uid > 0 and Players:GetPlayerByUserId(uid) or nil
    if player == LP or not isEnemy(player, nil) then return end
    local me = myPos()
    local dist = me and math.floor((pos - me).Magnitude * 0.28 + 0.5) or 0
    local verb = how == "seen" and "SPOTTED" or (how == "heard" and "HEARD" or "SHOOTING")
    table.insert(alertLines, 1, {t = now, text = string.format("%s  %s  %dm %s", verb,
        player and player.DisplayName or "Enemy", dist, direction(pos))})
    while #alertLines > 4 do table.remove(alertLines) end
    if CFG.AlertSound and alertSound then alertSound:Play() end
end
local function paintAlerts()
    if not alertLabel then return end
    local now, parts = os.clock(), {}
    for i = #alertLines, 1, -1 do if now - alertLines[i].t > 4 then table.remove(alertLines, i) end end
    for _, a in ipairs(alertLines) do table.insert(parts, a.text) end
    local text = table.concat(parts, "\n")
    if alertLabel.Text ~= text then alertLabel.Text = text end
end
local function track(uid, pos, how)
    if type(uid) ~= "number" or typeof(pos) ~= "Vector3" then return end
    local tr = tracks[uid] or {}; tracks[uid] = tr
    -- a drawn body beats a sound; keep "seen" unless the sound is newer by a margin
    if how == "seen" or not tr.t or os.clock() - tr.t > 0.3 or tr.how ~= "seen" then tr.how = how end
    tr.pos, tr.t = pos, os.clock()
    alertFor(uid, pos, how)
end
M.track = track

-- Recoil reduction ------------------------------------------------------------
-- Read-only: finds the live Recoil object and pulls the camera down by a share of each new
-- kick, the same input a player makes (the game's Counter() treats it as player pull).
-- Every equip/respawn makes a new Recoil object tagged with the weapon (0004:1503-1505); old
-- ones stay in memory until collected. Candidates = objects for the weapon in HudAmmo
-- (0004:502); the live one is the candidate whose `last` (shot time) changes.
local recoilObj, lastUp, lastRight = nil, 0, 0
local cands, candWeapon, candScan = {}, nil, -math.huge
local function currentWeapon()
    local hud = LP:GetAttribute("HudAmmo")
    return type(hud) == "string" and hud:match("^([^:]+):") or nil
end
local function rescan(weapon)
    cands, candWeapon, candScan = {}, weapon, os.clock()
    if type(getgc) ~= "function" or not weapon then return end
    for _, t in ipairs(getgc(true)) do
        if type(t) == "table" and type(rawget(t, "kicks")) == "table" and type(rawget(t, "period")) == "number"
            and type(rawget(t, "cfg")) == "table" and rawget(t, "counter") ~= nil and rawget(t, "weapon") == weapon then
            cands[t] = rawget(t, "last") or false
        end
    end
end
local function adopt(obj, now)
    recoilObj = obj
    -- start from the object's kick before this frame's shot so the first shot is still pulled
    lastUp, lastRight = 0, 0
    if obj and rawget(obj, "last") and #rawget(obj, "kicks") > 1 then
        local ok, up, right = pcall(function() return obj:Angles(now - 1 / 60) end)
        if ok then lastUp, lastRight = up, right end
    end
end
local function recoilStep()
    if CFG.Recoil <= 0 then return end
    local now = os.clock()
    local weapon = currentWeapon()
    if weapon ~= candWeapon or now - candScan > 2 then
        rescan(weapon)
        if recoilObj and cands[recoilObj] == nil then adopt(nil, now) end
    end
    -- a candidate whose shot time moved is the gun firing now
    for t, seen in pairs(cands) do
        local last = rawget(t, "last") or false
        if last ~= seen then
            cands[t] = last
            if last and t ~= recoilObj then adopt(t, now) end
        end
    end
    if not recoilObj then
        -- single candidate: track it before its first shot
        local only, n = nil, 0
        for t in pairs(cands) do only, n = t, n + 1 end
        if n == 1 then adopt(only, now) end
    end
    M.recoilFound = recoilObj ~= nil
    if not recoilObj then return end
    local ok, up, right = pcall(recoilObj.Angles, recoilObj, now)
    if not ok or type(up) ~= "number" or type(right) ~= "number" then return end
    local share = CFG.Recoil / 100
    local dUp, dRight = up - lastUp, right - lastRight
    lastUp, lastRight = up, right
    local cam = workspace.CurrentCamera
    if not cam then return end
    -- Pull in world space about the flat right axis. The game strips its visual offset
    -- (pitch + lean roll) by local multiplication next frame (0004:3100-3103), so a local
    -- pitch here would turn into sideways drift while leaning.
    local pitch = dUp > 0 and -math.rad(dUp * share) or 0
    local yaw = (dRight ~= 0 and math.abs(dRight) < 5) and math.rad(dRight * share) or 0
    if pitch == 0 and yaw == 0 then return end
    local cf = cam.CFrame
    local look = cf.LookVector
    local flatRight = Vector3.new(-look.Z, 0, look.X)
    if flatRight.Magnitude < 1e-3 then return end
    local rot = CFrame.Angles(0, yaw, 0) * CFrame.fromAxisAngle(flatRight.Unit, pitch)
    cam.CFrame = CFrame.new(cf.Position) * rot * cf.Rotation
end

-- Friendly footstep mute: own steps play from PlayerScripts..OwnFootsteps, teammates' from
-- HumanoidRootPart.FootstepEmitter on their real character (0014:245-247,455-480,665-700).
-- Enemy steps arrive by FogNoise into workspace.Terrain (0006:805-833) and are left alone.
-- Moves those Sounds into our silent SoundGroup; the original group is restored on OFF/unload.
local muteGroup
local muted = {}   -- Sound -> original SoundGroup
local function muteSound(snd)
    if snd:IsA("Sound") and snd.SoundGroup ~= muteGroup then
        if muted[snd] == nil then muted[snd] = snd.SoundGroup or false end
        snd.SoundGroup = muteGroup
    end
end
local function restoreSteps()
    for snd, group in pairs(muted) do
        if snd.Parent then pcall(function() snd.SoundGroup = group or nil end) end
        muted[snd] = nil
    end
end
local function stepMuteTick()
    if not (CFG.MuteFriendlySteps and muteGroup) then if next(muted) then restoreSteps() end; return end
    local ps = LP:FindFirstChildOfClass("PlayerScripts")
    local own = ps and ps:FindFirstChild("OwnFootsteps", true)
    if own then for _, d in ipairs(own:GetDescendants()) do muteSound(d) end end
    for _, p in ipairs(Players:GetPlayers()) do
        local char = p.Character
        if char and (p == LP or not isEnemy(p, char)) then
            local root = char:FindFirstChild("HumanoidRootPart")
            local em = root and root:FindFirstChild("FootstepEmitter")
            if em then for _, d in ipairs(em:GetChildren()) do muteSound(d) end end
        end
    end
    for snd in pairs(muted) do if not snd.Parent then muted[snd] = nil end end
end
M.stepMuteTick = stepMuteTick

local function panic()
    CFG.Chams = false; CFG.Recoil = 0; CFG.MuteFriendlySteps = false; restoreSteps()
    clearEsp(); saveConfig()
end
M.panic = panic

function M.destroy()
    if M.closed then return end
    M.closed = true; M.ready = false
    if Shell then Shell.W.flush() end
    for _, c in ipairs(conns) do c:Disconnect() end
    pcall(RunService.UnbindFromRenderStep, RunService, "RS_RecoilPull")
    clearEsp(); restoreSteps()
    if muteGroup then muteGroup:Destroy(); muteGroup = nil end
    if layer then layer:Destroy(); layer = nil end
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end

local function boot()
    layer = Instance.new("Folder"); layer.Name = "RS_Esp"; layer.Parent = game:GetService("CoreGui")
    muteGroup = Instance.new("SoundGroup"); muteGroup.Name = "RS_Mute"; muteGroup.Volume = 0
    muteGroup.Parent = game:GetService("SoundService")
    alertGui = Instance.new("ScreenGui"); alertGui.Name = "RS_Alerts"; alertGui.IgnoreGuiInset = true
    alertGui.Parent = layer
    alertLabel = Instance.new("TextLabel")
    alertLabel.AnchorPoint = Vector2.new(0.5, 0); alertLabel.Position = UDim2.new(0.5, 0, 0, 70)
    alertLabel.Size = UDim2.fromOffset(420, 90); alertLabel.BackgroundTransparency = 1
    alertLabel.Font = Enum.Font.GothamBold; alertLabel.TextSize = 16; alertLabel.TextColor3 = RED
    alertLabel.TextStrokeColor3 = WHITE; alertLabel.TextStrokeTransparency = 0.4
    alertLabel.TextYAlignment = Enum.TextYAlignment.Top; alertLabel.Text = ""; alertLabel.Parent = alertGui
    alertSound = Instance.new("Sound"); alertSound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
    alertSound.Volume = 0.5; alertSound.Parent = alertGui
    Shell = Kit.moduleShell({id = "rosiege", title = "RoSiege", version = BUILD_VERSION,
        subtitle = "Enemy chams and recoil control", gameId = GAME_ID, placeId = PLACE_ID,
        tabs = {"Visuals", "Combat", "Settings"}, cfg = CFG, save = saveConfig, live = live, conns = conns,
        onUnload = M.destroy, keep = {layer}, onSettings = function() Shell.show("Settings") end})
    local W = Shell.W
    local function toggle(page, label, key, desc, after)
        W.toggle(page, {label = label, key = key, desc = desc, set = function(value)
            CFG[key] = value; if after then after(value) end
        end})
    end
    local function slider(page, label, key, after)
        local lim = LIMITS[key]
        W.slider(page, {label = label, key = key, min = lim[1], max = lim[2], step = lim[3],
            get = function() return CFG[key] end, set = function(value) CFG[key] = value; if after then after(value) end end})
    end

    local vis = Shell.page("Visuals")
    W.section(vis, "Enemy chams")
    toggle(vis, "Enemy chams", "Chams", "Red fill and white outline on every enemy. Teammates are skipped.", updateEsp)
    toggle(vis, "Names", "ChamNames", "White name and distance above each enemy.", updateEsp)
    toggle(vis, "Health bars", "HealthBars", "Bar under the name. The server does not send enemy health, so it only drops when the game updates the body.", updateEsp)
    toggle(vis, "Off-screen arrows", "Arrows", "Edge-of-screen arrow with name and distance for enemies behind or beside you.", updateEsp)
    toggle(vis, "Through walls", "ThroughWalls", "Show chams and names through walls.", updateEsp)
    slider(vis, "Fill transparency", "ChamFill", updateEsp)
    W.section(vis, "Last known position")
    toggle(vis, "Show last seen", "LastSeen", "Marker where an enemy was last seen, heard walking or shooting, before or after their body is drawn.", updateEsp)
    slider(vis, "Keep marker (s)", "LastSeenSeconds")
    W.section(vis, "Sound")
    toggle(vis, "Mute my + team footsteps", "MuteFriendlySteps", "Silences your own and your teammates' footsteps so every step you hear is an enemy.", stepMuteTick)
    W.section(vis, "Alerts")
    toggle(vis, "Enemy alerts", "Alerts", "Top-of-screen line the moment an enemy is seen, heard walking or shooting: name, distance and direction.")
    toggle(vis, "Alert sound", "AlertSound", "Short ping with each new alert.")
    W.statusRow(vis, function()
        local c = M.counts
        return string.format("Enemies: %d bodies | %d characters | %d last seen", c.fog, c.char, c.ghost)
    end)

    local combat = Shell.page("Combat")
    W.section(combat, "Recoil")
    slider(combat, "Recoil reduction (%)", "Recoil")
    W.note(combat, "Pulls your view down by this share of each kick, like pulling the mouse. 0 is off. High values may look inhuman to the server.")
    W.statusRow(combat, function()
        if CFG.Recoil <= 0 then return "Recoil reduction off" end
        return M.recoilFound and ("Recoil: tracking " .. tostring(candWeapon)) or "Recoil: waiting for a shot"
    end)

    local settings = Shell.page("Settings")
    W.section(settings, "Session")
    W.note(settings, "F8 turns everything off. End unloads.")
    W.button(settings, "Panic OFF", "Turn chams and recoil reduction off.", panic)

    local okFog = pcall(function()
        local combatFolder = RS:WaitForChild("Combat", 10)
        connect(combatFolder:WaitForChild("FogUpdate", 10).OnClientEvent, function(uid, cf)
            if typeof(cf) == "CFrame" then track(uid, cf.Position, "seen") end
        end)
        -- FogNoise(uid, position, kind, weapon): footsteps of enemies the fog still hides.
        connect(combatFolder:WaitForChild("FogNoise", 10).OnClientEvent, function(uid, pos, kind)
            if kind ~= "crouchDown" and kind ~= "crouchUp" then track(uid, pos, "heard") end
        end)
        -- FogShot(uid, origin, ...): the game draws a tracer for it (GunFx.shot).
        connect(combatFolder:WaitForChild("FogShot", 10).OnClientEvent, function(uid, origin)
            if uid == LP.UserId then return end
            if typeof(origin) == "CFrame" then origin = origin.Position end
            track(uid, origin, "shooting")
        end)
    end)
    if not okFog then Log.info("FogUpdate missing; last-seen markers off") end
    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then panic() elseif input.KeyCode == Enum.KeyCode.End then M.destroy() end
    end)
    RunService:BindToRenderStep("RS_RecoilPull", Enum.RenderPriority.Camera.Value + 2, function()
        if M.closed then return end
        local ok, err = pcall(recoilStep)
        if not ok then M.lastError = "recoil"; Log.err("recoil: " .. tostring(err)) end
    end)
    local age, muteAge = 0, 0
    connect(RunService.Heartbeat, function(dt)
        if M.closed then return end
        age += dt
        if age >= 0 then
            age = 0
            pcall(paintAlerts)
            muteAge += dt
            if muteAge >= 0.2 then muteAge = 0; local okM, errM = pcall(stepMuteTick); if not okM then Log.err("mute: " .. tostring(errM)) end end
            local ok, err = pcall(updateEsp)
            if not ok then Log.err("esp: " .. tostring(err)) end
        end
    end)
    G[GKEY] = M; M.ready = true
    Shell.ready()
    Log.info("boot " .. BUILD_VERSION .. " chams=" .. tostring(CFG.Chams) .. " recoil=" .. CFG.Recoil
        .. " bodyIndex=" .. tostring(BodyIndex ~= nil) .. " fog=" .. tostring(okFog))
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed: " .. tostring(err)); M.destroy(); return end
return M
