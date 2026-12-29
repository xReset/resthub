-- Shared Hub shell v2026-12-29.1 (2026-12-29)
--------------------------------------------------------------------------
-- Retail Tycoon 2 Hub v2026-12-29.1 -- Auto play and Auto build
--
-- Rung 6: fires the game's own remotes. The server sees the packets its own menus send
-- (StockShelf, BuyStorage, Build, HireWorker, NewAdCampaign, BuyLand). Both toggles, pacing,
-- reserve and the three permissions resume as saved.
--
-- Evidence: dump 2026-12-26T09-27-45Z, PlaceId 5865858426, universe 2092410051. Script ids are
-- that dump's. Numbers are read live from GameData (0255), never copied into this file.
--   shelves    0050.lua:691-695 Stock/Restock/EmptyShelfFunction -> CurrentStorage
--   goods      0033.lua BuyStorage(item, amount, instant); instant costs ceil(1.25 x price)
--   building   0163.lua:100-138 TestRun, Build:InvokeServer(requests, nil, options), then the
--              same BuildModule.Build applies the server's answer locally
--   geometry   0163.lua:545-720 footprint = Buildables.Objects.<name>.Tiles
--   land       0071.lua:593 BuyLand(position); workers 0067.lua:1251; driver truck 0067.lua:914
--   ads        0048.lua:434; trash 0088.lua CleanTrash; robbers 0107.lua:853-875
-- Not on the client: how the server decides arrivals and wants. Those are MEASURED here.
-- Anticheat: 0080.lua:48-70 reports every ScreenGui placed in PlayerGui. Nothing here goes there.
-- Re-inject safe: self-teardown on load; K = unload/panic.
--------------------------------------------------------------------------

local BUILD_VERSION = "2026-12-29.1"
local EXPECTED_PLACE = 5865858426
local EXPECTED_GAME = 2092410051
local GKEY = "__RT2_HUB"
local CONFIG_PATH = "configs/rt2_hub.json"

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")

local LP = Players.LocalPlayer
local G = (getgenv and getgenv()) or _G
if game.GameId ~= EXPECTED_GAME or game.PlaceId ~= EXPECTED_PLACE then return end
if type(G[GKEY]) == "table" and type(G[GKEY].destroy) == "function" then
	local ok, done = pcall(G[GKEY].destroy)
	if not ok or done == false then return end
end

local function makeLogger()
	local ok, factory = pcall(function() return loadfile("log.lua")() end)
	if ok and type(factory) == "function" then
		local ok2, logger = pcall(factory, "rt2_hub")
		if ok2 and logger then return logger end
	end
	local rows = {}
	local function add(level, msg)
		rows[#rows + 1] = string.format("[%s] %s", level, tostring(msg))
		if #rows > 400 then table.remove(rows, 1) end
		pcall(writefile, "logs/rt2_hub.log", table.concat(rows, "\n") .. "\n")
	end
	return {
		session = function(msg) rows = {}; add("session", msg) end,
		info = function(msg) add("info", msg) end,
		warn = function(msg) add("warn", msg) end,
		err = function(msg, err) add("err", tostring(msg) .. " " .. tostring(err)) end,
	}
end
local Log = makeLogger()
Log.session(string.format("armed build=%s place=%s all-automation=OFF", BUILD_VERSION, tostring(game.PlaceId)))

-- RT2_BRAIN_BEGIN
-- Pure arithmetic and geometry. No Roblox types: coordinates are plain x (across) and z (depth).
local Brain = {}
Brain.INSTANT = 1.25      -- 0033.lua: ceil(price * 1.25) when delivered straight to the store
Brain.LEARN_MIN = 3       -- minutes watched before measured rates are trusted
Brain.LEARN_CUSTOMERS = 12
Brain.SIDES = {
	N = { dx = 0, dz = 1, wall = 2, ledge = 0 }, S = { dx = 0, dz = -1, wall = 0, ledge = 2 },
	E = { dx = 1, dz = 0, wall = 3, ledge = 3 }, W = { dx = -1, dz = 0, wall = 1, ledge = 1 },
}

local function key(x, z) return x .. "," .. z end
Brain.key = key

local function spin(x, z, rot)
	if rot == 1 then return z, -x elseif rot == 2 then return -x, -z elseif rot == 3 then return -z, x end
	return x, z
end

-- Same result as BuildModule.TileFromPos for a footprint at (cx, cz) turned rot quarter turns.
function Brain.tiles(fp, cx, cz, rot)
	local out = {}
	for i, t in ipairs(fp) do
		local x, z = spin(t.x, t.z, rot)
		out[i] = { x = math.floor(cx + x + 0.5), z = math.floor(cz - z + 0.5), kind = t.kind }
	end
	return out
end

-- Even-sized axes sit on half coordinates.
function Brain.anchor(fp, x, z, rot)
	local ox, oz = spin(fp[1].x, fp[1].z, rot)
	local function half(v) return math.abs(v - math.floor(v) - 0.5) < 0.25 and 0.5 or 0 end
	return x + half(ox), z + half(oz)
end

local STEPS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

-- Tiles joined to the seeds with no wall between them.
function Brain.room(seeds, tileAt, walls, doors)
	local room = { tiles = {}, list = {}, walls = walls, doors = {} }
	local queue = {}
	local function add(x, z)
		local k = key(x, z)
		if room.tiles[k] then return end
		local t = tileAt(x, z)
		if not t then return end
		t.x, t.z = x, z
		room.tiles[k] = t
		room.list[#room.list + 1] = t
		queue[#queue + 1] = t
	end
	for _, s in ipairs(seeds) do add(s.x, s.z) end
	local head = 1
	while queue[head] do
		local t = queue[head]
		head = head + 1
		for _, d in ipairs(STEPS) do
			local wk = key(t.x + d[1] / 2, t.z + d[2] / 2)
			if walls[wk] then
				if doors[wk] then t.door = true end
			else
				add(t.x + d[1], t.z + d[2])
			end
		end
	end
	for _, t in ipairs(room.list) do if t.door then room.doors[#room.doors + 1] = t end end
	return room
end

local function reach(room, extra)
	local seen, queue, count = {}, {}, 0
	local function add(t)
		local k = key(t.x, t.z)
		if seen[k] or t.blocked or extra[k] then return end
		seen[k] = true
		count = count + 1
		queue[#queue + 1] = t
	end
	-- One door only: a shelf row must not split the shop into two halves with a door each.
	if room.doors[1] then add(room.doors[1]) end
	local head = 1
	while queue[head] do
		local t = queue[head]
		head = head + 1
		for _, d in ipairs(STEPS) do
			local nextTile = room.tiles[key(t.x + d[1], t.z + d[2])]
			if nextTile and not room.walls[key(t.x + d[1] / 2, t.z + d[2] / 2)] then add(nextTile) end
		end
	end
	return count
end
Brain.reach = reach

-- nil when the object cannot stand there; otherwise a cost in floor tiles (lower packs tighter).
function Brain.fit(room, tiles)
	local own, score = {}, 0
	for _, t in ipairs(tiles) do own[key(t.x, t.z)] = t end
	for _, t in ipairs(tiles) do
		local floor = room.tiles[key(t.x, t.z)]
		if not floor or floor.door then return nil end
		if floor.occ and not (floor.passive and t.kind == "passive") then return nil end
		if floor.blocked then return nil end
		if not floor.occ then score = score + 3 end
		for _, d in ipairs(STEPS) do
			local wall = room.walls[key(t.x + d[1] / 2, t.z + d[2] / 2)]
			local nk = key(t.x + d[1], t.z + d[2])
			if own[nk] and wall then return nil end
			if t.kind == "blocked" and not own[nk] and (wall or (room.tiles[nk] and room.tiles[nk].blocked)) then
				score = score - 1
			end
		end
	end
	return score
end

-- Every free tile a shopper could reach before must stay reachable afterwards.
function Brain.keepsPaths(room, tiles)
	local extra, lost = {}, 0
	for _, t in ipairs(tiles) do
		if t.kind == "blocked" then extra[key(t.x, t.z)] = true; lost = lost + 1 end
	end
	if #room.doors == 0 then return false end
	room.open = room.open or reach(room, {})
	return reach(room, extra) == room.open - lost
end

function Brain.places(room, fp, limit)
	local out = {}
	for _, t in ipairs(room.list) do
		for rot = 0, 3 do
			local cx, cz = Brain.anchor(fp, t.x, t.z, rot)
			local tiles = Brain.tiles(fp, cx, cz, rot)
			local score = Brain.fit(room, tiles)
			if score then out[#out + 1] = { x = cx, z = cz, rot = rot, score = score, tiles = tiles } end
		end
	end
	table.sort(out, function(a, b)
		if a.score ~= b.score then return a.score < b.score end
		if a.z ~= b.z then return a.z > b.z end
		if a.x ~= b.x then return a.x < b.x end
		return a.rot < b.rot
	end)
	local good = {}
	for i, p in ipairs(out) do
		if i > 80 then break end
		if Brain.keepsPaths(room, p.tiles) then
			good[#good + 1] = p
			if #good >= (limit or 4) then break end
		end
	end
	return good
end

-- A straight extension of one side of the room, or nil when that side is not straight.
function Brain.strip(room, side, depth)
	local s = Brain.SIDES[side]
	local edge, lo, hi, row
	for _, t in ipairs(room.list) do
		local out = t.x * s.dx + t.z * s.dz
		if edge == nil or out > edge then edge = out end
	end
	if edge == nil then return nil end
	row = {}
	for _, t in ipairs(room.list) do
		if t.x * s.dx + t.z * s.dz == edge then
			local along = s.dx ~= 0 and t.z or t.x
			row[along] = t
			lo, hi = math.min(lo or along, along), math.max(hi or along, along)
		end
	end
	local plan = { side = side, tiles = {}, oldEdge = {}, newWalls = {}, area = (hi - lo + 1) * depth }
	local function point(out, along)
		if s.dx ~= 0 then return out * s.dx, along end
		return along, out * s.dz
	end
	for along = lo, hi do
		if not row[along] then return nil end
		if row[along].door then return nil end
		local x, z = point(edge + 0.5, along)
		plan.oldEdge[#plan.oldEdge + 1] = { x = x, z = z }
		x, z = point(edge + depth + 0.5, along)
		plan.newWalls[#plan.newWalls + 1] = { x = x, z = z, side = side }
		for d = 1, depth do
			x, z = point(edge + d, along)
			plan.tiles[#plan.tiles + 1] = { x = x, z = z }
		end
	end
	local low, high = s.dx ~= 0 and "S" or "W", s.dx ~= 0 and "N" or "E"
	for d = 1, depth do
		local x, z = point(edge + d, lo - 0.5)
		plan.newWalls[#plan.newWalls + 1] = { x = x, z = z, side = low }
		x, z = point(edge + d, hi + 0.5)
		plan.newWalls[#plan.newWalls + 1] = { x = x, z = z, side = high }
	end
	local x1, z1 = point(edge + 1, lo)
	local x2, z2 = point(edge + depth, hi)
	plan.x1, plan.x2 = math.min(x1, x2), math.max(x1, x2)
	plan.z1, plan.z2 = math.min(z1, z2), math.max(z1, z2)
	return plan
end

-- ---- economy
-- Share of measured shoppers whose cash covers the price, with one imagined yes and one no.
function Brain.afford(budgets, price)
	local hits = 0
	for _, cash in ipairs(budgets) do if cash >= price then hits = hits + 1 end end
	return (hits + 1) / (#budgets + 2)
end

function Brain.margin(row, instant)
	return row.sell - row.buy * (instant and Brain.INSTANT or 1)
end

-- Expected profit from one shopper who wants this item. A second shelf of the same item adds
-- only a share of the first, so it is divided by the shelves already carrying it.
function Brain.value(row, ctx, copies)
	local margin = Brain.margin(row, ctx.instant)
	if margin <= 0 then return 0 end
	return margin * Brain.afford(ctx.budgets, row.sell) / (1 + (copies or 0))
end

-- ctx: rows, budgets, counts[variant], instant, priceCap, cash, storage[item]
function Brain.pick(ctx, shelf)
	local best, bestValue
	for _, row in ipairs(ctx.rows) do
		local cap = shelf == nil or row.shelves[shelf]
		local unit = row.buy * (ctx.instant and Brain.INSTANT or 1)
		local have = (ctx.storage and ctx.storage[row.item] or 0) > 0
		if cap and (not ctx.priceCap or row.sell <= ctx.priceCap) and (have or not ctx.cash or unit <= ctx.cash) then
			local v = Brain.value(row, ctx, ctx.counts[row.variant])
			if v > 0 and (not bestValue or v > bestValue or (v == bestValue and row.variant < best.variant)) then
				best, bestValue = row, v
			end
		end
	end
	return best, bestValue or 0
end

-- Units worth holding on a shelf: ten minutes of its measured sales, never under three.
function Brain.target(cap, soldPerMinute)
	return math.min(cap, math.max(3, math.ceil((soldPerMinute or 0) * 10) + 1))
end

-- needs: {item, n, unit, volume, value}. Highest profit per dollar first, inside cash and room.
function Brain.orders(needs, cash, room)
	table.sort(needs, function(a, b)
		local x, y = a.value / a.unit, b.value / b.unit
		if x ~= y then return x > y end
		return a.item < b.item
	end)
	local out, short = {}, false
	for _, need in ipairs(needs) do
		local fits = need.volume > 0 and math.floor(room / need.volume) or need.n
		local n = math.min(need.n, math.floor(cash / need.unit), fits)
		if fits < need.n and math.floor(cash / need.unit) > fits then short = true end
		if n > 0 then
			out[#out + 1] = { item = need.item, n = n, cost = n * need.unit }
			cash = cash - math.ceil(n * need.unit)
			room = room - n * need.volume
		end
	end
	return out, short
end

-- Extra gross from more shoppers and higher prices, less the goods those shoppers take.
function Brain.adGain(ad, sales, goods)
	return ((ad.customers * ad.price - 1) * sales - (ad.customers - 1) * goods) * ad.minutes - ad.cost
end

-- candidates: {name, cost, gain per minute, first}. Shortest payback wins; when it is still too
-- dear, a cheaper one may go first only if its payback is within 1.5x.
function Brain.choose(list, cash, maxPayback)
	local ranked = {}
	for _, c in ipairs(list) do
		c.payback = c.first and 0 or (c.gain > 0 and c.cost / c.gain or math.huge)
		if c.payback <= maxPayback then ranked[#ranked + 1] = c end
	end
	table.sort(ranked, function(a, b)
		if a.payback ~= b.payback then return a.payback < b.payback end
		if a.cost ~= b.cost then return a.cost < b.cost end
		return a.name < b.name
	end)
	local best = ranked[1]
	if not best then return nil, nil end
	if best.cost <= cash then return best, best end
	if best.first then return nil, best end
	for i = 2, #ranked do
		if ranked[i].cost <= cash and ranked[i].payback <= best.payback * 1.5 then return ranked[i], best end
	end
	return nil, best
end

-- Which fixture answers a shopper's complaint, and how much of a sale one complaint is worth.
-- Losing the loan or the till loses the sale; comfort complaints are counted at a quarter.
local FIXES = {
	{ "finance", "Desk_FinanceRep", 1 }, { "loan", "Desk_FinanceRep", 1 },
	{ "scooter", "ScooterCharger", 0.25 }, { "basket", "BasketHolder", 0.25 }, { "cart", "ShoppingCartReturn", 0.25 },
	{ "trash", "TrashCan2", 0.25 }, { "bathroom", "Bathroom_Small", 0.25 }, { "restroom", "Bathroom_Small", 0.25 },
	{ "toilet", "Bathroom_Small", 0.25 }, { "checkout", "SelfCheckout", 1 }, { "register", "SelfCheckout", 1 },
	{ "queue", "SelfCheckout", 1 }, { "parking", "ParkingSpot", 1 }, { "bench", "Cheap Bench", 0.25 },
}
function Brain.fix(text)
	text = string.lower(tostring(text))
	if string.find(text, "out of stock", 1, true) then return nil end
	for _, row in ipairs(FIXES) do
		if string.find(text, row[1], 1, true) then return row[2], row[3] end
	end
	return nil
end
-- RT2_BRAIN_END

-- ---------------------------------------------------------------- config
local CFG = {
	autoPlay = false, autoBuild = false,
	reserve = 250, maxPayback = 60, pace = 2,
	hire = true, ads = true, land = true,
	panelX = -310, panelY = -240,
}
local LIMITS = {
	reserve = { 0, 100000 }, maxPayback = { 5, 240 }, pace = { 1, 10 },
	panelX = { -2000, 2000 }, panelY = { -2000, 2000 },
}
pcall(function()
	if not isfile(CONFIG_PATH) then return end
	local saved = HttpService:JSONDecode(readfile(CONFIG_PATH))
	if type(saved) ~= "table" then return end
	for name, default in next, CFG do
		local value, lim = saved[name], LIMITS[name]
		if type(value) == type(default) and value == value then
			CFG[name] = lim and math.clamp(value, lim[1], lim[2]) or value
		end
	end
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
	alive = true, build = BUILD_VERSION, autoPlay = CFG.autoPlay, autoBuild = CFG.autoBuild,
	play = CFG.autoPlay and "Starting" or "Off", plan = CFG.autoBuild and "Starting" or "Off", conns = {},
	bought = 0, stocked = 0, built = 0, spent = 0, trash = 0, robbers = 0,
}

-- ---------------------------------------------------------------- game access
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 30)
local GameData, BuildModule, Functions
local function need(name)
	local ok, mod = pcall(function() return require(ReplicatedStorage:WaitForChild(name, 10)) end)
	if ok and type(mod) == "table" then return mod end
	Log.err("cannot load " .. name, mod)
end
GameData, BuildModule, Functions = need("GameData"), need("BuildModule"), need("Functions")

local function shared()
	local ok, env = pcall(function() return getrenv()._G end)
	return ok and type(env) == "table" and env or nil
end

-- The player's own, fully loaded store; nil while visiting another one or while building by hand.
local function store()
	local g = shared()
	local d = g and g.Data
	if type(d) ~= "table" or not g.Plot or not g.Plot.PrimaryPart then return nil, "Waiting for your store" end
	if d.ActivePlot then return nil, "Paused: you are managing another store" end
	if not (d.Tiles and d.Objects and d.Walls and d.Cash and d.Storage and d.LockedLand) then return nil, "Waiting for your store" end
	return { g = g, d = d, plot = g.Plot, num = tonumber(string.match(g.Plot.Name, "%d+")) }
end

local function same(a, b)
	return a and b and a.plot == b.plot and a.d == b.d
end

-- InvokeServer that cannot hang the loop. Returns ok, then the server's values.
local function ask(name, ...)
	local r = Remotes and Remotes:FindFirstChild(name)
	if not r then Log.warn("missing remote " .. name); return false end
	local args, result = table.pack(...), nil
	task.spawn(function()
		result = table.pack(pcall(function() return r:InvokeServer(table.unpack(args, 1, args.n)) end))
	end)
	local limit = os.clock() + 12
	while not result and S.alive and os.clock() < limit do task.wait(0.05) end
	if not result then Log.warn(name .. " gave no answer in 12 s"); return false end
	if not result[1] then Log.err(name, result[2]); return false end
	return true, table.unpack(result, 2, result.n)
end
local function tell(name, ...)
	local r = Remotes and Remotes:FindFirstChild(name)
	if not r then return false end
	local ok, err = pcall(r.FireServer, r, ...)
	if not ok then Log.err(name, err) end
	return ok
end

local nextAt = {}
local function due(name, seconds)
	local now = os.clock()
	if (nextAt[name] or 0) > now then return false end
	nextAt[name] = now + seconds
	return true
end
local function hold(name, seconds) nextAt[name] = os.clock() + seconds end

-- ---------------------------------------------------------------- goods
-- Sellables.<category>.Variants.<variant>.<shelf>.Items: one child per unit the shelf holds.
local Catalog
local function catalog()
	if Catalog then return Catalog end
	local shelves = {}
	local folder = ReplicatedStorage:FindFirstChild("Sellables")
	if not folder then return nil end
	for _, category in ipairs(folder:GetChildren()) do
		local variants = category:FindFirstChild("Variants")
		for _, variant in ipairs(variants and variants:GetChildren() or {}) do
			for _, shelf in ipairs(variant:GetChildren()) do
				local items = shelf:FindFirstChild("Items")
				if items and #items:GetChildren() > 0 then
					shelves[variant.Name] = shelves[variant.Name] or {}
					shelves[variant.Name][shelf.Name] = #items:GetChildren()
				end
			end
		end
	end
	local rows, byName = {}, {}
	for _, item in pairs(GameData.Sellables) do
		for _, variant in pairs(item.Variants or {}) do
			local row = { variant = variant, item = item.Name, buy = item.BuyPrice, base = item.SellPrice, sell = item.SellPrice,
				volume = item.Volume or 0, pass = item.Gamepass, holiday = item.Holiday, shelves = shelves[variant] or {} }
			if type(row.buy) == "number" and type(row.base) == "number" then rows[#rows + 1] = row; byName[variant] = row end
		end
	end
	Catalog = { rows = rows, byName = byName }
	return Catalog
end

local function rush(item)
	for _, name in ipairs({ "DemandItem1", "DemandItem2" }) do
		local v = ReplicatedStorage:FindFirstChild(name)
		local price = v and v:FindFirstChild("SellPrice")
		if v and v.Value == item and price and price.Value > 0 then return price.Value end
	end
end

local function sellable(st)
	local c = catalog()
	if not c then return {} end
	local out = {}
	for _, row in ipairs(c.rows) do
		row.sell = rush(row.item) or row.base
		local open = not row.pass or (st.d.Gamepasses and st.d.Gamepasses[row.pass])
		if open and row.holiday then
			local ok, on = pcall(Functions.IsHoliday, row.holiday)
			open = ok and on
		end
		if open and next(row.shelves) then out[#out + 1] = row end
	end
	return out
end

local function shelvesOf(st)
	local out, c = {}, catalog()
	local folder = st.plot:FindFirstChild("Objects")
	if not (folder and c) then return out end
	for _, floor in ipairs(folder:GetChildren()) do
		for _, model in ipairs(floor:GetChildren()) do
			local kind, amount = model:FindFirstChild("Sellable"), model:FindFirstChild("SellableAmount")
			if kind and amount then
				local row = c.byName[kind.Value]
				out[#out + 1] = { model = model, name = model.Name, variant = row and kind.Value or nil, row = row,
					amount = amount.Value, cap = row and row.shelves[model.Name] or 0 }
			end
		end
	end
	return out
end

-- ---------------------------------------------------------------- measuring the shop
-- The server's arrival and want formulas are not on the client, so watch what happens.
-- `clock` counts minutes actually spent watching this store.
local WINDOW = 15
local Seen = { clock = 0, arrivals = {}, sold = {}, problems = {}, cash = {}, order = {}, last = {}, told = {}, ratings = {} }
local function forget(list)
	while list[1] and list[1].t < Seen.clock - WINDOW do table.remove(list, 1) end
end
local function minutes() return math.max(0.5, math.min(Seen.clock, WINDOW)) end

local function resetSeen(st)
	Seen = { store = st, clock = 0, arrivals = {}, sold = {}, problems = {}, cash = {}, order = {}, last = {}, told = {}, ratings = {} }
end

local ownDrops = setmetatable({}, { __mode = "k" }) -- shelves we emptied ourselves this pass
local function watch(st, dt)
	if not same(Seen.store, st) then resetSeen(st) end
	if st.g.CurrentPlotNum ~= st.num then Seen.last = {}; return end -- shoppers stream only at the store you stand in
	Seen.clock = Seen.clock + dt / 60
	local customers = st.d.NPCs and st.d.NPCs.Customers or {}
	local present, ratings, count = {}, {}, 0
	for _, npc in pairs(customers) do
		local id = tostring(npc.Num) .. "|" .. tostring(npc.Name)
		present[id] = true
		local cash = (tonumber(npc.Cash) or 0) + (tonumber(npc.ReservedCash) or 0)
		if not Seen.cash[id] then
			Seen.arrivals[#Seen.arrivals + 1] = { t = Seen.clock }
			Seen.order[#Seen.order + 1] = id
			Seen.cash[id] = cash
			if #Seen.order > 80 then
				local old = table.remove(Seen.order, 1)
				Seen.cash[old] = nil
				Seen.told[old] = nil
			end
		else
			Seen.cash[id] = math.max(Seen.cash[id], cash)
		end
		local told = Seen.told[id] or {}
		Seen.told[id] = told
		for _, entry in pairs(npc.EmotionProblems and npc.EmotionProblems.Entries or {}) do
			local text = tostring(entry.Category) .. ": " .. tostring(entry.Text)
			if not told[text] then
				told[text] = true
				Seen.problems[#Seen.problems + 1] = { t = Seen.clock, text = text }
			end
		end
		if type(npc.Ratings) == "table" then
			count = count + 1
			for name, v in pairs(npc.Ratings) do if type(v) == "number" then ratings[name] = (ratings[name] or 0) + v end end
		end
	end
	if count > 0 then
		for name, v in pairs(ratings) do ratings[name] = v / count end
		Seen.ratings = ratings
	end
	local last = {}
	for _, shelf in ipairs(shelvesOf(st)) do
		local before = Seen.last[shelf.model]
		if before and before.variant == shelf.variant and shelf.amount < before.amount and not ownDrops[shelf.model] then
			Seen.sold[#Seen.sold + 1] = { t = Seen.clock, n = before.amount - shelf.amount, row = shelf.row }
		end
		ownDrops[shelf.model] = nil
		last[shelf.model] = { variant = shelf.variant, amount = shelf.amount }
	end
	Seen.last = last
	forget(Seen.arrivals); forget(Seen.sold); forget(Seen.problems)
end

local function budgets()
	local out = {}
	for _, id in ipairs(Seen.order) do out[#out + 1] = Seen.cash[id] end
	return out
end
local function soldPerMinute(variant)
	local n = 0
	for _, e in ipairs(Seen.sold) do if not variant or e.row.variant == variant then n = n + e.n end end
	return n / minutes()
end

local function wages(st)
	local total = 0
	for role, list in pairs(st.d.Workers or {}) do
		local salary = 0
		for _, w in pairs(GameData.Workers) do if w.Name == role then salary = w.Salary end end
		for _, worker in pairs(list) do
			if type(worker) == "table" and not worker.Disabled and not worker.Robot then total = total + salary end
		end
	end
	return total
end

-- The game's own five-minute ledger; only closed windows count. Dollars per minute.
local function ledger(st)
	local sales, goods, n = 0, 0, 0
	for i = 2, 4 do
		local w = st.d.RevenueStats and st.d.RevenueStats[i]
		if w and w.CashIn and w.CashOut then
			n = n + 1
			sales = sales + (w.CashIn.Sales or 0)
			goods = goods + (w.CashOut.Goods or 0)
		end
	end
	if n == 0 then return 0, 0 end
	return sales / (n * 5), goods / (n * 5)
end

local function economy(st)
	local e = { instant = S.instant ~= false }
	local gross, margin = 0, 0
	for _, x in ipairs(Seen.sold) do
		gross = gross + x.n * x.row.sell
		margin = margin + x.n * Brain.margin(x.row, e.instant)
	end
	e.sales, e.goods = ledger(st)
	if e.sales == 0 then e.sales = gross / minutes() end -- no closed window yet
	e.wages = wages(st)
	e.share = gross > 0 and margin / gross or 0.3
	e.profit = e.sales * e.share - e.wages
	e.arrivals = #Seen.arrivals / minutes()
	e.units = soldPerMinute()
	e.unitMargin = e.units > 0 and margin / minutes() / e.units or 0
	e.reserve = math.max(CFG.reserve, 2 * e.wages)
	e.budgets = budgets()
	e.learned = Seen.clock >= Brain.LEARN_MIN and #e.budgets >= Brain.LEARN_CUSTOMERS
	return e
end

local function context(st, e, shelves)
	local ctx = { rows = sellable(st), budgets = e.budgets, counts = {}, instant = e.instant, storage = st.d.Storage,
		cash = math.max(0, st.d.Cash - e.reserve) }
	local top = 0
	for _, shelf in ipairs(shelves) do
		if shelf.variant then
			ctx.counts[shelf.variant] = (ctx.counts[shelf.variant] or 0) + 1
			top = math.max(top, shelf.row.sell)
		end
	end
	-- Until enough shoppers have been measured, stay at prices this shop already carries.
	if not e.learned then ctx.priceCap = math.max(top, st.d.Cash / 4) end
	return ctx
end

-- ---------------------------------------------------------------- Auto play
local plannedFor = setmetatable({}, { __mode = "k" }) -- shelf model -> catalogue row it will carry
local idleSince = setmetatable({}, { __mode = "k" })

local function sum(tree, item)
	local n = 0
	for name, v in pairs(tree or {}) do
		if type(v) == "table" then n = n + sum(v, item) elseif name == item and type(v) == "number" then n = n + v end
	end
	return n
end

local function setStorage(d, value) if type(value) == "number" then d.CurrentStorage = value end end

local function stockTick(st, e)
	local shelves = shelvesOf(st)
	local ctx = context(st, e, shelves)
	local needs, refill = {}, {}
	local function want(row, n)
		for _, x in ipairs(needs) do if x.item == row.item then x.n = x.n + n; return end end
		needs[#needs + 1] = { item = row.item, n = n, unit = row.buy * (e.instant and Brain.INSTANT or 1),
			volume = row.volume, value = Brain.value(row, ctx, 0) }
	end
	local acted
	for _, shelf in ipairs(shelves) do
		local row = shelf.row
		if row then ctx.counts[row.variant] = ctx.counts[row.variant] - 1 end
		local best, bestValue = Brain.pick(ctx, shelf.name)
		local own = row and Brain.value(row, ctx, ctx.counts[row.variant]) or 0
		local previous = plannedFor[shelf.model]
		if previous and not (previous.shelves[shelf.name] and Brain.value(previous, ctx, ctx.counts[previous.variant]) >= bestValue * 0.8) then
			previous = nil
		end
		local swap = best and best ~= row and (not row or (e.learned and bestValue >= own * 1.25)) and (previous or best) or nil
		-- Ten watched minutes without one sale: this item is dead stock here.
		if row and shelf.amount > 0 and soldPerMinute(row.variant) == 0 then
			idleSince[shelf.model] = idleSince[shelf.model] or Seen.clock
		else
			idleSince[shelf.model] = nil
		end
		local dead = swap and row and idleSince[shelf.model] and Seen.clock - idleSince[shelf.model] >= 10
		if dead and not acted then
			ownDrops[shelf.model] = true
			local ok, storage = ask("EmptyShelfFunction", { shelf.model })
			if ok then setStorage(st.d, storage); idleSince[shelf.model] = nil end
			Log.info("cleared unsold " .. row.variant)
			acted = "Clearing unsold " .. row.variant
		end
		if swap and (shelf.amount == 0 or not row) then
			plannedFor[shelf.model] = swap
			ctx.counts[swap.variant] = (ctx.counts[swap.variant] or 0) + 1
			local cap = swap.shelves[shelf.name]
			want(swap, Brain.target(cap, soldPerMinute(swap.variant)))
			if (st.d.Storage[swap.item] or 0) > 0 and not acted then
				local ok, storage = ask("StockShelfFunction", { shelf.model }, { swap.variant })
				if ok then
					setStorage(st.d, storage)
					plannedFor[shelf.model] = nil
					S.stocked = S.stocked + 1
					Log.info(string.format("shelf %s -> %s value=%.0f was=%.0f", shelf.name, swap.variant, bestValue, own))
				end
				acted = "Stocking " .. swap.variant
			end
		elseif row then
			plannedFor[shelf.model] = nil
			ctx.counts[row.variant] = ctx.counts[row.variant] + 1
			local missing = Brain.target(shelf.cap, soldPerMinute(row.variant)) - shelf.amount
			-- A clearly better item is waiting: let this one sell out instead of refilling it.
			if missing > 0 and not swap then
				want(row, missing)
				if (st.d.Storage[row.item] or 0) > 0 then refill[#refill + 1] = shelf.model end
			end
		end
	end
	if #refill > 0 and due("refill", 3) then
		local ok, storage = ask("RestockShelfFunction", refill)
		if ok then setStorage(st.d, storage); S.stocked = S.stocked + #refill end
		acted = acted or string.format("Refilling %d shelves", #refill)
	end

	-- Buy what the shelves can sell, counting everything already owned or on its way.
	local open = {}
	for _, n in ipairs(needs) do
		n.n = n.n - (st.d.Storage[n.item] or 0) - sum(st.d.VehicleStorage, n.item) - (e.instant and 0 or sum(st.d.DockStorage, n.item))
		if n.n > 0 and n.value > 0 then open[#open + 1] = n end
	end
	local room = (st.d.MaxStorage or 0) - (st.d.CurrentStorage or 0)
	local orders, short = Brain.orders(open, st.d.Cash - e.reserve, room)
	S.storageShort = short
	if #orders > 0 and due("buy", CFG.pace) then
		local o = orders[1]
		local before = st.d.Cash
		local r = table.pack(ask("BuyStorage", o.item, o.n, e.instant))
		if r[1] and type(r[2]) == "table" then
			local d = st.d
			d.Storage, d.MaxStorage, d.CurrentStorage = r[2], r[3] or d.MaxStorage, r[4] or d.CurrentStorage
			d.VehicleStorage, d.VehicleMaxStorage, d.VehicleCurrentStorage = r[5] or d.VehicleStorage, r[6], r[7]
			d.DockStorage, d.DockCurrentStorage = r[8] or d.DockStorage, r[9] or d.DockCurrentStorage
			S.bought = S.bought + o.n
			Log.info(string.format("bought %d %s cost=%.0f instant=%s cash=%.0f", o.n, o.item, o.cost, tostring(e.instant), before))
			acted = string.format("Bought %d %s", o.n, o.item)
		else
			hold("buy", 15)
			Log.warn("purchase refused: " .. o.item)
		end
	elseif #open > 0 and #orders == 0 and not acted then
		acted = short and "Storage is full" or "Waiting for cash to buy " .. open[1].item
	end
	return acted
end

local function cleanTick(st)
	if st.g.CurrentPlotNum ~= st.num then return end
	if due("trash", 1) then
		for _, t in pairs(st.d.Trash or {}) do
			if t.Coordinate and due("trash" .. tostring(t.Coordinate), 10) then
				tell("CleanTrash", st.num, t.Coordinate)
				S.trash = S.trash + 1
				break
			end
		end
	end
	-- Only while the game itself shows the Arrest prompt on that shopper.
	local npcs = workspace:FindFirstChild("NPCModel")
	for _, npc in pairs(st.d.NPCs and st.d.NPCs.Customers or {}) do
		local model = npc.Robber and not npc.Arrested and npcs and npcs:FindFirstChild("NPC_" .. tostring(npc.Num))
		local prompt = model and model:FindFirstChild("ArrestPrompt", true)
		if prompt and prompt.Enabled and due("robber" .. tostring(npc.Num), 8) then
			local ok, caught = ask("ArrestRobber", npc.Num)
			if ok and caught then S.robbers = S.robbers + 1 end
			Log.info("arrest " .. tostring(npc.Num) .. " -> " .. tostring(caught))
			return "Stopping a thief"
		end
	end
end

local function count(st, names)
	local n = 0
	for _, floor in pairs(st.d.Objects) do
		for _, o in pairs(floor) do if names[o.Name] then n = n + 1 end end
	end
	return n
end
local function staff(st, role)
	local n = 0
	for _ in pairs(st.d.Workers and st.d.Workers[role] or {}) do n = n + 1 end
	return n
end

-- 0067.lua:64-150: the same applicant sheet the hiring menu builds.
local function applicant(st, role)
	local male = math.random(1, 2) == 1
	local first, last = male and GameData.NamesMale or GameData.NamesFemale, GameData.LastNames
	local a, b = math.random(#first), math.random(#last)
	local npc = { Robot = false, Type = role, Age = math.random(18, 50), Male = male, Name = first[a] .. " " .. last[b],
		NameTable = { a, b }, Face = GameData.Faces[math.random(#GameData.Faces)], Shirt = "Polo", Pants = "TrackPants",
		ShirtColor = st.d.StoreColor, PantsColor = Color3.fromRGB(213, 205, 166), Hats = {} }
	return npc
end

local function hire(st, e, role, why)
	local salary
	for _, w in pairs(GameData.Workers) do if w.Name == role then salary = w.Salary end end
	if not salary or st.d.Cash - salary * 10 < e.reserve or not due("hire", 30) then return end
	local ok, workers = ask("HireWorker", role, applicant(st, role), false)
	if not ok or type(workers) ~= "table" then Log.warn("hire refused: " .. role); hold("hire", 120); return end
	st.d.Workers = workers
	Log.info("hired " .. role .. " because " .. why)
	return "Hired a " .. role
end

local function problemRate(fixture)
	local n = 0
	for _, p in ipairs(Seen.problems) do if Brain.fix(p.text) == fixture then n = n + 1 end end
	return n / minutes()
end

local function staffTick(st, e)
	if not CFG.hire or not e.learned then return end
	local manned = count(st, { BasicCheckout = true, DeluxeCheckout = true, DeluxeCheckout_Flipped = true })
	if manned > staff(st, "Cashier") and (e.profit > 30 or count(st, { SelfCheckout = true }) == 0) then
		return hire(st, e, "Cashier", "a till has nobody on it")
	end
	if count(st, { Desk_FinanceRep = true }) > staff(st, "Finance Rep") then
		return hire(st, e, "Finance Rep", "the finance desk is empty")
	end
	-- Dock goods are a fifth cheaper than instant ones; a driver earns that back past his $30 a minute.
	local spare
	for i, v in pairs(st.d.Vehicles or {}) do if not v.Worker then spare = i; break end end
	local drivers = st.d.Workers and st.d.Workers["Delivery Driver"] or {}
	local saving = e.goods * (1 - 1 / Brain.INSTANT)
	if spare and staff(st, "Delivery Driver") == 0 and not S.dockFailed and saving > 45 then
		return hire(st, e, "Delivery Driver", string.format("dock prices save $%.0f a minute", saving))
	end
	for _, w in pairs(drivers) do
		local has = false
		for _, v in pairs(st.d.Vehicles or {}) do if v.Worker == w.Num then has = true end end
		if not has and spare then
			tell("SetVehicleWorker", spare, w.Num)
			st.d.Vehicles[spare].Worker = w.Num
			Log.info("driver " .. tostring(w.Num) .. " got vehicle " .. tostring(spare))
			return "Gave the driver a truck"
		end
	end
	local relief = problemRate("TrashCan2") * 0.25 * e.unitMargin
	if relief > 30 and staff(st, "Janitor") == 0 then return hire(st, e, "Janitor", "full trash cans cost more than his pay") end
end

-- Order from the dock only while a driver with a truck keeps emptying it.
local dock = { at = 0, amount = 0 }
local function deliveryMode(st)
	local works = false
	for _, w in pairs(st.d.Workers and st.d.Workers["Delivery Driver"] or {}) do
		for _, v in pairs(st.d.Vehicles or {}) do if not w.Disabled and v.Worker == w.Num then works = true end end
	end
	local waiting = tonumber(st.d.DockCurrentStorage) or 0
	if waiting == 0 or waiting < dock.amount then dock.at = Seen.clock end
	dock.amount = waiting
	if works and waiting > 0 and Seen.clock - dock.at > 5 and not S.dockFailed then
		S.dockFailed = true
		Log.warn("dock stock did not move in 5 minutes; back to instant delivery")
	end
	S.instant = not works or S.dockFailed == true
end

local function adTick(st, e)
	if not CFG.ads or not e.learned or (tonumber(st.d.AdCampaignTimeRemaining) or 0) > 0 or not due("ads", 30) then return end
	local best, gain
	for i, ad in ipairs(GameData.AdCampaigns) do
		local g = Brain.adGain({ customers = ad.CustomerMultiplier, price = ad.PriceMultiplier, minutes = ad.Time / 60, cost = ad.Price }, e.sales, e.goods)
		if g > ad.Price * 0.2 and st.d.Cash - ad.Price >= e.reserve and (not gain or g / ad.Time > gain) then best, gain = i, g / ad.Time end
	end
	if not best then return end
	local ok, started = ask("NewAdCampaign", best)
	if ok and started then
		st.d.AdCampaign, st.d.AdCampaignTimeRemaining = best, GameData.AdCampaigns[best].Time
		Log.info(string.format("ad %d expected=%.0f sales/min=%.0f", best, gain * GameData.AdCampaigns[best].Time, e.sales))
		return "Started an ad"
	end
end

local function playTick(st, e)
	if due("open", 30) then
		local info = ReplicatedStorage:FindFirstChild("StoreInfo")
		info = info and info:FindFirstChild(LP.Name)
		local open = info and info:FindFirstChild("Open")
		if open and open.Value == false then tell("SetStoreOpen", true); Log.info("opened the store") end
	end
	deliveryMode(st)
	local did = cleanTick(st)
	if due("stock", CFG.pace) then did = stockTick(st, e) or did end
	did = staffTick(st, e) or did
	did = adTick(st, e) or did
	S.play = did or (e.learned and "Running the store" or string.format("Watching shoppers: %d of %d", math.min(#e.budgets, Brain.LEARN_CUSTOMERS), Brain.LEARN_CUSTOMERS))
end

-- ---------------------------------------------------------------- Auto build
local Prints = {}
local function footprint(name)
	if Prints[name] ~= nil then return Prints[name] or nil end
	local folder = ReplicatedStorage:FindFirstChild("Buildables")
	folder = folder and folder:FindFirstChild("Objects")
	local model = folder and folder:FindFirstChild(name)
	local tiles = model and model:FindFirstChild("Tiles")
	if not (tiles and model.PrimaryPart) then Prints[name] = false; return nil end
	local fp, solid = {}, false
	for _, part in ipairs(tiles:GetChildren()) do
		local p = model.PrimaryPart.CFrame:PointToObjectSpace(part.Position)
		local kind = part:FindFirstChild("Blocked") and "blocked" or part:FindFirstChild("Passive") and "passive" or "open"
		solid = solid or kind == "blocked"
		fp[#fp + 1] = { x = p.X / GameData.TileSize, z = p.Z / GameData.TileSize, kind = kind }
	end
	fp.solid = solid
	Prints[name] = #fp > 0 and fp or false
	return Prints[name] or nil
end

local function wallMap(d, floor)
	local walls, doors = {}, {}
	for x, column in pairs(d.Walls[floor] or {}) do
		for z, wall in pairs(column) do
			local isDoor = string.find(wall.Name, "Door", 1, true) ~= nil and not string.find(wall.Name, "Truck", 1, true)
			local list = { { x = x, y = z } }
			for _, c in pairs(wall.Coordinates or {}) do list[#list + 1] = c end
			for _, c in ipairs(list) do
				local k = Brain.key(c.x or c.X, c.y or c.Y)
				walls[k] = wall
				if isDoor then doors[k] = true end
			end
		end
	end
	return walls, doors
end

local function tileOf(d, floor, x, z)
	local f = d.Tiles[floor]
	return f and f[x] and f[x][z] or nil
end
local function outdoors(name)
	return name == "None" or name == "Grass" or (GameData.IsAsphaltTile and GameData.IsAsphaltTile(name)) or string.find(name, "Asphalt", 1, true) ~= nil
end

-- The sales floor: indoor tiles joined to the shelves and tills on the ground floor.
local function shopRoom(st)
	local d, seeds = st.d, {}
	for _, o in pairs(d.Objects[1] or {}) do
		local info = o.Name
		if info == "SelfCheckout" or string.find(info, "Checkout", 1, true) or info == "Shelves" then
			for _, t in pairs(o.Tiles or {}) do seeds[#seeds + 1] = { x = t.X, z = t.Z } end
		end
	end
	if #seeds == 0 then
		for _, shelf in ipairs(shelvesOf(st)) do
			local c = shelf.model:FindFirstChild("Coordinate")
			if c then seeds[#seeds + 1] = { x = math.floor(c.Value.X), z = math.floor(c.Value.Z) } end
		end
	end
	local walls, doors = wallMap(d, 1)
	return Brain.room(seeds, function(x, z)
		local t = tileOf(d, 1, x, z)
		if not t or outdoors(t.Name) or not Functions.TileIsOwned(d, x, z) then return nil end
		return { occ = t.Occupied, passive = t.Passive, blocked = t.Blocked }
	end, walls, doors)
end

local function object(name, x, z, rot)
	return { Type = "Object", Name = name, Coordinate = Vector2.new(x, z), Floor = 1, Rotation = rot }
end

-- The game's own dry run and price. nil when any part of the request would be refused.
local function quote(st, requests)
	local ok, _, good, bad = pcall(BuildModule.Build, LP, requests, { TestRun = true, DontRecord = true, NoMessages = true })
	if not ok then Log.err("dry run", _); return nil end
	if (good or 0) <= 0 or (bad or 0) > 0 then return nil end
	local ok2, price = pcall(BuildModule.GetObjectPlacementPrice, st.d, st.plot, requests)
	if not ok2 or type(price) ~= "number" then return nil end
	return price
end

local function construct(st, requests, label)
	local price = quote(st, requests)
	if not price or price > st.d.Cash then return false end
	local ok, applied, good = ask("Build", requests, nil, { NoMessages = true })
	if not ok or type(applied) ~= "table" or (tonumber(good) or 0) <= 0 then
		Log.warn("build refused: " .. label)
		return false
	end
	if not same(st, store()) then return false end
	local done, err = pcall(BuildModule.Build, LP, applied, { NoWallChanges = true, IgnoreCosts = true, DontRecord = true,
		IgnoreRestrictions = true, NoMessages = true })
	if not done then Log.err("showing the build", err) end
	pcall(function() ReplicatedStorage.Bindables.UpdateLightProjections:Fire() end)
	S.built = S.built + 1
	S.spent = S.spent + math.max(0, price)
	Log.info(string.format("built %s cost=%.0f cash=%.0f", label, price, st.d.Cash))
	return true, price
end

local function indoorSpot(st, room, name)
	local fp = footprint(name)
	if not fp then return nil end
	for _, p in ipairs(Brain.places(room, fp, 4)) do
		local requests = { object(name, p.x, p.z, p.rot) }
		local price = quote(st, requests)
		if price then return requests, price end
	end
end

-- Outside: grass for money trees, the road row for parking.
local function doorOf(room) local t = room.doors[1]; return t and t.x or 28, t and t.z or 12 end
local function outdoorSpot(st, room, name, spots)
	local fp = footprint(name)
	if not fp then return nil end
	local tried = 0
	for _, s in ipairs(spots) do
		local clear = true
		for _, t in ipairs(Brain.tiles(fp, s.x, s.z, 0)) do
			local floor = tileOf(st.d, 1, t.x, t.z)
			local above = tileOf(st.d, 2, t.x, t.z)
			if not floor or floor.Occupied or not Functions.TileIsOwned(st.d, t.x, t.z) or room.tiles[Brain.key(t.x, t.z)]
				or (above and above.Name ~= "None") then clear = false; break end
		end
		if clear then
			tried = tried + 1
			local requests = { object(name, s.x, s.z, 0) }
			local price = quote(st, requests)
			if price then return requests, price end
			if tried >= 12 then return nil end
		end
	end
end
local function parkingSpots(st, room)
	local out, dx = {}, (doorOf(room))
	local blocked = {}
	for x, column in pairs(st.d.Walls[1] or {}) do
		for z, wall in pairs(column) do
			if string.find(wall.Name, "Truck", 1, true) and z < 14 then for i = -2, 2 do blocked[math.floor(x) + i] = true end end
		end
	end
	for x = 1, GameData.xTileAmount - 1 do
		if not blocked[x] and not blocked[x + 1] then out[#out + 1] = { x = x + 0.5, z = 4.5 } end
	end
	table.sort(out, function(a, b) return math.abs(a.x - dx) < math.abs(b.x - dx) end)
	return out
end
local function farSpots(st, room, name)
	local fp, out = footprint(name), {}
	if not fp then return out end
	local dx, dz = doorOf(room)
	for x = 1, GameData.xTileAmount do
		for z = 9, GameData.zTileAmount do
			local t = tileOf(st.d, 1, x, z)
			if t and t.Name == "Grass" and not t.Occupied and Functions.TileIsOwned(st.d, x, z) then
				local ax, az = Brain.anchor(fp, x, z, 0)
				out[#out + 1] = { x = ax, z = az, far = math.abs(x - dx) + math.abs(z - dz) }
			end
		end
	end
	table.sort(out, function(a, b) return a.far > b.far end)
	return out
end

local function missingLand(d, plan)
	local out, seen = {}, {}
	for _, t in ipairs(plan.tiles) do
		if t.x < 1 or t.z < 9 or t.x > GameData.xTileAmount or t.z > GameData.zTileAmount then return nil end
		if not Functions.TileIsOwned(d, t.x, t.z) then
			local px, pz = (math.ceil(t.x / 8) - 1) * 8, (math.ceil(t.z / 8) - 1) * 8
			local k = Brain.key(px, pz)
			if not seen[k] then
				seen[k] = true
				local found
				for _, land in pairs(d.LockedLand) do
					if land.Position.X == px and land.Position.Y == pz then found = land end
				end
				if not found or (found.Gamepass and not (d.Gamepasses and d.Gamepasses[found.Gamepass == true and "Land" or found.Gamepass])) then return nil end
				out[#out + 1] = found
			end
		end
	end
	return out
end

-- Floor, roof, walls and roof edge for one more strip of shop.
local function stripRequests(st, room, plan)
	local d = st.d
	local front = room.tiles[Brain.key(room.list[1].x, room.list[1].z)]
	local floorName = tileOf(d, 1, front.x, front.z).Name
	local roofTile = tileOf(d, 2, front.x, front.z)
	local roof = roofTile and roofTile.Name ~= "None" and roofTile.Name or nil
	for _, t in ipairs(plan.tiles) do
		local floor = tileOf(d, 1, t.x, t.z)
		if not floor or floor.Occupied or room.tiles[Brain.key(t.x, t.z)] or not outdoors(floor.Name) or string.find(floor.Name, "Asphalt", 1, true) then return nil end
	end
	local out = {}
	local lower, upper = room.walls, (wallMap(d, 2))
	local function removeEdge(floor, map)
		local gone = {}
		for _, e in ipairs(plan.oldEdge) do
			local wall = map[Brain.key(e.x, e.z)]
			if wall and not gone[wall] then
				gone[wall] = true
				for x, column in pairs(d.Walls[floor] or {}) do
					for z, w in pairs(column) do
						if w == wall then
							out[#out + 1] = { Type = "Wall", Floor = floor, Coordinate = Vector2.new(x, z), Name = w.Name, Rotation = w.Rotation, Delete = true }
						end
					end
				end
			end
		end
	end
	removeEdge(1, lower)
	out[#out + 1] = { Type = "Tile", Floor = 1, Start = Vector2.new(plan.x1, plan.z1), End = Vector2.new(plan.x2, plan.z2), Name = floorName }
	for _, w in ipairs(plan.newWalls) do
		if not lower[Brain.key(w.x, w.z)] then
			out[#out + 1] = { Type = "Wall", Floor = 1, Coordinate = Vector2.new(w.x, w.z), Name = "Wall", Rotation = Brain.SIDES[w.side].wall }
		end
	end
	if roof then
		removeEdge(2, upper)
		out[#out + 1] = { Type = "Tile", Floor = 2, Start = Vector2.new(plan.x1, plan.z1), End = Vector2.new(plan.x2, plan.z2), Name = roof }
		for _, w in ipairs(plan.newWalls) do
			if not upper[Brain.key(w.x, w.z)] then
				out[#out + 1] = { Type = "Wall", Floor = 2, Coordinate = Vector2.new(w.x, w.z), Name = "Ledge", Rotation = Brain.SIDES[w.side].ledge }
			end
		end
	end
	return out, roof ~= nil
end

local Trial = { factor = 1 } -- how much of the predicted parking gain really arrived
local cooldown = {}
local ratingSpent, earned = 0, 0

local function shelfCandidate(st, e, ctx, room)
	-- Units one shopper buys from one shelf, as measured here.
	local perShelf = math.max(0.02, e.units / math.max(e.arrivals, 0.1) / math.max(1, #shelvesOf(st)))
	local average, n = 0, 0
	for _, shelf in ipairs(shelvesOf(st)) do
		if shelf.row then average, n = average + Brain.afford(e.budgets, shelf.row.sell), n + 1 end
	end
	average = n > 0 and average / n or 0.5
	local best
	for _, row in ipairs(ctx.rows) do
		if not ctx.priceCap or row.sell <= ctx.priceCap then
			local gain = e.arrivals * perShelf * Brain.value(row, ctx, ctx.counts[row.variant]) / math.max(average, 0.05)
			for name, cap in pairs(row.shelves) do
				local info, fp = GameData.ObjectsHashed[name], footprint(name)
				if info and fp and fp.solid and type(info.Cost) == "number" and cap >= 5 and not info.Gamepass and not info.Badge
					and not info.Limit and not string.find(name, "Checkout", 1, true) and name ~= "TestBin" then
					local cost = info.Cost + Brain.target(cap, 0) * row.buy * (e.instant and Brain.INSTANT or 1)
					local score = gain / (cost + #fp * 50)
					if gain > 0 and (not best or score > best.score or (score == best.score and name .. row.variant < best.shelf .. best.row.variant)) then
						best = { name = "shelf for " .. row.variant, shelf = name, row = row, cost = cost, gain = gain, score = score }
					end
				end
			end
		end
	end
	return best
end

local function expansion(st, e, room, shelf)
	local best
	for side in pairs(Brain.SIDES) do
		for _, depth in ipairs({ 4, 3 }) do
			local plan = Brain.strip(room, side, depth)
			local land = plan and missingLand(st.d, plan)
			if land and (#land == 0 or CFG.land) then
				local requests, roofed = stripRequests(st, room, plan)
				if requests then
					local landCost = 0
					for _, l in ipairs(land) do landCost = landCost + l.Price end
					local price
					if #land == 0 then price = quote(st, requests)
					else
						-- Unowned tiles fail the dry run, so price the strip from GameData first.
						price = plan.area * ((GameData.TilesHashed[tileOf(st.d, 1, room.list[1].x, room.list[1].z).Name] or { Cost = 40 }).Cost or 40)
							+ #plan.newWalls * 220
					end
					if price then
						local fits = math.max(1, math.floor(plan.area / 5))
						local c = { name = (#land > 0 and "land and floor to the " or "more floor to the ") .. ({ N = "back", S = "front", E = "right", W = "left" })[side],
							cost = price + landCost, land = land, requests = requests, plan = plan, roofed = roofed, side = side,
							gain = shelf.gain * fits * 0.6 }
						-- Payback counts the shelves that will fill it; the price to pay now does not.
						c.total = c.cost + fits * shelf.cost
						if not best or c.total / c.gain < best.total / best.gain then best = c end
					end
				end
			end
		end
	end
	return best
end

local function judgeParking(e)
	if not Trial.before or Seen.clock < Trial.at + 8 then return end
	local real = math.clamp((e.arrivals / math.max(Trial.before, 0.1) - 1) * Trial.spots, 0, 1)
	Trial.factor = math.max(0.1, (Trial.factor + real) / 2)
	Log.info(string.format("parking check: %.1f -> %.1f shoppers/min, factor %.2f", Trial.before, e.arrivals, Trial.factor))
	Trial.before = nil
end

local function candidates(st, e)
	local d, list = st.d, {}
	local room = shopRoom(st)
	if #room.list == 0 or #room.doors == 0 then return list, "No shop room with a door found" end
	local function put(c)
		if c and (cooldown[c.name] or 0) <= os.clock() then list[#list + 1] = c end
	end
	local function fixture(name, gain, label, first)
		local info = GameData.ObjectsHashed[name]
		if not info then return end
		local cost = type(info.Cost) == "number" and info.Cost or 0
		put({ name = label or info.Alias or name, cost = cost, gain = gain, first = first, spot = function()
			return indoorSpot(st, room, name)
		end })
	end

	-- Free: each one adds 2% (big ones 10x) to sales.
	local info = ReplicatedStorage:FindFirstChild("StoreInfo")
	info = info and info:FindFirstChild(LP.Name)
	for _, tree in ipairs({ { "Big Money Tree", "MoneyTrees_Big" }, { "Money Tree", "MoneyTrees" } }) do
		local owned = info and info:FindFirstChild(tree[2])
		if owned and owned.Value > count(st, { [tree[1]] = true }) then
			put({ name = string.lower(tree[1]), cost = 0, gain = 1, first = true, spot = function()
				return outdoorSpot(st, room, tree[1], farSpots(st, room, tree[1]))
			end })
		end
	end
	if not e.learned then return list, string.format("Measuring the store: %.0f of %d min", math.min(Seen.clock, Brain.LEARN_MIN), Brain.LEARN_MIN) end

	if S.storageShort then fixture("StorageShelves", 1, "storage shelves", true) end

	local ctx = context(st, e, shelvesOf(st))
	ctx.cash = nil
	local shelf, note = shelfCandidate(st, e, ctx, room), nil
	if shelf then
		-- One shelf at a time: an empty shelf earns nothing, so fill the last one first.
		local empty = 0
		for _, s in ipairs(shelvesOf(st)) do if s.amount == 0 then empty = empty + 1 end end
		if empty > 0 then note = "Waiting for empty shelves to be stocked" else
			local requests, price = indoorSpot(st, room, shelf.shelf)
			if requests then
				shelf.spot = function() return requests, price end
				put(shelf)
			else
				local grow = expansion(st, e, room, shelf)
				if grow then
					local pay = grow.total / grow.gain
					grow.gain = grow.cost / pay
					put(grow)
				end
			end
		end
	end

	-- Tills: units scanned against what the tills can scan.
	local scan = 0
	for name, seconds in pairs({ SelfCheckout = 1.8, BasicCheckout = 1.2, DeluxeCheckout = 1, DeluxeCheckout_Flipped = 1 }) do
		scan = scan + count(st, { [name] = true }) * 60 / seconds
	end
	local load = scan > 0 and e.units / scan or 1
	local queue = problemRate("SelfCheckout") * e.unitMargin
	if scan == 0 or load > 0.7 or queue > 0 then
		fixture("SelfCheckout", math.max(e.profit, 0) * math.max(0, load - 0.7) + queue, "self checkout", scan == 0)
	end

	for _, row in ipairs(FIXES) do
		local name, weight = row[2], row[3]
		if name ~= "SelfCheckout" and name ~= "ParkingSpot" and not (cooldown["fix " .. name] and cooldown["fix " .. name] > os.clock()) then
			local rate = problemRate(name)
			local seen = false
			for _, c in ipairs(list) do seen = seen or c.fixture == name end
			if rate > 0 and not seen then
				local gain = rate * weight * e.unitMargin - (name == "Desk_FinanceRep" and 40 or 0)
				if name ~= "Desk_FinanceRep" or CFG.hire then
					local before = #list
					fixture(name, gain)
					if #list > before then list[#list].fixture = name end
				end
			end
		end
	end

	local spots = count(st, { ParkingSpot = true, ParkingSpotEV = true })
	if not Trial.before then
		local ok, price = pcall(GameData.ObjectsHashed.ParkingSpot.CostFunction, spots)
		if ok and type(price) == "number" then
			put({ name = "parking spot", cost = price, gain = math.max(0, e.profit) / math.max(1, spots) * Trial.factor, parking = spots,
				spot = function() return outdoorSpot(st, room, "ParkingSpot", parkingSpots(st, room)) end })
		end
	end

	-- What ratings do to arrivals is unknown, so they get a tenth of the measured profit and no more.
	local r = Seen.ratings
	if ((r.Amenities or 1) < 0.6 or (r.Decoration or 1) < 0.6) and earned * 0.1 >= ratingSpent + 250 then
		fixture("Cheap Bench", 1, "bench for ratings", true)
		if #list > 0 and list[#list].name == "bench for ratings" then list[#list].rating = true end
	end
	return list, note
end

local function buildTick(st, e)
	if st.g.CamMode and st.g.CamMode ~= "Normal" then S.plan = "Paused while a build view is open"; return end
	judgeParking(e)
	local list, note = candidates(st, e)
	local cash = st.d.Cash - e.reserve
	for _ = 1, 4 do
		local pick, best = Brain.choose(list, cash, CFG.maxPayback)
		if not pick then
			S.plan = best and string.format("Saving $%d for %s, pays back in %.0f min", math.ceil(best.cost), best.name, best.payback)
				or note or "Nothing pays back fast enough yet"
			return
		end
		local done, price
		if pick.land and #pick.land > 0 then
			local plot = pick.land[1]
			local ok, locked = ask("BuyLand", plot.Position)
			if ok and type(locked) == "table" then
				st.d.LockedLand = locked
				S.spent = S.spent + plot.Price
				Log.info("bought land at " .. tostring(plot.Position) .. " for " .. tostring(plot.Price))
				done, price = true, plot.Price
			end
		elseif pick.requests then
			done, price = construct(st, pick.requests, pick.name)
			if done and pick.roofed then
				local lights = {}
				for x = pick.plan.x1 + 1, pick.plan.x2, 3 do
					for z = pick.plan.z1 + 1, pick.plan.z2, 3 do
						lights[#lights + 1] = { Type = "CeilingObject", Name = "Basic Light", Coordinate = Vector2.new(x, z), Floor = 1, Rotation = 0 }
					end
				end
				if #lights > 0 then construct(st, lights, "lights") end
			end
		else
			local requests, cost = pick.spot()
			if requests and cost <= math.max(0, cash) then done, price = construct(st, requests, pick.name) end
		end
		if done then
			S.plan = string.format("Built %s for $%d", pick.name, math.ceil(price or 0))
			if pick.parking then Trial.before, Trial.at, Trial.spots = e.arrivals, Seen.clock, math.max(1, pick.parking) end
			if pick.fixture then cooldown["fix " .. pick.fixture] = os.clock() + 600 end
			if pick.rating then ratingSpent = ratingSpent + (price or 0) end
			return
		end
		-- No place, or the server said no: leave it alone for five minutes and try the next one.
		cooldown[pick.name] = os.clock() + 300
		for i, c in ipairs(list) do if c == pick then table.remove(list, i); break end end
		S.plan = "No place for " .. pick.name
	end
end

-- ---------------------------------------------------------------- master loop
local E
local ready = GameData and BuildModule and Functions
task.spawn(function()
	local last = os.clock()
	while S.alive do
		local now = os.clock()
		local ok, err = pcall(function()
			if not ready then S.play, S.plan = "Game files did not load", "Game files did not load"; return end
			local st, why = store()
			if not st then
				if S.autoPlay then S.play = why end
				if S.autoBuild then S.plan = why end
				return
			end
			watch(st, math.min(now - last, 5))
			E = economy(st)
			earned = earned + math.max(0, E.profit) * math.min(now - last, 5) / 60
			if S.autoPlay then playTick(st, E) end
			if S.alive and S.autoBuild and due("build", CFG.pace * 2) and same(st, store()) then buildTick(st, E) end
		end)
		last = now
		if not ok and S.alive then
			Log.err("loop", err)
			S.play = "Something went wrong (logged)"
			task.wait(5)
		end
		task.wait(1)
	end
end)

-- ---------------------------------------------------------------- teardown
local function destroy()
	if not S.alive then return true end
	local saved, why = flushConfig()
	if saved == false then return false, why end
	if S.shell then
		local ok, reason = S.shell.destroy()
		if ok == false then return false, reason end
	end
	S.alive, S.autoPlay, S.autoBuild = false, false, false
	for _, conn in ipairs(S.conns) do pcall(function() conn:Disconnect() end) end
	S.conns = {}
	closeConfig()
	if G[GKEY] == S then G[GKEY] = nil end
	Log.info("unloaded")
	return true
end
S.destroy = destroy
G[GKEY] = S
table.insert(S.conns, UserInputService.InputBegan:Connect(function(input, processed)
	if processed or input.KeyCode ~= Enum.KeyCode.K then return end
	task.defer(destroy)
end))

-- ---------------------------------------------------------------- UI
local HOST = G.__R3ST_HOST
local Kit = HOST and HOST.ui
if type(Kit) ~= "table" then
	Log.err("UI kit unavailable", "open this page from the Hub")
	destroy()
	return
end

-- HUB_UI_BEGIN
assert(Kit and Kit.SHELL_CONTRACT == "1", "R3ST shell contract mismatch")
local Shell
Shell = Kit.moduleShell({
    onMove = function(x, y) CFG.panelX, CFG.panelY = x, y; saveConfig() end,
    id = "retail-tycoon-2", title = "Retail Tycoon 2", version = BUILD_VERSION,
    cfg = CFG, save = function() return saveConfig(true) end, conns = S.conns,
    tabs = { "Main" },
    onUnload = function()
        local handle = getgenv()[GKEY]
        if handle and type(handle.destroy) == "function" then return handle.destroy() end
    end,
    onSettings = function() Shell.show("Main") end,
})
local W, H = Shell.W, Shell.host
S.shell = Shell
S.flush = function()
    local ok, why = flushConfig()
    if ok == false then return false, why end
    return Shell.W.flush()
end
local page = Shell.page("Main")
local function money(v)
	local text = string.format("%d", math.floor(math.abs(v) + 0.5))
	text = string.gsub(string.reverse(text), "(%d%d%d)", "%1,")
	text = string.gsub(string.reverse(text), "^,", "")
	return (v < 0 and "-$" or "$") .. text
end
local function main(name, status, label, desc)
	W.toggle(page, { label = label, desc = desc, fullRow = true, stateText = true,
		get = function() return S[name] end,
		set = function(value)
			S[name], CFG[name] = value, value
			saveConfig()
			S[status] = value and "Starting" or "Off"
			Log.info(name .. " -> " .. tostring(value))
		end })
end

W.section(page, "Auto play")
main("autoPlay", "play", "Auto play", "Stocks the best paying goods, buys stock, picks up trash and stops thieves")
W.statusRow(page, function() return "Now: " .. S.play end)
W.toggle(page, { label = "Hire workers", key = "hire", desc = "Hires when a worker earns more than the pay" })
W.toggle(page, { label = "Buy ads", key = "ads", desc = "Buys an ad when it should earn back at least 20% more than it costs" })

W.section(page, "Auto build")
main("autoBuild", "plan", "Auto build", "Builds whatever earns its price back fastest, and adds floor when the shop is full")
W.statusRow(page, function() return "Now: " .. S.plan end)
W.toggle(page, { label = "Buy land", key = "land", desc = "Lets Auto build buy land when the shop needs it" })
W.slider(page, { label = "Longest payback", key = "maxPayback", min = 5, max = 240, step = 5,
	desc = "Skips anything slower than this", fmt = function(v) return string.format("%d min", v) end })

W.section(page, "Money")
W.slider(page, { label = "Keep at least", key = "reserve", min = 0, max = 100000, step = 250,
	desc = "Cash that is never spent", fmt = money })
W.slider(page, { label = "Time between actions", key = "pace", min = 1, max = 10, step = 1,
	desc = "Higher is slower", fmt = function(v) return string.format("%d s", v) end })
W.statusRow(page, function()
	if not E then return "Waiting for your store" end
	return string.format("Sales %s/min  •  Profit %s/min  •  %.1f shoppers/min", money(E.sales), money(E.profit), E.arrivals)
end)
W.statusRow(page, function()
	return string.format("Bought %d goods  •  Built %d for %s  •  Thieves %d", S.bought, S.built, money(S.spent), S.robbers)
end)
W.note(page, "Prices come from the game. Shoppers and sales are measured in your store, so the first minutes are for watching.")

page.CanvasSize = UDim2.fromOffset(0, Kit.height(page))
Shell.ready()
-- HUB_UI_END
H.hideBind(function() Shell.root.Visible = not Shell.root.Visible end)
Log.info("UI ready hosted=" .. tostring(H.hosted))
