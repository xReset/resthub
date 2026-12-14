-- SERESGENUS Hub v2026-11-05.1 (2026-11-05)
-- Changelog: .1 Chest/resource/drop awareness and native autosprint.
-- Rungs 1/2: reads + owned BillboardGui/Highlight instances only.
-- Autosprint uses the existing Sprint.Pressed handler (native remote downstream).
-- Autosprint boots OFF each session; no direct remotes, speed writes or hooks.
-- Proof: dump 78942134381053/2026-11-05T05-45-28Z:
-- 0251:22-49 chest PieceIds; 0142:419-443 Mineable/LootItem/Broken;
-- 0092:356-398 CollectedBy; 0938:96-148 normal sprint input/locks.
-- No chest contents/empty claims; server-private inventory is not captured.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-11-05.1"
local G, GKEY = getgenv(), "__SERESGENUS"
local HOST = G.__R3ST_HOST
if game.GameId ~= 10768824785 and game.PlaceId ~= 78942134381053 then return end
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local CS = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local LP = Players.LocalPlayer
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("seresgenus_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end
local DEFAULTS = {Chests = true, Storage = false, Ender = true, Ores = false,
    Plants = false, Drops = false, Creatures = false, ThroughWalls = true,
    Range = 1200, MaxMarkers = 60, TextSize = 13, AutoSprint = false}
local CFG = table.clone(DEFAULTS)
local FILE = "seresgenus_hub_config.json"
local LIMITS = {Range = {50, 3000}, MaxMarkers = {10, 120}, TextSize = {11, 20}}
local function valid(key, value)
    if type(value) ~= type(DEFAULTS[key]) then return nil end
    if type(value) == "number" then
        if value ~= value or math.abs(value) == math.huge then return nil end
        return math.floor(math.clamp(value, LIMITS[key][1], LIMITS[key][2]) + 0.5)
    end
    return value
end
local okConfig, data = pcall(function() return Http:JSONDecode(readfile(FILE)) end)
if okConfig and type(data) == "table" then
    for key in pairs(DEFAULTS) do local value = valid(key, data[key]); if value ~= nil then CFG[key] = value end end
end
CFG.AutoSprint = false -- Native input fires RunningStateRequest; per-session activation only.
local M = {build = BUILD_VERSION, cfg = CFG, ready = false, closed = false}
local conns, live, markers = {}, {}, {}
local Shell, layer
local ownedSprint, sprintAttempt, scanBusy, scanAge, paintAge = nil, nil, false, 2, 0
local candidates = {}
local sprintStatus = "Autosprint OFF"
local CHESTS = {WoodChest = "Wood chest", ElderwoodChest = "Elderwood chest",
    RareChest = "Rare chest", EnderChest = "Ender chest"}
local COLORS = {chest = Color3.fromRGB(255, 199, 90), ender = Color3.fromRGB(179, 132, 255),
    ore = Color3.fromRGB(100, 204, 255), plant = Color3.fromRGB(130, 222, 150),
    drop = Color3.fromRGB(238, 238, 238), creature = Color3.fromRGB(255, 147, 140)}
local function saveConfig()
    local ok, err = pcall(function() writefile(FILE, Http:JSONEncode(CFG)) end)
    if not ok then Log.err("config save failed"); return false, tostring(err) end
    return true
end
local function connect(signal, fn) local c = signal:Connect(fn); table.insert(conns, c); return c end
local function position(object)
    if object:IsA("BasePart") then return object.Position end
    if object:IsA("Model") then return object:GetPivot().Position end
    return nil
end
local function anchor(object)
    if object:IsA("BasePart") then return object end
    if object:IsA("Model") then return object.PrimaryPart or object:FindFirstChildWhichIsA("BasePart", true) end
    return nil
end
local function sprintAction(character)
    if not character or not character:FindFirstChild("SprintController") then return nil end
    local inputs = RS:FindFirstChild("Inputs")
    local context = inputs and inputs:FindFirstChild("GameplayContext")
    return context and context:FindFirstChild("Sprint")
end
local function press(action)
    if type(firesignal) ~= "function" or not action then return false end
    local ok = pcall(function() firesignal(action.Pressed) end)
    return ok
end
local function releaseSprint()
    local old = ownedSprint; ownedSprint = nil; sprintAttempt = nil
    if old and LP.Character == old.character and LP:GetAttribute("Running") == true then press(old.action) end
end
local function sprintTick()
    local char = LP.Character
    if ownedSprint and (ownedSprint.character ~= char or LP:GetAttribute("Running") ~= true) then ownedSprint = nil end
    if not CFG.AutoSprint then sprintStatus = "Autosprint OFF"; return end
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local pg = LP:FindFirstChild("PlayerGui")
    local focused = true
    if type(isrbxactive) == "function" then local ok, value = pcall(isrbxactive); focused = ok and value == true end
    local menu = pg and (pg:GetAttribute("MenuFocus") == true or pg:GetAttribute("InventoryOpen") == true
        or pg:GetAttribute("ChestOpen") == true or pg:GetAttribute("CraftingBenchOpen") == true
        or pg:GetAttribute("DialogueOpen") == true)
    if not focused or UIS:GetFocusedTextBox() or menu then releaseSprint(); sprintStatus = "Paused: menu / focus"; return end
    if not hum or hum.Health <= 0 or not root or root.Anchored or hum.PlatformStand
        or char:GetAttribute("Climbing") == true then releaseSprint(); sprintStatus = "Waiting: character / movement lock"; return end
    local status = char:FindFirstChild("status")
    local states = status and status:FindFirstChild("states")
    if not states or states:FindFirstChild("NoSprint") then releaseSprint(); sprintStatus = "Paused: native NoSprint"; return end
    if hum.MoveDirection.Magnitude <= 0.05 then sprintAttempt = nil; sprintStatus = "Ready: move to sprint"; return end
    if LP:GetAttribute("Running") == true then sprintStatus = "Native sprint active"; return end
    local action = sprintAction(char)
    if not action or type(firesignal) ~= "function" then sprintStatus = "Native sprint input unavailable"; return end
    if sprintAttempt == char then sprintStatus = "Waiting: native input / next movement"; return end
    sprintAttempt = char -- One input per movement segment; no timed native retries.
    if press(action) and LP:GetAttribute("Running") == true then
        ownedSprint = {character = char, action = action}
        sprintStatus = "Native sprint active"
    else
        sprintStatus = "Waiting: native input / next movement" -- No timeout-based failure inference or forced state.
    end
end
local function classify(object, runWorld, loot)
    if not object.Parent or not position(object) then return nil end
    if runWorld and object:IsDescendantOf(runWorld) then
        local id = object:GetAttribute("PieceId")
        if CHESTS[id] and object:IsA("Model") then
            if type(object:GetAttribute("Health")) == "number" and object:GetAttribute("Health") <= 0 then return nil end
            if id == "EnderChest" then return "Ender", CHESTS[id] .. " [personal stash]", "ender", 0 end
            local world = object:GetAttribute("World") == true
            local guarded = object:GetAttribute("GuardedBy") == "Mantalin"
            return world and "Chests" or "Storage", CHESTS[id] .. (guarded and " [GUARDED]" or world and " [world]" or " [storage]"), "chest", 0
        end
        if CS:HasTag(object, "Mineable") and object:GetAttribute("Broken") ~= true then
            local item = object:GetAttribute("LootItem")
            if type(item) == "string" and item ~= "" then
                local gather = object:GetAttribute("Gather")
                local hardness = object:GetAttribute("Hardness")
                local hint = type(hardness) == "number" and (" T" .. tostring(hardness)) or ""
                return gather == "Pickaxe" and "Ores" or "Plants", item .. (type(gather) == "string" and (" [" .. gather .. hint .. "]") or ""), gather == "Pickaxe" and "ore" or "plant", 1
            end
        end
    end
    if loot and object.Parent == loot and object:IsA("BasePart") and object:GetAttribute("CollectedBy") == nil then
        local id = object:GetAttribute("DefinitionId")
        if type(id) == "string" and id ~= "" then
            local amount = object:GetAttribute("Quantity")
            return "Drops", id .. (type(amount) == "number" and (" x" .. tostring(amount)) or ""), "drop", 2
        end
    end
    if CS:HasTag(object, "ManagedNPC") and object:IsA("Model") and object:IsDescendantOf(workspace) then
        local hum = object:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health > 0 then
            return "Creatures", object.Name .. (object:GetAttribute("CompanionOwner") ~= nil and " [companion]" or " [creature]"), "creature", 3
        end
    end
    return nil
end
local function clearMarkers()
    for object, entry in pairs(markers) do entry.gui:Destroy(); entry.glow:Destroy(); markers[object] = nil end
    M.visible = 0
end
local function paint()
    local char = LP.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then clearMarkers(); return end
    local runWorld, loot = workspace:FindFirstChild("RunWorld"), workspace:FindFirstChild("Loot")
    local visible = {}
    for _, object in ipairs(candidates) do
        local key, text, color, priority = classify(object, runWorld, loot)
        if key and CFG[key] then
            local point = position(object)
            local distance = (point - root.Position).Magnitude
            if distance <= CFG.Range then table.insert(visible, {object = object, text = text, color = color,
                priority = priority, distance = distance, height = point.Y - root.Position.Y}) end
        end
    end
    table.sort(visible, function(a, b) return a.priority == b.priority and a.distance < b.distance or a.priority < b.priority end)
    local keep = {}
    for i = 1, math.min(#visible, CFG.MaxMarkers) do
        local row = visible[i]
        local object = row.object
        local part = anchor(object)
        if part then
            keep[object] = true
            local entry = markers[object]
            if not entry then
                local gui = Instance.new("BillboardGui")
                gui.Name = "SeresgenusMarker"; gui.Size = UDim2.fromOffset(260, 44)
                gui.StudsOffsetWorldSpace = Vector3.new(0, 3, 0); gui.Parent = layer
                local label = Instance.new("TextLabel")
                label.Size = UDim2.fromScale(1, 1); label.BackgroundTransparency = 1
                label.TextStrokeTransparency = 0.25; label.Font = Enum.Font.BuilderSans
                label.Parent = gui
                local glow = Instance.new("Highlight")
                glow.Name = "SeresgenusHighlight"; glow.FillTransparency = 0.85; glow.Parent = layer
                entry = {gui = gui, label = label, glow = glow}; markers[object] = entry
            end
            entry.gui.Adornee = part; entry.gui.AlwaysOnTop = CFG.ThroughWalls
            entry.gui.MaxDistance = CFG.Range
            entry.label.TextSize = CFG.TextSize; entry.label.TextColor3 = COLORS[row.color]
            entry.label.Text = row.text .. string.format("\n%.0f studs | %+.0f vertical", row.distance, row.height)
            entry.glow.Adornee = object; entry.glow.FillColor = COLORS[row.color]; entry.glow.OutlineColor = COLORS[row.color]
            entry.glow.DepthMode = CFG.ThroughWalls and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
        end
    end
    for object, entry in pairs(markers) do
        if not keep[object] then entry.gui:Destroy(); entry.glow:Destroy(); markers[object] = nil end
    end
    M.visible = math.min(#visible, CFG.MaxMarkers)
end
local function scan()
    if scanBusy then return end
    scanBusy = true
    task.spawn(function()
        local ok, err = pcall(function()
            local nextCandidates, seen = {}, {}
            local world, loot = workspace:FindFirstChild("RunWorld"), workspace:FindFirstChild("Loot")
            local function add(object)
                if not seen[object] then seen[object] = true; table.insert(nextCandidates, object) end
            end
            if world then
                local started = os.clock()
                for _, object in ipairs(world:GetDescendants()) do
                    if M.closed then return end
                    if object:IsA("Model") and CHESTS[object:GetAttribute("PieceId")] then add(object) end
                    if os.clock() - started > 0.003 then task.wait(); started = os.clock() end
                end
            end
            for _, object in ipairs(CS:GetTagged("Mineable")) do add(object) end
            for _, object in ipairs(CS:GetTagged("ManagedNPC")) do add(object) end
            if loot then for _, object in ipairs(loot:GetChildren()) do add(object) end end
            if not M.closed then candidates = nextCandidates end
        end)
        scanBusy = false
        if not ok then Log.err("scan failed: " .. tostring(err)); M.lastError = "Scan failed; see local file log" end
    end)
end
local function panic()
    for key, value in pairs(DEFAULTS) do if type(value) == "boolean" and key ~= "ThroughWalls" then CFG[key] = false end end
    releaseSprint(); clearMarkers(); saveConfig()
end
function M.destroy()
    if M.closed then return end
    M.closed = true; M.ready = false
    releaseSprint()
    if Shell then Shell.W.flush() end
    for _, c in ipairs(conns) do c:Disconnect() end
    clearMarkers(); candidates = {}
    if layer then layer:Destroy() end
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end
local function boot()
    -- Highlights live in a Folder directly under CoreGui, never under ScreenGui.
    layer = Instance.new("Folder"); layer.Name = "SeresgenusAwareness"; layer.Parent = game:GetService("CoreGui")
    Shell = Kit.moduleShell({id = "seresgenus", title = "SERESGENUS", version = BUILD_VERSION,
        subtitle = "Explore, gather and prepare for the next world", gameId = 10768824785, placeId = 78942134381053,
        tabs = {"Explore", "Movement", "Settings"}, keep = {layer}, cfg = CFG, save = saveConfig,
        live = live, conns = conns, onUnload = M.destroy, onSettings = function() Shell.show("Settings") end})
    local W = Shell.W
    local page = Shell.page("Explore")
    W.section(page, "Chests first")
    local function toggle(pageObject, label, key, desc)
        W.toggle(pageObject, {label = label, key = key, desc = desc, set = function(value)
            CFG[key] = value
            if key == "AutoSprint" and not value then releaseSprint() end
            if not M.closed then paint() end
        end})
    end
    toggle(page, "World chests", "Chests", "Real Wood, Elderwood and Rare chests; guarded village loot is labelled.")
    toggle(page, "Built storage", "Storage", "Separate player-built storage from exploration loot.")
    toggle(page, "Ender chests", "Ender", "Personal persistent storage, not a treasure prediction.")
    W.note(page, "Contents and empty status are unknown until the game reveals them. Summit cache identification still needs evidence. Only streamed objects can be shown.")
    W.section(page, "Gather and recover")
    toggle(page, "Rocks and ores", "Ores", "Mineable nodes: material, matching tool and replicated hardness tier.")
    toggle(page, "Trees and plants", "Plants", "Separate common gathering nodes from ore routes.")
    toggle(page, "Dropped items", "Drops", "Real uncollected drops; not moved visual copies or a pickup-range bypass.")
    toggle(page, "Creatures", "Creatures", "Living tagged creatures; not a claim that every creature is hostile.")
    W.statusRow(page, function() return M.lastError or (tostring(M.visible or 0) .. " markers | streamed client data only") end)
    local movement = Shell.page("Movement")
    W.section(movement, "Normal sprint, automatically")
    toggle(movement, "Autosprint", "AutoSprint", "Uses the game's sprint input while moving. Boots OFF each session because native input sends a server request.")
    W.statusRow(movement, function() return sprintStatus end)
    W.note(movement, "No speed override, stun bypass or synthetic keyboard input. Native NoSprint, climbing and character locks still apply.")
    W.section(movement, "Unproven requests")
    W.note(movement, "Pickup-range expansion and hitbox extension have no proven server-effective path. No item durability system was found in captured client source; infinite durability is not implemented.")
    local settings = Shell.page("Settings")
    W.section(settings, "Awareness limits")
    toggle(settings, "Through walls", "ThroughWalls", "Controls both label occlusion and highlights.")
    for _, spec in ipairs({{"Range", "ESP range", 50, 3000, 50}, {"MaxMarkers", "Marker budget", 10, 120, 10}, {"TextSize", "Label size", 11, 20, 1}}) do
        local key = spec[1]
        W.slider(settings, {label = spec[2], key = key, min = spec[3], max = spec[4], step = spec[5],
            get = function() return CFG[key] end, set = function(value) CFG[key] = value; paint() end})
    end
    W.note(settings, "F8 disables all features. End unloads. Hiding this Hub page does not stop enabled awareness or autosprint.")
    W.button(settings, "Panic OFF", "Disable every feature and remove owned markers.", panic)
    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then panic() elseif input.KeyCode == Enum.KeyCode.End then M.destroy() end
    end)
    connect(RunService.Heartbeat, function(dt)
        if M.closed then return end
        scanAge += dt; paintAge += dt
        if scanAge >= 1.5 then scanAge = 0; scan() end
        if paintAge >= 0.15 then
            paintAge = 0
            local ok, err = pcall(function() sprintTick(); paint() end)
            if not ok then M.lastError = "Update failed; see local file log"; Log.err(tostring(err)); panic() end
        end
    end)
    G[GKEY] = M; M.ready = true
    Shell.ready()
    scan()
    Log.info("boot " .. BUILD_VERSION .. " resumed chests=" .. tostring(CFG.Chests) .. " ores=" .. tostring(CFG.Ores)
        .. " drops=" .. tostring(CFG.Drops) .. " autosprint=OFF (native remote)")
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed: " .. tostring(err)); M.destroy(); return end
return M
