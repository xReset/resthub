-- Voxel Wars Hub v2026-12-29.3 (2026-12-29)
-- Changelog: .3 Silent aim now lands: the whole shot is aimed and its spread is cancelled. Soft aim uses the
--   measured mouse scale, follows moving targets and holds through short gaps. Auto shoot, third person, spin.
-- .2 Real players only (bots removed). Chams and outlines, silent aim, recoil reduction, 1:1 scope sensitivity.
-- .1 Enemy ESP, vehicle, mine and airdrop markers, soft aim with bullet drop and lead.
-- Proof: dump 78884249003161/2026-12-29T07-04-21Z (PASS) + read-only live probes 2026-12-29.
--   Enemies: Player.Character in Workspace with a Humanoid. Workspace.BotRigs is ignored on purpose.
--   Vehicles: ReplicatedStorage.Vehicles.Live.V<id> attributes; position is the hull (Pose was up to 3 s old).
--   Walls are real parts in Workspace.VoxelWorld.Boxes, so a plain Raycast sees them (live).
--   Drop: rifles 0620:26-29; snipers and DMRs 0620:44-83, 0462, 0620:16-18; DR27 pistol 0443:143.
--   Shots: every gun calls Voxel.Viewmodel.shotExclude, reads the camera, then calls Voxel.GunRecoil:spreadDir
--   (0482:1125-1150, 0723-0729). Snipers read the camera saved at RenderPriority Camera+6 (0024:1332, 1549).
--   Spread is Random(RecoilSeed + 2^30 + shot number) (0649:135-181, 0680:264-283).
--   Neither table is frozen (live: 1 match each).
--   Mouse: 1 count = MouseSensitivity units, seen by the camera 1 frame later; 0.300 / 0.231 deg per unit at
--   FOV 80, scaled by tan(FOV/2) (live, 4864 frames).
--   Lead: AssemblyLinearVelocity missed by 0.81 studs 0.15 s ahead, a position window by 1.09 (live).
--   Frame order (live): input, bound steps, RenderStepped, deferred work, draw, PreAnimation, Heartbeat.
-- Client checks in this game (0047:2045-3868): highlights on a body or directly in Workspace / PlayerGui,
--   enlarged hitboxes, changed Gravity, WalkSpeed, jump or CameraOffset. None of those are done here.
-- Posture: ESP reads only, drawn in our own CoreGui folder. Soft aim and recoil reduction are mouse input.
--   Silent aim and auto shoot turn the camera for the instant of the shot only, so the direction the server gets is
--   the direction shot; your body and view do not turn with it, and the hit rate itself can still give you away.
--   Spin turns your own character. Third person moves only the drawn camera, and only while a frame is drawn.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-12-29.3"
local G, GKEY = getgenv(), "__VOXEL_WARS_HUB"
local HOST = G.__R3ST_HOST
local GAME_ID, PLACE_ID = 10773416193, 78884249003161
if game.GameId ~= GAME_ID and game.PlaceId ~= PLACE_ID then return end
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local RS = game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("voxel_wars_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end

local DEFAULTS = {EnemyPlayers = true, Teammates = false, Chams = true, Outlines = true, VisibleColor = true,
    ChamFill = 45, Boxes = false, Names = true, HealthBars = true, Weapons = true, ThroughWalls = true, Range = 1500,
    Vehicles = true, Mines = true, Airdrops = true,
    Aim = false, AimKey = "LeftAlt", AimRight = true, AimHead = true, AimVisible = true,
    AimLead = true, AimRing = true, AimFov = 120, AimStrength = 60,
    Silent = false, SilentHead = false, SilentRing = true, SilentFov = 100, SilentChance = 100,
    Recoil = 0, ScopeSens = false,
    AutoShoot = false, AutoFov = 60, AutoRange = 400,
    ThirdPerson = false, ThirdDistance = 9, Spin = false, SpinSpeed = 1080}
local LIMITS = {Range = {100, 3000, 50}, ChamFill = {0, 100, 5}, AimFov = {20, 500, 10}, AimStrength = {5, 100, 5},
    SilentFov = {20, 500, 10}, SilentChance = {5, 100, 5}, Recoil = {0, 100, 5},
    AutoFov = {5, 90, 5}, AutoRange = {50, 1500, 50}, ThirdDistance = {4, 20, 1}, SpinSpeed = {180, 3600, 90}}
local CFG = table.clone(DEFAULTS)
local FILE = "voxel_wars_hub_config.json"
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
    players = 0, vehicles = 0, hazards = 0, targeting = false, silentShots = 0, silentHits = 0, shotMiss = nil}
local conns, live = {}, {}
local Shell, layer, ring, silentRing
local function saveConfig()
    local ok, err = pcall(function() writefile(FILE, Http:JSONEncode(CFG)) end)
    if not ok then Log.err("config save failed"); return false, tostring(err) end
    return true
end
local function connect(signal, fn) local c = signal:Connect(fn); table.insert(conns, c); return c end

-- Who is an enemy ----------------------------------------------------------------
local SKY_Y = 5000

local function myTeam()
    local team = LP.Team
    return team and not LP.Neutral and team.Name or nil
end

local function isEnemy(team, mine)
    if mine == nil then return true end
    local gameFolder = RS:FindFirstChild("Game")
    return team ~= mine or (gameFolder ~= nil and gameFolder:GetAttribute("GunGame") == true)
end

-- One record per living body: {model, root, name, enemy, protected, hp, max, gun}
local function bodies()
    local out, mine = {}, myTeam()
    for _, player in ipairs(Players:GetPlayers()) do
        local model = player ~= LP and player.Character
        local hum = model and model.Parent and model:FindFirstChildOfClass("Humanoid")
        local root = model and model:FindFirstChild("HumanoidRootPart")
        -- no team = still in the sky lobby
        if hum and root and player.Team and hum.Health > 0 and root.Position.Y < SKY_Y then
            local tool = model:FindFirstChildOfClass("Tool")
            table.insert(out, {model = model, root = root, name = player.DisplayName,
                enemy = isEnemy(player.Team.Name, mine), protected = model:GetAttribute("Protected") == true,
                hp = hum.Health, max = hum.MaxHealth, gun = tool and tool.Name or nil})
        end
    end
    return out
end
M.listBodies = bodies

-- Drawing: billboards in our own CoreGui folder ------------------------------------
local RED, BLUE = Color3.fromRGB(255, 70, 70), Color3.fromRGB(90, 160, 255)
local ORANGE = Color3.fromRGB(255, 215, 60)
local GREY, AMBER, WHITE = Color3.fromRGB(170, 170, 170), Color3.fromRGB(255, 190, 70), Color3.fromRGB(255, 255, 255)
local marks = {}       -- instance -> entry

local function newLabel(parent, y)
    local label = Instance.new("TextLabel")
    label.Position = UDim2.fromOffset(0, y); label.Size = UDim2.new(1, 0, 0, 14)
    label.BackgroundTransparency = 1; label.Font = Enum.Font.GothamBold; label.TextSize = 12
    label.TextStrokeColor3 = Color3.new(0, 0, 0); label.TextStrokeTransparency = 0.3
    label.Parent = parent
    return label
end

local function newMark(withBox)
    local e = {}
    e.tag = Instance.new("BillboardGui"); e.tag.Size = UDim2.fromOffset(220, 38)
    e.title = newLabel(e.tag, 0); e.detail = newLabel(e.tag, 13)
    e.detail.TextColor3 = WHITE
    e.back = Instance.new("Frame"); e.back.Position = UDim2.new(0.5, -30, 0, 30); e.back.Size = UDim2.fromOffset(60, 4)
    e.back.BackgroundColor3 = Color3.new(0, 0, 0); e.back.BorderSizePixel = 0; e.back.Parent = e.tag
    e.bar = Instance.new("Frame"); e.bar.BorderSizePixel = 0; e.bar.Parent = e.back
    e.tag.Parent = layer
    if withBox then
        e.box = Instance.new("BillboardGui"); e.box.Size = UDim2.fromScale(4.4, 6.2)
        local frame = Instance.new("Frame"); frame.Size = UDim2.new(1, -4, 1, -4); frame.Position = UDim2.fromOffset(2, 2)
        frame.BackgroundTransparency = 1; frame.Parent = e.box
        e.stroke = Instance.new("UIStroke"); e.stroke.Thickness = 1.5; e.stroke.Parent = frame
        e.box.Parent = layer
        -- lives in our folder, never on the body
        e.glow = Instance.new("Highlight"); e.glow.Parent = layer
    end
    return e
end
local function dropMark(key)
    local e = marks[key]
    if not e then return end
    e.tag:Destroy(); if e.box then e.box:Destroy(); e.glow:Destroy() end
    marks[key] = nil
end
local function clearMarks() for key in pairs(marks) do dropMark(key) end end

local function setText(label, text) if label.Text ~= text then label.Text = text end end

local function draw(key, seen, o)
    local e = marks[key] or newMark(o.box ~= nil)
    marks[key] = e; seen[key] = true
    e.tag.Adornee = o.part; e.tag.AlwaysOnTop = CFG.ThroughWalls
    e.tag.StudsOffsetWorldSpace = o.offset
    setText(e.title, o.title); e.title.TextColor3 = o.color
    setText(e.detail, o.detail)
    e.back.Visible = o.health ~= nil
    if o.health then
        e.bar.Size = UDim2.fromScale(o.health, 1)
        e.bar.BackgroundColor3 = Color3.fromRGB(255 * (1 - o.health), 255 * o.health, 40)
    end
    if e.box then
        e.box.Adornee = o.part; e.box.AlwaysOnTop = CFG.ThroughWalls
        e.box.Enabled = o.box == true; e.stroke.Color = o.color
        local glow = e.glow
        glow.Adornee = key; glow.Enabled = CFG.Chams or CFG.Outlines
        glow.DepthMode = CFG.ThroughWalls and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
        glow.FillColor = o.color; glow.FillTransparency = CFG.Chams and 1 - CFG.ChamFill / 100 or 1
        glow.OutlineColor = CFG.Chams and WHITE or o.color; glow.OutlineTransparency = CFG.Outlines and 0 or 1
    end
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
local function canSee(eye, point, model)
    rayParams.FilterDescendantsInstances = {LP.Character or model, workspace.CurrentCamera, model}
    return workspace:Raycast(eye, point - eye, rayParams) == nil
end

local current = {}     -- last body list, shared with the aim step

local function drawBodies(eye, seen)
    M.players = 0
    for _, body in ipairs(current) do
        if body.enemy then M.players += 1 end
        local wanted
        if body.enemy then wanted = CFG.EnemyPlayers else wanted = CFG.Teammates end
        local studs = (body.root.Position - eye).Magnitude
        if wanted and studs <= CFG.Range and (CFG.Chams or CFG.Outlines or CFG.Boxes or CFG.Names or CFG.HealthBars or CFG.Weapons) then
            local color = body.protected and GREY or body.enemy and RED or BLUE
            if color == RED and CFG.VisibleColor then
                local head = body.model:FindFirstChild("Head") or body.root
                if canSee(eye, head.Position, body.model) or canSee(eye, body.root.Position, body.model) then color = ORANGE end
            end
            draw(body.model, seen, {part = body.root, box = CFG.Boxes, offset = Vector3.new(0, 4.6, 0), color = color,
                title = CFG.Names and string.format("%s [%dm]", body.name, studs * 0.28 + 0.5) or "",
                detail = body.protected and "spawn protected" or CFG.Weapons and body.gun or "",
                health = CFG.HealthBars and body.hp and body.max > 0 and math.clamp(body.hp / body.max, 0, 1) or nil})
        end
    end
end

local function hullPart(name)
    for _, folderName in ipairs({"VehicleHulls", "Helicopters"}) do
        local folder = workspace:FindFirstChild(folderName)
        local hull = folder and folder:FindFirstChild(name)
        local part = hull and hull:FindFirstChildWhichIsA("BasePart", true)
        if part then return part end
    end
    return nil
end

local function drawVehicles(eye, seen)
    M.vehicles = 0
    if not CFG.Vehicles then return end
    local vehicles = RS:FindFirstChild("Vehicles")
    local folder, mine = vehicles and vehicles:FindFirstChild("Live"), myTeam()
    for _, row in ipairs(folder and folder:GetChildren() or {}) do
        local crew, health = row:GetAttribute("Crew"), row:GetAttribute("Health")
        -- Crew is the team sitting in it; an empty vehicle is no threat
        if type(crew) == "string" and crew ~= "" and row:GetAttribute("Wrecked") ~= true
            and isEnemy(crew, mine) then
            local part = hullPart(row.Name)
            local studs = part and (part.Position - eye).Magnitude or math.huge
            if studs <= CFG.Range then
                M.vehicles += 1
                draw(row, seen, {part = part, offset = Vector3.new(0, 8, 0), color = AMBER,
                    title = string.format("%s [%dm]", tostring(row:GetAttribute("Model")), studs * 0.28 + 0.5), detail = "",
                    health = type(health) == "number" and math.clamp(health, 0, 1) or nil})
            end
        end
    end
end

local HAZARDS = {VoxelLandmines = "Mine", VoxelClaymores = "Claymore", VoxelC4 = "C4"}

local function drawHazards(eye, seen)
    M.hazards = 0
    if CFG.Mines then
        for folderName, title in pairs(HAZARDS) do
            local folder = workspace:FindFirstChild(folderName)
            local spots, friendly = {}, {}
            for _, part in ipairs(folder and folder:GetDescendants() or {}) do
                -- spare parts wait at Y=-10000; MarkAnchor carries the game's own friendly sign
                if part:IsA("BasePart") and part.Position.Y > -1000 then
                    if part.Name == "MarkAnchor" then table.insert(friendly, part.Position)
                    elseif part.Name ~= "Laser" then table.insert(spots, part) end
                end
            end
            local drawn = {}
            for _, part in ipairs(spots) do
                local at, skip = part.Position, false
                for _, pos in ipairs(friendly) do if (pos - at).Magnitude < 5 then skip = true end end
                for _, pos in ipairs(drawn) do if (pos - at).Magnitude < 3 then skip = true end end
                if not skip and (at - eye).Magnitude <= 300 then
                    table.insert(drawn, at); M.hazards += 1
                    draw(part, seen, {part = part, offset = Vector3.new(0, 1.5, 0), color = AMBER, detail = "",
                        title = string.format("%s [%dm]", title, (at - eye).Magnitude * 0.28 + 0.5)})
                end
            end
        end
    end
    local drops = CFG.Airdrops and workspace:FindFirstChild("Airdrops")
    for _, crate in ipairs(drops and drops:GetChildren() or {}) do
        local part = crate:IsA("BasePart") and crate or crate:FindFirstChildWhichIsA("BasePart", true)
        if part then
            draw(crate, seen, {part = part, offset = Vector3.new(0, 4, 0), color = WHITE, detail = "",
                title = string.format("Airdrop [%dm]", (part.Position - eye).Magnitude * 0.28 + 0.5)})
        end
    end
end

local function updateEsp()
    current = bodies()
    local cam, seen = workspace.CurrentCamera, {}
    if cam and layer then
        local eye = cam.CFrame.Position
        drawBodies(eye, seen); drawVehicles(eye, seen); drawHazards(eye, seen)
    end
    for key in pairs(marks) do if not seen[key] then dropMark(key) end end
end
M.updateEsp = updateEsp

-- Ballistics: the game's own formulas, copied as plain math (0620.lua) ----------------
local SNIPERS = {RX10 = {2300, 0.0014}, SC11 = {2300, 0.0014}, VX50 = {1700, 0.0008}, Sniper = {2150, 0.0014}}
local RIFLES = {RifleClient = true, ARClient = true}
local DMRS = {DMRClient = true, DMRFamilyClient = true}
local GRAVITY, SNIPER_ZERO, DMR_SPEED = 49, 250, 2600

local function flight(distance, speed, drag) return (math.exp(drag * distance) - 1) / (drag * speed) end
local function fall(t, speed, drag, gravity)
    local k = drag * speed
    return (gravity or GRAVITY) * (t * t / 4 + (k * t - math.log(1 + k * t)) / (2 * k * k))
end

-- Returns how far above the target to aim, and the bullet's travel time.
local function ballistics(tool, distance)
    if not tool then return 0, 0 end
    local sniper = SNIPERS[tool.Name]
    if sniper then
        local speed, drag = sniper[1], sniper[2]
        local t = flight(distance, speed, drag)
        local zero = fall(flight(SNIPER_ZERO, speed, drag), speed, drag) / SNIPER_ZERO
        return fall(t, speed, drag) - zero * distance, t
    end
    if tool.Name == "DR27" then   -- 0443.lua:143
        local t = flight(distance, 850, 0.0006)
        return fall(t, 850, 0.0006, 36) - fall(flight(100, 850, 0.0006), 850, 0.0006, 36) / 100 * distance, t
    end
    for _, child in ipairs(tool:GetChildren()) do
        if RIFLES[child.Name] then
            return math.max(0, 49 / (2 * 1800 * 1800) * (distance * distance - 100 * distance)), 0
        elseif DMRS[child.Name] then
            return 0, distance / (tool.Name == "QS9" and DMR_SPEED * 0.85 or DMR_SPEED)   -- 0416.lua:153-159
        end
    end
    return 0, 0
end
M.ballistics = ballistics

-- Targets ----------------------------------------------------------------------------
-- first choice, then what else may stick out of cover
local PARTS = {"Head", "UpperTorso", "LowerTorso", "RightUpperArm", "LeftUpperArm", "RightUpperLeg", "LeftUpperLeg",
    "RightLowerArm", "LeftLowerArm", "RightLowerLeg", "LeftLowerLeg"}
local seenPart = setmetatable({}, {__mode = "k"})   -- model -> {t, part, head}
local locked                                        -- {body, part, seen}: soft aim target kept while the key is down

local function wrap(degrees) return (degrees + 180) % 360 - 180 end
local function angles(direction)   -- up, left
    return math.deg(math.asin(math.clamp(direction.Y, -1, 1))), math.deg(math.atan2(-direction.X, -direction.Z))
end
local function between(a, b) return math.deg(math.acos(math.clamp(a:Dot(b), -1, 1))) end
local function pixelsToDegrees(cam, pixels)
    return math.deg(math.atan(pixels / (cam.ViewportSize.Y / 2) * math.tan(math.rad(cam.FieldOfView) / 2)))
end

local function alive(body)
    local hum = body.enemy and not body.protected and body.model.Parent and body.model:FindFirstChildOfClass("Humanoid")
    return hum and hum.Health > 0 and body.model:GetAttribute("Protected") ~= true and hum or nil
end

local function visiblePart(eye, body, head)
    local now, c = os.clock(), seenPart[body.model]
    if c and c.head == head and now - c.t < 0.05 and (not c.part or c.part.Parent) then return c.part end
    local found
    local first = body.model:FindFirstChild(head and "Head" or "UpperTorso")
    if first and canSee(eye, first.Position, body.model) then found = first end
    if not found then
        for _, name in ipairs(PARTS) do
            local part = body.model:FindFirstChild(name)
            if part and part ~= first and canSee(eye, part.Position, body.model) then found = part; break end
        end
    end
    seenPart[body.model] = {t = now, part = found, head = head}
    return found
end

-- The point to shoot at so the bullet meets this part.
local function aimPoint(eye, part, body, tool, lead)
    local point = part.Position
    if not lead then return point end
    local lift, t = ballistics(tool, (point - eye).Magnitude)
    local velocity = body.root.AssemblyLinearVelocity
    if velocity.Magnitude > 150 then velocity = Vector3.zero end
    return point + velocity * t + Vector3.new(0, lift, 0)
end

-- o = {degrees, head, visible, lead, range}. The enemy closest to the crosshair: point, body, part.
local function closest(cam, tool, o)
    local eye, look = cam.CFrame.Position, cam.CFrame.LookVector
    local best, bestPoint, bestBody, bestPart
    for _, body in ipairs(current) do
        local first = alive(body) and body.model:FindFirstChild(o.head and "Head" or "UpperTorso")
        if first and (first.Position - eye).Magnitude <= (o.range or math.huge) then
            local off = between(look, (first.Position - eye).Unit)
            if off <= o.degrees + 3 and (not best or off < best + 3) then
                local part = first
                if o.visible then part = visiblePart(eye, body, o.head) end
                if part then
                    local point = aimPoint(eye, part, body, tool, o.lead)
                    off = between(look, (point - eye).Unit)
                    if off <= o.degrees and (not best or off < best) then
                        best, bestPoint, bestBody, bestPart = off, point, body, part
                    end
                end
            end
        end
    end
    return bestPoint, bestBody, bestPart
end

local function heldTool()
    local character = LP.Character
    return character and character:FindFirstChildOfClass("Tool")
end

local function aimHeld()
    if CFG.AimRight and UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then return true end
    local found, key = pcall(function() return Enum.KeyCode[CFG.AimKey] end)
    return found and key ~= nil and UIS:IsKeyDown(key)
end

-- the game holds the mouse: in a match, not in a menu
local function playing()
    return UIS.MouseBehavior == Enum.MouseBehavior.LockCenter and not UIS:GetFocusedTextBox()
end
local function inControl() return type(mousemoverel) == "function" and playing() end

-- Mouse: degrees in, mouse counts out ----------------------------------------------------
local HIP_TAN = math.tan(math.rad(40))
local restX, restY = 0, 0
local userSettings

local function turn(cam, right, up)
    local sens, invert = 0.04, 1
    pcall(function()
        userSettings = userSettings or getfenv().UserSettings():GetService("UserGameSettings")
        sens, invert = userSettings.MouseSensitivity, userSettings:GetCameraYInvertValue()
    end)
    local scale = sens * UIS.MouseDeltaSensitivity * math.tan(math.rad(cam.FieldOfView) / 2) / HIP_TAN
    scale = math.max(scale, 1e-6)
    local x = math.clamp(right / (0.300 * scale) + restX, -4000, 4000)
    local y = math.clamp(-up / (0.231 * scale) * invert + restY, -4000, 4000)
    local wholeX, wholeY = math.round(x), math.round(y)
    restX, restY = x - wholeX, y - wholeY
    if wholeX ~= 0 or wholeY ~= 0 then mousemoverel(wholeX, wholeY) end
end

-- The gun code ---------------------------------------------------------------------------
local seam             -- {recoil, view, spreadDir, step, exclude, ourSpread, ourStep, ourExclude}
local seamRetry = 0
local kick = {gun = nil, t = 0, camPitch = 0, camYaw = 0, roll = 0, baked = 0}   -- newest state of the gun in hand
local rolled = {gun = nil, shot = -1, hit = false}
local opened           -- {cam, saved}: camera turned to the target for a shot
local shotWant         -- {t, direction, hum}: where the next bullet should go
local waiting = {}     -- shots whose damage we are watching for
local firing = false   -- auto shoot holds the trigger
local lastSide, lastCone = {}, {}   -- gun name -> values of its last shot

local function activeGun()
    return kick.gun and os.clock() - kick.t < 0.1 and kick.gun or nil
end
local function isSniper(tool) return tool ~= nil and SNIPERS[tool.Name] ~= nil end

-- The game's own spread, as plain math (0680:264).
local SPREAD_SALT = 1073741824
local function spreadOf(direction, cone, side, seed, shot)
    local rng = Random.new(seed + SPREAD_SALT + shot)
    local tilt = math.rad(cone) * math.sqrt(rng:NextNumber())
    local yaw = 0
    if side > 0 then yaw = math.rad(side) * (rng:NextNumber() - rng:NextNumber()) end
    return (CFrame.lookAt(Vector3.zero, direction) * CFrame.Angles(0, yaw, 0)
        * CFrame.Angles(0, 0, rng:NextNumber() * math.pi * 2) * CFrame.Angles(tilt, 0, 0)).LookVector
end
M.spreadOf = spreadOf

-- The direction to look in so that this shot, after its spread, flies along `want`.
local function cancelSpread(want, gun, tool)
    local seed = LP:GetAttribute("RecoilSeed")
    if type(seed) ~= "number" then return want end
    local cone = lastCone[gun.name]
    local view = seam and rawget(seam.view, "current")
    -- a shotgun's error cone is not the one its sight shows
    if not tool:FindFirstChild("ShotgunClient") and type(view) == "table" and type(rawget(view, "cone")) == "function" then
        local ok, value = pcall(view.cone)
        if ok and type(value) == "number" then cone = value end
    end
    if not cone then return want end
    local look = want
    for _ = 1, 4 do
        local got = spreadOf(look, cone, lastSide[gun.name] or 0, seed, gun.shots + 1)
        look = (look + (want - got)).Unit
    end
    return look
end

local function closeShot()
    local o = opened
    opened = nil
    if o then o.cam.CFrame = o.saved end
end

-- Turn the camera so the next shot meets a target. Only for the moment the gun reads it.
local function openShot()
    if opened or M.closed or not (CFG.Silent or firing) then return end
    local gun, tool, cam = activeGun(), heldTool(), workspace.CurrentCamera
    if not gun or not tool or not cam or not playing() then return end
    if not firing then
        if rolled.gun ~= gun or rolled.shot ~= gun.shots then
            rolled.gun, rolled.shot, rolled.hit = gun, gun.shots, math.random(1, 100) <= CFG.SilentChance
        end
        if not rolled.hit then return end
    end
    local point, body = closest(cam, tool, {degrees = firing and CFG.AutoFov or pixelsToDegrees(cam, CFG.SilentFov),
        range = firing and CFG.AutoRange or nil, head = CFG.SilentHead, visible = true, lead = true})
    if not point then return end
    local eye = cam.CFrame.Position
    local want = (point - eye).Unit
    local frame = CFrame.lookAt(eye, eye + cancelSpread(want, gun, tool))
    if not isSniper(tool) then
        -- the gun removes the drawn kick and adds its own recoil: do the reverse first
        frame = frame * CFrame.Angles(math.rad(gun.pitch or 0), math.rad(gun.yaw or 0), 0):Inverse()
            * CFrame.Angles(math.rad(kick.camPitch), math.rad(kick.camYaw), 0) * CFrame.Angles(0, 0, math.rad(kick.roll))
    end
    shotWant = {t = os.clock(), direction = want, hum = alive(body)}
    opened = {cam = cam, saved = cam.CFrame}
    cam.CFrame = frame
    task.defer(closeShot)   -- if the gun stops halfway, the view is still put back before the draw
end

local function shotFired(gun, cone, side, result)
    lastCone[gun.name], lastSide[gun.name] = cone, side or 0
    local want = shotWant
    if not want then return end
    shotWant = nil
    if os.clock() - want.t > 0.1 then return end
    M.silentShots += 1
    M.shotMiss = between(want.direction, result)
    if want.hum then table.insert(waiting, {hum = want.hum, health = want.hum.Health, t = os.clock()}) end
    if M.silentShots <= 5 or M.silentShots % 50 == 0 then
        Log.info(string.format("aimed shot %d: %s cone=%.2f off by %.3f deg, hits seen %d", M.silentShots,
            tostring(gun.name), cone or 0, M.shotMiss, M.silentHits))
    end
end

local function hitStep()
    for i = #waiting, 1, -1 do
        local shot = waiting[i]
        if shot.hum.Health < shot.health then
            -- one drop in health can only prove one shot
            M.silentHits += 1
            for _, other in ipairs(waiting) do if other.hum == shot.hum then other.health = shot.hum.Health end end
            table.remove(waiting, i)
        elseif os.clock() - shot.t > 1 then table.remove(waiting, i) end
    end
end

local function findSeam()
    if type(getgc) ~= "function" then return nil end
    local recoil, view
    for _, t in ipairs(getgc(true)) do
        if type(t) == "table" and not table.isfrozen(t) then
            if type(rawget(t, "spreadDir")) == "function" and type(rawget(t, "kickScale")) == "function"
                and type(rawget(t, "patternRng")) == "function" and type(rawget(t, "step")) == "function" then recoil = t
            elseif type(rawget(t, "shotExclude")) == "function" and type(rawget(t, "setFilter")) == "function" then view = t end
        end
    end
    return recoil, view
end

local function install()
    local recoil, view = findSeam()
    if not (recoil and view) then return end
    local s = {recoil = recoil, view = view, spreadDir = rawget(recoil, "spreadDir"), step = rawget(recoil, "step"),
        exclude = rawget(view, "shotExclude")}
    s.ourExclude = function(...)
        pcall(openShot)
        return s.exclude(...)
    end
    s.ourSpread = function(gun, direction, cone, side)
        pcall(closeShot)   -- the gun has read the camera by now
        local result = s.spreadDir(gun, direction, cone, side)
        pcall(shotFired, gun, cone, side, result)
        return result
    end
    s.ourStep = function(gun, ...)
        local cam = workspace.CurrentCamera
        local before = cam and angles(cam.CFrame.LookVector) or 0
        local pitch, yaw, roll = s.step(gun, ...)
        if kick.gun ~= gun then kick.gun, kick.baked = gun, 0 end
        -- the game moves part of a long burst into the camera itself
        kick.baked += cam and angles(cam.CFrame.LookVector) - before or 0
        kick.camPitch, kick.camYaw, kick.roll, kick.t = pitch or 0, yaw or 0, roll or 0, os.clock()
        return pitch, yaw, roll
    end
    recoil.spreadDir, recoil.step, view.shotExclude = s.ourSpread, s.ourStep, s.ourExclude
    seam = s
    Log.info("gun code found")
end

local function removeSeam()
    local s = seam
    if not s then return end
    closeShot()
    seam = nil; kick.gun = nil
    -- only undo what is still ours
    if rawget(s.recoil, "spreadDir") == s.ourSpread then s.recoil.spreadDir = s.spreadDir end
    if rawget(s.recoil, "step") == s.ourStep then s.recoil.step = s.step end
    if rawget(s.view, "shotExclude") == s.ourExclude then s.view.shotExclude = s.exclude end
end

local function seamStep(dt)
    if silentRing then
        silentRing.Visible = CFG.Silent and CFG.SilentRing
        silentRing.Size = UDim2.fromOffset(CFG.SilentFov * 2, CFG.SilentFov * 2)
    end
    if not (CFG.Silent or CFG.AutoShoot or CFG.Aim or CFG.Recoil > 0) then removeSeam(); seamRetry = 0; return end
    if seam then return end
    seamRetry -= dt
    if seamRetry <= 0 and heldTool() then seamRetry = 5; install() end
end

-- Snipers shoot along the camera they saved at Camera+6, so turn it around that step only.
local function scopeOpen() if isSniper(heldTool()) then openShot() end end

-- Auto shoot: pulls the trigger of the tool in hand; the shot itself is aimed by openShot -----
local trigger          -- {tool, t}: pressed since
local releasedAt = 0
local function letGo()
    if trigger then
        local tool = trigger.tool
        trigger = nil; releasedAt = os.clock()
        pcall(function() tool:Deactivate() end)
    end
    firing = false
end

local function autoStep()
    local tool, cam = heldTool(), workspace.CurrentCamera
    local gun = activeGun()
    if not (CFG.AutoShoot and seam and gun and tool and cam and playing()) or (trigger and trigger.tool ~= tool)
        or tool:GetAttribute("Ammo") == 0 or UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then letGo(); return end
    local target = closest(cam, tool, {degrees = CFG.AutoFov, range = CFG.AutoRange, head = CFG.SilentHead, visible = true, lead = true})
    if not target then letGo(); return end
    firing = true
    -- press and release, so single-shot guns fire again too; the game keeps each gun's own fire rate
    if trigger then
        if os.clock() - trigger.t > 0.08 then
            local held = trigger.tool
            trigger = nil; releasedAt = os.clock()
            held:Deactivate()
        end
    elseif os.clock() - releasedAt > 0.02 and (not isSniper(tool) or shotWant) then
        trigger = {tool = tool, t = os.clock()}
        tool:Activate()
    end
end

-- Where the next bullet goes: the camera without the drawn kick, plus the gun's own recoil.
local function bulletAngles(cam)
    local up, left = angles(cam.CFrame.LookVector)
    local gun = activeGun()
    if gun and not isSniper(heldTool()) then up += (gun.pitch or 0) - kick.camPitch; left += (gun.yaw or 0) - kick.camYaw end
    return up, left
end

-- Scope sensitivity ------------------------------------------------------------------------
local hipFov = 80
local scoped, baseSens   -- the value we wrote, and the game's own value

local function restoreSens()
    if scoped and math.abs(UIS.MouseDeltaSensitivity - scoped) < 1e-3 then UIS.MouseDeltaSensitivity = baseSens end
    scoped = nil
end

local function scopeStep()
    local cam = workspace.CurrentCamera
    if not cam then return end
    local fov = cam.FieldOfView
    if fov >= 65 and not UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then hipFov = fov end
    local ratio = math.tan(math.rad(hipFov) / 2) / math.tan(math.rad(fov) / 2)
    if not CFG.ScopeSens or ratio < 1.03 or UIS.MouseBehavior ~= Enum.MouseBehavior.LockCenter then restoreSens(); return end
    local now = UIS.MouseDeltaSensitivity
    if not scoped or math.abs(now - scoped) >= 1e-3 then baseSens = now end   -- first time, or the game changed it
    local want = math.clamp(baseSens * ratio, 0.01, 10)
    if not scoped or math.abs(want - now) > 1e-3 then UIS.MouseDeltaSensitivity = want; scoped = want end
end

-- Soft aim ---------------------------------------------------------------------------------
local HOLD = 0.35      -- seconds a target may be covered before we let go
local track            -- {part, up, left, moveUp, moveLeft}: how the target moves across the view

local function pick(cam)
    local tool, eye = heldTool(), cam.CFrame.Position
    local degrees, now = pixelsToDegrees(cam, CFG.AimFov), os.clock()
    if locked and alive(locked.body) and locked.part.Parent then
        local part = locked.part
        if CFG.AimVisible then
            local shown = visiblePart(eye, locked.body, CFG.AimHead)
            if shown then
                locked.seen = now
                -- change body part only when the old one stays covered, or the better one stays open
                if shown == part then locked.other = nil
                elseif locked.other ~= shown then locked.other, locked.otherAt = shown, now
                elseif now - locked.otherAt > 0.08 then locked.part, part, locked.other = shown, shown, nil end
            end
        else locked.seen = now end
        local point = aimPoint(eye, part, locked.body, tool, CFG.AimLead)
        if now - locked.seen < HOLD and between(cam.CFrame.LookVector, (point - eye).Unit) <= degrees * 1.6 then
            return point, part
        end
    end
    locked = nil
    local point, body, part = closest(cam, tool, {degrees = degrees, head = CFG.AimHead, visible = CFG.AimVisible, lead = CFG.AimLead})
    if point then locked = {body = body, part = part, seen = now} end
    return point, part
end
M.pick = pick

local function aimStep(dt)
    M.targeting = false
    if ring then
        ring.Visible = CFG.Aim and CFG.AimRing
        ring.Size = UDim2.fromOffset(CFG.AimFov * 2, CFG.AimFov * 2)
    end
    local cam = workspace.CurrentCamera
    if not (CFG.Aim and cam and inControl() and aimHeld()) then locked, track = nil, nil; return end
    local point, part = pick(cam)
    if not point then track = nil; return end
    M.targeting = true
    local wantUp, wantLeft = angles((point - cam.CFrame.Position).Unit)
    local moveUp, moveLeft = 0, 0
    if track and track.part == part then
        -- keep pace with the target, then close the rest of the gap
        moveUp = track.moveUp + ((wantUp - track.up) - track.moveUp) * 0.5
        moveLeft = track.moveLeft + (wrap(wantLeft - track.left) - track.moveLeft) * 0.5
    end
    track = {part = part, up = wantUp, left = wantLeft, moveUp = moveUp, moveLeft = moveLeft}
    local follow = math.min(1, CFG.AimStrength / 70)
    local up, left = bulletAngles(cam)
    local alpha = math.min(1 - math.exp(-dt * CFG.AimStrength * 0.9), 0.8)
    turn(cam, -(wrap(wantLeft - left) * alpha + math.clamp(moveLeft, -3, 3) * follow),
        (wantUp - up) * alpha + math.clamp(moveUp, -3, 3) * follow)
end
M.aimStep = aimStep

-- Recoil reduction: pull the mouse against the kick, and give it back as the gun settles --------
local pulled = {gun = nil, up = 0, left = 0}
local function recoilStep()
    local gun, cam = activeGun(), workspace.CurrentCamera
    if CFG.Recoil <= 0 or not gun or not cam or not inControl() then pulled.gun = nil; return end
    if pulled.gun ~= gun then pulled.gun, pulled.up, pulled.left = gun, 0, 0; kick.baked = 0 end
    local pitch, yaw = gun.pitch or 0, gun.yaw or 0
    if pitch == 0 and yaw == 0 and (gun.age or 1) > 0.5 then pulled.up, pulled.left, kick.baked = 0, 0, 0; return end
    local wantUp, wantLeft = (pitch + kick.baked) * CFG.Recoil / 100, yaw * CFG.Recoil / 100
    -- soft aim on a target already corrects the bullet direction
    if not M.targeting then turn(cam, wantLeft - pulled.left, pulled.up - wantUp) end
    pulled.up, pulled.left = wantUp, wantLeft
end

-- Third person: the camera is moved back for the draw only, so the game always works in first person ----
local viewSaved        -- {cam, saved}
local shown = {}       -- part -> LocalTransparencyModifier before we changed it
local shownAt, viewParts = 0, {}
local third = false

local function viewBack()
    local v = viewSaved
    viewSaved = nil
    if v then v.cam.CFrame = v.saved end
end

local function hideBody()
    if not third then return end
    third = false; shownAt = 0
    for part, value in pairs(shown) do part.LocalTransparencyModifier = value end
    shown, viewParts = {}, {}
end

local function thirdStep()
    local cam, character = workspace.CurrentCamera, LP.Character
    local hum = character and character:FindFirstChildOfClass("Humanoid")
    if M.closed or not CFG.ThirdPerson or not cam or viewSaved or not hum or hum.Health <= 0 or hum.SeatPart
        or cam.CameraSubject ~= hum or cam.CameraType ~= Enum.CameraType.Custom
        or LP.CameraMode ~= Enum.CameraMode.LockFirstPerson
        or UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then hideBody(); return end
    third = true
    if os.clock() - shownAt > 0.25 then
        shownAt, viewParts = os.clock(), {}
        for _, part in ipairs(character:GetDescendants()) do
            if part:IsA("BasePart") then viewParts[part] = 0 end
        end
        for _, model in ipairs(cam:GetChildren()) do
            if model.Name == "ViewModel" then
                for _, part in ipairs(model:GetDescendants()) do if part:IsA("BasePart") then viewParts[part] = 1 end end
            end
        end
    end
    for part, value in pairs(viewParts) do
        if part.LocalTransparencyModifier ~= value then
            if shown[part] == nil then shown[part] = part.LocalTransparencyModifier end
            part.LocalTransparencyModifier = value
        end
    end
    local eye = cam.CFrame
    local back = (eye * CFrame.new(2, 1, CFG.ThirdDistance)).Position - eye.Position
    rayParams.FilterDescendantsInstances = {character, cam}
    local wall = workspace:Raycast(eye.Position, back, rayParams)
    if wall then back = back.Unit * math.max(wall.Distance - 0.5, 0) end
    viewSaved = {cam = cam, saved = eye}
    cam.CFrame = eye + back
end

-- Spin: your own character, so the game sends it to everyone -------------------------------------
local spinning         -- the Humanoid whose AutoRotate we switched off
local spinAngle = 0
local function stopSpin()
    local hum = spinning
    spinning = nil
    if hum and hum.Parent then hum.AutoRotate = true end
end

local function spinStep(dt)
    local character = LP.Character
    local hum = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not CFG.Spin or not hum or not root or hum.Health <= 0 or hum.SeatPart or root.Anchored then stopSpin(); return end
    if spinning ~= hum then
        stopSpin()
        if not hum.AutoRotate then return end   -- the game is turning the body itself
        spinning = hum; hum.AutoRotate = false
    end
    spinAngle = (spinAngle + CFG.SpinSpeed * dt) % 360
    root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, math.rad(spinAngle), 0)
end

local function release()
    letGo(); closeShot(); removeSeam(); restoreSens(); viewBack(); hideBody(); stopSpin()
    shotWant, track, waiting = nil, nil, {}
end

local CAMERA = Enum.RenderPriority.Camera.Value
local STEPS = {VW_Undo = {0, function() closeShot(); viewBack(); if not CFG.ThirdPerson then hideBody() end end},
    VW_ScopeOpen = {CAMERA + 5, scopeOpen}, VW_ScopeClose = {CAMERA + 7, closeShot}}

local function panic()
    for _, key in ipairs({"EnemyPlayers", "Teammates", "Vehicles", "Mines", "Airdrops", "Aim", "Silent", "ScopeSens", "AutoShoot", "ThirdPerson", "Spin"}) do CFG[key] = false end
    CFG.Recoil = 0
    locked = nil; clearMarks(); release()
    if ring then ring.Visible = false; silentRing.Visible = false end
    saveConfig()
end
M.panic = panic

function M.destroy()
    if M.closed then return end
    M.closed = true; M.ready = false
    if Shell then Shell.W.flush() end
    for _, c in ipairs(conns) do c:Disconnect() end
    for name in pairs(STEPS) do pcall(function() RunService:UnbindFromRenderStep(name) end) end
    release(); clearMarks()
    if layer then layer:Destroy(); layer = nil end
    ring, silentRing, locked, current = nil, nil, nil, {}
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end

local function guarded(name, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and M.lastError ~= name then M.lastError, M.lastDetail = name, tostring(err); Log.err(name .. ": " .. tostring(err)) end
end

local function boot()
    layer = Instance.new("Folder"); layer.Name = "VW_Esp"; layer.Parent = game:GetService("CoreGui")
    local screen = Instance.new("ScreenGui"); screen.Name = "VW_Ring"; screen.IgnoreGuiInset = true
    screen.ResetOnSpawn = false; screen.Parent = layer
    local function circle(color)
        local frame = Instance.new("Frame"); frame.AnchorPoint = Vector2.new(0.5, 0.5); frame.Position = UDim2.fromScale(0.5, 0.5)
        frame.BackgroundTransparency = 1; frame.Visible = false; frame.Parent = screen
        local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(1, 0); corner.Parent = frame
        local stroke = Instance.new("UIStroke"); stroke.Color = color; stroke.Transparency = 0.5; stroke.Parent = frame
        return frame
    end
    ring, silentRing = circle(WHITE), circle(RED)

    Shell = Kit.moduleShell({id = "voxel-wars", title = "Voxel Wars", version = BUILD_VERSION,
        subtitle = "Enemies, soft aim, silent aim and auto shoot", gameId = GAME_ID, placeId = PLACE_ID,
        tabs = {"Visuals", "Combat", "Character", "Settings"}, cfg = CFG, save = saveConfig, live = live, conns = conns,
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
    W.section(vis, "Soldiers")
    toggle(vis, "Enemies", "EnemyPlayers", "Real players only. Grey while spawn protected.")
    toggle(vis, "Teammates", "Teammates", "Blue.")
    W.section(vis, "Shown on each soldier")
    toggle(vis, "Chams", "Chams", "Fills the body with color.")
    toggle(vis, "Outlines", "Outlines", "A sharp line around the body.")
    toggle(vis, "Color when visible", "VisibleColor", "Yellow when you can hit them, red behind a wall.")
    slider(vis, "Cham fill (%)", "ChamFill")
    toggle(vis, "Boxes", "Boxes", "Outline box around the body.")
    toggle(vis, "Names", "Names", "Name and distance.")
    toggle(vis, "Weapons", "Weapons", "The gun in hand.")
    toggle(vis, "Health bars", "HealthBars", "Players and vehicles.")
    toggle(vis, "Through walls", "ThroughWalls", "Show everything through walls.")
    slider(vis, "Range (studs)", "Range")
    W.section(vis, "Battlefield")
    toggle(vis, "Enemy vehicles", "Vehicles", "Vehicles with an enemy crew, with health.")
    toggle(vis, "Mines, claymores and C4", "Mines", "Within 300 studs. Ones the game marks as friendly are skipped.")
    toggle(vis, "Airdrops", "Airdrops", "Where a crate is.")
    W.statusRow(vis, function()
        if not LP.Team then return "Waiting for a team" end
        return string.format("Enemies: %d | vehicles: %d | mines: %d", M.players, M.vehicles, M.hazards)
    end)

    local combat = Shell.page("Combat")
    W.section(combat, "Soft aim")
    toggle(combat, "Soft aim", "Aim", "Pulls your view to the closest enemy inside the circle.")
    toggle(combat, "While aiming down sights", "AimRight", "Works while right mouse is held.")
    W.keybind(combat, {label = "Extra aim key",
        get = function() local ok, key = pcall(function() return Enum.KeyCode[CFG.AimKey] end); return ok and key or nil end,
        set = function(key) CFG.AimKey = key and key.Name or "None"; saveConfig() end})
    toggle(combat, "Aim at head", "AimHead", "Off aims at the chest.")
    toggle(combat, "Visible only", "AimVisible", "Skip enemies behind walls.")
    toggle(combat, "Bullet drop and lead", "AimLead", "Aims higher and ahead with rifles, DMRs and snipers.")
    toggle(combat, "Show circle", "AimRing", "Draw the aim area.")
    slider(combat, "Circle size (px)", "AimFov")
    slider(combat, "Strength", "AimStrength")
    W.note(combat, "Moves your mouse like you would. High strength looks inhuman in a report.")
    W.statusRow(combat, function()
        if not CFG.Aim then return "Soft aim off" end
        if type(mousemoverel) ~= "function" then return "This executor cannot move the mouse" end
        return M.targeting and "On target" or "Hold the aim key"
    end)
    W.section(combat, "Silent aim")
    toggle(combat, "Silent aim", "Silent", "Your shots go to the closest visible enemy in the red circle. Your view stays still.")
    toggle(combat, "Silent: hit the head", "SilentHead", "Off hits the chest. If that part is covered, the shot goes to a part that shows.")
    toggle(combat, "Silent: show circle", "SilentRing", "Draw the red circle.")
    slider(combat, "Silent circle size (px)", "SilentFov")
    slider(combat, "Silent hit chance (%)", "SilentChance")
    W.section(combat, "Auto shoot")
    toggle(combat, "Auto shoot", "AutoShoot", "Fires your gun at visible enemies by itself. Your view stays still.")
    slider(combat, "Auto shoot angle (degrees)", "AutoFov")
    slider(combat, "Auto shoot range (studs)", "AutoRange")
    W.note(combat, "Silent aim and auto shoot are the riskiest features: hitting everything looks inhuman.")
    W.statusRow(combat, function()
        if not (CFG.Silent or CFG.AutoShoot) then return "Silent aim and auto shoot off" end
        if not seam then return "Looking for the gun code. Hold a gun" end
        return string.format("Shots aimed: %d | hits seen: %d", M.silentShots, M.silentHits)
    end)
    W.section(combat, "Recoil and scope")
    slider(combat, "Recoil reduction (%)", "Recoil")
    toggle(combat, "1:1 scope sensitivity", "ScopeSens", "The same hand movement turns you equally far scoped and unscoped.")
    W.note(combat, "Recoil reduction pulls the mouse against the kick. 0 is off.")

    local body = Shell.page("Character")
    W.section(body, "Third person")
    toggle(body, "Third person", "ThirdPerson", "Puts the camera behind you. Goes back to first person while you aim down sights.")
    slider(body, "Camera distance (studs)", "ThirdDistance")
    W.section(body, "Spin")
    toggle(body, "Spin", "Spin", "Your character spins and other players see it. Your view does not.")
    slider(body, "Spin speed (degrees per second)", "SpinSpeed")

    local settings = Shell.page("Settings")
    W.section(settings, "Session")
    W.note(settings, "F8 turns everything off. End unloads.")
    W.button(settings, "Panic OFF", "Turn all visuals and soft aim off.", panic)

    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then panic() elseif input.KeyCode == Enum.KeyCode.End then M.destroy() end
    end)
    local age = 1
    connect(RunService.RenderStepped, function(dt)
        if M.closed then return end
        age += dt
        if age >= 0.1 then age = 0; guarded("esp", updateEsp) end
        guarded("scope", scopeStep)
        guarded("gun", seamStep, dt)
        guarded("aim", aimStep, dt)
        guarded("recoil", recoilStep)
        guarded("auto", autoStep)
        guarded("hits", hitStep)
        if CFG.ThirdPerson then task.defer(guarded, "third person", thirdStep) end   -- after every game step, before the draw
    end)
    connect(RunService.Heartbeat, function(dt)
        guarded("view", viewBack)
        guarded("spin", spinStep, dt)
    end)
    for name, step in pairs(STEPS) do
        RunService:BindToRenderStep(name, step[1], function() if not M.closed then guarded(name, step[2]) end end)
    end
    G[GKEY] = M; M.ready = true
    Shell.ready()
    local on = {}
    for key, value in pairs(CFG) do if value == true then table.insert(on, key) end end
    if CFG.Recoil > 0 then table.insert(on, "Recoil" .. CFG.Recoil) end
    table.sort(on)
    Log.info("boot " .. BUILD_VERSION .. " on=" .. table.concat(on, ","))
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed: " .. tostring(err)); M.destroy(); return end
return M
