-- PRIMAL: EVOLVED Hub v2026-12-07.1 (2026-12-07)
-- Changelog: .1 Player/creature/sleeper/resource/container/supply ESP; native auto eat/drink.
-- Rungs 1/2: reads + owned BillboardGui/Highlight under CoreGui; auto eat uses the game's own
-- InventoryUI._sendUse (fires UseItem exactly like a hotbar/inventory use). No movers, speed or TP.
-- Proof: dump 125045292314887/2026-12-08T02-29-22Z:
-- trees/Workspace.txt ResourceNodes NodeType/Alive, BadWaveCreatures Species/Level/Owner,
-- BadWaveSleepers SleeperBox, BadWaveContainers ContainerKind, SupplyDrops SupplyBeam Tier;
-- attributes_catalog Player Food/MaxFood/Water/MaxWater/Health/Level/BW_TribeId/BW_TribeName;
-- 0163:441-470 _sendUse -> UseItem(c, s); 0163:1711 entryAt; 1352:417-490 ItemDefs food;
-- 0104:18-40 CreatureHealth.get. Integrity: 0144 GuiSentinel flags non-allowlisted PlayerGui
-- ScreenGuis and Body* movers; server logs speed/fly/teleport pulls (BW_LastPull). Nothing here does either.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-12-07.1"
local G, GKEY = getgenv(), "__PRIMALEVOLVED"
local HOST = G.__R3ST_HOST
if game.GameId ~= 10775092853 and game.PlaceId ~= 125045292314887 then return end
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local LP = Players.LocalPlayer
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("primal_evolved_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end

local DEFAULTS = {Players = true, Sleepers = false, Wild = false, Tamed = false, MinLevel = 1,
    Wood = false, Stone = false, Flint = false, Metal = true, Crystal = true, Obsidian = true,
    Oil = true, Mushroom = true, Pearl = true, Fiber = false, OtherNodes = false,
    Corpses = true, Storage = false, Supply = true, Eggs = true,
    ThroughWalls = true, Range = 1500, MaxMarkers = 80, TextSize = 13,
    AutoEat = false, EatBelow = 40, AutoDrink = false, DrinkBelow = 40}
local CFG = table.clone(DEFAULTS)
local FILE = "primal_evolved_hub_config.json"
local LIMITS = {Range = {50, 6000}, MaxMarkers = {10, 200}, TextSize = {10, 20},
    MinLevel = {1, 300}, EatBelow = {5, 95}, DrinkBelow = {5, 95}}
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
-- Auto eat/drink fire a server remote; boot OFF each session.
CFG.AutoEat = false; CFG.AutoDrink = false

local M = {build = BUILD_VERSION, cfg = CFG, ready = false, closed = false, visible = 0}
local conns, live, markers = {}, {}, {}
local Shell, layer
local kinds = setmetatable({}, {__mode = "k"}) -- object -> kind; never written to game instances
local candidates, scanBusy, scanAge, paintAge, eatAge = {}, false, 2, 0, 0
local eatStatus, lastUse = "Auto eat/drink OFF", 0

-- NodeType -> config key (dump NodeType values; Decor is scenery and never shown).
local NODE_GROUP = {Tree = "Wood", Rock = "Stone", SmallStone = "Stone", RiverRock = "Stone",
    FlintRock = "Flint", MetalRock = "Metal", RichMetalRock = "Metal", CrystalRock = "Crystal",
    ObsidianRock = "Obsidian", OilRock = "Oil", RareMushroom = "Mushroom", PearlBed = "Pearl", Bush = "Fiber"}
local COLORS = {enemy = Color3.fromRGB(255, 90, 90), ally = Color3.fromRGB(110, 230, 140),
    sleeper = Color3.fromRGB(200, 170, 255), wild = Color3.fromRGB(255, 170, 90), tamed = Color3.fromRGB(120, 200, 255),
    node = Color3.fromRGB(230, 230, 230), Metal = Color3.fromRGB(190, 200, 215), Crystal = Color3.fromRGB(170, 240, 255),
    Obsidian = Color3.fromRGB(150, 120, 200), Oil = Color3.fromRGB(120, 120, 120), Mushroom = Color3.fromRGB(255, 120, 220),
    Pearl = Color3.fromRGB(250, 250, 210), Flint = Color3.fromRGB(200, 180, 150), Wood = Color3.fromRGB(160, 120, 80),
    Stone = Color3.fromRGB(170, 170, 170), Fiber = Color3.fromRGB(120, 200, 100), corpse = Color3.fromRGB(255, 220, 90),
    storage = Color3.fromRGB(210, 190, 140), supply = Color3.fromRGB(255, 255, 120), egg = Color3.fromRGB(255, 200, 230)}
local TIER_COLOR = {white = Color3.fromRGB(240, 240, 240), green = Color3.fromRGB(110, 230, 110),
    blue = Color3.fromRGB(100, 160, 255), purple = Color3.fromRGB(190, 110, 255), yellow = Color3.fromRGB(255, 220, 60),
    red = Color3.fromRGB(255, 80, 80)}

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
    if object:IsA("Model") then return object.PrimaryPart or object:FindFirstChild("Hitbox") or object:FindFirstChildWhichIsA("BasePart", true) end
    return nil
end

-- Optional game modules (cached client modules; failure only disables the dependent feature).
local InventoryUI, ItemDefs, CreatureHealth, WaterItems
local function loadModules()
    local root = RS:FindFirstChild("BadWave")
    if not root then return end
    pcall(function() InventoryUI = require(root.Client.InventoryUI) end)
    pcall(function() ItemDefs = require(root.Shared.ItemDefs) end)
    pcall(function() CreatureHealth = require(root.Client.CreatureHealth) end)
    pcall(function() WaterItems = require(root.Shared.Config.Balance).Farming.WaterItems end)
end

local function short(n) return n >= 1000 and string.format("%.1fk", n / 1000) or string.format("%.0f", n) end

local function classify(object, kind, myTribe)
    if not kind or not object.Parent then return nil end
    if kind == "player" then
        local plr = Players:GetPlayerFromCharacter(object)
        if not plr or not CFG.Players then return nil end
        local hum = object:FindFirstChildOfClass("Humanoid")
        local hp = plr:GetAttribute("Health") or (hum and hum.Health)
        if hum and hum.Health <= 0 then return nil end
        local tribeId, tribe = plr:GetAttribute("BW_TribeId"), plr:GetAttribute("BW_TribeName")
        local ally = myTribe ~= nil and tribeId == myTribe
        local text = plr.Name .. (plr:GetAttribute("Level") and (" Lv" .. tostring(plr:GetAttribute("Level"))) or "")
            .. (type(hp) == "number" and (" | " .. short(hp) .. " HP") or "")
            .. (type(tribe) == "string" and tribe ~= "" and ("\n[" .. tribe .. "]") or "")
        return text, ally and COLORS.ally or COLORS.enemy, 0, true
    elseif kind == "creature" then
        local owner = object:GetAttribute("Owner")
        local wild = owner == "w" or owner == nil
        if (wild and not CFG.Wild) or (not wild and not CFG.Tamed) then return nil end
        local level = object:GetAttribute("Level")
        if type(level) == "number" and level < CFG.MinLevel then return nil end
        local text = tostring(object:GetAttribute("Species") or object.Name) .. (level and (" Lv" .. tostring(level)) or "")
        if CreatureHealth then
            local ok, cur, max = pcall(CreatureHealth.get, object)
            if ok and type(cur) == "number" then
                if cur <= 0 then return nil end
                text ..= " | " .. short(cur) .. (type(max) == "number" and ("/" .. short(max)) or "") .. " HP"
            end
        end
        local torpor, maxT = object:GetAttribute("Torpor"), object:GetAttribute("MaxTorpor")
        if type(torpor) == "number" and torpor > 0 and type(maxT) == "number" and maxT > 0 then
            text ..= string.format(" | KO %d%%", math.floor(torpor / maxT * 100))
        end
        local state = object:GetAttribute("State")
        if type(state) == "string" then text ..= "\n" .. state .. (wild and "" or " [tamed]") end
        return text, wild and COLORS.wild or COLORS.tamed, 2, false
    elseif kind == "sleeper" then
        if not CFG.Sleepers then return nil end
        local box = object:FindFirstChild("SleeperBox")
        local title = box and box:GetAttribute("Title") or object.Name
        local id = box and box:GetAttribute("SleeperUserId")
        if id == LP.UserId then return nil end
        return tostring(title), COLORS.sleeper, 1, false
    elseif kind == "node" then
        if object:GetAttribute("Alive") == false then return nil end
        local nodeType = object:GetAttribute("NodeType")
        local group = NODE_GROUP[nodeType] or "OtherNodes"
        if not CFG[group] then return nil end
        local hp = object:GetAttribute("Health")
        return tostring(nodeType) .. (type(hp) == "number" and (" | " .. short(hp)) or ""), COLORS[group] or COLORS.node, 4, false
    elseif kind == "container" then
        local ck = object:GetAttribute("ContainerKind")
        if ck == "corpse" then
            if not CFG.Corpses then return nil end
            return tostring(object:GetAttribute("Title") or "Corpse"), COLORS.corpse, 1, false
        elseif ck == "storage" then
            if not CFG.Storage then return nil end
            local by = object:GetAttribute("PlacedBy")
            return tostring(object:GetAttribute("Title") or object.Name) .. (type(by) == "string" and ("\nby " .. by) or ""), COLORS.storage, 5, false
        end
        return nil
    elseif kind == "supply" then
        if not CFG.Supply then return nil end
        local tier = object:GetAttribute("Tier")
        return "Supply drop [" .. tostring(tier or "?") .. "]" .. (object:GetAttribute("Falling") == true and " falling" or ""),
            TIER_COLOR[tier] or COLORS.supply, 1, false
    elseif kind == "egg" then
        if not CFG.Eggs then return nil end
        return object.Name, COLORS.egg, 3, false
    end
    return nil
end

local function clearMarkers()
    for object, entry in pairs(markers) do
        entry.gui:Destroy(); if entry.glow then entry.glow:Destroy() end; markers[object] = nil
    end
    M.visible = 0
end

local function paint()
    local char = LP.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then clearMarkers(); return end
    local myTribe = LP:GetAttribute("BW_TribeId")
    local rows = {}
    for _, object in ipairs(candidates) do
        local text, color, priority, glow = classify(object, kinds[object], myTribe)
        if text then
            local point = position(object)
            if point then
                local distance = (point - root.Position).Magnitude
                if distance <= CFG.Range then
                    table.insert(rows, {object = object, text = text, color = color, priority = priority, glow = glow, distance = distance})
                end
            end
        end
    end
    table.sort(rows, function(a, b) return a.priority == b.priority and a.distance < b.distance or a.priority < b.priority end)
    local keep = {}
    for i = 1, math.min(#rows, CFG.MaxMarkers) do
        local row = rows[i]
        local object = row.object
        local part = anchor(object)
        if part then
            keep[object] = true
            local entry = markers[object]
            if not entry then
                local gui = Instance.new("BillboardGui")
                gui.Name = "PEMarker"; gui.Size = UDim2.fromOffset(240, 40)
                gui.StudsOffsetWorldSpace = Vector3.new(0, 3, 0); gui.Parent = layer
                local label = Instance.new("TextLabel")
                label.Size = UDim2.fromScale(1, 1); label.BackgroundTransparency = 1
                label.TextStrokeTransparency = 0.3; label.Font = Enum.Font.BuilderSans
                label.Parent = gui
                entry = {gui = gui, label = label}; markers[object] = entry
            end
            if row.glow and not entry.glow then
                local glow = Instance.new("Highlight")
                glow.Name = "PEHighlight"; glow.FillTransparency = 0.8; glow.Parent = layer
                entry.glow = glow
            end
            entry.gui.Adornee = part; entry.gui.AlwaysOnTop = CFG.ThroughWalls; entry.gui.MaxDistance = CFG.Range
            entry.label.TextSize = CFG.TextSize; entry.label.TextColor3 = row.color
            entry.label.Text = row.text .. string.format(" [%.0fm]", row.distance)
            if entry.glow then
                entry.glow.Adornee = object; entry.glow.FillColor = row.color; entry.glow.OutlineColor = row.color
                entry.glow.DepthMode = CFG.ThroughWalls and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
            end
        end
    end
    for object, entry in pairs(markers) do
        if not keep[object] then entry.gui:Destroy(); if entry.glow then entry.glow:Destroy() end; markers[object] = nil end
    end
    M.visible = math.min(#rows, CFG.MaxMarkers)
end

local function scan()
    if scanBusy then return end
    scanBusy = true
    task.spawn(function()
        local ok, err = pcall(function()
            local nextCandidates, nextKinds = {}, {}
            local started = os.clock()
            local function add(object, kind) nextKinds[object] = kind; table.insert(nextCandidates, object) end
            local function yieldCheck()
                if os.clock() - started > 0.003 then task.wait(); started = os.clock() end
            end
            for _, plr in ipairs(Players:GetPlayers()) do
                if plr ~= LP and plr.Character then add(plr.Character, "player") end
            end
            local function children(name, kind, filter)
                local folder = workspace:FindFirstChild(name)
                if not folder then return end
                for _, child in ipairs(folder:GetChildren()) do
                    if M.closed then return end
                    if not filter or filter(child) then add(child, kind) end
                    yieldCheck()
                end
            end
            children("BadWaveCreatures", "creature", function(c) return c:IsA("Model") end)
            children("BadWaveSleepers", "sleeper", function(c) return c:IsA("Model") end)
            children("BadWaveContainers", "container", function(c) return c:GetAttribute("ContainerKind") ~= nil end)
            children("BadWaveEggs", "egg")
            local drops = workspace:FindFirstChild("SupplyDrops")
            if drops then
                for _, d in ipairs(drops:GetDescendants()) do
                    if d:GetAttribute("Tier") ~= nil then add(d, "supply") end
                end
            end
            local nodes = workspace:FindFirstChild("ResourceNodes")
            if nodes then
                for _, d in ipairs(nodes:GetDescendants()) do
                    if M.closed then return end
                    local t = d:IsA("Model") and d:GetAttribute("NodeType")
                    if t and t ~= "Decor" then add(d, "node") end
                    yieldCheck()
                end
            end
            if not M.closed then
                candidates = nextCandidates
                for k in pairs(kinds) do kinds[k] = nil end
                for k, v in pairs(nextKinds) do kinds[k] = v end
            end
        end)
        scanBusy = false
        if not ok then Log.err("scan failed: " .. tostring(err)); M.lastError = "Scan failed; see local file log" end
    end)
end
-- Auto eat / drink -----------------------------------------------------------
local function pickItem(stat)
    if not (InventoryUI and ItemDefs and type(InventoryUI.entryAt) == "function") then return nil end
    local best, bestValue
    for _, container in ipairs({"hotbar", "inv"}) do
        for slot = 1, 80 do
            local ok, entry = pcall(InventoryUI.entryAt, container, slot)
            if ok and type(entry) == "table" and type(entry.i) == "string" then
                local okDef, def = pcall(ItemDefs.get, entry.i)
                local food = okDef and type(def) == "table" and def.food
                local value = 0
                if type(food) == "table" and not food.torpor and not def.narcotic then
                    value = tonumber(food[stat]) or 0
                end
                if stat == "water" and WaterItems and WaterItems[entry.i] ~= nil and (entry.d == nil or entry.d > 0) then
                    value = math.max(value, 50)
                end
                if value > 0 and (not bestValue or value > bestValue) then
                    best, bestValue = {container, slot, entry.i}, value
                end
            end
        end
    end
    return best
end
local function eatTick()
    if not (CFG.AutoEat or CFG.AutoDrink) then eatStatus = "Auto eat/drink OFF"; return end
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then eatStatus = "Waiting: character"; return end
    if not (InventoryUI and type(InventoryUI._sendUse) == "function") then eatStatus = "Inventory module unavailable"; return end
    if os.clock() - lastUse < 3 then return end
    local function need(cur, max, pct) return type(cur) == "number" and type(max) == "number" and max > 0 and cur / max * 100 < pct end
    local job
    if CFG.AutoEat and need(LP:GetAttribute("Food"), LP:GetAttribute("MaxFood"), CFG.EatBelow) then job = "food"
    elseif CFG.AutoDrink and need(LP:GetAttribute("Water"), LP:GetAttribute("MaxWater"), CFG.DrinkBelow) then job = "water" end
    if not job then eatStatus = "Food/water OK"; return end
    local pick = pickItem(job)
    if not pick then eatStatus = "Low " .. job .. ": no safe item in hotbar/inventory"; return end
    lastUse = os.clock()
    local ok, err = pcall(InventoryUI._sendUse, pick[1], pick[2], pick[3])
    eatStatus = ok and ("Used " .. pick[3] .. " for " .. job) or "Use failed; see log"
    if not ok then Log.err("use failed: " .. tostring(err)) else Log.info("auto " .. job .. " " .. pick[3]) end
end

local function panic()
    for key, value in pairs(DEFAULTS) do if type(value) == "boolean" and key ~= "ThroughWalls" then CFG[key] = false end end
    clearMarkers(); saveConfig()
end
function M.destroy()
    if M.closed then return end
    M.closed = true; M.ready = false
    if Shell then Shell.W.flush() end
    for _, c in ipairs(conns) do c:Disconnect() end
    clearMarkers(); candidates = {}
    if layer then layer:Destroy() end
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end

local function boot()
    loadModules()
    -- Markers live in a Folder under CoreGui; GuiSentinel (0144) flags unknown PlayerGui ScreenGuis.
    layer = Instance.new("Folder"); layer.Name = "PEAwareness"; layer.Parent = game:GetService("CoreGui")
    Shell = Kit.moduleShell({id = "primal-evolved", title = "PRIMAL: EVOLVED", version = BUILD_VERSION,
        subtitle = "Survive, gather and tame", gameId = 10775092853, placeId = 125045292314887,
        tabs = {"ESP", "Materials", "Survival", "Settings"}, keep = {layer}, cfg = CFG, save = saveConfig,
        live = live, conns = conns, onUnload = M.destroy, onSettings = function() Shell.show("Settings") end})
    local W = Shell.W
    local function toggle(page, label, key, desc)
        W.toggle(page, {label = label, key = key, desc = desc, set = function(value)
            CFG[key] = value
            if not M.closed then paint() end
        end})
    end
    local function slider(page, label, key, step)
        W.slider(page, {label = label, key = key, min = LIMITS[key][1], max = LIMITS[key][2], step = step,
            get = function() return CFG[key] end, set = function(value) CFG[key] = value; if not M.closed then paint() end end})
    end

    local esp = Shell.page("ESP")
    W.section(esp, "Survivors")
    toggle(esp, "Players", "Players", "Name, level, HP and tribe. Green = your tribe, red = everyone else.")
    toggle(esp, "Sleepers", "Sleepers", "Logged-out bodies left in the world.")
    W.section(esp, "Creatures")
    toggle(esp, "Wild creatures", "Wild", "Species, level, HP, knockout progress and AI state.")
    toggle(esp, "Tamed creatures", "Tamed", "Creatures owned by a player or tribe.")
    slider(esp, "Minimum level", "MinLevel", 5)
    W.section(esp, "Loot")
    toggle(esp, "Corpses / death bags", "Corpses", "Lootable corpse containers.")
    toggle(esp, "Supply drops", "Supply", "Falling and landed drops with tier colour.")
    toggle(esp, "Eggs", "Eggs", "Eggs lying in the world.")
    toggle(esp, "Placed storage", "Storage", "Player-placed storage and stations, with placer name.")
    W.statusRow(esp, function() return M.lastError or (tostring(M.visible or 0) .. " markers | only streamed-in objects show") end)

    local mats = Shell.page("Materials")
    W.section(mats, "Rare")
    toggle(mats, "Metal (+ rich metal)", "Metal", "MetalRock and RichMetalRock nodes.")
    toggle(mats, "Crystal", "Crystal", "CrystalRock nodes (caves / volcano).")
    toggle(mats, "Obsidian", "Obsidian", "ObsidianRock nodes.")
    toggle(mats, "Oil", "Oil", "OilRock nodes, including sea-floor oil.")
    toggle(mats, "Pearls", "Pearl", "PearlBed nodes.")
    toggle(mats, "Rare mushrooms", "Mushroom", "RareMushroom nodes.")
    W.section(mats, "Common")
    toggle(mats, "Flint", "Flint", "FlintRock nodes.")
    toggle(mats, "Stone", "Stone", "Rock, small stone and river rock.")
    toggle(mats, "Wood", "Wood", "Trees.")
    toggle(mats, "Fiber / berries", "Fiber", "Bushes.")
    toggle(mats, "Other nodes", "OtherNodes", "Any new NodeType not listed above (decor excluded).")
    W.note(mats, "Depleted nodes (Alive = false) are hidden. Node label shows remaining node health.")

    local surv = Shell.page("Survival")
    W.section(surv, "Auto eat and drink")
    toggle(surv, "Auto eat", "AutoEat", "Eats the best non-narcotic food in hotbar/inventory when food drops below the threshold.")
    slider(surv, "Eat below %", "EatBelow", 5)
    toggle(surv, "Auto drink", "AutoDrink", "Drinks from water items when water drops below the threshold.")
    slider(surv, "Drink below %", "DrinkBelow", 5)
    W.statusRow(surv, function() return eatStatus end)
    W.note(surv, "Uses the game's own item use (same as clicking the item), at most once every 3 s. Boots OFF each session. Narcotics, stimberries and stimulants are never used.")

    local settings = Shell.page("Settings")
    W.section(settings, "ESP limits")
    toggle(settings, "Through walls", "ThroughWalls", "Labels and highlights render through terrain.")
    slider(settings, "ESP range", "Range", 50)
    slider(settings, "Marker budget", "MaxMarkers", 10)
    slider(settings, "Label size", "TextSize", 1)
    W.note(settings, "F8 disables all features. End unloads. Hiding this page does not stop enabled features.")
    W.button(settings, "Panic OFF", "Disable every feature and remove owned markers.", panic)

    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then panic() elseif input.KeyCode == Enum.KeyCode.End then M.destroy() end
    end)
    connect(RunService.Heartbeat, function(dt)
        if M.closed then return end
        scanAge += dt; paintAge += dt; eatAge += dt
        if scanAge >= 1.5 then scanAge = 0; scan() end
        if paintAge >= 0.15 then
            paintAge = 0
            local ok, err = pcall(paint)
            if not ok then M.lastError = "Update failed; see local file log"; Log.err(tostring(err)) end
        end
        if eatAge >= 1 then
            eatAge = 0
            local ok, err = pcall(eatTick)
            if not ok then eatStatus = "Auto eat error; see log"; Log.err(tostring(err)) end
        end
    end)
    G[GKEY] = M; M.ready = true
    Shell.ready()
    scan()
    Log.info("boot " .. BUILD_VERSION .. " inv=" .. tostring(InventoryUI ~= nil) .. " defs=" .. tostring(ItemDefs ~= nil)
        .. " chealth=" .. tostring(CreatureHealth ~= nil) .. " autoeat=OFF (native remote)")
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed: " .. tostring(err)); M.destroy(); return end
return M
