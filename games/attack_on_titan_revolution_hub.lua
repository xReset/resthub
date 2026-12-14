-- Attack on Titan Revolution Hub v2026-11-08.3 (2026-11-08)
-- Changelog: .3 Fix ODM input capability failure: no bridge access in gas callback;
-- native reducer receives zero cost, with trusted-worker status updates.
-- .2 Initial deployment: Titan/player/nape ESP, gas, extension, escape QTE input.
-- Escape: 0071:34-52 prompt name; 0061:387-391 native key handler; 0071:150-158 escape report.
-- Rungs 1/2: awareness. Local reducer/property adapters use native-report/rung-6
-- posture: gas and extended contact boot OFF each session. Server may reject them.
-- Proof: Trost dump 14012874501/2026-11-09T04-05-21Z:
-- 0340:178-195 gas; 0342:283-291 native Gas_Supply; 0523:257-270 native contact;
-- Workspace:9042-9130 Titan/Hitboxes/Hit/Nape. No movement/CFrame writes or prints.
-- Infinite blades NOT implemented: 0232:175-241 owns server-oriented durability.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-11-08.3"
local G, GKEY = getgenv(), "__AOTR_HUB"
local HOST = G.__R3ST_HOST
if game.GameId ~= 4658598196 and game.PlaceId ~= 14012874501 then return end
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local LP = Players.LocalPlayer
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("aotr_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end
local DEFAULTS = {Titans = true, Players = false, Napes = true, ThroughWalls = true,
    Range = 1500, MaxMarkers = 30, InfiniteGas = false, Extended = false, AutoEscape = false, NapeScale = 1.5}
local LIMITS = {Range = {100, 5000}, MaxMarkers = {5, 50}, NapeScale = {1, 3}}
local CFG = table.clone(DEFAULTS)
local CONFIG_FILE = "aotr_hub_config.json"
local okConfig, saved = pcall(function() return Http:JSONDecode(readfile(CONFIG_FILE)) end)
if okConfig and type(saved) == "table" then
    for key, default in pairs(DEFAULTS) do
        local value = saved[key]
        if type(value) == type(default) then
            if type(value) == "number" then
                if value == value and math.abs(value) ~= math.huge then CFG[key] = math.clamp(value, LIMITS[key][1], LIMITS[key][2]) end
            else CFG[key] = value end
        end
    end
end
CFG.MaxMarkers = math.floor(CFG.MaxMarkers)
CFG.InfiniteGas = false -- Native periodic Gas_Supply can report the modified state.
CFG.Extended = false -- Native contact can emit Hitboxes/Register; per-session activation.
CFG.AutoEscape = false -- Native QTE success sends Attacks/Slash_Escape; session activation.
local M = {build = BUILD_VERSION, cfg = CFG, ready = false, closed = false}
local Shell, layer, bridge, writer
local conns, live, markers, sizes = {}, {}, {}, {}
local gasActor, gasAttempt, updateAge = nil, nil, 0
local gasStatus = "Gas override OFF"
local loggedGasStatus
local escapeStatus = "Auto escape OFF"
local heldKey, escapePrompt, promptSeenAt, pressedPrompt
local KEY_CODES = {W = 0x57, A = 0x41, S = 0x53, D = 0x44}
local function releaseKey()
    local key = heldKey; heldKey = nil
    if key and type(keyrelease) == "function" then pcall(keyrelease, key) end
end
local function escapeTick()
    if not CFG.AutoEscape then
        releaseKey(); escapePrompt = nil; pressedPrompt = nil; escapeStatus = "Auto escape OFF"; return
    end
    if type(keypress) ~= "function" or type(keyrelease) ~= "function" or type(isrbxactive) ~= "function" then
        escapeStatus = "Keyboard input / focus API unavailable"; return
    end
    local focused, active = pcall(isrbxactive)
    if not focused or not active or UIS:GetFocusedTextBox() then
        releaseKey(); escapeStatus = "Auto escape paused: focus / text input"; return
    end
    local playerGui = LP:FindFirstChild("PlayerGui")
    local interface = playerGui and playerGui:FindFirstChild("Interface")
    local buttons = interface and interface:FindFirstChild("Buttons")
    local prompt, code
    if interface and interface.Enabled and buttons and buttons.Visible then
        for _, child in ipairs(buttons:GetChildren()) do
            if child:IsA("CanvasGroup") and child.Visible and child.GroupTransparency < 0.5 and KEY_CODES[child.Name] then
                local main = child:FindFirstChild("Main")
                local key = main and main:FindFirstChild("Key")
                if key and key.Visible then prompt = child; code = KEY_CODES[child.Name]; break end
            end
        end
    end
    if not prompt then escapePrompt = nil; pressedPrompt = nil; escapeStatus = "Waiting for visible W/A/S/D escape prompt"; return end
    if escapePrompt ~= prompt then escapePrompt = prompt; promptSeenAt = os.clock(); pressedPrompt = nil; return end
    if pressedPrompt == prompt or heldKey or os.clock() - promptSeenAt < 0.1 then return end
    if UIS:IsKeyDown(Enum.KeyCode[prompt.Name]) then escapeStatus = "Waiting: requested key already held"; return end
    pressedPrompt = prompt; heldKey = code
    local ok = pcall(keypress, code)
    if not ok then releaseKey(); escapeStatus = "Escape key press failed"; return end
    escapeStatus = "Pressed native escape key " .. prompt.Name
    task.delay(0.03, function() if heldKey == code then releaseKey() end end)
end

-- Runs only in the current character's Actor, never in the main require cache.
local GAS_WORKER = [==[
local bridge, actor = ...
task.synchronize()
local G, KEY = getgenv(), "__AOTR_GAS_WORKER"
if G[KEY] and G[KEY].destroy then pcall(G[KEY].destroy) end
local W = {closed = false, enabled = false, used = false}
local module, original, wrapper
local owned = {}
local function release()
    W.enabled = false; W.used = false
    if module and module.Reduced_Gas == wrapper then module.Reduced_Gas = original end
    for stats, row in pairs(owned) do
        if stats.ODM_Gas == row.applied then stats.ODM_Gas = row.before end
    end
    owned = {}; module = nil; original = nil; wrapper = nil
end
function W.destroy()
    if W.closed then return end
    W.closed = true; release()
    if G[KEY] == W then G[KEY] = nil end
end
G[KEY] = W
local function apply()
    local client = actor:FindFirstChild("Client")
    local host = client and client:FindFirstChild("Host")
    local modules = host and host:FindFirstChild("Modules")
    local core = modules and modules:FindFirstChild("Core")
    local object = core and core:FindFirstChild("ODMG")
    if not object then return "Waiting for cloned Actor ODMG" end
    local ok, value = pcall(require, object)
    if W.closed or not bridge.Parent or not bridge:GetAttribute("Gas") then return "Gas override OFF" end
    if not ok or type(value) ~= "table" or type(value.Reduced_Gas) ~= "function" then return "Actor reducer unavailable" end
    module = value; original = value.Reduced_Gas
    local reducer = original
    wrapper = function(hostState, cost, effectsRequested)
        -- Called from native Input/Runtime at game identity: ONLY Lua state here.
        -- Accessing the CoreGui bridge here aborts hook/boost with capability Plugin.
        if W.closed or not W.enabled then return reducer(hostState, cost, effectsRequested) end
        local stats = hostState and hostState.Loadout and hostState.Loadout.Stats
        local maximum = stats and stats.Maximum_ODM_Gas
        if not stats or type(stats.ODM_Gas) ~= "number" or type(maximum) ~= "number"
            or maximum ~= maximum or maximum <= 0 or maximum == math.huge then
            return reducer(hostState, cost, effectsRequested)
        end
        local row = owned[stats]
        if not row then row = {before = stats.ODM_Gas}; owned[stats] = row end
        stats.ODM_Gas = maximum; row.applied = maximum
        W.used = true
        -- Preserve native HUD/effects and its synchronous success return. Only cost changes.
        return reducer(hostState, 0, effectsRequested)
    end
    value.Reduced_Gas = wrapper; W.enabled = true
    return "Actor reducer armed; use ODM gear to verify"
end
local ok = pcall(function()
    while not W.closed and bridge.Parent and actor.Parent do
        if bridge:GetAttribute("Gas") then
            if not module then bridge:SetAttribute("GasStatus", apply()) end
            if module and module.Reduced_Gas ~= wrapper then
                release(); bridge:SetAttribute("GasStatus", "Reducer ownership changed; toggle OFF/ON")
                break
            end
            if W.used then bridge:SetAttribute("GasStatus", "Gas held at local maximum; native reducer active; server effect unverified") end
        else
            release(); bridge:SetAttribute("GasStatus", "Gas override OFF")
        end
        task.wait(0.1)
    end
end)
W.destroy()
if not ok and bridge.Parent then bridge:SetAttribute("GasStatus", "Actor adapter failed; gas restored") end
]==]
local function saveNow()
    local ok, err = pcall(function() writefile(CONFIG_FILE, Http:JSONEncode(CFG)) end)
    if not ok then Log.err("config save failed"); return false, tostring(err) end
    return true
end
writer = Kit.configWriter({write = saveNow, delay = 0.5})
local function connect(signal, callback)
    local c = signal:Connect(callback); table.insert(conns, c); return c
end
local function napeOf(model)
    local boxes = model:FindFirstChild("Hitboxes")
    local hit = boxes and boxes:FindFirstChild("Hit")
    local nape = hit and hit:FindFirstChild("Nape")
    return nape and nape:IsA("BasePart") and nape or nil
end
local function living(model)
    local hum = model:FindFirstChildOfClass("Humanoid")
    return hum and hum.Health > 0 and hum or nil
end
local function restoreSizes()
    for part, row in pairs(sizes) do
        if part.Parent and part.Size == row.applied then part.Size = row.before end
        sizes[part] = nil
    end
end
local function clearMarkers()
    for key, row in pairs(markers) do
        row.gui:Destroy(); if row.glow then row.glow:Destroy() end; markers[key] = nil
    end
    M.visible = 0
end
local function extend(titans)
    local keep = {}
    if CFG.Extended and titans then
        for _, titan in ipairs(titans:GetChildren()) do
            local nape = titan:IsA("Model") and living(titan) and napeOf(titan)
            if nape then
                keep[nape] = true
                local row = sizes[nape]
                if not row then row = {before = nape.Size}; sizes[nape] = row end
                if not row.applied or nape.Size == row.applied then
                    row.applied = row.before * CFG.NapeScale; nape.Size = row.applied
                end -- Another writer changed it: relinquish writes until OFF/rebind.
            end
        end
    end
    for part, row in pairs(sizes) do
        if not keep[part] then
            if part.Parent and part.Size == row.applied then part.Size = row.before end
            sizes[part] = nil
        end
    end
end
local function gasTick()
    local character = LP.Character
    local actor = character and character:FindFirstChild("Actor")
    if gasActor ~= actor then
        if bridge then bridge:SetAttribute("Gas", false); bridge:Destroy() end
        bridge = nil; gasActor = actor; gasAttempt = nil
    end
    if not CFG.InfiniteGas then
        if bridge then bridge:SetAttribute("Gas", false) end
        gasAttempt = nil; gasStatus = "Gas override OFF"; return
    end
    if not actor or not actor:IsA("Actor") then gasStatus = "Waiting for character Actor"; return end
    if type(run_on_actor) ~= "function" then gasStatus = "Executor run_on_actor unavailable"; return end
    if not bridge then
        bridge = Instance.new("Folder"); bridge.Name = "GasBridge"; bridge.Parent = layer
    end
    bridge:SetAttribute("Gas", true)
    if gasAttempt ~= actor then
        gasAttempt = actor
        local ok = pcall(run_on_actor, actor, GAS_WORKER, bridge, actor)
        if not ok then gasStatus = "Actor dispatch failed; toggle OFF/ON to retry"; return end
    end
    gasStatus = bridge:GetAttribute("GasStatus") or "Waiting for Actor adapter acknowledgement"
end
local function paint(titans)
    local camera = workspace.CurrentCamera
    local char = LP.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local origin = root and root.Position or camera and camera.CFrame.Position
    if not origin then clearMarkers(); return end
    local rows = {}
    local function add(key, model, part, text, color, glow)
        if not part then return end
        local distance = (part.Position - origin).Magnitude
        if distance <= CFG.Range then table.insert(rows, {key = key, model = model, part = part,
            text = text, color = color, glow = glow, distance = distance}) end
    end
    if titans and (CFG.Titans or CFG.Napes) then
        for _, titan in ipairs(titans:GetChildren()) do
            local hum = titan:IsA("Model") and living(titan)
            if hum then
                local nape = napeOf(titan)
                if CFG.Titans then add(titan, titan, titan.PrimaryPart or nape,
                    string.format("Titan | HP %.0f", hum.Health), Color3.fromRGB(255, 105, 100), true) end
                if CFG.Napes and nape then add(nape, titan, nape, "NAPE", Color3.fromRGB(255, 196, 80), false) end
            end
        end
    end
    if CFG.Players then
        for _, player in ipairs(Players:GetPlayers()) do
            local model = player.Character
            local hum = model and model.Parent and living(model)
            if player ~= LP and hum then add(model, model, model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart,
                string.format("%s | HP %.0f", player.DisplayName, hum.Health), Color3.fromRGB(110, 190, 255), true) end
        end
    end
    table.sort(rows, function(a, b) return a.distance < b.distance end)
    local keep, highlights = {}, 0
    for i = 1, math.min(#rows, CFG.MaxMarkers) do
        local row = rows[i]; keep[row.key] = true
        local entry = markers[row.key]
        if not entry then
            local gui = Instance.new("BillboardGui"); gui.Name = "AotrMarker"
            gui.Size = UDim2.fromOffset(250, 42); gui.StudsOffsetWorldSpace = Vector3.new(0, 2, 0); gui.Parent = layer
            local label = Instance.new("TextLabel"); label.Size = UDim2.fromScale(1, 1)
            label.BackgroundTransparency = 1; label.TextStrokeTransparency = 0.2
            label.Font = Enum.Font.BuilderSans; label.TextSize = 13; label.Parent = gui
            entry = {gui = gui, label = label}; markers[row.key] = entry
        end
        entry.gui.Adornee = row.part; entry.gui.AlwaysOnTop = CFG.ThroughWalls; entry.gui.MaxDistance = CFG.Range
        entry.label.TextColor3 = row.color; entry.label.Text = row.text .. string.format("\n%.0f studs", row.distance)
        if row.glow and highlights < 25 then
            highlights += 1
            if not entry.glow then entry.glow = Instance.new("Highlight"); entry.glow.Parent = layer end
            entry.glow.Adornee = row.model; entry.glow.FillTransparency = 0.85
            entry.glow.FillColor = row.color; entry.glow.OutlineColor = row.color
            entry.glow.DepthMode = CFG.ThroughWalls and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
        elseif entry.glow then entry.glow:Destroy(); entry.glow = nil end
    end
    for key, row in pairs(markers) do
        if not keep[key] then row.gui:Destroy(); if row.glow then row.glow:Destroy() end; markers[key] = nil end
    end
    M.visible = math.min(#rows, CFG.MaxMarkers)
end
local function panic()
    CFG.Titans = false; CFG.Players = false; CFG.Napes = false; CFG.InfiniteGas = false; CFG.Extended = false; CFG.AutoEscape = false
    writer.save() -- Worker applies OFF; signal callbacks never write Instances.
end
function M.destroy()
    if M.closed then return end
    if Shell then Shell.W.flush() end
    writer.flush(); writer.close()
    M.closed = true; M.ready = false
    for _, c in ipairs(conns) do c:Disconnect() end
    if bridge then bridge:SetAttribute("Gas", false); bridge:Destroy(); bridge = nil end
    releaseKey(); restoreSizes(); clearMarkers()
    if layer then layer:Destroy() end
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end
local function update()
    local titans = workspace:FindFirstChild("Titans")
    gasTick()
    if gasStatus ~= loggedGasStatus then loggedGasStatus = gasStatus; Log.info("gas: " .. gasStatus) end
    escapeTick(); extend(titans); paint(titans)
end
local function boot()
    layer = Instance.new("Folder"); layer.Name = "AotrAwareness"; layer.Parent = game:GetService("CoreGui")
    Shell = Kit.moduleShell({id = "attack-on-titan-revolution", title = "Attack on Titan Revolution", version = BUILD_VERSION,
        subtitle = "Trost: weakpoints, awareness and client gear adapters", gameId = 4658598196, placeId = 14012874501,
        tabs = {"Awareness", "Gear", "Settings"}, keep = {layer}, live = live, conns = conns, cfg = CFG,
        save = function() return writer.save(true) end, onUnload = M.destroy,
        onSettings = function() Shell.show("Settings") end})
    local W = Shell.W
    local function toggle(page, label, key, desc)
        W.toggle(page, {label = label, key = key, desc = desc, set = function(value) CFG[key] = value end})
    end
    local awareness = Shell.page("Awareness")
    W.section(awareness, "Choose the next target")
    toggle(awareness, "Titan ESP", "Titans", "Living streamed Titan models; replicated Humanoid HP, not server-private nape HP.")
    toggle(awareness, "Nape markers", "Napes", "Exact Hitboxes/Hit/Nape weakpoints, not guessed head positions.")
    toggle(awareness, "Player ESP", "Players", "Other living players: name, replicated health and distance.")
    W.statusRow(awareness, function() return tostring(M.visible or 0) .. " markers | streamed client data only" end)
    local gear = Shell.page("Gear")
    W.section(gear, "Escape Titan grabs")
    toggle(gear, "Auto escape (W/A/S/D)", "AutoEscape", "Presses the visible native QTE key once per prompt. Roblox must be focused; pauses for text input. Session OFF because success reports Slash_Escape.")
    W.statusRow(gear, function() return escapeStatus end)
    W.section(gear, "Client gear adapters — experimental")
    toggle(gear, "Infinite gas (client override)", "InfiniteGas", "Maintains local gas at native consumption. Boots OFF: native Gas_Supply can report it. Server effect unverified.")
    W.statusRow(gear, function() return gasStatus end)
    toggle(gear, "Extended nape contact", "Extended", "Enlarges only local Titan napes. Normal attacks still gate/report contacts; accepted extra-range damage is unverified. Session OFF.")
    W.slider(gear, {label = "Nape size multiplier", key = "NapeScale", min = 1, max = 3, step = 0.1,
        get = function() return CFG.NapeScale end, set = function(value) CFG.NapeScale = value end})
    W.note(gear, "Infinite blades is not implemented. Durability and reloads use server-side state; repairing local visuals is not a proven no-refill bypass. No automatic refill or speculative remote calls.")
    local settings = Shell.page("Settings")
    W.section(settings, "Awareness limits")
    toggle(settings, "Through walls", "ThroughWalls", "Applies to both labels and outlines.")
    for _, spec in ipairs({{"Range", "ESP range", 100, 5000, 100}, {"MaxMarkers", "Marker budget", 5, 50, 1}}) do
        local key = spec[1]
        W.slider(settings, {label = spec[2], key = key, min = spec[3], max = spec[4], step = spec[5],
            get = function() return CFG[key] end, set = function(value) CFG[key] = value end})
    end
    W.note(settings, "F8: panic OFF. End: unload. Hiding this page leaves enabled features running. Only awareness resumes; gear adapters require session activation.")
    W.button(settings, "Panic OFF", "Disarm all features and restore owned sizes/gas.", panic)
    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then panic()
        elseif input.KeyCode == Enum.KeyCode.End then task.spawn(M.destroy) end
    end)
    -- Signal callbacks only schedule trusted-thread work; no Instance writes here.
    connect(RunService.Heartbeat, function(dt)
        updateAge += dt
        if M.closed or updateAge < 0.1 then return end
        updateAge = 0
        task.spawn(function()
            if M.closed then return end
            local ok, err = pcall(update)
            if not ok then Log.err("update failed: " .. tostring(err)); M.destroy() end
        end)
    end)
    G[GKEY] = M; M.ready = true; Shell.ready()
    update()
    Log.info("boot " .. BUILD_VERSION .. " resumed titans=" .. tostring(CFG.Titans) .. " players=" .. tostring(CFG.Players)
        .. " napes=" .. tostring(CFG.Napes) .. " gas=OFF extension=OFF autoEscape=OFF (native-report session controls)")
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed: " .. tostring(err)); M.destroy(); return end
return M
