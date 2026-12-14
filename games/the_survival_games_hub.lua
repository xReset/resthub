-- The Survival Games Hub v2026-12-06.3 (2026-12-06)
-- Rungs 1/2: observe characters and update local adornments and camera only.
-- Auto Parry uses native input and boots OFF each mount: the game can report guard/parry.
-- Dump 72106829458460 / 2026-12-06T22:37:07Z: 0035:2720-2832,4248;
-- 0037:1591,1793; 0023:1488-1496,1935-1944; 0138:1120-1177,1249-1254.
-- Melee assist changes the visible camera only. 0035:143-155 sends root facing;
-- 0138:1090-1101 turns the root toward the camera in the native locked mode.
-- Changelog: melee aim strength and range controls for normal close-range attacks.
-- Moving-target intercept solves launch speed and gravity together. Predictions are
-- estimates from replicated state, not observations of server-confirmed hits.
local BUILD_VERSION = "2026-12-06.3"
if game.GameId ~= 10773741560 or game.PlaceId ~= 72106829458460 then return end

local G, GKEY = getgenv(), "__SURVIVAL_GAMES_HUB"
local HOST = G.__R3ST_HOST
if not (HOST and HOST.ui and HOST.ui.SHELL_CONTRACT == "1") then return end
local Kit = HOST.ui
local okLog, logFactory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(logFactory) ~= "function" then return end
local Log = logFactory("the_survival_games_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then G[GKEY].destroy() end

local Players = game:GetService("Players")
local LP = Players.LocalPlayer
local RS = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Http = game:GetService("HttpService")
local Replicated = game:GetService("ReplicatedStorage")
local VIM = game:GetService("VirtualInputManager")
local FILE = "the_survival_games_config.json"
local RENDER = "R3STSurvivalGamesCamera"
local CFG = {Chams = true, Names = true, Health = true, Combat = false, Aim = false,
    AimStrength = 45, NoLandingBob = true, AutoParry = false,
    MeleeAim = false, MeleeStrength = 65, MeleeRange = 12}
local okConfig, saved = pcall(function() return Http:JSONDecode(readfile(FILE)) end)
if okConfig and type(saved) == "table" then
    for key, default in pairs(CFG) do
        local value = saved[key]
        if type(default) == "boolean" and type(value) == "boolean" then CFG[key] = value end
    end
    if type(saved.AimStrength) == "number" and saved.AimStrength == saved.AimStrength then
        CFG.AimStrength = math.clamp(saved.AimStrength, 0, 100)
    end
    for key, bounds in pairs({MeleeStrength = {0, 100}, MeleeRange = {3, 14}}) do
        local value = saved[key]
        if type(value) == "number" and value == value then
            CFG[key] = math.clamp(value, bounds[1], bounds[2])
        end
    end
end
CFG.AutoParry = false

local writer = Kit.configWriter({delay = 0.5, write = function()
    local data = table.clone(CFG)
    data.AutoParry = nil
    return pcall(function() writefile(FILE, Http:JSONEncode(data)) end)
end})
local M = {build = BUILD_VERSION, cfg = CFG, ready = false, closed = false}
local Shell, layer, keybinds, weapons, charge, bow, dart
local conns, live, entries = {}, {}, {}
local lastParry = 0
local heldBlock
local FRIEND = Color3.fromRGB(55, 145, 255)
local OTHER = Color3.fromRGB(255, 94, 95)
local DOWNED = Color3.fromRGB(245, 185, 75)

local function connect(signal, fn)
    table.insert(conns, signal:Connect(fn))
end

local function readModule(parent, name)
    local module = parent and parent:FindFirstChild(name)
    if not module or not module:IsA("ModuleScript") then return end
    local ok, result = pcall(require, module)
    if ok and type(result) == "table" then return result end
end

local function clearVisuals(row)
    if row.highlight then row.highlight:Destroy(); row.highlight = nil end
    if row.tag then row.tag:Destroy(); row.tag = nil end
    row.text, row.bar, row.fill = nil, nil, nil
end

local function addPlayer(player)
    if M.closed or player == LP or player.Parent ~= Players or entries[player] then return end
    local row = {}
    entries[player] = row
    task.spawn(function()
        for _ = 1, 3 do
            if M.closed or entries[player] ~= row then return end
            local ok, result = pcall(function() return LP:IsFriendsWith(player.UserId) end)
            if ok then
                if not M.closed and entries[player] == row then row.friend = result == true end
                return
            end
            task.wait(2)
        end
    end)
end

local function removePlayer(player)
    local row = entries[player]
    if not row then return end
    entries[player] = nil
    clearVisuals(row)
end

local function allied(player, row)
    local team = LP:GetAttribute("TeamId")
    return row.friend ~= false or (team ~= nil and player:GetAttribute("TeamId") == team)
end

local function makeTag(row)
    local tag = Instance.new("BillboardGui")
    row.tag = tag
    tag.Name = "PlayerStatus"
    tag.Size = UDim2.fromOffset(164, 37)
    tag.StudsOffsetWorldSpace = Vector3.new(0, 1.2, 0)
    tag.AlwaysOnTop = true
    tag.LightInfluence = 0
    local label = Instance.new("TextLabel")
    row.text = label
    label.BackgroundTransparency = 1
    label.Size = UDim2.new(1, 0, 1, -6)
    label.TextStrokeTransparency = 0.4
    label.Font = Enum.Font.GothamSemibold
    label.TextSize = 13
    label.Parent = tag
    local bar = Instance.new("Frame")
    row.bar = bar
    bar.Size = UDim2.fromOffset(94, 5)
    bar.AnchorPoint = Vector2.new(0.5, 1)
    bar.Position = UDim2.fromScale(0.5, 1)
    bar.BackgroundColor3 = Color3.fromRGB(32, 27, 31)
    bar.BorderSizePixel = 0
    bar.Parent = tag
    local fill = Instance.new("Frame")
    row.fill = fill
    fill.BorderSizePixel = 0
    fill.Parent = bar
    tag.Parent = layer
end

local function equippedStats(char)
    if not weapons then return end
    local tool = char:FindFirstChildOfClass("Tool")
    return weapons.Get(tool or "Fists")
end

local function combatText(char)
    if char:GetAttribute("Downed") then return "Downed" end
    if char:GetAttribute("Stunned") then return "Stunned" end
    if char:GetAttribute("Parrying") then return "Parrying" end
    if char:GetAttribute("Blocking") then return "Blocking" end
    local tool = char:FindFirstChildOfClass("Tool")
    return tool and tool.Name or ""
end

local function drawPlayer(player, row)
    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local head = char and char:FindFirstChild("Head")
    if row.char ~= char then clearVisuals(row); row.char = char end
    if not hum or not head or not head:IsA("BasePart") or not char:IsDescendantOf(workspace)
        or (hum.Health <= 0 and not char:GetAttribute("Downed")) then
        clearVisuals(row)
        return
    end
    local color = row.friend and FRIEND or (char:GetAttribute("Downed") and DOWNED or OTHER)
    if CFG.Chams then
        if not row.highlight then
            local highlight = Instance.new("Highlight")
            row.highlight = highlight
            highlight.Adornee = char
            highlight.FillTransparency = 0.64
            highlight.OutlineTransparency = 0.12
            highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            highlight.Parent = layer
        end
        row.highlight.FillColor = color
        row.highlight.OutlineColor = color
    elseif row.highlight then
        row.highlight:Destroy()
        row.highlight = nil
    end

    if CFG.Names or CFG.Health or CFG.Combat then
        if not row.tag then makeTag(row) end
        row.tag.Adornee = head
        local name = CFG.Names and player.DisplayName or ""
        local status = CFG.Combat and combatText(char) or ""
        row.text.Text = name .. ((name ~= "" and status ~= "") and "\n" or "") .. status
        row.text.TextColor3 = color
        row.bar.Visible = CFG.Health
        local ratio = hum.MaxHealth > 0 and math.clamp(hum.Health / hum.MaxHealth, 0, 1) or 0
        row.fill.Size = UDim2.fromScale(ratio, 1)
        row.fill.BackgroundColor3 = Color3.fromRGB(245, 67, 74):Lerp(Color3.fromRGB(75, 221, 119), ratio)
    elseif row.tag then
        row.tag:Destroy()
        row.tag, row.text, row.bar, row.fill = nil, nil, nil, nil
    end
end

local function canUseInput()
    if GuiService.MenuIsOpen or UIS:GetFocusedTextBox() then return false end
    if type(isrbxactive) ~= "function" then return false end
    local ok, active = pcall(isrbxactive)
    return ok and active == true
end

local function visiblePart(origin, part, char, source)
    local ray = RaycastParams.new()
    ray.FilterType = Enum.RaycastFilterType.Exclude
    ray.FilterDescendantsInstances = {source}
    local hit = workspace:Raycast(origin, part.Position - origin, ray)
    return not hit or hit.Instance:IsDescendantOf(char)
end

local function releaseBlock()
    if not heldBlock then return end
    local key = heldBlock
    heldBlock = nil
    pcall(function() VIM:SendKeyEvent(false, key, false, game) end)
end

local function parryTick(char, root)
    if not CFG.AutoParry or not keybinds or not canUseInput() then releaseBlock(); return end
    if heldBlock or os.clock() - lastParry < 0.42 or char:GetAttribute("GuardLocal")
        or char:GetAttribute("Blocking") or char:GetAttribute("Stunned") or char:GetAttribute("Downed")
        or char:GetAttribute("InWater") or char:GetAttribute("HeavyChargeStart")
        or char:GetAttribute("ThrowChargeStart") then return end
    if not equippedStats(char) then return end
    local key = keybinds.Get("Block")
    if key == Enum.KeyCode.Unknown or UIS:IsKeyDown(key) then return end

    for player, row in pairs(entries) do
        local foe = player.Character
        local foeRoot = foe and foe:FindFirstChild("HumanoidRootPart")
        local foeHum = foe and foe:FindFirstChildOfClass("Humanoid")
        if not foeRoot or not foeHum or foeHum.Health <= 0 or foe:GetAttribute("Downed") or allied(player, row) then continue end
        local offset = root.Position - foeRoot.Position
        if offset.Magnitude > 14 or offset.Magnitude < 0.1 or foeRoot.CFrame.LookVector:Dot(offset.Unit) < 0.45 then continue end
        local stats = equippedStats(foe)
        local animator = foeHum:FindFirstChildOfClass("Animator")
        if not stats or not animator then continue end
        for _, track in animator:GetPlayingAnimationTracks() do
            local animation = track.Animation
            local name = animation and animation.Name or track.Name
            local heavy = name == "Heavy"
            if not heavy and name:sub(1, 5) ~= "Swing" and name ~= "LeftPunch" and name ~= "RightPunch" then continue end
            local elapsed = track.TimePosition
            if row.attack ~= track or elapsed < row.attackTime then row.responded = false end
            row.attack, row.attackTime = track, elapsed
            if row.responded then continue end
            local windup = (heavy and stats.HeavyWindup or stats.Windup) * (stats.AnimSpeed or 1)
            local reach = heavy and stats.HeavyRange or stats.Range
            if elapsed < math.max(0, windup - 0.12) or elapsed > windup + 0.07
                or offset.Magnitude > reach or not visiblePart(foeRoot.Position, root, char, foe) then continue end
            lastParry = os.clock()
            row.responded = true
            heldBlock = key
            local ok = pcall(function() VIM:SendKeyEvent(true, key, false, game) end)
            if not ok then releaseBlock(); CFG.AutoParry = false; Log.err("native Block input failed")
            else task.delay(0.14, function() if heldBlock == key then releaseBlock() end end) end
            return
        end
        if row.attack and not row.attack.IsPlaying then row.attack, row.responded = nil, false end
    end
end

local function projectile(char)
    local start = char:GetAttribute("ThrowChargeStart")
    local tool = char:FindFirstChildOfClass("Tool")
    if type(start) ~= "number" or not tool or not charge then return end
    local held = math.max(0, os.clock() - start)
    if bow and tool:GetAttribute("IsBow") then
        local steady = held >= 2.9
        return bow.ArrowVelocity * (steady and 1.5 or charge._Power(held)), workspace.Gravity * (steady and 0.22 or 0.4), true
    elseif dart and tool:GetAttribute("IsBlowdart") then
        local fraction = math.clamp(held / dart.AimFull, 0, 1)
        return dart.DartSpeedMin + (dart.DartSpeedMax - dart.DartSpeedMin) * fraction, dart.DartGravity, false
    elseif char:GetAttribute("ThrowCockLocal") then
        local stats = equippedStats(char)
        if stats and stats.ThrowSpeed then
            local style = stats.ThrowStyle == "Spear" and "Spear" or "Light"
            return stats.ThrowSpeed * charge.HoldPower(held, style), 45 * charge.HoldGravity(held, style), false
        end
    end
end

local function ballisticIntercept(offset, velocity, speed, gravity)
    if speed <= 0 or offset.Magnitude < 0.1 then return end
    -- |offset + velocity*t + (0,g/2,0)*t^2|^2 = speed^2*t^2.
    local a = gravity * gravity * 0.25
    local b = gravity * velocity.Y
    local c = velocity:Dot(velocity) + gravity * offset.Y - speed * speed
    local d = 2 * offset:Dot(velocity)
    local e = offset:Dot(offset)
    local function residual(t)
        return (((a * t + b) * t + c) * t + d) * t + e
    end
    local low, high = 0, 0.005
    -- Find the first reachable, low-arc solution within five seconds.
    while high < 5 and residual(high) > 0 do
        low = high
        high = math.min(5, high * 1.08 + 0.002)
    end
    if residual(high) > 0 then return end
    for _ = 1, 24 do
        local middle = (low + high) * 0.5
        if residual(middle) > 0 then low = middle else high = middle end
    end
    local t = (low + high) * 0.5
    return offset + velocity * t + Vector3.new(0, gravity * t * t * 0.5, 0), t
end

local predictionStatus = "Aim idle"
local lastForecast, forecastStart
local function finishForecast(char)
    local start = char and char:GetAttribute("ThrowChargeStart")
    if forecastStart and start ~= forecastStart and lastForecast then
        Log.info(string.format("prediction charge ended flight=%.3f speed=%.1f gravity=%.1f correction=%.2f residual=%.4f; hit outcome unknown",
            lastForecast.flight, lastForecast.speed, lastForecast.gravity,
            lastForecast.angle, lastForecast.residual))
        lastForecast = nil
    end
    forecastStart = start
end

local aimPart, aimOwner, aimAt = nil, nil, 0
local function aimTick(camera, char, dt)
    finishForecast(char)
    predictionStatus = "Aim idle"
    if not CFG.Aim or CFG.AimStrength <= 0 or UIS.MouseBehavior ~= Enum.MouseBehavior.LockCenter
        or not canUseInput() then aimPart, aimOwner = nil, nil; return end
    local speed, gravity, isBow = projectile(char)
    if not speed or speed <= 0 then aimPart, aimOwner = nil, nil; return end
    local origin = camera.CFrame.Position
    local strength = CFG.AimStrength / 100
    local minDot = math.cos(math.rad(3 + strength * (isBow and 15 or 8)))
    if not aimPart or os.clock() - aimAt >= 0.075 then
        local best = minDot
        local previousOwner = aimOwner
        aimAt = os.clock()
        aimPart, aimOwner = nil, nil
        for player, row in pairs(entries) do
            local target = player.Character
            local hum = target and target:FindFirstChildOfClass("Humanoid")
            local part = target and target:FindFirstChild("Torso")
            if not hum or hum.Health <= 0 or not part or target:GetAttribute("Downed") or allied(player, row) then continue end
            local delta = part.Position - origin
            if delta.Magnitude < 1 or delta.Magnitude > (isBow and 320 or 160) then continue end
            local dot = camera.CFrame.LookVector:Dot(delta.Unit)
            local score = dot + (previousOwner == player and 0.025 or 0)
            if score > best and dot >= minDot and visiblePart(origin, part, target, char) then
                best, aimPart, aimOwner = score, part, player
            end
        end
    end
    if not aimPart or not aimOwner or aimOwner.Character ~= aimPart.Parent or not entries[aimOwner]
        or allied(aimOwner, entries[aimOwner]) then return end
    local hum = aimPart.Parent:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 or aimPart.Parent:GetAttribute("Downed")
        or not visiblePart(origin, aimPart, aimPart.Parent, char) then
        aimPart, aimOwner = nil, nil
        predictionStatus = "Aim paused by cover or target state"
        return
    end
    local delta = aimPart.Position - origin
    if delta.Magnitude < 1 or camera.CFrame.LookVector:Dot(delta.Unit) < minDot then return end
    local launch, flight = ballisticIntercept(delta, aimPart.AssemblyLinearVelocity, speed, gravity)
    if not launch then predictionStatus = "No ballistic intercept in five seconds"; return end
    local goal = CFrame.lookAt(origin, origin + launch)
    local alpha = strength >= 1 and 1 or 1 - math.exp(-dt * strength * (isBow and 23 or 11))
    camera.CFrame = camera.CFrame:Lerp(goal, alpha)
    local angle = math.deg(math.acos(math.clamp(camera.CFrame.LookVector:Dot(launch.Unit), -1, 1)))
    predictionStatus = string.format("Predicted flight %.2fs | aim error %.1f degrees", flight, angle)
    lastForecast = {flight = flight, speed = speed, gravity = gravity,
        angle = angle, residual = math.abs(launch.Magnitude - speed * flight)}
end

local meleeTarget
local function meleeAimTick(camera, char, root, dt)
    if not CFG.MeleeAim or CFG.MeleeStrength <= 0 or not canUseInput()
        or UIS.MouseBehavior ~= Enum.MouseBehavior.LockCenter
        or not (UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
            or UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2))
        or char:GetAttribute("Downed") or char:GetAttribute("Stunned")
        or char:GetAttribute("ThrowChargeStart") then
        meleeTarget = nil
        return
    end
    local tool = char:FindFirstChildOfClass("Tool")
    if tool and (tool:GetAttribute("IsBow") or tool:GetAttribute("IsBlowdart")) then
        meleeTarget = nil
        return
    end
    if not equippedStats(char) then meleeTarget = nil; return end
    local origin = camera.CFrame.Position
    local closest, best = nil, -math.huge
    for player, row in pairs(entries) do
        local target = player.Character
        local hum = target and target:FindFirstChildOfClass("Humanoid")
        local part = target and target:FindFirstChild("HumanoidRootPart")
        if allied(player, row) or not hum or hum.Health <= 0 or not part
            or target:GetAttribute("Downed") or not target:IsDescendantOf(workspace) then continue end
        local offset = part.Position - root.Position
        local view = part.Position - origin
        if offset.Magnitude > CFG.MeleeRange or math.abs(offset.Y) > 6 or view.Magnitude < 0.1 then continue end
        local dot = camera.CFrame.LookVector:Dot(view.Unit)
        if dot < math.cos(math.rad(55)) or not visiblePart(origin, part, target, char) then continue end
        -- Keep the current opponent until it leaves the cone, range, or line of sight.
        local score = dot + (meleeTarget == player and 0.2 or 0)
        if score > best then closest, best = player, score end
    end
    meleeTarget = closest
    if not closest then return end
    local part = closest.Character:FindFirstChild("HumanoidRootPart")
    if not part then return end
    local goal = CFrame.lookAt(origin, part.Position)
    local strength = CFG.MeleeStrength / 100
    camera.CFrame = camera.CFrame:Lerp(goal, 1 - math.exp(-dt * 28 * strength))
end

local springChar, fallSpeed, springPos, springVel = nil, 0, 0, 0
local landingConnection
local function cameraTick(dt)
    local camera = workspace.CurrentCamera
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if springChar ~= hum then
        if landingConnection then landingConnection:Disconnect(); landingConnection = nil end
        springChar, fallSpeed, springPos, springVel = hum, 0, 0, 0
        if hum then
            landingConnection = hum.StateChanged:Connect(function(_, state)
                if state == Enum.HumanoidStateType.Landed and fallSpeed > 8 then
                    springVel += math.min(fallSpeed * 0.012, 0.35) * 16
                    fallSpeed = 0
                end
            end)
        end
    end
    if not camera or not root or not hum or camera.CameraType == Enum.CameraType.Scriptable
        or camera.CameraSubject ~= hum or LP:GetAttribute("Spectating") then
        fallSpeed, springPos, springVel = 0, 0, 0
        return
    end
    local vy = root.AssemblyLinearVelocity.Y
    if vy < 0 then fallSpeed = -vy
    elseif hum.FloorMaterial ~= Enum.Material.Air then fallSpeed = 0 end
    local rem = math.min(dt, 0.05)
    while rem > 0 do
        local step = math.min(rem, 1 / 240)
        springVel += (-256 * springPos - 17.6 * springVel) * step
        springPos += springVel * step
        rem -= step
    end
    springVel = math.clamp(springVel, -11.2, 11.2)
    springPos = math.clamp(springPos, -0.7, 0.7)
    if CFG.NoLandingBob and (math.abs(springPos) > 0.001 or math.abs(springVel) > 0.01) then
        camera.CFrame = camera.CFrame * CFrame.Angles(-springPos * 0.05, 0, 0) * CFrame.new(0, springPos, 0)
    end
    if hum.Health > 0 then
        aimTick(camera, char, dt)
        meleeAimTick(camera, char, root, dt)
    end
end

function M.destroy()
    if M.closed then return end
    if Shell then Shell.W.flush() end
    writer.flush()
    writer.close()
    M.closed, M.ready = true, false
    RS:UnbindFromRenderStep(RENDER)
    if landingConnection then landingConnection:Disconnect() end
    releaseBlock()
    meleeTarget = nil
    for _, connection in ipairs(conns) do connection:Disconnect() end
    for player in pairs(entries) do removePlayer(player) end
    if layer then layer:Destroy() end
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end

local function panic()
    CFG.Chams, CFG.Names, CFG.Health, CFG.Combat, CFG.Aim, CFG.AutoParry, CFG.NoLandingBob =
        false, false, false, false, false, false, false
    CFG.MeleeAim = false
    meleeTarget = nil
    releaseBlock()
    for _, row in pairs(entries) do clearVisuals(row) end
    writer.save(true)
end

local function boot()
    local combat = Replicated:FindFirstChild("Combat")
    weapons = readModule(combat, "WeaponConfig")
    charge = readModule(combat, "ThrowCharge")
    keybinds = readModule(Replicated, "Keybinds")
    bow = readModule(Replicated:FindFirstChild("Bow"), "Config")
    dart = readModule(Replicated:FindFirstChild("Blowdart"), "Config")
    layer = Instance.new("Folder")
    layer.Name = "R3STSurvivalGamesESP"
    layer.Parent = game:GetService("CoreGui")

    Shell = Kit.moduleShell({
        id = "the-survival-games", title = "The Survival Games", version = BUILD_VERSION,
        gameId = 10773741560, placeId = 72106829458460, tabs = {"Players", "Combat", "Camera"},
        keep = {layer}, cfg = CFG, live = live, conns = conns,
        save = function() return writer.save(true) end, onUnload = M.destroy,
        onSettings = function() Shell.show("Camera") end,
    })
    local W = Shell.W
    local function toggle(page, key, label, desc)
        W.toggle(page, {label = label, key = key, desc = desc,
            get = function() return CFG[key] end,
            set = function(value)
                CFG[key] = value
                if key == "AutoParry" and not value then releaseBlock() end
            end})
    end
    local players = Shell.page("Players")
    toggle(players, "Chams", "Player chams", "Roblox friends appear blue.")
    toggle(players, "Names", "Display names")
    toggle(players, "Health", "Health bars")
    toggle(players, "Combat", "Combat status", "Show equipped weapon, block, parry, stun, or downed state.")
    local fighting = Shell.page("Combat")
    toggle(fighting, "MeleeAim", "Melee aim assist", "Hold either mouse button in cursor-lock mode to track a visible nearby opponent. Friends and teammates are excluded.")
    W.slider(fighting, {label = "Melee aim strength", key = "MeleeStrength", min = 0, max = 100, step = 1,
        get = function() return CFG.MeleeStrength end, set = function(value) CFG.MeleeStrength = value end})
    W.slider(fighting, {label = "Melee tracking range", key = "MeleeRange", min = 3, max = 14, step = 0.5,
        get = function() return CFG.MeleeRange end, set = function(value) CFG.MeleeRange = value end})
    toggle(fighting, "AutoParry", "Auto parry", "Attempts the native Block input against nearby melee swings. The game selects block or parry.")
    toggle(fighting, "Aim", "Soft aim", "Visible camera assist while charging a ranged shot with the cursor locked.")
    W.slider(fighting, {label = "Soft aim strength", key = "AimStrength", min = 0, max = 100, step = 1,
        get = function() return CFG.AimStrength end, set = function(value) CFG.AimStrength = value end})
    W.statusRow(fighting, function() return predictionStatus end)
    W.statusRow(fighting, function()
        local char = LP.Character
        local stats = char and equippedStats(char)
        return stats and string.format("%s | %.1f stud melee reach", stats.Name, stats.Range) or "No melee weapon stats"
    end)
    local camera = Shell.page("Camera")
    toggle(camera, "NoLandingBob", "Reduce landing camera movement")
    W.button(camera, "Panic OFF", "Stop assists and remove overlays.", panic)

    connect(Players.PlayerAdded, addPlayer)
    connect(Players.PlayerRemoving, removePlayer)
    for _, player in Players:GetPlayers() do addPlayer(player) end
    local elapsed, sinceParry = 0, 0
    connect(RS.Heartbeat, function(dt)
        elapsed += dt
        sinceParry += dt
        local checkParry = sinceParry >= 0.033
        local repaint = elapsed >= 0.1
        if not checkParry and not repaint then return end
        if checkParry then sinceParry = 0 end
        if repaint then elapsed = 0 end
        task.spawn(function()
            if M.closed then return end
            local char = LP.Character
            local root = char and char:FindFirstChild("HumanoidRootPart")
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if checkParry then
                if root and hum and hum.Health > 0 then parryTick(char, root) else releaseBlock() end
            end
            if repaint then
                for player, row in pairs(entries) do drawPlayer(player, row) end
            end
        end)
    end)
    connect(UIS.InputBegan, function(input, processed)
        if processed then return end
        if input.KeyCode == Enum.KeyCode.F8 then task.spawn(panic)
        elseif input.KeyCode == Enum.KeyCode.End then task.spawn(M.destroy) end
    end)
    RS:BindToRenderStep(RENDER, Enum.RenderPriority.Camera.Value + 2, cameraTick)
    G[GKEY], M.ready = M, true
    Shell.ready()
    Log.info(string.format("boot %s chams=%s names=%s health=%s combat=%s aim=%s landing=%s melee=%s auto parry=OFF",
        BUILD_VERSION, tostring(CFG.Chams), tostring(CFG.Names), tostring(CFG.Health),
        tostring(CFG.Combat), tostring(CFG.Aim), tostring(CFG.NoLandingBob), tostring(CFG.MeleeAim)))
end

local ok, err = pcall(boot)
if not ok then Log.err("mount failed: " .. tostring(err)); M.destroy() end
return M
