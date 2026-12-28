-- Bad Business Hub v2026-12-27.3 (2026-12-27)
-- Changelog: .3 Recoil reduction slider (view kick and shake).
--   .2 ESP: the body table was rejected whenever its first entry was a dead body.
--   Soft aim on a bindable key. Silent aim with FOV and hit chance.
--   .1 Enemy chams, names, health, distance; soft aim while holding right mouse.
-- Proof: dump 3233893879/2026-12-28T01-46-26Z (PASS) + read-only live probe 2026-12-27.
--   Players have no real Character (Workspace.Proxy). Bodies live in Workspace.Characters and are
--   renamed at random on the client; the only link is the framework's Player/bot -> model table
--   (0439:8-24,362-400), found read-only with getgc (live: 1 table, 21 entries).
--   Health = model.Health (NumberValue) + MaxHealth; model.Root; model.Body.Head / Chest.
--   Teams = game.Teams.<team>.Players.<name>; FFA is never friendly (0465:110-135).
--   Tamper traps: TS 5444 reports any child added to CurrentCamera and compares the framework's
--   functions every 5s, so we never require() it, write its tables or parent to the camera.
--   Silent aim: Item_*"Shoot" passes {direction, id} to Network:Fire and then reuses the same
--   table for the local projectiles (2871:650-700, 0454:338). Drop: velocity.y -= Gravity*dt (0461:335).
--   It hookfunctions Network.Fire (identity unchanged, so the 5444 compare still matches) and only
--   edits shot directions. SERVER SEES a redirected shot direction. Effect needs a live match.
--   Recoil: view kick is Camera.Recoil:Fire(direction, ...) (0438:39-49, 2871:601) and the shake is
--   CameraSpring:Shove (0417:74, 2871:533). Both are hookfunctioned and only scale the vector;
--   Recoil.Update's identity check (0438:54) still passes. Local camera only.
-- Posture: ESP is rung 1-2 (reads, our own instances). Aim is ordinary relative mouse input
--   (mousemoverel). No prints, no remotes of our own.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-12-27.3"
local G, GKEY = getgenv(), "__BAD_BUSINESS_HUB"
local HOST = G.__R3ST_HOST
local GAME_ID, PLACE_ID = 1168263273, 3233893879
if game.GameId ~= GAME_ID and game.PlaceId ~= PLACE_ID then return end
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local TeamService = game:GetService("Teams")
local LP = Players.LocalPlayer
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("bad_business_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end

local DEFAULTS = {Chams = true, Names = true, HealthBars = true, ThroughWalls = true, ChamFill = 0.6,
    Recoil = 0, Silent = false, SilentHead = true, SilentVisible = true, SilentRing = true, SilentFov = 100, SilentChance = 70,
    AimKey = "LeftAlt", Aim = false, AimHead = true, AimVisible = true, AimRing = true, AimFov = 120, AimStrength = 30}
local LIMITS = {ChamFill = {0, 1, 0.05}, AimFov = {20, 500, 10}, AimStrength = {5, 100, 5},
    SilentFov = {20, 500, 10}, SilentChance = {0, 100, 5}, Recoil = {0, 100, 5}}
local CFG = table.clone(DEFAULTS)
local FILE = "bad_business_hub_config.json"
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
    enemies = 0, visible = 0, mapFound = false}
local conns, live = {}, {}
local Shell, layer, ring, silentRing
local function saveConfig()
    local ok, err = pcall(function() writefile(FILE, Http:JSONEncode(CFG)) end)
    if not ok then Log.err("config save failed"); return false, tostring(err) end
    return true
end
local function connect(signal, fn) local c = signal:Connect(fn); table.insert(conns, c); return c end

-- Entity source ---------------------------------------------------------------
local bodies            -- the game's own [Player or bot Folder] = body model table (read only)
local lastScan = -math.huge

local function isBodyMap(t, folder)
    local count = 0
    for key, model in next, t do
        if typeof(key) ~= "Instance" or typeof(model) ~= "Instance" or not model:IsA("Model") then return false end
        if not (key:IsA("Player") or key:GetAttribute("IsBot")) then return false end
        if model.Parent == folder then count += 1 end
    end
    return count > 0
end

local function bodyMap()
    local folder = workspace:FindFirstChild("Characters")
    if not folder then return nil end
    if bodies then
        -- cheap check: one entry still standing in Characters
        for _, model in next, bodies do
            if typeof(model) == "Instance" and model.Parent == folder then return bodies end
        end
    end
    if os.clock() - lastScan < 5 or type(getgc) ~= "function" or #folder:GetChildren() == 0 then return bodies end
    lastScan = os.clock()
    for _, t in ipairs(getgc(true)) do
        -- next() and rawget only: a game table's metamethods never run
        if type(t) == "table" then
            local key, model = next(t)
            -- the first entry may be a dead body: isBodyMap decides whether any stands in Characters
            if typeof(key) == "Instance" and typeof(model) == "Instance" and model:IsA("Model")
                and isBodyMap(t, folder) then
                bodies = t
                Log.info("body table found")
                break
            end
        end
    end
    return bodies
end

local function teamOf(name)
    for _, team in ipairs(TeamService:GetChildren()) do
        local members = team:FindFirstChild("Players")
        if members and members:FindFirstChild(name) then return team.Name end
    end
    return nil
end

-- Returns a list of {key, model, root, hp, max} for every living enemy.
local function enemies()
    local out, map = {}, bodyMap()
    M.mapFound = map ~= nil
    local folder = workspace:FindFirstChild("Characters")
    if not (map and folder) then return out end
    local mine = teamOf(LP.Name)
    for key, model in next, map do
        if key ~= LP and typeof(model) == "Instance" and model.Parent == folder then
            local health, root = model:FindFirstChild("Health"), model:FindFirstChild("Root")
            local theirs = teamOf(key.Name)
            local friendly = mine ~= nil and mine ~= "FFA" and theirs == mine
            if health and root and health.Value > 0 and not friendly then
                local max = health:FindFirstChild("MaxHealth")
                table.insert(out, {key = key, model = model, root = root, hp = health.Value,
                    max = max and max.Value or health.Value})
            end
        end
    end
    return out
end
M.listEnemies = enemies

local function partOf(model, name)
    local body = model:FindFirstChild("Body")
    return body and body:FindFirstChild(name)
end

-- Visuals ----------------------------------------------------------------------
local RED, WHITE = Color3.fromRGB(255, 40, 40), Color3.fromRGB(255, 255, 255)
local esp = {}       -- model -> entry

local function newEntry()
    local hl = Instance.new("Highlight")
    hl.FillColor = RED; hl.OutlineColor = WHITE; hl.OutlineTransparency = 0
    hl.Parent = layer
    local bb = Instance.new("BillboardGui")
    bb.Size = UDim2.fromOffset(160, 30); bb.StudsOffsetWorldSpace = Vector3.new(0, 3.5, 0)
    bb.Parent = layer
    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, 0, 0, 18); label.BackgroundTransparency = 1
    label.Font = Enum.Font.GothamBold; label.TextSize = 13; label.TextColor3 = WHITE
    label.TextStrokeColor3 = Color3.new(0, 0, 0); label.TextStrokeTransparency = 0.3; label.Parent = bb
    local barBack = Instance.new("Frame")
    barBack.Position = UDim2.new(0.25, 0, 0, 20); barBack.Size = UDim2.new(0.5, 0, 0, 5)
    barBack.BackgroundColor3 = Color3.new(0, 0, 0); barBack.BorderSizePixel = 0; barBack.Parent = bb
    local bar = Instance.new("Frame")
    bar.Size = UDim2.fromScale(1, 1); bar.BorderSizePixel = 0; bar.Parent = barBack
    return {hl = hl, bb = bb, label = label, barBack = barBack, bar = bar}
end
local function dropEntry(model)
    local e = esp[model]
    if not e then return end
    e.hl:Destroy(); e.bb:Destroy()
    esp[model] = nil
end
local function clearEsp() for model in pairs(esp) do dropEntry(model) end end

local function updateEsp()
    local wanted = CFG.Chams or CFG.Names or CFG.HealthBars
    if not (wanted and layer) then clearEsp(); M.enemies = 0; return end
    local cam, seen = workspace.CurrentCamera, {}
    local list = enemies()
    for _, enemy in ipairs(list) do
        local model = enemy.model
        local e = esp[model] or newEntry(); esp[model] = e; seen[model] = true
        e.hl.Adornee = model; e.hl.Enabled = CFG.Chams
        e.hl.FillTransparency = CFG.ChamFill
        e.hl.DepthMode = CFG.ThroughWalls and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
        e.bb.Adornee = enemy.root; e.bb.AlwaysOnTop = CFG.ThroughWalls
        e.bb.Enabled = CFG.Names or CFG.HealthBars
        local dist = cam and math.floor((enemy.root.Position - cam.CFrame.Position).Magnitude * 0.28 + 0.5) or 0
        local text = CFG.Names and string.format("%s [%dm]", enemy.key.Name, dist) or ""
        if e.label.Text ~= text then e.label.Text = text end
        local frac = enemy.max > 0 and math.clamp(enemy.hp / enemy.max, 0, 1) or 1
        e.barBack.Visible = CFG.HealthBars
        e.bar.Size = UDim2.fromScale(frac, 1)
        e.bar.BackgroundColor3 = Color3.fromRGB(255 * (1 - frac), 255 * frac, 40)
    end
    for model in pairs(esp) do if not seen[model] then dropEntry(model) end end
    M.enemies = #list
end
M.updateEsp = updateEsp

-- Soft aim ----------------------------------------------------------------------
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include

local function canSee(from, to)
    local geometry = workspace:FindFirstChild("Geometry")
    if not geometry then return false end
    rayParams.FilterDescendantsInstances = {geometry}
    return workspace:Raycast(from, to - from, rayParams) == nil
end

-- Closest enemy aim part to the crosshair inside the FOV ring.
local function pick(cam)
    local centre, best, bestDist = cam.ViewportSize / 2, nil, CFG.AimFov
    for _, enemy in ipairs(enemies()) do
        local part = partOf(enemy.model, CFG.AimHead and "Head" or "Chest")
        if part then
            local at, onScreen = cam:WorldToViewportPoint(part.Position)
            local delta = Vector2.new(at.X, at.Y) - centre
            if onScreen and delta.Magnitude < bestDist
                and (not CFG.AimVisible or canSee(cam.CFrame.Position, part.Position)) then
                best, bestDist = delta, delta.Magnitude
            end
        end
    end
    return best
end

-- Silent aim ---------------------------------------------------------------------
local motion = setmetatable({}, {__mode = "k"})   -- root -> {pos, t, vel}
local ballistics = setmetatable({}, {__mode = "k"}) -- item -> {speed, gravity}, read after a shot
local projectiles                                 -- the game's Projectiles module (read only)
local fireFunction
local lastHookScan = -math.huge
M.shots, M.redirected, M.hooked = 0, 0, false

local function sampleMotion()
    local now = os.clock()
    for _, enemy in ipairs(enemies()) do
        local root, pos = enemy.root, enemy.root.Position
        local m = motion[root]
        if not m then
            motion[root] = {pos = pos, t = now, vel = Vector3.zero}
        elseif pos ~= m.pos then
            local vel = (pos - m.pos) / math.max(now - m.t, 1 / 240)
            m.vel = vel.Magnitude < 100 and vel or Vector3.zero
            m.pos, m.t = pos, now
        elseif now - m.t > 0.25 then
            m.vel = Vector3.zero
        end
    end
end

local function silentPoint(cam, origin)
    local centre, best, bestDist = cam.ViewportSize / 2, nil, CFG.SilentFov
    for _, enemy in ipairs(enemies()) do
        local part = partOf(enemy.model, CFG.SilentHead and "Head" or "Chest")
        if part then
            local at, onScreen = cam:WorldToViewportPoint(part.Position)
            local dist = (Vector2.new(at.X, at.Y) - centre).Magnitude
            if onScreen and dist < bestDist and (not CFG.SilentVisible or canSee(origin, part.Position)) then
                best, bestDist = {enemy = enemy, part = part}, dist
            end
        end
    end
    return best
end

local function learn(item, id)
    local ok, record = pcall(projectiles.GetProjectileFromID, projectiles, id)
    if ok and type(record) == "table" and typeof(rawget(record, "InitVelocity")) == "Vector3" then
        ballistics[item] = {speed = record.InitVelocity.Magnitude, gravity = rawget(record, "Gravity") or 0}
    end
end

-- Runs inside the game's Network:Fire, before the packet is sent. Edits `shots` in place.
local function onFire(event, action, item, origin, shots)
    if M.closed or action ~= "Shoot" or type(event) ~= "string" or event:sub(1, 5) ~= "Item_" then return end
    if typeof(origin) ~= "Vector3" or type(shots) ~= "table" or type(shots[1]) ~= "table" then return end
    local first = shots[1]
    if typeof(first[1]) ~= "Vector3" then return end
    if projectiles and first[2] then task.defer(learn, item, first[2]) end
    M.shots += 1
    if not CFG.Silent or math.random() * 100 >= CFG.SilentChance then return end
    local cam = workspace.CurrentCamera
    local target = cam and silentPoint(cam, origin)
    if not target then return end
    local point = target.part.Position
    local known = typeof(item) == "Instance" and ballistics[item]
    if known and known.speed > 0 then
        local m = motion[target.enemy.root]
        local t = (point - origin).Magnitude / known.speed
        point += (m and m.vel or Vector3.zero) * t + Vector3.new(0, 0.5 * known.gravity * t * t, 0)
    end
    local average = Vector3.zero
    for _, shot in ipairs(shots) do average += shot[1] end
    local rotate = CFrame.lookAt(Vector3.zero, point - origin) * CFrame.lookAt(Vector3.zero, average.Unit):Inverse()
    for _, shot in ipairs(shots) do shot[1] = rotate:VectorToWorldSpace(shot[1]) end
    M.redirected += 1
end
M.onFire = onFire

local function findModules()
    for _, t in ipairs(getgc(true)) do
        if type(t) == "table" then
            local fire = rawget(t, "Fire")
            if not fireFunction and type(fire) == "function" and type(rawget(t, "BindEvent")) == "function"
                and type(rawget(t, "FireUnreliable")) == "function" then
                fireFunction = fire
            end
            if not projectiles and type(rawget(t, "GetProjectileFromID")) == "function"
                and type(rawget(t, "InitProjectile")) == "function" then
                projectiles = t
            end
            if fireFunction and projectiles then return end
        end
    end
end

-- Hooked only once Silent aim is on; one hook per session, the handler is swapped on reload.
local function installHook()
    local state = G.__BB_SILENT
    if not state then
        if os.clock() - lastHookScan < 5 or type(getgc) ~= "function" or type(hookfunction) ~= "function" then return end
        lastHookScan = os.clock()
        findModules()
        if not fireFunction then return end
        state = {target = fireFunction}
        state.original = hookfunction(fireFunction, function(self, event, ...)
            local handler = state.handler
            if handler then
                local ok, err = pcall(handler, event, ...)
                if not ok then state.error = tostring(err) end
            end
            return state.original(self, event, ...)
        end)
        G.__BB_SILENT = state
        Log.info("shot hook installed, projectiles=" .. tostring(projectiles ~= nil))
    elseif not projectiles and os.clock() - lastHookScan >= 5 then
        lastHookScan = os.clock()
        findModules()
    end
    state.handler = onFire
    M.hooked = true
end
M.installHook = installHook

local function removeHook()
    local state = G.__BB_SILENT
    if not state then return end
    state.handler = nil
    if type(restorefunction) == "function" and pcall(restorefunction, state.target) then G.__BB_SILENT = nil end
    M.hooked = false
end

-- Recoil --------------------------------------------------------------------------
local lastRecoilScan = -math.huge
M.recoilHooked = false

-- One hook per session per function; the reload-safe handle is `state.keep` (share of kick kept).
local function hookVector(name, owner, fn)
    local state = {target = fn, owner = owner, keep = 1}
    state.original = hookfunction(fn, function(self, vector, ...)
        if self == state.owner and typeof(vector) ~= "nil" then vector = vector * state.keep end
        return state.original(self, vector, ...)
    end)
    G[name] = state
end

local function installRecoil()
    local keep = 1 - CFG.Recoil / 100
    if not (G.__BB_KICK and G.__BB_SHAKE) then
        if CFG.Recoil <= 0 or os.clock() - lastRecoilScan < 5 then return end
        if type(getgc) ~= "function" or type(hookfunction) ~= "function" then return end
        lastRecoilScan = os.clock()
        for _, t in ipairs(getgc(true)) do
            if type(t) == "table" then
                local recoil, spring = rawget(t, "Recoil"), rawget(t, "CameraSpring")
                if not G.__BB_KICK and type(recoil) == "table" and type(rawget(recoil, "Fire")) == "function"
                    and type(rawget(recoil, "Update")) == "function" then
                    hookVector("__BB_KICK", recoil, rawget(recoil, "Fire"))
                    Log.info("view kick hook installed")
                end
                if not G.__BB_SHAKE and type(spring) == "table" and type(spring.Shove) == "function" then
                    hookVector("__BB_SHAKE", spring, spring.Shove)
                    Log.info("camera shake hook installed")
                end
            end
        end
    end
    if G.__BB_KICK then G.__BB_KICK.keep = keep end
    if G.__BB_SHAKE then G.__BB_SHAKE.keep = keep end
    M.recoilHooked = G.__BB_KICK ~= nil
end
M.installRecoil = installRecoil

local function removeRecoil()
    for _, name in ipairs({"__BB_KICK", "__BB_SHAKE"}) do
        local state = G[name]
        if state then
            state.keep = 1
            if type(restorefunction) == "function" and pcall(restorefunction, state.target) then G[name] = nil end
        end
    end
end

local function aimStep(dt)
    if silentRing then
        silentRing.Visible = CFG.Silent and CFG.SilentRing
        silentRing.Size = UDim2.fromOffset(CFG.SilentFov * 2, CFG.SilentFov * 2)
    end
    if ring then
        ring.Visible = CFG.Aim and CFG.AimRing
        ring.Size = UDim2.fromOffset(CFG.AimFov * 2, CFG.AimFov * 2)
    end
    -- only while the game has the mouse locked (in a match, not a menu) and the aim key is held
    if not (CFG.Aim and type(mousemoverel) == "function") then return end
    if UIS.MouseBehavior ~= Enum.MouseBehavior.LockCenter or UIS:GetFocusedTextBox() then return end
    local found, key = pcall(function() return Enum.KeyCode[CFG.AimKey] end)
    if not (found and UIS:IsKeyDown(key)) then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local delta = pick(cam)
    if not delta then return end
    local alpha = 1 - math.exp(-dt * CFG.AimStrength * 0.3)
    mousemoverel(delta.X * alpha, delta.Y * alpha)
end

local function panic()
    CFG.Chams, CFG.Names, CFG.HealthBars, CFG.Aim, CFG.Silent = false, false, false, false, false
    CFG.Recoil = 0; if G.__BB_KICK or G.__BB_SHAKE then pcall(installRecoil) end
    clearEsp(); if ring then ring.Visible = false end; if silentRing then silentRing.Visible = false end
    saveConfig()
end
M.panic = panic

function M.destroy()
    if M.closed then return end
    M.closed = true; M.ready = false
    if Shell then Shell.W.flush() end
    for _, c in ipairs(conns) do c:Disconnect() end
    removeHook()
    removeRecoil()
    clearEsp()
    if layer then layer:Destroy(); layer = nil end
    ring, silentRing, bodies = nil, nil, nil
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end

local function boot()
    layer = Instance.new("Folder"); layer.Name = "BB_Esp"; layer.Parent = game:GetService("CoreGui")
    local screen = Instance.new("ScreenGui"); screen.Name = "BB_Ring"; screen.IgnoreGuiInset = true
    screen.ResetOnSpawn = false; screen.Parent = layer
    local function circle(color)
        local frame = Instance.new("Frame")
        frame.AnchorPoint = Vector2.new(0.5, 0.5); frame.Position = UDim2.fromScale(0.5, 0.5)
        frame.BackgroundTransparency = 1; frame.Visible = false; frame.Parent = screen
        local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(1, 0); corner.Parent = frame
        local stroke = Instance.new("UIStroke"); stroke.Color = color; stroke.Transparency = 0.5; stroke.Parent = frame
        return frame
    end
    ring, silentRing = circle(WHITE), circle(RED)

    Shell = Kit.moduleShell({id = "bad-business", title = "Bad Business", version = BUILD_VERSION,
        subtitle = "Enemy chams, soft aim and silent aim", gameId = GAME_ID, placeId = PLACE_ID,
        tabs = {"Visuals", "Combat", "Settings"}, cfg = CFG, save = saveConfig, live = live, conns = conns,
        onUnload = M.destroy, keep = {layer}, onSettings = function() Shell.show("Settings") end})
    local W = Shell.W
    local function toggle(page, label, key, desc)
        W.toggle(page, {label = label, key = key, desc = desc, set = function(value) CFG[key] = value end})
    end
    local function slider(page, label, key)
        local lim = LIMITS[key]
        W.slider(page, {label = label, key = key, min = lim[1], max = lim[2], step = lim[3],
            get = function() return CFG[key] end, set = function(value) CFG[key] = value end})
    end

    local vis = Shell.page("Visuals")
    W.section(vis, "Enemies")
    toggle(vis, "Enemy chams", "Chams", "Red fill and white outline. Teammates are skipped.")
    toggle(vis, "Names", "Names", "Name and distance above each enemy.")
    toggle(vis, "Health bars", "HealthBars", "Bar under the name.")
    toggle(vis, "Through walls", "ThroughWalls", "Show enemies through walls.")
    slider(vis, "Fill transparency", "ChamFill")
    W.statusRow(vis, function()
        if not M.mapFound then return "Waiting for players to spawn" end
        return string.format("Enemies alive: %d", M.enemies)
    end)

    local combat = Shell.page("Combat")
    W.section(combat, "Soft aim")
    toggle(combat, "Soft aim", "Aim", "Hold the aim key: your view eases toward the closest enemy inside the white circle.")
    W.keybind(combat, {label = "Aim key",
        get = function() local ok, key = pcall(function() return Enum.KeyCode[CFG.AimKey] end); return ok and key or nil end,
        set = function(key) CFG.AimKey = key and key.Name or "None"; saveConfig() end})
    toggle(combat, "Aim at head", "AimHead", "Off aims at the chest.")
    toggle(combat, "Visible only", "AimVisible", "Skip enemies behind walls.")
    toggle(combat, "Show circle", "AimRing", "Draw the aim area.")
    slider(combat, "Circle size (px)", "AimFov")
    slider(combat, "Strength", "AimStrength")
    W.note(combat, "Moves your mouse like you would. High strength looks inhuman to other players.")
    W.section(combat, "Recoil")
    slider(combat, "Recoil reduction (%)", "Recoil")
    W.statusRow(combat, function()
        if CFG.Recoil <= 0 then return "Recoil reduction off" end
        return M.recoilHooked and string.format("Kick reduced by %d%%", CFG.Recoil) or "Recoil: waiting for the game"
    end)
    W.section(combat, "Silent aim")
    toggle(combat, "Silent aim", "Silent", "Shots at an enemy inside the red circle are bent onto them. Your view does not move.")
    slider(combat, "Hit chance (%)", "SilentChance")
    slider(combat, "Silent circle (px)", "SilentFov")
    toggle(combat, "Shoot at head", "SilentHead", "Off shoots the chest.")
    toggle(combat, "Only visible targets", "SilentVisible", "Skip enemies behind walls.")
    toggle(combat, "Show red circle", "SilentRing", "Draw the silent aim area.")
    W.note(combat, "The server sees the new direction. Players can report it. The first shot of each weapon has no lead.")
    W.statusRow(combat, function()
        if not CFG.Silent then return "Silent aim off" end
        if not M.hooked then return "Silent aim: waiting for the game" end
        return string.format("Shots: %d | bent: %d", M.shots, M.redirected)
    end)

    local settings = Shell.page("Settings")
    W.section(settings, "Session")
    W.note(settings, "F8 turns everything off. End unloads.")
    W.button(settings, "Panic OFF", "Turn visuals, both aims and recoil reduction off.", panic)

    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then panic() elseif input.KeyCode == Enum.KeyCode.End then M.destroy() end
    end)
    local age = 0
    connect(RunService.RenderStepped, function(dt)
        if M.closed then return end
        local ok, err = pcall(aimStep, dt)
        if not ok and M.lastError ~= "aim" then M.lastError = "aim"; Log.err("aim: " .. tostring(err)) end
        age += dt
        if CFG.Silent then pcall(sampleMotion) end
        if age >= 0.05 then
            age = 0
            local okRecoil, errRecoil = pcall(installRecoil)
            if not okRecoil and M.lastError ~= "recoil" then M.lastError = "recoil"; Log.err("recoil: " .. tostring(errRecoil)) end
            if CFG.Silent then
                local okHook, errHook = pcall(installHook)
                if not okHook and M.lastError ~= "hook" then M.lastError = "hook"; Log.err("hook: " .. tostring(errHook)) end
            end
            local okEsp, errEsp = pcall(updateEsp)
            if not okEsp and M.lastError ~= "esp" then M.lastError = "esp"; Log.err("esp: " .. tostring(errEsp)) end
        end
    end)
    G[GKEY] = M; M.ready = true
    Shell.ready()
    Log.info("boot " .. BUILD_VERSION .. " chams=" .. tostring(CFG.Chams) .. " aim=" .. tostring(CFG.Aim) .. " silent=" .. tostring(CFG.Silent) .. " recoil=" .. CFG.Recoil)
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed: " .. tostring(err)); M.destroy(); return end
return M
