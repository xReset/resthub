-- Eleons Hub v2027-01-01.3 -- Quest autoplay, tasks (level, money, quests, craft, farm), auto battle, ESP
--
-- Rung 6 (submits battle input, walks the character, sends claim requests).
-- Automation comes back as the user last left it, for the same account only (user decision 2026-12-23, an
-- approved exception to safety 0.2b; CFG.autoOn, Trip for server changes). Client-only features (ESP, autoskip,
-- rare guard, anti-AFK) persist and are named in the boot log.
--
-- Dump: 2026-12-22T21-33-53Z, PlaceId 135338626509366, universe 10066492989.
-- The live game also runs as place 128481325622882 (boot log 2026-12-22).
-- Script ids below are that dump's; re-check by module path after an update.
-- Proof:
--   battle input     0409 ClientBattleSession:SubmitAsync(input), the call the
--                    game's own ConsoleBattleDriver (0155) makes from code;
--                    input shapes 3609 LegalChoiceOptions, 0395:935 SkillLearn
--   damage           3992 UtilBattle.computeRawDamage, 3995/3993 stats,
--                    BuffInfo tiers, 2780 EffectsRows, 2783 MarksRows
--   catch odds       3602 CaptureUtils.previewCatchPercent, 3600 plate rules
--   grass            1527 LocalWildEncounterHandler sends its own request when
--                    you MOVE inside a shaking tuft; we only walk. Shaking
--                    spots are the "Static" parts GrassEffects.create adds
--   healing          1608 RouteHealerPrompt prompts, 1607 HealingPad models
--   apex             0030:374 CHALLENGE_APEX:request(EntityId)
--   party            1481 PC_SWAP_PARTY_SLOTS(a, b); 1681:292
--                    PC_MOVE_TO_PARTY(id, slot)
--   claims           2030 QuestRemote.claim, 2707:281 ITEM_MAIL_COLLECT_ALL,
--                    1681:284 INCUBATOR_COLLECT(slots), 1231 CHEST_CLAIM(id)
--   eggs             1681:43 INCUBATOR_START(slot, egg, charm, nature), Lobby only (3762)
--   release          PC_RELEASE_ELEONS(ids), only when the user switched it on
--   what pays        3585 battle experience, 3837 trainerRewards, 3026 award lists
--   astral world     3562 protocol node names, 0080 requestRunActionAsync
--   autoskip         1402 DialogueHost:_skipLine (its Next button), 1398
--                    CutsceneSkip skip button, 2488:384 results ContinueButton,
--                    0409 session:SetSpeed
--   instant turns    0409 session:Follow(), used by 0386 JoinIntro
--   pedia            1781 anyMilestoneClaimable, 1867 PEDIA_CLAIM_REWARD:request(id)
--   quests           2027 QuestMarkers.listTargets (the game's own goal), 2022/3834
--                    listGiverStatuses, 1795 trainer rematch state, 1569 gates
--                    open by walking in, prompts via fireproximityprompt
--   walking          own route search over raycasts; StarterPlayer allows 89
--                    degree slopes and 7.2 stud jumps (world_settings.txt)
--   replies          1402 DialogueHost:_choose, 2017 QuestDialogueOffer and 1831
--                    TrainerRematch "Match"/"Exit" buttons
--   leaving battle   0398 ShowExperienceAsync waits for "Dismiss" once per Eleon,
--                    0405 leaves after Fade.toBlackAsync (3549: instant when covered)
--   avoiding         1472 WorldEleons, 3706-3713 reach and speeds, 1530 shaking spots
--   sprint           1773 fires TouchJoinSprint itself; 3792 sets the speed (16 -> 24)
--   crafting         1357/1364 EXCHANGE AcceptOffer for a quest's recipe only
--   identity         3004 SheetData requires sheets lazily; an elevated thread
--                    may not, so game code runs at identity 2
--   travel           1547:84 TRAVEL_TO_MAP:request(route) after canFastTravel
-- Anticheat (anticheat_deep.txt): CLIENT INSPECTION 0, ENFORCEMENT only
-- data-session kicks, LOG MONITORING 3 (0409 forwards battle errors). So this
-- file never prints or warns. Server-side checks are unknown.
-- Never touches a Robux product, pass, skip or shop request.
-- Battle search runs in tools/eleons-engine (Rust) through files in
-- workspace/eleons_engine; without it the built-in damage picker plays.
-- Re-inject safe: self-teardown on load; K = unload/panic.

local BUILD_VERSION = "2027-01-01.3"
local EXPECTED_PLACE = 135338626509366
local EXPECTED_GAME = 10066492989
local GKEY = "__ELEONS_HUB"
local CONFIG_PATH = "configs/eleons_hub.json"
local ENGINE_DIR = "eleons_engine"

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local CoreGui = game:GetService("CoreGui")
local VirtualUser = game:GetService("VirtualUser")
local RunService = game:GetService("RunService")

local LP = Players.LocalPlayer
local G = (getgenv and getgenv()) or _G
if type(G) ~= "table" then G = _G end

if game.GameId ~= EXPECTED_GAME and game.PlaceId ~= EXPECTED_PLACE then return end

if type(G[GKEY]) == "table" and type(G[GKEY].destroy) == "function" then
	local ok = pcall(G[GKEY].destroy)
	if not ok then return end
end

local function makeLogger()
	-- A new session clears the log. Keep the old one: a night of autoplay crosses servers.
	pcall(function()
		local old = readfile("logs/eleons_hub.log")
		local kept = isfile("logs/eleons_history.log") and readfile("logs/eleons_history.log") or ""
		writefile("logs/eleons_history.log", string.sub(kept .. old, -400000))
	end)
	local ok, factory = pcall(function() return loadfile("log.lua")() end)
	if ok and type(factory) == "function" then
		local ok2, logger = pcall(factory, "eleons_hub")
		if ok2 and logger then return logger end
	end
	local rows = {}
	local function add(level, msg)
		rows[#rows + 1] = string.format("[%s] %s", level, tostring(msg))
		pcall(function()
			if type(isfolder) == "function" and not isfolder("logs") and type(makefolder) == "function" then makefolder("logs") end
			writefile("logs/eleons_hub.log", table.concat(rows, "\n") .. "\n")
		end)
	end
	return {
		session = function(msg) rows = {}; add("session", msg) end,
		info = function(msg) add("info", msg) end,
		warn = function(msg) add("warn", msg) end,
		err = function(msg, err) add("err", tostring(msg) .. " " .. tostring(err)) end,
	}
end
local Log = makeLogger()

-- ---------------------------------------------------------------- config
local CFG = {
	-- client-only toggles: persist
	espRare = true, espAll = false, espUncaught = false, espPlaces = false,
	rareAlert = true, rareGuard = true,
	skipDialogue = true, skipCutscenes = true, skipResults = true, fastBattles = true, instantTurns = true, fleeLosing = true, usePotions = true, buySupplies = true, changeServers = true,
	avoidMobs = true, sprint = true,
	antiAfk = true,
	-- choices and pacing: persist
	battleSpeed = 6, thinkDelay = 0.15, engineMs = 250,
	healAt = 45, catchAt = 35, watch = "",
	-- the rung-6 toggles the user left on, and whose account that was
	autoOn = "", autoUser = "", draft = "",
	catchShiny = true, catchLegendary = true, catchMythical = true, catchUncaught = false, catchRare = false, rareHunt = true,
	-- a Legendary or Mythical that is not shiny is beaten like any other
	shinyOnly = false,
	-- while a trainer or Apex is farmed: everyone back to full health after every battle
	healAfter = false,
	-- the Hunt page: which one, how many we had at the start, and what was switched on before
	huntFor = "", huntHad = 0, huntBefore = "",
	-- only one with its hidden passive counts; let go of the others caught since `huntFrom`
	huntHidden = false, huntRelease = false, huntFrom = 0,
	-- only a shiny one of the picked Eleon counts, and nothing else gets a plate meanwhile
	huntShiny = false,
	bestPlate = false, runCommons = false, bestPatch = true, lootFirst = true, extractAt = 25,
	-- the Task page: what Autoplay works on, where it stops and how far it may go
	mode = "all", goalLevel = 45, goalMoney = 0, craftItem = "", craftCount = 1, farmNpc = "", alsoQuests = true,
	playStory = true, newTrainers = true, stopAt = "",
	eggs = true, release = false, releaseFrom = 0, autoCraft = true,
	-- "Craft an item" goes on until the bag holds no more of it
	craftFull = false,
	-- "How many" is made in rounds when the bag cannot take it all: what is still to come
	craftLeft = 0,
	-- no plate left: gather what plates are made of, craft a stock, go on
	farmPlates = false,
	-- off: the party, its order and its held items stay as the user set them
	autoTeam = true,
	-- lost fights against Victrious: user|party|with this party|in all|when
	bossLog = "",
}
local LIMITS = {
	battleSpeed = { 1, 20 }, thinkDelay = { 0.1, 3 }, engineMs = { 50, 1500 },
	healAt = { 5, 95 }, catchAt = { 5, 100 }, extractAt = { 0, 90 },
	goalLevel = { 2, 60 }, goalMoney = { 0, 10000000 }, craftCount = { 1, 99 }, craftLeft = { 0, 99 },
}
-- What the pages still show, plus what the module remembers by itself. Everything else in CFG is fixed: a value saved by
-- an older build must not go on working after its switch is gone.
local KEPT = { autoOn = true, autoUser = true, draft = true, huntFor = true, huntHad = true, huntBefore = true, huntHidden = true, huntShiny = true, huntRelease = true, huntFrom = true, watch = true, catchUncaught = true, shinyOnly = true, healAfter = true,
	catchRare = true, espRare = true, espAll = true, espPlaces = true, battleSpeed = true, antiAfk = true,
	mode = true, goalLevel = true, goalMoney = true, craftItem = true, craftCount = true, craftFull = true, craftLeft = true, farmNpc = true, alsoQuests = true, playStory = true, newTrainers = true,
	stopAt = true, eggs = true, release = true, releaseFrom = true, autoCraft = true, farmPlates = true, autoTeam = true, bossLog = true }
pcall(function()
	if not isfile(CONFIG_PATH) then return end
	local saved = HttpService:JSONDecode(readfile(CONFIG_PATH))
	if type(saved) ~= "table" then return end
	for key, default in CFG do
		local value = saved[key]
		if KEPT[key] and type(value) == type(default) then
			local lim = LIMITS[key]
			CFG[key] = lim and math.clamp(value, lim[1], lim[2]) or value
		end
	end
	if not table.find({ "all", "trainer", "team", "money", "quests", "craft", "npc" }, CFG.mode) then CFG.mode = "all" end
end)

-- CONFIG_WRITER_BEGIN
local ConfigKit = getgenv().__R3ST_HOST and getgenv().__R3ST_HOST.ui
if not ConfigKit then ConfigKit = loadfile("r3st_ui.lua")() end
local configOwner = ConfigKit.configWriter({delay = 0.5, write = function()
        if type(isfolder) == "function" and not isfolder("configs") and type(makefolder) == "function" then makefolder("configs") end
        local snapshot = CFG
        local ok, payload = pcall(HttpService.JSONEncode, HttpService, snapshot)
        if not ok then return false, payload end
        return pcall(writefile, CONFIG_PATH, payload)
end})
local saveConfig, flushConfig, closeConfig = configOwner.save, configOwner.flush, configOwner.close
-- CONFIG_WRITER_END

local S = {
	alive = true, build = BUILD_VERSION, conns = {}, status = "Ready", battleStatus = "No battle",
	-- rung 6: OFF until the last saved state is restored at the end of the mount
	autoBattle = false, autoCatch = false, autoGrind = false, autoHeal = false, autoLead = false, autoLearn = false, autoStory = false, autoGrow = false,
	autoHunt = false,
	autoApex = false, autoQuests = false, autoMail = false, autoPedia = false, autoHatch = false, autoChests = false, autoAstral = false,
	battles = 0, wins = 0, turns = 0, caught = 0, claims = 0, engineTurns = 0, skipped = 0,
}
local lastStatus
local function setStatus(msg)
	S.status = msg
	-- Log what autoplay is doing when it changes, not every percent or distance tick.
	local kind = string.gsub(msg, "%d+", "#")
	if kind ~= lastStatus then lastStatus = kind; Log.info("status: " .. msg) end
end
do
	local on = {}
	for key, value in CFG do if value == true then on[#on + 1] = key end end
	table.sort(on)
	Log.session(string.format("armed build=%s place=%s automation=%s resumed=%s", BUILD_VERSION, tostring(game.PlaceId),
		CFG.autoOn ~= "" and CFG.autoUser == tostring(LP.UserId) and CFG.autoOn or "OFF", table.concat(on, ",")))
end

-- ---------------------------------------------------------------- game modules
-- The game's own modules, required lazily. A missing one disables its feature.
local PATHS = {
	Session = "Client.Systems.Battle.Session.ClientBattleSession",
	ViewQuery = "Client.Systems.Battle.Session.ViewQuery",
	Hooks = "Client.Systems.Battle.Session.BattleOverworldHooks",
	Legal = "Shared.Modules.Battle.Contracts.LegalChoiceOptions",
	Capture = "Shared.Modules.Battle.CaptureUtils",
	PlateRules = "Shared.Modules.Battle.CapturePlateRules",
	Stats = "Shared.Utils.EleonUtils.UtilEleonIndividual",
	Skills = "Shared.Utils.EleonUtils.UtilEleonSkills",
	Data = "Shared.GameData",
	EffectRows = "Framework.CompiledSheets.EffectsRows",
	PassiveRows = "Framework.CompiledSheets.PassivesRows",
	Sheets = "Framework.SheetData",
	Nodes = "Framework.Nodes",
	ClientData = "Client.Modules.ClientData",
	Available = "Shared.Modules.Eleons.EleonAvailability",
	Grass = "Shared.Modules.Eleons.GrassSpawnData",
	PlayerMap = "Shared.Modules.PlayerMap",
	MapAccess = "Shared.Modules.MapAccess",
	PlayerStats = "Shared.Modules.PlayerStats",
	Pedia = "Shared.Modules.Eleons.Pedia",
	PediaLive = "Client.Systems.Pedia.PediaLiveData",
	QuestDefs = "Shared.Modules.Quests.QuestDefs",
	QuestState = "Shared.Modules.Quests.QuestState",
	QuestLog = "Shared.Modules.Quests.QuestLog",
	QuestRules = "Client.Systems.Quests.QuestRules",
	QuestRemote = "Client.Systems.Quests.QuestRemote",
	ChestProgress = "Shared.Modules.Chest.ChestProgress",
	Astral = "Shared.Modules.AstralWorld.AstralWorldProtocol",
	Markers = "Client.Systems.Quests.QuestMarkers",
	Jobs = "Shared.Modules.Quests.RouteOneJobs",
	Trainers = "Client.Systems.Npc.Encounter.TrainerRegistry",
	Rematch = "Client.Systems.Npc.Encounter.EncounterRematch",
	NpcParty = "Shared.Modules.Npc.NpcPartyData",
	GateDoors = "Shared.Modules.Gates.GateDoors",
	Exchange = "Client.Systems.ShopVendors.Runtime.ExchangeRemote",
	CraftAdapter = "Client.Systems.Crafting.CraftingAdapter",
	ItemCap = "Client.Systems.Bag.Data.BagItemCap",
	TrainerLevels = "Shared.Modules.TrainerLevels",
	Fusion = "Framework.Helpers.Utils.UtilFusion.Fusion",
	ItemRows = "Framework.CompiledSheets.ItemUseRows",
	Status = "Shared.Utils.MarkUtils.StatusUtil",
	Puzzles = "Shared.Modules.GymPuzzle.GymPuzzleConfig",
	PuzzleRules = "Shared.Modules.GymPuzzle.GymPuzzleRules",
	Items = "Framework.CompiledSheets.ItemsRows",
	Evolution = "Shared.Modules.Eleons.EvolutionRules",
	EvolutionScene = "Client.Systems.Eleons.Evolution.EvolutionCutscene",
	Dsl = "Shared.Modules.Quests.QuestDsl",
	Feed = "Client.Systems.Quests.QuestMarkerFeed",
	RouteInfo = "Shared.Modules.RouteContents",
	Tags = "Framework.PlayerDataManager.PlayerDataTags",
	Fade = "Shared.Gui.Functions.Fade",
	Cover = "Client.Systems.Battle.World.WildTransition.WildTransition",
	Controls = "Client.UI.GameplayControls",
	Sprint = "Shared.Modules.Movement.SprintSimulation",
	Settings = "Shared.Modules.PlayerSettings",
	Rewards = "Shared.Modules.Battle.BattleRewards",
	Eggs = "Shared.Modules.Incubator.IncubatorEggs",
	Incubator = "Shared.Modules.Incubator.IncubatorRules",
	ApexRespawn = "Shared.Modules.Eleons.Overworld.ApexEleonRespawn",
}
-- Framework.SheetData (3004/SheetDataLoader) requires each sheet on first index.
-- An elevated thread may not run that require ("Cannot require a non-RobloxScript
-- module"), so game code runs at the game's own identity 2. CoreGui work does not.
local canSwitch = type(getthreadidentity) == "function" and type(setthreadidentity) == "function"
local HUB_IDENTITY = canSwitch and getthreadidentity() or nil
local function identity(level) if canSwitch then pcall(setthreadidentity, level) end end
local function runAs(level, fn, ...)
	if not canSwitch then return fn(...) end
	local previous = getthreadidentity()
	identity(level)
	local result = table.pack(pcall(fn, ...))
	identity(previous)
	if not result[1] then error(result[2], 0) end
	return table.unpack(result, 2, result.n)
end
local function asGame(fn, ...) return runAs(2, fn, ...) end
local function spawnGame(fn) task.spawn(function() identity(2) fn() end) end
local loaded, missingAt = {}, {}
local function lib(name)
	local hit = loaded[name]
	if hit ~= nil then return hit end
	if missingAt[name] and os.clock() - missingAt[name] < 20 then return nil end
	local node = RS
	for part in string.gmatch(PATHS[name], "[^%.]+") do node = node and node:FindFirstChild(part) end
	local ok, value = false, "not found"
	if node then ok, value = pcall(asGame, require, node) end
	if ok and value ~= nil then loaded[name] = value; return value end
	if not missingAt[name] then Log.warn("module " .. name .. " unavailable: " .. tostring(value)) end
	missingAt[name] = os.clock()
	return nil
end
local function node(name)
	local Nodes = lib("Nodes")
	if not Nodes then return nil end
	local ok, value = pcall(function() return Nodes.get(name) end)
	return ok and value or nil
end
-- Mirrors the callers' request():Timeout():Wait(). Returns ok, detail.
local function request(name, ...)
	local target = node(name)
	if not target then return false, name .. " is missing" end
	local args, timedOut = table.pack(...), false
	local ok, a, b = pcall(function()
		local handle = target:request(table.unpack(args, 1, args.n))
		handle:Timeout(10, function() timedOut = true end)
		return handle:Wait()
	end)
	-- The reply may resume this thread at another identity.
	identity(2)
	if not ok then return false, a end
	if timedOut then return false, "timed out" end
	return a ~= false and a ~= nil, b
end

local dueAt = {}
local function due(key, gap)
	local now = os.clock()
	if dueAt[key] and now < dueAt[key] then return false end
	dueAt[key] = now + gap
	return true
end

-- ELEONS_BRAIN_BEGIN
-- Pure decisions over a battle view. `L(name)` supplies the game modules, so
-- tests can run this block with fixtures.
local Brain = {}
do
	local STATS = { "ATK", "DEF", "MATK", "MDEF", "Speed" }
	local STAGES = { "ATK", "DEF", "MATK", "MDEF", "Speed", "Accuracy", "Evasion" }
	local MAJOR = { "burn", "poison", "envenom", "paralyze", "freeze", "sleep", "sleepy", "panic" }
	local EFFECT_FIELDS = { "When", "Do", "Affects", "What", "Amount", "Chance", "Conditions", "Lasts" }

	function Brain.new(L)
		local B = {}

		-- Records and battle options name some moves by their sheet id: Mind Meld is "PS2" and Hold Back "BA17" in a friend's log. 3544: `name` is that id, `displayName` the name.
		local called = {}
		function B.called(name)
			if type(name) ~= "string" then return name end
			if not called[name] then
				local info = L("Data").findSkill(name)
				if not info then return name end
				called[name] = info.displayName or info.name or name
			end
			return called[name]
		end
		B.HOLD = { ["Hold Back"] = true }

		function B.skillRow(name)
			local info = L("Data").findSkill(name)
			if not info then return nil end
			local rows, source = {}, L("EffectRows") or {}
			for _, key in ipairs(info.effects or {}) do
				local row = source[key]
				if row then
					local out = {}
					for _, field in ipairs(EFFECT_FIELDS) do
						if row[field] ~= nil then out[field] = tostring(row[field]) end
					end
					rows[#rows + 1] = out
				end
			end
			local hits = info.hitTimes
			return { type = info.typeName, cat = info.categoryName, power = info.power, acc = info.accuracy,
				prio = info.priority, min = hits and hits[1], max = hits and hits[2], target = info.targetingType, traits = info.skillTypes, effects = rows }
		end

		function B.passives(view, species)
			local names = {}
			for key, value in view and view.Passives or {} do
				if type(value) == "string" then names[#names + 1] = value
				elseif type(value) == "table" and type(value.Name) == "string" then names[#names + 1] = value.Name
				elseif type(key) == "string" then names[#names + 1] = key end
			end
			local sheets = L("Sheets")
			local row = sheets and sheets.Eleon and sheets.Eleon[species]
			if #names == 0 and row and type(row.Passive) == "string" then names[1] = row.Passive end
			return names
		end
		-- The passive and held item rows that change damage; the engine reads their conditions.
		local MODS = { ModifyOutgoingDamage = true, ModifyIncomingDamage = true, ModifyPower = true, ModifyStat = true, ModifyStab = true, OnSwitchIn = true, OnHpCheck = true }
		function B.mods(names, held)
			local out, item = {}, type(held) == "string" and (L("Items") or {})[held] or nil
			local function add(list)
				for _, key in ipairs(list or {}) do
					local row = (L("EffectRows") or {})[key]
					if row and MODS[row.When] then
						local copy = {}
						for _, field in ipairs(EFFECT_FIELDS) do if row[field] ~= nil then copy[field] = tostring(row[field]) end end
						out[#out + 1] = copy
					end
				end
			end
			for _, name in ipairs(names) do local passive = (L("PassiveRows") or {})[name]; add(passive and passive.Effects) end
			add(item and item.Effects)
			return out
		end
		-- Types a passive makes harmless: a TryHit/NoEffect row on "MoveType:X".
		function B.immunities(view, species)
			local out = {}
			for _, name in ipairs(B.passives(view, species)) do
				local passive = (L("PassiveRows") or {})[name]
				for _, key in ipairs(passive and passive.Effects or {}) do
					local effect = (L("EffectRows") or {})[key]
					if effect and effect.When == "TryHit" and effect.Do == "NoEffect" then
						local kind = string.match(tostring(effect.Conditions or ""), "^MoveType:(%a+)")
						if kind then out[#out + 1] = kind end
					end
				end
			end
			return out
		end

		local function typesOf(info)
			local out = {}
			if info.typeName1 and info.typeName1 ~= "" then out[1] = info.typeName1 end
			if info.typeName2 and info.typeName2 ~= "" and info.typeName2 ~= info.typeName1 then out[#out + 1] = info.typeName2 end
			return out
		end

		-- An owned record (party, box or view.Own).
		function B.ownMon(record, view)
			local info = L("Data").findEleon(record.Name)
			if not info then return nil end
			local species = view and view.Species or record.Name
			-- 3991: a record has no Id of its own, only the view has one. Named by species, no swap to a certain member was ever found.
			local mon = { id = tostring(view and view.Id or record.Id or record.Name), lvl = record.Level, st = {}, skills = {}, pp = {},
				types = view and view.Types or typesOf(L("Data").findEleon(species) or info),
				immune = B.immunities(view, species), mods = B.mods(B.passives(view, species), record.HeldItem) }
			for i, stat in ipairs(STATS) do mon.st[i] = L("Stats").getStat(record, stat, species) end
			mon.max = view and view.MaxHealth or L("Stats").getMaxHealth(record)
			mon.hp = view and view.Health or record.Health
			for _, skill in record.Skills or {} do
				if L("Data").findSkill(skill.Name) then
					mon.skills[#mon.skills + 1] = skill.Name
					local uses = tonumber(skill.Uses) or 99
					mon.pp[#mon.pp + 1] = math.clamp(uses, 0, 99)
				end
			end
			mon.known = #mon.skills
			return #mon.skills > 0 and mon or nil
		end

		-- A species at a level with average individual stats. `quality` is 0..31.
		function B.wildMon(species, level, quality, seen)
			local info = L("Data").findEleon(species)
			if not info then return nil end
			local mon = { id = species, lvl = level, st = {}, skills = {}, types = typesOf(info), immune = B.immunities(nil, species), mods = B.mods(B.passives(nil, species)) }
			for i, stat in ipairs(STATS) do
				mon.st[i] = L("Stats").computeStat(info["base" .. stat], quality, 0, level, nil, stat)
			end
			mon.max = L("Stats").computeStat(info.baseHP, quality, 0, level, nil, "HP")
			mon.hp = mon.max
			local has = {}
			local function add(name)
				if type(name) == "string" and not has[name] and L("Data").findSkill(name) then
					has[name] = true
					mon.skills[#mon.skills + 1] = name
				end
			end
			for _, name in ipairs(seen or {}) do add(name) end
			mon.known = #mon.skills
			local ok, pool = pcall(L("Skills").getAvailableSkills, info, level)
			for _, name in ipairs(ok and pool or {}) do add(name) end
			return #mon.skills > 0 and mon or nil
		end

		-- A trainer's real team: 3105 PartyEleons through NpcPartyData, built like the server's
		-- buildCreatorEleons (3810). Star points it leaves out are random there: 15 is the middle.
		local parties = {}
		local POINTS = { HP = { "RP_HP", "TP_HP" }, ATK = { "R_ATK", "TP_ATK" }, DEF = { "R_DEF", "TP_DEF" },
			MATK = { "R_MATK", "TP_MATK" }, MDEF = { "R_MDEF", "TP_MDEF" }, Speed = { "R_Spd", "TP_Spd" } }
		-- What really stood there, kept from the first turn. Victrious (live 19:22) has 655 health instead of the 170 his
		-- sheet gives, and two allies who fight beside him from the start: three attacks a turn.
		B.lineFile = "configs/eleons_lineups.json"
		function B.lineups()
			if not B.lines then
				B.lines = {}
				pcall(function()
					local saved = isfile(B.lineFile) and HttpService:JSONDecode(readfile(B.lineFile))
					if type(saved) == "table" and saved.v == 1 and type(saved.lines) == "table" then B.lines = saved.lines end
				end)
			end
			return B.lines
		end
		function B.keepLineup(battle, side, foe)
			if #foe.active < 2 then return end
			local names = {}
			for _, seat in battle.Seats do if seat.Side ~= side and type(seat.Npc) == "string" then names[#names + 1] = seat.Npc end end
			if #names == 0 then return end
			local mons = {}
			for i, mon in ipairs(foe.mons) do
				if mon.hp < mon.max then return end
				mons[i] = table.clone(mon)
				mons[i].id, mons[i].species = mon.species or mon.id, nil
				mons[i].stage, mons[i].status, mons[i].left, mons[i].cnt, mons[i].beam = nil, nil, nil, nil, nil
			end
			local new = false
			for _, name in ipairs(names) do
				new = new or B.lineups()[name] == nil
				B.lineups()[name] = { mons = mons, active = table.clone(foe.active), fresh = true }
			end
			if new then
				Log.info(string.format("line-up of %s: %d on the field, %d health in front", table.concat(names, ","), #foe.active, mons[1].max))
				pcall(function() writefile(B.lineFile, HttpService:JSONEncode({ v = 1, lines = B.lines })) end)
			end
		end
		function B.party(npc)
			local seen = B.lineups()[npc]
			if seen then
				-- A saved line-up may be older than what the engine knows about passives.
				if not seen.fresh then
					seen.fresh = true
					for _, mon in ipairs(seen.mons) do
						local ok, mods = pcall(function() return B.mods(B.passives(nil, mon.id)) end)
						if ok and #mods > 0 then mon.mods = mods end
					end
				end
				return seen.mons
			end
			if parties[npc] ~= nil then return parties[npc] or nil end
			local ok, out = pcall(function()
				local Party, list = L("NpcParty"), {}
				for _, member in ipairs(Party.findParty(Party.getPartyIdForNpc(npc))) do
					local row = member.Row
					local info = assert(L("Data").findEleon(row.EleonID), "unknown species")
					local known = Party.resolveSkills and Party.resolveSkills(row.EleonID, row.Level, row.Skills or {}) or nil
					local mon = assert(B.wildMon(row.EleonID, row.Level, 15, known))
					if known and #known > 0 then
						mon.known = 0
						for _, name in ipairs(known) do if L("Data").findSkill(name) then mon.known = mon.known + 1 end end
						for i = #mon.skills, mon.known + 1, -1 do table.remove(mon.skills, i) end
					end
					local function stat(name, base)
						local points = POINTS[name]
						local nature = type(row.Nature) == "string" and row.Nature ~= "" and row.Nature or nil
						return L("Stats").computeStat(base, tonumber(row[points[1]]) or 15, tonumber(row[points[2]]) or 0, row.Level, nature, name)
					end
					for i, name in ipairs(STATS) do mon.st[i] = stat(name, info["base" .. name]) end
					mon.max = stat("HP", info.baseHP)
					mon.hp = mon.max
					local names = type(row.Passive) == "string" and row.Passive ~= "" and { row.Passive } or B.passives(nil, row.EleonID)
					mon.mods = B.mods(names, row.HeldItem)
					list[#list + 1] = mon
				end
				return list
			end)
			parties[npc] = ok and #out > 0 and out or false
			return parties[npc] or nil
		end

		local DOTS = { "swarm", "snare", "drain_seed", "mend", "vortexed" }
		local function dotsOf(view)
			local out = {}
			for _, name in ipairs(DOTS) do
				local mark = view and view.Marks and view.Marks[name]
				if mark then out[#out + 1] = { name = name, left = type(mark) == "table" and tonumber(mark.TurnsRemaining) or 0 } end
			end
			return out
		end
		local function battleState(mon, view)
			mon.stage = {}
			for i, stat in ipairs(STAGES) do mon.stage[i] = view.Stages and view.Stages[stat] or 0 end
			for _, mark in ipairs(MAJOR) do
				local found = view.Marks and view.Marks[mark]
				if found then
					mon.status = mark
					mon.left = found.TurnsRemaining
					mon.cnt = 0
				end
			end
			return mon
		end

		function B.foeMon(battle, view, fallbackLevel)
			local seen, seat = view.Seen or {}, battle.Seats[view.Seat] or {}
			local trained = seat.Npc ~= nil or seat.User ~= nil or seat.BossEleon ~= nil or view.Elite
			local species = view.Species or seen.Species
			local mon = B.wildMon(species, seen.Level or fallbackLevel or 20, trained and 31 or 15, seen.Skills)
			if not mon then return nil end
			for _, real in ipairs(seat.Npc and B.party(seat.Npc) or {}) do
				if real.id == species and real.lvl == mon.lvl then
					local skills, known = mon.skills, mon.known
					mon = table.clone(real)
					-- Generated sets are unknown until a move is shown.
					if real.known == 0 then mon.skills, mon.known = skills, known end
					break
				end
			end
			mon.id, mon.species = tostring(view.Id), species
			-- A gathering beam: how many turns until it fires. A super effective hit breaks it, stuns and hardens.
			local beam = view.Marks and view.Marks.nature_beam_charge
			mon.beam = beam and (type(beam) == "table" and tonumber(beam.TurnsRemaining) or 1) or nil
			mon.max = view.MaxHealth or mon.max
			mon.hp = view.Health or mon.max
			if view.Types and #view.Types > 0 then mon.types = view.Types end
			mon.immune = B.immunities(view, species)
			return battleState(mon, view)
		end

		local function sideOf(battle, id)
			local eleon = battle.Eleons[id]
			local seat = eleon and battle.Seats[eleon.Seat]
			return seat and seat.Side
		end

		function B.foesOnField(battle, seat)
			local mine, out = battle.Seats[seat] and battle.Seats[seat].Side, {}
			for _, slot in battle.FieldSlots do
				local id = slot.Occupant
				if id and slot.Side ~= mine and battle.Eleons[id] and not battle.Eleons[id].Fainted then out[#out + 1] = id end
			end
			table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
			return out
		end

		function B.isWild(battle, id)
			local eleon = battle.Eleons[id]
			local seat = eleon and battle.Seats[eleon.Seat]
			return seat ~= nil and seat.User == nil and seat.Npc == nil
		end

		-- Builds the search request for one field slot. Returns request, key -> option.
		function B.request(battle, seat, options)
			local slot = battle.FieldSlots[options[1].FieldSlot]
			local active = slot and slot.Occupant
			local mine = battle.Eleons[active]
			if not mine or not mine.Own then return nil, "no active Eleon" end
			local req = { kind = "turn", me = { active = 0, mons = {} }, foe = { active = {}, mons = {}, hidden = 0 }, options = {}, skills = {} }
			local mySlots, foeSlots = {}, {}
			local function addOwn(id)
				local view = battle.Eleons[id]
				if mySlots[id] or #req.me.mons >= 6 or not view or not view.Own then return end
				local mon = B.ownMon(view.Own, view)
				if not mon then return end
				battleState(mon, view)
				mon.hp = view.Fainted and 0 or mon.hp
				mySlots[id] = #req.me.mons
				req.me.mons[#req.me.mons + 1] = mon
			end
			addOwn(active)
			if mySlots[active] == nil then return nil, "active Eleon has no moves" end
			-- Only reserves that may be sent in; allies already standing in doubles are not ours to swap.
			for _, option in ipairs(options) do if option.Kind == "Swap" then addOwn(option.Incoming) end end
			req.me.stun = mine.Marks and mine.Marks.stun ~= nil or false
			req.me.recover = mine.Marks and mine.Marks.recovering ~= nil or false
			local myside = sideOf(battle, active)
			local function addFoe(id)
				local view = battle.Eleons[id]
				if foeSlots[id] or #req.foe.mons >= 6 or not view or view.Fainted then return end
				local mon = B.foeMon(battle, view, mine.Own.Level)
				if not mon then return end
				foeSlots[id] = #req.foe.mons
				req.foe.mons[#req.foe.mons + 1] = mon
			end
			local field = B.foesOnField(battle, seat)
			req.me.marks, req.foe.marks = dotsOf(mine), dotsOf(battle.Eleons[field[1]])
			for _, id in ipairs(field) do
				addFoe(id)
				if foeSlots[id] then req.foe.active[#req.foe.active + 1] = foeSlots[id] end
			end
			if #req.foe.active == 0 then return nil, "no foe visible" end
			B.keepLineup(battle, myside, req.foe)
			for id in battle.Eleons do if sideOf(battle, id) ~= myside then addFoe(id) end end
			local human, npc = false, false
			for index, other in battle.Seats do
				if other.Side ~= myside then
					local hidden = tonumber(other.Hidden) or 0
					-- The trainer's team is known: whoever has not shown up yet is still to come.
					local left = table.clone(hidden > 0 and other.Npc and B.party(other.Npc) or {})
					for _, view in battle.Eleons do
						if view.Seat == index then
							for i, mon in ipairs(left) do
								if mon.id == (view.Species or view.Seen and view.Seen.Species) and mon.lvl == (view.Seen and view.Seen.Level) then table.remove(left, i) break end
							end
						end
					end
					for _, mon in ipairs(left) do
						if hidden > 0 and #req.foe.mons < 6 then req.foe.mons[#req.foe.mons + 1] = mon; hidden = hidden - 1 end
					end
					req.foe.hidden = req.foe.hidden + hidden
					human = human or other.User ~= nil
					npc = npc or other.Npc ~= nil or other.BossEleon ~= nil
				end
			end
			-- People punish mistakes; wild Eleons mostly do not.
			req.foeGreedy = human and 0 or npc and 0.25 or 0.5
			local byKey = {}
			for i, option in ipairs(options) do
				local row
				if option.Kind == "Skill" and table.find(req.me.mons[1].skills, option.Skill) then
					row = { key = i, skill = option.Skill, target = foeSlots[option.Target] }
				elseif option.Kind == "Swap" and mySlots[option.Incoming] then
					row = { key = i, swap = mySlots[option.Incoming] }
				end
				if row then req.options[#req.options + 1] = row; byKey[i] = option end
			end
			if #req.options == 0 then return nil, "no move or swap" end
			return B.finish(req), byKey
		end
		-- Hold Back never ends a fight, and the search does not know that: up to 16 turns in a row went at a foe with 1 health
		-- (a friend's log, 2026-12-29). While another move can do damage the search does not see it; B.catch still does.
		function B.finisher(req, i)
			local mon, hold, other = req.me.mons[i], nil, false
			local function hits(name) local row = req.skills[name] return row ~= nil and (tonumber(row.power) or 0) > 0 and not B.HOLD[B.called(name)] end
			for n, name in ipairs(mon.skills) do
				if B.HOLD[B.called(name)] then hold = n else other = other or hits(name) and (not mon.pp or (mon.pp[n] or 99) > 0) end
			end
			if not hold or not other then return end
			local name, left = mon.skills[hold], {}
			if i == (req.me.active or 0) + 1 and req.kind == "turn" then
				other = false
				for _, row in ipairs(req.options) do
					other = other or row.skill ~= nil and hits(row.skill)
					if row.skill ~= name then left[#left + 1] = row end
				end
				if not other then return end
				req.options = left
			end
			mon = table.clone(mon)
			mon.skills = table.clone(mon.skills)
			table.remove(mon.skills, hold)
			if mon.pp then mon.pp = table.clone(mon.pp); table.remove(mon.pp, hold) end
			mon.known, mon.hold = #mon.skills, (not req.me.mons[i].pp or (req.me.mons[i].pp[hold] or 99) > 0) and name or nil
			req.me.mons[i] = mon
		end
		function B.finish(req)
			for _, team in ipairs({ req.me.mons, req.foe.mons }) do
				for _, mon in ipairs(team) do
					for _, name in ipairs(mon.skills) do req.skills[name] = req.skills[name] or B.skillRow(name) end
				end
			end
			for i in ipairs(req.me.mons) do B.finisher(req, i) end
			req.chart = L("Data").getEleonTypesData()
			return req
		end
		-- Who to send in after a faint: each candidate is searched as the one on the field.
		function B.replace(battle, seat, ids)
			local options, slot = {}, nil
			for i, held in battle.FieldSlots do if held.Side == battle.Seats[seat].Side then slot = slot or i end end
			for _, id in ipairs(ids) do options[#options + 1] = { Kind = "Swap", FieldSlot = slot, Incoming = id } end
			local fake = table.clone(battle)
			fake.FieldSlots = table.clone(battle.FieldSlots)
			fake.FieldSlots[slot] = { Side = battle.Seats[seat].Side, Occupant = ids[1] }
			table.remove(options, 1)
			local req, byKey
			if #options > 0 then req, byKey = B.request(fake, seat, options) end
			if not req then return nil, byKey end
			req.kind, req.me.marks = "replace", {}
			req.options[#req.options + 1] = { key = 0, swap = 0 }
			byKey[0] = { Incoming = ids[1] }
			return req, byKey
		end
		-- My team, healed, against a trainer's real team, once per possible lead.
		function B.fight(records, npc)
			local foes = B.party(npc)
			if not foes then return nil end
			local req, ids = { kind = "replace", foeGreedy = 0.25, me = { active = 0, mons = {} }, foe = { active = { 0 }, mons = foes, hidden = 0 }, options = {}, skills = {} }, {}
			for id, record in records do
				local ok, mon = pcall(B.ownMon, record)
				if ok and mon and #req.me.mons < 6 then
					mon.hp = mon.max
					ids[#ids + 1] = id
					req.options[#req.options + 1] = { key = #ids, swap = #req.me.mons }
					req.me.mons[#req.me.mons + 1] = mon
				end
			end
			if #ids == 0 then return nil end
			if B.lineups()[npc] then req.foe.active = table.clone(B.lineups()[npc].active) end
			return B.finish(req), ids
		end

		-- Same formula as UtilBattle.computeRawDamage at a chosen roll.
		function B.damage(req, a, d, name, roll, crit)
			local s = req.skills[name]
			if not s or not s.power or s.power <= 0 then return 0 end
			local mult = 1
			if table.find(d.immune or {}, s.type) then return 0 end
			for _, kind in ipairs(d.types) do mult = mult * ((req.chart[s.type] or {})[kind] or 1) end
			if mult == 0 then return 0 end
			local ai, di = s.cat == "Magical" and 3 or 1, s.cat == "Magical" and 4 or 2
			local function tier(mon, i)
				local n = mon.stage and mon.stage[i] or 0
				return n >= 0 and (2 + n) / 2 or 2 / (2 - n)
			end
			local power = s.power
			if a.status == "burn" and s.cat ~= "Magical" or a.status == "freeze" and s.cat == "Magical" then power = power * 0.5 end
			local ratio = math.floor(a.st[ai] * tier(a, ai)) / math.max(1, math.floor(d.st[di] * tier(d, di)))
			local stab = table.find(a.types, s.type) and 1.5 or 1
			return math.floor(((a.lvl * 2 / 5 + 2) * power * ratio / 50 + 2) * stab * mult * roll * (crit and 1.5 or 1))
		end

		local function hitsOf(s, most) return most and (s.max or s.min or 1) or ((s.min or 1) + (s.max or s.min or 1)) / 2 end

		local function reach(req, a, d)
			local best = 0
			for _, name in ipairs(a.skills) do
				local s = req.skills[name]
				best = math.max(best, B.damage(req, a, d, name, 0.925) * hitsOf(s) * math.min(1, (s.acc or 100) / 100))
			end
			return math.min(1, best / math.max(1, d.hp))
		end

		-- Used when the engine is not running.
		function B.fallback(req)
			local me, best, bestScore = req.me.mons[req.me.active + 1], nil, -math.huge
			for _, row in ipairs(req.options) do
				local foe = req.foe.mons[(row.target or req.foe.active[1]) + 1]
				local score
				if row.skill then
					local s = req.skills[row.skill]
					local hit = B.damage(req, me, foe, row.skill, 0.925) * hitsOf(s)
					score = math.min(1.2, hit / math.max(1, foe.hp)) * math.min(1, (s.acc or 100) / 100)
					if hit >= foe.hp then score = score + 0.3 + math.max(0, s.prio or 0) * 0.1 end
					if hit == 0 then score = 0.02 end
				else
					local mon = req.me.mons[row.swap + 1]
					-- Swapping gives the foe a free hit, so it has to be clearly better.
					local gain = (reach(req, mon, foe) - reach(req, foe, mon)) - (reach(req, me, foe) - reach(req, foe, me))
					score = gain > 0.9 and 0.5 + gain / 2 or -1
				end
				if score > bestScore then best, bestScore = row.key, score end
			end
			return best
		end

		-- A small battle search for everyone without the engine: the same rules (games/eleons/tools/eleons-engine/src/sim.rs)
		-- played out a few hundred times per decision instead of a few hundred thousand.
		B.sim = {}
		do
			local Sim, floor, random = B.sim, math.floor, math.random
			local STAT = { ATK = 1, DEF = 2, MATK = 3, MDEF = 4, Speed = 5, Accuracy = 6, Evasion = 7 }
			local ACC = { 0.25, 0.33, 0.4, 0.5, 0.6, 0.75, 1, 1.33, 1.66, 2, 2.5, 3, 4 }
			local CRIT = { 1 / 24, 0.125, 0.5, 1 }
			local HARD = { burn = true, poison = true, envenom = true, paralyze = true, freeze = true, sleep = true }
			local LASTING = { swarm = { 1 / 8, 3, true }, snare = { 1 / 16, 3, true }, drain_seed = { 1 / 16, 255, false, true }, mend = { -1 / 16, 5 }, vortexed = { 0, 2, true } }
			local MULT = {}
			for n = -6, 6 do MULT[n] = n >= 0 and (2 + n) / 2 or 2 / (2 - n) end
			local function dotOf(name, left)
				local row = LASTING[name]
				return row and { frac = row[1], left = left and left > 0 and left or row[2], trap = row[3] == true, drain = row[4] == true, seed = name == "drain_seed" }
			end
			local function trim(text) return string.match(text, "^%s*(.-)%s*$") end
			-- "ceil(Damage * 0.5)" -> 0.5, "MaxHp / 4" -> 0.25
			local function factor(text)
				local times, over = string.match(text, "%*%s*([%d%.]+)"), string.match(text, "/%s*([%d%.]+)")
				return tonumber(times) or over and 1 / math.max(1, tonumber(over) or 1) or 1
			end
			local FAILS = { ["not IsFirstTurn"] = { "first", true }, ["ConsecutiveUses > 0"] = { "noRepeat", true }, ["FullHp"] = { "notFull", true },
				["FullHp and not HasMark:major_status"] = { "notFull", true }, ["Hp <= floor(MaxHp / 2)"] = { "minHp", 0.5 }, ["Hp <= floor(MaxHp / 4)"] = { "minHp", 0.25 }, ["not HasMark:Sleep"] = { "asleep", true } }
			local function skill(name, row)
				local aim = row.target or ""
				local lo = math.clamp(tonumber(row.min) or 1, 1, 10)
				local k = { name = name, type = row.type, magical = row.cat == "Magical", power = tonumber(row.power) or 0, acc = (tonumber(row.acc) or 0) / 100, prio = tonumber(row.prio) or 0,
					lo = lo, hi = math.max(lo, math.clamp(tonumber(row.max) or lo, 1, 10)), crit = 1, minHp = 0, effs = {}, traits = row.traits or {},
					foe = not (aim == "Self" or string.find(aim, "Ally") or string.find(aim, "Allied")) }
				k.hits = (k.lo + k.hi) / 2
				for _, r in ipairs(row.effects or {}) do
					local when, act, what, amount, cond, aff = r.When or "", r.Do or "", r.What or "", tostring(r.Amount or ""), r.Conditions or "", r.Affects or ""
					local me, run = aff == "Self", when == "OnHitDealt" or when == "AfterMove"
					local chance = r.Chance == nil and 1 or (tonumber(r.Chance) or 100) / 100
					local function add(kind, a, b, c) k.effs[#k.effs + 1] = { chance, kind, me, a, b, c } end
					if (me or aff == "Target" or aff == "") and not string.find(cond, "IsAlly") and not string.find(cond, "not Target.IsFoe") and not string.find(cond, "Field.", 1, true) then
						if act == "ChangeStages" and run and not string.find(what, "|", 1, true) then
							for part in string.gmatch(what, "[^,]+") do
								local stat, by = string.match(part, "^(.-):(.+)$")
								by = tonumber((string.gsub(trim(by or amount), "^%+", ""))) or 0
								stat = trim(stat or part)
								if by ~= 0 and stat == "All" then for i = 1, 5 do add("stage", i, by) end elseif by ~= 0 and STAT[stat] then add("stage", STAT[stat], by) end
							end
						elseif act == "AddMark" and run then
							if what == "stun" then add("stun") elseif what == "recovering" then add("recover")
							elseif what == "protect" then k.guard = true
							elseif LASTING[what] then add("dot", what)
							else
								local marks = {}
								for mark in string.gmatch(what, "[^|]+") do mark = trim(mark); if HARD[mark] or mark == "sleepy" or mark == "panic" then marks[#marks + 1] = mark end end
								if #marks > 0 then add("mark", marks, tonumber(string.match(tostring(r.Lasts or ""), "^Acts:(%d+)")) or 0) end
							end
						elseif act == "Heal" and run and me then add("heal", string.find(amount, "Damage") ~= nil, factor(amount))
						elseif (act == "Damage" or act == "PayHp") and run and me then add("heal", string.find(amount, "Damage") ~= nil, -factor(amount))
						elseif act == "Faint" and run and me then add("faint")
						elseif act == "SwitchOut" and when == "AfterMove" and me then add("leave")
						elseif act == "Add" and when == "ModifyCritChance" then k.crit = math.min(4, k.crit + 1)
						elseif act == "Charge" then k.charge, k.beam = true, what == "nature_beam_charge"
						elseif act == "Fail" and when == "TryMove" and FAILS[cond] then k[FAILS[cond][1]] = FAILS[cond][2]
						elseif when == "ModifyPower" and act == "Set" and string.find(amount, "MaxHp - Hp", 1, true) then k.missing = true
						elseif when == "ModifyPower" and act == "Multiply" then
							if string.find(amount, "ConsecutiveUses") then k.ramps = true elseif cond == "HasMark:major_status" then k.hurt = true
							elseif string.find(cond, "Target.HasMark:Poison", 1, true) then k.venom = true end
						end
					end
				end
				return k
			end
			-- Passive and held item rows that depend on something not played here are left out.
			local function holds(cond, k, full, super, low)
				for part in string.gmatch(cond ~= "" and cond .. " and " or "", "(.-) and ") do
					local key, value = string.match(part, "^(%w+):(.+)$")
					local yes = false
					for one in string.gmatch(value or "", "[^|]+") do
						yes = yes or key == "MoveType" and one == k.type or key == "Category" and one == (k.magical and "Magical" or "Physical")
							or key == "MoveTrait" and table.find(k.traits, one) ~= nil or key == "Effectiveness" and one == "Super" and super
					end
					if not (yes or part == "FullHp" and full or part == "HpFraction <= 0.25" and low) then return false end
				end
				return true
			end
			local function rule(d, r)
				local when, act, what, cond, by = r.When, r.Do, r.What or "", r.Conditions or "", tonumber(r.Amount)
				if when == "OnHpCheck" and act == "ChangeStages" and r.Affects == "Self" and cond == "Hp <= MaxHp / 2" then
					for part in string.gmatch(what, "[^,]+") do
						local stat, n = string.match(part, "^(.-):(.+)$")
						local i = STAT[trim(stat or part)]
						n = tonumber((string.gsub(trim(n or tostring(r.Amount)), "^%+", "")))
						if i and i < 6 and n then d.half = d.half or {}; d.half[i] = n end
					end
				elseif not by then return
				elseif when == "ModifyStab" and act == "Set" and cond == "IsStab" then d.stab = by
				elseif when == "ModifyStat" and act == "Multiply" then
					local i = STAT[what]
					if i and i < 6 and cond == "" then d.st[i] = d.st[i] * by
					elseif (i == 1 or i == 2) and string.find(cond, "^HasMark:major_status") then d.ache[i] = by end
				elseif when == "OnSwitchIn" and act == "ChangeStages" and r.Affects == "Foes" and cond == "" and (what == "ATK" or what == "MATK") then d.entry[STAT[what]] = by
				elseif act == "Multiply" and (when == "ModifyOutgoingDamage" or when == "ModifyPower") then d.out[#d.out + 1] = { cond, by }
				elseif act == "Multiply" and when == "ModifyIncomingDamage" then d.inc[#d.inc + 1] = { cond, by } end
			end
			function Sim.mon(book, v)
				local d = { id = v.id, lvl = v.lvl, st = table.clone(v.st), types = v.types, immune = v.immune or {}, stab = 1.5, ache = { 1, 1 }, entry = {}, out = {}, inc = {}, pair = {}, pool = {} }
				for _, r in ipairs(v.mods or {}) do rule(d, r) end
				for _, name in ipairs(v.skills) do if book[name] then d.pool[#d.pool + 1] = book[name] end end
				if #d.pool == 0 then return nil end
				d.known = math.min(v.known or #d.pool, #d.pool)
				local m = { 0, 0, 0, 0, 0, 0, 0, d = d, hp = math.max(0, v.hp), max = math.max(1, v.max), status = v.status or false, cnt = v.cnt or 0, left = v.left or 0, sk = d.pool, rep = 0, last = false, surged = false, pp = false }
				for i = 1, 7 do m[i] = math.clamp(v.stage and v.stage[i] or 0, -6, 6) end
				if m.status == "sleep" and m.left == 0 then m.left = 2 elseif (m.status == "sleepy" or m.status == "panic") and m.left == 0 then m.left = 1 end
				if v.pp then m.pp = {} for i, name in ipairs(v.skills) do if book[name] then m.pp[book[name]] = v.pp[i] or 99 end end end
				m.surged = m.hp <= m.max / 2
				return m
			end
			local function pairOf(a, d, k)
				local row = a.d.pair[d.d]
				if not row then row = {}; a.d.pair[d.d] = row end
				local p = row[k]
				if p then return p end
				local e = table.find(d.d.immune, k.type) and 0 or 1
				for _, kind in ipairs(d.d.types) do e = e * ((Sim.chart[k.type] or {})[kind] or 1) end
				local function mods(list, low, full) local x = 1 for _, r in ipairs(list) do if holds(r[1], k, full, e > 1, low) then x = x * r[2] end end return x end
				p = { e = e, c = (a.d.lvl * 2 / 5 + 2) / 50, s = (table.find(a.d.types, k.type) and a.d.stab or 1) * e, out = mods(a.d.out, false, false), low = mods(a.d.out, true, false),
					inc = mods(d.d.inc, false, false), full = mods(d.d.inc, false, true) }
				row[k] = p
				return p
			end
			local function damage(a, d, k, roll)
				local p = pairOf(a, d, k)
				if p.e == 0 or k.power <= 0 then return 0 end
				local ai = k.magical and 3 or 1
				local atk, def = a.d.st[ai] * MULT[a[ai]], d.d.st[ai + 1] * MULT[d[ai + 1]]
				local sick, power = HARD[a.status], k.power
				if ai == 1 then
					if sick then atk = atk * a.d.ache[1] end
					if HARD[d.status] then def = def * d.d.ache[2] end
					if a.status == "burn" then power = power * 0.5 end
				elseif a.status == "freeze" then power = power * 0.5 end
				if k.missing then power = 20 + 100 * (a.max - a.hp) / a.max end
				if k.ramps and a.last == k then power = power * 2 ^ math.min(a.rep, 4) end
				if k.hurt and sick then power = power * 2 end
				if k.venom and (d.status == "poison" or d.status == "envenom") then power = power * 2 end
				power = power * (a.hp <= a.max * 0.25 and p.low or p.out) * (d.hp >= d.max and p.full or p.inc)
				return floor((p.c * power * floor(atk) / math.max(1, floor(def)) + 2) * p.s * roll)
			end
			local function reachable(a, d, k) return k.acc <= 0 and 1 or math.min(1, k.acc * ACC[math.clamp(a[6] - d[7], -6, 6) + 7]) end
			local function expected(a, d, k)
				if k.power <= 0 then return 0 end
				local x = math.min(damage(a, d, k, 0.925) * k.hits, d.hp) * reachable(a, d, k)
				return k.beam and x / 3 or k.charge and x / 2 or x
			end
			local function speed(m) local s = floor(m.d.st[5] * MULT[m[5]]) return m.status == "paralyze" and s / 2 or s end
			local function spent(m, k) return m.pp and (m.pp[k] or 99) <= 0 end
			local function bestSkill(s, side)
				local t, best, value = s[side], nil, -1
				local a, d = t.m[t.act], s[3 - side].m[s[3 - side].act]
				for _, k in ipairs(a.sk) do
					if not (k.first and t.field > 0 or k.asleep and a.status ~= "sleep") and not spent(a, k) then
						local v = expected(a, d, k) + random() * 0.01
						if v >= d.hp then v = v + d.max * 0.1 * math.max(0, k.prio) end
						if v > value then best, value = k, v end
					end
				end
				return best or a.sk[1]
			end
			Sim.best = bestSkill
			local function reach(a, d)
				local best = 0
				for _, k in ipairs(a.sk) do best = math.max(best, expected(a, d, k)) end
				return math.min(1, best / math.max(1, d.hp))
			end
			local function bestSwap(s, side)
				local t, d, best, value = s[side], s[3 - side].m[s[3 - side].act], nil, -math.huge
				for i, m in ipairs(t.m) do
					if i ~= t.act and m.hp > 0 then
						local v = reach(m, d) - reach(d, m) + 0.2 * m.hp / m.max
						if v > value then best, value = i, v end
					end
				end
				return best
			end
			local function enter(s, side, i)
				local t = s[side]
				local old = t.m[t.act]
				for n = 1, 7 do old[n] = 0 end
				if old.status == "sleepy" then old.status = false end
				if old.status == "envenom" or old.status == "paralyze" then old.cnt = 0 end
				old.last, old.rep = false, 0
				t.act, t.dot, t.stun, t.recover, t.protect, t.streak, t.charged, t.wait, t.field = i, nil, false, false, false, 0, nil, 0, 0
				local foe = s[3 - side].m[s[3 - side].act]
				for stat, by in t.m[i].d.entry do foe[stat] = math.clamp(foe[stat] + by, -6, 6) end
			end
			local function effect(s, side, e, dealt)
				local kind, mine = e[2], e[3]
				local t = s[mine and side or 3 - side]
				local m, self = t.m[t.act], s[side].m[s[side].act]
				if kind == "stage" then m[e[4]] = math.clamp(m[e[4]] + e[5], -6, 6)
				elseif kind == "mark" then
					if m.hp <= 0 or m.status and not mine then return end
					m.status, m.cnt = e[4][random(#e[4])], 0
					m.left = m.status == "sleep" and (e[5] > 0 and e[5] or random(2, 4)) or m.status == "sleepy" and 2 or m.status == "panic" and random(3, 5) or 0
				elseif kind == "stun" then t.stun = true
				elseif kind == "recover" then s[side].recover = true
				elseif kind == "heal" then
					local x = (e[4] and math.ceil(dealt * math.abs(e[5])) or self.max * math.abs(e[5])) * (e[5] < 0 and -1 or self.status == "panic" and 0.5 or 1)
					self.hp = math.clamp(self.hp + x, 0, self.max)
				elseif kind == "faint" then self.hp = 0
				elseif kind == "leave" then
					local n = self.hp > 0 and bestSwap(s, side)
					if n then enter(s, side, n) end
				elseif kind == "dot" and m.hp > 0 and not t.dot and not (e[4] == "drain_seed" and table.find(m.d.types, "Flora")) then t.dot = dotOf(e[4]) end
			end
			local function act(s, side, k)
				local t, o = s[side], s[3 - side]
				local m = t.m[t.act]
				if m.hp <= 0 then return end
				if t.stun then t.stun, t.streak = false, 0 return end
				if t.recover then t.recover = false return end
				if m.status == "sleep" then
					if m.left > 0 then m.left = m.left - 1; if m.left == 0 then m.status = false end end
					if not k.asleep then return end
				elseif m.status == "paralyze" and (m.cnt + 1) % 4 == 0 then return end
				if t.charged and t.charged.beam then k = t.charged end
				if k.beam then
					if not t.charged then t.charged, t.wait = k, 1 return end
					if t.wait > 0 then t.wait = t.wait - 1 return end
				elseif k.charge and t.charged ~= k then t.charged = k return end
				t.charged = nil
				if m.pp and m.pp[k] then m.pp[k] = m.pp[k] - 1 end
				local again = m.last == k
				if k.first and t.field > 0 or k.noRepeat and again or k.notFull and m.hp >= m.max or m.hp <= m.max * k.minHp then m.last = false return end
				if k.guard then
					local n = t.streak
					t.streak = n + 1
					if n > 0 and random() < math.min(1, 0.5 * 2 ^ (n - 1)) then t.streak = 0 return end
					t.protect = true
					return
				end
				t.streak = 0
				local dealt, d = 0, o.m[o.act]
				if k.foe then
					if d.hp <= 0 or o.protect or random() > reachable(m, d, k) then return end
					if k.power > 0 then
						if pairOf(m, d, k).e == 0 then return end
						for _ = 1, random(k.lo, k.hi) do
							local x = math.min(d.hp, damage(m, d, k, (0.85 + 0.15 * random()) * (random() < CRIT[k.crit] and 1.5 or 1)))
							d.hp, dealt = d.hp - x, dealt + x
							if d.hp <= 0 then break end
						end
						if o.charged and o.charged.beam and dealt > 0 and d.hp > 0 and pairOf(m, d, k).e > 1 then
							-- A broken beam stuns its user and hardens everyone on that side.
							o.charged, o.wait, o.stun = nil, 0, true
							for i, mon in ipairs(o.m) do if i == o.act or o.beside[i] then mon[4] = math.min(6, mon[4] + 2) end end
						end
					elseif table.find(d.d.immune, k.type) then return end
				end
				m.rep, m.last = again and m.rep + 1 or 1, k
				for _, e in ipairs(k.effs) do
					if e[1] >= 1 or m.status ~= "panic" and random() < e[1] then effect(s, side, e, dealt) end
				end
			end
			-- The others on the foe's side hit too: a boss with two allies is three attacks a turn.
			local function aid(s, early)
				local t, mine = s[2], s[1]
				for i in t.beside do
					local a, d = t.m[i], mine.m[mine.act]
					if i ~= t.act and a.hp > 0 and a.status ~= "sleep" and d.hp > 0 and not mine.protect and (speed(a) > speed(d)) == early then
						local best, value = nil, 0
						for _, k in ipairs(a.sk) do local v = expected(a, d, k) if v > value then best, value = k, v end end
						if best and random() <= reachable(a, d, best) then
							local x = damage(a, d, best, (0.85 + 0.15 * random()) * (random() < CRIT[best.crit] and 1.5 or 1)) * best.hits
							d.hp = math.max(0, d.hp - (best.beam and x / 3 or best.charge and x / 2 or x))
						end
					end
				end
			end
			local function surge(s)
				for side = 1, 2 do
					local t = s[side]
					for i, m in ipairs(t.m) do
						if not m.surged and m.hp > 0 and m.hp <= m.max / 2 and (i == t.act or t.beside[i]) then
							m.surged = true
							for stat, by in m.d.half or {} do m[stat] = math.clamp(m[stat] + by, -6, 6) end
						end
					end
				end
			end
			local function standing(t) local n = 0 for _, m in ipairs(t.m) do if m.hp > 0 then n = n + 1 end end return n end
			-- `mine` is a skill or the place of the one to send in; the foe always plays a skill.
			function Sim.step(s, mine, foe)
				s[1].protect, s[2].protect = false, false
				local swap = type(mine) == "number"
				if swap then if s[1].m[mine].hp > 0 then enter(s, 1, mine) end end
				local a, b = s[1].m[s[1].act], s[2].m[s[2].act]
				local first
				if swap or foe.prio ~= mine.prio then first = (swap or foe.prio > mine.prio) and 2 or 1
				else local x, y = speed(a), speed(b) first = x == y and random(2) or x > y and 1 or 2 end
				aid(s, true)
				for n = 1, 2 do
					local side = n == 1 and first or 3 - first
					if side == 2 then act(s, 2, foe) elseif not swap then act(s, 1, mine) end
					surge(s)
				end
				aid(s, false)
				for side = 1, 2 do
					local t = s[side]
					local m, dot = t.m[t.act], t.dot
					if dot and m.hp > 0 then
						dot.left = dot.left - 1
						if dot.left <= 0 then t.dot = nil end
						local x = floor(m.max * math.abs(dot.frac)) * (dot.frac < 0 and -1 or 1)
						m.hp = math.clamp(m.hp - x, 0, m.max)
						local other = s[3 - side].m[s[3 - side].act]
						if dot.drain and other.hp > 0 then other.hp = math.min(other.max, other.hp + x) end
					end
					t.field = t.field + 1
					if m.hp > 0 then
						m.cnt = m.cnt + 1
						local st = m.status
						local chip = (st == "burn" or st == "freeze") and m.max / 16 or st == "poison" and m.max / 8 or st == "envenom" and m.max / 16 * m.cnt or 0
						if chip > 0 then m.hp = math.max(0, m.hp - math.max(1, floor(chip))) end
						if st == "sleepy" or st == "panic" then
							m.left = m.left - 1
							if m.left <= 0 then
								if st == "sleepy" then m.status, m.left = "sleep", random(2, 4) else m.status = false end
							end
						end
					end
				end
				for side = 1, 2 do
					if s[side].m[s[side].act].hp <= 0 then local n = bestSwap(s, side) if n then enter(s, side, n) end end
				end
			end
			-- A fresh copy; moves the foe has not shown yet are drawn anew each time.
			function Sim.copy(root)
				local out = {}
				for side = 1, 2 do
					local t = table.clone(root[side])
					t.m = table.create(#t.m)
					for i, m in ipairs(root[side].m) do
						local mon = table.clone(m)
						if m.pp then mon.pp = table.clone(m.pp) end
						local d = m.d
						if side == 2 and #d.pool > math.max(4, d.known) then
							local all, sk = table.clone(d.pool), {}
							for j = 1, math.max(4, d.known) do
								local at = j > d.known and random(j, #all) or j
								all[j], all[at] = all[at], all[j]
								sk[j] = all[j]
							end
							mon.sk = sk
						end
						t.m[i] = mon
					end
					if t.dot then t.dot = table.clone(t.dot) end
					out[side] = t
				end
				return out
			end
			-- Winning first, then everyone standing, then health; a lost fight still counts what it took down.
			function Sim.rollout(s, turns)
				while turns < 60 and standing(s[1]) > 0 and standing(s[2]) > 0 do
					local t = s[1]
					local sk = t.m[t.act].sk
					local mine = #sk > 1 and random() < 0.12 and sk[random(#sk)] or bestSkill(s, 1)
					Sim.step(s, mine, bestSkill(s, 2))
					turns = turns + 1
				end
				local function health(t) local sum = 0 for _, m in ipairs(t.m) do sum = sum + m.hp / m.max end return sum / #t.m end
				local a, b, me, foe = standing(s[1]), standing(s[2]), health(s[1]), health(s[2])
				if a == 0 then return 0.12 * (1 - foe) + 0.12 * (1 - b / #s[2].m), false, 0 end
				if b == 0 then return 0.68 + 0.22 * a / #s[1].m + 0.1 * me - 0.002 * math.min(turns, 40), true, a end
				return 0.45 + 0.25 * (me - foe), false, a
			end
			function Sim.state(req)
				local book = {}
				for name, row in req.skills do book[name] = skill(name, row) end
				Sim.chart = req.chart
				local s, field = {}, {}
				for side, from in ipairs({ req.me, req.foe }) do
					local t = { m = {}, act = 1, stun = from.stun == true, recover = from.recover == true, protect = false, streak = 0, wait = 0, field = 0, beside = {} }
					for i, v in ipairs(from.mons) do
						local mon = Sim.mon(book, v)
						if not mon then return nil end
						t.m[i] = mon
					end
					for _, mark in ipairs(from.marks or {}) do t.dot = t.dot or dotOf(mark.name, mark.left) end
					s[side] = t
				end
				if #s[1].m == 0 or #s[2].m == 0 then return nil end
				s[1].act = (req.me.active or 0) + 1
				for _, at in ipairs(req.foe.active) do field[#field + 1] = at + 1; s[2].beside[at + 1] = true end
				-- An unseen reserve counts as strong as the one on the field.
				for _ = 1, math.min(req.foe.hidden or 0, 6 - #s[2].m) do
					local m = table.clone(s[2].m[field[1]])
					for n = 1, 7 do m[n] = 0 end
					m.hp, m.status, m.surged = m.max, false, false
					s[2].m[#s[2].m + 1] = m
				end
				return s, field, book
			end
			-- Tries every option with the same small number of fights, then spends the rest on the promising ones.
			function Sim.search(root, field, options, most, pause)
				local arms, total, now = {}, 0, os.clock()
				for i, option in ipairs(options) do arms[i] = { n = 0, v = 0, wins = 0, left = 0, option = option } end
				for n = 1, most do
					local arm = arms[(n - 1) % #arms + 1]
					if n > #arms * 6 then
						local best = -1
						for _, one in ipairs(arms) do
							local u = one.v / one.n + 0.35 * math.sqrt(math.log(total) / one.n)
							if u > best then arm, best = one, u end
						end
					end
					local s, option, turns = Sim.copy(root), arm.option, 0
					if #field > 0 then s[2].act = option.target or field[random(#field)] end
					local foe = s[2].m[s[2].act]
					if foe.beam then for _, k in ipairs(foe.sk) do if k.beam then s[2].charged, s[2].wait = k, math.clamp(foe.beam - 1, 0, 1) end end end
					if option.send then s[1].act = option.send
					else Sim.step(s, option.swap or option.skill, bestSkill(s, 2)); turns = 1 end
					local v, won, left = Sim.rollout(s, turns)
					arm.n, arm.v, arm.wins, arm.left, total = arm.n + 1, arm.v + v, arm.wins + (won and 1 or 0), arm.left + left, total + 1
					if pause and os.clock() - now > 0.004 then
						if pause() == false then break end
						now = os.clock()
					end
				end
				local best
				for _, arm in ipairs(arms) do
					if arm.n > 0 and (not best or arm.n >= total / #arms / 2 and arm.v / arm.n > best.v / best.n) then best = arm end
				end
				return best, arms
			end
			-- Answers the engine's "turn" and "replace" requests in the same words.
			function B.solve(req, most, pause)
				local s, field, book = Sim.state(req)
				if not s then return nil, "nothing to play out" end
				for i, v in ipairs(req.foe.mons) do s[2].m[i].beam = v.beam end
				local options = {}
				for _, o in ipairs(req.options) do
					local row = { key = o.key, target = o.target and o.target + 1 }
					if req.kind == "replace" then row.send = o.swap + 1 elseif o.swap then row.swap = o.swap + 1 else row.skill = book[o.skill] end
					if row.send or row.swap or row.skill then options[#options + 1] = row end
				end
				if #options == 0 then return nil, "no options" end
				local best = Sim.search(s, field, options, most, pause)
				if not best then return nil, "stopped" end
				return { ok = true, best = best.option.key, win = best.wins / best.n, left = best.left / best.n, value = best.v / best.n, iters = most }
			end
		end

		-- Why this foe is worth keeping, or nil. `rules` holds the catch toggles.
		function B.wanted(view, rules, caughtBefore)
			local species = view.Species or view.Seen and view.Seen.Species
			local info = species and L("Data").findEleon(species)
			if not info then return nil end
			local label = info.displayName or info.name or species
			if rules.catchShiny and (view.Seen and view.Seen.Shiny or view.Own and view.Own.Shiny) then return "Shiny " .. label end
			if rules.watched and rules.watched(species, label) then return label .. " (watch list)" end
			if rules.catchMythical and info.rarity == "Mythical" then return "Mythical " .. label end
			if rules.catchLegendary and info.rarity == "Legendary" then return "Legendary " .. label end
			if rules.catchRare and info.rarity == "Rare" then return "Rare " .. label end
			if rules.catchUncaught and not caughtBefore(species) then return "New " .. label end
			return nil
		end

		-- 3602: sleep makes a catch 2.5 times likelier, panic 2, the rest 1.5. The strongest mark counts.
		local MOODS = { { "sleep", 2.5 }, { "panic", 2 }, { "burn", 1.5 }, { "freeze", 1.5 }, { "poison", 1.5 }, { "envenom", 1.5 }, { "paralyze", 1.5 }, { "sleepy", 1.5 } }
		function B.mood(view)
			for _, mood in ipairs(MOODS) do if view.Marks and view.Marks[mood[1]] then return mood[1], mood[2] end end
			return nil, 1
		end
		B.SLEEP = { ["Drowsy Spell"] = true, ["Slumber Song"] = true, ["Runic Song"] = true }
		B.MELD = { ["Mind Meld"] = true }
		function B.keeps(name) local real = B.called(name) return (B.SLEEP[real] or B.MELD[real] or B.HOLD[real]) == true end
		-- Puts a rare to sleep before anything else: the move itself, or the swap to the one that knows it.
		function B.lull(req, options, target, foe, mood, swapped)
			-- 2783: all of these marks are one family, and a second one of it fails. Any other mark means no sleep.
			if mood then return nil end
			return B.bring(req, options, target, foe, B.SLEEP, swapped)
		end
		-- The move itself, or the swap to the one that knows it. `force`: also one that may faint on the way in.
		function B.bring(req, options, target, foe, moves, swapped, fits, force)
			for _, option in ipairs(options) do
				if option.Kind == "Skill" and moves[B.called(option.Skill)] and (option.Target == nil or option.Target == target) then return option end
			end
			if swapped then return nil end
			local risky, most
			for _, option in ipairs(options) do
				if option.Kind == "Swap" then
					for _, mon in ipairs(req.me.mons) do
						if mon.id == tostring(option.Incoming) and mon.hp > 0 then
							local knows, take = false, 0
							for n, name in ipairs(mon.skills) do knows = knows or moves[B.called(name)] == true and (not mon.pp or (mon.pp[n] or 99) > 0) end
							if mon.hold and moves[B.called(mon.hold)] then knows = true end
							if knows and (not fits or fits(mon)) then
								for _, name in ipairs(foe.status ~= "sleep" and foe.skills or {}) do take = math.max(take, B.damage(req, foe, mon, name, 1)) end
								if mon.hp > take * 1.2 then return option end
								if force and mon.hp > (most or 0) then risky, most = option, mon.hp end
							end
						end
					end
				end
			end
			return risky
		end
		-- The one of this seat that can still look at a passive: standing, and with a use of Mind Meld left.
		function B.looker(battle, seat)
			for id, view in battle.Eleons do
				if view.Own and view.Seat == seat and not view.Fainted and (view.Health or view.Own.Health or 0) > 0 then
					for _, skill in view.Own.Skills or {} do
						if B.MELD[B.called(skill.Name)] and (tonumber(skill.Uses) or 99) > 0 then return id end
					end
				end
			end
			return nil
		end
		-- Passive names a view really shows; B.passives would fill in the usual one of the species.
		function B.shown(view)
			local out = {}
			for _, value in view and view.Passives or {} do
				local name = type(value) == "table" and value.Name or value
				if type(name) == "string" and name ~= "" then out[name] = true end
			end
			return out
		end
		-- Does this wild one have the passive `want`? true, false, or nil while nobody can know. 3632: a foe shows a passive only once
		-- it has worked. Mind Meld swaps (2780), so afterwards ours is the one it had. `memo` lives as long as the battle.
		-- `mine` is the one that used Mind Meld while that is open; `off` says it has left the field, where its own passive returns.
		function B.judge(view, mine, want, memo, id, off)
			if memo.verdict ~= nil then return memo.verdict end
			local foe, own = B.shown(view), B.shown(mine)
			local meld = memo.meld
			if meld then
				local moved, given = false, false
				for name in mine ~= nil and id == meld.id and own or {} do moved = moved or not meld.own[name] end
				-- The foe's list then also names what it got from us; that says the swap worked even when both had the same one.
				for name in meld.own do given = given or foe[name] and not meld.foe[name] end
				if next(own) and id == meld.id and (moved or given and not off) then memo.verdict = own[want] == true
				-- It missed: what the foe shows from now on is its own again.
				elseif not given then memo.melded, memo.ours = false, meld.own end
				memo.meld = nil
			elseif not memo.melded then
				for name in foe do
					if not (memo.ours and memo.ours[name]) then memo.verdict = foe[want] == true and not (memo.ours and memo.ours[want]) break end
				end
			end
			return memo.verdict
		end
		-- Chance that a stock of plates catches it, one throw after another: { { chance in %, count }, ... }
		function B.stockOdds(stock)
			local miss = 1
			for _, row in ipairs(stock) do miss = miss * (1 - math.clamp(row[1], 0, 100) / 100) ^ row[2] end
			return 1 - miss
		end

		-- Does this move leave one of the lasting marks? Poison and burn tick on and keep it from falling asleep.
		function B.marking(row)
			for _, effect in ipairs(row and row.effects or {}) do
				if (effect.Do == "AddMark" or effect.Do == "ApplyMark") and effect.Affects ~= "Self" and table.find(MAJOR, effect.What) then return true end
			end
			return false
		end
		-- What the foe loses by itself at the end of the turn, at most (2780: an eighth for most, more with every turn of envenom).
		function B.ticking(req, foe, marks)
			local part = foe.status == "envenom" and 4 or foe.status == "poison" and 8 or (foe.status == "burn" or foe.status == "freeze") and 16 or marks and 8
			local sum = part and math.ceil(foe.max / part) or 0
			for _, mark in ipairs(req.foe.active[2] == nil and req.foe.marks or {}) do if mark.name ~= "mend" then sum = sum + math.ceil(foe.max / 8) end end
			return sum
		end
		-- The most a passive or held item can add to a hit, whether or not its condition is met.
		function B.boost(mon)
			local by = 1
			for _, row in ipairs(mon.mods or {}) do
				local n = tonumber(row.Amount) or 1
				if row.When == "ModifyStab" then by = by * math.max(1, n / 1.5)
				elseif row.Do == "Multiply" and (row.When == "ModifyOutgoingDamage" or row.When == "ModifyPower" or row.When == "ModifyStat" and (row.What == "ATK" or row.What == "MATK")) then by = by * math.max(1, n) end
			end
			return by
		end
		-- Moves whose power grows with the fight (Ravage, Torment) hit harder than their sheet says.
		function B.swings(row)
			for _, effect in ipairs(row.effects or {}) do
				if effect.When == "ModifyPower" and (effect.Do == "Set" or effect.Do == "Multiply") then return true end
			end
			return false
		end
		-- The hardest hit that cannot knock it out, or nil when none takes at least 8 %.
		function B.soften(req, options, target, foe, clean)
			local me, best, bestHit = req.me.mons[req.me.active + 1], nil, 0
			local boost = B.boost(me)
			for _, option in ipairs(options) do
				local row = option.Kind == "Skill" and (option.Target == nil or option.Target == target) and req.skills[option.Skill]
				local hold = row and B.HOLD[B.called(option.Skill)]
				if row and (hold or not B.swings(row)) and not (clean and foe.hp <= foe.max * 0.6 and B.marking(row)) then
					local most = B.damage(req, me, foe, option.Skill, 1, true) * hitsOf(row, true) * boost
					if hold then most = math.min(most, foe.hp - 1) end
					local worth = clean and B.marking(row) and most * 0.5 or most
					if worth > bestHit and foe.hp - most > B.ticking(req, foe, B.marking(row)) then best, bestHit = option, worth end
				end
			end
			return best and bestHit >= foe.max * 0.08 and best or nil
		end
		-- Throw the cheapest plate that meets the target chance, otherwise weaken without
		-- risking a knockout, otherwise throw the best plate there is. `rules.thrift`: first low, then asleep, then the plates.
		-- For a Morfur that is 1.4 % at full health, 6 % at 1 health and 20 % asleep as well (3602 computeA).
		function B.catch(battle, req, options, target, rules)
			local view = battle.Eleons[target]
			local foe
			for _, mon in ipairs(req.foe.mons) do if mon.id == tostring(target) then foe = mon end end
			if not foe then return nil end
			-- 0392:1580: the game reads these from the player's own seat.
			local mine = battle.Eleons[req.me.mons[req.me.active + 1].id]
			local seat = mine and battle.Seats[mine.Seat] or {}
			if seat.CaptureRefused or seat.StorageFull then return nil end
			local context = { TurnsElapsed = battle.Turn, TargetTypes = foe.types, TargetLevel = foe.lvl, CatchValueMultiplier = seat.CatchValueMultiplier }
			local plates, mood = {}, B.mood(view)
			for _, option in ipairs(options) do
				if option.Kind == "Capture" and option.Target == target and not (rules.keep and rules.keep[option.Item]) then
					local ok, chance = pcall(L("Capture").previewCatchPercent, option.Item, view.Species, foe.max, foe.hp, mood or foe.status, context)
					if ok and chance and chance > 0 and (chance < 100 or rules.bestPlate or foe.hp <= foe.max * 0.5) then
						plates[#plates + 1] = { option = option, chance = chance }
					end
				end
			end
			if #plates == 0 then return nil end
			table.sort(plates, function(a, b) return a.chance < b.chance end)
			for _, plate in ipairs(plates) do
				if plate.chance >= (rules.thrift and math.max(rules.catchAt, 90) or rules.catchAt) then return plate.option, plate.chance end
			end
			local me, take = req.me.mons[req.me.active + 1], 0
			for _, name in ipairs(mood ~= "sleep" and foe.skills or {}) do take = math.max(take, B.damage(req, foe, me, name, 1)) end
			local function lull() return rules.sleep and B.lull(req, options, target, foe, mood, rules.swapped) or nil end
			-- Sleep comes first when the next hit could knock ours out; with thrift it otherwise waits until the foe is low.
			local pick = (not rules.thrift or take >= me.hp) and lull()
			if pick then return pick, nil end
			-- Asleep and low enough: a turn more to weaken it is a turn less of sleep.
			if not (rules.thrift and mood == "sleep" and foe.hp <= foe.max * 0.35) then
				pick = B.soften(req, options, target, foe, rules.thrift)
				if pick then return pick, nil end
				-- Every move here would knock it out: the one that knows Hold Back leaves it at 1 health.
				if foe.hp > foe.max * 0.3 then
					local hold = B.bring(req, options, target, foe, B.HOLD, rules.held, function(mon) return mon.hold ~= nil and B.damage(req, mon, foe, mon.hold, 0.85) >= foe.max * 0.3 end)
					if hold and hold.Kind == "Swap" then return hold, nil, "hold" end
				end
			end
			pick = rules.thrift and lull()
			if pick then return pick, nil end
			-- 2783: a sleepy one falls asleep at the end of this turn. The same spell again does nothing, and that saves a plate.
			if rules.thrift and rules.sleep and mood == "sleepy" and take < me.hp then
				pick = B.bring(req, options, target, foe, B.SLEEP, true)
				if pick then return pick, nil end
			end
			return plates[#plates].option, plates[#plates].chance
		end

		-- Search time: short once a fight is decided, double while it is close.
		function B.budget(win, base, trainer)
			if trainer then base = base * 2 end
			if not win then return base end
			if win >= 0.97 then return math.min(base, trainer and 200 or 80) end
			if win > 0.1 and win < 0.9 then return math.min(1500, base * 2) end
			return base
		end

		-- The Run option when a wild battle is as good as lost, or nil.
		function B.flee(battle, seat, options, win)
			if win > 0.05 then return nil end
			for _, id in ipairs(B.foesOnField(battle, seat)) do if not B.isWild(battle, id) then return nil end end
			for _, option in ipairs(options) do if option.Kind == "Run" then return option end end
			return nil
		end

		-- A potion worth a turn, or nil: it must give back more than the foe's best hit takes.
		function B.potion(battle, req, options, win)
			local me, take, deal, foe = req.me.mons[1], 0, 0, nil
			if win >= 0.85 then return nil end
			for _, index in ipairs(req.foe.active) do
				foe = req.foe.mons[index + 1]
				for _, name in ipairs(foe.skills) do take = math.max(take, B.damage(req, foe, me, name, 1)) end
				for _, name in ipairs(me.skills) do deal = math.max(deal, B.damage(req, me, foe, name, 0.85)) end
			end
			local safe = me.hp > take
			if safe and #req.foe.active == 1 and deal >= foe.hp then return nil end
			local best, bestScore = nil, 0
			for _, option in ipairs(options) do
				local row = option.Kind == "Item" and L("ItemRows")[option.Item]
				local view = row and row.HealFlat and battle.Eleons[option.Target]
				local mon = view and view.Own and B.ownMon(view.Own, view)
				if mon then
					local down = view.Fainted or mon.hp <= 0
					local gain = math.min(row.HealFlat, mon.max - (down and 0 or mon.hp))
					local fits
					if row.Revival then fits = down and safe and win < 0.5
					else fits = not down and mon.id == me.id and (not safe or me.hp < me.max * 0.35) and math.min(me.max, me.hp + gain) > take end
					local score = gain - (row.HealFlat - gain) * 0.2
					if fits and gain > take * 1.2 and score > bestScore then best, bestScore = option, score end
				end
			end
			return best
		end

		-- True when the server already waits for our next choice while old animations still play.
		function B.turnWaiting(entry, cursor, choices)
			if not entry or not entry.View or cursor.State ~= "Playing" then return false end
			if entry.Stop ~= "selection" and entry.Stop ~= "replacement" then return false end
			return choices == nil or choices.Window ~= entry.View.Window
		end

		-- Which dialogue reply moves the story on. Never spends, gives away or undoes anything:
		-- such a line is answered with its way out, or left to the user (nil).
		local RISKY = { "robux", "buy", "purchase", "trade", "sell", "release", "abandon", "reset", "delete", "merge", "spend", "pay", "forget", "replace" }
		local GO = { "yes", "accept", "battle", "fight", "ready", "challenge", "match", "sure", "ok", "okay", "heal", "help", "let's", "bring", "of course", "start", "continue" }
		local EXIT = { "no", "leave", "bye", "goodbye", "not now", "not yet", "later", "never", "nevermind", "cancel", "exit", "stop", "decline", "close" }
		local function says(text, words)
			local padded = " " .. string.gsub(string.lower(tostring(text)), "[^%w']+", " ") .. " "
			for _, word in ipairs(words) do if string.find(padded, " " .. word .. " ", 1, true) then return true end end
			return false
		end
		function B.risky(text) return says(text, RISKY) end
		function B.reply(line, labels, used)
			local wary, best, bestScore, exit = says(line, RISKY), nil, -math.huge, nil
			for i, label in ipairs(labels) do
				local leaves = says(label, EXIT)
				if leaves then exit = exit or i end
				if not says(label, RISKY) then
					local score = (leaves and -5 or says(label, GO) and 5 or 0) - (used and used[i] or 0) * 8
					if score > bestScore then best, bestScore = i, score end
				end
			end
			if wary then return exit end
			return best
		end

		-- Which known skill to forget for a new one, or nil to keep the set.
		function B.learn(record, learn, known)
			local info = L("Data").findEleon(record.Name)
			local atk, matk = L("Stats").getStat(record, "ATK"), L("Stats").getStat(record, "MATK")
			local function worth(name, others)
				local s = L("Data").findSkill(name)
				if not s then return 0 end
				if not s.power or s.power <= 0 then return 28 end
				local hits = s.hitTimes and (s.hitTimes[1] + s.hitTimes[2]) / 2 or 1
				local value = s.power * hits * math.min(1, (s.accuracy or 100) / 100)
				value = value * (s.categoryName == "Magical" and matk or atk) / math.max(atk, matk)
				if s.typeName == info.typeName1 or s.typeName == info.typeName2 then value = value * 1.5 end
				for _, other in ipairs(others) do
					local o = L("Data").findSkill(other)
					if other ~= name and o and o.power and o.power > 0 and o.typeName == s.typeName then value = value * 0.75 break end
				end
				return value
			end
			local function total(set)
				local sum = 0
				for _, name in ipairs(set) do sum = sum + worth(name, set) end
				return sum
			end
			local forget, best = nil, total(known) * 1.05
			for i, name in ipairs(known) do
				-- Moves for catching are never worth forgetting: Mind Meld went for Premeditate in the middle of a hunt that needed it.
				if B.keeps(name) then continue end
				local set = table.clone(known)
				set[i] = learn
				local value = total(set)
				if value > best then forget, best = name, value end
			end
			return forget, best
		end

		return B
	end
end
-- ELEONS_BRAIN_END
local B = Brain.new(lib)

-- ---------------------------------------------------------------- engine mailbox
local Engine = { seq = 0, checked = -10, live = false, busy = false }
local function readJson(path)
	local ok, value = pcall(function() return HttpService:JSONDecode(readfile(path)) end)
	return ok and type(value) == "table" and value or nil
end
function Engine.alive()
	if os.clock() - Engine.checked > 4 then
		Engine.checked = os.clock()
		local beat = readJson(ENGINE_DIR .. "/engine.json")
		Engine.live = beat ~= nil and math.abs(os.time() - (tonumber(beat.at) or 0)) < 20
	end
	return Engine.live
end
-- The engine is a separate program on the developer's PC. Everyone else plays with the built-in picker,
-- so "not running" is said once instead of warning every minute.
function Engine.miss(what, why, key)
	if why == "engine not running" then
		if not Engine.told then Engine.told = true Log.info("no battle engine on this PC: using the built-in search") end
	elseif not key or due(key, 60) then
		Log.warn(what .. ": " .. tostring(why))
	end
end
-- The same question answered in here: fewer fights played out, in slices short enough not to cost a frame.
function Engine.think(req)
	local limit = os.clock() + 4
	local ok, answer, why = pcall(B.solve, req, req.kind == "turn" and 320 or 240, function()
		task.wait()
		identity(2)
		return S.alive and os.clock() < limit
	end)
	if ok then return answer, why end
	return nil, answer
end
function Engine.ask(req, budget)
	if not Engine.alive() then
		Engine.miss("", "engine not running")
		if req.kind ~= "team" then return Engine.think(req) end
		return nil, "engine not running"
	end
	local waited = os.clock()
	while Engine.busy do
		if os.clock() - waited > 6 then return nil, "engine busy" end
		task.wait(0.05)
	end
	Engine.busy = true
	Engine.seq = Engine.seq + 1
	req.id = string.format("%d-%d-%d", os.time(), Engine.seq, math.random(1, 1e6))
	req.at, req.budget = os.time(), budget
	local ok, why = pcall(function() writefile(ENGINE_DIR .. "/req.json", HttpService:JSONEncode(req)) end)
	local answer
	local limit = os.clock() + budget / 1000 + (req.kind == "team" and 8 or 1)
	while ok and S.alive and os.clock() < limit do
		task.wait(0.03)
		local res = readJson(ENGINE_DIR .. "/res.json")
		if res and res.id == req.id then answer = res break end
	end
	Engine.busy = false
	if not ok then return nil, why end
	if not answer then Engine.checked = -10 return nil, "engine did not answer" end
	if not answer.ok then return nil, answer.error end
	return answer
end

-- ---------------------------------------------------------------- player data
-- Saved data is 2830 FastData: it defines __iter, so `next` and `ipairs` see its
-- internals instead of its rows. Always use a plain `for k, v in value`.
local function inventory()
	local ClientData = lib("ClientData")
	if not ClientData then return nil end
	local ok, data = pcall(function() return ClientData.WaitFor() end)
	return ok and data and data.EleonInventory or nil, ok and data or nil
end
local function playerData()
	local _, data = inventory()
	local ok, value = pcall(function() return data:GetPlayerData() end)
	return ok and value or nil
end
local function party()
	local inv, out = inventory(), {}
	if not inv then return out end
	for i = 1, 6 do
		local ok, record = pcall(function() return inv:GetPartySlotEleonData(i) end)
		if ok and record then out[i] = record end
	end
	return out
end
local function maxHealth(record)
	local ok, value = pcall(lib("Stats").getMaxHealth, record)
	return ok and value or math.max(1, record.Health or 1)
end
-- Percent health of the whole party, and whether anyone can fight.
local function partyHealth()
	local hp, max, able = 0, 0, false
	for _, record in party() do
		hp, max = hp + (record.Fainted and 0 or record.Health), max + maxHealth(record)
		able = able or not record.Fainted and record.Health > 0
	end
	return max > 0 and hp / max * 100 or 100, able
end
local function caughtBefore(species)
	local data, stats = playerData(), lib("PlayerStats")
	if not data or not stats then return true end
	local ok, n = pcall(function() return data.attributes[stats.eleonsEverCaughtAttribute(species)] end)
	return not ok or (tonumber(n) or 0) > 0
end
local current = {}
local function watched(species, label)
	if S.autoHunt and species == CFG.huntFor then return not current.plain end
	for word in string.gmatch(string.lower(CFG.watch), "[^,]+") do
		word = string.match(word, "^%s*(.-)%s*$")
		if word ~= "" and (string.find(string.lower(label), word, 1, true) or string.lower(species) == word) then return true end
	end
	return false
end
local function notify(text)
	local hub = G.__R3ST_HUB
	if type(hub) == "table" and type(hub.notify) == "function" then pcall(runAs, HUB_IDENTITY, hub.notify, text) end
	Log.info("alert: " .. text)
end

-- ---------------------------------------------------------------- battle
local function rules()
	return { catchShiny = CFG.catchShiny, catchLegendary = CFG.catchLegendary, catchMythical = CFG.catchMythical,
		catchRare = CFG.catchRare, catchUncaught = CFG.catchUncaught, catchAt = CFG.catchAt, bestPlate = CFG.bestPlate, watched = watched }
end

-- 0412 gives a cue up only after 3 x its length / speed: at 20x the last hit still held every won battle for 1.5 s and each
-- health bar for 0.3 s (live 2026-12-26: 2.9 s of a 7.9 s cycle). Nothing is left to decide there, so it plays far faster.
local ENDING_SPEED = 600
local Job = {}
local Story = { bad = {}, used = {}, trainTo = 0, losses = {}, book2 = {}, cuts = setmetatable({}, { __mode = "k" }) }
-- `behind` is for the top wild level of a route; what was caught there may be some levels lower (`box`).
local SCOUT = { behind = 12, box = 18, gain = 0.08, enough = 0.9, tries = 7, hunt = 2400, rest = 10800, fit = 0.05, seek = 0.12, spare = 3 }
-- The hidden passive a hunt is for, or nil. 2558 isHidden compares these same two names.
function Story.hiddenOf(species)
	local info = lib("Data").findEleon(species)
	local name = info and info.hiddenPassiveName
	return type(name) == "string" and name ~= "" and name ~= info.passiveName and name or nil
end
function Story.sifting(species) return S.autoHunt and CFG.huntHidden and (species == nil or species == CFG.huntFor) end
-- "Only the shiny one" on the Hunt page.
function Story.shinyHunt() return S.autoHunt and CFG.huntShiny end
function Story.isShiny(view) return (view.Seen and view.Seen.Shiny or view.Own and view.Own.Shiny) == true end
function Story.catching(species)
	if current.plain and Story.sifting(species) then return false end
	return Story.catch == "*" or Story.catch == species or Story.need ~= nil and Story.need.catch[species] == true
		or Story.recruit ~= nil and Story.recruit.species == species and not (Story.need and Story.need.noBag)
end
-- "Legendary and Mythical only when shiny": true for one that gets no plate for any reason. What the user names, on the
-- Hunt page or in the list of other names, still counts, and so does the form a hunted one evolves from.
function Story.plainRare(view)
	local species = view.Species or view.Seen and view.Seen.Species
	-- The user wants one thing only (2027-01-01): every other Eleon, shiny or rare, is beaten.
	if Story.shinyHunt() then return species ~= CFG.huntFor or not Story.isShiny(view) end
	if not CFG.shinyOnly or Story.isShiny(view) then return false end
	local info = species and lib("Data").findEleon(species)
	if not info or info.rarity ~= "Legendary" and info.rarity ~= "Mythical" then return false end
	if watched(species, info.displayName or info.name or species) then return false end
	local from = S.autoHunt and CFG.huntFor or nil
	for _ = 1, 4 do
		if from == species then return current.plain == true end
		from = from and lib("Evolution").sourceOf(from)
	end
	return true
end
-- Mind Meld has 10 uses, and whoever knows it is needed standing: the search may not spend the one nor send in the other
-- while anything else can be done.
function Story.spareLooker(req, byKey)
	local kept, others = {}, false
	local function looks(mon)
		for n, name in ipairs(mon.skills) do if B.MELD[B.called(name)] and (not mon.pp or (mon.pp[n] or 99) > 0) then return true end end
		return false
	end
	for _, row in ipairs(req.options) do
		local rest = row.swap and row.swap ~= req.me.active and looks(req.me.mons[row.swap + 1])
		if not rest and not (row.skill and B.MELD[B.called(row.skill)]) then kept[#kept + 1] = row; others = others or row.skill ~= nil end
	end
	if not others then return end
	for _, row in ipairs(req.options) do if not table.find(kept, row) then byKey[row.key] = nil end end
	req.options = kept
end
-- What a choice uses up counts only once the server has taken it: a throttled swap used to be the only one of its battle.
function Story.once(fn) current.commit = fn end
-- The hunted one stands there and nobody knows its passive: Mind Meld, or the swap to the one that knows it. No plate is
-- thrown while that one stands. Returns nil when it has to be caught to see.
function Story.look(battle, seat, req, options, target, sift)
	local looker, foe = B.looker(battle, seat), nil
	for _, mon in ipairs(req.foe.mons) do if mon.id == tostring(target) then foe = mon end end
	local label = tostring(battle.Eleons[target].Species)
	local function blind(why)
		if not sift.blind then sift.blind = true; Log.info(string.format("catching %s without a look: %s", label, why)) end
		return nil
	end
	if not foe then return nil end
	-- What the game offers right now counts, whatever the record says.
	for _, option in ipairs(options) do looker = looker or option.Kind == "Skill" and B.MELD[B.called(option.Skill)] and option.FieldSlot or nil end
	if not looker then return blind("nobody standing knows Mind Meld") end
	if sift.tries >= 3 then return blind("Mind Meld gave no answer three times") end
	local pick = B.bring(req, options, target, foe, B.MELD, (sift.swaps or 0) >= 4, nil, true)
	if not pick then
		-- It cannot come in or act right now. Anything that does not knock the foe out will do, but not for ever.
		sift.waits = (sift.waits or 0) + 1
		pick = sift.waits <= 5 and B.soften(req, options, target, foe, true) or nil
		if not pick then return blind("Mind Meld could not be used") end
		S.battleStatus = "Waiting for Mind Meld"
		return pick
	end
	S.battleStatus = "Mind Meld: looking at its passive"
	if pick.Kind == "Swap" then
		local name = tostring(battle.Eleons[pick.Incoming] and battle.Eleons[pick.Incoming].Species)
		Story.once(function()
			sift.swaps = (sift.swaps or 0) + 1
			Log.info("mind meld: sent in " .. name .. " to look at " .. label)
		end)
	else
		local own = battle.FieldSlots[pick.FieldSlot].Occupant
		local meld = { id = own, own = B.shown(battle.Eleons[own]), foe = B.shown(battle.Eleons[target]) }
		Story.once(function()
			sift.tries, sift.melded, sift.meld = sift.tries + 1, true, meld
			Log.info(string.format("mind meld: used on %s, try %d", label, sift.tries))
		end)
	end
	return pick
end
local function runOption(options)
	for _, option in ipairs(options) do if option.Kind == "Run" then return option end end
	return nil
end
-- Unattended, a rare nobody answers for may not hold the run for the whole night.
local function waitedOut()
	current.waitFrom = current.waitFrom or os.clock()
	return S.autoStory and os.clock() - current.waitFrom > 180
end
local function chooseFor(session, battle, options)
	local seat = session.Seat
	local target, reason, questOnly
	if Story.need and Story.need.noSwitch then
		-- "Win without switching": only offer moves while there are any.
		local stay = {}
		for _, option in ipairs(options) do if option.Kind ~= "Swap" then stay[#stay + 1] = option end end
		for _, option in ipairs(stay) do if option.Kind == "Skill" then options = stay break end end
	end
	local memo
	for _, id in ipairs(B.foesOnField(battle, seat)) do
		if B.isWild(battle, id) then
			local how, species = rules(), battle.Eleons[id].Species
			memo, current.plain = nil, nil
			if Story.sifting(species) then
				current.sift = current.sift or {}
				current.sift[id] = current.sift[id] or { tries = 0 }
				memo = current.sift[id]
				local before, slot = memo.verdict, battle.FieldSlots[options[1].FieldSlot]
				-- The one that looked may have fainted right after: its own list still tells.
				local who = memo.meld and memo.meld.id or slot and slot.Occupant
				local verdict = B.judge(battle.Eleons[id], who and battle.Eleons[who], Story.hiddenOf(species), memo, who, not slot or who ~= slot.Occupant)
				if verdict ~= nil and before == nil then
					Log.info(string.format("hidden passive of %s: %s", species, verdict and "YES" or "no"))
					if verdict then notify(Story.nameOf(species) .. " with its hidden passive found") else Story.sifted = (Story.sifted or 0) + 1 end
				end
				-- One without it is beaten and gets no plate, whatever the other rules say. Only a shiny is still caught.
				current.plain = verdict == false
				if current.plain then how.catchLegendary, how.catchMythical, how.catchRare, how.catchUncaught = false, false, false, false end
			end
			local leave = Story.plainRare(battle.Eleons[id])
			if leave and current.left ~= id then current.left = id; Log.info((Story.isShiny(battle.Eleons[id]) and "shiny, but not the picked one" or "not shiny") .. ", no plates: beating " .. tostring(species)) end
			local why = not leave and B.wanted(battle.Eleons[id], how, caughtBefore)
			if why and Story.hunting() and not S.autoHunt and string.sub(why, 1, 4) == "New " then
				-- Live 2026-12-24 every plate went at common new species before a rare was met. In a run they are left alone,
				-- outside of one they get the plain plates only.
				if not Story.running() then target, reason, questOnly = id, why, true break end
			elseif why then target, reason = id, why break end
			-- Plates in a run are for rares: live 22:44:43 they went at a slime for a side quest.
			local spare = S.autoCatch and not leave and not current.plain and not (Story.hunting() and Story.running())
			if spare and Story.catching(battle.Eleons[id].Species) then target, reason, questOnly = id, "quest catch", true end
			if not target and spare and S.autoGrow and not (Story.need and Story.need.noBag) and Story.mate(battle.Eleons[id]) then target, reason, questOnly = id, "a new teammate", true end
			if not target and spare and Story.keeper(battle.Eleons[id]) then target, reason, questOnly = id, "a good fit for the team", true end
			local extra = not target and not leave and S.autoCatch and not S.autoHunt and Story.hunting() and Story.extra(battle.Eleons[id])
			if extra then target, reason, questOnly = id, extra, true end
		elseif not current.trainer then current.trainer = true; pcall(Story.caught) end
	end
	-- Only the server knows what may be caught (an Apex may not): with plates in the bag and none offered, just fight.
	local owner = target and battle.Seats[battle.Eleons[target].Seat] or {}
	-- An ambush brings several at once, and none of them is ever offered.
	if target and #options > 1 and (owner.EnragedOrAlert or #B.foesOnField(battle, seat) == 1 and not (battle.Seats[seat] or {}).StorageFull and Story.plates() > 0) then
		local offered = false
		for _, option in ipairs(options) do offered = offered or option.Kind == "Capture" and option.Target == target end
		-- A true rare is never risked on a guess: it still waits for the user unless it is clearly not ours to catch.
		if not offered and (questOnly or owner.BossEleon or owner.EnragedOrAlert or (battle.Seats[seat] or {}).CaptureRefused) then
			if not current.uncatchable then current.uncatchable = true; Log.info("cannot be caught: " .. tostring(battle.Eleons[target].Species)) end
			target, reason, questOnly = nil, nil, nil
		end
	end
	if target and not S.autoCatch and CFG.rareGuard then
		if waitedOut() then
			Log.info("no answer for three minutes: leaving " .. reason)
			local run = runOption(options)
			if run then return run end
		end
		S.battleStatus = reason .. ": your turn, auto battle paused"
		if S.guarded ~= session.BattleId then S.guarded = session.BattleId; notify(reason .. " found. Auto battle paused.") end
		return nil
	end
	if current.trainer and not current.offers then
		-- Nothing in the dump says a trainer's Eleon can be caught; the first plates offered in such a fight would.
		current.offers = 0
		for _, option in ipairs(options) do if option.Kind == "Capture" then current.offers = current.offers + 1 end end
		if Story.plates() > 0 then Log.info("trainer fight: capture choices offered=" .. current.offers) end
	end
	if #options == 1 then S.battleStatus = "Only one choice" return options[1] end
	if current.plain and not target then S.battleStatus = "No hidden passive: beating it" end
	local req, byKey = B.request(battle, seat, options)
	if req and Story.sifting() then Story.spareLooker(req, byKey) end
	local sift = target and Story.sifting(battle.Eleons[target].Species) and current.sift and current.sift[target]
	if sift then
		local info = lib("Data").findEleon(battle.Eleons[target].Species)
		if sift.verdict then reason, questOnly = Story.nameOf(battle.Eleons[target].Species) .. " with its hidden passive", false
		elseif not string.find(reason, "^Shiny") and info.rarity ~= "Legendary" and info.rarity ~= "Mythical" then
			-- Nobody knows yet: the good plates wait for one that has it.
			reason, questOnly = Story.nameOf(battle.Eleons[target].Species) .. " to look at its passive", true
		end
		local offered = false
		for _, option in ipairs(options) do offered = offered or option.Kind == "Capture" and option.Target == target end
		if S.autoCatch and req and offered and sift.verdict == nil then
			local pick = Story.look(battle, seat, req, options, target, sift)
			if pick then return pick end
		end
	end
	if target and S.autoCatch and req then
		local how, hunt = rules(), Story.hunting()
		if hunt and questOnly then
			local fresh = string.sub(reason, 1, 4) == "New "
			how.keep = fresh and Story.stage().kind ~= "Catch" and Story.BEST or Story.GOOD
			-- A sleeping one is 2.5 times easier, and it keeps the team from knocking a weak one out.
			if Story.need and Story.need.album then how.sleep, how.swapped = true, current.lulled end
		elseif not hunt and questOnly and Job.on() then how.keep = Story.plain() > 0 and Story.GOOD or nil
		elseif hunt then
			if not current.rare then current.rare = reason; Story.met(reason, battle.Eleons[target]) end
			how.sleep, how.swapped = true, current.lulled
		end
		-- What is really wanted is brought low and put to sleep before the first plate; so is the hunted one when nobody can look.
		if sift or not questOnly then how.sleep, how.swapped = true, current.lulled end
		how.thrift = how.sleep and (battle.Turn or 0) < 30
		-- A spell that never lands is not cast for ever: three without any sleep, ten in all.
		if B.mood(battle.Eleons[target]) == "sleep" then current.slept = true end
		if (current.spells or 0) >= (current.slept and 10 or 3) then how.sleep = false end
		how.held = current.held
		local pick, chance, hold = B.catch(battle, req, options, target, how)
		local spell, mine = pick and pick.Kind == "Skill" and B.SLEEP[B.called(pick.Skill)], current
		if pick and (pick.Kind == "Swap" or spell) then
			Story.once(function()
				if spell then mine.spells = (mine.spells or 0) + 1 elseif hold then mine.held = true else mine.lulled = true end
			end)
		end
		-- A nice-to-have is not worth 15 plates: live 20:13 five went at a Golem Lizard with 2.7 % each.
		if pick and pick.Kind == "Capture" and reason == "a good fit for the team" and (tonumber(chance) or 100) < 8 then pick = nil end
		if pick and pick.Kind == "Capture" and hunt and questOnly and string.sub(reason, 1, 4) == "New " and (tonumber(chance) or 100) < 8 then pick = nil end
		if pick then
			local seen = battle.Eleons[target]
			if pick.Kind == "Capture" then Log.info(string.format("throw %s at %s (%s) chance=%.1f health=%s/%s mark=%s", tostring(pick.Item), tostring(seen.Species), reason, tonumber(chance) or 0, tostring(seen.Health), tostring(seen.MaxHealth), tostring(B.mood(seen))))
			else Log.info(string.format("catching %s (%s): %s health=%s/%s mark=%s", tostring(seen.Species), reason, tostring(pick.Skill or pick.Kind), tostring(seen.Health), tostring(seen.MaxHealth), tostring(B.mood(seen)))) end
			S.battleStatus = chance and string.format("Catching %s (%d%%)", reason, chance) or "Weakening " .. reason
			return pick
		end
		if CFG.rareGuard and not questOnly and not hunt and not waitedOut() then
			S.battleStatus = reason .. ": no plate works, your turn"
			if S.guarded ~= session.BattleId then S.guarded = session.BattleId; notify(reason .. ": no usable plate. Auto battle paused.") end
			return nil
		end
	end
	if CFG.runCommons and not target then
		for _, option in ipairs(options) do
			if option.Kind == "Run" then S.battleStatus = "Running from a common" return option end
		end
	end
	if req then
		local answer, why = Engine.ask(req, B.budget(current.win, CFG.engineMs, current.trainer))
		if answer and byKey[answer.best] then
			current.win = answer.win or 0
			S.engineTurns = S.engineTurns + 1
			local pick = byKey[answer.best]
			S.battleStatus = string.format("Win chance %d%%, %s", math.floor((answer.win or 0) * 100 + 0.5), pick.Skill or "swap")
			local me, foe = req.me.mons[1], req.foe.mons[req.foe.active[1] + 1]
			local foeView = battle.Eleons[B.foesOnField(battle, seat)[1]]
			Log.info(string.format("turn=%s pick=%s win=%.2f alive=%.1f sims=%s ms=%s me=%s Lv%d %d/%d foe=%s Lv%d %d/%d team=%d foes=%d+%d beam=%s stages=%s", tostring(battle.Turn),
				tostring(pick.Skill or pick.Kind), current.win, answer.left or 0, tostring(answer.iters), tostring(answer.ms), tostring(battle.Eleons[me.id] and battle.Eleons[me.id].Species or me.id),
				me.lvl, me.hp, me.max, tostring(foeView and foeView.Species), foe.lvl, foe.hp, foe.max, #req.me.mons, #req.foe.mons, req.foe.hidden, tostring(foe.beam or "-"), table.concat(foe.stage or {}, ",")))
			if current.trainer and S.autoHeal and CFG.usePotions and not Story.sinking() and not (Story.need and Story.need.noBag) and (current.potions or 0) < 6 then
				local potion = B.potion(battle, req, options, current.win)
				if potion then
					local mine = current
					Story.once(function() mine.potions = (mine.potions or 0) + 1 end)
					S.battleStatus = "Using " .. potion.Item
					Log.info(string.format("battle potion %s on %s", potion.Item, tostring(potion.Target)))
					return potion
				end
			end
			local run = CFG.fleeLosing and not Story.sinking() and not target and (current.flees or 0) < 3 and B.flee(battle, seat, options, current.win)
			if run then
				local mine = current
				Story.once(function() mine.flees = (mine.flees or 0) + 1 end)
				S.battleStatus = "Losing fight: running"
				Log.info("fleeing a losing wild battle")
				return run
			end
			return pick
		end
		Engine.miss("engine skipped", why, "engine-miss")
		local key = B.fallback(req)
		if key then
			S.battleStatus = "Strongest move: " .. tostring(byKey[key].Skill or "swap")
			return byKey[key]
		end
	elseif due("req-miss", 30) then Log.warn("no search request: " .. tostring(byKey)) end
	for _, option in ipairs(options) do if option.Kind == "Skill" then return option end end
	for _, option in ipairs(options) do if option.Kind == "Swap" then return option end end
	return nil
end

-- Fighting on with a nearly fainted team because a loss heals it (see healTick).
function Story.sinking() return os.clock() < (Story.sink or 0) end
local function bestReplacement(session, battle, ids)
	if #ids == 1 then return ids[1] end
	if Story.sifting() then
		local foes, looker, rest = B.foesOnField(battle, session.Seat), nil, {}
		for _, id in ipairs(ids) do
			local view = battle.Eleons[id]
			if view and view.Own and B.looker({ Eleons = { [id] = view } }, session.Seat) then looker = looker or id else rest[#rest + 1] = id end
		end
		local memo = foes[1] and current.sift and current.sift[foes[1]]
		-- The hunted one still has to be looked at: a free way in. Else the one with Mind Meld stays out of it.
		if looker and #foes == 1 and B.isWild(battle, foes[1]) and Story.sifting(battle.Eleons[foes[1]].Species) and not Story.plainRare(battle.Eleons[foes[1]]) and not (memo and memo.verdict ~= nil) and Story.plates() > 0 then return looker end
		if looker and #rest > 0 then ids = rest end
		if #ids == 1 then return ids[1] end
	end
	local built, req, byKey = pcall(B.replace, battle, session.Seat, ids)
	if built and req then
		local answer, why = Engine.ask(req, B.budget(current.win, CFG.engineMs * 2, current.trainer))
		if answer and byKey[answer.best] then
			current.win = answer.win or 0
			local id = byKey[answer.best].Incoming
			Log.info(string.format("send in %s win=%.2f alive=%.1f", tostring(battle.Eleons[id] and battle.Eleons[id].Species), current.win, answer.left or 0))
			return id
		end
		Engine.miss("replacement search skipped", why, "replace-miss")
	elseif due("replace-miss", 60) then Log.warn("replacement: " .. tostring(built and byKey or req)) end
	local foes = B.foesOnField(battle, session.Seat)
	local best, bestScore = ids[1], -math.huge
	for _, id in ipairs(ids) do
		local view = battle.Eleons[id]
		local mon = view and view.Own and B.ownMon(view.Own, view)
		if mon then
			local score = mon.hp / mon.max * 0.3
			for _, foeId in ipairs(foes) do
				local foe = B.foeMon(battle, battle.Eleons[foeId], mon.lvl)
				if foe then
					local req = { skills = {}, chart = lib("Data").getEleonTypesData() }
					for _, side in ipairs({ mon, foe }) do for _, name in ipairs(side.skills) do req.skills[name] = B.skillRow(name) end end
					local deal, take = 0, 0
					for _, name in ipairs(mon.skills) do deal = math.max(deal, B.damage(req, mon, foe, name, 0.925)) end
					for _, name in ipairs(foe.skills) do take = math.max(take, B.damage(req, foe, mon, name, 0.925)) end
					score = score + math.min(1, deal / math.max(1, foe.hp)) - math.min(1, take / math.max(1, mon.hp))
				end
			end
			if score > bestScore then best, bestScore = id, score end
		end
	end
	return best
end

local function answerChoices(session, choices)
	local battle = session.Latest:Get()
	if not battle then return nil end
	local Legal = lib("Legal")
	if choices.Stop == "selection" then
		return Legal.chooseSelection(choices, function(options) return chooseFor(session, battle, options) end)
	elseif choices.Stop == "replacement" then
		return Legal.fillReplacement(choices, function(ids) return bestReplacement(session, battle, ids) end)
	elseif choices.Stop == "skillLearn" then
		local view = battle.Eleons[choices.Learner]
		local forget
		if S.autoLearn and view and view.Own then forget = B.learn(view.Own, choices.Learn, choices.Known) end
		Log.info(string.format("skill learn %s forget=%s", tostring(choices.Learn), tostring(forget)))
		return { Kind = "SkillLearn", Seat = choices.Seat, Window = choices.Window, Learner = choices.Learner, Learn = choices.Learn, Forget = forget }
	end
	return nil
end

-- 0386 JoinIntro holds the playback until everything is loaded, takes the encounter cover (1157, above every other
-- screen) and only then lifts it. A battle that is over before that leaves the cover up for good: each new encounter played
-- on top of it (a friend's log 2026-12-26, battles of 0 and 1 s). So nothing is answered or skipped until it is gone.
local COVERS = { WildTransition = true, SceneBattleTransition = true }
local covers = setmetatable({}, { __mode = "k" })
function Story.covered(gui)
	for _, screen in ipairs(gui and gui:GetChildren() or {}) do if COVERS[screen.Name] then return screen end end
	return nil
end
function Story.opening(session)
	if not session or os.clock() - (current.at or 0) > 10 then return false end
	if Story.covered(LP:FindFirstChildOfClass("PlayerGui")) then return true end
	local ok, state = pcall(function() return session:Cursor().State end)
	return ok and state == "Paused"
end
-- Takes down a cover that no battle will lift any more.
function Story.uncover(gui)
	local now, all = os.clock(), {}
	for _, screen in ipairs(gui:GetChildren()) do
		if COVERS[screen.Name] then
			local row = covers[screen]
			if not row then
				row = { at = now }
				covers[screen] = row
				-- The cover in use is the only upvalue of isMounted; the game has no other way back to it once it is taken.
				pcall(function()
					for _, value in { debug.getupvalue(lib("Cover").isMounted, 1) } do if type(value) == "table" and value._coverClock then row.handle = value end end
				end)
			end
			all[#all + 1] = { screen = screen, row = row }
		end
	end
	if current.session then S.coverFree = nil else S.coverFree = S.coverFree or now end
	for _, one in ipairs(all) do
		local row, age = one.row, now - one.row.at
		local left = age > 25 or age > 8 and S.coverFree and now - S.coverFree > 8
		for _, other in ipairs(all) do left = left or age > 3 and other.row.at > row.at end
		if left and not row.cancelled then
			row.cancelled = now
			local ok, why = pcall(asGame, function() row.handle:Cancel() end)
			Log.warn(string.format("encounter screen left behind for %d s: taken down ok=%s %s", age, tostring(ok), ok and "" or tostring(why)))
		elseif left and now - row.cancelled > 2 then
			one.screen:Destroy()
			if lib("Fade") then pcall(asGame, lib("Fade").fromBlackAsync, 0) end
		end
	end
end
local function battleTick()
	local Session = lib("Session")
	local session = Session and Session.current()
	if session ~= current.session then
		current = { session = session, tries = {}, at = os.clock() }
		if session then
			S.battles = S.battles + 1
			local startedAt, skippedBefore, battleRef = os.clock(), S.skipped, current
			current.credits = Story.credits()
			current.met = os.clock() - (Story.passing or -10) < 1.5
			-- Fired before the entry's first cue starts, which is when its time limit is fixed.
			if session.EntryStarted then
				current.entryConn = session.EntryStarted:Connect(function(entry)
					if S.alive and S.autoBattle and CFG.fastBattles and session.Role ~= "Spectator" and entry and entry.Stop == "ended" and not Story.opening(session) then
						battleRef.ending = true
						pcall(function() session:SetSpeed(ENDING_SPEED) end)
					end
				end)
			end
			current.conn = session.Ended:Connect(function(outcome, view)
				local seat = view and view.Seats and view.Seats[session.Seat]
				local won = seat ~= nil and view.WinningSide == seat.Side
				if seat and not won then
					local chief
					-- A boss brings allies with names of their own: the one the quest names counts.
					for _, other in view.Seats do
						if other.Npc and (not chief or Story.fightQuest and Story.fightQuest[other.Npc]) then chief = other.Npc end
					end
					if chief then Story.beatenBy, Story.beatenAt, dueAt.scout = chief, os.clock(), nil end
				end
				if won then S.wins = S.wins + 1 end
				Story.ended(won, battleRef)
				Story.tallied(battleRef, view, session.Seat)
				for _, capture in ipairs(view and view.Captures or {}) do
					if capture.Captured and capture.Seat == session.Seat then
						S.caught = S.caught + 1
						notify("Caught " .. tostring(capture.Species))
						if S.autoHunt and capture.Species == CFG.huntFor then
							-- 3632 sends the whole record with an own catch, so its passive is known at once.
							local passive = capture.Record and capture.Record.Passive
							if CFG.huntShiny and not (capture.Record and capture.Record.Shiny == true) then Log.info("caught one that is not shiny: the hunt goes on")
							elseif not CFG.huntHidden or passive == Story.hiddenOf(CFG.huntFor) and passive ~= nil then Story.gotIt = true
							else
								local sift = battleRef.sift and next(battleRef.sift) and select(2, next(battleRef.sift))
								if not (sift and sift.verdict == false) then Story.sifted = (Story.sifted or 0) + 1 end
								Log.info(string.format("caught %s with %s: not the hidden one, %d checked", tostring(capture.Species), tostring(passive), Story.sifted or 0))
							end
						end
						if Story.keepers then Story.keepers[capture.Species] = nil end
						dueAt.fit = nil
						if Story.recruit and Story.recruit.species == capture.Species then Story.recruit, dueAt.scout = nil, nil end
					end
				end
				S.battleStatus, S.endedAt = "Battle over", os.clock()
				S.healNow = Story.healsAfter() or nil
				if won then Job.timed(battleRef.trainer and "trainer" or "wild", os.clock() - startedAt) end
				if battleRef.met and not battleRef.trainer then S.bumps = (S.bumps or 0) + 1 end
				Log.info(string.format("battle ended outcome=%s won=%s turns=%s seconds=%d skipped=%d met=%s", tostring(outcome), tostring(won), tostring(view and view.Turn), os.clock() - startedAt, S.skipped - skippedBefore, battleRef.met and "on the way" or "wanted"))
			end)
		else S.battleStatus = "No battle" end
	end
	if not session then return end
	if CFG.fastBattles and current.speed ~= CFG.battleSpeed then
		current.speed = CFG.battleSpeed
		pcall(function() session:SetSpeed(CFG.battleSpeed) end)
	elseif not CFG.fastBattles and current.speed then
		current.speed = nil
		pcall(function() session:SetSpeed(1) end)
	end
	if not S.autoBattle or current.busy or session.Role == "Spectator" then return end
	if not current.open then
		if Story.opening(session) then return end
		current.open = true
	end
	if CFG.fastBattles and not current.ending then
		-- Nothing is left to decide once the last entry is in: play it out at full speed.
		pcall(function()
			local entries = session:Entries()
			if entries[#entries].Stop == "ended" then current.ending = true; session:SetSpeed(ENDING_SPEED) end
		end)
	end
	if CFG.instantTurns and not current.noFollow then
		-- session:Follow() is the game's own jump to the newest entry (0386 late join).
		-- Endings still play out, because their playback report ends the battle.
		local ok, err = pcall(function()
			local entries = session:Entries()
			local newest = entries[#entries]
			if #entries ~= current.followed and B.turnWaiting(newest, session:Cursor(), session.Choices:Get()) then
				current.followed = #entries
				session:Follow()
				S.skipped = S.skipped + 1
			end
		end)
		if not ok then current.noFollow = true; Log.warn("instant turns off for this battle: " .. tostring(err)) end
	end
	local choices = session.Choices:Get()
	if not choices then return end
	local key = tostring(choices.Window) .. choices.Stop
	if current.done == key or os.clock() < (current.retryAt or 0) then return end
	current.busy = true
	local mine = current
	spawnGame(function()
		local ok, err = pcall(function()
			-- The search runs inside the pause, not after it.
			local answerAt = os.clock() + CFG.thinkDelay * (0.7 + math.random() * 0.6)
			mine.commit = nil
			local input = answerChoices(session, choices)
			if input and os.clock() < answerAt then task.wait(answerAt - os.clock()) end
			local now = session.Choices:Get()
			if not S.alive or not S.autoBattle or not now or now.Window ~= choices.Window then return end
			-- Paused for a rare: look again soon in case a toggle changed.
			if not input then mine.retryAt = os.clock() + 1.5 return end
			local accepted, refusal = session:SubmitAsync(input)
			if accepted then
				mine.done = key
				S.turns = S.turns + 1
				if mine.commit then mine.commit() end
				return
			end
			mine.tries[key] = (mine.tries[key] or 0) + 1
			mine.retryAt = os.clock() + 1
			-- A refused potion is not tried again in this fight; a refused move says nothing about potions.
			for _, choice in ipairs(refusal ~= nil and refusal ~= "Throttled" and type(input) == "table" and input.Choices or {}) do
				if choice.Kind == "Item" then mine.potions = math.huge end
			end
			Log.warn(string.format("input refused window=%s reason=%s try=%d", key, tostring(refusal), mine.tries[key]))
			if mine.tries[key] >= 4 and S.autoStory then mine.retryAt = os.clock() + 20
			elseif mine.tries[key] >= 4 then mine.done = key; S.battleStatus = "Move refused: choose this turn yourself" end
		end)
		mine.busy = false
		if not ok then
			mine.retryAt = os.clock() + 2
			Log.err("battle", err)
			S.battleStatus = "Battle error (logged)"
		end
	end)
end

-- ---------------------------------------------------------------- autoskip
local function press(button)
	if not button then return false end
	return (pcall(function() firesignal(button.Activated) end))
end
local hosts, hostCount, hostIdle = {}, 0, nil
-- 1467 opens its "Congrats! X evolved into Y!" lines on a screen of its own (2563 EVOLUTION_DIALOGUE_GUI_NAME)
-- without a Next button. Nothing goes on until each line is clicked away.
local TALKS = { DialogueGui = true, EvolutionDialogue = true }
local evolving = {}
-- Should a line not react, end the scene the way the game does when a battle starts (1465 cancel).
local function endEvolution(gui)
	local screen = gui:FindFirstChild("EvolutionDialogue")
	if not screen then evolving = {} return end
	if evolving.screen ~= screen then evolving = { screen = screen, at = os.clock() } Log.info("evolution scene: clicking through") end
	if os.clock() - evolving.at > 60 and due("evolution-cancel", 30) then
		local ok, why = pcall(asGame, lib("EvolutionScene").cancel)
		Log.warn("evolution scene stayed open: cancelled ok=" .. tostring(ok) .. " " .. tostring(why))
	end
end
-- 1127 GymVersus: Marin and Victrious open a "you vs them" screen with a Ready button and wait 40 s for it. It is no
-- battle yet, so the world looked open and autoplay travelled away from it (live 2026-12-26 05:02:22-05:02:54).
function Story.versus(gui)
	local screen = gui and (gui:FindFirstChild("GymVersus") or gui:FindFirstChild("FriendlyVersus"))
	if not screen then Story.duel = nil return nil end
	if not Story.duel or Story.duel.screen ~= screen then Story.duel = { screen = screen, at = os.clock(), n = 0 } end
	-- The game takes it down itself; one that stays far past its countdown must not hold autoplay for good.
	return os.clock() - Story.duel.at < 90 and screen or nil
end
function Story.ready(gui)
	local screen = Story.versus(gui)
	if not screen or screen.Name ~= "GymVersus" then return end
	-- 1137: Interactable only once the intro is over, and never while a request is out.
	local button, duel = screen:FindFirstChild("Ready", true), Story.duel
	if button and button:IsA("GuiButton") and button.Interactable and due("versus-ready", 1.5) and press(button) then
		duel.n = duel.n + 1
		if duel.n == 1 then Log.info(string.format("versus screen: pressed Ready after %.1f s", os.clock() - duel.at)) end
	end
end
local function skipTick()
	local gui = LP:FindFirstChildOfClass("PlayerGui")
	if not gui then return end
	Story.uncover(gui)
	if CFG.skipDialogue then
		local open = 0
		for _, screen in ipairs(gui:GetChildren()) do if TALKS[screen.Name] then open = open + 1 end end
		-- Several hosts can be alive at once and only one is talking, so keep them all.
		-- The scan walks the whole heap: only when a new one opened or none is talking.
		if open == 0 then hosts, hostCount, hostIdle = {}, 0, nil
		elseif (open ~= hostCount or hostIdle and os.clock() - hostIdle > 1) and due("dialogue-scan", 1) then
			hosts, hostCount = {}, open
			local ok, found = pcall(filtergc, "table", { Keys = { "_choiceIds", "_autoAdvance", "_typingSpeed", "_destroyed" } }, false)
			for _, candidate in ipairs(ok and type(found) == "table" and found or {}) do
				if rawget(candidate, "_destroyed") == false and rawget(candidate, "_boxUp") ~= nil then hosts[#hosts + 1] = candidate end
			end
			if #hosts == 0 and due("dialogue-miss", 60) then Log.warn("dialogue controller not found: " .. tostring(ok and "no match" or found)) end
		end
		local busy = false
		for _, host in ipairs(hosts) do
			if not rawget(host, "_destroyed") then
				local ok, err = true, nil
				if rawget(host, "_typewriter") ~= nil then
					busy = true
					ok, err = pcall(asGame, host._skipLine, host)
				elseif rawget(host, "_onChoose") then
					busy = true
					if #host._choiceIds == 1 then
						if due("only-choice", 0.4) then ok, err = pcall(asGame, host._choose, host, 1) end
					elseif #host._choiceIds > 1 and Story.merge(host) then
					elseif S.autoStory and #host._choiceIds > 1 and due("reply", 0.8) then ok, err = pcall(asGame, Story.reply, host) end
				end
				if not ok and due("dialogue-error", 30) then Log.err("dialogue", err) end
			end
		end
		if busy or open == 0 then hostIdle = nil else hostIdle = hostIdle or os.clock() end
		if hostIdle and os.clock() - hostIdle > 6 and due("dialogue-idle", 30) then
			Log.warn(string.format("dialogue open but idle: screens=%d hosts=%d", open, #hosts))
		end
	end
	if CFG.skipCutscenes and due("cutscene", 0.4) then
		for _, screen in ipairs(gui:GetChildren()) do
			-- CutsceneSkip.mount owns DisplayOrder 950 whatever name the caller gives it.
			if screen:IsA("ScreenGui") and screen.Enabled and screen.DisplayOrder == 950 then
				local skip = screen:FindFirstChild("SkipButton", true)
				-- Some scenes ignore the button (live 02:39:27, 50 presses in 25 s): press three times, then rarely.
				local cut = Story.cuts[screen] or { n = 0, at = 0 }
				if skip and skip.Visible and (cut.n < 3 or os.clock() - cut.at > 5) and press(skip:FindFirstChildWhichIsA("GuiButton", true)) then
					cut.n, cut.at = cut.n + 1, os.clock()
					Story.cuts[screen] = cut
					if cut.n == 1 then Log.info("skipped " .. screen.Name) elseif cut.n == 4 then Log.info(screen.Name .. " ignores skip: waiting for it to end") end
				end
			end
		end
	end
	if CFG.skipDialogue then endEvolution(gui) end
	if S.autoStory and not Story.asking and due("survival", 3) then
		Story.asking = true
		spawnGame(function()
			local ok, why = pcall(Story.survive)
			Story.asking = false
			if not ok and due("survival-error", 120) then Log.err("survival", why) end
		end)
	end
	if S.autoStory and due("panels", 0.7) then Story.panels(gui) end
	if S.autoStory then Story.ready(gui) end
	if (S.autoStory or S.autoGrind) and due("popups", S.blockedAt and 0.5 or 2) then Story.popups(gui) end
	Story.finish(gui)
end

-- ---------------------------------------------------------------- walking
local function character()
	local char = LP.Character
	local hum, root = char and char:FindFirstChildOfClass("Humanoid"), char and char:FindFirstChild("HumanoidRootPart")
	if hum and root and hum.Health > 0 then return hum, root end
	return nil
end
local function worldReady()
	local Hooks = lib("Hooks")
	if not Hooks then return false, "Battle hooks unavailable" end
	if Hooks.isInBattle() then return false, "In battle" end
	local gui = LP:FindFirstChildOfClass("PlayerGui")
	if gui and gui:FindFirstChild("DialogueGui") then return false, "Waiting for a dialogue to finish" end
	if Story.versus(gui) then return false, "Waiting for the fight to start" end
	if not Hooks.canResumeWorldGameplay() then return false, "Waiting for the world to open" end
	return true
end
-- Route search over the real ground. PathfindingService found nothing up this game's hills
-- (live log 2026-12-22: "no path: 76 studs away, 42 up"), and the character may climb 89
-- degree slopes, so this probes what the character itself can walk, jump or drop onto.
local FLAT = Vector3.new(1, 0, 1)
local CELL, DROP = 4, 25
local Nav = { blocked = {}, hits = {}, guards = {}, guardMemo = {}, mobs = {}, tall = {}, patches = {}, steps = {}, stepCount = 0, detours = 0, walls = {}, reach = 5.8, dodges = 0,
	file = "configs/eleons_paths.json", book = {}, scars = {}, trail = {}, trailCount = 0, far = {}, ways = {}, posts = {}, judged = {}, sight = 20 }
local Walk = {}
local function cellOf(x, z) return math.floor(x / CELL + 0.5), math.floor(z / CELL + 0.5) end
-- One number per cell: far cheaper than building a string for every neighbour.
function Nav.spot(cx, cz) return (cx + 32768) * 65536 + cz + 32768 end
-- The same, for one floor of that cell: the top of a cliff and its foot share a cell.
function Nav.layer(cx, cz, y) return Nav.spot(cx, cz) * 1024 + math.floor(y / 6 + 0.5) + 512 end
function Nav.params()
	local params, skip = RaycastParams.new(), {}
	for _, player in ipairs(Players:GetPlayers()) do if player.Character then skip[#skip + 1] = player.Character end end
	local wild = workspace:FindFirstChild("WorldEleons")
	if wild then skip[#skip + 1] = wild end
	params.FilterType, params.FilterDescendantsInstances = Enum.RaycastFilterType.Exclude, skip
	params.RespectCanCollide, params.IgnoreWater = true, true
	-- What the character passes through is not a wall.
	local _, root = character()
	if root and root.CollisionGroup then params.CollisionGroup = root.CollisionGroup end
	return params
end
function Nav.ground(pos, params, up, down)
	local hit = workspace:Raycast(pos + Vector3.new(0, up, 0), Vector3.new(0, -up - down, 0), params)
	return hit and hit.Position or nil
end
-- What the character learned by walking, kept between sessions: `scars` are spots that stopped it
-- (they cost more each time and heal when it gets through), `trail` is ground it has really walked.
function Nav.open(map)
	Nav.map, Nav.steps, Nav.stepCount, Nav.patches, Nav.ways = map, {}, 0, {}, {}
	if not Nav.loaded then
		Nav.loaded = true
		pcall(function()
			local saved = isfile(Nav.file) and HttpService:JSONDecode(readfile(Nav.file))
			if type(saved) == "table" and saved.v == 1 and type(saved.maps) == "table" then Nav.book, Nav.sight = saved.maps, math.clamp(tonumber(saved.sight) or 20, 20, 32) end
		end)
	end
	local page = type(Nav.book[map]) == "table" and Nav.book[map] or {}
	Nav.scars, Nav.trail, Nav.trailCount, Nav.posts, Nav.forced = {}, {}, 0, {}, nil
	for id, at in type(page.posts) == "table" and page.posts or {} do
		if type(id) == "string" and type(at) == "table" and tonumber(at[1]) and tonumber(at[2]) and tonumber(at[3]) then Nav.posts[id] = Vector3.new(tonumber(at[1]), tonumber(at[2]), tonumber(at[3])) end
	end
	for key, n in type(page.scars) == "table" and page.scars or {} do
		if tonumber(key) and tonumber(n) then Nav.scars[tonumber(key)] = math.clamp(tonumber(n), 0, 6) end
	end
	for _, key in ipairs(type(page.trail) == "table" and page.trail or {}) do
		if type(key) == "number" and Nav.trailCount < 5000 then Nav.trail[key] = true; Nav.trailCount = Nav.trailCount + 1 end
	end
end
function Nav.save()
	if not Nav.dirty or not Nav.map then return end
	Nav.dirty = false
	local page = { scars = {}, trail = {}, posts = {} }
	for key, n in Nav.scars do if n > 0 then page.scars[string.format("%d", key)] = n end end
	for key in Nav.trail do page.trail[#page.trail + 1] = key end
	for id, at in Nav.posts do page.posts[id] = { math.floor(at.X), math.floor(at.Y), math.floor(at.Z) } end
	Nav.book[Nav.map] = page
	local ok, why = pcall(function() writefile(Nav.file, HttpService:JSONEncode({ v = 1, sight = Nav.sight, maps = Nav.book })) end)
	if not ok and due("paths-save", 600) then Log.warn("learned paths not saved: " .. tostring(why)) end
end
function Nav.scar(pos, floor, weight)
	local cx, cz = cellOf(pos.X, pos.Z)
	local key = Nav.layer(cx, cz, floor)
	Nav.scars[key], Nav.dirty = math.min(6, (Nav.scars[key] or 0) + weight), true
	if Nav.trail[key] then Nav.trail[key] = nil; Nav.trailCount = Nav.trailCount - 1 end
end
-- Called with every step taken: new ground is remembered, a scar that was crossed heals.
function Nav.tread(here)
	local cx, cz = cellOf(here.X, here.Z)
	local key = Nav.layer(cx, cz, here.Y - 3)
	if key == Nav.under then return end
	Nav.under = key
	local scar = Nav.scars[key]
	if scar then Nav.scars[key], Nav.dirty = scar > 1 and scar - 1 or nil, true
	elseif not Nav.trail[key] and Nav.trailCount < 5000 then Nav.trail[key], Nav.trailCount, Nav.dirty = true, Nav.trailCount + 1, true end
end
-- Fences, rocks and railings below the chest: 245 of the 340 jams logged up to 2026-12-23 had one at shin
-- height, which the body probe never looked at. Returns whether it can pass, and whether that takes a jump.
function Nav.low(p, g, params)
	local to = Vector3.new(g.X, g.Y < p.Y - 1.5 and p.Y or g.Y, g.Z)
	local way = to - p
	local hit = workspace:Raycast(p + Vector3.new(0, 1.3, 0), way, params) or workspace:Spherecast(p + Vector3.new(0, 2.3, 0), 0.8, way, params)
	if not hit then return true, false end
	if hit.Normal and hit.Normal.Y > 0.6 then return true, false end
	local flat = way * FLAT
	flat = flat.Magnitude > 0.1 and flat.Unit or flat
	local top
	for _, past in ipairs({ 0.1, 0.5 }) do
		local over = Nav.ground(Vector3.new(hit.Position.X + flat.X * past, p.Y, hit.Position.Z + flat.Z * past), params, Nav.reach + 0.5, 0.5)
		if over and (not top or over.Y > top) then top = over.Y end
	end
	-- No top within reach: too high to jump, or the probe began inside it.
	if not top or top - p.Y > Nav.reach then return false end
	if top - p.Y <= 2.2 then return true, false end
	-- A wall that leans over the character: a probe that starts up there starts inside it and sees nothing
	-- (tunnel edge at -2369,300,-188 of Route 3, live 18:26: half a minute of jumping at it).
	if workspace:Raycast(p + Vector3.new(0, 1, 0), Vector3.new(0, top - p.Y + 3, 0), params) then return false end
	local a = Vector3.new(p.X, top + 2.7, p.Z)
	local over = Vector3.new(g.X, a.Y, g.Z) - a
	if workspace:Spherecast(a, 1.2, over, params) or workspace:Raycast(a, over, params) then return false end
	return true, true
end
-- Whether the body fits down to `floor`. A ray also falls through the seams between two meshes: live 18:35 a crack
-- at -2540,421,100 passed for a 118 stud drop, and the character stood on it.
function Nav.fits(x, y, z, floor, params)
	local hit = workspace:Spherecast(Vector3.new(x, y + 4, z), 1.3, Vector3.new(0, floor - y - 4, 0), params)
	return not hit or hit.Position.Y < floor + 4
end
-- Ground reached by stepping from ground point `p` to (x, z), and whether it takes a jump.
function Nav.step(p, x, z, params)
	for _, lift in ipairs({ 3, Nav.reach + 0.5 }) do
		local g = Nav.ground(Vector3.new(x, p.Y, z), params, lift, DROP)
		if g and g.Y - p.Y <= Nav.reach and (p.Y - g.Y < 5 or Nav.fits(x, p.Y, z, g.Y, params)) then
			local top = math.max(p.Y, g.Y) + 3.4
			local a, b = Vector3.new(p.X, top, p.Z), Vector3.new(x, top, z)
			-- A sphere that already touches a wall does not report it, so a character leaning on
			-- one kept getting the way through it (live 2026-12-23: Clementine, 24 jams at one spot).
			local open = not workspace:Spherecast(a, 1.3, b - a, params) and not workspace:Raycast(a, b - a, params)
				and not (g.Y - p.Y > 2.2 and workspace:Raycast(p + Vector3.new(0, 1, 0), Vector3.new(0, g.Y - p.Y + 3, 0), params))
			-- What blocks the body may still be low enough to jump over.
			local pass, hop = Nav.low(p, g, params)
			if pass and (open or hop) then return g, hop or g.Y - p.Y > 2.2 end
		end
	end
	return nil
end
-- The way out of a hollow when the careful search finds none: long drops, and slopes up to
-- 70 degrees. A sheer wall ends it: live 06:01:58 to 06:05:53 a rock face passed as a slope, 61 jams.
function Nav.scramble(p, x, z, params)
	local at, way = p, Vector3.new(x - p.X, 0, z - p.Z)
	local count = math.max(1, math.ceil(way.Magnitude))
	for i = 1, count do
		local hit = workspace:Raycast(Vector3.new(p.X + way.X * i / count, at.Y + 5.5, p.Z + way.Z * i / count), Vector3.new(0, -165, 0), params)
		if not hit then return nil end
		-- Over a crack: the floor beside it carries.
		if hit.Position.Y < at.Y - 5 and not Nav.fits(hit.Position.X, at.Y, hit.Position.Z, hit.Position.Y, params) then hit = { Position = Vector3.new(hit.Position.X, at.Y, hit.Position.Z) } end
		local rise, lift = hit.Position.Y - at.Y, Vector3.new(0, 3, 0)
		if rise > 2.2 and (not hit.Normal or hit.Normal.Y > 0.95) then return nil end
		local over = Vector3.new(hit.Position.X, math.max(at.Y, hit.Position.Y), hit.Position.Z)
		if workspace:Raycast(at + lift, over - at, params) then return nil end
		if rise > 1 then
			-- The ground probes see only the tops. Look at the face the character would push against.
			local flat = Vector3.new(way.X / count, 0, way.Z / count)
			for _, y in ipairs({ 0.5, rise * 0.5, rise - 0.3 }) do
				local face = workspace:Raycast(at + Vector3.new(0, y, 0), flat * 1.5, params)
				if face and face.Normal and face.Normal.Y < 0.34 then return nil end
			end
		end
		at = hit.Position
	end
	-- The body is wider than the rays above: the wall of a tunnel passed as open (-2323,310,-223, live 18:38).
	local a = Vector3.new(p.X, math.max(p.Y, at.Y) + 3.6, p.Z)
	local over = Vector3.new(at.X, a.Y, at.Z) - a
	if workspace:Spherecast(a, 1.2, over, params) or workspace:Raycast(a, over, params) or workspace:Raycast(p + Vector3.new(0, 1, 0), Vector3.new(0, a.Y - p.Y, 0), params) then return nil end
	return at, false
end
-- Wild Eleons that start a pointless fight on the way. Rare ones and quest targets are welcome. The ones that
-- walk around are "Enraged" and are never offered for a catch (live 16:33:58); catches come from shaking grass.
function Nav.welcome(model)
	if S.autoHunt and model.Name == CFG.huntFor and not model:GetAttribute("IsShiny") then return false end
	if model:GetAttribute("IsShiny") or Story.need and Story.need.seek[model.Name] then return true end
	local info = lib("Data").findEleon(model.Name)
	return info ~= nil and (info.rarity == "Mythical" or info.rarity == "Legendary" or watched(model.Name, info.displayName or info.name or model.Name))
end
-- The server starts these fights; the client only draws the warning, from 20 studs on (1796). That it is "full" at 8
-- says nothing about the reach: live 2026-12-23 13:30:04 the character walked a ring 14 to 20 studs around
-- Area1_Route2_Trainer8 and was caught there. So the whole warning zone is his, plus room to stop at a run.
-- `Nav.sight` grows when a trainer is seen to catch from further away.
-- Better than any circle: each trainer has a box, and stepping into it is what starts the fight (tag DialogVolume,
-- DialogId "<npc id>_Challenge"). Trainer6 of Route 3 stands at the end of a 101 stud one: caught live 18:00:32 from 49 studs.
-- It is kept as a row of circles, which is what the search, the detours and the watch on the way all work with.
function Nav.boxes()
	local now = os.clock()
	if Nav.zones and now < Nav.zonesAt then return Nav.zones end
	Nav.zones, Nav.zonesAt = {}, now + 20
	for _, volume in ipairs(CollectionService:GetTagged("DialogVolume")) do
		local id = string.match(tostring(volume:GetAttribute("DialogId")), "^(.+)_Challenge$")
		for _, box in ipairs(id and volume:IsDescendantOf(workspace) and volume:GetDescendants() or {}) do
			if box:IsA("BasePart") then
				local size, frame = box.Size, box.CFrame
				local wide, thin, axis = size.X, size.Z, frame.RightVector
				if thin > wide then wide, thin, axis = thin, wide, frame.LookVector end
				local list, reach = Nav.zones[id] or {}, thin / 2 + 2
				local count = math.max(1, math.ceil((wide - thin) / reach))
				for i = 0, count do
					local at = box.Position + axis * ((wide - thin) * (i / count - 0.5))
					list[#list + 1] = { x = at.X, y = at.Y, z = at.Z, reach = reach }
				end
				Nav.zones[id] = list
			end
		end
	end
	return Nav.zones
end
function Story.caught()
	local at, id, best = Nav.lastAt, nil, math.huge
	for name, list in at and Nav.boxes() or {} do
		for _, one in ipairs(list) do
			if (one.x - at.X) ^ 2 + (one.z - at.Z) ^ 2 < (one.reach + 5) ^ 2 and math.abs(one.y - at.Y) < 12 then
				Log.info(string.format("caught by %s in his box at %d,%d,%d", name, at.X, at.Y, at.Z))
				return
			end
		end
	end
	for name, pos in at and Nav.posts or {} do
		local d = (pos - at).Magnitude
		if d < best then id, best = name, d end
	end
	if not id or best > 60 then return end
	Log.info(string.format("caught by %s from %.0f studs at %d,%d,%d sight=%.0f", id, best, at.X, at.Y, at.Z, Nav.sight))
	if best > Nav.sight and best <= 32 then Nav.sight, Nav.forced, Nav.dirty = math.ceil(best), nil, true end
end
-- Trainers that start their fight by themselves, and whether that fight would be lost. Live 2026-12-23
-- 06:24:33 a walk to a chest ran into a Lv 26-27 team of six and lost everything.
function Nav.fights(goal)
	local now = os.clock()
	if not Nav.forced or now > Nav.forcedAt then
		Nav.forced, Nav.forcedAt = {}, now + 0.3
		pcall(function()
			local Rematch = lib("Rematch")
			-- Trainers stream in only when close, which is too late at a run: remember where each one stands.
			for _, trainer in ipairs(lib("Trainers").getTrainers()) do
				if Rematch.forcesEncounterFor(trainer.npcId) then
					local pos, post = trainer.model:GetPivot().Position, Nav.posts[trainer.npcId]
					if not post or (post - pos).Magnitude > 3 then Nav.posts[trainer.npcId], Nav.dirty = pos, true end
				end
			end
			local boxes, all = Nav.boxes(), table.clone(Nav.posts)
			for id, list in boxes do
				if not all[id] then all[id] = Vector3.new(list[1].x, list[1].y, list[1].z) end
			end
			for id, pos in all do
				if Rematch.forcesEncounterFor(id) then
					local known = Nav.judged[id]
					if not known or now > known.till then
						local ok, lost = pcall(Story.loses, id)
						known = { till = now + 2, lost = not ok or lost }
						Nav.judged[id] = known
					end
					local deadly = known.lost
					local wide = deadly and 6 or 2
					if not boxes[id] or Nav.posts[id] then
						Nav.forced[#Nav.forced + 1] = { pos = pos, x = pos.X, y = pos.Y, z = pos.Z, deadly = deadly, r = (boxes[id] and 8 or Nav.sight) + wide, id = id }
					end
					for _, one in ipairs(boxes[id] or {}) do
						Nav.forced[#Nav.forced + 1] = { pos = pos, x = one.x, y = one.y, z = one.z, deadly = deadly, r = one.reach + wide, id = id }
					end
				end
			end
		end)
	end
	local out = {}
	for _, one in ipairs(Nav.forced) do if ((one.pos - goal) * FLAT).Magnitude > (one.deadly and 4 or 14) then out[#out + 1] = one end end
	return out
end
-- Does this route, from point `first` on, pass a fight the team would lose?
function Nav.perilous(from, points, goal, first)
	for _, one in ipairs(Nav.fights(goal)) do
		-- Already inside: only going closer counts, so it can still walk out.
		local center = Vector3.new(one.x, one.y, one.z)
		local near = math.min(one.r - 4, ((center - from) * FLAT).Magnitude - 2)
		if one.deadly and near > 0 then
			local last = from
			for i = first or 1, #points do
				local point = points[i]
				local lane, to = (point.p - last) * FLAT, (center - last) * FLAT
				local t = lane.Magnitude > 0.1 and math.clamp(to:Dot(lane.Unit), 0, lane.Magnitude) or 0
				local gap = lane.Magnitude > 0.1 and (to - lane.Unit * t).Magnitude or to.Magnitude
				if gap < near and math.abs(one.y - point.p.Y) < 20 then return one.id end
				last = point.p
			end
		end
	end
	return false
end
-- What to stay away from now: roaming Eleons and shaking grass. `seek` is how close to the goal they are wanted.
function Nav.dangers(goal, seek)
	local out = Nav.fights(goal)
	if not CFG.avoidMobs then return out end
	local function add(pos, r)
		if ((pos - goal) * FLAT).Magnitude > (seek or -1) then out[#out + 1] = { x = pos.X, y = pos.Y, z = pos.Z, r = r } end
	end
	local wild = workspace:FindFirstChild("WorldEleons")
	for _, model in ipairs(wild and wild:GetChildren() or {}) do
		-- OwnerUser marks a player's own companion.
		if model:IsA("Model") and not model:GetAttribute("OwnerUser") and not Nav.welcome(model) then add(model:GetPivot().Position, 9) end
	end
	for _, patch in ipairs(CollectionService:GetTagged("WildEncounter")) do
		for _, child in ipairs(patch:GetChildren()) do if child.Name == "Static" and child:IsA("BasePart") then add(child.Position, 5) end end
	end
	local terrain = workspace:FindFirstChildOfClass("Terrain")
	for _, child in ipairs(terrain and terrain:GetChildren() or {}) do if child.Name == "RoamingGrass" and child:IsA("Attachment") then add(child.WorldPosition, 6) end end
	return out
end
-- Cells with tall grass. Any tuft can start shaking, so a way around is worth a few steps.
function Nav.grass(here, goal)
	local now = os.clock()
	Nav.tall = {}
	if not CFG.avoidMobs then return end
	for _, patch in ipairs(CollectionService:GetTagged("WildEncounter")) do
		local box, pivot = patch:FindFirstChild("Hitbox"), patch:IsA("Model") and patch:GetPivot().Position
		if box and pivot and math.min(((pivot - here) * FLAT).Magnitude, ((pivot - goal) * FLAT).Magnitude) < 500 then
			local known = Nav.patches[patch]
			if not known or now > known.till then
				known = { till = now + 120, cells = {} }
				for _, tuft in ipairs(box:GetDescendants()) do
					if tuft:IsA("BasePart") then
						local wx, wz = math.min(tuft.Size.X / 2, 60), math.min(tuft.Size.Z / 2, 60)
						for x = -wx, wx, CELL do for z = -wz, wz, CELL do known.cells[Nav.spot(cellOf(tuft.Position.X + x, tuft.Position.Z + z))] = true end end
					end
				end
				Nav.patches[patch] = known
			end
			Nav.tall[#Nav.tall + 1] = known.cells
		end
	end
end
-- Unbeaten trainers start their fight at about 8 studs (1796: the warning runs from 20 to 8).
-- Walk around them, so those fights happen only when autoplay picks them.
function Nav.watch(goal, seek, here)
	Nav.guards, Nav.guardMemo, Nav.mobs = {}, {}, {}
	Nav.guards = Nav.fights(goal)
	local ok, err = pcall(function()
		Nav.mobs = Nav.dangers(goal, seek)
		Nav.grass(here or goal, goal)
	end)
	if not ok and due("avoid-error", 60) then Log.err("avoiding", err) end
end
-- Extra cost of standing here: 400 near a trainer the team would lose to, 60 any other, 45 on a wild Eleon or shaking tuft, 10 near one, 6 tall grass.
function Nav.risk(x, y, z)
	if #Nav.guards == 0 and #Nav.mobs == 0 and #Nav.tall == 0 then return 0 end
	local cx, cz = cellOf(x, z)
	local spot = Nav.spot(cx, cz)
	local key = spot * 1024 + y // 12 + 512
	local known = Nav.guardMemo[key]
	if known == nil then
		known = 0
		for _, one in ipairs(Nav.guards) do
			if (one.x - x) ^ 2 + (one.z - z) ^ 2 < one.r * one.r and math.abs(one.y - y) < 20 then known = math.max(known, one.deadly and 400 or 60) end
		end
		if known == 0 then
			for _, mob in ipairs(Nav.mobs) do
				local gap = (mob.x - x) ^ 2 + (mob.z - z) ^ 2
				if gap < mob.r * mob.r * 3.2 and math.abs(mob.y - y) < 14 then known = math.max(known, gap < mob.r * mob.r and 45 or 10) end
			end
			for _, cells in ipairs(Nav.tall) do if cells[spot] then known = math.max(known, 6) break end end
		end
		Nav.guardMemo[key] = known
	end
	return known
end
-- The next danger the character would walk closer to within 34 studs, and all of them.
function Nav.threat(job, here)
	-- After a battle the game ignores contact for a few seconds (3736 OverworldGraceUntil).
	local gui = LP:FindFirstChildOfClass("PlayerGui")
	local grace = gui and gui:GetAttribute("OverworldGraceUntil")
	if type(grace) == "number" and grace > workspace:GetServerTimeNow() + 1 then return nil end
	local list = Nav.dangers(job.goal, job.seek)
	if #list == 0 then return nil end
	local from, left = here, 34
	for i = job.index, #job.path do
		local way = (job.path[i].p - from) * FLAT
		local long = way.Magnitude
		local reach = math.min(long, left)
		for _, mob in ipairs(list) do
			local off = Vector3.new(mob.x - from.X, 0, mob.z - from.Z)
			local t = long > 0.1 and math.clamp(off:Dot(way.Unit), 0, reach) or 0
			local gap = (off - (long > 0.1 and way.Unit * t or way * 0)).Magnitude
			local now = Vector3.new(mob.x - here.X, 0, mob.z - here.Z).Magnitude
			if gap < mob.r - 1.5 and gap < now - 1 and math.abs(mob.y - from.Y) < 14 then return mob, list end
		end
		left = left - long
		if left <= 0 then break end
		from = job.path[i].p
	end
	return nil
end
-- Bends the current route around what stands on it and joins it again behind.
function Nav.detour(job, here, list)
	local path, join = job.path, #job.path
	for i = job.index, #path do
		local p, free = path[i].p, true
		if ((p - here) * FLAT).Magnitude < 20 then free = false end
		for _, mob in ipairs(list) do if free and (mob.x - p.X) ^ 2 + (mob.z - p.Z) ^ 2 < (mob.r + 4) ^ 2 then free = false end end
		if free then join = i break end
	end
	job.finding = true
	task.spawn(function()
		identity(2)
		local ok, points, reached = pcall(function()
			Nav.watch(job.goal, job.seek, here)
			return Nav.find(here, path[join].p, 3, Nav.params(), function() return Walk == job and S.alive end, nil, 600)
		end)
		if Walk ~= job then return end
		job.finding = false
		if not ok then if due("path-error", 60) then Log.err("detour", points) end return end
		if not reached or job.path ~= path then return end
		for i = join + 1, #path do points[#points + 1] = path[i] end
		if join == #path and job.arrive <= 3 then points[#points + 1] = path[join] end
		if #points > 0 then
			job.path, job.index, job.prev = points, 1, here
			if job.route then job.route = points end
		end
		Nav.detours = Nav.detours + 1
	end)
end
-- Sprinting is half again as fast (3791: 16 to 24). 1773 presses this same binding for touch players.
function Nav.sprintKey()
	local context = LP:FindFirstChild("Sprinting")
	local action = context and context:FindFirstChild("Sprint")
	return action and action:FindFirstChild("TouchJoinSprint")
end
function Nav.tapSprint(key, on)
	local ok, mode = pcall(function() return lib("Settings").readSprintMode(playerData().settings) end)
	task.spawn(function()
		local fired, why = pcall(function()
			if ok and mode == "Hold" then key:Fire(on) return end
			key:Fire(true)
			task.wait(0.1)
			key:Fire(false)
		end)
		if not fired and due("sprint-error", 600) then Log.warn("sprint: " .. tostring(why)) end
	end)
end
function Nav.sprint(on)
	if not on and not Nav.sprinting or on and (not CFG.sprint or os.clock() < (Nav.sprintAt or 0)) then return end
	local key = Nav.sprintKey()
	local Sprint = key and lib("Sprint")
	if not Sprint then return end
	Nav.sprintAt = os.clock() + 1.5
	local running = Sprint.isSprinting(LP)
	-- Only undo a sprint this module started. Noted first: the tap can take effect at once.
	if not on then Nav.sprinting = false elseif not running then Nav.sprinting = true end
	if running ~= on then Nav.tapSprint(key, on) end
end
-- True when the straight line from p to q can simply be walked.
function Nav.clear(p, q, params)
	local way = (q - p) * FLAT
	local count = math.max(1, math.ceil(way.Magnitude / 3))
	local at = p
	-- A straight line may not cut through more danger than its own two ends.
	local most = math.min(59, math.max(Nav.risk(p.X, p.Y, p.Z), Nav.risk(q.X, q.Y, q.Z)))
	for i = 1, count do
		local x, z = p.X + way.X * i / count, p.Z + way.Z * i / count
		local g, jump = Nav.step(at, x, z, params)
		if not g or jump or at.Y - g.Y > 6 then return false end
		local cx, cz = cellOf(x, z)
		if os.clock() < math.max(Nav.blocked[Nav.spot(cx, cz)] or 0, Nav.walls[Nav.layer(cx, cz, g.Y)] or 0) or (Nav.scars[Nav.layer(cx, cz, g.Y)] or 0) > 0 or Nav.risk(x, g.Y, z) > most then return false end
		at = g
	end
	return math.abs(at.Y - q.Y) < 4
end
-- Remembers what stopped the character. The cell it stands in is never the obstacle:
-- blocking that one changed nothing and the same way was chosen again.
function Nav.learn(here, goal)
	local now, ahead = os.clock(), (goal - here) * FLAT
	-- What was measured before was wrong here.
	Nav.steps, Nav.stepCount = {}, 0
	local way = ahead.Magnitude > 0.1 and ahead.Unit or Vector3.new(1, 0, 0)
	local ox, oz = cellOf(here.X, here.Z)
	local function block(x, z, hits, seconds)
		local cx, cz = cellOf(x, z)
		if cx == ox and cz == oz then return false end
		local key = Nav.spot(cx, cz)
		local held = now < (Nav.blocked[key] or 0)
		Nav.hits[key] = math.max(hits, held and Nav.hits[key] + (hits > 0 and 1 or 0) or 0)
		Nav.blocked[key] = math.max(held and Nav.blocked[key] or 0, now + (Nav.hits[key] > 1 and 600 or seconds))
		return true
	end
	for reach = CELL, CELL * 2, 1 do
		if block(here.X + way.X * reach, here.Z + way.Z * reach, 1, 120) then break end
	end
	Nav.scar(here + way * 2, here.Y - 3, 2)
	local last = Nav.stuck
	local again = last and now - last.at < 120 and ((last.pos - here) * FLAT).Magnitude < 4
	Nav.stuck = { pos = here, at = now, n = again and last.n + 1 or 1 }
	-- The spot it failed to get onto, even when that is the upper floor of the cell it stands in.
	if ahead.Magnitude < 7 then
		local cx, cz = cellOf(goal.X, goal.Z)
		if cx ~= ox or cz ~= oz or goal.Y - (here.Y - 3) > 2.2 then Nav.walls[Nav.layer(cx, cz, goal.Y)] = now + (again and 1200 or 180) end
	end
	if Nav.stuck.n > 1 then
		-- Same place again: shut the way ahead, then make its sides expensive too.
		for reach = CELL, CELL * 2, 2 do block(here.X + way.X * reach, here.Z + way.Z * reach, 2, 600) end
		for _, side in ipairs({ -1, 1 }) do
			for wide = CELL, CELL * math.min(3, Nav.stuck.n - 1), CELL do
				block(here.X + way.X * CELL - way.Z * side * wide, here.Z + way.Z * CELL + way.X * side * wide, Nav.stuck.n > 3 and 2 or 1, 300)
			end
		end
	end
	return Nav.stuck.n
end
-- What stands in front of the character, for the log.
function Nav.name(here, goal)
	local params = Nav.params()
	params.RespectCanCollide = false
	local ahead = (goal - here) * FLAT
	if ahead.Magnitude < 0.1 then return "nothing" end
	for _, y in ipairs({ -2, 0, 2 }) do
		local hit = workspace:Raycast(here + Vector3.new(0, y, 0), ahead.Unit * 5, params)
		local inst = hit and hit.Instance
		if inst then return string.format("%s.%s@%d", inst.Parent and inst.Parent.Name or "?", inst.Name, y) end
	end
	return "nothing seen"
end
-- Weighted A*. Returns points, reached. An unfinished search returns the way to its
-- closest point, if that is real progress.
function Nav.find(from, goal, reach, params, alive, wild, cap)
	cap = cap or 7000
	local start = Nav.ground(from, params, 1, 30) or from - Vector3.new(0, 3, 0)
	local function left(p) return ((goal - p) * FLAT).Magnitude + math.abs(goal.Y - p.Y) * 0.5 end
	local heap, nodes = {}, {}
	local function push(node)
		local i = #heap + 1
		heap[i] = node
		while i > 1 do
			local up = i // 2
			if heap[up].f <= node.f then break end
			heap[i], heap[up], i = heap[up], node, up
		end
	end
	local function pop()
		local top, last = heap[1], table.remove(heap)
		if #heap > 0 then
			local i, n = 1, #heap
			while true do
				local kid = i * 2
				if kid > n then break end
				if kid < n and heap[kid + 1].f < heap[kid].f then kid = kid + 1 end
				if heap[kid].f >= last.f then break end
				heap[i], i = heap[kid], kid
			end
			heap[i] = last
		end
		return top
	end
	-- Terrain does not change between two walks, and probing it is nearly all of a search.
	local function probe(node, cx, cz, way, fn)
		if not node.from then return fn(node.p, cx * CELL, cz * CELL, params) end
		local key, now = ((Nav.spot(node.cx, node.cz) * 8192 + math.floor(node.p.Y * 2 + 0.5) % 8192) * 20 + way) * 5 + (node.off or 0), os.clock()
		local known = Nav.steps[key]
		if known and now < known[1] then return known[2], known[3], known[4] end
		local g, jump = fn(node.p, cx * CELL, cz * CELL, params)
		local off
		-- Doors and gaps that fall between two cells: try a little to each side.
		if not g and fn == Nav.step and (cx == node.cx or cz == node.cz) then
			for i, side in ipairs({ -1.4, 1.4 }) do
				local along = cx == node.cx
				g, jump = fn(node.p, cx * CELL + (along and side or 0), cz * CELL + (along and 0 or side), params)
				if g then off = i + (along and 0 or 2) break end
			end
		end
		if Nav.stepCount > 80000 then Nav.steps, Nav.stepCount = {}, 0 end
		if not known then Nav.stepCount = Nav.stepCount + 1 end
		-- A miss may only mean the ground has not streamed in yet.
		Nav.steps[key] = { now + (g and 90 or 8), g, jump, off }
		return g, jump, off
	end
	local sx, sz = cellOf(start.X, start.Z)
	local first = { p = start, cx = sx, cz = sz, g = 0, h = left(start), f = left(start) }
	nodes[Nav.layer(sx, sz, start.Y)] = first
	push(first)
	local best, done, slice, tried = first, nil, os.clock(), 0
	while #heap > 0 and tried < cap do
		local node = pop()
		if not node.shut then
			node.shut, tried = true, tried + 1
			if node.h < best.h then best = node end
			if ((goal - node.p) * FLAT).Magnitude <= reach and math.abs(goal.Y - node.p.Y) < 8 then done = node break end
			for dx = -1, 1 do
				for dz = -1, 1 do
					if dx ~= 0 or dz ~= 0 then
						local cx, cz = node.cx + dx, node.cz + dz
						local spot, way = Nav.spot(cx, cz), (dx + 1) * 3 + dz + 1
						local jammed = os.clock() < (Nav.blocked[spot] or 0)
						-- Twice stuck on the way into a cell: treat it as a wall for a while.
						local g, jump, off
						if not jammed or Nav.hits[spot] < 2 then g, jump, off = probe(node, cx, cz, way, Nav.step) end
						if not g and wild then g, jump = probe(node, cx, cz, way + 10, Nav.scramble) end
						if g then
							local key = Nav.layer(cx, cz, g.Y)
							-- Known ground is cheaper, old trouble dearer. Neither ever closes a way.
							local cost = node.g + (g - node.p).Magnitude * (Nav.trail[key] and 0.75 or 1) + (jump and 6 or 0) + (node.p.Y - g.Y > 8 and 8 or 0)
								+ (jammed and 80 or 0) + (Nav.scars[key] or 0) * 15 + (node.tight or 0) + Nav.risk(g.X, g.Y, g.Z)
							local known = nodes[key]
							if os.clock() < (Nav.walls[key] or 0) then continue end
							if not known or cost < known.g - 0.01 and not known.shut then
								local h = left(g)
								local new = { p = g, cx = cx, cz = cz, g = cost, h = h, f = cost + h * 1.4, from = node, jump = jump, off = off }
								if known then known.shut = true end
								nodes[key] = new
								push(new)
							end
						else
							-- Something solid beside this cell: prefer open ground where there is any.
							node.tight = math.min(4, (node.tight or 0) + 1)
						end
					end
				end
			end
			-- Stay out of the frame budget.
			if os.clock() - slice > 0.006 then
				task.wait()
				if not alive() then return nil end
				slice = os.clock()
			end
		end
	end
	local last = done or best
	if not done and first.h - best.h < 8 then return nil, false, tried end
	local chain = {}
	while last do table.insert(chain, 1, last) last = last.from end
	-- Pull the staircase of cells straight wherever the line is walkable.
	local points, i = {}, 1
	while i < #chain do
		local j = i + 1
		if not chain[j].jump then
			local far = math.min(#chain, i + 12)
			for k = i + 1, far do if chain[k].jump then far = k - 1 break end end
			while far > j and not Nav.clear(chain[i].p, chain[far].p, params) do far = i + (far - i) // 2 end
			j = math.max(j, far)
		end
		points[#points + 1] = { p = chain[j].p, jump = chain[j].jump }
		i = j
		if os.clock() - slice > 0.006 then task.wait() if not alive() then return nil end slice = os.clock() end
	end
	return points, done ~= nil, tried
end

local function stopWalk()
	if Walk.goal then
		local hum, root = character()
		if hum then hum:MoveTo(root.Position) end
	end
	Walk = {}
end
local function plan(job, here)
	job.finding = true
	task.spawn(function()
		identity(2)
		local began = os.clock()
		local ok, points, reached, tried = pcall(function()
			local params = Nav.params()
			local ground = Nav.ground(job.goal, params, 2, 60)
			job.floor = ground and ground.Y or job.goal.Y - 3
			local to, alive = Vector3.new(job.goal.X, job.floor, job.goal.Z), function() return Walk == job and S.alive end
			local map = Story.map()
			if Nav.map ~= map then Nav.save(); Nav.open(map) end
			local hum = character()
			local power = hum and (hum.UseJumpPower and hum.JumpPower and hum.JumpPower ^ 2 / (2 * workspace.Gravity) or hum.JumpHeight)
			if type(power) == "number" and power > 1 then Nav.reach = math.clamp(power * 0.8, 2.5, 6.5) end
			Nav.watch(job.goal, job.seek, here)
			-- A stumble on a long way: back onto the rest of it, instead of working it all out again (9 s each, live 18:25).
			local way = Nav.ways[Nav.spot(cellOf(to.X, to.Z))]
			if not job.route and way and os.clock() - way.at < 1200 then
				-- Known from an earlier walk there: join it where it passes closest.
				local best = 60
				for i, point in ipairs(way.points) do
					local d = (point.p - here).Magnitude
					if d < best then best, job.route, job.index = d, way.points, i - 2 end
				end
			end
			for _, skip in ipairs(job.route and { 2, 5 } or {}) do
				local join = (job.index or 1) + skip
				if job.path or join >= #job.route then break end
				local x, y, z = Nav.find(here, job.route[join].p, 3, params, alive, nil, 1500)
				if not alive() then return nil end
				if y then
					for i = join + 1, #job.route do x[#x + 1] = job.route[i] end
					return x, true, z
				end
			end
			job.route = nil
			local a, b, c = Nav.find(here, to, math.max(job.arrive, 3), params, alive)
			-- Everything around was searched and there is no way: a hollow or a ledge.
			if not b and (c or 7000) < 7000 and alive() then
				local x, y, z = Nav.find(here, to, math.max(job.arrive, 3), params, alive, true)
				if x and (y or not a or (x[#x].p - to).Magnitude < (a[#a].p - to).Magnitude - 8) then a, b, c = x, y, z; job.wild = true end
			end
			-- The quick search gave up, not the ground. In the tall cave of Route 3 the way down to a quest giver took
			-- 35779 spots (18 s, live 18:20); 7000 led into dead ends and to "no way there" three times.
			local far, now = Nav.spot(cellOf(to.X, to.Z)), os.clock()
			-- Nothing to look for when the goal itself lies where a lost fight starts.
			local lost = Nav.risk(to.X, to.Y, to.Z) >= 400
			if not b and (c or 0) >= 7000 and not job.seek and not lost and alive() and now > (Nav.far[far] or 0) then
				setStatus("Working out a long way")
				-- Jumping off ledges first: shorter where the drops are real, and it may avoid a trainer who would win.
				local x, y, z = Nav.find(here, to, math.max(job.arrive, 3), params, alive, true, 40000)
				if y and not Nav.perilous(here, x, job.goal) then job.wild = true
				elseif alive() then x, y, z = Nav.find(here, to, math.max(job.arrive, 3), params, alive, nil, 60000) end
				if not alive() then return nil end
				Log.info(string.format("long search: %s searched=%s in %.1f s", y and (job.wild and "found a way down" or "found the way") or "no way", tostring(z), os.clock() - now))
				-- A way that only leads past a fight the team would lose is not worth asking for again soon either.
				if y then a, b, c = x, y, z; job.since, job.route = job.since + os.clock() - now, x; Nav.ways[far] = { points = table.clone(x), at = os.clock() } end
				if not y or Nav.perilous(here, x, job.goal) then Nav.far[far] = os.clock() + 900 end
			end
			job.shut = not b and (c or 7000) < 7000
			return a, b, c
		end)
		if Walk ~= job then return end
		if not ok then
			if due("path-error", 60) then Log.err("path", points) end
			points = nil
		end
		if points and (reached or #points > 0) then
			if reached then
				job.misses = 0
				if ((job.goal - here) * FLAT).Magnitude > 60 then Nav.trap = nil end
				if job.arrive <= 3 or #points == 0 then points[#points + 1] = { p = Vector3.new(job.goal.X, job.floor, job.goal.Z) } end
			end
			if not reached then
				-- Partial routes must keep getting closer, or this goal is not reachable.
				local gap = (job.goal - points[#points].p).Magnitude
				if gap > (job.gap or math.huge) - 6 then job.misses = job.misses + 1 else job.gap = gap end
			end
			job.path, job.index, job.prev = points, 1, here
			if job.route then job.route = points end
			job.peril = Nav.perilous(here, points, job.goal) or nil
		else job.misses = job.misses + 1 end
		if due("path-log", 15) then
			Log.info(string.format((job.wild and "scramble " or "") .. "path %s points=%d searched=%s ms=%d away=%d up=%d", reached and "full" or points and "partial" or "none", points and #points or 0,
				tostring(tried), (os.clock() - began) * 1000, ((job.goal - here) * FLAT).Magnitude, (job.floor or job.goal.Y) - here.Y + 3))
		end
		job.planAt, job.movedAt, job.finding = os.clock() + (points and 0 or 1.5), os.clock(), false
	end)
end
-- Somewhere to step aside to when something is in the way: the free direction closest to where it wants
-- to go, staying on the same side so it works its way along a wall instead of rocking back and forth.
function Nav.dodge(job, here, aim)
	local params = Nav.params()
	local feet, way = Nav.ground(here, params, 0, 8) or here - Vector3.new(0, 3, 0), (aim - here) * FLAT
	if way.Magnitude < 0.1 then return nil end
	way = way.Unit
	job.tried, job.side = job.tried or {}, job.side or 1
	for _, turn in ipairs({ 40, 75, 110, 150 }) do
		for _, side in ipairs({ job.side, -job.side }) do
			-- Straight past it did not work: go properly sideways, then back.
			if not job.tried[turn * side] and turn > (job.held or 0) * 40 then
				local c, z = math.cos(math.rad(turn * side)), math.sin(math.rad(turn * side))
				local to = feet + Vector3.new(way.X * c - way.Z * z, 0, way.X * z + way.Z * c) * 5
				local g, jump = Nav.step(feet, to.X, to.Z, params)
				if g and feet.Y - g.Y < 6 and Nav.risk(g.X, g.Y, g.Z) < 45 then
					job.tried[turn * side], job.side = true, side
					return { p = g, jump = jump, from = here }
				end
			end
		end
	end
	return nil
end
-- Drops the route and asks for a new one from here, without calling it a jam.
function Nav.again(job, here)
	job.path, job.aside, job.planAt, job.movedAt, job.below = nil, nil, os.clock(), os.clock(), nil
	if not job.freedAt or ((job.freedAt - here) * FLAT).Magnitude > 12 then job.freedAt, job.frees, job.tried = here, 0, {} end
	job.frees = job.frees + 1
end
-- Runs every frame step while something wants to walk: follows the points, frees jams.
local function followTick()
	local hum, root = character()
	local now = os.clock()
	if not hum or not Walk.goal or now - Walk.seen > 0.6 then return end
	local here = root.Position
	-- Nothing to follow yet, or the game holds the character: that is not a jam.
	if not Walk.path or root.Anchored or hum.WalkSpeed < 1 then Walk.at, Walk.movedAt, Walk.bestAt = here, now, now return end
	local aside = Walk.aside
	if aside then
		local gone = ((here - aside.from) * FLAT).Magnitude
		if ((aside.p - here) * FLAT).Magnitude < 1.3 or now > aside.till or gone < 0.7 and now > aside.till - 0.5 then
			Walk.aside, Walk.movedAt, Walk.at, Walk.bestAt = nil, now, here, now
			if gone < 0.7 then Walk.held = (Walk.held or 0) + 1
			else
				Walk.held = 0
				local goalStep = Walk.path[Walk.index]
				local params = Nav.params()
				local feet = Nav.ground(here, params, 0, 8)
				if (Walk.frees or 0) < 4 and not (feet and goalStep and Nav.clear(feet, goalStep.p, params)) then Nav.again(Walk, here) return end
			end
		else
			if aside.jump then hum.Jump = true end
			hum:MoveTo(aside.p + Vector3.new(0, 3, 0))
			return
		end
	end
	Nav.tread(here)
	local step = Walk.path[Walk.index]
	while step do
		local gap = (step.p - here) * FLAT
		local lane = (step.p - Walk.prev) * FLAT
		local last = Walk.index == #Walk.path
		local passed = lane.Magnitude > 0.1 and gap:Dot(lane.Unit) < 0 and gap.Magnitude < 5
		if gap.Magnitude > (last and 1.2 or 1.6) and not (passed and not last) or math.abs(step.p.Y + 3 - here.Y) > 7 then break end
		Walk.prev, Walk.index = step.p, Walk.index + 1
		step = Walk.path[Walk.index]
	end
	if not step then Walk.path = nil return end
	if ((here - Walk.at) * FLAT).Magnitude > 1.5 then Walk.at, Walk.movedAt, Walk.held = here, now, 0 end
	-- Rocking back and forth counts as moving, so also ask whether it gets any closer.
	local gap = ((step.p - here) * FLAT).Magnitude
	if Walk.aim ~= step then Walk.aim, Walk.best, Walk.bestAt = step, gap, now
	elseif gap < Walk.best - 1 then Walk.best, Walk.bestAt = gap, now end
	-- Fell off, or stands under the route: walking on only pushes into the cliff.
	local lane = (step.p - Walk.prev) * FLAT
	local along = lane.Magnitude > 0.1 and lane.Unit * math.clamp(((here - Walk.prev) * FLAT):Dot(lane.Unit), 0, lane.Magnitude) or Vector3.new()
	local off = ((here - Walk.prev) * FLAT - along).Magnitude
	if not step.jump and gap < 4 and step.p.Y + 3 - here.Y > 4.5 or off > 8 then
		Walk.below = Walk.below or now
		if now - Walk.below > 0.7 and (Walk.frees or 0) < 4 then Nav.scar(step.p, step.p.Y, 1); Nav.again(Walk, here) return end
	else Walk.below = nil end
	if now - Walk.movedAt > 0.8 and (Walk.held or 0) < 3 and (Walk.frees or 0) < 4 then
		local to = Nav.dodge(Walk, here, step.p)
		if to then
			Nav.scar(here + (gap > 0.1 and ((step.p - here) * FLAT).Unit or Vector3.new()) * 2, here.Y - 3, 1)
			to.till, Walk.aside = now + 1, to
			Nav.dodges = Nav.dodges + 1
			return
		end
		Walk.held = 3
	end
	if now - Walk.movedAt > 0.35 and now > (Walk.hopAt or 0) then
		Walk.hopAt = now + 0.7
		hum.Jump = true
	end
	if now - Walk.movedAt > ((Walk.held or 0) > 0 and 1.2 or 2.2) or now - Walk.bestAt > 5 then
		-- Remember the spot so the next route goes around it.
		local times, _, thing = Nav.learn(here, step.p), pcall(Nav.name, here, step.p)
		Walk.jams, Walk.path, Walk.movedAt, Walk.planAt = Walk.jams + 1, nil, now, now
		-- Nothing it tried here moved it at all: do not try the same again before it has moved.
		Walk.frees, Walk.tried, Walk.below = 0, {}, nil
		-- A remembered way that keeps jamming at one place is not worth going back to.
		if times > 2 then Walk.route, Nav.ways = nil, {} end
		-- Counted per place, not per goal: a new goal every few seconds used to reset this for ever.
		-- Later than giving up on one goal, which is the cheaper way out.
		if times >= 8 then
			local trap = Nav.trap
			if not trap or ((trap.at - here) * FLAT).Magnitude > 120 then trap = { at = here, n = 0, stage = 0 }; Nav.trap = trap end
			trap.n = 4
		end
		Log.info(string.format("walk jammed %d at %d,%d,%d heading %d,%d,%d jump=%s same=%d by=%s", Walk.jams, here.X, here.Y, here.Z, step.p.X, step.p.Y, step.p.Z, tostring(step.jump == true), times, tostring(thing)))
		return
	end
	if not Walk.finding and now > (Walk.lookAt or 0) then
		Walk.lookAt = now + 0.2
		-- The odds change with every level, and a trainer can appear on the way. Stop at once and look for
		-- another route; plan() drops the goal when there is none.
		local seen, foe = pcall(Nav.perilous, here, Walk.path, Walk.goal, Walk.index)
		if seen and foe then
			Log.info("route passes " .. foe .. ", who would win: looking for another way")
			hum:MoveTo(here)
			Walk.path, Walk.aside, Walk.planAt, Walk.movedAt = nil, nil, now, now
			return
		end
		local ok, mob, list = pcall(Nav.threat, Walk, here)
		if not ok then if due("avoid-error", 60) then Log.err("avoiding", mob) end
		elseif mob and (Walk.bends or 0) < 25 then
			Walk.lookAt, Walk.bends = now + 0.8, (Walk.bends or 0) + 1
			Nav.detour(Walk, here, list)
		end
	end
	Nav.sprint(true)
	if Nav.dirty and due("paths-save-tick", 60) then Nav.save() end
	if step.jump and ((step.p - here) * FLAT).Magnitude < 5 then hum.Jump = true end
	hum:MoveTo(step.p + Vector3.new(0, 3, 0))
end
-- Asks for a walk to `goal`. Returns true on arrival, false when it cannot be reached.
-- Wild Eleons are avoided on the way, except within `seek` studs of the goal.
local function walkTo(goal, arrive, seek)
	local hum, root = character()
	if not hum then return nil end
	arrive = arrive or 3
	local now, here = os.clock(), root.Position
	-- Hours of logs show the same dead end searched again and again, thousands of spots each time.
	local lost = Nav.lost
	if lost and now < lost.till and (lost.goal - goal).Magnitude < 3 and (lost.from - here).Magnitude < 30 and arrive <= lost.arrive and lost.cut == Story.canCut() then stopWalk() return false end
	if not Walk.goal or (Walk.goal - goal).Magnitude > 6 then
		Walk = { goal = goal, arrive = arrive, since = now, at = here, movedAt = now, jams = 0, misses = 0 }
	end
	-- A goal that moved a little counts from the next plan on.
	if not Walk.path and not Walk.finding and Walk.goal ~= goal then Walk.goal, Walk.floor = goal, nil end
	-- Live 22:36 to 22:40: the way to his post was good at 20 studs, the talk needs 6, and the old 20 made every new plan "arrived".
	if arrive < Walk.arrive then Walk.arrive = arrive end
	Walk.seen, Walk.seek = now, seek
	local flat = ((goal - here) * FLAT).Magnitude
	local floor = Walk.floor or Nav.ground(goal, Nav.params(), 2, 60)
	if type(floor) ~= "number" then floor = floor and floor.Y or goal.Y - 3 end
	if flat > (seek or 0) then Story.passing = now end
	if flat <= arrive and (math.abs(floor + 3 - here.Y) < 9 or Walk.misses > 0) then return true end
	if Walk.peril then
		Log.warn(string.format("gave up walking: %s would win and is in the way, left=%d", tostring(Walk.peril), flat))
		if S.autoStory and Story.main and Story.train and Story.mayFight(Walk.peril) then
			Story.train(Story.topLevel() + 2, Walk.peril .. " stands in the way", Walk.peril)
			-- He is the one to build the team against now, before any other trainer on the route.
			if Story.beatenBy ~= Walk.peril then Story.beatenBy, dueAt.scout = Walk.peril, nil end
		end
		stopWalk()
		return false
	end
	if Walk.jams >= 12 or Walk.misses >= 3 or now - Walk.since > 300 then
		Log.warn(string.format("gave up walking: jams=%d misses=%d seconds=%d left=%d up=%d", Walk.jams, Walk.misses, now - Walk.since, flat, floor + 3 - here.Y))
		if Walk.shut then
			Nav.shutAt = now
			local trap = Nav.trap
			if not trap or ((trap.at - here) * FLAT).Magnitude > 120 then trap = { at = here, n = 0, stage = 0 }; Nav.trap = trap end
			trap.n = trap.n + 1
		end
		if Walk.misses >= 3 then Nav.lost = { goal = goal, from = here, arrive = arrive, till = now + 300, cut = Story.canCut() } end
		stopWalk()
		return false
	end
	if not Walk.path and not Walk.finding and now >= (Walk.planAt or 0) then plan(Walk, here) end
	return nil
end

-- ---------------------------------------------------------------- changing servers
-- A place change ends this module. While Full autoplay is on it leaves a one-shot note, and
-- the Hub's own teleport loader (r3st_runtime Runtime.handoff) reopens the Hub on arrival.
-- The user approved this exception to "server-facing toggles start OFF" on 2026-12-23.
-- Only that loader, the same account and a note under 5 minutes old may use it.
local Trip = { file = "configs/eleons_resume.json", hops = {}, full = function() return false end }
function Trip.void() pcall(function() if isfile(Trip.file) then writefile(Trip.file, "{}") end end) end
function Trip.arm()
	if Trip.armed then return true end
	if Trip.failed then return false end
	local ok, why = pcall(function()
		local source
		for _, path in ipairs({ "../scripts/r3st_runtime.lua", "r3st_runtime.lua", "scripts/r3st_runtime.lua" }) do
			local found, body = pcall(readfile, path)
			if found and type(body) == "string" then source = body break end
		end
		local Runtime = assert(loadstring(assert(source, "r3st_runtime.lua missing"), "=r3st_runtime.lua"))()
		Trip.handoff = Trip.handoff or Runtime.handoff({ globals = G, queue = Runtime.queueApi(G), write = writefile, jobId = game.JobId,
			owner = {}, token = function() return HttpService:GenerateGUID(false) end })
		assert(Trip.handoff.arm())
	end)
	Trip.armed, Trip.failed = ok, not ok
	if ok then Log.info("server changes: autoplay will resume after one") else Log.warn("server changes unavailable: " .. tostring(why)) end
	return ok
end
function Trip.disarm()
	Trip.void()
	if not Trip.armed then return end
	Trip.armed = false
	pcall(function()
		-- Give the queued loader back to a Hub that armed it itself, else void it.
		Trip.handoff.release()
		local record = G.__R3ST_HANDOFF_QUEUE
		if type(record) == "table" and record.owner == nil then writefile("r3st_handoff.txt", "") end
	end)
end
function Trip.save()
	if not Trip.armed or not CFG.changeServers or not (S.autoHunt or Trip.full()) then return end
	local on = {}
	for key, value in S do if value == true and string.sub(key, 1, 4) == "auto" then on[#on + 1] = key end end
	pcall(function()
		writefile(Trip.file, HttpService:JSONEncode({ on = on, job = game.JobId, user = tostring(LP.UserId), expires = os.time() + 300,
			goal = Trip.goal, hops = Trip.hops, trainTo = Story.trainTo, trainLeft = math.max(0, (Story.trainUntil or 0) - os.clock()),
			bad = Story.setAside(), teamKey = not Story.bossSet and S.teamKey or nil, teamLeft = math.max(0, (S.teamAt or 0) - os.clock()), pace = Story.pace }))
	end)
end
-- Reads the note once. Returns the toggles to turn back on, or nil.
function Trip.take()
	local ok, note = pcall(function() return HttpService:JSONDecode(readfile(Trip.file)) end)
	Trip.void()
	if not ok or type(note) ~= "table" or type(note.on) ~= "table" then return nil end
	if not G.__R3ST_HANDOFF_RUN or note.job == game.JobId or note.user ~= tostring(LP.UserId) or (tonumber(note.expires) or 0) < os.time() then return nil end
	for _, hop in ipairs(type(note.hops) == "table" and note.hops or {}) do
		if os.time() - (tonumber(hop.at) or 0) < 3600 then Trip.hops[#Trip.hops + 1] = hop end
	end
	Trip.hops[#Trip.hops + 1] = { at = os.time(), goal = tostring(note.goal) }
	Story.trainTo, Story.trainUntil = tonumber(note.trainTo) or 0, os.clock() + (tonumber(note.trainLeft) or 0)
	-- What was set aside stays set aside; losing this made it bounce Forest <-> Lobby (live 2026-12-23 02:02).
	for key, left in type(note.bad) == "table" and note.bad or {} do
		if type(key) == "string" and tonumber(left) then Story.bad[key] = os.clock() + math.min(tonumber(left), 7200) end
	end
	if type(note.teamKey) == "string" then S.teamKey, S.teamAt = note.teamKey, os.clock() + math.min(tonumber(note.teamLeft) or 0, 600) end
	if type(note.pace) == "table" then Story.pace = { mark = tostring(note.pace.mark), spent = tonumber(note.pace.spent) or 0 } end
	return note.on
end
-- A goal that failed to move on after two crossings must not bounce between servers all night.
function Trip.can(goal)
	if not Trip.armed or not CFG.changeServers or not (S.autoHunt or Trip.full()) then return false end
	local same, all, last = 0, 0, 0
	for _, hop in ipairs(Trip.hops) do
		last = math.max(last, tonumber(hop.at) or 0)
		if os.time() - hop.at < 3600 then all = all + 1; if hop.goal == goal then same = same + 1 end end
	end
	-- Going back to a route with wild Eleons is what ends a dead end, so it may repeat more.
	local home = string.sub(goal, 1, 5) == "home:"
	-- Every lost fight costs two changes (to the Lobby and back). Live 2026-12-24 06:09 the tenth one left a friend in the Lobby,
	-- where nothing can be done, for the rest of the hour. Leaving a dead end is always allowed, three minutes apart.
	return same < (home and 5 or 2) and all < 10 or home and os.time() - last >= 180
end
function Trip.aim(goal) Trip.goal = goal; Trip.save() end
-- A dropped connection ends the night unless something joins again. Only plain network, idle
-- and shutdown codes: after a kick by the game or Roblox the client stays where it is.
local DROPPED = { DisconnectConnectionLost = true, DisconnectIdle = true, DisconnectTimeout = true, DisconnectRaknetErrors = true,
	DisconnectReceivePacketError = true, DisconnectReceivePacketStreamError = true, DisconnectSendPacketError = true, DisconnectDevMaintenance = true, ServerShutdown = true }
function Trip.rejoin()
	local ok, code = pcall(function() return game:GetService("GuiService"):GetErrorCode().Name end)
	if not ok or not DROPPED[code] then Trip.lostAt = nil return end
	Trip.lostAt = Trip.lostAt or os.clock()
	Trip.tries = Trip.tries or 0
	if os.clock() - Trip.lostAt < 10 + 45 * Trip.tries or Trip.tries >= 8 or not Trip.can("home:rejoin") then return end
	Trip.tries = Trip.tries + 1
	Trip.aim("home:rejoin")
	Log.warn(string.format("connection lost (%s): joining again, try %d", code, Trip.tries))
	-- The start place always accepts a join; autoplay travels on from there.
	local sent, why = pcall(function() game:GetService("TeleportService"):Teleport(EXPECTED_PLACE, LP) end)
	if not sent then Log.warn("join failed: " .. tostring(why)) end
end
-- PlayerGui carries the game's own loading state (1715 RECOVERY_STATE_ATTRIBUTE).
function Trip.waitForGame(again)
	local deadline = os.clock() + 240
	while S.alive and os.clock() < deadline do
		local gui = LP:FindFirstChildOfClass("PlayerGui")
		local state = gui and gui:GetAttribute("ClientLoadingRecoveryState")
		-- On a plain reload the game is long past its loading screen.
		if state == "Ready" or again and state == nil and LP.Character then return end
		if state == "AwaitingInput" then
			local start = gui:FindFirstChild("StartButton", true)
			if start and start:IsA("GuiButton") then press(start) end
		end
		task.wait(1)
	end
end

-- ---------------------------------------------------------------- grass
local function positionOf(inst)
	if inst:IsA("BasePart") then return inst.Position end
	if inst:IsA("Model") then return inst:GetPivot().Position end
	local part = inst:FindFirstAncestorWhichIsA("BasePart")
	return part and part.Position or nil
end
local function patchInfo(model)
	local id, Grass = model:GetAttribute("GrassSpawnId"), lib("Grass")
	if type(id) ~= "string" or id == "" or not Grass then return nil end
	local ok, props = pcall(Grass.findEncounterProps, id)
	return ok and props or nil, id
end
local function leadLevel()
	local top = 1
	for _, record in party() do top = math.max(top, record.Level or 1) end
	return top
end
-- Wanted finds per battle in a patch: how often each wanted species shows up there.
function Story.yield(info, seek)
	local night, sum = Lighting.ClockTime < 6 or Lighting.ClockTime >= 18, 0
	for _, row in ipairs(night and info.EleonChancesNight or info.EleonChances or {}) do
		sum = sum + (seek[row.Name] or 0) * (tonumber(row.Chance) or 0) / 100
	end
	return sum
end
-- Grass that could not be reached, by its sheet id: the models stream in and out, and the task has to know it too.
-- Learning Cut opens it again.
Story.shutGrass = {}
-- The cave of Route 1 opens when its vines are cut, and the game keeps a tag for that (3943 CutVineTag, 2505). Knowing Cut is not enough.
function Story.caveOpen()
	local ok, has = pcall(function() return lib("Tags").GetTag(playerData(), "CutVine_Route1_Cave") or lib("Tags").GetEphemeralTag(playerData(), "CutVine_Route1_Cave") end)
	return ok and has == true
end
function Story.grassShut(id)
	-- Outside it Route 1 ends at Lv 12. The Lv 26-28 grass is in there: a friend's log, 23:21:55 and 23:22:46, no way at 172,59,-215.
	local row = id and (lib("Sheets").GrassSpawns or {})[id]
	if row and (tonumber(row.MinLevel) or 0) >= 20 and type(row.RouteName) == "table" and table.find(row.RouteName, "G1_1_Forest_1") and not Story.caveOpen() then return true end
	local shut = id and Story.shutGrass[id]
	return shut ~= nil and os.clock() < shut.till and shut.cut == Story.canCut()
end
-- The maps lie on top of each other: from the start of Route 1 the Graveyard's grass, 120 studs below, was the best one
-- around, and nothing leads there (a friend's log, 23:01:39 to 23:04:27). Unknown rows count as here.
function Story.grassHere(id)
	local here, row = Story.map(), id and (lib("Sheets").GrassSpawns or {})[id]
	local routes = row and row.RouteName
	return type(routes) ~= "table" or #routes == 0 or not Story.route(here) or table.find(routes, here) ~= nil
end
-- The closest grass is another map's: the character stands there, whatever the map id says.
function Story.elsewhere(pos)
	local near, id = 600, nil
	for _, model in ipairs(CollectionService:GetTagged("WildEncounter")) do
		local at = model:IsDescendantOf(workspace) and positionOf(model)
		local d = at and (at - pos).Magnitude
		if d and d < near then near, id = d, model:GetAttribute("GrassSpawnId") end
	end
	return id ~= nil and not Story.grassHere(id)
end
-- Which grass a search for a species uses and how often it shows up there. Names the best grass of the route when it is not loaded.
function Story.logGrass(patch, seek, root, loaded)
	local info, id = patchInfo(patch)
	local mark = tostring(id) .. tostring(next(seek))
	if not info or mark == Story.grassMark then return end
	Story.grassMark = mark
	local best, most, night = nil, 0, Lighting.ClockTime < 6 or Lighting.ClockTime >= 18
	for name, row in lib("Sheets").GrassSpawns or {} do
		local chances, sum = night and row.EleonChancesNight and next(row.EleonChancesNight) and row.EleonChancesNight or row.EleonChances or {}, 0
		if type(row.RouteName) == "table" and table.find(row.RouteName, Story.map()) then
			for species, weight in seek do sum = sum + weight * (tonumber(chances[species]) or 0) end
		end
		if sum > most then best, most = name, sum end
	end
	Log.info(string.format("searching %s in %s (Lv %d-%d): %.1f%% a fight, %d studs away%s", tostring(next(seek)), tostring(id), info.MinLevel, info.MaxLevel, Story.yield(info, seek) * 100,
		(positionOf(patch) - root.Position).Magnitude, best and not loaded[best] and string.format("; %s has %.1f%% but is not loaded", best, most) or ""))
end
local function findPatch(root)
	local best, bestScore, level = nil, -math.huge, leadLevel()
	-- A run counts only on its own route. Live 22:27 a quest drew it to Lv 29-31 grass of the next map, 16 failed walks in 92 s.
	local run, album = Story.running() or Story.wantRun, Story.need and Story.need.album and Story.need or nil
	local own = (run or album) and Story.route(Story.map())
	level = album and not run and album.level or level
	local top = own and own.MinMaxLevel and own.MinMaxLevel[2]
	local seek = (not run or S.autoHunt and album) and (not album and Story.recruit and Story.recruitHere() and { [Story.recruit.species] = 1 } or Story.need and next(Story.need.seek) and Story.need.seek)
	-- Looking for a species: only its chance counts, then the way. Lv 24-26 grass without a single Morfur beat the grass it lives in
	-- for whole sessions, because higher levels scored more than its 3 to 18 % (a friend's log, 2026-12-28).
	local hunted, loaded = album and seek, {}
	for _, model in ipairs(CollectionService:GetTagged("WildEncounter")) do
		local pos = model:IsDescendantOf(workspace) and positionOf(model)
		if pos and hunted then loaded[model:GetAttribute("GrassSpawnId") or ""] = true end
		if pos and not (S.badPatch and S.badPatch[model] and os.clock() < S.badPatch[model]) then
			local distance = (pos - root.Position).Magnitude
			local id = model:GetAttribute("GrassSpawnId")
			if distance < (hunted and 3000 or (seek or album) and 1500 or 600) and Story.grassHere(id) and not Story.grassShut(id) then
				local score = -distance / 60
				local info = (CFG.bestPatch or seek or top) and patchInfo(model)
				if info and top and info.MinLevel > top + 4 then continue end
				local yield = info and seek and Story.yield(info, seek) or 0
				if info and seek then score = score + math.min(2, yield) * 30 end
				-- Higher wild levels give more XP; far above the team they cost more than they give.
				if info then
					local mid = (info.MinLevel + info.MaxLevel) / 2
					score = score + (mid <= level + 3 and mid * 0.6 or level * 0.6 - (mid - level) * 1.5)
				end
				if hunted and yield > 0 then score = 1000 + yield * 5000 - distance / 60 end
				if score > bestScore then best, bestScore = model, score end
			end
		end
	end
	if hunted and best then Story.logGrass(best, seek, root, loaded) end
	return best
end
-- 1527 starts a battle only while the character MOVES inside a shaking tuft
-- (MoveDirection > 0, checked every 0.1 s). Standing on it does nothing: that cost the
-- whole night of 2026-12-22 (11 battles in 6 hours). So keep crossing it.
local Sweep = { bad = {} }
function Sweep.key(pos) return math.floor(pos.X + 0.5) .. "," .. math.floor(pos.Z + 0.5) end
function Sweep.at(root, spot)
	local way = (spot - root.Position) * FLAT
	if way.Magnitude > 6 or math.abs(spot.Y - root.Position.Y) > 9 then Sweep.spot = nil return false end
	local now = os.clock()
	if not Sweep.spot or (Sweep.spot - spot).Magnitude > 1 then
		Sweep.spot, Sweep.since, Sweep.from, Sweep.movedAt = spot, now, root.Position, now
		Sweep.dir = way.Magnitude > 0.3 and way.Unit or Vector3.new(1, 0, 0)
	end
	Sweep.seen = now
	Walk = {}
	if now - Sweep.since > 7 then
		Sweep.bad[Sweep.key(spot)] = now + 25
		Sweep.spot = nil
		Sweep.missed = (Sweep.missed or 0) + 1
		Log.info("shaking grass gave no battle (" .. Sweep.missed .. ")")
		return false
	end
	return true
end
-- Runs after the game's control script, which resets the move direction every frame.
function Sweep.step()
	if not Sweep.spot then return end
	local hum, root = character()
	local now = os.clock()
	if not hum or now - Sweep.seen > 0.5 then
		Sweep.spot = nil
		if hum then hum:Move(Vector3.new(0, 0, 0), false) end
		return
	end
	local way = (Sweep.spot - root.Position) * FLAT
	if way.Magnitude > 2 and way:Dot(Sweep.dir) < 0 then Sweep.dir = way.Unit end
	if ((root.Position - Sweep.from) * FLAT).Magnitude > 0.8 then Sweep.from, Sweep.movedAt = root.Position, now
	elseif now - Sweep.movedAt > 0.7 then
		-- Something is in the way: try across it.
		Sweep.dir, Sweep.movedAt = Vector3.new(-Sweep.dir.Z, 0, Sweep.dir.X), now
		hum.Jump = true
	end
	hum:Move(Sweep.dir, false)
end
local function patchGoal(patch, root)
	local spot, near = nil, math.huge
	for _, child in ipairs(patch:GetChildren()) do
		if child.Name == "Static" and child:IsA("BasePart") and child:FindFirstChild("SpradLeaves") then
			local d = (child.Position - root.Position).Magnitude
			if d < near and os.clock() > (Sweep.bad[Sweep.key(child.Position)] or 0) then spot, near = child.Position, d end
		end
	end
	if spot then return spot, true end
	local roam = S.roam
	if not roam or roam.patch ~= patch or os.clock() > roam.untilAt and (((roam.goal - root.Position) * FLAT).Magnitude < 40 or os.clock() > roam.untilAt + 120) then
		local parts = {}
		local box = patch:FindFirstChild("Hitbox", true) or patch
		for _, part in ipairs(box:GetDescendants()) do if part:IsA("BasePart") then parts[#parts + 1] = part end end
		if #parts == 0 then return positionOf(patch), false end
		roam = { patch = patch, goal = parts[math.random(#parts)].Position, untilAt = os.clock() + 7 }
		S.roam = roam
	end
	return roam.goal, false
end

-- A run ends at the gate: live 21:25:47 the way to a healer 633 studs off led out of the route and took 14 s of the run.
function Story.healReach() return (Story.inPuzzle() or Story.running()) and 250 or 1200 end
local badHealer, healerFails = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
-- Nearest healer that works now; without one, the route healer that is ready soonest.
local function healGoal(root)
	local best, bestDistance, prompt, source = nil, Story.healReach(), nil, nil
	local cooling
	local function usable(inst) return os.clock() > (badHealer[inst] or 0) end
	for _, p in ipairs(CollectionService:GetTagged("RouteHealerPrompt")) do
		if p:IsA("ProximityPrompt") and p.Enabled and usable(p) then
			local part = p.Parent and (p.Parent:IsA("Attachment") and p.Parent.WorldPosition or positionOf(p))
			local d = part and (part - root.Position).Magnitude
			if d and d < Story.healReach() then
				if p.ObjectText == "" then
					if d < bestDistance then best, bestDistance, prompt, source = part, d, p, p end
				else
					-- 1608 shows the remaining time as mm:ss, hh:mm:ss or dd:hh:mm:ss.
					local wait, unit = 0, { 1, 60, 3600, 86400 }
					local parts = string.split(p.ObjectText, ":")
					for i, text in ipairs(parts) do wait = wait + (tonumber(text) or math.huge) * (unit[#parts - i + 1] or math.huge) end
					if not cooling or wait < cooling.wait then cooling = { pos = part, wait = wait, prompt = p } end
				end
			end
		end
	end
	for _, pad in ipairs(CollectionService:GetTagged("HealingPad")) do
		local pos = pad:IsDescendantOf(workspace) and usable(pad) and positionOf(pad)
		local d = pos and (pos - root.Position).Magnitude
		if d and d < bestDistance then best, bestDistance, prompt, source = pos, d, nil, pad end
	end
	return best, prompt, source, bestDistance, cooling
end

function Story.healsAfter() return CFG.healAfter and Job.is("npc") end
-- On the hunt a town is two short trips away: 4 seconds from travel to healed (live 23:56:27), against 20 to 60 on foot.
function Story.townHeal()
	local here = Story.route(Story.map())
	if not (Story.hunting() or Job.on()) or Story.main or Story.running() or Story.inPuzzle() or here and here.IsTown or not due("town-heal", S.healFull and 6 or 30) then return false end
	for _, name in lib("Data").getRouteNames() do
		local row = Story.route(name)
		if row and row.IsTown and Story.travel(name, "heal in town") then return true end
	end
	return false
end
-- Every route's healer has its own cooldown, kept in the player's data (1608, PlayerStats
-- getRouteHealerReadyAtKey) in server time. Seconds left; 0 means ready.
function Story.healerWait(route)
	local ok, at = pcall(function() return playerData().attributes["RouteHealerReadyAt_" .. route] end)
	return ok and type(at) == "number" and math.max(0, at - workspace:GetServerTimeNow()) or 0
end
-- While this route's healer cools down, another open route on this server may have one ready.
function Story.otherHealer()
	if not due("other-healer", 45) then return false end
	local here, tried = Story.map(), {}
	for _, prompt in ipairs(CollectionService:GetTagged("RouteHealerPrompt")) do
		local route = prompt:GetAttribute("RouteHealerRoute")
		if type(route) == "string" and route ~= here and not tried[route] and Story.healerWait(route) <= 0 and os.clock() > (Story.bad["healer:" .. route] or 0) then
			tried[route] = true
			if Story.travel(route, "its healer is ready") then
				-- If it does not heal there after all, do not come back for it at once.
				Story.bad["healer:" .. route] = os.clock() + 300
				return true
			end
		end
	end
	return false
end

local function fainted(record) return record.Fainted == true or (record.Health or 0) <= 0 end
local function healthOf(record) return fainted(record) and 0 or record.Health / maxHealth(record) * 100 end
-- Health of the worst party member, and of the one in front.
function Story.worst()
	local worst, lead = 100, 100
	for slot, record in party() do
		local health = healthOf(record)
		worst = math.min(worst, health)
		if slot == 1 then lead = health end
	end
	return worst, lead
end
local function bag()
	local out, data = {}, playerData()
	local ok, err = pcall(function()
		for _, row in data.bagInventory do
			if type(row) == "table" and type(row.itemId) == "string" then out[row.itemId] = (out[row.itemId] or 0) + (tonumber(row.quantity) or 0) end
		end
	end)
	if not ok and due("bag-error", 60) then Log.err("bag", err) end
	return out
end
local badItem = {}
-- The next item the party needs: revive, then heal, cure and restore moves.
function Story.nextItem()
	local inv, rows = inventory(), lib("ItemRows")
	if not inv or not rows then return nil end
	local owned = bag()
	local function pick(slot, id, need, value)
		local best, bestScore
		for name, count in owned do
			local row = rows[name]
			local amount = count > 0 and row and os.clock() > (badItem[name .. id] or 0) and value(row)
			if amount then
				-- Largest that is not mostly wasted, otherwise the smallest.
				local score = amount <= need * 1.35 and amount or -amount
				if not bestScore or score > bestScore then best, bestScore = name, score end
			end
		end
		return best and { item = best, id = id, slot = slot } or nil
	end
	for slot, record in party() do
		local ok, id = pcall(function() return inv:GetPartySlotEleonId(slot) end)
		if ok and type(id) == "string" then
			local max, found = maxHealth(record), nil
			if fainted(record) then
				found = pick(slot, id, max, function(row) return row.Revival and row.HealFlat end)
			else
				if healthOf(record) < math.max(CFG.healAt, 70) then
					found = pick(slot, id, max - record.Health, function(row) return not row.Revival and row.HealFlat end)
				end
				if not found then
					local listed, marks = pcall(function() return lib("Status").list(record) end)
					if listed and type(marks) == "table" and #marks > 0 then
						found = pick(slot, id, 1, function(row)
							for _, mark in ipairs(not row.Revival and row.Cures or {}) do if table.find(marks, mark) then return 1 end end
							return nil
						end)
					end
				end
				if not found then
					local left, full = 0, 0
					for _, skill in record.Skills or {} do
						local info = lib("Data").findSkill(skill.Name)
						left = left + (tonumber(skill.Uses) or 0)
						full = full + (tonumber(skill.MaxUses) or info and tonumber(info.uses) or 0)
					end
					if full > 0 and left <= full * 0.2 then found = pick(slot, id, full, function(row) return row.MoveUsesGain end) end
				end
			end
			if found then return found end
		end
	end
	return nil
end
-- One item at a time; true while there is more to use.
function Story.useItems()
	if not CFG.usePotions then return false end
	-- A potion costs as much as a plate (9 of them 21:41 to 21:49). Healers are free, so it is for a run that can still catch.
	if Story.hunting() and not Story.main and not (Story.running() and (Story.odds1 or 0) >= 0.2) then S.usingItems = false return false end
	if not due("potion", 1.2) then return S.usingItems == true end
	local use = Story.nextItem()
	S.usingItems = use ~= nil
	if not use then return false end
	-- A long way takes a while to work out, and a potion every 20 s threw it away each time (live 18:31:56 to 18:32:46).
	if not Walk.finding then stopWalk() end
	setStatus("Using " .. use.item)
	local done, why = request("BAG_USE_ITEM", use.item, use.id, false)
	Log.info(string.format("item %s slot=%d ok=%s %s", use.item, use.slot, tostring(done), tostring(why)))
	if not done then badItem[use.item .. use.id] = os.clock() + 120 end
	return true
end
-- Without a cure at hand, at least do not lead with the one about to faint.
function Story.healthyLead()
	local _, lead = Story.worst()
	if not CFG.autoTeam or lead > 35 or not due("healthy-lead", 10) then return end
	local best, bestLevel = nil, 0
	for slot, record in party() do
		if slot ~= 1 and healthOf(record) > 50 and record.Level > bestLevel and not Story.looks(record) then best, bestLevel = slot, record.Level end
	end
	if not best then return end
	local done, why = request("PC_SWAP_PARTY_SLOTS", 1, best)
	Log.info(string.format("hurt lead: slot %d -> 1 ok=%s %s", best, tostring(done), tostring(why)))
end

-- Returns true while it owns movement.
local function healTick(root)
	local health, able = partyHealth()
	local worst = Story.worst()
	if S.healing and worst >= 99 then S.healing = false; Log.info("party healed") end
	if Story.sink and worst >= 99 then Story.sink = nil end
	if Story.lostAt and worst >= 99 then
		local before, after = Story.lostAt, Story.credits()
		Story.lostAt = nil
		Log.info(string.format("after the loss: party healed, credits %d -> %d", before, after))
		if after < before then Story.lossCost = before - after end
	end
	if not S.healing then S.healFull = nil end
	-- The new health can arrive a moment after the battle, so a team that looks unhurt is looked at for 3 s.
	if S.healNow == true then S.healNow = os.clock() + 3 end
	local after = S.healNow and worst < 99 and Story.healsAfter()
	if S.healNow and (after or os.clock() > S.healNow) then S.healNow = nil end
	if after then S.healFull, dueAt["town-heal"] = true, nil end
	if not S.healing and (after or worst < CFG.healAt and os.clock() > (S.healHold or 0) or not able) then
		S.healing, S.healFrom = true, nil
		Log.info(string.format("healing: party=%d%% worst=%d%%", health, worst))
	end
	if not S.healing then return CFG.usePotions and due("item-check", 5) and Story.useItems() end
	local goal, prompt, source, distance, cooling = healGoal(root)
	if (not goal or distance > 120) and Story.townHeal() then S.townAt = os.clock() return true end
	-- On the way to town: no potion is spent and nobody walks off in the meantime.
	if S.healFull and not goal and os.clock() - (S.townAt or -10) < 6 then return true end
	-- A healer close by is free. Otherwise the bag comes first and a healer does the rest.
	if (not goal or distance > 150) and Story.useItems() then return true end
	-- A route healer rests for minutes after one use: keep it for a team that needs it.
	local _, lead = Story.worst()
	local boss = Story.closeAt and os.clock() - Story.closeAt < 120
	if goal and prompt and S.autoStory and able and not boss and not S.healFull and health >= 75 and lead >= 60 and worst > 0 then
		S.healing, S.healFrom, S.healHold = false, nil, os.clock() + 120
		Log.info(string.format("saving the route healer: party=%d%% lead=%d%%", health, lead))
		return false
	end
	-- Losing sends the party back to the start of the route fully healed (live 02:40:19 and 02:42:05)
	-- and the client shows no price for it, so a team that is nearly down fights on instead of
	-- walking far or waiting. Stops for good if a loss ever costs credits.
	if S.autoStory and able and not S.healFull and health < 35 and not Story.lossCost and (distance or 1200) > 300 and (goal or not cooling or cooling.wait > 60)
		and (goal or not Story.otherHealer()) and Story.patchHere(root) then
		stopWalk()
		S.healing, S.healFrom, S.healHold, Story.sink = false, nil, os.clock() + 180, os.clock() + 180
		Log.info(string.format("party at %d%%, healer %s: fighting on, a loss heals everyone", health, goal and math.floor(distance) .. " studs away" or "not ready"))
		return false
	end
	if not goal then
		if worst >= math.max(CFG.healAt, 70) then S.healing, S.healFrom, S.healHold = false, nil, os.clock() + 120; Log.info("party healed with items") return false end
		S.healFrom = S.healFrom or os.clock()
		local bad = health < 75 or not able
		if S.autoStory and bad and (Story.otherHealer() or Story.seekHealer()) then S.healFrom = nil return true end
		-- The worse the team, the longer the rest is worth; a team that cannot fight always waits.
		local limit = not able and math.huge or health < 35 and 600 or health < 60 and 240 or 0
		if cooling and cooling.wait <= limit then
			setStatus(string.format("Party at %d%%, healer ready in %s", health, cooling.prompt.ObjectText))
			if walkTo(cooling.pos, math.max(3, cooling.prompt.MaxActivationDistance - 3)) == false then badHealer[cooling.prompt] = os.clock() + 60 end
			return true
		end
		stopWalk()
		-- With someone still able to fight, do not lose the night to a cooldown.
		if able and (health >= CFG.healAt or S.autoStory and (cooling or Story.inPuzzle() or Story.running() or os.clock() - S.healFrom > 180)) then
			Story.healthyLead()
			S.healing, S.healFrom, S.healHold = false, nil, os.clock() + math.clamp(cooling and cooling.wait or 120, 15, 120)
			Log.info(string.format("no healer or potion: carrying on at %d%% healer=%s", health, cooling and cooling.prompt.ObjectText or "none"))
			return false
		end
		setStatus(string.format("Party at %d%%, no potion or ready healer", health))
		return true
	end
	S.healFrom = nil
	setStatus(string.format("Party at %d%%, walking to a healer", health))
	local there = walkTo(goal, prompt and math.max(3, prompt.MaxActivationDistance - 3) or 2)
	if there == false then
		-- The same one was tried after every fight, 15 to 45 s each time (a friend's log, 22:54 to 23:01).
		healerFails[source] = (healerFails[source] or 0) + 1
		badHealer[source] = os.clock() + math.min(1200, 60 * 5 ^ (healerFails[source] - 1))
		Log.warn("healer unreachable, trying another")
	elseif there then
		local try = S.healTry
		if not try or try.source ~= source or worst > try.worst or os.clock() - try.seen > 10 then
			try = { source = source, worst = worst, at = os.clock() }
			S.healTry = try
		end
		try.seen = os.clock()
		if try.seen - try.at > 20 then
			S.healTry, badHealer[source] = nil, try.seen + 300
			Log.warn("this healer does not heal: trying another")
		elseif prompt and due("heal", 4) then pcall(fireproximityprompt, prompt) end
	end
	return true
end

function Story.credits() return bag().Credits or 0 end
function Story.plain() return (bag().Hexaplate or 0) + (bag().A1_T1_Plate or 0) end
function Story.patchHere(root) return findPatch(root) ~= nil end
-- No goal can be reached from here: free the way, then travel, then respawn. Each step gets one
-- more failed walk before the next. Live 02:43:15: four minutes in a hollow beside a chest.
function Story.escape(root)
	local trap = Nav.trap
	if not trap or trap.n < 4 then return false end
	trap.n, trap.stage = 3, trap.stage + 1
	local here = root.Position
	Log.warn(string.format("trapped at %d,%d,%d: step %d", here.X, here.Y, here.Z, trap.stage))
	for _, chest in ipairs(CollectionService:GetTagged("Chest")) do
		local id, pos = chest:GetAttribute("ChestId"), positionOf(chest)
		if type(id) == "string" and pos and (pos - here).Magnitude < 60 then Story.bad["chest:" .. id] = os.clock() + 86400 end
	end
	if trap.stage == 1 then Nav.blocked, Nav.hits = {}, {} return true end
	if trap.stage == 2 then return Story.travel(Story.map(), "trapped") end
	if trap.stage == 3 then
		for _, name in lib("Data").getRouteNames() do
			if name ~= Story.map() and Story.travel(name, "trapped") then return true end
		end
		return false
	end
	trap.stage = 1
	local hum = character()
	if hum then Log.info("respawning"); hum.Health = 0 end
	return true
end

local function chestReady(id)
	local data, Progress = playerData(), lib("ChestProgress")
	if not data or not Progress then return false end
	local ok, ready = pcall(function()
		local saved = data.chestProgress[id]
		if saved == nil then return true end
		local state = Progress.findState(saved)
		if state == nil then return false end
		local chest = { respawnTimeMinutes = lib("Sheets").Chests[id].RespawnTime }
		return Progress.getRefreshCountdownMinutes(state, chest, tonumber(data.attributes[lib("PlayerStats").MINUTES_PLAYED]) or 0) == 0
	end)
	if not ok and due("chest-error", 60) then Log.err("chests", ready) end
	return ok and ready
end
local chestTried, chestFails = {}, {}
-- Vines (3943) stay shut until Gym 1 teaches Cut (3946 LEARNED_CUT_TAG); pressing them only opens "Form missing!".
local function vineNear(pos, reach)
	for _, vine in ipairs(CollectionService:GetTagged("CuttableVine")) do
		local at = vine:IsDescendantOf(workspace) and positionOf(vine)
		if at and (at - pos).Magnitude < reach then return vine end
	end
	return nil
end
-- Whether a walk that failed most likely ended at vines that cannot be cut yet.
function Story.behindVines(here, goal)
	return not Story.canCut() and (vineNear(here, 40) or vineNear(goal, 60)) ~= nil
end
function Story.canCut()
	local ok, has = pcall(function() return lib("Tags").GetTag(playerData(), "HasLearnedCut") or lib("Tags").GetEphemeralTag(playerData(), "HasLearnedCut") end)
	return ok and has == true
end
-- Once Cut is learned, a vine in the way is cut with its own prompt.
function Story.cutVine(root)
	if not vineNear(root.Position, 25) or not Story.canCut() or not due("cut-vine", 4) then return end
	for _, prompt in ipairs(Story.prompts()) do
		if prompt.ObjectText == "Vines" then
			Log.info("cutting vines")
			pcall(fireproximityprompt, prompt)
			return
		end
	end
end
-- Chests that pay credits, by map: basic every 10 played minutes, mega every 20. The sheet lists 50 and 150, but most hold an item
-- instead. Average of the logs of 2026-12-23 and 24: 12 credits over 42 basic ones, 75 over 8 mega ones.
Story.CHESTMAPS = { G1_R1 = "G1_1_Forest_1", G1_R2 = "G1_2_Forest", G1_R3 = "G1_3_Cave_Boss" }
function Story.chestPay(id)
	local row = (lib("Sheets").Chests or {})[id]
	return row and (row.RewardPool == "CA_MegaChest" and 75 or row.RewardPool == "CA_BasicChest" and 12) or 0
end
-- Seconds in which nothing can start a fight: 7 after each battle, for grass too (3736 OVERWORLD_SECONDS, ShakingGrass.update).
function Story.graceLeft()
	local gui = LP:FindFirstChildOfClass("PlayerGui")
	local till = gui and gui:GetAttribute("OverworldGraceUntil")
	return type(till) == "number" and math.max(0, till - workspace:GetServerTimeNow()) or 0
end
-- Climbing takes far longer than the straight line says.
function Story.effort(a, b) return ((a - b) * FLAT).Magnitude + math.abs(a.Y - b.Y) * 2.5 end
-- Which chest to open first so that the whole round is shortest. Ones nobody gets out of again on foot come last.
function Story.round(from, list)
	local open = {}
	for _, row in ipairs(list) do if not Story.pockets[row.id] then open[#open + 1] = row end end
	if #open == 0 then open = table.clone(list) end
	table.sort(open, function(a, b) return Story.effort(from, a.pos) < Story.effort(from, b.pos) end)
	while #open > 7 do table.remove(open) end
	local best, first, used = math.huge, open[1], {}
	local function go(at, done, sum, start)
		if sum >= best then return end
		if done == #open then best, first = sum, start return end
		for i, row in ipairs(open) do
			if not used[i] then
				used[i] = true
				go(row.pos, done + 1, sum + Story.effort(at, row.pos), start or row)
				used[i] = nil
			end
		end
	end
	go(from, 0, 0, nil)
	return first
end
Story.pockets, Story.landed = {}, {}
-- With `tour` every paying chest of this map counts, however far away; else only those near the way.
local function chestTick(root, tour)
	local best, bestDistance, bestId
	-- The tour keeps its own choice: the look at nearby chests runs first on every tick and clears the other one.
	local slot = tour and "tourChest" or "chest"
	local ready, hunting, grace = {}, Story.hunting(), Story.graceLeft()
	for _, chest in ipairs(CollectionService:GetTagged("Chest")) do
		local id = chest:GetAttribute("ChestId")
		local pos = type(id) == "string" and chest:IsDescendantOf(workspace) and positionOf(chest)
		local d = pos and (pos - root.Position).Magnitude
		-- Stay with the chest already chosen. At the edge of the range it was dropped and picked again three
		-- times a second (live 2026-12-23 06:25:28), and the walk to a trainer started over each time.
		local range = tour and 6000 or id and id == Story[slot] and 400 or 200
		-- On the rare hunt a berry is worth no walk. In a run only the seconds no fight can start in are free.
		-- Chests give no experience: a level task only takes the ones on its way (16 of 129 minutes went into such walks, 2026-12-26).
		if not tour and id and id ~= Story[slot] and Job.is("trainer", "team") then range = 60 end
		if hunting and not tour then range = id and Story.chestPay(id) > 0 and (Story.running() and math.min(40, grace * 10) or 70) or 0 end
		if tour and d and (Story.chestPay(id) == 0 or Story.CHESTMAPS[string.sub(id, 1, 5)] ~= Story.map()) then d = nil end
		if tour and d and os.clock() > math.max(chestTried[id] or 0, Story.bad["chest:" .. id] or 0) and chestReady(id) then ready[#ready + 1] = { id = id, pos = pos } end
		if d and id == Story[slot] then d = d < range and 0 or d end
		if d and d < math.min(bestDistance or range, range) and os.clock() > math.max(chestTried[id] or 0, Story.bad["chest:" .. id] or 0) and chestReady(id) then best, bestDistance, bestId = pos, d, id end
	end
	if tour and #ready > 0 and bestId ~= Story[slot] then
		local first = Story.round(root.Position, ready)
		best, bestId = first.pos, first.id
		-- Fast travel to the start of this same map takes a second or two.
		local start = Story.landed[Story.map()]
		if start and Story.effort(start, best) + 120 < Story.effort(root.Position, best) and due("shortcut", 20) and Story.travel(Story.map(), "shortcut to a chest") then
			Story[slot] = bestId
			return true
		end
	end
	Story[slot] = bestId
	if not best then return false end
	setStatus(tour and "Collecting chests for plates" or "Walking to a chest")
	local there = walkTo(best, 7)
	if there == nil then Story.cutVine(root) end
	if there == false and tour and Nav.shutAt and os.clock() - Nav.shutAt < 1 and not vineNear(root.Position, 40) and due("pocket", 120) and Story.travel(Story.map(), "out of a pocket") then
		-- Live 03:17:17 and 03:26:29: from the chest just opened nothing could be reached on foot, and two good ones were given up.
		if Story.lastChest then Story.pockets[Story.lastChest] = true end
		return true
	end
	if there == false then
		-- Each failed try waits twice as long; behind vines there is no point before Cut.
		local vines = vineNear(root.Position, 40) and not Story.canCut()
		chestFails[bestId] = (chestFails[bestId] or 0) + 1
		local wait = vines and 7200 or math.min(7200, 600 * 2 ^ (chestFails[bestId] - 1))
		Story.bad["chest:" .. bestId] = os.clock() + wait
		Log.info(string.format("chest %s set aside for %ds: %s", bestId, wait, vines and "vines need Cut from Gym 1" or "no safe way there"))
	elseif there and due("chest", 1.5) then
		chestTried[bestId] = os.clock() + 120
		local ok, why = request("CHEST_CLAIM", bestId)
		if ok then S.claims = S.claims + 1; Story.lastChest = bestId end
		Log.info(string.format("chest %s ok=%s %s", bestId, tostring(ok), tostring(why)))
	end
	return true
end

local apexTried, apexFails = {}, {}
-- Timburnal lives in the cave of Route 1, behind its vines (dump: Vines_Route1_Cave at 186,57,-207; walks to it ended at 175,66,-216).
Story.CAVEAPEX = { Route01_Timburnal = true }
-- 3700 getPersonalAvailability: trainer level, story quest and own cooldown. The model says none of this for the ones that wake
-- at night: "Challenge locked" and "Rematch in" both leave IsAsleep false.
function Story.apexOpen(spawn, row)
	if Story.CAVEAPEX[spawn] and not Story.caveOpen() then return false end
	if not row then return true end
	if row.RequiredPlayerLevel and (Story.level() or 999) < row.RequiredPlayerLevel then return false end
	local Respawn = lib("ApexRespawn")
	if not Respawn then return true end
	local own = table.clone(row)
	own.ApexSpawnId = spawn
	local ok, open, readyAt = pcall(Respawn.getPersonalAvailability, playerData(), own, workspace:GetServerTimeNow(), true, nil)
	if not ok and due("apex-error", 300) then Log.err("apex", open) end
	return not ok or open == true, ok and tonumber(readyAt) or nil
end
-- The battle takes a few seconds to open. Leaving in that gap threw the fight away (live 02:02:41).
function Story.challenge(model, id)
	stopWalk()
	local ok, why = request("CHALLENGE_APEX", id)
	Log.info(string.format("apex %s ok=%s %s", model.Name, tostring(ok), tostring(why)))
	if ok then S.engage = os.clock() + 15 end
	return ok
end
local function apexTick(root)
	local folder, sheets = workspace:FindFirstChild("WorldEleons"), lib("Sheets")
	if not folder or partyHealth() < 70 then return false end
	local best, bestDistance, bestId, bestKey
	for _, model in ipairs(folder:GetChildren()) do
		local id = model:GetAttribute("EntityId")
		-- The entity changes with every respawn, the place does not. With Cut an old failure means nothing.
		local spawn = model:GetAttribute("ApexSpawnId")
		local key = tostring(spawn or id) .. tostring(Story.canCut())
		if model:IsA("Model") and model:GetAttribute("IsApex") and not model:GetAttribute("IsAsleep") and type(id) == "string" and os.clock() > (apexTried[key] or 0) then
			local row = sheets and sheets.ApexSpawns and sheets.ApexSpawns[spawn or ""]
			local d = (model:GetPivot().Position - root.Position).Magnitude
			-- The sheet level is the fight's level; skip one the team would lose to.
			if d < (bestDistance or 400) and not (row and row.Level and row.Level > leadLevel() + (S.autoStory and 0 or 4)) and Story.apexOpen(spawn, row) then best, bestDistance, bestId, bestKey = model, d, id, key end
		end
	end
	if not best then return false end
	setStatus("Walking to apex " .. best.Name)
	local there = walkTo(best:GetPivot().Position, 12, 8)
	if there == false then
		-- Each failed try waits twice as long; behind vines there is no point before Cut.
		local vines = Story.behindVines(root.Position, best:GetPivot().Position)
		apexFails[bestKey] = (apexFails[bestKey] or 0) + 1
		local wait = vines and 7200 or math.min(7200, 600 * 2 ^ (apexFails[bestKey] - 1))
		apexTried[bestKey] = os.clock() + wait
		Log.info(string.format("apex %s set aside for %ds: %s", best.Name, wait, vines and "vines need Cut from Gym 1" or "no way there"))
	elseif there then
		apexTried[bestKey] = os.clock() + (S.autoStory and 1800 or 45)
		Story.challenge(best, bestId)
	end
	return true
end

-- ---------------------------------------------------------------- party
local function encounterPool(patch)
	local pool, info = {}, patch and patchInfo(patch)
	if info then
		local night = Lighting.ClockTime < 6 or Lighting.ClockTime >= 18
		local level = math.floor((info.MinLevel + info.MaxLevel) / 2)
		for _, row in ipairs(night and info.EleonChancesNight or info.EleonChances) do
			local mon = B.wildMon(row.Name, level, 15)
			if mon then mon.weight = row.Chance; pool[#pool + 1] = mon end
		end
	end
	if #pool == 0 then
		-- No grass table here: rank against a spread of species a little above the team.
		local ids = table.clone(lib("Data").getEleonIds())
		table.sort(ids)
		for i = 1, #ids, math.max(1, math.floor(#ids / 36)) do
			local mon = B.wildMon(ids[i], leadLevel() + 2, 20)
			if mon then pool[#pool + 1] = mon end
		end
	end
	return pool
end
-- Without the battle engine (friends have none): how much of a foe one hit takes, minus what its best hit takes back.
function Story.guess(req)
	local scores, order = {}, {}
	for i, mon in ipairs(req.mons) do
		local sum, weight = 0, 0
		for _, foe in ipairs(req.pool) do
			local deal, take, part = 0, 0, foe.weight or 1
			for _, name in ipairs(mon.skills) do deal = math.max(deal, B.damage(req, mon, foe, name, 0.925)) end
			for _, name in ipairs(foe.skills) do take = math.max(take, B.damage(req, foe, mon, name, 0.925)) end
			sum, weight = sum + part * (math.min(1, deal / math.max(1, foe.hp)) - math.min(1, take / math.max(1, mon.hp))), weight + part
		end
		scores[i], order[i] = weight > 0 and sum / weight or 0, i
		if i % 4 == 0 then task.wait() identity(2) end
	end
	table.sort(order, function(a, b) return scores[a] > scores[b] or scores[a] == scores[b] and a < b end)
	local out = { order = {}, scores = {}, sims = 0 }
	for i = 1, math.min(#order, req.size) do out.order[i], out.scores[i] = order[i] - 1, scores[order[i]] end
	return out
end
local function rank(records, pool, size)
	local req = { kind = "team", size = size, mons = {}, pool = pool, skills = {}, chart = lib("Data").getEleonTypesData() }
	local ids = {}
	for id, record in records do
		local ok, mon = pcall(B.ownMon, record)
		if ok and mon then
			mon.hp = mon.max
			req.mons[#req.mons + 1] = mon
			ids[#ids + 1] = id
		end
	end
	for _, list in ipairs({ req.mons, pool }) do
		for _, mon in ipairs(list) do for _, name in ipairs(mon.skills) do req.skills[name] = req.skills[name] or B.skillRow(name) end end
	end
	local answer, why = Engine.ask(req, 1000)
	if not answer and not Engine.alive() then answer = Story.guess(req) end
	if not answer then return nil, why end
	local order = {}
	for _, index in ipairs(answer.order) do order[#order + 1] = ids[index + 1] end
	return order, answer
end
-- Puts the strongest healthy member first; the lead fights every wild Eleon.
local function leadTick(patch)
	if not CFG.autoTeam or S.leading or S.teaming or Story.hold() or not due("lead-check", 5) then return end
	local alive, count, sum = {}, 0, 0
	for slot, record in party() do
		if not record.Fainted and record.Health > maxHealth(record) * 0.35 and not Story.looks(record) then alive[slot] = record; count = count + 1; sum = sum + record.Level * slot end
	end
	local _, id = nil, nil
	if patch then _, id = patchInfo(patch) end
	local key = tostring(id) .. ":" .. count .. ":" .. sum
	if count < 2 or key == S.leadKey then return end
	S.leading, S.leadKey = true, key
	spawnGame(function()
		local ok, err = pcall(function()
			local order, why = rank(alive, encounterPool(patch), 1)
			if not order then Engine.miss("lead", why) return end
			if order[1] and order[1] ~= 1 and worldReady() then
				local done, reason = request("PC_SWAP_PARTY_SLOTS", 1, order[1])
				Log.info(string.format("lead slot %d -> 1 ok=%s %s", order[1], tostring(done), tostring(reason)))
				-- The swap changes the key on its own; keep it from re-ranking at once.
				dueAt["lead-check"] = os.clock() + 20
			end
		end)
		S.leading = false
		if not ok then Log.err("lead", err) end
	end)
end
-- ---------------------------------------------------------------- team audit
function Story.typesOf(species)
	local info, out = lib("Data").findEleon(species), {}
	for _, kind in ipairs({ info and info.typeName1 or "", info and info.typeName2 or "" }) do
		if kind ~= "" and not table.find(out, kind) then out[#out + 1] = kind end
	end
	return out
end
-- How lopsided a team is: every member past the second of one type, and every second copy of a species.
function Story.clash(species)
	local kinds, copies, n = {}, {}, 0
	for _, name in ipairs(species) do
		copies[name] = (copies[name] or 0) + 1
		if copies[name] > 1 then n = n + 1 end
		for _, kind in ipairs(Story.typesOf(name)) do
			kinds[kind] = (kinds[kind] or 0) + 1
			if kinds[kind] > 2 then n = n + 1 end
		end
	end
	return n, kinds
end
-- Swaps doubled-up members for the best others, as long as those are not clearly weaker.
function Story.diverse(order, ranked, scores, records, hold)
	local team = table.clone(order)
	local function clash(list)
		local names = {}
		for i, id in ipairs(list) do names[i] = records[id].Name end
		return (Story.clash(names))
	end
	for _ = 1, 4 do
		local now, best, bestValue = clash(team), nil, -math.huge
		if now == 0 then break end
		for slot, id in ipairs(team) do
			for _, other in ipairs(id ~= hold and ranked or {}) do
				if not table.find(team, other) and scores[other] >= scores[id] - 0.12 then
					local try = table.clone(team)
					try[slot] = other
					local gain = now - clash(try)
					local value = gain * 0.05 + scores[other] - scores[id]
					if gain > 0 and value > bestValue then best, bestValue = try, value end
				end
			end
		end
		if not best then break end
		team = best
	end
	return team
end
-- Six parts the next hard fight, four parts everything else: a team built for one trainer only is weak on the way there.
function Story.pool(rival)
	local pool, party = encounterPool(nil), rival and B.party(rival)
	if not party then return pool end
	local out, sum = {}, 0
	for _, mon in ipairs(pool) do sum = sum + (mon.weight or 1) end
	for _, mon in ipairs(pool) do local copy = table.clone(mon); copy.weight = (mon.weight or 1) / sum * 0.4; out[#out + 1] = copy end
	for _, mon in ipairs(party) do local copy = table.clone(mon); copy.weight = 0.6 / #party; out[#out + 1] = copy end
	return out
end
-- What the party looks like right now, for the Main page and the log.
function Story.audit()
	local names, weak, chart = {}, {}, lib("Data").getEleonTypesData()
	for _, record in party() do names[#names + 1] = record.Name end
	local n, kinds = Story.clash(names)
	for attack, row in chart do
		local bad, good = 0, 0
		for _, name in ipairs(names) do
			local mult = 1
			for _, kind in ipairs(Story.typesOf(name)) do mult = mult * (tonumber(row[kind]) or 1) end
			if mult > 1 then bad = bad + 1 elseif mult < 1 then good = good + 1 end
		end
		if bad >= 3 and bad > good then weak[#weak + 1] = attack .. " x" .. bad end
	end
	local list = {}
	for kind, count in kinds do list[#list + 1] = count > 1 and kind .. " x" .. count or kind end
	table.sort(list)
	table.sort(weak)
	S.auditNote = string.format("%d types, %s", #list, #weak > 0 and "weak to " .. table.concat(weak, ", ") or "no shared weakness")
	local text = string.format("audit team=%s types=%s clash=%d weak=%s", table.concat(names, ","), table.concat(list, ","), n, #weak > 0 and table.concat(weak, ",") or "none")
	if text ~= Story.audited then Story.audited = text; Log.info(text) end
end
-- Puts these in the party, in this order. The ranking takes a while and a fight often starts meanwhile: wait for its end.
function Story.setTeam(order)
	local inv = inventory()
	for slot, id in ipairs(order) do
		local limit = os.clock() + 90
		while S.alive and not worldReady() and os.clock() < limit do task.wait(1) identity(2) end
		if not S.alive or not worldReady() or Story.running() or not CFG.autoTeam then return false, "not in the open world" end
		if inv:GetPartySlotEleonId(slot) ~= id then
			local from
			for i = 1, 6 do if inv:GetPartySlotEleonId(i) == id then from = i end end
			local done, why
			if from then done, why = request("PC_SWAP_PARTY_SLOTS", slot, from) else done, why = request("PC_MOVE_TO_PARTY", id, slot) end
			if not done then Log.warn("team slot " .. slot .. " refused: " .. tostring(why)) return false, why end
			task.wait(0.8)
			identity(2)
		end
	end
	return true
end
local function bestTeam()
	if S.teaming then return end
	S.teaming = true
	setStatus("Ranking every Eleon you own")
	spawnGame(function()
		local ok, err = pcall(function()
			local inv = inventory()
			if not inv then setStatus("Player data is not ready") return end
			local all = {}
			for id, record in inv.EleonsData do
				if type(id) == "string" and type(record) == "table" and record.Name and lib("Available").canUse(record) then all[#all + 1] = { id = id, record = record } end
			end
			table.sort(all, function(a, b) return a.record.Level > b.record.Level end)
			local records = {}
			for i = 1, math.min(#all, 80) do records[all[i].id] = all[i].record end
			local rival = Story.rival()
			local pool, hold = Story.pool(rival), Story.hold()
			local order, answer = rank(records, pool, 6)
			if not order then setStatus("Best team: " .. tostring(answer)) return end
			local ranked, full = rank(records, pool, 80)
			if ranked then
				local scores = {}
				for i, id in ipairs(ranked) do scores[id] = full.scores[i] or 0 end
				local other = Story.diverse(order, ranked, scores, records, hold)
				local keep, before, after = table.concat(other) ~= table.concat(order), nil, nil
				if keep and rival then
					local function play(ids)
						local six = {}
						for _, id in ipairs(ids) do six[id] = records[id] end
						local req = B.fight(six, rival)
						local result = req and Engine.ask(req, 900)
						return result and result.win or 0
					end
					before, after = play(order), play(other)
					keep = after >= before - 0.03
				end
				if before or keep then Log.info(string.format("team variety %s: win %s -> %s", keep and "taken" or "refused", tostring(before), tostring(after))) end
				if keep then order = other end
			end
			if hold and not table.find(order, hold) then order[math.min(#order + 1, 6)] = hold end
			-- A recruit is still behind in levels: it gets the last place, or it would never catch up.
			local trainee = Story.trainee(inv)
			if trainee and not table.find(order, trainee) then order[order[6] == hold and hold and 5 or math.min(#order + 1, 6)] = trainee end
			-- The hunt needs the one that puts rares to sleep.
			local sleeper = Story.hunting() and Story.sleeper()
			if sleeper and not table.find(order, sleeper) then
				for slot = math.min(#order + 1, 6), 1, -1 do
					if order[slot] == nil or order[slot] ~= trainee and order[slot] ~= hold then order[slot] = sleeper break end
				end
			end
			local melder = Story.melder()
			if melder and not table.find(order, melder) then
				for slot = math.min(#order + 1, 6), 1, -1 do
					if order[slot] == nil or order[slot] ~= trainee and order[slot] ~= sleeper and order[slot] ~= hold then order[slot] = melder break end
				end
			end
			-- A known boss: the six that win that fight, not the six that are best on average. Live 20:49 to 20:55 the
			-- Toad stayed in the box at 0.42 while the same fight with it gave 0.56.
			if rival and B.lineups()[rival] and #order >= 6 then
				local function worth(ids)
					local six = {}
					for _, id in ipairs(ids) do six[id] = records[id] end
					local req = B.fight(six, rival)
					local result = req and Engine.ask(req, 450)
					return result and (result.win or 0) or nil
				end
				local spare = {}
				for _, id in ipairs(ranked or {}) do
					if #spare < 4 and not table.find(order, id) and records[id].Level >= Story.topLevel() - 8 then spare[#spare + 1] = id end
				end
				local first = #spare > 0 and worth(order) or nil
				local now = first
				for _, id in ipairs(first and first < 0.9 and spare or {}) do
					local best, bestWin = nil, now + 0.04
					for slot = 1, 6 do
						if order[slot] ~= hold and order[slot] ~= trainee and order[slot] ~= sleeper and order[slot] ~= melder then
							local try = table.clone(order)
							try[slot] = id
							local win = worth(try)
							if win and win > bestWin then best, bestWin = try, win end
						end
					end
					if best then order, now = best, bestWin end
				end
				if first then Log.info(string.format("team for %s: win %.2f -> %.2f, %d others tried", rival, first, now, #spare)) end
			end
			local done, why = Story.setTeam(order)
			if not done then S.teamKey, S.teamAt = nil, os.clock() + 60; setStatus("Best team stopped: " .. tostring(why)) return end
			setStatus((answer.sims or 0) > 0 and string.format("Best team set (%d simulated fights)", answer.sims) or "Best team set")
			Log.info("best team " .. table.concat(order, ","))
			dueAt.gear, dueAt.audit = nil, nil
		end)
		S.teaming = false
		if not ok then Log.err("team", err); setStatus("Best team failed (logged)") end
	end)
end

-- ---------------------------------------------------------------- getting stronger
local function owned()
	local inv, count, sum, held = inventory(), 0, 0, {}
	for id, record in inv and inv.EleonsData or {} do
		if type(id) == "string" and type(record) == "table" and record.Name and lib("Available").canUse(record) then
			count, sum = count + 1, sum + (record.Level or 1)
			if type(record.HeldItem) == "string" then held[record.HeldItem] = (held[record.HeldItem] or 0) + 1 end
		end
	end
	return count, sum, held
end
-- A wild Eleon worth a plate because the party still has an empty place.
function Story.mate(view)
	if due("owned", 10) then S.owned = owned() end
	local level = view.Seen and view.Seen.Level or view.Level
	return (S.owned or 6) < 6 and (tonumber(level) or 0) >= leadLevel() - 10
end
-- How much an item adds to this Eleon's own damage; only plain damage boosts count.
function Story.gearScore(record, item)
	local row, total, best = lib("Items")[item], 0, {}
	if not row or not row.Effects or not row.Traits or not table.find(row.Traits, "Eleons_Can_Hold") then return 0 end
	for _, key in ipairs(row.Effects) do
		local effect = lib("EffectRows")[key]
		if not effect or effect.When ~= "ModifyOutgoingDamage" or effect.Do ~= "Multiply" then return 0 end
		best[#best + 1] = effect
	end
	local power, boosted = 0, 0
	for _, skill in record.Skills or {} do
		local info = B.skillRow(skill.Name)
		local value = info and info.power or 0
		power = power + value
		for _, effect in ipairs(best) do
			local kind = string.match(tostring(effect.Conditions or ""), "^MoveType:(%w+)$")
			if effect.Conditions == nil or kind and info and info.type == kind then boosted = boosted + value * ((tonumber(effect.Amount) or 1) - 1) end
		end
	end
	if power > 0 then total = boosted / power end
	return total
end
-- Wanted stock, and the credits to keep back so cheap essentials come first.
local STOCK = {
	{ "Revival Potion I", 5, 0 }, { "Heal Potion", 12, 0 }, { "Hexaplate", 12, 500 }, { "Deltaplate", 5, 3000 },
	{ "Ultra Heal Potion", 5, 1500 }, { "Experience Potion III", 5, 4000 },
}
function Story.shop()
	local have, Exchange = bag(), lib("Exchange")
	-- Credits a quest recipe needs are not for shopping.
	local plan = Story.need and Story.need.plan
	local credits, need = math.max(0, (have.Credits or 0) - (plan and plan.credits or 0)), false
	for _, want in ipairs(STOCK) do need = need or (have[want[1]] or 0) < want[2] and credits >= want[3] + 100 end
	if due("stock-log", 1200) then
		Log.info(string.format("stock: credits=%d kept=%d revive=%d heal=%d plates=%d", have.Credits or 0, plan and plan.credits or 0,
			have["Revival Potion I"] or 0, have["Heal Potion"] or 0, have.Hexaplate or 0))
	end
	if not need then return end
	local ok, offers = Exchange.getVendorOffersAsync("RegularShop")
	identity(2)
	if not ok or type(offers) ~= "table" then Log.warn("shop: " .. tostring(offers)) return end
	local read, why = lib("CraftAdapter").LIVE_READERS, {}
	for _, want in ipairs(STOCK) do
		for _, offer in offers.Offers do
			-- What is sold out for today is no news.
			if (have[want[1]] or 0) < want[2] and not (offer.StockAmount and (offer.Claimed or 0) >= offer.StockAmount) and read.award(offer.Award, offer.OfferId).itemId == want[1] then
				local cost = offer.Price and offer.Price[1]
				why[#why + 1] = string.format("%s(open=%s price=%s %s stock=%s claimed=%s)", want[1], tostring(offer.Qualified), tostring(cost and cost.Amount), tostring(cost and cost.ItemId), tostring(offer.StockAmount), tostring(offer.Claimed))
			end
			local price = offer.Price and offer.Price[1]
			-- Earned credits only. An offer that costs anything else is never accepted.
			if offer.Qualified and price and #offer.Price == 1 and price.ItemId == "Credits" and price.Amount > 0 and read.award(offer.Award, offer.OfferId).itemId == want[1] then
				local count = math.min(want[2] - (have[want[1]] or 0), math.floor((credits - want[3]) / price.Amount), offer.StockAmount and offer.StockAmount - (offer.Claimed or 0) or 99)
				if count > 0 then
					local done, no = Exchange.acceptOfferAsync("RegularShop", offer.OfferId, count)
					identity(2)
					Log.info(string.format("bought %dx %s for %d ok=%s %s", count, want[1], count * price.Amount, tostring(done), done and "" or tostring(no)))
					if not done then return end
					credits = credits - count * price.Amount
					why = {}
				end
			end
		end
	end
	if #why > 0 and due("shop-why", 1200) then Log.info("shop: bought nothing of " .. table.concat(why, ", ")) end
	Story.brew(credits)
end
-- Credits left alone. A loss costs none (live 23:03:54), so the hunt puts nearly all of them into plates.
function Story.reserve() return Story.hunting() and 50 or 300 end
-- The shop has no revives; the workbench makes them from a Heal Potion, 2 Pieces and credits (3102).
function Story.brew(credits)
	if Story.running() or os.clock() < (Story.bad.brew or 0) then return end
	local have = bag()
	-- Plates first: the shop sells five and then none. Live 18:46 to 20:05 nothing could be caught with 99 Plate Scrap in the bag.
	for _, want in ipairs(Story.hunting() and Story.huntBrew(credits) or { { "Hexaplate", 8, 4 }, { "Revival Potion I", 5 }, { "Heal Potion", 8 } }) do
		if (have[want[1]] or 0) < want[2] and Story.recipes().item[want[1]] then
			local plan = Story.planCraft({ { item = want[1], n = want[3] or 1 } })
			if want[3] and (next(plan.missing) or plan.credits + Story.reserve() > credits) then plan = Story.planCraft({ { item = want[1], n = 1 } }) end
			if not plan.blocked and next(plan.missing) == nil and plan.credits + Story.reserve() <= credits then
				for _, step in ipairs(plan.steps) do
					local done, why = Story.make(step)
					Log.info(string.format("brew %s ok=%s %s", tostring(step.item), tostring(done), tostring(why)))
					-- Refused because a run just began (live 22:44:07) says nothing about the time after it.
					if not done then Story.bad.brew = os.clock() + (string.find(tostring(why), "Survival", 1, true) and 20 or 1800) return end
				end
				dueAt.shop = os.clock() + 20
				return
			end
		end
	end
	if Story.hunting() then Story.invest(credits) end
end
-- While a hidden passive is hunted: does this one know Mind Meld right now? It is kept out of the ordinary fights.
function Story.looks(record)
	if not Story.sifting() then return false end
	for _, skill in record.Skills or {} do if B.MELD[B.called(skill.Name)] then return true end end
	return false
end
-- The one with Mind Meld belongs in the party for this hunt, also when the user picks the team, and with the move learned.
-- A friend's hunts (2026-12-30) said "looking with Mind Meld" and threw plates: nothing made sure it could.
function Story.readyLooker()
	if not Story.sifting() or Story.running() or not worldReady() or S.teaming or S.leading or not due("looker", 15) then return end
	local id, inv = Story.melder(), inventory()
	if not id or not inv or os.clock() < (Story.bad.looker or 0) then return end
	local place, weakest, sleeper = nil, math.huge, Story.sleeper()
	for slot = 1, 6 do
		local held = inv:GetPartySlotEleonId(slot)
		if held == id then return Story.moves(true) end
		local record = type(held) == "string" and inv.EleonsData[held] or nil
		local level = record and tonumber(record.Level) or -1
		if slot > 1 and held ~= sleeper and held ~= Story.hold() and level < weakest then place, weakest = slot, level end
	end
	if not place then return end
	local done, why = request("PC_MOVE_TO_PARTY", id, place)
	Log.info(string.format("mind meld: %s into the party, slot %d ok=%s %s", tostring(inv.EleonsData[id] and inv.EleonsData[id].Name), place, tostring(done), tostring(why)))
	Story.bad.looker = os.clock() + (done and 5 or 60)
end
-- Moves an Eleon once learned are kept aside; the menu swaps them back anywhere (1277 swapSkill, 1281).
-- `catching`: only Mind Meld and sleep, for the hunt.
function Story.moves(catching)
	local inv = inventory()
	for slot, record in party() do
		local id, known, has = inv:GetPartySlotEleonId(slot), {}, {}
		local function plain(name) local info = lib("Data").findSkill(name) return info and (info.name or name) end
		for _, skill in record.Skills or {} do known[#known + 1] = skill.Name; has[plain(skill.Name) or skill.Name] = true end
		local best, bestTotal, out
		for name in type(id) == "string" and type(record.MemorizedSkillUses) == "table" and record.MemorizedSkillUses or {} do
			local real = type(name) == "string" and plain(name)
			if real and (B.SLEEP[B.called(name)] or B.MELD[B.called(name)] and Story.sifting()) and not has[real] and Story.hunting() and os.clock() > (badItem["skill" .. id .. name] or 0) then
				best, out = name, #known < 4 and "" or Story.weakest(record, known)
				break
			end
			if real and not catching and not has[real] and os.clock() > (badItem["skill" .. id .. name] or 0) then
				if #known < 4 then best, out = name, "" break end
				local forget, total = B.learn(record, name, known)
				if forget and total > (bestTotal or 0) then best, bestTotal, out = name, total, forget end
			end
		end
		if best then
			badItem["skill" .. id .. best] = os.clock() + 1800
			local done, why = request("PC_SWAP_SKILL", id, out, best, out ~= "" and table.find(known, out) or nil)
			Log.info(string.format("move %s: %s -> %s ok=%s %s", tostring(record.Name), out == "" and "(empty)" or out, best, tostring(done), tostring(why)))
			return true
		end
	end
	return false
end
-- Tries every useful held item on every member in simulated fights and moves the one that helps most.
function Story.gear()
	local inv, have = inventory(), bag()
	if Story.scouting or not inv or not CFG.autoTeam then return end
	local _, _, held = owned()
	local mates, inParty, spare, items = {}, {}, {}, {}
	for slot, record in party() do
		local id = inv:GetPartySlotEleonId(slot)
		if type(id) == "string" then mates[#mates + 1] = { id = id, record = record }; inParty[id] = true end
	end
	for id, record in inv.EleonsData do
		if type(id) == "string" and type(record) == "table" and not inParty[id] and type(record.HeldItem) == "string" then spare[record.HeldItem] = id end
	end
	local function useful(name)
		local row = lib("Items")[name]
		return row and row.Traits and table.find(row.Traits, "Eleons_Can_Hold") and #B.mods({}, name) > 0
	end
	for name in spare do if useful(name) then items[#items + 1] = name end end
	for name, count in have do if count > (held[name] or 0) and not spare[name] and useful(name) then items[#items + 1] = name end end
	-- What the bag's materials make right away counts too: 8 amulets and capes lay unmade while a boss won 4 times.
	local craft = {}
	-- Materials gathered for a task or a quest are not for held items.
	for name in (Job.is("money", "craft") or Story.need and Story.need.plan) and {} or Story.recipes().item do
		if useful(name) and not spare[name] and (have[name] or 0) <= (held[name] or 0) then
			local plan = Story.planCraft({ { item = name, n = 1 } })
			if not plan.blocked and not plan.short and #plan.steps == 1 and plan.credits <= (have.Credits or 0) - 500 then
				craft[name] = plan.steps[1]
				items[#items + 1] = name
			end
		end
	end
	if #items == 0 or #mates == 0 then return end
	table.sort(items)
	Story.scouting = true
	spawnGame(function()
		local ok, err = pcall(function()
			local rival = Story.rival()
			local req = { kind = "team", mons = {}, pool = Story.pool(rival), skills = {}, chart = lib("Data").getEleonTypesData() }
			local rows = {}
			local function add(mate, item)
				local mon = B.ownMon(mate.record)
				if not mon then return end
				mon.hp, mon.mods = mon.max, B.mods(B.passives(nil, mate.record.Name), item)
				req.mons[#req.mons + 1], rows[#rows + 1] = mon, { mate = mate, item = item }
			end
			for _, mate in ipairs(mates) do
				add(mate, mate.record.HeldItem)
				for i = 1, math.min(#items, 16) do if os.clock() > (badItem[items[i] .. mate.id] or 0) then add(mate, items[i]) end end
			end
			for _, list in ipairs({ req.mons, req.pool }) do for _, mon in ipairs(list) do for _, name in ipairs(mon.skills) do req.skills[name] = req.skills[name] or B.skillRow(name) end end end
			req.size = #req.mons
			local answer, why = Engine.ask(req, 1000)
			if not answer then error("engine: " .. tostring(why), 0) end
			for i, index in ipairs(answer.order) do rows[index + 1].score = answer.scores[i] end
			local base, best, gain = {}, nil, 0.015
			for _, row in ipairs(rows) do if row.item == row.mate.record.HeldItem then base[row.mate] = row.score end end
			for _, row in ipairs(rows) do
				local more = (row.score or 0) - (base[row.mate] or 0)
				row.more = row.item ~= row.mate.record.HeldItem and more or -1
				if row.more > gain then best, gain = row, more end
			end
			-- One on one says little about a boss: the likeliest ones play the whole fight that is next.
			if rival and B.party(rival) then
				table.sort(rows, function(a, b) return a.more > b.more end)
				local function play(chosen)
					local records = {}
					for _, mate in ipairs(mates) do
						records[mate.id] = mate.record
						if chosen and chosen.mate == mate then
							-- The game's record is read-only, and so is a table.clone of it (live 19:53:57).
							local copy = {}
							for key, value in mate.record do copy[key] = value end
							copy.HeldItem = chosen.item
							records[mate.id] = copy
						end
					end
					local ask = B.fight(records, rival)
					local out, no = nil, "no request"
					if ask then out, no = Engine.ask(ask, 900) end
					if not out then error("engine: " .. tostring(no), 0) end
					return out.value or out.win or 0
				end
				local now = play()
				if now < 0.85 then
					best, gain = nil, 0.004
					for i = 1, math.min(#rows, 9) do
						local more = rows[i].more > -1 and play(rows[i]) - now or -1
						if more > gain then best, gain = rows[i], more end
					end
				end
			end
			Log.info(string.format("gear checked %d items on %d for %s: %s", #items, #mates, tostring(rival), best and string.format("%s for %s +%.3f", best.item, tostring(best.mate.record.Name), gain) or "nothing better"))
			if not best then return end
			-- Battles follow each other within seconds and the server refuses during one: use the gap, up to a minute.
			local function gap()
				local till = os.clock() + 60
				while not worldReady() and os.clock() < till do task.wait(0.1) end
				return worldReady()
			end
			if not gap() then dueAt.gear = os.clock() + 30 return end
			badItem[best.item .. best.mate.id] = os.clock() + 900
			if spare[best.item] then
				local done, reason = request("BAG_UNEQUIP_HELD_ITEM", spare[best.item])
				if not done then Log.warn("gear: could not take " .. best.item .. " off: " .. tostring(reason)) return end
				task.wait(0.8)
			end
			if craft[best.item] then
				local made, no = Story.make(craft[best.item])
				Log.info(string.format("craft %s ok=%s %s", best.item, tostring(made), tostring(no)))
				if not made then return end
				task.wait(0.8)
			end
			local done, reason
			for _ = 1, 4 do
				if gap() then done, reason = request("BAG_EQUIP_HELD_ITEM", best.item, best.mate.id) end
				if done or not string.find(tostring(reason), "battle", 1, true) then break end
				task.wait(1)
			end
			Log.info(string.format("%s -> %s ok=%s %s", best.item, tostring(best.mate.record.Name), tostring(done), tostring(reason)))
			-- Refused because a battle had just begun (live 19:59:54): ask again soon, not in 15 minutes.
			if not done then badItem[best.item .. best.mate.id] = os.clock() + 10 end
			-- There may be more to hand out.
			dueAt.gear = os.clock() + 15
		end)
		Story.scouting = false
		if not ok and due("gear-error", 300) then Log.warn("gear: " .. tostring(err)) end
	end)
end
-- One step per call: XP items, evolution items, moves, then held items.
function Story.upgrade()
	local inv, have, rows = inventory(), bag(), lib("ItemRows")
	if not inv then return end
	local _, _, held = owned()
	local members = {}
	for slot, record in party() do
		local id = inv:GetPartySlotEleonId(slot)
		if type(id) == "string" then members[#members + 1] = { id = id, record = record } end
	end
	table.sort(members, function(a, b) return a.record.Level < b.record.Level end)
	local function try(name, member, node, ...)
		local key = name .. member.id
		if os.clock() < (badItem[key] or 0) then return false end
		local done, why = request(node, name, member.id, ...)
		Log.info(string.format("%s -> %s ok=%s %s", name, tostring(member.record.Name), tostring(done), tostring(why)))
		badItem[key] = os.clock() + (not done and 900 or rows[name] and rows[name].XPGain and 0 or 300)
		return true
	end
	for name, count in have do
		local use, item = rows[name], lib("Items")[name]
		-- What is being crafted is not used up on the side.
		if Job.is("craft") and name == CFG.craftItem then use, item = nil, nil end
		if count > 0 and use and use.XPGain then
			for _, member in ipairs(members) do
				if not fainted(member.record) and member.record.Level < 45 and try(name, member, "BAG_USE_ITEM", false) then return end
			end
		elseif count > 0 and item and item.Traits and table.find(item.Traits, "Can_Evolve_Eleon") then
			for _, member in ipairs(members) do
				local record, Rules = member.record, lib("Evolution")
				-- With two possible forms the choice is yours, and a merge would consume another Eleon.
				if #Rules.optionsOf(record.Name) == 1 then
					local option = Rules.findItemOption({ Species = record.Name, Level = record.Level, Gender = record.Gender, HoldsEvolutionBlocker = false }, name, {})
					if option and not option.Absorbs and try(name, member, "BAG_USE_ITEM", false) then return end
				end
			end
		end
	end
	if S.autoLearn and not Story.running() and due("moves", 15) and Story.moves() then return end
	-- With the engine running, Story.gear measures the items instead.
	if Engine.alive() or not CFG.autoTeam then return end
	for i = #members, 1, -1 do
		local member = members[i]
		local wearing = member.record.HeldItem
		local best, bestScore = nil, (type(wearing) == "string" and math.max(0.1, Story.gearScore(member.record, wearing)) or 0) + 0.02
		for name, count in have do
			if count > (held[name] or 0) and name ~= wearing and os.clock() > (badItem[name .. member.id] or 0) then
				local score = Story.gearScore(member.record, name)
				if score > bestScore then best, bestScore = name, score end
			end
		end
		if best and try(best, member, "BAG_EQUIP_HELD_ITEM") then return end
	end
end
function Story.grow()
	if not (S.autoGrow or S.autoHunt) or not worldReady() or S.teaming or S.leading or S.healing then return end
	Story.readyLooker()
	Story.fieldLead()
	-- A hunt only needs plates and potions; the team stays the user's unless they asked for more.
	if not S.autoGrow then if CFG.buySupplies and not Story.running() and due("shop", 240) then Story.shop() end return end
	-- 3842: nothing can be crafted during a Survival run, and its team stays as it is.
	if Story.running() then if due("upgrade", 4) then Story.upgrade() end return end
	-- Saving up, or the materials are meant for something else.
	if CFG.buySupplies and not Job.is("money", "craft") and due("shop", 240) then Story.shop() return end
	if due("upgrade", 4) then Story.upgrade() end
	if due("audit", 120) then Story.audit() end
	-- The six being levelled stay the six.
	if Job.is("team") then if Engine.alive() and not Story.scouting and due("gear", 600) then Story.gear() end return end
	if not CFG.autoTeam then S.teamKey, Story.keepers, Story.recruit = nil, nil, nil return end
	if Story.bossing() then return end
	-- The six picked for Victrious are not the six for everything else.
	if Story.bossSet then Story.bossSet, S.teamKey, S.teamAt = nil, nil, 0; dueAt["team-check"] = nil end
	if S.autoCatch and not Story.scouting and not Job.on() and due("scout", 600) then Story.scout() end
	if S.autoCatch and Engine.alive() and not Story.scouting and due("fit", 600) then Story.fit() end
	if Engine.alive() and not Story.scouting and due("gear", 600) then Story.gear() end
	if due("team-check", 60) then
		local count, sum = owned()
		S.owned = count
		local key = count .. ":" .. math.floor(sum / 8) .. ":" .. tostring(Story.rival()) .. (Story.hunting() and Story.sleeper() and ":sleep" or "") .. (Story.melder() and ":meld" or "")
		if count > 1 and key ~= S.teamKey and os.clock() > (S.teamAt or 0) then
			S.teamKey, S.teamAt = key, os.clock() + 600
			bestTeam()
		end
	end
end

-- ---------------------------------------------------------------- grind step
local function grindTick(root, questPatch)
	local _, able = partyHealth()
	if not able then stopWalk() setStatus("Whole party fainted: heal first") return true end
	if questPatch then S.patch = questPatch
	elseif not S.patch or not S.patch:IsDescendantOf(workspace) or due("patch", 25) then S.patch = findPatch(root) end
	if S.autoLead then leadTick(S.patch) if S.leading then return true end end
	if not S.patch then
		stopWalk()
		setStatus("No tall grass nearby: travel to a route")
		-- Every patch set aside is worse than trying one again.
		if S.badPatch and next(S.badPatch) and due("patch-clear", 60) then S.badPatch = nil end
		return true
	end
	local goal, shaking = patchGoal(S.patch, root)
	local info = patchInfo(S.patch)
	setStatus(string.format("%s%s", shaking and "Heading for shaking grass" or "Searching the grass", info and string.format(" (Lv %d-%d)", info.MinLevel, info.MaxLevel) or ""))
	local now = os.clock()
	if shaking then Sweep.dry = nil
	elseif not Sweep.dry or Sweep.dry.patch ~= S.patch or now - Sweep.dry.seen > 5 then Sweep.dry = { patch = S.patch, at = now, seen = now }
	else Sweep.dry.seen = now end
	if shaking and Sweep.at(root, goal) then return true end
	local there = walkTo(goal, 1.5, 60)
	if there then S.roam = nil; Sweep.lost = 0 end
	-- The 90 s count from the patch, not from the far end of the route.
	if Sweep.dry and not Sweep.dry.here then
		if there == nil and ((goal - root.Position) * FLAT).Magnitude > 60 then Sweep.dry.at = now else Sweep.dry.here = true end
	end
	local vines = there == false and Story.behindVines(root.Position, goal)
	if there == false and not vines and (Sweep.lost or 0) < 3 then
		-- One spot out of reach says nothing about the rest: a whole Lv 24-26 patch was dropped for a Lv 14-16 one (live 16:58:40).
		Sweep.lost, S.roam = (Sweep.lost or 0) + 1, nil
		if shaking then Sweep.bad[Sweep.key(goal)] = now + 60 end
		return true
	end
	if there == false or Sweep.dry and now - Sweep.dry.at > 90 then
		if there ~= false then Log.info("no shaking grass here for 90 s: trying another patch") end
		Sweep.dry, Sweep.lost = nil, 0
		S.badPatch = S.badPatch or setmetatable({}, { __mode = "k" })
		S.badPatch[S.patch] = now + (there == false and 600 or 180)
		local id = there == false and S.patch:GetAttribute("GrassSpawnId")
		if type(id) == "string" then
			Story.shutGrass[id] = { till = now + (vines and 7200 or 600), cut = Story.canCut() }
			Log.info(string.format("grass %s set aside for %ds: %s", id, vines and 7200 or 600, vines and "vines need Cut from Gym 1" or "no way there"))
		end
		S.patch, S.roam = nil, nil
	end
	return true
end

-- ---------------------------------------------------------------- quests and story
-- The game already works out where each quest wants you (2027 QuestMarkers.listTargets).
-- This walks there and does what a player would: enter the gate, press the shown prompt,
-- fight, catch or craft. Another server is a real teleport: Trip carries it over.
local shownPrompts = {}
do
	local Prompts = game:GetService("ProximityPromptService")
	S.conns[#S.conns + 1] = Prompts.PromptShown:Connect(function(prompt) shownPrompts[prompt] = true end)
	S.conns[#S.conns + 1] = Prompts.PromptHidden:Connect(function(prompt) shownPrompts[prompt] = nil end)
end
function Story.prompts()
	local out = {}
	for prompt in shownPrompts do if prompt.Enabled and prompt:IsDescendantOf(workspace) then out[#out + 1] = prompt end end
	return out
end
function Story.prompt(pos, reach)
	local best, near = nil, reach
	for prompt in shownPrompts do
		if prompt.ObjectText == "Vines" and not Story.canCut() then continue end
		if not prompt.Enabled or not prompt:IsDescendantOf(workspace) then continue end
		local parent = prompt.Parent
		local at = parent:IsA("Attachment") and parent.WorldPosition or positionOf(parent)
		local d = at and (at - pos).Magnitude
		if d and d < near and not B.risky(prompt.ActionText .. " " .. prompt.ObjectText) then best, near = prompt, d end
	end
	return best
end
-- The game hides a prompt that is off screen: pressed against the Gym 1 vines the Cut prompt was gone
-- (live 16:18:51), and it hangs in a part, so it is taken from the target itself while in reach.
function Story.promptIn(target, root)
	if not target.reach then return nil end
	for _, prompt in ipairs(target.Adornee:GetDescendants()) do
		if prompt:IsA("ProximityPrompt") and prompt.Enabled and not B.risky(prompt.ActionText .. " " .. prompt.ObjectText) then
			if prompt.ObjectText == "Vines" and not Story.canCut() then continue end
			local parent = prompt.Parent
			local at = parent:IsA("Attachment") and parent.WorldPosition or positionOf(parent)
			if at and (at - root.Position).Magnitude < prompt.MaxActivationDistance - 2 then return prompt end
		end
	end
	return nil
end
function Story.map() return lib("PlayerMap").findId(LP) or RS:GetAttribute("ServerMapId") end
function Story.route(name) return name and lib("Sheets").Routes[name] or nil end
-- Another host place means a real teleport to another server.
function Story.sameServer(name)
	local here, there = Story.route(Story.map()), Story.route(name)
	-- Right after joining the map is still unknown and only the server's name is there ("ForestArea", live 2026-12-24 05:59:26):
	-- that counted as another server and every arrival used up a server change.
	return there ~= nil and (here and here.HostPlaceName or Story.map()) == there.HostPlaceName
end
function Story.skip(key, seconds, why)
	Story.bad[key] = os.clock() + seconds
	local quest = Story.main and Story.cache and Story.cache.Key == key and Story.cache.Marker.trackerQuestId
	if quest and seconds >= 120 then Story.stuck = { job = "job:" .. tostring(quest), till = os.clock() + seconds } end
	if Story.focused and string.sub(key, 1, 4) == "map:" then Story.bad["focus:" .. Story.focused] = os.clock() + seconds end
	Story.cache, Story.key = nil, nil
	stopWalk()
	Log.info(string.format("goal %s set aside for %ds: %s", key, seconds, why))
end
-- 3543 GameInfo.Eleon.MaxLevel: nothing gets stronger by levels after this. Live 18:47 to 19:50 it "trained" at the cap.
Story.cap = 45
function Story.train(level, why, foe)
	if level <= Story.trainTo then return end
	local capped = leadLevel() >= Story.cap
	Story.trainTo, Story.trainUntil, Story.trainFoe = level, os.clock() + (capped and 480 or 2400), foe
	if capped then Log.info("at the level cap, better gear and team instead: " .. why) return end
	Log.info(string.format("training to Lv %d: %s", level, why))
end
function Story.npcLevel(id)
	local ok, top = pcall(function()
		local Party, level = lib("NpcParty"), 0
		if not Party.isTrainer(id) then return nil end
		for _, member in ipairs(Party.findParty(Party.getPartyIdForNpc(id)) or {}) do level = math.max(level, tonumber(member.Row.Level) or 0) end
		return level > 0 and level or nil
	end)
	return ok and top or nil
end
-- A whole party decides a trainer fight: three Lv 17s lost to five Lv 13s (live 20:10:18).
-- Plays the fight out before it is taken: my team, healed, against the trainer's real one.
-- Nil until the engine has answered; asked again when the team changes.
function Story.odds(id)
	if not B.party(id) then return nil end
	local records, marks = {}, {}
	local inv = inventory()
	for slot, record in party() do
		local own = inv:GetPartySlotEleonId(slot)
		if type(own) == "string" then
			records[own] = record
			local names = {}
			for _, skill in record.Skills or {} do names[#names + 1] = tostring(skill.Name) end
			marks[#marks + 1] = own .. tostring(record.Name) .. record.Level .. table.concat(names, "/") .. tostring(record.HeldItem)
		end
	end
	table.sort(marks)
	local key, known = table.concat(marks, ",") .. (B.lineups()[id] and "+seen" or ""), Story.book2[id]
	if known and known.key == key then return known.win and known or nil end
	if Story.asking then return nil end
	Story.asking = true
	spawnGame(function()
		local entry = { key = key, rough = not Engine.alive() }
		local ok, err = pcall(function()
			local req, ids = B.fight(records, id)
			local answer, why = nil, "no request"
			if req then answer, why = Engine.ask(req, 900) end
			if not answer then if due("odds-miss", 60) then Log.warn("odds: " .. tostring(why)) end entry = nil return end
			entry.win, entry.left, entry.lead = answer.win or 0, answer.left or 0, ids[answer.best]
			Log.info(string.format("odds %s win=%.2f alive=%.1f of %d lead=%s", id, entry.win, entry.left, #ids, tostring(records[entry.lead] and records[entry.lead].Name)))
		end)
		Story.asking = false
		if ok then Story.book2[id] = entry elseif due("odds-error", 60) then Log.err("odds", err) end
	end)
	return nil
end
-- The lead the simulated fight did best with goes first.
function Story.fightLead(id)
	local odds, inv = Story.book2[id], inventory()
	if not CFG.autoTeam or not odds or not odds.lead or Story.hold() or not due("fight-lead", 15) or inv:GetPartySlotEleonId(1) == odds.lead then return end
	for slot = 2, 6 do
		if inv:GetPartySlotEleonId(slot) == odds.lead then
			local done, why = request("PC_SWAP_PARTY_SLOTS", 1, slot)
			Log.info(string.format("lead for %s: slot %d -> 1 ok=%s %s", id, slot, tostring(done), tostring(why)))
			return
		end
	end
end
function Story.outmatched(id)
	local odds = Story.odds(id)
	-- The built-in search plays its fights out less well than it plays the real one: 54 wins said, 65 won (bench_brain.py).
	if odds then return odds.win < (odds.rough and 0.45 or 0.6) end
	local ok, theirs = pcall(function()
		local Party, sum = lib("NpcParty"), 0
		for _, member in ipairs(Party.findParty(Party.getPartyIdForNpc(id)) or {}) do sum = sum + (tonumber(member.Row.Level) or 0) ^ 2 end
		return sum
	end)
	local mine = 0
	for _, record in party() do mine = mine + (record.Level or 1) ^ 2 end
	return ok and mine > 0 and theirs > mine * 1.1
end
function Story.topLevel() return leadLevel() end
-- For walking past: every level gained asks for new odds, and until they came a Lv 28 team counted as beatable
-- (live 2026-12-23 13:21:46 and 13:24:11). Keep the last answer, and with none expect to lose a close fight.
function Story.loses(id)
	if not Story.mayFight(id) then return true end
	local odds = Story.odds(id) or Story.book2[id]
	if odds and odds.win then return odds.win < (odds.rough and 0.65 or 0.8) end
	return Story.outmatched(id) or (Story.npcLevel(id) or 0) >= leadLevel() - 3
end
-- ---------------------------------------------------------------- scout
-- Looks at the next hard fight, finds the weak place in the team and picks the Eleon that would fix it: one from
-- the box, or one that lives in the grass here. Everything is measured by playing the real fight in the engine.
-- The trainer the story waits for, else the last one who beat us, else the hardest one here.
function Story.rival()
	for _, part in ipairs(Story.need and Story.need.foes or {}) do if B.party(part) then return part end end
	local last = Story.beatenBy
	if last and B.party(last) and Story.unbeaten(last) then return last end
	local best, worst = nil, 0.8
	for id, odds in Story.book2 do
		if odds.win and odds.win < worst and (Story.npcLevel(id) or 999) <= leadLevel() + 8 and Story.unbeaten(id) then best, worst = id, odds.win end
	end
	return best
end
function Story.unbeaten(id)
	local ok, state = pcall(function() return lib("Rematch").getState(id) end)
	return ok and state == "undefeated"
end
-- What a species has become by this level when it is simply trained: no items, no merges, no choices.
function Story.grown(species, level)
	for _ = 1, 3 do
		local options = lib("Evolution").optionsOf(species) or {}
		local option = #options == 1 and options[1]
		local at = option and tonumber(option.Level)
		if not at or at > level or option.Item or option.Absorbs or option.Gender then break end
		species = option.Target
	end
	return species
end
-- That form at that level with the four moves it would end up with.
function Story.prospect(species, level)
	local form = Story.grown(species, level)
	local mon = B.wildMon(form, level, 15)
	if not mon then return nil end
	local worth = {}
	for i, name in ipairs(mon.skills) do
		local skill = B.skillRow(name) or {}
		worth[name] = (tonumber(skill.power) or 0) * math.min(1, (tonumber(skill.acc) or 100) / 100) * (table.find(mon.types, skill.type) and 1.5 or 1)
			* (skill.cat == "Magical" and mon.st[3] or mon.st[1]) - i * 0.001
	end
	table.sort(mon.skills, function(a, b) return worth[a] > worth[b] end)
	for i = #mon.skills, 5, -1 do table.remove(mon.skills, i) end
	mon.known, mon.pp = #mon.skills, nil
	return mon, form
end
-- Every species in grass we may fast travel to on this server: { species = { route, chance } }.
function Story.finds(level, least)
	local out, open = {}, {}
	local night = Lighting.ClockTime < 6 or Lighting.ClockTime >= 18
	for _, grass in lib("Sheets").GrassSpawns or {} do
		if (tonumber(grass.MaxLevel) or 0) >= level - SCOUT.behind then
			for _, route in grass.RouteName or {} do
				if open[route] == nil then
					local ok, allowed = pcall(lib("MapAccess").canFastTravel, playerData(), route)
					open[route] = route == Story.map() or ok and allowed and Story.open(route) and Story.sameServer(route) or false
				end
				for species, chance in open[route] and (night and grass.EleonChancesNight and next(grass.EleonChancesNight) and grass.EleonChancesNight or grass.EleonChances) or {} do
					chance = tonumber(chance) or 0
					if chance >= least and chance > (out[species] and out[species].chance or 0) then out[species] = { route = route, chance = chance } end
				end
			end
		end
	end
	return out
end
function Story.plates()
	local sum = 0
	for name, count in bag() do if string.find(name, "plate$") then sum = sum + count end end
	return sum
end
-- The recruit from the box that is being brought up to the team's level.
function Story.saveDraft()
	local quest = Story.draftFor and Story.fightQuest and Story.fightQuest[Story.draftFor] or ""
	local text = Story.draft and table.concat({ tostring(LP.UserId), Story.draft, tostring(Story.draftLevel), Story.draftFor or "", quest }, "|") or ""
	if CFG.draft ~= text then CFG.draft = text; saveConfig() end
end
function Story.trainee(inv)
	-- A reload forgot the newcomer and put it back in the box (live 16:39:10).
	if not Story.draftRead then
		Story.draftRead = true
		local saved = string.split(CFG.draft, "|")
		if #saved == 5 and saved[1] == tostring(LP.UserId) and not Story.draft then
			Story.draft, Story.draftLevel, Story.draftAt = saved[2], tonumber(saved[3]) or 0, os.clock()
			if saved[4] ~= "" then
				Story.draftFor = saved[4]
				if saved[5] ~= "" then Story.fightQuest = Story.fightQuest or {}; Story.fightQuest[saved[4]] = saved[5] end
			end
		end
	end
	local id = Story.draft
	local record = id and inv.EleonsData[id]
	if not record or not lib("Available").canUse(record) or record.Level >= (Story.draftLevel or 0) then
		-- Ready: ask again how the fight it was picked for stands now.
		if Story.draftFor then Story.trainTo, Story.draftFor = 0, nil end
		if id then Story.draft = nil; Story.saveDraft() end
		return nil
	end
	return id
end
-- True while the newcomer picked for one hard fight still needs levels; that fight waits, an hour at most.
function Story.drilling()
	local inv = inventory()
	if not inv or not Story.draftFor or not S.autoGrow or not CFG.autoTeam or os.clock() - (Story.draftAt or 0) > 3600 then return false end
	if Story.trainee(inv) == nil then return false end
	-- Asked again with every level: once the fight is good enough the rest of the training can wait.
	local odds = Story.odds(Story.draftFor)
	if odds and odds.win >= SCOUT.enough then
		Log.info(string.format("ready for %s: win=%.2f", Story.draftFor, odds.win))
		Story.trainTo, Story.draftFor = 0, nil
		Story.saveDraft()
		return false
	end
	return true
end
function Story.recruitHere()
	local recruit = Story.recruit
	if not recruit or Story.plates() == 0 then return false end
	return recruit.route == Story.map()
end
function Story.scout()
	local rival, inv = Story.rival(), inventory()
	-- Finish one search or one trainee before looking for the next.
	-- The one in training counts as grown below, so only a clearly better one takes its place. Before, one trainee
	-- blocked every search until it was done: live 20:06 to 20:13 a caught Incense waited in the box for that.
	if Story.scouting or Story.recruiting() then return end
	dueAt.scout = os.clock() + 30
	if not rival or not inv or not Engine.alive() or not lib("Evolution") then return end
	local records, levels, inParty, forms = {}, {}, {}, {}
	for slot, record in party() do
		local id = inv:GetPartySlotEleonId(slot)
		if type(id) == "string" then records[id], inParty[id] = record, true; levels[#levels + 1] = record.Level end
	end
	if #levels < 2 then return end
	dueAt.scout = os.clock() + 600
	table.sort(levels)
	local level = levels[math.ceil(#levels / 2)]
	for _, record in records do forms[Story.grown(record.Name, level)] = true end
	local options = {}
	local function add(species, option)
		local mon, form = Story.prospect(species, level)
		if mon and not forms[form] and not (options[form] and options[form].id) then
			option.species, option.form, option.mon = species, form, mon
			mon.id, options[form] = "new:" .. form, option
		end
	end
	for id, record in inv.EleonsData do
		if type(id) == "string" and type(record) == "table" and record.Name and not inParty[id] and record.Level >= level - SCOUT.box and lib("Available").canUse(record) then add(record.Name, { id = id }) end
	end
	if Story.plates() > 0 then
		for species, find in Story.finds(level, 8) do
			if os.clock() > (Story.bad["recruit:" .. species] or 0) then add(species, find) end
		end
	end
	Story.scouting = true
	spawnGame(function()
		local ok, err = pcall(function()
			local req, ids = B.fight(records, rival)
			if not req then return end
			local mine = req.me.mons
			local pupil = Story.trainee(inv)
			local at = pupil and table.find(ids, pupil)
			if at and records[pupil].Level < level then
				local grown = Story.prospect(records[pupil].Name, level)
				if grown then grown.id, grown.hp, mine[at] = mine[at].id, grown.max, grown end
			end
			local function play(place, mon)
				local mons = table.clone(mine)
				if place then mons[place] = mon end
				local ask = B.finish({ kind = "replace", foeGreedy = 0.25, me = { active = 0, mons = mons }, foe = req.foe, options = {}, skills = {} })
				for i = 1, #mons do ask.options[i] = { key = i, swap = i - 1 } end
				local answer, why = Engine.ask(ask, 600)
				if not answer then error("engine: " .. tostring(why), 0) end
				return answer.win or 0
			end
			-- One against one with each of theirs: who is the weakest of ours, which newcomers look best.
			local team = { kind = "team", mons = table.clone(mine), pool = req.foe.mons, skills = {}, chart = req.chart }
			local list = {}
			for _, option in options do list[#list + 1] = option; team.mons[#team.mons + 1] = option.mon end
			team.size = #team.mons
			for _, side in ipairs({ team.mons, team.pool }) do for _, mon in ipairs(side) do for _, name in ipairs(mon.skills) do team.skills[name] = team.skills[name] or B.skillRow(name) end end end
			local ranked, why = Engine.ask(team, 1000)
			if not ranked then error("engine: " .. tostring(why), 0) end
			local weak, second, tries, hold = nil, nil, {}, Story.hold()
			for i = #ranked.order, 1, -1 do
				local at = ranked.order[i] + 1
				if at <= #mine and ids[at] ~= hold then if not weak then weak = at elseif not second then second = at end end
			end
			for _, index in ipairs(ranked.order) do
				if index + 1 > #mine and #tries < SCOUT.tries then tries[#tries + 1] = list[index + 1 - #mine] end
			end
			local now = play()
			local place, best, bestWin, bestValue, bestSpot = #mine < 6 and #mine + 1 or weak, nil, now, now, nil
			bestSpot = place
			local names = {}
			for i, id in ipairs(ids) do names[i] = records[id].Name end
			local clash = Story.clash(names)
			if now < SCOUT.enough and place then
				for _, option in ipairs(tries) do
					-- One on one the weakest is not always the one this fight can spare: try the second weakest too.
					local win, spot = play(place, option.mon), place
					if #mine >= 6 and second then
						local other = play(second, option.mon)
						if other > win then win, spot = other, second end
					end
					-- A third of one type has to earn its place: it helps here and hurts everywhere else.
					local after = table.clone(names)
					after[spot] = option.form
					-- One already owned is worth a little more than one still to be caught.
					local value = win + (option.id and 0.03 or 0) - 0.05 * math.max(0, Story.clash(after) - clash)
					if value > bestValue then best, bestWin, bestValue, bestSpot = option, win, value, spot end
				end
			end
			-- Changing the one in training throws its levels away: live 20:27 and 20:38 Toad, Spider, Toad for 8 points.
			if best and bestValue - now < (at and 0.2 or SCOUT.gain) then best = nil end
			local out = bestSpot and mine[bestSpot] and records[ids[bestSpot]] and records[ids[bestSpot]].Name or "an empty place"
			S.scoutNote = string.format("%d%% to beat %s", math.floor(now * 100 + 0.5), rival)
			Log.info(string.format("scout %s win=%.2f weakest=%s tried=%d pick=%s from=%s win then=%.2f", rival, now, tostring(out), #tries,
				best and best.species .. (best.form ~= best.species and ">" .. best.form or "") or "none", best and (best.id and "box" or best.route) or "-", bestWin))
			Story.recruit = nil
			if not best then return end
			S.scoutNote = S.scoutNote .. string.format(", %d%% with %s", math.floor(math.min(1, bestWin) * 100 + 0.5), best.form)
			if best.id then
				Story.draft, Story.draftLevel, Story.draftFor, Story.draftAt = best.id, level - 1, now < 0.85 and rival or nil, os.clock()
				Story.saveDraft()
				S.teamKey, S.teamAt, dueAt["team-check"] = nil, 0, nil
			else
				Story.recruit = { species = best.species, route = best.route, rival = rival, win = now, spent = 0 }
				S.patch, Story.cache = nil, nil
			end
		end)
		Story.scouting = false
		if not ok and due("scout-error", 300) then Log.warn("scout: " .. tostring(err)) end
	end)
end
-- Which species here deserve a place in the team at all, not only against the next trainer. Met by chance they are
-- caught, one waiting in the box is brought up, and one that is far better than our weakest is looked for.
function Story.fit()
	local inv, chart = inventory(), lib("Data").getEleonTypesData()
	if not inv or not lib("Evolution") then return end
	local req = { kind = "team", mons = {}, pool = Story.pool(Story.rival()), skills = {}, chart = chart }
	local levels, names, slots, rows, taken = {}, {}, {}, {}, {}
	for slot, record in party() do levels[#levels + 1], slots[inv:GetPartySlotEleonId(slot) or slot] = record.Level, true end
	if #levels < 2 then return end
	table.sort(levels)
	local level = levels[math.ceil(#levels / 2)]
	local function add(mon, row)
		mon.hp = mon.max
		req.mons[#req.mons + 1], rows[#rows + 1] = mon, row
	end
	for _, record in party() do
		local mon = B.ownMon(record)
		if mon then names[#names + 1] = record.Name; taken[Story.grown(record.Name, level)] = true; add(mon, { mine = #names }) end
	end
	for id, record in inv.EleonsData do
		if type(id) == "string" and type(record) == "table" and record.Name and not slots[id] and record.Level >= level - SCOUT.box and lib("Available").canUse(record) then
			local mon, form = Story.prospect(record.Name, level)
			if mon and not taken[form] then taken[form] = true; add(mon, { id = id, species = record.Name, form = form }) end
		end
	end
	for species, find in Story.finds(level, 0) do
		local mon, form = Story.prospect(species, level)
		if mon and not taken[form] then add(mon, { species = species, form = form, route = find.route, chance = find.chance }) end
	end
	for _, list in ipairs({ req.mons, req.pool }) do for _, mon in ipairs(list) do for _, name in ipairs(mon.skills) do req.skills[name] = req.skills[name] or B.skillRow(name) end end end
	req.size = #req.mons
	Story.scouting = true
	spawnGame(function()
		local ok, err = pcall(function()
			local answer, why = Engine.ask(req, 1000)
			if not answer then error("engine: " .. tostring(why), 0) end
			for i, index in ipairs(answer.order) do rows[index + 1].score = answer.scores[i] or 0 end
			local weak
			for _, row in ipairs(rows) do if row.mine and (not weak or row.score < weak.score) then weak = row end end
			if not weak then return end
			local clash, keepers, text, box, wild = Story.clash(names), {}, {}, nil, nil
			for _, row in ipairs(rows) do
				if not row.mine then
					local after = table.clone(names)
					after[#names < 6 and #names + 1 or weak.mine] = row.form
					row.gain = row.score - weak.score - 0.05 * math.max(0, Story.clash(after) - clash)
					if row.gain >= SCOUT.fit then
						if row.id then
							if not box or row.gain > box.gain then box = row end
						else
							keepers[row.species] = row.gain
							text[#text + 1] = string.format("%s+%.2f", row.species, row.gain)
							if row.chance >= 8 and row.gain >= SCOUT.seek and os.clock() > (Story.bad["recruit:" .. row.species] or 0) and (not wild or row.gain > wild.gain) then wild = row end
						end
					end
				end
			end
			table.sort(text)
			Story.keepers, Story.keepLevel = keepers, level - SCOUT.box
			Log.info(string.format("fit weakest=%s %.2f worth catching=%s box=%s", names[weak.mine], weak.score, #text > 0 and table.concat(text, ",") or "none", box and box.species or "none"))
			if Story.trainee(inv) or Story.recruit then return end
			if box then
				Story.draft, Story.draftLevel = box.id, level - 1
				Story.saveDraft()
				S.teamKey, S.teamAt, dueAt["team-check"] = nil, 0, nil
			elseif wild and Story.plates() > 0 then
				-- Half the time a recruit against a certain trainer gets.
				Story.recruit = { species = wild.species, route = wild.route, win = 1, spent = SCOUT.hunt / 2 }
				S.patch, Story.cache = nil, nil
			end
		end)
		Story.scouting = false
		if not ok and due("fit-error", 300) then Log.warn("fit: " .. tostring(err)) end
	end)
end
-- A wild Eleon met by chance that deserves a place. The last plates stay for the one we look for.
function Story.keeper(view)
	local level = view.Seen and view.Seen.Level or view.Level
	return Story.keepers ~= nil and Story.keepers[view.Species or view.Seen and view.Seen.Species] ~= nil and (tonumber(level) or 0) >= Story.keepLevel
		and S.autoGrow and not (Story.need and Story.need.noBag) and Story.plates() > SCOUT.spare
end
-- True while the hunt for a recruit owns the free time: side goals wait, the main story does not.
function Story.recruiting()
	local recruit = Story.recruit
	if not recruit then return false end
	if recruit.spent > SCOUT.hunt then
		Story.bad["recruit:" .. recruit.species] = os.clock() + SCOUT.rest
		Log.info("recruit " .. recruit.species .. " set aside: not found in time")
		Story.recruit, S.patch = nil, nil
		return false
	end
	return S.autoGrow and CFG.autoTeam and S.autoCatch and Story.plates() > 0
end
function Story.toRecruit()
	local recruit, now = Story.recruit, os.clock()
	-- Only time really spent looking counts, not the time the story took.
	recruit.spent, recruit.at = recruit.spent + math.min(1, now - (recruit.at or now)), now
	if recruit.route == Story.map() or not due("recruit-route", 60) then return false end
	if not Story.travel(recruit.route, "recruit " .. recruit.species) then return false end
	-- The quest that is stuck elsewhere would pull straight back: once a minute, live 16:15-16:19.
	local stuck = Story.stuck
	if stuck and stuck.till > now then Story.bad[stuck.job] = stuck.till end
	return true
end
function Story.ended(won, battle)
	Job.dueled(won, battle)
	if won then
		Story.lost = 0
		if battle.trainer and Story.key == "npc:Victrious:" and CFG.bossLog ~= "" then CFG.bossLog = ""; saveConfig() end
		return
	end
	Story.lostAt = battle.credits
	if Story.sinking() then return end
	if not battle.trainer or not S.autoStory then return end
	-- Losing to Victrious is part of the plan: no training for it.
	if (Story.hunting() or Job.on()) and Story.key == "npc:Victrious:" then Story.bossLost() return end
	Story.lost = (Story.lost or 0) + 1
	Story.train(leadLevel() + math.min(3, 1 + Story.lost), "lost a trainer battle", Story.beatenBy)
	-- A trainer nobody asked for can wait: a loss also throws us out to the Lobby (live 2026-12-24 06:06 and 06:09).
	if Story.key then Story.skip(Story.key, string.sub(Story.key, 1, 8) == "trainer:" and 1800 or 60, "lost the battle") end
	-- The teleport follows within seconds: write it down now or it is forgotten on arrival.
	Trip.save()
end
-- A gym puzzle that is open (3753 started/completed tags) forgets every flower when the player leaves the gym:
-- live 16:25:01 one trip wiped Pink, Red, Purple and Orange. Stay until it is done, half an hour at most.
function Story.inPuzzle()
	if Story.puzzleSeen and os.clock() - Story.puzzleSeen < 1 then return Story.puzzleOpen end
	Story.puzzleSeen, Story.puzzleOpen = os.clock(), false
	local ok, open = pcall(function()
		local Puzzles, Rules, map, data = lib("Puzzles"), lib("PuzzleRules"), Story.map(), playerData()
		if not Puzzles or not Rules then return false end
		for _, puzzle in Puzzles.list() do
			if puzzle.MapName == map and lib("Tags").GetAnyTag(data, Rules.startedTag(puzzle)) and not lib("Tags").GetAnyTag(data, Rules.completedTag(puzzle)) then return true end
		end
		return false
	end)
	if not ok or not open or not select(2, partyHealth()) then Story.puzzleFrom = nil return false end
	if not Story.puzzleFrom then Story.puzzleFrom = os.clock(); Log.info("gym puzzle open: staying until it is done") end
	Story.puzzleOpen = os.clock() - Story.puzzleFrom < 1800
	return Story.puzzleOpen
end
-- Route Survival (2168, 3842). A1_Survival (3122) is the last main quest of this build: be in Bloombright Ruins, start
-- a solo run (one READY request), take the free focus, reach rank 3 and take that card. A rank is 5 points and a
-- wild win gives 3, so ordinary grass fights do it. Leaving the route ends the run.
Story.RUIN = "G1_2_Forest"
function Story.surviving() return S.autoStory and (Story.survival == true and Story.map() == Story.RUIN or Story.running()) == true end
-- Rarer finds first; experience is worth nothing at the level cap.
Story.CARDS = { Shiny = 9, Mythical = 8, Legendary = 7, Rare = 6, HiddenPassive = 5, Material = 4, Activation = 3.5, Xp = 3, Euphoria = 3, AmbushRepel = 2, Energy = 2, Merchant = 1 }
-- The rarity a hunt for one Eleon looks for; for an evolution that of the form it catches first.
function Story.huntRarity()
	local stage = Story.stage()
	if stage.route then return stage.kind end
	local info = lib("Data").findEleon(stage.need and next(stage.need.catch) or CFG.huntFor)
	return info and info.rarity
end
function Story.card(vote)
	local best, bestValue = nil, -1
	for _, option in ipairs(vote.Options or {}) do
		local kind = option.Kind == "Boost" and option.Boost or option.Kind == "Party" and option.Effect and option.Effect.Kind or option.Kind
		local value = (kind == "Heal" or kind == "Revive") and (partyHealth() < 60 and 10 or 1.5) or Story.CARDS[kind] or 0.5
		if option.CanApply == false then value = 0 end
		-- On a hunt these go before everything (user, 2026-12-29); only a team about to lose the run is healed first. Alone the
		-- hidden passive card is offered three times a run at most (3842 calculatePartyCap), so the others still get their turn.
		if Story.hunting() and option.CanApply ~= false then
			if (kind == "Heal" or kind == "Revive") and partyHealth() < 30 then value = 20
			elseif Story.HUNTCARDS[kind] then
				value = kind ~= "HiddenPassive" and (Story.stage().kind == kind or kind == "Shiny" and CFG.shinyOnly and not S.autoHunt) and 14 or Story.HUNTCARDS[kind]
			end
			-- 3082: each one adds half to the odds of a hidden passive. Hunting for one, nothing comes before it.
			if kind == "HiddenPassive" and Story.sifting() then value = 30 end
			-- After healing a team about to lose, before every other boost.
			if kind == "Shiny" and Story.shinyHunt() then value = 16 end
			-- One picked Eleon: the boost of another rarity only brings Eleons nobody asked for. The first card is also the focus
			-- (3842 createFocusOptions, createOptions): it takes one of the places in every later vote until it is full, so a
			-- Mythical focus on a Morfur hunt cost five picks (session 1E7E40DB, 2026-12-30). Its own rarity first, then Shiny.
			if S.autoHunt and (kind == "Mythical" or kind == "Legendary" or kind == "Rare") then value = Story.huntRarity() == kind and 14 or 0.3 end
		end
		if value > bestValue then best, bestValue = option, value end
	end
	return best
end
function Story.survive()
	local data, State = playerData(), lib("QuestState")
	if not data or not State then return end
	local mine = State.findInstance(data, "A1_Survival")
	Story.survival = mine ~= nil and not mine.completed and not mine.failed and CFG.playStory and not Job.on()
	-- The run goes on after the quest, and an open card vote holds the battle results (2379): keep picking.
	if not Story.surviving() and not Story.wantRun and not due("survival-idle", Story.run and 3 or 10) then return end
	local handle = node("ROUTE_RANK_STATE_REQUEST")
	if not handle then return end
	-- The answer is the run itself, so not through request(), which only says yes or no.
	local late = false
	local ok, run = pcall(function()
		local call = handle:request()
		call:Timeout(10, function() late = true end)
		return call:Wait()
	end)
	identity(2)
	if not ok or late or type(run) ~= "table" then
		Story.run = nil
		if Story.surviving() and due("survival-none", 60) then Log.warn("survival: no run offered here: " .. tostring(late and "timed out" or run)) end
		return
	end
	if not Story.run or Story.run.Started ~= run.Started or Story.run.Rank ~= run.Rank then
		Log.info(string.format("survival started=%s rank=%s vote=%s", tostring(run.Started), tostring(run.Rank), tostring(run.Vote ~= nil)))
	end
	if Story.run and Story.run.Started and (not run.Started or Story.run.RunId ~= run.RunId) then Story.runOver(Story.run) end
	Story.run = run
	local function send(name, what, ...)
		local done, why = request(name, ...)
		Log.info(string.format("survival %s ok=%s %s", what, tostring(done), tostring(why)))
		return done
	end
	local vote, extra = run.Vote, run.PendingActivation
	if vote then
		local card = Story.card(vote)
		if card and due("vote:" .. tostring(vote.PullId), 12) then
			send("ROUTE_RANK_VOTE_REQUEST", "card " .. tostring(card.Boost or card.Title or card.Kind), { PullId = vote.PullId, CardId = card.Id })
		end
	elseif extra then
		if due("extra:" .. tostring(extra.ActivationId), 12) then send("ROUTE_RANK_ACTIVATION_REQUEST", "keep " .. tostring(extra.ItemId), { Action = "Store", ActivationId = extra.ActivationId }) end
	elseif not run.Started and (Story.surviving() or Story.wantRun == Story.map()) and worldReady() and partyHealth() >= 75 and due("survival-ready", 20) then
		send("ROUTE_RANK_READY_REQUEST", "ready")
	end
end
-- ---------------------------------------------------------------- rare hunt
-- After the story: Route Survival runs over and over. Its cards raise the odds of Mythical (up to 5 times), Legendary
-- and Shiny (up to 3 times); measured 2026-12-23 21:23, the bonus multiplies, it does not add. Between two runs the
-- plates are made: 3741 puts all four rares at catch rate 20, so one good plate is a few percent and it takes a stock.
Story.GOOD = { A1_T2_Plate = true, A1_T3_Plate = true, A1_Legendary_Plate = true, A1_Mythical_Plate = true, Alphaplate = true, Omegaplate = true }
Story.BEST = table.clone(Story.GOOD); Story.BEST.A1_T1_Plate = true
-- At 1 hit point, per credit: A1_T1 (80, 3 scrap) 0.029 %, Hexaplate (50, 2) 0.027 %, A1_T2 (250, 2) 0.014 %, but a T2 throw
-- catches 1.5 times as often as a T1. So T1 first and T2 once credits allow. A revive costs 113 credits and a loss heals everyone
-- for nothing, so revives are not made for the hunt. A1_T3 needs 8000 credits of workbench first.
function Story.huntBrew(credits)
	local need = Story.stage().need
	if need and need.album ~= "Train" then return { { "Hexaplate", 10, 4 }, { "A1_T1_Plate", 12, 3 }, { "Heal Potion", 3 } } end
	local list = { { "Hexaplate", Story.sleeper() and 3 or 6, 3 }, { "A1_T1_Plate", credits < 2500 and 14 or 8, 3 }, { "Heal Potion", 3 } }
	if credits >= 1000 or (bag().A1_T1_Plate or 0) >= 14 then table.insert(list, credits < 2500 and 3 or 1, { "A1_T2_Plate", 20, 4 }) end
	list[#list + 1] = { "A1_T1_Plate", 20, 3 }
	return list
end
Story.HUNTCARDS = { HiddenPassive = 15, Mythical = 13, Legendary = 12.5, Shiny = 12, Rare = 11 }
Story.tally = { runs = 0, battles = 0, met = 0, caught = 0, rank = 0 }
function Story.hunting()
	if S.autoHunt then return true end
	if Job.on() then return false end
	if not (CFG.rareHunt and S.autoStory and S.autoCatch) then return false end
	if due("hunt-open", 5) then
		local data = playerData()
		local ok, n = pcall(function() return data.attributes.QuestCompletedTimes_A1_Survival end)
		Story.huntOpen = ok and (tonumber(n) or 0) > 0
	end
	return Story.huntOpen == true
end
function Story.running()
	local run = Story.run
	return run ~= nil and run.Started == true and S.autoStory == true and Story.map() == run.RouteId
end
-- What to go for next, in the order the user asked for (2026-12-23): every Legendary route by route, every Mythical, then every
-- species in the grass, then every evolution. With all of it done, runs go on for shinies.
function Story.have(species)
	if caughtBefore(species) then return true end
	return lib("Tags").GetAnyTag(playerData(), "HasEverOwnedEleon_" .. species) == true
end
-- 3006 AllEncounters: species, routes and whether its boss must be beaten first. Read from the game, so new ones join by themselves.
function Story.rares()
	if not Story.rareBook then
		local book = {}
		for name, row in lib("Sheets").AllEncounters or {} do
			local ok, rule = pcall(function() return HttpService:JSONDecode(row.Condition) end)
			local info = lib("Data").findEleon(row.Name or name)
			for _, route in info and row.WhitelistedRoutes or {} do
				book[#book + 1] = { species = row.Name or name, label = tostring(info.displayName or name), rarity = info.rarity, route = route, boss = ok and rule.UnlockOnDefeat == true }
			end
		end
		table.sort(book, function(a, b) return a.route .. a.species < b.route .. b.species end)
		if #book == 0 then return book end -- the sheet is still loading
		Story.rareBook = book
	end
	return Story.rareBook
end
function Story.reach(route)
	if route == Story.map() then return true end
	if not Story.open(route) then return false end
	local ok, allowed = pcall(lib("MapAccess").canFastTravel, playerData(), route)
	return ok and allowed == true
end
-- The route with the most of one rarity still missing; the one we are on wins a tie.
function Story.rareRoute(rarity)
	local left, best, locked = {}, nil, nil
	for _, rare in ipairs(Story.rares()) do
		if rare.rarity == rarity and not Story.have(rare.species) then
			if rare.boss and not lib("Tags").GetAnyTag(playerData(), "HasDefeatedEncounterBoss_" .. rare.species) then locked = rare.label
			elseif os.clock() > (Story.bad["hunt:" .. rare.route] or 0) and Story.reach(rare.route) then
				local row = left[rare.route] or { route = rare.route, n = rare.route == Story.map() and 0.5 or 0, names = {} }
				row.n, row.names[#row.names + 1], left[rare.route] = row.n + 1, rare.label, row
			end
		end
	end
	for _, rare in ipairs(Story.rares()) do
		local row = left[rare.route]
		if row and (not best or row.n > best.n) then best = row end
	end
	return best, locked
end
-- Missing species of the grass, on the route where they show up most at this time of day.
function Story.missing()
	local night, rows, best = Lighting.ClockTime < 6 or Lighting.ClockTime >= 18, {}, nil
	for _, grass in lib("Sheets").GrassSpawns or {} do
		for _, route in type(grass.RouteName) == "table" and grass.RouteName or {} do
			if Story.sameServer(route) and os.clock() > (Story.bad["job:album:" .. route] or 0) and Story.reach(route) then
				for species, chance in night and grass.EleonChancesNight and next(grass.EleonChancesNight) and grass.EleonChancesNight or grass.EleonChances or {} do
					if (tonumber(chance) or 0) > 0 and not Story.have(species) then
						local row = rows[route] or { route = route, sum = route == Story.map() and 5 or 0, n = 0, seek = {} }
						if not row.seek[species] then row.n = row.n + 1 end
						row.sum, row.seek[species], rows[route] = row.sum + tonumber(chance), 1, row
					end
				end
			end
		end
	end
	for _, row in rows do if not best or row.sum > best.sum or row.sum == best.sum and row.route < best.route then best = row end end
	if not best then return nil end
	return { album = "Catch", job = "album:" .. best.route, optional = true, seek = best.seek, catch = table.clone(best.seek), foes = {}, routes = { [best.route] = 1 },
		away = best.route ~= Story.map(), mark = string.format("catch %s: %d missing", best.route, best.n), text = string.format("%d species missing on %s", best.n, tostring((Story.route(best.route) or {}).DisplayName or best.route)) }
end
-- The hardest route whose weakest grass an Eleon of this level can still win in: the most experience for it.
function Story.school(level)
	local top, low = nil, -1
	for _, name in lib("Data").getRouteNames() do
		local levels = Story.wildLevels(name)
		local from = levels and tonumber(levels[1])
		if from and from > low and from <= level and Story.sameServer(name) and Story.reach(name) and os.clock() >= (Story.bad["travel:" .. name] or 0) then top, low = name, from end
	end
	return top
end
-- The one with the sleep move, while it is too weak to stand in front of a rare: live 23:08 it was Lv 26 against Lv 42 and
-- stayed out, and an awake Legendary took 17 plates at under 2% each. Asleep every plate counts 2.5 times.
function Story.tutor()
	local id, level = Story.sleeper()
	if not CFG.autoTeam then return nil end
	if not id or level >= leadLevel() - 10 or os.clock() < (Story.bad["job:album:sleeper"] or 0) then return nil end
	local record, route = inventory().EleonsData[id], Story.school(level)
	if not route then return nil end
	return { album = "Train", job = "album:sleeper", optional = true, seek = {}, catch = {}, foes = {}, lead = id, level = level, routes = { [route] = 1 }, away = route ~= Story.map(),
		mark = "train " .. record.Name .. ": Lv " .. level,
		text = string.format("%s to put rares to sleep (Lv %d of %d)", tostring((lib("Data").findEleon(record.Name) or {}).displayName or record.Name), level, leadLevel() - 10) }
end
-- The owned Eleon closest to a form nobody has had yet. Merges are left out: they use up another Eleon.
function Story.evolve(only, levels)
	local inv, best = inventory(), nil
	for id, record in inv and inv.EleonsData or {} do
		if type(id) == "string" and type(record) == "table" and record.Name and lib("Available").canUse(record) then
			for _, option in lib("Evolution").optionsOf(record.Name) or {} do
				local gap = math.max(0, (tonumber(option.Level) or 0) - record.Level)
				if option.Target and (not only or option.Target == only) and (not levels or gap > 0) and (gap == 0 or CFG.autoTeam) and not option.Absorbs and (option.Gender == nil or option.Gender == record.Gender) and os.clock() > (Story.bad["job:album:" .. option.Target] or 0)
					and (not best or gap < best.gap or gap == best.gap and option.Target < best.target) and (only or not Story.have(option.Target))
					and (not option.Item or (bag()[option.Item] or 0) > 0 or Story.recipes().item[option.Item] or next(Story.droppers(option.Item))) then
					best = { id = id, record = record, item = option.Item, gap = gap, target = option.Target }
				end
			end
		end
	end
	if not best then return nil end
	local need = { album = "Evolve", job = "album:" .. best.target, optional = true, seek = {}, catch = {}, foes = {}, level = best.record.Level, routes = {} }
	if best.gap == 0 and best.item then
		if (bag()[best.item] or 0) > 0 then need.use = { item = best.item, id = best.id }
		elseif Story.recipes().item[best.item] then
			need.plan = Story.planCraft({ { item = best.item, n = 1 } })
			for item in need.plan.missing do
				for from, chance in item ~= "Credits" and Story.droppers(item) or {} do need.seek[from] = (need.seek[from] or 0) + chance end
			end
			-- Nothing to look for and still not to be made: something else first.
			if not next(need.seek) and (need.plan.blocked or next(need.plan.missing) or need.plan.credits + Story.reserve() > (bag().Credits or 0)) then
				Story.bad["job:" .. need.job] = os.clock() + 1800
				return nil
			end
		else for from, chance in Story.droppers(best.item) do need.seek[from] = chance end end
	else need.lead = best.id end
	if next(need.seek) then
		for name in need.seek do
			for _, route in ipairs(lib("RouteInfo").routesWithEleon(name)) do if Story.sameServer(route) and Story.reach(route) then need.routes[route] = (need.routes[route] or 0) + need.seek[name] end end
		end
	else
		local top = Story.school(best.record.Level)
		if top then need.routes[top] = 1 end
	end
	need.away = next(need.routes) ~= nil and not need.routes[Story.map()]
	need.mark = string.format("evolve %s into %s: Lv %d", best.record.Name, best.target, best.record.Level)
	need.text = string.format("evolving %s (Lv %d)", tostring((lib("Data").findEleon(best.record.Name) or {}).displayName or best.record.Name), best.record.Level)
	return need
end
-- ---------------------------------------------------------------- hunt for one species
-- The Hunt page picks a species; everything below only decides where to go for it. Catching, plates, healing,
-- travel and Route Survival are the same code the rare hunt uses.
-- Everything owned plus everything ever caught, so one caught, evolved or traded all count as "got it".
function Story.owned(species)
	local n, inv, stats = 0, inventory(), lib("PlayerStats")
	if not inv or not stats then return nil end -- still loading; a count without it would look like a catch later
	for id, record in inv and inv.EleonsData or {} do if type(id) == "string" and type(record) == "table" and record.Name == species then n = n + 1 end end
	local ok, caught = pcall(function() return playerData().attributes[stats.eleonsEverCaughtAttribute(species)] end)
	return n + (ok and tonumber(caught) or 0)
end
-- What ends the hunt: one more than at its start. With the hidden passive or only shiny, just those count that really are.
function Story.goalCount(species)
	if not CFG.huntHidden and not CFG.huntShiny then return Story.owned(species) end
	local want, inv, n = Story.hiddenOf(species), inventory(), 0
	if not inv then return nil end
	for id, record in inv.EleonsData do
		if type(id) == "string" and type(record) == "table" and record.Name == species and (not CFG.huntHidden or want and record.Passive == want)
			and (not CFG.huntShiny or record.Shiny == true) then n = n + 1 end
	end
	return n
end
function Story.nameOf(species)
	local info = lib("Data").findEleon(species)
	return tostring(info and info.displayName or species)
end
-- route -> chance in its grass now; the second value says it only comes out at the other time of day.
function Story.grassOf(species)
	local night, now, later = Lighting.ClockTime < 6 or Lighting.ClockTime >= 18, {}, {}
	for _, grass in lib("Sheets").GrassSpawns or {} do
		local dark = grass.EleonChancesNight and next(grass.EleonChancesNight) and grass.EleonChancesNight or nil
		local day = tonumber((grass.EleonChances or {})[species]) or 0
		local dusk = dark and (tonumber(dark[species]) or 0) or day
		for _, route in type(grass.RouteName) == "table" and grass.RouteName or {} do
			local chance, other = night and dusk or day, night and day or dusk
			if chance > 0 then now[route] = math.max(now[route] or 0, chance) end
			if other > 0 then later[route] = math.max(later[route] or 0, other) end
		end
	end
	if next(now) then return now, false end
	return later, next(later) ~= nil
end
-- One line for the list: where it comes from.
function Story.sourceText(species)
	local grass, other = Story.grassOf(species)
	local best, most = nil, 0
	for route, chance in grass do if chance > most or chance == most and best and route < best then best, most = route, chance end end
	if best then return string.format("%s%s", tostring((Story.route(best) or {}).DisplayName or best), other and (Lighting.ClockTime < 6 or Lighting.ClockTime >= 18) and ", by day" or other and ", at night" or "") end
	for _, rare in ipairs(Story.rares()) do if rare.species == species then return rare.rarity .. ", Route Survival" end end
	local from, option = lib("Evolution").sourceOf(species)
	if from then return option and option.Absorbs and "Needs a merge" or "Evolves from " .. Story.nameOf(from) end
	return "Not found in the wild"
end
-- What to do next for `species`: a stage for Story.huntTick, or nil and why it cannot be done.
function Story.quarry(species, depth)
	local label, now = Story.nameOf(species), os.clock()
	local grass, other = Story.grassOf(species)
	if next(grass) then
		local routes, locked, any = {}, nil, false
		for route, chance in grass do
			local ok, allowed = pcall(lib("MapAccess").canFastTravel, playerData(), route)
			if route == Story.map() or ok and allowed == true then
				any = true
				if route == Story.map() or now > math.max(Story.bad["travel:" .. route] or 0, Story.bad["cross:" .. route] or 0) then
					-- Another server only when this one has none.
					routes[route] = chance * (Story.sameServer(route) and 1 or 0.01)
				end
			else locked = route end
		end
		-- The cards that make hidden passives and shinies more common exist only in Route Survival: a route that has it wins.
		if CFG.huntHidden or CFG.huntShiny then
			local inRun = {}
			for route, chance in routes do if Story.canRun(route) then inRun[route] = chance end end
			if next(inRun) then routes = inRun end
		end
		if not any then return nil, string.format("%s lives on %s, which you have not unlocked yet", label, tostring((Story.route(locked) or {}).DisplayName or locked)) end
		local best, most = Story.map(), 0
		for route, chance in routes do if chance > most then best, most = route, chance end end
		local text = string.format("%s on %s%s", label, tostring((Story.route(best) or {}).DisplayName or best), other and ", waiting for the time of day it comes out" or "")
		return { kind = "Catch", text = text, need = { album = "Catch", job = "album:hunt", optional = false, seek = { [species] = 1 }, catch = { [species] = true }, foes = {},
			routes = routes, away = routes[Story.map()] == nil, mark = "hunt " .. species .. " " .. best, text = text } }
	end
	for _, rare in ipairs(Story.rares()) do
		if rare.species == species then
			if not Story.survivalDone() then return nil, label .. " only appears in Route Survival. Finish the main story first." end
			if rare.boss and not lib("Tags").GetAnyTag(playerData(), "HasDefeatedEncounterBoss_" .. species) then return nil, "Beat the boss " .. label .. " once first. Then it can be hunted." end
			if not Story.reach(rare.route) then return nil, label .. " lives on a route you have not unlocked yet" end
			return { kind = rare.rarity, route = rare.route, text = string.format("%s on %s", label, tostring((Story.route(rare.route) or {}).DisplayName or rare.route)) }
		end
	end
	local from, option = lib("Evolution").sourceOf(species)
	if not from or (depth or 0) > 3 then return nil, "No known way to find " .. label end
	if option and option.Absorbs then return nil, label .. " needs a merge, which uses up another Eleon. Do that one yourself." end
	if Story.find(from) then
		local need = Story.evolve(species)
		if not need then return nil, "Cannot get what " .. label .. " needs to evolve yet" end
		need.optional = false
		return { kind = "Evolve", need = need, text = need.text }
	end
	local stage, why = Story.quarry(from, (depth or 0) + 1)
	if stage then stage.text = stage.text .. ", to evolve into " .. label end
	return stage, why
end
function Story.survivalDone()
	local ok, n = pcall(function() return playerData().attributes.QuestCompletedTimes_A1_Survival end)
	return ok and (tonumber(n) or 0) > 0
end
-- 3843 ELIGIBLE_ROUTES. Levelling uses only two of them (Job.runs): Route 1 pays too little.
Story.RUNS = { G1_1_Forest_1 = true, G1_2_Forest = true, G1_3_Cave_Boss = true }
function Story.canRun(route) return Story.RUNS[route] == true and Story.survivalDone() end
function Story.huntStage()
	local idle = { kind = "Catch", text = "", need = { album = "Catch", job = "album:hunt", seek = {}, catch = {}, foes = {}, routes = {}, mark = "hunt over", text = "" } }
	if Story.gotIt or (Story.goalCount(CFG.huntFor) or 0) > CFG.huntHad then
		Story.gotIt = nil
		S.stopHunt("Got " .. (CFG.huntShiny and "a shiny " or "") .. Story.nameOf(CFG.huntFor) .. (CFG.huntHidden and " with its hidden passive!" or "!"))
		CFG.huntFor = ""
		saveConfig()
		return idle
	end
	local stage, why = Story.quarry(CFG.huntFor)
	if stage and CFG.huntShiny then
		stage.text = "Shiny " .. stage.text
		if stage.need then stage.need.text = stage.text end
	end
	if stage and CFG.huntHidden then
		stage.text = string.format("%s with %s, %d checked, %s", stage.text, tostring(Story.hiddenOf(CFG.huntFor)), Story.sifted or 0, Story.melder() and "looking with Mind Meld" or "catching to look")
		if not Story.survivalDone() then stage.text = stage.text .. ", Survival opens after the main story" end
		if stage.need then stage.need.text = stage.text end
	end
	if stage then return stage end
	S.stopHunt(why)
	return idle
end
function Story.stage()
	local now = os.clock()
	if Story.stageNow and now - Story.stageAt < 5 then return Story.stageNow end
	Story.stageAt, Story.stageNow = now, Story.stageNow or { kind = "Shiny", text = "" }
	local ok, stage = pcall(function()
		if S.autoHunt then return Story.huntStage() end
		local shut
		-- With only shiny ones wanted there is no missing Legendary to go after.
		for _, rarity in ipairs(CFG.shinyOnly and {} or { "Legendary", "Mythical" }) do
			local best, locked = Story.rareRoute(rarity)
			shut = shut or locked
			local tutor = best and Story.tutor()
			if tutor then return { kind = "Train", need = tutor, text = "training " .. tutor.text } end
			-- Nothing to pay plates with right now: level the one closest to a new form until the chests are back.
			local spare = best and Story.broke and Story.evolve(nil, true)
			if spare then return { kind = "Evolve", need = spare, spare = true, text = spare.text .. " while the chests refill" } end
			if best then
				-- Skunsquire (Lv 34 and up) lives in the Ruins and knows Drowsy Spell: 2.5 times the catch chance for every one after it.
				local route = not Story.sleeper() and Story.reach("G1_2_Forest") and "G1_2_Forest" or best.route
				return { kind = rarity, route = route, text = string.format("%s %s on %s", rarity, table.concat(best.names, ", "), tostring((Story.route(best.route) or {}).DisplayName or best.route)) }
			end
		end
		local need = Story.missing() or Story.evolve()
		if need then return { kind = need.album, need = need, text = need.text, locked = shut } end
		local list = Story.rares()
		local rare = list[Story.tally.runs % math.max(1, #list) + 1]
		return { kind = "Shiny", route = rare and rare.route or "G1_2_Forest", text = "shinies, everything else is done", locked = shut }
	end)
	if not ok then if due("stage-error", 300) then Log.err("hunt stage", stage) end return Story.stageNow end
	Story.stageNow = stage
	if stage.locked then stage.text = stage.text .. " (" .. stage.locked .. " is locked until its boss is beaten)" end
	local mark = stage.kind .. (stage.route or stage.need.job)
	if mark ~= Story.stageMark then Story.stageMark = mark; Log.info("hunt stage " .. stage.kind .. ": " .. stage.text) end
	return stage
end
-- Catching what is missing and evolving what is owned, outside of Survival runs.
function Story.fillAlbum(root, need)
	S.goal = (need.album == "Catch" and "Catching: " or need.album == "Train" and "Training " or "Evolving: ") .. need.text
	local have, now = bag(), os.clock()
	if need.plan and not need.plan.blocked and next(need.plan.missing) == nil and need.plan.credits + Story.reserve() <= (have.Credits or 0) and due("album-craft", 20) then
		for _, step in ipairs(need.plan.steps) do
			local done, why = Story.make(step)
			Log.info(string.format("craft %s ok=%s %s", tostring(step.item), tostring(done), tostring(why)))
			if not done then Story.bad["job:" .. need.job] = now + 1800 break end
		end
		Story.stageAt = 0
	end
	if next(need.catch) and (have.Hexaplate or 0) + (have.A1_T1_Plate or 0) < 3 then
		if Story.farm(root) then S.goal = "Plates first, then " .. need.text return true end
		if Story.plates() == 0 then return false end
	end
	-- Worked out every few seconds only: after a trip it is stale.
	need.away = next(need.routes) ~= nil and not need.routes[Story.map()]
	if need.away then
		local best, most = nil, 0
		for route, score in need.routes do if score > most then best, most = route, score end end
		if best and Story.travel(best, "album") then return true end
		if best and S.autoHunt then return not Story.sameServer(best) and Story.cross(best, "hunt:" .. best) end
		-- A refused training ground is left out by Story.school, so the next best one is picked (live 23:15:48 training stopped instead).
		if best and need.album == "Train" and now < (Story.bad["travel:" .. best] or 0) then Story.stageAt = 0 return false end
		if best then Story.bad["job:" .. need.job], Story.stageAt = now + 600, 0 end
		return false
	end
	return grindTick(root)
end
-- The one in the box or the party that can put a rare to sleep, and the one that can look at a passive.
function Story.sleeper() return Story.knower(B.SLEEP) end
function Story.melder() if Story.sifting() then return Story.knower(B.MELD) end return nil end
function Story.lookerDown()
	for _, record in party() do
		if Story.looks(record) then return record.Fainted == true or (record.Health or 0) < maxHealth(record) * 0.5 end
	end
	return false
end
function Story.knower(moves)
	local inv, best, level = inventory(), nil, 0
	for id, record in inv and inv.EleonsData or {} do
		if type(id) == "string" and type(record) == "table" and record.Name and lib("Available").canUse(record) then
			local knows = false
			for _, skill in record.Skills or {} do knows = knows or moves[B.called(skill.Name)] == true end
			for name in type(record.MemorizedSkillUses) == "table" and record.MemorizedSkillUses or {} do knows = knows or moves[B.called(name)] == true end
			if knows and record.Level > level then best, level = id, record.Level end
		end
	end
	return best, level
end
function Story.weakest(record, known)
	local best, least = known[#known], math.huge
	for _, name in ipairs(known) do
		local skill = lib("Data").findSkill(name)
		local power = skill and tonumber(skill.power) or 0
		if power < least and not B.keeps(name) then best, least = name, power end
	end
	return best
end
-- A wild one knows the last four moves of its list (3988): is a sleep move among them?
function Story.sleepy(species, level)
	local row = lib("Sheets").Eleon and lib("Sheets").Eleon[species]
	local levels = {}
	for at in row and row.SkillUnlocks or {} do if at <= level then levels[#levels + 1] = at end end
	table.sort(levels, function(a, b) return a > b end)
	local seen = 0
	for _, at in ipairs(levels) do
		for _, name in ipairs(row.SkillUnlocks[at]) do
			seen = seen + 1
			if seen <= 4 and B.SLEEP[B.called(name)] then return true end
		end
		if seen >= 4 then return false end
	end
	return false
end
-- What else a plain plate is worth throwing at while hunting.
function Story.extra(view)
	local species, have = view.Species or view.Seen and view.Seen.Species, bag()
	local level = tonumber(view.Seen and view.Seen.Level or view.Level) or 0
	if (have.Hexaplate or 0) + (have.A1_T1_Plate or 0) < 2 then return nil end
	if not Story.sleeper() and Story.sleepy(species, level) then return "to put rares to sleep" end
	local info = lib("Data").findEleon(species)
	if info and info.rarity == "Rare" and not Story.have(species) then return "New rare " .. tostring(info.displayName or species) end
	return nil
end
-- Chance to catch a rare with the plates in the bag, at 15% health: live 23:08 that is about where a rare gets, not one hit point.
function Story.catchOdds(have)
	local stock, asleep = {}, select(2, Story.sleeper()) or 0
	asleep = asleep >= leadLevel() - 12
	for name, count in have or bag() do
		if count > 0 and string.find(string.lower(name), "plate$") then
			-- Half the throws find it awake again: count sleep as twice, not 2.5 times.
			local ok, chance = pcall(lib("Capture").previewCatchPercent, name, "swordvereign", 200, 30, asleep and "panic" or nil, {})
			if ok and tonumber(chance) then stock[#stock + 1] = { chance, count } end
		end
	end
	return B.stockOdds(stock)
end
function Story.met(reason, view)
	Story.tally.met = Story.tally.met + 1
	local run = Story.run or {}
	notify(string.format("%s found", reason))
	Log.info(string.format("RARE %s species=%s rank=%s route=%s odds=%.2f", reason, tostring(view.Species), tostring(run.Rank), tostring(Story.map()), Story.catchOdds()))
end
function Story.tallied(battle, view, seat)
	if not Story.hunting() then return end
	if Story.running() then Story.tally.battles = Story.tally.battles + 1 end
	for _, capture in ipairs(view and view.Captures or {}) do
		if capture.Captured and capture.Seat == seat then
			if battle.rare then Story.tally.caught = Story.tally.caught + 1 end
			Log.info(string.format("CAUGHT %s (%s)", tostring(capture.Species), tostring(battle.rare or "extra")))
			dueAt["sleep-draft"], dueAt.shop = nil, nil
			return
		end
	end
	if battle.rare then Log.info("MISSED " .. battle.rare .. string.format(" plates left=%d", Story.plates())) end
end
function Story.runOver(run)
	local tally = Story.tally
	tally.runs, tally.rank = tally.runs + 1, math.max(tally.rank, tonumber(run.Rank) or 0)
	local boosts = {}
	for _, boost in ipairs(run.Boosts or {}) do boosts[#boosts + 1] = tostring(boost.Kind) .. "+" .. tostring(boost.Percent) end
	Log.info(string.format("run over route=%s rank=%s boosts=%s | runs=%d battles=%d rares met=%d caught=%d odds now=%.2f", tostring(run.RouteId), tostring(run.Rank),
		table.concat(boosts, ","), tally.runs, tally.battles, tally.met, tally.caught, Story.catchOdds()))
	Story.wantRun, dueAt.shop = nil, nil
end
-- Credits left over once the plates are made: the next workbench level, then the best plates.
function Story.invest(credits)
	local have = bag()
	if (have.A1_T2_Plate or 0) < 14 or (have.A1_T3_Plate or 0) >= 15 then return end
	local plan = Story.planCraft({ { item = "A1_T3_Plate", n = 1 } })
	plan.missing.Credits = nil
	local step = plan.steps[1]
	if plan.blocked or next(plan.missing) or not step then return end
	local cost
	for _, list in ipairs({ Story.recipes().tag, Story.recipes().item }) do
		for _, recipe in list do if recipe.offer == step.offer then for _, part in ipairs(recipe.price) do if part.item == "Credits" then cost = part.n end end end end
	end
	if not cost or cost + 500 > credits then S.saveNote = string.format("Saving %d credits for %s", cost or 0, tostring(step.item)) return end
	step.n = 1
	local done, why = Story.make(step)
	Log.info(string.format("invest %s for %d ok=%s %s", tostring(step.item), cost, tostring(done), tostring(why)))
	if done then dueAt.shop = os.clock() + 20 else Story.bad.brew = os.clock() + (Story.running() and 20 or 1800) end
end
-- Trainers who fight again and pay Plate Scrap (3026 rewards, 1795 cooldowns of 15 minutes to 12 hours), by map.
function Story.farms()
	local out, book = {}, Story.farmBook
	if not book then
		book = {}
		for id, row in lib("Sheets").NPCs or {} do
			local award = row.Enabled and type(row.MapId) == "string" and lib("Sheets").CompoundAwards[row.RewardPoolId or ""]
			local scrap = award and string.match(", " .. tostring(award.ComponentAwards), ", Plate Scrap%*?(%d*)")
			if scrap and not string.find(row.MapId, "Gym") then book[id] = { map = row.MapId, scrap = tonumber(scrap) or 1 } end
		end
		Story.farmBook = book
	end
	-- A Lv 37 trainer took 50 s and half the team for 2 scrap, a Lv 9 one takes seconds and pays 3: easy ones first.
	local easy = false
	for id, row in book do
		row.lvl = row.lvl or Story.npcLevel(id) or 99
		easy = easy or row.lvl <= 30 and os.clock() > (Story.bad["trainer:" .. id] or 0) and lib("Rematch").getState(id) == "rematch" and Story.sameServer(row.map)
	end
	for id, row in book do
		if (row.lvl <= 30 or not easy) and Story.open(row.map) and os.clock() > (Story.bad["trainer:" .. id] or 0) and lib("Rematch").getState(id) == "rematch" and Story.sameServer(row.map) and not Story.outmatched(id) then
			local map = out[row.map] or { scrap = 0, ids = {} }
			map.scrap, map.ids[id] = map.scrap + row.scrap, true
			out[row.map] = map
		end
	end
	return out
end
-- Against Victrious the user's own teams count too: the party as it stands, every team saved in the game (3672: Contents
-- maps a slot to an id) and the best six on paper are played out against his real line-up, and the winner is improved one
-- member at a time. A friend's log 2026-12-26 04:37 to 05:02: six losses with the all-round team, three after every rejoin.
function Story.bossing() return os.clock() - (Story.bossAt or -math.huge) < 30 end
function Story.partyIds()
	local inv, out = inventory(), {}
	for slot = 1, 6 do local id = inv and inv:GetPartySlotEleonId(slot) if type(id) == "string" then out[#out + 1] = id end end
	return out
end
function Story.partyMark()
	local inv, out = inventory(), {}
	for i, id in ipairs(Story.partyIds()) do out[i] = id .. ":" .. math.floor((inv.EleonsData[id] and inv.EleonsData[id].Level or 0) / 3) end
	table.sort(out)
	return (string.gsub(table.concat(out, ","), "|", ""))
end
-- Losses are remembered across teleports and restarts: a new session used to mean three more of them.
function Story.bossPast()
	local user, mark, same, all, at = string.match(CFG.bossLog, "^(%d+)|([^|]*)|(%d+)|(%d+)|(%d+)$")
	if user ~= tostring(LP.UserId) or os.time() - tonumber(at) > 21600 then return "", 0, 0 end
	return mark, tonumber(same), tonumber(all)
end
function Story.bossLost()
	local mark, same, all = Story.bossPast()
	local now = Story.partyMark()
	same = mark == now and same + 1 or 1
	CFG.bossLog = table.concat({ tostring(LP.UserId), now, same, all + 1, os.time() }, "|")
	saveConfig()
	Log.info(string.format("lost to Victrious: %d with this party, %d in all", same, all + 1))
end
-- True while he is left alone: this party has lost often enough. Another party, or six hours, and he is tried again.
function Story.bossRest()
	local mark, same, all = Story.bossPast()
	local most = Engine.alive() and 4 or 2
	local rest = same >= most and mark == Story.partyMark() or CFG.autoTeam and all >= most * 2
	if rest and due("boss-rest", 1800) then Log.info(string.format("Victrious set aside: %d losses, making money elsewhere", all)) end
	return rest
end
-- true: go. false: not worth a try now. nil: still working on it.
function Story.bossReady(id)
	-- A team the user chose is tried, whatever the numbers say.
	if not CFG.autoTeam then return true end
	local count, sum = owned()
	local key, plan = count .. ":" .. math.floor(sum / 8) .. (B.lineups()[id] and "+seen" or ""), Story.bossPlan
	if S.teaming or S.leading then return nil end
	if not plan or plan.key ~= key then
		Story.bossSearch(id, key)
		return nil
	end
	if not plan.order then return false end
	Story.bossSet = true
	local here = {}
	for _, one in ipairs(Story.partyIds()) do here[one] = true end
	for _, one in ipairs(plan.order) do
		if not here[one] then
			if (plan.sets or 0) >= 4 then return false end
			plan.sets = (plan.sets or 0) + 1
			S.teaming = true
			spawnGame(function()
				local ok, err = pcall(Story.setTeam, plan.order)
				S.teaming = false
				if not ok then Log.err("boss team", err) end
			end)
			return nil
		end
	end
	-- The lead for the fight comes from here.
	Story.odds(id)
	return true
end
function Story.bossSearch(id, key)
	S.teaming = true
	spawnGame(function()
		local plan = { key = key }
		local ok, err = pcall(function()
			local inv, all, records, foes = inventory(), {}, {}, B.party(id)
			if not foes then return end
			for one, record in inv.EleonsData do
				if type(one) == "string" and type(record) == "table" and record.Name and lib("Available").canUse(record) then all[#all + 1] = { id = one, record = record } end
			end
			table.sort(all, function(a, b) return a.record.Level > b.record.Level end)
			for i, row in ipairs(all) do if i <= 80 then records[row.id] = row.record end end
			local teams, seen = {}, {}
			local function add(name, ids)
				local six = {}
				for _, one in ipairs(ids) do
					local record = inv.EleonsData[one]
					if #six < 6 and type(record) == "table" and lib("Available").canUse(record) and not table.find(six, one) then six[#six + 1], records[one] = one, record end
				end
				local mark = table.clone(six)
				table.sort(mark)
				mark = table.concat(mark, ",")
				if #six > 0 and not seen[mark] then seen[mark] = true; teams[#teams + 1] = { name = name, ids = six } end
			end
			add("the party", Story.partyIds())
			pcall(function()
				for _, team in playerData().eleonTeams do
					local ids = {}
					for slot = 1, 6 do local one = team.Contents[tostring(slot)] if type(one) == "string" and one ~= "" then ids[#ids + 1] = one end end
					add("saved team " .. tostring(team.Name), ids)
				end
			end)
			local pool = {}
			for i, mon in ipairs(foes) do local copy = table.clone(mon); copy.weight = mon.max / foes[1].max; pool[i] = copy end
			local ranked = rank(records, pool, 14) or {}
			add("the best on paper", table.move(ranked, 1, 6, 1, {}))
			-- Winning counts; how close it was only decides between equals.
			local function worth(ids)
				local six = {}
				for _, one in ipairs(ids) do six[one] = records[one] end
				local req, order = B.fight(six, id)
				local answer = req and Engine.ask(req, 200)
				if not answer then return -1, 0 end
				return (answer.win or 0) + 0.2 * (answer.value or 0), answer.win or 0, order[answer.best]
			end
			local best
			for _, team in ipairs(teams) do
				team.score, team.win, team.lead = worth(team.ids)
				if not best or team.score > best.score + (best == teams[1] and 0.03 or 0) then best = team end
			end
			if not best then return end
			local text = {}
			for _, team in ipairs(teams) do text[#text + 1] = string.format("%s %.2f", team.name, team.win) end
			local limit = os.clock() + 25
			for _, one in ipairs(ranked) do
				if best.win >= 0.9 or os.clock() > limit then break end
				if not table.find(best.ids, one) then
					local better
					for slot = 1, math.min(6, #best.ids + 1) do
						local try = table.clone(best.ids)
						try[slot] = one
						local score, win, lead = worth(try)
						if score > (better or best).score + 0.04 then better = { name = "changed " .. best.name, ids = try, score = score, win = win, lead = lead } end
					end
					best = better or best
				end
			end
			-- The luckiest of many tries looks better than it is: the finalist meets the party once more.
			if best ~= teams[1] and teams[1].name == "the party" then
				local again, win, lead = worth(best.ids)
				local mine = worth(teams[1].ids)
				if again > mine + 0.02 then best.win, best.lead = win, lead else best = teams[1] end
			end
			Log.info(string.format("team for %s: %s | taken: %s %.2f", id, table.concat(text, ", "), best.name, best.win))
			-- The built-in search says 2 wins where it then gets 5 (90 random sixes), and two losses end it anyway.
			if best.win < (Engine.alive() and 0.2 or 0.02) then return end
			local at = best.lead and table.find(best.ids, best.lead)
			if at then best.ids[1], best.ids[at] = best.ids[at], best.ids[1] end
			plan.order = best.ids
		end)
		S.teaming = false
		Story.bossPlan = plan
		if not ok then Log.err("boss team", err) end
	end)
end
-- Victrious pays 7000 credits for its first round of the day (3021, 3026), as much as 470 basic chests. Later rounds have
-- 1.5 times the health and are out of reach. A loss costs a minute and heals the team, so a one in three chance is taken.
-- `items`: he has something that is needed, so the credits at hand do not matter.
function Story.boss(root, items)
	local data = playerData()
	local ok, reset = pcall(function() return data.attributes.BossResetAt_Victrious end)
	if not ok or type(reset) ~= "number" or not Story.bossTry and workspace:GetServerTimeNow() < reset + 60 then return false end
	local key = "npc:Victrious:"
	if (bag().Credits or 0) > 8000 and not items and not Job.is("money", "npc") or os.clock() < (Story.bad[key] or 0) or lib("Rematch").getState("Victrious") ~= "rematch" then return false end
	if Story.bossRest() or not Story.open("G1_3_Cave_Boss") then return false end
	local ready = Story.bossReady("Victrious")
	if ready == false then return false end
	Story.bossAt = os.clock()
	if ready == nil then
		stopWalk()
		S.goal = "Victrious for 7000 credits"
		setStatus("Working out the best team against Victrious")
		return true
	end
	if Story.map() ~= "G1_3_Cave_Boss" then return Story.travel("G1_3_Cave_Boss", "Victrious pays 7000 credits") end
	local talks = workspace:FindFirstChild("NpcTalkPrompts")
	local ally = talks and talks:FindFirstChild("Talk_Victrious_Ally_Cascub")
	if not ally then
		setStatus("Walking to Victrious")
		if walkTo(Vector3.new(-2306, 111, -325), 12, 20) == false then Story.bad[key] = os.clock() + 1800 return false end
		return true
	end
	return Story.go(root, { Marker = { kind = "npc", name = "Victrious", defeatTarget = true }, Key = key, Adornee = ally, Label = "Victrious for 7000 credits", last = true })
end
-- Marin's first round of the day pays 840 credits (3021 ResetHours 24, 3026 CA_Area1_AreaKeeper_Marin_Rematch). Later rounds are harder.
function Story.keeperFight(root)
	local id = "VinetwistTown_Trainer3_AreaKeeper"
	local key, data = "trainer:" .. id, playerData()
	local ok, reset = pcall(function() return data.attributes["BossResetAt_" .. id] end)
	if not ok or type(reset) ~= "number" or workspace:GetServerTimeNow() < reset + 60 or os.clock() < (Story.bad[key] or 0) then return false end
	if lib("Rematch").getState(id) ~= "rematch" or Story.outmatched(id) then return false end
	if Story.map() ~= "G1_Town_Gym" and not Story.open("G1_Town_Gym") then return false end
	if Story.map() ~= "G1_Town_Gym" then
		if (Story.keeperTrips or 0) >= 3 then Story.keeperTrips, Story.bad[key] = 0, os.clock() + 7200 return false end
		-- Only a trip that was made counts.
		if not Story.travel("G1_Town_Gym", "Marin pays 840 credits") then return false end
		Story.keeperTrips = (Story.keeperTrips or 0) + 1
		return true
	end
	for _, spot in ipairs(CollectionService:GetTagged("NpcObjective")) do
		if spot:GetAttribute("NPC_ID") == id and spot:IsDescendantOf(workspace) then
			return Story.go(root, { Marker = { kind = "npc", name = id, defeatTarget = true }, Key = key, Adornee = spot, Label = "Marin for 840 credits", last = true })
		end
	end
	Story.bad[key] = os.clock() + 1800
	return false
end
-- Where credits come from once the levels are done. Live 2026-12-24 00:44 to 00:54: 91 credits, no plate, and ten minutes of
-- Lv 24 grass that paid nothing. Survival pays none either (316 before and after 31 battles).
function Story.earn(root)
	if (bag().Credits or 0) >= 1200 then return false end
	if Story.keeperFight(root) then return true end
	-- 500 credits for 4 or 5 trainers a day, 1500 for 10 or 15 a week (3122, CA_DailyQuest): each worth forty basic chests and more.
	if Story.duels() and Story.farm(root, true) then return true end
	return Story.tour(root)
end
-- Every chest that pays credits, map by map.
function Story.tour(root)
	if not (S.autoChests or S.autoHunt) then return false end
	if chestTick(root, true) then return true end
	if os.clock() < (Story.tourAt or 0) then return false end
	local pay, best = {}, nil
	for _, chest in ipairs(CollectionService:GetTagged("Chest")) do
		local id = chest:GetAttribute("ChestId")
		local map = type(id) == "string" and Story.CHESTMAPS[string.sub(id, 1, 5)]
		if map and map ~= Story.map() and Story.open(map) and os.clock() > math.max(chestTried[id] or 0, Story.bad["chest:" .. id] or 0, Story.bad["travel:" .. map] or 0) and chestReady(id) then
			pay[map] = (pay[map] or 0) + Story.chestPay(id)
			if not best or pay[map] > pay[best] then best = map end
		end
	end
	-- A mega chest or three basic ones are worth the trip.
	if not best or pay[best] < 36 then return false end
	Story.tourAt = os.clock() + 20
	return Story.travel(best, "chests for about " .. pay[best] .. " credits")
end
-- Scrap still needed for a full stock, no more than the credits can turn into plates.
function Story.scrapWanted()
	local have = bag()
	local need = 2 * math.max(0, 20 - (have.A1_T2_Plate or 0)) + 3 * math.max(0, 14 - (have.A1_T1_Plate or 0)) + 2 * math.max(0, 3 - (have.Hexaplate or 0))
	return math.min(need, 3 * math.floor(((have.Credits or 0) - Story.reserve()) / 80)) - (have["Plate Scrap"] or 0)
end
-- Without a sleeper the first run is for catching one: plain plates are enough and it makes every later throw count 2.5 times.
function Story.seekSleeper()
	local have = bag()
	return not Story.sleeper() and (have.Hexaplate or 0) + (have.A1_T1_Plate or 0) >= 4
end
-- Is a daily or weekly quest for beaten trainers still open?
function Story.duels()
	if not due("duels", 20) then return Story.duelsOpen == true end
	Story.duelsOpen = false
	local ok, list = pcall(Story.questViews)
	for _, entry in ipairs(ok and list or {}) do
		if (string.find(entry.questId, "^Daily_TrainerBattle") or string.find(entry.questId, "^Weekly_TrainerBattle")) and not entry.completed and not entry.claimable
			and (tonumber(entry.progressAlpha) or 0) < 1 then Story.duelsOpen = true end
	end
	return Story.duelsOpen
end
function Story.questViews()
	local data, State = playerData(), lib("QuestState")
	local defs = lib("QuestDefs").collect(State.listInstanceIds(data))
	return lib("QuestLog").listActive(data, LP.DisplayName, defs, {}, workspace:GetServerTimeNow())
end
-- `duel`: any trainer counts, whether or not his scrap is needed.
function Story.farm(root, duel)
	if not duel and Story.scrapWanted() <= 0 then return false end
	local farms, here = Story.farms(), Story.map()
	local mine = farms[here]
	if mine and os.clock() > (Story.bad["farm:" .. here] or 0) then
		local list = {}
		for _, trainer in ipairs(lib("Trainers").getTrainers()) do
			local pos = positionOf(trainer.model)
			if pos and pos.Magnitude > 5 then
				Story.posts = Story.posts or {}
				if not Story.posts[trainer.npcId] then Story.posts[trainer.npcId] = pos; Log.info(string.format("post %s %d,%d,%d", trainer.npcId, pos.X, pos.Y, pos.Z)) end
				if mine.ids[trainer.npcId] then
					list[#list + 1] = { Marker = { kind = "npc", name = trainer.npcId, defeatTarget = true }, Key = "trainer:" .. trainer.npcId, Adornee = trainer.model,
						Label = (duel and "Daily fight with trainer Lv " or "Plate Scrap from trainer Lv ") .. tostring(Story.npcLevel(trainer.npcId)), last = true }
				end
			end
		end
		-- One at a time until it is done, or the nearest changes with every step.
		local target
		for _, row in ipairs(list) do if row.Key == Story.farmKey then target = row end end
		local close = math.huge
		for _, row in ipairs(target and {} or list) do
			local away = (positionOf(row.Adornee) - root.Position).Magnitude
			if away < close then target, close = row, away end
		end
		if target then
			Story.farmKey, Story.farmDry = target.Key, nil
			if Story.go(root, target) then return true end
		else
			for id in mine.ids do
				local post = (Story.posts or {})[id] or Story.POSTS[id]
				if post and (post - root.Position).Magnitude > 60 then
					setStatus("Walking to a trainer for Plate Scrap")
					if walkTo(post, 20, 20) ~= false then return true end
					Story.bad["trainer:" .. id] = os.clock() + 600
				end
			end
		end
		Story.farmDry = Story.farmDry or os.clock()
		if os.clock() - Story.farmDry > 20 then Story.bad["farm:" .. here], Story.farmDry = os.clock() + 600, nil end
	end
	if not mine then Story.farmDry = nil end
	local best, most = nil, 0
	for map, row in farms do
		if map ~= here and row.scrap > most and os.clock() > math.max(Story.bad["farm:" .. map] or 0, Story.bad["travel:" .. map] or 0) then best, most = map, row.scrap end
	end
	if best and most >= (duel and 1 or 4) and not Story.farmDry then return Story.travel(best, "Plate Scrap") end
	return false
end
Story.POSTS = {
	Area1_Route2_Trainer3 = Vector3.new(-299, 24, 1176), Area1_Route2_Trainer4 = Vector3.new(-322, 23, 1103), Area1_Route2_Trainer5 = Vector3.new(-484, 26, 1061),
	Area1_Route3_Trainer1 = Vector3.new(-2482, 424, 202), Area1_Route3_Trainer2 = Vector3.new(-2532, 424, 74), Area1_Route3_Trainer3 = Vector3.new(-2222, 470, -128),
	Area1_Route3_Trainer4 = Vector3.new(-2621, 384, -360), Area1_Route3_Trainer5 = Vector3.new(-2270, 426, -267), Area1_Route3_Trainer6 = Vector3.new(-2731, 304, -4),
	Area1_Route3_Trainer7 = Vector3.new(-2677, 162, -341), Area1_Route3_Trainer8 = Vector3.new(-2110, 241, 5),
	Area1_Route2_Trainer6 = Vector3.new(-501, 25, 1041), Area1_Route2_Trainer7 = Vector3.new(-452, 26, 1084), Area1_Route2_Trainer8 = Vector3.new(-495, 26, 987),
}
-- 60 places in two boxes (3669) besides the party. A full storage ends the hunt; Job.release makes room only when switched on.
function Story.storageLeft()
	local data = playerData()
	local ok, room = pcall(function() return 6 + 30 * math.clamp(2 + math.floor(tonumber(data.attributes[lib("PlayerStats").ADDITIONAL_STORAGE_BOXES]) or 0), 2, 30) end)
	return (ok and room or 66) - (owned())
end
-- Returns true while it owns movement.
function Story.huntTick(root)
	local now = os.clock()
	if due("hunt-check", 5) then
		Story.odds1, Story.room = Story.catchOdds(), Story.storageLeft()
		local id, level = Story.sleeper()
		-- A fresh one is brought up to the team first; fights outside a run give the experience.
		if id and not (S.autoHunt and Story.stage().need) and level < leadLevel() - 8 and Story.draft ~= id and due("sleep-draft", 300) then
			Story.draft, Story.draftLevel, Story.draftFor, Story.draftAt = id, leadLevel() - 5, nil, now
			Story.saveDraft()
			S.teamKey, S.teamAt, dueAt["team-check"] = nil, 0, nil
			Log.info("training the one that puts rares to sleep: " .. id .. " Lv " .. level)
		end
	end
	local odds = Story.odds1 or 0
	local stage = Story.stage()
	S.huntStage = stage.text
	S.huntNote = string.format("%d%% to catch a rare, %d met, %d caught, %d runs", math.floor(odds * 100 + 0.5), Story.tally.met, Story.tally.caught, Story.tally.runs)
	if (Story.room or 1) <= 0 then
		if due("storage-full", 3600) then notify("Eleon storage is full: make room to go on catching") end
		Story.wantRun = nil
		return false
	end
	if Story.running() then
		Story.wantRun = nil
		-- Rares cannot be caught without plates: stop collecting boosts and make some.
		-- Not for a hidden passive: it looks with few plates too, and Job.refill leaves when they are gone.
		if odds < 0.2 and not Story.sifting() and not (Story.shinyHunt() and stage.need and Story.plates() >= 3) and Story.scrapWanted() > 0 and not Story.sinking() and not Story.seekSleeper() then
			for map, row in Story.farms() do
				if map ~= Story.map() and row.scrap >= 10 and Story.travel(map, "out of plates") then return true end
			end
		end
		-- What this route was for is caught: go on to the next one, unless the boosts are already worth keeping.
		local to = stage.route or stage.need and (stage.need.routes[Story.map()] and Story.map() or next(stage.need.routes))
		if to and to ~= Story.map() and (S.autoHunt or (tonumber(Story.run.Rank) or 0) < 10) and not Story.sinking() and Story.travel(to, "next hunt") then return true end
		S.goal = string.format("Rare hunt: rank %s, %s", tostring(Story.run.Rank), stage.text)
		return grindTick(root)
	end
	if not (S.autoHunt and stage.need) and Story.boss(root) then S.goal = "Rare hunt: credits from Victrious"; Story.wantRun = nil; return true end
	local seek, rare = Story.seekSleeper(), not stage.need or stage.spare
	local short = odds < 0.5 and not seek
	if not rare then short = next(stage.need.catch) ~= nil and Story.plates() < 3 end
	if Story.broke and not short then
		Story.broke, Story.stageAt = nil, 0
		if stage.spare then return true end
	end
	if rare and odds < 0.85 and not seek and Story.farm(root) then S.goal = "Rare hunt: plates first"; Story.wantRun = nil; return true end
	if short and Story.earn(root) then S.goal = "Rare hunt: credits for plates"; Story.wantRun = nil; return true end
	if stage.need then
		-- The cards of a run make hidden passives more common, and its fights follow each other faster. No plates is no reason to
		-- stay out: this asked for 3, and with one or two left (too many for Job.refill) no run ever began (session 1E7E40DB, 2026-12-30).
		local map = Story.map()
		local run = (Story.sifting() or Story.shinyHunt() and Story.plates() >= 3) and stage.kind == "Catch" and stage.need.routes[map] and Story.canRun(map)
		if run and partyHealth() < 75 then
			if now > (S.healHold or 0) then S.healing = true end
			run = false
		-- A run without the one that looks at passives is one long blind catch: heal it first, if a healer can be had.
		elseif run and Story.lookerDown() and now > (S.healHold or 0) then
			S.healing, run = true, false
		end
		local busy = Story.fillAlbum(root, stage.need)
		-- Plates are being farmed: a run now would only be left again.
		Story.wantRun = run and not string.find(S.goal or "", "^Plates first") and map or nil
		if Story.sifting() then
			local why = Story.wantRun and "wanted" or not Story.canRun(map) and "not possible on " .. tostring(map) or partyHealth() < 75 and "after healing" or S.goal
			if why ~= Story.runWhy then Story.runWhy = why; Log.info(string.format("survival run %s, plates=%d plain=%d", tostring(why), Story.plates(), Story.plain())) end
		end
		return busy
	end
	-- Live 23:08 a run begun at 30% met the Legendary, threw all 17 plates and lost it.
	if short then
		if not Story.broke then Story.broke, Story.stageAt = true, 0 end
		Story.wantRun = nil; S.goal = string.format("Rare hunt: waiting for plates (%d%% of 50%%)", math.floor(odds * 100))
		return false
	end
	-- The brew before a run needs a moment; the shop is asked every few minutes only.
	local route = stage.route
	if Story.map() ~= route then
		Story.wantRun = nil
		if Story.travel(route, "rare hunt") then return true end
		if not Story.sameServer(route) and Story.cross(route, "hunt:" .. route) then return true end
		Story.bad["hunt:" .. route], Story.stageAt = now + 300, 0
		return false
	end
	local health = partyHealth()
	if health < 75 then
		if now > (S.healHold or 0) then S.healing = true end
		S.goal = "Rare hunt: healing first"
		return grindTick(root)
	end
	S.goal, Story.wantRun = "Rare hunt: starting a run", route
	return grindTick(root)
end
function Story.travel(name, why)
	if why ~= "trapped" and Story.inPuzzle() or Story.surviving() and why ~= "out of plates" and why ~= "next hunt" then return false end
	if name ~= Story.map() and not Story.open(name) then return false end
	local data = playerData()
	local ok, allowed = pcall(lib("MapAccess").canFastTravel, data, name)
	if not ok or not allowed or not Story.sameServer(name) then return false end
	-- Live 21:06 to 21:10 the Graveyard was refused every 20 s while nothing else got done.
	if why ~= "trapped" and os.clock() < (Story.bad["travel:" .. name] or 0) then return false end
	stopWalk()
	setStatus("Travelling to " .. Story.placeName(name))
	local _, body = character()
	local from = body and name ~= Story.map() and body.Position or nil
	local done, reason = request("TRAVEL_TO_MAP", name)
	Log.info(string.format("travel %s (%s) ok=%s %s", name, why, tostring(done), tostring(reason)))
	-- Refused because a fight had just begun (live 22:59:55) says nothing about the route.
	local busy = not done and (string.find(tostring(reason), "in a battle", 1, true) or string.find(tostring(reason), "returning from a battle", 1, true)) ~= nil
	-- "Unable to travel" came back every time for the Graveyard (8 of 8 on 2026-12-23).
	local never = not done and string.find(tostring(reason), "Unable to travel", 1, true) ~= nil
	if not done then Story.bad["travel:" .. name] = os.clock() + (busy and 5 or never and 1800 or 300) end
	Story.cache, S.patch, S.roam = nil, nil, nil
	-- What was not loaded yet must not count as "no ground there" for the next eight seconds.
	if done then Story.landing, Nav.steps, Nav.stepCount, Nav.lost = { map = name, at = os.clock(), from = from }, {}, 0, nil end
	return done or busy
end
-- Leaves for a map on another server. Returns true while the teleport is on its way.
function Story.cross(name, goal)
	if Story.inPuzzle() or Story.surviving() or not Story.open(name) or not Trip.can(goal) or os.clock() < (Story.bad["cross:" .. name] or 0) then return false end
	local ok, allowed = pcall(lib("MapAccess").canFastTravel, playerData(), name)
	if not ok or not allowed then return false end
	stopWalk()
	Trip.aim(goal)
	setStatus("Changing server: " .. Story.placeName(name))
	local done, why = request("TRAVEL_TO_MAP", name)
	Log.info(string.format("change server to %s (%s) ok=%s %s", name, goal, tostring(done), tostring(why)))
	if done then S.leaving = os.clock() + 60 else Story.bad["cross:" .. name] = os.clock() + 300 end
	return done
end
function Story.seekHealer()
	if not due("seek-healer", 180) then return false end
	local here = Story.map()
	for _, name in lib("Data").getRouteNames() do
		local row = Story.route(name)
		if name ~= here and row and row.IsTown and Story.travel(name, "healer") then return true end
	end
	return false
end
-- Lowest and highest wild level. The Graveyard (Lv 28-31, needs its key) has no MinMaxLevel, only its grass (3085) tells.
function Story.wildLevels(name)
	local row = Story.route(name)
	if not row or row.MinMaxLevel or row.IsTown then return row and row.MinMaxLevel end
	if not Story.grassLevels then
		local out = {}
		for _, grass in lib("Sheets").GrassSpawns or {} do
			for _, route in grass.RouteName or {} do
				local range = out[route] or { 999, 0 }
				out[route] = { math.min(range[1], grass.MinLevel), math.max(range[2], grass.MaxLevel) }
			end
		end
		Story.grassLevels = out
	end
	local range = Story.grassLevels[name]
	return range and range[2] >= 10 and range or nil
end
-- A route that just refused us would be picked again and again.
function Story.shunned(name)
	return os.clock() < math.max(Story.bad["travel:" .. name] or 0, Story.bad["cross:" .. name] or 0)
end
-- Moves to the unlocked route on this server whose wild levels suit the team best.
function Story.betterRoute(level)
	local here = Story.map()
	local row = Story.route(here)
	-- A town or gym has nothing to level on: do not sit out the ten minutes there (live 2026-12-23 13:35:41).
	local wild = Story.wildLevels(here)
	if not due("route-check", wild and 60 or 10) or Story.movedAt and os.clock() < Story.movedAt + (wild and 600 or 20) then return false end
	local best, bestMin = nil, wild and wild[1] <= level + 2 and wild[1] or -1
	local prefix = row and not wild and "home:" or "grind:"
	for _, name in lib("Data").getRouteNames() do
		local range = Story.wildLevels(name)
		if name ~= here and Story.open(name) and not Story.shunned(name) and range and range[1] <= level + 2 and range[1] > bestMin and (Story.sameServer(name) or Trip.can(prefix .. name)) then
			local ok, allowed = pcall(lib("MapAccess").canFastTravel, playerData(), name)
			if ok and allowed then best, bestMin = name, range[1] end
		end
	end
	if not best then return false end
	Story.movedAt = os.clock()
	if not Story.sameServer(best) then return Story.cross(best, prefix .. best) end
	return Story.travel(best, "better levels")
end

-- Whatever is being looked for: a place without wild Eleons worth fighting (the Lobby) is no place to stay.
function Story.leave(level)
	local here = Story.map()
	return Story.route(here) ~= nil and not Story.wildLevels(here) and Story.betterRoute(level)
end
-- The user set a limit while we were already past it.
function Story.goBack(level)
	if not Story.route(Story.map()) or Story.open(Story.map()) or not due("go-back", 20) then return false end
	local best, top, first = nil, -1, 999
	for _, name in lib("Data").getRouteNames() do
		local range = Story.open(name) and Story.reach(name) and not Story.shunned(name) and Story.wildLevels(name)
		-- The hardest one the team can take, else the easiest there is.
		local score = range and (range[1] <= level + 2 and range[1] or -range[1])
		if score and (score > top or top < 0 and -score < first) then best, top, first = name, math.max(top, score), range[1] end
	end
	if not best then return false end
	if Story.sameServer(best) then return Story.travel(best, "back inside the limit") end
	return Story.cross(best, "home:" .. best)
end

-- ---------------------------------------------------------------- jobs
-- What Autoplay works on when the user picked something on the Task page. "all" is the story and the rare hunt.
-- Every choice below is worth divided by time: what a fight pays over what it costs here, measured while playing.
-- Start values: 887 battles in a friend's logs took 6.4 s (won) and 19 s (lost); 3736 adds 7 free seconds after each.
Job.pace = { wild = 6.4, trainer = 30 }
Job.GAP = 9
Job.MARIN = "VinetwistTown_Trainer3_AreaKeeper"
Job.loot, Job.xpMemo, Job.misses = {}, {}, {}
function Job.on() return CFG.mode ~= "all" and S.autoStory and not S.autoHunt and Trip.full() end
function Job.is(...) return Job.on() and table.find({ ... }, CFG.mode) ~= nil end
function Job.timed(kind, seconds)
	if seconds >= 1 and seconds <= 300 then Job.pace[kind] = Job.pace[kind] * 0.9 + seconds * 0.1 end
end
function Job.reset()
	Job.pick, Job.need, Job.plan, Job.meterFrom, S.jobNote, S.jobRate = nil, nil, nil, nil, nil, nil
	Job.tracked, Job.workNeed, Job.offered, Job.openAt, Job.runAt = nil, nil, nil, nil, nil
	Story.need, Story.cache, Story.catch, Story.wantRun, S.patch, S.goal = nil, nil, nil, nil, nil, nil
end
function Job.finish(text)
	Log.info("task done: " .. text)
	CFG.craftLeft = 0
	saveConfig()
	S.fullAutoplay(false)
	Job.reset()
	S.jobNote = text
	stopWalk()
	setStatus(text)
	notify(text)
end
-- What this really earns, for the Play page and the log.
function Job.meter(value, unit)
	local from, now = Job.meterFrom, os.clock()
	if not from or from.unit ~= unit or value < from.value then Job.meterFrom = { value = value, at = now, unit = unit } return end
	if now - from.at < 60 then return end
	S.jobRate = string.format("%d %s per hour", (value - from.value) / (now - from.at) * 3600, unit)
	if due("job-rate", 600) then Log.info("measured: " .. S.jobRate) end
end

-- ------------------------------ limits
-- Order of the main story (3122 markers, 3935): the gym teaches Cut, and only then the Hollow opens.
Job.ORDER = { Lobby = 0, G1_1_Forest_1 = 1, G1_2_Forest = 2, G1_Town = 3, G1_Town_Graveyard = 3, G1_Town_Gym = 4, G1_3_Cave_Boss = 5 }
function Story.open(name) return CFG.stopAt == "" or (Job.ORDER[name] or 9) <= (Job.ORDER[CFG.stopAt] or 9) end
function Story.mayFight(id) return CFG.newTrainers or CFG.mode == "npc" and CFG.farmNpc == id or not Story.unbeaten(id) end
function Story.placeName(name)
	local row = Story.route(name)
	return tostring(row and row.DisplayName or name == "G1_Town_Gym" and "Vinetune Gym" or name)
end

-- ------------------------------ what a fight is worth
-- 3585 has the game's own formulas. Who sits on the bench gets half.
function Job.xp(species, foe, trainer, who)
	local key = species .. foe .. tostring(trainer) .. who
	if Job.xpMemo[key] then return Job.xpMemo[key] end
	local Rewards, info, sum = lib("Rewards"), lib("Data").findEleon(species), 0
	local base = info and tonumber(info.experience) or 50
	if who == "trainer" then
		local ok, value = pcall(function() return Rewards.computePlayerXp(foe, base, not trainer) end)
		sum = ok and tonumber(value) or foe * base * (trainer and 1.5 or 1) / 50
	else
		local top = who == "team" and math.min(CFG.goalLevel, Story.cap) or Story.cap
		for slot, record in party() do
			if (record.Level or 1) < top then
				local ok, value = pcall(function() return Rewards.computeFaintXp(species, foe, record.Level, { IsWild = not trainer, Participated = slot == 1, WasCaptured = false }) end)
				sum = sum + (ok and tonumber(value) or foe * base * (trainer and 1.5 or 1) * (slot == 1 and 1 or 0.5) / 50)
			end
		end
	end
	Job.xpMemo[key] = sum
	return sum
end
function Job.trainerXp(id, who)
	local sum = 0
	pcall(function()
		local Party = lib("NpcParty")
		for _, member in ipairs(Party.findParty(Party.getPartyIdForNpc(id)) or {}) do sum = sum + Job.xp(tostring(member.Row.EleonID), tonumber(member.Row.Level) or 1, true, who) end
	end)
	return sum
end
-- Every trainer of this version who stands on a map and pays something (3097).
function Job.book()
	if Job.rows then return Job.rows end
	local rows = {}
	for id, row in lib("Sheets").NPCs or {} do
		if row.Enabled and type(row.MapId) == "string" and type(row.RewardPoolId) == "string" and not string.find(id, "^Victrious_Ally") then
			local level = Story.npcLevel(id)
			if level then
				rows[id] = { id = id, map = row.MapId, name = tostring(row.DisplayName or id), level = level, pool = row.RewardPoolId,
					boss = id == "Victrious" or string.find(id, "AreaKeeper") ~= nil }
			end
		end
	end
	if next(rows) then Job.rows = rows end
	return rows
end
-- Average number of each thing one win pays (3837 trainerRewards; the plain list of 3026 when that is not there).
function Job.awards(id)
	if Job.loot[id] then return Job.loot[id] end
	local out, row = {}, Job.book()[id] or Job.apexes()[id]
	-- An Apex is no NPC: its pool is read directly (3840 findItemChances), or what it drops by chance would be missing.
	local ok, list = pcall(function()
		local Info = lib("RouteInfo")
		if row and row.spawn then return Info.findItemChances("ApexSpawns " .. row.spawn, row.pool) end
		return Info.trainerRewards(id)
	end)
	for _, item in ok and type(list) == "table" and list or {} do
		out[item.ItemId] = (out[item.ItemId] or 0) + (tonumber(item.Chance) or 0) * ((tonumber(item.MinAmount) or 1) + (tonumber(item.Amount) or 1)) / 2
	end
	local award = row and (lib("Sheets").CompoundAwards or {})[row.pool]
	for part in string.gmatch(award and tostring(award.ComponentAwards) or "", "[^,]+") do
		part = string.match(part, "^%s*(.-)%s*$")
		local name, count = string.match(part, "^(.-)%*(%d+)$")
		name = name or part
		if name ~= "" and not string.find(name, "^W?P_") and not out[name] then out[name] = tonumber(count) or 1 end
	end
	Job.loot[id] = out
	return out
end
-- Every Apex of this version (3007), by "apex:<spawn id>", so it can be picked where the trainers are.
function Job.apexes()
	if Job.apexRows then return Job.apexRows end
	local rows = {}
	for spawn, row in lib("Sheets").ApexSpawns or {} do
		local info = row.Enabled and type(row.Route) == "string" and lib("Data").findEleon(row.Species)
		if info then
			rows["apex:" .. spawn] = { id = "apex:" .. spawn, spawn = spawn, map = row.Route, name = "Apex " .. tostring(info.displayName or row.Species), level = tonumber(row.Level) or 1,
				pool = row.RewardPool, night = row.NightTimeOnly == true, row = row }
		end
	end
	if next(rows) then Job.apexRows = rows end
	return rows
end
-- Where a trainer stands: seen before, or his talk spot, which the game places for the whole map.
function Job.post(id)
	local talks = workspace:FindFirstChild("NpcTalkPrompts")
	local spot = talks and talks:FindFirstChild("Talk_" .. id)
	local pos = spot and positionOf(spot)
	return (Story.posts or {})[id] or Nav.posts[id] or pos and pos.Magnitude > 5 and pos or Story.POSTS[id]
end
function Job.ready(row)
	local now, here = os.clock(), row.map == Story.map()
	return now > (Story.bad["trainer:" .. row.id] or 0) and lib("Rematch").getState(row.id) ~= "cooldown" and Story.mayFight(row.id)
		and (here or Story.sameServer(row.map) and Story.reach(row.map) and now > (Story.bad["travel:" .. row.map] or 0))
		and row.level <= leadLevel() + 4 and not Story.outmatched(row.id)
end
-- In Route Survival the next fight can start 3 s after the last one instead of 7 (live 2026-12-26: 5.0 s between battles
-- against 10.5 s outside), and a lost run heals the team for nothing. So levelling in the grass is done in runs.
Job.RUNGAP = 5
function Job.runs(route)
	if route ~= "G1_2_Forest" and route ~= "G1_3_Cave_Boss" then return false end
	if due("job-runs", 10) then Job.runsOpen = Story.survivalDone() end
	return Job.runsOpen == true
end
-- The open route whose grass is worth most per fight. `value(species, level)` is asked for every row of its table.
function Job.grass(value)
	local night, best, open, now = Lighting.ClockTime < 6 or Lighting.ClockTime >= 18, nil, {}, os.clock()
	for id, grass in lib("Sheets").GrassSpawns or {} do
		local level = math.floor(((tonumber(grass.MinLevel) or 1) + (tonumber(grass.MaxLevel) or 1)) / 2)
		if level <= leadLevel() + 3 and not Story.grassShut(id) then
			local sum = 0
			for species, chance in night and grass.EleonChancesNight and next(grass.EleonChancesNight) and grass.EleonChancesNight or grass.EleonChances or {} do
				sum = sum + (tonumber(chance) or 0) / 100 * value(species, level)
			end
			for _, route in sum > 0 and type(grass.RouteName) == "table" and grass.RouteName or {} do
				if open[route] == nil then
					open[route] = route == Story.map() or Story.sameServer(route) and Story.reach(route) and now > (Story.bad["travel:" .. route] or 0) or false
				end
				-- A trip costs time, and two routes that pay the same must not take turns.
				local rate = sum * (route == Story.map() and 1 or 0.85) / (Job.pace.wild + (Job.runs(route) and Job.RUNGAP or Job.GAP))
				if open[route] and (not best or rate > best.rate) then best = { map = route, rate = rate, level = level } end
			end
		end
	end
	return best
end
-- The best thing to fight now: a trainer, or a route's grass. Kept until it is done, or for 30 s in the grass.
function Job.choose(key, trainerValue, grassValue)
	local now, pick, best = os.clock(), Job.pick, nil
	if pick and pick.key == key and now < pick.till and (not pick.id or Job.ready(Job.book()[pick.id])) then return pick end
	table.clear(Job.xpMemo)
	local _, root = character()
	for id, row in trainerValue and Job.book() or {} do
		if (not row.boss or key == "money" and row.id ~= "Victrious" and row.id ~= Job.MARIN) and (row.map == Story.map() or Job.post(id)) and Job.ready(row) then
			local worth, post = trainerValue(row), Job.post(id)
			local walk = row.map ~= Story.map() and 25 or post and root and math.clamp((post - root.Position).Magnitude / 18, 4, 90) or 30
			local rate = worth / (Job.pace.trainer + walk)
			if worth > 0 and (not best or rate > best.rate or rate == best.rate and id < best.id) then best = { id = id, map = row.map, rate = rate, level = row.level } end
		end
	end
	local grass = grassValue and Job.grass(grassValue)
	if grass and (not best or grass.rate > best.rate) then best = grass end
	if best then
		best.key, best.till = key, now + (best.id and 300 or 30)
		local mark = key .. tostring(best.id) .. best.map
		if mark ~= Job.told then Job.told = mark; Log.info(string.format("task %s: %s on %s, worth %.2f a second", key, best.id or "grass", best.map, best.rate)) end
	end
	Job.pick = best
	return best
end
-- Walks up to one trainer and fights him. False when that is not possible now.
function Job.fight(root, id, label)
	local row, now = Job.book()[id], os.clock()
	local key = "trainer:" .. id
	if not row or now < (Story.bad[key] or 0) then return false end
	S.goal = label
	if row.map ~= Story.map() then
		if Story.travel(row.map, label) then return true end
		if not Story.sameServer(row.map) and Story.cross(row.map, "task:" .. row.map) then return true end
		Story.bad[key] = now + 300
		return false
	end
	local spot
	for _, trainer in ipairs(lib("Trainers").getTrainers()) do
		if trainer.npcId == id then
			local pos = positionOf(trainer.model)
			if pos and pos.Magnitude > 5 then spot = trainer.model end
		end
	end
	for _, mark in ipairs(spot and {} or CollectionService:GetTagged("NpcObjective")) do
		if mark:GetAttribute("NPC_ID") == id and mark:IsDescendantOf(workspace) then spot = mark end
	end
	if spot then
		Job.lost = nil
		return Story.go(root, { Marker = { kind = "npc", name = id, defeatTarget = true }, Key = key, Adornee = spot, Label = label, last = true })
	end
	local post = Job.post(id)
	if post and ((post - root.Position) * FLAT).Magnitude > 15 then
		setStatus("Walking to " .. row.name)
		if walkTo(post, 12, 20) ~= false then return true end
	elseif post then
		-- Standing at his place: give him a moment to appear.
		Job.lost = Job.lost or now
		if now - Job.lost < 12 then stopWalk() setStatus("Waiting for " .. row.name) return true end
	end
	Job.lost = nil
	-- Each failed try waits twice as long.
	Job.misses[id] = (Job.misses[id] or 0) + 1
	local wait = math.min(7200, 600 * 2 ^ (Job.misses[id] - 1))
	Story.bad[key] = now + wait
	Log.info(string.format("task: %s %s, set aside for %ds", id, post and "could not be reached" or "has no known place", wait))
	return false
end
function Job.act(root, pick, why)
	if not pick then return false end
	if pick.id then
		if Job.fight(root, pick.id, string.format("%s: %s (Lv %d)", why, Job.book()[pick.id].name, pick.level)) then return true end
		Job.pick = nil
		return false
	end
	S.goal = why .. ": wild Eleons on " .. Story.placeName(pick.map)
	if pick.map ~= Story.map() then
		if Story.travel(pick.map, "better for this task") then return true end
		Job.pick = nil
		return false
	end
	return grindTick(root)
end

-- ------------------------------ one Apex
function Job.clock(seconds) return string.format("%d:%02d", math.floor(seconds / 60), math.floor(seconds % 60)) end
-- Why this Apex cannot be fought now, or nil. 3703: one cooldown of its own and one shared by all of them.
function Job.apexWait(apex)
	local row, resting = apex.row, (Story.bad[apex.id] or 0) - os.clock()
	if apex.map ~= Story.map() and not Story.reach(apex.map) then return Story.placeName(apex.map) .. " is not open to you yet" end
	if (tonumber(row.RequiredPlayerLevel) or 0) > (Story.level() or 999) then return "needs trainer level " .. row.RequiredPlayerLevel end
	if Story.CAVEAPEX[apex.spawn] and not Story.caveOpen() then return "lives behind the vines on Route 1, which need Cut" end
	local open, readyAt = Story.apexOpen(apex.spawn, row)
	if not open then
		if readyAt then return "fights again in " .. Job.clock(math.max(0, readyAt - workspace:GetServerTimeNow())) end
		local ok, quest = pcall(function() return lib("QuestDefs").find(row.BlockerQuest).displayName end)
		return ok and quest and "needs the quest " .. quest .. " first" or "is not open to you yet"
	end
	if apex.level > leadLevel() + 4 then return "is too strong: Lv " .. apex.level end
	if apex.night and Lighting.ClockTime >= 6 and Lighting.ClockTime < 18 then return "only comes out at night" end
	if resting > 0 then return ((Job.apexWhy or {})[apex.id] or "was set aside") .. ", next try in " .. Job.clock(resting) end
	return nil
end
function Job.apexRest(apex, seconds, why)
	Job.apexWhy = Job.apexWhy or {}
	Job.apexWhy[apex.id], Story.bad[apex.id], Job.duel = why, os.clock() + seconds, nil
	Log.info(string.format("task: %s set aside for %ds: %s", apex.id, seconds, why))
end
-- Goes to one Apex and challenges it. False and why when that is not possible now.
function Job.apex(root, id, label)
	local apex, now = Job.apexes()[id], os.clock()
	local wait = apex and Job.apexWait(apex) or not apex and "is not in this version"
	if wait then return false, wait end
	S.goal = label
	if apex.map ~= Story.map() then
		if Story.travel(apex.map, label) then return true end
		if not Story.sameServer(apex.map) and Story.cross(apex.map, "task:" .. apex.map) then return true end
		Job.apexRest(apex, 300, "could not travel there")
		return false, "could not be reached"
	end
	if S.autoHeal and partyHealth() < 75 and now > (S.healHold or 0) then S.healing = true return true end
	if partyHealth() < 50 then return false, "waits until the team is healed" end
	local model, folder = nil, workspace:FindFirstChild("WorldEleons")
	for _, each in ipairs(folder and folder:GetChildren() or {}) do
		if each:IsA("Model") and each:GetAttribute("IsApex") and each:GetAttribute("ApexSpawnId") == apex.spawn and type(each:GetAttribute("EntityId")) == "string" then model = each end
	end
	Job.apexAt = Job.apexAt or {}
	if model then
		local pos = model:GetPivot().Position
		Job.apexAt[id], Job.apexGone = pos, nil
		if model:GetAttribute("IsAsleep") then return false, "is asleep" end
		setStatus("Walking to " .. apex.name)
		local there = walkTo(pos, 12, 8)
		if there == false then
			Job.misses[id] = (Job.misses[id] or 0) + 1
			Job.apexRest(apex, math.min(7200, 300 * 2 ^ (Job.misses[id] - 1)), "no way there")
		elseif there and due("farm-apex", 12) then
			if Story.challenge(model, model:GetAttribute("EntityId")) then Job.duel, Job.misses[id], Job.refused = { apex = apex, at = now }, nil, nil
			else
				Job.refused = (Job.refused or 0) + 1
				if Job.refused >= 3 then Job.refused = nil; Job.apexRest(apex, 300, "the game refused the fight") end
			end
		end
		return true
	end
	-- Not in sight: its spawn mark (3704), or where it stood last time, or a look around in the grass of its route.
	local post = Job.apexAt[id]
	for _, mark in ipairs(post and {} or CollectionService:GetTagged("ApexEleonSpawn")) do
		if mark:GetAttribute("ApexSpawnId") == apex.spawn and mark:IsDescendantOf(workspace) then post = positionOf(mark) end
	end
	Job.apexGone = Job.apexGone or now
	if now - Job.apexGone > (post and 90 or 240) then
		Job.apexGone = nil
		Job.apexRest(apex, 300, "it was not there")
		return false, "was not there"
	end
	setStatus("Looking for " .. apex.name)
	if not post then return grindTick(root) end
	if walkTo(post, 15, 20) == false then Job.apexGone = nil; Job.apexRest(apex, 600, "no way there") end
	return true
end
-- A wild fight that ended right after a challenge was that Apex.
function Job.dueled(won, battle)
	local duel = Job.duel
	Job.duel = nil
	if not duel or battle.trainer or (battle.at or 0) - duel.at > 30 then return end
	Log.info(string.format("task: %s %s", duel.apex.id, won and "beaten" or "lost"))
	if not won then Job.apexRest(duel.apex, 1800, "lost the last fight") end
end

-- ------------------------------ the tasks
Job.modes = {}
function Job.best(who)
	return Job.choose("level:" .. who, function(row) return Job.trainerXp(row.id, who) end, function(species, level) return Job.xp(species, level, false, who) end)
end
function Job.level(root, who, why)
	local pick = Job.best(who)
	-- No trainer is worth going to now: an Apex close by comes before the grass.
	if not (pick and pick.id) and S.autoApex and not Story.running() and (CFG.mode == "trainer" or CFG.mode == "team" or CFG.mode == "quests") and apexTick(root) then
		S.goal = (why or "Levelling") .. ": Apex"
		return true
	end
	-- Story.survive presses Ready once the team is fit; until then it is plain grass.
	Story.wantRun = pick and not pick.id and pick.map == Story.map() and not Story.running() and Job.runs(pick.map) and pick.map or nil
	return Job.act(root, pick, why or "Levelling")
end
-- The lowest of the six, and its id.
function Job.lowest()
	local inv, low, id = inventory(), nil, nil
	for slot, record in party() do
		if not low or (record.Level or 1) < low then low, id = record.Level or 1, inv:GetPartySlotEleonId(slot) end
	end
	return low, id
end
function Job.modes.trainer(root)
	local mine, goal = Story.level(), math.min(CFG.goalLevel, 60)
	if not mine then return false end
	if mine >= goal then Job.finish(string.format("Trainer level %d reached", mine)) return true end
	S.jobNote = string.format("Trainer level %d of %d", mine, goal)
	pcall(function() Job.meter(tonumber(playerData().attributes.experience) or 0, "trainer XP") end)
	return Job.level(root, "trainer", "Trainer level")
end
function Job.modes.team(root)
	local goal, low, id = math.min(CFG.goalLevel, Story.cap), Job.lowest()
	if not low then return false end
	if low >= goal then Job.finish(string.format("Your whole team is level %d or higher", goal)) return true end
	S.jobNote = string.format("Lowest of the team is level %d of %d", low, goal)
	-- The one in front gets twice as much, so the weakest leads wherever it can win.
	local info, pick = S.patch and S.patch:IsDescendantOf(workspace) and patchInfo(S.patch), Job.pick
	local foe = pick and (pick.id and pick.level + 2 or info and info.MaxLevel + (Story.running() and tonumber(Story.run.Rank) or 0))
	Job.want({ lead = foe and foe <= low + 1 and id or nil, mark = "team" })
	return Job.level(root, "team", "Team level")
end
function Job.want(need)
	need.job, need.optional, need.foes, need.seek, need.catch = "task", false, {}, need.seek or {}, need.catch or {}
	need.mark = "task " .. need.mark .. " " .. tostring(need.lead)
	Job.need = need
end
function Job.modes.money(root)
	local have = Story.credits()
	if CFG.goalMoney > 0 and have >= CFG.goalMoney then Job.finish(string.format("You have %d credits", have)) return true end
	S.jobNote = CFG.goalMoney > 0 and string.format("%d of %d credits", have, CFG.goalMoney) or string.format("%d credits", have)
	Job.meter(have, "credits")
	return Job.earn(root)
end
-- ------------------------------ route quests that pay (3122 ROUTE_JOB, 3834)
-- The people on the routes give up to six quests each, in order. Doing a whole line again pays more than the first time
-- (Route 3: up to 13200 credits for one), and a line starts over 24 hours after its last step. One such quest can be open at a time.
Job.HARD = {
	{ "^QuestHatchlings", "needs many hatched eggs" }, { "^QuestTrainedHatchlings", "needs many hatched eggs" }, { "^PainterPlateShowcase", "needs you to show plates" },
	{ "Rematch_Victrious", "needs Victrious beaten with one certain Eleon" },
}
function Job.payText(id)
	local row, State = (lib("Sheets").QuestsV2 or {})[id], lib("QuestState")
	local ok, again = pcall(State.everCompleted, playerData(), id)
	-- 3832 findRewardOverride: the repeat rewards count once it has ever been completed.
	return tostring(row and (ok and again and row.RepeatRewards or row.Rewards))
end
function Job.credits(id) return tonumber(string.match(Job.payText(id), "Credits%*(%d+)")) or 0 end
-- The same as a list, item -> number.
function Job.prizes(id)
	local out = {}
	for part in string.gmatch(Job.payText(id), "[^,]+") do
		part = string.match(part, "^%s*(.-)%s*$")
		local name, count = string.match(part, "^(.-)%*(%d+)$")
		name = name or part
		if name ~= "" and string.sub(name, 1, 1) ~= "$" then out[name] = (out[name] or 0) + (tonumber(count) or 1) end
	end
	return out
end
function Job.jobName(id)
	local def = lib("QuestDefs").find(id)
	return tostring(def and def.displayName or id)
end
function Job.homeOf(id)
	for _, marker in ipairs((lib("QuestDefs").find(id) or {}).markers or {}) do if marker.kind == "map" then return marker.name end end
	return nil
end
-- Why this one is not for autoplay, or nil.
function Job.hard(id)
	for _, child in ipairs(lib("QuestDefs").listChildren(id)) do
		local names = {}
		if child.completionCondition then lib("Dsl").collectArguments(child.completionCondition, "ATTRDELTA", names) end
		for _, name in ipairs(names) do
			for _, row in ipairs(Job.HARD) do if string.find(name, row[1]) then return row[2] end end
			if name == "NpcDefeatedCount_Victrious" then
				-- Fine on a day he can still be beaten; else it would keep every other quest waiting.
				local reset = tonumber(playerData().attributes.BossResetAt_Victrious)
				if CFG.bossLog ~= "" or lib("Rematch").getState("Victrious") ~= "rematch" or not reset or workspace:GetServerTimeNow() < reset + 60 then return "needs Victrious beaten" end
			end
		end
	end
	return nil
end
-- Average pay of this quest and those that come after it in the same line, up to the first one that is not for autoplay.
-- With `value` (a list of items -> what it is worth) the line counts up to where it pays best: Allie's sixth quest has the
-- Refined Powder, and the five before it have to be done first.
function Job.lineWorth(id, value)
	local def, sum, n, top = lib("QuestDefs").find(id), 0, 0, 0
	local line, steps = def and def.npcLine, {}
	local function pay(quest) return value and value(Job.prizes(quest)) or not value and Job.credits(quest) or 0 end
	if not line then return not Job.hard(id) and pay(id) or 0 end
	for _, job in ipairs(lib("Jobs").listJobs()) do
		if job.npcLine and job.npcLine.firstQuest == line.firstQuest then steps[job.npcLine.step] = job.questId end
	end
	local at = line.step
	while steps[at] and not Job.hard(steps[at]) do
		sum, n, at = sum + pay(steps[at]), n + 1, at + 1
		top = math.max(top, sum / n)
	end
	return value and top or n > 0 and sum / n or 0
end
-- The best quest somebody on an open route offers now, for credits or for the items `value` looks for.
function Job.bestOffer(value)
	local data, best, now, level = playerData(), nil, os.clock(), leadLevel()
	for _, route in lib("Data").getRouteNames() do
		local range = Story.wildLevels(route)
		if (not range or range[1] <= level + 2) and (route == Story.map() or Story.sameServer(route) and Story.reach(route) and now > (Story.bad["travel:" .. route] or 0)) then
			for giver, status in lib("Jobs").listGiverStatuses(data, route) do
				local id = status.QuestId
				if id and not status.LockReason and not status.AvailableAt and (CFG.playStory or status.Completed) and now > math.max(Story.bad["offer:" .. giver] or 0, Story.bad["job:" .. id] or 0) then
					local pay = Job.credits(id)
					local worth = (value or pay > 0) and Job.lineWorth(id, value) * (route == Story.map() and 1 or 0.9) or 0
					if worth > 0 and (not best or worth > best.worth or worth == best.worth and id < best.id) then best = { id = id, giver = giver, map = route, pay = pay, worth = worth } end
				end
			end
		end
	end
	return best
end
-- The open quest, or the one to take next, and what it pays. Nil when there is none to work on.
-- With `value` it is for items, and `mark` says for which.
function Job.paid(value, mark)
	local now = os.clock()
	if Job.offered and Job.offeredFor == mark and now - Job.offeredAt < 6 then return Job.offered.id, Job.offered.worth end
	local ok, found = pcall(function()
		local Jobs = lib("Jobs")
		if not Jobs or not Jobs.findActive or not Jobs.listJobs or not lib("QuestDefs").listChildren then return {} end
		local active = Jobs.findActive(playerData())
		if active then
			local hard, pay = Job.hard(active), Job.credits(active)
			if value then
				-- Only one can be open, so another one is finished first, but only if somebody has what is wanted after it.
				local some = false
				for _, job in ipairs(Jobs.listJobs()) do some = some or value(Job.prizes(job.questId)) > 0 and not Job.hard(job.questId) end
				if not some then return {} end
			end
			if hard or pay <= 0 and not value then return { stuck = Job.jobName(active) .. " " .. (hard or "pays nothing") } end
			return { id = active, active = true, pay = pay, worth = pay }
		end
		return Job.bestOffer(value) or {}
	end)
	if not ok and due("paid-error", 300) then Log.err("paid quests", found) end
	Job.offered, Job.offeredAt, Job.offeredFor = ok and found or {}, now, mark
	return Job.offered.id, Job.offered.worth
end
function Job.shelve(id, seconds, why)
	Story.bad["job:" .. id], Job.workNeed, Job.offered = os.clock() + seconds, nil, nil
	Log.info(string.format("paid quest %s set aside for %ds: %s", id, seconds, why))
	return false
end
function Job.paidTick(root)
	local offer, now = Job.offered, os.clock()
	if not offer or not offer.id or now < (Story.bad["job:" .. offer.id] or 0) then return false end
	local label = string.format("Quest %s, %d credits", Job.jobName(offer.id), offer.pay)
	if Job.toldPaid ~= offer.id .. tostring(offer.active) then
		Job.toldPaid = offer.id .. tostring(offer.active)
		Log.info(string.format("paid quest %s (%s): %d credits", offer.id, offer.active and "open" or "to take from " .. offer.giver, offer.pay))
	end
	local busy = false
	if offer.active then busy = Job.work(root, offer.id, label) else busy = Job.take(root, offer, label) end
	if busy then S.jobNote = (S.jobNote and S.jobNote .. "  •  " or "") .. label end
	return busy
end
function Job.take(root, offer, label)
	S.goal = "Taking: " .. label
	local key, now = "offer:" .. offer.giver, os.clock()
	if now < (Story.bad[key] or 0) then Job.offered = nil return false end
	if offer.map ~= Story.map() then
		if Story.travel(offer.map, "a quest that pays") then return true end
		Story.bad[key], Job.offered = now + 300, nil
		return false
	end
	for _, tag in ipairs({ "SpawnedNPC", "NpcObjective" }) do
		for _, npc in ipairs(CollectionService:GetTagged(tag)) do
			if (npc:GetAttribute("NpcPlacementName") == offer.giver or npc:GetAttribute("NPC_ID") == offer.giver) and npc:IsDescendantOf(workspace) and positionOf(npc) then
				-- Accepted a moment ago: the next look finds it open.
				if Story.hereAt and Story.key == key then Job.offeredAt = math.min(Job.offeredAt, now - 4) end
				return Story.go(root, { Marker = { kind = "npc", name = offer.giver }, Key = key, Adornee = npc, Label = "Taking: " .. label, quest = offer.id, offer = true, last = true })
			end
		end
	end
	local post = Job.post(offer.giver)
	if post and ((post - root.Position) * FLAT).Magnitude > 15 then
		setStatus("Walking to the quest giver")
		if walkTo(post, 12, 20) ~= false then return true end
	end
	Story.bad[key], Job.offered = now + 1800, nil
	Log.info(string.format("paid quest %s: %s %s", offer.id, offer.giver, post and "could not be reached" or "has no known place"))
	return false
end
-- The tracked quest decides where the game's marker points.
function Job.track(id)
	local Feed = lib("Feed")
	if not Feed or not Feed.SelectedQuest then return end
	Job.tracked = id
	if Story.focused == id and not due("track", 10) then return end
	pcall(function() if lib("Fusion").peek(Feed.SelectedQuest) ~= id then Feed.SelectedQuest:set(id) end end)
	Story.focused = id
end
function Job.marker(root, id)
	local home = Job.homeOf(id)
	if home and home ~= Story.map() and Story.travel(home, "paid quest") then return true end
	local ok, target = pcall(Story.marked, leadLevel())
	if not ok then if due("paid-marker", 300) then Log.err("paid quest marker", target) end return false end
	if not target or target.Marker.trackerQuestId ~= id then return false end
	return Story.go(root, target)
end
-- Wild fights on one of `routes`, best where the wanted ones live.
function Job.wild(root, id, routes, label)
	local here, best, most = Story.map(), nil, 0
	S.goal = label
	if next(routes) and not routes[here] then
		for route, score in routes do
			if score > most and Story.sameServer(route) and Story.reach(route) and os.clock() > (Story.bad["travel:" .. route] or 0) then best, most = route, score end
		end
		return best ~= nil and Story.travel(best, "paid quest")
	end
	local seek = Story.need and Story.need.seek or {}
	if next(seek) then
		local info = S.patch and S.patch:IsDescendantOf(workspace) and patchInfo(S.patch)
		if not info or Story.yield(info, seek) <= 0 then
			local patch = findPatch(root)
			info = patch and patchInfo(patch)
			if info and Story.yield(info, seek) > 0 then S.patch = patch
			elseif Job.homeOf(id) == here and Job.marker(root, id) then return true end
		end
	end
	return grindTick(root)
end
-- One step of the open quest. False when nothing can be done for it now, so other ways to earn go on.
function Job.work(root, id, label)
	local now, data = os.clock(), playerData()
	Job.track(id)
	local step = lib("Jobs").findNextObjective(data, id)
	-- Everything is done: the game's marker leads to whoever pays, and claimTick takes what can be claimed from afar.
	if not step then Job.workNeed = nil; S.goal = label return Job.marker(root, id) end
	if not Job.workNeed or Job.workNeed.step ~= step.questId or now - Job.workAt > 3 then
		local ok, need = pcall(Story.read, true)
		if not ok then if due("paid-read", 300) then Log.err("paid quest", need) end return Job.shelve(id, 900, "cannot be read") end
		if not need then return Job.marker(root, id) end
		if not Job.workNeed or Job.workNeed.mark ~= need.mark then S.patch = nil; Log.info("paid quest step " .. need.mark) end
		Job.workNeed, Job.workAt, Job.workParts = need, now, Story.partsOf(step)
	end
	local need, home = Job.workNeed, Job.homeOf(id)
	Job.need, Story.need = need, need
	S.goal = label
	if need.lead and not CFG.autoTeam and inventory():GetPartySlotEleonId(1) ~= need.lead then
		return Job.shelve(id, 1800, "needs another Eleon in front, and picking the team is off")
	end
	local plan = need.plan
	if plan then
		if plan.blocked then return Job.shelve(id, 7200, "recipe is locked or Auto craft is off") end
		if plan.credits > Job.credits(id) * 0.7 then return Job.shelve(id, 7200, "the crafting costs more than it is worth") end
		if next(plan.missing) == nil then
			if due("task-craft", 4) then
				local done, why = Job.make(plan)
				Job.workNeed = nil
				if not done then return Job.shelve(id, 900, "crafting was refused: " .. tostring(why)) end
			end
			return true
		end
		if next(plan.missing) == "Credits" and next(plan.missing, "Credits") == nil then return false end
		local busy = Job.gather(root, plan, true)
		Job.need = need
		return busy
	end
	local routes = need.routes and next(need.routes) and need.routes or home and { [home] = 1 } or {}
	-- "Catch it on this route" counts nowhere else, wherever else it lives.
	for _, part in ipairs(Job.workParts) do
		local only = part.attr and string.match(part.attr, "^Stats%.%a+%.([^%.]+)%.")
		if only and Story.route(only) then routes = { [only] = 1 } break end
	end
	if next(need.catch) then
		if Story.storageLeft() <= 0 then return false end
		if Story.plain() < 2 then
			local plates = Job.planFor("Hexaplate", 3)
			if not plates.blocked and next(plates.missing) == nil then
				if due("task-craft", 4) and not Job.make(plates) then return Job.shelve(id, 900, "no plates can be made") end
				return true
			end
			local credits = plates.missing.Credits
			if not plates.blocked and not credits then
				local busy = Job.gather(root, plates, true)
				Job.need = need
				return busy
			end
			-- Without a plate it would only be knocked out: earn first.
			if Story.plates() == 0 then return false end
		end
		return Job.wild(root, id, routes, label)
	end
	for _, part in ipairs(Job.workParts) do
		local attr = part.attr
		local spawn
		for name in attr and lib("Sheets").ApexSpawns or {} do
			if attr == "ApexWins_" .. name or string.find(attr, "." .. name .. ".", 1, true) or string.find(attr, "Survived_" .. name .. ".", 1, true) then spawn = name end
		end
		if spawn then
			local busy, why = Job.apex(root, "apex:" .. spawn, label)
			if busy then return true end
			if due("paid-apex", 300) then Log.info(string.format("paid quest: %s %s", spawn, tostring(why))) end
		elseif attr and string.find(attr, "^NpcDefeatedCount_") then
			-- Victrious has his own place at the top of Job.earn.
			local npc = string.match(attr, "^NpcDefeatedCount_(.+)$")
			if npc ~= "Victrious" and Job.book()[npc] and Job.ready(Job.book()[npc]) and Job.fight(root, npc, label) then return true end
		elseif attr and (string.find(attr, "Trainer_", 1, true) or string.find(attr, "_npc_", 1, true)) then
			local pick = Job.choose("paid:" .. id, function(row) return (not home or row.map == home) and 1 or 0 end)
			if Job.act(root, pick, label) then return true end
		elseif attr and string.find(attr, "NightFaints", 1, true) and Lighting.ClockTime >= 6 and Lighting.ClockTime < 18 then
			-- By day the rest goes on.
		elseif attr and (string.find(attr, "^EnragedFaints_") or string.find(attr, "Pack_", 1, true) or string.find(attr, "Gengatome", 1, true)) then
			if Job.marker(root, id) then return true end
			return Job.wild(root, id, home and { [home] = 1 } or {}, label)
		elseif part.tag or string.find(attr, "^QuestLevels_") or string.find(attr, "^EvolvedInto_") then
			-- The one that has to grow stands in front (need.lead).
			if need.use then return false end
			if next(need.seek) then return Job.wild(root, id, routes, label) end
			if need.lead then
				local busy = Job.level(root, "all", label)
				Story.wantRun = nil
				return busy
			end
			return Job.marker(root, id)
		else return Job.wild(root, id, routes, label) end
	end
	return false
end
-- Biggest first (3026): Victrious 7000 and Marin 840 once a day, quests 500 to 2500, keepers 208 and 360, then chests.
function Job.earn(root)
	if Story.boss(root) then S.goal = "Money: Victrious, 7000 credits" return true end
	if Story.keeperFight(root) then S.goal = "Money: Marin, 840 credits" return true end
	if CFG.alsoQuests then
		-- The big route quests go before the daily ones (500 credits each), the small ones after them.
		local id, pay = Job.paid()
		if id and pay >= 500 and Job.paidTick(root) then return true end
		local stuck = Job.offered and Job.offered.stuck
		if stuck and S.jobNote then S.jobNote = S.jobNote .. "  •  finish or drop this quest yourself, it blocks the others: " .. stuck end
		if Job.quests(root) then return true end
		if id and pay < 500 and Job.paidTick(root) then return true end
	end
	if Job.act(root, Job.choose("money", function(row) return Job.awards(row.id).Credits or 0 end), "Money") then return true end
	if Story.tour(root) then S.goal = "Money: chests" return true end
	return false
end
-- Daily and weekly quests still open, by kind (3122: Daily_TrainerBattle_1, Weekly_Catch_2, EventDaily_CraftHexaplate_3 ...).
function Job.open()
	if Job.openAt and os.clock() - Job.openAt < 10 then return Job.opened, Job.openCount end
	local open, count = {}, 0
	local ok, list = pcall(Story.questViews)
	if not ok and due("quest-views", 300) then Log.err("daily quests", list) end
	for _, entry in ipairs(ok and list or {}) do
		local kind, size = string.match(tostring(entry.questId), "^%a-[DW][ae][ie]k?ly_(%a+)_(%d+)$")
		-- EventDaily quests pay Petal Coins, not credits.
		if kind and not (CFG.mode == "money" and string.find(entry.questId, "^Event")) and not entry.completed and not entry.claimable and (tonumber(entry.progressAlpha) or 0) < 1 then
			count = count + 1
			open[kind] = open[kind] or { id = entry.questId, n = tonumber(size) or 1, name = tostring(entry.description or entry.displayName or kind) }
		end
	end
	Job.openAt, Job.opened, Job.openCount, Job.loaded = os.clock(), open, count, ok
	return open, count
end
-- Works on the open quests that can be done now, quickest first. Playtime and login quests finish by themselves.
function Job.quests(root)
	local open, now = Job.open(), os.clock()
	for kind, item in { CraftHealPotion = "Heal Potion", CraftHexaplate = "Hexaplate" } do
		if open[kind] and now > (Story.bad["task:" .. kind] or 0) then
			local plan = Job.planFor(item, 1)
			if not next(plan.missing) and not plan.blocked then
				if due("task-craft", 4) then
					if Job.make(plan) then Job.openAt = nil else Story.bad["task:" .. kind] = now + 900 end
				end
				S.goal = "Quest: " .. open[kind].name
				return true
			end
		end
	end
	if open.TrainerBattle then
		if Job.act(root, Job.choose("duel", function(row) return 1 end), "Quest: beat trainers") then return true end
	end
	if open.Apex and S.autoApex and apexTick(root) then return true end
	if open.Catch and Story.plates() > 0 and Story.storageLeft() > 0 then
		Story.catch = "*"
		if Job.act(root, Job.choose("catch", nil, function() return 1 end), "Quest: " .. open.Catch.name) then return true end
	end
	Story.catch = nil
	if open.Pvp and Story.survivalDone() and Job.survive(root, open.Pvp.n == 2 and 10 or 5) then return true end
	if open.HatchEgg and Story.keeperFight(root) then S.goal = "Quest: Marin may drop an egg" return true end
	if open.Items then
		if Story.tour(root) then S.goal = "Quest: collecting items" return true end
		local function sum(list) local n = 0 for item, count in list do if item ~= "Credits" then n = n + count end end return n end
		if Job.act(root, Job.choose("items", function(row) return sum(Job.awards(row.id)) end, Job.dropSum), "Quest: collecting items") then return true end
	end
	return false
end
function Job.dropSum(species)
	if not Job.drops then
		-- droppers() builds the whole table once; turn it round.
		Story.droppers("")
		Job.drops = {}
		for _, from in Story.dropCache do for name, chance in from do Job.drops[name] = (Job.drops[name] or 0) + chance end end
	end
	return Job.drops[species] or 0
end
function Job.leaveRun()
	for _, name in lib("Data").getRouteNames() do
		if name ~= Story.map() and Story.sameServer(name) and Story.reach(name) and Story.travel(name, "next hunt") then Job.openAt = nil return true end
	end
	return false
end
-- One run up to the wanted rank, then out and the next one.
function Job.survive(root, rank)
	local now = os.clock()
	if now < (Story.bad["task:run"] or 0) then return false end
	if Story.running() then
		Story.wantRun, Job.runAt = nil, nil
		S.goal = string.format("Quest: Route Survival, rank %s of %d", tostring(Story.run.Rank), rank)
		if (tonumber(Story.run.Rank) or 0) >= rank then
			if Job.leaveRun() then return true end
		end
		return grindTick(root)
	end
	S.goal = "Quest: starting Route Survival"
	if not Story.open(Story.RUIN) then return false end
	if Story.map() ~= Story.RUIN then
		if Story.travel(Story.RUIN, "survival quest") then return true end
		Story.bad["task:run"] = now + 300
		return false
	end
	if partyHealth() < 75 then
		if now > (S.healHold or 0) then S.healing = true end
	else
		Job.runAt = Job.runAt or now
		Story.wantRun = Story.RUIN
		if now - Job.runAt > 180 then Job.runAt, Story.wantRun, Story.bad["task:run"] = nil, nil, now + 1800 return false end
	end
	return grindTick(root)
end
function Job.modes.quests(root)
	local open, count = Job.open()
	if not Job.loaded then return false end
	S.jobNote = count > 0 and string.format("%d daily and weekly quests open", count) or "All daily and weekly quests are done, waiting for new ones"
	if count > 0 and Job.quests(root) then return true end
	local wait = open.HatchEgg and Job.eggCount() == 0 and "no egg to hatch" or open.Catch and Story.plates() == 0 and "no plates left" or nil
	if wait then S.jobNote = S.jobNote .. " (" .. wait .. ")" end
	return false
end

-- ------------------------------ crafting
function Job.planFor(item, n, asked)
	if Job.plan and Job.plan.item == item and Job.plan.n == n and Job.plan.asked == asked and os.clock() - Job.plan.at < 4 then return Job.plan.plan end
	local plan = Story.planCraft({ { item = item, n = n } }, asked)
	Job.plan = { item = item, n = n, asked = asked, at = os.clock(), plan = plan }
	return plan
end
function Job.make(plan)
	Job.plan = nil
	for _, step in ipairs(plan.steps) do
		local done, why = Story.make(step)
		Log.info(string.format("task craft %s x%d ok=%s %s", tostring(step.item), step.n, tostring(done), tostring(why)))
		if not done then return false, tostring(why) end
		S.claims = S.claims + 1
	end
	return true
end
-- How much of what is missing a list of items (item -> number) covers. One of what is short counts for more than one of what
-- is needed by the dozen. `rare`: only what no trainer and no wild Eleon has.
function Job.covers(plan, loot, rare)
	local sum = 0
	for item, n in plan.missing do
		if item ~= "Credits" and loot[item] and not (rare and Job.common(item)) then sum = sum + math.min(1, loot[item] / n) end
	end
	return sum
end
function Job.common(item)
	local known = (Job.commons or {})[item]
	if known ~= nil then return known end
	local book, found = Job.book(), next(Story.droppers(item)) ~= nil
	for id, row in book do found = found or not row.boss and (Job.awards(id)[item] or 0) > 0 end
	if next(book) then Job.commons = Job.commons or {}; Job.commons[item] = found end
	return found
end
-- The Apex that brings the most of what is missing and can be fought now: when it beats `pick`, or when nobody else has
-- something it drops (Legendary Plate Scrap, Refined Powder and Faded Scroll in 3026 and 3155). Without one, the second
-- value says what the best of them waits for.
function Job.apexFor(plan, pick)
	local best, wait, most = nil, nil, 0
	for id, apex in Job.apexes() do
		local sum = Job.covers(plan, Job.awards(id))
		if sum > 0 then
			local why = Job.apexWait(apex)
			local rare = Job.covers(plan, Job.awards(id), true)
			local rate = sum / (Job.pace.trainer + 40)
			if Job.apexPick == id then rate = rate * 1.5 end
			if why then
				if sum > most then wait, most = apex.name .. " " .. why, sum end
			elseif (rare > 0 or not pick or rate > pick.rate) and (not best or rare > best.rare or rare == best.rare and (rate > best.rate or rate == best.rate and id < best.id)) then
				best = { id = id, name = apex.name, level = apex.level, rate = rate, rare = rare }
			end
		end
	end
	if (best and best.id) ~= Job.apexPick then
		Job.apexPick = best and best.id
		if best then Log.info(string.format("gather %s: %s", tostring(plan.short), best.id)) end
	end
	return best, wait
end
-- Where the missing materials come in fastest (trainers who pay them, or the wild ones that drop them), what to look for
-- in the grass, and whether only credits are missing.
function Job.source(plan)
	local seek, known, only = {}, false, true
	for item in plan.missing do
		if item ~= "Credits" then
			only = false
			for species, chance in Story.droppers(item) do seek[species] = (seek[species] or 0) + chance; known = true end
		end
	end
	if only then return nil, seek, true end
	local function worth(row) return Job.covers(plan, Job.awards(row.id)) end
	local function drops(species)
		local sum = 0
		for item, n in plan.missing do if item ~= "Credits" then sum = sum + math.min(1, (Story.droppers(item)[species] or 0) / n) end end
		return sum
	end
	return Job.choose("gather:" .. tostring(plan.short), worth, known and drops or nil), seek, false
end
-- Trainers, wild ones and Apexes first. What they cannot give now: the two bosses who pay once a day, then the quest lines
-- that pay it. `plain` leaves those two out: for a quest's own materials, and for plates.
function Job.gather(root, plan, plain)
	local pick, seek, only = Job.source(plan)
	Job.want({ mark = "gather " .. tostring(plan.short), seek = seek, plan = plan })
	if only then return Job.earn(root) end
	local apex, wait = Job.apexFor(plan, pick)
	if apex then
		local busy, why = Job.apex(root, apex.id, string.format("Gathering: %s (Lv %d)", apex.name, apex.level))
		if busy then return true end
		wait = apex.name .. " " .. tostring(why)
	end
	if Job.act(root, pick, "Gathering") then return true end
	if not plain then
		if Job.covers(plan, Job.awards("Victrious")) > 0 and Story.boss(root, true) then S.goal = "Gathering: Victrious" return true end
		if Job.covers(plan, Job.awards(Job.MARIN)) > 0 and Story.keeperFight(root) then S.goal = "Gathering: Marin" return true end
		if CFG.alsoQuests then
			Job.paid(function(loot) return Job.covers(plan, loot) end, "items:" .. tostring(plan.short))
			if Job.paidTick(root) then return true end
			local stuck = Job.offered and Job.offered.stuck
			if stuck then S.jobNote = S.jobNote .. "  •  finish or drop this quest yourself, it blocks the others: " .. stuck end
		end
	end
	S.jobNote = S.jobNote .. ". " .. (wait or "Waiting for a trainer or chest that has it")
	return Story.tour(root)
end
-- "Farm plates when I run out": from the last plate until there is a stock again. Hexaplates need no workbench level; the
-- better ones for rares are still made by Story.brew. Returns true while it owns movement.
Job.STOCK = 10
function Job.refill(root)
	local now = os.clock()
	local on = CFG.farmPlates and (S.autoHunt or Job.on() and CFG.mode ~= "craft" or not Job.on() and Story.hunting() and Story.main == false)
		and now >= (Story.bad.refill or 0) and not Story.sinking() and not Story.inPuzzle() and inventory() ~= nil
	-- The good plates are not thrown at one whose passive nobody knows yet.
	local have = on and (Story.sifting() and Story.plain() or Story.plates()) or 0
	if on and not Job.refilling and have == 0 and Story.storageLeft() > 0 then
		Job.refilling, Job.need, Job.pick = true, nil, nil
		Log.info("out of plates: farming materials for " .. Job.STOCK)
	end
	if not Job.refilling then return false end
	local function over(why, wait)
		Log.info("plate farming over: " .. why)
		Job.refilling, Job.need, Job.pick, S.jobNote, S.patch, Story.stageAt, dueAt.study = nil, nil, nil, nil, nil, 0, nil
		if wait then Story.bad.refill = now + wait end
		return false
	end
	if not on then return over("something else goes first") end
	if have >= Job.STOCK then return over(have .. " plates") end
	-- Switched on by the user for exactly this, so it also crafts with "Auto craft" off.
	local plan = Job.planFor("Hexaplate", Job.STOCK - have, true)
	if plan.blocked then return over("the recipe is locked", 1800) end
	local ready = next(plan.missing) == nil
	if Story.running() then
		-- 3842: nothing can be crafted in a run, and leaving ends it. Only when there is something to go for.
		if not (ready or Job.source(plan) or plan.missing.Credits) or not due("refill-leave", 20) then return false end
		Story.wantRun = nil
		return Job.leaveRun()
	end
	Story.main, Story.cache, Story.recruit, Story.catch, Story.wantRun = false, nil, nil, nil, nil
	S.jobNote = "Out of plates: " .. (ready and "crafting" or (string.gsub(tostring(plan.short), "^Gathering", "still needs")))
	local function craft(what)
		stopWalk()
		if not due("refill-craft", 4) then return true end
		S.goal = "Crafting plates"
		local done, why = Job.make(what)
		-- The bag needs a moment to show them.
		return over(done and "crafted" or "refused, " .. tostring(why), done and 15 or 60)
	end
	if ready then return craft(plan) end
	-- As many as there is enough for: a few plates now beat ten much later.
	local function fewer()
		for n = Job.STOCK - have - 1, 1, -1 do
			local less = Story.planCraft({ { item = "Hexaplate", n = n } }, true)
			if not less.blocked and next(less.missing) == nil then return less end
		end
		return nil
	end
	if plan.missing.Credits and next(plan.missing) == "Credits" and next(plan.missing, "Credits") == nil then
		local less = fewer()
		if less then return craft(less) end
		local busy
		if Job.on() then busy = Job.earn(root) else busy = Story.earn(root) end
		return busy or over("no way to earn credits now", 300)
	end
	if Job.gather(root, plan, true) then return true end
	local less = fewer()
	if less then return craft(less) end
	return over("nobody has the materials now", 300)
end
-- How many of an item the bag takes (0102, 3572: 10 for most cores, 20 for plates, 999 without a limit of its own).
function Job.cap(item)
	local caps = lib("ItemCap")
	local ok, cap = pcall(function() return caps.of(item) end)
	return ok and tonumber(cap) or nil
end
-- How many to make this round: no more than fit, 99 crafts at once (1377), and no more than the materials and the parts made
-- on the way fit into the bag, or the gathering would never end. 0 when not even one craft fits.
function Job.round(item, want, room)
	local yield = Story.recipes(true).item[item].yield
	local n = math.min(math.ceil(want / yield), math.floor(room / yield), 99)
	if n < 1 then return 0 end
	local key, memo = item .. "/" .. n, Job.rounds
	if memo and memo.key == key and os.clock() - memo.at < 30 then return memo.n end
	local function fits(crafts)
		local plan = Story.planCraft({ { item = item, n = crafts * yield } }, true, {})
		for part, count in plan.missing do
			if part ~= "Credits" and count > (Job.cap(part) or math.huge) then return false end
		end
		for i, step in ipairs(plan.steps) do
			if i < #plan.steps and step.vendor == "Crafting" and step.n * step.yield > (Job.cap(step.item) or math.huge) then return false end
		end
		return true
	end
	while n > 1 and not fits(n) do n = n - 1 end
	Job.rounds = { key = key, at = os.clock(), n = n * yield }
	return n * yield
end
-- A new choice on the Task page starts the count again and forgets an old refusal.
function Job.recraft()
	CFG.craftLeft, Job.plan, Job.craftedAt, Job.rounds, Story.bad["task:craft"] = 0, nil, nil, nil, nil
end
function Job.modes.craft(root)
	local item = CFG.craftItem
	local recipe = Story.recipes(true).item[item]
	if item == "" or not recipe then S.jobNote = "Pick something to craft on the Task page" return false end
	-- The bag needs a moment to show the last round; counting too early would make too many.
	if os.clock() < (Job.craftedAt or 0) then stopWalk() return true end
	local have, cap, full = bag()[item] or 0, Job.cap(item), CFG.craftFull
	if full and not cap then S.jobNote = "Cannot read how many " .. Job.itemName(item) .. " fit in the bag" return false end
	-- More than the bag takes at once is made in several rounds; `craftLeft` is what is still to come.
	local left = full and CFG.craftCount or CFG.craftLeft > 0 and CFG.craftLeft or CFG.craftCount
	local count = Job.round(item, left, cap and cap - have or math.huge)
	if count < 1 then Job.finish(string.format("Bag is full of %s: %d of %d", Job.itemName(item), have, cap)) return true end
	local label = full and string.format("%d %s (%d of %d)", count, Job.itemName(item), have, cap)
		or string.format("%d %s", count, Job.itemName(item)) .. (left > count and string.format(" (%d to go)", left) or "")
	local plan = Job.planFor(item, count, true)
	if plan.blocked then Job.finish("The recipe for " .. Job.itemName(item) .. " is not unlocked yet") return true end
	if next(plan.missing) then
		S.jobNote = label .. ": " .. string.gsub(tostring(plan.short), "^Gathering", "still needs")
		return Job.gather(root, plan)
	end
	if os.clock() < (Story.bad["task:craft"] or 0) then S.jobNote = Job.refused return false end
	S.goal, S.jobNote = "Crafting " .. label, "Crafting " .. label
	stopWalk()
	if due("task-craft", 4) then
		local asked = CFG.craftCount
		local done, why = Job.make(plan)
		-- The server takes a moment: the user may have picked something else meanwhile.
		if not Job.is("craft") or CFG.craftItem ~= item or CFG.craftCount ~= asked or CFG.craftFull ~= full then return true end
		if not done then
			Story.bad["task:craft"], Job.refused = os.clock() + 300, "Crafting was refused: " .. tostring(why)
			S.jobNote = Job.refused
		elseif full or left > count then
			if not full then CFG.craftLeft = left - count; saveConfig() end
			Job.craftedAt, Job.pick, Job.need = os.clock() + 5, nil, nil
		else Job.finish("Crafted " .. label) end
	end
	return true
end
function Job.itemName(id)
	local ok, name = pcall(function() local item = lib("Data").findItem(id) return item.displayName or item.DisplayName end)
	return ok and type(name) == "string" and name ~= "" and name or id
end

-- ------------------------------ one trainer over and over
function Job.modes.npc(root)
	local apex = Job.apexes()[CFG.farmNpc]
	if apex then
		local busy, why = Job.apex(root, apex.id, string.format("Farming %s (Lv %d)", apex.name, apex.level))
		S.jobNote = why and string.format("%s %s, levelling until then", apex.name, why) or "Farming " .. apex.name
		return busy
	end
	local row = Job.book()[CFG.farmNpc]
	if not row then S.jobNote = "Pick a trainer or an Apex on the Task page" return false end
	if row.id == "Victrious" then
		if Story.boss(root) then S.jobNote = "Fighting Victrious" return true end
		S.jobNote = "Victrious pays once a day: levelling until he is worth it"
		return false
	end
	if lib("Rematch").getState(row.id) == "cooldown" then
		local ok, text = pcall(function() return lib("Rematch").formatCooldown(lib("Rematch").getCooldownSeconds(row.id)) end)
		S.jobNote = row.name .. " fights again in " .. (ok and text or "a while") .. ", levelling until then"
		return false
	end
	if row.map ~= Story.map() and not Story.reach(row.map) then S.jobNote = Story.placeName(row.map) .. " is not open to you yet" return false end
	if Story.outmatched(row.id) then S.jobNote = row.name .. " is still too strong: levelling first" return false end
	S.jobNote = "Farming " .. row.name
	return Job.fight(root, row.id, string.format("Farming %s (Lv %d)", row.name, row.level))
end

-- Chests beside the way, only where they serve the task. Apexes wait for the trainers: Job.level takes them instead of grass.
function Job.side(what)
	if not Job.on() then
		-- A trainer who is ready goes before an Apex.
		local next = what == "apex" and Story.cache
		return not (next and string.sub(next.Key, 1, 8) == "trainer:" and os.clock() > (Story.bad[next.Key] or 0))
	end
	if what == "apex" then return false end
	return CFG.mode ~= "trainer" and CFG.mode ~= "team"
end
-- Returns true while it owns movement.
function Job.tick(root, level)
	Story.main, Story.cache, Story.trainTo, Story.recruit, Story.catch, Story.wantRun = false, nil, 0, nil, nil, nil
	if Story.sinking() then return grindTick(root) end
	if Story.running() then
		-- Leaving the route ends a run; only the survival quest wants one.
		local pvp = (CFG.mode == "quests" or CFG.mode == "money" and CFG.alsoQuests) and Job.open().Pvp
		if pvp and Job.survive(root, pvp.n == 2 and 10 or 5) then return true end
		-- Levelling goes on in the run it started, as long as nothing pays more than this grass.
		if Job.is("trainer", "team") and Job.runs(Story.map()) then
			local pick = Job.best(CFG.mode)
			if pick and not pick.id and pick.map == Story.map() then return Job.modes[CFG.mode](root, level) or grindTick(root) end
		end
		return due("task-leave", 20) and Job.leaveRun() or grindTick(root)
	end
	if Job.eggTrip(root) then return true end
	-- Only the Lobby is a dead end for a task: towns and gyms have trainers.
	if Story.map() == "Lobby" and Story.leave(level) then return true end
	if CFG.mode ~= "craft" and CFG.mode ~= "team" then Job.need = nil end
	S.goal = nil
	if Job.modes[CFG.mode](root, level) then return true end
	if not Job.on() then return true end
	-- Nothing to do for the task itself right now: experience is never wasted.
	local busy = Job.level(root, "all", "Levelling meanwhile")
	-- A run would only be left again for the next thing that pays.
	if not Job.is("trainer", "team") then Story.wantRun = nil end
	return busy or Story.betterRoute(level) or grindTick(root)
end

-- ------------------------------ eggs
-- 3762: the Incubator works in the Lobby only, has 3 to 6 places and takes 5 to 10 minutes. Skipping that costs Robux and is never asked for.
function Job.eggs()
	local Eggs, out = lib("Eggs"), {}
	for name, count in Eggs and bag() or {} do
		local ok, good = pcall(function() return Eggs.isEgg(name) and Eggs.canHatch(name) end)
		if ok and good then for _ = 1, math.min(count, 6) do out[#out + 1] = name end end
	end
	table.sort(out)
	return out
end
function Job.eggCount() return #Job.eggs() end
function Job.nest()
	local data, Rules, free, ready = playerData(), lib("Incubator"), {}, 0
	if not data or not Rules then return free, ready end
	pcall(function()
		local busy = {}
		for slot, row in data.hatchSlots do
			if type(row) == "table" and type(row.egg) == "string" and row.egg ~= "" then
				busy[tonumber(slot)] = true
				if (tonumber(row.readyAt) or math.huge) <= workspace:GetServerTimeNow() then ready = ready + 1 end
			end
		end
		for _, slot in ipairs(Rules.unlockedSlots(tonumber(data.attributes[lib("PlayerStats").ADDITIONAL_INCUBATOR_SLOTS]) or 0)) do
			if not busy[slot] then free[#free + 1] = slot end
		end
	end)
	return free, ready
end
-- In the Lobby: fills the free places.
function Job.lay()
	if not CFG.eggs or not S.autoHatch or Story.map() ~= "Lobby" or os.clock() < (Story.bad.lay or 0) or not due("lay", 5) then return end
	local free, eggs = Job.nest(), Job.eggs()
	for i = 1, math.min(#free, #eggs, math.max(0, Story.storageLeft())) do
		local done, why = request("INCUBATOR_START", free[i], eggs[i], "", "")
		Log.info(string.format("egg %s into place %d ok=%s %s", eggs[i], free[i], tostring(done), tostring(why)))
		if not done then Story.bad.lay = os.clock() + 300 return end
	end
end
-- A trip to the Lobby when an egg can go in, or a hatched one can only be taken there.
function Job.eggTrip(root)
	if not CFG.eggs or not S.autoHatch or Story.inPuzzle() then return false end
	if due("nest", 5) then
		local free, ready = Job.nest()
		Job.hatchWork = #free > 0 and Story.storageLeft() > 0 and Job.eggCount() > 0 and os.clock() > (Story.bad.lay or 0) or S.hatchRefused and ready > 0 and Story.storageLeft() > 0 or false
	end
	local now = os.clock()
	if Story.map() == "Lobby" then
		Job.lobbyAt = Job.lobbyAt or now
		if not Job.hatchWork or now - Job.lobbyAt > 40 then return false end
		stopWalk()
		setStatus("At the incubator")
		return true
	end
	Job.lobbyAt = nil
	if not Job.hatchWork or now < (Story.bad.nest or 0) then return false end
	Story.bad.nest = now + 1200
	S.goal = "Taking eggs to the incubator"
	return Story.sameServer("Lobby") and Story.travel("Lobby", "incubator") or not Story.sameServer("Lobby") and Story.cross("Lobby", "eggs")
end

-- ------------------------------ release
-- Off until the user switches it on, and then only for what was caught or hatched after that moment. Releasing cannot be undone,
-- so anything that cannot be read stops the whole round.
function Job.unwanted()
	local inv, data, Evolution = inventory(), playerData(), lib("Evolution")
	local sift = Story.sifting() and CFG.huntRelease and CFG.huntFrom > 0 and Story.hiddenOf(CFG.huntFor) or nil
	if not inv or not data or not Evolution or not (sift or CFG.release and CFG.releaseFrom > 0) then return {} end
	local keep, best, top, seen = {}, {}, {}, false
	for slot = 1, 6 do local id = inv:GetPartySlotEleonId(slot) if type(id) == "string" then keep[id] = true; seen = true end end
	if not seen then return {} end
	local function hold(value)
		for _, inner in value do if type(inner) == "string" then keep[inner] = true elseif type(inner) == "table" then hold(inner) end end
	end
	hold(data.eleonTeams)
	local starter = data.attributes.OpeningWildStarterId -- 3697
	if starter ~= nil then keep[tostring(starter)] = true end
	local need = Story.need or {}
	for _, id in { Story.draft or "", (Story.sleeper()) or "", need.lead or "", need.use and need.use.id or "" } do keep[id] = true end
	if not Job.merges then
		Job.merges = {}
		for _, species in ipairs(lib("Data").getEleonIds()) do
			for _, option in Evolution.optionsOf(species) or {} do
				if option.Absorbs then Job.merges[species] = true; if type(option.Absorbs) == "string" then Job.merges[option.Absorbs] = true end end
			end
		end
	end
	local function points(record) local sum = 0 for _, value in record.SP or {} do sum = sum + (tonumber(value) or 0) end return sum end
	local rows = {}
	for id, record in inv.EleonsData do
		if type(id) == "string" and type(record) == "table" and record.Name then
			local row = { id = id, record = record, points = points(record), level = tonumber(record.Level) or 1 }
			rows[#rows + 1] = row
			local a, b = best[record.Name], top[record.Name]
			if not a or row.points > a.points or row.points == a.points and row.id < a.id then best[record.Name] = row end
			if not b or row.level > b.level or row.level == b.level and row.id < b.id then top[record.Name] = row end
		end
	end
	local out = {}
	for _, row in ipairs(rows) do
		local record, info = row.record, lib("Data").findEleon(row.record.Name)
		local name = info and tostring(info.displayName or info.name)
		local function empty(value) return value == nil or value == "" end
		-- What the hidden passive hunt caught and does not want; everything else only with "Release spare Eleons".
		local reject = sift and record.Name == CFG.huntFor and type(record.Passive) == "string" and record.Passive ~= "" and record.Passive ~= sift and (tonumber(record.CaptureTime) or 0) >= CFG.huntFrom
		local common = CFG.release and CFG.releaseFrom > 0 and (tonumber(record.CaptureTime) or 0) >= CFG.releaseFrom and (info ~= nil and (info.rarity == "Normal" or info.rarity == "Common"))
			and not Job.merges[record.Name] and record.Name ~= CFG.huntFor and not watched(record.Name, name) and not (need.catch and need.catch[record.Name])
		-- The best and the highest of a kind stay, but not for a reject: the only one of its kind was both, so none was ever let go.
		if info and not keep[row.id] and (reject or common and best[record.Name] ~= row and top[record.Name] ~= row) and record.Shiny ~= true and record.IsShiny ~= true
			and empty(record.HeldItem) and empty(record.Cosmetic) and empty(record.Hat) and empty(record.Saddle)
			and (empty(record.Nickname) or record.Nickname == name or record.Nickname == record.Name)
			and not (record.Passive ~= nil and record.Passive ~= "" and record.Passive == info.hiddenPassiveName)
			and lib("Available").canUse(record) then
			out[#out + 1] = row
		end
	end
	return out
end
function Story.serverTime()
	local ok, stamp = pcall(function() return workspace:GetServerTimeNow() end)
	return math.floor(ok and tonumber(stamp) or os.time())
end
function Job.release()
	if not (CFG.release and Trip.full() or CFG.huntRelease and Story.sifting()) or not worldReady() or S.teaming or S.leading or Story.scouting or Story.running() and (Story.runKeeps or not Story.sifting()) or not due("release", 30) then return end
	local ok, list = pcall(Job.unwanted)
	if not ok then if due("release-error", 600) then Log.err("release", list) end return end
	if #list == 0 then return end
	local ids, names = {}, {}
	for i = 1, math.min(10, #list) do ids[i], names[i] = list[i].id, string.format("%s Lv %d", list[i].record.Name, list[i].level) end
	local done, why = request("PC_RELEASE_ELEONS", ids)
	Log.info(string.format("released %s ok=%s %s", table.concat(names, ", "), tostring(done), tostring(why)))
	if done then S.released = (S.released or 0) + #ids
	elseif string.find(string.lower(tostring(why)), "battle", 1, true) then dueAt.release = os.clock() + 5
	-- Whether the server allows it in a run is not known: one refusal there, and it waits for the end of each run.
	elseif Story.running() then Story.runKeeps, dueAt.release = true, nil
	else dueAt.release = os.clock() + 600 end
end

-- ---------------------------------------------------------------- quest planner
-- Reads the open quest step from the game's own rules (3122 rows, 3828 parsed conditions) and
-- turns what is still missing into something to do: craft, catch, field, evolve, or a rule to keep.
function Story.setAside()
	local out, now = {}, os.clock()
	for key, till in Story.bad do if till - now > 30 and till < math.huge then out[key] = math.floor(till - now) end end
	return out
end
-- Unmet parts of a condition: { attr, left } or { tag }.
function Story.unmet(expr, ctx, out)
	if expr.kind == "object" then
		if expr.object == "HASTAG" then
			local ok, has = pcall(ctx.hasTag, expr.argument)
			if not (ok and has) then out[#out + 1] = { tag = expr.argument } end
		end
	elseif expr.kind == "chain" then
		local groups = { { expr.first } }
		for _, term in ipairs(expr.terms) do
			if term.operator == "AND" or term.operator == "OR" then groups[#groups + 1] = { term.operand }
			else local group = groups[#groups]; group.test, group.want = term.operator, term.operand end
		end
		for _, group in ipairs(groups) do
			if not group.test then Story.unmet(group[1], ctx, out)
			elseif (group.test == ">=" or group.test == ">") and group.want.kind == "number" then
				local names = {}
				lib("Dsl").collectArguments(group[1], "ATTRDELTA", names)
				-- A step that has not begun has no baseline yet: count it as nothing done.
				local ok, have = pcall(lib("Dsl").evaluate, group[1], ctx)
				local left = group.want.value + (group.test == ">" and 1 or 0) - (ok and tonumber(have) or 0)
				if names[1] and left > 0 then out[#out + 1] = { attr = names[1], left = left } end
			end
		end
	end
	return out
end
function Story.partsOf(def)
	if not def or not def.completionCondition then return {} end
	local data, State = playerData(), lib("QuestState")
	return Story.unmet(def.completionCondition, State.makeContext(data, def, State.findInstance(data, def.questId)), {})
end
-- Every recipe and workbench level in the game's offer sheet (3102).
-- With "Auto craft" off there are none, except for the item the user picked on the Task page (`asked`).
function Story.recipes(asked)
	if not CFG.autoCraft and not asked then return { item = {}, tag = {} } end
	if Story.book then return Story.book end
	local book = { item = {}, tag = {} }
	for id, row in lib("Sheets").Offers or {} do
		local vendor = tostring(row.VendorID)
		if row.Enabled and type(row.PriceItemIDs) == "string" and (vendor == "Crafting" or string.find(vendor, "^CraftingWorkbench%d+$")) then
			local price = {}
			for part in string.gmatch(row.PriceItemIDs, "[^,]+") do
				part = string.match(part, "^%s*(.-)%s*$")
				local name, count = string.match(part, "^(.-)%*(%d+)$")
				price[#price + 1] = { item = name or part, n = tonumber(count) or 1 }
			end
			-- One craft can make several: "Shiny Charm*3".
			local award, yield = row.Award, 1
			if type(award) == "string" and string.find(award, "%*%d+$") then
				local name, count = string.match(award, "^(.-)%*(%d+)$")
				award, yield = name, math.max(1, tonumber(count) or 1)
			end
			local entry = { offer = row.OfferID or id, vendor = vendor, price = price, tags = row.RequiredTags or {}, item = vendor == "Crafting" and award or id, yield = vendor == "Crafting" and yield or 1 }
			if vendor == "Crafting" then if award then book.item[award] = book.item[award] or entry end
			else book.tag["HasEverClaimedOffer_" .. entry.offer] = entry end
		end
	end
	Story.book = book
	return book
end
-- Works a list of crafts down to raw materials. `steps` is the order to make them in; a step's `n` counts crafts, not items.
function Story.planCraft(crafts, asked, from)
	local book, have, data = Story.recipes(asked), from or bag(), playerData()
	local plan = { steps = {}, missing = {}, credits = 0 }
	local seen, make = {}, nil
	local function take(item, n, depth)
		if item == "Credits" then plan.credits = plan.credits + n end
		local use = math.min(have[item] or 0, n)
		have[item] = (have[item] or 0) - use
		n = n - use
		if n <= 0 then return end
		local recipe = book.item[item]
		if recipe and depth < 5 then make(recipe, n, depth) else plan.missing[item] = (plan.missing[item] or 0) + n end
	end
	make = function(recipe, items, depth)
		local n = math.ceil(items / recipe.yield)
		for _, tag in recipe.tags do
			if not seen[tag] and not lib("Tags").GetAnyTag(data, tag) then
				seen[tag] = true
				if book.tag[tag] then make(book.tag[tag], 1, depth + 1) else plan.blocked = tag end
			end
		end
		for _, part in ipairs(recipe.price) do take(part.item, part.n * n, depth + 1) end
		plan.steps[#plan.steps + 1] = { vendor = recipe.vendor, offer = recipe.offer, item = recipe.item, n = n, yield = recipe.yield, asked = asked }
		local over = n * recipe.yield - items
		if over > 0 then have[recipe.item] = (have[recipe.item] or 0) + over end
	end
	for _, craft in ipairs(crafts) do
		if book.item[craft.item] then
			make(book.item[craft.item], craft.n, 1)
			have[craft.item] = (have[craft.item] or 0) + craft.n
		else plan.blocked = "no recipe for " .. craft.item end
	end
	local names = {}
	for item, n in plan.missing do names[#names + 1] = n .. " " .. item end
	table.sort(names)
	if not CFG.autoCraft and not asked then plan.short = "Needs crafting, but Auto craft is off"
	elseif plan.blocked then plan.short = "Recipe is locked" elseif #names > 0 then plan.short = "Gathering " .. table.concat(names, ", ") end
	return plan
end
-- Accepts one planned craft. The offer must still be open and cost only what the plan read.
function Story.make(step)
	-- A plan may be older than the switch.
	if not CFG.autoCraft and not step.asked then return false, "Auto craft is off" end
	local Exchange = lib("Exchange")
	local ok, offers = Exchange.getVendorOffersAsync(step.vendor)
	identity(2)
	if not ok or type(offers) ~= "table" then return false, offers end
	for _, offer in offers.Offers do
		if offer.OfferId == step.offer then
			if not offer.Qualified then return false, "not unlocked" end
			local done, why = Exchange.acceptOfferAsync(step.vendor, step.offer, step.n)
			identity(2)
			return done, why
		end
	end
	return false, "offer is not there"
end
-- Wild species that drop an item, with the chance per win. The crafting screen's list (1359)
-- came back empty live: it does not read composite drops, RouteContents.dropsOf (3840) does.
function Story.droppers(item)
	if not Story.dropCache then
		local cache, seen, Info = {}, {}, lib("RouteInfo")
		for _, route in Info.list() do
			for _, list in ipairs({ route.Wild or {}, route.Rares or {} }) do
				for _, row in list do
					if not seen[row.Species] then
						seen[row.Species] = true
						local ok, drops = pcall(Info.dropsOf, row.Species)
						for _, drop in ok and drops and drops.Wild or {} do
							cache[drop.ItemId] = cache[drop.ItemId] or {}
							cache[drop.ItemId][row.Species] = (tonumber(drop.Chance) or 0) * math.max(1, tonumber(drop.Amount) or 1)
						end
					end
				end
			end
		end
		Story.dropCache = cache
	end
	return Story.dropCache[item] or {}
end
function Story.find(species)
	local inv, best, bestLevel = inventory(), nil, -1
	for id, record in inv and inv.EleonsData or {} do
		if type(id) == "string" and type(record) == "table" and record.Name == species and lib("Available").canUse(record) and record.Level > bestLevel then
			best, bestLevel = id, record.Level
		end
	end
	return best, bestLevel
end
-- Works out how to get a species: evolve what we own (level or crafted item), else catch its first form.
function Story.obtain(species, need, crafts, depth)
	local source, option = lib("Evolution").sourceOf(species)
	if source and depth < 3 then
		local id, level = Story.find(source)
		if not id then return Story.obtain(source, need, crafts, depth + 1) end
		if option.Absorbs then return end
		if not option.Level or level >= option.Level then
			if option.Item then
				if (bag()[option.Item] or 0) > 0 then need.use = { item = option.Item, id = id }
				elseif Story.recipes().item[option.Item] then crafts[#crafts + 1] = { item = option.Item, n = 1 }
				else for from, chance in Story.droppers(option.Item) do need.seek[from] = (need.seek[from] or 0) + chance end end
			end
		end
		need.lead = need.lead or id
	else
		need.seek[species], need.catch[species] = 1, true
	end
end
-- `paid`: the money task works on it, so a job on an easier route is fine as long as it pays.
function Story.read(paid)
	local data, Defs, State, Jobs = playerData(), lib("QuestDefs"), lib("QuestState"), lib("Jobs")
	if not data or not Defs or not Defs.listChildren or not Jobs or not Jobs.findNextObjective or not lib("Dsl") then return nil end
	local optional = not Jobs.findActive(data, false)
	local job = Jobs.findActive(data, false) or Jobs.findActive(data, true)
	if not job or os.clock() < (Story.bad["job:" .. job] or 0) then return nil end
	local step = Jobs.findNextObjective(data, job)
	if not step then return nil end
	-- A side job never pulls us back to an easier route than the one we reached.
	local here, home = Story.route(Story.map()), nil
	for _, marker in ipairs((Defs.find(job) or {}).markers or {}) do if marker.kind == "map" then home = Story.route(marker.name) end end
	if not paid and optional and here and here.MinMaxLevel and home and home.MinMaxLevel and home.MinMaxLevel[1] < here.MinMaxLevel[1] then
		Story.skip("job:" .. job, 7200, "side job on an easier route")
		return nil
	end
	local need = { job = job, step = step.questId, optional = paid or optional, seek = {}, catch = {} }
	need.foes = {}
	local crafts, species, marks = {}, {}, {}
	local function known(name) return lib("Data").findEleon(name) ~= nil end
	for _, part in ipairs(Story.partsOf(step)) do
		local attr, tag = part.attr, part.tag
		marks[#marks + 1] = tostring(attr or tag) .. "=" .. tostring(part.left or "")
		if attr then
			need.foes[#need.foes + 1] = string.match(attr, "^NpcDefeatedCount_(.+)$")
			local item = string.match(attr, "^NumExchangesEverMadeForItemAtVendor_(.+)_x_Crafting$")
			local wild = string.match(attr, "^Stats%.Captured%..-%.wild%.(.+)$")
			local foe = string.match(attr, "^Stats%.Fainted%..-%.wild%.(.+)$")
			local fielded = string.match(attr, "^Fielded%..+%.([^%.]+)$") or string.match(attr, "^QuestLevels_(.+)$")
			local evolved = string.match(attr, "^EvolvedInto_(.+)$")
			if item then crafts[#crafts + 1] = { item = item, n = part.left }
			elseif wild and known(wild) then need.seek[wild], need.catch[wild] = 1, true
			elseif foe and known(foe) then need.seek[foe] = 1
			elseif fielded and known(fielded) then species[#species + 1] = fielded
			elseif evolved and known(evolved) then Story.obtain(evolved, need, crafts, 0) end
			if string.find(attr, "_NoBag$") then need.noBag = true end
			if string.find(attr, "NoSwitch$") then need.noSwitch = true end
		else
			local own = string.match(tag, "^HasEverOwnedEleon_(.+)$")
			if own and known(own) then Story.obtain(own, need, crafts, 0) end
		end
	end
	-- Several forms may be allowed: use the one we have, else work towards the first.
	for _, name in ipairs(species) do need.lead = need.lead or Story.find(name) end
	if #species > 0 and not need.lead then Story.obtain(species[1], need, crafts, 0) end
	if #crafts > 0 then
		-- Later steps of the same job may craft from this one's result: gather for all of them at once.
		for _, child in ipairs(Defs.listChildren(job)) do
			local mine = State.findInstance(data, child.questId)
			if child.questId ~= step.questId and not (mine and (mine.completed or mine.failed)) then
				for _, part in ipairs(Story.partsOf(child)) do
					local item = part.attr and string.match(part.attr, "^NumExchangesEverMadeForItemAtVendor_(.+)_x_Crafting$")
					if item then crafts[#crafts + 1] = { item = item, n = part.left } end
				end
			end
		end
		need.plan = Story.planCraft(crafts)
		for item, n in need.plan.missing do
			marks[#marks + 1] = item .. "=" .. n
			if item ~= "Credits" then
				for from, chance in Story.droppers(item) do need.seek[from] = (need.seek[from] or 0) + chance end
			end
		end
	end
	need.mark = need.step .. ":" .. table.concat(marks, ",")
	-- Which routes have what we are after, and is this one of them?
	if next(need.seek) then
		need.routes = {}
		for name in need.seek do for _, route in ipairs(lib("RouteInfo").routesWithEleon(name)) do need.routes[route] = (need.routes[route] or 0) + need.seek[name] end end
		need.away = next(need.routes) ~= nil and not need.routes[Story.map()]
	end
	return need
end
function Story.study()
	if not due("study", 3) then return end
	local quests = not S.autoHunt and not Job.on() and CFG.playStory
	if quests then Story.focus() else Story.mainRoute = nil; if not Job.tracked or Job.tracked ~= Story.focused then Story.unfocus() end end
	local ok, need = true, nil
	if quests then ok, need = pcall(Story.read) end
	if not ok then
		if due("study-error", 300) then Log.err("quest planner", need) end
		need = nil
	end
	Story.asked = need
	-- A run keeps the picked one too: without it the run went to the Lv 24-26 grass, where no Morfur lives (a friend's log, 2026-12-29).
	local picked = S.autoHunt and Story.running() and Story.stage().kind == "Catch"
	if Story.hunting() and not Story.main and (picked or not Story.surviving()) then need = Story.stage().need or need end
	if Job.on() or Job.refilling and Job.need then need = Job.need end
	local old = Story.need
	Story.need = need
	if (need and need.mark) ~= (old and old.mark) then
		S.patch = nil
		if need then
			local seek = {}
			for name in need.seek do seek[#seek + 1] = name end
			table.sort(seek)
			Log.info(string.format("quest %s | %s | from %s | lead %s", need.mark, need.plan and (need.plan.short or "ready to craft") or "no craft", table.concat(seek, ","), tostring(need.lead)))
		end
	end
	if not need then return end
	-- An optional job may not eat the night: an hour without any progress shelves it.
	local pace = Story.pace
	if not pace or pace.mark ~= need.mark then Story.pace = { mark = need.mark, spent = 0 }
	else
		pace.spent = pace.spent + math.min(5, os.clock() - (Story.pacedAt or os.clock()))
		if need.optional and pace.spent > 3600 then
			Story.pace, Story.need, Story.stageAt = nil, nil, 0
			Story.skip("job:" .. need.job, 7200, "an hour without progress")
		end
	end
	Story.pacedAt = os.clock()
	if need.use and worldReady() and due("quest-evolve", 60) then
		local done, why = request("BAG_USE_ITEM", need.use.item, need.use.id, false)
		Log.info(string.format("quest evolution %s ok=%s %s", need.use.item, tostring(done), tostring(why)))
	end
end
-- The Eleon a quest wants in the fight, while it can fight.
-- Only those who fight get experience: 29 battles in the party left the one with the sleep move at Lv 24 (live 22:34).
-- It leads as long as the foes are no stronger than it is.
function Story.pupil()
	local id = Story.draft
	if not id or not Story.hunting() or Story.main then return nil end
	local record = inventory() and inventory().EleonsData[id]
	if not record or id ~= Story.sleeper() then return nil end
	local foe
	if Story.running() then
		local info = S.patch and S.patch:IsDescendantOf(workspace) and patchInfo(S.patch)
		foe = info and info.MaxLevel + (tonumber(Story.run.Rank) or 0)
	else
		local name = Story.key and string.match(Story.key, "^trainer:(.+)$")
		foe = name and Story.npcLevel(name)
		foe = foe and foe + 5
	end
	return foe and foe <= record.Level + 1 and id or nil
end
function Story.hold()
	if not CFG.autoTeam or Story.bossing() then return nil end
	local id = Story.need and Story.need.lead or Story.pupil()
	local record = id and inventory() and inventory().EleonsData[id]
	return record and not (record.Fainted or (record.Health or 0) <= maxHealth(record) * 0.35) and id or nil
end
function Story.fieldLead()
	local id = Story.hold()
	if not id or not due("field-lead", 12) then return end
	local inv, slot, free = inventory(), nil, nil
	for i = 1, 6 do
		local at = inv:GetPartySlotEleonId(i)
		if at == id then slot = i elseif at == nil then free = free or i end
	end
	if slot == 1 then return end
	local done, why
	if slot then done, why = request("PC_SWAP_PARTY_SLOTS", 1, slot) else done, why = request("PC_MOVE_TO_PARTY", id, free or 6) end
	Log.info(string.format("quest lead %s from slot %s ok=%s %s", tostring(inv.EleonsData[id].Name), tostring(slot), tostring(done), tostring(why)))
end
-- A crossing to craft is one purpose per recipe, so it does not use up the plain Lobby visits.
function Story.tripGoal(to)
	local step = Story.need and Story.need.plan and Story.need.plan.steps[1]
	return step and "craft:" .. step.item or "quest:" .. to
end
-- Moves to an open route that has the wanted Eleons.
function Story.seekRoute()
	if not due("seek-route", 60) then return false end
	local best, bestScore = nil, 0
	for name, score in Story.need.routes do
		local ok, allowed = pcall(lib("MapAccess").canFastTravel, playerData(), name)
		local row = Story.route(name)
		if ok and allowed and Story.open(name) and row and row.MinMaxLevel and (Story.sameServer(name) or Trip.can("home:" .. name)) and score > bestScore then best, bestScore = name, score end
	end
	if not best then return false end
	if Story.sameServer(best) then return Story.travel(best, "quest finds") end
	return Story.cross(best, "home:" .. best)
end
-- The main story only waits at a gate, but the game keeps pointing at an optional job.
-- Selecting the quest is what a click on the tracker does (2042); the game's marker follows.
function Story.focus()
	local Feed, Defs, State, data = lib("Feed"), lib("QuestDefs"), lib("QuestState"), playerData()
	if not Feed or not Feed.SelectedQuest or not data or not State.listInstanceIds then return end
	local ok, why = pcall(function()
		local want, here = nil, Story.map()
		for _, id in State.listInstanceIds(data) do
			local def, mine = Defs.find(id), State.findInstance(data, id)
			if def and mine and not mine.completed and not mine.failed and def.completionCondition and not string.find(id, "Survival") and os.clock() > (Story.bad["focus:" .. id] or 0) then
				local tags = {}
				lib("Dsl").collectArguments(def.completionCondition, "HASTAG", tags)
				for _, tag in ipairs(tags) do
					local map = string.match(tag, "^IsInMap_(.+)$")
					if map and map ~= here and lib("MapAccess").isPlayerAllowedInRoute(data, map) then want = id end
				end
			end
		end
		if want then
			if lib("Fusion").peek(Feed.SelectedQuest) ~= want then
				Feed.SelectedQuest:set(want)
				Story.cache = nil
				Log.info("main story first: " .. want)
			end
			Story.focused = want
		else Story.unfocus() end
		-- A story job waiting on another open route comes before side jobs here.
		Story.mainRoute = nil
		local Jobs = lib("Jobs")
		if not want and Jobs.findNextStoryJob and not Jobs.findActive(data, false) and not Jobs.findNextStoryJob(data, here) then
			local top = -1
			for _, name in lib("Data").getRouteNames() do
				local row = Story.route(name)
				local low = row and row.MinMaxLevel and row.MinMaxLevel[1]
				if low and name ~= here and Story.open(name) and low > top and low <= leadLevel() + 3 and lib("MapAccess").canFastTravel(data, name) then
					local job = Jobs.findNextStoryJob(data, name)
					if job and not State.findLevelLockReason(data, job) then Story.mainRoute, top = name, low end
				end
			end
		end
	end)
	if not ok and due("focus-error", 300) then Log.err("quest focus", why) end
end
function Story.toMainRoute()
	local name = Story.mainRoute
	if not name or name == Story.map() or Story.trainTo > 0 or not due("main-route", 60) then return false end
	if Story.sameServer(name) then return Story.travel(name, "main story") end
	return Story.cross(name, "story:" .. name)
end
function Story.unfocus()
	local id, Feed = Story.focused, lib("Feed")
	Story.focused = nil
	if id and Feed then pcall(function() if lib("Fusion").peek(Feed.SelectedQuest) == id then Feed.SelectedQuest:set(nil) end end) end
end

local function goalPosition(target)
	local spot = target.Adornee
	if target.Marker.kind == "map" and spot:IsA("Model") then
		local ok, box = pcall(lib("GateDoors").findHitbox, spot)
		if ok and box then return box.Position - Vector3.new(0, box.Size.Y / 2 - 3, 0) end
	end
	return positionOf(spot)
end
-- One pin can stand on many things (the Gym 1 flowers, 2027 findPinTargets), all under the
-- same key. Take the nearest that has not failed. Their prompts reach 10 studs or more
-- (3756, 3946), and hedges or vines keep the character from standing on them.
local REACH = { GymPuzzleFlower = 8, CuttableVine = 22, ScissorsLearn = 7 }
function Story.pick(targets)
	local first = targets[1]
	if not first or first.Marker.kind ~= "pin" then return first end
	local _, root = character()
	local best, bestDistance = nil, math.huge
	for _, target in ipairs(targets) do
		local pos = target.Key == first.Key and target.Adornee:IsDescendantOf(workspace) and positionOf(target.Adornee)
		if pos then
			local key = string.format("%s@%d,%d", first.Key, pos.X, pos.Z)
			local d = root and (pos - root.Position).Magnitude or 0
			-- Going round a hedge brings another one closer: do not turn back for a small gain.
			if Story.cache and Story.cache.Key == key then d = d - 40 end
			if d < bestDistance and os.clock() > (Story.bad[key] or 0) then
				best, bestDistance = { Marker = target.Marker, Key = key, Adornee = target.Adornee, Label = target.Label, reach = REACH[target.Marker.name] }, d
			end
		end
	end
	return best
end
-- The game's own current goal, or nil when it is not one we can act on now.
function Story.marked(level)
	local target = Story.pick(lib("Markers").listTargets())
	if not target or not target.Adornee:IsDescendantOf(workspace) or os.clock() < (Story.bad[target.Key] or 0) then return nil end
	local marker = target.Marker
	if marker.vendorOnly then return nil end
	local need = Story.need
	local mine = need and marker.trackerQuestId == need.job
	if marker.trackerQuestId and os.clock() < (Story.bad["job:" .. tostring(marker.trackerQuestId)] or 0) then return nil end
	if marker.trackerQuestId and marker.kind ~= "npc" and Story.draftFor and Story.fightQuest and Story.fightQuest[Story.draftFor] == marker.trackerQuestId and Story.drilling() then
		S.goal = "Training a new teammate for the next fight"
		return nil
	end
	if marker.trackerQuestId and marker.kind ~= "npc" and Story.recruit and Story.recruit.holds == marker.trackerQuestId and Story.recruiting() then
		S.goal = "Catching " .. Story.recruit.species .. " for the next fight"
		return nil
	end
	-- "Catch 3 Moldarvs" without a plate was ten minutes of knocking them out (live 2026-12-24 00:44).
	local asked = Story.asked
	if marker.kind == "grass" and asked and marker.trackerQuestId == asked.job and next(asked.catch) and Story.hunting() and Story.plates() == 0 then
		S.goal = "Rare hunt: waiting for plates"
		return nil
	end
	if need and need.plan and (mine or marker.kind == "vendorItem") then
		-- The game points at the workbench at once. Go only when everything for it is in the bag.
		if need.plan.short then S.goal = need.plan.short return nil end
	end
	if marker.kind == "vendorItem" and not CFG.autoCraft then S.goal = "Needs crafting, but Auto craft is off" return nil end
	if marker.kind == "spawn" then
		local row = (lib("Sheets").ApexSpawns or {})[marker.name]
		if row then
			local night = Lighting.ClockTime < 6 or Lighting.ClockTime >= 18
			if row.NightTimeOnly and not night then S.goal = "Waiting for night" return nil end
			if (tonumber(row.RequiredPlayerLevel) or 0) > (Story.level() or 100) then S.goal = "Apex needs trainer Lv " .. row.RequiredPlayerLevel return nil end
			if (tonumber(row.Level) or 0) > level + 1 then Story.train(row.Level, marker.name .. " is too strong") return nil end
		end
	end
	if marker.kind == "map" then
		-- Live 21:02 to 21:04: the quest was "be in this map" while already there, and the way to its gate led out again.
		if marker.name == Story.map() or Story.surviving() then
			S.goal = not Story.surviving() and "Already there" or Story.run and Story.run.Started and "Route Survival, rank " .. tostring(Story.run.Rank) or "Starting Route Survival"
			return nil
		end
		if marker.compassOnly then S.goal = "Next route needs a higher trainer level" return nil end
		local to = target.Adornee:GetAttribute("RouteLoad")
		to = type(to) == "string" and to ~= "" and to or marker.name
		if not Story.open(to) then S.goal = "Stopping before " .. Story.placeName(to) .. ", as you asked" return nil end
		local row = Story.route(to)
		local far = not Story.sameServer(to)
		if far and not (row and Trip.can(Story.tripGoal(to))) then
			S.goal = "Next stop is on another server: " .. Story.placeName(to)
			if due("far-" .. to, 3600) then notify("Eleons: the next quest step is on another server (" .. Story.placeName(to) .. "). Levelling here for now.") end
			return nil
		end
		local ok, allowed = pcall(lib("MapAccess").isPlayerAllowedInRoute, playerData(), to)
		if ok and not allowed then Story.skip(target.Key, 60, to .. " is still locked") return nil end
		if row and row.MinMaxLevel and row.MinMaxLevel[1] > level + 3 then Story.train(row.MinMaxLevel[1] - 2, to .. " is too strong") return nil end
	elseif marker.kind == "npc" then
		if marker.defeatTarget and not Story.mayFight(marker.name) then S.goal = "The story needs a trainer you have not beaten yet" return nil end
		local foe = Story.npcLevel(marker.name)
		-- At the level cap a loss is free: a fair chance is taken every 8 minutes while a teammate is still trained.
		-- Live 20:17 to 20:47 nobody went near Victrious at 0.42.
		local known = marker.defeatTarget and level >= Story.cap and Story.odds(marker.name)
		local dare = known and known.win >= 0.25 and (Story.beatenBy ~= marker.name or os.clock() - (Story.beatenAt or -1e9) > 480)
		if marker.defeatTarget and marker.trackerQuestId then
			Story.fightQuest = Story.fightQuest or {}
			Story.fightQuest[marker.name] = marker.trackerQuestId
			if Story.draftFor == marker.name then Story.saveDraft() end
			if not dare and Story.draftFor == marker.name and Story.drilling() then S.goal = "Training a new teammate for this fight" return nil end
		end
		if not dare and marker.defeatTarget and Story.recruiting() and Story.recruit.rival == marker.name and Story.recruit.win < 0.85 then
			-- Away from here the same quest only says "go back": it waits as long as the hunt lasts (live 16:31:05).
			Story.recruit.holds = marker.trackerQuestId
			S.goal = "Catching " .. Story.recruit.species .. " for this fight"
			return nil
		end
		if foe and marker.defeatTarget and foe > level + 4 and not Story.odds(marker.name) then Story.train(foe - 3, marker.name .. " is too strong") return nil end
		-- A loss is free, so one try is fine before anything is known, and one more every 40 minutes.
		-- At the level cap waiting gains nothing: try again every 8 minutes, with whatever gear came in.
		local again = Story.beatenBy ~= marker.name or os.clock() - (Story.beatenAt or -1e9) > (level >= Story.cap and 480 or 2400)
		if foe and marker.defeatTarget and (level < Story.cap or not again) and Story.outmatched(marker.name) then Story.train(level + 2, marker.name .. " has the stronger party") return nil end
	end
	return target
end
-- Nearest first; targets marked `last` only when nothing else is left.
local function near(list, root)
	local best, bestScore = nil, math.huge
	for _, target in ipairs(list) do
		local pos = positionOf(target.Adornee)
		local d = pos and (pos - root.Position).Magnitude
		local score = d and d < 700 and d + (target.last and 700 or 0)
		if score and score < bestScore then best, bestScore = target, score end
	end
	return best
end
function Story.offer(root, _, must)
	local data, State, open = playerData(), lib("QuestState"), {}
	-- One job at a time (3834 findActive): a second offer only asks to drop the first.
	-- Only a job the main story waits for may be taken beside an optional one.
	local active, first = lib("Jobs").findActive(data), nil
	pcall(function() first = lib("Jobs").findNextStoryJob(data, Story.map()) end)
	if active and not (must and first and not lib("Jobs").findActive(data, false)) then return nil end
	if must and not active then return nil end
	for name, status in lib("Jobs").listGiverStatuses(data, Story.map()) do
		local mine = State.findInstance(data, status.QuestId)
		if must and status.QuestId ~= first.questId then continue end
		if not status.Completed and not status.LockReason and not status.AvailableAt and not (mine and not mine.completed and not mine.failed) and os.clock() > (Story.bad["offer:" .. name] or 0) then open[name] = status.QuestId end
	end
	if next(open) == nil then return nil end
	local list = {}
	for _, tag in ipairs({ "SpawnedNPC", "NpcObjective" }) do
		for _, npc in ipairs(CollectionService:GetTagged(tag)) do
			local name = npc:GetAttribute("NpcPlacementName")
			if not open[name or ""] then name = npc:GetAttribute("NPC_ID") end
			if name and open[name] and npc:IsDescendantOf(workspace) then
				list[#list + 1] = { Marker = { kind = "npc", name = name }, Key = "offer:" .. name, Adornee = npc, Label = "New quest", quest = open[name], offer = true, must = must, last = first ~= nil and open[name] ~= first.questId }
			end
		end
	end
	return near(list, root)
end
function Story.must(root) return Story.offer(root, nil, true) end
function Story.trainerAt(id)
	local ok, list = pcall(function() return lib("Trainers").getTrainers() end)
	for _, trainer in ipairs(ok and list or {}) do if trainer.npcId == id then return positionOf(trainer.model) end end
	return nil
end
-- Unbeaten trainers first, then rematches that are off cooldown and still worth the XP.
function Story.trainer(root, level)
	local list, Rematch = {}, lib("Rematch")
	for _, trainer in ipairs(lib("Trainers").getTrainers()) do
		local key, state = "trainer:" .. trainer.npcId, Rematch.getState(trainer.npcId)
		local foe = Story.npcLevel(trainer.npcId)
		-- Talking to an ally of Victrious starts the fight with Victrious himself (live 2026-12-24 06:09:15: 982 health, three on the field).
		local worth = foe and not string.find(trainer.npcId, "^Victrious_Ally") and state ~= "cooldown" and (state == "undefeated" or foe >= level - 8) and Story.mayFight(trainer.npcId)
		local fits = worth and (foe <= level + 2 or foe <= level + 8 and Story.odds(trainer.npcId) ~= nil) and not Story.outmatched(trainer.npcId)
		-- Far ones stream in and out: 85 changes of mind between Trainer5 and the grass (live 19:05 to 19:16).
		local at = fits and positionOf(trainer.model)
		if at and Story.trainTo > 0 and (at - root.Position).Magnitude > 300 then fits = false end
		if state ~= "cooldown" and fits and os.clock() > (Story.bad[key] or 0) then
			list[#list + 1] = { Marker = { kind = "npc", name = trainer.npcId, defeatTarget = true }, Key = key, Adornee = trainer.model, Label = "Trainer Lv " .. foe, last = state == "rematch" }
		end
	end
	return near(list, root)
end
function Story.craft(item)
	if not CFG.autoCraft then return false, "Auto craft is off" end
	local Exchange = lib("Exchange")
	local ok, offers = Exchange.getVendorOffersAsync("Crafting")
	identity(2)
	if not ok then return false, offers end
	local read = lib("CraftAdapter").LIVE_READERS
	for _, offer in offers.Offers do
		if offer.Qualified and read.award(offer.Award, offer.OfferId).itemId == item then
			local done, why = Exchange.acceptOfferAsync("Crafting", offer.OfferId, 1)
			identity(2)
			return done, why
		end
	end
	return false, "no recipe"
end
local function patchNear(pos)
	local best, near = nil, 200
	for _, model in ipairs(CollectionService:GetTagged("WildEncounter")) do
		local at = model:IsDescendantOf(workspace) and not (S.badPatch and os.clock() < (S.badPatch[model] or 0)) and positionOf(model)
		local d = at and (at - pos).Magnitude
		if d and d < near then best, near = model, d end
	end
	return best
end

-- Walks to an overworld Eleon the quest names: touching one starts its battle, an apex is asked.
function Story.hunt(root, target, pos)
	local model, now = target.Adornee, os.clock()
	if partyHealth() < 60 and S.autoHeal and now > (S.healHold or 0) then S.healing = true return true end
	local seen = model:IsA("Model")
	setStatus((seen and "Quest: fighting " or "Quest: looking for ") .. S.goal)
	local id = seen and model:GetAttribute("EntityId")
	local apex = seen and model:GetAttribute("IsApex") and type(id) == "string"
	local spawn = apex and model:GetAttribute("ApexSpawnId")
	if spawn and not Story.apexOpen(spawn, (lib("Sheets").ApexSpawns or {})[spawn]) then Story.skip(target.Key, 600, "this Apex is not open yet") return true end
	local there = walkTo(pos, apex and 12 or seen and 1.5 or 10, 12)
	if there == false then Story.skip(target.Key, 300, "no way there") return true end
	if seen then Story.emptyAt = nil end
	if not there then return true end
	if apex then
		if due("hunt-apex", 12) then Story.challenge(model, id) end
	elseif not seen then
		Story.emptyAt = Story.emptyAt or now
		if now - Story.emptyAt > 60 then Story.emptyAt = nil; Story.skip(target.Key, 180, "nothing has spawned") end
	end
	return true
end
-- A story scene without a prompt starts when the server sees the character enter its volume (3797, 3833).
-- Standing on the middle of the Gym 1 one did nothing (live 2026-12-23 13:28:53), so walk out and through it.
function Story.volume(part)
	if not part:IsA("BasePart") then return nil end
	if part:HasTag("Scene") then return part end
	local model = part:FindFirstAncestorWhichIsA("Model")
	return model and model:HasTag("DialogVolume") and model or nil
end
function Story.enter(root, target, volume, pos)
	local part, now, step = target.Adornee, os.clock(), Story.lap
	if not step or step.key ~= target.Key then
		step = { key = target.Key, n = 1, at = now }
		Story.lap = step
		pcall(function()
			local function text(name) local value = volume:FindFirstChild(name) return value and value:IsA("StringValue") and value.Value or tostring(volume:GetAttribute(name)) end
			Log.info(string.format("volume %s size=%s at=%s me=%s touch=%s enabled=%s when=%s does=%s", volume.Name, tostring(part.Size), tostring(part.Position), tostring(root.Position),
				tostring(part.CanTouch), tostring(volume:GetAttribute("Enabled")), text("Selectors"), text("ImmediateEvents")))
			local data, on = playerData(), {}
			for _, scene in ipairs({ string.match(text("ImmediateEvents"), "SCENE:([%w_]+)") or "?", "Scene10", "Scene11", "Scene12" }) do
				for _, tag in ipairs({ "IsWatchingScene_", "HasStartedScene_", "HasFinishedScene_" }) do
					if lib("Tags").GetAnyTag(data, tag .. scene) then on[#on + 1] = tag .. scene end
				end
			end
			for quest in string.gmatch(text("Selectors"), "QuestIsActive_[%w_]+") do on[#on + 1] = quest .. "=" .. tostring(lib("Tags").GetAnyTag(data, quest)) end
			Log.info("volume tags: " .. table.concat(on, " "))
		end)
	end
	local frame, size, params = part.CFrame, part.Size, Nav.params()
	-- Out on one side, back to the middle, out on the other side, and so on. The thin way through: the long
	-- way of Marin's volume (116 studs) ends in the garden walls (live 2026-12-23 13:46).
	local thin, depth = frame.LookVector, size.Z
	if size.X < size.Z then thin, depth = frame.RightVector, size.X end
	local spots = { { thin, depth }, { -thin, depth } }
	local goal = pos
	if step.n % 2 == 1 then
		local side = spots[(step.n - 1) / 2 % 2 + 1]
		local way = side[1] * FLAT
		way = way.Magnitude > 0.1 and way.Unit or FLAT.Unit
		goal = pos + way * (side[2] / 2 + 6)
		local floor = Nav.ground(goal, params, 6, 30)
		if not floor or math.abs(floor.Y + 3 - root.Position.Y) > 12 then step.n, step.at = step.n + 2, now return end
	end
	local there = walkTo(goal, 2)
	if there and step.n % 2 == 0 then
		local hum = character()
		if hum then hum.Jump = true end
	end
	if there ~= nil or now - step.at > 12 then step.n, step.at = step.n + 1, now end
end
function Story.go(root, target)
	local marker, key, now = target.Marker, target.Key, os.clock()
	local pos = goalPosition(target)
	if not pos then return false end
	-- A battle or dialogue in between restarts the waiting time.
	local step = Story.need and Story.need.mark
	if Story.key ~= key then Story.key, Story.since, Story.hereAt, Story.emptyAt = key, now, nil, nil
	elseif now - (Story.seenAt or now) > 120 then Story.since, Story.hereAt, Story.emptyAt = now, nil, nil
	elseif now - (Story.seenAt or now) > 2 then Story.hereAt = nil end
	if Story.sinceMark ~= step then Story.sinceMark, Story.since = step, now end
	Story.seenAt = now
	S.goal = tostring(target.Label or marker.questDisplayName or marker.name)
	-- After the talk there may be a scene and then nothing: the fight starts by walking up to him (live 19:37:29 to 19:38:03).
	if Story.chase and Story.chase ~= key then Story.chase = nil end
	if marker.defeatTarget and marker.kind == "npc" and not Story.chase and Story.hereAt and now - Story.hereAt > 5 and Story.trainerAt(marker.name) then
		Story.chase, Story.hereAt = key, nil
	end
	local up = Story.chase and Story.trainerAt(marker.name)
	if up then pos = up end
	if marker.kind == "grass" or marker.kind == "spawn" then
		local quest = tostring(marker.trackerQuestId)
		Story.catch = string.find(quest, "Catch") and (marker.kind == "spawn" and marker.name or "*") or nil
		if now - Story.since > 1200 then Story.skip(key, 600, "no progress in 20 minutes") return true end
		if marker.kind == "spawn" then return Story.hunt(root, target, pos) end
		local info = S.patch and S.patch:IsDescendantOf(workspace) and Story.need and patchInfo(S.patch)
		-- The patch in use holds the wanted species: stay. Else look for one, else the game's own mark.
		if info and Story.yield(info, Story.need.seek) > 0 and not (S.badPatch and S.badPatch[S.patch]) then return grindTick(root, S.patch) end
		local patch = Story.need and next(Story.need.seek) and findPatch(root)
		info = patch and patchInfo(patch)
		if not info or Story.yield(info, Story.need.seek) <= 0 then patch = patchNear(pos) end
		if patch then return grindTick(root, patch) end
	end
	if marker.defeatTarget and (pos - root.Position).Magnitude < 90 then Story.fightLead(marker.name) end
	if marker.defeatTarget and S.autoHeal then
		local health, worst, lead = partyHealth(), Story.worst()
		-- A close fight is started with everyone fit: live 19:38:04 the lead went in at 75 of 125.
		local odds = Story.book2[marker.name]
		local close = odds and odds.win and odds.win < 0.8
		if health < (close and 92 or 75) or lead < (close and 90 or 60) then
			if close then Story.closeAt = now end
			if now > (S.healHold or 0) then S.healing = true return true end
			-- Nothing could heal the team a moment ago: a trainer can wait, a loss costs more.
			if health < 60 or lead < 35 then Story.skip(key, 60, "the team is hurt") return true end
		end
	end
	if marker.kind == "map" then
		local to = target.Adornee:GetAttribute("RouteLoad")
		to = type(to) == "string" and to ~= "" and to or marker.name
		if not Story.sameServer(to) then
			-- Fast travel when it is unlocked; otherwise the gate itself makes the change.
			local why = Story.tripGoal(to)
			if Story.cross(to, why) then return true end
			if Trip.goal ~= why or due("trip-save", 20) then Trip.aim(why) end
		end
	end
	local volume = marker.kind == "pin" and Story.hereAt and not Story.prompt(pos, 16) and Story.volume(target.Adornee)
	if volume and now - Story.hereAt > 3 then
		setStatus("Quest: walking into " .. S.goal)
		if now - Story.hereAt > 40 then
			-- 3796: the server also refuses while it thinks a scene or battle result is still open. Only it knows,
			-- and a new server starts clean. Trip.can keeps this to twice an hour.
			if Story.cross("Lobby", "scene:" .. key) then Story.lap = nil return true end
			Story.scenes = Story.scenes or {}
			local tries = (Story.scenes[key] or 0) + 1
			Story.scenes[key], Story.lap = tries, nil
			local wait = math.min(1800, 120 * 3 ^ (tries - 1))
			-- The outer step (go to town, go to the garden) would lead straight back here: 212 trips live 14:27-15:26.
			if marker.trackerQuestId then Story.bad["job:" .. tostring(marker.trackerQuestId)] = now + wait end
			Story.skip(key, wait, "the scene did not start")
		else Story.enter(root, target, volume, pos) end
		return true
	end
	local talk = marker.kind == "npc" or marker.kind == "vendorItem"
	local there = walkTo(pos, up and 2.5 or talk and 6 or target.reach or 2)
	setStatus("Quest: going to " .. S.goal)
	local prompt = there ~= nil and (Story.prompt(pos, 16) or Story.promptIn(target, root)) or nil
	-- Live 21:05 and 21:09 the town gate was 5 studs away and out of reach; fast travel went through at once.
	if there == false and marker.kind == "map" then
		local to = target.Adornee:GetAttribute("RouteLoad")
		if Story.travel(type(to) == "string" and to ~= "" and to or marker.name, "no way to the gate") then return true end
	end
	if there == false and not prompt then Story.skip(key, 300, "no way there") return true end
	if there == nil then return true end
	Story.hereAt = Story.hereAt or now
	if marker.kind == "vendorItem" then
		local plan = Story.need and Story.need.plan
		if due("craft", 3) then
			local step, done, why = plan and plan.steps[1], nil, nil
			if step then done, why = Story.make(step) else done, why = Story.craft(marker.itemId) end
			Log.info(string.format("craft %s ok=%s %s", tostring(step and step.item or marker.itemId), tostring(done), tostring(why)))
			if done then S.claims, Story.hereAt, dueAt["study"] = S.claims + 1, now, nil else Story.skip(key, 900, "craft refused") end
		end
	elseif prompt and due("story-prompt", 2.5) then
		-- Counted per quest: the same person has a new job after the last one is done.
		local about = key .. tostring(target.quest or "")
		local talks = Story.used[about]
		if not talks or now - talks.at > 900 then talks = { n = 0, at = now }; Story.used[about] = talks end
		talks.n = talks.n + 1
		-- One talk is enough to take a quest; asking again gets the same screen.
		if target.offer and talks.n > 1 then Story.skip(key, 1800, "offer did not lead to a quest") return true end
		if talks.n > 8 then Story.skip(key, 900, "talked eight times without progress") return true end
		if target.must then Story.mustUntil = now + 15 end
		Log.info(string.format("prompt %s/%s for %s", prompt.ActionText, prompt.ObjectText, key))
		pcall(fireproximityprompt, prompt)
		-- The vines stay solid until they are gone: a way planned at once led around them (live 16:20:53).
		if prompt.ObjectText == "Vines" then Story.settle, Nav.steps, Nav.stepCount = now + 4, {}, 0 end
	end
	if Story.key and not volume and now - Story.hereAt > 25 then
		Story.skip(key, 240, "nothing happened there")
	end
	return true
end

function Story.level()
	local ok, level = pcall(function() return lib("TrainerLevels").getProfileProgress(playerData().attributes).Level end)
	return ok and level or nil
end
-- Nothing gained for four minutes: drop what we are doing, then change place.
function Story.watchdog(level)
	local now, map = os.clock(), tostring(Story.map())
	-- Only a map not seen for a while counts as progress; back and forth between two does not.
	Story.visits = Story.visits or {}
	if map ~= Story.visitMap then
		if now - (Story.visits[map] or -1e9) > 900 then Story.visitMark = (Story.visitMark or 0) + 1 end
		Story.visitMap = map
	end
	Story.visits[map] = now
	-- Time in which something else was going on is no standstill.
	local gap = now - (Story.watchAt or now)
	if gap > 30 and Story.gainAt then Story.gainAt = Story.gainAt + gap end
	Story.watchAt = now
	local mark = table.concat({ S.battles, S.claims, S.caught, level, Story.visitMark or 0 }, "/")
	if mark ~= Story.gain or S.healing then Story.gain, Story.gainAt = mark, now; if not S.healing then Story.stalls = 0 end return end
	if now - Story.gainAt < 240 then return end
	Story.gainAt, Story.stalls = now, (Story.stalls or 0) + 1
	Log.warn(string.format("stalled %d: status=%s goal=%s", Story.stalls, S.status, tostring(S.goal)))
	if Story.key and Story.cache then
		local quest = Story.cache.Marker.trackerQuestId
		if quest and Story.stalls >= 2 then Story.bad["job:" .. tostring(quest)] = now + 600 end
		Story.skip(Story.key, 600, "no gain in 4 minutes")
	end
	if S.patch then S.badPatch = S.badPatch or setmetatable({}, { __mode = "k" }); S.badPatch[S.patch] = now + 600 end
	if Job.pick and Job.pick.id then Story.bad["trainer:" .. Job.pick.id] = now + 900 end
	Job.pick = nil
	S.patch, S.roam, Story.cache = nil, nil, nil
	Nav.blocked, Nav.hits, Sweep.bad = {}, {}, {}
	stopWalk()
	if Story.stalls >= 2 then
		S.badPatch = nil
		local best, bestLevel = nil, -1
		for _, name in lib("Data").getRouteNames() do
			local row = Story.route(name)
			local low = row and row.MinMaxLevel and row.MinMaxLevel[1]
			if low and Story.open(name) and low <= level + 2 and low > bestLevel and name ~= Story.map() and Story.sameServer(name) and now > (Story.bad["stall:" .. name] or 0) then
				local ok, allowed = pcall(lib("MapAccess").canFastTravel, playerData(), name)
				if ok and allowed then best, bestLevel = name, low end
			end
		end
		if best then Story.bad["stall:" .. best] = now + 1800; Story.movedAt = now; Story.travel(best, "stalled here") end
	end
end
-- Returns true while it owns movement.
function Story.tick(root)
	local level, now = leadLevel(), os.clock()
	Story.watchdog(level)
	Story.study()
	if due("progress", 600) then
		Log.info(string.format("progress map=%s trainer=%s top=%d battles=%d wins=%d on-the-way=%d detours=%d dodges=%d caught=%d claims=%d cut=%s cave=%s goal=%s", tostring(Story.map()), tostring(Story.level()), level, S.battles, S.wins, S.bumps or 0, Nav.detours, Nav.dodges, S.caught, S.claims, tostring(Story.canCut()), tostring(Story.caveOpen()), tostring(S.goal)))
	end
	if Story.trainTo > 0 and (level >= Story.trainTo or level >= 100 or now > (Story.trainUntil or 0)) then Story.trainTo = 0 end
	-- The trainer the levels were for is beaten: go on. Live 19:00 to 19:16 the next boss waited for levels nobody needed.
	if Story.trainTo > 0 and Story.trainFoe and due("train-foe", 2) then
		local ok, state = pcall(function() return lib("Rematch").getState(Story.trainFoe) end)
		if ok and state and state ~= "undefeated" then
			Log.info("no more training: " .. Story.trainFoe .. " is beaten")
			Story.trainTo, Story.trainFoe = 0, nil
		end
	end
	if Story.goBack(level) then return true end
	if Job.refill(root) then return true end
	if Job.on() then return Job.tick(root, level) end
	if (S.autoHunt or Story.main == false) and not Story.running() and not Story.recruiting() and Trip.full() and Job.eggTrip(root) then return true end
	if S.autoHunt then
		Story.main, Story.cache, Story.trainTo, Story.recruit = false, nil, 0, nil
		if Story.sinking() then return grindTick(root) end
		if Story.huntTick(root) then return true end
		-- Nothing to do for the hunt itself right now (no plates yet): fights pay for them.
		return S.autoHunt and (Story.leave(level) or grindTick(root)) or false
	end
	if not Story.cache or now > Story.cacheUntil or Story.map() ~= Story.cacheMap then
		S.goal = nil
		local found, fromGame
		for _, step in ipairs({ "must", "marked", "offer", "trainer" }) do
			if CFG.playStory or step == "trainer" then
				local ok, value
				if step == "marked" then ok, value = pcall(Story.marked, level) else ok, value = pcall(Story[step], root, level) end
				-- Only its fights and harder maps need the levels: what it wants done right here goes on.
				if ok and value and step == "marked" and Story.trainTo > 0 and value.Marker.kind ~= "pin" then
					-- A quest fight the team wins as it is does not wait for more levels.
					local odds = value.Marker.defeatTarget and Story.odds(value.Marker.name)
					if odds and odds.win >= 0.8 then Log.info(string.format("no more training: %s win=%.2f", value.Marker.name, odds.win)); Story.trainTo = 0 else value = nil end
				end
				if not ok then if due("story-" .. step, 300) then Log.err("story " .. step, value) end
				elseif value then found, fromGame = value, step == "marked" break end
			end
		end
		-- The game drops and re-adds its goal while the map streams. Keep walking through that.
		local last = Story.cache
		if last and Story.cacheMap == Story.map() and not fromGame and (not found or found.Key ~= last.Key) and now > (Story.bad[last.Key] or 0) and now - (Story.foundAt or 0) < 4 and Story.trainTo == 0 then found = last
		elseif found then Story.foundAt = now end
		Story.cache, Story.cacheUntil, Story.cacheMap = found or false, now + 1, Story.map()
		-- Not Story.need: on the hunt that is the hunt's own, and the goal changed sides every three seconds (a friend's logs).
		local asked = Story.asked
		local side = found and asked and asked.optional and found.Marker.trackerQuestId == asked.job
		Story.main = found and not side and (found.must or found.offer and not found.last or fromGame and found.Marker.trackerQuestId ~= nil and not string.find(found.Marker.trackerQuestId, "^Daily")) or false
		if found and Story.main then Story.mainAt = now end
		if found and not Story.main and Story.recruiting() then found, Story.cache = nil, false; S.goal = "Catching " .. Story.recruit.species .. " for the team" end
		if found and found.Key ~= Story.toldKey then
			Story.toldKey = found.Key
			Log.info(string.format("goal %s (%s) quest=%s", found.Key, Story.main and "main story" or "side", tostring(found.Marker.trackerQuestId)))
		end
	end
	if now < (Story.settle or 0) then
		Story.cache, dueAt["study"] = nil, nil
		stopWalk()
		return true
	end
	if Story.sinking() then return grindTick(root) end
	if Story.hunting() and (Story.running() or not Story.main) then
		if Story.huntTick(root) then return true end
	else Story.wantRun = nil end
	if not Story.surviving() and Story.toMainRoute() then return true end
	local target = Story.cache
	if target and target.Adornee:IsDescendantOf(workspace) and now > (Story.bad[target.Key] or 0) then
		if Story.go(root, target) then return true end
	end
	Story.catch = nil
	S.goal = Story.trainTo > 0 and (level >= Story.cap and "Getting stronger" or string.format("Training to Lv %d", Story.trainTo)) or S.goal or "Levelling up"
	-- The game takes its goal away for a moment between two steps: no trip before it is really gone.
	if Story.mainAt and now - Story.mainAt < 8 and Story.trainTo == 0 then stopWalk() return true end
	if Story.surviving() then return grindTick(root) end
	if Story.recruiting() then
		if Story.toRecruit() then return true end
	elseif Story.need and Story.need.away then
		if Story.seekRoute() then return true end
	elseif Story.betterRoute(level) then return true end
	return Story.leave(level) or grindTick(root)
end

-- Answers a dialogue with more than one reply.
-- 1464: "X wants to merge with Y!" would use up X for good. Say No, so nothing is lost and play goes on.
function Story.merge(dialogue)
	if not (S.autoStory or S.autoGrind or S.autoGrow) then return false end
	local line = tostring(lib("Fusion").peek(dialogue._pageText))
	if table.concat(dialogue._choiceIds, "|") ~= "Yes|No" or not string.find(line, "wants to merge with", 1, true) then return false end
	if due("merge", 0.8) then Log.info("merge offer declined: " .. line); dialogue:_choose(2) end
	return true
end
function Story.reply(dialogue)
	local peek = lib("Fusion").peek
	local labels, line, ids = peek(dialogue._options), peek(dialogue._pageText), dialogue._choiceIds
	local key = "reply:" .. table.concat(ids, "|")
	local used = Story.used[key]
	if not used or os.clock() - used.at > 180 then used = { at = os.clock(), n = {} }; Story.used[key] = used end
	local index = B.reply(line, labels, used.n)
	if not index then
		if due("reply-" .. key, 60) then setStatus("This dialogue needs you"); Log.warn("left to the user: " .. table.concat(labels, " / ")) end
		return
	end
	used.n[index] = (used.n[index] or 0) + 1
	Log.info(string.format("reply %q from %s", tostring(labels[index]), table.concat(labels, " / ")))
	dialogue:_choose(index)
end
-- Live 21:51: an emptied TrainerRematch screen stayed behind, FindFirstChild returned that one and the real screen with
-- its Match button held the game. The newest screen of that name that still has the button is the one that counts.
function Story.screen(gui, name, button)
	local found
	for _, screen in gui:GetChildren() do
		if screen.Name == name and screen:IsA("ScreenGui") and screen.Enabled and screen:FindFirstChild(button, true) then found = screen end
	end
	return found
end
-- Quest offers, trainer rematches and story cards have their own screens.
function Story.panels(gui)
	local function hit(screen, name)
		local found = screen and screen:FindFirstChild(name, true)
		if found and not found:IsA("GuiButton") then found = found:FindFirstChildWhichIsA("GuiButton", true) end
		return found ~= nil and press(found)
	end
	-- Taking this quest would drop another one: keep the one in progress.
	local cancel = gui:FindFirstChild("CancelSideQuest")
	if cancel then
		if os.clock() < (Story.mustUntil or 0) then
			Log.info("dropping the optional quest for the main story")
			hit(cancel, "ConfirmCancelQuest")
			return
		end
		Story.refuse = os.clock() + 6
		hit(cancel, "Close")
		if Story.key then Story.skip(Story.key, 1800, "would drop the quest in progress") end
	end
	for _, name in ipairs({ "QuestDialogueOffer", "TrainerRematch" }) do
		local screen = Story.screen(gui, name, "Match") or Story.screen(gui, name, "Exit")
		if screen then
			if Story.panel ~= screen then Story.panel, Story.presses = screen, 0 return end
			Story.presses = Story.presses + 1
			local decline = os.clock() < (Story.refuse or 0) or Story.presses > 4 or name == "TrainerRematch" and partyHealth() < 50
			if hit(screen, decline and "Exit" or "Match") and Story.presses == 1 then
				Log.info(string.format("%s: %s", name, decline and "declined" or "accepted"))
				-- The game's marker for a new quest needs a moment; do not run after something else.
				if name == "QuestDialogueOffer" and not decline then Story.settle = os.clock() + 3 end
			end
		end
	end
end

-- Popups with nothing to decide: loss, capture, reward and tip screens. Only plain
-- "OK" buttons by name. 1885 puts Robux revives next to its Ok, so prices are never touched.
local OKAY = { "Ok", "OK", "OkButton", "Okay", "OkayButton", "Continue", "ContinueButton", "Dismiss" }
local LEAVE = { AstralWorldRun = true, Shop = true, ShopVendorScreen = true, Gifts = true, PurchaseDelivery = true,
	SurvivalActivate = true, EleonPCScreen = true, TrainerRematch = true, QuestDialogueOffer = true, CancelSideQuest = true, RematchOffer = true,
	DialogueGui = true, MainHud = true, BattleHud = true, LoadingRecovery = true, SettingsScreenLive = true, CapsulesScreenLive = true }
-- 1230 asks after a catch with a full party who should make room. Close sends the new one to storage and
-- Story.team picks the party from there (it held the world after the first catch, live 16:34:38).
-- 2170 asks before a gate ends a Survival run: stay while the quest needs it, go when it does not.
local CLOSE = { CapturePartySwap = { "Close" }, SurvivalTravelWarn = { "Confirm" } }
-- Story.finish closes these.
local FINISH = { PresenterBattleHud = true, BattleResults = true, VictoryScreen = true }
-- Always on screen, so never what holds the world.
local HUD = { MainHud = true, EmoteTopBar = true, EleonRadar = true, SummonHud = true }
local popups = {}
local closed = setmetatable({}, { __mode = "k" })
local function shown(object, screen)
	while object and object ~= screen do
		if object:IsA("GuiObject") and not object.Visible then return false end
		object = object.Parent
	end
	return object == screen
end
-- Leaves a finished battle at once. 0398 shows one XP card per Eleon and waits on each for its own
-- "Click to advance"; then 0405 waits for Continue, a 1 s fade out and a 1 s fade in. Fade.toBlackAsync
-- returns at once when the screen is already black, so cover it first and end the reveal when it starts.
function Story.finish(gui)
	local now = os.clock()
	local screens = {}
	if CFG.skipResults then
		local hud = gui:FindFirstChild("PresenterBattleHud")
		local button = Story.advance
		if hud and not (button and button:IsDescendantOf(hud)) then
			button = due("find-advance", 0.3) and hud:FindFirstChild("Dismiss", true) or nil
			Story.advance = button
		end
		if hud and button and shown(button, hud) then press(button) end
		for _, name in ipairs({ "BattleResults", "VictoryScreen" }) do
			local screen = Story.screen(gui, name, "ContinueButton") or gui:FindFirstChild(name)
			if screen and screen.Enabled then
				screens[#screens + 1] = screen
				local tries = closed[screen] or { n = 0, at = -10 }
				local continue_ = now - tries.at > 1 and screen:FindFirstChild("ContinueButton", true)
				if continue_ and not continue_:IsA("GuiButton") then continue_ = continue_:FindFirstChildWhichIsA("GuiButton", true) end
				if continue_ then
					if tries.n == 0 and name == "BattleResults" and lib("Fade") then
						Story.coverAt = now
						pcall(asGame, lib("Fade").snapToBlack)
					end
					tries.n, tries.at = tries.n + 1, now
					closed[screen] = tries
					press(continue_)
				end
			end
		end
	end
	if not Story.coverAt then
		-- A black screen nobody lifts: a reload between the cover and the reveal did that (live 16:40:35).
		if S.blockedAt and now - S.blockedAt > 12 and not Story.versus(gui) and due("lift-cover", 5) and lib("Fade") and not lib("Hooks").isInBattle() and lib("Fade").findCoverStrength() ~= 0 and not lib("Fade").isFadingFromBlack() then
			Log.warn("black screen left over: lifting it")
			pcall(asGame, lib("Fade").fromBlackAsync, 0)
		end
		return
	end
	local Fade, age = lib("Fade"), now - Story.coverAt
	-- The game starts the reveal itself, after it has left the battle. If the screen ignored us, undo the cover.
	if Fade.isFadingFromBlack() or age > 2.5 and #screens > 0 then
		Story.coverAt = nil
		pcall(asGame, Fade.fromBlackAsync, 0)
	elseif age > 10 then Story.coverAt = nil end
end
function Story.popups(gui)
	local now, open = os.clock(), {}
	for _, screen in ipairs(gui:GetChildren()) do
		if screen:IsA("ScreenGui") and screen.Enabled and not LEAVE[screen.Name] and not (CFG.skipResults and FINISH[screen.Name]) then
			for _, name in ipairs(screen.Name == "SurvivalTravelWarn" and Story.surviving() and { "Cancel" } or CLOSE[screen.Name] or OKAY) do
				local found = screen:FindFirstChild(name, true)
				if found and not found:IsA("GuiButton") then found = found:FindFirstChildWhichIsA("GuiButton", true) end
				if found and shown(found, screen) then
					local state = popups[screen] or { since = now, presses = 0 }
					popups[screen], open[screen] = state, true
					-- Give the screen time to appear, and do not hammer one that ignores us.
					if now - state.since > 0.8 and now > (state.wait or 0) then
						state.presses = state.presses + 1
						state.wait = now + (state.presses > 5 and 60 or 1.2)
						press(found)
						if state.presses == 1 or state.presses == 6 then Log.info(string.format("popup %s: pressed %s (%d)", screen.Name, name, state.presses)) end
					end
					break
				end
			end
		end
	end
	for screen in popups do if not open[screen] then popups[screen] = nil end end
	-- Name whatever holds the world for long, so the next build can handle it.
	if S.blockedAt and now - S.blockedAt > 20 and not lib("Hooks").isInBattle() and due("stuck-ui", 60) then
		local names = {}
		for _, screen in ipairs(gui:GetChildren()) do
			if screen:IsA("ScreenGui") and screen.Enabled and not HUD[screen.Name] then
				local buttons = {}
				for _, item in ipairs(screen:GetDescendants()) do
					if #buttons < 6 and item:IsA("GuiButton") and shown(item, screen) then buttons[#buttons + 1] = item.Name end
				end
				if #buttons > 0 then names[#names + 1] = screen.Name .. "(" .. table.concat(buttons, ",") .. ")" end
			end
		end
		-- The parts of canResumeWorldGameplay (0405) that say no.
		pcall(function()
			for _, name in ipairs({ "Presentations", "Scene", "Dialog", "Evolution", "Hatching", "Victory" }) do
				if lib("Controls").isHeldFor(name) then names[#names + 1] = "hold=" .. name end
			end
			if lib("Hooks").hasPendingExitUi() then names[#names + 1] = "exit-ui" end
			if lib("Fade").findCoverStrength() ~= 0 then names[#names + 1] = "fade" end
		end)
		Log.warn("world blocked by: " .. (#names > 0 and table.concat(names, " ") or "no screen with a button, busy=" .. tostring(S.status)))
	end
end

-- ---------------------------------------------------------------- world loop
local function worldTick()
	local moving = S.autoGrind or S.autoHeal or S.autoApex or S.autoChests or S.autoStory
	if not moving and not S.autoLead then Nav.sprint(false) if Walk.goal then stopWalk() end return end
	if not S.autoStory then
		if Story.need or Story.focused then Story.need = nil; Story.unfocus() end
		Story.main = nil
	end
	if Job.wasOn and not Job.on() then Job.need, Job.pick, Story.need, Story.catch, Story.wantRun, S.patch = nil, nil, nil, nil, nil, nil end
	Job.wasOn = Job.on()
	local ready, blocked = worldReady()
	if S.leaving and os.clock() < S.leaving then return end
	S.leaving = nil
	if S.engage then
		if ready and os.clock() < S.engage then setStatus("Waiting for the apex battle") return end
		S.engage = nil
	end
	if not ready then
		Walk = {}
		-- Short gaps between screens are normal; only name one that lasts.
		S.blockedAt = S.blockedAt or os.clock()
		if blocked == "In battle" or os.clock() - S.blockedAt > 4 then setStatus(blocked) end
		return
	end
	S.blockedAt = nil
	if S.endedAt then
		Log.info(string.format("back in the world %.1f s after the battle", os.clock() - S.endedAt))
		S.endedAt = nil
	end
	local hum, root = character()
	if not hum then return end
	Nav.lastAt = root.Position
	-- Where fast travel puts us down, to use it as a short cut later.
	local landing = Story.landing
	if landing and os.clock() - landing.at <= 0.5 then return end
	if landing then
		local there = Story.map() == landing.map
		if there and landing.from and (root.Position - landing.from).Magnitude < 80 and Story.elsewhere(root.Position) then
			-- Right after a fight the map can change while the character stays: 100 s on Route 2 that counted as Route 1
			-- (a friend's log, 22:59:56 to 23:01:34). Ask again, twice at most.
			if os.clock() - landing.at > 3 then
				Story.landing, Story.unmoved = nil, (Story.unmoved or 0) + 1
				if Story.unmoved <= 2 then
					Log.warn("the map changed but the character did not move: travelling again")
					if Story.travel(landing.map, "not moved yet") then
						if Story.landing then Story.landing.from = landing.from end
						return
					end
				end
			end
		elseif there then Story.unmoved = 0; Story.landed[landing.map], Story.landing = root.Position, nil
		elseif os.clock() - landing.at > 10 then Story.landing = nil end
	end
	if S.autoStory and Story.escape(root) then return end
	if S.autoHeal and healTick(root) then return end
	-- The main story pays far more than anything beside it, so nothing cuts in while it has a goal.
	-- `nil` means the story has not been looked at yet.
	-- A hunt for a teammate also goes first: an Apex and four chests came before one look at the grass (live 16:32:41).
	if not S.autoHunt and (not S.autoStory or Story.main == false and not Story.recruiting() and not Story.running()) then
		-- An Apex cannot be caught, and its experience is worth nothing once the hunt is on.
		if S.autoApex and Job.side("apex") and not Story.hunting() and apexTick(root) then return end
		if S.autoChests and Job.side("chests") and chestTick(root) then return end
	end
	if S.autoChests and Story.running() and Story.graceLeft() > 2 and chestTick(root) then return end
	if S.autoStory and Story.tick(root) then return end
	if S.autoGrind then grindTick(root)
	else
		if S.autoLead then leadTick(findPatch(root)) end
		if Walk.goal then stopWalk() end
	end
end

-- ---------------------------------------------------------------- claims
local questTried = {}
-- Same count the Pedia's own notification uses (1781 anyMilestoneClaimable).
local function pediaClaims()
	local data, Pedia, Live = playerData(), lib("Pedia"), lib("PediaLive")
	local out, levels = {}, {}
	if not data or not Pedia or not Live then return out end
	local function resolved(value)
		if type(value) == "table" and rawget(value, "handle") ~= nil then return value:waitForResolution() end
		return value
	end
	local claimed = resolved(data.claimedPediaRewards)
	if claimed == nil then return out end
	for key, level in resolved(data.eleonPediaUnlockLevels) or {} do levels[key] = level end
	for _, record in resolved(data.eleons) or {} do Live.addOwnedEleonUnlock(levels, record) end
	for _, variant in ipairs({ "normal", "shiny" }) do
		local count = Pedia.countAtLeast(Pedia.getCatalog(), levels, variant == "shiny", Pedia.DiscoveryLevel.Captured)
		for _, milestone in Pedia.getMilestones(variant) do
			if Pedia.canClaim(milestone, count, claimed) then out[#out + 1] = milestone.id end
		end
	end
	return out
end
local function claimTick()
	if (S.autoHunt or Trip.full()) and CFG.changeServers then
		if Trip.arm() and due("trip-note", 60) then Trip.save() end
	elseif Trip.armed then Trip.disarm() end
	-- The one picked on the Hunt page is hunted as soon as the story allows it; until then autoplay simply plays on.
	if Trip.full() and CFG.mode == "all" and CFG.huntFor ~= "" and not S.autoHunt and S.startHunt and os.clock() > (S.aimAt or 0) then
		S.aimAt = os.clock() + 60
		S.startHunt(true)
	end
	Story.grow()
	if Trip.full() then Job.lay() end
	Job.release()
	if S.autoQuests and due("quests", 20) then
		local ok, list = pcall(function()
			return lib("QuestRules").listClaimable(Story.questViews(), {})
		end)
		if not ok and due("quest-error", 300) then Log.err("quests", list) end
		for _, entry in ipairs(ok and list or {}) do
			if os.clock() > (questTried[entry.questId] or 0) then
				questTried[entry.questId] = os.clock() + 120
				lib("QuestRemote").claim(entry.questId, function(done, _, why)
					if done then S.claims = S.claims + 1 end
					Log.info(string.format("quest %s ok=%s %s", entry.questId, tostring(done), tostring(why)))
				end)
			end
		end
	end
	if S.autoMail and due("mail", 300) then
		local data = playerData()
		local ok, any = pcall(function() for _, count in data.itemMail do if count then return true end end return false end)
		if ok and any then
			local done, why = request("ITEM_MAIL_COLLECT_ALL")
			if done then S.claims = S.claims + 1 end
			Log.info("mail ok=" .. tostring(done) .. " " .. tostring(why))
			-- "Some items remain": the bag is full for them, and asking every five minutes changes nothing.
			if string.find(tostring(why), "remain", 1, true) then dueAt.mail = os.clock() + 1800 end
		end
	end
	if S.autoPedia and due("pedia", 60) then
		local ok, ready = pcall(pediaClaims)
		if not ok then Log.err("pedia", ready) end
		for _, id in ipairs(ok and ready or {}) do
			if os.clock() > (questTried[id] or 0) then
				questTried[id] = os.clock() + 300
				local done, why = request("PEDIA_CLAIM_REWARD", id)
				if done then S.claims = S.claims + 1 end
				Log.info(string.format("pedia %s ok=%s %s", id, tostring(done), tostring(why)))
			end
		end
	end
	if S.autoHatch and (due("hatch", 15) or S.hatchRefused and Story.map() == "Lobby" and due("hatch-lobby", 15)) then
		local data, ready = playerData(), {}
		pcall(function()
			for slot, row in data.hatchSlots do
				if type(row) == "table" and tonumber(row.readyAt) and row.readyAt <= workspace:GetServerTimeNow() then ready[#ready + 1] = tonumber(slot) end
			end
		end)
		if #ready > 0 then
			table.sort(ready)
			local done, why = request("INCUBATOR_COLLECT", ready)
			if done then S.claims, S.hatchRefused = S.claims + #ready, nil else S.hatchRefused, dueAt.hatch = true, os.clock() + 600 end
			Log.info(string.format("hatch slots=%d ok=%s %s", #ready, tostring(done), tostring(why)))
		end
	end
end

-- ---------------------------------------------------------------- astral world
local Run = {}
local function watchAstral()
	if Run.conn then return end
	local Astral = lib("Astral")
	local state = Astral and node(Astral.RUN_STATE_NODE)
	if not state then return end
	local ok, conn = pcall(function() return state:connect(function(snapshot) if type(snapshot) == "table" then Run.state = snapshot end end) end)
	if ok and conn then Run.conn = conn; S.conns[#S.conns + 1] = conn end
end
local LOOT_ORDER = { Loot = 1, Merchant = 2, Enemy = 3, Challenge = 4, Boss = 5 }
local XP_ORDER = { Challenge = 1, Enemy = 2, Loot = 3, Merchant = 4, Boss = 5 }
local function astralTick()
	watchAstral()
	local Astral, run = lib("Astral"), Run.state
	if not S.autoAstral or not Astral or not run or LP:GetAttribute(Astral.PLAYER_STATE_ATTRIBUTE) ~= Astral.RUN_STATE then return end
	local key = table.concat({ tostring(run.runId), tostring(run.floorNumber), tostring(run.rowNumber), tostring(run.phase) }, ":")
	if run.inBattle or Run.key == key and os.clock() < (Run.retry or 0) then return end
	if Run.key ~= key then Run.key, Run.retry = key, os.clock() + 0.8 + math.random() return end
	Run.retry = os.clock() + 10
	local name, arg
	if run.phase == "FightReady" then name, arg = Astral.FIGHT_READY_NODE, true
	elseif run.phase == "Rewards" or run.phase == "Merchant" then name = Astral.ROOM_DONE_NODE
	elseif run.phase == "FloorDecision" then
		name, arg = Astral.FLOOR_CHOICE_NODE, run.mayContinue ~= false and partyHealth() >= CFG.extractAt and "Continue" or "Extract"
	elseif run.phase == "MapVote" then
		local order, best = CFG.lootFirst and LOOT_ORDER or XP_ORDER, nil
		for _, room in ipairs(run.mapNodes or {}) do
			if room.reachable and (not best or (order[room.kind] or 9) < (order[best.kind] or 9)) then best = room end
		end
		if best then name, arg = Astral.MAP_VOTE_NODE, best.id end
	end
	if not name then return end
	local ok, why
	if arg == nil then ok, why = request(name) else ok, why = request(name, arg) end
	setStatus("Astral World: " .. tostring(run.phase))
	Log.info(string.format("astral %s arg=%s ok=%s %s", key, tostring(arg), tostring(ok), tostring(why)))
end

-- ---------------------------------------------------------------- ESP
local folder = Instance.new("Folder")
folder.Name = "EleonsMarks"
pcall(function() folder.Parent = (cloneref and cloneref(CoreGui)) or CoreGui end)
local marks, alerted = {}, setmetatable({}, { __mode = "k" })
local COLORS = {
	shiny = Color3.fromRGB(255, 220, 90), mythical = Color3.fromRGB(255, 105, 180), legendary = Color3.fromRGB(255, 160, 60),
	apex = Color3.fromRGB(255, 80, 80), watch = Color3.fromRGB(120, 255, 200), new = Color3.fromRGB(120, 200, 255),
	normal = Color3.fromRGB(225, 225, 230), grass = Color3.fromRGB(120, 220, 110), chest = Color3.fromRGB(240, 200, 110), heal = Color3.fromRGB(110, 235, 170),
}
local function dropMark(target)
	local mark = marks[target]
	if not mark then return end
	marks[target] = nil
	mark.gui:Destroy()
	if mark.glow then mark.glow:Destroy() end
end
local function setMark(target, text, color, glow)
	local mark = marks[target]
	if not mark then
		local gui = Instance.new("BillboardGui")
		gui.AlwaysOnTop, gui.Size, gui.StudsOffsetWorldSpace = true, UDim2.fromOffset(190, 34), Vector3.new(0, 4, 0)
		gui.Adornee = target
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency, label.Size, label.Font, label.TextSize = 1, UDim2.fromScale(1, 1), Enum.Font.GothamBold, 13
		label.TextStrokeTransparency = 0.4
		label.Parent = gui
		gui.Parent = folder
		mark = { gui = gui, label = label }
		marks[target] = mark
	end
	if mark.text ~= text then mark.text = text; mark.label.Text = text end
	if mark.color ~= color then mark.color = color; mark.label.TextColor3 = color end
	if glow and not mark.glow then
		mark.glow = Instance.new("Highlight")
		mark.glow.FillTransparency, mark.glow.Adornee, mark.glow.Parent = 0.75, target, folder
	elseif not glow and mark.glow then mark.glow:Destroy() mark.glow = nil end
	if mark.glow then mark.glow.FillColor, mark.glow.OutlineColor = color, color end
end
local function classify(model)
	local Data = lib("Data")
	local info = Data and Data.findEleon(model.Name)
	local name = info and (info.displayName or info.name) or model.Name
	if model:GetAttribute("IsShiny") then return "Shiny " .. name, COLORS.shiny, true end
	if watched(model.Name, name) then return "Wanted " .. name, COLORS.watch, true end
	if info and info.rarity == "Mythical" then return "Mythical " .. name, COLORS.mythical, true end
	if info and info.rarity == "Legendary" then return "Legendary " .. name, COLORS.legendary, true end
	if model:GetAttribute("IsApex") then return "Apex " .. name, COLORS.apex, true end
	if CFG.espUncaught and info and not caughtBefore(model.Name) then return "New " .. name, COLORS.new, false, true end
	return name, COLORS.normal, false
end
local function espTick()
	local _, root = character()
	local seen, draw = {}, {}
	local function show(target, text, color, glow)
		local pos = root and positionOf(target)
		local d = pos and (pos - root.Position).Magnitude or 0
		seen[target] = true
		draw[#draw + 1] = { target, string.format("%s  %dm", text, math.floor(d / 5) * 5), color, glow }
	end
	-- Reading game data needs the game's identity; drawing into CoreGui needs ours.
	asGame(function()
	local world = workspace:FindFirstChild("WorldEleons")
	for _, model in ipairs(world and world:GetChildren() or {}) do
		-- OwnerUser marks another player's summoned companion.
		if model:IsA("Model") and not model:GetAttribute("OwnerUser") then
			local text, color, rare, new = classify(model)
			if CFG.espRare and rare or CFG.espUncaught and new or CFG.espAll then show(model, text, color, rare) end
			if rare and CFG.rareAlert and not alerted[model] and not model:GetAttribute("IsApex") then alerted[model] = true; notify(text .. " spawned nearby") end
		end
	end
	if CFG.espPlaces then
		for _, model in ipairs(CollectionService:GetTagged("WildEncounter")) do
			local info = model:IsA("Model") and model:IsDescendantOf(workspace) and patchInfo(model)
			if info then show(model, string.format("Grass Lv %d-%d", info.MinLevel, info.MaxLevel), COLORS.grass) end
		end
	end
	if CFG.espPlaces then
		for _, chest in ipairs(CollectionService:GetTagged("Chest")) do
			local id = chest:GetAttribute("ChestId")
			if type(id) == "string" and (chest:IsA("Model") or chest:IsA("BasePart")) and chest:IsDescendantOf(workspace) and chestReady(id) then show(chest, "Chest", COLORS.chest) end
		end
	end
	if CFG.espPlaces then
		for _, tag in ipairs({ "HealingPad", "RouteHealer" }) do
			for _, pad in ipairs(CollectionService:GetTagged(tag)) do
				if (pad:IsA("Model") or pad:IsA("BasePart")) and pad:IsDescendantOf(workspace) then show(pad, "Healer", COLORS.heal) end
			end
		end
	end
	end)
	for _, mark in ipairs(draw) do setMark(table.unpack(mark, 1, 4)) end
	for target in table.clone(marks) do if not seen[target] then dropMark(target) end end
end

-- ---------------------------------------------------------------- loops
local resumed, remembered = Trip.take(), false
if not resumed and CFG.autoOn ~= "" and CFG.autoUser == tostring(LP.UserId) then resumed, remembered = string.split(CFG.autoOn, ","), true end
-- A long frame, and how much of it was ours: the Hub's health line only knows that there was one.
Story.frame = { n = 0, ours = 0, top = 0, who = "-" }
function Story.hitch()
	local frame, now = Story.frame, os.clock()
	local took = now - (frame.at or now)
	if took > 0.25 and due("hitch", 60) then
		local at = current.session and string.format("%.1f s into a battle", now - (current.at or now))
			or S.endedAt and now - S.endedAt < 60 and string.format("%.1f s after a battle", now - S.endedAt) or "in the world"
		Log.info(string.format("hitch %d ms: ours %d ms (most: %s %d ms), %s, status: %s", took * 1000, frame.ours * 1000, frame.who, frame.top * 1000, at, tostring(S.status)))
	end
	frame.at, frame.n, frame.ours, frame.top, frame.who = now, frame.n + 1, 0, 0, "-"
end
local function loop(name, gap, fn, level)
	task.spawn(function()
		if resumed then Trip.waitForGame(remembered) end
		while S.alive do
			if level then identity(level) end
			local frame, began = Story.frame.n, os.clock()
			local ok, err = pcall(fn)
			local took = os.clock() - began
			-- One that waited in between ran in slices over several frames; its time is not this frame's.
			if Story.frame.n == frame then
				Story.frame.ours = Story.frame.ours + took
				if took > Story.frame.top then Story.frame.top, Story.frame.who = took, name end
			end
			-- The same error once a minute is enough to diagnose it.
			if not ok and due("err-" .. name .. tostring(err), 60) then Log.err(name, err) end
			task.wait(gap)
		end
	end)
end
loop("battle", 0.1, battleTick, 2)
loop("skip", 0.08, skipTick)
loop("world", 0.15, worldTick, 2)
loop("walk", 0.03, followTick, 2)
loop("claims", 1, claimTick, 2)
loop("astral", 0.5, astralTick, 2)
loop("rejoin", 5, Trip.rejoin)
loop("esp", 0.5, espTick)

S.conns[#S.conns + 1] = RunService.Stepped:Connect(function() pcall(Sweep.step) pcall(Story.hitch) end)
if LP.OnTeleport then
	S.conns[#S.conns + 1] = LP.OnTeleport:Connect(function(state)
		if state == Enum.TeleportState.Started then Trip.save()
		elseif state == Enum.TeleportState.Failed then S.leaving = nil end
	end)
end
S.conns[#S.conns + 1] = LP.Idled:Connect(function()
	if not S.alive or not CFG.antiAfk then return end
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end)

-- ---------------------------------------------------------------- teardown
local function destroy()
	if Story.coverAt and lib("Fade") then pcall(asGame, lib("Fade").fromBlackAsync, 0) end
	if not S.alive then return true end
	local saved, saveError = flushConfig()
	if saved == false then return false, saveError end
	if S.shell then
		local ok, why = S.shell.destroy()
		if ok == false then return false, why end
	end
	S.alive = false
	Trip.disarm()
	Story.unfocus()
	stopWalk()
	pcall(Nav.sprint, false)
	pcall(Nav.save)
	if current.session then pcall(function() current.session:SetSpeed(1) end) end
	if current.conn then pcall(function() current.conn:Disconnect() end) end
	if current.entryConn then pcall(function() current.entryConn:Disconnect() end) end
	for _, conn in ipairs(S.conns) do pcall(function() conn:Disconnect() end) end
	S.conns = {}
	for target in table.clone(marks) do dropMark(target) end
	folder:Destroy()
	closeConfig()
	if G[GKEY] == S then G[GKEY] = nil end
	Log.info("unloaded")
	return true
end
S.destroy = destroy
G[GKEY] = S

S.conns[#S.conns + 1] = UserInputService.InputBegan:Connect(function(input, processed)
	if processed or input.KeyCode ~= Enum.KeyCode.K then return end
	task.defer(destroy)
end)

-- ---------------------------------------------------------------- UI
local HOST = G.__R3ST_HOST
local Kit = HOST and HOST.ui
if type(Kit) ~= "table" then
	Log.warn("open this module from the Hub")
	destroy()
	return
end

-- HUB_UI_BEGIN
assert(Kit and Kit.SHELL_CONTRACT == "1", "R3ST shell contract mismatch")
local Shell
Shell = Kit.moduleShell({
	id = "eleons", title = "Eleons", version = BUILD_VERSION,
	cfg = CFG, save = function() return saveConfig(true) end, conns = S.conns,
	tabs = { "Play", "Task", "Hunt", "Settings" }, keep = { folder },
	onUnload = function()
		local handle = getgenv()[GKEY]
		if handle and type(handle.destroy) == "function" then return handle.destroy() end
	end,
	onSettings = function() Shell.show("Settings") end,
})
local W, H = Shell.W, Shell.host
local panel = Shell.root
S.shell = Shell
S.flush = function()
	local ok, why = flushConfig()
	if ok == false then return false, why end
	return Shell.W.flush()
end
-- Remembers which automation is on, so a reload or a new session continues the same way.
local function keepAuto()
	local on = {}
	for key, value in S do if value == true and string.sub(key, 1, 4) == "auto" then on[#on + 1] = key end end
	table.sort(on)
	CFG.autoOn, CFG.autoUser = table.concat(on, ","), tostring(LP.UserId)
	saveConfig()
end
local function keep(page, key, label, desc)
	W.toggle(page, { label = label, desc = desc, key = key, fullRow = true, stateText = true,
		get = function() return CFG[key] end,
		set = function(value) CFG[key] = value; saveConfig() end })
end
local FULL = { "autoGrow", "autoChests", "autoApex", "autoStory", "autoBattle", "autoCatch", "autoGrind", "autoHeal", "autoLead", "autoLearn", "autoQuests", "autoMail", "autoPedia", "autoHatch", "autoAstral" }
local FIGHT = { "autoBattle", "autoCatch", "autoLearn", "autoAstral" }
Trip.full = function() for _, key in ipairs(FULL) do if not S[key] then return false end end return true end
function S.fullAutoplay(value)
	if not value and S.autoHunt then S.stopHunt() end
	for _, key in ipairs(FULL) do S[key] = value == true end
	S.aimAt = 0
	keepAuto()
	Log.info("full autoplay -> " .. tostring(value == true))
end
-- Only the battles: the player walks.
function S.fightOnly(value)
	S.fullAutoplay(false)
	for _, key in ipairs(FIGHT) do S[key] = value == true end
	keepAuto()
	Log.info("fight for me -> " .. tostring(value == true))
end
-- The hunt borrows what it needs and gives everything back as it was.
local BORROW = { "autoStory", "autoBattle", "autoCatch", "autoHeal", "autoLead" }
function S.startHunt(quiet)
	local species = CFG.huntFor
	if species == "" then S.huntSays = "Pick an Eleon first" return false end
	if S.autoHunt then return true end
	local stage, why = asGame(Story.quarry, species)
	if stage and (CFG.huntHidden or CFG.huntShiny) then
		if CFG.huntHidden and not asGame(Story.hiddenOf, species) then stage, why = nil, asGame(Story.nameOf, species) .. " has no hidden passive"
		elseif not stage.route and not (stage.need and stage.need.catch[species]) then stage, why = nil, asGame(Story.nameOf, species) .. " is not found in the wild. Pick the form it evolves from" end
	end
	if not stage then S.huntSays = why or "Join the game world first"; if not quiet then notify(S.huntSays) end return false end
	local had = asGame(Story.goalCount, species)
	if not had then S.huntSays = "The game is still loading, try again in a moment"; if not quiet then notify(S.huntSays) end return false end
	local before = {}
	for _, key in ipairs(BORROW) do if S[key] then before[#before + 1] = key end; S[key] = true end
	-- CaptureTime is the server's clock (3991); a PC clock that runs ahead would hide every reject from Job.unwanted.
	CFG.huntBefore, CFG.huntHad, CFG.huntFrom = table.concat(before, ","), had, Story.serverTime()
	Story.sifted = 0
	Story.gotIt, Story.stageAt, Story.stageNow, S.patch, S.huntSays = nil, 0, nil, nil, nil
	S.autoHunt = true
	keepAuto()
	Log.info(string.format("hunt %s started, had %d: %s", species, CFG.huntHad, stage.text))
	return true
end
function S.stopHunt(why)
	if not S.autoHunt then return end
	S.autoHunt = false
	local before = "," .. CFG.huntBefore .. ","
	for _, key in ipairs(BORROW) do S[key] = string.find(before, "," .. key .. ",", 1, true) ~= nil end
	Story.need, Story.cache, Story.stageAt, Story.stageNow, Story.wantRun, S.patch, S.goal = nil, nil, 0, nil, nil, nil, nil
	S.huntSays = why or "Stopped"
	keepAuto()
	Log.info("hunt over: " .. S.huntSays)
	if why then notify(why) end
end
S.TASKS = {
	{ id = "all", label = "Everything", desc = "Story, quests, then rare Eleons" },
	{ id = "trainer", label = "Level up my trainer", desc = "Stops at the level below" },
	{ id = "team", label = "Level up my team", desc = "Keeps your six; stops when all of them have the level below" },
	{ id = "money", label = "Make money", desc = "Bosses, route, daily and weekly quests, trainers and chests that pay credits" },
	{ id = "quests", label = "Daily and weekly quests", desc = "Does every open one, then levels until new ones come" },
	{ id = "craft", label = "Craft an item", desc = "Gathers what it needs, crafts it and stops, or goes on until the bag is full" },
	{ id = "npc", label = "Farm a trainer or Apex", desc = "Fights the one you pick below whenever it is ready" },
}
function S.setTask(mode)
	if mode ~= "all" and S.autoHunt then S.stopHunt() end
	if mode ~= CFG.mode then Log.info("task -> " .. mode) end
	CFG.mode = mode
	Job.recraft()
	Job.reset()
	S.aimAt, dueAt.study = 0, nil
	saveConfig()
end
function S.taskText()
	local label = ""
	for _, row in ipairs(S.TASKS) do if row.id == CFG.mode then label = row.label end end
	local text = label .. (S.jobNote and "  •  " .. S.jobNote or "") .. (S.jobRate and "  •  " .. S.jobRate or "")
	return CFG.mode ~= "all" and not Trip.full() and not S.jobNote and text .. "  •  switch on Autoplay to start" or text
end
local play = Shell.page("Play")
W.section(play, "Autoplay")
W.toggle(play, { label = "Autoplay", desc = "Plays the whole game from where you are, or the one thing picked under Task", fullRow = true, stateText = true,
	get = function() return Trip.full() or S.autoHunt end,
	set = function(value) S.fullAutoplay(value) end })
keep(play, "autoTeam", "Pick my team for me", "Off: your party, its order and held items stay as you set them")
W.section(play, "Right now")
W.statusRow(play, function() return "Doing: " .. S.status end)
W.statusRow(play, function() return "Goal: " .. (S.goal or "none") end)
W.statusRow(play, function() return "Task: " .. S.taskText() end)
W.statusRow(play, function() return "Battle: " .. S.battleStatus end)
W.statusRow(play, function() return "Rare hunt: " .. (CFG.mode ~= "all" and "off while a task is picked" or S.huntNote and (S.huntStage or "") .. "  •  " .. S.huntNote or "starts when the story is done") end)
W.statusRow(play, function() return string.format("Battles %d  •  Wins %d  •  Caught %d  •  Claims %d", S.battles, S.wins, S.caught, S.claims) .. (S.released and "  •  Released " .. S.released or "") end)

local taskPage = Shell.page("Task")
W.section(taskPage, "What should Autoplay do?")
W.statusRow(taskPage, function() return S.taskText() end)
W.picker(taskPage, { placeholder = "Search tasks...", height = 300, refresh = 30, empty = "",
	items = function() return S.TASKS end,
	get = function() return CFG.mode end,
	set = function(mode) S.setTask(mode) end })
W.section(taskPage, "Goals")
W.number(taskPage, { label = "Stop at level", key = "goalLevel", min = 2, max = 60, get = function() return CFG.goalLevel end, set = function(value) CFG.goalLevel = math.floor(value); saveConfig() end })
W.number(taskPage, { label = "Stop at credits (0 = never)", key = "goalMoney", min = 0, max = 10000000, get = function() return CFG.goalMoney end, set = function(value) CFG.goalMoney = math.floor(value); saveConfig() end })
keep(taskPage, "alsoQuests", "Quests for money and items", "Route quests pay up to 13200 credits, daily and weekly ones 500 to 2500. Crafting takes those that pay a missing item")
W.section(taskPage, "How far may it go?")
keep(taskPage, "playStory", "Play the story", "Off: the story stays where it is; only quests done before are repeated, for money")
keep(taskPage, "newTrainers", "Fight new trainers", "Off: only trainers you have beaten before")
W.picker(taskPage, { placeholder = "Search places...", height = 220, refresh = 10, empty = "Waiting for the game",
	items = function()
		local list = asGame(function()
			local out = {}
			for name, at in Job.ORDER do
				if at > 0 and Story.route(name) then out[#out + 1] = { id = name, label = Story.placeName(name), desc = "Go no further than this", at = at } end
			end
			return out
		end) or {}
		table.sort(list, function(a, b) return a.at < b.at or a.at == b.at and a.label < b.label end)
		table.insert(list, 1, { id = "", label = "No limit", desc = "Go wherever the game lets you" })
		return list
	end,
	get = function() return CFG.stopAt end,
	set = function(name) CFG.stopAt = name; Job.pick = nil; saveConfig() end })
W.section(taskPage, "Crafting")
W.toggle(taskPage, { label = "Auto craft", desc = "Off: nothing is crafted except the item you pick below, and plates if the next switch is on", key = "autoCraft", fullRow = true, stateText = true,
	get = function() return CFG.autoCraft end,
	set = function(value)
		CFG.autoCraft = value
		-- Plans and refusals made under the other setting no longer count.
		Job.plan, Story.need, Story.cache, Story.stageAt, Story.bad.brew, dueAt.study = nil, nil, nil, 0, nil, nil
		saveConfig()
		Log.info("auto craft -> " .. tostring(value))
	end })
W.toggle(taskPage, { label = "Farm plates when I run out", desc = "During a hunt or task: gathers the materials, crafts 10 Hexaplates and goes on. Leaves a Survival run for it", key = "farmPlates", fullRow = true, stateText = true,
	get = function() return CFG.farmPlates end,
	set = function(value)
		CFG.farmPlates, Story.bad.refill = value, nil
		saveConfig()
		Log.info("farm plates when out -> " .. tostring(value))
	end })
W.toggle(taskPage, { label = "Keep crafting until full", desc = "For the item picked below: gathers and crafts again and again until your bag holds no more of it", key = "craftFull", fullRow = true, stateText = true,
	get = function() return CFG.craftFull end,
	set = function(value)
		CFG.craftFull = value
		Job.recraft()
		saveConfig()
		Log.info("keep crafting until full -> " .. tostring(value))
	end })
W.number(taskPage, { label = "How many", key = "craftCount", min = 1, max = 99, get = function() return CFG.craftCount end, set = function(value) CFG.craftCount = math.floor(value); Job.recraft(); saveConfig() end })
W.picker(taskPage, { placeholder = "Search items...", height = 260, refresh = 10, empty = "Waiting for the game",
	items = function()
		local list = asGame(function()
			local out = {}
			for item, entry in playerData() and Story.recipes(true).item or {} do
				local price = {}
				for _, part in ipairs(entry.price) do price[#price + 1] = part.n .. " " .. Job.itemName(part.item) end
				out[#out + 1] = { id = item, label = Job.itemName(item), desc = (entry.yield > 1 and "Makes " .. entry.yield .. ": " or "") .. table.concat(price, ", ") }
			end
			return out
		end) or {}
		table.sort(list, function(a, b) return a.label < b.label end)
		return list
	end,
	get = function() return CFG.craftItem end,
	set = function(item) CFG.craftItem, Job.pick = item, nil; S.setTask("craft") end })
W.section(taskPage, "Trainer or Apex to farm")
keep(taskPage, "healAfter", "Heal after every battle", "While farming the one picked here: back to full health before the next fight, in town if no healer is near")
W.picker(taskPage, { placeholder = "Search trainers and Apexes...", height = 260, refresh = 10, empty = "Waiting for the game",
	items = function()
		local list = asGame(function()
			local out = {}
			local all = table.clone(playerData() and Job.book() or {})
			for id, apex in playerData() and Job.apexes() or {} do all[id] = apex end
			for id, row in all do
				local loot = {}
				for item, n in Job.awards(id) do loot[#loot + 1] = (n >= 1 and math.floor(n + 0.5) .. " " or "") .. Job.itemName(item) end
				table.sort(loot)
				out[#out + 1] = { id = id, label = string.format("%s (Lv %d)", row.name, row.level), at = row.level,
					desc = Story.placeName(row.map) .. (row.night and ", at night" or "") .. "  •  " .. (#loot > 0 and table.concat(loot, ", ", 1, math.min(4, #loot)) or "Experience") }
			end
			return out
		end) or {}
		table.sort(list, function(a, b) return a.at < b.at or a.at == b.at and a.id < b.id end)
		return list
	end,
	get = function() return CFG.farmNpc end,
	set = function(id) CFG.farmNpc, Job.pick = id, nil; S.setTask("npc") end })
W.section(taskPage, "Eggs and storage")
keep(taskPage, "eggs", "Hatch eggs", "Takes eggs to the incubator in the Lobby and collects them")
W.toggle(taskPage, { label = "Release spare Eleons", desc = "Common ones caught from now on; keeps the best of each. Cannot be undone", key = "release", fullRow = true, stateText = true,
	get = function() return CFG.release end,
	set = function(value)
		CFG.release, CFG.releaseFrom = value, value and Story.serverTime() or 0
		saveConfig()
		Log.info("release spare Eleons -> " .. tostring(value))
	end })

local hunt = Shell.page("Hunt")
W.section(hunt, "What should Autoplay hunt?")
W.statusRow(hunt, function()
	if S.autoHunt then return "Hunting " .. (S.huntStage or CFG.huntFor) end
	if CFG.huntFor == "" then return (S.huntSays and S.huntSays .. "  •  " or "") .. "Every rare Eleon, one after the other" end
	return S.huntSays or not Trip.full() and "Switch on Autoplay to hunt " .. tostring(asGame(Story.nameOf, CFG.huntFor)) or "Starting"
end)
W.toggle(hunt, { label = "Only catch shiny rares", desc = "Beats other Legendary and Mythical ones without a plate. The Eleon picked below and the names in Settings are still caught", key = "shinyOnly", fullRow = true, stateText = true,
	get = function() return CFG.shinyOnly end,
	set = function(value)
		CFG.shinyOnly = value
		-- What the hunt goes after next depends on it.
		Story.stageAt, Story.stageNow, Story.need = 0, nil, nil
		saveConfig()
		Log.info("legendary and mythical only if shiny -> " .. tostring(value))
	end })
W.toggle(hunt, { label = "Only with its hidden passive", desc = "Always looks with Mind Meld first and only catches one that has it. Without anyone standing who knows Mind Meld it catches and checks", key = "huntHidden", fullRow = true, stateText = true,
	get = function() return CFG.huntHidden end,
	set = function(value)
		-- What counts as "got it" changes, so a hunt under way starts over; Autoplay does that by itself.
		if S.autoHunt then S.stopHunt() end
		CFG.huntHidden, S.huntSays, S.aimAt = value, nil, 0
		saveConfig()
		Log.info("hunt for the hidden passive -> " .. tostring(value))
	end })
W.toggle(hunt, { label = "Only the shiny one", desc = "Of the Eleon picked below. Hunts until it has a shiny one; everything else, other shinies too, is beaten without a plate", key = "huntShiny", fullRow = true, stateText = true,
	get = function() return CFG.huntShiny end,
	set = function(value)
		if S.autoHunt then S.stopHunt() end
		CFG.huntShiny, S.huntSays, S.aimAt = value, nil, 0
		saveConfig()
		Log.info("hunt for the shiny one -> " .. tostring(value))
	end })
keep(hunt, "huntRelease", "Release the ones without it", "Only that Eleon and only those caught on this hunt. Cannot be undone")
W.picker(hunt, { placeholder = "Search Eleons...", height = 380, refresh = 3, empty = "Waiting for the game",
	items = function()
		local list = asGame(function()
			local out = {}
			-- Places change with day and night, so they are looked up again every minute.
			if not S.huntFrom or os.clock() > S.huntFromAt then S.huntFrom, S.huntFromAt = {}, os.clock() + 60 end
			for _, species in ipairs(playerData() and lib("Data").getEleonIds() or {}) do
				if S.huntFrom[species] == nil then
					local ok, text = pcall(Story.sourceText, species)
					if not ok and not S.huntFault then S.huntFault = true Log.warn("hunt list: " .. tostring(text)) end
					S.huntFrom[species] = ok and text or "Place not known"
				end
				out[#out + 1] = { id = species, label = Story.nameOf(species), desc = (Story.have(species) and "Owned  •  " or "") .. S.huntFrom[species] }
			end
			return out
		end) or {}
		table.sort(list, function(a, b) return a.label < b.label end)
		table.insert(list, 1, { id = "", label = "Every rare Eleon", desc = "Legendary, Mythical, then missing ones and shinies" })
		return list
	end,
	get = function() return CFG.huntFor end,
	set = function(species)
		if species == CFG.huntFor then return end
		if S.autoHunt then S.stopHunt() end
		CFG.huntFor, S.huntSays, S.aimAt = species, nil, 0
		if species ~= "" and CFG.mode ~= "all" then S.setTask("all") end
		saveConfig()
	end })

local settings = Shell.page("Settings")
W.section(settings, "Playing yourself")
W.toggle(settings, { label = "Fight for me", desc = "You walk, it battles and catches for you", fullRow = true, stateText = true,
	get = function() return S.autoBattle and not Trip.full() and not S.autoHunt end,
	set = function(value) S.fightOnly(value) end })
W.section(settings, "Also catch")
keep(settings, "catchRare", "Rare", "Shiny ones are always caught, Legendary and Mythical ones too unless the Hunt page says only shiny")
keep(settings, "catchUncaught", "New species", "Species you never caught; good plates stay for rares")
do
	local row = W.row(settings, 44)
	W.search(row, { text = CFG.watch, placeholder = "Other names, separated by commas",
		changed = function(text) CFG.watch = string.sub(text, 1, 300); saveConfig() end })
end
W.section(settings, "Show through walls")
keep(settings, "espRare", "Rare Eleons", "Shiny, Mythical, Legendary, apex and the names above")
keep(settings, "espAll", "All Eleons", "Every Eleon walking around")
keep(settings, "espPlaces", "Places", "Ready chests, healers and tall grass")
W.section(settings, "Module")
W.slider(settings, { label = "Battle speed", key = "battleSpeed", min = 1, max = 20, step = 1, desc = "How fast battle animations play", fmt = function(v) return string.format("%dx", v) end })
keep(settings, "antiAfk", "Anti-AFK", "Stops the idle kick")
W.button(settings, "Reload module", "Remounts this module from disk", function()
	local hub = G.__R3ST_HUB
	if type(hub) ~= "table" or type(hub.reload) ~= "function" then setStatus("Hub reload unavailable") return end
	task.defer(function() hub.reload("eleons") end)
end, true)
W.note(settings, "Everything you switched on comes back after a reload or a new session on this account. K unloads the module.")

for _, page in ipairs({ play, taskPage, hunt, settings }) do page.CanvasSize = UDim2.fromOffset(0, Kit.height(page)) end
Shell.ready()
-- HUB_UI_END
H.hideBind(function() panel.Visible = not panel.Visible end)

Log.info("UI ready hosted=" .. tostring(H.hosted))
if resumed then
	for _, key in ipairs(resumed) do if type(S[key]) == "boolean" and string.sub(key, 1, 4) == "auto" then S[key] = true end end
	Log.info((remembered and "automation as you left it: " or "autoplay resumed after a server change: ") .. table.concat(resumed, ","))
	if not remembered then keepAuto() end
	-- Older builds had a switch for every part. Nothing may stay on that no switch shows: it is autoplay, fights only, or off.
	if not S.autoHunt and not Trip.full() then
		if S.autoStory or S.autoGrind then S.fullAutoplay(true) else S.fightOnly(S.autoBattle) end
	end
end
