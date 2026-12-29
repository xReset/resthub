-- Shared Hub shell v2026-12-29.2 (2026-12-29)
--------------------------------------------------------------------------
-- bloxstrike_esp.lua -- BloxStrike ESP + soft aim, drawn with the R3ST kit.
-- PlaceId 114234929420007  universe 7633926880  ([TRADEUPS] BloxStrike)
--
-- POSTURE (rodev S5.6)
--   Rung 1-2 only. Every instance this creates is client-spawned and lives
--   under gethui(); nothing is parented into a character, no remote is fired,
--   no game module is required or hooked.
--   Server sees: nothing from the ESP. Soft aim fires no remote of its own --
--   it moves the mouse, so the only thing that reaches the server is the
--   Direction on a shot the player themselves took (0119.lua:1268 sends
--   `Direction = CurrentCamera.CFrame.LookVector`).
--
-- WHY mousemoverel AND NOT a CurrentCamera write (this is the whole design):
--   0124.lua CameraController.updateCamera reads the camera position, writes
--   its own CFrame, and if the position moved >= 0.5 studs it spams every
--   ReplicatedStorage RemoteEvent with junk, calls LocalPlayer:Remove() and
--   Kick("Skibidi Toilet?") -- 0124.lua:415-429. mousemoverel feeds the game's
--   own camera input instead: position never changes, the game's internal
--   angles genuinely update, and there is no snap-back when the aim releases.
--
-- THE 2026-08-09 DUMP IS STALE ON THE RIG LAYOUT. Live probe 2026-09-02
-- (logs/bx_probe.txt, logs/bx_probe2.txt) vs what characters.txt claims:
--   dump says                          live says
--   Workspace.Characters.<Team>.<Name>  Workspace.Characters.<Name>, flat --
--                                       the team folders exist and are EMPTY
--   Humanoid.Health                     NO Humanoid at all; model @Health /
--                                       @MaxHealth, AnimationController in its
--                                       place
--   (nothing)                           liveness is the model's @Dead; a dead
--                                       rig moves to Workspace.Debris and
--                                       Player.Character goes nil
-- Requiring a Humanoid is what made chams draw nothing: every rig failed the
-- target test silently. Re-dump this game before the next behaviour change.
--
-- Facts that DID hold:
--   * Teams service is EMPTY (teams.txt) -- team is the Player @Team attribute,
--     "Counter-Terrorists" / "Terrorists" (players.txt:18).
--   * R15 aim parts Head / UpperTorso / HumanoidRootPart, all present live.
--   * The game parents its own Highlight (named "Highlight", Enabled=false)
--     under some rigs. Never mutate it; ours lives in our own gethui folder.
--   * 0943.lua:224-228 and 0181.lua:225-231 walk the CALL STACK with getfenv
--     and blank their return if any caller env has getgenv/hookfunction. We
--     never call a game module, so we never enter those stacks.
--   * 0001.lua kicks on a hitbox-size probe -- we add no BasePart to any
--     character, ever. Highlight uses Adornee only, never reparenting.
--   * anticheat_profile.txt lists no Highlight/Billboard scanner and no
--     LogService.GetLogHistory reader; we still log to file only.
--------------------------------------------------------------------------

-- 2026-09-03 DUMP (2026-09-02T09-37-37Z) replaces the stale 2026-08-09 one and
-- confirms the live layout above. The game's OWN enemy test is now copied
-- exactly instead of approximated:
--   0073.lua:161 isPlayerCharacter  -> @CharacterType == "PlayerCustomCharacter"
--                                      AND FindFirstChild("HumanoidRootPart")
--   0073.lua:177 isAliveCharacter   -> IsDescendantOf(workspace) and @Dead==false
--                                      and @Health > 0
--   0125.lua:148 isEnemyValid       -> both @Team in {Terrorists,
--                                      Counter-Terrorists}; Deathmatch => all
--                                      enemies; otherwise teams differ
-- Why some rigs had no cham (all three are in the 2026-09-02 dump):
--   * A rig whose Player has no @Team yet -- joining, switching, spectating --
--     failed `not lt or not pt` and was dropped for good. The map config gives
--     each team a distinct rig model (0351.lua:18 Characters = {CT="IDF",
--     T="Anarchist"}), so @CharacterName differing from OUR rig's is a second,
--     map-independent enemy signal. Fail open on team, never closed.
--   * `__PreparedRagdoll_<name>` corpses sit in Workspace.Characters with
--     @Health=100 and @Dead=false (tree lines 5213+). They are not the live rig
--     and are excluded by @ClientRagdoll / @PreparedRagdoll.
--   * Chams were culled at `maxDist` (500) with the healthbars. A cham has no
--     screen cost at range; only the billboard does. maxDist is a healthbar
--     setting now.
-- Chams are also opaque and win outright: 8 of 9 rigs carry the game's own
-- Highlight (0043.lua CharacterHighlight, `Instance.new("Highlight", char)`),
-- and two Highlights on one adornee is undefined in Roblox -- ours is the one
-- that can lose. We disable theirs while ours is up and restore it on unload.
-- A client property write on a replicated instance does not replicate (rung 3).
-- 2026-09-03.2 -- why some players never drew at all. Evidence, not theory:
-- logs/bx_mismatch.txt ends with `player list not in Characters: shalavav9
-- team=nil charParent=Workspace` -- an alive, on-screen player whose rig is
-- parented to Workspace ROOT, not Workspace.Characters. The sweep only walked
-- the folder, so that player had no cham, no bar and could not be aimed at, for
-- the whole round. A mid-round joiner lands there before the game reparents it.
-- Three closed gates stacked on the same player, all now opened:
--   * the rig source is Players:GetPlayers().Character UNIONED with the folder
--     walk, deduped by model -- whichever finds them first wins;
--   * `isEnemy` failed CLOSED on an unknown @Team (`not lt or not pt` ->
--     false) while its own comment claimed it failed open. The first player on
--     a team nobody else occupies yet has no @Team and no CharacterName map
--     entry, so they were dropped. Unknown team is now an enemy;
--   * `@CharacterType == "PlayerCustomCharacter"` is a publish-order race on a
--     fresh model, and irrelevant for a rig we reached through a Player
--     object. It is skipped for player-sourced rigs and allowed to be nil.
-- Cost of failing open: a teammate may be outlined for the sweep or two before
-- @Team replicates. rodev S5.4b -- widen the net, never narrow one.
-- 2026-12-29.2 -- skins rebuilt: one click wears it, pictures are back, gloves work,
-- SMGs and heavies are listed, knives sound right, taking a skin off is instant.
local BUILD_VERSION = "2026-12-29.2"
local GKEY = "__BX_ESP"
local EXPECTED_PLACE = 114234929420007
local EXPECTED_GAME = 7633926880
if game.GameId ~= EXPECTED_GAME and game.PlaceId ~= EXPECTED_PLACE then return end

local G = (getgenv and getgenv()) or _G
if type(G) ~= "table" then G = _G end
if type(G[GKEY]) == "table" and type(G[GKEY].destroy) == "function" then
	pcall(G[GKEY].destroy)
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreGui = game:GetService("CoreGui")
if type(cloneref) == "function" then
	local ok, copy = pcall(cloneref, CoreGui)
	if ok then CoreGui = copy end
end

local LP = Players.LocalPlayer
local RNG = Random.new()
local HOST = type(G.__R3ST_HOST) == "table" and G.__R3ST_HOST or nil
local CONFIG_FILE = "bloxstrike_esp_config.json"

local function fallbackLog(message)
	pcall(function()
		local path = "logs/bloxstrike_esp.log"
		local old = (isfile and isfile(path) and readfile(path)) or ""
		writefile(path, old .. os.date("[%Y-%m-%d %H:%M:%S] ") .. tostring(message) .. "\n")
	end)
end
local Log = { info = fallbackLog }
-- print = false is NOT cosmetic. log.lua defaults alsoPrint = true, so every
-- line also costs a print()/warn() -- a LogService entry and a console redraw
-- on the main thread. At the rate the soft-aim note used to write, that alone
-- visibly dropped the user's FPS. It is also the AGENTS.md rule: print/warn
-- reach LogService.MessageOut, which the game can read.
pcall(function() Log = loadfile("log.lua")()("bloxstrike_esp", { print = false }) end)

--------------------------------------------------------------------------
-- config
--------------------------------------------------------------------------

local defaults = {
	chams = true,
	healthbars = true,
	names = true,
	nameDist = true,
	espHz = 0.28,
	maxDist = 500,

	-- skins page
	wear = "Factory New",
	skinsV2 = false,       -- the old preset has been carried into picks

	softAim = false,
	aimFov = 8,
	aimStrength = 45,
	aimMaxStepPx = 22,
	aimPart = "Closest",   -- Closest | Head | Body
	aimWallCheck = true,
	aimRmbOnly = true,
	showAimFov = true,
}
local cfg = table.clone(defaults)
-- picks is a nested table, so it cannot ride the typeof() whitelist above.
cfg.picks = {}     -- the LIVE set: ["AK-47"] = { skin = } ; ["#melee"] = { name =, skin = }
cfg.presets = {}   -- old saved presets, kept on disk only
do
	local ok, raw = pcall(readfile, CONFIG_FILE)
	if ok then
		local ok2, saved = pcall(HttpService.JSONDecode, HttpService, raw)
		if ok2 and type(saved) == "table" then
			for key, fallback in next, defaults do
				if typeof(saved[key]) == typeof(fallback) then cfg[key] = saved[key] end
			end
			if type(saved.picks) == "table" then cfg.picks = saved.picks end
			if type(saved.presets) == "table" then cfg.presets = saved.presets end
			-- Presets are gone: the look you had loaded becomes your look, once.
			local preset = cfg.presets[saved.preset]
			if not cfg.skinsV2 and next(cfg.picks) == nil and type(preset) == "table"
				and type(preset.picks) == "table" then
				cfg.picks = preset.picks
				if type(preset.wear) == "string" then cfg.wear = preset.wear end
			end
		end
	end
end
cfg.skinsV2 = true
if cfg.aimPart ~= "Closest" and cfg.aimPart ~= "Head" and cfg.aimPart ~= "Body" then
	cfg.aimPart = "Closest"
end

-- CONFIG_WRITER_BEGIN
local ConfigKit = getgenv().__R3ST_HOST and getgenv().__R3ST_HOST.ui
if not ConfigKit then ConfigKit = loadfile("r3st_ui.lua")() end
local configOwner = ConfigKit.configWriter({delay = 0.5, write = function()

        local snapshot = cfg
        local ok, payload = pcall(HttpService.JSONEncode, HttpService, snapshot)
        if not ok then return false, payload end
        return pcall(writefile, CONFIG_FILE, payload)
end})
local saveConfig, flushConfig, closeConfig = configOwner.save, configOwner.flush, configOwner.close
-- CONFIG_WRITER_END
local S = {
	alive = true,
	conns = {},
	live = {},
	esp = {},          -- char -> { hl, bb, fill, conn }
	rivals = {},       -- the game's own Highlight -> its original Enabled
	folder = nil,
	folderName = nil,
	fovDraw = nil,
	stickyChar = nil,
	stickyUntil = 0,
	skips = {},        -- player-backed rigs this sweep refused, with the reason
	hlTotal = 0,       -- Highlights alive in Workspace; 31 is the render ceiling
	blindAt = nil,     -- when every alive rig started looking friendly
	blindLogAt = 0,
	missedLogAt = 0,
	schema = nil,      -- decoded AvaiableSkins catalog: [weapon][skin] = info
	page = "ESP",
	aimNote = "idle",
	aimNoteKey = nil,
	aimNoteAt = 0,
	targets = 0,
	moves = 0,
}

local COL = {
	-- Aggressive: a solid body fill and a hard white edge, readable through a
	-- wall at any range. Client-local render state -- nothing here replicates.
	enemyFill = Color3.fromRGB(255, 40, 40),
	enemyOut = Color3.fromRGB(255, 255, 255),
	hpHi = Color3.fromRGB(70, 210, 90),
	hpLo = Color3.fromRGB(210, 60, 60),
	nameText = Color3.fromRGB(255, 255, 255),
}
local CHAM_FILL_T = 0.15   -- near-solid; 0.65 was a tint you could lose in a wall
local CHAM_OUT_T = 0

local function connect(signal, fn)
	local c = signal:Connect(fn)
	S.conns[#S.conns + 1] = c
	return c
end

local function blandName(prefix)
	return prefix .. string.format("%04x", RNG:NextInteger(0, 65535))
end

-- THE CHAMS BUG, 2026-09-03.24. This used to return `gethui()`, and under
-- Potassium `gethui()` is Roblox's **RobloxGui, which is a ScreenGui**
-- (rodev S5.4 says so, and the live probe confirmed
-- `parent=CoreGui.RobloxGui.UI5118`). A Highlight inside a ScreenGui does not
-- render. A BillboardGui inside one does -- which is exactly why the name tags
-- appeared over players who had no outline, from the same folder, on the same
-- adornee, with `Enabled = true` and the right `Adornee` on every probe.
--
-- Proven, not reasoned: three controls on one live enemy rig, 2026-09-03 --
-- a Highlight parented to Workspace (green), a Highlight parented into the rig
-- (blue) and a BoxHandleAdornment (magenta) ALL rendered, while ours in the
-- gethui() folder rendered nothing. The instance was never the problem; its
-- parent was.
--
-- So: the cloned CoreGui, which is where a dedicated HUD layer belongs
-- (rodev S5.4, "beside it under cloned CoreGui"). Nothing is parented
-- into a rig -- 0001.lua kicks on a hitbox-size probe -- and this costs no
-- detection surface here: both CLIENT INSPECTION hits in anticheat_deep.txt are
-- Shared.Raycast caller-env tests (1047:408, 1047:513), not CoreGui walks.
local function espParent()
	return CoreGui
end

local function ensureFolder()
	if S.folder and S.folder.Parent then return S.folder end
	local parent = espParent()
	if S.folderName then
		local old = parent:FindFirstChild(S.folderName)
		if old then old:Destroy() end
	end
	S.folderName = blandName("UI")
	local f = Instance.new("Folder")
	f.Name = S.folderName
	f.Parent = parent
	S.folder = f
	return f
end

--------------------------------------------------------------------------
-- targeting -- shared by ESP and soft aim
--------------------------------------------------------------------------

local function myTeam()
	return LP:GetAttribute("Team")
end

-- LIVE-VERIFIED 2026-09-02, and it contradicts the 2026-08-09 dump on both
-- points that matter (logs/bx_probe.txt, logs/bx_probe2.txt):
--   * There is NO Humanoid on a player rig any more -- an AnticheatController
--     sits there instead, and health is `@Health` / `@MaxHealth` ON THE MODEL.
--     characters.txt still claims `hp=100 (Humanoid.Health)`; that is stale, and
--     requiring a Humanoid is what made every rig fail this test and drew
--     nothing at all.
--   * Liveness is the model's own `@Dead` boolean.
local function healthOf(char)
	local hp = char:GetAttribute("Health")
	local max = char:GetAttribute("MaxHealth")
	if type(hp) ~= "number" or type(max) ~= "number" or max <= 0 then return nil end
	return hp, max
end

-- 0073.lua:161 isPlayerCharacter, minus the ragdoll corpses that share every
-- attribute with a live rig. Debris and the __PreparedRagdoll_ clones are the
-- only Models in Characters that are not somebody's body.
-- `trusted` means we reached this model through a Player object, so it IS
-- somebody's body by definition and the CharacterType test only adds a race.
-- Returns false plus the REASON, so a rig this drops can be named in the log
-- instead of vanishing silently. Every "some people don't appear" report so far
-- has been one of these gates firing with nothing written down.
local function isLiveRig(char, trusted)
	if not char:IsA("Model") or not char.Parent then return false, "not a parented Model" end
	local ct = char:GetAttribute("CharacterType")
	-- nil = the model has not published its attributes yet (fresh spawn).
	if not trusted and ct ~= nil and ct ~= "PlayerCustomCharacter" then
		return false, "CharacterType=" .. tostring(ct)
	end
	if char:GetAttribute("ClientRagdoll") or char:GetAttribute("PreparedRagdoll") then
		return false, "ragdoll attribute"
	end
	if string.sub(char.Name, 1, 2) == "__" then return false, "__ corpse clone" end
	-- A HumanoidRootPart is the game's own test (0073.lua:161), but a rig that is
	-- still assembling has a Head first. Requiring HRP alone is a blind spot the
	-- 2026-09-03 telemetry pass shared with this function, so either part counts
	-- and the Highlight adorns the MODEL regardless (rodev S5.4b).
	if char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Head") then
		return true
	end
	return false, "no HumanoidRootPart and no Head"
end

-- 0073.lua:177, widened by one step: the game requires @Dead == false, we only
-- reject @Dead == true. A rig that has not published the attribute yet is drawn
-- rather than dropped (rodev S5.4b -- widen the net, never narrow one).
local function isAlive(char)
	if char:GetAttribute("Dead") == true then return false end
	local hp = healthOf(char)
	return hp == nil or hp > 0
end

-- 0125.lua:148 isEnemyValid, with the fallback that fixes the missing chams.
-- The @Team attribute answers first, because it is what the game itself trusts.
-- When a rig's player has no team yet -- joining, switching, spectating -- the
-- rig MODEL answers instead: the map config hands each team one @CharacterName
-- (0351.lua:18), so a name seen on a known-team rig identifies the team of every
-- other rig wearing it. `model` is that map, rebuilt per sweep from the rigs that
-- do have a team, which costs nothing and needs no per-map table.
-- 0125.lua:148 isEnemyValid, plus the two corrections a live session forced.
--
-- @Team ALONE IS NOT TRUSTWORTHY ACROSS A SIDE SWAP. Measured 2026-09-03: at
-- 15:18 Pricyscarf read @Team=Terrorists; at 15:19, after the halftime swap,
-- the same player read Counter-Terrorists -- as did every other alive rig AND
-- us. For that window every enemy classifies as a teammate and the ESP draws
-- nothing at all, while every per-rig diagnostic still reports correct values.
-- That is the "someone got through without chams" report, and no per-rig audit
-- can catch it because no per-rig fact is wrong.
--
-- So the RIG MODEL answers first where it can. The map config gives each side a
-- distinct model (0351.lua:18 Characters = {CT="IDF", T="Anarchist"}), and that
-- is replicated on the rig itself as @CharacterName, so it cannot skew relative
-- to a Player attribute the way two attributes can skew relative to each other.
--
-- 2026-09-03.23 -- THE INVERSION HOLE. `ourModel` used to fall back to "the
-- @CharacterName of any rig whose player shares our @Team" whenever our own rig
-- did not publish one -- which is exactly the window where @Team is skewed
-- (halftime swap, or our own rig gone while we are dead: LP.Character is nil,
-- so ourModel is nil EVERY time we die). Pick a rig off a skewed @Team and
-- ourModel becomes the ENEMY's model: every enemy then reads cn == ourModel, is
-- classified a friend, `reliable` comes back TRUE, the TEAM DATA BLIND failsafe
-- is suppressed, and the ESP silently outlines our own team instead. No per-rig
-- diagnostic is wrong in that state and no log line fires -- the exact shape of
-- "the chams do not apply to everyone".
--
-- A verdict is now only `reliable` when ourModel came from OUR OWN rig AND our
-- rig's model agrees with our @Team. Anything derived from another rig's @Team
-- is a guess, is labelled a guess, and lets the failsafe draw every body.
local function isEnemy(plr, char, model, ourModel, ourModelTrusted)
	if Workspace:GetAttribute("Gamemode") == "Deathmatch" then return true end

	local cn = char:GetAttribute("CharacterName")
	if ourModel and ourModel ~= "" and type(cn) == "string" and cn ~= "" then
		-- second return: reliable ONLY if we know which model is ours first-hand
		return cn ~= ourModel, ourModelTrusted == true
	end

	local lt = myTeam()
	local pt = plr and plr:GetAttribute("Team")
	if not pt then
		pt = cn and model[cn] or nil
	end
	-- Fail OPEN: a rig whose side we cannot name is drawn, never dropped.
	if not lt or not pt then return true, false end
	return lt ~= pt, false
end

-- Rigs are FLAT children of Workspace.Characters. The Terrorists /
-- Counter-Terrorists / Hostages subfolders the dump describes still exist but
-- are empty (children=0), and a dead player's model is moved to
-- Workspace.Debris -- so the Characters folder is itself the liveness filter.
-- Walking the folder beats Players:GetPlayers(), because Player.Character goes
-- nil the moment someone dies while their rig is still on screen.
local function enemyRigs()
	local out = {}
	local root = Workspace:FindFirstChild("Characters")

	-- Pass 1 collects every live rig and learns the CharacterName -> team map
	-- from the rigs whose player already carries a @Team.
	local rigs, model, seen = {}, {}, {}
	table.clear(S.skips)
	local function take(char, trusted, known)
		if not char or seen[char] then return end
		if char == LP.Character then return end
		local live, why = isLiveRig(char, trusted)
		if not live or not isAlive(char) then
			-- Only worth a line if a real Player is behind it. A map prop failing
			-- these gates is the gate working; a PLAYER failing them is the bug
			-- class this whole file keeps re-learning.
			local p = known or Players:GetPlayerFromCharacter(char) or Players:FindFirstChild(char.Name)
			if p and p ~= LP then
				S.skips[#S.skips + 1] = string.format("%s(%s)", char.Name,
					why or ("dead=" .. tostring(char:GetAttribute("Dead")) .. " hp=" .. tostring(char:GetAttribute("Health"))))
			end
			return
		end
		-- The game links by Players:GetPlayerFromCharacter (0073.lua:115); the name
		-- lookup is the same link and still resolves while Player.Character is nil.
		local plr = known or Players:GetPlayerFromCharacter(char) or Players:FindFirstChild(char.Name)
		if plr == LP then return end
		seen[char] = true
		rigs[#rigs + 1] = { player = plr, char = char }
		local cn, team = char:GetAttribute("CharacterName"), plr and plr:GetAttribute("Team")
		if cn and team then model[cn] = team end
	end

	-- Pass 1a: every Player's own Character, wherever it is parented. A rig sits
	-- under Workspace ROOT for the first moments of a mid-round spawn and the
	-- folder walk below never sees it (logs/bx_mismatch.txt).
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LP then take(plr.Character, true, plr) end
	end

	-- Pass 1b: the Characters folder, which still holds rigs whose
	-- Player.Character has gone nil.
	for _, child in ipairs(root and root:GetChildren() or {}) do
		if child:IsA("Folder") then
			-- kept for the layout the dump describes, in case it comes back
			if child.Name ~= "Hostages" then
				for _, char in ipairs(child:GetChildren()) do take(char) end
			end
		else
			take(child)
		end
	end

	-- OUR side, and how much we trust it.
	--
	-- First-hand: our own rig's @CharacterName. Trusted only when it does not
	-- contradict our own @Team -- `model` maps CharacterName -> the team its
	-- wearers carry, so if our rig says "Anarchist" while the rigs wearing
	-- Anarchist are on the other @Team, the two attributes have skewed and
	-- neither can name our side. That contradiction used to be invisible.
	--
	-- Second-hand: another rig sharing our @Team. Kept, because it is better
	-- than nothing while we are dead (LP.Character is nil then) -- but NEVER
	-- trusted, so a skewed @Team can no longer invert the whole ESP silently.
	local lt = myTeam()
	local ourModel = LP.Character and LP.Character:GetAttribute("CharacterName")
	local ourModelTrusted = false
	if type(ourModel) == "string" and ourModel ~= "" then
		local learned = model[ourModel]
		ourModelTrusted = (lt == nil) or (learned == nil) or (learned == lt)
	else
		ourModel = nil
		for _, rec in ipairs(rigs) do
			local pt = rec.player and rec.player:GetAttribute("Team")
			local cn = rec.char:GetAttribute("CharacterName")
			if lt and pt == lt and type(cn) == "string" and cn ~= "" then ourModel = cn; break end
		end
	end
	S.ourModel, S.ourModelTrusted = ourModel, ourModelTrusted

	local allReliable = true
	for _, rec in ipairs(rigs) do
		local enemy, reliable = isEnemy(rec.player, rec.char, model, ourModel, ourModelTrusted)
		if not reliable then allReliable = false end
		if enemy then out[#out + 1] = rec end
	end

	-- FAILSAFE. If bodies are on the field and we classified every one of them
	-- as a friend, the classification is wrong -- a real round always has an
	-- enemy alive somewhere. Drawing a teammate for a few seconds costs nothing;
	-- drawing nothing is the bug the user keeps reporting. Widen the net, never
	-- narrow a working one (rodev S5.4b).
	-- FAILSAFE -- and note what it does NOT fire on.
	-- It used to trigger whenever we drew nothing while bodies were alive, on
	-- the assumption that a live round always has an enemy in it. That is false:
	-- a dead player's rig moves to Workspace.Debris, so once your side wipes
	-- theirs every remaining alive rig really is a teammate, and the failsafe
	-- then outlined them (measured 15:39, "all classified friendly ...
	-- ourModel=IDF" -- the report of a teammate being chammed).
	-- It now fires only when the classification was UNRELIABLE, i.e. at least
	-- one rig had to fall back to @Team because the rig model could not answer.
	-- Reliable-and-empty means the enemies are simply dead.
	if #out == 0 and #rigs > 0 and not allReliable then
		if not S.blindAt then S.blindAt = os.clock() end
		if os.clock() - S.blindAt > 1.5 then
			for _, rec in ipairs(rigs) do out[#out + 1] = rec end
			if os.clock() - (S.blindLogAt or 0) > 5 then
				S.blindLogAt = os.clock()
				Log.info(string.format("TEAM DATA BLIND: %d alive rig(s), all classified friendly (myTeam=%s ourModel=%s) -- drawing every body until it resolves",
					#rigs, tostring(myTeam()), tostring(ourModel)))
			end
		end
	else
		S.blindAt = nil
	end
	return out
end

--------------------------------------------------------------------------
-- ESP
--------------------------------------------------------------------------

-- 0043.lua CharacterHighlight parents a Highlight INTO each rig (8 of 9 live
-- rigs in the 2026-09-02 dump carry one). Two Highlights on one adornee is
-- undefined in Roblox and ours is the one that can lose, which is exactly the
-- "healthbar but no outline" asymmetry. Disabling theirs is a client property
-- write on a replicated instance: it does not replicate, and 0043's own
-- UpdateState only writes when ITS cached IsEnabled disagrees, so it does not
-- fight us frame by frame. Originals are restored on unload.
local function rivalHighlights(char, enabled)
	for _, d in ipairs(char:GetChildren()) do
		if d:IsA("Highlight") then
			if enabled == false then
				if S.rivals[d] == nil then S.rivals[d] = d.Enabled end
				d.Enabled = false
			elseif S.rivals[d] ~= nil then
				d.Enabled = S.rivals[d]
				S.rivals[d] = nil
			end
		end
	end
end

local function restoreRivals()
	for hl, was in pairs(S.rivals) do
		pcall(function() if hl.Parent then hl.Enabled = was end end)
	end
	table.clear(S.rivals)
end

local function clearEsp(char)
	local e = S.esp[char]
	if not e then return end
	pcall(rivalHighlights, char, true)
	if e.conn then pcall(function() e.conn:Disconnect() end) end
	if e.hl then pcall(function() e.hl:Destroy() end) end
	if e.bb then pcall(function() e.bb:Destroy() end) end
	if e.nb then pcall(function() e.nb:Destroy() end) end
	S.esp[char] = nil
end

local function wipeEsp()
	for char in pairs(S.esp) do clearEsp(char) end
	restoreRivals()
	if S.folder then pcall(function() S.folder:Destroy() end); S.folder = nil end
end

local function ensureEsp(char)
	local folder = ensureFolder()
	local e = S.esp[char]
	if not e then
		e = {}
		S.esp[char] = e
		-- No Humanoid means no Died signal; @Dead is the equivalent, and the
		-- sweep drops the rig anyway once it leaves Workspace.Characters.
		e.conn = char:GetAttributeChangedSignal("Dead"):Connect(function()
			if char:GetAttribute("Dead") == true then clearEsp(char) end
		end)
	end

	if cfg.chams then
		if not e.hl or not e.hl.Parent then
			-- Adornee only. Never parented into the character: 0001.lua kicks on
			-- a hitbox-size probe and a stray instance under a rig is what it reads.
			local hl = Instance.new("Highlight")
			hl.Name = blandName("HL")
			hl.FillColor = COL.enemyFill
			hl.OutlineColor = COL.enemyOut
			hl.FillTransparency = CHAM_FILL_T
			hl.OutlineTransparency = CHAM_OUT_T
			hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			hl.Parent = folder
			e.hl = hl
		end
		e.hl.Adornee = char
		e.hl.Enabled = true
		rivalHighlights(char, false)
	elseif e.hl then
		e.hl.Enabled = false
		rivalHighlights(char, true)
	end

	local head = char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart")
	local hp, maxHp = healthOf(char)
	if cfg.healthbars and head and hp then
		if not e.bb or not e.bb.Parent then
			local bb = Instance.new("BillboardGui")
			bb.Name = blandName("NT")
			bb.AlwaysOnTop = true
			bb.Size = UDim2.fromOffset(4, 36)
			bb.StudsOffset = Vector3.new(-2.0, 0.15, 0)
			bb.Parent = folder

			local track = Instance.new("Frame")
			track.BackgroundColor3 = Color3.fromRGB(12, 12, 14)
			track.BackgroundTransparency = 0.15
			track.BorderSizePixel = 0
			track.Size = UDim2.fromScale(1, 1)
			track.Parent = bb

			local fill = Instance.new("Frame")
			fill.AnchorPoint = Vector2.new(0, 1)
			fill.Position = UDim2.fromScale(0, 1)
			fill.BackgroundColor3 = COL.hpHi
			fill.BorderSizePixel = 0
			fill.Size = UDim2.fromScale(1, 1)
			fill.Parent = track

			e.bb, e.fill = bb, fill
		end
		local pct = math.clamp(hp / math.max(maxHp, 1), 0, 1)
		e.fill.Size = UDim2.fromScale(1, pct)
		e.fill.BackgroundColor3 = COL.hpLo:Lerp(COL.hpHi, pct)
		e.bb.Adornee = head
		e.bb.MaxDistance = cfg.maxDist
		e.bb.Enabled = true
	elseif e.bb then
		e.bb.Enabled = false
	end

	-- Name tag. Same BillboardGui contract as the healthbar: our own instance in
	-- our own gethui() folder, Adornee only, nothing parented into the rig
	-- (0001.lua kicks on a hitbox-size probe). The rig model IS the player name
	-- (probe 2026-09-03: every Model under Workspace.Characters is named for its
	-- player), so the Player object is only a fallback and a nil one is fine.
	if cfg.names and head then
		if not e.nb or not e.nb.Parent then
			local nb = Instance.new("BillboardGui")
			nb.Name = blandName("NB")
			nb.AlwaysOnTop = true
			nb.Size = UDim2.fromOffset(180, 16)
			nb.StudsOffset = Vector3.new(0, 2.4, 0)
			nb.Parent = folder

			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Size = UDim2.fromScale(1, 1)
			label.Font = Enum.Font.GothamMedium
			label.TextSize = 13
			label.TextColor3 = COL.nameText
			label.TextStrokeColor3 = Color3.new(0, 0, 0)
			label.TextStrokeTransparency = 0.35
			label.Parent = nb

			e.nb, e.nameLabel = nb, label
		end
		local plr = Players:GetPlayerFromCharacter(char) or Players:FindFirstChild(char.Name)
		local text = (plr and plr.Name) or char.Name
		if cfg.nameDist then
			local myRoot = LP.Character and (LP.Character:FindFirstChild("HumanoidRootPart") or LP.Character:FindFirstChild("Head"))
			if myRoot then
				text = string.format("%s  %dm", text, math.floor((head.Position - myRoot.Position).Magnitude))
			end
		end
		if hp and maxHp then
			e.nameLabel.TextColor3 = COL.hpLo:Lerp(COL.nameText, math.clamp(hp / math.max(maxHp, 1), 0, 1))
		end
		e.nameLabel.Text = text
		e.nb.Adornee = head
		e.nb.MaxDistance = cfg.maxDist
		e.nb.Enabled = true
	elseif e.nb then
		e.nb.Enabled = false
	end
end

-- Catches the "healthbar but no outline" case with evidence instead of theory.
-- Every rig carries the game's own Highlight (7 of 11 rigs, live 2026-09-02).
-- Two Highlights sharing an Adornee is undefined in Roblox -- ours is the one
-- that can lose -- and a BillboardGui healthbar is unaffected either way, which
-- is exactly the reported asymmetry. Roblox also stops rendering Highlights past
-- 31 in the whole DataModel, so the total is worth recording too.
-- Runs only when chams AND healthbars are on, logs at most once every 5 s, and
-- stays silent unless something is actually wrong.
-- Runs whenever chams are on. It used to require healthbars too, which is why
-- it was silent for the whole 2026-09-03 session -- the user runs with bars OFF,
-- so the one instrument that could have named a missing rig never executed.
-- Never gate a diagnostic on an unrelated feature toggle.
local lastAudit = 0
local function chamAudit(seen)
	if not cfg.chams then return end
	local now = os.clock()
	if now - lastAudit < 5 then return end
	lastAudit = now

	-- A player-backed rig the sweep refused. This is the line to read when
	-- somebody swings you with no outline.
	if #S.skips > 0 then
		Log.info("SKIPPED " .. #S.skips .. " player rig(s): " .. table.concat(S.skips, ", "))
	end

	-- An enemy we accepted but whose outline is not actually on it: our Highlight
	-- gone or disabled, or the game's own Highlight re-enabled on the same
	-- adornee, where two Highlights are undefined and ours can lose.
	local bad = {}
	for char in pairs(seen) do
		local e = S.esp[char]
		local rivalOn = 0
		for _, d in ipairs(char:GetChildren()) do
			if d:IsA("Highlight") and d.Enabled and d ~= (e and e.hl) then rivalOn += 1 end
		end
		if not (e and e.hl and e.hl.Parent and e.hl.Enabled and e.hl.Adornee == char) or rivalOn > 0 then
			bad[#bad + 1] = string.format("%s(ourHl=%s rivalOn=%d)", char.Name,
				e and e.hl and (e.hl.Parent and tostring(e.hl.Enabled) or "unparented") or "nil", rivalOn)
		end
	end
	-- THE AUDIT THAT MATTERS. The two checks above only look at rigs that already
	-- passed the enemy filter, so an enemy we classified as a TEAMMATE, or never
	-- enumerated at all, was invisible to both -- 222 SKIPPED lines and 0 NO
	-- OUTLINE while the user was still being killed by un-chammed players.
	-- This walks every container a body can be in and reports any live,
	-- player-linked rig we did not draw, with the verdict that excluded it.
	local myT = myTeam()
	local missed = {}
	local function checkContainer(root, where)
		if not root then return end
		for _, m in ipairs(root:GetChildren()) do
			if m:IsA("Model") and m ~= LP.Character and not seen[m]
				and (m:FindFirstChild("HumanoidRootPart") or m:FindFirstChild("Head")) then
				local plr = Players:GetPlayerFromCharacter(m) or Players:FindFirstChild(m.Name)
				if plr and plr ~= LP and m:GetAttribute("Dead") ~= true then
					local hp = m:GetAttribute("Health")
					if type(hp) ~= "number" or hp > 0 then
						-- cn is the RIG model (IDF / Anarchist), which is what the
						-- classifier actually decides on. The old line logged
						-- @CharacterType, which is "PlayerCustomCharacter" for every
						-- rig in the game and answered nothing -- 418 log lines of it
						-- and not one of them could name why a rig was excluded.
						missed[#missed + 1] = string.format("%s@%s(theirTeam=%s myTeam=%s hp=%s cn=%s ourModel=%s trusted=%s)",
							m.Name, where, tostring(plr:GetAttribute("Team")), tostring(myT),
							tostring(hp), tostring(m:GetAttribute("CharacterName")),
							tostring(S.ourModel), tostring(S.ourModelTrusted))
					end
				end
			end
		end
	end
	checkContainer(Workspace:FindFirstChild("Characters"), "Characters")
	checkContainer(Workspace, "WorkspaceRoot")
	if #missed > 0 and os.clock() - (S.missedLogAt or 0) > 20 then
		S.missedLogAt = os.clock()
		local text = table.concat(missed, ", ")
		if #text > 400 then text = string.sub(text, 1, 400) .. " ..." end
		Log.info(string.format("NOT DRAWN %d live player rig(s): %s", #missed, text))
	end

	-- The budget is the one failure mode where every per-rig fact reads correct
	-- and the screen is still wrong, so it is recorded whenever it gets close.
	local ours = 0
	for _, e in pairs(S.esp) do
		if e.hl and e.hl.Enabled then ours += 1 end
	end
	if (S.hlTotal or 0) > 24 then
		Log.info(string.format("HIGHLIGHT BUDGET: %d in Workspace (limit 31), ours=%d -- past the limit an enemy silently renders no outline",
			S.hlTotal or 0, ours))
	end

	if #bad > 0 then
		-- S.hlTotal is counted by the per-rig walk in sweepEsp; never re-walk the
		-- whole Workspace for a log line.
		Log.info(string.format("NO OUTLINE on %d enemy rig(s): %s | Highlights on rigs=%d/31",
			#bad, table.concat(bad, ", "), S.hlTotal or 0))
	end

end

local function sweepEsp()
	local rigs = enemyRigs()
	S.targets = #rigs
	if not (cfg.chams or cfg.healthbars or cfg.names) then
		for char in pairs(S.esp) do clearEsp(char) end
		return
	end
	-- EVERY enemy gets a cham, at any range. A Highlight costs nothing offscreen
	-- and the whole point is the one behind the wall across the map; `maxDist`
	-- culls the healthbar only, through BillboardGui.MaxDistance in ensureEsp.
	local seen = {}
	for _, rec in ipairs(rigs) do
		seen[rec.char] = true
		ensureEsp(rec.char)
	end
	for char in pairs(S.esp) do
		if not seen[char] then clearEsp(char) end
	end

	-- Roblox renders at most 31 Highlights in the whole DataModel, and the game
	-- parents one into every rig, so idle highlights on teammates and corpses can
	-- starve ours. We disable the ones we can reach -- but ONLY by walking the
	-- rig containers, never the whole Workspace.
	--
	-- The first version of this walked Workspace:GetDescendants() every sweep.
	-- Workspace holds ~161k instances (00_DUMP_STAMP.txt), so at espHz that is
	-- millions of comparisons a second and it visibly lagged the user's game.
	-- A per-rig GetChildren() is bounded by player count and costs nothing.
	local budget = 0
	local function tameRig(m)
		for _, d in ipairs(m:GetChildren()) do
			if d:IsA("Highlight") then
				budget += 1
				local mine = false
				for _, e in pairs(S.esp) do
					if e.hl == d then mine = true; break end
				end
				if not mine and d.Enabled then
					if S.rivals[d] == nil then S.rivals[d] = d.Enabled end
					d.Enabled = false
				end
			end
		end
	end
	for _, container in ipairs({ Workspace:FindFirstChild("Characters"), Workspace:FindFirstChild("Debris") }) do
		if container then
			for _, m in ipairs(container:GetChildren()) do
				if m:IsA("Model") then tameRig(m) end
			end
		end
	end
	S.hlTotal = budget

	chamAudit(seen)
end

--------------------------------------------------------------------------
-- damage census -- the only instrument that can answer "who killed me and did
-- they have a cham"
--------------------------------------------------------------------------
--
-- Every audit above this line reports on rigs the SWEEP already accepted, and
-- `checkContainer` re-uses the sweep's own gates (Head/HRP present, @Dead ~=
-- true, hp > 0). So a rig excluded by one of those gates is invisible to the
-- instrument for exactly the same reason it is invisible to the ESP, and three
-- sessions of clean telemetry have coexisted with the user being killed by
-- someone who had no outline.
--
-- This runs on OUR @Health dropping and censuses EVERY model in the three
-- containers a body can occupy -- no liveness gate, no player-link gate, no
-- team gate -- and records, per rig, whether our Highlight was on it and where
-- that Highlight was parented. That last field is the one that would have ended
-- the 2026-09-03 hunt in one line (a Highlight under gethui()'s ScreenGui never
-- renders; see BLOXSTRIKE.md S3).
--
-- Cost: bounded by player count, and only on a damage event, throttled to 3 s.
local lastCensus = 0
local function damageCensus(reason)
	local now = os.clock()
	if now - lastCensus < 3 then return end
	lastCensus = now

	local myRoot = LP.Character and (LP.Character:FindFirstChild("HumanoidRootPart") or LP.Character:FindFirstChild("Head"))
	local rows = {}
	local function census(root, where)
		if not root then return end
		for _, m in ipairs(root:GetChildren()) do
			if m:IsA("Model") and m ~= LP.Character then
				local part = m:FindFirstChild("HumanoidRootPart") or m:FindFirstChild("Head")
				local plr = Players:GetPlayerFromCharacter(m) or Players:FindFirstChild(m.Name)
				-- Non-player props are noise; a ragdoll clone is NOT, because a
				-- name-mangled corpse is one of the ways a live rig has hidden.
				if plr or string.find(m.Name, "Ragdoll", 1, true) then
					local e = S.esp[m]
					local hl = e and e.hl
					local dist = (part and myRoot) and math.floor((part.Position - myRoot.Position).Magnitude) or -1
					rows[#rows + 1] = string.format(
						"%s@%s{team=%s cn=%s dead=%s hp=%s parts=%s dist=%d cham=%s hlParent=%s}",
						m.Name, where,
						tostring(plr and plr:GetAttribute("Team")),
						tostring(m:GetAttribute("CharacterName")),
						tostring(m:GetAttribute("Dead")),
						tostring(m:GetAttribute("Health")),
						part and part.Name or "NONE",
						dist,
						hl and tostring(hl.Enabled) or "no",
						hl and hl.Parent and hl.Parent:GetFullName() or "-")
				end
			end
		end
	end
	census(Workspace:FindFirstChild("Characters"), "Chars")
	census(Workspace:FindFirstChild("Debris"), "Debris")
	census(Workspace, "WsRoot")

	Log.info(string.format("CENSUS (%s) myTeam=%s ourModel=%s trusted=%s chams=%s | %s",
		reason, tostring(myTeam()), tostring(S.ourModel), tostring(S.ourModelTrusted),
		tostring(cfg.chams), table.concat(rows, " ")))
end

--------------------------------------------------------------------------
-- soft aim
--------------------------------------------------------------------------

local AIM_PARTS = { "Head", "UpperTorso", "HumanoidRootPart" }

local function aimPoints(char)
	if cfg.aimPart == "Head" then
		local h = char:FindFirstChild("Head")
		return h and { h } or {}
	end
	if cfg.aimPart == "Body" then
		local t = char:FindFirstChild("UpperTorso") or char:FindFirstChild("HumanoidRootPart")
		return t and { t } or {}
	end
	local pts = {}
	for _, name in ipairs(AIM_PARTS) do
		local p = char:FindFirstChild(name)
		if p then pts[#pts + 1] = p end
	end
	return pts
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local function visible(origin, part, char)
	if not cfg.aimWallCheck then return true end
	local camera = Workspace.CurrentCamera
	-- The viewmodel is parented under the Camera, so it must be excluded or every
	-- ray stops on our own gun.
	local ignore = {}
	if LP.Character then ignore[#ignore + 1] = LP.Character end
	if camera then ignore[#ignore + 1] = camera end
	rayParams.FilterDescendantsInstances = ignore
	local dir = part.Position - origin
	local hit = Workspace:Raycast(origin, dir, rayParams)
	if not hit then return true end
	return hit.Instance:IsDescendantOf(char)
end

local function pickTarget(camera, centre)
	local origin = camera.CFrame.Position
	local look = camera.CFrame.LookVector
	local best

	local function consider(char)
		if not char or not char.Parent then return end
		for _, part in ipairs(aimPoints(char)) do
			local offset = part.Position - origin
			if offset.Magnitude >= 0.01 and offset.Magnitude <= cfg.maxDist then
				local angle = math.deg(math.acos(math.clamp(look:Dot(offset.Unit), -1, 1)))
				if angle <= cfg.aimFov then
					local screen, onScreen = camera:WorldToViewportPoint(part.Position)
					if onScreen and screen.Z > 0 and visible(origin, part, char) then
						local delta = Vector2.new(screen.X, screen.Y) - centre
						if not best or delta.Magnitude < best.score then
							best = { char = char, part = part, delta = delta, score = delta.Magnitude }
						end
					end
				end
			end
		end
	end

	-- Sticky target: without it the aim flickers between two overlapping bodies
	-- and produces exactly the unnatural motion S0.2 rung 3 warns about.
	local now = os.clock()
	if S.stickyChar and now <= S.stickyUntil then
		consider(S.stickyChar)
		if best then return best end
	end
	for _, rec in ipairs(enemyRigs()) do
		consider(rec.char)
	end
	if best then
		S.stickyChar = best.char
		S.stickyUntil = now + 0.18
	end
	return best
end

-- The panel shows the live text every frame; the LOG only wants transitions.
-- The old throttle compared the whole string, and "moving: Name 7.9px" differs
-- from "moving: Name 8.2px", so it logged on every single frame of every aim --
-- one appendfile plus one console write per frame.
local function note(text, key)
	S.aimNote = text
	local now = os.clock()
	local k = key or text
	if k ~= S.aimNoteKey or now - S.aimNoteAt >= 10 then
		S.aimNoteKey = k
		S.aimNoteAt = now
		Log.info("soft aim " .. text)
	end
end

local function updateFovCircle(camera)
	local want = cfg.showAimFov and cfg.softAim and camera
		and type(Drawing) == "table" and type(Drawing.new) == "function"
	if not want then
		if S.fovDraw then S.fovDraw.Visible = false end
		return
	end
	if not S.fovDraw then
		local ok, circle = pcall(Drawing.new, "Circle")
		if not ok or not circle then return end
		circle.Thickness = 1
		circle.NumSides = 96
		circle.Filled = false
		circle.Color = Color3.fromRGB(235, 235, 240)
		circle.Transparency = 0.55
		S.fovDraw = circle
	end
	local vp = camera.ViewportSize
	local focal = (vp.Y * 0.5) / math.tan(math.rad(camera.FieldOfView * 0.5))
	S.fovDraw.Position = vp * 0.5
	S.fovDraw.Radius = math.min(focal * math.tan(math.rad(cfg.aimFov)), vp.Magnitude)
	S.fovDraw.Visible = true
end

local function aimStep(dt)
	if not S.alive then return end
	local camera = Workspace.CurrentCamera
	updateFovCircle(camera)
	if not cfg.softAim or not camera then return end
	if type(mousemoverel) ~= "function" then
		note("blocked: mousemoverel unavailable")
		return
	end
	if UserInputService:GetFocusedTextBox()
		or UserInputService.MouseBehavior ~= Enum.MouseBehavior.LockCenter then
		S.stickyChar = nil
		note("waiting: mouse not locked")
		return
	end
	local rmb = UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
	local lmb = UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
	if not (rmb or (lmb and not cfg.aimRmbOnly)) then
		S.stickyChar = nil
		note(cfg.aimRmbOnly and "waiting: hold RMB" or "waiting: hold LMB/RMB")
		return
	end
	local target = pickTarget(camera, camera.ViewportSize * 0.5)
	if not target then
		note("searching: no target in cone")
		return
	end
	local scale = math.clamp(cfg.aimStrength, 1, 100) / 100
	local move = target.delta * scale
	local maxStep = cfg.aimMaxStepPx * math.clamp(dt * 60, 0.25, 2)
	if move.Magnitude > maxStep then
		move = move.Unit * maxStep
	end
	-- mousemoverel only: NEVER write CurrentCamera.CFrame (0124.lua:415-429).
	local ok, err = pcall(mousemoverel, move.X, move.Y)
	if ok then
		S.moves += 1
		note(string.format("moving: %s %.1fpx", target.char.Name, move.Magnitude),
			"moving:" .. tostring(target.char.Name))
	else
		note("FAILED: " .. tostring(err))
	end
end

--------------------------------------------------------------------------
-- panel -- R3ST shared kit only (hub S2b)
--------------------------------------------------------------------------

-- SKIN_ENGINE_BEGIN
--------------------------------------------------------------------------
-- SKINS -- first-person cosmetics only you can see (rung 1, no hook, no remote)
--
-- Evidence: dump 114234929420007/2026-12-29T07-41-46Z (BLOXSTRIKE.md S4).
--   * Viewmodel:construct builds the first-person model from the viewmodel's
--     OWN fields -- CameraModelWeapon, Skin, Float (0086.lua:1325-1332). So we
--     write there and nowhere else. The WeaponComponent keeps its real Name,
--     Skin and Properties, which makes it the original to restore from, and
--     damage, sounds sent out and drop messages keep reading the truth.
--   * Animations follow the model's name (0087.lua setModel). Sounds do not:
--     they are bound in Viewmodel.new (0086.lua:2284), so a knife needs its own
--     Sound object. Its SoundGroupName stays the REAL knife, because that is
--     the string 0087.lua:126 sends to the server.
--   * There is no Glove component. construct reads the character's
--     @EquippedGloves (0086.lua:1370) and accepts { Name, Skin, Float } without
--     an item id (0086.lua:1229). A client attribute write does not replicate.
--   * A viewmodel is kept for 5 s after death and handed to the next life
--     (0086.lua release/claim), so ours usually survives a respawn dressed.
--------------------------------------------------------------------------

-- Bands from 0555.lua:22-30.
local WEARS = {
	{ name = "Factory New", short = "FN", lo = 0, hi = 0.07 },
	{ name = "Minimal Wear", short = "MW", lo = 0.07, hi = 0.15 },
	{ name = "Field-Tested", short = "FT", lo = 0.15, hi = 0.38 },
	{ name = "Well-Worn", short = "WW", lo = 0.38, hi = 0.45 },
	{ name = "Battle-Scarred", short = "BS", lo = 0.45, hi = 1 },
}
local function wearIndex(name)
	for i, wear in ipairs(WEARS) do
		if wear.name == name then return i end
	end
	return 1
end

local RARITY_COL = {
	Forbidden = Color3.fromRGB(235, 75, 75),
	Red = Color3.fromRGB(212, 66, 66),
	Pink = Color3.fromRGB(211, 100, 233),
	Purple = Color3.fromRGB(136, 71, 255),
	Blue = Color3.fromRGB(75, 105, 255),
	Special = Color3.fromRGB(255, 200, 80),
}
local RARITY_RANK = { Forbidden = 6, Red = 5, Pink = 4, Special = 3, Purple = 2, Blue = 1, Stock = 0 }

local Skin = {
	rev = 1,                                    -- bumped by every change of choice
	built = setmetatable({}, { __mode = "k" }), -- viewmodel -> what we built on it
	off = false,                                -- unloading: everything wants its original
	live = 0,
}

local function loadSchema()
	local raw = ReplicatedStorage:GetAttribute("AvaiableSkins")   -- the game's own typo
	if type(raw) ~= "string" or raw == "" then return end
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
	if ok and type(decoded) == "table" then
		S.schema = decoded
		Skin.rev += 1
	end
end
loadSchema()
connect(ReplicatedStorage:GetAttributeChangedSignal("AvaiableSkins"), function()
	loadSchema()
	if Skin.catalogChanged then Skin.catalogChanged() end
end)

function Skin.info(weapon, skin)
	local skins = S.schema and S.schema[weapon]
	return skins and skins[skin] or nil
end

-- A float inside both the chosen wear and what this finish allows; outside its
-- range the nearest end, which is what the game's own clamp shows.
function Skin.float(info)
	local wear = WEARS[wearIndex(cfg.wear)]
	local range = type(info) == "table" and info.floatRange or nil
	local min = range and tonumber(range.min) or 0
	local max = range and tonumber(range.max) or 1
	local lo, hi = math.max(wear.lo, min), math.min(wear.hi, max)
	if lo < hi then return lo + (hi - lo) * 0.25 end
	return wear.lo >= max and math.max(min, max - 0.001) or min
end

-- The catalog carries one picture per wear (wearImages); imageAssetId is empty
-- for every weapon since the December update.
function Skin.image(info)
	local want, best, distance = wearIndex(cfg.wear), nil, math.huge
	for _, entry in ipairs(info.wearImages or {}) do
		local away = math.abs(wearIndex(entry.wear) - want)
		if away < distance and type(entry.assetId) == "string" and entry.assetId ~= "" then
			best, distance = entry.assetId, away
		end
	end
	if best then return best end
	return type(info.imageAssetId) == "string" and info.imageAssetId or ""
end

function Skin.keyFor(weapon)
	for _, info in pairs(S.schema and S.schema[weapon] or {}) do
		if info.type == "Melee" then return "#melee" end
		if info.type == "Glove" then return "#glove" end
	end
	return weapon
end

-- Finish picked for this weapon, or nil. A finish an update removed counts as none.
function Skin.picked(weapon)
	local key = Skin.keyFor(weapon)
	local pick = cfg.picks[key]
	if type(pick) ~= "table" or type(pick.skin) ~= "string" then return nil end
	if key ~= weapon and pick.name ~= weapon then return nil end
	return Skin.info(weapon, pick.skin) and pick.skin or nil
end

function Skin.pick(weapon, skin)
	local key = Skin.keyFor(weapon)
	if not skin then cfg.picks[key] = nil
	elseif key ~= weapon then cfg.picks[key] = { name = weapon, skin = skin }
	else cfg.picks[key] = { skin = skin } end
	Skin.rev += 1
	saveConfig()
end

local CATEGORIES = { "Knives", "Gloves", "Rifles", "Pistols", "SMGs", "Heavy" }
local CLASS_OF = {
	["AK-47"] = "Rifles", ["M4A1-S"] = "Rifles", ["M4A4"] = "Rifles", ["AUG"] = "Rifles",
	["SG 553"] = "Rifles", ["FAMAS"] = "Rifles", ["Galil AR"] = "Rifles",
	["AWP"] = "Rifles", ["SSG 08"] = "Rifles", ["SCAR-20"] = "Rifles", ["G3SG1"] = "Rifles",
	["USP-S"] = "Pistols", ["Glock-18"] = "Pistols", ["P250"] = "Pistols",
	["Desert Eagle"] = "Pistols", ["Tec-9"] = "Pistols", ["CZ75-Auto"] = "Pistols",
	["Five-SeveN"] = "Pistols", ["Dual Berettas"] = "Pistols", ["R8 Revolver"] = "Pistols",
	["Zeus x27"] = "Pistols",
	["MAC-10"] = "SMGs", ["MP9"] = "SMGs", ["MP7"] = "SMGs", ["MP5-SD"] = "SMGs",
	["UMP-45"] = "SMGs", ["P90"] = "SMGs", ["PP-Bizon"] = "SMGs",
}
-- Everything comes from the catalog, not the inventory: a finish belongs on any
-- gun you buy or pick up, and an item an update adds shows up by itself.
function Skin.weapons(category)
	local out = {}
	for weapon, skins in pairs(S.schema or {}) do
		for skin, info in pairs(skins) do
			local kind = info.type
			local home = kind == "Melee" and "Knives" or kind == "Glove" and "Gloves"
				or (kind == "Weapon" or kind == "Zeus x27") and (CLASS_OF[weapon] or "Heavy") or nil
			if not home then break end
			if skin ~= "Stock" then
				if home == category then out[#out + 1] = weapon end
				break
			end
		end
	end
	table.sort(out)
	return out
end

-- Finishes of one weapon, best first. "Nebula_PATTERN_7" and its siblings are
-- one entry with several variants, not eleven tiles.
function Skin.finishes(weapon)
	local byName, out = {}, {}
	for skin, info in pairs(S.schema and S.schema[weapon] or {}) do
		if skin ~= "Stock" and info.isEnabled ~= false then
			local base, number = string.match(skin, "^(.-)_[Pp][Aa][Tt][Tt][Ee][Rr][Nn]_(%d+)$")
			local label = base or skin
			local entry = byName[label]
			if not entry then
				entry = { weapon = weapon, label = label, variants = {}, rank = 0 }
				byName[label] = entry
				out[#out + 1] = entry
			end
			table.insert(entry.variants, { skin = skin, info = info, number = tonumber(number) or 0 })
			local rank = RARITY_RANK[info.rarity] or 0
			if rank >= entry.rank then entry.rank, entry.rarity = rank, info.rarity end
		end
	end
	for _, entry in ipairs(out) do
		table.sort(entry.variants, function(a, b) return a.number < b.number end)
	end
	table.sort(out, function(a, b)
		if a.rank ~= b.rank then return a.rank > b.rank end
		return a.label < b.label
	end)
	return out
end

-- One random finish for every gun, one knife, one pair of gloves. Guns roll from
-- their two best rarities so a roll never dresses you in filler.
function Skin.randomize()
	local picks = {}
	local function roll(weapon)
		local list = Skin.finishes(weapon)
		if #list == 0 then return nil end
		local floor, seen = list[1].rank, 0
		for _, entry in ipairs(list) do
			if entry.rank < floor then
				seen += 1
				if seen > 1 then break end
				floor = entry.rank
			end
		end
		local pool = {}
		for _, entry in ipairs(list) do
			if entry.rank >= floor then pool[#pool + 1] = entry end
		end
		local variants = pool[RNG:NextInteger(1, #pool)].variants
		return variants[RNG:NextInteger(1, #variants)].skin
	end
	for _, category in ipairs(CATEGORIES) do
		local weapons = Skin.weapons(category)
		if category == "Knives" or category == "Gloves" then
			if #weapons > 0 then weapons = { weapons[RNG:NextInteger(1, #weapons)] } end
		end
		for _, weapon in ipairs(weapons) do
			local skin = roll(weapon)
			if skin then
				local key = Skin.keyFor(weapon)
				picks[key] = { name = key ~= weapon and weapon or nil, skin = skin }
			end
		end
	end
	cfg.picks = picks
	Skin.rev += 1
	saveConfig()
end

-- Game modules refuse the executor's default identity ("Cannot require a
-- non-RobloxScript module"); 2 works. Always put back.
function Skin.asGame(fn, ...)
	if type(setthreadidentity) ~= "function" then return false, "no setthreadidentity" end
	local before = type(getthreadidentity) == "function" and getthreadidentity() or 8
	pcall(setthreadidentity, 2)
	local ok, result = pcall(fn, ...)
	pcall(setthreadidentity, before)
	return ok, result
end

-- The game's own list of what we carry. getCurrentInventory only: the sibling
-- getCurrentEquipped walks the caller's stack for executor globals and breaks
-- the controller when it finds them (0373.lua:456-475). Never getgc -- one scan
-- froze a frame for 4.2 s.
function Skin.components()
	if not Skin.controller then
		if os.clock() < (Skin.retryAt or 0) then return {} end
		Skin.retryAt = os.clock() + 2
		local ok, module = Skin.asGame(function()
			return require(ReplicatedStorage.Controllers.InventoryController)
		end)
		if not ok or type(module) ~= "table" then return {} end
		Skin.controller = module
	end
	local list = {}
	local read = rawget(Skin.controller, "getCurrentInventory")
	if type(read) ~= "function" then return list end
	local ok, inventory = pcall(read)
	if not ok or type(inventory) ~= "table" then return list end
	for _, slot in pairs(inventory) do
		local items = type(slot) == "table" and rawget(slot, "_items")
		for _, wc in ipairs(type(items) == "table" and items or {}) do
			local vm = type(wc) == "table" and rawget(wc, "Viewmodel")
			if type(vm) == "table" and not rawget(wc, "IsDestroyed") and not rawget(vm, "IsDestroyed") then
				list[#list + 1] = wc
			end
		end
	end
	return list
end

-- What this component should look like: weapon model, finish, float, and whether
-- that is our choice rather than its own.
function Skin.want(wc)
	local base = rawget(wc, "ViewmodelCameraWeapon") or rawget(wc, "Name")
	if not Skin.off then
		local props = rawget(wc, "Properties")
		if type(props) == "table" and props.Class == "Melee" then
			local pick = cfg.picks["#melee"]
			local info = type(pick) == "table" and pick.name and Skin.info(pick.name, pick.skin)
			if info then return pick.name, pick.skin, Skin.float(info), true end
		else
			local pick = cfg.picks[base]
			local info = type(pick) == "table" and Skin.info(base, pick.skin)
			if info then return base, pick.skin, Skin.float(info), true end
		end
	end
	return base, rawget(wc, "Skin"), rawget(wc, "Float"), false
end

-- Dress or undress the hands. Returns the attribute value we want, or "".
function Skin.gloves(char)
	local held = Skin.glove
	if not held or held.char ~= char then
		held = { char = char }
		Skin.glove = held
	end
	if held.rev ~= Skin.rev then
		held.rev, held.want = Skin.rev, nil
		local pick = not Skin.off and cfg.picks["#glove"]
		local info = type(pick) == "table" and pick.name and Skin.info(pick.name, pick.skin)
		if info then
			held.want = HttpService:JSONEncode({ Name = pick.name, Skin = pick.skin, Float = Skin.float(info) })
		end
	end
	local now = char:GetAttribute("EquippedGloves")
	if held.want then
		if now ~= held.want then
			if held.ours == nil or now ~= held.ours then held.original = now end
			held.ours = held.want
			char:SetAttribute("EquippedGloves", held.want)
		end
		return held.want
	end
	if held.ours ~= nil then
		if now == held.ours then char:SetAttribute("EquippedGloves", held.original) end
		held.ours, held.original = nil, nil
	end
	return ""
end

function Skin.voice(vm, record, wc, weapon)
	local animation = rawget(vm, "Animation")
	if not record.sound then record.sound = rawget(vm, "Sound") end
	local original, current = record.sound, rawget(vm, "Sound")
	if type(original) ~= "table" or type(animation) ~= "table" then return end
	local real = rawget(wc, "ViewmodelCameraWeapon") or rawget(wc, "Name")
	local nextSound = original
	if weapon ~= real then
		-- Sound.new waits up to 10 s for a missing folder, so look first.
		local sounds = ReplicatedStorage:FindFirstChild("Sounds")
		if sounds and sounds:FindFirstChild(weapon) then
			local ok, made = pcall(function()
				return require(ReplicatedStorage.Classes.Sound).new(weapon)
			end)
			if ok and type(made) == "table" then
				made.SoundGroupName = original.SoundGroupName
				nextSound = made
			end
		end
	end
	if nextSound == current then return end
	vm.Sound, animation.Sound = nextSound, nextSound
	if current ~= original and type(current) == "table" then
		pcall(function() current:destroy() end)
	end
end

function Skin.build(wc, vm, record, char, weapon, skin, float)
	return Skin.asGame(function()
		Skin.voice(vm, record, wc, weapon)
		vm.Weapon, vm.CameraModelWeapon = weapon, weapon
		vm.Skin, vm.Float = skin, float
		vm:construct(char, wc)   -- the game's own call, arity included (0086.lua:2342)
	end)
end

-- One pass. The weapon in hand is dressed at once; holstered ones follow one per
-- frame, so nothing is ever drawn in its old finish and no frame carries a burst.
function Skin.step(all)
	if next(cfg.picks) == nil and next(Skin.built) == nil and not (Skin.glove and Skin.glove.ours) then
		Skin.live = 0
		return
	end
	local char = LP.Character
	if not char or char:GetAttribute("Dead") == true then return end
	local gloves = Skin.gloves(char)
	local list = Skin.components()
	for i, wc in ipairs(list) do
		if i > 1 and rawget(wc.Viewmodel, "IsEquipped") then
			table.remove(list, i)
			table.insert(list, 1, wc)
			break
		end
	end
	local live, spent = 0, false
	for _, wc in ipairs(list) do
		local vm = wc.Viewmodel
		local record = Skin.built[vm]
		local model = rawget(vm, "Model")
		if record and record.rev == Skin.rev and record.model == model and record.wc == wc
			and record.gloves == gloves then
			if record.ours then live += 1 end
		else
			local weapon, skin, float, ours = Skin.want(wc)
			local look = table.concat({ tostring(weapon), tostring(skin), tostring(float), gloves }, "|")
			if not record and not ours and gloves == "" then
				-- never touched and nothing chosen
			elseif record and record.look == look and record.model == model then
				record.rev, record.wc, record.gloves = Skin.rev, wc, gloves
				if record.ours then live += 1 end
			else
				local equipped = rawget(vm, "IsEquipped") == true
				local bobble = rawget(vm, "Bobble")
				-- A rebuild stops animations and un-hides a scoped gun: wait it out.
				local busy = equipped and (rawget(wc, "IsReloading") == true
					or (type(bobble) == "table" and rawget(bobble, "IsAiming") == true))
				if all or (not busy and not spent) then
					spent = true
					record = record or {}
					local ok, why = Skin.build(wc, vm, record, char, weapon, skin, float)
					if not ok then
						local base, stock, stockFloat = rawget(wc, "ViewmodelCameraWeapon") or rawget(wc, "Name"),
							rawget(wc, "Skin"), rawget(wc, "Float")
						Skin.build(wc, vm, record, char, base, stock, stockFloat)
						Log.info(string.format("skins: %s | %s refused: %s", tostring(weapon), tostring(skin), tostring(why)))
					end
					if ok and not ours and gloves == "" then
						Skin.built[vm] = nil   -- back to its own look
					else
						-- A refused look is remembered too, so it is not retried every frame.
						record.rev, record.wc, record.gloves, record.look = Skin.rev, wc, gloves, look
						record.model, record.ours = rawget(vm, "Model"), ok and ours
						Skin.built[vm] = record
						if record.ours then live += 1 end
					end
				end
			end
		end
	end
	Skin.live = live
end

-- Unload: undress what we carry, and drop dressed viewmodels the game is still
-- keeping for the next life so none comes back after we are gone.
function Skin.restore()
	Skin.off = true
	Skin.rev += 1
	local ok, why = pcall(Skin.step, true)
	if not ok then Log.info("skins: restore failed: " .. tostring(why)) end
	for vm in pairs(Skin.built) do
		if rawget(vm, "WeaponComponent") == nil and not rawget(vm, "IsDestroyed") then
			Skin.asGame(function() vm:destroy() end)
		end
	end
	table.clear(Skin.built)
end
-- SKIN_ENGINE_END

-- HUB_UI_BEGIN
local Kit = HOST and HOST.ui or loadfile("r3st_ui.lua")()
assert(Kit and Kit.SHELL_CONTRACT == "1", "R3ST shell contract mismatch")
local Shell
Shell = Kit.moduleShell({
    id = "bloxstrike", title = "BloxStrike", version = BUILD_VERSION,
    cfg = cfg, save = function() return saveConfig(true) end, conns = S.conns,
    tabs = { "ESP", "Skins" },
    onUnload = function()
        local handle = getgenv()[GKEY]
        if handle and type(handle.destroy) == "function" then return handle.destroy() end
    end,
    onSettings = function() Shell.show("Skins") end,
    keep = { ensureFolder() },
})
local W, H = Shell.W, Shell.host
local screen, panel, inner = Shell.screen, Shell.root, Shell.inner
S.shell = Shell
S.flush = function()
    local ok, why = flushConfig()
    if ok == false then return false, why end
    return Shell.W.flush()
end
local body = Shell.page("ESP")
local PAGE_TOP = 0

W.section(body, "ESP")
W.toggle(body, { label = "Chams", desc = "Solid outline on every enemy, through walls, at any range. Adornee only, nothing parented into a rig.",
	key = "chams", set = function() task.defer(sweepEsp) end })
W.toggle(body, { label = "Healthbars", desc = "Vertical HP bar beside each enemy head, read from the rig's @Health.",
	key = "healthbars", set = function() task.defer(sweepEsp) end })
W.toggle(body, { label = "Names", desc = "Player name over each enemy head, tinted by HP. BillboardGui in our own folder, Adornee only.",
	key = "names", set = function() task.defer(sweepEsp) end })
W.toggle(body, { label = "Distance in name", desc = "Append the distance in studs to the name tag.",
	key = "nameDist", set = function() task.defer(sweepEsp) end })
W.slider(body, { label = "Healthbar distance", key = "maxDist", min = 50, max = 1000, step = 25,
	fmt = function(v) return string.format("%d studs", v) end,
	tradeoff = "Bars past this stop drawing. Chams ignore it -- every enemy is always outlined." })
W.slider(body, { label = "Refresh interval", key = "espHz", min = 0.1, max = 1, step = 0.02,
	fmt = function(v) return string.format("%.2f s", v) end,
	tradeoff = "Lower is more responsive; 0.28 s is the tested default." })

W.section(body, "Soft aim")
W.toggle(body, { label = "Soft aim", key = "softAim",
	desc = "Nudges the mouse toward the nearest enemy inside the cone. Fires no remote; the shot is still yours." })
W.toggle(body, { label = "Only while holding RMB", key = "aimRmbOnly",
	desc = "ON: assists only when you are aiming down sights. OFF: LMB counts too." })
W.toggle(body, { label = "Wall check", key = "aimWallCheck",
	desc = "Skip a target the camera cannot actually see." })
W.toggle(body, { label = "Show cone", key = "showAimFov",
	desc = "Draw the aim cone as a circle on the Drawing overlay." })
W.slider(body, { label = "Cone", key = "aimFov", min = 2, max = 30, step = 1,
	fmt = function(v) return string.format("%d deg", v) end,
	tradeoff = "Wide cones snap across the screen -- that is the motion a spectator narrates." })
W.slider(body, { label = "Strength", key = "aimStrength", min = 5, max = 100, step = 5,
	fmt = function(v) return string.format("%d%%", v) end,
	tradeoff = "Fraction of the remaining error closed per frame. 100% is a lock." })
W.slider(body, { label = "Max step", key = "aimMaxStepPx", min = 4, max = 80, step = 2,
	fmt = function(v) return string.format("%d px/frame", v) end,
	tradeoff = "Hard cap on per-frame turn rate; low keeps the motion human." })
local partBtn
partBtn = W.button(body, "Target part: " .. cfg.aimPart, "Cycles Closest / Head / Body", function()
	cfg.aimPart = (cfg.aimPart == "Closest" and "Head")
		or (cfg.aimPart == "Head" and "Body") or "Closest"
	partBtn.Text = "Target part: " .. cfg.aimPart
	saveConfig()
end)

W.section(body, "Live")
W.statusRow(body, function()
	return string.format("Team %s  ·  Enemies %d  ·  Drawn %d",
		tostring(myTeam() or "unknown"), S.targets, (function()
			local n = 0
			for _ in pairs(S.esp) do n += 1 end
			return n
		end)())
end)
W.statusRow(body, function()
	return string.format("Soft aim %s  ·  %s  ·  %d moves",
		cfg.softAim and "ON" or "OFF", S.aimNote, S.moves)
end)

W.section(body, "Safety")
W.note(body, "P disarms soft aim and hides every ESP instance. K unloads. Nothing here fires a remote or writes CurrentCamera -- soft aim moves the mouse, so the game's own camera controller stays the only writer (0124.lua:415).")

body.CanvasSize = UDim2.fromOffset(0, W.height(body))

--------------------------------------------------------------------------
-- Skins page. One rule: click a finish and you are wearing it. "Default" takes
-- it off. Everything saves itself, so there is no Apply, Save or preset.
--------------------------------------------------------------------------

local KC = Kit.COL   -- kit palette; the module's own COL above is cham colours
local skinPage = Shell.page("Skins")
do
	local GAP, TILE_W, TILE_H, LIST_W = 8, 140, 128, 196
	local category, weapon, query = "Knives", nil, ""
	local tiles = {}
	local buildList, buildGrid, repaint

	local function pill(parent, text, x, w, fn, isOn)
		local b = Kit.new("TextButton", {
			BackgroundColor3 = KC.row, BorderSizePixel = 0, AutoButtonColor = false, Text = text,
			TextColor3 = KC.text, Position = UDim2.fromOffset(x, 0), Size = UDim2.new(0, w, 1, 0),
		}, parent)
		Kit.role(b, "tab")
		Kit.corner(b, Kit.RADIUS.control)
		local paint = Kit.interactive(b, Kit.stroke(b, KC.line), KC.row, {
			base = function() return isOn and isOn() and KC.moon or KC.row end,
			hover = function() return isOn and isOn() and KC.moon or KC.rowHover end,
		})
		b.Activated:Connect(fn)
		return b, function()
			b.TextColor3 = isOn and isOn() and KC.onMoon or KC.text
			paint()
		end
	end

	-- top row: what kind of item, and the two things that act on everything
	local top = Kit.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 32) }, skinPage)
	local chips, x = {}, 0
	for _, name in ipairs(CATEGORIES) do
		local w = math.ceil(Kit.textWidth(name, Kit.ROLE.tab.size)) + 24
		local _, paint = pill(top, name, x, w, function()
			category, weapon = name, nil
			if Skin.clearSearch then Skin.clearSearch() end
			buildList()
			buildGrid()
		end, function() return category == name and query == "" end)
		chips[#chips + 1] = paint
		x += w + 6
	end
	local actions = Kit.new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 190, 1, 0) }, top)
	pill(actions, "Randomize", 0, 98, function()
		Skin.randomize()
		buildList()
		repaint()
	end)
	local resetArmed = 0
	local resetBtn
	resetBtn = pill(actions, "Reset all", 104, 86, function()
		if os.clock() > resetArmed then
			resetArmed = os.clock() + 3
			resetBtn.Text = "Sure?"
			task.delay(3, function() if resetBtn.Parent then resetBtn.Text = "Reset all" end end)
			return
		end
		resetArmed = 0
		resetBtn.Text = "Reset all"
		table.clear(cfg.picks)
		Skin.rev += 1
		saveConfig()
		buildList()
		repaint()
	end)

	local function card(position, size)
		local f = Kit.new("Frame", { BackgroundColor3 = KC.card, BorderSizePixel = 0, Position = position, Size = size }, skinPage)
		Kit.corner(f, Kit.RADIUS.card)
		Kit.stroke(f, KC.line)
		return f
	end
	local function scroller(parent, y)
		return Kit.new("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0,
			Position = UDim2.fromOffset(8, y), Size = UDim2.new(1, -16, 1, -y - 8),
			ScrollBarThickness = 3, ScrollBarImageColor3 = KC.lineStrong,
			-- Active=true or the wheel never reaches it (check_hub R13).
			Active = true, ScrollingDirection = Enum.ScrollingDirection.Y, CanvasSize = UDim2.new() }, parent)
	end

	-- left: every item of that kind and what it is wearing
	local left = card(UDim2.fromOffset(0, 40), UDim2.new(0, LIST_W, 1, -40))
	local list = scroller(left, 8)

	-- right: its finishes
	local right = card(UDim2.fromOffset(LIST_W + 12, 40), UDim2.new(1, -LIST_W - 12, 1, -40))
	local title = Kit.label(right, "", Kit.ROLE.heading.size, KC.text, 14, 8, 0, 22)
	title.Size, title.Font = UDim2.new(1, -28, 0, 22), Kit.FONT.bold
	title.TextTruncate = Enum.TextTruncate.AtEnd
	local status = Kit.label(right, "", Kit.ROLE.caption.size, KC.dim, 14, 30, 0, 18)
	status.Size = UDim2.new(1, -28, 0, 18)
	status.TextTruncate = Enum.TextTruncate.AtEnd
	local tools = Kit.new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 54),
		Size = UDim2.new(1, -24, 0, 30) }, right)
	local searchBox, searchField = W.search(tools, { placeholder = "Search every skin", size = UDim2.new(1, -222, 1, 0),
		changed = function(text)
			local before = query
			query = string.lower(text or ""):match("^%s*(.-)%s*$")
			if query ~= before then buildList(); buildGrid() end
		end })
	Skin.clearSearch = function() query = ""; searchBox.Text = "" end
	local wearRow = Kit.new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 214, 1, 0) }, tools)
	local wearPaints = {}
	for i, wear in ipairs(WEARS) do
		local _, paint = pill(wearRow, wear.short, (i - 1) * 43, 40, function()
			cfg.wear = wear.name
			Skin.rev += 1
			saveConfig()
			for _, fn in ipairs(wearPaints) do fn() end
			repaint()
		end, function() return cfg.wear == wear.name end)
		wearPaints[i] = paint
		paint()
	end
	local grid = scroller(right, 94)

	local function layout()
		local width = grid.AbsoluteSize.X - 8
		if width < TILE_W then return end
		local columns = math.max(1, math.floor((width + GAP) / (TILE_W + GAP)))
		local w = math.floor((width - GAP * (columns - 1)) / columns)
		for i, tile in ipairs(tiles) do
			tile.frame.Position = UDim2.fromOffset(((i - 1) % columns) * (w + GAP) + 2,
				math.floor((i - 1) / columns) * (TILE_H + GAP) + 2)
			tile.frame.Size = UDim2.fromOffset(w, TILE_H)
		end
		grid.CanvasSize = UDim2.fromOffset(0, math.ceil(#tiles / columns) * (TILE_H + GAP) + 4)
	end
	connect(grid:GetPropertyChangedSignal("AbsoluteSize"), layout)

	-- A narrow window gets the two actions on their own line, a slimmer list, and
	-- the wear buttons under the search box.
	local function arrange()
		local width = skinPage.AbsoluteSize.X
		if width < 100 then return end
		local narrow, tight = width < x + 196, width < 700
		local y, listW = narrow and 78 or 40, tight and 148 or LIST_W
		actions.Position = narrow and UDim2.new(0, 190, 0, 38) or UDim2.fromScale(1, 0)
		left.Position, left.Size = UDim2.fromOffset(0, y), UDim2.new(0, listW, 1, -y)
		right.Position, right.Size = UDim2.fromOffset(listW + 12, y), UDim2.new(1, -listW - 12, 1, -y)
		searchField.Size = UDim2.new(1, tight and 0 or -222, 0, 30)
		wearRow.Position = tight and UDim2.new(1, 0, 0, 36) or UDim2.fromScale(1, 0)
		local gridY = tight and 130 or 94
		grid.Position, grid.Size = UDim2.fromOffset(8, gridY), UDim2.new(1, -16, 1, -gridY - 8)
		layout()
	end
	connect(skinPage:GetPropertyChangedSignal("AbsoluteSize"), arrange)

	-- The variant being worn, else the first one.
	local function variantOf(entry)
		local worn = Skin.picked(entry.weapon)
		for i, variant in ipairs(entry.variants) do
			if variant.skin == worn then return variant, i, true end
		end
		return entry.variants[1], 1, false
	end

	local function addTile(entry)
		local stripe = entry.default and KC.lineStrong or RARITY_COL[entry.rarity] or KC.lineStrong
		local frame = Kit.new("TextButton", { BackgroundColor3 = KC.row, BorderSizePixel = 0,
			AutoButtonColor = false, Text = "" }, grid)
		Kit.corner(frame, Kit.RADIUS.control)
		local on = false
		local edge = Kit.stroke(frame, KC.line)
		local paint = Kit.interactive(frame, edge, KC.row, {
			base = function() return on and KC.accentSoft or KC.row end,
			edge = function() return on and KC.accent or KC.line end,
		})
		local picture = Kit.new("ImageLabel", { BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit,
			Position = UDim2.fromOffset(8, 6), Size = UDim2.new(1, -16, 0, 74) }, frame)
		local bar = Kit.new("Frame", { BackgroundColor3 = stripe, BorderSizePixel = 0,
			Position = UDim2.fromOffset(10, 86), Size = UDim2.fromOffset(3, 32) }, frame)
		Kit.corner(bar, 2)
		local name = Kit.label(frame, entry.label, Kit.ROLE.caption.size, KC.text, 20, 84, 0, 18)
		name.Size, name.Font = UDim2.new(1, -28, 0, 18), Kit.FONT.bold
		name.TextTruncate = Enum.TextTruncate.AtEnd
		local under = Kit.label(frame, "", Kit.ROLE.micro.size, KC.dim, 20, 102, 0, 16)
		under.Size = UDim2.new(1, -28, 0, 16)
		under.TextTruncate = Enum.TextTruncate.AtEnd
		local tile = { frame = frame }
		function tile.paint()
			local variant, index, worn
			if entry.default then
				worn = Skin.picked(entry.weapon) == nil
				-- Bought knives and gloves have no stock look of their own.
				local key = Skin.keyFor(entry.weapon)
				local stock = Skin.info(entry.weapon, "Stock")
					or Skin.info(key == "#melee" and "CT Knife" or key == "#glove" and "CT Glove" or "", "Stock")
				picture.Image = stock and Skin.image(stock) or ""
			else
				variant, index, worn = variantOf(entry)
				picture.Image = Skin.image(variant.info)
			end
			on = worn
			local more = not entry.default and #entry.variants > 1
			if entry.default then under.Text = "As the game gives it"
			elseif more and worn then under.Text = string.format("Pattern %d of %d, click for next", index, #entry.variants)
			elseif query ~= "" then under.Text = entry.weapon
			elseif more then under.Text = #entry.variants .. " patterns"
			else under.Text = worn and "Wearing" or "" end
			under.TextColor3 = worn and KC.accentText or KC.dim
			paint()
		end
		frame.Activated:Connect(function()
			if entry.default then
				Skin.pick(entry.weapon, nil)
			else
				local variant, index, worn = variantOf(entry)
				if worn then variant = entry.variants[index % #entry.variants + 1] end
				Skin.pick(entry.weapon, variant.skin)
			end
			buildList()
			repaint()
		end)
		tiles[#tiles + 1] = tile
		tile.paint()
	end

	function repaint()
		for _, tile in ipairs(tiles) do tile.paint() end
	end

	function buildGrid()
		for _, tile in ipairs(tiles) do tile.frame:Destroy() end
		table.clear(tiles)
		grid.CanvasPosition = Vector2.zero
		if query ~= "" then
			for _, kind in ipairs(CATEGORIES) do
				for _, item in ipairs(Skin.weapons(kind)) do
					for _, entry in ipairs(Skin.finishes(item)) do
						if #tiles < 80 and string.find(string.lower(item .. " " .. entry.label), query, 1, true) then
							addTile(entry)
						end
					end
				end
			end
		elseif weapon then
			addTile({ default = true, weapon = weapon, label = "Default" })
			-- What you wear comes first, so it is in view when the page opens.
			local finishes = Skin.finishes(weapon)
			for i, entry in ipairs(finishes) do
				local _, _, worn = variantOf(entry)
				if worn then table.insert(finishes, 1, table.remove(finishes, i)); break end
			end
			for _, entry in ipairs(finishes) do addTile(entry) end
		end
		layout()
	end

	function buildList()
		for _, child in ipairs(list:GetChildren()) do child:Destroy() end
		local weapons = Skin.weapons(category)
		if not weapon then
			weapon = weapons[1]
			for _, item in ipairs(weapons) do
				if Skin.picked(item) then weapon = item; break end
			end
		end
		for i, item in ipairs(weapons) do
			local on = item == weapon and query == ""
			local worn = Skin.picked(item)
			local row = Kit.new("TextButton", { BackgroundColor3 = on and KC.accentSoft or KC.row, BorderSizePixel = 0,
				AutoButtonColor = false, Text = "", Position = UDim2.fromOffset(2, (i - 1) * 46 + 2),
				Size = UDim2.new(1, -10, 0, 42) }, list)
			Kit.corner(row, Kit.RADIUS.control)
			local rest = on and KC.accent or KC.lineSoft
			Kit.interactive(row, Kit.stroke(row, rest), row.BackgroundColor3, { edge = function() return rest end })
			local name = Kit.label(row, item, Kit.ROLE.caption.size, KC.text, 10, 4, 0, 18)
			name.Size, name.Font = UDim2.new(1, -20, 0, 18), Kit.FONT.bold
			name.TextTruncate = Enum.TextTruncate.AtEnd
			local info = worn and Skin.info(item, worn)
			local wearing = Kit.label(row, worn and (string.gsub(worn, "_[Pp][Aa][Tt][Tt][Ee][Rr][Nn]_", " ")) or "Default",
				Kit.ROLE.micro.size, info and RARITY_COL[info.rarity] or KC.faint, 10, 21, 0, 16)
			wearing.Size = UDim2.new(1, -20, 0, 16)
			wearing.TextTruncate = Enum.TextTruncate.AtEnd
			row.Activated:Connect(function()
				weapon = item
				Skin.clearSearch()
				buildList()
				buildGrid()
			end)
		end
		list.CanvasSize = UDim2.fromOffset(0, #weapons * 46 + 4)
		for _, paint in ipairs(chips) do paint() end
	end

	Skin.catalogChanged = function() weapon = nil; buildList(); buildGrid() end
	buildList()
	buildGrid()

	local nextRead = 0
	local function refreshStatus()
		title.Text = query ~= "" and "Search" or weapon or "Skins"
		local text
		if not S.schema then text = "Waiting for the game's skin list"
		elseif type(setthreadidentity) ~= "function" then text = "This executor cannot change skins"
		elseif query ~= "" then text = #tiles == 0 and "No match" or #tiles .. " skins"
		elseif next(cfg.picks) == nil then text = "Click a skin to wear it. Only you see it."
		else text = string.format("%d of your carried weapons skinned. Only you see it.", Skin.live) end
		if status.Text ~= text then status.Text = text end
	end
	arrange()
	refreshStatus()
	S.live[#S.live + 1] = function()
		if os.clock() < nextRead or not Kit.isVisible(skinPage) then return end
		nextRead = os.clock() + 0.25
		refreshStatus()
	end
end

--------------------------------------------------------------------------
-- page switching -- the kit's own tabstrip, so it matches every other module
--------------------------------------------------------------------------

local nativeShow = Shell.show
Shell.show = function(name)
    local ok = nativeShow(name)
    if ok then
        S.page = name
    end
    return ok
end


--------------------------------------------------------------------------
-- lifecycle
--------------------------------------------------------------------------

local function panic()
	cfg.softAim = false
	for _, e in pairs(S.esp) do
		if e.hl then e.hl.Enabled = false end
		if e.bb then e.bb.Enabled = false end
		if e.nb then e.nb.Enabled = false end
	end
	restoreRivals()
	if S.fovDraw then S.fovDraw.Visible = false end
	saveConfig()
	Log.info("panic")
end

local function destroy()
	if not S.alive then return true end
	local saved, saveError = flushConfig()
	if saved == false then return false, saveError end
	if S.shell then
		local ok, why = S.shell.destroy()
		if ok == false then return false, why end
	end
	S.alive = false
	for _, c in ipairs(S.conns) do pcall(function() c:Disconnect() end) end
	table.clear(S.conns)
	wipeEsp()
	Skin.restore()
	if S.fovDraw then pcall(function() S.fovDraw:Remove() end); S.fovDraw = nil end
	pcall(function() screen:Destroy() end)
	G[GKEY] = nil
	closeConfig()
	Log.info("unloaded " .. BUILD_VERSION)
end



Shell.ready()
-- HUB_UI_END
-- The polled sweep alone leaves a rig undrawn for up to one espHz after it
-- appears. logs/bx_tele2.log 14:22:44 caught three respawning enemies alive in
-- Workspace.Characters with no cham for exactly that window. A rig arriving is
-- an event, so listen for it instead of waiting: the handlers only raise a flag
-- and the Heartbeat below still does the work, so the sweep runs at most once
-- per frame no matter how noisy Workspace.ChildAdded is.
local wantSweep = false
local function nudge() wantSweep = true end
connect(Workspace.ChildAdded, nudge)
do
	local chars = Workspace:FindFirstChild("Characters")
	if chars then connect(chars.ChildAdded, nudge) end
	-- The folder itself is replaced between maps.
	connect(Workspace.ChildAdded, function(child)
		if child.Name == "Characters" then connect(child.ChildAdded, nudge) end
	end)
end
local function watchPlayer(plr)
	if plr == LP then return end
	connect(plr.CharacterAdded, nudge)
	connect(plr:GetAttributeChangedSignal("Team"), nudge)
end
for _, plr in ipairs(Players:GetPlayers()) do watchPlayer(plr) end
connect(Players.PlayerAdded, watchPlayer)

-- Census on OUR health dropping. There is no Humanoid on a rig in this game
-- (BLOXSTRIKE.md S1), so @Health on the model is the damage signal, and it must
-- be re-bound on every spawn because the rig is a new instance each time.
do
	local lastHp
	local function watchOwnHealth(char)
		if not char then return end
		lastHp = char:GetAttribute("Health")
		connect(char:GetAttributeChangedSignal("Health"), function()
			local hp = char:GetAttribute("Health")
			if type(hp) == "number" and type(lastHp) == "number" and hp < lastHp then
				damageCensus(hp <= 0 and "death" or string.format("hit -%d", lastHp - hp))
			end
			lastHp = hp
		end)
	end
	watchOwnHealth(LP.Character)
	connect(LP.CharacterAdded, watchOwnHealth)
end

-- Every frame, but nearly free: once dressed it compares a few fields per carried
-- weapon. A new weapon is caught in the frame it is made, before it is drawn.
connect(RunService.Heartbeat, function()
	local ok, why = pcall(Skin.step)
	if not ok and Skin.lastError ~= why then
		Skin.lastError = why
		Log.info("skins: " .. tostring(why))
	end
end)

local acc = 0
connect(RunService.Heartbeat, function(dt)
	acc += dt
	if wantSweep or acc >= cfg.espHz then
		wantSweep = false
		acc = 0
		sweepEsp()
	end
	for _, fn in ipairs(S.live) do pcall(fn) end
end)
-- Gloves are read when the first model of a life is built, so set them at once.
connect(LP.CharacterAdded, function(char)
	if next(cfg.picks) then Skin.gloves(char) end
end)

connect(RunService.RenderStepped, aimStep)
connect(UserInputService.InputBegan, function(input, processed)
	if processed then return end
	if input.KeyCode == Enum.KeyCode.P then panic()
	elseif input.KeyCode == Enum.KeyCode.K then destroy() end
end)
-- Hosted: the hub owns RightShift, so this is inert (hub S6.1 r4).
H.hideBind(function() panel.Visible = not panel.Visible end)

G[GKEY] = { flush = S.flush, destroy = destroy, build = BUILD_VERSION, cfg = cfg, skins = Skin }
Log.info(string.format("boot %s hosted=%s chams=%s healthbars=%s softAim=%s cone=%ddeg strength=%d%% part=%s",
	BUILD_VERSION, tostring(H.hosted), tostring(cfg.chams), tostring(cfg.healthbars),
	tostring(cfg.softAim), cfg.aimFov, cfg.aimStrength, cfg.aimPart))
