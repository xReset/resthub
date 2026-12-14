-- Blade Ball Hub v2026-12-06.1 (2026-12-06)
-- Changelog: .1 Auto block: ping/speed-timed native Block input; spams every frame inside range for clashes.
-- Rung 2: reads ball attributes, presses the game's own Block bind (F) through
-- VirtualInputManager, so the native cooldown, animation and BlockPressInput report run.
-- Auto block boots OFF each session (native input sends a server request).
-- Proof: dump 16281300371/2026-12-06T22-13-42Z:
-- 0920:43-50 workspace.Balls realBall + "target" = player name; 0699:376 AssemblyLinearVelocity;
-- 1268:806-825 Block bind -> u142 -> u103 parry + BlockPressInput; 1268:337-560 native lock;
-- 0843:55-65 default PC Block bind F / MouseButton1.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-12-06.1"
local G, GKEY = getgenv(), "__BLADE_BALL_HUB"
local HOST = G.__R3ST_HOST
if game.GameId ~= 4777817887 then return end
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local Http = game:GetService("HttpService")
local LP = Players.LocalPlayer
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("blade_ball_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end
local DEFAULTS = {AutoBlock = false, LeadMs = 90, BaseRange = 12, RetryMs = 0}
local CFG = table.clone(DEFAULTS)
local FILE = "blade_ball_hub_config.json"
local LIMITS = {LeadMs = {0, 300}, BaseRange = {4, 40}, RetryMs = {0, 1000}}
local okConfig, data = pcall(function() return Http:JSONDecode(readfile(FILE)) end)
if okConfig and type(data) == "table" then
    for key, default in pairs(DEFAULTS) do
        local v = data[key]
        if type(v) == "number" and LIMITS[key] and v == v then CFG[key] = math.clamp(v, LIMITS[key][1], LIMITS[key][2])
        elseif type(v) == type(default) then CFG[key] = v end
    end
end
CFG.AutoBlock = false
local M = {build = BUILD_VERSION, cfg = CFG, ready = false, closed = false, blocks = 0}
local conns, live = {}, {}
local Shell
local status = "Auto block OFF"
local lastFire, lastBall, lastPos, lastTime = 0, nil, nil, 0
local function saveConfig()
    local ok, err = pcall(function() writefile(FILE, Http:JSONEncode(CFG)) end)
    if not ok then Log.err("config save failed"); return false, tostring(err) end
    return true
end
local function connect(signal, fn) local c = signal:Connect(fn); table.insert(conns, c); return c end
local function myBall()
    local balls = workspace:FindFirstChild("Balls")
    if not balls then return nil end
    for _, b in ipairs(balls:GetChildren()) do
        if b:IsA("BasePart") and b:GetAttribute("realBall") == true and b:GetAttribute("target") == LP.Name then return b end
    end
    return nil
end
local function pressBlock()
    VIM:SendKeyEvent(true, Enum.KeyCode.F, false, game)
    VIM:SendKeyEvent(false, Enum.KeyCode.F, false, game)
end
local function tick()
    if not CFG.AutoBlock then status = "Auto block OFF"; return end
    local char = LP.Character
    local alive = workspace:FindFirstChild("Alive")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root or not alive or char.Parent ~= alive then status = "Waiting: not in a round"; lastBall = nil; return end
    local ball = myBall()
    if not ball then status = "Armed: ball not targeting you"; lastBall = nil; lastFire = 0; return end
    local now = os.clock()
    local pos = ball.Position
    local vel = ball.AssemblyLinearVelocity
    if vel.Magnitude < 1 and lastBall == ball and lastPos and now > lastTime then
        vel = (pos - lastPos) / (now - lastTime) -- CFrame-driven ball: finite difference
    end
    lastBall, lastPos, lastTime = ball, pos, now
    local offset = root.Position - pos
    local dist = offset.Magnitude
    local speed = vel.Magnitude
    local closing = dist > 0 and vel:Dot(offset / dist) or speed
    closing = math.max(closing, speed * 0.5)
    local ping = LP:GetNetworkPing()
    local window = ping + CFG.LeadMs / 1000
    local reach = CFG.BaseRange + closing * window
    status = string.format("Targeted | %.0f studs | %.0f sp | trigger %.0f", dist, speed, reach)
    if dist <= reach and now - lastFire >= CFG.RetryMs / 1000 then
        lastFire = now
        pressBlock()
        M.blocks += 1
    end
end
local function panic() CFG.AutoBlock = false; saveConfig() end
function M.destroy()
    if M.closed then return end
    M.closed = true; M.ready = false
    if Shell then Shell.W.flush() end
    for _, c in ipairs(conns) do c:Disconnect() end
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end
local function boot()
    Shell = Kit.moduleShell({id = "blade-ball", title = "Blade Ball", version = BUILD_VERSION,
        subtitle = "Auto block", gameId = 4777817887, placeId = 16281300371,
        tabs = {"Combat", "Settings"}, cfg = CFG, save = saveConfig,
        live = live, conns = conns, onUnload = M.destroy, onSettings = function() Shell.show("Settings") end})
    local W = Shell.W
    local page = Shell.page("Combat")
    W.section(page, "Auto block")
    W.toggle(page, {label = "Auto block", key = "AutoBlock",
        desc = "Presses the game's Block (F) when the ball targeting you will arrive within ping + lead.",
        set = function(v) CFG.AutoBlock = v; lastFire = 0 end})
    W.statusRow(page, function() return M.lastError or (status .. " | blocks " .. M.blocks) end)
    W.note(page, "Presses every frame while the ball is in range, so fast clashes get the first press the native cooldown allows. Keep your Block bind on F.")
    local settings = Shell.page("Settings")
    W.section(settings, "Timing")
    for _, spec in ipairs({{"LeadMs", "Lead (ms)", 0, 300, 5}, {"BaseRange", "Base range (studs)", 4, 40, 1},
        {"RetryMs", "Press gap (ms, 0 = every frame)", 0, 1000, 10}}) do
        local key = spec[1]
        W.slider(settings, {label = spec[2], key = key, min = spec[3], max = spec[4], step = spec[5],
            get = function() return CFG[key] end, set = function(v) CFG[key] = v end})
    end
    W.note(settings, "Blocking early: lower Lead. Blocking late on fast balls: raise Lead. F8 disables, End unloads.")
    W.button(settings, "Panic OFF", "Disable auto block.", panic)
    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then panic() elseif input.KeyCode == Enum.KeyCode.End then M.destroy() end
    end)
    connect(RunService.PreRender, function()
        if M.closed then return end
        local ok, err = pcall(tick)
        if not ok then M.lastError = "Update failed; see local file log"; Log.err(tostring(err)); panic() end
    end)
    G[GKEY] = M; M.ready = true
    Shell.ready()
    Log.info("boot " .. BUILD_VERSION .. " autoblock=OFF (native input)")
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed: " .. tostring(err)); M.destroy(); return end
return M
