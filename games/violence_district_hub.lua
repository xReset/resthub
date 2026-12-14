-- Violence District Hub v2026-11-06.2 (2026-11-06)
-- .5 Released native wrappers stay inert even if another owner freezes the table.
-- .4 Saved ToF visible aim, observed charge guidance and explicitly approved +20% aim walk.
-- Background repair fails closed during the distinct King's Scourge perk mode.
-- FLAGGED 2026-11-02: shared SpeedBoost +2 reported to rubberband; boots OFF.
-- ToF charge walk was explicitly re-approved despite that risk; saved ON resumes.
-- Background uses exact native evaluators and real GUI/IDs; never background OS input.
-- Native table-field adapter + owned attributes; no executor hooks/direct remotes.
-- Proof: scripts/36265.lua:41-55; 35427.lua:1100-1185,1272-1286;
-- 36276.lua:288-365 (healing uses the same inclusive white interval).
-- Rungs 1/2: reads and owned adornments. Rung 3: native skill UI/walkboost/Speed.
-- Native automation sends normal server traffic; enabled controls resume as requested.
-- Own Line.Rotation at Goal.Rotation + 109 until native input resolves the check.
-- Native tween changes are locally realigned; restore only our last applied value.
-- No direct remotes, hooks, enemy-part edits, hitbox resizing or cooldown spoofing.
-- Server sees resulting motion and native check results; server validation unknown.
-- Proof: 93978595733734/2026-11-02T03-49-31Z, scripts/36275.lua:144-250,1267-1290;
-- 35425.lua:481-487,1271-1292; 35261.lua:582-665; 35433.lua:595-688; tags.txt.
-- Killer forensics 35267.lua:279 checks horizontal speed > WalkSpeed + 8;
-- that is NOT a server tolerance guarantee. No bypass/grace attributes are changed.
-- Shared bonus <=2 at baseline; charge walk composes +20%, with native locks intact.
-- ToF proof: 35240:1033-1073,1287-1336; 35242:390-408,475-493; 35243 charge tiers.
-- Charge timing is conservative observation, not an authoritative readiness/hit promise.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-11-06.2"
local G = getgenv()
local HOST, GKEY = G.__R3ST_HOST, "__VIOLENCE_DISTRICT_HUB"
if game.GameId ~= 6739698191 and game.PlaceId ~= 93978595733734 then return end
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local CS = game:GetService("CollectionService")
local Http = game:GetService("HttpService")
local LP = Players.LocalPlayer
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("violence_district_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end

-- CORE BEGIN
local Core = {}
function Core.role(teamName)
    if teamName == "Killer" then return "Hunter" end
    if teamName == "Survivors" or teamName == "Survivor" then return "Survivor" end
    return nil
end
function Core.keycode(name)
    if name == "Space" then return 0x20 end
    if type(name) == "string" and #name == 1 and name:match("^[A-Z0-9]$") then return string.byte(name) end
    return nil -- Never confuse Roblox Enum values with Windows virtual keys.
end
function Core.greatCenter(goal)
    if type(goal) ~= "number" or goal ~= goal or math.abs(goal) == math.huge then return nil end
    return goal + (102 + 116) / 2 -- native inclusive white interval; 7 degrees each side
end
function Core.restore(owned, object, key)
    local fields = owned[object]
    local entry = fields and fields[key]
    if not entry then return end
    if object.Parent and object:GetAttribute(key) == entry.applied then object:SetAttribute(key, entry.original) end
    fields[key] = nil
end
function Core.release(owned)
    for object, fields in pairs(owned) do
        if object.Parent then
            for key, entry in pairs(fields) do
                if object:GetAttribute(key) == entry.applied then object:SetAttribute(key, entry.original) end
            end
        end
        owned[object] = nil
    end
end
function Core.write(owned, object, key, value)
    local fields = owned[object]
    if not fields then fields = {}; owned[object] = fields end
    local entry = fields[key]
    if entry and object:GetAttribute(key) ~= entry.applied then
        fields[key] = nil -- A native/foreign writer wins; recapture on the next tick.
        return
    end
    if not entry then entry = {original = object:GetAttribute(key)}; fields[key] = entry end
    entry.applied = value
    object:SetAttribute(key, value)
end
-- CORE END

local DEFAULTS = {
    SurvivorEsp = false, HunterEsp = false, HunterTargets = false, HunterDowned = true,
    Generators = false, Hooks = false, Pallets = false, Vaults = false, Exits = false,
    Pickups = false, Other = false, Hazards = false,
    Chams = true, Outlines = true, Names = true, Health = true, Distance = true, ThroughWalls = true,
    Range = 1500, Fill = 0.8, TextSize = 13,
    SurvivorWalk = false, HunterWalk = false, SpeedBoost = false, FastVault = false,
    WalkBonus = 1, AutoGenerator = false, AutoHeal = false, BackgroundChecks = false,
    TofAim = false, TofCharge = false, TofWalk = false, TofCone = 5,
    MT_Mult = 1.25, MT_SpeedBoost = false, MT_WalkBoost = false, MT_HunterSpeed = false,
    MT_PullPace = false, MT_Controller = false, MT_NoTurnSlow = false, MT_DesiredHook = false,
    MT_NewIndex = false, MT_Loop = false, MT_CFrame = false, MT_Velocity = false,
    MT_LinearVel = false, MT_Impulse = false,
}
local LIMITS = {Range = {50, 4000}, Fill = {0.5, 1}, TextSize = {11, 20}, WalkBonus = {1, 2}, TofCone = {1, 8}, MT_Mult = {1, 3}}
local CFG = table.clone(DEFAULTS)
local FILE = "violence_district_hub_config.json"
local M = {build = BUILD_VERSION, cfg = CFG, ready = false, closed = false,
    skillFeedback = {repair = {great = 0, neutral = 0}, heal = {great = 0, neutral = 0}}}
local conns, live, markers, owned = {}, {}, {}, {}
local outcomeConns, outcomeChar, outcomeSeen = {}, nil, {}
local Shell, inputKey, releaseAt, overlay, needle, held
local ToF = {status = "Twist of Fate OFF", nextBind = 0}
local focused, lastInput = true, -math.huge
if type(isrbxactive) == "function" then
    local ok, active = pcall(isrbxactive)
    if ok and type(active) == "boolean" then focused = active end
end
local interactionStatus = "Idle"
local lastInteractionStatus
local function interactionNote(note)
    interactionStatus = note
    if note ~= lastInteractionStatus then Log.info("interaction " .. note); lastInteractionStatus = note end
end
local function releaseHold(reason)
    local old = held
    held = nil -- Clear ownership before native InputEnded can run.
    if not old then return end
    local mode = old.mode
    if mode and rawget(mode.config, mode.field) == mode.applied then
        rawset(mode.config, mode.field, mode.original)
        -- Physical M1 may already be UP. Restore release semantics first, then
        -- create an actual down/up edge only to end the still-active native action.
        if focused and mode.original == "release" and old.action.Parent and old.action:GetAttribute(old.flag) == true
            and type(UIS.IsMouseButtonPressed) == "function" and not UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
            mouse1press()
        end
    end
    if focused then mouse1release() end
    interactionNote("released: " .. reason)
end
local nativeConfig, nativeAction, nextNativeScan = nil, nil, -math.huge
local function claimNativeMode(action, spec)
    if nativeAction ~= action then nativeConfig, nativeAction, nextNativeScan = nil, action, -math.huge end
    if not nativeConfig and os.clock() >= nextNativeScan and type(getgc) == "function" then
        nextNativeScan = os.clock() + 2 -- Discovery retry only, NEVER an action retry timer.
        local pg = LP:FindFirstChild("PlayerGui")
        local pc = pg and pg:FindFirstChild("pcprompts")
        local frame = pc and pc:FindFirstChild("Frame")
        local found, count = nil, 0
        for _, candidate in ipairs(getgc(true)) do
            if type(candidate) == "table" and getmetatable(candidate) == nil
                and rawget(candidate, "script") == action and rawget(candidate, "platform") == "PC"
                and rawget(candidate, "dispatchMode") == "cascade" then
                local prompts = rawget(candidate, "prompts")
                if type(prompts) == "table" and frame and rawget(prompts, "generator") == frame:FindFirstChild("GeneratorRepair")
                    and rawget(prompts, "heal") == frame:FindFirstChild("PlayerHeal") then
                    found, count = candidate, count + 1
                end
            end
        end
        if count == 1 then nativeConfig = found end -- Ambiguity is NOT permission to edit all tables.
    end
    local field = spec.key == "AutoHeal" and "healStopMode" or "repairStopMode"
    local original = nativeConfig and rawget(nativeConfig, field)
    if original ~= "release" and original ~= "movement" then
        interactionNote(spec.label .. " native hold config unavailable; M1-only fallback")
        return nil
    end
    -- Same native option used by clickhold at spawn; change only this action's
    -- stop policy, not cascade priority/clickHold, IDs, progress or validation.
    rawset(nativeConfig, field, "movement")
    Log.info("native " .. spec.label .. " stop mode owned: " .. original .. " -> movement")
    return {config = nativeConfig, field = field, original = original, applied = "movement"}
end
local saveOwner
local counts = {players = 0, objects = 0}
local autoStatus = "Waiting / OFF"
local function valid(key, value)
    if type(value) ~= type(DEFAULTS[key]) then return nil end
    if type(value) == "number" then
        if value ~= value or math.abs(value) == math.huge then return nil end
        value = math.clamp(value, LIMITS[key][1], LIMITS[key][2])
        if key == "WalkBonus" or key == "TextSize" then value = math.floor(value + 0.5) end
    end
    return value
end
local function loadConfig()
    local ok, data = pcall(function() return Http:JSONDecode(readfile(FILE)) end)
    if ok and type(data) == "table" then
        for key in pairs(DEFAULTS) do
            local v = valid(key, data[key]); if v ~= nil then CFG[key] = v end
        end
    end
end
loadConfig()
-- Reported 2026-11-02: shared +2 causes rubberbanding. This detected feature
-- boots OFF until manually armed; the separately approved charge-walk resumes.
CFG.SpeedBoost = false
-- Movement Test methods are experiments: every one boots OFF.
for key, value in pairs(DEFAULTS) do if key:sub(1, 3) == "MT_" and type(value) == "boolean" then CFG[key] = false end end
saveOwner = Kit.configWriter({delay = 0.5, write = function()
    if G[GKEY] ~= M then return false, "Departed owner" end
    local snapshot = {}; for key in pairs(DEFAULTS) do snapshot[key] = CFG[key] end
    local ok = pcall(function() writefile(FILE, Http:JSONEncode(snapshot)) end)
    return ok, ok and nil or "Config write failed"
end})
local function saveConfig() return saveOwner.save() end
local function releaseInput()
    if inputKey then
        keyrelease(inputKey)
        inputKey, releaseAt = nil, nil
    end
end
local function stopGenerator()
    releaseInput()
    local old = needle
    needle = nil
    if not old then return end
    for _, conn in ipairs(old.conns) do conn:Disconnect() end
    -- Native hide/reset or another writer wins. Never restore a departed UI.
    if old.line.Parent and old.line.Rotation == old.applied then old.line.Rotation = old.nativeRotation end
end
local function clearMarkers()
    for target, marker in pairs(markers) do
        marker.gui:Destroy(); marker.cham:Destroy(); markers[target] = nil
    end
end
-- MOVEMENT TEST BEGIN
-- User-requested experiment page (2026-11-06): each method raises local speed by
-- CFG.MT_Mult through a different seam so they can be compared live. All boot OFF.
-- Seams (dump 2026-11-02T03-49-31Z): survivor controller 35425.lua:429-432 base
-- speeds, :416-422 speedboost/walkboost, :1026-1057 Heartbeat WalkSpeed writer with
-- PullPace floor, :1115-1134 _getDesiredBaseSpeed; hunter 35261.lua:659-760 Speed*speedboost.
-- Forensics 35267.lua:279 records horizontal speed > WalkSpeed + 8 (not enforcement).
local MT = {owned = {}, ctrl = nil, ctrlOrig = nil, desiredOrig = nil, lastScan = -math.huge,
    loopBase = nil, loopApplied = nil, lv = nil, att = nil, hum = nil, hooked = false, status = "OFF"}
-- Legacy boosts write the same attributes; two recapturing owners compound each
-- other's value (2026-11-06 report). Any MT method makes the legacy owner stand down.
function MT.anyOn()
    for key, value in pairs(CFG) do
        if value == true and key:sub(1, 3) == "MT_" then return true end
    end
    return false
end
local function mtChar()
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not (char and char.Parent and hum and root and hum.Health > 0) then return nil end
    return char, hum, root
end
function MT.restoreController()
    local t, o = MT.ctrl, MT.ctrlOrig
    if t and o then for k, v in pairs(o) do rawset(t, k, v) end end
    if t and MT.desiredOrig then
        local cls = getmetatable(t); cls = cls and cls.__index
        if type(cls) == "table" then rawset(cls, "_getDesiredBaseSpeed", MT.desiredOrig) end
    end
    MT.desiredOrig, MT.ctrl, MT.ctrlOrig = nil, nil, nil
end
local function mtFindController(char)
    if MT.ctrl and rawget(MT.ctrl, "character") == char then return MT.ctrl end
    if MT.ctrl then MT.restoreController() end
    if type(getgc) ~= "function" or os.clock() - MT.lastScan < 2 then return nil end
    MT.lastScan = os.clock()
    for _, t in ipairs(getgc(true)) do
        if type(t) == "table" and type(rawget(t, "runSpeed")) == "number"
            and type(rawget(t, "knockedWalkSpeed")) == "number" and rawget(t, "character") == char then
            MT.ctrl = t
            MT.ctrlOrig = {runSpeed = t.runSpeed, normalWalkSpeed = t.normalWalkSpeed, crouchSpeed = t.crouchSpeed,
                TURN_ENABLED = t.TURN_ENABLED, PENALTY_ENABLED = t.PENALTY_ENABLED}
            Log.info("movetest controller found runSpeed=" .. tostring(t.runSpeed))
            return t
        end
    end
    return nil
end
local function mtDropPhysics()
    if MT.lv then MT.lv:Destroy(); MT.lv = nil end
    if MT.att then MT.att:Destroy(); MT.att = nil end
end
function MT.release()
    Core.release(MT.owned)
    MT.restoreController()
    mtDropPhysics()
    local _, hum = mtChar()
    if hum and MT.loopApplied and hum.WalkSpeed == MT.loopApplied and MT.loopBase then hum.WalkSpeed = MT.loopBase end
    MT.loopBase, MT.loopApplied = nil, nil
end
local function mtInstallNewIndex()
    if MT.hooked or type(hookmetamethod) ~= "function" or type(checkcaller) ~= "function" then return end
    MT.hooked = true
    local wrap = type(newcclosure) == "function" and newcclosure or function(f) return f end
    local old
    old = hookmetamethod(game, "__newindex", wrap(function(self, key, value)
        if key == "WalkSpeed" and CFG.MT_NewIndex and not M.closed and self == MT.hum
            and type(value) == "number" and value > 0 and not checkcaller() then
            return old(self, key, value * CFG.MT_Mult)
        end
        return old(self, key, value)
    end))
    Log.info("movetest __newindex hook installed")
end
-- Native WalkSpeed with our own direct-write / hook scaling removed.
local function mtBase(hum)
    local ws = hum.WalkSpeed
    if CFG.MT_Loop and MT.loopApplied and ws == MT.loopApplied then ws = MT.loopBase or ws end
    if CFG.MT_NewIndex and MT.hooked then ws = ws / CFG.MT_Mult end
    return ws
end
-- 10 Hz: attribute and controller-table methods.
function MT.sync()
    local char, hum = mtChar()
    if not char then return end
    MT.hum = hum
    local mult = CFG.MT_Mult
    local function attr(key, on, fallback)
        if not on then Core.restore(MT.owned, char, key); return end
        local fields = MT.owned[char]; local e = fields and fields[key]
        local base
        if e then base = e.original else base = char:GetAttribute(key) end
        if type(base) ~= "number" or base <= 0 then base = fallback end
        if base then Core.write(MT.owned, char, key, base * mult) end
    end
    attr("speedboost", CFG.MT_SpeedBoost, 1)
    attr("walkboost", CFG.MT_WalkBoost, 1)
    attr("Speed", CFG.MT_HunterSpeed, nil)
    attr("PullPace", CFG.MT_PullPace, 17)
    if not (CFG.MT_Controller or CFG.MT_NoTurnSlow or CFG.MT_DesiredHook) then
        if MT.ctrl then MT.restoreController() end
    else
        local t = mtFindController(char)
        if t then
            local o = MT.ctrlOrig
            local k = CFG.MT_Controller and mult or 1
            rawset(t, "runSpeed", o.runSpeed * k)
            rawset(t, "normalWalkSpeed", o.normalWalkSpeed * k)
            rawset(t, "crouchSpeed", o.crouchSpeed * k)
            if CFG.MT_NoTurnSlow then
                rawset(t, "TURN_ENABLED", false); rawset(t, "PENALTY_ENABLED", false); rawset(t, "currentTurnSlowFactor", 1)
            else
                rawset(t, "TURN_ENABLED", o.TURN_ENABLED); rawset(t, "PENALTY_ENABLED", o.PENALTY_ENABLED)
            end
            local cls = getmetatable(t); cls = cls and cls.__index
            if type(cls) == "table" then
                if CFG.MT_DesiredHook and not MT.desiredOrig then
                    local orig = rawget(cls, "_getDesiredBaseSpeed")
                    if type(orig) == "function" then
                        MT.desiredOrig = orig
                        rawset(cls, "_getDesiredBaseSpeed", function(self, ...) return orig(self, ...) * CFG.MT_Mult end)
                    end
                elseif not CFG.MT_DesiredHook and MT.desiredOrig then
                    rawset(cls, "_getDesiredBaseSpeed", MT.desiredOrig); MT.desiredOrig = nil
                end
            end
        end
    end
    if CFG.MT_NewIndex then mtInstallNewIndex() end
end
-- PreSimulation: direct writes and physics methods, after the native frame writers.
function MT.physics(dt)
    local char, hum, root = mtChar()
    if not char then mtDropPhysics(); return end
    MT.hum = hum
    local mult = CFG.MT_Mult
    local base = mtBase(hum)
    if CFG.MT_Loop then
        if hum.WalkSpeed ~= MT.loopApplied then MT.loopBase = hum.WalkSpeed end
        if MT.loopBase and MT.loopBase > 0 then
            MT.loopApplied = MT.loopBase * mult; hum.WalkSpeed = MT.loopApplied
        end
    elseif MT.loopApplied then
        if hum.WalkSpeed == MT.loopApplied and MT.loopBase then hum.WalkSpeed = MT.loopBase end
        MT.loopBase, MT.loopApplied = nil, nil
    end
    local dir = hum.MoveDirection
    dir = Vector3.new(dir.X, 0, dir.Z)
    local moving = dir.Magnitude > 0.05 and base > 0
    if moving then dir = dir.Unit end
    local target = base * mult
    local vel = root.AssemblyLinearVelocity
    if CFG.MT_CFrame and moving then root.CFrame = root.CFrame + dir * (base * (mult - 1) * dt) end
    if CFG.MT_Velocity and moving then
        root.AssemblyLinearVelocity = Vector3.new(dir.X * target, vel.Y, dir.Z * target)
    end
    if CFG.MT_Impulse and moving then
        local along = vel.X * dir.X + vel.Z * dir.Z
        if along < target then root:ApplyImpulse(dir * ((target - along) * root.AssemblyMass)) end
    end
    if CFG.MT_LinearVel then
        if not MT.lv or MT.lv.Parent ~= root then
            mtDropPhysics()
            MT.att = Instance.new("Attachment"); MT.att.Name = "VD_MT_Att"; MT.att.Parent = root
            local lv = Instance.new("LinearVelocity")
            lv.Name = "VD_MT_LV"; lv.Attachment0 = MT.att
            lv.RelativeTo = Enum.ActuatorRelativeTo.World
            lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
            lv.PrimaryTangentAxis = Vector3.xAxis; lv.SecondaryTangentAxis = Vector3.zAxis
            lv.MaxForce = 1e6; lv.Parent = root; MT.lv = lv
        end
        MT.lv.Enabled = moving
        if moving then MT.lv.PlaneVelocity = Vector2.new(dir.X * target, dir.Z * target) end
    elseif MT.lv then mtDropPhysics() end
    MT.status = string.format("WalkSpeed %.1f · native %.1f · actual %.1f st/s · target %.1f%s",
        hum.WalkSpeed, base, Vector3.new(vel.X, 0, vel.Z).Magnitude, target, MT.ctrl and " · ctrl found" or "")
end
-- MOVEMENT TEST END
local function set(key, value)
    if M.closed then return end
    local checked = valid(key, value); if checked == nil then return end
    CFG[key] = checked
    Log.info("control " .. key .. "=" .. tostring(checked))
    if (key == "AutoGenerator" or key == "AutoHeal") and not checked then
        if needle and needle.mode == (key == "AutoHeal" and "heal" or "repair") then stopGenerator() end
        if held and held.kind == key then releaseHold("toggle OFF") end
        autoStatus = "Waiting / OFF"
    end
    if key == "BackgroundChecks" and not checked and not focused then
        stopGenerator(); releaseHold("background OFF")
    end
    if key == "SurvivorWalk" or key == "HunterWalk" or key == "WalkBonus" or key == "SpeedBoost" or key == "FastVault" or key == "TofWalk" then Core.release(owned) end
    if key == "TofAim" or key == "TofCharge" then ToF.release() end
    if key:sub(1, 3) == "MT_" then MT.release() end
    clearMarkers() -- Toggles OFF take effect immediately, not on the next roster scan.
    saveConfig()
end
local function panic()
    for key, value in pairs(DEFAULTS) do if type(value) == "boolean" then CFG[key] = false end end
    stopGenerator(); releaseHold("panic"); ToF.release(); Core.release(owned); MT.release(); clearMarkers(); autoStatus = "OFF (panic)"; saveConfig()
end
local function destroy()
    if M.closed then return end
    saveOwner.flush(); saveOwner.close()
    M.closed, M.ready = true, false
    for _, conn in ipairs(conns) do conn:Disconnect() end
    for _, conn in ipairs(outcomeConns) do conn:Disconnect() end
    pcall(stopGenerator)
    pcall(releaseHold, "unload")
    ToF.release()
    Core.release(owned); pcall(MT.release); clearMarkers()
    if overlay then overlay:Destroy() end
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end
M.destroy, M.panic, M.set = destroy, panic, set
G[GKEY] = M

local COLORS = {
    Survivor = Color3.fromRGB(83, 210, 165), Hunter = Color3.fromRGB(246, 86, 105),
    Generators = Color3.fromRGB(245, 203, 91), Hooks = Color3.fromRGB(196, 137, 255),
    Pallets = Color3.fromRGB(106, 184, 245), Vaults = Color3.fromRGB(124, 211, 245),
    Exits = Color3.fromRGB(98, 239, 182), Pickups = Color3.fromRGB(255, 178, 99),
    Other = Color3.fromRGB(205, 211, 220), Hazards = Color3.fromRGB(250, 111, 68),
}
-- Only captured gameplay tags; no name-guessing entire Workspace trees.
local CATEGORIES = {
    {key = "Generators", label = "Generator", tags = {"Generator", "GeneratorPoint"}},
    {key = "Hooks", label = "Hook", tags = {"HookPoint", "UnhookPoint"}},
    {key = "Pallets", label = "Pallet", tags = {"pallet", "PalletPoint", "PalletPointSlide"}},
    {key = "Vaults", label = "Vault", tags = {"VaultPoint"}},
    {key = "Exits", label = "Exit", tags = {"Exit", "ExitPoint", "EscapePart"}},
    {key = "Pickups", label = "Pickup", tags = {"Item", "pumpkin"}},
    {key = "Other", label = "Interactable", tags = {"Drawer", "Bench"}},
    {key = "Hazards", label = "Spike", tags = {"Spike"}},
}
local function partOf(object)
    if object:IsA("BasePart") then return object end
    if object:IsA("Model") then return object.PrimaryPart or object:FindFirstChildWhichIsA("BasePart", true) end
    return nil
end
local function objectTarget(object, category)
    local current = object
    -- Use tagged model when available, so each generator/pallet has one marker.
    while current and current ~= workspace do
        if current:IsA("Model") then
            for _, tag in ipairs(category.tags) do if CS:HasTag(current, tag) then return current end end
        end
        current = current.Parent
    end
    if object:IsA("BasePart") and object.Parent and object.Parent:IsA("Model") then return object.Parent end
    return object
end
local function createMarker(target)
    local gui = Instance.new("BillboardGui")
    gui.Name, gui.AlwaysOnTop, gui.LightInfluence = "VD_Label", true, 0
    gui.Size, gui.StudsOffsetWorldSpace = UDim2.fromOffset(230, 52), Vector3.new(0, 3, 0)
    gui.Parent = overlay
    local text = Instance.new("TextLabel")
    text.Size, text.BackgroundTransparency = UDim2.fromScale(1, 1), 1
    text.Font, text.TextStrokeTransparency, text.TextWrapped = Enum.Font.GothamMedium, 0.25, true
    text.Parent = gui
    local cham = Instance.new("Highlight")
    cham.Name, cham.Adornee, cham.Parent = "VD_Outline", target, overlay
    local marker = {gui = gui, text = text, cham = cham}
    markers[target] = marker
    return marker
end
local function showMarker(seen, target, part, label, color, hp, maxHp, origin)
    if not (part and part:IsDescendantOf(workspace)) then return end
    local distance = (part.Position - origin).Magnitude
    if distance > CFG.Range then return end
    local marker = markers[target] or createMarker(target)
    marker.gui.Adornee = part
    marker.gui.AlwaysOnTop = CFG.ThroughWalls
    marker.cham.Enabled = CFG.Chams or CFG.Outlines
    marker.cham.FillTransparency = CFG.Chams and CFG.Fill or 1
    marker.cham.DepthMode = CFG.ThroughWalls and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
    marker.cham.FillColor, marker.cham.OutlineColor = color, color
    marker.cham.OutlineTransparency = CFG.Outlines and 0.15 or 1
    marker.text.TextColor3, marker.text.TextSize = color, CFG.TextSize
    local lines = {}
    if CFG.Names then table.insert(lines, label) end
    if CFG.Health and hp then table.insert(lines, string.format("HP %.0f / %.0f", hp, maxHp)) end
    if CFG.Distance then table.insert(lines, string.format("%.0f studs", distance)) end
    marker.text.Text = table.concat(lines, "\n")
    seen[target] = true
end
local function scanEsp()
    local seen = {}
    counts.players, counts.objects = 0, 0
    local camera = workspace.CurrentCamera
    local char = LP.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local origin = root and root.Position or (camera and camera.CFrame.Position)
    if origin then
        local localRole = Core.role(LP.Team and LP.Team.Name)
        for _, player in ipairs(Players:GetPlayers()) do
            local role = Core.role(player.Team and player.Team.Name)
            local model = player.Character
            local hum = model and model:FindFirstChildOfClass("Humanoid")
            local enabled = (role == "Hunter" and CFG.HunterEsp) or (role == "Survivor" and CFG.SurvivorEsp)
            if localRole == "Hunter" and role == "Survivor" and CFG.HunterTargets then enabled = true end
            if player ~= LP and enabled and model and hum and hum.Health > 0 then
                local downed = role == "Survivor" and hum.Health <= 50
                if not (localRole == "Hunter" and downed and not CFG.HunterDowned) then
                    local state = model:GetAttribute("IsHooked") and "HOOKED" or (model:GetAttribute("IsCarried") and "CARRIED" or (downed and "DOWNED" or role))
                    local part = model:FindFirstChild("Head") or partOf(model)
                    showMarker(seen, model, part, player.DisplayName .. " · " .. state, COLORS[role], hum.Health, hum.MaxHealth, origin)
                    if seen[model] then counts.players = counts.players + 1 end
                end
            end
        end
        for _, category in ipairs(CATEGORIES) do
            if CFG[category.key] then
                for _, tag in ipairs(category.tags) do
                    for _, object in ipairs(CS:GetTagged(tag)) do
                        if object:IsDescendantOf(workspace) then
                            local target = objectTarget(object, category)
                            if not seen[target] then
                                local label = category.label
                                if tag == "pumpkin" then label = "Pumpkin" elseif tag == "Item" then label = "Item" end
                                if tag == "Drawer" or tag == "Bench" then label = tag end
                                showMarker(seen, target, partOf(target), label, COLORS[category.key], nil, nil, origin)
                                if seen[target] then counts.objects = counts.objects + 1 end
                            end
                        end
                    end
                end
            end
        end
    end
    for target, marker in pairs(markers) do
        if not seen[target] then marker.gui:Destroy(); marker.cham:Destroy(); markers[target] = nil end
    end
end
-- Native module-field adapter: no hookfunction/metatable/remote interception.
-- 35242:475-493 -> 35240:1287-1307 feeds BOTH normal Fire and local effects.
function ToF.context()
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if M.closed or Core.role(LP.Team and LP.Team.Name) ~= "Survivor" or not (char and char.Parent and hum and root)
        or not root:IsA("BasePart") or not (hum.Health > 50) or LP:GetAttribute("IsDead") or char:GetAttribute("Aiming") ~= true
        or LP:GetAttribute("TofAimZoom") ~= true then return nil end
    -- These are real native guards, not state we clear to regain movement/fire.
    for _, flag in ipairs({"IsHooked", "IsCarried", "Trapped", "Disabled", "Rooted", "Ragdolled", "MovementLocked", "IsBeingHealed", "Chained"}) do
        if char:GetAttribute(flag) then return nil end
    end
    local trigger = char:FindFirstChild("RagdollTrigger")
    if trigger and trigger:IsA("BoolValue") and trigger.Value then return nil end
    local action = char:FindFirstChild("CheckInterractable")
    if action then
        for _, flag in ipairs({"isVaulting", "isSliding", "isDroppingPallet", "isRepairing", "isHealing", "isUnhooking", "isExiting"}) do
            if action:GetAttribute(flag) then return nil end
        end
    end
    return char, root
end
function ToF.release()
    local binding = ToF.binding
    ToF.binding = nil
    if binding and rawget(binding.module, "aimDirection") == binding.wrapper then
        local restored = pcall(rawset, binding.module, "aimDirection", binding.original)
        if not restored then Log.info("ToF adapter frozen by another owner; departed wrapper remains inert") end
    end
    ToF.char, ToF.since, ToF.lastTarget, ToF.pending = nil, nil, nil, nil
    ToF.nextBind = 0
    if ToF.watchConn then ToF.watchConn:Disconnect(); ToF.watchConn = nil end
    ToF.watched = nil
    ToF.status = "Twist of Fate idle / OFF"
end
function ToF.muzzle(char, root)
    -- Exact native safeOrigin geometry, 35242:392-406,475-487. Never change origin.
    local anchor = root.Position + Vector3.new(0, 1.373, 0)
    local muzzle = (root.CFrame * CFrame.new(0.7, 1.373, -2.5)).Position
    local delta = muzzle - anchor
    if delta.Magnitude <= 0 then return muzzle end
    local params = RaycastParams.new()
    params.FilterType, params.FilterDescendantsInstances, params.IgnoreWater = Enum.RaycastFilterType.Exclude, {char}, true
    local hit = workspace:Blockcast(CFrame.new(anchor, muzzle), Vector3.new(0.5, 0.5, 0.5), delta, params)
    return hit and hit.Position - delta.Unit * 0.5 or muzzle
end
function ToF.clearRay(origin, point, char, target)
    local delta = point - origin
    if delta.Magnitude < 0.001 then return false end
    local params = RaycastParams.new()
    params.FilterType, params.FilterDescendantsInstances, params.IgnoreWater = Enum.RaycastFilterType.Exclude, {char}, true
    local hit = workspace:Raycast(origin, delta, params)
    return not hit or hit.Instance:IsDescendantOf(target)
end
function ToF.pick(char, root, cameraCF, original)
    local camera = workspace.CurrentCamera
    if not camera or typeof(original) ~= "Vector3" or original.Magnitude < 0.001 then return nil end
    local origin = ToF.muzzle(char, root)
    local best, bestDot = nil, math.cos(math.rad(CFG.TofCone))
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LP and not player:GetAttribute("IsDead") and Core.role(player.Team and player.Team.Name) == "Hunter" then
            local target = player.Character
            local hum = target and target:FindFirstChildOfClass("Humanoid")
            local part = target and (target:FindFirstChild("Torso") or target:FindFirstChild("HumanoidRootPart"))
            if target and target:IsDescendantOf(workspace) and hum and hum.Health > 0 and part and part:IsA("BasePart") then
                local delta = part.Position - origin
                if delta.Magnitude > 0.001 and delta.Magnitude <= 1000 then
                    local direction = delta.Unit
                    local dot = direction:Dot(original.Unit)
                    local _, visible = camera:WorldToViewportPoint(part.Position)
                    local cameraDelta = part.Position - cameraCF.Position
                    if visible and dot > bestDot and cameraDelta.Magnitude > 0.001
                        and cameraDelta.Unit:Dot(cameraCF.LookVector) >= math.cos(math.rad(CFG.TofCone))
                        and ToF.clearRay(origin, part.Position, char, target)
                        and ToF.clearRay(cameraCF.Position, part.Position, char, target) then
                        best, bestDot = direction, dot
                    end
                end
            end
        end
    end
    return best
end
function ToF.bind()
    if ToF.binding or ToF.pending or os.clock() < ToF.nextBind then return end
    ToF.nextBind = os.clock() + 2
    local modules = RS:FindFirstChild("Modules")
    local items = modules and modules:FindFirstChild("Items")
    local folder = items and items:FindFirstChild("TwistOfFate")
    local source = folder and folder:FindFirstChild("TwistoffateEffects")
    if not source or not source:IsA("ModuleScript") then ToF.status = "ToF native effects module unavailable"; return end
    local ticket = {}
    ToF.pending = ticket
    local ok, module = pcall(require, source)
    -- require may yield: departed generations/toggles must never install a late wrapper.
    if ToF.pending ~= ticket then return end
    ToF.pending = nil
    if M.closed or G[GKEY] ~= M or not (CFG.TofAim or CFG.TofCharge) then return end
    if not ok or type(module) ~= "table" or getmetatable(module) ~= nil or table.isfrozen(module) or type(rawget(module, "aimDirection")) ~= "function" then
        ToF.status = "ToF native adapter unavailable"
        if ToF.bindError ~= tostring(module) then Log.info(ToF.status); ToF.bindError = tostring(module) end
        return
    end
    local original = module.aimDirection
    local binding = {module = module, original = original}
    binding.wrapper = function(char, cameraCF)
        -- Original errors remain original errors. Assistance errors never break firing.
        local direction = original(char, cameraCF)
        local okAssist, result = pcall(function()
            if M.closed or G[GKEY] ~= M or ToF.binding ~= binding or rawget(binding.module, "aimDirection") ~= binding.wrapper then return nil end
            local active, root = ToF.context()
            if active ~= char or not focused or UIS:GetFocusedTextBox() then return nil end
            -- Native shootNow calls this for EVERY shot, including jam/empty outcomes.
            -- Reset the observed charge without changing its native timer/tier.
            ToF.char, ToF.since = char, os.clock()
            if CFG.TofAim then return ToF.pick(char, root, cameraCF, direction) end
            return nil
        end)
        if okAssist and result then ToF.lastTarget = os.clock(); return result end
        if not okAssist and not ToF.aimError then Log.info("ToF selection failed; native direction preserved"); ToF.aimError = true end
        return direction
    end
    module.aimDirection = binding.wrapper
    ToF.binding = binding
    Log.info("ToF native direction adapter bound; manual fire, cone=" .. tostring(CFG.TofCone))
end
function ToF.step()
    local current = LP.Character
    if ToF.watched ~= current then
        ToF.release()
        ToF.watched, ToF.char, ToF.since = current, nil, nil
        if current then
            ToF.watchConn = current:GetAttributeChangedSignal("Aiming"):Connect(function()
                ToF.char, ToF.since = nil, nil
                if current:GetAttribute("Aiming") ~= true then ToF.release(); Core.restore(owned, current, "walkboost") end
            end)
        end
    end
    if not (CFG.TofAim or CFG.TofCharge) then
        if ToF.binding or ToF.since then ToF.release() end
        return
    end
    local char = ToF.context()
    if not char then
        if ToF.binding or ToF.pending or ToF.since then ToF.release() end
        ToF.char, ToF.since = nil, nil
        ToF.status = "ToF: hold native aim with the item equipped"
        return
    end
    if not focused or UIS:GetFocusedTextBox() then
        ToF.char, ToF.since = nil, nil
        ToF.status = "ToF assistance paused (focus / text input)"
        return
    end
    ToF.bind()
    if not ToF.binding or ToF.context() ~= char or not focused then return end
    if rawget(ToF.binding.module, "aimDirection") ~= ToF.binding.wrapper then
        -- A foreign owner wins. Do not recapture and stack another wrapper.
        ToF.status = "ToF adapter ownership changed; native owner preserved"
        ToF.char, ToF.since = nil, nil
        return
    end
    if ToF.char ~= char or not ToF.since then ToF.char, ToF.since = char, os.clock() end
    local elapsed = math.max(0, os.clock() - ToF.since)
    local charge = elapsed >= 3 and "3s observed; best native tier" or string.format("observed charge %.1f / 3.0s", elapsed)
    local aim = CFG.TofAim and string.format("aim cone %.0f°; manual fire", CFG.TofCone) or "native aim"
    local corrected = ToF.lastTarget and os.clock() - ToF.lastTarget < 0.8 and " · direction assisted" or ""
    ToF.status = "ToF: " .. (CFG.TofCharge and charge .. " · " or "") .. aim .. corrected .. "; no hit guarantee"
end
local boundChar, boundRole
local function syncWalk()
    local char = LP.Character
    local role = Core.role(LP.Team and LP.Team.Name)
    if char ~= boundChar or role ~= boundRole then Core.release(owned); boundChar, boundRole = char, role end
    if MT.anyOn() then Core.release(owned); return end
    if not char or not char.Parent then return end
    local chargeWalk = CFG.TofWalk and role == "Survivor" and ToF.context() == char
        and not char:GetAttribute("Crouching") and not char:GetAttribute("Crouchingserver")
    local enabled = CFG.SpeedBoost or (role == "Hunter" and CFG.HunterWalk) or (role == "Survivor" and CFG.SurvivorWalk) or chargeWalk
    if not enabled and not (role == "Survivor" and CFG.FastVault) then Core.release(owned); return end
    if role == "Survivor" and not chargeWalk and (not CFG.SurvivorWalk or CFG.SpeedBoost) then Core.restore(owned, char, "walkboost") end
    local function baseline(key, fallback)
        local fields = owned[char]
        local entry = fields and fields[key]
        local value
        if entry then value = entry.original else value = char:GetAttribute(key) end
        return type(value) == "number" and value > 0 and value < math.huge and value or fallback
    end
    if role == "Survivor" and CFG.FastVault then
        -- Native animation consumer only. Do not force the run-up evaluator,
        -- edit traversal physics, or fabricate VaultCompleteEventpart1.
        Core.write(owned, char, "vaultspeed", baseline("vaultspeed", 1) * 1.15)
    end
    if not enabled then return end
    if role == "Survivor" and not CFG.SpeedBoost then Core.restore(owned, char, "speedboost") end
    local boost = char:GetAttribute("speedboost") or 1
    if type(boost) ~= "number" or boost <= 0 or boost ~= boost or boost == math.huge then Core.release(owned); return end
    if role == "Survivor" then
        if CFG.SpeedBoost then
            -- Native multiplier reaches walk AND run; known +2 rubberband risk.
            Core.write(owned, char, "speedboost", baseline("speedboost", 1) + CFG.WalkBonus / 17)
        end
        if chargeWalk or (CFG.SurvivorWalk and not CFG.SpeedBoost) then
            local base = baseline("walkboost", 1)
            if CFG.SurvivorWalk and not CFG.SpeedBoost then base = base + CFG.WalkBonus / (10 * math.max(1, boost)) end
            -- One owner composes the bonus once. 10 -> 12 unbuffed, never 12 -> 14.4.
            -- Native downed/root/aim/sprint logic and foreign attribute writes win.
            Core.write(owned, char, "walkboost", base * (chargeWalk and 1.2 or 1))
        end
    elseif role == "Hunter" then
        local fields = owned[char]
        local entry = fields and fields.Speed
        local base
        if entry then base = entry.original else base = char:GetAttribute("Speed") end
        if type(base) == "number" and base > 0 then
            Core.write(owned, char, "Speed", base + CFG.WalkBonus / math.max(1, boost))
        else Core.release(owned) end
    end
end
local function actionContext()
    if M.closed or (not focused and not CFG.BackgroundChecks) or (focused and UIS:GetFocusedTextBox()) then return nil end
    if Core.role(LP.Team and LP.Team.Name) ~= "Survivor" then return nil end
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not char or not char.Parent or not hum or hum.Health <= 50 then return nil end
    for _, flag in ipairs({"IsHooked", "IsCarried", "Trapped", "Disabled"}) do
        if char:GetAttribute(flag) then return nil end
    end
    local action = char:FindFirstChild("CheckInterractable")
    if not action then return nil end
    return char, action, hum
end
local ACTIONS = {
    {key = "AutoGenerator", flag = "isRepairing", prompt = "GeneratorRepair", label = "repair"},
    {key = "AutoHeal", flag = "isHealing", prompt = "PlayerHeal", label = "heal"},
}
local function observeOutcomes()
    local char = LP.Character
    if char ~= outcomeChar then
        for _, conn in ipairs(outcomeConns) do conn:Disconnect() end
        outcomeConns, outcomeSeen, outcomeChar = {}, {}, char
    end
    if not char then return end
    for _, spec in ipairs({{script = "Skillcheck-gen", mode = "repair", key = "AutoGenerator"}, {script = "Skillcheck-player", mode = "heal", key = "AutoHeal"}}) do
        local source = char:FindFirstChild(spec.script)
        if source and source:IsA("LocalScript") then
            for _, feedback in ipairs({{name = "Great", result = "great"}, {name = "Confirm", result = "neutral"}}) do
                local audio = source:FindFirstChild(feedback.name)
                -- AudioBus.getPlayer/restart: 35158.lua:477-530. Native assets can
                -- be AudioEmitter/AudioPlayer, not only legacy Sound objects.
                if audio and audio:IsA("AudioEmitter") then audio = audio:FindFirstChildOfClass("AudioPlayer") end
                if audio and (audio:IsA("AudioPlayer") or audio:IsA("Sound")) and not outcomeSeen[audio] then
                    outcomeSeen[audio] = true
                    table.insert(outcomeConns, audio:GetPropertyChangedSignal("IsPlaying"):Connect(function()
                        if not M.closed and LP.Character == char and CFG[spec.key] and audio.IsPlaying then
                            M.skillFeedback[spec.mode][feedback.result] = M.skillFeedback[spec.mode][feedback.result] + 1
                            Log.info("native " .. spec.mode .. " feedback=" .. feedback.result .. " (client evaluation; server acceptance unverified)")
                        end
                    end))
                end
            end
        end
    end
end
local movementSettleUntil = -math.huge
local function stepHold()
    local char, action, hum = actionContext()
    if not action then releaseHold("context lost"); return end
    if hum.MoveDirection and hum.MoveDirection.Magnitude > 0.05 then
        movementSettleUntil = os.clock() + 0.15
        releaseHold("movement intent"); return
    end
    if not focused then
        -- Continue only an already-active native action; never start/click while
        -- another application has focus. Keep its owned movement-stop policy.
        if held and (held.char ~= char or not CFG[held.kind] or action:GetAttribute(held.flag) ~= true) then
            releaseHold("background action ended")
        end
        return
    end
    if type(mouse1press) ~= "function" or type(mouse1release) ~= "function" then
        releaseHold("API unavailable"); interactionNote("mouse API unavailable"); return
    end
    if (LP:GetAttribute("kb_interact") or "MouseButton1") ~= "MouseButton1" then
        releaseHold("bind changed"); interactionNote("use native M1 interact bind"); return
    end
    if held and (held.char ~= char or not CFG[held.kind]) then releaseHold("owner changed") end
    local pg = LP:FindFirstChild("PlayerGui")
    local pc = pg and pg:FindFirstChild("pcprompts")
    local frame = pc and pc:FindFirstChild("Frame")
    local function visiblePrompt(name)
        local p = frame and frame:FindFirstChild(name)
        return pc and pc.Enabled and frame.Visible and p and p.Visible
    end
    if held then
        if action:GetAttribute(held.flag) == true then
            if not held.active then interactionNote(held.label .. " active (native)"); held.active = true end
            return -- Hold for the entire native progress bar, not just its checks.
        end
        if held.active or not visiblePrompt(held.prompt) then releaseHold("native action ended"); return end
        return -- Await native start; never spam requests on a timer.
    end
    for _, spec in ipairs(ACTIONS) do
        if CFG[spec.key] then
            local active = action:GetAttribute(spec.flag) == true
            local start = visiblePrompt(spec.prompt)
            -- Cascade input can choose a different interaction. Only auto-start an
            -- unambiguous native prompt; never click a generic nearest object.
            if start and not active then
                for _, other in ipairs({"VaultPromptGui", "PalletSlidePromptGui", "PalletDropPromptGui", "pumpkinstomp", "pickup", "putdown", "Exit", "FreePlayer", "FreeYourself", "GeneratorRepair", "PlayerHeal"}) do
                    if other ~= spec.prompt and visiblePrompt(other) then start = false; break end
                end
                for _, flag in ipairs({"isRepairing", "isHealing", "isExiting", "isUnhooking", "isVaulting", "isSliding", "isDroppingPallet"}) do
                    if action:GetAttribute(flag) == true then start = false; break end
                end
            end
            if active or (start and os.clock() >= movementSettleUntil) then
                local mode = claimNativeMode(action, spec)
                held = {char = char, action = action, kind = spec.key, flag = spec.flag, prompt = spec.prompt, label = spec.label, active = active, mode = mode}
                mouse1press()
                interactionNote(spec.label .. (active and " held (native active)" or " M1 held; awaiting native start"))
                return
            end
        end
    end
end
local function generatorContext()
    local _, action = actionContext()
    if not action then return nil end
    local mode
    if CFG.AutoGenerator and action:GetAttribute("isRepairing") == true then mode = "repair"
    elseif CFG.AutoHeal and action:GetAttribute("isHealing") == true then mode = "heal" end
    if not mode then return nil end
    local pg = LP:FindFirstChild("PlayerGui")
    local gui = pg and pg:FindFirstChild("SkillCheckPromptGui")
    local check = gui and gui:FindFirstChild("Check")
    local line, goal = check and check:FindFirstChild("Line"), check and check:FindFirstChild("Goal")
    if not (gui and gui.Enabled and check and check.Visible and line and goal) then return nil end
    return check, line, goal, mode
end
-- Native handleSkillCheck, not a forged result packet. Source/arity and all
-- three GUI upvalues must match this character/check; ambiguity fails closed.
-- Captured definitions: 36275.lua:144 (Line:126), 36276.lua:288 (Line:180).
local nextHandlerScan = -math.huge
local function backgroundHandler(check, line, goal, mode)
    if os.clock() < nextHandlerScan then return nil end
    nextHandlerScan = os.clock() + 2
    if type(getgc) ~= "function" or type(getfenv) ~= "function" or type(debug.getupvalue) ~= "function" then return nil end
    local char = LP.Character
    local source = char and char:FindFirstChild(mode == "heal" and "Skillcheck-player" or "Skillcheck-gen")
    if not source then return nil end
    local found, count, inputs = nil, 0, {}
    local scanOK, candidates = pcall(getgc, true)
    if not scanOK or type(candidates) ~= "table" then return nil end
    for _, fn in ipairs(candidates) do
        if type(fn) == "function" then
            local ok, definition, arity, vararg = pcall(debug.info, fn, "la")
            local evaluator = ok and definition == (mode == "heal" and 180 or 126) and arity == 1
            local repairInput = ok and mode == "repair" and definition == 495 and arity == 2
            if (evaluator or repairInput) and not vararg then
                local envOK, environment = pcall(getfenv, fn)
                if envOK and type(environment) == "table" and rawget(environment, "script") == source then
                    local hasCheck, hasLine, hasGoal = false, false, false
                    for index = 1, 32 do
                        local upOK, value = pcall(debug.getupvalue, fn, index)
                        if not upOK then break end
                        if value == check then hasCheck = true end
                        if value == line then hasLine = true end
                        if value == goal then hasGoal = true end
                    end
                    if evaluator and hasCheck and hasLine and hasGoal then found, count = fn, count + 1 end
                    if repairInput and hasLine and hasGoal then table.insert(inputs, fn) end
                end
            end
        end
    end
    if count ~= 1 then return nil end
    if mode == "heal" then return found end
    -- 36275:1271-1370 has a DIFFERENT KingScourgeHit branch. Its ordinary
    -- evaluator cannot service that mode. Read the exact native input closure's
    -- u10 flag (captured order: mode=3, Line=4, Goal=5); never edit its state.
    local guard, guards = nil, 0
    for _, fn in ipairs(inputs) do
        local hasEvaluator, hasChar = false, false
        for index = 1, 32 do
            local upOK, value = pcall(debug.getupvalue, fn, index)
            if not upOK then break end
            if value == found then hasEvaluator = true end
            if value == char then hasChar = true end
        end
        local okLine, actualLine = pcall(debug.getupvalue, fn, 4)
        local okGoal, actualGoal = pcall(debug.getupvalue, fn, 5)
        if hasEvaluator and hasChar and okLine and okGoal and actualLine == line and actualGoal == goal then guard, guards = fn, guards + 1 end
    end
    if guards ~= 1 then return nil end
    local gateOK, scourge = pcall(debug.getupvalue, guard, 3)
    if gateOK and scourge == false then return found end
    return nil -- Unknown / perk burst: fail closed, never fabricate ordinary progress.
end
local function stepGenerator()
    if not (CFG.AutoGenerator or CFG.AutoHeal) then return end
    autoStatus = "Waiting for repair / heal skill check"
    if focused and (type(keypress) ~= "function" or type(keyrelease) ~= "function") then stopGenerator(); autoStatus = "Keyboard API unavailable"; return end
    local check, line, goal, mode = generatorContext()
    if not check then stopGenerator(); return end
    local code = Core.keycode(LP:GetAttribute("kb_skillcheck") or "Space")
    if focused and not code then stopGenerator(); autoStatus = "Unsupported skill-check bind (use Space/A-Z/0-9)"; return end
    if not needle or needle.line ~= line or needle.check ~= check or needle.mode ~= mode then
        stopGenerator()
        local state = {line = line, check = check, mode = mode, nativeRotation = line.Rotation, conns = {}}
        needle = state
        local writing = false
        local function align()
            if writing or needle ~= state then return end
            local currentCheck, currentLine, _, currentMode = generatorContext()
            if currentCheck ~= check or currentLine ~= line or currentMode ~= mode then stopGenerator(); return end
            local center = Core.greatCenter(goal.Rotation)
            if not center then stopGenerator(); return end
            if line.Rotation ~= state.applied then state.nativeRotation = line.Rotation end
            state.applied = center
            if line.Rotation ~= center then
                writing = true; line.Rotation = center; writing = false
            end
        end
        table.insert(state.conns, line:GetPropertyChangedSignal("Rotation"):Connect(align))
        table.insert(state.conns, goal:GetPropertyChangedSignal("Rotation"):Connect(align))
        table.insert(state.conns, check:GetPropertyChangedSignal("Visible"):Connect(function()
            if not check.Visible and needle == state then
                Log.info("native " .. state.mode .. " check closed; outcome not certified")
                stopGenerator()
            end
        end))
        state.align = align
    end
    -- The native handler READS Line.Rotation when it receives the key; UI geometry
    -- itself is the decision seam, not an estimate from rendered pixels/time.
    local state = needle
    state.align()
    if needle ~= state then return end
    if not focused then
        if state.backgroundGoal == goal.Rotation then autoStatus = "Background check submitted; waiting for native resolution"; return end
        local handler = backgroundHandler(check, line, goal, mode)
        if not handler then
            autoStatus = "Background handler unavailable; no keyboard fallback"
            return
        end
        state.backgroundGoal = goal.Rotation -- One attempt, including errors; never spam a failed native call.
        local ok, err = pcall(handler, "success") -- Native handler evaluates the real white-zone geometry/IDs.
        autoStatus = ok and "Background native check; server result unverified" or "Background native check failed"
        Log.info("native " .. mode .. " background check " .. (ok and "submitted; server result unverified" or ("FAILED " .. tostring(err))))
        return
    end
    if state.pressedGoal == goal.Rotation or state.backgroundGoal == goal.Rotation then autoStatus = "White center held; waiting for native resolution"; return end
    if inputKey or os.clock() - lastInput < 0.12 then return end
    state.pressedGoal = goal.Rotation
    inputKey, releaseAt = code, os.clock() + 0.04
    keypress(code)
    lastInput = os.clock()
    autoStatus = "White center + native input; server result unverified"
    Log.info("native " .. mode .. " white-center input offset=109; result unverified")
end

local function start()
    -- Highlights must be below CoreGui, NOT a ScreenGui/gethui() (RobloxGui).
    local coreGui = game:GetService("CoreGui")
    if type(cloneref) == "function" then coreGui = cloneref(coreGui) end
    overlay = Instance.new("Folder"); overlay.Name = "VD_Overlays"; overlay.Parent = coreGui
    Shell = Kit.moduleShell({id = "violence-district", title = "Violence District", version = BUILD_VERSION,
        subtitle = "Survivor / Hunter", gameId = 6739698191, placeId = 93978595733734,
        tabs = {"Survivor", "Hunter", "Interactables", "Movement Test", "Settings"}, keep = {overlay},
        cfg = CFG, save = function() return saveOwner.save(true) end, live = live, conns = conns,
        onUnload = destroy, onSettings = function() Shell.show("Settings") end})
    local W = Shell.W
    local function toggle(page, key, label, desc)
        local ready
        if key == "AutoGenerator" or key == "AutoHeal" then
            ready = function()
                return type(keypress) == "function" and type(keyrelease) == "function",
                    "Needs keyboard API; held interaction also needs native M1 bind and mouse API; outcome unverified"
            end
        end
        W.toggle(page, {key = key, label = label, desc = desc, ready = ready, set = function(v) set(key, v) end})
    end
    local survivor = Shell.page("Survivor")
    W.section(survivor, "Survivor tools")
    toggle(survivor, "AutoGenerator", "Auto repair + great checks", "Approach an unambiguous generator prompt, or start normally. Owns native movement-stop mode through the bar, holds M1 and hits white-center checks. Starts without a manual click. Move/F8/OFF to stop; enabled state resumes.")
    toggle(survivor, "AutoHeal", "Auto heal + great checks", "Approach an unambiguous teammate heal prompt, or start normally. Owns native movement-stop mode through healing and uses white-center checks. Starts without a manual click. No teleport/self-heal grant; enabled state resumes.")
    toggle(survivor, "BackgroundChecks", "Skill checks while tabbed out", "Continue active repair/heal checks through the native handler, without typing into your other app. No background auto-start. Requires native handler discovery; minimized/suspended clients are not guaranteed.")
    W.statusRow(survivor, function() return interactionStatus .. " · " .. autoStatus end)
    W.section(survivor, "Twist of Fate — manual fire")
    toggle(survivor, "TofAim", "Twist of Fate aim assistance", "While natively aiming: correct manual shots toward a visible hunter's torso inside the cone below. Camera AND muzzle LOS required. No automatic firing, hitbox changes or guaranteed hits. Saved enabled state resumes.")
    W.slider(survivor, {key = "TofCone", label = "Aim correction cone", min = 1, max = 8, step = 1,
        fmt = function(v) return string.format("%.0f°", v) end,
        tradeoff = "Maximum correction angle; targets outside this cone remain manual.", set = function(v) set("TofCone", v) end})
    toggle(survivor, "TofCharge", "Twist of Fate charge guidance", "Shows observed charge up to the best 3-second tier. Conservative timing starts when aim is observed and resets on each native shot. Does not change tier, ammo, jam odds or fire for you.")
    toggle(survivor, "TofWalk", "Twist of Fate charge walk +20%", "Explicitly approved despite movement-check risk: unbuffed aimed walk 10 -> 12, not sprint. Composes once with existing boosts. May rubberband; OFF/F8 restores. No knocked/root/lock bypass. Saved enabled state resumes.")
    W.statusRow(survivor, function() return ToF.status end)
    W.note(survivor, "Standing injury already keeps native sprint speed. HP <=50 is knocked movement, not a slight injury slowdown. Full-speed knocked movement and server-check bypasses are not included.")
    toggle(survivor, "HunterEsp", "Hunter ESP", "Red outline, name, health and distance.")
    toggle(survivor, "SurvivorEsp", "Survivor ESP", "Mint teammates with downed / hooked / carried state.")
    toggle(survivor, "SpeedBoost", "Speed boost (both roles)", "FLAGGED: +2 reported to cause rubberbanding. Boots OFF each injection; manual enable only. Shared +1/+2 slider in Settings; no verified safe allowance or server-check bypass.")
    toggle(survivor, "FastVault", "Faster vault animation", "Native vaultspeed ×1.15. Normal run-up, sprint, cooldown and server checks remain; no forced fast-vault classification. Server acceptance unverified.")
    toggle(survivor, "SurvivorWalk", "Slight walk bonus (legacy)", "Native walkboost only. No sprint, crouch or hard-lock override. Server acceptance unverified.")
    local hunter = Shell.page("Hunter")
    W.section(hunter, "Hunter tools")
    toggle(hunter, "HunterTargets", "Survivor tracking", "Hunter-only survivor outlines with health and life state.")
    toggle(hunter, "HunterDowned", "Include downed survivors", "Show carry candidates (native survivor threshold: HP <= 50).")
    toggle(hunter, "SpeedBoost", "Speed boost (both roles)", "FLAGGED: shared +2 reported to rubberband. Boots OFF each injection; manual enable only. No native lock or server-check bypass.")
    toggle(hunter, "HunterWalk", "Slight hunter speed bonus (legacy)", "Native Speed attribute +1 or +2. No stun/vault/attack-lock bypass; server acceptance unverified.")
    W.note(hunter, "Hitbox extension and true no-cooldown are not verified. Native attacks go to server-owned handlers; no fake bypass controls are included.")
    W.note(hunter, "The game exposes three native perk slots for each role. Extra slots or stacked copies are not verified; local perk icons/attributes do not prove gameplay effects.")
    local objects = Shell.page("Interactables")
    W.section(objects, "World ESP — both roles")
    for _, category in ipairs(CATEGORIES) do
        toggle(objects, category.key, category.label .. " ESP", category.key == "Other" and "Captured Drawer / Bench tags; availability may vary." or nil)
    end
    W.note(objects, "Includes generator bodies, hooks/unhooks, pallets/slides, vaults, exits/escape points, items and event pumpkins. Streamed-out objects cannot be drawn.")
    W.statusRow(objects, function() return string.format("Visible markers: %d players · %d world objects", counts.players, counts.objects) end)
    local mt = Shell.page("Movement Test")
    W.section(mt, "Speed experiments — all boot OFF")
    W.slider(mt, {key = "MT_Mult", label = "Speed multiplier", min = 1, max = 3, step = 0.05,
        fmt = function(v) return string.format("x%.2f", v) end,
        tradeoff = "Shared by every method below. Native forensics log speed > WalkSpeed + 8.", set = function(v) set("MT_Mult", v) end})
    W.statusRow(mt, function() return MT.status end)
    W.section(mt, "Native attributes")
    toggle(mt, "MT_SpeedBoost", "1. speedboost attribute ×mult", "Native multiplier both controllers read (survivor walk+sprint, hunter Speed×speedboost).")
    toggle(mt, "MT_WalkBoost", "2. walkboost attribute ×mult", "Survivor walk only (10×walkboost); sprint unaffected.")
    toggle(mt, "MT_HunterSpeed", "3. Hunter Speed attribute ×mult", "Hunter base Speed.")
    toggle(mt, "MT_PullPace", "4. PullPace floor = 17×mult", "Survivor Heartbeat writer uses max(speed, PullPace) as a WalkSpeed floor.")
    W.section(mt, "Survivor controller table (getgc)")
    toggle(mt, "MT_Controller", "5. Controller base speeds ×mult", "Rewrites runSpeed/normalWalkSpeed/crouchSpeed on the live controller object.")
    toggle(mt, "MT_NoTurnSlow", "6. No turn slowdown", "Disables the turn/rotation penalty so currentTurnSlowFactor stays 1. Does not raise top speed.")
    toggle(mt, "MT_DesiredHook", "7. Wrap _getDesiredBaseSpeed ×mult", "Replaces the class method; native smoothing and locks still apply.")
    W.section(mt, "Humanoid WalkSpeed")
    toggle(mt, "MT_NewIndex", "8. __newindex hook ×mult", "Scales every game-script WalkSpeed write. Needs hookmetamethod/checkcaller. Hook stays installed (passthrough when OFF) until rejoin.")
    toggle(mt, "MT_Loop", "9. Direct write each PreSimulation", "Overwrites WalkSpeed after the native writers every frame.")
    W.section(mt, "Physics (bypasses WalkSpeed)")
    toggle(mt, "MT_CFrame", "10. CFrame step", "Adds extra distance along MoveDirection each frame.")
    toggle(mt, "MT_Velocity", "11. Set velocity", "Sets horizontal AssemblyLinearVelocity to target, keeps Y.")
    toggle(mt, "MT_LinearVel", "12. LinearVelocity constraint", "Owned plane-velocity constraint on the root while moving.")
    toggle(mt, "MT_Impulse", "13. Impulse top-up", "ApplyImpulse to make up the gap to target speed.")
    W.note(mt, "Test one at a time; some stack (e.g. 1+8). F8 turns all OFF and restores owned values. Rubberbanding means the server rejected it.")
    local settings = Shell.page("Settings")
    W.section(settings, "Movement — both roles")
    toggle(settings, "SpeedBoost", "Speed boost (survivor + hunter)", "FLAGGED: +2 reported to rubberband. Boots OFF each injection; manual enable only. +1 is not certified safe.")
    W.slider(settings, {key = "WalkBonus", label = "Speed bonus", min = 1, max = 2, step = 1,
        fmt = function(v) return "+" .. tostring(v) end,
        tradeoff = "Both roles; +studs/s at base run speed.", set = function(v) set("WalkBonus", v) end})
    W.section(settings, "ESP appearance")
    for _, row in ipairs({{"Chams", "Soft-fill chams"}, {"Outlines", "Object / player outlines"}, {"ThroughWalls", "Through-wall ESP"}, {"Names", "Names / object labels"}, {"Health", "Player health"}, {"Distance", "Distance"}}) do
        toggle(settings, row[1], row[2])
    end
    for _, row in ipairs({{"Range", "ESP range", 50, 4000, 50}, {"Fill", "Fill transparency", 0.5, 1, 0.05}, {"TextSize", "Label size", 11, 20, 1}}) do
        local key = row[1]
        W.slider(settings, {key = key, label = row[2], min = row[3], max = row[4], step = row[5], set = function(v) set(key, v) end})
    end
    W.note(settings, "F8: panic OFF. End: unload. Saved features including repair/heal and ToF resume; explicit OFF persists. Exception: the flagged shared SpeedBoost boots OFF. Charge walk was explicitly approved despite risk. No anti-check bypass or safe-speed guarantee.")
    table.insert(conns, UIS.InputBegan:Connect(function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then panic() elseif input.KeyCode == Enum.KeyCode.End then destroy() end
    end))
    table.insert(conns, UIS.WindowFocusReleased:Connect(function()
        focused = false
        pcall(stopGenerator) -- Release outstanding keys; no future OS keys while unfocused.
        if CFG.BackgroundChecks and held and held.active and held.mode then
            -- Release the owned mouse while movement-stop is still owned, so
            -- native M1-up does not cancel the already-running action.
            pcall(mouse1release)
            interactionNote(held.label .. " continuing in background")
        elseif CFG.BackgroundChecks then
            pcall(mouse1release)
            pcall(releaseHold, "background hold unavailable")
        else
            -- Preserve the existing focus-cancel path when background mode is OFF.
            focused = true; pcall(releaseHold, "focus lost"); focused = false
        end
    end))
    table.insert(conns, UIS.WindowFocused:Connect(function() focused = true end))
    table.insert(conns, LP:GetAttributeChangedSignal("TofAimZoom"):Connect(function()
        ToF.char, ToF.since = nil, nil
        if LP:GetAttribute("TofAimZoom") ~= true then
            ToF.release()
            if LP.Character then Core.restore(owned, LP.Character, "walkboost") end
        end
    end))
    local elapsed = 0
    -- Skill UI discovery uses frames; needle alignment also follows native property
    -- changes, so tween progress/input delay cannot simply skip the white zone.
    -- Native aim/charge observation and movement sync are 10 Hz. Aim correction
    -- runs only on a real native shot; no per-frame targeting scan or OS input.
    -- Roster/adornments stay 5 Hz.
    local movementElapsed = 0
    local preSim = RunService.PreSimulation
    if preSim then table.insert(conns, preSim:Connect(function(dt)
        if M.closed then return end
        local ok, err = pcall(MT.physics, dt)
        if not ok then Log.info("movetest physics error: " .. tostring(err)) end
    end)) end
    table.insert(conns, RunService.Heartbeat:Connect(function(dt)
        if M.closed then return end
        local ok, err = pcall(function()
            if inputKey and os.clock() >= releaseAt then releaseInput() end
            stepHold()
            stepGenerator()
            elapsed, movementElapsed = elapsed + dt, movementElapsed + dt
            if movementElapsed >= 0.1 then movementElapsed = 0; ToF.step(); syncWalk(); MT.sync() end
            if elapsed >= 0.2 then elapsed = 0; observeOutcomes(); scanEsp() end
        end)
        if not ok then Log.info("runtime stopped: " .. tostring(err)); destroy() end
    end))
    observeOutcomes(); ToF.step(); syncWalk(); scanEsp()
    Shell.ready(); M.ready = true
    local resumed = {}
    for key, value in pairs(CFG) do if type(value) == "boolean" and value then table.insert(resumed, key) end end
    table.sort(resumed)
    Log.info("boot " .. BUILD_VERSION .. " resumed=" .. table.concat(resumed, ",") .. "; AutoGenerator=" .. tostring(CFG.AutoGenerator) .. "; AutoHeal=" .. tostring(CFG.AutoHeal) .. "; SpeedBoost=OFF (reported rubberband); ToF charge walk may rubberband")
end
local ok, err = xpcall(start, debug.traceback)
if not ok then Log.info("startup failed: " .. tostring(err)); destroy() end
return M
