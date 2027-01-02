-- R3ST Hub v2027-01-01.5 (2027-01-01)
-- 2027-01-01.5: Reload names the version you got and says so when it is not the newest one.
-- 2027-01-01.4: Reload and Update really download the new version in every executor; before, some got the saved copy again.
-- 2027-01-01.3: The update question also comes after a server change, and stays until you answer it.
-- 2027-01-01.2: register ABA fight assists, a learning Auto Bot and autoplay.
-- 2027-01-01.1: Servers page: your last 5 public servers, each with Rejoin and Copy link.
-- 2026-12-31.2: Admin gains Voice session keepalive (bundled, no extra script).
-- 2026-12-31.1: register Ninja Civilization markers, target details, alerts and gathering in reach.
-- 2026-12-30.2: An update that cannot be downloaded keeps the running Hub and offers another try.
-- 2026-12-30.1: A new version asks in the bottom right corner of the screen, also while the window is hidden: Reload or Later.
-- 2026-12-29.9: Internal registry change.
-- 2026-12-29.8: Shaders page: ray traced light, reflections, rain, snow, fog, time of day and looks in every game.
-- 2026-12-29.7: register Eat Blobs autoplay, auto split, dodge, size colors and split ranges.
-- 2026-12-29.6: Faster start: game covers are built when Home is opened, the theme is painted once, modules start one a frame.
-- 2026-12-29.5: register Jailbreak robberies, markers, vehicle tuning, movement and silent aim.
-- 2026-12-29.4: Voxel Wars description names auto shoot.
-- 2026-12-29.3: Voxel Wars gains chams, silent aim, recoil reduction and 1:1 scope sensitivity; no type warnings in editors.
-- 2026-12-29.2: register Voxel Wars enemy, vehicle and mine markers and soft aim.
-- 2026-12-29.1: Works in Wave: local Reload, and Admin waits for the game module instead of failing.
-- 2026-12-27.3: Bad Business description names silent aim.
-- 2026-12-27.2: register Bad Business enemy chams and soft aim.
-- 2026-12-27.1: register PARKOUR Reborn speed, endless moves, perfect timing, grapple and optimal settings.
-- 2026-12-26.1: register Retail Tycoon 2 auto play and auto build.
-- 2026-12-24.4: New look: graphite and moonlight, a game cover grid, one quiet sidebar, roomier game pages.
-- 2026-12-24.3: The Hub starts after you press Allow on a full-screen question.
-- 2026-12-24.2: Logs of what the Hub does can be sent to the developer; asks once.
-- 2026-12-24.1: Admin runs on its own Hub page for everyone; Anims works again; both survive a reload.
-- 2026-12-23.4: Moonstone interface: Blender icons, moon switches, playing-now hero.
-- 2026-12-23.3: Reload fetches the newest Hub; find a setting; setups and codes; own keys; roomier Home; plain descriptions.
-- 2026-12-23.1: Hub-wide error log (r3st_errors.lua): ask once, setting, Report a problem.
-- 2026-12-22.1: register Eleons autoplay, autoskip and rare ESP module.
-- 2026-12-13.2: tag the Hub screen and remove orphaned RBXH_ windows after takeover.
-- 2026-12-13.1: teardown is best-effort (never leaves the old Hub lingering); new Hub ends prior modules.
-- .2: register PRIMAL: EVOLVED CLOVER (ESP + native auto eat/drink).
-- .1: register Link Start combat, quest awareness and life-skill assistants.
-- .3: register RoSiege [BETA] hub module.
-- .2: update Super Power Training Simulator description.
-- 2026-12-06.1: register Super Power Training Simulator hub module.
-- 2026-11-23.1: register Survive 99 Nights hub module.
-- 2026-11-15.1: Register STAND OUT awareness, native prompts, Auto Garden and local movement.
-- 2026-11-09.1: register Tower Defense Simulator adaptive native Commander CTA chaining.
-- 2026-11-08.1: register Attack on Titan Revolution awareness and client gear adapters.
-- 2026-11-05.1: register SERESGENUS chest/resource awareness and native autosprint.
-- 2026-11-02.3: ship Bey rewards routing with readable shared controls and recoverable navigation.
-- 2026-11-02.2: route Aero basketball by universe, retaining the separate legacy adapter.
-- 2026-11-02.1: register Playground Basketball tutorial/Park Hub controls.
-- Client UI shell. Re-inject safe; RightShift show/hide; K unload.
-- Development history: docs/HUB_CHANGELOG.md.
-- HOST-MOUNT CONTRACT (hub skill S6, migration step)
--!nocheck
local BUILD_VERSION = "2027-01-01.5"
-- First, so a failure anywhere below is recorded. Missing or broken never blocks the Hub.
for _, path in ipairs({ "../scripts/r3st_errors.lua", "r3st_errors.lua", "scripts/r3st_errors.lua" }) do
	local found, source = pcall(readfile, path)
	if found and type(source) == "string" then
		pcall(function() assert(loadstring(source, "=r3st_errors.lua"))() end)
		break
	end
end
local function hubError(message)
	local errors = getgenv().__R3ST_ERRORS
	if errors then pcall(errors.log, "hub", "ERR", message) end
end
local Runtime
for _, path in ipairs({ "../scripts/r3st_runtime.lua", "r3st_runtime.lua", "scripts/r3st_runtime.lua" }) do
	local found, source = pcall(readfile, path)
	if found and type(source) == "string" then
		local ok, value = pcall(function() return assert(loadstring(source, "=r3st_runtime.lua"))() end)
		if ok then Runtime = value else hubError("runtime failed: " .. tostring(value)) end
		break -- never fall back from broken preferred bytes
	end
end
if type(Runtime) ~= "table" or type(Runtime.boot) ~= "function" then
	pcall(writefile, "logs/r3st_reload.log", "FAILED runtime dependency; resident Hub preserved\n")
	hubError("FAILED runtime dependency; resident Hub preserved")
	return
end
local booted, bootError = Runtime.boot(getgenv(), "__R3ST_HUB", function(scope)
local SHELL_CONTRACT = "1"
local GKEY = "__R3ST_HUB"
local HOST_KEY = "__R3ST_HOST"
local CONFIG_FILE = "rbx_hub_template_config.json"
local UIS = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local CoreGui = game:GetService("CoreGui")
local Lighting = game:GetService("Lighting")
local G = getgenv()
local alive = true
local connections = {}
local screen
local destroy
local saveQueued, saveGeneration = false, 0
local shared = { fallbacks = {} }
local favoritesMigrated = false
local painters, stale = {}, {} -- page name -> builds its game list; a hidden page waits until it is shown
local toggleShown -- show/hide the whole hub, with motion (RightShift)
local launchToast
local Log
local C
local state
local pages = {}
local navButtons = {}
local navLabels = {}
local navIcons = {}
local navOrder = {}
local setPage
local content
local sidebar
local blur
local root
scope.own(function()
	alive = false
	for _, conn in ipairs(connections) do pcall(function() conn:Disconnect() end) end
	if screen then screen:Destroy() end
	if blur then blur:Destroy() end
end)
local mountedModules = {}
local lastMounted -- the most recent one, for reload()/status() with no target
local hostMounts = {}
local hostEntries = {}
local hostAlias = {} -- lowercase id / file / name -> id
local hostPages = {} -- id -> { page, host, reload, entry }
local sessionId = HttpService:GenerateGUID(false)
local profiler = Runtime.profiler({ build = BUILD_VERSION, placeId = game.PlaceId, gameId = game.GameId,
	session = sessionId, signal = game:GetService("RunService").RenderStepped,
	write = function(sample)
		if makefolder and isfolder and not isfolder("logs") then makefolder("logs") end
		writefile("logs/r3st_perf_" .. sample.label .. ".json", HttpService:JSONEncode(sample))
	end })
scope.own(function() profiler.stop("startup failed") end)
-- The reporter outlives a reload: whichever Hub owns it last may stop it.
shared.errors = G.__R3ST_ERRORS
if shared.errors then
	shared.priorOwner = shared.errors.owner
	shared.errors.owner = sessionId
	shared.errors.setContext(function()
		-- The game being played, not Admin or Anims, which mount after it.
		local shown = shared.activeId and mountedModules[shared.activeId] or lastMounted
		local handle = shown and G[shown.gkey]
		return { hub = BUILD_VERSION, module = shown and shown.id,
			moduleBuild = type(handle) == "table" and handle.build or nil }
	end)
	scope.own(function() shared.errors.owner = shared.priorOwner end)
end
pcall(function()
	local ok, factory = pcall(loadfile, "log.lua")
	if ok and type(factory) == "function" then
		local ok2, logger = pcall(factory, "rbx_hub")
		if ok2 and type(logger) == "table" then Log = logger end
	end
end)
local function hubLog(level, message)
	local line = ("[%s] %s %s"):format(os.date("%H:%M:%S"), BUILD_VERSION, tostring(message))
	-- The shared logger already forwards to the error log; without it, do that here.
	if not Log and shared.errors then
		pcall(shared.errors.log, "rbx_hub", ({ warn = "WARN", error = "ERR" })[level] or "INFO", message)
	end
	if Log then
		if level == "error" and Log.err then
			Log.err(message)
		elseif level ~= "info" and Log.warn then
			Log.warn(message)
		elseif Log.info then
			Log.info(message)
		end
		return
	end
	pcall(function()
		if makefolder and isfolder and not isfolder("logs") then makefolder("logs") end
		if appendfile and isfile and isfile("logs/rbx_hub.log") then
			appendfile("logs/rbx_hub.log", line .. "\n")
		elseif writefile then
			writefile("logs/rbx_hub.log", line .. "\n")
		end
	end)
end
local function loadModule(file)
	local chunk, err, path, source = Runtime.resolve(file, readfile, loadstring)
	if chunk then hubLog("info", "resolved " .. file .. " -> " .. path .. " (" .. #source .. " bytes)") end
	return chunk, err
end
local UIKit
do
	local chunk = loadModule("r3st_ui.lua")
	if chunk then
		local ok, kit = pcall(chunk)
		if ok and type(kit) == "table" then UIKit = kit end
	end
	if UIKit then
		hubLog("info", "ui kit " .. tostring(UIKit.VERSION))
		if tostring(UIKit.SHELL_CONTRACT) ~= SHELL_CONTRACT then
			error("UI shell contract mismatch; resident Hub preserved")
		end
	else
		error("r3st_ui.lua failed to initialize; resident Hub preserved")
	end
end
UIKit.profile = profiler
-- The Blender artwork is optional: without it every icon is drawn from Frames.
do
	local chunk = loadModule("r3st_art.lua")
	local ok, pack = pcall(function() return assert(chunk, "r3st_art.lua is missing")() end)
	local shownArt, why = false, pack
	if ok then shownArt, why = UIKit.useArt(pack) end
	hubLog(shownArt and "info" or "warn", shownArt and ("art " .. tostring(pack.VERSION))
		or ("art off, drawn icons used: " .. tostring(why)))
end
C = UIKit.COL
local FONT, SPACE, MOTION, tween = UIKit.FONT, UIKit.SPACE, UIKit.MOTION, UIKit.tween
-- Floating notification: one reused black card with a purple edge that fades up
-- at the bottom of the window. Runtime.notice owns its single replaceable timer.
local toastLabel, toastMark, toastEdge -- built with the window below
local function paintToast(shown, dur, text, isError)
	if text then
		local tone = isError and C.bad or C.accent
		toastLabel.Text, toastLabel.TextColor3 = text, isError and C.bad or C.text
		toastMark.BackgroundColor3, toastEdge.Color = tone, tone
		if shared.toastMoon then
			shared.toastMoon.ImageColor3 = isError and C.bad or C.white
			UIKit.play(shared.toastMoon, { from = 0, to = 8, fps = 20 })
		end
	end
	if shown and not launchToast.Visible then -- enter from slightly below
		paintToast(false, 0)
		launchToast.Visible = true
	end
	local a = shown and 0 or 1
	tween(launchToast, { Position = UDim2.new(0.5, 0, 1, shown and -SPACE.xl or -SPACE.md),
		BackgroundTransparency = shown and 0.04 or 1 }, dur)
	tween(toastLabel, { TextTransparency = a }, dur)
	if shared.toastMoon then
		tween(shared.toastMoon, { ImageTransparency = a }, dur)
	else
		tween(toastMark, { BackgroundTransparency = a }, dur)
	end
	tween(toastEdge, { Transparency = shown and 0.35 or 1 }, dur)
end
local toast = Runtime.notice({
	alive = function() return alive and launchToast ~= nil and launchToast.Parent ~= nil and toastLabel ~= nil end,
	still = function() return state.reduceMotion or UIKit.reduceMotion end,
	delay = task.delay, cancel = task.cancel, enter = MOTION.fast, exit = MOTION.exit,
	paint = paintToast, done = function() launchToast.Visible = false end,
})
local function setLaunchToast(text, isError)
	if isError then hubLog("warn", "the person was told: " .. tostring(text)) end
	return toast.show(text, isError)
end
state = {
	favorites = {}, recent = {}, page = "Home", windowX = 0,
	windowY = 0, windowW = 1180, windowH = 700, theme = "Midnight", blur = 5, autosave = true,
	autoAdmin = true, -- rejoin is automatic, so the ] bar comes back with the hub
	reduceMotion = false,
	teleportRecovery = false, -- opt-in: queue one Hub reload for match/server transfers
	navHidden = false, -- Ctrl+B or the header menu button slides the sidebar away
	hideKey = "RightShift", unloadKey = "K", -- KeyCode names; "" means no key
	updateLater = "", -- the release "Later" was pressed for; only a newer one asks again
	seenBuild = "", -- last build whose "What's new" was announced
}
function shared.keyCode(name)
	if type(name) ~= "string" or name == "" then return nil end
	local ok, code = pcall(function() return Enum.KeyCode[name] end)
	return ok and code or nil
end
local function connect(signal, fn)
	local c = signal:Connect(fn)
	connections[#connections + 1] = c
	return c
end
local function pruneConnections()
	-- Kit.bind retains this table; compact it without replacing its identity.
	local count = 0
	for _, connection in ipairs(connections) do
		local ok, live = pcall(function() return connection.Connected end)
		if not ok or live then
			count += 1
			connections[count] = connection
		end
	end
	for i = #connections, count + 1, -1 do connections[i] = nil end
end
local REGISTRY = {
	{ id = "tower-defense-simulator", moduleKey = "TowerDefenseSimulator", name = "Tower Defense Simulator", cat = "Strategy",
		placeId = 3260590327, placeIds = { 3260590327, 5591597781 }, gameId = 1176784616,
		file = "tower_defense_simulator_hub.lua", embed = true, gkey = "__TDS_HUB",
		desc = "Chains your Commanders' Call to Arms on your own level 2+ towers. Starts off each session.",
	},
	{ id = "attack-on-titan-revolution", moduleKey = "AttackOnTitanRevolution", name = "Attack on Titan Revolution", cat = "Combat",
		placeId = 14012874501, gameId = 4658598196,
		file = "attack_on_titan_revolution_hub.lua", embed = true, gkey = "__AOTR_HUB",
		desc = "See titans, players and napes through walls. Gas and nape reach are experimental.",
	},
	{ id = "blade-ball", moduleKey = "BladeBall", name = "Blade Ball", cat = "Combat",
		placeId = 16281300371, gameId = 4777817887,
		file = "blade_ball_hub.lua", embed = true, gkey = "__BLADE_BALL_HUB",
		desc = "Auto block, timed to the ball's speed and your ping.",
	},
	{ id = "the-survival-games", moduleKey = "TheSurvivalGames", name = "The Survival Games", cat = "Survival",
		placeId = 72106829458460, gameId = 10773741560,
		file = "the_survival_games_hub.lua", embed = true, gkey = "__SURVIVAL_GAMES_HUB",
		desc = "See players, friends and health. Parry help, soft aim and landing camera.",
	},
	{ id = "ninja-civilization", moduleKey = "NinjaCivilization", name = "Ninja Civilization", cat = "RPG",
		placeId = 136461034864876, gameId = 10779272649,
		file = "ninja_civilization_hub.lua", embed = true, gkey = "__NINJA_CIV_HUB",
		desc = "See ninjas, their cooldowns, bosses and resources. Warnings, and gathers what is next to you.",
	},
	{ id = "primal-evolved", moduleKey = "PrimalEvolved", name = "PRIMAL: EVOLVED CLOVER", cat = "Survival",
		placeId = 125045292314887, gameId = 10775092853,
		file = "primal_evolved_hub.lua", embed = true, gkey = "__PRIMALEVOLVED",
		desc = "See players, creatures, materials and loot. Eats and drinks for you.",
	},
	{ id = "seresgenus", moduleKey = "Seresgenus", name = "SERESGENUS: EPHEMERALITY [Open-BETA]", cat = "Survival",
		placeId = 78942134381053, gameId = 10768824785,
		file = "seresgenus_hub.lua", embed = true, gkey = "__SERESGENUS",
		desc = "Find chests, resources and drops. Auto sprint.",
	},
	{ id = "bey-rivals", moduleKey = "BeyRivals", name = "Bey Rivals", cat = "Combat",
		placeId = 79726149410614, gameId = 10770254650,
		file = "bey_rivals_hub.lua", embed = true, gkey = "__BEY_RIVALS_HUB",
		desc = "Claims rewards you have earned. Combat automation is not available yet.",
	},
	{ id = "basketball-aero", moduleKey = "BasketballAero", name = "Basketball (Aero)", cat = "Sports",
		placeId = 119587547774646, gameId = 7529591378,
		file = "playground_basketball.lua", embed = true, gkey = "__PLAYGROUND_BASKETBALL",
		desc = "Stamina and dribble delay controls. No auto shooting or stealing.",
	},
	{ id = "playground-basketball", moduleKey = "PlaygroundBasketball", name = "Playground Basketball", cat = "Sports",
		placeId = 119734765127607, placeIds = { 119734765127607, 18474347948 }, gameId = 6260656796,
		file = "playground_basketball.lua", embed = true, gkey = "__PLAYGROUND_BASKETBALL",
		desc = "Shot and dunk timing, stamina, dribble delay and reach. Experimental.",
	},
	{ id = "drive-highway", moduleKey = "DriveHighway", name = "DRIVE:Highway", cat = "Vehicle",
		placeId = 120511086614436, gameId = 10768476566, file = "drive_highway_hub.lua", embed = true,
		gkey = "__DRIVE_HIGHWAY_HUB",
		desc = "Tuning saved per car, auto braking, contact guard, paint preview and player names.",
	},
	{ id = "rochess", moduleKey = "RoChess", name = "RoChess", cat = "Sports",
		placeId = 139717576471404, placeIds = { 139717576471404, 130878180532794 }, gameId = 10768845402, file = "rochess_hub.lua",
		embed = true, gkey = "__ROCHESS_HUB", desc = "Chess engine hints or auto play, with strength and move timing you choose." },
	{ id = "bike-universe", moduleKey = "BikeUniverse", name = "Bike Universe", cat = "Vehicle",
		placeId = 98628861455414, gameId = 10768284407, file = "bike_universe_hub.lua", embed = true,
		gkey = "__BIKE_UNIVERSE_HUB",
		desc = "Speed, handling, suspension, wheelies and stunts, saved per bike. Crash guard and camera.",
	},
	{ id = "backseat-rally", moduleKey = "BackseatRally", name = "Backseat Rally", cat = "Vehicle",
		placeId = 94278659624110, gameId = 10769543742, file = "backseat_rally_hub.lua", embed = true,
		gkey = "__BACKSEAT_RALLY_HUB",
		desc = "Traction, handling and speed saved per car. Mute the pace-note narrator.",
	},
	{ id = "wideopen", moduleKey = "WideOpen", name = "WideOpen", cat = "Vehicle",
		placeId = 109959833715820, gameId = 10766812776, file = "wideopen_hub.lua", embed = true,
		gkey = "__WIDEOPEN_HUB",
		desc = "Bike tuning, wheelie limiter, traffic contact guard and player names.",
	},
	{ id = "ghost-driver", moduleKey = "GhostDriver", name = "Ghost Driver", cat = "Vehicle",
		placeId = 137228775845999, gameId = 10173311467, file = "gd2.lua", embed = true,
		gkey = "__GD2",
		desc = "Car tuning, handling, stance, exhaust, sound mixer and ESP.",
	},
	{ id = "blue-lock-rivals", moduleKey = "BlueLockRivals", name = "Blue Lock Rivals",
	cat = "Sports",
		placeId = 18668065416, gameId = 6325068386, file = "blr_hub.lua", embed = true,
		gkey = "__BLR_HUB",
		desc = "Cooldowns, shot power, ability tuning and stamina.",
	},
	{ id = "volleyball-legends", moduleKey = "VolleyballLegends", name = "Volleyball Legends",
		cat = "Sports", placeId = 73956553001240, gameId = 6931042565, file = "vbl_hub.lua",
		embed = true,
		gkey = "__VBL_HUB",
		desc = "Directional hits, hitbox size, air control and look direction ESP.",
	},
	{ id = "azure-latch", moduleKey = "AzureLatch", name = "Azure Latch", cat = "Sports",
		placeId = 94647229517154, gameId = 6945584306, file = "azure_latch_hub.lua", embed = true,
		gkey = "__AZURE_LATCH_HUB", desc = "See players and the ball. Cooldown and kick power options.",
	},
	{ id = "critical-strike", moduleKey = "CriticalStrike", name = "Critical Strike",
	cat = "Fighting",
		placeId = 8246089782, gameId = 3163813433, file = "cs_admin.lua", embed = true,
		gkey = "__CS_ADMIN",
		desc = "Projectile guidance per class, ally assist and command bar.",
	},
	{ id = "aba", moduleKey = "Aba", name = "ABA", cat = "Fighting",
		placeId = 1458767429, gameId = 578392296, file = "aba_hub.lua", embed = true,
		gkey = "__ABA_HUB",
		desc = "Fight assists, a learning Auto Bot and autoplay that joins matches for you.",
	},
	{ id = "gakuran", moduleKey = "Gakuran", name = "Gakuran", cat = "Fighting",
		placeId = 128736949265057, gameId = 9199655655, file = "gakuran_autoparry.lua",
		embed = true, gkey = "__GAKURAN_AUTOPARRY", desc = "Perfect block, timed from the enemy's windup.",
	},
	{ id = "build-a-base-rng", moduleKey = "BuildABaseRNG", name = "Build a Base RNG", cat = "RNG",
		placeId = 99108783264633, gameId = 10253235584, file = "bab_hub.lua", embed = true,
		gkey = "__BUILD_A_BASE_RNG_HUB",
		desc = "Fights waves, buys skills and rolls at a steady pace.",
	},
	{ id = "fisch", moduleKey = "Fisch", name = "Fisch", cat = "Simulator",
	placeId = 131716211654599,
		gameId = 5750914919, file = "fisch_hub.lua", embed = true, gkey = "__FISCH_HUB",
		desc = "Casts, shakes and reels for you.",
	},
	{ id = "sell-ores", moduleKey = "SellOres", name = "Sell Ores", cat = "Simulator",
		placeId = 122572082932179, gameId = 10336278580, file = "sell_ores_hub.lua", embed = true,
		gkey = "__SELL_ORES_HUB",
		desc = "Rolls and buys profitable ores, runs crates and furnaces, buys upgrades and floors.",
	},
	{ id = "super-power-training-simulator", moduleKey = "SPTS", name = "Super Power Training Simulator",
		cat = "Simulator", placeId = 2202352383, gameId = 767752328, file = "spts_hub.lua", embed = true,
		gkey = "__SPTS_HUB",
		desc = "Trains stats in the background, free movement and zone teleports.",
	},
	{ id = "rosiege", moduleKey = "Rosiege", name = "RoSiege [BETA]", cat = "Shooter",
		placeId = 125149437999491, gameId = 10775229467, file = "rosiege_hub.lua", embed = true,
		gkey = "__ROSIEGE", desc = "See enemies with names, health and last-seen markers. Less recoil.",
	},
	{ id = "bad-business", moduleKey = "BadBusiness", name = "Bad Business [BETA]", cat = "Shooter",
		placeId = 3233893879, gameId = 1168263273, file = "bad_business_hub.lua", embed = true,
		gkey = "__BAD_BUSINESS_HUB", desc = "See enemies with names and health. Soft aim and silent aim.",
	},
	{ id = "voxel-wars", moduleKey = "VoxelWars", name = "Voxel Wars", cat = "Shooter",
		placeId = 78884249003161, gameId = 10773416193, file = "voxel_wars_hub.lua", embed = true,
		gkey = "__VOXEL_WARS_HUB", desc = "See enemies, vehicles and mines. Soft aim, silent aim and auto shoot.",
	},
	{ id = "jailbreak", moduleKey = "Jailbreak", name = "Jailbreak", cat = "Adventure",
		placeId = 606849621, gameId = 245662005, file = "jailbreak_hub.lua", embed = true,
		gkey = "__JAILBREAK_HUB",
		desc = "See players and open robberies. Faster vehicles, no fall damage, auto grab, silent aim.",
	},
	{ id = "eat-blobs", moduleKey = "EatBlobs", name = "Eat Blobs", cat = "Survival",
		placeId = 139165800763587, gameId = 10781620822, file = "eat_blobs_hub.lua", embed = true,
		gkey = "__EAT_BLOBS_HUB",
		desc = "Autoplay that eats, hunts and runs for you. Auto split, dodge, size colors, split range.",
	},
	{ id = "parkour-reborn", moduleKey = "ParkourReborn", name = "PARKOUR Reborn", cat = "Adventure",
		placeId = 11639495622, gameId = 4126908979, file = "parkour_reborn_hub.lua", embed = true,
		gkey = "__PARKOUR_REBORN_HUB",
		desc = "Max speed, endless wall runs, no cooldowns, perfect rolls and boosts, free grapple.",
	},
	{ id = "overhang", moduleKey = "Overhang", name = "Overhang", cat = "Adventure",
		placeId = 125633828844867, gameId = 9878210988, file = "overhang_hub.lua", embed = true,
		gkey = "__OVERHANG_HUB", desc = "Grab help and your own climbing rods.",
	},
	{ id = "bizarre-run", moduleKey = "BizarreRun", name = "A Bizarre Run", cat = "Racing",
		placeId = 108055619068945, gameId = 9867225552, file = "bizarre_run_hub.lua", embed = true,
		gkey = "__BIZARRE_RUN_HUB", desc = "Horse crash guard, stay mounted, stamina, speed, cooldowns and player ESP.",
	},
	{ id = "illegal-soccer", moduleKey = "IllegalSoccer", name = "Illegal Soccer", cat = "Sports",
		placeId = 126987974021910, gameId = 10155360168, file = "illegal_soccer_hub.lua",
		embed = true,
		gkey = "__ILLEGALSOCCER", desc = "Stamina, shot power and movement while charging.",
	},
	{ id = "runaways", moduleKey = "Runaways", name = "Runaways", cat = "Survival",
		placeId = 117311404196294, gameId = 7585140258, file = "runaways.lua", embed = true,
		gkey = "__RUNAWAYS_INTEL", desc = "Survival awareness: see what is around you.",
	},
	{ id = "mafia", moduleKey = "Mafia", name = "Mafia", cat = "Survival", placeId = 83705601973004,
		gameId = 7497471789, file = "mafia_hub.lua", embed = true, gkey = "__MAFIA_HUB",
		desc = "Shows who is behind each disguise, who is alive, and round and vote info.",
	},
	{ id = "violence-district", moduleKey = "ViolenceDistrict", name = "Violence District", cat = "Survival",
		placeId = 93978595733734, gameId = 6739698191, file = "violence_district_hub.lua",
		embed = true, gkey = "__VIOLENCE_DISTRICT_HUB",
		desc = "Track survivors and the hunter, hit generator checks and see what you can use.",
	},
	{ id = "ninety-nine-nights", moduleKey = "NinetyNineNights", name = "Survive 99 Nights",
		cat = "Survival", placeId = 126509999114328, gameId = 7326934954,
		file = "ninety_nine_nights_hub.lua", embed = true, gkey = "__NINETYNINENIGHTS",
		desc = "Kill and chop aura, auto fuel, brings items, eats and heals, chests, ESP and teleports.",
	},
	{ id = "evade", moduleKey = "Evade", name = "Evade", cat = "Survival", placeId = 9872472334,
		gameId = 3647333358, file = "evade_kit.lua", embed = true, gkey = "__EVADE_KIT",
		desc = "Bunny hop, first-person body, revive help and awareness.",
	},
	{ id = "vantage", moduleKey = "Vantage", name = "Vantage", cat = "Shooter",
		placeId = 9818227981, gameId = 3631977525, file = "vantage_hub.lua",
		embed = true, gkey = "__VANTAGE_HUB",
		desc = "ESP, soft aim while held, bunny hop and spike marker.",
	},
	{ id = "counterblox", moduleKey = "Counterblox", name = "Counter Blox", cat = "Shooter",
		placeId = 301549746, gameId = 115797356, file = "counterblox_esp.lua",
		embed = true, gkey = "__CB_ESP", desc = "Player and bomb ESP.",
	},
	{ id = "stand-out", moduleKey = "StandOut", name = "STAND OUT", cat = "RPG",
		placeId = 128828638194450, gameId = 8172250815, file = "stand_out_hub.lua",
		embed = true, gkey = "__STAND_OUT_HUB",
		desc = "ESP and objectives, dash and sprint options, gardening, fishing and auto block.",
	},
	{ id = "cold-war", moduleKey = "ColdWar", name = "Cold War", cat = "Shooter",
		placeId = 13687899540,
		gameId = 4750561026, file = "coldwar_esp.lua", embed = true, gkey = "__COLDWAR_ESP",
		desc = "Player and mounted gun ESP with health bars.",
	},
	{ id = "bloxstrike", moduleKey = "BloxStrike", name = "BloxStrike", cat = "Shooter",
		placeId = 114234929420007, gameId = 7633926880, file = "bloxstrike_esp.lua", embed = true,
		gkey = "__BX_ESP", desc = "Enemy ESP, soft aim and a skin and knife picker only you can see.",
	},
	{ id = "operation-one", moduleKey = "OperationOne", name = "Operation One", cat = "Shooter",
		placeId = 72920620366355, gameId = 8307114974, file = "operation_one_esp.lua", embed = true,
		gkey = "__OP1_ESP", desc = "Player ESP, gun duck and optional soft aim.",
	},
	{ id = "flee-facility", moduleKey = "FleeFacility", name = "Flee the Facility",
	cat = "Survival",
		placeId = 893973440, gameId = 372226183, file = "flee_facility_esp.lua",
		embed = true, gkey = "__FTF_ESP", desc = "Player and computer ESP.",
	},
	-- Lobby and level are separate places (games/dungeon-quest-reborn README:3,
	-- GameId 9931749389); the module is valid in both.
	{ id = "dungeon-quest-reborn", moduleKey = "DungeonQuestReborn", name = "Dungeon Quest Reborn",
		cat = "RPG", placeId = 77649408247578,
		placeIds = { 77649408247578, 85776757589518 }, gameId = 9931749389,
		file = "dqr_hub.lua", embed = true, gkey = "__DQR_HUB",
		desc = "Shows attacks early, dodges and uses abilities for you, mob ESP and dash.",
	},
	-- PlaceId from the dump named in games/other/RIVALS_SOFTAIM_SAFETY_2026-08-13.md:11.
	{ id = "rivals", moduleKey = "Rivals", name = "Rivals", cat = "Shooter",
	placeId = 117398147513099,
		gameId = 6035872082, file = "rivals_esp.lua", embed = true, gkey = "__RIVALS_ESP",
		desc = "Player ESP, soft aim and backstab help.",
	},
	{ id = "arsenal", moduleKey = "Arsenal", name = "Arsenal", cat = "Shooter", placeId = 286090429,
		gameId = 111958650, file = "arsenal_esp.lua", embed = true, gkey = "__ARSENAL_ESP",
		desc = "Player ESP with health bars.",
	},
	{ id = "project-slayers-2", moduleKey = "ProjectSlayers2", name = "Project Slayers 2",
	cat = "RPG",
		placeId = 136406881576517, gameId = 5595353122, file = "ps2_hub.lua", embed = true,
		gkey = "__PS2_HUB",
		desc = "Black Market prediction, quest item ESP, spawn alerts, teleports, dash and auto block.",
	},
	{ id = "bizarre-day-classic", moduleKey = "BizarreDayClassic", name = "A Bizarre Day : Classic",
		cat = "RPG",
		placeId = 120318126233314, gameId = 969567031, file = "abd_item_esp.lua", embed = true,
		gkey = "__ABD_ITEM_ESP",
		desc = "Find dropped items such as arrows, fruits and masks. Filters, music and collecting.",
	},
	{ id = "link-start", moduleKey = "LinkStart", name = "Link Start", cat = "RPG",
		placeId = 126607615038559, gameId = 10773025436,
		file = "link_start_hub.lua", embed = true, gkey = "__LINK_START_HUB",
		desc = "Mob parry, quest ESP, auto sprint, gathering and fishing help, teleport gates.",
	},
	{ id = "eleons", moduleKey = "Eleons", name = "Eleons", cat = "RPG",
		placeId = 135338626509366, gameId = 10066492989,
		file = "eleons_hub.lua", embed = true, gkey = "__ELEONS_HUB",
		desc = "Plays the whole game: story, battles, healing, catching and rare hunting. Rare alerts and ESP.",
	},
	{ id = "retail-tycoon-2", moduleKey = "RetailTycoon2", name = "Retail Tycoon 2", cat = "Tycoon",
		placeId = 5865858426, gameId = 2092410051,
		file = "rt2_hub.lua", embed = true, gkey = "__RT2_HUB",
		desc = "Runs and grows your store by itself: best paying goods, stock, workers, ads, shelves and floor.",
	},
	{ id = "clover-rpg", moduleKey = "CloverRPG", name = "Clover RPG", cat = "RPG",
		placeId = 8248288152, placeIds = {8248288152, 8248164019}, gameId = 3164482049,
		file = "clover_hub.lua", embed = true, gkey = "__CLOVER_HUB",
		desc = "Mob, player and gathering ESP, full brightness, gathering help, chests and broom controls.",
	},
	{ id = "twisted", moduleKey = "Twisted", name = "Twisted", cat = "Survival",
	placeId = 14170731342,
		gameId = 2251388500, file = "twisted_hub.lua", embed = true, gkey = "__TWISTED_HUB",
		desc = "Tornado and storm ESP with ratings, chase vehicle info, weather data and night vision.",
	},
}
local GENERAL = {
	{ id = "anims", name = "Anims", file = "anims.lua", embed = true, gkey = "__ANIMS_GUI",
		desc = "Animation packs: 21 custom, 35 Roblox, 57 UGC. Mix them per slot.",
	},
	{ id = "admin", name = "Admin", file = "admin.lua", embed = true, gkey = "Admin",
		desc = "Speed, teleport, players, camera, light and voice session keepalive for every game, plus the ] command bar.",
	},
	{ id = "shaders", name = "Shaders", file = "shaders.lua", embed = true, gkey = "__SHADERS",
		desc = "Ray traced light, reflections, weather, time of day and colour looks.",
	},
}
local registryCount = #REGISTRY
local activeEntry
local function entryMatches(entry)
	if type(entry) ~= "table" then return false end
	if entry.gameId and entry.gameId == game.GameId then return true end
	if entry.placeId == game.PlaceId then return true end
	if type(entry.placeIds) == "table" then
		for _, id in ipairs(entry.placeIds) do
			if id == game.PlaceId then return true end
		end
	end
	return false
end
local function canLaunch(entry) return entryMatches(entry) end
for _, entry in ipairs(REGISTRY) do
	if entryMatches(entry) then
		activeEntry = entry
		shared.activeId = entry.id
		break
	end
end
if shared.errors then
	local files = {}
	for _, list in ipairs({ REGISTRY, GENERAL }) do
		for _, entry in ipairs(list) do files[#files + 1] = entry.file end
	end
	shared.errors.own(files)
end
local function loadConfig()
	local ok, raw = pcall(readfile, CONFIG_FILE)
	if not ok then return end
	local decodedOk, saved = pcall(HttpService.JSONDecode, HttpService, raw)
	if not decodedOk or type(saved) ~= "table" then return end
	if type(saved.recent) == "table" then
		for _, id in ipairs(saved.recent) do
			if type(id) == "string" then state.recent[#state.recent + 1] = id end
		end
	end
	if type(saved.page) == "string" then state.page = saved.page end
	if type(saved.windowX) == "number" then state.windowX = saved.windowX end
	if type(saved.windowY) == "number" then state.windowY = saved.windowY end
	if saved.theme == "Midnight" or saved.theme == "Slate" or saved.theme == "Carbon" then
		state.theme = saved.theme
	end
	if type(saved.windowW) == "number" then state.windowW = math.clamp(saved.windowW, 900, 4000) end
	if type(saved.windowH) == "number" then state.windowH = math.clamp(saved.windowH, 540, 4000) end
	if type(saved.blur) == "number" then state.blur = math.clamp(saved.blur, 0, 12) end
	if type(saved.autosave) == "boolean" then state.autosave = saved.autosave end
	if type(saved.autoAdmin) == "boolean" then state.autoAdmin = saved.autoAdmin end
	if type(saved.reduceMotion) == "boolean" then state.reduceMotion = saved.reduceMotion end
	if type(saved.teleportRecovery) == "boolean" then state.teleportRecovery = saved.teleportRecovery end
	if type(saved.navHidden) == "boolean" then state.navHidden = saved.navHidden end
	if shared.keyCode(saved.hideKey) then state.hideKey = saved.hideKey end -- always one way back in
	if saved.unloadKey == "" or shared.keyCode(saved.unloadKey) then state.unloadKey = saved.unloadKey end
	if type(saved.seenBuild) == "string" then state.seenBuild = saved.seenBuild end
	if type(saved.updateLater) == "string" then state.updateLater = saved.updateLater end
	if type(saved.favorites) == "table" then
		local migrated, changed = {}, false
		local byName = {}
		for _, e in ipairs(REGISTRY) do
			byName[e.name] = e.id
		end
		for key, value in pairs(saved.favorites) do
			if value then
				local id = byName[key]
				if id then
					migrated[id] = true
					changed = true
				else
					migrated[key] = true
				end
			end
		end
		state.favorites = migrated
		favoritesMigrated = changed
	end
end
local function saveConfig(force)
	if not alive or (not force and not state.autosave) then return end
	local function write()
		local ok, raw = pcall(HttpService.JSONEncode, HttpService, state)
		local saved, reason = false, raw
		if ok then saved, reason = pcall(writefile, CONFIG_FILE, raw) end
		if saved then shared.saveError = nil else shared.saveError = tostring(reason) end
		if root then root:SetAttribute("R3ST_SaveError", shared.saveError) end
		if not saved and launchToast then setLaunchToast("Hub settings were not saved. Try Save configuration again.", true) end
		return saved, reason
	end
	if force then
		saveGeneration += 1
		local ok, reason = write()
		saveQueued = not ok
		return ok, reason
	end
	if saveQueued and not shared.saveError then return end
	saveQueued = true
	shared.saveError = nil
	local generation = saveGeneration
	task.delay(0.4, function()
		if not alive or generation ~= saveGeneration then return end
		local ok = write()
		saveQueued = not ok
	end)
end
loadConfig()
-- RGB ladders in the order of themeKeys. Midnight is the kit's own graphite; Slate leans blue;
-- Carbon is neutral. Painted here, before anything is built, so no window needs recolouring.
shared.themeKeys = { "bg", "panel", "raised", "row", "line", "rowHover", "lineSoft", "lineStrong" }
function shared.paintPalette(name)
	local ladders = {
		Midnight = { { 12, 12, 16 }, { 20, 20, 26 }, { 29, 29, 37 }, { 42, 42, 53 }, { 48, 48, 60 },
			{ 55, 55, 69 }, { 38, 38, 48 }, { 94, 95, 114 } },
		Slate = { { 16, 19, 26 }, { 24, 28, 38 }, { 33, 38, 51 }, { 44, 50, 66 }, { 60, 68, 88 },
			{ 56, 64, 83 }, { 42, 48, 63 }, { 98, 108, 136 } },
		Carbon = { { 10, 10, 10 }, { 19, 19, 19 }, { 28, 28, 28 }, { 39, 39, 39 }, { 54, 54, 54 },
			{ 51, 51, 51 }, { 37, 37, 37 }, { 92, 92, 92 } },
	}
	if not ladders[name] then name = "Midnight" end
	for i, key in ipairs(shared.themeKeys) do C[key] = Color3.fromRGB(table.unpack(ladders[name][i])) end
	C.card, C.hover = C.raised, C.row
	return name
end
state.theme = shared.paintPalette(state.theme)
if favoritesMigrated then saveConfig(true) end
UIKit.reduceMotion = state.reduceMotion == true
-- Set only by the queued teleport loader while it runs this file.
local handoffBoot = G.__R3ST_HANDOFF_BOOT ~= nil
local handoff = Runtime.handoff({
	globals = G, queue = Runtime.queueApi(G), write = writefile, jobId = game.JobId,
	owner = {}, token = function() return HttpService:GenerateGUID(false) end,
})
local function armHandoff()
	local ok, err = handoff.arm()
	hubLog(ok and "info" or "warn", "teleport handoff " .. (ok and "armed" or ("not armed: " .. tostring(err))))
	return ok, err
end
local entryById = {}
for _, entry in ipairs(REGISTRY) do
	entryById[entry.id] = entry
end
local function noteRecent(entry)
	if state.recent[1] == entry.id then return end
	local out = { entry.id }
	for _, id in ipairs(state.recent) do
		if id ~= entry.id and #out < 8 then out[#out + 1] = id end
	end
	state.recent = out
	saveConfig(true)
end
local function mk(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props or {}) do
		o[k] = v
	end
	if parent then o.Parent = parent end
	return o
end
local function round(o, px) mk("UICorner", { CornerRadius = UDim.new(0, px or 8) }, o) end
local function stroke(o, transparency)
	return mk("UIStroke", { Color = C.line, Thickness = 1, Transparency = transparency or 0 }, o)
end
local function label(parent, text, size, pos, fontSize, color, bold)
	return mk("TextLabel", {
		BackgroundTransparency = 1, Size = size, Position = pos or UDim2.new(), Text = text,
		TextColor3 = color or C.text,
		Font = bold and FONT.bold or FONT.semi,
		TextSize = fontSize or 14, TextXAlignment = Enum.TextXAlignment.Left,
	}, parent)
end
-- opts.hover / opts.edge return the hovered fill and resting edge, so primary
-- and selected surfaces keep their colour instead of falling back to grey.
local function interactive(hit, surface, base, opts)
	opts = opts or {}
	local edge = surface:FindFirstChildOfClass("UIStroke")
	local inside, down, focused = false, false, false
	local function paint()
		local normal = type(base) == "function" and base() or C[base or "panel"]
		local lifted = opts.hover and opts.hover() or C.rowHover
		tween(
			surface,
			{ BackgroundColor3 = down and (opts.hover and normal or C.line)
				or ((inside or focused) and lifted or normal) },
			MOTION.fast
		)
		if surface:GetAttribute("R3ST_Nav") then
			tween(surface, { BackgroundTransparency = (inside or focused or down) and 0.3 or 1 }, MOTION.fast)
		end
		if edge then
			local rest = opts.edge and opts.edge() or C.line
			tween(edge, { Color = (down or focused) and C.accent
				or (inside and (rest == C.line and C.lineStrong or rest) or rest) }, MOTION.fast)
		end
	end
	-- Keep the existing small press feedback within the kit's motion contract.
	local function press(on)
		if surface.AbsoluteSize.X > 240 or surface.AbsoluteSize.Y > 80 then return end
		local s = surface:FindFirstChildOfClass("UIScale")
		if not s and not on then return end
		s = s or mk("UIScale", { Scale = 1 }, surface)
		if on then
			tween(s, { Scale = 0.98 }, 0.08)
		else
			tween(s, { Scale = 1 }, MOTION.base)
		end
	end
	connect(hit.MouseEnter, function()
		inside = true
		paint()
	end)
	connect(hit.MouseLeave, function()
		inside, down = false, false
		paint()
		press(false)
	end)
	-- Native keyboard/gamepad selection receives the same feedback as hover.
	connect(hit.SelectionGained, function() focused = true; paint() end)
	connect(hit.SelectionLost, function() focused = false; down = false; paint() end)
	connect(hit.MouseButton1Down, function()
		down = true
		paint()
		press(true)
	end)
	connect(hit.MouseButton1Up, function()
		down = false
		paint()
		press(false)
	end)
end
local function button(parent, text, size, pos)
	local b = mk("TextButton", {
		Size = size, Position = pos or UDim2.new(), BackgroundColor3 = C.panel, BorderSizePixel = 0,
		AutoButtonColor = false, Text = text, TextColor3 = C.text, Font = FONT.semi,
		TextSize = 14,
	}, parent)
	round(b, 8)
	stroke(b)
	interactive(b, b, "panel")
	return b
end
-- The one filled action per surface: moonlight with dark type.
local function primaryButton(parent, text, size, pos)
	local b = mk("TextButton", {
		Size = size, Position = pos or UDim2.new(), BackgroundColor3 = C.moon,
		BorderSizePixel = 0, AutoButtonColor = false, Text = text, TextColor3 = C.onMoon,
		Font = FONT.bold, TextSize = 14,
	}, parent)
	round(b, 8)
	local edge = stroke(b)
	edge.Color = C.moon
	interactive(b, b, function() return C.moon end, {
		hover = function() return C.white end,
		edge = function() return C.moon end,
	})
	return b
end
local function card(parent, size, pos, clickable, opts)
	local box = mk(clickable and "TextButton" or "Frame", {
		Size = size, Position = pos or UDim2.new(), BackgroundColor3 = C.raised,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, parent)
	if clickable then
		box.Text = ""
		box.AutoButtonColor = false
	end
	round(box, 12)
	local edge = stroke(box)
	if opts and opts.edge then edge.Color = opts.edge() end
	if clickable then interactive(box, box, "raised", opts) end
	return box
end
local function pageHeader(parent, title, subtitle, compact)
	local inset = compact and SPACE.lg or SPACE.xl
	local top = compact and SPACE.sm or SPACE.xl
	local height = compact and 22 or 34
	label(
		parent, title, UDim2.new(1, -2 * inset, 0, height), UDim2.fromOffset(inset, top),
		compact and 17 or 26,
		C.text,
		true
	).Font = compact and FONT.bold or FONT.heavy
	local desc = label(
		parent,
		subtitle or "",
		UDim2.new(1, -2 * inset, 0, 20),
		UDim2.fromOffset(inset, top + height + (compact and 0 or SPACE.xs)), compact and 13 or 14,
		C.dim
	)
	desc.TextTruncate = Enum.TextTruncate.AtEnd
	return desc
end
local function icon(parent, name, size, col, pos, anchor)
	return UIKit.icon(parent, name, { size = size, color = col or C.dim, pos = pos, anchor = anchor })
end
local iconColor, iconSet = UIKit.iconColor, UIKit.iconSet -- both ignore a missing icon
local function iconButton(parent, iconName, size, pos, col)
	local b = button(parent, "", size, pos)
	local px = math.max(12, math.min(size.X.Offset, size.Y.Offset) - 14)
	local ic = icon(b, iconName, px, col or C.dim, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	b:SetAttribute("R3ST_Icon", iconName)
	return b, ic
end
local W_DEFAULT, H_DEFAULT = 1180, 700
local MIN_W, MIN_H = 560, 400
local SIDEBAR_W, HEADER_H = 188, 64
local W = math.max(MIN_W, math.floor(tonumber(state.windowW) or W_DEFAULT))
local H = math.max(MIN_H, math.floor(tonumber(state.windowH) or H_DEFAULT))
local CONTENT_W, BODY_H = W - SIDEBAR_W - 36, H - HEADER_H - 12
local core = CoreGui
if type(cloneref) == "function" then
	local ok, copy = pcall(cloneref, core)
	if ok and copy then core = copy end
end
screen = mk("ScreenGui", {
	Name = "RBXH_" .. tostring(math.random(1000, 9999)), ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Global, DisplayOrder = 2147483647,
}, core)
pcall(sethiddenproperty, screen, "OnTopOfCoreBlur", true)
pcall(function() screen:SetAttribute("R3STHubScreen", BUILD_VERSION) end)
blur = mk("BlurEffect", { Name = screen.Name .. "_Blur", Size = state.blur }, Lighting)
local shade = mk(
	"Frame",
	{ Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0 },
	screen
)
root = mk("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.new(0.5, state.windowX, 0.5, state.windowY),
	Size = UDim2.fromOffset(W, H), BackgroundColor3 = C.bg, BorderSizePixel = 0,
	ClipsDescendants = true,
}, shade)
round(root, 14)
stroke(root)
-- The window clips its children, so its shadow lies beside it and follows it.
if UIKit.art and UIKit.art.ids.shadow then
	local shadow = mk("ImageLabel", {
		Name = "R3ST_Shadow", BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 0,
		AnchorPoint = Vector2.new(0.5, 0.5), Image = UIKit.art.ids.shadow, ImageTransparency = 0.35,
		ScaleType = Enum.ScaleType.Slice, SliceCenter = Rect.new(72, 72, 88, 88),
	}, shade)
	local function follow()
		shadow.Visible = root.Visible
		shadow.Position = root.Position + UDim2.fromOffset(0, 10)
		shadow.Size = root.Size + UDim2.fromOffset(96, 96)
	end
	for _, property in ipairs({ "Position", "Size", "Visible" }) do
		connect(root:GetPropertyChangedSignal(property), follow)
	end
	follow()
end
local function fit()
	local cam = workspace.CurrentCamera
	if not cam then return end
	local v = cam.ViewportSize
	local maxW, maxH = math.max(1, v.X - 24), math.max(1, v.Y - 24)
	local w = math.clamp(root.Size.X.Offset, math.min(MIN_W, maxW), maxW)
	local minH = root:GetAttribute("R3ST_Minimized") and HEADER_H or MIN_H
	local h = math.clamp(root.Size.Y.Offset, math.min(minH, maxH), maxH)
	root.Size = UDim2.fromOffset(w, h)
	local x = root.Position.X.Scale * v.X + root.Position.X.Offset
	local y = root.Position.Y.Scale * v.Y + root.Position.Y.Offset
	root.Position = UDim2.new(
		0.5,
		math.clamp(x, w / 2, v.X - w / 2) - v.X / 2,
		0.5,
		math.clamp(y, h / 2, v.Y - h / 2) - v.Y / 2
	)
end
fit()
if workspace.CurrentCamera then
	connect(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"), fit)
end
local header = mk("Frame", { Size = UDim2.new(1, 0, 0, 64), BackgroundTransparency = 1 }, root)
-- Mark: an accent tile with a white diamond, lit from the top-left.
shared.logo = UIKit.sprite(header, "moon", { name = "R3ST_Logo", size = 36, pos = UDim2.fromOffset(60, 14), frame = 15 })
local logo = mk("Frame", {
	Visible = shared.logo == nil,
	Size = UDim2.fromOffset(32, 32), Position = UDim2.fromOffset(60, 16),
	BackgroundColor3 = C.accent, BorderSizePixel = 0,
}, header)
round(logo, 9)
mk("UIGradient", {
	Rotation = 45,
	Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(150, 150, 190)),
}, logo)
local logoGem = mk("Frame", {
	Size = UDim2.fromOffset(11, 11), AnchorPoint = Vector2.new(0.5, 0.5), Rotation = 45,
	Position = UDim2.fromScale(0.5, 0.5), BackgroundColor3 = C.white, BorderSizePixel = 0,
}, logo)
round(logoGem, 2)
local brand = label(header, "R3ST <font transparency=\"0.45\">HUB</font>",
	UDim2.fromOffset(116, 34), UDim2.fromOffset(108, 9), 19, C.text, true)
brand.RichText = true
brand.Font = FONT.heavy
shared.versionLabel = label(header, "", UDim2.fromOffset(400, 18), UDim2.fromOffset(108, 35), 12, C.faint)
shared.versionLabel.Name = "R3ST_BuildLabel"
shared.versionLabel.Font = FONT.body
shared.versionLabel.TextTruncate = Enum.TextTruncate.AtEnd
shared.versionLabel.Text = "Hub v" .. BUILD_VERSION
-- Game identity belongs to the sidebar and module header, not a second pill.
-- Window controls sit on the ground itself and only show a surface under the pointer.
local function bareButton(name, pos)
	local b = mk("TextButton", { Size = UDim2.fromOffset(36, 34), Position = pos, BackgroundColor3 = C.bg,
		BorderSizePixel = 0, AutoButtonColor = false, Text = "" }, header)
	round(b, 8)
	b:SetAttribute("R3ST_Icon", name)
	interactive(b, b, "bg", { hover = function() return C.row end })
	return b, icon(b, name, 18, C.dim, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
end
local minimize = bareButton("minus", UDim2.new(1, -92, 0, 15))
local close, closeIcon =
	bareButton("close", UDim2.new(1, -48, 0, 15))
-- Close is the only destructive header action; it warms on hover.
connect(close.MouseEnter, function() iconColor(closeIcon, C.bad) end)
connect(close.MouseLeave, function() iconColor(closeIcon, C.dim) end)
sidebar = mk("ScrollingFrame", {
	Position = UDim2.fromOffset(12, HEADER_H), Size = UDim2.new(0, SIDEBAR_W, 1, -(HEADER_H + 12)),
	BackgroundColor3 = C.bg, BorderSizePixel = 0, CanvasSize = UDim2.fromOffset(0, 510),
	Active = true, ScrollBarThickness = 2, ScrollingDirection = Enum.ScrollingDirection.Y,
	ScrollBarImageColor3 = C.lineStrong,
}, root)
-- Animate a clipping viewport, never the width of the mounted UI itself.
-- Content uses pixel dimensions and stays right-aligned while the mask moves.
local contentViewport = mk("Frame", {
	Name = "R3ST_ContentViewport",
	Position = UDim2.fromOffset(SIDEBAR_W + 24, HEADER_H),
	Size = UDim2.new(1, -(SIDEBAR_W + 36), 1, -(HEADER_H + 12)),
	BackgroundTransparency = 1, BorderSizePixel = 0, ClipsDescendants = true,
}, root)
content = mk("Frame", {
	AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0),
	Size = UDim2.fromOffset(CONTENT_W, BODY_H), BackgroundColor3 = C.panel,
	BorderSizePixel = 0, ClipsDescendants = true,
}, contentViewport)
round(content, 12)
do
	local radius = UIKit.RADIUS
	local textSize = UIKit.TYPE.body
	launchToast = mk("Frame", {
		Name = "R3ST_Toast", AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -SPACE.md), Size = UDim2.fromOffset(0, 40),
		AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = C.bg,
		BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, ZIndex = 60,
	}, root)
	round(launchToast, radius.card)
	toastEdge = stroke(launchToast, 1)
	toastEdge.Color = C.accent
	mk("UIPadding", {
		PaddingLeft = UDim.new(0, SPACE.md), PaddingRight = UDim.new(0, SPACE.lg),
	}, launchToast)
	mk("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, SPACE.md),
		VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
	}, launchToast)
	toastMark = mk("Frame", {
		Name = "Mark", Size = UDim2.fromOffset(3, 18), BackgroundColor3 = C.accent,
		BackgroundTransparency = 1, BorderSizePixel = 0, LayoutOrder = 1, ZIndex = 61,
	}, launchToast)
	round(toastMark, radius.small)
	shared.toastMoon = UIKit.sprite(toastMark, "knob", { size = UDim2.fromScale(1, 1), zIndex = 61, transparency = 1 })
	if shared.toastMoon then toastMark.Size = UDim2.fromOffset(18, 18) end
	toastLabel = mk("TextLabel", {
		Name = "Text", Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1, Text = "", TextColor3 = C.text, TextTransparency = 1,
		Font = FONT.semi, TextSize = textSize, TextTruncate = Enum.TextTruncate.AtEnd,
		LayoutOrder = 2, ZIndex = 61,
	}, launchToast)
	-- Keep the card (text + mark + padding) inside the narrowest window.
	mk("UISizeConstraint", { MaxSize = Vector2.new(MIN_W - 80, math.huge) }, toastLabel)
	scope.own(toast.cancel)
end
-- A list is built when its page is first shown, and again only after something changed.
local function refreshPage(name)
	if state.page == name and pages[name].Visible then painters[name]() else stale[name] = true end
end
setPage = function(name)
	if not pages[name] then name = "Home" end
	local changed = state.page ~= name
	if stale[name] then stale[name] = nil; painters[name]() end
	-- Pages enter from the side of the nav they come from: down the list rises up.
	local from, to = navButtons[state.page], navButtons[name]
	local dir = (from and to and to.Position.Y.Offset < from.Position.Y.Offset) and -1 or 1
	if changed then hubLog("info", "page " .. name) end
	state.page = name
	for k, p in pairs(pages) do
		local on = (k == name)
		if on and changed then
			UIKit.pageIn(p, dir)
			-- One page motion keeps text sharp and avoids per-row layout callbacks.
		else
			p.Visible = on
		end
		if not on then p.Visible = false end
	end
	if changed then
		if shared.heroArt and name == "Home" then
			shared.heroArt.Position = UDim2.fromOffset(18, 0)
			tween(shared.heroArt, { Position = UDim2.new() }, MOTION.slow * 3)
		end
	end
	-- One highlight glides between nav items instead of each item blinking.
	local glide = sidebar and sidebar:FindFirstChild("R3ST_NavGlide")
	if glide and to then
		local fresh = not glide.Visible
		glide.Visible = true
		tween(glide, { Position = to.Position }, (changed and not fresh) and MOTION.spring or 0,
			"spring")
	end
	for k, b in pairs(navButtons) do
		local on = (k == name)
		tween(b, { BackgroundColor3 = on and C.card or C.bg,
			BackgroundTransparency = glide and 1 or 0 }, changed and MOTION.fast or 0)
		local lbl = navLabels[k]
		if lbl then
			tween(lbl, { TextColor3 = on and C.text or C.dim }, changed and MOTION.fast or 0)
			lbl.Font = on and FONT.bold or FONT.semi
		end
		iconColor(navIcons[k], on and C.text or C.dim)
		-- The sliding highlight is enough; icons stay at their final pixel size.
	end
	saveConfig()
end
local function applyThumbnail(imageObj, entry)
	imageObj.Image = "rbxthumb://type=GameIcon&id=" .. tostring(entry.gameId) .. "&w=256&h=256"
end
local function unmountModule(id)
	local record = mountedModules[id]
	if not record then return true end
	local handle = G[record.gkey]
	if type(handle) == "table" then
		local fn = handle.detach or handle.destroy or handle.unload
		if type(fn) == "function" then
			local ok, result, reason = pcall(fn)
			if not ok or result == false then return false, tostring(reason or result) end
		end
	end
	local persistent = type(handle) == "table" and type(handle.detach) == "function"
	hubLog("info", (persistent and "detached " or "unmounted ") .. record.name)
	mountedModules[id] = nil
	if lastMounted and lastMounted.id == id then lastMounted = nil end
	return true
end
local function unmountAll(force)
	-- Reject known save failures before stopping any other controller (unless forced).
	for _, record in pairs(mountedModules) do
		local handle = G[record.gkey]
		if type(handle) == "table" and type(handle.flush) == "function" then
			local ok, result, reason = pcall(handle.flush)
			if not ok or result == false then
				if not force then return false, tostring(reason or result) end
				hubLog("warn", "flush failed for " .. record.name .. ": " .. tostring(reason or result))
			end
		end
	end
	for id, record in pairs(mountedModules) do
		local ok, reason = unmountModule(id)
		if ok == false then
			if not force then return false, reason end
			hubLog("warn", "forced unmount of " .. record.name .. " after: " .. tostring(reason))
			mountedModules[id] = nil
		end
	end
	if force then lastMounted = nil end
	return true
end
local function runModule(entry, host, fresh)
	local ok, err, touched, recovered = Runtime.runModule({ globals = G, entry = entry, host = host,
		fallbacks = shared.fallbacks,
		fresh = fresh, load = loadModule, transport = host and {
			host = host, width = host.AbsoluteSize.X > 0 and host.AbsoluteSize.X or CONTENT_W - 24,
			height = host.AbsoluteSize.Y > 0 and host.AbsoluteSize.Y or BODY_H - 24,
			build = BUILD_VERSION, hub = "R3ST", autosave = state.autosave,
			contract = SHELL_CONTRACT, ui = UIKit, back = function() setPage("Home") end,
		} or nil })
	if not ok then
		if touched and not recovered and entry.id then mountedModules[entry.id] = nil end
		hubLog("error", entry.file .. " did not start: " .. tostring(err)); return false, err
	end
	if host and entry.gkey then
		lastMounted = { gkey = entry.gkey, name = entry.name, id = entry.id }
		mountedModules[entry.id] = lastMounted
	end
	hubLog("info", "module mounted " .. entry.file .. "; gameplay outcomes not verified")
	if entry.placeId then noteRecent(entry); refreshPage("Recent") end
	return true
end
local function openGame(entry)
	if not entryMatches(entry) then
		hubLog(
			"warn",
			"launch blocked wrong place want="
				.. tostring(entry.placeId)
				.. " have="
				.. tostring(game.PlaceId)
		)
		local link = "https://www.roblox.com/games/" .. tostring(entry.placeId)
		local copied = type(setclipboard) == "function" and pcall(setclipboard, link)
		setLaunchToast(copied and ("Link to " .. entry.name .. " copied. Join it, then load the Hub.")
			or ("Join " .. entry.name .. " first, then load the Hub."), not copied)
		return false
	end
	setPage(entry.name)
	return true
end
-- A game is a cover first: art, name, what it does. A grid of them is scannable at a glance.
local TILE_MIN, TILE_GAP, TILE_TEXT = 184, 14, 82
local function makeGameTile(parent, entry)
	local ready = canLaunch(entry)
	local tile = card(parent, UDim2.fromOffset(TILE_MIN, 200))
	tile.Name = "R3ST_Tile"
	if ready then tile:FindFirstChildOfClass("UIStroke").Color = C.moon end
	local cover = mk("ImageLabel", {
		Name = "R3ST_Cover", Size = UDim2.new(1, 0, 1, -TILE_TEXT), BackgroundColor3 = C.row,
		BorderSizePixel = 0, ScaleType = Enum.ScaleType.Crop,
	}, tile)
	round(cover, 12)
	applyThumbnail(cover, entry)
	-- The art melts into the card, so the name never sits under a hard seam.
	local melt = mk("Frame", { Size = UDim2.new(1, 0, 0, 44), Position = UDim2.new(0, 0, 1, -TILE_TEXT - 43),
		BackgroundColor3 = C.card, BorderSizePixel = 0 }, tile)
	mk("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0) }, melt)
	local title = label(tile, entry.name, UDim2.new(1, -28, 0, 20), UDim2.new(0, 14, 1, -TILE_TEXT + 2), 15, C.text, true)
	title.TextTruncate = Enum.TextTruncate.AtEnd
	local description = label(tile, entry.desc or "", UDim2.new(1, -28, 0, 34), UDim2.new(0, 14, 1, -TILE_TEXT + 28), 13, C.dim)
	description.TextWrapped, description.TextTruncate = true, Enum.TextTruncate.AtEnd
	description.TextYAlignment, description.Font = Enum.TextYAlignment.Top, FONT.body
	if ready then
		local tag = mk("TextLabel", { Name = "R3ST_Ready", Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(0, 22),
			AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = C.moon, BorderSizePixel = 0, Text = "Playing",
			TextColor3 = C.onMoon, Font = FONT.bold, TextSize = 12, ZIndex = 2 }, tile)
		round(tag, 11)
		mk("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9) }, tag)
	end
	local tileHit = mk("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0,
		Text = "", AutoButtonColor = false, ZIndex = 2 }, tile)
	local starred = state.favorites[entry.id] and true or false
	local fav, favIcon = iconButton(tile, starred and "starOn" or "star", UDim2.fromOffset(30, 30),
		UDim2.new(1, -40, 0, 10), starred and C.warn or C.text)
	fav.BackgroundTransparency = 0.25
	UIKit.raise(fav, 3)
	local play = iconButton(tile, ready and "play" or "copy", UDim2.fromOffset(30, 30),
		UDim2.new(1, -76, 0, 10), C.text)
	play.BackgroundTransparency = 0.25
	UIKit.raise(play, 3)
	play:SetAttribute("R3ST_Label", ready and "Open" or "Copy game link")
	connect(fav.Activated, function()
		state.favorites[entry.id] = (not state.favorites[entry.id]) or nil
		local on = state.favorites[entry.id] and true or false
		iconSet(favIcon, on and "starOn" or "star", on and C.warn or C.text)
		if favIcon then UIKit.raise(favIcon, 3) end
		saveConfig(true)
		refreshPage("Favorites")
		refreshPage("Home")
	end)
	local function launch() openGame(entry) end
	connect(play.Activated, launch)
	interactive(tileHit, tile, "raised", ready and { edge = function() return C.moon end } or nil)
	connect(tileHit.Activated, launch)
	return tile
end
-- Places tiles in as many equal columns as fit; returns the height they take.
local function layoutTiles(list, tiles)
	local width = list.AbsoluteSize.X - 8 -- the scrollbar's lane
	local columns = math.max(1, math.floor((width + TILE_GAP) / (TILE_MIN + TILE_GAP)))
	local w = math.floor((width - TILE_GAP * (columns - 1)) / columns)
	local h = math.floor(math.min(w, 260) * 0.64) + TILE_TEXT
	for i, tile in ipairs(tiles) do
		tile.Size = UDim2.fromOffset(w - 2, h)
		tile.Position = UDim2.fromOffset(1 + (i - 1) % columns * (w + TILE_GAP), 1 + (i - 1) // columns * (h + TILE_GAP))
	end
	local height = math.ceil(#tiles / columns) * (h + TILE_GAP)
	list.CanvasSize = UDim2.fromOffset(0, height)
	return height
end
local function scrollList(parent, pos, size)
	local list = mk("ScrollingFrame", {
		Position = pos, Size = size, BackgroundTransparency = 1, BorderSizePixel = 0, Active = true,
		ScrollingDirection = Enum.ScrollingDirection.Y, ScrollBarThickness = 3,
		ScrollBarImageColor3 = C.lineStrong, CanvasSize = UDim2.new(),
	}, parent)
	return list
end
local function emptyState(parent, title, body, iconName, action)
	local card = card(parent, UDim2.new(1, -SPACE.sm, 0, action and 138 or 96))
	card.Name = "R3ST_EmptyState"
	-- Icon tile on the left so an empty page reads as intentional, not broken.
	local tile = mk("Frame", {
		Size = UDim2.fromOffset(48, 48), Position = UDim2.fromOffset(20, 20),
		BackgroundColor3 = C.row, BorderSizePixel = 0,
	}, card)
	round(tile, 12)
	icon(tile, iconName or "info", 22, C.text, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	label(card, title, UDim2.new(1, -104, 0, 24), UDim2.fromOffset(88, 14), 16, C.text, true)
	local b = label(card, body, UDim2.new(1, -104, 0, 40), UDim2.fromOffset(88, 40), 13, C.dim)
	b.TextWrapped = true
	b.TextYAlignment = Enum.TextYAlignment.Top
	if action then
		local recover = button(card, action.label, UDim2.new(0, 180, 0, 38), UDim2.fromOffset(88, 86))
		recover.Name = "R3ST_EmptyAction"
		connect(recover.Activated, action.run)
	end
	return card
end
local function newPage(name)
	local ok, p = pcall(
		function()
			return mk(
				"CanvasGroup",
				{ Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false },
				content
			)
		end
	)
	if not ok or not p then
		p = mk(
			"Frame",
			{ Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false },
			content
		)
	end
	pages[name] = p
	return p
end
local home = newPage("Home")
pageHeader(home, "Home")
local search = mk("TextBox", {
	Size = UDim2.fromOffset(240, 40), Position = UDim2.new(1, -260, 0, 18), BackgroundColor3 = C.bg,
	Name = "R3ST_Search", BorderSizePixel = 0,
	PlaceholderText = "Search games, categories or features (Ctrl+F)",
	Text = "",
	TextColor3 = C.text, PlaceholderColor3 = C.dim, Font = FONT.semi, TextSize = 15,
	ClearTextOnFocus = false,
}, home)
search.TextXAlignment = Enum.TextXAlignment.Left
mk("UIPadding", {
	PaddingLeft = UDim.new(0, 38), PaddingRight = UDim.new(0, 40),
}, search)
-- UIPadding also offsets child layout: compensate so adornments stay in the gutters.
local searchIcon = icon(search, "search", 17, C.dim, UDim2.fromOffset(14 - 38, 12))
if searchIcon and #searchIcon:GetChildren() == 0 then
	-- Keep the glyph inside the kit icon frame when older kits lack search.
	local lens = mk("Frame", {
		Size = UDim2.fromOffset(10, 10), BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 0), BorderSizePixel = 0,
	}, searchIcon)
	round(lens, 10)
	local edge = stroke(lens)
	edge.Color = C.dim
	mk("Frame", {
		Size = UDim2.fromOffset(7, 2), Position = UDim2.fromOffset(9, 10),
		Rotation = 45, BackgroundColor3 = C.dim, BorderSizePixel = 0,
	}, searchIcon)
end
round(search, 10)
local searchEdge = stroke(search)
local searchFocused, searchHover = false, false
local function paintSearch()
	tween(searchEdge, { Color = searchFocused and C.accent
		or (searchHover and C.lineStrong or C.line) }, MOTION.fast)
	iconColor(searchIcon, searchFocused and C.accentText or C.dim)
end
connect(search.Focused, function() searchFocused = true; paintSearch() end)
connect(search.FocusLost, function() searchFocused = false; paintSearch() end)
connect(search.MouseEnter, function() searchHover = true; paintSearch() end)
connect(search.MouseLeave, function() searchHover = false; paintSearch() end)
-- Clear: appears only with a query, one click restores the full list.
local searchClear = mk("TextButton", {
	Name = "R3ST_SearchClear", Size = UDim2.fromOffset(40, 40),
	Position = UDim2.new(1, 0, 0, 0), BackgroundColor3 = C.bg, BorderSizePixel = 0,
	Text = "", AutoButtonColor = false, Visible = false, ZIndex = 3,
}, search)
searchClear:SetAttribute("R3ST_Label", "Clear search")
round(searchClear, 10)
interactive(searchClear, searchClear, "bg")
local clearIcon = icon(searchClear, "close", 14, C.dim, UDim2.fromScale(0.5, 0.5),
	Vector2.new(0.5, 0.5))
if clearIcon then UIKit.raise(clearIcon, 4) end
connect(searchClear.MouseEnter, function() iconColor(clearIcon, C.text) end)
connect(searchClear.MouseLeave, function() iconColor(clearIcon, C.dim) end)
connect(searchClear.Activated, function()
	search.Text = ""
	search:CaptureFocus()
end)
-- Category chips: one tap narrows the list; they combine with the search text.
local chipStrip = mk("ScrollingFrame", {
	Name = "R3ST_CategoryChips", Position = UDim2.fromOffset(24, 118),
	Size = UDim2.new(1, -48, 0, 34), BackgroundTransparency = 1, BorderSizePixel = 0,
	ScrollBarThickness = 0, ScrollingDirection = Enum.ScrollingDirection.X, Active = true,
	CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X,
}, home)
mk("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8),
	SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center,
}, chipStrip)
-- Hero: what the Hub can do in this server, over the moonrise.
local HERO_H = 148
local featured = mk("Frame", {
	Name = "R3ST_Hero", Size = UDim2.new(1, -48, 0, HERO_H), Position = UDim2.fromOffset(24, 164),
	BackgroundTransparency = 1, BorderSizePixel = 0,
}, home)
local hero = mk("CanvasGroup", { Size = UDim2.new(1, 0, 0, HERO_H), BackgroundColor3 = C.bg, BorderSizePixel = 0 }, featured)
round(hero, 12)
stroke(hero).Color = C.lineSoft
if UIKit.art then
	shared.heroArt = mk("ImageLabel", {
		Name = "R3ST_HeroArt", Size = UDim2.new(1, 18, 1, 0), BackgroundTransparency = 1, BorderSizePixel = 0,
		Image = UIKit.art.ids.banner, ScaleType = Enum.ScaleType.Crop,
	}, hero)
end
do
	local tile = mk("ImageLabel", {
		Size = UDim2.fromOffset(92, 92), Position = UDim2.fromOffset(28, 28), BackgroundColor3 = C.row,
		BackgroundTransparency = activeEntry and 0 or 1, BorderSizePixel = 0, ScaleType = Enum.ScaleType.Crop,
		ZIndex = 2,
	}, hero)
	if activeEntry then
		round(tile, 16)
		applyThumbnail(tile, activeEntry)
	else
		tile.ImageTransparency = 1
		icon(tile, "grid", 40, C.dim, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	end
	local function line(text, y, h, size, color, bold)
		local t = label(hero, text, UDim2.new(0.6, -144, 0, h), UDim2.fromOffset(144, y), size, color, bold)
		t.TextTruncate, t.ZIndex = Enum.TextTruncate.AtEnd, 2
		return t
	end
	line(activeEntry and "Playing now" or "Nothing for this server", 32, 18, 13, activeEntry and C.dawn or C.dim, true)
	line(activeEntry and activeEntry.name or "Pick a game", 51, 34, 28, C.text, true).Font = FONT.heavy
	line(activeEntry and (activeEntry.desc or "Works in this server.") or "Copy a link below, join it, then load the Hub.",
		91, 20, 14, C.dim)
	if activeEntry then
		local open = primaryButton(hero, "Open", UDim2.fromOffset(124, 38), UDim2.new(1, -148, 1, -62))
		open.TextSize = 15
		UIKit.raise(open, 3)
		connect(open.Activated, function() openGame(activeEntry) end)
	end
end
local resultCount = label(
	home,
	"All games · " .. tostring(registryCount),
	UDim2.fromOffset(320, 24), UDim2.fromOffset(24, 366), 15, C.text,
	true
)
local allList = scrollList(home, UDim2.fromOffset(24, 396), UDim2.new(1, -48, 1, -420))
local gameTiles = {} -- filled when Home is first shown: most sessions open on the game's own page
-- Playable here first, then starred games, then registry order.
local function homeOrder()
	local out = {}
	for rank = 1, 3 do
		for _, entry in ipairs(REGISTRY) do
			local own = canLaunch(entry) and 1 or (state.favorites[entry.id] and 2 or 3)
			if own == rank then out[#out + 1] = entry end
		end
	end
	return out
end
local homeFilter = { cat = "All", first = nil, chips = {} }
local noResults = emptyState(allList, "No matching games",
	"Try another name or reset the search and category.", "search", {
		label = "Reset filters", run = function() homeFilter.reset() end,
	})
noResults.Visible = false
local function refreshHomeList()
	local q = string.lower(search.Text):match("^%s*(.-)%s*$")
	searchClear.Visible = search.Text ~= ""
	local shown = {}
	homeFilter.first = nil
	for _, entry in ipairs(homeOrder()) do
		local tile = gameTiles[entry.id]
		if not tile then
			tile = makeGameTile(allList, entry)
			gameTiles[entry.id] = tile
		end
		local hit = (homeFilter.cat == "All" or entry.cat == homeFilter.cat) and (q == ""
			or string.find(string.lower(entry.name), q, 1, true) ~= nil
			or string.find(string.lower(entry.cat or ""), q, 1, true) ~= nil
			or string.find(string.lower(entry.desc or ""), q, 1, true) ~= nil)
		tile.Visible = hit
		if hit then
			homeFilter.first = homeFilter.first or entry
			shown[#shown + 1] = tile
		end
	end
	noResults.Visible = #shown == 0
	layoutTiles(allList, shown)
	if #shown == 0 then allList.CanvasSize = UDim2.fromOffset(0, 160) end
	local scope = homeFilter.cat == "All" and "All games" or homeFilter.cat
	resultCount.Text = (#shown == registryCount) and (scope .. " · " .. tostring(#shown))
		or (scope .. " · " .. tostring(#shown) .. " of " .. tostring(registryCount))
end
do
	local cats, counts = { "All" }, { All = registryCount }
	for _, entry in ipairs(REGISTRY) do
		local c = entry.cat or "Other"
		if not counts[c] then cats[#cats + 1] = c end
		counts[c] = (counts[c] or 0) + 1
	end
	local function paintChips()
		for name, chip in pairs(homeFilter.chips) do
			local on = name == homeFilter.cat
			tween(chip, { BackgroundColor3 = on and C.moon or C.card,
				TextColor3 = on and C.onMoon or C.dim }, MOTION.fast)
			chip:SetAttribute("R3ST_Selected", on)
			chip:FindFirstChildOfClass("UIStroke").Color = on and C.moon or C.lineSoft
		end
	end
	for i, name in ipairs(cats) do
		local chip = mk("TextButton", {
			Name = "R3ST_Chip_" .. name, LayoutOrder = i, Size = UDim2.fromOffset(0, 32),
			AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = C.card, BorderSizePixel = 0,
			AutoButtonColor = false, Font = FONT.bold, TextSize = 13, TextColor3 = C.dim,
			RichText = true,
			Text = name .. "  <font transparency=\"0.45\">" .. tostring(counts[name]) .. "</font>",
		}, chipStrip)
		round(chip, 16)
		stroke(chip)
		mk("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, chip)
		homeFilter.chips[name] = chip
		connect(chip.MouseEnter, function()
			if homeFilter.cat ~= name then tween(chip, { TextColor3 = C.text }, MOTION.fast) end
		end)
		connect(chip.MouseLeave, paintChips)
		connect(chip.Activated, function()
			homeFilter.cat = (homeFilter.cat == name and name ~= "All") and "All" or name
			paintChips()
			refreshHomeList()
			allList.CanvasPosition = Vector2.new()
		end)
	end
	homeFilter.reset = function()
		homeFilter.cat = "All"
		search.Text = ""
		paintChips()
		refreshHomeList()
		allList.CanvasPosition = Vector2.new()
		search:CaptureFocus()
	end
	paintChips()
end
painters.Home, stale.Home = refreshHomeList, true
connect(allList:GetPropertyChangedSignal("AbsoluteSize"), function() refreshPage("Home") end)
connect(search:GetPropertyChangedSignal("Text"), refreshHomeList)
-- Enter launches the top match, so search works as a quick launcher.
connect(search.FocusLost, function(enter)
	if enter and search.Text ~= "" and homeFilter.first then
		openGame(homeFilter.first)
	end
end)
-- Favorites and Recent: a page of tiles, or one next step while there are none.
local function tilePage(name, subtitle, footer, entries, emptyTitle, emptyBody, emptyIcon)
	local page = newPage(name)
	pageHeader(page, name, subtitle)
	local list = scrollList(page, UDim2.fromOffset(24, 96), UDim2.new(1, -48, 1, -120 - footer))
	local tiles = {}
	painters[name], stale[name] = function()
		for _, child in ipairs(list:GetChildren()) do child:Destroy() end
		pruneConnections()
		tiles = {}
		for _, entry in ipairs(entries()) do tiles[#tiles + 1] = makeGameTile(list, entry) end
		if #tiles > 0 then layoutTiles(list, tiles); return end
		emptyState(list, emptyTitle, emptyBody, emptyIcon,
			{ label = "Browse games", run = function() setPage("Home") end })
		list.CanvasSize = UDim2.fromOffset(0, 160)
	end, true
	connect(list:GetPropertyChangedSignal("AbsoluteSize"), function()
		if #tiles > 0 then layoutTiles(list, tiles) end
	end)
	return page
end
tilePage("Favorites", "Starred games, saved in the hub config.", 0, function()
	local out = {}
	for _, entry in ipairs(REGISTRY) do
		if state.favorites[entry.id] then out[#out + 1] = entry end
	end
	return out
end, "Nothing starred yet", "Star games on Home to keep them close.", "starOn")
do
	local page = tilePage("Recent", "Last 8 successfully loaded modules, newest first.", 40, function()
		local out = {}
		for _, id in ipairs(state.recent) do out[#out + 1] = entryById[id] end
		return out
	end, "No launches recorded", "Modules appear here after they load successfully.", "clock")
	local clear = button(page, "Clear history", UDim2.fromOffset(160, 34), UDim2.new(0, 24, 1, -52))
	connect(clear.Activated, function()
		state.recent = {}
		saveConfig(true)
		refreshPage("Recent")
	end)
end
-- Servers: the last public servers this PC was in, for going back to the same one.
-- The file stays on this PC, and server ids never go to a log: logs can be sent.
do
	local FILE, KEEP = "r3st_servers.json", 6 -- this server and five before it
	local page = newPage("Servers")
	pageHeader(page, "Servers", "Your last 5 public servers where the Hub was loaded, newest first.")
	local list = scrollList(page, UDim2.fromOffset(24, 96), UDim2.new(1, -48, 1, -120))
	local player, teleport = game:GetService("Players").LocalPlayer, game:GetService("TeleportService")
	local joining
	local function read()
		local out = {}
		local ok, saved = pcall(function() return HttpService:JSONDecode(readfile(FILE)) end)
		for _, item in ipairs(ok and type(saved) == "table" and saved or {}) do
			if #out < KEEP and type(item) == "table" and type(item.at) == "number"
				and type(item.place) == "string" and item.place:match("^%d+$")
				and type(item.job) == "string" and #item.job == 36 and item.job:match("^[%x%-]+$") then
				out[#out + 1] = { place = item.place, job = item.job, at = item.at,
					game = type(item.game) == "string" and item.game:match("^%d+$") or "0",
					name = type(item.name) == "string" and item.name:sub(1, 80) or "Roblox game" }
			end
		end
		return out
	end
	local function ago(at)
		local minutes = math.max(0, os.time() - at) // 60
		if minutes < 1 then return "just now" end
		if minutes < 60 then return minutes .. " min ago" end
		if minutes < 1440 then return minutes // 60 .. " h ago" end
		return minutes // 1440 .. " d ago"
	end
	local function rejoin(server)
		if joining then return end
		local mine = {}
		joining = mine
		setLaunchToast("Joining " .. server.name .. "...", false)
		local ok, why = pcall(function() teleport:TeleportToPlaceInstance(tonumber(server.place), server.job, player) end)
		if not ok then
			joining = nil
			hubLog("warn", "rejoin refused: " .. (tostring(why):gsub("%x+%-%x+%-%x+%-%x+%-%x+", "[server]")))
			setLaunchToast("The jump did not start. Use Copy link and open it in a browser.", true)
			return
		end
		task.delay(20, function() if joining == mine then joining = nil end end)
	end
	pcall(function()
		connect(teleport.TeleportInitFailed, function(who, result)
			if who ~= player or not joining then return end
			joining = nil
			local kind = typeof(result) == "EnumItem" and result.Name or tostring(result)
			local text = kind == "GameFull" and "That server is full. Try again in a moment."
				or (kind == "GameEnded" or kind == "GameNotFound") and "That server has closed."
				or kind == "Flooded" and "Too many tries. Wait a little, then try again."
				or "Roblox blocked the jump from this game. Use Copy link and open it in a browser."
			-- After the handoff's own general message, so this clearer one stays.
			task.defer(function() if alive then setLaunchToast(text, true) end end)
		end)
	end)
	painters.Servers, stale.Servers = function()
		for _, child in ipairs(list:GetChildren()) do child:Destroy() end
		pruneConnections()
		local servers = read()
		for i, server in ipairs(servers) do
			local here = server.job == game.JobId
			local row = card(list, UDim2.new(1, -SPACE.sm, 0, 76), UDim2.fromOffset(0, (i - 1) * 86))
			row.Name = "R3ST_Server"
			local art = mk("ImageLabel", { Size = UDim2.fromOffset(52, 52), Position = UDim2.fromOffset(12, 12),
				BackgroundColor3 = C.row, BorderSizePixel = 0, ScaleType = Enum.ScaleType.Crop }, row)
			round(art, 10)
			applyThumbnail(art, { gameId = server.game })
			label(row, server.name, UDim2.new(1, -310, 0, 22), UDim2.fromOffset(78, 15), 16, C.text, true).TextTruncate =
				Enum.TextTruncate.AtEnd
			label(row, (here and "You are here, joined " or "Joined ") .. ago(server.at), UDim2.new(1, -310, 0, 18),
				UDim2.fromOffset(78, 40), 13, here and C.dawn or C.dim)
			local copy = button(row, "Copy link", UDim2.fromOffset(100, 36), UDim2.new(1, -222, 0, 20))
			connect(copy.Activated, function()
				local link = "https://www.roblox.com/games/start?placeId=" .. server.place .. "&gameInstanceId=" .. server.job
				local copied = type(setclipboard) == "function" and pcall(setclipboard, link)
				setLaunchToast(copied and "Link copied. Open it in a browser to join that server."
					or "This executor cannot copy text.", not copied)
			end)
			local go = button(row, "Rejoin", UDim2.fromOffset(100, 36), UDim2.new(1, -112, 0, 20))
			connect(go.Activated, function() rejoin(server) end)
		end
		list.CanvasSize = UDim2.fromOffset(0, math.max(#servers * 86, 160))
		if #servers == 0 then
			emptyState(list, "No servers yet", "Public servers appear here once the Hub has loaded in them.", "refresh")
		end
	end, true
	-- Read again right before writing: another client or the old Hub may have added one.
	function shared.noteServer()
		local known, private = pcall(function() return game.PrivateServerId end)
		if #game.JobId ~= 36 or (known and private and private ~= "") then return end
		local name = activeEntry and activeEntry.name
		if not name then
			local ok, info = pcall(function()
				return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
			end)
			name = ok and type(info) == "table" and type(info.Name) == "string" and info.Name or "Roblox game"
		end
		if not alive then return end
		local out = { { place = ("%d"):format(game.PlaceId), game = ("%d"):format(game.GameId), job = game.JobId,
			name = name, at = os.time() } }
		for _, server in ipairs(read()) do
			if server.job == game.JobId then
				out[1].at = server.at -- a reload is not a new visit
			elseif #out < KEEP then
				out[#out + 1] = server
			end
		end
		local ok, why = pcall(function() writefile(FILE, HttpService:JSONEncode(out)) end)
		if not ok then hubLog("warn", "server list not saved: " .. tostring(why)) end
		refreshPage("Servers")
	end
end
-- Finder and setups for the mounted game module. Both read the kit's shell, so a
-- module gets them without any code of its own.
do
	local SETUP_FILE, CODE = "r3st_setups.json", "R3ST1"
	local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
	local function encode(text)
		local out = {}
		for i = 1, #text, 3 do
			local a, b, c = text:byte(i, i + 2)
			local n = a * 65536 + (b or 0) * 256 + (c or 0)
			for k = 3, 0, -1 do
				if k >= 2 or (k == 1 and b) or (k == 0 and c) then
					local at = math.floor(n / 64 ^ k) % 64 + 1
					out[#out + 1] = ALPHABET:sub(at, at)
				end
			end
		end
		return table.concat(out)
	end
	local function decode(text)
		local out, n, bits = {}, 0, 0
		for char in text:gmatch(".") do
			local at = ALPHABET:find(char, 1, true)
			if not at then return nil end
			n, bits = n * 64 + at - 1, bits + 6
			if bits >= 8 then
				bits -= 8
				out[#out + 1] = string.char(math.floor(n / 2 ^ bits) % 256)
				n %= 2 ^ bits
			end
		end
		return table.concat(out)
	end
	function shared.setupCode(id, values)
		return CODE .. "." .. id .. "." .. encode(HttpService:JSONEncode(values))
	end
	-- Someone else's text: bounded, decoded as data only, and only plain settings survive.
	function shared.readCode(text)
		text = tostring(text):match("^%s*(.-)%s*$")
		if #text > 32768 then return nil, "That code is too long." end
		local id, body = text:match("^" .. CODE .. "%.([%w%-]+)%.([%w%-_]+)$")
		if not id then return nil, "That is not a setup code." end
		local raw = decode(body)
		local ok, values = pcall(function() return HttpService:JSONDecode(raw) end)
		if not ok or type(values) ~= "table" then return nil, "That code is damaged. Copy it again." end
		local clean = {}
		for key, value in pairs(values) do
			if type(key) == "string" and #key <= 160 and (type(value) == "boolean" or type(value) == "number") then
				clean[key] = value
			end
		end
		return id, clean
	end
	local function loadSetups()
		local ok, data = pcall(function() return HttpService:JSONDecode(readfile(SETUP_FILE)) end)
		return ok and type(data) == "table" and data or {}
	end
	local function storeSetups(data)
		local ok = pcall(function() writefile(SETUP_FILE, HttpService:JSONEncode(data)) end)
		if not ok then setLaunchToast("The setup could not be saved.", true) end
		return ok
	end
	local function lift(node, z)
		node.ZIndex = z
		for _, child in ipairs(node:GetDescendants()) do
			if child:IsA("GuiObject") then child.ZIndex = z + 1 end
		end
	end
	local function field(parent, name, hint, size, pos)
		local box = mk("TextBox", {
			Name = name, Size = size, Position = pos, BackgroundColor3 = C.bg, BorderSizePixel = 0,
			PlaceholderText = hint, Text = "", TextColor3 = C.text, PlaceholderColor3 = C.dim,
			Font = FONT.semi, TextSize = 13, ClearTextOnFocus = false, ClipsDescendants = true,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, parent)
		mk("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, box)
		round(box, 8)
		stroke(box)
		return box
	end
	function shared.moduleTools(p, entry)
		local function shell()
			local record = hostPages[entry.id]
			for _, child in ipairs(record and record.host and record.host:GetChildren() or {}) do
				local found = UIKit.shells[child]
				if found then return found end
			end
			return nil
		end
		local find = field(p, "R3ST_Find", "Find a setting (Ctrl+F)", UDim2.fromOffset(240, 28),
			UDim2.new(1, -434, 0, 17))
		local results = card(p, UDim2.fromOffset(330, 40), UDim2.new(1, -524, 0, 50))
		results.Name, results.Visible = "R3ST_FindResults", false
		local setups = button(p, "Setups", UDim2.fromOffset(84, 28), UDim2.new(1, -186, 0, 17))
		setups.Name, setups.TextSize = "R3ST_Setups", 13
		local panel = card(p, UDim2.fromOffset(380, 330), UDim2.new(1, -482, 0, 50))
		panel.Name, panel.Visible = "R3ST_SetupPanel", false
		local matches = {}
		local function closeResults()
			results.Visible = false
			for _, child in ipairs(results:GetChildren()) do
				if child:IsA("GuiObject") then child:Destroy() end
			end
			pruneConnections()
		end
		local function choose(item)
			local owner = shell()
			find.Text = ""
			closeResults()
			if owner then owner.reveal(item) end
		end
		connect(find:GetPropertyChangedSignal("Text"), function()
			closeResults()
			local owner = shell()
			if find.Text:match("^%s*$") or not owner then matches = {}; return end
			panel.Visible = false
			matches = owner.find(find.Text)
			local count = math.min(#matches, 8)
			for i = 1, count do
				local item = matches[i]
				local row = button(results, "", UDim2.new(1, -8, 0, 32), UDim2.fromOffset(4, 4 + (i - 1) * 34))
				local name = label(row, item.label, UDim2.new(1, -120, 1, 0), UDim2.fromOffset(10, 0), 13, C.text)
				name.TextTruncate = Enum.TextTruncate.AtEnd
				local tab = label(row, item.tab, UDim2.fromOffset(100, 32), UDim2.new(1, -110, 0, 0), 12, C.dim)
				tab.TextXAlignment = Enum.TextXAlignment.Right
				tab.TextTruncate = Enum.TextTruncate.AtEnd
				connect(row.Activated, function() choose(item) end)
			end
			if count == 0 then
				label(results, "Nothing here matches that.", UDim2.new(1, -20, 0, 32), UDim2.fromOffset(12, 4), 13, C.dim)
			end
			results.Size = UDim2.fromOffset(330, math.max(1, count) * 34 + 6)
			results.Visible = true
			lift(results, 40)
		end)
		connect(find.FocusLost, function(enter)
			if enter and matches[1] and results.Visible then choose(matches[1]) end
		end)
		label(panel, "Setups for " .. entry.name, UDim2.new(1, -28, 0, 22), UDim2.fromOffset(14, 10), 15, C.text, true)
			.TextTruncate = Enum.TextTruncate.AtEnd
		local name = field(panel, "R3ST_SetupName", "Name this setup", UDim2.new(1, -112, 0, 30), UDim2.fromOffset(14, 40))
		local save = primaryButton(panel, "Save", UDim2.fromOffset(74, 30), UDim2.new(1, -88, 0, 40))
		local list = scrollList(panel, UDim2.fromOffset(14, 80), UDim2.new(1, -28, 1, -128))
		list.Name = "R3ST_SetupList"
		local paste = field(panel, "R3ST_SetupCode", "Paste a code from a friend", UDim2.new(1, -112, 0, 30), UDim2.new(0, 14, 1, -40))
		local add = button(panel, "Add", UDim2.fromOffset(74, 30), UDim2.new(1, -88, 1, -40))
		local function paint()
			for _, child in ipairs(list:GetChildren()) do child:Destroy() end
			pruneConnections()
			local saved, names = loadSetups()[entry.id] or {}, {}
			for key in pairs(saved) do names[#names + 1] = tostring(key) end
			table.sort(names)
			for i, key in ipairs(names) do
				local row = card(list, UDim2.new(1, -6, 0, 36), UDim2.fromOffset(0, (i - 1) * 42))
				label(row, key, UDim2.new(1, -208, 1, 0), UDim2.fromOffset(10, 0), 13, C.text, true)
					.TextTruncate = Enum.TextTruncate.AtEnd
				local apply = button(row, "Apply", UDim2.fromOffset(60, 26), UDim2.new(1, -198, 0, 5))
				local copy = button(row, "Share", UDim2.fromOffset(60, 26), UDim2.new(1, -134, 0, 5))
				local drop = button(row, "Delete", UDim2.fromOffset(64, 26), UDim2.new(1, -70, 0, 5))
				apply.TextSize, copy.TextSize, drop.TextSize = 12, 12, 12
				connect(apply.Activated, function()
					local owner = shell()
					if not owner then setLaunchToast("Open the game's page first.", true); return end
					local done, skipped = owner.W.applySetup(saved[key])
					hubLog("info", ("setup applied %s: %d set, %d skipped"):format(entry.id, done, skipped))
					setLaunchToast(("%s applied: %d settings"):format(key, done)
						.. (skipped > 0 and (", %d not available"):format(skipped) or ""), done == 0)
				end)
				connect(copy.Activated, function()
					local ok = type(setclipboard) == "function"
						and pcall(setclipboard, shared.setupCode(entry.id, saved[key]))
					setLaunchToast(ok and "Code copied. Send it to a friend." or "This executor cannot copy text.", not ok)
				end)
				local armed = false
				connect(drop.Activated, function()
					if not armed then
						armed, drop.Text = true, "Sure?"
						task.delay(2.5, function()
							if alive and drop.Parent then armed, drop.Text = false, "Delete" end
						end)
						return
					end
					local all = loadSetups()
					if all[entry.id] then all[entry.id][key] = nil end
					if storeSetups(all) then paint() end
				end)
			end
			if #names == 0 then
				local empty = label(list, "Save how the game is set up now, then switch back to it or share it as a code.",
					UDim2.new(1, -8, 0, 40), UDim2.new(), 13, C.dim)
				empty.TextWrapped = true
			end
			list.CanvasSize = UDim2.fromOffset(0, #names * 42)
			lift(panel, 40)
		end
		local function keep(key, values)
			local all = loadSetups()
			if type(all[entry.id]) ~= "table" then all[entry.id] = {} end
			all[entry.id][key] = values
			if storeSetups(all) then paint(); return true end
			return false
		end
		connect(save.Activated, function()
			local owner = shell()
			if not owner then setLaunchToast("Open the game's page first.", true); return end
			local key = name.Text:match("^%s*(.-)%s*$"):sub(1, 40)
			if key == "" then key = "My setup" end
			local values = owner.W.setup()
			if next(values) == nil then setLaunchToast("This game has no settings to save.", true); return end
			if keep(key, values) then name.Text = ""; setLaunchToast(key .. " saved", false) end
		end)
		connect(add.Activated, function()
			local id, values = shared.readCode(paste.Text)
			if not id then setLaunchToast(values, true); return end
			if id ~= entry.id then
				setLaunchToast("That code is for " .. (entryById[id] and entryById[id].name or "another game") .. ".", true)
				return
			end
			if keep("From a friend", values) then
				paste.Text = ""
				setLaunchToast("Added. Press Apply to use it.", false)
			end
		end)
		connect(setups.Activated, function()
			closeResults()
			panel.Visible = not panel.Visible
			if panel.Visible then paint() end
		end)
		shared.focusFind = function() find:CaptureFocus() end
		UIKit.raise(find, 6)
		UIKit.raise(setups, 6)
	end
end
local function makeHostPage(name, entry, subtitle)
	local p = newPage(name)
	-- The module owns its heading. This strip holds loading and error text, the
	-- settings finder, setups and reload.
	local status = label(p, "", UDim2.new(1, -470, 0, 22),
		UDim2.fromOffset(20, 10), 14, C.dim)
	status.Visible = false
	status.TextTruncate = Enum.TextTruncate.AtEnd
	local reload = button(p, "Reload", UDim2.fromOffset(84, 28), UDim2.new(1, -96, 0, 17))
	reload.TextSize = 13
	reload.Name = "R3ST_Reload_" .. tostring(entry.id)
	reload:SetAttribute("R3ST_Reload", tostring(entry.id))
	UIKit.raise(reload, 6)
	if entry.placeId then shared.moduleTools(p, entry) end
	local host, ancestryConnection
	local function ensureHost()
		if host and host.Parent == p then return host end
		local rebuild = host ~= nil
		host = mk("Frame", {
			Name = "R3ST_Host_" .. tostring(entry.id), Position = UDim2.fromOffset(8, 50),
			Size = UDim2.new(1, -16, 1, -58), BackgroundTransparency = 1, BorderSizePixel = 0,
			ClipsDescendants = true,
		}, p)
		host:SetAttribute("R3ST_Host", tostring(entry.id))
		if ancestryConnection then ancestryConnection:Disconnect() end
		local ownedHost = host
		ancestryConnection = connect(host.AncestryChanged, function()
			if not ownedHost:IsDescendantOf(game) and mountedModules[entry.id] then
				hubLog("warn", "HOST ORPHANED for " .. tostring(entry.id))
			end
		end)
		if hostPages[entry.id] then hostPages[entry.id].host = host end
		if rebuild then
			hubLog("info", "host rebuilt for " .. tostring(entry.id) .. " (a module destroyed it)")
		end
		return host
	end
	ensureHost()
	p:SetAttribute("R3ST_HostPage", tostring(entry.id))
	hostPages[entry.id] = { page = p, host = host, reload = reload, entry = entry }
	-- A kit module's header leaves its right end free, so the controls above share that line.
	-- Anything else (old panels, narrow windows, messages) keeps the strip to itself.
	local function fitHost()
		local owner
		for _, child in ipairs(host:GetChildren()) do owner = owner or UIKit.shells[child] end
		local tools = entry.placeId and 446 or 108
		local joined = owner ~= nil and owner.reserveHeader ~= nil and not status.Visible
			and p.AbsoluteSize.X >= tools + 340
		host.Position = UDim2.fromOffset(8, joined and 0 or 50)
		host.Size = UDim2.new(1, -16, 1, joined and -8 or -58)
		if owner and owner.reserveHeader then owner.reserveHeader(joined and tools - 12 or 0) end
	end
	connect(p:GetPropertyChangedSignal("AbsoluteSize"), fitHost)
	local function mount(force)
		-- A module that unloaded itself is mounted again instead of leaving an empty page.
		if mountedModules[entry.id] and G[entry.gkey] ~= nil and not force then return true end
		-- Anims and Admin outlive the Hub. After an update the old copy must not be adopted again.
		local resident = G[entry.gkey]
		if not force and type(resident) == "table" and resident.build and type(resident.mount) == "function" then
			local source = Runtime.source(entry.file, readfile)
			force = source ~= nil and not source:find(tostring(resident.build), 1, true)
		end
		status.Text = "Loading " .. entry.name .. "…"
		status.TextColor3 = C.dim
		status.Visible = true
		local live = ensureHost()
		-- The moon waxes and wanes while a module starts; it is gone before the page shows.
		local wait = UIKit.sprite(p, "moon", { name = "R3ST_Loading", size = 72, zIndex = 5,
			pos = UDim2.fromScale(0.5, 0.45), anchor = Vector2.new(0.5, 0.5) })
		UIKit.play(wait, { from = 0, to = 15, fps = 20, loop = "swing" })
		local ran, ok, err = pcall(runModule, entry, live, force and true or false)
		if wait then wait:Destroy() end
		if not ran then ok, err = false, ok end
		if ok then
			status.Text = ""
			status.Visible = false
		else
			status.Text = tostring(err)
			status.TextColor3 = C.bad
			status.Visible = true
			-- Preserve a working panel after a compile/preflight failure.
			if #ensureHost():GetChildren() == 0 then
				emptyState(ensureHost(), "Could not load " .. entry.name,
					"The developer has been told. It loads by itself when the fix is out.")
			end
		end
		if entry.placeId then shared.gameFailed = not ok end
		fitHost()
		return ok, err
	end
	connect(reload.Activated, function() shared.reloadPressed(reload, entry) end)
	if entry.id then
		hostMounts[entry.id] = mount
		hostEntries[entry.id] = entry
		hostAlias[tostring(entry.id):lower()] = entry.id
		hostAlias[tostring(entry.file):lower()] = entry.id
		hostAlias[tostring(entry.file):lower():gsub("%.lua$", "")] = entry.id
		hostAlias[tostring(entry.name):lower()] = entry.id
	end
	return p, mount, host
end
local mountActiveGame
if activeEntry then
	local _, mount = makeHostPage(
		activeEntry.name, activeEntry,
		"This place matches " .. activeEntry.name .. " — its controls render inside the hub."
	)
	mountActiveGame = mount
end
local animsEntry = GENERAL[1]
local _, mountAnims = makeHostPage(
	"Anims", animsEntry,
	"Animation packs from the M7 capture. Backend unchanged; frontend is the hub's."
)
local adminEntry = GENERAL[2]
local _, mountAdmin = makeHostPage("Admin", adminEntry, adminEntry.desc)
local shadersEntry = GENERAL[3]
-- A copy of the Hub without the file (an older public release) simply has no Shaders page.
local mountShaders
if Runtime.source(shadersEntry.file, readfile) then
	local _, mount = makeHostPage("Shaders", shadersEntry, shadersEntry.desc)
	mountShaders = mount
end
-- Critical Strike kicks for Admin, so there it waits for a deliberate press.
local adminKicks = game.PlaceId == 8246089782 or game.GameId == 3163813433
local function openAdmin()
	local live = type(G.Admin) == "table" and G.Admin._ready == true
	if live or not adminKicks then return mountAdmin(not live) end
	local host = hostPages.admin.host
	if #host:GetChildren() > 0 then return end
	emptyState(host, "Admin is off here", "This game kicks players who use Admin. Start it only if you accept that.")
	local go = button(host, "Start Admin anyway", UDim2.fromOffset(200, 36), UDim2.new(0.5, -100, 1, -52))
	connect(go.Activated, function() mountAdmin(true) end)
end
local settings = newPage("Settings")
pageHeader(settings, "Settings", "How the Hub looks, starts and responds to keys.")
local settingsScroll =
	scrollList(settings, UDim2.fromOffset(SPACE.xl, 96), UDim2.new(1, -2 * SPACE.xl, 1, -120))
-- Which colour properties each class has; everything else in the window has none.
local THEMED = {
	Frame = { "BackgroundColor3" }, CanvasGroup = { "BackgroundColor3" },
	ScrollingFrame = { "BackgroundColor3", "ScrollBarImageColor3" },
	TextLabel = { "BackgroundColor3", "TextColor3" }, TextButton = { "BackgroundColor3", "TextColor3" },
	TextBox = { "BackgroundColor3", "TextColor3", "PlaceholderColor3" },
	ImageLabel = { "BackgroundColor3", "ImageColor3" }, ImageButton = { "BackgroundColor3", "ImageColor3" },
	UIStroke = { "Color" },
}
local function applyTheme(name)
	if name == state.theme then return end
	local before = table.clone(C)
	state.theme = shared.paintPalette(name)
	for _, obj in ipairs(root:GetDescendants()) do
		for _, prop in ipairs(THEMED[obj.ClassName] or {}) do
			local value = obj[prop]
			for _, key in ipairs(shared.themeKeys) do
				if before[key] == value then
					obj[prop] = C[key]
					break
				end
			end
		end
	end
	root.BackgroundColor3 = C.bg
end
do
	local widgets = UIKit.bind({
		conns = connections, live = {}, cfg = state,
		isVisible = function() return UIKit.isVisible(settingsScroll) end,
		save = function()
			if alive then return saveConfig(true) end
		end,
	})
	shared.settings = widgets
	widgets.page(settingsScroll, { width = CONTENT_W - 2 * SPACE.xl, columns = 1 })
	widgets.section(settingsScroll, "Appearance")
	local themeRow = widgets.row(settingsScroll, 32) -- a note row is shorter than its buttons
	local segments = widgets.segmented(themeRow, {
		names = { "Midnight", "Slate", "Carbon" },
		get = function() return state.theme end,
		set = function(name)
			applyTheme(name)
			saveConfig(true)
		end,
	})
	local index = 0
	for _, child in ipairs(segments:GetChildren()) do
		if child:IsA("TextButton") then
			child.Position = UDim2.new(index / 3, 2, 0, 0)
			child.Size = UDim2.new(1 / 3, -4, 0, 26)
			index += 1
		end
	end
	widgets.slider(settingsScroll, {
		label = "Blur strength", key = "blur", min = 0, max = 12, step = 1,
		get = function() return state.blur end,
		set = function(value)
			state.blur = value
			blur.Size = value
			blur.Enabled = value > 0 and root.Visible and not root:GetAttribute("R3ST_Minimized")
		end,
	})
	local rows = {
		{
			section = "Appearance", label = "Reduce motion", key = "reduceMotion",
			desc = "Apply panels and switches instantly.",
			apply = function(value) UIKit.reduceMotion = value end,
		},
		{
			section = "Appearance", label = "Hide sidebar", key = "navHidden",
			desc = "Give pages the full width. Ctrl+B or the menu button flips it.",
			apply = function()
				local toggle = header:FindFirstChild("ToggleNavigation")
				if toggle then
					toggle:SetAttribute("R3ST_Layout", (toggle:GetAttribute("R3ST_Layout") or 0) + 1)
				end
			end,
		},
		{
			section = "Configuration", label = "Remember my Hub", key = "autosave",
			desc = "Remembers window size, page and favorites. Game settings save on their own.",
		},
		{
			section = "Configuration", label = "Auto-start Admin", key = "autoAdmin",
			desc = "Opens the command bar when the Hub loads. Never in Critical Strike.",
		},
		{
			section = "Configuration", label = "Reload after teleport", key = "teleportRecovery",
			desc = "Brings the Hub back when the game moves you to another server.",
			apply = function(value)
				if value then return armHandoff() end
				handoff.disarm(true)
			end,
			ready = function() return handoff.status(state.teleportRecovery) end,
		},
		{
			section = "Privacy", label = "Send logs", key = "shareErrors",
			desc = "Errors, kicks, how smoothly the game runs, and which settings and buttons you use go to the developer while you play. Names, IDs and folders are removed. Needed to use the Hub: turning it off closes it.",
			get = function() return shared.errors ~= nil and shared.errors.shared() == true and shared.errors.asked() end,
			apply = function(value)
				if not shared.errors then return false, "r3st_errors.lua is missing" end
				local ok, why = shared.errors.setShare(value)
				if not value then task.defer(function() destroy() end) end
				return ok, why
			end,
		},
	}
	local section = "Appearance"
	for _, row in ipairs(rows) do
		if row.section ~= section then
			section = row.section
			widgets.section(settingsScroll, section)
		end
		local box = widgets.toggle(
			settingsScroll,
			{ label = row.label, desc = row.desc, key = row.key, get = row.get, set = row.apply, ready = row.ready }
		)
		for _, child in ipairs(box:GetChildren()) do
			if child:IsA("TextLabel") and child.Text == row.label then
				child.TextColor3 = C.text
				connect(child:GetPropertyChangedSignal("TextColor3"), function()
					if child.TextColor3 ~= C.text then child.TextColor3 = C.text end
				end)
			end
		end
	end
	widgets.section(settingsScroll, "Keys")
	for _, key in ipairs({
		{ field = "hideKey", label = "Show or hide the Hub", fallback = "RightShift" },
		{ field = "unloadKey", label = "Close the Hub (press twice)", fallback = "" },
	}) do
		local capturing = false
		local o = {
			label = key.label, get = function() return shared.keyCode(state[key.field]) end,
			capturing = function() return capturing end,
			onCapture = function() capturing, shared.binding = true, true end,
			onCancel = function() capturing, shared.binding = false, false end,
		}
		widgets.keybind(settingsScroll, o)
		connect(UIS.InputBegan, function(input)
			if not capturing or input.KeyCode.Name == "Unknown" then return end
			local name = input.KeyCode.Name
			capturing = false
			task.defer(function() shared.binding = false end) -- this press must not also act
			if name == "Backspace" or name == "Delete" then name = key.fallback end
			local other = key.field == "hideKey" and "unloadKey" or "hideKey"
			if name ~= "Escape" then
				if name ~= "" and name == state[other] then
					setLaunchToast(name .. " is already used for the other key.", true)
				else
					state[key.field] = name
					saveConfig(true)
					if shared.paintKeys then shared.paintKeys() end
				end
			end
			o.redraw()
		end)
	end
	widgets.note(settingsScroll, "Click a key, then press the new one. Backspace resets it; Escape cancels.")
	widgets.section(settingsScroll, "Hub window")
	widgets.note(settingsScroll, "The page for the game you are in opens by itself each time the Hub loads.")
	widgets.button(
		settingsScroll, "Save configuration", "Save hub settings now.",
		function() saveConfig(true) end,
		true
	)
	widgets.button(settingsScroll, "Reset hub layout", "Reset window size and position.", function()
		state.windowX, state.windowY = 0, 0
		root.Position = UDim2.fromScale(0.5, 0.5)
		root.Size = UDim2.fromOffset(W_DEFAULT, H_DEFAULT)
		fit()
		state.windowW, state.windowH = root.Size.X.Offset, root.Size.Y.Offset
		saveConfig(true)
	end, true)
end
local about = newPage("About")
pageHeader(about, "About")
local aboutBody =
	scrollList(about, UDim2.fromOffset(SPACE.xl, 72), UDim2.new(1, -2 * SPACE.xl, 1, -96))
do
	local facts = {
		{ "Hub build", BUILD_VERSION },
		{ "This game", activeEntry and activeEntry.name or "Not supported yet" },
		{ "Library", tostring(registryCount) .. " games, plus Admin, Anims and Shaders" },
		{ "Log folder", "workspace/logs" },
	}
	-- Newest first; keep it to what a player would notice.
	local news = {
		"Servers page: go back to one of your last 5 public servers, or copy its link.",
		"Problems now report themselves: errors, kicks, freezes, settings and buttons used go to the developer.",
		"A new look: calm graphite, bright moonlight, and game covers instead of a long list.",
		"Reload now loads the newest version of the whole Hub.",
		"Find any setting in a game: press Ctrl+F on its page.",
		"Setups: save how a game is set up, switch back, or send it to a friend as a code.",
		"Choose your own show/hide key. Closing the Hub by key now takes two presses.",
		"Long descriptions can be read in full, and every game says plainly what it does.",
	}
	local y = 0
	label(aboutBody, "What's new", UDim2.new(1, -8, 0, 24), UDim2.fromOffset(0, y), 16, C.text, true).Name = "R3ST_News"
	y += 30
	for _, line in ipairs(news) do
		local dot = mk("Frame", { Size = UDim2.fromOffset(5, 5), Position = UDim2.fromOffset(2, y + 9),
			BackgroundColor3 = C.accentText, BorderSizePixel = 0 }, aboutBody)
		round(dot, 3)
		local text = label(aboutBody, line, UDim2.new(1, -24, 0, 22), UDim2.fromOffset(16, y), 14, C.dim)
		text.TextTruncate = Enum.TextTruncate.AtEnd
		y += 24
	end
	y += 16
	for _, f in ipairs(facts) do
		label(aboutBody, f[1], UDim2.fromOffset(180, 22), UDim2.fromOffset(0, y), 14, C.dim, true)
		local v =
			label(aboutBody, f[2], UDim2.new(1, -176, 0, 22), UDim2.fromOffset(176, y), 14, C.text)
		v.TextTruncate = Enum.TextTruncate.AtEnd
		y += 28
	end
	local statusPanel = mk("Frame", {
		BackgroundColor3 = C.bg, BorderSizePixel = 0, Position = UDim2.fromOffset(0, y + 12),
		Size = UDim2.new(1, -8, 0, 136),
	}, aboutBody)
	round(statusPanel, 10)
	stroke(statusPanel)
	local statusBox = label(statusPanel, "", UDim2.new(1, -24, 1, -24),
		UDim2.fromOffset(12, 12), 13, C.dim)
	statusBox.Font = FONT.mono
	statusBox.TextYAlignment = Enum.TextYAlignment.Top
	local function refreshStatus()
		local api = G[GKEY]
		if not (api and type(api.status) == "function") then
			statusBox.Text = "status unavailable"
			return
		end
		local ok, text = pcall(api.status)
		statusBox.Text = (ok and tostring(text)) or "status unavailable"
	end
	local refreshBtn =
		button(aboutBody, "Refresh status", UDim2.fromOffset(150, 30), UDim2.fromOffset(0, y + 156))
	connect(refreshBtn.Activated, refreshStatus)
	local copyBtn =
		button(aboutBody, "Copy status", UDim2.fromOffset(140, 30), UDim2.fromOffset(160, y + 156))
	connect(copyBtn.Activated, function()
		if type(setclipboard) == "function" then
			pcall(setclipboard, statusBox.Text)
			copyBtn.Text = "Copied"
			task.delay(1, function()
				if alive then copyBtn.Text = "Copy status" end
			end)
		else
			copyBtn.Text = "No clipboard"
		end
	end)
	task.defer(function()
		if alive then refreshStatus() end
	end)
	y = y + 196
	local capture = button(aboutBody, "Capture frames (30s)", UDim2.fromOffset(200, 30), UDim2.fromOffset(0, y + 8))
	local stop = button(aboutBody, "Stop capture", UDim2.fromOffset(140, 30), UDim2.fromOffset(210, y + 8))
	local captured = label(aboutBody, "Opt-in frame timing only. No game actions; compare the same scene and settings.",
		UDim2.new(1, -8, 0, 30), UDim2.fromOffset(0, y + 46), 12, C.dim)
	connect(capture.Activated, function()
		local ok, message = profiler.start("manual", 30, { page = state.page, shown = screen.Enabled })
		captured.Text = (ok and "" or "Blocked: ") .. message .. "; logs/r3st_perf_manual.json"
	end)
	connect(stop.Activated, function() profiler.stop(); captured.Text = profiler.status() end)
	aboutBody.CanvasSize = UDim2.fromOffset(0, y + 92)
end
do
	-- Each group opens with a quiet heading instead of a bare rule, so the
	-- sidebar reads as Playing / Library / Tools / Hub at a glance.
	if activeEntry then
		navOrder[#navOrder + 1] = { "", "-", "Playing" }
		navOrder[#navOrder + 1] = { "dot", activeEntry.name }
	end
	for _, group in ipairs({
		{ "Library", { "home", "Home" }, { "starOn", "Favorites" }, { "clock", "Recent" }, { "refresh", "Servers" } },
		{ "Tools", { "terminal", "Admin" }, { "anims", "Anims" }, mountShaders and { "eye", "Shaders" } or nil },
		{ "Hub", { "gear", "Settings" }, { "info", "About" } },
	}) do
		navOrder[#navOrder + 1] = { "", "-", group[1] }
		for i = 2, #group do
			navOrder[#navOrder + 1] = group[i]
		end
	end
	local y = 0
	local glide = mk("Frame", {
		Name = "R3ST_NavGlide", Size = UDim2.new(1, -4, 0, 36), Position = UDim2.fromOffset(4, 0),
		BackgroundColor3 = C.card, BorderSizePixel = 0, Visible = false, ZIndex = 1,
	}, sidebar)
	round(glide, 8)
	for _, item in ipairs(navOrder) do
		if item[2] == "-" then
			local heading = label(sidebar, item[3] or "", UDim2.new(1, -40, 0, 16),
				UDim2.fromOffset(16, y + 14), 12, C.faint)
			heading.Name = "R3ST_NavHeading"
			y += 36
		else
			local b = mk("TextButton", {
				Size = UDim2.new(1, -4, 0, 36), Position = UDim2.fromOffset(4, y),
				BackgroundColor3 = C.bg,
				BorderSizePixel = 0, Text = "", TextColor3 = C.dim, Font = FONT.semi,
				TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left, AutoButtonColor = false,
			}, sidebar)
			round(b, 8)
			local navIcon
			if activeEntry and item[2] == activeEntry.name then
				local art = mk("ImageLabel", { Name = "R3ST_GameIcon", Size = UDim2.fromOffset(22, 22),
					Position = UDim2.new(0, 9, 0.5, 0), AnchorPoint = Vector2.new(0, 0.5),
					BackgroundColor3 = C.row, BorderSizePixel = 0, ScaleType = Enum.ScaleType.Crop }, b)
				round(art, 6)
				applyThumbnail(art, activeEntry)
			else
				navIcon = icon(b, item[1], 18, C.dim, UDim2.new(0, 12, 0.5, 0), Vector2.new(0, 0.5))
			end
			local navText =
				label(b, item[2], UDim2.new(1, -52, 1, 0), UDim2.fromOffset(42, 0), 15, C.dim)
			navText.TextYAlignment = Enum.TextYAlignment.Center
			navText.TextTruncate = Enum.TextTruncate.AtEnd
			navText.Active = false
			b:SetAttribute("R3ST_Nav", item[2])
			navLabels[item[2]] = navText
			navIcons[item[2]] = navIcon
			interactive(b, b, function() return state.page == item[2] and C.card or C.bg end, {
				hover = function() return C.card end,
				edge = function() return C.line end,
			})
			navButtons[item[2]] = b
			connect(b.Activated, function() setPage(item[2]) end)
			y += 38
		end
	end
	mk("Frame", {
		Size = UDim2.new(1, -28, 0, 1), Position = UDim2.fromOffset(SPACE.lg, y + SPACE.lg),
		BackgroundColor3 = C.lineSoft, BorderSizePixel = 0,
	}, sidebar)
	local dot = mk("Frame", {
		Size = UDim2.fromOffset(6, 6), Position = UDim2.fromOffset(17, y + 38),
		BackgroundColor3 = activeEntry and C.good or C.faint, BorderSizePixel = 0,
	}, sidebar)
	round(dot, 4)
	label(
		sidebar,
		activeEntry and "Ready in this game" or "Game not supported",
		UDim2.fromOffset(140, 18), UDim2.fromOffset(32, y + 32), 13,
		activeEntry and C.text or C.dim
	)
	-- Shortcut legend: the hub's hotkeys are otherwise invisible.
	local keys = label(
		sidebar,
		"",
		UDim2.fromOffset(150, 54), UDim2.fromOffset(16, y + 58), 12,
		C.faint
	)
	keys.TextYAlignment = Enum.TextYAlignment.Top
	keys.LineHeight = 1.15
	keys.Name = "R3ST_KeyLegend"
	shared.paintKeys = function()
		keys.Text = "Ctrl+B  sidebar\nCtrl+F  search\n" .. (state.hideKey == "RightShift" and "RShift" or state.hideKey) .. "  hide hub"
	end
	shared.paintKeys()
	sidebar.CanvasSize = UDim2.fromOffset(0, y + 116)
end
do
	local VirtualUser = game:GetService("VirtualUser")
	local function pulse(reason)
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
			hubLog("info", "anti-idle " .. reason)
		end)
	end
	local LP = game:GetService("Players").LocalPlayer
	if LP then connect(LP.Idled, function() pulse("idled") end) end
	task.spawn(function()
		while alive do
			task.wait(300 + math.random(0, 180)) -- 5-8 min, uneven
			if not alive then break end
			pulse("periodic")
		end
	end)
	hubLog("info", "anti-idle armed (always-on, no toggle)")
end
-- Which switches and numbers a game runs with, in the activity log: at the start and after each change.
-- Names come from our own source and values are only on, off or a number, so no typed text gets in.
shared.openedAt, shared.loggedSettings = os.clock(), {}
function shared.logSettings()
	for id, record in pairs(hostPages) do
		local owner
		for _, child in ipairs(record.host and record.host:GetChildren() or {}) do
			owner = owner or UIKit.shells[child]
		end
		if owner and owner.W and owner.W.setup then
			local before = shared.loggedSettings[id]
			if not before or before.owner ~= owner then before = { owner = owner, values = {}, first = true } end
			local now, out = owner.W.setup(), {}
			for name, value in pairs(now) do
				if value ~= before.values[name] and not (before.first and value == false) then
					out[#out + 1] = name .. "=" .. (value == true and "on" or value == false and "off"
						or tostring(math.floor(value * 100 + 0.5) / 100))
				end
			end
			table.sort(out)
			local line = ""
			for i, item in ipairs(out) do
				line ..= (line == "" and "" or ", ") .. item
				if #line > 280 or i == #out then
					hubLog("info", ("settings %s%s: %s"):format(id, before.first and " at start" or "", line))
					line = ""
				end
			end
			shared.loggedSettings[id] = { owner = owner, values = now }
		end
	end
end
task.spawn(function()
	while alive do
		task.wait(10)
		if alive then pcall(shared.logSettings) end
	end
end)
-- Closing right away or pressing Reload is how people say that something is wrong.
function shared.closed()
	local open = os.clock() - shared.openedAt
	hubLog("info", ("closed by the person after %d min"):format(open / 60))
	if open < 120 and shared.errors and shared.errors.notice then
		shared.errors.notice("closed the Hub within 2 minutes on " .. (activeEntry and activeEntry.name or "an unsupported game"))
	end
end
shared.flush = function()
	if shared.settings then
		local ok, reason = shared.settings.flush()
		if ok == false then return false, reason end
	end
	if saveQueued then return saveConfig(true) end
	return true
end
destroy = function(force)
	-- force == true (replacement Hub / unload): every step runs even if an earlier one throws,
	-- so a single bad module can no longer leave the whole Hub resident.
	if not alive then return true end
	force = force == true
	local okFlush, saved, reason = pcall(shared.flush)
	if not okFlush or saved == false then
		if not force then return false, tostring(okFlush and reason or saved) end
		hubLog("warn", "save flush failed during forced unload: " .. tostring(okFlush and reason or saved))
	end
	local okUnmount, stopped, why = pcall(unmountAll, force)
	if not okUnmount or stopped == false then
		if not force then return false, tostring(okUnmount and why or stopped) end
		hubLog("warn", "unmount error during forced unload: " .. tostring(okUnmount and why or stopped))
	end
	alive = false
	pcall(profiler.stop, "Hub unloaded")
	if shared.errors and shared.errors.owner == sessionId then pcall(shared.errors.destroy) end
	pcall(toast.cancel)
	pcall(function()
		if handoff.disarm() then hubLog("info", "teleport handoff voided by unload") end -- no-op if a replacement owns it
	end)
	for _, c in ipairs(connections) do
		pcall(function() c:Disconnect() end)
	end
	if shared.corner then pcall(function() shared.corner.gui:Destroy() end) end
	if screen then pcall(function() screen:Destroy() end) end
	if blur then pcall(function() blur:Destroy() end) end
	if G[GKEY] and G[GKEY].destroy == destroy then G[GKEY] = nil end
	G[HOST_KEY] = nil
	return true
end
local RELOAD_LOG = "logs/r3st_reload.log"
local function reloadWrite(text)
	pcall(function()
		if makefolder and isfolder and not isfolder("logs") then makefolder("logs") end
		if appendfile and isfile and isfile(RELOAD_LOG) then
			appendfile(RELOAD_LOG, text)
		else
			writefile(RELOAD_LOG, text)
		end
	end)
end
local function reloadResult(text)
	reloadWrite(("[%s] %s\n"):format(os.date("%H:%M:%S"), text))
	hubLog("info", "reload: " .. text)
	return text
end
local function reloadTargets()
	local out = { "hub" }
	for id in pairs(hostMounts) do
		out[#out + 1] = id
	end
	table.sort(out)
	return out
end
local function reloadHub()
	local chunk, err = loadModule("hub.lua")
	if not chunk then
		return reloadResult(
			"FAILED hub: " .. tostring(err) .. " (still running " .. BUILD_VERSION .. ")"
		)
	end
	local ok, successor = pcall(chunk)
	if not ok or type(successor) ~= "table" or successor == G[GKEY] and successor.destroy == destroy
		or successor.ready ~= true then
		return reloadResult("FAILED hub startup: " .. tostring(successor))
	end
	return reloadResult("OK hub ready build " .. tostring(successor.build))
end
-- The question in the bottom right corner of the screen when a new release is out. It has its own layer,
-- because the Hub's own one is switched off while the window is hidden. Modes: ask, busy, failed, done, hide.
function shared.updateCard(mode, text)
	local c = shared.corner
	local dur = (state.reduceMotion or UIKit.reduceMotion) and 0 or MOTION.slow
	if not c then
		if mode ~= "ask" and mode ~= "done" then return end
		local gui = mk("ScreenGui", { Name = "R3ST_Update", ResetOnSpawn = false, IgnoreGuiInset = true,
			ZIndexBehavior = Enum.ZIndexBehavior.Global, DisplayOrder = 2147483647 }, screen.Parent)
		-- A Hub that takes over after a crash removes whatever carries this mark.
		pcall(function() gui:SetAttribute("R3STHubScreen", BUILD_VERSION) end)
		local camera = workspace.CurrentCamera
		local width = math.clamp((camera and camera.ViewportSize.X or 1280) - 2 * SPACE.lg, 240, 340)
		c = { gui = gui, ticket = 0, hidden = UDim2.new(1, width + 48, 1, -SPACE.xl), rest = UDim2.new(1, -SPACE.xl, 1, -SPACE.xl) }
		if width < 340 then c.rest = UDim2.new(1, -SPACE.lg, 1, -SPACE.lg) end
		c.width = width
		c.holder = mk("Frame", { Name = "R3ST_UpdateCard", AnchorPoint = Vector2.new(1, 1), Position = c.hidden,
			Size = UDim2.fromOffset(width, 136), BackgroundTransparency = 1, BorderSizePixel = 0 }, gui)
		if UIKit.art and UIKit.art.ids.shadow then
			mk("ImageLabel", { BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 0, AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 0.5, 6), Size = UDim2.new(1, 72, 1, 72), Image = UIKit.art.ids.shadow, ImageTransparency = 0.45,
				ScaleType = Enum.ScaleType.Slice, SliceCenter = Rect.new(72, 72, 88, 88) }, c.holder)
		end
		local box = mk("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.raised, BorderSizePixel = 0,
			ClipsDescendants = true, Active = true }, c.holder)
		round(box, UIKit.RADIUS.card)
		stroke(box)
		c.moon = UIKit.sprite(box, "moon", { size = 32, pos = UDim2.fromOffset(SPACE.lg, SPACE.lg) })
		if not c.moon then icon(box, "refresh", 24, C.accentText, UDim2.fromOffset(20, 20)) end
		c.title = label(box, "", UDim2.new(1, -76, 0, 20), UDim2.fromOffset(60, 14), UIKit.TYPE.body, C.text, true)
		c.body = label(box, "", UDim2.new(1, -76, 0, 36), UDim2.fromOffset(60, 37), UIKit.TYPE.small, C.dim)
		c.body.TextWrapped, c.body.TextYAlignment = true, Enum.TextYAlignment.Top
		c.later = button(box, "Later", UDim2.fromOffset(76, 32), UDim2.new(1, -212, 0, 88))
		c.go = primaryButton(box, "Reload", UDim2.fromOffset(112, 32), UDim2.new(1, -128, 0, 88))
		c.later.Name, c.go.Name = "R3ST_UpdateLater", "R3ST_UpdateReload"
		connect(c.later.Activated, function()
			state.updateLater = tostring(shared.updateShown or "")
			saveConfig(true)
			shared.updateCard("hide")
		end)
		connect(c.go.Activated, function() shared.reloadLatest() end)
		shared.corner = c
	end
	c.ticket += 1
	local mine = c.ticket
	if mode == "hide" then
		shared.corner = nil
		c.later.Active, c.go.Active = false, false
		tween(c.holder, { Position = c.hidden }, dur, "in")
		if dur == 0 then c.gui:Destroy() else task.delay(dur + 0.05, function() c.gui:Destroy() end) end
		return
	end
	local asks = mode == "ask" or mode == "failed"
	c.title.Text = ({ ask = "Update ready", busy = "Updating", failed = "Update did not load", done = "Hub updated" })[mode]
	c.body.Text = text or ({ ask = "Reload the Hub now? What you switched on comes back by itself.",
		busy = "Loading the new version...", failed = "Nothing changed, the Hub keeps running. Try again?", done = "You have the newest version." })[mode]
	c.later.Visible, c.go.Visible = asks, asks
	c.go.Text = mode == "failed" and "Try again" or "Reload"
	tween(c.holder, { Size = UDim2.fromOffset(c.width, asks and 136 or 84), Position = c.rest }, dur, "out")
	if mode == "busy" then UIKit.play(c.moon, { from = 0, fps = 20, loop = "swing" })
	else UIKit.play(c.moon, { from = 0, to = 15, fps = 26 }) end
	if mode == "done" then
		task.delay(4, function() if shared.corner == c and c.ticket == mine then shared.updateCard("hide") end end)
	end
end
-- Reload button: the whole Hub at its newest version. A PC with the Hub installed locally
-- runs those files (tools/ship.py leaves a marker file in the workspace). Everyone else gets the latest public release; the
-- loader verifies it before it replaces anything, and this Hub stays if it cannot.
local LOADER_URL = "https://raw.githubusercontent.com/xReset/resthub/main/loader.lua"
-- This PC has the Hub's own files: it never takes a release. Only the marker's text counts: some executors answer a
-- missing file with nil or "" instead of an error, and a friend may keep a hub.lua of their own (2027-01-01: Update
-- started the saved copy again).
function shared.ownFiles()
	local found, text = pcall(readfile, "r3st_local.txt")
	return found and type(text) == "string" and string.find(text, "%S") ~= nil
end
-- Same two ways as the public loader: not every executor has httpget.
function shared.download(url)
	if type(httpget) == "function" then
		local ok, body = pcall(httpget, url)
		if ok and type(body) == "string" and #body > 0 then return body end
	end
	assert(type(request) == "function", "no download function or no connection")
	local answer = request({ Url = url, Method = "GET" })
	assert(type(answer) == "table" and tonumber(answer.StatusCode) == 200 and type(answer.Body) == "string", "download failed")
	return answer.Body
end
-- The loader looks for new releases, but after a server change only hub.lua is started, without the loader: a friend
-- who changes servers all the time was never told (2027-01-01). So the Hub looks by itself. It reads the same public
-- file the loader reads and sends nothing.
shared.MANIFEST_URL = "https://raw.githubusercontent.com/xReset/resthub/main/manifest.json"
shared.RELEASE_FILE = "r3st_release.txt"
function shared.watchReleases(api)
	if shared.ownFiles() then return end
	local loader = G.__RESTHUB_LOADER
	-- A loader that failed knows the new release but did not install it.
	if type(loader) == "table" and type(loader.release) == "string" and not loader.error then
		shared.release = loader.release
		pcall(writefile, shared.RELEASE_FILE, shared.release)
	else
		local found, text = pcall(readfile, shared.RELEASE_FILE)
		shared.release = found and type(text) == "string" and #text > 0 and #text <= 80 and text or nil
	end
	if not shared.release then return end
	task.wait(handoffBoot and 15 or 300)
	while alive do
		local ok, latest = pcall(function()
			local raw = shared.download(shared.MANIFEST_URL)
			return #raw <= 131072 and HttpService:JSONDecode(raw).release
		end)
		if not alive then return end
		if ok and type(latest) == "string" and #latest <= 80 and latest ~= shared.release then api.updateReady(latest) end
		task.wait(300)
	end
end
function shared.reloadPressed(source, entry)
	-- With an update waiting the button says Update, and pressing it is no complaint.
	if not shared.updateShown and shared.errors and shared.errors.notice then
		shared.errors.notice("pressed Reload on " .. tostring(entry.name))
	end
	shared.reloadLatest(source)
end
function shared.reloadLatest(source)
	if shared.reloading then return end
	shared.reloading = true
	if source then source.Text = "Loading..." end
	shared.updateCard("busy")
	-- Playing with the window hidden: the new Hub must not open one in the middle of the game.
	local hidden = not root.Visible
	task.spawn(function()
		local before, result, stale, behind = G[GKEY], nil, false, false
		-- A start of the loader that is still going on would make this one do nothing.
		local busy, since = G.__RESTHUB_LOADER, os.clock()
		while type(busy) == "table" and busy.running == true and G.__RESTHUB_LOADER == busy and os.clock() - since < 60 do task.wait(0.5) end
		local own = shared.ownFiles()
		hubLog("info", "reload from " .. (own and "this PC's own files" or "the public release"))
		if own then
			result = reloadHub()
		else
			local ok, why = pcall(function() assert(loadstring(shared.download(LOADER_URL), "=resthub"))() end)
			if ok and G[GKEY] ~= before then
				-- Downloaded and started, but older than the one offered: say so instead of "newest".
				local got, offered = type(G.__RESTHUB_LOADER) == "table" and G.__RESTHUB_LOADER.release, shared.updateShown
				behind = type(got) == "string" and type(offered) == "string" and got < offered
				result = reloadResult("OK hub ready build " .. tostring(G[GKEY] and G[GKEY].build) .. " from the public release")
			else
				hubLog("warn", "public release not loaded: " .. tostring(why))
				stale = true
				-- With an update waiting the saved copy is no newer than this Hub: keep playing instead.
				if shared.updateShown then result = reloadResult("FAILED the new version could not be downloaded")
				else result = reloadHub() end
			end
		end
		shared.reloading = false
		local now = G[GKEY]
		if now and now ~= before and now.notify then
			if hidden and now.show then pcall(now.show, false) end
			local text = stale and "Reloaded the saved copy. The new version could not be downloaded."
				or behind and "The new version is not out everywhere yet. Press Reload again in a few minutes."
				or now.build == BUILD_VERSION and "Reloaded. You have the newest version." or ("Updated to " .. tostring(now.build))
			now.notify(text, stale or behind)
			if shared.updateShown and not stale and not behind and now.updated then pcall(now.updated) end
		elseif alive then
			if source and source.Parent then source.Text = shared.updateShown and "Update" or "Reload" end
			setLaunchToast("Reload failed: " .. tostring(result):gsub("^FAILED ", ""), true)
			shared.updateCard("failed")
		end
	end)
end
local function reloadModule(target)
	local id = hostAlias[tostring(target):lower()]
	local mount = id and hostMounts[id]
	if not mount then
		return reloadResult(
			("FAILED unknown target '%s' -- have: %s"):format(
				tostring(target),
				table.concat(reloadTargets(), ", ")
			)
		)
	end
	local ran, ok, err = pcall(mount, true)
	if not ran then return reloadResult("FAILED " .. id .. " remount threw: " .. tostring(ok)) end
	if not ok then return reloadResult("FAILED " .. id .. ": " .. tostring(err)) end
	local entry = hostEntries[id]
	local handle = entry and G[entry.gkey]
	return reloadResult(
		("OK %s remounted from disk, build %s"):format(
			id,
			(type(handle) == "table" and tostring(handle.build)) or "unreported"
		)
	)
end
local function hubStatus()
	local lines = {
		"hub build " .. BUILD_VERSION,
		"mounted: " .. (function()
			local names = {}
			for id, rec in pairs(mountedModules) do
				names[#names + 1] = tostring(id) .. " / " .. rec.name
			end
			table.sort(names)
			return #names > 0 and table.concat(names, ", ") or "none"
		end)(),
		"place " .. tostring(game.PlaceId) .. " universe " .. tostring(game.GameId),
		"targets: " .. table.concat(reloadTargets(), ", "),
		"teleport: " .. select(2, handoff.status(state.teleportRecovery)) .. (handoffBoot and " (this Hub came from a handoff)" or ""),
	}
	for _, id in ipairs(reloadTargets()) do
		local entry = hostEntries[id]
		if entry then
			local handle = G[entry.gkey]
			lines[#lines + 1] = ("  %s (%s) build %s"):format(
				id, entry.file,
				(type(handle) == "table" and tostring(handle.build)) or "not loaded"
			)
		end
	end
	local text = table.concat(lines, "\n")
	reloadWrite(("[%s] status\n%s\n"):format(os.date("%H:%M:%S"), text))
	return text
end
local function hubInspect()
	local targets = {}
	for id, rec in pairs(hostPages) do
		local roots = {}
		local handle = rec.entry and G[rec.entry.gkey]
		if rec.host and rec.host.Parent then
			for _, child in ipairs(rec.host:GetChildren()) do
				if child:IsA("GuiObject") and child:GetAttribute("R3ST_ModuleRoot") ~= nil then
					roots[#roots + 1] = child
				end
			end
		end
		targets[id] = {
			id = id, name = rec.entry and rec.entry.name or id,
			file = rec.entry and rec.entry.file or nil,
			page = rec.page, host = rec.host, reload = rec.reload, roots = roots,
			mounted = mountedModules[id] ~= nil,
			build = type(handle) == "table" and handle.build or nil,
			ready = mountedModules[id] ~= nil and Runtime.mounted(handle, rec.host) == true,
			visible = rec.page and rec.page.Visible == true or false,
		}
	end
	return {
		contract = SHELL_CONTRACT, kitContract = tostring(UIKit.SHELL_CONTRACT),
		kitVersion = tostring(UIKit.VERSION), build = BUILD_VERSION, alive = alive, session = sessionId,
		page = state.page, screen = screen, root = root, targets = targets,
	}
end
local function reload(target)
	if not alive then return reloadResult("FAILED hub is unloaded - re-inject hub.lua") end
	local want = tostring(target or ""):lower()
	if want == "hub" then return reloadHub() end
	if want == "" or want == "active" then
		if not (lastMounted and lastMounted.id) then
			return reloadResult(
				"FAILED nothing mounted -- pass a target: " .. table.concat(reloadTargets(), ", ")
			)
		end
		return reloadModule(lastMounted.id)
	end
	return reloadModule(want)
end
local api = {
	flush = shared.flush,
	destroy = destroy, build = BUILD_VERSION, reload = reload, status = hubStatus,
	targets = reloadTargets, inspect = hubInspect, contract = SHELL_CONTRACT, logFile = RELOAD_LOG,
	errors = function() return shared.errors and shared.errors.status() end, profile = profiler,
	notify = setLaunchToast,
	open = function(name)
		toggleShown(true)
		setPage(name)
		if name == "Shaders" and mountShaders then mountShaders(false) end
	end,
	show = function(on) toggleShown(on) end, updated = function() shared.updateCard("done") end,
	reloadLatest = shared.reloadLatest, updateReady = function(release)
		-- Called by the public loader when a newer release appears while playing.
		if not alive or shared.updateShown == release then return end
		-- GitHub may still hand out the previous list for some minutes: never offer something older.
		local known, stamp = shared.updateShown or shared.release, "^%d%d%d%d%-%d%d%-%d%d%.%d%d%d%d$"
		if known and known:match(stamp) and tostring(release):match(stamp) and release <= known then return end
		shared.updateShown = release
		-- Nothing to interrupt when the game's page never loaded: get the fix right away.
		if shared.gameFailed then hubLog("info", "updating by itself: this game did not load"); shared.reloadLatest(); return end
		for _, record in pairs(hostPages) do
			record.reload.Text, record.reload.TextColor3 = "Update", C.accentText
		end
		if not shared.reloading and state.updateLater ~= release then shared.updateCard("ask") end
	end, handoff = function() return handoff.status(state.teleportRecovery) end,
}
do
	shared.resize, shared.resizeConns = UIKit.resizeGrip(root, {
		min = Vector2.new(MIN_W, MIN_H),
		onCommit = function()
			fit()
			state.windowW, state.windowH = root.Size.X.Offset, root.Size.Y.Offset
			saveConfig(true)
		end,
	})
	for _, connection in ipairs(shared.resizeConns or {}) do connections[#connections + 1] = connection end
end
local shown = true
do
	local revision, motionTween, blurTween = 0, nil, nil
	local rest = root.Position
	toggleShown = function(force)
		local want = force
		if want == nil then want = not shown end
		if want == shown then return end
		if shown and (not motionTween or motionTween.PlaybackState ~= Enum.PlaybackState.Playing) then
			rest = root.Position
		end
		shown = want
		revision += 1
		local ticket = revision
		if motionTween then motionTween:Cancel() end
		if blurTween then blurTween:Cancel() end
		if want and not root.Visible then root.Position = rest + UDim2.fromOffset(0, 10) end
		if want then UIKit.play(shared.logo, { from = 0, to = 15, fps = 26 }) end
		screen.Enabled = true
		root.Visible = true
		blur.Enabled = state.blur > 0
		local duration = (state.reduceMotion or UIKit.reduceMotion) and 0
			or (want and MOTION.base or MOTION.exit)
		local targetBlur = (want and not root:GetAttribute("R3ST_Minimized")) and state.blur or 0
		motionTween = tween(root, { Position = want and rest or rest + UDim2.fromOffset(0, 10) }, duration,
			want and "out" or "in")
		blurTween = tween(blur, { Size = targetBlur }, duration)
		local function finish()
			if not alive or revision ~= ticket then return end
			screen.Enabled = want
			root.Visible = want
			blur.Enabled = want and state.blur > 0 and not root:GetAttribute("R3ST_Minimized")
		end
		if duration == 0 then
			finish()
		else
			task.delay(duration, finish)
		end
	end
	shown = false
	root.Visible = false
	toggleShown(true)
end
connect(close.Activated, function() shared.closed(); destroy(true) end)
local minimized, restoreH = false, H
connect(minimize.Activated, function()
	minimized = not minimized
	root:SetAttribute("R3ST_Minimized", minimized)
	if minimized then
		restoreH = root.Size.Y.Offset -- the size the user actually left it at
	end
	content.Visible = not minimized
	sidebar.Visible = not minimized and not state.navHidden
	blur.Enabled = not minimized and state.blur > 0
	-- Commit geometry once; resizing the root per frame reflows every game page.
	root.Size = UDim2.fromOffset(root.Size.X.Offset, minimized and HEADER_H or restoreH)
	if not minimized then UIKit.pageIn(content, 1, UDim2.fromScale(1, 0)) end
end)
local dragging, dragStart, startPos = false, nil, nil
connect(header.InputBegan, function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 then
		UIKit.cancelMotion(root, "Position")
		dragging = true
		dragStart = i.Position
		startPos = root.Position
	end
end)
connect(UIS.InputChanged, function(i)
	if dragging and i.UserInputType == Enum.UserInputType.MouseMovement then
		local d = i.Position - dragStart
		root.Position = UDim2.new(
			startPos.X.Scale,
			startPos.X.Offset + d.X,
			startPos.Y.Scale,
			startPos.Y.Offset + d.Y
		)
	end
end)
connect(UIS.InputEnded, function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 and dragging then
		dragging = false
		fit()
		state.windowX = root.Position.X.Offset
		state.windowY = root.Position.Y.Offset
		saveConfig()
	end
end)
connect(UIS.InputBegan, function(i, gp)
	if shared.binding then return end -- a key is being chosen in Settings
	if i.KeyCode == shared.keyCode(state.hideKey) and not UIS:GetFocusedTextBox() then
		toggleShown()
		return
	end
	if gp then return end
	local ctrl = UIS:IsKeyDown(Enum.KeyCode.LeftControl) or UIS:IsKeyDown(Enum.KeyCode.RightControl)
	if ctrl and shown and i.KeyCode == Enum.KeyCode.F then
		local inGame = activeEntry and state.page == activeEntry.name and shared.focusFind
		if not inGame then setPage("Home") end
		task.defer(function()
			if not alive then return end
			if inGame then shared.focusFind() else search:CaptureFocus() end
		end)
		return
	end
	if ctrl and shown and i.KeyCode == Enum.KeyCode.B then
		local toggle = header:FindFirstChild("ToggleNavigation")
		if toggle then toggle:SetAttribute("R3ST_Flip", (toggle:GetAttribute("R3ST_Flip") or 0) + 1) end
		return
	end
	if ctrl then return end
	-- Unload only while the Hub is on screen, and only on a second press: this key is
	-- also an ordinary game key, and one tap used to end every running feature.
	if shown and i.KeyCode == shared.keyCode(state.unloadKey) then
		if shared.unloadAt and os.clock() - shared.unloadAt < 2 then shared.closed(); destroy(true); return end
		shared.unloadAt = os.clock()
		setLaunchToast("Press " .. state.unloadKey .. " again to close the Hub and stop its features.", false)
	end
end)
do
	local navToggle =
		bareButton("menu", UDim2.fromOffset(16, 15))
	navToggle.Name = "ToggleNavigation"
	local menuIcon = navToggle:FindFirstChild("R3ST_Icon")
	if menuIcon and #menuIcon:GetChildren() == 0 then
		for _, offset in ipairs({ -5, 0, 5 }) do
			icon(navToggle, "minus", 20, C.dim,
				UDim2.new(0.5, 0, 0.5, offset), Vector2.new(0.5, 0.5))
		end
	end
	-- Reflow once per destination, then slide a fixed-width sidebar and clip mask.
	-- The old width tweens resized every mounted page on every animation frame.
	shared.homeLayout = function()
		local h = root.Size.Y.Offset
		featured.Visible = h >= 560
		featured.Size = UDim2.new(1, -48, 0, HERO_H)
		local top = featured.Visible and 164 + HERO_H + 14 or 160
		resultCount.Position = UDim2.fromOffset(24, top)
		allList.Position = UDim2.fromOffset(24, top + 30)
		allList.Size = UDim2.new(1, -40, 1, -(top + 30))
	end
	local navTicket = 0
	local lastW, lastH, lastHidden, lastMinimized
	local function layout(animate)
		-- Logical dimensions ignore the window's opening UIScale animation.
		local w, h = root.Size.X.Offset, root.Size.Y.Offset
		local hidden = state.navHidden == true or w < 720
		local mini = root:GetAttribute("R3ST_Minimized") == true
		if w == lastW and h == lastH and hidden == lastHidden and mini == lastMinimized then return end
		lastW, lastH, lastHidden, lastMinimized = w, h, hidden, mini
		local d = (animate and not state.reduceMotion and not mini) and MOTION.base or 0
		navTicket += 1
		local ticket = navTicket
		sidebar.Visible = not mini and (not hidden or d > 0)
		sidebar.Size = UDim2.new(0, SIDEBAR_W, 1, -(HEADER_H + 12))
		tween(sidebar, { Position = UDim2.fromOffset(hidden and -SIDEBAR_W - 4 or 12, HEADER_H) }, d)
		local left = hidden and 12 or (SIDEBAR_W + 24)
		local targetSize = UDim2.fromOffset(math.max(0, w - left - 12), math.max(0, h - HEADER_H - 12))
		if content.Size ~= targetSize then content.Size = targetSize end
		tween(contentViewport, { Position = UDim2.fromOffset(left, HEADER_H),
			Size = UDim2.new(1, -(left + 12), 1, -(HEADER_H + 12)) }, d)
		if hidden and d > 0 then
			task.delay(d, function()
				if alive and navTicket == ticket then sidebar.Visible = false end
			end)
		end
		iconColor(navToggle:FindFirstChild("R3ST_Icon"), hidden and C.accentText or C.dim)
		shared.homeLayout()
		search.Size = UDim2.new(1, -48, 0, 40)
		search.Position = UDim2.fromOffset(24, 64)
	end
	local function flip()
		state.navHidden = not (state.navHidden == true or root.Size.X.Offset < 720)
		saveConfig(true)
		layout(true)
	end
	connect(navToggle.Activated, flip)
	connect(navToggle:GetAttributeChangedSignal("R3ST_Flip"), flip)
	connect(navToggle:GetAttributeChangedSignal("R3ST_Layout"), function() layout(true) end)
	connect(root:GetPropertyChangedSignal("Size"), function() layout(false) end)
	layout(false)
end
-- The Hub runs only for people who allow logs (owner decision 2026-12-24). Until then a screen covers everything,
-- no module starts and nothing is uploaded. Without the reporter file there is nothing to allow, so nobody is locked out.
shared.waiting = {}
function shared.allowed()
	return not shared.errors or (shared.errors.shared() == true and shared.errors.asked())
end
function shared.whenAllowed(fn)
	if shared.allowed() then task.defer(fn) else table.insert(shared.waiting, fn) end
end
if not shared.allowed() then
	local gate = Instance.new("TextButton")
	gate.Name, gate.Text, gate.AutoButtonColor, gate.Modal = "R3ST_ErrorConsent", "", false, true
	gate.Size, gate.BackgroundColor3, gate.BackgroundTransparency, gate.BorderSizePixel = UDim2.fromScale(1, 1), C.bg, 0, 0
	gate.ZIndex, gate.Parent = 900, screen
	local view = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize
	local k = view and math.clamp(math.min(view.X / 820, view.Y / 500), 0.4, 1.4) or 1
	local function px(n) return math.round(n * k) end
	local panel = Instance.new("Frame")
	panel.Size, panel.AnchorPoint, panel.Position = UDim2.fromOffset(px(760), px(440)), Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
	panel.BackgroundTransparency, panel.ZIndex, panel.Parent = 1, 901, gate
	local function centred(text, y, height, size, color, bold)
		local item = label(panel, text, UDim2.new(1, 0, 0, px(height)), UDim2.fromOffset(0, px(y)), px(size), color, bold)
		item.TextXAlignment, item.TextWrapped = Enum.TextXAlignment.Center, true
	end
	icon(panel, "shield", px(64), C.accentText, UDim2.new(0.5, 0, 0, 0), Vector2.new(0.5, 0))
	centred("PRESS ALLOW TO USE R3ST HUB", 80, 52, 42, C.text, true)
	centred("The Hub sends its errors, how the game runs and which Hub buttons you use to the developer, so problems get fixed without asking you.",
		144, 56, 20, C.text)
	centred("Player names, IDs and folders are removed. You can turn this off in Settings, which closes the Hub.", 212, 44, 16, C.dim)
	local allow = primaryButton(panel, "ALLOW", UDim2.fromOffset(px(420), px(84)), UDim2.new(0.5, -px(210), 0, px(274)))
	allow.TextSize = px(36)
	local leave = button(panel, "Close the Hub", UDim2.fromOffset(px(180), px(32)), UDim2.new(0.5, -px(90), 0, px(384)))
	for _, item in ipairs(panel:GetChildren()) do UIKit.raise(item, 902) end
	connect(allow.Activated, function()
		if not gate.Parent then return end
		shared.errors.setShare(true)
		gate:Destroy()
		hubLog("info", "logs allowed")
		local start = shared.waiting
		shared.waiting = {}
		for _, fn in ipairs(start) do task.defer(fn) end
	end)
	connect(leave.Activated, function() destroy() end)
end
-- Straight to the game's page: Home and its covers are only built for people who open it.
setPage(activeEntry and activeEntry.name or state.page)
hubLog(
	"info",
	"boot place="
		.. tostring(game.PlaceId)
		.. " universe="
		.. tostring(game.GameId)
		.. " registry="
		.. tostring(registryCount)
		.. " matched="
		.. (activeEntry and activeEntry.name or "none")
)
if not activeEntry then
	hubLog(
		"warn",
		"no registry row for universe "
			.. tostring(game.GameId)
			.. " (place "
			.. tostring(game.PlaceId)
			.. "). If this is a VIP server of a supported game,"
			.. " that entry is missing its gameId."
	)
end
do
	local resident = type(G.Admin) == "table" and G.Admin._ready == true
	if handoffBoot then
		hubLog("info", "teleport handoff to " .. (activeEntry and activeEntry.id or "no registry row")
			.. "; admin autostart skipped: a handoff never starts admin.lua")
	elseif adminKicks and not resident then
		hubLog("info", "admin autostart skipped: Critical Strike kicks for admin.lua")
	end
	-- The game first, then one module a frame, so no single frame pays for all of them.
	-- One after the other also keeps them off each other's module lock.
	local order = { "anims", mountShaders and "shaders" or nil }
	if activeEntry then table.insert(order, 1, activeEntry.id) end
	-- Keep voice session keepalive available from the Hub even when Admin's
	-- own auto-start is switched off: if it was left on, start Admin for it.
	local keepVoice = false
	if not handoffBoot and not adminKicks then
		pcall(function()
			local raw = readfile("admin_settings.txt")
			for line in tostring(raw or ""):gmatch("[^\r\n]+") do
				if line == "voiceSessionOn=true" then keepVoice = true break end
			end
		end)
	end
	-- An Admin that already runs only gets its page back.
	if resident or keepVoice or (not handoffBoot and state.autoAdmin ~= false and not adminKicks) then
		order[#order + 1] = "admin"
	end
	local at = 0
	local function step(i)
		if not alive or i <= at or not order[i] then return end
		at = i
		task.delay(35, function() step(i + 1) end) -- one that never returns loses its lock after 30 s; then the others go on
		local ran, ok, err = pcall(hostMounts[order[i]], false)
		if not (ran and ok) then hubLog("warn", "autoload " .. order[i] .. " failed: " .. tostring(ran and err or ok)) end
		task.delay(0, function() step(i + 1) end)
	end
	shared.whenAllowed(function() step(1) end)
end
if navButtons["Admin"] then
	connect(navButtons["Admin"].Activated, openAdmin)
end
if navButtons["Anims"] then
	connect(navButtons["Anims"].Activated, function() mountAnims(false) end)
end
if navButtons["Shaders"] then
	connect(navButtons["Shaders"].Activated, function() mountShaders(false) end)
end
if mountActiveGame then
	connect(navButtons[activeEntry.name].Activated, function() mountActiveGame(false) end)
end
handoff.watch(game:GetService("Players").LocalPlayer, game:GetService("TeleportService"), connect, function(failed)
	if failed then setLaunchToast("Teleport failed — Hub reload stays armed", true)
	elseif saveQueued then saveConfig(true) end
end)
-- Runtime calls this only when the previous Hub's own destroy threw: end every module it
-- may have left running (registry + general rows) and any orphaned Hub GUI.
function scope.endPrior(why)
	hubLog("warn", "old Hub teardown failed (" .. tostring(why) .. "); ending its modules")
	local seen = {}
	for _, list in ipairs({ REGISTRY, GENERAL }) do
		for _, entry in ipairs(list) do
			local key = entry.gkey
			local handle = key and not seen[key] and G[key]
			seen[key or ""] = true
			if type(handle) == "table" and entry.id ~= "admin" then
				local fn = handle.destroy or handle.unload
				if type(fn) == "function" then
					local ok, err = pcall(fn)
					hubLog(ok and "info" or "warn", "ended prior " .. tostring(entry.name) .. (ok and "" or (": " .. tostring(err))))
				end
				if G[key] == handle then G[key] = nil end
			end
		end
	end
	if UIKit.sweepHubGuis then pcall(UIKit.sweepHubGuis, screen) end
end
-- Runs after every takeover: an old Hub whose screen:Destroy() threw leaves an orphaned
-- window. Hub screens are RBXH_<n> (pre-12-13 builds carry no tag); keep only ours.
function scope.afterTakeover()
	local Lighting = game:GetService("Lighting")
	for _, parent in ipairs({ core, CoreGui }) do
		for _, child in ipairs(parent and parent:GetChildren() or {}) do
			if child ~= screen and not (shared.corner and child == shared.corner.gui) and child:IsA("ScreenGui")
				and (child:GetAttribute("R3STHubScreen") ~= nil or child.Name:match("^RBXH_%d+$")) then
				local ok = pcall(function() child:Destroy() end)
				hubLog(ok and "info" or "warn", "removed orphaned Hub window " .. child.Name)
				local oldBlur = Lighting:FindFirstChild(child.Name .. "_Blur")
				if oldBlur then pcall(function() oldBlur:Destroy() end) end
			end
		end
	end
end
api.ready = true
task.spawn(shared.noteServer)
task.spawn(shared.watchReleases, api)
-- If the swap still fails, release gives the queued loader back to the resident Hub.
if state.teleportRecovery and armHandoff() then scope.own(handoff.release) end
if handoffBoot then
	setLaunchToast("Reloaded after teleport", false)
elseif state.seenBuild ~= BUILD_VERSION then
	if state.seenBuild ~= "" then setLaunchToast("Updated. See What's new in About.", false) end
	state.seenBuild = BUILD_VERSION
	saveConfig(true)
end
return api
end)
if not booted then
	pcall(writefile, "logs/r3st_reload.log", "FAILED Hub startup: " .. tostring(bootError) .. "\n")
	hubError("FAILED Hub startup: " .. tostring(bootError))
end
return booted
