-- Voxel Wars Hub v2026-12-29.2 (2026-12-29)
-- Changelog: .2 Real players only (bots removed). Chams and outlines, silent aim, recoil reduction, 1:1 scope
--   sensitivity, and a soft aim that works in degrees so it is equally strong hip fire and scoped.
-- .1 Enemy ESP, vehicle, mine and airdrop markers, soft aim with bullet drop and lead.
-- Proof: dump 78884249003161/2026-12-29T07-04-21Z (PASS) + read-only live probes 2026-12-29.
--   Enemies: Player.Character in Workspace with a Humanoid. Workspace.BotRigs is ignored on purpose.
--   Vehicles: ReplicatedStorage.Vehicles.Live.V<id> attributes; position is the hull (Pose was up to 3 s old).
--   Walls are real parts in Workspace.VoxelWorld.Boxes, so a plain Raycast sees them (live).
--   Drop: rifles 0620:26-29; snipers and DMRs 0620:44-83, 0462, 0620:16-18; DR27 pistol 0443:143.
--   Shots: every gun asks Voxel.GunRecoil:spreadDir(direction, cone, side) (0649:135) and runs :step(dt)
--   each frame (0649:370). Both are reached through one table that is not frozen (live: 1 match).
--   Mouse: 0.300 deg per GetMouseDelta unit at FOV 80 and 0.075 at FOV 24 (live) = tan(FOV/2) scaling.
-- Client checks in this game (0047:2045-3868): highlights on a body or directly in Workspace / PlayerGui,
--   enlarged hitboxes, changed Gravity, WalkSpeed, jump or CameraOffset. None of those are done here.
-- Posture: ESP reads only, drawn in our own CoreGui folder. Soft aim and recoil reduction are mouse input; the
--   game's recoil numbers and reports stay true. Silent aim is NOT hidden: the shot report carries the new
--   direction while the fire remote carries where you look, so the server can compare them.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-12-29.2"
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
    Recoil = 0, ScopeSens = false}
local LIMITS = {Range = {100, 3000, 50}, ChamFill = {0, 100, 5}, AimFov = {20, 500, 10}, AimStrength = {5, 100, 5},
    SilentFov = {20, 500, 10}, SilentChance = {5, 100, 5}, Recoil = {0, 100, 5}}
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
    players = 0, vehicles = 0, hazards = 0, targeting = false, silentShots = 0}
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
local motion = setmetatable({}, {__mode = "k"})   -- root -> {pos, t, vel}
local locked                                      -- body kept while the key stays down

local function sampleMotion()
    local now = os.clock()
    for _, body in ipairs(current) do
        local pos, m = body.root.Position, motion[body.root]
        if not m then
            motion[body.root] = {pos = pos, t = now, vel = Vector3.zero}
        elseif pos ~= m.pos then
            local vel = (pos - m.pos) / math.max(now - m.t, 1 / 240)
            m.vel = vel.Magnitude < 150 and m.vel:Lerp(vel, 0.35) or Vector3.zero
            m.pos, m.t = pos, now
        elseif now - m.t > 0.25 then
            m.vel = Vector3.zero
        end
    end
end

-- o = {fov, head, visible, lead}. Returns pixels from the crosshair and the world point to shoot at,
-- or nil when this body cannot be aimed at.
local function solve(cam, body, tool, o)
    if not body.enemy or body.protected then return nil end
    local part = body.model.Parent and body.model:FindFirstChild(o.head and "Head" or "UpperTorso")
    local hum = part and body.model:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return nil end
    local eye, point = cam.CFrame.Position, part.Position
    local aim = point
    if o.lead then
        local lift, t = ballistics(tool, (point - eye).Magnitude)
        local m = motion[body.root]
        aim = point + (m and m.vel or Vector3.zero) * t + Vector3.new(0, lift, 0)
    end
    local at, onScreen = cam:WorldToViewportPoint(aim)
    if not onScreen then return nil end
    local pixels = (Vector2.new(at.X, at.Y) - cam.ViewportSize / 2).Magnitude
    if pixels > o.fov or (o.visible and not canSee(eye, point, body.model)) then return nil end
    return pixels, aim
end

local function heldTool()
    local character = LP.Character
    return character and character:FindFirstChildOfClass("Tool")
end

local function closest(cam, tool, o)
    local best, bestAim, bestBody
    for _, body in ipairs(current) do
        local pixels, aim = solve(cam, body, tool, o)
        if pixels and (not best or pixels < best) then best, bestAim, bestBody = pixels, aim, body end
    end
    return bestAim, bestBody
end

-- Mouse: degrees in, mouse counts out --------------------------------------------------
-- Measured at MouseSensitivity 0.04, FOV 80: one count turns 0.060 deg sideways and 0.046 deg up or down.
local HIP_TAN = math.tan(math.rad(40))
local learn = {x = 1, y = 1, sentX = 0, sentY = 0, sawX = 0, sawY = 0, age = 0}   -- correction for this PC's mouse
local restX, restY = 0, 0
local invertY, userSettings = 1, nil

local function degreesPerCount(cam)
    local sens = 0.04
    pcall(function()
        userSettings = userSettings or getfenv().UserSettings():GetService("UserGameSettings")
        sens, invertY = userSettings.MouseSensitivity, userSettings:GetCameraYInvertValue()
    end)
    local scale = sens / 0.04 * UIS.MouseDeltaSensitivity * math.tan(math.rad(cam.FieldOfView) / 2) / HIP_TAN
    scale = math.max(scale, 1e-4)
    return 0.060 * scale, 0.046 * scale
end

-- right and up in degrees
local function turn(cam, right, up)
    local perX, perY = degreesPerCount(cam)
    local x, y = right / (perX * learn.x) + restX, -up / (perY * learn.y) * invertY + restY
    x, y = math.clamp(x, -2000, 2000), math.clamp(y, -2000, 2000)
    local wholeX, wholeY = math.round(x), math.round(y)
    restX, restY = x - wholeX, y - wholeY
    if wholeX == 0 and wholeY == 0 then return end
    mousemoverel(wholeX, wholeY)
    learn.sentX += wholeX * perX; learn.sentY -= wholeY * perY * invertY
end

local function wrap(degrees) return (degrees + 180) % 360 - 180 end
local function angles(direction)   -- up, left
    return math.deg(math.asin(math.clamp(direction.Y, -1, 1))), math.deg(math.atan2(-direction.X, -direction.Z))
end

-- The gun code -------------------------------------------------------------------------
local seam             -- {table, spreadDir, step, ourSpread, ourStep}
local seamRetry = 0
local kick = {gun = nil, t = 0, camPitch = 0, camYaw = 0, baked = 0}   -- newest recoil state of the gun in hand
local rolled = {gun = nil, shot = -1, hit = false}

local function redirect(gun, direction)
    if M.closed or not CFG.Silent then return direction end
    local shot = gun.shots
    if rolled.gun ~= gun or rolled.shot ~= shot then
        rolled.gun, rolled.shot, rolled.hit = gun, shot, math.random(1, 100) <= CFG.SilentChance
    end
    local cam = workspace.CurrentCamera
    if not rolled.hit or not cam then return direction end
    local aim = closest(cam, heldTool(), {fov = CFG.SilentFov, head = CFG.SilentHead, visible = true, lead = true})
    if not aim then return direction end
    M.silentShots += 1
    return (aim - cam.CFrame.Position).Unit
end

local function findSeam()
    if type(getgc) ~= "function" then return nil end
    for _, t in ipairs(getgc(true)) do
        if type(t) == "table" and type(rawget(t, "spreadDir")) == "function" and type(rawget(t, "kickScale")) == "function"
            and type(rawget(t, "patternRng")) == "function" and type(rawget(t, "step")) == "function"
            and not table.isfrozen(t) then return t end
    end
    return nil
end

local function install()
    local t = findSeam()
    if not t then return end
    local s = {table = t, spreadDir = rawget(t, "spreadDir"), step = rawget(t, "step")}
    s.ourSpread = function(gun, direction, ...)
        local ok, new = pcall(redirect, gun, direction)
        return s.spreadDir(gun, ok and new or direction, ...)
    end
    s.ourStep = function(gun, ...)
        local cam = workspace.CurrentCamera
        local before = cam and angles(cam.CFrame.LookVector) or 0
        local pitch, yaw, roll = s.step(gun, ...)
        if kick.gun ~= gun then kick.gun, kick.baked = gun, 0 end
        -- the game moves part of a long burst into the camera itself
        kick.baked += cam and angles(cam.CFrame.LookVector) - before or 0
        kick.camPitch, kick.camYaw, kick.t = pitch or 0, yaw or 0, os.clock()
        return pitch, yaw, roll
    end
    t.spreadDir, t.step = s.ourSpread, s.ourStep
    seam = s
    Log.info("gun code found")
end

local function removeSeam()
    local s = seam
    if not s then return end
    seam = nil; kick.gun = nil
    -- only undo what is still ours
    if rawget(s.table, "spreadDir") == s.ourSpread then s.table.spreadDir = s.spreadDir end
    if rawget(s.table, "step") == s.ourStep then s.table.step = s.step end
end

local function seamStep(dt)
    if silentRing then
        silentRing.Visible = CFG.Silent and CFG.SilentRing
        silentRing.Size = UDim2.fromOffset(CFG.SilentFov * 2, CFG.SilentFov * 2)
    end
    if not (CFG.Silent or CFG.Recoil > 0) then removeSeam(); seamRetry = 0; return end
    if seam then return end
    seamRetry -= dt
    if seamRetry <= 0 and heldTool() then seamRetry = 5; install() end
end

local function activeGun()
    return kick.gun and os.clock() - kick.t < 0.1 and kick.gun or nil
end

-- Where the next bullet goes: the camera without the drawn kick, plus the gun's own recoil.
local function bulletAngles(cam)
    local up, left = angles(cam.CFrame.LookVector)
    local gun = activeGun()
    if gun then up += (gun.pitch or 0) - kick.camPitch; left += (gun.yaw or 0) - kick.camYaw end
    return up, left
end

-- Scope sensitivity ----------------------------------------------------------------------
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

local function release() removeSeam(); restoreSens() end

-- Soft aim -------------------------------------------------------------------------------
local function pick(cam)
    local tool = heldTool()
    local o = {fov = CFG.AimFov, head = CFG.AimHead, visible = CFG.AimVisible, lead = CFG.AimLead}
    if locked then
        local pixels, aim = solve(cam, locked, tool, o)
        if pixels then return aim end
        locked = nil
    end
    local aim
    aim, locked = closest(cam, tool, o)
    return aim
end
M.pick = pick

local function aimHeld()
    if CFG.AimRight and UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then return true end
    local found, key = pcall(function() return Enum.KeyCode[CFG.AimKey] end)
    return found and key ~= nil and UIS:IsKeyDown(key)
end

-- the game holds the mouse: in a match, not in a menu
local function inControl()
    return type(mousemoverel) == "function" and UIS.MouseBehavior == Enum.MouseBehavior.LockCenter
        and not UIS:GetFocusedTextBox()
end

-- Compare the turn we asked for with the turn that happened, and correct slowly.
local lastUp, lastLeft
local function learnStep(cam, dt)
    local up, left = angles(cam.CFrame.LookVector)
    if not lastUp or (activeGun() and (kick.gun.pitch or 0) ~= 0) then   -- recoil also turns the view: start over
        learn.age, learn.sentX, learn.sentY, learn.sawX, learn.sawY = 0, 0, 0, 0, 0
    else
        learn.sawX -= wrap(left - lastLeft); learn.sawY += up - lastUp
    end
    lastUp, lastLeft = up, left
    learn.age += dt
    if learn.age < 0.15 then return end
    for _, axis in ipairs({"x", "y"}) do
        local sent, saw = learn["sent" .. axis:upper()], learn["saw" .. axis:upper()]
        if math.abs(sent) > 1.5 and saw / sent > 0.2 then
            learn[axis] = math.clamp(learn[axis] + (saw / sent - learn[axis]) * 0.3, 0.5, 2.5)
        end
    end
    learn.age, learn.sentX, learn.sentY, learn.sawX, learn.sawY = 0, 0, 0, 0, 0
end

local function aimStep(dt)
    M.targeting = false
    if ring then
        ring.Visible = CFG.Aim and CFG.AimRing
        ring.Size = UDim2.fromOffset(CFG.AimFov * 2, CFG.AimFov * 2)
    end
    if CFG.Aim or CFG.Silent then sampleMotion() end
    local cam = workspace.CurrentCamera
    if not (CFG.Aim and cam and inControl() and aimHeld()) then locked, lastUp = nil, nil; return end
    learnStep(cam, dt)
    local aim = pick(cam)
    if not aim then return end
    M.targeting = true
    local wantUp, wantLeft = angles((aim - cam.CFrame.Position).Unit)
    local up, left = bulletAngles(cam)
    -- capped: mouse input lands a frame late, a bigger step would swing past the target
    local alpha = math.min(1 - math.exp(-dt * CFG.AimStrength * 0.7), 0.45)
    turn(cam, -wrap(wantLeft - left) * alpha, (wantUp - up) * alpha)
end
M.aimStep = aimStep

-- Recoil reduction: pull the mouse against the kick, and give it back as the gun settles ------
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
M.recoilStep = recoilStep

local function panic()
    for _, key in ipairs({"EnemyPlayers", "Teammates", "Vehicles", "Mines", "Airdrops", "Aim", "Silent", "ScopeSens"}) do CFG[key] = false end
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
        subtitle = "Enemies, soft aim, silent aim and recoil", gameId = GAME_ID, placeId = PLACE_ID,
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
    toggle(combat, "Silent aim", "Silent", "Shots go to the closest visible enemy in the red circle. Your view stays still.")
    toggle(combat, "Silent: hit the head", "SilentHead", "Off hits the chest.")
    toggle(combat, "Silent: show circle", "SilentRing", "Draw the red circle.")
    slider(combat, "Silent circle size (px)", "SilentFov")
    slider(combat, "Silent hit chance (%)", "SilentChance")
    W.note(combat, "Riskier than soft aim: the server gets both where you look and where the shot went.")
    W.statusRow(combat, function()
        if not CFG.Silent then return "Silent aim off" end
        if not seam then return "Looking for the gun code" end
        return "Ready | shots redirected: " .. M.silentShots
    end)
    W.section(combat, "Recoil and scope")
    slider(combat, "Recoil reduction (%)", "Recoil")
    toggle(combat, "1:1 scope sensitivity", "ScopeSens", "The same hand movement turns you equally far scoped and unscoped.")
    W.note(combat, "Recoil reduction pulls the mouse against the kick. 0 is off.")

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
    end)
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
