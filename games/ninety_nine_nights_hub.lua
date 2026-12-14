-- Survive 99 Nights Hub v2026-11-23.7 (2026-11-23)
-- Rungs 1-6. Dump: dumps/126509999114328/2026-11-23T05-44-13Z_... (v5.2.1 PASS, ver 2026-11-14).
-- Server sees:
--   Kill/Chop aura  ToolDamageObject:InvokeServer(target, tool, hitId, rootCFrame[, kill]) — the
--                   exact call GenericAxe/GenericSword build (0452.lua:62-104, 0453.lua:102),
--                   paced by the tool's own ToolCooldown attribute (0452.lua:34-40).
--   Bring / Fuel    RequestStartDraggingItem + StopDraggingItem around a PivotTo while we own the
--                   item, the same pair the game's drag uses (0173.lua:1483/1520). Fuel lands in
--                   MainFire.InnerTouchZone; the GAME's touch handler then sends RequestBurnItem
--                   (0036.lua:466-480), so we never fire the burn remote ourselves.
--   Eat / Heal      RequestConsumeItem:InvokeServer(item) (0173.lua:938-990).
--   Chests / Coins  the game's own InteractionHandler.Interactions.ItemChest / CheckCollectCurrency
--                   (0173.lua:438-480, 512-540), called from worker threads only.
--   Craft           CraftItem:InvokeServer(name) after the same wood/scrap check (0035.lua:1509-1520).
--   Movement        our own character under network ownership (speed is added velocity, WalkSpeed
--                   is never written; the game owns it, 0144.lua:154-394).
-- anticheat_profile.txt: no STRONG hits, no flagged remotes. That is client code only; the server
-- and Hyperion are invisible to the dump (potassium-dev §0.1).
-- RESUME: client-only toggles (ESP, fullbright, movement, anti-AFK) resume as saved. Every toggle
-- that fires a remote boots OFF each inject (potassium-dev §0.2b rung 6) and the boot log says so.
-- Keys (rebindable on the Player page): X fly, N noclip, P panic (all OFF), K unload. RShift = Hub.
-- Changelog:
--   .7 FIX chop aura: the nearest-N pick ran before the tool check, so resources no held tool
--      may cut (AllowTool_*) could fill every slot and nothing was ever hit. Tool eligibility
--      (AllowTool + tier) now filters during the scan. Diagnostics: chop status row and file
--      log of the first accepted hit and of rejected hits with the server's answer.
--   .6 auto fuel releases items 10 studs above InnerTouchZone with a downward push; they fall
--      through it so the game's Touched handler (0036.lua:554) burns them. Teleporting into the
--      zone fired no Touched. Logs were already included (BurnFuel=20); wet ones are skipped.
--   .5 PERF: kill aura no longer calls ApplyLocalDamage (health-bar clone+tween per hit was the
--      lag); one open hit per target, 64 max in flight; aura scan 10 Hz when idle. NPCs,
--      resources (cached positions) and items are indexed by Added/Removed signals instead of
--      rescanned. Tools resolved once a second; resources above your best axe tier (big trees,
--      ToolTier 3) are skipped before any work. One Heartbeat pass moves all drags. ESP chams
--      on the nearest 24 only; noclip caches parts. Combat page shows our own ms/frame.
--   .4 caps raised: aura range whole map + "Hit from beside target" origin, 100 targets per
--      swing, swing speed up to 20x, chest/coin range whole map, 200 items per drop, speed +300,
--      fly 1000. Defaults moved to the top of each range.
--   .3 fuel/bring drop in parallel batches (Items per drop, default 10), no fixed ownership
--      wait; fuel, bring and ESP ranges reach the whole map (slider max = unlimited).
--   .2 first shipped build (.1 never deployed).
--   .1 first build: kill/chop aura, auto fuel (everything with BurnFuel), bring food/items,
--      auto eat/heal, chests, coins, craft, NPC/player/item/chest ESP, fullbright, speed, jump,
--      noclip, fly, anti-AFK, teleports.

local BUILD_VERSION = "2026-11-23.7"
local GKEY = "__NINETYNINENIGHTS"
local CONFIG_FILE = "ninety_nine_nights_config.json"
local EXPECTED_GAME = 7326934954
local EXPECTED_PLACES = { [126509999114328] = true }

local __HUBENV = (type(getgenv) == "function" and getgenv()) or _G
local HOST = (type(__HUBENV.__R3ST_HOST) == "table"
	and typeof(__HUBENV.__R3ST_HOST.host) == "Instance") and __HUBENV.__R3ST_HOST or nil

if game.GameId ~= EXPECTED_GAME then return end
if not EXPECTED_PLACES[game.PlaceId] then return end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local LocalPlayer = Players.LocalPlayer

local CoreGui = game:GetService("CoreGui")
if type(cloneref) == "function" then
	local ok, copy = pcall(cloneref, CoreGui)
	if ok and copy then CoreGui = copy end
end

local G = getgenv()
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end

local function fallbackLog()
	local function write(level, message)
		pcall(function()
			local path = "logs/ninety_nine_nights.log"
			local old = isfile and isfile(path) and readfile(path) or ""
			writefile(path, old .. os.date("[%Y-%m-%d %H:%M:%S] ") .. level .. " " .. tostring(message) .. "\n")
		end)
	end
	return {
		info = function(m) write("INFO", m) end,
		warn = function(m) write("WARN", m) end,
		err = function(m) write("ERROR", m) end,
	}
end
local Log = fallbackLog()
pcall(function() Log = loadfile("log.lua")()("ninety_nine_nights") end)

-- ---------------------------------------------------------------- config

local defaults = {
	-- combat (remote)
	killAura = false, killRange = 5000, killMax = 20, swingMult = 1,
	chopAura = false, chopRange = 5000, chopMax = 20,
	useInventoryTool = true, auraNearOrigin = true,
	-- survival (remote)
	autoFuel = false, fuelRange = 5000, dragBatch = 25,
	bringFood = false, bringItems = false, bringRange = 5000,
	bringScrap = true, bringAmmo = true, bringTools = true,
	autoEat = false, eatBelow = 120,
	autoHeal = false, healBelow = 50,
	autoChests = false, chestRange = 5000,
	autoCoins = false, coinRange = 5000,
	autoCraft = false, craftName = "",
	-- visuals (client)
	espNpc = true, espPlayers = true, espChests = true, espItems = false, espRange = 250,
	fullbright = false,
	-- player (client)
	speed = false, speedAdd = 8,
	infJump = false, noclip = false,
	fly = false, flySpeed = 40,
	antiAfk = true,
	keyFly = "X", keyNoclip = "N", keyPanic = "P", keyUnload = "K",
}
local RANGE_MAX = 5000
-- slider max means "whole map"
local function rangeOf(v) return v >= RANGE_MAX and math.huge or v end
local REMOTE_TOGGLES = { "killAura", "chopAura", "autoFuel", "bringFood", "bringItems",
	"autoEat", "autoHeal", "autoChests", "autoCoins", "autoCraft" }

local settings = table.clone(defaults)
do
	local ok, raw = pcall(readfile, CONFIG_FILE)
	if ok and type(raw) == "string" then
		local ok2, saved = pcall(HttpService.JSONDecode, HttpService, raw)
		if ok2 and type(saved) == "table" then
			for key, fallback in next, defaults do
				if typeof(saved[key]) == typeof(fallback) then settings[key] = saved[key] end
			end
		end
	end
end
-- potassium-dev §0.2b: features that fire remotes never re-arm on inject.
for _, key in ipairs(REMOTE_TOGGLES) do settings[key] = false end

if not (HOST and HOST.ui) then
	Log.warn("no Hub host; this module only mounts inside hub.lua")
	return
end
local Kit = HOST.ui
assert(Kit.SHELL_CONTRACT == "1", "R3ST shell contract mismatch")

local configOwner = Kit.configWriter({ delay = 0.5, write = function()
	local snapshot = {}
	for key in pairs(defaults) do snapshot[key] = settings[key] end
	local ok, payload = pcall(HttpService.JSONEncode, HttpService, snapshot)
	if not ok then return false, payload end
	return pcall(writefile, CONFIG_FILE, payload)
end })
local saveConfig, flushConfig, closeConfig = configOwner.save, configOwner.flush, configOwner.close

-- ---------------------------------------------------------------- state

local state = {
	alive = true,
	conns = {},
	esp = {},
	stats = { hitOk = 0, hitBad = 0, burned = 0, brought = 0, ate = 0, healed = 0,
		chests = 0, coins = 0, crafted = 0, craftBad = 0 },
	nextSwing = 0,
	dragBusy = false,
	nextDrag = 0,
	dragged = setmetatable({}, { __mode = "k" }),
	lighting = nil,
	noclipParts = {},
	diag = { indexed = 0, inRange = 0, noTool = 0, noTools = false },
	coinTried = setmetatable({}, { __mode = "k" }),
	perfMs = 0,
	landmarkIndex = 0,
	craftList = {},
	nextCraft = 0,
	nextEat = 0,
	nextAux = 0,
	client = nil,
	hitCounter = 50000,
}

local function connect(signal, fn)
	local c = signal:Connect(fn)
	state.conns[#state.conns + 1] = c
	return c
end

local function remote(name)
	local folder = ReplicatedStorage:FindFirstChild("RemoteEvents")
	return folder and folder:FindFirstChild(name) or nil
end

local function myRoot()
	local c = LocalPlayer.Character
	return c and c:FindFirstChild("HumanoidRootPart") or nil
end

local function myHumanoid()
	local c = LocalPlayer.Character
	return c and c:FindFirstChildOfClass("Humanoid") or nil
end

local function pivotPos(model)
	local ok, cf = pcall(model.GetPivot, model)
	return ok and cf.Position or nil
end

local function distTo(model, from)
	local p = pivotPos(model)
	return p and (p - from).Magnitude or math.huge
end

-- The game's Client table. require() is clean; its FUNCTIONS are only ever called from worker
-- threads (executor-quirks §9: a game closure on a thread poisons that thread's CoreGui access).
local function gameClient()
	if state.client then return state.client end
	local ok, client = pcall(function()
		return require(LocalPlayer:WaitForChild("PlayerScripts"):WaitForChild("Client"))
	end)
	if ok and type(client) == "table" then state.client = client end
	return state.client
end

local function itemsFolder() return workspace:FindFirstChild("Items") end

local function mainFire()
	local map = workspace:FindFirstChild("Map")
	local camp = map and map:FindFirstChild("Campground")
	return camp and camp:FindFirstChild("MainFire") or nil
end

local function ownedByOther(item)
	local owner = item:GetAttribute("Owner")
	return owner ~= nil and owner ~= LocalPlayer.UserId
end

-- ---------------------------------------------------------------- world indexes
-- Everything the features look at is indexed once and kept current by Added/Removed signals.
-- Per-tick work is then a walk over a small Lua table with cached data, never a
-- GetChildren/GetDescendants of a game folder.

local index = {
	npcs = {},       -- [model] = true
	res = {},        -- [model] = { pos = Vector3, tier = number? } (resources never move)
	items = {},      -- [model] = true
	bound = {},      -- [folder] = true
}

local function indexResource(m)
	if index.res[m] or not m:IsA("Model") or not m:GetAttribute("Resource") then return end
	local p = pivotPos(m)
	if p then
		index.res[m] = { pos = p, tier = m:GetAttribute("ToolTier"),
			axe = m:GetAttribute("AllowTool_GenericAxe") == true,
			saw = m:GetAttribute("AllowTool_Chainsaw") == true }
	end
end

local function bindFolder(folder, onAdd, onRemove, deep)
	if not folder or index.bound[folder] then return end
	index.bound[folder] = true
	local list = deep and folder:GetDescendants() or folder:GetChildren()
	-- chunked so a big folder never costs one long frame
	task.spawn(function()
		local budget = os.clock()
		for i, child in ipairs(list) do
			if not state.alive then return end
			onAdd(child)
			if i % 400 == 0 and os.clock() - budget > 0.002 then
				RunService.Heartbeat:Wait()
				budget = os.clock()
			end
		end
	end)
	local added = deep and folder.DescendantAdded or folder.ChildAdded
	local removed = deep and folder.DescendantRemoving or folder.ChildRemoved
	connect(added, function(child) task.defer(onAdd, child) end)
	connect(removed, onRemove)
	connect(folder.AncestryChanged, function()
		if not folder.Parent then index.bound[folder] = nil end
	end)
end

local function bindWorld()
	local map = workspace:FindFirstChild("Map")
	local removeRes = function(m) index.res[m] = nil end
	if map then
		bindFolder(map:FindFirstChild("Foliage"), indexResource, removeRes, false)
		bindFolder(map:FindFirstChild("Landmarks"), function(m)
			if m:IsA("Model") and m:GetAttribute("Resource") then indexResource(m) end
		end, removeRes, true)
	end
	bindFolder(workspace:FindFirstChild("Characters"), function(m)
		if m:IsA("Model") then index.npcs[m] = true end
	end, function(m) index.npcs[m] = nil end, false)
	bindFolder(itemsFolder(), function(m)
		if m:IsA("Model") then index.items[m] = true end
	end, function(m) index.items[m] = nil end, false)
end

-- ---------------------------------------------------------------- tools + aura

local AURA_TOOLS = { GenericAxe = true, GenericSword = true, Chainsaw = true }
local MAX_INFLIGHT = 64 -- open ToolDamageObject calls; bounds threads and server load

local function equippedItem()
	local c = LocalPlayer.Character
	local handle = c and c:FindFirstChild("ToolHandle")
	local original = handle and handle:FindFirstChild("OriginalItem")
	return original and original.Value or nil
end

-- Exactly the game's tier rule, 0263.lua:159-173.
local function toolTierOk(tool, resTier)
	if not resTier then return true end
	local axeLevel = tool:GetAttribute("AxeLevel")
	if axeLevel then return axeLevel >= 3 end
	return resTier <= (tool:GetAttribute("ToolTier") or 1)
end

-- Rebuilt at most once a second (and on inventory/equip change), not per target.
local tools = { at = -1, npc = nil, byTier = {}, list = {} }

local function refreshTools(now)
	if now - tools.at < 1 then return end
	tools.at = now
	local list = {}
	local eq = equippedItem()
	if eq and AURA_TOOLS[eq:GetAttribute("ToolName") or ""] then list[#list + 1] = eq end
	if settings.useInventoryTool then
		local inv = LocalPlayer:FindFirstChild("Inventory")
		if inv then
			for _, item in ipairs(inv:GetChildren()) do
				if item ~= eq and AURA_TOOLS[item:GetAttribute("ToolName") or ""] then list[#list + 1] = item end
			end
		end
	end
	tools.list = list
	local best, bestScore
	for _, t in ipairs(list) do
		local s = (t:GetAttribute("WeaponDamage") or 10) + (t == eq and 0.5 or 0)
		if not bestScore or s > bestScore then best, bestScore = t, s end
	end
	tools.npc = best
	tools.byTier = {}
end

-- Best chopping tool for one resource tier, or false. Cached per tier, so a map full of big
-- trees costs one lookup, and a tier-3 tree with only a tier-2 axe is skipped before any work.
local function chopToolFor(info)
	local tier = info.tier
	local key = tostring(tier or 0) .. (info.axe and "a" or "") .. (info.saw and "s" or "")
	local cached = tools.byTier[key]
	if cached ~= nil then return cached end
	local best, bestScore = false, nil
	for _, t in ipairs(tools.list) do
		local name = t:GetAttribute("ToolName")
		local allowed = (name == "GenericAxe" and info.axe) or (name == "Chainsaw" and info.saw)
		if allowed and toolTierOk(t, tier) then
			local s = t:GetAttribute("WeaponResourceDamage") or 10
			if not bestScore or s > bestScore then best, bestScore = t, s end
		end
	end
	tools.byTier[key] = best
	return best
end

-- 0263.lua:177-183
local function isNpcTarget(model)
	if not model.Parent or not model:HasTag("NPC") then return false end
	local hum = model:FindFirstChild("NPC")
	if not hum or model:GetAttribute("NotAttackable") or model:GetAttribute("Dead") then return false end
	if hum:IsA("Humanoid") and hum.Health <= 0 then return false end
	return model.Name == "Chick" or model:GetAttribute("Tamed") == nil
end

local inflight = { count = 0, by = {} }

local function nextHitId()
	local client = gameClient()
	local enemy = client and client.EnemyHandler
	if enemy and enemy.GetHitRegId then
		local ok, id = pcall(enemy.GetHitRegId)
		if ok and id then return id end
	end
	state.hitCounter += 1
	return state.hitCounter .. "_" .. math.abs(LocalPlayer.UserId)
end

local function originFor(targetPos, root)
	if not settings.auraNearOrigin then return root.CFrame end
	local away = root.Position - targetPos
	away = Vector3.new(away.X, 0, away.Z)
	away = away.Magnitude > 0.1 and away.Unit or Vector3.xAxis
	local at = targetPos + away * 4 + Vector3.new(0, 2, 0)
	return CFrame.lookAt(at, Vector3.new(targetPos.X, at.Y, targetPos.Z))
end

-- One server call per target, never two at once for the same target: the next hit waits for
-- the previous answer, so concurrency is bounded by targets and by MAX_INFLIGHT, and a dead
-- target cannot collect a queue of wasted hits. No ApplyLocalDamage: it redraws the target's
-- health bar with a clone + tween per hit (0122.lua:465-497) — that was the kill-aura lag.
local function swing(target, targetPos, tool, kind, root)
	local rf = remote("ToolDamageObject")
	if not rf or inflight.by[target] or inflight.count >= MAX_INFLIGHT then return false end
	inflight.by[target] = true
	inflight.count += 1
	local origin = originFor(targetPos, root)
	task.spawn(function()
		local hitId = nextHitId()
		local ok, result
		if kind == "resource" and tool:GetAttribute("ToolName") == "GenericAxe" then
			-- 0452.lua:92-99: the axe flags the hit that finishes the resource
			local dmg = tool:GetAttribute("WeaponResourceDamage") or 10
			local kill = (target:GetAttribute("Health") or 0) <= dmg
			ok, result = pcall(rf.InvokeServer, rf, target, tool, hitId, origin, kill)
		else
			ok, result = pcall(rf.InvokeServer, rf, target, tool, hitId, origin)
		end
		if ok and type(result) == "table" and result.Success then
			state.stats.hitOk += 1
			if state.stats.hitOk == 1 then
				Log.info(string.format("first accepted hit: %s %s tool=%s dist=%.0f near=%s", kind, target.Name,
					tool.Name, (targetPos - root.Position).Magnitude, tostring(settings.auraNearOrigin)))
			end
		else
			state.stats.hitBad += 1
			-- evidence for the next diagnosis: what did the server actually answer?
			if state.stats.hitBad <= 5 or state.stats.hitBad % 50 == 0 then
				local parts = {}
				if type(result) == "table" then
					for k, v in next, result do
						if #parts < 6 then parts[#parts + 1] = tostring(k) .. "=" .. string.sub(tostring(v), 1, 40) end
					end
				else
					parts[1] = tostring(result)
				end
				local dist = (targetPos - root.Position).Magnitude
				Log.info(string.format("hit rejected #%d %s %s tool=%s dist=%.0f near=%s ok=%s -> {%s}",
					state.stats.hitBad, kind, target.Name, tool.Name, dist, tostring(settings.auraNearOrigin),
					tostring(ok), table.concat(parts, ", ")))
			end
		end
		inflight.by[target] = nil
		inflight.count -= 1
	end)
	return true
end

-- Keeps the k nearest of a stream without sorting the whole stream.
local function pushNearest(list, k, d2, entry)
	local n = #list
	if n >= k and d2 >= list[n].d2 then return end
	entry.d2 = d2
	local i = math.min(n + 1, k)
	list[i] = entry
	while i > 1 and list[i - 1].d2 > d2 do
		list[i], list[i - 1] = list[i - 1], list[i]
		i -= 1
	end
end

local function auraTick(now, root)
	if now < state.nextSwing then return end
	refreshTools(now)
	local pos = root.Position
	local swung, cooldown = false, 0.5

	if settings.killAura and tools.npc then
		local r = rangeOf(settings.killRange)
		local r2 = r == math.huge and math.huge or r * r
		local best = {}
		for m in next, index.npcs do
			if not inflight.by[m] and isNpcTarget(m) then
				local p = pivotPos(m)
				if p then
					local d = p - pos
					local d2 = d:Dot(d)
					if d2 <= r2 then pushNearest(best, settings.killMax, d2, { m = m, p = p }) end
				end
			else
				if not m.Parent then index.npcs[m] = nil end
			end
		end
		for _, t in ipairs(best) do
			if swing(t.m, t.p, tools.npc, "npc", root) then swung = true end
		end
		if swung then cooldown = math.max(cooldown, tools.npc:GetAttribute("ToolCooldown") or 0.5) end
	end

	if settings.chopAura and #tools.list == 0 then state.diag.noTools = true end
	if settings.chopAura and #tools.list > 0 then
		state.diag.noTools = false
		local r = rangeOf(settings.chopRange)
		local r2 = r == math.huge and math.huge or r * r
		local best = {}
		local nIndexed, nRange, nTier = 0, 0, 0
		for m, info in next, index.res do
			nIndexed += 1
			local d = info.pos - pos
			local d2 = d:Dot(d)
			if d2 <= r2 then
				nRange += 1
				local tool = chopToolFor(info)
				if not tool then
					nTier += 1
				elseif not inflight.by[m] then
					pushNearest(best, settings.chopMax, d2, { m = m, p = info.pos, tool = tool })
				end
			end
		end
		state.diag.indexed, state.diag.inRange, state.diag.noTool = nIndexed, nRange, nTier
		local chopped = false
		for _, t in ipairs(best) do
			local m = t.m
			if not m.Parent or m:GetAttribute("Destroyed") then
				index.res[m] = nil
			else
				if swing(m, t.p, t.tool, "resource", root) then
					chopped = true
					cooldown = math.max(cooldown, t.tool:GetAttribute("ToolCooldown") or 0.5)
				end
			end
		end
		swung = swung or chopped
	end

	-- the game swings at ToolCooldown (0452.lua:237-243); Swing speed divides it. When nothing
	-- was in range, look again in 0.1 s instead of every frame.
	state.nextSwing = now + (swung and math.max(cooldown / settings.swingMult, 0.03) or 0.1)
end

-- ---------------------------------------------------------------- drag (bring / fuel)

local function isFuel(item)
	return item:GetAttribute("BurnFuel") ~= nil and (item:GetAttribute("Wet") or 0) < 1
end

local function isFood(item)
	return item:GetAttribute("RestoreHunger") ~= nil
end

local function isBringable(item)
	if settings.bringScrap and item:GetAttribute("Scrappable") then return true end
	if settings.bringAmmo and (item:GetAttribute("AmmoType") or item:GetAttribute("RifleAmmo")
		or item:GetAttribute("RevolverAmmo") or item:GetAttribute("ShotgunAmmo")) then return true end
	if settings.bringTools and item:GetAttribute("Interaction") == "Tool" then return true end
	return false
end

local function nearestItems(pos, range, test, exclude, limit)
	local r2 = range == math.huge and math.huge or range * range
	local best = {}
	for item in next, index.items do
		if not item.Parent then
			index.items[item] = nil
		elseif test(item) and not ownedByOther(item) and not (exclude and exclude(item)) then
			local pp = item.PrimaryPart
			if pp then
				local d = pp.Position - pos
				local d2 = d:Dot(d)
				if d2 <= r2 then pushNearest(best, limit, d2, { item = item }) end
			end
		end
	end
	local out = {}
	for i, e in ipairs(best) do out[i] = e.item end
	return out
end

local function nearestItem(pos, range, test, exclude)
	return nearestItems(pos, range, test, exclude, 1)[1]
end

-- The fire burns on InnerTouchZone.Touched (0036.lua:554). A teleport INTO the zone usually
-- fires no Touched, which is why .1-.5 often left items sitting unburned. Items are released
-- above the zone and fall through it, so the game's own touch handler sees a real contact
-- (and you can watch them drop in).
local FUEL_DROP_HEIGHT = 10

local function fireZone()
	local fire = mainFire()
	if not fire then return nil end
	local zone = fire:FindFirstChild("InnerTouchZone")
	if zone and zone:IsA("BasePart") then return zone.Position, zone.Size end
	local p = pivotPos(fire)
	return p, Vector3.new(4, 4, 4)
end

local function fireDropCFrame(n)
	local p, size = fireZone()
	if not p then return nil end
	-- small spread so a batch does not collide mid-air and bounce out
	local a, r = (n or 0) * 2.4, math.min(size.X, size.Z) * 0.25
	return CFrame.new(p + Vector3.new(math.cos(a) * r, size.Y / 2 + FUEL_DROP_HEIGHT, math.sin(a) * r))
end

-- Active drags. One Heartbeat pass pivots all of them, instead of one thread per item each
-- waiting on Heartbeat. Start is sent on enqueue; Stop after DRAG_FRAMES frames.
local DRAG_FRAMES = 6
local drags = { list = {}, count = 0 }

local function startDrag(item, cf, kind)
	local start = remote("RequestStartDraggingItem")
	if not (start and item.PrimaryPart) then return end
	start:FireServer(item)
	drags.list[item] = { cf = cf, frames = 0, kind = kind }
	drags.count += 1
	state.dragged[item] = os.clock()
end

local function dragStep()
	if drags.count == 0 then return end
	local stop = remote("StopDraggingItem")
	for item, job in next, drags.list do
		local pp = item.PrimaryPart
		if item.Parent and pp then
			item:PivotTo(job.cf)
			pp.AssemblyLinearVelocity = Vector3.zero
			pp.AssemblyAngularVelocity = Vector3.zero
		end
		job.frames += 1
		if job.frames >= DRAG_FRAMES and job.kind == "fuel" and item.Parent and pp then
			-- release with a push straight down so it falls through the zone quickly
			pp.AssemblyLinearVelocity = Vector3.new(0, -40, 0)
		end
		if job.frames >= DRAG_FRAMES or not item.Parent then
			if stop then stop:FireServer(item) end
			drags.list[item] = nil
			drags.count -= 1
			if job.kind == "fuel" then state.stats.burned += 1 else state.stats.brought += 1 end
		end
	end
end

local function dragTick(root)
	local now = os.clock()
	if now < state.nextDrag then return end
	state.nextDrag = now + 0.1 -- item scan at 10 Hz, not per frame
	local room = settings.dragBatch - drags.count
	if room <= 0 then return end
	local pos = root.Position
	local skip = function(i)
		if drags.list[i] then return true end
		local t = state.dragged[i]
		return t ~= nil and now - t < 3
	end
	if settings.autoFuel then
		local fp = fireZone()
		if fp then
			local items = nearestItems(pos, rangeOf(settings.fuelRange), isFuel, function(i)
				if skip(i) then return true end
				local pp = i.PrimaryPart
				return pp and (pp.Position - fp).Magnitude < 6
			end, room)
			for n, item in ipairs(items) do startDrag(item, fireDropCFrame(n), "fuel") end
			room -= #items
		end
	end
	if room > 0 and (settings.bringFood or settings.bringItems) then
		local test = function(i)
			return (settings.bringFood and isFood(i)) or (settings.bringItems and isBringable(i))
		end
		local items = nearestItems(pos, rangeOf(settings.bringRange), test, function(i)
			if skip(i) then return true end
			local pp = i.PrimaryPart
			return pp and (pp.Position - pos).Magnitude < 7
		end, room)
		for n, item in ipairs(items) do
			-- fan bring drops out in a small ring so a batch does not stack in one spot
			local a = n * 0.9
			startDrag(item, root.CFrame * CFrame.new(math.cos(a) * 3, 1, -4 + math.sin(a) * 2), "bring")
		end
	end
end

-- ---------------------------------------------------------------- eat / heal / chests / coins / craft

local function consume(item, statKey)
	local rf = remote("RequestConsumeItem")
	if not rf then return end
	task.spawn(function()
		local ok, result = pcall(rf.InvokeServer, rf, item)
		if ok and type(result) == "table" and result.Success then state.stats[statKey] += 1 end
	end)
end

local function eatTick(now, root)
	if now < state.nextEat then return end
	local hum = myHumanoid()
	if settings.autoHeal and hum and hum.MaxHealth > 0 and hum.Health / hum.MaxHealth * 100 < settings.healBelow then
		local item = nearestItem(root.Position, rangeOf(settings.bringRange),
			function(i) return i:GetAttribute("RestoreHealth") ~= nil end)
		if item then consume(item, "healed"); state.nextEat = now + 1.5; return end
	end
	local hunger = LocalPlayer:GetAttribute("Hunger")
	if settings.autoEat and type(hunger) == "number" and hunger < settings.eatBelow then
		local item = nearestItem(root.Position, rangeOf(settings.bringRange), isFood)
		if item then consume(item, "ate"); state.nextEat = now + 1.5; return end
	end
	state.nextEat = now + 0.5
end

local function auxTick(now, root)
	if now < state.nextAux then return end
	state.nextAux = now + 0.5
	local pos = root.Position
	if settings.autoChests then
		for item in next, index.items do
			if item:GetAttribute("Interaction") == "ItemChest" and not item:GetAttribute("Locked")
				and not item:GetAttribute("LocalOpened") and distTo(item, pos) <= rangeOf(settings.chestRange) then
				task.spawn(function()
					local client = gameClient()
					local ih = client and client.InteractionHandler
					if ih and ih.Interactions and ih.Interactions.ItemChest then
						if pcall(ih.Interactions.ItemChest, item) then state.stats.chests += 1 end
					end
				end)
				break
			end
		end
	end
	if settings.autoCoins then
		for item in next, index.items do
			if not state.coinTried[item] and item:HasTag("Coins") and not item:GetAttribute("QueuedToTake")
				and distTo(item, pos) <= rangeOf(settings.coinRange) then
				state.coinTried[item] = true
				task.spawn(function()
					local client = gameClient()
					local ih = client and client.InteractionHandler
					if ih and ih.CheckCollectCurrency and pcall(ih.CheckCollectCurrency, item) then
						state.stats.coins += 1
					end
				end)
			end
		end
	end
end

local function loadCraftList()
	local ok, db = pcall(function()
		return require(ReplicatedStorage:WaitForChild("Databases", 5):WaitForChild("CraftingDatabase", 5))
	end)
	local list = {}
	if ok and type(db) == "table" and type(db.PossibleBlueprints) == "table" then
		for _, tier in ipairs(db.PossibleBlueprints) do
			if type(tier) == "table" then
				for _, entry in ipairs(tier) do
					if type(entry) == "table" and type(entry.Name) == "string" then
						list[#list + 1] = { name = entry.Name, wood = entry.WoodPrice or 0, scrap = entry.ScrapPrice or 0 }
					end
				end
			end
		end
	end
	state.craftList = list
end

local function craftEntry()
	for _, e in ipairs(state.craftList) do
		if e.name == settings.craftName then return e end
	end
	return nil
end

local function canAfford(e)
	local map = workspace:FindFirstChild("Map")
	local camp = map and map:FindFirstChild("Campground")
	if not camp then return false end
	return (camp:GetAttribute("TotalWood") or 0) >= e.wood and (camp:GetAttribute("TotalScrap") or 0) >= e.scrap
end

local function craftOnce()
	local e = craftEntry()
	local rf = remote("CraftItem")
	if not (e and rf) then return end
	if not canAfford(e) then return end
	task.spawn(function()
		local ok, result = pcall(rf.InvokeServer, rf, e.name)
		if ok and result then state.stats.crafted += 1 else state.stats.craftBad += 1 end
		Log.info(string.format("craft %s -> %s", e.name, tostring(ok and result)))
	end)
end

-- ---------------------------------------------------------------- ESP

local espScreen = Instance.new("Folder")
espScreen.Name = "N99_Visuals"
local espGui = Instance.new("ScreenGui")
espGui.Name = "N99_Labels"
espGui.ResetOnSpawn = false
espGui.IgnoreGuiInset = true
espGui.Parent = espScreen
espScreen.Parent = CoreGui

local COLORS = {
	npc = Color3.fromRGB(255, 80, 80),
	player = Color3.fromRGB(90, 170, 255),
	chest = Color3.fromRGB(255, 205, 70),
	food = Color3.fromRGB(110, 230, 120),
	fuel = Color3.fromRGB(255, 150, 60),
	item = Color3.fromRGB(230, 230, 230),
}

local function espRecord(model, kind, adornee, withHighlight)
	local rec = state.esp[model]
	if rec and rec.kind == kind then return rec end
	if rec then
		if rec.hl then rec.hl:Destroy() end
		rec.bb:Destroy()
	end
	local bb = Instance.new("BillboardGui")
	bb.AlwaysOnTop = true
	bb.Size = UDim2.fromOffset(180, 32)
	bb.StudsOffset = Vector3.new(0, 3, 0)
	bb.Adornee = adornee
	bb.Parent = espGui
	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.Font = Enum.Font.GothamBold
	text.TextSize = 12
	text.TextColor3 = COLORS[kind]
	text.TextStrokeTransparency = 0.3
	text.Parent = bb
	local hl
	if kind == "npc" or kind == "player" then
		hl = Instance.new("Highlight")
		hl.Adornee = model
		hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		hl.FillColor = COLORS[kind]
		hl.FillTransparency = 0.6
		hl.OutlineColor = COLORS[kind]
		hl.Parent = espScreen
	end
	rec = { kind = kind, bb = bb, text = text, hl = hl }
	state.esp[model] = rec
	return rec
end

local function clearEsp(model)
	local rec = state.esp[model]
	if not rec then return end
	if rec.hl then rec.hl:Destroy() end
	rec.bb:Destroy()
	state.esp[model] = nil
end

local function espTick(root)
	local seen = {}
	local pos = root.Position
	local function show(model, kind, label, highlight)
		local part = model:IsA("Model") and (model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")) or nil
		if not part then return end
		local d = (part.Position - pos).Magnitude
		if d > rangeOf(settings.espRange) and kind ~= "player" then return end
		seen[model] = true
		local rec = espRecord(model, kind, part, highlight)
		if rec.hl and rec.hl.Enabled ~= (highlight and true or false) then rec.hl.Enabled = highlight and true or false end
		local text = string.format("%s [%dm]", label, d)
		if rec.text.Text ~= text then rec.text.Text = text end
	end
	if settings.espNpc then
		local near = {}
		for m in next, index.npcs do
			if m.Parent and m:HasTag("NPC") and not m:GetAttribute("Dead") then
				local p = pivotPos(m)
				if p then
					local d = p - pos
					pushNearest(near, 60, d:Dot(d), { m = m })
				end
			end
		end
		for i, e in ipairs(near) do
			local m = e.m
			local hum = m:FindFirstChild("NPC")
			local hp = hum and hum:IsA("Humanoid") and hum.Health or m:GetAttribute("Health")
			show(m, "npc", hp and string.format("%s %d", m.Name, hp) or m.Name, i <= 24)
		end
	end
	if settings.espPlayers then
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= LocalPlayer and p.Character then
				local hum = p.Character:FindFirstChildOfClass("Humanoid")
				show(p.Character, "player", hum and string.format("%s %d", p.DisplayName, hum.Health) or p.DisplayName, true)
			end
		end
	end
	if settings.espChests or settings.espItems then
		local count = 0
		for item in next, index.items do
			if item.Parent then
				if item:GetAttribute("Interaction") == "ItemChest" then
					if settings.espChests and not item:GetAttribute("LocalOpened") then
						show(item, "chest", item:GetAttribute("ChestName") or item.Name, false)
					end
				elseif settings.espItems and count < 80 then
					local kind = isFood(item) and "food" or (isFuel(item) and "fuel" or "item")
					count += 1
					show(item, kind, item.Name, false)
				end
			end
		end
	end
	for model in next, state.esp do
		if not seen[model] or not model.Parent then clearEsp(model) end
	end
end

-- ---------------------------------------------------------------- fullbright

local LIGHT_KEYS = { "Brightness", "ClockTime", "FogEnd", "GlobalShadows", "Ambient", "OutdoorAmbient" }
local LIGHT_VALUES = { Brightness = 2, ClockTime = 14, FogEnd = 100000, GlobalShadows = false,
	Ambient = Color3.fromRGB(170, 170, 170), OutdoorAmbient = Color3.fromRGB(170, 170, 170) }

local function applyFullbright()
	if not settings.fullbright then return end
	if not state.lighting then
		state.lighting = {}
		for _, k in ipairs(LIGHT_KEYS) do state.lighting[k] = Lighting[k] end
	end
	for _, k in ipairs(LIGHT_KEYS) do
		if Lighting[k] ~= LIGHT_VALUES[k] then Lighting[k] = LIGHT_VALUES[k] end
	end
end

local function restoreFullbright()
	if not state.lighting then return end
	for _, k in ipairs(LIGHT_KEYS) do
		-- only put back what is still ours; the game may have moved on (day/night)
		if Lighting[k] == LIGHT_VALUES[k] then Lighting[k] = state.lighting[k] end
	end
	state.lighting = nil
end

-- ---------------------------------------------------------------- movement

local function restoreNoclip()
	for part, was in next, state.noclipParts do
		if part.Parent then part.CanCollide = was end
	end
	state.noclipParts = {}
end

local noclipCache = { char = nil, parts = {} }

local function noclipStep()
	local c = LocalPlayer.Character
	if not c then return end
	if noclipCache.char ~= c then
		noclipCache.char = c
		noclipCache.parts = {}
		for _, part in ipairs(c:GetDescendants()) do
			if part:IsA("BasePart") then table.insert(noclipCache.parts, part) end
		end
	end
	for _, part in ipairs(noclipCache.parts) do
		if part.CanCollide then
			if state.noclipParts[part] == nil then state.noclipParts[part] = true end
			part.CanCollide = false
		end
	end
end

local function flyStep(root, dt)
	local cam = workspace.CurrentCamera
	if not cam then return end
	local dir = Vector3.zero
	if UserInputService:IsKeyDown(Enum.KeyCode.W) then dir += cam.CFrame.LookVector end
	if UserInputService:IsKeyDown(Enum.KeyCode.S) then dir -= cam.CFrame.LookVector end
	if UserInputService:IsKeyDown(Enum.KeyCode.D) then dir += cam.CFrame.RightVector end
	if UserInputService:IsKeyDown(Enum.KeyCode.A) then dir -= cam.CFrame.RightVector end
	if UserInputService:IsKeyDown(Enum.KeyCode.Space) then dir += Vector3.yAxis end
	if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then dir -= Vector3.yAxis end
	if dir.Magnitude > 0 then dir = dir.Unit end
	root.AssemblyLinearVelocity = dir * settings.flySpeed
end

-- ---------------------------------------------------------------- teleports

local function teleport(pos)
	local root = myRoot()
	if root and pos then root.CFrame = CFrame.new(pos + Vector3.new(0, 4, 0)) end
end

local function nearestChest()
	local root = myRoot()
	local folder = itemsFolder()
	if not (root and folder) then return nil end
	local best, bestD
	for _, item in ipairs(folder:GetChildren()) do
		if item:GetAttribute("Interaction") == "ItemChest" and not item:GetAttribute("LocalOpened") then
			local d = distTo(item, root.Position)
			if not bestD or d < bestD then best, bestD = item, d end
		end
	end
	return best
end

local function nearestChild()
	local root = myRoot()
	if not root then return nil end
	local best, bestD
	for _, m in ipairs(CollectionService:GetTagged("ChildNPC")) do
		if m:IsA("Model") then
			local d = distTo(m, root.Position)
			if not bestD or d < bestD then best, bestD = m, d end
		end
	end
	return best
end

local function landmarks()
	local map = workspace:FindFirstChild("Map")
	local folder = map and map:FindFirstChild("Landmarks")
	local list = {}
	if folder then
		for _, m in ipairs(folder:GetChildren()) do
			if m:IsA("Model") or m:IsA("Folder") then list[#list + 1] = m end
		end
		table.sort(list, function(a, b) return a.Name < b.Name end)
	end
	return list
end

-- ---------------------------------------------------------------- apply / panic

local apply = {}
apply.fullbright = function(on) if on then applyFullbright() else restoreFullbright() end end
apply.noclip = function(on) if not on then restoreNoclip() end end
apply.fly = function(on)
	local hum = myHumanoid()
	if hum then
		if on then hum:ChangeState(Enum.HumanoidStateType.Physics) else hum:ChangeState(Enum.HumanoidStateType.Freefall) end
	end
end

local function setFlag(key, value)
	settings[key] = value and true or false
	if apply[key] then pcall(apply[key], settings[key]) end
	saveConfig()
	Log.info(key .. "=" .. (settings[key] and "ON" or "OFF"))
end

local PANIC_KEYS = { "killAura", "chopAura", "autoFuel", "bringFood", "bringItems", "autoEat",
	"autoHeal", "autoChests", "autoCoins", "autoCraft", "fullbright", "speed", "infJump", "noclip", "fly",
	"espNpc", "espPlayers", "espChests", "espItems" }

local function panic()
	for _, key in ipairs(PANIC_KEYS) do
		if settings[key] then setFlag(key, false) end
	end
	Log.info("panic: all features OFF")
end

-- ---------------------------------------------------------------- loops

local nextBind = 0
connect(RunService.Heartbeat, function(dt)
	if not state.alive then return end
	local t0 = os.clock()
	if t0 >= nextBind then
		nextBind = t0 + 2 -- picks up Map/Items/Characters if they stream in later
		bindWorld()
	end
	pcall(dragStep)
	local root = myRoot()
	if not root then return end
	local now = t0
	if settings.killAura or settings.chopAura then auraTick(now, root) end
	if settings.autoFuel or settings.bringFood or settings.bringItems then dragTick(root) end
	if settings.autoEat or settings.autoHeal then eatTick(now, root) end
	if settings.autoChests or settings.autoCoins then auxTick(now, root) end
	if settings.autoCraft and now >= state.nextCraft then
		state.nextCraft = now + 3
		craftOnce()
	end
	if settings.fly then
		flyStep(root, dt)
	elseif settings.speed then
		local hum = myHumanoid()
		if hum and hum.MoveDirection.Magnitude > 0 then
			root.CFrame += hum.MoveDirection * settings.speedAdd * dt
		end
	end
	-- our own cost per frame, smoothed; shown on the Combat page
	state.perfMs = state.perfMs * 0.95 + (os.clock() - t0) * 1000 * 0.05
end)

connect(RunService.Stepped, function()
	if settings.noclip then noclipStep() end
end)

local espNext, lightNext = 0, 0
connect(RunService.Heartbeat, function()
	local now = os.clock()
	if now >= espNext then
		espNext = now + 0.2
		local root = myRoot()
		if root then pcall(espTick, root) end
	end
	if settings.fullbright and now >= lightNext then
		lightNext = now + 1
		applyFullbright()
	end
end)

connect(UserInputService.JumpRequest, function()
	if not settings.infJump then return end
	local hum = myHumanoid()
	if hum then hum:ChangeState(Enum.HumanoidStateType.Jumping) end
end)

connect(LocalPlayer.Idled, function()
	if not settings.antiAfk then return end
	pcall(function()
		local vu = game:GetService("VirtualUser")
		vu:CaptureController()
		vu:ClickButton2(Vector2.new())
	end)
end)

connect(LocalPlayer.CharacterAdded, function()
	state.noclipParts = {}
end)

-- ---------------------------------------------------------------- panel

loadCraftList() -- data-only module; require() is safe on the load thread (executor-quirks §9)

local destroy
local Shell
Shell = Kit.moduleShell({
	id = "ninety-nine-nights", title = "Survive 99 Nights", version = BUILD_VERSION,
	subtitle = "Aura, campfire, survival, ESP and movement",
	gameId = EXPECTED_GAME, placeId = 126509999114328,
	tabs = { "Combat", "Survival", "Visuals", "Player", "Teleport" },
	cfg = settings, save = function() return saveConfig(true) end, conns = state.conns,
	keep = { espScreen },
	onUnload = function()
		local handle = getgenv()[GKEY]
		if handle and type(handle.destroy) == "function" then return handle.destroy() end
	end,
	onSettings = function() Shell.show("Player") end,
})
state.shell = Shell
local W = Shell.W

local function toggle(page, key, label, desc)
	W.toggle(page, {
		label = label, desc = desc,
		get = function() return settings[key] end,
		set = function(v) setFlag(key, v) end,
	})
end

local function slider(page, key, label, min, max, step, fmt)
	W.slider(page, {
		label = label, key = key, min = min, max = max, step = step,
		fmt = fmt or function(v) return string.format("%d", v) end,
	})
end

local studs = function(v) return string.format("%d studs", v) end
local rangeFmt = function(v) return v >= RANGE_MAX and "whole map" or string.format("%d studs", v) end

-- Combat
local combat = Shell.page("Combat")
W.section(combat, "Kill aura")
toggle(combat, "killAura", "Kill aura", "Hits animals and monsters in range with your best weapon, at its own cooldown")
slider(combat, "killRange", "Range", 6, RANGE_MAX, 2, rangeFmt)
slider(combat, "killMax", "Targets per swing", 1, 100, 1)
slider(combat, "swingMult", "Swing speed", 1, 20, 1, function(v) return v .. "x tool cooldown" end)
W.section(combat, "Chop aura")
toggle(combat, "chopAura", "Chop aura", "Chops trees and resource nodes your axe can cut")
slider(combat, "chopRange", "Range", 6, RANGE_MAX, 2, rangeFmt)
slider(combat, "chopMax", "Resources per swing", 1, 100, 1)
W.section(combat, "Tool")
W.statusRow(combat, function()
	local d = state.diag
	if d.noTools then return "chop: no axe or chainsaw found (hold one, or enable Use inventory tool)" end
	return string.format("chop: %d resources known  ·  %d in range  ·  %d need a better axe",
		d.indexed, d.inRange, d.noTool)
end)
toggle(combat, "auraNearOrigin", "Hit from beside target", "Sends a swing position next to each target instead of yours; needed for long range")
toggle(combat, "useInventoryTool", "Use inventory tool", "Swing with the best axe/sword in your bag when you are not holding one")
W.statusRow(combat, function()
	local eq = equippedItem()
	return string.format("holding %s  ·  accepted %d  ·  rejected %d  ·  open %d  ·  cost %.2f ms/frame",
		eq and eq.Name or "nothing", state.stats.hitOk, state.stats.hitBad, inflight.count, state.perfMs)
end)

-- Survival
local survival = Shell.page("Survival")
W.section(survival, "Campfire")
toggle(survival, "autoFuel", "Auto fuel campfire", "Drops wood, coal, fuel and everything else the fire burns from above, so you see it fall in (wet items skipped)")
slider(survival, "fuelRange", "Fuel search range", 25, RANGE_MAX, 25, rangeFmt)
slider(survival, "dragBatch", "Items per drop", 1, 200, 1)
W.statusRow(survival, function()
	local fire = mainFire()
	local fuel = fire and fire:GetAttribute("FuelRemaining")
	return string.format("fire fuel %s  ·  dropped %d", fuel and string.format("%.0f", fuel) or "?", state.stats.burned)
end)
W.section(survival, "Bring")
toggle(survival, "bringFood", "Bring food", "Drags food items to you")
toggle(survival, "bringItems", "Bring items", "Drags the categories below to you")
toggle(survival, "bringScrap", "Scrap / metal", nil)
toggle(survival, "bringAmmo", "Ammo", nil)
toggle(survival, "bringTools", "Tools / weapons", nil)
slider(survival, "bringRange", "Bring range", 25, RANGE_MAX, 25, rangeFmt)
W.section(survival, "Eat / heal")
toggle(survival, "autoEat", "Auto eat", "Eats the nearest food when hunger is low")
slider(survival, "eatBelow", "Eat below hunger", 20, 190, 5)
toggle(survival, "autoHeal", "Auto heal", "Uses bandages/medkits when health is low")
slider(survival, "healBelow", "Heal below", 10, 90, 5, function(v) return v .. "%" end)
W.section(survival, "Loot")
toggle(survival, "autoChests", "Auto open chests", "Opens unlocked chests within range")
slider(survival, "chestRange", "Chest range", 8, RANGE_MAX, 8, rangeFmt)
toggle(survival, "autoCoins", "Auto collect coins", nil)
slider(survival, "coinRange", "Coin range", 8, RANGE_MAX, 8, rangeFmt)
W.section(survival, "Craft")
local craftButton
local function craftLabel()
	local e = craftEntry()
	if not e then return "Pick blueprint ▸" end
	return string.format("%s  (wood %d, scrap %d) ▸", e.name, e.wood, e.scrap)
end
craftButton = W.button(survival, craftLabel(), "Click to cycle the blueprint", function()
	if #state.craftList == 0 then loadCraftList() end
	local idx = 0
	for i, e in ipairs(state.craftList) do if e.name == settings.craftName then idx = i end end
	local e = state.craftList[(idx % math.max(#state.craftList, 1)) + 1]
	if e then settings.craftName = e.name; saveConfig() end
	craftButton.Text = craftLabel()
end, true)
toggle(survival, "autoCraft", "Auto craft", "Crafts the blueprint whenever camp wood/scrap can pay for it")
W.button(survival, "Craft once", nil, craftOnce, true)
W.statusRow(survival, function()
	return string.format("ate %d  ·  healed %d  ·  brought %d  ·  chests %d  ·  coins %d  ·  crafted %d/%d",
		state.stats.ate, state.stats.healed, state.stats.brought, state.stats.chests,
		state.stats.coins, state.stats.crafted, state.stats.crafted + state.stats.craftBad)
end)
W.note(survival, "Remote features always start OFF after an inject; turn on what you want each session.")

-- Visuals
local visuals = Shell.page("Visuals")
W.section(visuals, "ESP")
toggle(visuals, "espNpc", "Monster / animal ESP", "Name, health and distance with chams")
toggle(visuals, "espPlayers", "Player ESP", nil)
toggle(visuals, "espChests", "Chest ESP", "Unopened chests")
toggle(visuals, "espItems", "Item ESP", "Food green, fuel orange, other white (nearest 80)")
slider(visuals, "espRange", "ESP range", 50, RANGE_MAX, 25, rangeFmt)
W.section(visuals, "World")
toggle(visuals, "fullbright", "Fullbright", "Daylight lighting and no fog; restores on OFF")

-- Player
local player = Shell.page("Player")
W.section(player, "Movement")
toggle(player, "speed", "Speed boost", "Adds speed on top of the game's own walk/sprint")
slider(player, "speedAdd", "Extra speed", 2, 300, 1, function(v) return "+" .. v .. " studs/s" end)
toggle(player, "infJump", "Infinite jump", nil)
toggle(player, "noclip", "Noclip", nil)
toggle(player, "fly", "Fly", "WASD + Space/Ctrl, camera relative")
slider(player, "flySpeed", "Fly speed", 10, 1000, 5, function(v) return v .. " studs/s" end)
toggle(player, "antiAfk", "Anti-AFK", nil)
W.section(player, "Keybinds")
local function bind(key, label)
	W.keybind(player, {
		label = label,
		get = function() return settings[key] ~= "" and Enum.KeyCode[settings[key]] or nil end,
		set = function(kc) settings[key] = kc and kc.Name or ""; saveConfig() end,
	})
end
bind("keyFly", "Toggle fly")
bind("keyNoclip", "Toggle noclip")
bind("keyPanic", "Panic (all OFF)")
bind("keyUnload", "Unload")
W.button(player, "Panic: turn everything OFF", nil, panic, true)

-- Teleport
local tp = Shell.page("Teleport")
W.section(tp, "Places")
W.button(tp, "Campfire", nil, function()
	local fire = mainFire()
	if fire then teleport(pivotPos(fire) + Vector3.new(6, 0, 0)) end
end, true)
W.button(tp, "Nearest unopened chest", nil, function()
	local c = nearestChest()
	if c then teleport(pivotPos(c)) end
end, true)
W.button(tp, "Nearest lost child", nil, function()
	local c = nearestChild()
	if c then teleport(pivotPos(c)) end
end, true)
W.section(tp, "Landmarks")
local landmarkButton
landmarkButton = W.button(tp, "Pick landmark ▸", "Click to cycle", function()
	local list = landmarks()
	if #list == 0 then landmarkButton.Text = "No landmarks loaded"; return end
	state.landmarkIndex = (state.landmarkIndex % #list) + 1
	state.landmark = list[state.landmarkIndex]
	landmarkButton.Text = state.landmark.Name .. " ▸"
end, true)
W.button(tp, "Go to landmark", nil, function()
	local m = state.landmark
	if m and m.Parent then
		local p = m:IsA("Model") and pivotPos(m) or nil
		if not p then
			local part = m:FindFirstChildWhichIsA("BasePart", true)
			p = part and part.Position
		end
		teleport(p)
	end
end, true)

Shell.ready()

for _, key in ipairs({ "fullbright", "noclip" }) do
	if settings[key] then pcall(apply[key], true) end
end

-- ---------------------------------------------------------------- keys

connect(UserInputService.InputBegan, function(input, processed)
	if processed or input.UserInputType ~= Enum.UserInputType.Keyboard then return end
	local name = input.KeyCode.Name
	if name == settings.keyFly then
		setFlag("fly", not settings.fly)
	elseif name == settings.keyNoclip then
		setFlag("noclip", not settings.noclip)
	elseif name == settings.keyPanic then
		panic()
	elseif name == settings.keyUnload and getgenv()[GKEY] then
		getgenv()[GKEY].destroy()
	end
end)

-- ---------------------------------------------------------------- teardown

destroy = function()
	if not state.alive then return true end
	pcall(flushConfig)
	state.alive = false
	for _, c in ipairs(state.conns) do pcall(function() c:Disconnect() end) end
	restoreFullbright()
	restoreNoclip()
	if settings.fly then pcall(apply.fly, false) end
	for model in next, state.esp do clearEsp(model) end
	pcall(function() espScreen:Destroy() end)
	if state.shell then pcall(state.shell.destroy) end
	pcall(closeConfig)
	if getgenv()[GKEY] and getgenv()[GKEY].destroy == destroy then getgenv()[GKEY] = nil end
	Log.info("unloaded")
	return true
end

G[GKEY] = { destroy = destroy, flush = flushConfig, build = BUILD_VERSION }

do
	local armed = {}
	for _, key in ipairs({ "espNpc", "espPlayers", "espChests", "espItems", "fullbright", "speed",
		"infJump", "noclip", "fly", "antiAfk" }) do
		if settings[key] then armed[#armed + 1] = key end
	end
	Log.info(string.format("boot %s resumed: %s; remote features OFF", BUILD_VERSION,
		#armed > 0 and table.concat(armed, " ") or "none"))
end
