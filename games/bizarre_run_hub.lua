-- A Bizarre Run Hub v2026-11-09.1 (2026-11-09)
-- Changelog: 2026-11-08.24 See through Dimension Warp: hidden characters moved back to workspace.Rigs locally.
-- Changelog: 2026-11-08.23 Removed Fast M1 (forced off; original combo timings restored).
-- Changelog: 2026-11-08.22 Player ESP tracks players hidden by Dimension Warp.
-- Changelog: 2026-11-08.21 Melee aim hooks Knit AttackService.Attack directly (fixes layout mismatch).
-- Changelog: 2026-11-08.20 Auto block reacts only to Attack/Abilities anim ids from style catalogs.
-- Changelog: 2026-11-08.19 PvP proof telemetry: 30s summary of swings, hits, shots, damage, blocks.
-- Changelog: 2026-11-08.18 Melee aim: Attack:Fire camera CFrame aimed at nearest enemy.
-- Changelog: 2026-11-08.17 Auto block v2 (hold through attack, no aim cancel, hit telemetry); sticky silent aim.
-- Changelog: 2026-11-08.16 FOV circle also shows when only silent aim is on.
-- Changelog: 2026-11-08.15 Remove orphaned WallRunningLoop sound when not wall running.
-- Changelog: 2026-11-08.14 Watchdog clears stuck WallRunning (blocked attack/dash).
-- Changelog: 2026-11-08.13 Fix noClimbCd looping wall run (stuck WallRunning blocked attacks).
-- Changelog: 2026-11-08.12 PvP: no recoil, PC aim assist, fast M1, silent aim, auto block (logged).
-- Changelog: 2026-11-08.11 boost state logging; enhance pre-arm runs at game thread identity.
-- Changelog: 2026-11-08.10 move No boost cooldown toggle to Horse section.
-- Changelog: 2026-11-08.9 no boost cooldown (clear DidBoost after boost ends).
-- Changelog: 2026-11-08.8 enhance pre-arms R (log: same-frame did not consume); slowdown slider covers enemy SlowMode + own attack lock.
-- Changelog: 2026-11-08.7 ability-slowdown removal slider (0-100%).
-- Changelog: 2026-11-08.6 no climb cooldown (parkour lockout upvalue, validated layout).
-- Changelog: 2026-11-08.5 auto enhance (R before each move, ordered same remote) with timing logs.
-- Changelog: 2026-11-08.4 drop Items.SteelBall spawn markers (no matching item; purpose unproven).
-- Changelog: 2026-11-08.3 item ESP at unlimited distance; optional item spawn-point markers.
-- Changelog: 2026-11-08.2 actual Sandman sprint multiplier via native boost force, with owned restore.
-- Changelog: 2026-11-08.1 preserve Sandman's character upvalue; repair old stamina corruption.
-- Changelog: .2 silent aim via Weapons:GetOrigin camera redirect.
-- Changelog: .3 infinite boost; log ESP errors.
-- Changelog: .4 paint ESP on its own thread (capability loss on Heartbeat).
-- Changelog: .5 soft aim replaces silent aim; dash boost and no dash cooldown.
-- Changelog: .6 hitbox extender.
-- Changelog: .7 clear local ragdoll; auto-remount after server knock-offs.
-- Changelog: .8 resolve game modules only after the game started Knit (join/queue fix).
-- Changelog: .9 resolve game modules from Heartbeat; remount only mid-race.
-- Changelog: .10 no jump cooldown (horse debounce + on-foot jump decay).
-- Changelog: .11 manual dismount no longer triggers auto-remount.
-- Changelog: .12 show-hitboxes toggle.
-- Changelog: .13 hitbox transparency slider.
-- Changelog: .14 no crash also disables local cactus touch/collision.
-- Changelog: .15 soft aim drives the mouse (camera module overwrote CFrame writes); logs lock/errors.
-- Changelog: .16 remove hitbox extender (enlarged roots intercepted on-target shots).
-- Changelog: .17 soft aim targets every player: game ray setup, all characters excluded, head/torso/root fallback.
-- Changelog: .18 soft aim on Left Alt; 1-100 strength up to hard lock with sensitivity-adaptive gain.
-- Changelog: .19 infinite boost only while mounted (fixed riderless running); riderless run toggle.
-- Changelog: 11-09.1 combat: shot counter on LocalPlayer, block interrupt <=8 studs + skip reasons,
-- stale-threat/DoT filtering, aim-scored sticky melee (range 9, max 12), sticky silent part, stun-aware remount.
-- Horse movement is client-simulated by Shared.HorseNew (dump 2026-11-06T21-26-47Z,
-- scripts/1367.lua). Every feature edits the local horse object returned by
-- HorseController:GetCurrentHorse() (0214.lua:24) and sends no remote of its own.
-- Server-set attributes (StaminaDepleted, TiredAt, slowdowns) may be re-applied by the
-- server; we only clear our local copy. K = unload/panic. Re-inject safe.
-- Sandman stamina: client-local closure state only; no new remotes or physics writes.
-- Live StaminaController:GetExhausted (2026-11-08, lines 68-70) now captures the
-- character, not a boolean. Preserve server StaminaDepleted; repair only our old false write.
-- Sandman speed: rung 3 local Boosted attribute + shared boost config, read by
-- live StaminaController:503-546 (2026-11-08). Game force accelerates normally;
-- server sees resulting movement. No new remote or direct velocity/CFrame write.

local BUILD_VERSION = "2026-11-09.1"
local EXPECTED_PLACE = 108055619068945
local EXPECTED_GAME = 9867225552
local GKEY = "__BIZARRE_RUN_HUB"
local CONFIG_FILE = "bizarre_run_hub_config.json"

if game.GameId ~= EXPECTED_GAME and game.PlaceId ~= EXPECTED_PLACE then return end

local G = getgenv()
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local CoreGui = game:GetService("CoreGui")
local LP = Players.LocalPlayer
local HOST = type(G.__R3ST_HOST) == "table" and G.__R3ST_HOST or nil

local function fallbackLog(level, message)
	pcall(function()
		local path = "logs/bizarre_run_hub.log"
		local old = isfile and isfile(path) and readfile(path) or ""
		writefile(path, old .. os.date("[%Y-%m-%d %H:%M:%S] ") .. level .. " " .. tostring(message) .. "\n")
	end)
end
local Log = { info = function(m) fallbackLog("INFO", m) end, warn = function(m) fallbackLog("WARN", m) end }
pcall(function() Log = loadfile("log.lua")()('bizarre_run_hub') end)

local defaults = {
	noCrash = false,
	stayMounted = false,
	infStamina = false,
	infBoost = false,
	riderlessRun = false,
	noSlowdown = false,
	speedBoost = false,
	speedMult = 1.3,
	esp = false,
	itemEsp = false,
	itemSpawns = false,
	autoEnhance = false,
	noClimbCd = false,
	noBoostCd = false,
	noRecoil = false,
	aimAssist = false,
	assistStrength = 0.8,
	assistAngle = 25,
	fastM1 = false,
	m1Speed = 60,
	silentAim = false,
	autoBlock = false,
	seeWarp = true,
	blockInterrupt = false,
	meleeAim = false,
	meleeRange = 9,
	blockRange = 15,
	softAim = false,
	aimStrength = 35,
	dashBoost = false,
	noJumpCd = false,
	dashMult = 1.5,
	noDashCd = false,
	walkSpeed = false,
	walkSpeedVal = 40,
	noAbilitySlow = false,
	abilitySlowPct = 100,
	sandmanSpeed = false,
	sandmanMult = 3,
	aimFov = 150,
	aimHead = true,
	aimVisible = true,
	showFov = true,
}
local cfg = table.clone(defaults)
do
	local ok, raw = pcall(readfile, CONFIG_FILE)
	if ok then
		local ok2, saved = pcall(HttpService.JSONDecode, HttpService, raw)
		if ok2 and type(saved) == "table" then
			for key, fallback in next, defaults do
				if typeof(saved[key]) == typeof(fallback) then cfg[key] = saved[key] end
			end
		end
	end
end
cfg.speedMult = math.clamp(cfg.speedMult, 1, 3)
cfg.aimFov = math.clamp(cfg.aimFov, 20, 600)
cfg.aimStrength = math.clamp(cfg.aimStrength, 1, 100)
cfg.dashMult = math.clamp(cfg.dashMult, 1, 4)
cfg.walkSpeedVal = math.clamp(cfg.walkSpeedVal, 16, 200)
cfg.sandmanMult = math.clamp(cfg.sandmanMult, 1, 3)
cfg.abilitySlowPct = math.clamp(cfg.abilitySlowPct, 0, 100)
cfg.m1Speed = math.clamp(cfg.m1Speed, 0, 90)
-- Fast M1 removed in .23 (user: it hurt combos). Forced off so saved configs cannot
-- re-enable it; the apply path below still restores original timings (f = 1).
cfg.fastM1 = false
cfg.blockRange = math.clamp(cfg.blockRange, 5, 40)
cfg.meleeRange = math.clamp(cfg.meleeRange, 5, 12)
cfg.assistStrength = math.clamp(cfg.assistStrength, 0.1, 1)
cfg.assistAngle = math.clamp(cfg.assistAngle, 5, 45)

-- CONFIG_WRITER_BEGIN
local ConfigKit = getgenv().__R3ST_HOST and getgenv().__R3ST_HOST.ui
if not ConfigKit then ConfigKit = loadfile("../scripts/r3st_ui.lua")() end
local configOwner = ConfigKit.configWriter({delay = 0.5, write = function()
	local ok, payload = pcall(HttpService.JSONEncode, HttpService, cfg)
	if not ok then return false, payload end
	return pcall(writefile, CONFIG_FILE, payload)
end})
local saveConfig, flushConfig, closeConfig = configOwner.save, configOwner.flush, configOwner.close
-- CONFIG_WRITER_END

local state = {
	alive = true, conns = {}, status = "Waiting for horse",
	horse = nil, stats = nil, stamAttr = nil, marks = {}, tags = {},
}
local function connect(signal, fn)
	local c = signal:Connect(fn)
	state.conns[#state.conns + 1] = c
	return c
end

-- Game modules are resolved only after the game's own Knit has started. On a fresh
-- join the Hub autoexecs before the client loader; requiring Knit or its configs first
-- would run them on our thread ahead of the game, and GetController fails anyway.
local HorseService, HorseController, StaminaGetter, ExhaustGetter, JumpScaleFn
local CombatCfg, DashStrength, dashOrig
local CharClient, speedOrig
local MovementController, SandmanRun
local AbilityController, DataController, ParkourWallRun, AttackController, Weapons, AttackService
local function gameModuleLoaded(module)
	if type(getloadedmodules) ~= "function" then return true end
	for _, m in ipairs(getloadedmodules()) do if m == module then return true end end
	return false
end
-- Called from Heartbeat (a signal thread, which may call game code) once per second
-- until it succeeds. Never yields: GetController throws until Knit has started.
local resolveAt = 0
local function resolveGame()
	if state.resolved or os.clock() - resolveAt < 1 or not game:IsLoaded() then return end
	resolveAt = os.clock()
	local packages = ReplicatedStorage:FindFirstChild("Packages")
	local knitModule = packages and packages:FindFirstChild("Knit")
	if not knitModule or not gameModuleLoaded(knitModule) then return end
	local ok, Knit = pcall(require, knitModule)
	if not (ok and type(Knit) == "table") then return end
	local okHc, hc = pcall(Knit.GetController, "HorseController")
	if not okHc or not hc then return end
	HorseController = hc
	pcall(function() HorseService = Knit.GetService("HorseService") end)
	pcall(function()
		local sc = Knit.GetController("StaminaController")
		-- GetStamina still captures a number; GetExhausted changed after dump 0250.lua.
		-- Validate its live closure layout before any write (see applyFootStamina).
		StaminaGetter, ExhaustGetter = sc.GetStamina, sc.GetExhausted
	end)
	-- MovementController.GetJumpScale upvalues: 1 lockout-until, 2 last jump, 3 JumpDecay,
	-- 4 repeat count (0226.lua:74). Zeroing 1 and 4 keeps every jump at full height.
	pcall(function()
		MovementController = Knit.GetController("MovementController")
		JumpScaleFn = MovementController.GetJumpScale
	end)
	pcall(function()
		AbilityController = Knit.GetController("AbilityController")
		DataController = Knit.GetController("DataController")
	end)
	pcall(function() ParkourWallRun = Knit.GetController("ParkourControllerUnused").WallRun end)
	pcall(function() AttackController = Knit.GetController("AttackController") end)
	pcall(function() AttackService = Knit.GetService("AttackService") end)
	pcall(function() Weapons = Knit.GetController("PredictionController").Weapons end)
	pcall(function()
		local module = ReplicatedStorage.Shared.Configs.SandmanRun
		if gameModuleLoaded(module) then SandmanRun = require(module) end
	end)
	pcall(function()
		CombatCfg = require(ReplicatedStorage.Shared.Configs.Combat).Dash
		DashStrength = require(ReplicatedStorage.Shared.Configs.Char).Client.DashStrength
		dashOrig = { Cooldown = CombatCfg.Cooldown, SideCooldown = CombatCfg.SideCooldown, strength = table.clone(DashStrength) }
	end)
	pcall(function()
		CharClient = require(ReplicatedStorage.Shared.Configs.Char).Client
		local comb = {}
		for i, v in ipairs(CharClient.CombinedSpeedFactors) do comb[i] = v.Speed end
		speedOrig = { WalkSpeed = CharClient.WalkSpeed, factors = table.clone(CharClient.SpeedFactors),
			setTo = table.clone(CharClient.SetSpeedTo), comb = comb }
	end)
	state.resolved = true
	Log.info(string.format("game ready horseSvc=%s stamina=%s dash=%s",
		tostring(HorseService ~= nil), tostring(StaminaGetter ~= nil), tostring(dashOrig ~= nil)))
end

local function noop() end

-- Undo every instance-level change on one horse object.
local function releaseHorse(h)
	if state.dismountConn then pcall(function() state.dismountConn:Disconnect() end); state.dismountConn = nil end
	if not h then return end
	pcall(function()
		h.Ragdoll = nil
		h.AirTimeRagdoll = nil
		if state.boostSet and state.boostSet.Parent then state.boostSet:SetAttribute("Boosted", nil) end
		state.boostSet = nil
		if state.stats then
			for k, v in next, state.stats do h.Stats[k] = v end
		end
		if h.Model and h.Model.Parent then h.Model:SetAttribute("InfiniteStamina", state.stamAttr) end
	end)
	state.stats, state.stamAttr = nil, nil
end

local function bindHorse()
	local h = HorseController and HorseController:GetCurrentHorse()
	if h and h._Destroyed then h = nil end
	if h == state.horse then return h end
	releaseHorse(state.horse)
	state.horse = h
	if h then
		state.stats = { TopSpeed = h.Stats.TopSpeed, Acceleration = h.Stats.Acceleration }
		-- Every client-requested dismount (key, hang jump) goes through DismountSignal; the
		-- seat clears only after the dismount animation ends (0214.lua:91-133).
		state.dismountAt = 0
		pcall(function()
			state.dismountConn = h.DismountSignal:Connect(function() state.dismountAt = os.clock() end)
		end)
		state.stamAttr = h.Model:GetAttribute("InfiniteStamina")
		Log.info("horse bound " .. h.Model:GetFullName())
	end
	return h
end

local SLOW_ATTRS = { "RamSlowdown", "HitSlowdown", "HitFullSlowdown", "ZoneSlowdown", "IntimidatedAcceleration" }

local function applyHorse(h)
	-- No crash: HandleCrash (1367.lua:1145) and AirTimeRagdoll (:1285) both end in
	-- h:Ragdoll(), which fires "Crash" and unseats the rider (:1091-1105).
	h.Ragdoll = cfg.noCrash and noop or nil
	h.AirTimeRagdoll = cfg.noCrash and noop or nil
	-- Stay mounted: Step (:1624) dismounts once when TiredAt expires unless _TiredDismounted.
	if cfg.stayMounted then h._TiredDismounted = true end
	-- Infinite stamina: StaminaLoop honours InfiniteStamina (:2067); Sprint gates on
	-- StaminaDepleted, _Stamina and _SprintDebounce (:784-788).
	if cfg.infStamina then
		h.Model:SetAttribute("InfiniteStamina", true)
		h._Stamina = 100
		h._SprintDebounce = false
		if h.Model:GetAttribute("StaminaDepleted") then h.Model:SetAttribute("StaminaDepleted", nil) end
	else
		h.Model:SetAttribute("InfiniteStamina", state.stamAttr)
	end
	-- No slowdown: Step multipliers read these model attributes (:1606-1608, :1813, :1827).
	if cfg.noSlowdown then
		for _, name in ipairs(SLOW_ATTRS) do
			if h.Model:GetAttribute(name) ~= nil then h.Model:SetAttribute(name, nil) end
		end
	end
	-- No jump cooldown: horse Jump gates on _JumpDebounce for 2s (1367.lua:1040-1088).
	if cfg.noJumpCd then h._JumpDebounce = false end
	-- No boost cooldown: Boost is one-shot; Model "DidBoost" blocks it until slipstream
	-- refills BoostRefill to 100 (1367.lua:833, 1637-1643). Clear it once the boost ends.
	local did, bst = h.Model:GetAttribute("DidBoost"), h.Model:GetAttribute("Boosted")
	local sig = tostring(did) .. "/" .. tostring(bst)
	if cfg.noBoostCd and sig ~= state.boostSig then
		state.boostSig = sig
		Log.info("boost: DidBoost=" .. tostring(did) .. " Boosted=" .. tostring(bst) .. " refill=" .. tostring(h.Model:GetAttribute("BoostRefill")))
	end
	if cfg.noBoostCd and did and not bst then
		h.Model:SetAttribute("DidBoost", false)
		Log.info("boost: cleared DidBoost locally")
	end
	-- Infinite boost: Step adds +1 speed multiplier while Model "Boosted" is set (:1600).
	-- Movement is client-simulated, so holding it locally keeps the boost speed.
	-- Step adds +60 speed/s whenever Boosted is set, mounted or not (1367.lua:1829), so
	-- holding it on an empty horse makes it run off alone. Infinite boost now applies only
	-- while mounted; "Riderless run" opts into that behaviour deliberately.
	local mounted = h:IsMounted()
	if (cfg.infBoost and mounted) or (cfg.riderlessRun and not mounted) then
		if not h.Model:GetAttribute("Boosted") then h.Model:SetAttribute("Boosted", true); state.boostSet = h.Model end
	elseif state.boostSet == h.Model then
		h.Model:SetAttribute("Boosted", nil); state.boostSet = nil
	end
	-- Speed boost: Stats is a per-horse copy (:86); restore the captured originals.
	local m = cfg.speedBoost and cfg.speedMult or 1
	h.Stats.TopSpeed = state.stats.TopSpeed * m
	h.Stats.Acceleration = state.stats.Acceleration * m
end

local function applyFootStamina(char)
	-- Cache the inspected layout, never infer it from a boolean value alone: the
	-- previous build replaced the new controller's shared character upvalue with false.
	if ExhaustGetter and state.exhaustGetter ~= ExhaustGetter then
		state.exhaustGetter, state.exhaustLayout = ExhaustGetter, "unknown"
		pcall(function()
			local constants = debug.getconstants(ExhaustGetter)
			local upvalues = debug.getupvalues(ExhaustGetter)
			if #upvalues ~= 1 then return end
			if table.find(constants, "GetAttribute") and table.find(constants, "StaminaDepleted") then
				state.exhaustLayout = "character"
			elseif next(constants) == nil and type(upvalues[1]) == "boolean" then
				state.exhaustLayout = "boolean"
			end
		end)
		Log.info("on-foot exhaustion layout=" .. state.exhaustLayout)
	end
	local ok, err = pcall(function()
		if state.exhaustLayout == "character" and debug.getupvalue(ExhaustGetter, 1) == false then
			-- Migration from .21 and older: restore the current character, not a
			-- captured pre-respawn character. This repairs our corruption even when OFF.
			debug.setupvalue(ExhaustGetter, 1, char)
			Log.info("repaired previous build's Sandman character reference")
		end
		if not cfg.infStamina then return end
		if StaminaGetter then
			local upvalues = debug.getupvalues(StaminaGetter)
			if #upvalues == 1 and type(upvalues[1]) == "number" then
				debug.setupvalue(StaminaGetter, 1, 100)
			end
		end
		if state.exhaustLayout == "boolean" and type(debug.getupvalue(ExhaustGetter, 1)) == "boolean" then
			debug.setupvalue(ExhaustGetter, 1, false)
		end
	end)
	local note = not ok and tostring(err) or nil
	if note ~= state.staminaError then
		state.staminaError = note
		if note then Log.warn("on-foot stamina: " .. note) end
	end
end

local function applyCharacter()
	local char = LP.Character
	if not char then return end
	-- No ragdoll: the server sets the character's IsRagdoll BoolValue on hits; the game
	-- itself clears it locally to dash out of ragdoll (0226.lua:801 Evasive).
	if cfg.noCrash then
		local rv = char:FindFirstChild("IsRagdoll")
		if rv and rv:IsA("BoolValue") and rv.Value then rv.Value = false end
	end
	-- Character SlowMode scales horse speed (1367.lua:1613) and stamina (:2063).
	if cfg.noSlowdown then
		local s = char:GetAttribute("SlowMode")
		if type(s) == "number" and s < 1 then char:SetAttribute("SlowMode", 1) end
	end
	if cfg.noJumpCd and JumpScaleFn then
		pcall(debug.setupvalue, JumpScaleFn, 1, 0)
		pcall(debug.setupvalue, JumpScaleFn, 4, 0)
	end
	-- Sandman/Dino stamina stays local; the updated server exhaustion attribute is not cleared.
	applyFootStamina(char)
end

-- ESP: a plain Folder in CoreGui, never a ScreenGui (Highlights do not render there).
local visuals = Instance.new("Folder")
visuals.Name = "BizarreRunESP"
visuals.Parent = CoreGui

local function clearMark(p)
	if state.marks[p] then state.marks[p]:Destroy(); state.marks[p] = nil end
	if state.tags[p] then state.tags[p]:Destroy(); state.tags[p] = nil end
	if state.anchors and state.anchors[p] then state.anchors[p]:Destroy(); state.anchors[p] = nil end
end
-- See through Dimension Warp: the warp hides characters only on this client by moving
-- them from workspace.Rigs into ReplicatedStorage.<name>_<id>_Dimension (0711.lua:61-81);
-- the warp end moves Folder children back and destroys it (0711.lua:159-163). Moving
-- them back early is purely local and the end step then has nothing to do for them.
local function revealWarpChild(ch)
	if not (cfg.seeWarp and state.alive and ch:IsA("Model")) then return end
	local rigs = workspace:FindFirstChild("Rigs")
	if not rigs then return end
	task.defer(function()
		if ch.Parent and not ch:IsDescendantOf(workspace) then
			ch.Parent = rigs
			Log.info("warp: revealed " .. ch.Name)
		end
	end)
end
local function watchWarpFolder(f)
	if not (f:IsA("Folder") and string.find(f.Name, "_Dimension$")) then return end
	for _, ch in ipairs(f:GetChildren()) do revealWarpChild(ch) end
	table.insert(state.conns, f.ChildAdded:Connect(revealWarpChild))
end
local function startWarpReveal()
	for _, f in ipairs(ReplicatedStorage:GetChildren()) do watchWarpFolder(f) end
	table.insert(state.conns, ReplicatedStorage.ChildAdded:Connect(watchWarpFolder))
end

local function clearEsp()
	for p in next, state.marks do clearMark(p) end
	for p, a in next, state.anchors or {} do a:Destroy(); state.anchors[p] = nil end
end

local function updateEsp()
	if not cfg.esp then clearEsp() return end
	local myRoot = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
	for _, p in ipairs(Players:GetPlayers()) do
		local char = p ~= LP and p.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if not root then
			clearMark(p)
		else
			local m = state.marks[p]
			if not m then
				m = Instance.new("Highlight")
				m.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
				m.FillColor = Color3.fromRGB(255, 90, 90)
				m.FillTransparency = 0.7
				m.Parent = visuals
				state.marks[p] = m
				local t = Instance.new("BillboardGui")
				t.AlwaysOnTop = true
				t.Size = UDim2.fromOffset(200, 30)
				t.StudsOffset = Vector3.new(0, 3, 0)
				t.Parent = visuals
				local l = Instance.new("TextLabel")
				l.Name = "L"
				l.BackgroundTransparency = 1
				l.Size = UDim2.fromScale(1, 1)
				l.Font = Enum.Font.GothamBold
				l.TextSize = 13
				l.TextColor3 = Color3.new(1, 1, 1)
				l.TextStrokeTransparency = 0.4
				l.Parent = t
				state.tags[p] = t
			end
			-- Dimension Warp hides people only on this client by moving their character
			-- into ReplicatedStorage.<name>_<id>_Dimension (0711.lua:61-81). Adornments do
			-- not render outside workspace, so tag a local invisible anchor part instead.
			local hidden = not char:IsDescendantOf(workspace)
			local t = state.tags[p]
			if hidden then
				state.anchors = state.anchors or {}
				local a = state.anchors[p]
				if not (a and a.Parent) then
					a = Instance.new("Part")
					a.Name = "BRWarpAnchor"
					a.Anchored, a.CanCollide, a.CanQuery, a.CanTouch = true, false, false, false
					a.Transparency, a.Size = 1, Vector3.new(4, 5, 2)
					a.Parent = workspace.CurrentCamera
					state.anchors[p] = a
					Log.info("esp: " .. p.Name .. " hidden by dimension warp, tracking")
				end
				a.CFrame = root.CFrame
				m.Adornee = a
				t.Adornee = a
			else
				if state.anchors and state.anchors[p] then state.anchors[p]:Destroy(); state.anchors[p] = nil end
				m.Adornee = char
				t.Adornee = root
			end
			local dist = myRoot and (myRoot.Position - root.Position).Magnitude or 0
			local place = char:GetAttribute("FinishPosition")
			t.L.Text = string.format("%s%s  %dm%s", hidden and "[WARP] " or "", p.DisplayName, dist, place and ("  #" .. tostring(place)) or "")
		end
	end
	for p in next, state.marks do if not p.Parent then clearMark(p) end end
end

-- Item ESP, unlimited distance. StreamingEnabled=false (world_settings.txt:4), so every
-- spawned item is replicated. Sources (dump 2026-11-06T21-26-47Z):
--   Workspace.Map.Gameplay.Items.Spawned (Rokakaka plant/fruit), Items.GyroQuestSteelBall;
--   Workspace.MapEvents.Arrows.Spawned (SaintSkull -> Arrow, 1425.lua:52-79);
--   tags WorldItemLabel / QuestPickup / ItemPickup (0298.lua:17-50, 135-156).
-- The game's own labels stop at ItemLabelDistance or 80 studs and hide quest items.
-- Spawn markers: Items.RokaSpawns / SpawnAreas and MapEvents.Arrows.SpawnArea.
local CollectionService = game:GetService("CollectionService")
state.items, state.spawnMarks, state.itemScanAt = {}, {}, 0
local ITEM_COLOR = Color3.fromRGB(255, 215, 60)

local function itemPart(inst)
	if inst:IsA("BasePart") then return inst end
	if inst:IsA("Model") then return inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true) end
	return nil
end
local function itemName(part, prompt)
	local n = part:GetAttribute("ItemLabelText")
	if type(n) == "string" and n ~= "" then return n end
	if prompt and prompt.ObjectText ~= "" then return prompt.ObjectText end
	return part.Name
end
local function newTag(parent, color, size)
	local t = Instance.new("BillboardGui")
	t.AlwaysOnTop = true
	t.MaxDistance = math.huge
	t.Size = UDim2.fromOffset(220, size)
	t.StudsOffset = Vector3.new(0, 2.5, 0)
	t.Parent = parent
	local l = Instance.new("TextLabel")
	l.Name = "L"
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Font = Enum.Font.GothamBold
	l.TextSize = size - 4
	l.TextColor3 = color
	l.TextStrokeTransparency = 0.3
	l.Parent = t
	return t
end
local function clearItem(key)
	local e = state.items[key]
	if e then pcall(function() e.tag:Destroy(); e.hl:Destroy() end); state.items[key] = nil end
end
local function clearItems() for k in next, state.items do clearItem(k) end end
local function clearSpawnMarks()
	for k, t in next, state.spawnMarks do pcall(t.Destroy, t); state.spawnMarks[k] = nil end
end

-- Returns { [part] = prompt|false } for every live item.
local function collectItems()
	local found = {}
	local function addContainerChild(child)
		local prompt = child:FindFirstChildWhichIsA("ProximityPrompt", true)
		local part = prompt and prompt.Parent and itemPart(prompt.Parent) or itemPart(child)
		if part and found[part] == nil then found[part] = prompt or false end
	end
	local map = workspace:FindFirstChild("Map")
	local gp = map and map:FindFirstChild("Gameplay")
	local items = gp and gp:FindFirstChild("Items")
	if items then
		local spawned = items:FindFirstChild("Spawned")
		if spawned then for _, c in ipairs(spawned:GetChildren()) do addContainerChild(c) end end
		for _, c in ipairs(items:GetChildren()) do
			if (c:IsA("BasePart") or c:IsA("Model")) and c:FindFirstChildWhichIsA("ProximityPrompt", true) then
				addContainerChild(c)
			end
		end
	end
	local events = workspace:FindFirstChild("MapEvents")
	if events then
		for _, f in ipairs(events:GetChildren()) do
			local spawned = f:FindFirstChild("Spawned")
			if spawned then for _, c in ipairs(spawned:GetChildren()) do addContainerChild(c) end end
		end
	end
	for _, tag in ipairs({ "WorldItemLabel", "QuestPickup" }) do
		for _, inst in ipairs(CollectionService:GetTagged(tag)) do
			if inst:IsDescendantOf(workspace) then addContainerChild(inst) end
		end
	end
	for _, prompt in ipairs(CollectionService:GetTagged("ItemPickup")) do
		if prompt:IsDescendantOf(workspace) and prompt.Parent then addContainerChild(prompt.Parent) end
	end
	return found
end

local function updateSpawnMarks(items)
	if not cfg.itemSpawns then clearSpawnMarks() return end
	local want = {}
	local function addFolder(folder, label)
		if not folder then return end
		for _, p in ipairs(folder:GetChildren()) do
			if p:IsA("BasePart") then want[p] = label end
		end
	end
	if items then
		addFolder(items:FindFirstChild("RokaSpawns"), "Rokakaka spawn")
		addFolder(items:FindFirstChild("SpawnAreas"), "Item spawn area")
	end
	local events = workspace:FindFirstChild("MapEvents")
	local arrows = events and events:FindFirstChild("Arrows")
	addFolder(arrows and arrows:FindFirstChild("SpawnArea"), "Arrow spawn area")
	for p, t in next, state.spawnMarks do
		if not want[p] then pcall(t.Destroy, t); state.spawnMarks[p] = nil end
	end
	for p, label in next, want do
		if not state.spawnMarks[p] then
			local t = newTag(visuals, Color3.fromRGB(170, 170, 170), 16)
			t.Adornee = p
			t.L.Text = label
			state.spawnMarks[p] = t
		end
	end
end

local function updateItems()
	if not cfg.itemEsp then clearItems() else
		if os.clock() >= state.itemScanAt then
			state.itemScanAt = os.clock() + 1
			local found = collectItems()
			for part in next, state.items do if found[part] == nil then clearItem(part) end end
			for part, prompt in next, found do
				if not state.items[part] then
					local hl = Instance.new("Highlight")
					hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
					hl.FillColor, hl.OutlineColor = ITEM_COLOR, ITEM_COLOR
					hl.FillTransparency = 0.45
					hl.Adornee = part
					hl.Parent = visuals
					local tag = newTag(visuals, ITEM_COLOR, 18)
					tag.Adornee = part
					state.items[part] = { hl = hl, tag = tag, prompt = prompt or nil }
				end
			end
		end
		local myRoot = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
		for part, e in next, state.items do
			if not part.Parent then clearItem(part) else
				local dist = myRoot and (myRoot.Position - part.Position).Magnitude or 0
				e.tag.L.Text = string.format("%s  %dm", itemName(part, e.prompt), dist)
			end
		end
	end
	local map = workspace:FindFirstChild("Map")
	local gp = map and map:FindFirstChild("Gameplay")
	updateSpawnMarks(gp and gp:FindFirstChild("Items"))
end

-- Soft aim: while right mouse is held, ease the camera toward the player nearest the
-- cursor inside the FOV. The revolver aims from the camera CFrame (0237.lua:200), so
-- shots follow the camera; no game function is wrapped.
local fovCircle
pcall(function()
	fovCircle = Drawing.new("Circle")
	fovCircle.Thickness = 1
	fovCircle.NumSides = 48
	fovCircle.Filled = false
	fovCircle.Color = Color3.fromRGB(255, 255, 255)
	fovCircle.Transparency = 0.6
	fovCircle.Visible = false
end)

-- Visibility uses the revolver's own ray setup (0246.lua:385-403): same excluded
-- folders and the sidearm collision group, plus every player character so another
-- rider in front never hides a target. Each target tries head, torso, then root.
local sidearmGroup
local function aimParams()
	if sidearmGroup == nil then
		sidearmGroup = false
		pcall(function() sidearmGroup = require(ReplicatedStorage.Shared.RayUtil).GetSidearmQueryGroup() end)
	end
	local list = {}
	for _, name in ipairs({ "VFX", "Mounts" }) do
		local f = workspace:FindFirstChild(name)
		if f then list[#list + 1] = f end
	end
	local map = workspace:FindFirstChild("Map")
	local gameplay = map and map:FindFirstChild("Gameplay")
	if gameplay then
		for _, name in ipairs({ "BotPathways", "SpawnLocations", "RespawnLocations", "StartLocations", "Checkpoints" }) do
			local f = gameplay:FindFirstChild(name)
			if f then list[#list + 1] = f end
		end
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then list[#list + 1] = p.Character end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = list
	if sidearmGroup then params.CollisionGroup = sidearmGroup end
	return params
end

local AIM_PARTS = { "Head", "UpperTorso", "Torso", "HumanoidRootPart" }
local function pickTarget()
	local cam = workspace.CurrentCamera
	local origin = cam.CFrame.Position
	local mouse = UserInputService:GetMouseLocation()
	local params = cfg.aimVisible and aimParams() or nil
	local best, bestDist = nil, cfg.aimFov
	for _, p in ipairs(Players:GetPlayers()) do
		local char = p ~= LP and p.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 then
			for i, name in ipairs(AIM_PARTS) do
				local part = (i > 1 or cfg.aimHead) and char:FindFirstChild(name)
				if part and part:IsA("BasePart") then
					local pos, onScreen = cam:WorldToViewportPoint(part.Position)
					local d = onScreen and (Vector2.new(pos.X, pos.Y) - mouse).Magnitude or math.huge
					if d < bestDist and (not params or workspace:Raycast(origin, part.Position - origin, params) == nil) then
						best, bestDist = part, d
						break
					end
				end
			end
		end
	end
	return best
end

-- The game drives the camera through Roblox's camera module and its own Track camera
-- while aiming (0194.lua:145, :333), which rebuilds the CFrame each frame from its own
-- yaw/pitch, so direct Camera.CFrame writes snap back. Moving the mouse goes through
-- that same input path, so the game's camera turns toward the target itself.
local function softAimStep(dt)
	if not (cfg.softAim and UserInputService:IsKeyDown(Enum.KeyCode.LeftAlt)) then
		state.aimLocked, state.aimGain, state.aimLast = nil, nil, nil
		return
	end
	local target = pickTarget()
	if not target then state.aimLocked = nil return end
	local name = target.Parent and target.Parent.Name
	if state.aimLocked ~= name then
		state.aimLocked = name
		Log.info("soft aim lock " .. tostring(name) .. " via " .. (mousemoverel and "mouse" or "camera"))
	end
	state.lastTarget = name
	local cam = workspace.CurrentCamera
	local pos, onScreen = cam:WorldToViewportPoint(target.Position)
	if not onScreen then return end
	-- Strength 1-100 maps to a per-frame pull on a squared curve (fine control at the
	-- low end); 100 closes the whole gap every frame, i.e. a hard lock.
	local k = (cfg.aimStrength / 100) ^ 2
	local alpha = cfg.aimStrength >= 100 and 1 or 1 - (1 - k) ^ (dt * 60)
	if mousemoverel then
		local err = Vector2.new(pos.X, pos.Y) - UserInputService:GetMouseLocation()
		-- Mouse pixels do not equal screen pixels (camera sensitivity). Learn the ratio
		-- from the last frame's move so the pull lands where it should.
		local gain = state.aimGain or 1
		local last = state.aimLast
		if last and last.cmd.Magnitude > 2 then
			local moved = (last.err - err):Dot(last.cmd.Unit)
			if moved > 1 then
				gain = math.clamp(gain * 0.7 + (last.cmd.Magnitude / moved) * gain * 0.3, 0.2, 8)
			end
		end
		state.aimGain = gain
		local cmd = err * alpha * gain
		if cmd.Magnitude > 0.5 then
			mousemoverel(cmd.X, cmd.Y)
			state.aimLast = { err = err, cmd = cmd / gain }
		else
			state.aimLast = nil
		end
	else
		cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(cam.CFrame.Position, target.Position), alpha)
	end
end

-- Dash (MovementController.Dash, 0226.lua:766): cooldowns come from Configs.Combat.Dash
-- (1142.lua:118) and speed from Configs.Char.Client.DashStrength (1137.lua:53), both
-- read on every dash. MovementController's table.clone is shallow, so Client is shared.
local function applyDash(off)
	if not dashOrig then return end
	local noCd = cfg.noDashCd and not off
	CombatCfg.Cooldown = noCd and 0 or dashOrig.Cooldown
	CombatCfg.SideCooldown = noCd and 0 or dashOrig.SideCooldown
	local m = (cfg.dashBoost and not off) and cfg.dashMult or 1
	for k, v in next, dashOrig.strength do DashStrength[k] = v * m end
end

-- Walk speed: MovementController's Heartbeat recomputes WalkSpeed every frame from
-- Client.WalkSpeed + SpeedFactors, capped by SetSpeedTo (0226.lua:1526-1616). Editing that
-- shared config makes the game itself write our speed, so nothing fights the Humanoid.
-- Running adds +6 on top, so the base is set 6 below the target.
local function applySpeed(off)
	if not speedOrig then return end
	local on = cfg.walkSpeed and not off
	CharClient.WalkSpeed = on and math.max(1, cfg.walkSpeedVal - (speedOrig.factors.Running or 0)) or speedOrig.WalkSpeed
	-- Slider: r = share of each slowdown removed. Negative SpeedFactors scale by (1-r);
	-- SetSpeedTo caps (stuns/abilities) move toward the base speed by r; 100% = uncapped.
	local r = (cfg.noAbilitySlow and not off) and math.clamp(cfg.abilitySlowPct, 0, 100) / 100 or 0
	local base = CharClient.WalkSpeed + (speedOrig.factors.Running or 0)
	for k, v in next, speedOrig.factors do
		CharClient.SpeedFactors[k] = v < 0 and v * (1 - r) or v
	end
	for k, v in next, speedOrig.setTo do
		CharClient.SetSpeedTo[k] = (r >= 1 and math.huge) or (r > 0 and type(v) == "number" and v < base and v + (base - v) * r) or v
	end
	for i, v in ipairs(speedOrig.comb) do CharClient.CombinedSpeedFactors[i].Speed = v < 0 and v * (1 - r) or v end
	-- Enemy hits: Stunned/Slowed/NoMove come from server timers (0231.lua:90) and are
	-- covered by SpeedFactors above. Server SlowMode attribute is copied into
	-- Client.SlowMode and multiplies final WalkSpeed (0226.lua:1616, 1808); scale our
	-- local copy only, never the attribute. SlowDown.LastAttack = -100 after own
	-- attacks (0190.lua:311, 579); DashF is the dash itself and is left alone.
	local char = LP.Character
	local s = char and char:GetAttribute("SlowMode")
	if type(s) ~= "number" then s = 1 end
	if r > 0 and s < 1 then
		CharClient.SlowMode = s + (1 - s) * r
		state.slowModeSet = true
	elseif state.slowModeSet then
		CharClient.SlowMode = char and char:GetAttribute("SlowMode") or 1
		state.slowModeSet = nil
	end
	local sd = MovementController and MovementController.SlowDown
	if type(sd) == "table" and sd.LastAttack == -100 and r > 0 then sd.LastAttack = -100 * (1 - r) end
end

local function releaseSandmanSpeed()
	local record = state.sandmanBoost
	if record then
		if record.char.Parent and record.char:GetAttribute("Boosted") == record.written then
			record.char:SetAttribute("Boosted", record.original)
		end
		state.sandmanBoost = nil
	end
	local tune = state.sandmanTune
	if tune then
		if tune.config.BoostMultiplier == tune.written then tune.config.BoostMultiplier = tune.original end
		state.sandmanTune = nil
	end
	state.sandmanActive = false
end

local function applySandmanSpeed(off)
	local char = LP.Character
	local humanoid = char and char:FindFirstChildOfClass("Humanoid")
	local active = not off and cfg.sandmanSpeed and SandmanRun and MovementController
		and char and char:GetAttribute("Style") == "Sandman"
		and humanoid and humanoid.Health > 0 and not humanoid.SeatPart
		and MovementController.States.SandmanRunning == true
		and not MovementController.States.Sliding
	if not active then releaseSandmanSpeed(); return end
	if state.sandmanBoost and state.sandmanBoost.char ~= char then releaseSandmanSpeed() end
	if state.sandmanTune and state.sandmanTune.config ~= SandmanRun then releaseSandmanSpeed() end
	-- Only own values we actually replace. A foreign change becomes the new
	-- restore baseline instead of being overwritten with our stale snapshot.
	local tune = state.sandmanTune
	if not tune then
		tune = { config = SandmanRun, original = SandmanRun.BoostMultiplier }
		state.sandmanTune = tune
	elseif SandmanRun.BoostMultiplier ~= tune.written then
		tune.original = SandmanRun.BoostMultiplier
	end
	tune.written = cfg.sandmanMult
	SandmanRun.BoostMultiplier = tune.written
	local boosted = char:GetAttribute("Boosted")
	if boosted ~= true then
		state.sandmanBoost = { char = char, original = boosted, written = true }
		char:SetAttribute("Boosted", true)
	end
	if not state.sandmanActive then
		Log.info(string.format("Sandman sprint boost active target=x%.2f acceleration=%s",
			cfg.sandmanMult, tostring(SandmanRun.BoostAcceleration)))
	end
	state.sandmanActive = true
end

-- Cactus: 489 MeshParts tagged "Cactus" (dump tags.txt). No client code handles their
-- hits, so the knock-off is a server touch reported from our owned assembly. With
-- No crash on, cacti stop touching/colliding locally; originals restored when OFF.
local CollectionService = game:GetService("CollectionService")
state.cacti = {}
local function setCactus(part, on)
	if not part:IsA("BasePart") then return end
	if on then
		if not state.cacti[part] then state.cacti[part] = { part.CanTouch, part.CanCollide } end
		part.CanTouch = false
		part.CanCollide = false
	elseif state.cacti[part] then
		part.CanTouch, part.CanCollide = state.cacti[part][1], state.cacti[part][2]
		state.cacti[part] = nil
	end
end
local function restoreCacti()
	for part in next, state.cacti do pcall(setCactus, part, false) end
	table.clear(state.cacti)
end
local cactiOn = false
local function updateCacti()
	if cfg.noCrash == cactiOn then return end
	cactiOn = cfg.noCrash
	if cactiOn then
		for _, part in ipairs(CollectionService:GetTagged("Cactus")) do pcall(setCactus, part, true) end
	else
		restoreCacti()
	end
end

-- Auto enhance (first pass, logging). AbilityController.TryUseAbility (0187.lua:42-59)
-- fires AbilityService.Ability; R fires the same remote via TryActivateSpecial
-- (0187.lua:74-92). We call the game's own TryActivateSpecial just before the move,
-- so both ride one ordered reliable remote: no wait, no per-frame polling.
-- The server sets character attribute CombatEnhanced (1142.lua:164); we only watch it.
-- Enhance styles: Gyro, Jojo, Valentine/D4C (Enhance = true in Styles configs).
-- Expiry and real cooldown are server-side and unknown: logs record them.
local ENH_ATTR = "CombatEnhanced"
local enh = { readyAt = 0, firedAt = nil, onAt = nil, conns = {} }
local function enhLog(fmt, ...) Log.info("enhance: " .. string.format(fmt, ...)) end
local function styleConfig()
	local pd = DataController and DataController:GetPlayerData()
	local style = pd and pd:GetStyle()
	local mod = style and ReplicatedStorage.Shared.Configs.Styles:FindFirstChild(style)
	return style, mod and require(mod)
end
local function specialCooldown(style, conf)
	local cds = conf.Cooldowns or {}
	return cds.Special or cds[style .. "Special"] or 15
end
-- Live log 2026-11-08 10:28-10:30 (Valentine): enhance stayed ON 111.7s unused and
-- dropped only when a move landed; a move fired in the same frame as R did NOT consume
-- it (ON arrived 189ms later). So R is pre-armed: pressed as soon as it is ready, and
-- the next move is already enhanced with zero added delay. idx=nil means pre-arm.
local function tryEnhance(ctrl, idx)
	local char = LP.Character
	if not (char and ctrl) then return end
	local style, conf = styleConfig()
	if not (conf and conf.Enhance) then return end
	local now = os.clock()
	if char:GetAttribute(ENH_ATTR) == true or enh.firedAt or now < enh.readyAt then return end
	local st = MovementController and MovementController.States
	if st and (st.RidingHorse or st.Stunned or st.InAbility) then return end
	ctrl:TryActivateSpecial()
	enh.firedAt, enh.firedFor, enh.cd = now, idx, specialCooldown(style, conf)
	enhLog("%s %s fired special (%.1fs since consumed)", idx and ("ability" .. idx) or "pre-arm", style,
		enh.offAt and now - enh.offAt or -1)
	local firedAt = now
	task.delay(1.5, function()
		if state.alive and enh.firedAt == firedAt then
			enh.firedAt = nil
			enh.rejects = (enh.rejects or 0) + 1
			enh.readyAt = os.clock() + 2
			if enh.rejects <= 3 or enh.rejects % 10 == 0 then
				enhLog("rejected x%d (R not ready yet)", enh.rejects)
			end
		end
	end)
end
-- Pre-arm loop: 2 Hz, not per frame.
task.spawn(function()
	-- Our thread's identity cannot require game modules inside TryActivateSpecial
	-- (log 10:33 "Cannot require a non-RobloxScript module"); run at game identity.
	if setthreadidentity then pcall(setthreadidentity, 2) end
	while state.alive do
		if cfg.autoEnhance and enh.orig then
			local ok, err = pcall(tryEnhance, AbilityController, nil)
			if not ok and err ~= enh.err then enh.err = err; Log.warn("enhance pre-arm: " .. tostring(err)) end
		end
		task.wait(0.5)
	end
end)
local function watchEnhance(char)
	for _, c in ipairs(enh.conns) do c:Disconnect() end
	table.clear(enh.conns)
	if not char then return end
	enh.conns[1] = char:GetAttributeChangedSignal(ENH_ATTR):Connect(function()
		local on, now = char:GetAttribute(ENH_ATTR) == true, os.clock()
		if on then
			enh.onAt = now
			if enh.firedAt then
				enhLog("ON %.0fms after fire; %.1fs after last consume; %d rejects", (now - enh.firedAt) * 1000,
					enh.offAt and now - enh.offAt or -1, enh.rejects or 0)
				enh.firedAt, enh.rejects = nil, 0
			else
				enhLog("ON (manual R)")
			end
		else
			enhLog("OFF (consumed) after %.2fs", enh.onAt and now - enh.onAt or -1)
			enh.onAt, enh.offAt = nil, now
			enh.readyAt = now + 2
		end
	end)
	enh.conns[2] = char:GetAttributeChangedSignal("SpecialActive"):Connect(function()
		enhLog("SpecialActive=%s", tostring(char:GetAttribute("SpecialActive")))
	end)
end
local function applyAutoEnhance(off)
	local ctrl = AbilityController
	if not ctrl then return end
	local want = cfg.autoEnhance and not off
	if want and not enh.orig then
		local orig = ctrl.TryUseAbility
		if type(orig) ~= "function" then return end
		enh.orig = orig
		enh.wrap = function(self, idx, ...)
			if state.alive and cfg.autoEnhance then
				local ok, err = pcall(tryEnhance, self, idx)
				if not ok then Log.warn("enhance: " .. tostring(err)) end
			end
			return orig(self, idx, ...)
		end
		ctrl.TryUseAbility = enh.wrap
		watchEnhance(LP.Character)
		enhLog("installed")
	elseif not want and enh.orig then
		if ctrl.TryUseAbility == enh.wrap then ctrl.TryUseAbility = enh.orig end
		enh.orig, enh.wrap = nil, nil
		watchEnhance(nil)
		enhLog("removed")
	end
end
connect(LP.CharacterAdded, function(char) if enh.orig then watchEnhance(char) end end)

-- No climb cooldown. ParkourController (registered "ParkourControllerUnused", still
-- started by KnitStart, 0232.lua:324-331) gates wall climb, wall run and vault on one
-- shared lockout upvalue u12: climb sets tick()+1.5, end/wall run +0.5 (0232.lua:187-341).
-- WallRun upvalues: 1 LocalPlayer, 2 Humanoid, 3 MovementController, 4 u12 (number),
-- 5 u14 (bool), 6 Trove. Layout is validated before any write; client-local only.
-- Stuck wall-run watchdog. Only the WallRun trove cleanup clears States.WallRunning
-- (0232.lua:262-264, 339-341). Older noClimbCd builds re-entered WallRun until that
-- cleanup was lost, leaving WallRunning=true forever; NoAction then blocks attack, dash and
-- abilities (0226.lua:176-186). Live probe (build .13): WallRunning true 165/165 frames in
-- freefall, u14=true. Wall runs end in about 3s, so clear the client flag after 4s.
local function unstickWallRun()
	local st = MovementController and MovementController.States
	if st and not st.WallRunning then
		-- Lost trove also orphans the looped SpawnSFX("Parkour/WallRunningLoop") on HRP
		-- (0232.lua:224-227; live: Rigs.<me>.HumanoidRootPart.WallRunningLoop looped).
		local hrp = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
		local snd = hrp and hrp:FindFirstChild("WallRunningLoop")
		if snd and snd:IsA("Sound") then
			snd:Destroy()
			Log.info("wallrun: removed orphan WallRunningLoop sound")
		end
	end
	if not (st and st.WallRunning) then state.wallRunSince = nil; return end
	local now = os.clock()
	state.wallRunSince = state.wallRunSince or now
	if now - state.wallRunSince > 4 then
		st.WallRunning = false
		state.wallRunSince = nil
		Log.info("wallrun: cleared stuck WallRunning")
	end
end
local function applyClimbCd()
	pcall(unstickWallRun)
	if not (cfg.noClimbCd and ParkourWallRun) then return end
	if state.climbLayout == nil then
		local ok, ups = pcall(debug.getupvalues, ParkourWallRun)
		local good = ok and type(ups[4]) == "number" and type(ups[5]) == "boolean" and type(ups[6]) == "table"
		state.climbLayout = good and true or false
		Log.info("climb cd layout " .. (good and "ok" or ("mismatch n=" .. tostring(ok and #ups))))
	end
	if not state.climbLayout then return end
	local lock = debug.getupvalue(ParkourWallRun, 4)
	local now = tick()
	-- Only cut the long climb lockout (+1.5s, 0232.lua:321), never while wall running and
	-- never the short 0.15/0.5 debounces: clearing those re-entered WallRun every frame,
	-- looping Parkour/WallRunningLoop and leaving States.WallRunning stuck (blocks attacks).
	local wallRunning = MovementController and MovementController.States and MovementController.States.WallRunning
	if type(lock) == "number" and not wallRunning and lock > now + 0.6 then
		debug.setupvalue(ParkourWallRun, 4, now + 0.5)
	end
end

-- PvP module. Evidence (dump 2026-11-06T21-26-47Z):
--  recoil: Revolver fire calls AddRecoil(RecoilPitch) + Kick(KickStrength) and
--    CombatShake(Shake.*) (0246.lua:365-375, 509-517); NailShot shares the keys.
--  aim assist: SidearmAimAssistSettings (1197) gates on Platforms[platform]; PC is absent
--    (0242.lua:226-231). Enabling PC drives the game's own camera assist.
--  fast M1: next swing waits AttackDb[i] or Combo.Gap 0.45, recover Combo.Recover 1
--    (0190.lua:236, 301, 562). Server receives a timestamp per swing (0190:254).
--  silent aim: shots aim along Weapons:GetOrigin(kind, char, camCF, range).LookVector and
--    the client raycast picks the hit character sent to Shoot (0237:101, 0246:406-498).
--    Re-aiming camCF at the target keeps origin, endpoint and hit consistent.
--  auto block: AttackController:Block() loops while KeepBlocking (0190.lua:346-483).
local pvp = { orig = {}, styleDb = {}, blockConns = {}, logs = 0 }
local function pvpLog(fmt, ...)
	local now = os.clock()
	if now - (pvp.logWindow or 0) > 60 then pvp.logWindow, pvp.logs = now, 0 end
	if pvp.logs < 120 then pvp.logs += 1; Log.info("pvp: " .. string.format(fmt, ...)) end
end
local function setField(tbl, key, on, value)
	if type(tbl) ~= "table" then return end
	local store = pvp.orig[tbl] or {}
	pvp.orig[tbl] = store
	if store[key] == nil then store[key] = { v = tbl[key] } end
	local want = on and value or store[key].v
	if tbl[key] ~= want then tbl[key] = want end
end
local function gameRequire(inst)
	local ok, mod = pcall(require, inst)
	return ok and mod or nil
end
local function applyPvp(off)
	if not pvp.ready then
		pvp.ready = true
		local cfgs = ReplicatedStorage:FindFirstChild("Shared") and ReplicatedStorage.Shared:FindFirstChild("Configs")
		if cfgs then
			pvp.rev = gameRequire(cfgs:FindFirstChild("RevolverSettings"))
			pvp.assist = gameRequire(cfgs:FindFirstChild("SidearmAimAssistSettings"))
			pvp.combat = gameRequire(cfgs:FindFirstChild("Combat"))
			pvp.styles = cfgs:FindFirstChild("Styles")
		end
		pvpLog("ready rev=%s assist=%s combat=%s attack=%s weapons=%s", tostring(pvp.rev ~= nil),
			tostring(pvp.assist ~= nil), tostring(pvp.combat ~= nil), tostring(AttackController ~= nil), tostring(Weapons ~= nil))
	end
	-- 1 no recoil
	local rec = cfg.noRecoil and not off
	for _, t in ipairs({ pvp.rev, pvp.rev and pvp.rev.NailShot }) do
		if type(t) == "table" then
			if type(t.RecoilPitch) == "number" or (pvp.orig[t] and pvp.orig[t].RecoilPitch) then setField(t, "RecoilPitch", rec, 0) end
			if type(t.KickStrength) == "number" or (pvp.orig[t] and pvp.orig[t].KickStrength) then setField(t, "KickStrength", rec, 0) end
			if type(t.Shake) == "table" then setField(t.Shake, "Amplitude", rec, 0) end
		end
	end
	-- 2 aim assist on PC
	local a = pvp.assist
	if type(a) == "table" then
		local on = cfg.aimAssist and not off
		setField(a, "Enabled", on, true)
		setField(a, "Strength", on, cfg.assistStrength)
		setField(a, "Angle", on, cfg.assistAngle)
		if type(a.Platforms) == "table" then setField(a.Platforms, "PC", on, true) end
	end
	-- 4 fast M1: m1Speed% removed from each gap
	local f = (cfg.fastM1 and not off) and (1 - math.clamp(cfg.m1Speed, 0, 90) / 100) or 1
	local combo = pvp.combat and pvp.combat.Combo
	if type(combo) == "table" then
		local o = pvp.orig[combo]
		local gap = o and o.Gap and o.Gap.v or combo.Gap
		local rcv = o and o.Recover and o.Recover.v or combo.Recover
		if type(gap) == "number" then setField(combo, "Gap", f < 1, gap * f) end
		if type(rcv) == "number" then setField(combo, "Recover", f < 1, rcv * f) end
	end
	if pvp.styles and (f < 1 or next(pvp.styleDb)) then
		for _, ms in ipairs(pvp.styles:GetChildren()) do
			if ms:IsA("ModuleScript") then
				local rec2 = pvp.styleDb[ms]
				if rec2 == nil and f < 1 then
					local m = gameRequire(ms)
					local db = type(m) == "table" and m.AttackDb
					rec2 = type(db) == "table" and { db = db, orig = table.clone(db) } or false
					pvp.styleDb[ms] = rec2
				end
				if rec2 then
					for k, v in next, rec2.orig do
						if type(v) == "number" then rec2.db[k] = v * f end
					end
				end
			end
		end
		if f >= 1 then pvp.styleDb = {} end
	end
	-- 5 silent aim
	local wantSilent = cfg.silentAim and not off and Weapons
	if wantSilent and not pvp.originWrap then
		local orig = Weapons.GetOrigin
		if type(orig) == "function" then
			pvp.originOrig = orig
			pvp.originWrap = function(self, kind, char, camCF, range, ...)
				if state.alive and cfg.silentAim and typeof(camCF) == "CFrame" then
					-- GetOrigin runs every frame while aiming (log 11:04:52-11:05:01, ~20/s),
					-- so retarget once per 0.25s and stick to the chosen target; this stops
					-- crowd flicker (exophobia -> manute527 -> exophobia within 1s).
					local now = os.clock()
					local part = pvp.silentPart
					local hum = part and part.Parent and part.Parent:FindFirstChildOfClass("Humanoid")
					if not (hum and hum.Health > 0 and part:IsDescendantOf(workspace)) or now >= (pvp.silentNext or 0) then
						local ok, pick = pcall(pickTarget)
						pick = ok and pick or nil
						-- .25: keep the locked part while the same character stays picked; the
						-- visibility ray flipped HRP/Head/Torso on one target (log 19:41:31-34).
						local same = pick and part and hum and hum.Health > 0 and pick.Parent == part.Parent
						if not same and (pick or not (hum and hum.Health > 0)) then part = pick end
						pvp.silentNext = now + 0.25
					end
					if part ~= pvp.silentPart then
						pvp.silentPart = part
						if part then pvpLog("silent %s target %s.%s", tostring(kind), part.Parent.Name, part.Name) end
					end
					if part then camCF = CFrame.lookAt(camCF.Position, part.Position) end
				end
				return orig(self, kind, char, camCF, range, ...)
			end
			Weapons.GetOrigin = pvp.originWrap
			pvpLog("silent aim installed")
		end
	elseif not wantSilent and pvp.originWrap then
		if Weapons and Weapons.GetOrigin == pvp.originWrap then Weapons.GetOrigin = pvp.originOrig end
		pvp.originWrap, pvp.originOrig = nil, nil
		pvpLog("silent aim removed")
	end
	-- 7 melee aim. Each swing sends Attack:Fire(index, ServerTimeNow, Camera.CFrame)
	-- (0190.lua:254); camera writes snap back (softAimStep note), so rewrite the CFrame
	-- argument on the AttackService table. The swing closure reads it through the
	-- upvalue u12 = Knit.GetService("AttackService") (0190.lua:597), a shared cached
	-- table, so replacing its Attack field reaches every swing. (.18 scanned the
	-- wrong function's upvalues: log 11:15:32 "layout mismatch".)
	local wantMelee = (cfg.meleeAim or cfg.autoBlock or cfg.silentAim) and not off and AttackService
	if wantMelee and not pvp.meleeNet then
		for i, v in ipairs({ AttackService }) do
			if type(v) == "table" and v.Attack ~= nil and type(v.Attack.Fire) == "function" then
				local real = v.Attack
				pvp.meleeNet, pvp.meleeReal = v, real
				pvp.meleeProxy = setmetatable({
					Fire = function(_, idx, t, camCF, ...)
						local S = pvp.stats
						local now = os.clock()
						if S then
							S.swings += 1
							local g = pvp.lastSwing and now - pvp.lastSwing
							if g and g < 1 then S.gapSum += g; S.gapN += 1 end
						end
						pvp.lastSwing = now
						if cfg.meleeAim and typeof(camCF) == "CFrame" then
							local me = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
							-- .25: score distance plus aim angle and stick to the last target; the
							-- nearest-only pick jumped to bystanders and 15-stud swings (log 19:26:35).
							local best, bd, bs = nil, 0, math.huge
							for _, p in ipairs(Players:GetPlayers()) do
								local ch = p ~= LP and p.Character
								local h = ch and ch:FindFirstChildOfClass("Humanoid")
								local r = ch and ch:FindFirstChild("HumanoidRootPart")
								if me and r and h and h.Health > 0 then
									local d = (r.Position - me.Position).Magnitude
									if d <= cfg.meleeRange then
										local dir = r.Position - camCF.Position
										local dot = dir.Magnitude > 0 and camCF.LookVector:Dot(dir.Unit) or 1
										local s = d + (1 - dot) * 6
										if ch == pvp.meleeTarget and now - (pvp.meleeAt or 0) < 1.5 then s -= 3 end
										if s < bs then best, bd, bs = r, d, s end
									end
								end
							end
							if best then
								pvp.meleeTarget, pvp.meleeAt = best.Parent, now
								camCF = CFrame.lookAt(camCF.Position, best.Position)
								pvpLog("melee swing %s -> %s %.1f studs", tostring(idx), best.Parent.Name, bd)
							end
						end
						return real:Fire(idx, t, camCF, ...)
					end,
				}, { __index = real })
				v.Attack = pvp.meleeProxy
				pvpLog("melee aim installed (upvalue %d)", i)
				break
			end
		end
		if not pvp.meleeNet and not pvp.meleeWarned then
			pvp.meleeWarned = true
			Log.warn("pvp: melee aim layout mismatch; not installed")
		end
	elseif not wantMelee and pvp.meleeNet then
		if pvp.meleeNet.Attack == pvp.meleeProxy then pvp.meleeNet.Attack = pvp.meleeReal end
		pvp.meleeNet, pvp.meleeReal, pvp.meleeProxy = nil, nil, nil
		pvpLog("melee aim removed")
	end
	if off then
		for _, c in ipairs(pvp.blockConns) do pcall(function() c:Disconnect() end) end
		pvp.blockConns, pvp.blockWatched = {}, nil
	end
end

-- 6 auto block: event-driven on enemy AnimationPlayed; blocks for 0.45s when a nearby
-- enemy facing us starts an Action-priority track. Track names are logged to refine.
local IGNORE_ANIM = { walk = true, run = true, idle = true, jump = true, fall = true, climb = true, sit = true }
-- v2 (build .17), from the 11:03-11:05 log: combos broke through because each block
-- dropped after a fixed 0.45s with a 0.6s re-trigger lockout, and Block() calls StopAim
-- (0190.lua:340-342), so blocking cancelled our own shotgun aim. Now: hold block until
-- the threatening track ends (+0.15s, max 1.5s), extend on every new threat, and never
-- block while aiming/holding a sidearm. Hits taken are logged with block state as proof.
local function blockReleaser(ctrl)
	if pvp.releasing then return end
	pvp.releasing = true
	task.spawn(function()
		while os.clock() < (pvp.holdUntil or 0) and state.alive do task.wait(0.03) end
		pvp.releasing = false
		if pvp.autoBlocking and not UserInputService:IsKeyDown(Enum.KeyCode.F) then ctrl.KeepBlocking = false end
		pvp.autoBlocking = false
	end)
end
-- .25: log why a threat did not block (on change, max once per 2s). Build .24 blocked
-- 0 of 181 hits with no reason recorded (log 19:18-19:41).
local function noteBlockSkip(enemy, why)
	local now = os.clock()
	if why == pvp.lastSkip and now - (pvp.lastSkipAt or 0) < 2 then return end
	pvp.lastSkip, pvp.lastSkipAt = why, now
	pvpLog("block skip %s vs %s", why, enemy.Name)
end
local function triggerBlock(enemy, track, dist)
	local ctrl = AttackController
	if not (ctrl and type(ctrl.Block) == "function") then return end
	if UserInputService:IsKeyDown(Enum.KeyCode.F) then return end
	local st = MovementController and MovementController.States
	if st and st.Aiming then return noteBlockSkip(enemy, "aiming") end
	if st and st.RidingHorse then return noteBlockSkip(enemy, "riding") end
	local now = os.clock()
	local len = (track.Length and track.Length > 0) and track.Length or 0.6
	pvp.holdUntil = math.max(pvp.holdUntil or 0, now + math.min(len + 0.15, 1.5))
	pvp.lastThreat = { name = enemy.Name, id = track.Animation and track.Animation.AnimationId or "?", at = now }
	if ctrl.KeepAttacking then
		-- .25: hits landed mid-combo because attacking always skipped the block;
		-- a threat within 8 studs now interrupts the swing.
		if not (cfg.blockInterrupt or (dist or math.huge) <= 8) then return noteBlockSkip(enemy, "attacking") end
		ctrl.KeepAttacking = false
	end
	if not pvp.autoBlocking and not ctrl.KeepBlocking then
		pvp.autoBlocking = true
		if pvp.stats then pvp.stats.blocks += 1 end
		pvpLog("block vs %s id=%s hold=%.2fs", enemy.Name, pvp.lastThreat.id, pvp.holdUntil - now)
		task.spawn(function()
			if setthreadidentity then pcall(setthreadidentity, 2) end
			local ok, err = pcall(ctrl.Block, ctrl)
			if not ok then pvpLog("block err %s", tostring(err)) end
		end)
	end
	blockReleaser(ctrl)
end
-- Proof telemetry: every hit we take, with whether the game had us blocking.
local function watchSelfDamage(char)
	local hum = char and char:WaitForChild("Humanoid", 10)
	if not hum then return end
	local last = hum.Health
	table.insert(state.conns, hum.HealthChanged:Connect(function(h)
		local d = last - h
		last = h
		if d <= 0 then return end
		local S = pvp.stats
		-- .25: ticks under 1.5 HP are damage over time, not blockable hits
		-- (log 19:22:47 had eight -0.5 ticks blamed on a 40s-old threat).
		if d < 1.5 then if S then S.chip += d end return end
		local blk = char:GetAttribute("CombatBlocking") == true
		if S then S.taken += d; S.hitsTaken += 1; if blk then S.hitsBlocked += 1 end end
		local t = pvp.lastThreat
		local ago = t and (os.clock() - t.at) or -1
		if ago > 2 then t, ago = nil, -1 end
		pvpLog("hit -%.1f hp=%.0f blocking=%s auto=%s threat=%s %s %.2fs ago", d, h,
			tostring(char:GetAttribute("CombatBlocking")), tostring(pvp.autoBlocking),
			t and t.name or "none", t and t.id or "", ago)
	end))
end
-- Proof telemetry: enemy HP drops near us, credited to our last swing/shot within 0.6s.
-- Shots are counted from LocalPlayer <Weapon>Loaded attributes dropping (0249.lua:1242-1255;
-- .24 watched the character, so shots stayed 0).
-- Another player's hit in that window can be miscredited; treat rates as estimates.
local function creditEnemyDamage(char, d)
	local S = pvp.stats
	local me = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
	local r = char:FindFirstChild("HumanoidRootPart")
	if not (S and me and r) then return end
	local now = os.clock()
	local dist = (r.Position - me.Position).Magnitude
	if pvp.lastSwing and now - pvp.lastSwing < 0.6 and dist < 20 then
		S.meleeHits += 1; S.dealt += d
	elseif pvp.lastShot and now - pvp.lastShot < 0.6 then
		S.shotHits += 1; S.dealt += d
	end
end
local function watchAmmo()
	local char = LP
	for _, a in ipairs({ "RevolverLoaded", "ShotgunLoaded", "NailLoaded", "SteelBallLoaded" }) do
		local last = char:GetAttribute(a)
		table.insert(state.conns, char:GetAttributeChangedSignal(a):Connect(function()
			local v = char:GetAttribute(a)
			if type(v) == "number" and type(last) == "number" and v < last and pvp.stats then
				pvp.stats.shots += 1
				pvp.lastShot = os.clock()
				if cfg.silentAim and pvp.silentPart then pvp.stats.silentShots += 1 end
			end
			last = v
		end))
	end
end
local function newStats()
	return { swings = 0, gapSum = 0, gapN = 0, meleeHits = 0, shots = 0, silentShots = 0, shotHits = 0,
		dealt = 0, taken = 0, chip = 0, hitsTaken = 0, hitsBlocked = 0, blocks = 0 }
end
local function flushStats()
	local S = pvp.stats
	if not S then return end
	pvp.stats = newStats()
	if S.swings + S.shots + S.hitsTaken == 0 then return end
	local pct = function(a, b) return b > 0 and string.format("%d%%", a / b * 100) or "-" end
	Log.info(string.format(
		"proof 30s: M1 swings=%d gap=%.2fs hits=%d (%s) fastM1=%s meleeAim=%s | shots=%d silent=%d hits=%d (%s) noRecoil=%s assist=%s | dealt=%.0f taken=%.0f chip=%.1f hitsTaken=%d blocked=%d (%s) autoBlocks=%d autoBlock=%s",
		S.swings, S.gapN > 0 and S.gapSum / S.gapN or 0, S.meleeHits, pct(S.meleeHits, S.swings),
		tostring(cfg.fastM1 and cfg.m1Speed or false), tostring(cfg.meleeAim),
		S.shots, S.silentShots, S.shotHits, pct(S.shotHits, S.shots), tostring(cfg.noRecoil), tostring(cfg.aimAssist),
		S.dealt, S.taken, S.chip, S.hitsTaken, S.hitsBlocked, pct(S.hitsBlocked, S.hitsTaken), S.blocks, tostring(cfg.autoBlock)))
end
local function watchEnemy(char)
	if not char then return end
	local hum = char:WaitForChild("Humanoid", 10)
	local animator = hum and hum:WaitForChild("Animator", 10)
	if not animator or not state.alive then return end
	local lastHp = hum.Health
	table.insert(state.conns, hum.HealthChanged:Connect(function(h)
		local d = lastHp - h
		lastHp = h
		if d > 0.5 then creditEnemyDamage(char, d) end
	end))
	local c = animator.AnimationPlayed:Connect(function(track)
		if not (cfg.autoBlock and state.alive) then return end
		-- Style anim modules (Assets.Animations.<Style>, e.g. 0097.lua) name every id.
		-- The 11:03 log blocked on Jump/RunB/DashR/Blocking/Stun2 ids; only Attack and
		-- Abilities are threats now. Unknown ids keep the old priority heuristic.
		local id = track.Animation and track.Animation.AnimationId or ""
		local kind = pvp.animKind and pvp.animKind[id]
		if kind then
			if kind ~= "Attack" and kind ~= "Abilities" then return end
		else
			if track.Priority.Value < Enum.AnimationPriority.Action.Value then return end
			local n = string.lower(track.Name)
			for k in next, IGNORE_ANIM do if string.find(n, k, 1, true) then return end end
		end
		local me = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
		local them = char:FindFirstChild("HumanoidRootPart")
		if not (me and them) then return end
		local off = me.Position - them.Position
		if off.Magnitude > cfg.blockRange then return end
		if off.Magnitude > 4 and them.CFrame.LookVector:Dot(off.Unit) < 0.3 then return end
		triggerBlock(char, track, off.Magnitude)
	end)
	table.insert(pvp.blockConns, c)
	table.insert(state.conns, c)
end
local function watchPlayer(p)
	if p == LP then return end
	table.insert(state.conns, p.CharacterAdded:Connect(function(ch) task.spawn(watchEnemy, ch) end))
	if p.Character then task.spawn(watchEnemy, p.Character) end
end
local function ensureBlockWatch()
	if pvp.blockWatched or not (cfg.autoBlock or cfg.meleeAim or cfg.fastM1 or cfg.silentAim or cfg.noRecoil or cfg.aimAssist) then return end
	pvp.blockWatched = true
	pvp.stats = newStats()
	pvp.animKind = {}
	local animRoot = ReplicatedStorage:FindFirstChild("Assets") and ReplicatedStorage.Assets:FindFirstChild("Animations")
	local nIds = 0
	for _, ms in ipairs(animRoot and animRoot:GetChildren() or {}) do
		local m = ms:IsA("ModuleScript") and gameRequire(ms)
		if type(m) == "table" then
			for cat, list in next, m do
				if type(list) == "table" then
					for _, e in next, list do
						local aid = type(e) == "table" and e[1] or e
						if type(aid) == "string" and not pvp.animKind[aid] then pvp.animKind[aid] = cat; nIds += 1 end
					end
				end
			end
		end
	end
	pvpLog("anim catalog %d ids", nIds)
	task.spawn(function()
		while state.alive and pvp.blockWatched do
			task.wait(30)
			pcall(flushStats)
		end
	end)
	watchAmmo()
	for _, p in ipairs(Players:GetPlayers()) do watchPlayer(p) end
	if LP.Character then task.spawn(watchSelfDamage, LP.Character) end
	table.insert(state.conns, LP.CharacterAdded:Connect(function(ch) task.spawn(watchSelfDamage, ch) end))
	table.insert(state.conns, Players.PlayerAdded:Connect(watchPlayer))
	pvpLog("auto block watching %d players", #Players:GetPlayers() - 1)
end

local function stopFeatures()
	pcall(applyAutoEnhance, true)
	pcall(applyPvp, true)
	releaseHorse(state.horse)
	state.horse = nil
	clearEsp()
	clearItems()
	clearSpawnMarks()
	applyDash(true)
	applySpeed(true)
	releaseSandmanSpeed()
	restoreCacti()
	if fovCircle then pcall(function() fovCircle:Remove() end) end
end

local destroy
destroy = function()
	if not state.alive then return true end
	local saved, saveError = flushConfig()
	if saved == false then return false, saveError end
	if state.shell then
		local ok, why = state.shell.destroy()
		if ok == false then return false, why end
	end
	state.alive = false
	stopFeatures()
	for _, c in ipairs(state.conns) do pcall(function() c:Disconnect() end) end
	visuals:Destroy()
	if G[GKEY] == state then G[GKEY] = nil end
	closeConfig()
	Log.info("unloaded " .. BUILD_VERSION)
	return true
end
state.destroy, state.build = destroy, BUILD_VERSION
G[GKEY] = state

connect(RunService.Heartbeat, function()
	if not state.alive then return end
	local ok, err = pcall(function()
		resolveGame()
		local h = bindHorse()
		if h then
			applyHorse(h)
			local mounted = h:IsMounted()
			-- Hits and explosions unseat the rider server-side; no client code does it.
			-- On an unseat the player did not request (no DismountSignal in the last 5s), ask the game's own remount path
			-- (HorseService:MountCalledHorse, used by _TryAutoMount at 1367.lua:292).
			-- Never during intermission, finish or lobby: the game unseats on purpose there
			-- (same gates as StaminaController.IsInTrain, 0250.lua:94).
			local map = workspace:FindFirstChild("Map")
			local racing = workspace:GetAttribute("RaceStarted") and not workspace:GetAttribute("MatchDone")
				and workspace:GetAttribute("TrainIntermission") == nil
				and not (LP.Character and LP.Character:GetAttribute("FinishPosition"))
				and not (map and map:GetAttribute("MapId") == "Lobby")
			if racing and state.wasMounted == h and not mounted and cfg.stayMounted and HorseService
				and os.clock() - (state.dismountAt or 0) > 5 and not state.remounting then
				state.remounting = true
				Log.info("involuntary dismount; remounting")
				task.spawn(function()
					-- .25: the game's own auto-mount waits out MovementController:NoAction()
					-- (1385.lua:288-296); .24 spammed mounts during stun and gave up (log 19:41:22).
					local tries, stunned = 0, 0
					for _ = 1, 40 do
						if not state.alive or h._Destroyed or h:IsMounted() or LP.Character == nil then break end
						local char = LP.Character
						local rv = char and char:FindFirstChild("IsRagdoll")
						if rv and rv.Value then rv.Value = false end
						local okNa, na = pcall(function() return MovementController and MovementController:NoAction() end)
						if okNa and na then
							stunned += 1
						else
							tries += 1
							pcall(function() HorseService:MountCalledHorse() end)
							if tries >= 15 then task.wait(0.3) break end
						end
						task.wait(0.3)
					end
					Log.info(string.format("remount %s tries=%d stunnedTicks=%d", h:IsMounted() and "ok" or "failed", tries, stunned))
					state.remounting = false
				end)
			end
			state.wasMounted = mounted and h or nil
			state.status = mounted and "Mounted" or "Horse ready"
		else
			state.status = "Waiting for horse"
		end
		applyCharacter()
		applySandmanSpeed(false)
		if state.sandmanActive then state.status = string.format("Sandman sprint x%.2f target", cfg.sandmanMult) end
		applyDash(false)
		applySpeed(false)
		applyAutoEnhance(false)
		applyClimbCd()
		applyPvp(false)
		ensureBlockWatch()
		if not state.warpWatch then state.warpWatch = true; startWarpReveal() end
	end)
	if not ok then state.status = "Error"; Log.warn(err) end
	if fovCircle then
		fovCircle.Visible = (cfg.softAim or cfg.silentAim) and cfg.showFov
		fovCircle.Radius = cfg.aimFov
		fovCircle.Position = UserInputService:GetMouseLocation()
	end
end)
-- ESP paints on its own thread: Heartbeat above calls game-module functions, which
-- strips this thread's CoreGui write capability (executor-quirks §9).
task.spawn(function()
	while state.alive do
		pcall(updateCacti)
		local okEsp, espErr = pcall(updateEsp)
		if not okEsp and espErr ~= state.espErr then state.espErr = espErr; Log.warn("esp: " .. tostring(espErr)) end
		local okItem, itemErr = pcall(updateItems)
		if not okItem and itemErr ~= state.itemErr then state.itemErr = itemErr; Log.warn("item esp: " .. tostring(itemErr)) end
		task.wait(0.2)
	end
end)
connect(CollectionService:GetInstanceAddedSignal("Cactus"), function(part)
	if state.alive and cactiOn then task.defer(pcall, setCactus, part, true) end
end)
connect(RunService.RenderStepped, function(dt)
	if not state.alive then return end
	local ok, err = pcall(softAimStep, dt)
	if not ok and err ~= state.aimErr then state.aimErr = err; Log.warn("soft aim: " .. tostring(err)) end
end)
connect(UserInputService.InputBegan, function(input, processed)
	if not processed and input.KeyCode == Enum.KeyCode.K then destroy() end
end)

-- HUB_UI_BEGIN
local Kit = HOST and HOST.ui or loadfile("../scripts/r3st_ui.lua")()
assert(Kit and Kit.SHELL_CONTRACT == "1", "R3ST shell contract mismatch")
local Shell
Shell = Kit.moduleShell({
	id = "bizarre-run", title = "A Bizarre Run", version = BUILD_VERSION,
	cfg = cfg, save = function() return saveConfig(true) end, conns = state.conns,
	tabs = { "Main" }, keep = { visuals },
	onUnload = function()
		local handle = getgenv()[GKEY]
		if handle and type(handle.destroy) == "function" then return handle.destroy() end
	end,
	onSettings = function() Shell.show("Main") end,
})
local W, H = Shell.W, Shell.host
local panel = Shell.root
state.shell = Shell
state.flush = function()
	local ok, why = flushConfig()
	if ok == false then return false, why end
	return Shell.W.flush()
end
local page = Shell.page("Main")
W.section(page, "Horse")
W.toggle(page, { label = "No crash / ragdoll", key = "noCrash",
	desc = "Wall crashes, cacti and long air time no longer throw you off the horse." })
W.toggle(page, { label = "Stay on horse", key = "stayMounted",
	desc = "Blocks the tired auto-dismount and remounts instantly after hits, shots or explosions knock you off." })
W.toggle(page, { label = "Infinite stamina / sprint", key = "infStamina",
	desc = "Horse and local on-foot stamina stay full. Server exhaustion still applies to Sandman/Dino." })
W.toggle(page, { label = "No slowdown", key = "noSlowdown",
	desc = "Clears ram, hit, zone and slow-mode penalties locally." })
W.toggle(page, { label = "Infinite boost", key = "infBoost",
	desc = "Keeps the horse boost speed on permanently." })
W.toggle(page, { label = "No boost cooldown", key = "noBoostCd",
	desc = "Horse boost is ready again as soon as the last one ends (no slipstream refill needed)." })
W.toggle(page, { label = "Riderless run", key = "riderlessRun",
	desc = "While you're off the horse, it keeps boosting and runs on by itself." })
W.toggle(page, { label = "Speed boost", key = "speedBoost" })
W.slider(page, { label = "Speed multiplier", key = "speedMult", min = 1, max = 3, step = 0.05,
	fmt = function(v) return string.format("x%.2f", v) end })
W.toggle(page, { label = "No jump cooldown", key = "noJumpCd",
	desc = "Horse jumps without the 2s wait; on-foot jumps never lose height from repeat jumping." })
W.section(page, "Sandman sprint")
W.toggle(page, { label = "Sandman speed boost", key = "sandmanSpeed",
	desc = "Faster actual sprint through the game's boost force. Hold sprint; ramps up normally. No extra boost remote." })
W.slider(page, { label = "Sprint multiplier", key = "sandmanMult", min = 1, max = 3, step = 0.1,
	fmt = function(v) return string.format("x%.1f", v) end })
W.section(page, "Dash")
W.toggle(page, { label = "Walk speed", key = "walkSpeed",
	desc = "Sets ordinary on-foot speed, not Sandman's special sprint. Use Sandman speed boost for that." })
W.slider(page, { label = "Speed", key = "walkSpeedVal", min = 16, max = 200, step = 1 })
W.toggle(page, { label = "Ignore ability slowdowns", key = "noAbilitySlow",
	desc = "Removes on-foot slowdown from your moves and from enemy hits/stuns. Slider sets how much." })
W.slider(page, { label = "Slowdown removed", key = "abilitySlowPct", min = 0, max = 100, step = 5,
	fmt = function(v) return string.format("%d%%", v) end })
W.toggle(page, { label = "No dash cooldown", key = "noDashCd" })
W.toggle(page, { label = "Dash boost", key = "dashBoost", desc = "Faster dashes that travel further. On foot only; the game blocks dashing while riding." })
W.slider(page, { label = "Dash multiplier", key = "dashMult", min = 1, max = 4, step = 0.1,
	fmt = function(v) return string.format("x%.1f", v) end })
W.section(page, "Revolver")
W.toggle(page, { label = "Soft aim", key = "softAim",
	desc = "Hold Left Alt: the camera pulls onto the player nearest your cursor inside the FOV circle. 100% is a hard lock." })
W.slider(page, { label = "Aim strength", key = "aimStrength", min = 1, max = 100, step = 1,
	fmt = function(v) return string.format("%d%%", v) end })
W.slider(page, { label = "FOV radius", key = "aimFov", min = 20, max = 600, step = 10,
	fmt = function(v) return string.format("%d px", v) end })
W.toggle(page, { label = "Aim at head", key = "aimHead", desc = "Off aims at the torso." })
W.toggle(page, { label = "No recoil", key = "noRecoil", desc = "Removes revolver camera kick and shake." })
W.toggle(page, { label = "Silent aim", key = "silentAim",
	desc = "Revolver/shotgun shots go to the target nearest your cursor (uses FOV and visible-only). Risky." })
W.toggle(page, { label = "Game aim assist", key = "aimAssist", desc = "Turns on the game's console aim assist for PC." })
W.slider(page, { label = "Assist strength", key = "assistStrength", min = 0.1, max = 1, step = 0.05,
	fmt = function(v) return string.format("%d%%", v * 100) end })
W.slider(page, { label = "Assist angle", key = "assistAngle", min = 5, max = 45, step = 1,
	fmt = function(v) return string.format("%d deg", v) end })
W.section(page, "Melee")
W.toggle(page, { label = "Melee aim", key = "meleeAim",
	desc = "Every punch is aimed at the nearest enemy in range. No key needed." })
W.slider(page, { label = "Melee aim range", key = "meleeRange", min = 5, max = 12, step = 1,
	fmt = function(v) return string.format("%d studs", v) end })
W.toggle(page, { label = "Auto block", key = "autoBlock",
	desc = "Blocks for 0.45s when a nearby enemy facing you starts an attack. Hold F overrides." })
W.toggle(page, { label = "Block cancels my combo", key = "blockInterrupt",
	desc = "Auto block stops your punches to block. Off: you keep attacking." })
W.slider(page, { label = "Block range", key = "blockRange", min = 5, max = 40, step = 1,
	fmt = function(v) return string.format("%d studs", v) end })
W.toggle(page, { label = "Visible targets only", key = "aimVisible",
	desc = "Skips players behind walls, since the game's own ray would hit the wall." })
W.toggle(page, { label = "Show FOV circle", key = "showFov" })
W.toggle(page, { label = "No climb cooldown", key = "noClimbCd",
	desc = "Wall climb, wall run and vault again right away (removes the 0.5-1.5s parkour lockout)." })
W.section(page, "Abilities")
W.toggle(page, { label = "Auto enhance", key = "autoEnhance",
	desc = "Gyro, Jojo, D4C: each move press also presses R when ready, so the move goes out enhanced. Logs timing for tuning." })
W.section(page, "Visuals")
W.toggle(page, { label = "Player ESP", key = "esp", desc = "Highlight, name, distance and finish place." })
W.toggle(page, { label = "See through Dimension Warp", key = "seeWarp",
	desc = "Everyone stays visible while you or others are in a warp." })
W.toggle(page, { label = "Item ESP", key = "itemEsp",
	desc = "Every spawned item at any distance: Rokakaka, steel balls, Saint parts/arrows, quest pickups." })
W.toggle(page, { label = "Show item spawn points", key = "itemSpawns",
	desc = "Grey labels on every known item spawn spot, so you can check them quickly." })
W.statusRow(page, function()
	return "Status: " .. state.status .. (state.lastTarget and ("  •  Last target: " .. state.lastTarget) or "")
end)

page.CanvasSize = UDim2.fromOffset(0, W.height(page))

Shell.ready()
-- HUB_UI_END
H.hideBind(function() panel.Visible = not panel.Visible end)
saveConfig()
Log.info(string.format("boot %s hosted=%s sandmanSpeed=%s sandmanMult=x%.2f",
	BUILD_VERSION, tostring(H.hosted), tostring(cfg.sandmanSpeed), cfg.sandmanMult))
