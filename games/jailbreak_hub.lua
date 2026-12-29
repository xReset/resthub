-- Jailbreak Hub v2026-12-29.2 (2026-12-29)
-- Changelog: .2 Endless nitro also works with an empty tank.
--   .1 Player and robbery markers, robbery alerts, vehicle tuning, walk speed, fall and laser guard,
--   auto grab, auto arrest, silent aim, spread and recoil reduction, scope lock.
-- Proof: dump 606849621/2026-12-29T07-45-45Z (PASS) + read-only live probes 2026-12-29.
--   Teams: TeamValue is Prisoner or Police, Player.Team tells Criminal apart (0764:49-67, live).
--   Far characters: Humanoid.HumanoidUnloadServerPosition (0993, 0462:63-72).
--   Robberies: ReplicatedStorage.RobberyState.<id> = 1 open, 2 started, 3 closed (1354, 0793).
--   Guns: _attemptShoot -> ProjectMouseLocationToWorld -> TipDirection -> BulletEmitter:Emit (0654:723, 1139;
--   0656:114). Hits are spheres round the root part (0717, radius 3). Gravity and speed are the gun's own.
--   Vehicles: fields of the local packet that the game's own drive code reads (1070:2359, 2768, 3232, 4281;
--   1071:721-731, 830; 0834:373-382).
--   Walk speed: CharacterUtil.WalkSpeedSpring multiplies the game's own speed (0036:5393-5406).
--   Falls: TagUtils.isPointInTag "NoRagdoll" / "NoFallDamage" (0530:322, 331). Lasers: 0036:306-362.
--   Prompts: Module.UI CircleAction.Spec / Press / Release (1114:602-733).
-- Client check in this game (0036:6452-6572), once a second: JumpPower over 60, a removed Nitro gui, renamed
--   services, _G.antiarrest, a replaced xpcall, debug.getupvalues. Nothing here touches any of those.
-- Posture: no remote is called by this file. Markers and lasers: nothing is sent. Aim, vehicles, speed, prompts:
--   the game's own code sends its normal messages, so the server sees the result. What it does with it is unknown.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-12-29.2"
local G, GKEY = getgenv(), "__JAILBREAK_HUB"
local HOST = G.__R3ST_HOST
local GAME_ID, PLACE_ID = 245662005, 606849621
if game.GameId ~= GAME_ID and game.PlaceId ~= PLACE_ID then return end
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local Tags = game:GetService("CollectionService")
local RS = game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("jailbreak_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end

local DEFAULTS = {Police = true, Criminals = true, Prisoners = false, Chams = true, Health = true, Bounty = true,
    Range = 3000, Robberies = true, Alerts = true, Drops = true,
    Engine = 100, Steer = 100, Brakes = 0, Tires = false, Nitro = false, HeliSpeed = 100, HeliLift = 100,
    Walk = 100, NoFall = false, NoLasers = false, AutoGrab = false, AutoArrest = false,
    Silent = false, SilentRing = true, SilentVisible = true, SilentPrisoners = false, SilentFov = 120, SilentChance = 100,
    Spread = 0, Recoil = 0, ScopeLock = false}
local LIMITS = {Range = {200, 10000, 100}, Engine = {100, 200, 5}, Steer = {100, 200, 5}, Brakes = {0, 10, 0.5},
    HeliSpeed = {100, 200, 5}, HeliLift = {100, 200, 5}, Walk = {100, 180, 5}, SilentFov = {20, 500, 10},
    SilentChance = {5, 100, 5}, Spread = {0, 100, 5}, Recoil = {0, 100, 5}}
local CFG = table.clone(DEFAULTS)
local FILE = "jailbreak_hub_config.json"
local function valid(key, value: any)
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
    players = 0, shots = 0, grabs = 0, arrests = 0}
local conns, live = {}, {}
local Shell, layer, screen, ring
local function saveConfig()
    local ok, err = pcall(function() writefile(FILE, Http:JSONEncode(CFG)) end)
    if not ok then Log.err("config save failed"); return false, tostring(err) end
    return true
end
local function connect(signal, fn) local c = signal:Connect(fn); table.insert(conns, c); return c end

-- The game's own modules. Asked for again until they exist, so a saved toggle waits at join. --------
local PATHS = {vehicle = {"Vehicle", "VehicleUtils"}, items = {"Game", "ItemSystem", "ItemSystem"},
    character = {"Game", "CharacterUtil"}, tags = {"Tag", "TagUtils"}, ui = {"Module", "UI"}}
local loaded, retryAt = {}, {}
local function module(name)
    if loaded[name] then return loaded[name] end
    if os.clock() < (retryAt[name] or 0) then return nil end
    retryAt[name] = os.clock() + 2
    local node = RS
    for _, child in ipairs(PATHS[name]) do node = node and node:FindFirstChild(child) end
    if not node then return nil end
    local ok, value = pcall(require, node)
    if ok and type(value) == "table" then loaded[name] = value; return value end
    M.moduleError = name .. ": " .. tostring(value)
    return nil
end

-- Players ----------------------------------------------------------------------------------------
local BLUE, RED, ORANGE = Color3.fromRGB(84, 190, 255), Color3.fromRGB(255, 80, 80), Color3.fromRGB(255, 170, 70)
local GREEN, YELLOW, WHITE = Color3.fromRGB(90, 255, 120), Color3.fromRGB(255, 230, 80), Color3.fromRGB(255, 255, 255)

local function sideOf(player)
    local value = player:FindFirstChild("TeamValue")
    return value and value.Value or nil
end
local function roleOf(player)
    if sideOf(player) == "Police" then return "Police" end
    return player.Team and player.Team.Name == "Criminal" and "Criminal" or "Prisoner"
end

-- Living players: {player, model, root, hum, role, position}. root is nil while the body is not loaded.
local function people()
    local out = {}
    for _, player in ipairs(Players:GetPlayers()) do
        local model = player ~= LP and player.Character
        local hum = model and model:FindFirstChild("Humanoid")
        if hum and hum.Health > 0 and sideOf(player) then
            local root = model:FindFirstChild("HumanoidRootPart")
            local far = hum:FindFirstChild("HumanoidUnloadServerPosition")
            local position = root and root.Position or far and far.Value
            if position then
                table.insert(out, {player = player, model = model, root = root, hum = hum, role = roleOf(player), position = position})
            end
        end
    end
    return out
end
M.people = people

local bountyText, bounties = nil, {}
local function readBounties()
    local source = RS:FindFirstChild("BountyData")
    if not source or source.Value == bountyText then return end
    bountyText, bounties = source.Value, {}
    local ok, rows = pcall(function() return Http:JSONDecode(source.Value) end)
    for _, row in ipairs(ok and type(rows) == "table" and rows or {}) do
        if row.UserId and row.Bounty then bounties[row.UserId] = row.Bounty end
    end
end

-- Robberies (1354.lua: list order is the id) --------------------------------------------------------
local ROBBERIES = {{"Bank", "Bank"}, {"Jewelry Store", "Jewelry"}, {"Museum", "Museum"}, {"Power Plant", "PowerPlant"},
    {"Passenger Train", "TrainPassenger"}, {"Cargo Train", "TrainCargo"}, {"Cargo Ship", "CargoShip"},
    {"Cargo Plane", "CargoPlane"}, {"Gas Station", "Gas"}, {"Donut Store", "Donut"}, {"Grocery Store", "Grocery"},
    {"Money Truck", "MoneyTruck"}, false, {"Tomb", "Tomb"}, {"Crown Jewel", "Casino"}, {"Mansion", "Mansion"},
    {"Oil Rig", "OilRig"}, {"Dealership", "Dealership"}}
local OPEN, STARTED = 1, 2
local states            -- id -> state; nil until the first read, so joining raises no alerts

local function alert(text)
    Log.info(text)
    local hub = G.__R3ST_HUB
    if type(hub) == "table" and type(hub.notify) == "function" then pcall(hub.notify, text) end
end

local function readRobberies()
    local folder = RS:FindFirstChild("RobberyState")
    if not folder then return end
    local now = {}
    for id, info in ipairs(ROBBERIES) do
        local value = info and folder:FindFirstChild(tostring(id))
        if value then
            now[id] = value.Value
            if CFG.Alerts and states and states[id] ~= OPEN and value.Value == OPEN then alert(info[1] .. " is open") end
        end
    end
    states = now
end
local function robberyList(state)
    local names = {}
    for id, info in ipairs(ROBBERIES) do if info and states and states[id] == state then table.insert(names, info[1]) end end
    return #names > 0 and table.concat(names, ", ") or "none"
end
M.robberyList = robberyList

-- Markers: text on our own screen layer, moved every frame ---------------------------------------------
local marks = {}       -- key -> {frame, title, detail, bar, back, glow, at}

local function newLabel(parent, y)
    local label = Instance.new("TextLabel")
    label.Position = UDim2.fromOffset(0, y); label.Size = UDim2.new(1, 0, 0, 14)
    label.BackgroundTransparency = 1; label.Font = Enum.Font.GothamBold; label.TextSize = 12
    label.TextStrokeColor3 = Color3.new(0, 0, 0); label.TextStrokeTransparency = 0.3
    label.Parent = parent
    return label
end
local function newMark()
    local e = {}
    e.frame = Instance.new("Frame"); e.frame.Size = UDim2.fromOffset(220, 38); e.frame.AnchorPoint = Vector2.new(0.5, 1)
    e.frame.BackgroundTransparency = 1; e.frame.Visible = false
    e.title = newLabel(e.frame, 0); e.detail = newLabel(e.frame, 13); e.detail.TextColor3 = WHITE
    e.back = Instance.new("Frame"); e.back.Position = UDim2.new(0.5, -30, 0, 30); e.back.Size = UDim2.fromOffset(60, 4)
    e.back.BackgroundColor3 = Color3.new(0, 0, 0); e.back.BorderSizePixel = 0; e.back.Parent = e.frame
    e.bar = Instance.new("Frame"); e.bar.BorderSizePixel = 0; e.bar.Parent = e.back
    e.frame.Parent = screen
    return e
end
local function dropMark(key)
    local e = marks[key]
    if not e then return end
    e.frame:Destroy(); if e.glow then e.glow:Destroy() end
    marks[key] = nil
end
local function clearMarks() for key in pairs(marks) do dropMark(key) end end
local function setText(label, text) if label.Text ~= text then label.Text = text end end

local function draw(key, seen, o)
    local e = marks[key] or newMark()
    marks[key] = e; seen[key] = true
    e.part, e.position, e.lift = o.part, o.position, o.lift
    setText(e.title, o.title); e.title.TextColor3 = o.color
    setText(e.detail, o.detail or "")
    e.back.Visible = o.health ~= nil
    if o.health then
        e.bar.Size = UDim2.fromScale(o.health, 1)
        e.bar.BackgroundColor3 = Color3.fromRGB(255 * (1 - o.health), 255 * o.health, 40)
    end
    if o.cham then
        if not e.glow then e.glow = Instance.new("Highlight"); e.glow.Parent = layer end   -- our folder, never the body
        e.glow.Adornee = o.cham; e.glow.FillColor = o.color; e.glow.FillTransparency = 0.6; e.glow.OutlineColor = WHITE
        e.glow.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    elseif e.glow then e.glow:Destroy(); e.glow = nil end
end

local function moveMarks()
    local cam = workspace.CurrentCamera
    if not cam then return end
    for _, e in pairs(marks) do
        local base = e.part and e.part.Parent and e.part.Position or e.position
        local point, onScreen = cam:WorldToViewportPoint(base + Vector3.new(0, e.lift, 0))
        e.frame.Visible = onScreen
        if onScreen then e.frame.Position = UDim2.fromOffset(point.X, point.Y) end
    end
end

local SHOWN = {Police = "Police", Criminal = "Criminals", Prisoner = "Prisoners"}
local TINT = {Police = BLUE, Criminal = RED, Prisoner = ORANGE}
local function tagPart(object)
    if object:IsA("BasePart") then return object end
    return object:IsA("Model") and object.PrimaryPart or object:FindFirstChildWhichIsA("BasePart", true)
end

local function updateMarks()
    readBounties(); readRobberies()
    local cam, seen = workspace.CurrentCamera, {}
    local eye = cam and cam.CFrame.Position or Vector3.zero
    M.players = 0
    for _, body in ipairs(people()) do
        local studs = (body.position - eye).Magnitude
        if CFG[SHOWN[body.role]] and studs <= CFG.Range then
            M.players += 1
            local bounty = CFG.Bounty and bounties[body.player.UserId]
            draw(body.player, seen, {part = body.root, position = body.position, lift = 3.6, color = TINT[body.role],
                title = string.format("%s [%d]", body.player.DisplayName, studs), detail = bounty and "$" .. tostring(bounty) or "",
                health = CFG.Health and math.clamp(body.hum.Health / math.max(body.hum.MaxHealth, 1), 0, 1) or nil,
                cham = CFG.Chams and body.root and body.model or nil})
        end
    end
    if CFG.Robberies and states then
        local byMarker = {}
        for id, info in ipairs(ROBBERIES) do if info then byMarker[info[2]] = {info[1], states[id]} end end
        for _, part in ipairs(Tags:GetTagged("RobberyMarker")) do
            local info = byMarker[part.Name]
            if info and part:IsA("BasePart") and (info[2] == OPEN or info[2] == STARTED) then
                draw(part, seen, {part = part, position = part.Position, lift = 0, color = info[2] == OPEN and GREEN or YELLOW,
                    title = string.format("%s [%d]", info[1], (part.Position - eye).Magnitude), detail = info[2] == OPEN and "open" or "being robbed"})
            end
        end
    end
    if CFG.Drops then
        for tag, title in pairs({AirDrop = "Airdrop", Briefcase = "Briefcase"}) do
            for _, object in ipairs(Tags:GetTagged(tag)) do
                local part = object:IsDescendantOf(workspace) and object:GetAttribute("BriefcaseCollected") ~= true and tagPart(object)
                if part then
                    draw(object, seen, {part = part, position = part.Position, lift = 3, color = WHITE,
                        title = string.format("%s [%d]", title, (part.Position - eye).Magnitude)})
                end
            end
        end
    end
    for key in pairs(marks) do if not seen[key] then dropMark(key) end end
end
M.updateMarks = updateMarks

-- Vehicle: values in the local packet, put back when a setting returns to normal or you leave ------------
local tuned            -- {packet, fields = {name = {game, ours}}}

local function setField(packet, name, compute)
    local saved = tuned.fields[name]
    if saved and packet[name] ~= saved.ours then saved = nil end      -- the game wrote a new value
    if not saved then saved = {game = packet[name]}; tuned.fields[name] = saved end
    local want = compute(saved.game)
    saved.ours = want
    if packet[name] ~= want then packet[name] = want end
end
local function clearField(packet, name)
    local saved = tuned.fields[name]
    if saved and packet[name] == saved.ours then packet[name] = saved.game end
    tuned.fields[name] = nil
end
local function restoreVehicle()
    if not tuned then return end
    for name in pairs(table.clone(tuned.fields)) do clearField(tuned.packet, name) end
    tuned = nil
end

local function driving()
    local utils = module("vehicle")
    local packet = utils and type(utils.GetLocalVehiclePacket) == "function" and utils.GetLocalVehiclePacket()
    if type(packet) ~= "table" or packet.Passenger then return nil, utils end
    return packet, utils
end

local BIKES = {Motorcycle = true, DuneBuggy = true}
local function vehicleStep()
    local packet = driving()
    if tuned and tuned.packet ~= packet then restoreVehicle() end
    M.vehicle = packet and tostring(packet.Make) or nil
    if not packet then return end
    tuned = tuned or {packet = packet, fields = {}}
    local car, bike, heli = packet.Type == "Chassis", BIKES[packet.Type], packet.Type == "Heli"
    local function field(name, wanted, compute)
        if wanted then setField(packet, name, compute) else clearField(packet, name) end
    end
    local function scale(percent) return function(value) return (value or 1) * percent / 100 end end
    field("EngineSpeedMult", car and CFG.Engine > 100, scale(CFG.Engine))
    -- bikes have no multiplier: drive force is f + GarageEngineSpeed * 1.1 + 1.2 (1071:830)
    local force = bike and type(packet.Config) == "table" and packet.Config.f
    field("GarageEngineSpeed", force and CFG.Engine > 100, function(value)
        local base = force + (value or 0) * 1.1 + 1.2
        return (base * CFG.Engine / 100 - force - 1.2) / 1.1
    end)
    field("TurnSpeed", car and type(packet.TurnSpeed) == "number" and CFG.Steer > 100, scale(CFG.Steer))
    field("GarageBrakes", (car or bike) and CFG.Brakes > 0, function(value) return (value or 0) + CFG.Brakes end)
    -- popped = time since the pop / DisableDuration is under 1 (1070:2768-2785, 1071:722-725)
    field("DisableDuration", (car or bike) and CFG.Tires, function() return 0.01 end)
    field("SpeedMult", heli and CFG.HeliSpeed > 100, scale(CFG.HeliSpeed))
    field("UpMult", heli and CFG.HeliLift > 100, scale(CFG.HeliLift))
end
M.vehicleStep = vehicleStep

local tank             -- {state, real, ours}: real = the last amount the game set itself
local function stopNitro()
    if tank and tank.state.Nitro == tank.ours then tank.state.Nitro = tank.real; tank.state.NitroForceUIUpdate = true end
    tank = nil
end
-- Drive force only needs packet.Nitro (1070:3258, 1071:829); an empty tank ends the boost (0036:1200) and the server
-- sets the tank again after each boost (0036:1127). So keep it full instead of keeping what was left.
local function nitroStep()
    local packet, utils = driving()
    local state = utils and utils.nitroState
    if not (CFG.Nitro and packet and type(state) == "table" and type(state.Nitro) == "number") then stopNitro(); return end
    if not tank then tank = {state = state, real = state.Nitro}
    elseif state.Nitro ~= tank.ours and not packet.Nitro then tank.real = state.Nitro end
    local full = math.max(tonumber(state.NitroLastMax) or 0, 50)
    if state.Nitro < full then state.Nitro = full; state.NitroForceUIUpdate = true end
    tank.ours = state.Nitro
end

-- Character ------------------------------------------------------------------------------------------------
local walking          -- the spring we changed
local function walkStep()
    local util = module("character")
    local spring = util and util.WalkSpeedSpring
    if type(spring) ~= "table" then return end
    local want = CFG.Walk / 100
    if want == 1 and not walking then return end
    if spring.Target ~= want then spring:SetTarget(want) end
    walking = want ~= 1 and spring or nil
end
local function stopWalk()
    if walking then walking:SetTarget(1) end
    walking = nil
end

local fall             -- {utils, original, ours}
local function stopFall()
    if fall and fall.utils.isPointInTag == fall.ours then fall.utils.isPointInTag = fall.original end
    fall = nil
end
local function fallStep()
    if not CFG.NoFall then stopFall(); return end
    local utils = module("tags")
    if fall or not utils or type(utils.isPointInTag) ~= "function" then return end
    local original = utils.isPointInTag
    local function ours(point, tag)
        if CFG.NoFall and not M.closed and (tag == "NoRagdoll" or tag == "NoFallDamage") then return true end
        return original(point, tag)
    end
    utils.isPointInTag = ours
    fall = {utils = utils, original = original, ours = ours}
end

local lasers = {}      -- part -> true: we switched its touch off
local function stopLasers()
    for part in pairs(lasers) do part.CanTouch = true end
    table.clear(lasers)
end
local function laserStep()
    if not CFG.NoLasers then stopLasers(); return end
    for _, part in ipairs(Tags:GetTagged("BarbedWireClient")) do
        if part:IsA("BasePart") and part.CanTouch then lasers[part] = true; part.CanTouch = false end
    end
end

-- Prompts: holds the game's own prompt for its full time ------------------------------------------------------
local GRAB = {"^Grab", "^Collect$", "^Inspect Drawer$", "^Rob$"}
local holding          -- {circle, spec}
local nextPress, tries, lastSpec = 0, 0, nil

local function letGo()
    local h = holding
    holding = nil
    if h and h.circle.Spec == h.spec and h.spec.Pressed then pcall(h.circle.Release) end
end
local function wanted(spec)
    if spec.IsPlayer then return CFG.AutoArrest and spec.ShouldArrest and "arrests" or nil end
    if not CFG.AutoGrab then return nil end
    for _, pattern in ipairs(GRAB) do if string.find(tostring(spec.Name), pattern) then return "grabs" end end
    return nil
end
local function promptStep()
    if not (CFG.AutoGrab or CFG.AutoArrest) then letGo(); return end
    local ui = module("ui")
    local circle = ui and ui.CircleAction
    if type(circle) ~= "table" or type(circle.Press) ~= "function" then return end
    local spec, now = circle.Spec, os.clock()
    if holding and (holding.spec ~= spec or not spec.Pressed) then holding = nil end
    if spec ~= lastSpec then lastSpec, tries = spec, 0 end
    if not spec or spec.Pressed or not spec.Enabled or now < nextPress or UIS:IsKeyDown(Enum.KeyCode.E) then return end
    local kind = wanted(spec)
    if not kind then return end
    tries += 1
    nextPress = now + 0.25 + math.random() * 0.35
    if tries >= 4 then tries = 0; nextPress = now + 8 end      -- full bag or refused: stop asking for a while
    holding = {circle = circle, spec = spec}
    M[kind] += 1
    circle.Press()
end
M.promptStep = promptStep

-- Guns -----------------------------------------------------------------------------------------------------------
local gunSeam          -- {gun, attempt, project, ourAttempt, ourProject}
local firing = false
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true

local function canHit(gun, from, body)
    rayParams.FilterDescendantsInstances = gun.IgnoreList or {LP.Character}      -- own body, gun and vehicle (0654:191-209)
    local hit = workspace:Raycast(from, body.position - from, rayParams)
    return hit == nil or hit.Instance:IsDescendantOf(body.model)
end

local function aimAt(gun, from, root)
    local at, speed = root.Position, gun.Config and gun.Config.BulletSpeed
    if type(speed) ~= "number" then return at end
    local gravity = gun.BulletEmitter and gun.BulletEmitter.GravityVector
    local t = (at - from).Magnitude / speed
    at += root.AssemblyLinearVelocity * t
    t = (at - from).Magnitude / speed
    return at + Vector3.new(0, gravity and -gravity.Y * t * t / 2 or 0, 0)
end

local function target(gun)
    local cam, tip, mine = workspace.CurrentCamera, gun.Tip, sideOf(LP)
    if not cam or not tip or not mine then return nil end
    local from, mouse = tip.Position, UIS:GetMouseLocation()
    local speed = gun.Config and gun.Config.BulletSpeed
    local reach = type(speed) == "number" and speed or 1000        -- bullets live one second (0654:494)
    local near = {}
    for _, body in ipairs(people()) do
        if body.root and sideOf(body.player) ~= mine and (body.role ~= "Prisoner" or CFG.SilentPrisoners)
            and (body.position - from).Magnitude < reach then
            local point, onScreen = cam:WorldToViewportPoint(body.position)
            local off = (Vector2.new(point.X, point.Y) - Vector2.new(mouse.X, mouse.Y)).Magnitude
            if onScreen and off <= CFG.SilentFov then table.insert(near, {off = off, body = body}) end
        end
    end
    table.sort(near, function(a, b) return a.off < b.off end)
    for _, entry in ipairs(near) do
        if not CFG.SilentVisible or canHit(gun, from, entry.body) then return aimAt(gun, from, entry.body.root) end
    end
    return nil
end
M.target = target

local function removeSeam()
    local s = gunSeam
    gunSeam, firing = nil, false
    if not s then return end
    if rawget(s.gun, "_attemptShoot") == s.ourAttempt then rawset(s.gun, "_attemptShoot", nil) end
    if rawget(s.gun, "ProjectMouseLocationToWorld") == s.ourProject then rawset(s.gun, "ProjectMouseLocationToWorld", nil) end
end

local function installSeam(gun)
    local s = {gun = gun, attempt = gun._attemptShoot, project = gun.ProjectMouseLocationToWorld}
    -- only reached inside a shot after the game's own fire checks passed
    function s.ourProject(self, mouse)
        if firing and CFG.Silent and not M.closed and math.random(1, 100) <= CFG.SilentChance then
            local ok, point = pcall(target, self)
            if ok and point then M.shots += 1; return point end
            if not ok then M.aimError = tostring(point) end
        end
        return s.project(self, mouse)
    end
    function s.ourAttempt(self, ...)
        local spring, before = self.SpringCamera, nil
        if CFG.Recoil > 0 and spring then before = select(2, spring:Update()) end
        local spread, config = rawget(self, "BulletSpread"), self.Config
        local trim = CFG.Spread > 0 and config and type(config.BulletSpread) == "number"
        if trim then rawset(self, "BulletSpread", (spread or 0) - config.BulletSpread * CFG.Spread / 100) end
        firing = true
        local result = table.pack(pcall(s.attempt, self, ...))
        firing = false
        if trim then rawset(self, "BulletSpread", spread) end
        if before and result[1] and result[2] == true then spring.v = before + (spring.v - before) * (1 - CFG.Recoil / 100) end
        if not result[1] then error(result[2], 0) end
        return table.unpack(result, 2, result.n)
    end
    rawset(gun, "_attemptShoot", s.ourAttempt)
    rawset(gun, "ProjectMouseLocationToWorld", s.ourProject)
    gunSeam = s
end

local function gunStep()
    if ring then
        ring.Visible = CFG.Silent and CFG.SilentRing and gunSeam ~= nil
        ring.Size = UDim2.fromOffset(CFG.SilentFov * 2, CFG.SilentFov * 2)
        local mouse = UIS:GetMouseLocation()
        ring.Position = UDim2.fromOffset(mouse.X, mouse.Y)
    end
    local items = (CFG.Silent or CFG.Spread > 0 or CFG.Recoil > 0) and module("items")
    local gun = items and items.GetLocalEquipped()
    if type(gun) ~= "table" or gun.Destroyed or not gun.Local or type(gun._attemptShoot) ~= "function"
        or type(gun.ProjectMouseLocationToWorld) ~= "function" then gun = nil end
    if gunSeam and gunSeam.gun ~= gun then removeSeam() end
    if gun and not gunSeam then installSeam(gun) end
end
M.gunStep = gunStep

-- The game's own aim assist, which it only gives to gamepads. It reads this attribute (0716:29, 62, 185).
local lockSet = false
local function scopeStep()
    if CFG.ScopeLock then
        if LP:GetAttribute("AimbotEnabled") ~= true then LP:SetAttribute("AimbotEnabled", true); lockSet = true end
    elseif lockSet then LP:SetAttribute("AimbotEnabled", nil); lockSet = false end
end

-- Lifecycle ---------------------------------------------------------------------------------------------------------
local function release()
    letGo(); removeSeam(); restoreVehicle(); stopWalk(); stopFall(); stopLasers(); stopNitro()
    if lockSet then LP:SetAttribute("AimbotEnabled", nil); lockSet = false end
end

local function panic()
    for key, value in pairs(DEFAULTS) do
        if type(value) == "boolean" then CFG[key] = false end
    end
    for _, key in ipairs({"Engine", "Steer", "HeliSpeed", "HeliLift", "Walk"}) do CFG[key] = 100 end
    for _, key in ipairs({"Brakes", "Spread", "Recoil"}) do CFG[key] = 0 end
    clearMarks(); release()
    if ring then ring.Visible = false end
    saveConfig()
end
M.panic = panic

function M.destroy()
    if M.closed then return end
    M.closed = true; M.ready = false
    if Shell then Shell.W.flush() end
    for _, c in ipairs(conns) do c:Disconnect() end
    release(); clearMarks()
    if layer then layer:Destroy(); layer, screen, ring = nil, nil, nil end
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end

local function guarded(name, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and M.lastError ~= name then M.lastError, M.lastDetail = name, tostring(err); Log.err(name .. ": " .. tostring(err)) end
end

local function boot()
    layer = Instance.new("Folder"); layer.Name = "JB_Esp"; layer.Parent = game:GetService("CoreGui")
    screen = Instance.new("ScreenGui"); screen.Name = "JB_Marks"; screen.IgnoreGuiInset = true
    screen.ResetOnSpawn = false; screen.Parent = layer
    ring = Instance.new("Frame"); ring.AnchorPoint = Vector2.new(0.5, 0.5); ring.BackgroundTransparency = 1
    ring.Visible = false; ring.Parent = screen
    local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(1, 0); corner.Parent = ring
    local stroke = Instance.new("UIStroke"); stroke.Color = RED; stroke.Transparency = 0.5; stroke.Parent = ring

    Shell = Kit.moduleShell({id = "jailbreak", title = "Jailbreak", version = BUILD_VERSION,
        subtitle = "Robberies, players, vehicles and aim", gameId = GAME_ID, placeId = PLACE_ID,
        tabs = {"Map", "Vehicle", "Character", "Combat", "Settings"}, cfg = CFG, save = saveConfig, live = live, conns = conns,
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

    local map = Shell.page("Map")
    W.section(map, "Robberies")
    W.statusRow(map, function() return states and "Open: " .. robberyList(OPEN) or "Waiting for the game" end)
    W.statusRow(map, function() return states and "Being robbed: " .. robberyList(STARTED) or "" end)
    toggle(map, "Robbery markers", "Robberies", "Green is open, yellow is being robbed.")
    toggle(map, "Robbery alerts", "Alerts", "Tells you the moment a robbery opens.")
    toggle(map, "Airdrops and briefcases", "Drops", "Where they are.")
    W.section(map, "Players")
    toggle(map, "Police", "Police", "Blue.")
    toggle(map, "Criminals", "Criminals", "Red.")
    toggle(map, "Prisoners", "Prisoners", "Orange. Players who have not escaped.")
    toggle(map, "Chams", "Chams", "Colors the body, also through walls.")
    toggle(map, "Health bars", "Health", "Health under the name.")
    toggle(map, "Bounty", "Bounty", "The bounty on a criminal.")
    slider(map, "Player range (studs)", "Range")
    W.statusRow(map, function() return string.format("Players shown: %d", M.players) end)

    local car = Shell.page("Vehicle")
    W.section(car, "Cars and bikes")
    slider(car, "Engine power (%)", "Engine")
    slider(car, "Steering, cars only (%)", "Steer")
    slider(car, "Extra brakes", "Brakes")
    toggle(car, "Tires never pop", "Tires", "You keep driving when police shoot or spike your tires.")
    toggle(car, "Endless nitro", "Nitro", "Boost as long as you like, also with an empty tank. The server gets your boost times and can notice.")
    W.section(car, "Helicopters")
    slider(car, "Speed (%)", "HeliSpeed")
    slider(car, "Lift (%)", "HeliLift")
    W.note(car, "100% and 0 are the normal vehicle. Works when you are the driver.")
    W.statusRow(car, function() return M.vehicle and "Driving: " .. M.vehicle or "Not driving" end)

    local body = Shell.page("Character")
    W.section(body, "Movement")
    slider(body, "Walk speed (%)", "Walk")
    W.note(body, "180% is about as fast as the game's own energy drink.")
    toggle(body, "No fall damage", "NoFall", "Long falls do not hurt you or knock you down.")
    toggle(body, "No laser damage", "NoLasers", "Bank and store lasers and barbed wire do not hurt you.")
    W.section(body, "Hands free")
    toggle(body, "Auto grab", "AutoGrab", "Holds E for you on loot, drawers and cash registers, for the normal time.")
    toggle(body, "Auto arrest", "AutoArrest", "Police with handcuffs out: holds E on a criminal next to you.")
    W.statusRow(body, function() return string.format("Grabs tried: %d | arrests tried: %d", M.grabs, M.arrests) end)

    local combat = Shell.page("Combat")
    W.section(combat, "Silent aim")
    toggle(combat, "Silent aim", "Silent", "Your shots go to the closest enemy in the circle. Your view stays still.")
    toggle(combat, "Visible only", "SilentVisible", "Skip enemies behind walls.")
    toggle(combat, "Also prisoners", "SilentPrisoners", "As police, also shoot at prisoners who have not escaped.")
    toggle(combat, "Show circle", "SilentRing", "Draw the aim area.")
    slider(combat, "Circle size (px)", "SilentFov")
    slider(combat, "Hit chance (%)", "SilentChance")
    W.note(combat, "Hitting every shot looks inhuman in a report.")
    W.statusRow(combat, function()
        if not CFG.Silent then return "Silent aim off" end
        return gunSeam and string.format("Shots aimed: %d", M.shots) or "Hold a gun"
    end)
    W.section(combat, "Gun")
    slider(combat, "Less shotgun spread (%)", "Spread")
    slider(combat, "Less recoil (%)", "Recoil")
    toggle(combat, "Scope lock", "ScopeLock", "Your view snaps to an enemy within 100 studs when you aim down sights.")

    local settings = Shell.page("Settings")
    W.section(settings, "Session")
    W.note(settings, "F8 turns everything off. End unloads.")
    W.button(settings, "Panic OFF", "Turn everything off.", panic)

    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then panic() elseif input.KeyCode == Enum.KeyCode.End then M.destroy() end
    end)
    local age = 1
    connect(RunService.RenderStepped, function(dt)
        if M.closed then return end
        guarded("gun", gunStep)
        guarded("move", moveMarks)
        age += dt
        if age < 0.1 then return end
        age = 0
        guarded("marks", updateMarks); guarded("vehicle", vehicleStep); guarded("walk", walkStep)
        guarded("fall", fallStep); guarded("lasers", laserStep); guarded("scope", scopeStep); guarded("prompt", promptStep)
    end)
    connect(RunService.Heartbeat, function() if not M.closed then guarded("nitro", nitroStep) end end)
    G[GKEY] = M; M.ready = true
    Shell.ready()
    local on = {}
    for key, value in pairs(CFG) do
        if value == true then table.insert(on, key)
        elseif type(value) == "number" and LIMITS[key][1] == DEFAULTS[key] and value ~= DEFAULTS[key] then table.insert(on, key .. value) end
    end
    table.sort(on)
    Log.info("boot " .. BUILD_VERSION .. " on=" .. table.concat(on, ","))
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed: " .. tostring(err)); M.destroy(); return end
return M
