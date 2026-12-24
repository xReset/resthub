-- R3ST Hub v2026-12-24.3 (2026-12-24)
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
local BUILD_VERSION = "2026-12-24.3"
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
local MarketplaceService = game:GetService("MarketplaceService")
local G = getgenv()
local alive = true
local connections = {}
local screen
local destroy
local saveQueued, saveGeneration = false, 0
local shared = { fallbacks = {} }
local favoritesMigrated = false
local rowRefresh = {} -- page name -> function, called when favorites change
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
		local handle = lastMounted and G[lastMounted.gkey]
		return { hub = BUILD_VERSION, module = lastMounted and lastMounted.id,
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
		pcall(shared.errors.log, "rbx_hub", level == "warn" and "WARN" or "INFO", message)
	end
	if Log then
		if level == "warn" and Log.warn then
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
C = (UIKit and UIKit.COL)
	or {
		bg = Color3.fromRGB(7, 7, 9), panel = Color3.fromRGB(13, 13, 16),
		raised = Color3.fromRGB(17, 17, 21), hover = Color3.fromRGB(24, 24, 29),
		line = Color3.fromRGB(42, 42, 50), text = Color3.fromRGB(240, 240, 245),
		dim = Color3.fromRGB(146, 146, 158), green = Color3.fromRGB(72, 205, 57),
		white = Color3.fromRGB(255, 255, 255), bad = Color3.fromRGB(255, 120, 120),
		faint = Color3.fromRGB(104, 104, 116), rowHover = Color3.fromRGB(31, 31, 37),
		card = Color3.fromRGB(17, 17, 21), row = Color3.fromRGB(24, 24, 29),
		lineSoft = Color3.fromRGB(30, 30, 36), lineStrong = Color3.fromRGB(80, 80, 96),
		good = Color3.fromRGB(72, 205, 57), warn = Color3.fromRGB(251, 191, 36),
		accent = Color3.fromRGB(84, 66, 196), accentHover = Color3.fromRGB(102, 84, 218),
		accentSoft = Color3.fromRGB(30, 24, 58), accentText = Color3.fromRGB(168, 152, 250),
	}
-- Older kits predate the accent tokens; derive them so the shell never indexes nil.
C.accent = C.accent or Color3.fromRGB(84, 66, 196)
C.accentHover = C.accentHover or Color3.fromRGB(102, 84, 218)
C.accentSoft = C.accentSoft or Color3.fromRGB(30, 24, 58)
C.accentText = C.accentText or Color3.fromRGB(168, 152, 250)
C.lineStrong = C.lineStrong or C.dim
C.warn = C.warn or Color3.fromRGB(251, 191, 36)
C.dawn = C.dawn or Color3.fromRGB(255, 160, 94)
local FONT = (UIKit and UIKit.FONT) or {
	bold = Enum.Font.GothamBold, semi = Enum.Font.GothamMedium, body = Enum.Font.Gotham,
	heavy = Enum.Font.GothamBlack, mono = Enum.Font.Code,
}
local SPACE = (UIKit and UIKit.SPACE) or { xs = 4, sm = 8, md = 12, lg = 16, xl = 24, xxl = 32 }
local MOTION = (UIKit and UIKit.MOTION)
	or { fast = 0.18, base = 0.30, slow = 0.42, spring = 0.48, exit = 0.16 }
local function tween(obj, props, dur, style)
	if UIKit and UIKit.tween then return UIKit.tween(obj, props, dur, style) end
	for k, v in pairs(props) do
		pcall(function() obj[k] = v end)
	end
	return nil
end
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
	still = function() return state.reduceMotion or (UIKit and UIKit.reduceMotion) end,
	delay = task.delay, cancel = task.cancel, enter = MOTION.fast, exit = MOTION.exit,
	paint = paintToast, done = function() launchToast.Visible = false end,
})
local setLaunchToast = toast.show
state = {
	favorites = {}, recent = {}, page = "Home", selectedGame = "Ghost Driver", windowX = 0,
	windowY = 0, windowW = 1180, windowH = 700, theme = "Midnight", blur = 5, autosave = true,
	autoOpen = true,
	autoAdmin = true, -- rejoin is automatic, so the ] bar comes back with the hub
	reduceMotion = false,
	teleportRecovery = false, -- opt-in: queue one Hub reload for match/server transfers
	navHidden = false, -- Ctrl+B or the header menu button slides the sidebar away
	hideKey = "RightShift", unloadKey = "K", -- KeyCode names; "" means no key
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
		desc = "Speed, teleport, players, camera and light for every game, plus the ] command bar.",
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
	if type(saved.selectedGame) == "string" then state.selectedGame = saved.selectedGame end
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
if favoritesMigrated then saveConfig(true) end
if UIKit then UIKit.reduceMotion = state.reduceMotion == true end
state.autoOpen = true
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
	connect(hit.MouseEnter, function()
		inside = true
		paint()
	end)
	connect(hit.MouseLeave, function()
		inside = false
		down = false
		paint()
	end)
	-- Native keyboard/gamepad selection receives the same feedback as hover.
	connect(hit.SelectionGained, function() focused = true; paint() end)
	connect(hit.SelectionLost, function() focused = false; down = false; paint() end)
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
	connect(hit.MouseLeave, function() press(false) end)
end
local function button(parent, text, size, pos)
	local b = mk("TextButton", {
		Size = size, Position = pos or UDim2.new(), BackgroundColor3 = C.panel, BorderSizePixel = 0,
		AutoButtonColor = false, Text = text, TextColor3 = C.text, Font = FONT.semi,
		TextSize = 14,
	}, parent)
	round(b, 8)
	stroke(b)
	UIKit.rim(b, 8, 0.8)
	interactive(b, b, "panel")
	return b
end
-- The one filled action per surface. Accent fill, white bold label.
local function primaryButton(parent, text, size, pos)
	local b = mk("TextButton", {
		Size = size, Position = pos or UDim2.new(), BackgroundColor3 = C.accent,
		BorderSizePixel = 0, AutoButtonColor = false, Text = text, TextColor3 = C.white,
		Font = FONT.bold, TextSize = 14,
	}, parent)
	round(b, 8)
	local edge = stroke(b)
	edge.Color = C.accent
	UIKit.rim(b, 8)
	interactive(b, b, function() return C.accent end, {
		hover = function() return C.accentHover end,
		edge = function() return C.accent end,
	})
	return b
end
-- A Blender icon by name. Animated ones run once when their page opens and on hover.
function shared.picture(parent, name, size, pos, anchor)
	local img = UIKit.sprite(parent, "icon:" .. name, { size = size, pos = pos, anchor = anchor })
	if img then
		shared.pictures = shared.pictures or setmetatable({}, { __mode = "k" })
		shared.pictures[img] = true
		img.Active = true
		connect(img.MouseEnter, function() UIKit.wink(img) end)
	end
	return img
end
function shared.winkIn(page)
	for img in pairs(shared.pictures or {}) do
		if img:IsDescendantOf(page) then UIKit.wink(img) end
	end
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
	round(box, 10)
	local edge = stroke(box)
	if opts and opts.edge then edge.Color = opts.edge() end
	UIKit.rim(box, 10, 0.55)
	if clickable then interactive(box, box, "raised", opts) end
	return box
end
local function pageHeader(parent, title, subtitle, compact)
	local inset = compact and SPACE.lg or SPACE.xl
	local top = compact and SPACE.sm or SPACE.xl
	local height = compact and 22 or 34
	local picture = not compact and shared.picture(parent, title:lower(), subtitle and 52 or 40,
		UDim2.fromOffset(inset, subtitle and top + 3 or top - 3))
	if picture then inset += subtitle and 66 or 52 end
	label(
		parent, title, UDim2.new(1, -2 * inset, 0, height), UDim2.fromOffset(inset, top),
		compact and 17 or 27,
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
	if not (UIKit and UIKit.icon) then return nil end
	return UIKit.icon(
		parent, name,
		{ size = size, color = col or C.dim, pos = pos, anchor = anchor }
	)
end
local function iconColor(box, col)
	if box and UIKit and UIKit.iconColor then UIKit.iconColor(box, col) end
end
local function iconSet(box, name, col)
	if box and UIKit and UIKit.iconSet then UIKit.iconSet(box, name, col) end
end
local function iconButton(parent, iconName, size, pos, col)
	local b = button(parent, "", size, pos)
	local px = math.max(12, math.min(size.X.Offset, size.Y.Offset) - 14)
	local ic = icon(b, iconName, px, col or C.dim, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	b:SetAttribute("R3ST_Icon", iconName)
	return b, ic
end
local W_DEFAULT, H_DEFAULT = 1180, 700
local MIN_W, MIN_H = 560, 400
local SIDEBAR_W, HEADER_H = 170, 64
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
if UIKit.art then
	-- Night sky behind the panels; panels let a little of it through.
	shared.veil = mk("ImageLabel", {
		Name = "R3ST_Veil", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0,
		Image = UIKit.art.ids.veil, ScaleType = Enum.ScaleType.Crop, ZIndex = 1,
	}, root)
	round(shared.veil, 14)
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
shared.logo = UIKit.sprite(header, "moon", { name = "R3ST_Logo", size = 42, pos = UDim2.fromOffset(54, 11), frame = 15 })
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
	UDim2.fromOffset(116, 34), UDim2.fromOffset(102, 15), 20, C.text, true)
brand.RichText = true
brand.Font = FONT.heavy
shared.versionLabel = label(header, "", UDim2.fromOffset(400, 18), UDim2.fromOffset(103, 42), 12, C.dim)
shared.versionLabel.Name = "R3ST_BuildLabel"
shared.versionLabel.Font = FONT.body
shared.versionLabel.TextTruncate = Enum.TextTruncate.AtEnd
shared.buildLabel = function()
	shared.versionLabel.Text = "Hub v" .. BUILD_VERSION
end
shared.buildLabel()
-- Game identity belongs to the sidebar and module header, not a second pill.
local minimize = iconButton(header, "minus", UDim2.fromOffset(36, 34), UDim2.new(1, -92, 0, 15))
local close, closeIcon =
	iconButton(header, "close", UDim2.fromOffset(36, 34), UDim2.new(1, -48, 0, 15))
-- Close is the only destructive header action; it warms on hover.
connect(close.MouseEnter, function() iconColor(closeIcon, C.bad) end)
connect(close.MouseLeave, function() iconColor(closeIcon, C.dim) end)
sidebar = mk("ScrollingFrame", {
	Position = UDim2.fromOffset(12, HEADER_H), Size = UDim2.new(0, SIDEBAR_W, 1, -(HEADER_H + 12)),
	BackgroundColor3 = C.panel, BorderSizePixel = 0, CanvasSize = UDim2.fromOffset(0, 510),
	Active = true, ScrollBarThickness = 2, ScrollingDirection = Enum.ScrollingDirection.Y,
	ScrollBarImageColor3 = C.lineStrong,
}, root)
round(sidebar, 12)
stroke(sidebar)
if shared.veil then sidebar.BackgroundTransparency = 0.35 end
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
pcall(function() stroke(content).BorderStrokePosition = Enum.BorderStrokePosition.Inner end) -- the viewport clips outside it
if shared.veil then content.BackgroundTransparency = 0.2 end
do
	local radius = (UIKit and UIKit.RADIUS) or { small = 6, card = 12 }
	local textSize = ((UIKit and UIKit.TYPE) or { body = 14 }).body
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
setPage = function(name)
	if not pages[name] then name = "Home" end
	local changed = state.page ~= name
	if name == "Home" and rowRefresh.Home then rowRefresh.Home() end
	-- Pages enter from the side of the nav they come from: down the list rises up.
	local from, to = navButtons[state.page], navButtons[name]
	local dir = (from and to and to.Position.Y.Offset < from.Position.Y.Offset) and -1 or 1
	state.page = name
	for k, p in pairs(pages) do
		local on = (k == name)
		if on and changed and UIKit and UIKit.pageIn then
			UIKit.pageIn(p, dir)
			-- One page motion keeps text sharp and avoids per-row layout callbacks.
		else
			p.Visible = on
		end
		if not on then p.Visible = false end
	end
	if changed then
		shared.winkIn(pages[name])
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
		local bar = glide:FindFirstChild("R3ST_GlideBar")
		if bar and changed then
			bar.Size = UDim2.new(0, 3, 0, 6)
			tween(bar, { Size = UDim2.new(0, 3, 0, 20) }, MOTION.spring, "spring")
		end
	end
	for k, b in pairs(navButtons) do
		local on = (k == name)
		tween(b, { BackgroundColor3 = on and C.accentSoft or C.panel,
			BackgroundTransparency = glide and 1 or 0 }, changed and MOTION.fast or 0)
		local lbl = navLabels[k]
		if lbl then
			tween(lbl, { TextColor3 = on and C.text or C.dim }, changed and MOTION.fast or 0)
			lbl.Font = on and FONT.bold or FONT.semi
		end
		if shared.navArt and shared.navArt[k] then
			tween(shared.navArt[k], { ImageTransparency = on and 0 or 0.38 }, changed and MOTION.fast or 0)
			if on and changed then UIKit.wink(shared.navArt[k]) end
		else
			iconColor(navIcons[k], on and C.accentText or C.dim)
		end
		local mark = b:FindFirstChild("R3ST_Active")
		if mark then
			mark.Size = UDim2.new(0, 3, 0, (on and not glide) and 18 or 0)
		end
		-- The sliding highlight is enough; icons stay at their final pixel size.
	end
	saveConfig()
end
local thumbCache = {}
local thumbInFlight = {}
local function applyThumbnail(imageObj, entry)
	if entry.gameId then
		imageObj.Image = "rbxthumb://type=GameIcon&id=" .. tostring(entry.gameId) .. "&w=150&h=150"
		return
	end
	local id = entry.placeId
	if not id then return end
	local cached = thumbCache[id]
	if cached then
		imageObj.Image = cached
		return
	end
	if cached == false then return end -- looked up already, nothing usable
	local waiters = thumbInFlight[id]
	if waiters then
		waiters[#waiters + 1] = imageObj
		return
	end
	thumbInFlight[id] = { imageObj }
	task.spawn(function()
		local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService, id)
		local asset = ok and type(info) == "table" and tonumber(info.IconImageAssetId)
		local value = (asset and asset > 0) and ("rbxassetid://" .. tostring(asset)) or false
		thumbCache[id] = value
		local list = thumbInFlight[id]
		thumbInFlight[id] = nil
		if not value or not list then return end
		for _, obj in ipairs(list) do
			if obj.Parent then obj.Image = value end
		end
	end)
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
		if shared.buildLabel then shared.buildLabel() end
		hubLog("warn", entry.file .. ": " .. tostring(err)); return false, err
	end
	if host and entry.gkey then
		lastMounted = { gkey = entry.gkey, name = entry.name, id = entry.id }
		mountedModules[entry.id] = lastMounted
	end
	if shared.buildLabel then shared.buildLabel() end
	hubLog("info", "module mounted " .. entry.file .. "; gameplay outcomes not verified")
	if entry.placeId then noteRecent(entry) end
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
	if entry.embed and pages[entry.name] then
		setPage(entry.name)
		return true
	end
	setLaunchToast("Loading " .. entry.name .. "...", false)
	local ok, err = runModule(entry, nil)
	if not ok then
		setLaunchToast(entry.name .. ": " .. tostring(err), true)
		return false
	end
	setLaunchToast(entry.name .. " opened in its own window — RightShift hides the hub", false)
	if rowRefresh.Recent then rowRefresh.Recent() end
	return true
end
local function tryLaunch(entry, feedbackBtn, feedbackIcon)
	state.selectedGame = entry.name
	saveConfig()
	if openGame(entry) or not entryMatches(entry) then return end
	if feedbackIcon and feedbackIcon.Parent then
		iconColor(feedbackIcon, C.bad)
		task.delay(0.8, function()
			if alive and feedbackIcon.Parent then
				iconColor(feedbackIcon, entryMatches(entry) and C.accentText or C.dim)
			end
		end)
	elseif feedbackBtn and feedbackBtn:IsA("GuiButton") then
		local old = feedbackBtn.Text
		feedbackBtn.Text = "Unavailable"
		task.delay(0.8, function()
			if alive and feedbackBtn.Parent then feedbackBtn.Text = old end
		end)
	end
end
-- Rows read as two lines: name over what it does, so the list is scannable
-- without hovering. Category and state sit right, actions at the far edge.
local ROW_H, ROW_STEP = 60, 66
local function makeGameRow(parent, entry, y, width)
	local ready = canLaunch(entry)
	local row = card(parent, UDim2.new(1, width or 0, 0, ROW_H), UDim2.fromOffset(0, y))
	if ready then row:FindFirstChildOfClass("UIStroke").Color = C.accent end
	local icon = mk("ImageLabel", {
		Size = UDim2.fromOffset(44, 44), Position = UDim2.fromOffset(8, 8),
		BackgroundColor3 = C.panel,
		BorderSizePixel = 0, ScaleType = Enum.ScaleType.Crop,
		ImageTransparency = ready and 0 or 0.35,
	}, row)
	round(icon, 9)
	applyThumbnail(icon, entry)
	local title =
		label(row, entry.name, UDim2.new(1, -340, 0, 22), UDim2.fromOffset(64, 9), 16, C.text, true)
	title.TextTruncate = Enum.TextTruncate.AtEnd
	local description = label(
		row,
		entry.desc or "",
		UDim2.new(1, -340, 0, 18), UDim2.fromOffset(64, 32), 13,
		C.dim
	)
	description.TextTruncate = Enum.TextTruncate.AtEnd
	description.Font = FONT.body
	local status = label(
		row,
		ready and "Supported here" or "Join to use",
		UDim2.fromOffset(104, 24), UDim2.new(1, -96, 0.5, 0), 13,
		ready and C.good or C.dim, ready
	)
	status.AnchorPoint = Vector2.new(1, 0.5)
	status.TextXAlignment = Enum.TextXAlignment.Right
	local category = mk("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -212, 0.5, 0),
		Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = C.row, BorderSizePixel = 0, Text = entry.cat or "",
		TextColor3 = C.dim, Font = FONT.semi, TextSize = 12,
	}, row)
	round(category, 13)
	local kind = shared.picture(category, (entry.cat or ""):lower(), 20, UDim2.new(0, -23, 0.5, 0), Vector2.new(0, 0.5))
	mk("UIPadding", { PaddingLeft = UDim.new(0, kind and 29 or 11), PaddingRight = UDim.new(0, 11) }, category)
	local function layoutRow()
		local w = row.AbsoluteSize.X
		category.Visible = w >= 640 and (entry.cat or "") ~= ""
		status.Visible = w >= 440
		local reserve = category.Visible and 336 or (status.Visible and 212 or 100)
		title.Size = UDim2.new(1, -(64 + reserve), 0, 22)
		description.Size = UDim2.new(1, -(64 + reserve), 0, 18)
	end
	connect(row:GetPropertyChangedSignal("AbsoluteSize"), layoutRow)
	layoutRow()
	local starred = state.favorites[entry.id] and true or false
	local fav, favIcon = iconButton(
		row,
		starred and "starOn" or "star",
		UDim2.fromOffset(38, 38), UDim2.new(1, -88, 0, 11),
		starred and C.warn or C.dim
	)
	UIKit.raise(fav, 3)
	local play, playIcon = iconButton(
		row,
		ready and "play" or "copy",
		UDim2.fromOffset(38, 38), UDim2.new(1, -46, 0, 11),
		ready and C.accentText or C.dim
	)
	UIKit.raise(play, 3)
	play:SetAttribute("R3ST_Label", ready and "Open" or "Copy game link")
	local rowHit = mk("TextButton", {
		Size = UDim2.new(1, -96, 1, 0), BackgroundTransparency = 1, BorderSizePixel = 0, Text = "",
		AutoButtonColor = false, ZIndex = 1,
	}, row)
	local function toggleFav()
		state.favorites[entry.id] = (not state.favorites[entry.id]) or nil
		local on = state.favorites[entry.id] and true or false
		if favIcon then
			iconSet(favIcon, on and "starOn" or "star", on and C.warn or C.dim)
		else
			fav.Text = ""
		end
		saveConfig(true)
		if rowRefresh.Favorites then rowRefresh.Favorites() end
		if rowRefresh.Home then rowRefresh.Home() end
	end
	connect(fav.Activated, toggleFav)
	local function launchFromRow() tryLaunch(entry, play, playIcon) end
	connect(play.Activated, launchFromRow)
	interactive(rowHit, row, "raised",
		ready and { edge = function() return C.accent end } or nil)
	connect(rowHit.Activated, launchFromRow)
	return row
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
		Size = UDim2.fromOffset(40, 40), Position = UDim2.fromOffset(16, 18),
		BackgroundColor3 = C.accentSoft, BorderSizePixel = 0,
	}, card)
	round(tile, 10)
	local art = ({ search = "find", starOn = "favorites", clock = "recent", info = "about" })[iconName or "info"]
	if art and shared.picture(tile, art, 60, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5)) then
		tile.BackgroundTransparency, tile.Position = 1, UDim2.fromOffset(18, 24)
	else
		icon(tile, iconName or "info", 20, C.accentText, UDim2.fromScale(0.5, 0.5),
			Vector2.new(0.5, 0.5))
	end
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
local HERO_H = 112
local featured = mk("Frame", {
	Name = "R3ST_Hero", Size = UDim2.new(1, -48, 0, HERO_H), Position = UDim2.fromOffset(24, 164),
	BackgroundTransparency = 1, BorderSizePixel = 0,
}, home)
local hero = mk("CanvasGroup", { Size = UDim2.new(1, 0, 0, HERO_H), BackgroundColor3 = C.bg, BorderSizePixel = 0 }, featured)
round(hero, 12)
stroke(hero)
if UIKit.art then
	shared.heroArt = mk("ImageLabel", {
		Name = "R3ST_HeroArt", ImageColor3 = Color3.fromRGB(225, 225, 235), Size = UDim2.new(1, 18, 1, 0), BackgroundTransparency = 1, BorderSizePixel = 0,
		Image = UIKit.art.ids.banner, ScaleType = Enum.ScaleType.Crop,
	}, hero)
end
do
	local tile = mk("ImageLabel", {
		Size = UDim2.fromOffset(72, 72), Position = UDim2.fromOffset(20, 20), BackgroundColor3 = C.row,
		BackgroundTransparency = activeEntry and 0 or 1, BorderSizePixel = 0, ScaleType = Enum.ScaleType.Crop,
		ZIndex = 2,
	}, hero)
	if activeEntry then
		round(tile, 14)
		stroke(tile).Color = C.accentText
		applyThumbnail(tile, activeEntry)
	else
		tile.ImageTransparency = 1
		if not shared.picture(tile, "games", 80, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5)) then
			icon(tile, "grid", 32, C.accentText, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
		end
	end
	local function line(text, y, h, size, color, bold)
		local t = label(hero, text, UDim2.new(0.62, -112, 0, h), UDim2.fromOffset(112, y), size, color, bold)
		t.TextTruncate, t.ZIndex = Enum.TextTruncate.AtEnd, 2
		return t
	end
	line(activeEntry and "Playing now" or "Nothing for this server", 19, 18, 13, activeEntry and C.dawn or C.dim, true)
	line(activeEntry and activeEntry.name or "Pick a game", 37, 30, 24, C.text, true).Font = FONT.heavy
	line(activeEntry and (activeEntry.desc or "Works in this server.") or "Copy a link below, join it, then load the Hub.",
		70, 20, 14, C.dim)
	if activeEntry then
		local open = primaryButton(hero, "Open", UDim2.fromOffset(120, 36), UDim2.new(1, -138, 1, -52))
		open.TextSize = 15
		UIKit.raise(open, 3)
		connect(open.Activated, function() openGame(activeEntry) end)
	end
end
local featuredScroll = mk("ScrollingFrame", {
	Position = UDim2.fromOffset(-6, HERO_H + 10), Size = UDim2.new(1, 6, 0, 102),
	BackgroundTransparency = 1,
	BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = C.lineStrong,
	ScrollingDirection = Enum.ScrollingDirection.X, Active = true, CanvasSize = UDim2.new(),
}, featured)
local function makeFeaturedCard(parent, entry, index)
	local x = 6 + (index - 1) * 150
	local ready = canLaunch(entry)
	local card = card(parent, UDim2.fromOffset(142, 96), UDim2.fromOffset(x, 1), true)
	local thumb = mk("ImageLabel", {
		Size = UDim2.new(1, 0, 0, 70), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Crop,
		ImageTransparency = ready and 0 or 0.35,
	}, card)
	applyThumbnail(thumb, entry)
	-- Scrim: fades the art into the card so the title never sits on a hard seam.
	local scrim = mk("Frame", {
		Size = UDim2.new(1, 0, 0, 30), Position = UDim2.fromOffset(0, 41),
		BackgroundColor3 = C.raised, BorderSizePixel = 0,
	}, card)
	mk("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new(1, 0),
	}, scrim)
	local name =
		label(card, entry.name, UDim2.new(1, -16, 0, 22), UDim2.new(0, 8, 1, -25), 14, C.text, true)
	name.TextTruncate = Enum.TextTruncate.AtEnd
	name.Active = false
	local badge = mk("TextLabel", {
		Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -32, 0, 6),
		BackgroundColor3 = ready and C.accent or Color3.new(),
		BackgroundTransparency = ready and 0 or 0.35, Text = "",
		TextColor3 = C.white,
		Font = FONT.bold, TextSize = 12,
	}, card)
	round(badge, 13)
	badge.Active = false
	local badgeIcon = icon(
		badge,
		ready and "play" or "dash",
		12, C.white, UDim2.fromScale(0.5, 0.5),
		Vector2.new(0.5, 0.5)
	)
	if badgeIcon then UIKit.raise(badgeIcon, 3) end
	connect(card.Activated, function() tryLaunch(entry, card, badgeIcon) end)
	return card
end
local function refreshSession()
	for _, child in ipairs(featuredScroll:GetChildren()) do
		child:Destroy()
	end
	pruneConnections()
	local order, seen = {}, {}
	local function push(entry)
		if entry and not seen[entry.id] and #order < 6 then
			seen[entry.id] = true
			order[#order + 1] = entry
		end
	end
	if activeEntry then seen[activeEntry.id] = true end -- already the hero above
	for _, entry in ipairs(REGISTRY) do
		if state.favorites[entry.id] then push(entry) end
	end
	for _, id in ipairs(state.recent) do
		push(entryById[id])
	end
	for i, entry in ipairs(order) do
		makeFeaturedCard(featuredScroll, entry, i)
	end
	featuredScroll.CanvasSize = UDim2.fromOffset(6 + #order * 150, 0)
	-- No starred or recent game needs no shelf: give the space to the list.
	shared.shelf = #order > 0
	if shared.homeLayout then shared.homeLayout() end
end
rowRefresh.Home = refreshSession
refreshSession()
local resultCount = label(
	home,
	"All games · " .. tostring(registryCount),
	UDim2.fromOffset(320, 24), UDim2.fromOffset(24, 366), 15, C.text,
	true
)
local allList = scrollList(home, UDim2.fromOffset(24, 396), UDim2.new(1, -48, 1, -420))
local gameRows = {}
-- Games playable in this server float to the top; the rest keep registry order.
local homeOrder = {}
for _, entry in ipairs(REGISTRY) do
	if canLaunch(entry) then homeOrder[#homeOrder + 1] = entry end
end
for _, entry in ipairs(REGISTRY) do
	if not canLaunch(entry) then homeOrder[#homeOrder + 1] = entry end
end
for _, entry in ipairs(homeOrder) do
	gameRows[entry.name] = makeGameRow(allList, entry, 0, -8)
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
	local y, shown = 0, 0
	homeFilter.first = nil
	for _, entry in ipairs(homeOrder) do
		local row = gameRows[entry.name]
		local hit = (homeFilter.cat == "All" or entry.cat == homeFilter.cat) and (q == ""
			or string.find(string.lower(entry.name), q, 1, true) ~= nil
			or string.find(string.lower(entry.cat or ""), q, 1, true) ~= nil
			or string.find(string.lower(entry.desc or ""), q, 1, true) ~= nil)
		row.Visible = hit
		if hit then
			homeFilter.first = homeFilter.first or entry
			row.Position = UDim2.fromOffset(0, y)
			y += ROW_STEP
			shown += 1
		end
	end
	noResults.Visible = shown == 0
	allList.CanvasSize = UDim2.fromOffset(0, shown == 0 and 160 or y)
	local scope = homeFilter.cat == "All" and "All games" or homeFilter.cat
	resultCount.Text = (shown == registryCount) and (scope .. " · " .. tostring(shown))
		or (scope .. " · " .. tostring(shown) .. " of " .. tostring(registryCount))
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
			tween(chip, { BackgroundColor3 = on and C.accent or C.card,
				TextColor3 = on and C.white or C.dim }, MOTION.fast)
			chip:SetAttribute("R3ST_Selected", on)
			chip:FindFirstChildOfClass("UIStroke").Color = on and C.accent or C.line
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
		local kind = shared.picture(chip, name:lower(), 22, UDim2.new(0, -26, 0.5, 0), Vector2.new(0, 0.5))
		if kind then
			kind.Active = false
		end
		mk("UIPadding", { PaddingLeft = UDim.new(0, kind and 34 or 14), PaddingRight = UDim.new(0, 14) }, chip)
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
refreshHomeList()
connect(search:GetPropertyChangedSignal("Text"), refreshHomeList)
-- Enter launches the top match, so search works as a quick launcher.
connect(search.FocusLost, function(enter)
	if enter and search.Text ~= "" and homeFilter.first then
		tryLaunch(homeFilter.first)
	end
end)
local favPage = newPage("Favorites")
pageHeader(favPage, "Favorites", "Starred games, saved in the hub config.")
local favList = scrollList(favPage, UDim2.fromOffset(24, 96), UDim2.new(1, -48, 1, -120))
rowRefresh.Favorites = function()
	for _, child in ipairs(favList:GetChildren()) do
		child:Destroy()
	end
	pruneConnections()
	local y = 0
	for _, entry in ipairs(REGISTRY) do
		if state.favorites[entry.id] then
			makeGameRow(favList, entry, y, -8)
			y += ROW_STEP
		end
	end
	if y == 0 then
		emptyState(
			favList, "Nothing starred yet",
			"Star games on Home to keep them close.",
			"starOn", { label = "Browse games", run = function() setPage("Home") end }
		)
		y = 160
	end
	favList.CanvasSize = UDim2.fromOffset(0, y)
end
rowRefresh.Favorites()
local recentPage = newPage("Recent")
pageHeader(recentPage, "Recent", "Last 8 successfully loaded modules, newest first.")
local recentList = scrollList(recentPage, UDim2.fromOffset(24, 96), UDim2.new(1, -48, 1, -160))
local function refreshRecent()
	for _, child in ipairs(recentList:GetChildren()) do
		child:Destroy()
	end
	pruneConnections()
	local y = 0
	for _, id in ipairs(state.recent) do
		local entry = entryById[id]
		if entry then
			makeGameRow(recentList, entry, y, -8)
			y += ROW_STEP
		end
	end
	if y == 0 then
		emptyState(
			recentList, "No launches recorded",
			"Modules appear here after they load successfully.",
			"clock", { label = "Browse games", run = function() setPage("Home") end }
		)
		y = 160
	end
	recentList.CanvasSize = UDim2.fromOffset(0, y)
end
refreshRecent()
rowRefresh.Recent = refreshRecent
local clearRecent =
	button(recentPage, "Clear history", UDim2.fromOffset(160, 34), UDim2.new(0, 24, 1, -52))
connect(clearRecent.Activated, function()
	state.recent = {}
	saveConfig(true)
	refreshRecent()
end)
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
				local found = UIKit.shells and UIKit.shells[child]
				if found then return found end
			end
			return nil
		end
		local find = field(p, "R3ST_Find", "Find a setting (Ctrl+F)", UDim2.fromOffset(240, 28),
			UDim2.new(1, -434, 0, 9))
		local results = card(p, UDim2.fromOffset(330, 40), UDim2.new(1, -524, 0, 42))
		results.Name, results.Visible = "R3ST_FindResults", false
		local setups = button(p, "Setups", UDim2.fromOffset(84, 28), UDim2.new(1, -186, 0, 9))
		setups.Name, setups.TextSize = "R3ST_Setups", 13
		local panel = card(p, UDim2.fromOffset(380, 330), UDim2.new(1, -482, 0, 42))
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
	local reload = button(p, "Reload", UDim2.fromOffset(84, 28), UDim2.new(1, -96, 0, 9))
	reload.TextSize = 13
	reload.Name = "R3ST_Reload_" .. tostring(entry.id)
	reload:SetAttribute("R3ST_Reload", tostring(entry.id))
	if entry.placeId then shared.moduleTools(p, entry) end
	local host, ancestryConnection
	local function ensureHost()
		if host and host.Parent == p then return host end
		local rebuild = host ~= nil
		host = mk("Frame", {
			Name = "R3ST_Host_" .. tostring(entry.id), Position = UDim2.fromOffset(8, 46),
			Size = UDim2.new(1, -16, 1, -54), BackgroundTransparency = 1, BorderSizePixel = 0,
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
	local function mount(force)
		-- A module that unloaded itself is mounted again instead of leaving an empty page.
		if mountedModules[entry.id] and G[entry.gkey] ~= nil and not force then return true end
		-- Anims and Admin outlive the Hub. After an update the old copy must not be adopted again.
		local resident = G[entry.gkey]
		if not force and type(resident) == "table" and resident.build and type(resident.mount) == "function" then
			local _, _, _, source = Runtime.resolve(entry.file, readfile, loadstring)
			force = type(source) == "string" and not source:find(tostring(resident.build), 1, true)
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
			if rowRefresh.Recent then rowRefresh.Recent() end
		else
			status.Text = tostring(err)
			status.TextColor3 = C.bad
			status.Visible = true
			-- Preserve a working panel after a compile/preflight failure.
			if #ensureHost():GetChildren() == 0 then
				emptyState(ensureHost(), "Could not load " .. entry.file, tostring(err))
			end
		end
		return ok, err
	end
	connect(reload.Activated, function() shared.reloadLatest(reload) end)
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
if activeEntry and activeEntry.embed then
	local _, mount = makeHostPage(
		activeEntry.name, activeEntry,
		"This place matches " .. activeEntry.name .. " — its controls render inside the hub."
	)
	mountActiveGame = mount
elseif activeEntry then
	local p = newPage(activeEntry.name)
	pageHeader(p, activeEntry.name, activeEntry.desc)
	local note = label(
		p,
		"Not yet ported to the hub host — "
			.. activeEntry.file
			.. " opens its own window. Closing the hub does not close it.",
		UDim2.new(1, -48, 0, 40), UDim2.fromOffset(24, 92), 13,
		C.dim
	)
	note.TextWrapped = true
	local st = label(p, "", UDim2.new(1, -48, 0, 20), UDim2.fromOffset(24, 190), 13, C.dim)
	local go =
		button(p, "Open " .. activeEntry.name, UDim2.fromOffset(200, 38), UDim2.fromOffset(24, 142))
	local reload = button(p, "Reload module", UDim2.fromOffset(130, 24), UDim2.new(1, -146, 0, 10))
	reload.Name = "R3ST_Reload_" .. tostring(activeEntry.id)
	reload:SetAttribute("R3ST_Reload", tostring(activeEntry.id))
	reload.Text = "Reload"
	local function launch()
		local ok, err = runModule(activeEntry, nil)
		st.Text = ok and (activeEntry.file .. " loaded") or tostring(err)
		st.TextColor3 = ok and C.good or C.bad
		if ok and rowRefresh.Recent then rowRefresh.Recent() end
	end
	connect(go.Activated, launch)
	connect(reload.Activated, function() shared.reloadLatest(reload) end)
end
local animsEntry = GENERAL[1]
local _, mountAnims = makeHostPage(
	"Anims", animsEntry,
	"Animation packs from the M7 capture. Backend unchanged; frontend is the hub's."
)
local adminEntry = GENERAL[2]
local _, mountAdmin = makeHostPage("Admin", adminEntry, adminEntry.desc)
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
local function applyTheme(name)
	-- RGB ladders: bg, panel, raised, row, line, rowHover, lineSoft, lineStrong.
	-- Midnight is the kit's own night blue; Slate leans blue; Carbon is neutral.
	local LADDERS = {
		Midnight = { { 10, 11, 22 }, { 17, 18, 34 }, { 26, 28, 50 }, { 37, 40, 68 }, { 51, 55, 90 },
			{ 49, 53, 88 }, { 36, 39, 64 }, { 96, 104, 160 } },
		Slate = { { 16, 19, 26 }, { 24, 28, 38 }, { 33, 38, 51 }, { 44, 50, 66 }, { 60, 68, 88 },
			{ 56, 64, 83 }, { 42, 48, 63 }, { 98, 108, 136 } },
		Carbon = { { 10, 10, 10 }, { 19, 19, 19 }, { 28, 28, 28 }, { 39, 39, 39 }, { 54, 54, 54 },
			{ 51, 51, 51 }, { 37, 37, 37 }, { 92, 92, 92 } },
	}
	local ladder = LADDERS[name]
	if not ladder then
		name = "Midnight"
		ladder = LADDERS.Midnight
	end
	local function rgb(t) return Color3.fromRGB(t[1], t[2], t[3]) end
	local old, nextPalette = {}, {}
	for k, v in pairs(C) do
		old[k] = v
		nextPalette[k] = v
	end
	for i, k in ipairs({ "bg", "panel", "raised", "row", "line", "rowHover", "lineSoft",
		"lineStrong" }) do
		nextPalette[k] = rgb(ladder[i])
	end
	nextPalette.card = nextPalette.raised
	nextPalette.hover = nextPalette.row
	for _, obj in ipairs(root:GetDescendants()) do
		for _, prop in ipairs({
			"BackgroundColor3", "TextColor3", "PlaceholderColor3", "ImageColor3",
			"ScrollBarImageColor3",
			"Color",
		}) do
			local ok, value = pcall(function() return obj[prop] end)
			if ok and typeof(value) == "Color3" then
				for _, key in ipairs({
					"bg", "panel", "raised", "card", "row", "line", "lineSoft", "hover", "rowHover",
					"lineStrong",
				}) do
					if old[key] == value then
						obj[prop] = nextPalette[key]
						break
					end
				end
			end
		end
	end
	for k, v in pairs(nextPalette) do
		C[k] = v
	end
	root.BackgroundColor3 = C.bg
	if shared.veil then shared.veil.ImageTransparency = ({ Midnight = 0.15, Slate = 0.7, Carbon = 1 })[name] end
	state.theme = name
end
if UIKit then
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
			desc = "Errors and a log of what the Hub does go to the developer while you play. Names, IDs and folders are removed. Needed to use the Hub: turning it off closes it.",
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
else
	emptyState(settingsScroll, "UI kit unavailable", "Restore r3st_ui.lua to edit hub settings.")
	settingsScroll.CanvasSize = UDim2.fromOffset(0, 100)
end
local about = newPage("About")
pageHeader(about, "About")
local aboutBody =
	scrollList(about, UDim2.fromOffset(SPACE.xl, 72), UDim2.new(1, -2 * SPACE.xl, 1, -96))
do
	local facts = {
		{ "Hub build", BUILD_VERSION },
		{ "This game", activeEntry and activeEntry.name or "Not supported yet" },
		{ "Library", tostring(registryCount) .. " games, plus Admin and Anims" },
		{ "Log folder", "workspace/logs" },
	}
	-- Newest first; keep it to what a player would notice.
	local news = {
		"A new look: moonlit colors, carved icons that move, and switches that are little moons.",
		"Reload now loads the newest version of the whole Hub.",
		"Find any setting in a game: press Ctrl+F on its page.",
		"Setups: save how a game is set up, switch back, or send it to a friend as a code.",
		"Choose your own show/hide key. Closing the Hub by key now takes two presses.",
		"Long descriptions can be read in full, and every game says plainly what it does.",
	}
	label(aboutBody, "What's new", UDim2.new(1, -8, 0, 24), UDim2.new(), 16, C.text, true).Name = "R3ST_News"
	local y = 30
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
	local note = mk("TextBox", {
		Name = "R3ST_ReportNote", Size = UDim2.new(1, -8, 0, 32), Position = UDim2.fromOffset(0, y + 8),
		BackgroundColor3 = C.panel, BorderSizePixel = 0, Text = "", TextColor3 = C.text,
		PlaceholderText = "What went wrong? (optional)", PlaceholderColor3 = C.dim, Font = FONT.semi, TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false, ClipsDescendants = true,
	}, aboutBody)
	round(note, 8)
	stroke(note)
	mk("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, note)
	local send = primaryButton(aboutBody, "Report a problem", UDim2.fromOffset(200, 32), UDim2.fromOffset(0, y + 48))
	local result = label(
		aboutBody,
		"Sends your text, this session's errors, recent Hub log lines, build and game. Names, IDs and folders are removed.",
		UDim2.new(1, -8, 0, 30), UDim2.fromOffset(0, y + 86), 12,
		C.dim
	)
	result.TextWrapped = true
	local sending = false
	connect(send.Activated, function()
		if sending then return end
		sending = true
		result.Text = "Sending..."
		task.spawn(function()
			local ok, sent, message = pcall(G[GKEY].report, note.Text)
			sending = false
			if not alive then return end
			result.Text = (ok and sent) and "Sent. Thank you." or ("Not sent: " .. tostring(ok and message or sent))
			if ok and sent then note.Text = "" end
		end)
	end)
	y += 40
	local capture = button(aboutBody, "Capture frames (30s)", UDim2.fromOffset(200, 30), UDim2.fromOffset(0, y + 100))
	local stop = button(aboutBody, "Stop capture", UDim2.fromOffset(140, 30), UDim2.fromOffset(210, y + 100))
	connect(capture.Activated, function()
		local ok, message = profiler.start("manual", 30, { page = state.page, shown = screen.Enabled })
		result.Text = (ok and "" or "Blocked: ") .. message .. "; logs/r3st_perf_manual.json"
	end)
	connect(stop.Activated, function() profiler.stop(); result.Text = profiler.status() end)
	label(aboutBody, "Opt-in frame timing only. No game actions; compare the same scene and settings.",
		UDim2.new(1, -8, 0, 30), UDim2.fromOffset(0, y + 138), 12, C.dim)
	aboutBody.CanvasSize = UDim2.fromOffset(0, y + 184)
end
do
	-- Each group opens with a small-caps heading instead of a bare rule, so the
	-- sidebar reads as Playing / Library / Tools / Hub at a glance.
	if activeEntry then
		navOrder[#navOrder + 1] = { "", "-", "PLAYING" }
		navOrder[#navOrder + 1] = { "dot", activeEntry.name }
	end
	for _, group in ipairs({
		{ "LIBRARY", { "home", "Home" }, { "starOn", "Favorites" }, { "clock", "Recent" } },
		{ "TOOLS", { "terminal", "Admin" }, { "anims", "Anims" } },
		{ "HUB", { "gear", "Settings" }, { "info", "About" } },
	}) do
		navOrder[#navOrder + 1] = { "", "-", group[1] }
		for i = 2, #group do
			navOrder[#navOrder + 1] = group[i]
		end
	end
	local y = 6
	local glide = mk("Frame", {
		Name = "R3ST_NavGlide", Size = UDim2.new(1, -18, 0, 40), Position = UDim2.fromOffset(9, 0),
		BackgroundColor3 = C.accentSoft, BorderSizePixel = 0, Visible = false, ZIndex = 1,
	}, sidebar)
	round(glide, 9)
	round(mk("Frame", {
		Name = "R3ST_GlideBar", BackgroundColor3 = C.accent, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(0, 3, 0, 20), ZIndex = 1,
	}, glide), 2)
	for _, item in ipairs(navOrder) do
		if item[2] == "-" then
			local heading = label(sidebar, item[3] or "", UDim2.new(1, -40, 0, 16),
				UDim2.fromOffset(20, y + 12), 11, C.faint, true)
			heading.Name = "R3ST_NavHeading"
			y += 34
		else
			local b = mk("TextButton", {
				Size = UDim2.new(1, -18, 0, 40), Position = UDim2.fromOffset(9, y),
				BackgroundColor3 = C.panel,
				BorderSizePixel = 0, Text = "", TextColor3 = C.dim, Font = FONT.semi,
				TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left, AutoButtonColor = false,
			}, sidebar)
			round(b, 9)
			local navIcon
			if activeEntry and item[2] == activeEntry.name then
				local art = mk("ImageLabel", { Name = "R3ST_GameIcon", Size = UDim2.fromOffset(22, 22),
					Position = UDim2.new(0, 9, 0.5, 0), AnchorPoint = Vector2.new(0, 0.5),
					BackgroundColor3 = C.row, BorderSizePixel = 0, ScaleType = Enum.ScaleType.Crop }, b)
				round(art, 6)
				applyThumbnail(art, activeEntry)
			else
				local art = UIKit.sprite(b, "icon:" .. item[2]:lower(), { name = "R3ST_Icon", size = 28,
					pos = UDim2.new(0, 6, 0.5, 0), anchor = Vector2.new(0, 0.5) })
				if art then
					shared.navArt = shared.navArt or {}
					shared.navArt[item[2]] = art
					connect(b.MouseEnter, function()
						UIKit.wink(art)
						tween(art, { ImageTransparency = 0 }, MOTION.fast)
					end)
					connect(b.MouseLeave, function()
						tween(art, { ImageTransparency = state.page == item[2] and 0 or 0.38 }, MOTION.fast)
					end)
				else
					navIcon = icon(b, item[1], 17, C.dim, UDim2.new(0, 12, 0.5, 0), Vector2.new(0, 0.5))
				end
			end
			local navText =
				label(b, item[2], UDim2.new(1, -48, 1, 0), UDim2.fromOffset(41, 0), 15, C.dim)
			navText.TextYAlignment = Enum.TextYAlignment.Center
			navText.TextTruncate = Enum.TextTruncate.AtEnd
			navText.Active = false
			b:SetAttribute("R3ST_Nav", item[2])
			navLabels[item[2]] = navText
			navIcons[item[2]] = navIcon
			mk("Frame", {
				Name = "R3ST_Active", BackgroundColor3 = C.accent, BorderSizePixel = 0,
				AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, -6, 0.5, 0),
				Size = UDim2.new(0, 3, 0, 0),
			}, b)
			round(b:FindFirstChild("R3ST_Active"), 2)
			interactive(b, b, function() return state.page == item[2] and C.accentSoft or C.panel end, {
				hover = function() return state.page == item[2] and C.accentSoft or C.row end,
				edge = function() return C.line end,
			})
			navButtons[item[2]] = b
			connect(b.Activated, function() setPage(item[2]) end)
			y += 44
		end
	end
	mk("Frame", {
		Size = UDim2.new(1, -24, 0, 1), Position = UDim2.fromOffset(SPACE.md, y + SPACE.md),
		BackgroundColor3 = C.lineSoft, BorderSizePixel = 0,
	}, sidebar)
	local dot = mk("Frame", {
		Size = UDim2.fromOffset(8, 8), Position = UDim2.fromOffset(20, y + 34),
		BackgroundColor3 = activeEntry and C.good or C.faint, BorderSizePixel = 0,
	}, sidebar)
	round(dot, 4)
	label(
		sidebar,
		activeEntry and "Ready in this game" or "Game not supported",
		UDim2.fromOffset(130, 18), UDim2.fromOffset(36, y + 29), 13,
		activeEntry and C.good or C.dim, true
	)
	-- Shortcut legend: the hub's hotkeys are otherwise invisible.
	local keys = label(
		sidebar,
		"",
		UDim2.fromOffset(140, 50), UDim2.fromOffset(20, y + 54), 12,
		C.dim
	)
	keys.TextYAlignment = Enum.TextYAlignment.Top
	keys.LineHeight = 1.15
	keys.Name = "R3ST_KeyLegend"
	shared.paintKeys = function()
		keys.Text = "Ctrl+B  sidebar\nCtrl+F  search\n" .. (state.hideKey == "RightShift" and "RShift" or state.hideKey) .. "  hide hub"
	end
	shared.paintKeys()
	label(
		sidebar,
		"build " .. BUILD_VERSION,
		UDim2.fromOffset(140, 16), UDim2.fromOffset(20, y + 110), 11,
		C.faint or C.dim
	).Font = FONT.mono
	sidebar.CanvasSize = UDim2.fromOffset(0, y + 136)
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
-- Reload button: the whole Hub at its newest version. A PC with the Hub in Potassium's
-- Explorer folder runs those files. Everyone else gets the latest public release; the
-- loader verifies it before it replaces anything, and this Hub stays if it cannot.
local LOADER_URL = "https://raw.githubusercontent.com/xReset/resthub/main/loader.lua"
function shared.reloadLatest(source)
	if shared.reloading then return end
	shared.reloading = true
	if source then source.Text = "Loading..." end
	task.spawn(function()
		local before, result = G[GKEY], nil
		local own = pcall(readfile, "../scripts/hub.lua")
		if own or type(httpget) ~= "function" then
			result = reloadHub()
		else
			local ok, why = pcall(function() assert(loadstring(httpget(LOADER_URL), "=resthub"))() end)
			if ok and G[GKEY] ~= before then
				result = reloadResult("OK hub ready build " .. tostring(G[GKEY] and G[GKEY].build) .. " from the public release")
			else
				hubLog("warn", "public release not loaded: " .. tostring(why))
				result = reloadHub()
			end
		end
		shared.reloading = false
		local now = G[GKEY]
		if now and now ~= before and now.notify then
			now.notify(now.build == BUILD_VERSION and "Reloaded. You have the newest version."
				or ("Updated to " .. tostring(now.build)), false)
		elseif alive then
			if source and source.Parent then source.Text = "Reload" end
			setLaunchToast("Reload failed: " .. tostring(result):gsub("^FAILED ", ""), true)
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
		contract = SHELL_CONTRACT, kitContract = UIKit and tostring(UIKit.SHELL_CONTRACT) or nil,
		kitVersion = UIKit and tostring(UIKit.VERSION) or nil, build = BUILD_VERSION, alive = alive, session = sessionId,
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
	report = function(note)
		if not shared.errors then return false, "r3st_errors.lua is missing" end
		return shared.errors.report(note)
	end,
	errors = function() return shared.errors and shared.errors.status() end, profile = profiler,
	notify = setLaunchToast,
	open = function(name)
		toggleShown(true)
		setPage(name)
	end,
	reloadLatest = shared.reloadLatest, updateReady = function(release)
		-- Called by the public loader when a newer release appears while playing.
		if not alive or shared.updateShown == release then return end
		shared.updateShown = release
		for _, record in pairs(hostPages) do
			record.reload.Text, record.reload.TextColor3 = "Update", C.accentText
		end
		setLaunchToast("A new version is ready. Press Update on the game page.", false)
	end, handoff = function() return handoff.status(state.teleportRecovery) end,
}
if UIKit and UIKit.resizeGrip then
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
		local duration = (state.reduceMotion or (UIKit and UIKit.reduceMotion)) and 0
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
connect(close.Activated, function() destroy(true) end)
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
	if not minimized and UIKit then UIKit.pageIn(content, 1, UDim2.fromScale(1, 0)) end
end)
local dragging, dragStart, startPos = false, nil, nil
connect(header.InputBegan, function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 then
		if UIKit then UIKit.cancelMotion(root, "Position") end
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
		if shared.unloadAt and os.clock() - shared.unloadAt < 2 then destroy(true); return end
		shared.unloadAt = os.clock()
		setLaunchToast("Press " .. state.unloadKey .. " again to close the Hub and stop its features.", false)
	end
end)
do
	local navToggle =
		iconButton(header, "menu", UDim2.fromOffset(36, 34), UDim2.fromOffset(14, 15))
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
		featuredScroll.Visible = shared.shelf and h >= 640
		featured.Size = UDim2.new(1, -48, 0, featuredScroll.Visible and HERO_H + 112 or HERO_H)
		local top = featured.Visible and 164 + featured.Size.Y.Offset + 12 or 164
		resultCount.Position = UDim2.fromOffset(24, top)
		allList.Position = UDim2.fromOffset(24, top + 30)
		allList.Size = UDim2.new(1, -48, 1, -(top + 54))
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
	centred("The Hub sends its errors and a log of what it does to the developer, so problems get fixed without asking you.",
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
applyTheme(state.theme)
setPage(state.page)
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
if state.autoOpen or handoffBoot then
	shared.whenAllowed(function()
		if not alive then return end
		if activeEntry and activeEntry.embed and mountActiveGame then setPage(activeEntry.name) end
		for id, mount in pairs(hostMounts) do
			local ok, err = true, nil
			if id ~= "admin" then ok, err = mount(false) end -- Admin has its own switch, below
			if not ok then
				hubLog("warn", "autoload " .. tostring(id) .. " failed: " .. tostring(err))
			end
		end
		if activeEntry and not activeEntry.embed then runModule(activeEntry, nil) end
	end)
end
if handoffBoot and activeEntry then state.selectedGame = activeEntry.name end
do
	local resident = type(G.Admin) == "table" and G.Admin._ready == true
	if handoffBoot then
		hubLog("info", "teleport handoff to " .. (activeEntry and activeEntry.id or "no registry row")
			.. "; admin autostart skipped: a handoff never starts admin.lua")
	elseif adminKicks and not resident then
		hubLog("info", "admin autostart skipped: Critical Strike kicks for admin.lua")
	end
	-- A copy that already runs only gets its page back.
	if resident or (not handoffBoot and state.autoAdmin ~= false and not adminKicks) then
		shared.whenAllowed(function()
			if not alive then return end
			local ok, err = mountAdmin(false)
			if not ok then hubLog("warn", "admin autostart failed: " .. tostring(err)) end
		end)
	end
end
if navButtons["Admin"] then
	connect(navButtons["Admin"].Activated, openAdmin)
end
if navButtons["Anims"] then
	connect(navButtons["Anims"].Activated, function() mountAnims(false) end)
end
if activeEntry and activeEntry.embed and navButtons[activeEntry.name] and mountActiveGame then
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
	if UIKit and UIKit.sweepHubGuis then pcall(UIKit.sweepHubGuis, screen) end
end
-- Runs after every takeover: an old Hub whose screen:Destroy() threw leaves an orphaned
-- window. Hub screens are RBXH_<n> (pre-12-13 builds carry no tag); keep only ours.
function scope.afterTakeover()
	local Lighting = game:GetService("Lighting")
	for _, parent in ipairs({ core, CoreGui }) do
		for _, child in ipairs(parent and parent:GetChildren() or {}) do
			if child ~= screen and child:IsA("ScreenGui")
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
