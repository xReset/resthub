-- Playground Basketball v2026-11-02.2 -- universe-routed Hub adapters
-- Changelog: 2026-11-02.2 adds Aero local controls; legacy remote backend stays isolated.
-- Existing timing backend preserved; perfect-green success is NOT verified.
-- Rung 3: local stamina/dribble window. Rung 6: native release/reach attempts.
-- Server sees these attempts and resulting movement; no speed/CFrame/hitbox writes.
-- Auto green/steal boot OFF: per-session remote-action exception. Other settings resume.
-- Re-inject safe: self-teardown on load; K = unload; Delete = panic.
-- Historical v4.7 evidence: Tutorial 0088:58-78,115-120,266-269; 0091:393-395.
-- Legacy capture completeness uncertain. Aero uses separately inspected live client readers.
-- Aero: Components.Character.GetAttribute / Controllers.Attributes register model attributes;
-- NumberUtil.GetMeterOffset uses a 100-point stamina scale; Input.Keyboard reads
-- Controllers.Player.ProfileData.SavedSettings.Gameplay.Keyboard.DribbleDelay.
-- Changelog: 2026-11-02.1 embeds existing controls in Hub with saved local settings.
-- Previous standalone backend notes:
-- Changelog: v4.2.0 drops pixel-rect meter reading (billboard rescales with
-- camera; green rect spanned whole bar -> instant early release). Interim
-- anchor = GreenWindow timer with ping lead; first 3 shots per load write
-- 30 Hz "meterdump" UDim2/gradient snapshots of ShotMeterUI to the log so the
-- true fill/green geometry can be derived for the next build.
-- v4.1.0 never swallows native keyup, preventing stale meter state
-- from blocking later shots.
-- v4.0.0 anchored auto green to the live server-replicated meter
-- (ShotMeterUI.Meter.Bar vs Meter.GreenWindow) instead of packet-anchored
-- timers for both E shots and Space dunks.
-- Dunk release = {Action="Jump", Jump=false} (Park scripts/0513.lua:314-318);
-- shot release = {Type="Shoot", Shoot=false} (Park scripts/0513.lua:246-249).
-- Current backend: Action-anchored GreenWindow timer with ping lead, not a pixel reader.
-- Native physical releases always pass through; the assist never swallows keyup.
-- Evidence: Park trees/Workspace.txt:13624 (ShotMeterUI>Meter>Bar/GreenWindow);
-- meter is server-tweened - zero client scripts reference ShotMeterUI.
-- No print/warn, movement writes, CFrame writes, or fabricated hitbox writes.

local BUILD_VERSION = "2026-11-02.2"
local AERO = game.GameId == 7529591378
local EXPECTED_GAME = AERO and 7529591378 or 6260656796
local EXPECTED_PLACE = AERO and 119587547774646 or 119734765127607
-- Universe identity includes lobbies, practice, courts and private servers.
if game.GameId ~= EXPECTED_GAME then return end
local MODULE_ID = AERO and "basketball-aero" or "playground-basketball"
local MODULE_TITLE = AERO and "Basketball (Aero)" or "Playground Basketball"
local GKEY = "__PLAYGROUND_BASKETBALL"
local G = getgenv()
local Log = loadfile("log.lua")()("playground_basketball", { print = false })
local HOST = G.__R3ST_HOST
if not (HOST and HOST.ui and HOST.host and HOST.host.Parent) then
	Log.info("Hub host unavailable; open through hub.lua")
	return
end
local Kit = HOST.ui
local Shell, configOwner
local CONFIG_FILE = AERO and "basketball_aero_config.json" or "playground_basketball_config.json"

if type(G[GKEY]) == "table" and type(G[GKEY].destroy) == "function" then
	pcall(G[GKEY].destroy)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer
local cfg = { autoGreen = false, staminaLock = false, noDribbleCooldown = false,
	autoSteal = false, stealRange = 7 }

local S = {
	alive = true,
	autoGreen = false,
	staminaLock = false,
	noDribbleCooldown = false,
	autoSteal = false,
	stealRange = 7,
	watching = false,
	watchMode = nil, -- "shoot" | "dunk"
	watchStarted = 0,
	released = false,
	suppressedPhysical = false,
	barPrev = nil,
	barPrevTime = 0,
	debugShots = 3,
	lastDebugDump = 0,
	connections = {},
	character = nil,
	lastServerStamina = nil,
	staminaWrite = false,
	lastResult = "none",
	lastReach = 0,
	lastStealScan = 0,
	originalDribbleWindow = nil,
	status = "idle",
	gui = nil,
}

local function log(message)
	Log.info(message)
end

local function loadConfig()
	local ok, raw = pcall(readfile, CONFIG_FILE)
	if not ok then return end
	local decoded, saved = pcall(HttpService.JSONDecode, HttpService, raw)
	if not decoded or type(saved) ~= "table" then return end
	for _, key in ipairs({ "staminaLock", "noDribbleCooldown" }) do
		if type(saved[key]) == "boolean" then cfg[key] = saved[key] end
	end
	if type(saved.stealRange) == "number" and saved.stealRange == saved.stealRange
		and math.abs(saved.stealRange) < math.huge then
		cfg.stealRange = math.clamp(saved.stealRange, 3, 12)
	end
	-- Remote actions are per-session, even when their last saved choice was ON.
	cfg.autoGreen, cfg.autoSteal = false, false
end

local function saveNow()
	local ok, raw = pcall(HttpService.JSONEncode, HttpService, cfg)
	if not ok then Log.err("config encode", raw); return false, raw end
	local written, err = pcall(writefile, CONFIG_FILE, raw)
	if not written then Log.err("config write", err); return false, err end
	return true
end

local function connect(signal, callback)
	local connection = signal:Connect(callback)
	table.insert(S.connections, connection)
	return connection
end

local function getActionRemote()
	if AERO then return nil end -- Different InputService protocol; never send legacy packets.
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local server = remotes and remotes:FindFirstChild("Server")
	return server and server:FindFirstChild("Action")
end

local DRIBBLE_KEY = AERO and "DribbleDelay" or "DribbleWindow"
local function gameplaySettings()
	if AERO then return S.aeroKeyboard end
	local data = rawget(G, "PlayerData") or rawget(_G, "PlayerData")
	return data and data.Settings and data.Settings.Gameplay
end

local function rawField(value, key)
	if type(value) == "table" then return rawget(value, key) end
	return nil
end

-- Read existing tables without invoking game methods or requiring game modules.
-- Resolve outside readiness getters and frame callbacks; ambiguous profiles fail closed.
local function resolveAeroSettings()
	if type(getgc) ~= "function" then return end
	while S.alive and not S.aeroKeyboard do
		local ok, objects = pcall(getgc, true)
		if not ok or type(objects) ~= "table" then return end
		local candidate, ambiguous, count = nil, false, 0
		for _, object in next, objects do
			if not S.alive then return end
			local profile = rawField(object, "ProfileData")
			local saved = rawField(profile, "SavedSettings")
			local gameplay = rawField(saved, "Gameplay")
			local keyboard = rawField(gameplay, "Keyboard")
			local delay = rawField(keyboard, "DribbleDelay")
			if type(delay) == "number" and delay == delay and delay >= 0 and delay < math.huge then
				if candidate and candidate ~= keyboard then ambiguous = true end
				candidate = keyboard
			end
			count += 1
			if count % 1000 == 0 then task.wait() end
		end
		if not S.alive then return end
		if candidate and not ambiguous then S.aeroKeyboard = candidate; return end
		task.wait(3)
	end
end

local function releaseDribbleWindow()
	if S.dribbleSettings and S.dribbleSettings[DRIBBLE_KEY] == 0 then
		S.dribbleSettings[DRIBBLE_KEY] = S.originalDribbleWindow
	end
	S.dribbleSettings, S.originalDribbleWindow = nil, nil
end

local function applyDribbleWindow()
	local settings = gameplaySettings()
	if settings ~= S.dribbleSettings then releaseDribbleWindow() end
	if not settings or not S.noDribbleCooldown then
		releaseDribbleWindow()
		return
	end
	if S.dribbleSettings == settings then return end
	if type(settings[DRIBBLE_KEY]) ~= "number" then return end
	S.dribbleSettings, S.originalDribbleWindow = settings, settings[DRIBBLE_KEY]
	settings[DRIBBLE_KEY] = 0
end

local function tryAutoSteal()
	local now = os.clock()
	if AERO or not S.autoSteal or now - S.lastStealScan < 0.1 or now - S.lastReach < 0.35 then return end
	S.lastStealScan = now
	local character = S.character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or character:FindFirstChild("Ball") then return end
	local court = character:GetAttribute("InGame")
	if type(court) ~= "string" or court == "" then return end
	local data = character:FindFirstChild("Data")
	local hoopValue = data and data:FindFirstChild("Hoop")
	local ownHoop = hoopValue and hoopValue.Value
	local nearest = math.huge
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LocalPlayer then
			local target = player.Character
			local targetRoot = target and target:FindFirstChild("HumanoidRootPart")
			local targetData = target and target:FindFirstChild("Data")
			local targetHoopValue = targetData and targetData:FindFirstChild("Hoop")
			local opponent = ownHoop and targetHoopValue and targetHoopValue.Value ~= ownHoop
			if opponent and targetRoot and target:FindFirstChild("Ball") and target:GetAttribute("InGame") == court then
				nearest = math.min(nearest, (targetRoot.Position - root.Position).Magnitude)
			end
		end
	end
	if nearest > S.stealRange then return end
	local remote = getActionRemote()
	if not remote then return end
	S.lastReach = now
	remote:FireServer({ Action = "Reach", Reach = true })
	S.status = string.format("auto reach %.1f studs", nearest)
end

local function resetWatch(status)
	S.watching = false
	S.watchMode = nil
	S.released = false
	S.suppressedPhysical = false
	S.barPrev = nil
	S.status = status or "idle"
end

local function recordFeedback(character)
	local raw = character:GetAttribute("ShotFeedback")
	if type(raw) ~= "string" or raw == "" then return end
	local ok, data = pcall(HttpService.JSONDecode, HttpService, raw)
	if not ok or type(data) ~= "table" or data.Timing == "DEFAULT" then return end
	local green = character:GetAttribute("Green") == true
	S.lastResult = string.format("%s | %s", green and "PERFECT" or tostring(data.Timing),
		tostring(data.Contest or "?"))
	log(string.format("result green=%s timing=%s percentage=%s", tostring(green),
		tostring(data.Timing), tostring(data.ShotPercentage)))
end

local function findMeter(character)
	local meterGui = character and character:FindFirstChild("ShotMeterUI")
	if not meterGui or not meterGui:IsA("BillboardGui") or not meterGui.Enabled then return nil end
	-- Park dump names: Meter > Bar / GreenWindow. Older dump: NewMeter/NewGreen.
	local meterRoot = meterGui:FindFirstChild("Meter") or meterGui:FindFirstChild("NewMeter")
	if not meterRoot then return nil end
	local bar = meterRoot:FindFirstChild("Bar") or meterRoot:FindFirstChild("NewMeter")
		or meterRoot:FindFirstChild("Test")
	local greenWin = meterRoot:FindFirstChild("GreenWindow")
	if not greenWin then
		local greenRoot = meterGui:FindFirstChild("NewGreen")
		greenWin = greenRoot and greenRoot:FindFirstChild("GreenWindow")
	end
	if bar and bar:IsA("GuiObject") and greenWin and greenWin:IsA("GuiObject") then
		return bar, greenWin
	end
	return nil
end

local function sendRelease(reason)
	if S.released then return end
	local remote = getActionRemote()
	if not remote then
		resetWatch("Action remote missing")
		return
	end
	S.released = true
	S.status = "auto released (" .. reason .. ")"
	if S.watchMode == "dunk" then
		remote:FireServer({ Action = "Jump", Jump = false })
	else
		remote:FireServer({ Type = "Shoot", Shoot = false })
	end
	log(string.format("auto release mode=%s reason=%s elapsed=%.4f",
		tostring(S.watchMode), reason, os.clock() - S.watchStarted))
end

-- Meter debug: for the first shots after load, snapshot every GuiObject in
-- ShotMeterUI at ~30 Hz so the true fill/green geometry is in the log.
-- Pixel AbsoluteSize/AbsolutePosition proved useless: the billboard rescales
-- with camera distance, and the pixel "GreenWindow" rect spans the whole bar
-- (log 2026-08-21: tip always exactly 2x target, release at 20 ms).
local function udim2s(u)
	return string.format("(%.3f,%d),(%.3f,%d)", u.X.Scale, u.X.Offset, u.Y.Scale, u.Y.Offset)
end

local function dumpMeter(character)
	local now = os.clock()
	if S.debugShots <= 0 or now - S.lastDebugDump < 0.033 then return end
	S.lastDebugDump = now
	local meterGui = character and character:FindFirstChild("ShotMeterUI")
	if not meterGui then return end
	local parts = {}
	for _, obj in ipairs(meterGui:GetDescendants()) do
		if obj:IsA("GuiObject") then
			parts[#parts + 1] = string.format("%s vis=%s sz=%s pos=%s an=(%.2f,%.2f)",
				obj:GetFullName():gsub(".*ShotMeterUI%.", ""), tostring(obj.Visible),
				udim2s(obj.Size), udim2s(obj.Position), obj.AnchorPoint.X, obj.AnchorPoint.Y)
		elseif obj:IsA("UIGradient") then
			parts[#parts + 1] = string.format("%s offset=(%.3f,%.3f) rot=%.0f",
				obj:GetFullName():gsub(".*ShotMeterUI%.", ""), obj.Offset.X, obj.Offset.Y, obj.Rotation)
		end
	end
	log(string.format("meterdump t=%.3f | %s", now - S.watchStarted, table.concat(parts, " | ")))
end

-- Interim release anchor: GreenWindow timer from Action attribute change (the
-- ~50%-green anchor) while meterdump evidence collects for the real geometry.
local function trackMeter()
	if not S.watching then return end
	local elapsed = os.clock() - S.watchStarted
	local character = S.character
	if elapsed > 4 then
		resetWatch("watch timeout")
		log("watch timeout")
		return
	end
	local action = character and character:GetAttribute("Action")
	if action ~= "Shooting" and action ~= "Dunking" then
		if elapsed > 0.5 then
			if S.debugShots > 0 then S.debugShots = S.debugShots - 1 end
			resetWatch("action ended: " .. tostring(action))
		end
		return
	end
	dumpMeter(character)
	if S.released then return end
	local duration = character:GetAttribute("GreenWindow")
	if type(duration) ~= "number" or duration <= 0 or duration > 3 then
		S.status = "GreenWindow missing"
		return
	end
	local ping = 0
	pcall(function() ping = LocalPlayer:GetNetworkPing() end)
	S.status = string.format("timer release in %.2fs", duration - elapsed)
	if elapsed >= duration - 0.015 - ping / 2 then
		sendRelease(string.format("timer target=%.4f ping=%.0fms", duration, ping * 1000))
	end
end

local function releaseStamina()
	local character = S.character
	if character and S.staminaLock and character:GetAttribute("Stamina") == 100 then
		S.staminaWrite = true
		character:SetAttribute("Stamina", S.lastServerStamina)
		S.staminaWrite = false
	end
end

local function applyStamina()
	if not S.character or not S.staminaLock or type(S.character:GetAttribute("Stamina")) ~= "number" then return end
	S.staminaWrite = true
	S.character:SetAttribute("Stamina", 100)
	S.staminaWrite = false
end

local function bindCharacter(character)
	releaseStamina()
	for _, connection in ipairs(S.charConnections or {}) do connection:Disconnect() end
	S.charConnections = {}
	local function charConnect(signal, callback)
		local connection = signal:Connect(function(...)
			if S.alive and S.character == character then callback(...) end
		end)
		table.insert(S.charConnections, connection)
	end
	S.character = character
	if not character then S.lastServerStamina = nil; resetWatch("waiting for character"); return end
	S.lastServerStamina = character:GetAttribute("Stamina")
	resetWatch("idle")
	charConnect(character:GetAttributeChangedSignal("Stamina"), function()
		if not S.alive or S.staminaWrite then return end
		S.lastServerStamina = character:GetAttribute("Stamina")
		applyStamina()
	end)
	charConnect(character:GetAttributeChangedSignal("ShotFeedback"), function()
		recordFeedback(character)
	end)
	-- Server sets Action="Shooting" (E shot) or "Dunking" (Space dunk) when the
	-- meter starts - the only anchor synced to the meter for both inputs.
	charConnect(character:GetAttributeChangedSignal("Action"), function()
		if AERO or not S.alive or not S.autoGreen then return end
		local action = character:GetAttribute("Action")
		if action == "Shooting" or action == "Dunking" then
			S.watching = true
			S.watchMode = action == "Dunking" and "dunk" or "shoot"
			S.released = false
			S.suppressedPhysical = false
			S.barPrev = nil
			S.watchStarted = os.clock()
			S.barPrevTime = S.watchStarted
			S.status = "watching " .. action
			log(string.format("watch start mode=%s GreenWindow=%s", S.watchMode,
				tostring(character:GetAttribute("GreenWindow"))))
		elseif S.watching and S.released then
			resetWatch("idle")
		end
	end)
	applyStamina()
end

local function setControl(key, value)
	if not S.alive then return end
	if key == "staminaLock" and not value then releaseStamina() end
	cfg[key], S[key] = value, value
	if key == "staminaLock" then applyStamina()
	elseif key == "noDribbleCooldown" then applyDribbleWindow()
	elseif key == "autoGreen" and not value then resetWatch("idle") end
	if configOwner then configOwner.save() end
	log(key .. "=" .. tostring(value))
end

local function panic()
	for _, key in ipairs({ "autoGreen", "staminaLock", "noDribbleCooldown", "autoSteal" }) do
		setControl(key, false)
	end
end

local function makeGui(destroy)
	assert(Kit.SHELL_CONTRACT == "1", "R3ST shell contract mismatch")
	Shell = Kit.moduleShell({ id = MODULE_ID, title = MODULE_TITLE,
		version = BUILD_VERSION, subtitle = AERO and "Local stamina and keyboard input delay" or "Experimental shot timing and local controls",
		gameId = EXPECTED_GAME, placeId = EXPECTED_PLACE, tabs = { "Main", "Settings" },
		cfg = cfg, save = function() return configOwner.save(true) end,
		live = {}, conns = S.connections,
		onUnload = destroy, onSettings = function() Shell.show("Settings") end })
	local W = Shell.W
	local page = Shell.page("Main")
	W.section(page, AERO and "Adapter status" or "Shot timing")
	W.statusRow(page, function() return "Status: " .. S.status end)
	if not AERO then
	W.note(page, "Existing timer assist is experimental, not guaranteed green. Native release stays available. Shot feedback below is the result, not the timer status.")
	W.statusRow(page, function() return "Result: " .. S.lastResult end)
	W.toggle(page, { label = "Auto green assist (experimental)", key = "autoGreen",
		get = function() return S.autoGreen end, set = function(v) setControl("autoGreen", v) end,
		ready = function() return S.character ~= nil and getActionRemote() ~= nil, "Waiting for character / Action remote" end })
	end
	if AERO then W.note(page, "Aero adapter: local stamina and keyboard input delay only. Shot timing and steal automation are not supported here; native inputs remain untouched.") end
	W.section(page, "Local movement and dribble")
	W.toggle(page, { label = "Full stamina (local)", key = "staminaLock",
		get = function() return S.staminaLock end, set = function(v) setControl("staminaLock", v) end,
		ready = function() return S.character ~= nil and type(S.character:GetAttribute("Stamina")) == "number", "Waiting for character stamina" end })
	W.toggle(page, { label = "No local dribble input delay", key = "noDribbleCooldown",
		get = function() return S.noDribbleCooldown end, set = function(v) setControl("noDribbleCooldown", v) end,
		ready = function()
			local settings = gameplaySettings()
			return settings ~= nil and type(settings[DRIBBLE_KEY]) == "number", "Waiting for gameplay settings"
		end })
	W.note(page, "Stamina removes one local fatigue penalty. Dribble changes input batching only, not server cooldowns. Neither guarantees server acceptance.")
	if not AERO then
	W.section(page, "Reach attempts")
	W.toggle(page, { label = "Auto steal attempts", key = "autoSteal",
		get = function() return S.autoSteal end, set = function(v) setControl("autoSteal", v) end,
		ready = function() return S.character ~= nil and getActionRemote() ~= nil, "Waiting for character / Action remote" end })
	W.slider(page, { label = "Steal attempt range", key = "stealRange", min = 3, max = 12, step = 0.5,
		get = function() return S.stealRange end, set = function(v) setControl("stealRange", v) end,
		fmt = function(v) return string.format("%.1f studs", v) end })
	W.note(page, "Range selects when to attempt a reach; it does not enlarge a hitbox. Auto green and auto steal must be enabled each session because they send remote actions.")
	end
	local settings = Shell.page("Settings")
	W.section(settings, "Evidence limits")
	W.note(settings, AERO and "Universe 7529591378: model attributes feed the client character cache; keyboard input reads DribbleDelay. These local controls do not prove server stamina authority. No legacy shot/reach packets are sent." or "Legacy tutorial/Park captures do not prove current match behavior. No arbitrary speed, hitbox resize or general cooldown bypass is included.")
	W.button(settings, "Panic restore", "Delete disables all features. K unloads; RightShift belongs to Hub.", panic)
	Shell.ready()
	local lastLocalTick = 0
	connect(RunService.RenderStepped, function()
		if not S.alive then return end
		-- Release timing retains its existing frame cadence; local binding scans run at 10 Hz.
		local ok, err = xpcall(function()
			if os.clock() - lastLocalTick >= 0.1 then
				lastLocalTick = os.clock()
				if AERO then
					local folder = workspace:FindFirstChild("Characters")
					local character = folder and folder:FindFirstChild(LocalPlayer.Name)
					if character ~= S.character then bindCharacter(character) end
				end
				applyDribbleWindow()
				tryAutoSteal()
			end
			trackMeter()
		end, debug.traceback)
		if not ok then Log.err("controller", err); destroy() end
	end)
end

local function destroy()
	if not S.alive then return end
	-- Flush the user's choices before runtime disarming; never save unload defaults.
	if configOwner then configOwner.flush(); configOwner.close() end
	S.alive = false
	resetWatch("unloaded")
	pcall(releaseStamina)
	pcall(releaseDribbleWindow)
	for _, connection in ipairs(S.charConnections or {}) do
		pcall(function() connection:Disconnect() end)
	end
	for _, connection in ipairs(S.connections) do
		pcall(function() connection:Disconnect() end)
	end
	if Shell then pcall(Shell.destroy) end
	if G[GKEY] == S then G[GKEY] = nil end
	log("unloaded " .. BUILD_VERSION)
end

S.destroy = destroy
S.panic = panic
S.build = BUILD_VERSION
S.embedded = true
local function main()
	Log.session(BUILD_VERSION)
	loadConfig()
	for key, value in next, cfg do S[key] = value end
	configOwner = Kit.configWriter({ write = saveNow, delay = 0.5 })
	G[GKEY] = S
	if AERO then
		local folder = workspace:FindFirstChild("Characters")
		local character = folder and folder:FindFirstChild(LocalPlayer.Name)
		if character then bindCharacter(character) end
		task.spawn(resolveAeroSettings)
	else
		if LocalPlayer.Character then bindCharacter(LocalPlayer.Character) end
		connect(LocalPlayer.CharacterAdded, bindCharacter)
		connect(LocalPlayer.CharacterRemoving, function(character)
			if S.character ~= character then return end
			releaseStamina()
			S.character = nil
			resetWatch("waiting for character")
		end)
	end
	connect(UserInputService.InputBegan, function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.K then destroy()
		elseif input.KeyCode == Enum.KeyCode.Delete then panic() end
	end)
	makeGui(destroy)
	applyDribbleWindow()
	log(string.format("boot %s embedded=true stamina=%s dribble=%s autoGreen=false autoSteal=false",
		BUILD_VERSION, tostring(S.staminaLock), tostring(S.noDribbleCooldown)))
end
local ok, err = xpcall(main, debug.traceback)
if not ok then Log.err("main", err); pcall(destroy) end
