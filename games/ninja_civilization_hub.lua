-- Ninja Civilization Hub v2026-12-31.1 (2026-12-31)
-- .1 First build: ninja, boss, animal and resource markers, target details, warnings, gathering in reach.
-- Rung 1: reads characters, attributes and models the game already sent. Markers are our own instances.
-- Rung 6 (Gather only): holds the game's own ProximityPrompt for its full HoldDuration, in its own reach.
-- The server sees normal prompt use; the tell is steady gathering. No remote is built or fired here.
-- Never add: AddMoney, GiveCoins, SetStats, GiveAdmin, AdminCommand (no gameplay caller in the dump) or
-- movement writes. The game runs an anticheat and keeps a list of caught players (0026, 0028:16944).
-- Dump 136461034864876 / 2026-12-31T08:19:52Z: sides 0175:8-33; cooldowns 0051:1984,2010; bosses 0022:215-243;
-- move names 0241:151-262; loadout 0050:338-374; prompts 0058:2264-2378; harvest 0226:3854-3864.
local BUILD_VERSION = "2026-12-31.1"
local PLACE, UNIVERSE = 136461034864876, 10779272649
if game.GameId ~= UNIVERSE or game.PlaceId ~= PLACE then return end

local G, GKEY = getgenv(), "__NINJA_CIV_HUB"
local HOST = G.__R3ST_HOST
local okLog, logFactory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(logFactory) ~= "function" then return end
local Log = logFactory("ninja_civilization_hub", { print = false })
if not (HOST and HOST.ui and HOST.ui.SHELL_CONTRACT == "1") then
	Log.err("no Hub host; not started")
	return
end
local Kit = HOST.ui
if G[GKEY] and G[GKEY].destroy then G[GKEY].destroy() end

local Players = game:GetService("Players")
local LP = Players.LocalPlayer
local RS = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Http = game:GetService("HttpService")
local Prompts = game:GetService("ProximityPromptService")
local FILE = "ninja_civilization_config.json"

local CFG = {
	Ninjas = true, Outline = true, Health = true, Details = true, Status = true, Allies = true, NinjaRange = 1500,
	Target = true, TargetRange = 200,
	Bosses = true, Animals = false, Drops = true,
	Wheat = false, PlantFiber = false, Cactus = false, Stone = false, Berries = false, ResourceRange = 300,
	WarnEnemy = false, WarnRange = 120, WarnBoss = true, WarnHunger = true,
	Gather = false,
}
local BOUNDS = { NinjaRange = { 100, 5000 }, TargetRange = { 20, 500 }, ResourceRange = { 50, 1500 }, WarnRange = { 30, 400 } }
local okConfig, saved = pcall(function() return Http:JSONDecode(readfile(FILE)) end)
if okConfig and type(saved) == "table" then
	for key, default in pairs(CFG) do
		local value = saved[key]
		if type(value) == type(default) and value == value then
			local b = BOUNDS[key]
			CFG[key] = b and math.clamp(value, b[1], b[2]) or value
		end
	end
end
local writer = Kit.configWriter({ delay = 0.5, write = function()
	return pcall(function() writefile(FILE, Http:JSONEncode(CFG)) end)
end })

local M = { build = BUILD_VERSION, cfg = CFG, ready = false, closed = false }
local Shell, layer, Names
local conns, live = {}, {}
local ENEMY, ALLY = Color3.fromRGB(255, 94, 95), Color3.fromRGB(84, 220, 130)
local BOSS, ANIMAL, DROP = Color3.fromRGB(255, 170, 60), Color3.fromRGB(235, 205, 160), Color3.fromRGB(120, 200, 255)
local RESOURCES = {
	Wheat = { "Wheat", Color3.fromRGB(240, 210, 110) }, PlantFiber = { "Plant fiber", Color3.fromRGB(140, 220, 120) },
	Cactus = { "Cactus", Color3.fromRGB(90, 200, 150) }, Stone = { "Boulder", Color3.fromRGB(190, 195, 205) },
	Berries = { "Berries", Color3.fromRGB(230, 110, 170) },
}
local MAX_RESOURCES = 30

local function connect(signal, fn) table.insert(conns, signal:Connect(fn)) end
local function now() return workspace:GetServerTimeNow() end
local function num(object, name)
	local value = object:GetAttribute(name)
	return type(value) == "number" and value or 0
end
local function rootOf(model) return model:FindFirstChild("HumanoidRootPart") end
local function notify(text)
	local hub = G.__R3ST_HUB
	if type(hub) == "table" and type(hub.notify) == "function" then pcall(hub.notify, text) end
end

-- 0175:8-33: the same village above 0 is an ally, everybody else is an enemy.
local function sameVillage(a, b)
	local va, vb = a and a:GetAttribute("Village"), b:GetAttribute("Village")
	return va ~= nil and va ~= 0 and va == vb
end

local function statusText(char, t)
	if char:GetAttribute("InMenu") == true then return "In menu" end
	if char:GetAttribute("Knocked") == true then return "Knocked" end
	for _, row in ipairs({ { "GuardBrokenUntil", "Guard broken" }, { "StunUntil", "Stunned" }, { "RagdollUntil", "Down" },
		{ "RootedUntil", "Rooted" }, { "KamuiUntil", "Kamui" } }) do
		local left = num(char, row[1]) - t
		if left > 0 then return string.format("%s %.1fs", row[2], left) end
	end
	if char:GetAttribute("Blocking") == true then return "Blocking" end
	if char:GetAttribute("ChakraCharging") == true then return "Charging chakra" end
	return ""
end

local moveNames = {}
local function moveName(id)
	if moveNames[id] then return moveNames[id] end
	local name
	if Names then
		pcall(function()
			local element, index = id:match("^(%a+)(%d+)$")
			name = type(Names.EyePower) == "table" and Names.EyePower[id] or nil
			if not name and element then name = Names.jutsuName(element, tonumber(index)) end
		end)
	end
	if type(name) ~= "string" or name == "?" or name == "" then name = id end
	moveNames[id] = name
	return name
end

-- 0051:1984 slot cooldown, 2010 eye power cooldown; the later of the two counts.
local function moveLines(char, t)
	local list = char:GetAttribute("EffectiveLoadout") or char:GetAttribute("Loadout")
	local out, slot = {}, 0
	if type(list) == "string" then
		for id in (list .. ","):gmatch("([^,]*),") do
			slot += 1
			if id ~= "" then
				local left = math.max(num(char, "CD_J" .. slot), num(char, "CD_P_" .. id)) - t
				out[#out + 1] = moveName(id) .. (left > 0 and string.format(" %ds", math.ceil(left)) or " ready")
			end
		end
	end
	return out
end

local function clearMark(row)
	if row.tag then row.tag:Destroy() end
	if row.outline then row.outline:Destroy() end
	row.tag, row.text, row.bar, row.fill, row.outline = nil, nil, nil, nil, nil
end

local function mark(row, part, text, color, ratio, lift)
	if not row.tag then
		local tag = Instance.new("BillboardGui")
		tag.Name = "Mark"
		tag.AlwaysOnTop, tag.LightInfluence = true, 0
		tag.Size = UDim2.fromOffset(240, 130)
		tag.StudsOffsetWorldSpace = Vector3.new(0, lift or 2, 0)
		tag.SizeOffset = Vector2.new(0, 0.5)
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.new(1, 0, 1, -8)
		label.TextYAlignment = Enum.TextYAlignment.Bottom
		label.TextStrokeTransparency = 0.4
		label.Font = Enum.Font.GothamSemibold
		label.TextSize = 13
		label.Parent = tag
		local bar = Instance.new("Frame")
		bar.AnchorPoint, bar.Position = Vector2.new(0.5, 1), UDim2.fromScale(0.5, 1)
		bar.Size = UDim2.fromOffset(94, 5)
		bar.BackgroundColor3 = Color3.fromRGB(32, 27, 31)
		bar.BorderSizePixel = 0
		bar.Parent = tag
		local fill = Instance.new("Frame")
		fill.BorderSizePixel = 0
		fill.Parent = bar
		row.tag, row.text, row.bar, row.fill = tag, label, bar, fill
		tag.Parent = layer
	end
	if row.tag.Adornee ~= part then row.tag.Adornee = part end
	if row.text.Text ~= text then row.text.Text = text end
	row.text.TextColor3 = color
	row.bar.Visible = ratio ~= nil
	if ratio then
		row.fill.Size = UDim2.fromScale(ratio, 1)
		row.fill.BackgroundColor3 = Color3.fromRGB(245, 67, 74):Lerp(Color3.fromRGB(75, 221, 119), ratio)
	end
end

local function outline(row, model, color)
	if not model then
		if row.outline then row.outline:Destroy(); row.outline = nil end
		return
	end
	if not row.outline then
		local h = Instance.new("Highlight")
		h.FillTransparency, h.OutlineTransparency = 0.72, 0.1
		h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		h.Adornee = model
		h.Parent = layer
		row.outline = h
	end
	row.outline.FillColor, row.outline.OutlineColor = color, color
end

local ninjas, creatures, nodes = {}, {}, {}
local target, targetInfo, nearestText = nil, "No target in front of you", "No enemy nearby"
local warned, bossSeen = {}, {}
local hungerWarned = false

-- The living enemy closest to the middle of the view, within the chosen range.
local function pickTarget(camera, origin, mine)
	local best, bestDot = nil, math.cos(math.rad(20))
	for _, player in ipairs(Players:GetPlayers()) do
		local char = player ~= LP and player.Character
		local root = char and rootOf(char)
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if root and hum and hum.Health > 0 and not sameVillage(mine, char)
			and (root.Position - origin).Magnitude <= CFG.TargetRange then
			local view = root.Position - camera.CFrame.Position
			local dot = view.Magnitude > 0.1 and camera.CFrame.LookVector:Dot(view.Unit) or -1
			if dot > bestDot then best, bestDot = player, dot end
		end
	end
	return best
end

local function drawNinja(player, row, mine, origin, t)
	local char = player.Character
	if row.char ~= char then clearMark(row); row.char = char end
	local root = char and rootOf(char)
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 or not char:IsDescendantOf(workspace) then
		warned[player] = nil
		clearMark(row)
		return
	end
	local ally = sameVillage(mine, char)
	local distance = (root.Position - origin).Magnitude
	if not ally then
		if CFG.WarnEnemy and distance <= CFG.WarnRange and not warned[player] and char:GetAttribute("InMenu") ~= true then
			warned[player] = true
			notify(string.format("%s is %d studs away", player.DisplayName, distance))
		elseif distance > CFG.WarnRange * 1.3 then
			warned[player] = nil
		end
	end
	if not CFG.Ninjas or distance > CFG.NinjaRange or (ally and not CFG.Allies) then clearMark(row); return end
	local color = ally and ALLY or ENEMY
	local lines = {}
	local isTarget = CFG.Target and target == player
	if isTarget then
		for _, line in ipairs(moveLines(char, t)) do lines[#lines + 1] = line end
		local sub = num(char, "CD_Substitution") - t
		lines[#lines + 1] = string.format("Chakra %d/%d%s", num(char, "Chakra"), num(char, "MaxChakra"),
			sub > 0 and string.format("  Substitution %ds", math.ceil(sub)) or "")
	end
	if CFG.Status then
		local status = statusText(char, t)
		if status ~= "" then lines[#lines + 1] = status end
	end
	if CFG.Details then
		local bits = { "Age " .. tostring(math.floor(num(char, "Age"))) }
		local clan, eye = char:GetAttribute("Clan"), char:GetAttribute("Eye")
		if type(clan) == "string" and clan ~= "" then bits[#bits + 1] = clan end
		if type(eye) == "string" and eye ~= "" and eye ~= "None" then bits[#bits + 1] = eye end
		lines[#lines + 1] = table.concat(bits, "  ")
	end
	lines[#lines + 1] = string.format("%s  %d studs", player.DisplayName, distance)
	if CFG.Health then lines[#lines] ..= string.format("  %d HP", math.ceil(hum.Health)) end
	mark(row, root, table.concat(lines, "\n"), color,
		CFG.Health and hum.MaxHealth > 0 and math.clamp(hum.Health / hum.MaxHealth, 0, 1) or nil, 3)
	outline(row, CFG.Outline and char or nil, color)
end

local function drawNinjas(char, origin, t)
	local camera = workspace.CurrentCamera
	target = CFG.Target and camera and pickTarget(camera, origin, char) or nil
	local near, nearest = nil, math.huge
	for player, row in pairs(ninjas) do
		drawNinja(player, row, char, origin, t)
		local foe = player.Character
		local root = foe and rootOf(foe)
		local hum = foe and foe:FindFirstChildOfClass("Humanoid")
		if root and hum and hum.Health > 0 and not sameVillage(char, foe) then
			local d = (root.Position - origin).Magnitude
			if d < nearest then near, nearest = player, d end
		end
	end
	nearestText = near and string.format("Nearest enemy: %s, %d studs", near.DisplayName, nearest) or "No enemy nearby"
	local foe = target and target.Character
	targetInfo = foe and string.format("Target: %s. %s", target.DisplayName, table.concat(moveLines(foe, t), ", "))
		or "No target in front of you"
end

local function sweep(store, seen)
	for object, row in pairs(store) do
		if not seen[object] then clearMark(row); store[object] = nil end
	end
end

local function creature(model, seen, name, color, origin, hpText)
	local part = rootOf(model) or model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
	if not part then return end
	seen[model] = true
	local row = creatures[model] or {}
	creatures[model] = row
	local hum = model:FindFirstChildOfClass("Humanoid")
	local ratio = hpText and hum and hum.MaxHealth > 0 and math.clamp(hum.Health / hum.MaxHealth, 0, 1) or nil
	mark(row, part, string.format("%s  %d studs%s", name, (part.Position - origin).Magnitude,
		ratio and string.format("  %d HP", math.ceil(hum.Health)) or ""), color, ratio, 4)
end

local function drawCreatures(origin)
	local seen = {}
	for _, name in ipairs({ "SHC_Bosses", "SHC_Beasts" }) do
		local folder = workspace:FindFirstChild(name)
		for _, model in ipairs(folder and folder:GetChildren() or {}) do
			local hum = model:IsA("Model") and model:FindFirstChildOfClass("Humanoid")
			if model:IsA("Model") and not (hum and hum.Health <= 0) then
				local title = tostring(model:GetAttribute("BossName") or model.Name)
				if not bossSeen[model] then
					bossSeen[model] = true
					if CFG.WarnBoss then notify(title .. " is in this server") end
				end
				if CFG.Bosses then creature(model, seen, title, BOSS, origin, true) end
			end
		end
	end
	for model in pairs(bossSeen) do if not model.Parent then bossSeen[model] = nil end end
	local animals = CFG.Animals and workspace:FindFirstChild("SHC_Animals")
	for _, model in ipairs(animals and animals:GetChildren() or {}) do
		if model:IsA("Model") then
			creature(model, seen, tostring(model:GetAttribute("Animal") or model.Name), ANIMAL, origin, false)
		end
	end
	local world = workspace:FindFirstChild("SHC_World")
	local drops = CFG.Drops and world and world:FindFirstChild("Drops")
	for _, model in ipairs(drops and drops:GetChildren() or {}) do
		if model:IsA("Model") then creature(model, seen, model.Name, DROP, origin, false) end
	end
	sweep(creatures, seen)
end

local scanning = false
-- About 5,500 plants exist at once, so the scan yields on a time budget and only the nearest are drawn.
local function scanResources()
	if scanning then return end
	scanning = true
	local ok, err = pcall(function()
		local wanted = {}
		for kind in pairs(RESOURCES) do if CFG[kind] then wanted[kind] = true end end
		local world = workspace:FindFirstChild("SHC_World")
		local folder = next(wanted) and world and world:FindFirstChild("Resources")
		local char = LP.Character
		local root = char and rootOf(char)
		local found = {}
		if folder and root then
			local origin, started = root.Position, os.clock()
			for _, model in ipairs(folder:GetChildren()) do
				local kind = model:GetAttribute("ResourceType")
				if wanted[kind] and model:IsA("Model") then
					local d = (model:GetPivot().Position - origin).Magnitude
					if d <= CFG.ResourceRange then found[#found + 1] = { model, kind, d } end
				end
				if os.clock() - started > 0.002 then
					task.wait()
					if M.closed then return end
					started = os.clock()
				end
			end
			table.sort(found, function(a, b) return a[3] < b[3] end)
		end
		local seen = {}
		for i = 1, math.min(#found, MAX_RESOURCES) do
			local model, kind, d = found[i][1], found[i][2], found[i][3]
			local part = model.Parent and CFG[kind] and (model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true))
			if part then
				seen[model] = true
				local row = nodes[model] or {}
				nodes[model] = row
				mark(row, part, string.format("%s  %d studs", RESOURCES[kind][1], d), RESOURCES[kind][2], nil, 2)
			end
		end
		sweep(nodes, seen)
	end)
	scanning = false
	if not ok then Log.err("resource scan: " .. tostring(err)) end
end

-- Gathering: the prompts the game is showing right now, held like a person holds the key.
local shown, misses = {}, {}
local gathering, nextGather, gathered, gatherText = nil, 0, 0, "Gathering is off"

local function gatherable(prompt)
	if not prompt.Parent or not prompt.Enabled or prompt:HasTag("SHC_KnockPrompt") then return false end
	local world = workspace:FindFirstChild("SHC_World")
	if not world then return false end
	local resources, drops = world:FindFirstChild("Resources"), world:FindFirstChild("Drops")
	return (prompt.ActionText == "Harvest" and resources ~= nil and prompt:IsDescendantOf(resources))
		or (prompt.ActionText == "Pick up" and drops ~= nil and prompt:IsDescendantOf(drops))
end

local function releaseGather()
	if not gathering then return end
	local prompt = gathering
	gathering = nil
	pcall(function() prompt:InputHoldEnd() end)
end

local function gatherTick(char, hum, t)
	if not CFG.Gather then
		releaseGather()
		gatherText = "Gathering is off"
		return
	end
	if hum.Health <= 0 or num(char, "CombatUntil") > t or num(char, "StunUntil") > t or char:GetAttribute("Knocked") == true
		or char:GetAttribute("InMenu") == true or GuiService.MenuIsOpen or UIS:GetFocusedTextBox() then
		releaseGather()
		gatherText = "Gathering waits: fight, menu or typing"
		return
	end
	gatherText = string.format("Gathered %d. Walk up to wheat, fiber, berries or dropped items.", gathered)
	if gathering or os.clock() < nextGather then return end
	for prompt in pairs(shown) do
		if (misses[prompt] or 0) < 3 and gatherable(prompt) then
			gathering = prompt
			misses[prompt] = (misses[prompt] or 0) + 1
			task.spawn(function()
				local ok = pcall(function() prompt:InputHoldBegin() end)
				if ok then task.wait(prompt.HoldDuration + 0.08 + math.random() * 0.12) end
				if gathering == prompt then releaseGather() end
				nextGather = os.clock() + 0.3 + math.random() * 0.5
			end)
			return
		end
	end
end

local function hungerTick(char)
	local hunger = char:GetAttribute("Hunger")
	if type(hunger) ~= "number" then return end
	if hunger <= 25 and not hungerWarned then
		hungerWarned = true
		if CFG.WarnHunger then notify(string.format("Hunger is at %d: eat something", hunger)) end
	elseif hunger > 40 then
		hungerWarned = false
	end
end

local function addPlayer(player)
	if player ~= LP and not ninjas[player] then ninjas[player] = {} end
end
local function removePlayer(player)
	if ninjas[player] then clearMark(ninjas[player]) end
	ninjas[player], warned[player] = nil, nil
	if target == player then target = nil end
end

local function clearAll()
	for _, store in ipairs({ ninjas, creatures, nodes }) do
		for _, row in pairs(store) do clearMark(row) end
	end
	table.clear(creatures)
	table.clear(nodes)
end

function M.destroy()
	if M.closed then return end
	if Shell then Shell.W.flush() end
	writer.flush()
	writer.close()
	M.closed, M.ready = true, false
	releaseGather()
	for _, connection in ipairs(conns) do connection:Disconnect() end
	clearAll()
	table.clear(ninjas)
	if layer then layer:Destroy() end
	if Shell then Shell.destroy() end
	if G[GKEY] == M then G[GKEY] = nil end
	Log.info("unloaded " .. BUILD_VERSION)
end

local function panic()
	for key, value in pairs(CFG) do
		if type(value) == "boolean" then CFG[key] = false end
	end
	releaseGather()
	clearAll()
	writer.save(true)
	Log.info("panic: everything off")
end

local failures = {}
local function step(name, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok and failures[name] ~= tostring(err) then
		failures[name] = tostring(err)
		Log.err(name .. ": " .. tostring(err))
	end
end

local function boot()
	local shc = game:GetService("ReplicatedStorage"):FindFirstChild("SHC")
	local module = shc and shc:FindFirstChild("Names")
	if module and module:IsA("ModuleScript") then
		local ok, result = pcall(require, module)
		if ok and type(result) == "table" then Names = result else Log.err("move names unavailable") end
	end
	layer = Instance.new("Folder")
	layer.Name = "R3STNinjaCivilization"
	layer.Parent = game:GetService("CoreGui")

	Shell = Kit.moduleShell({
		id = "ninja-civilization", title = "Ninja Civilization", version = BUILD_VERSION,
		gameId = UNIVERSE, placeId = PLACE, tabs = { "Ninjas", "World", "Alerts" },
		keep = { layer }, cfg = CFG, live = live, conns = conns,
		save = function() return writer.save(true) end, onUnload = M.destroy,
		onSettings = function() Shell.show("Alerts") end,
	})
	local W = Shell.W
	local function toggle(page, key, label, desc)
		W.toggle(page, { label = label, key = key, desc = desc,
			get = function() return CFG[key] end,
			set = function(value)
				CFG[key] = value
				if key == "Gather" then
					table.clear(misses)
					if not value then releaseGather() end
				end
			end })
	end
	local function slider(page, key, label)
		W.slider(page, { label = label, key = key, min = BOUNDS[key][1], max = BOUNDS[key][2], step = 10,
			get = function() return CFG[key] end, set = function(value) CFG[key] = value end })
	end

	local page = Shell.page("Ninjas")
	Kit.section(page, "Markers")
	toggle(page, "Ninjas", "Show ninjas", "Red is an enemy, green is your village.")
	toggle(page, "Outline", "Outline")
	toggle(page, "Health", "Health")
	toggle(page, "Details", "Age, clan and eyes")
	toggle(page, "Status", "Status", "Shows blocking, guard broken, stunned, knocked or charging.")
	toggle(page, "Allies", "Show my village")
	slider(page, "NinjaRange", "Ninja range")
	Kit.section(page, "Target")
	toggle(page, "Target", "Target details", "Look at an enemy to see their moves, cooldowns, chakra and substitution. Needs Show ninjas.")
	slider(page, "TargetRange", "Target range")
	W.statusRow(page, function() return targetInfo end)

	page = Shell.page("World")
	Kit.section(page, "Creatures and items")
	toggle(page, "Bosses", "Bosses and tailed beasts")
	toggle(page, "Animals", "Animals")
	toggle(page, "Drops", "Dropped items")
	Kit.section(page, "Resources")
	for _, kind in ipairs({ "Wheat", "PlantFiber", "Berries", "Cactus", "Stone" }) do
		toggle(page, kind, RESOURCES[kind][1])
	end
	slider(page, "ResourceRange", "Resource range")
	Kit.section(page, "Gathering")
	toggle(page, "Gather", "Gather in reach", "Holds the game's own button on plants and dropped items next to you. Pauses in a fight. You do the walking.")
	W.statusRow(page, function() return gatherText end)

	page = Shell.page("Alerts")
	Kit.section(page, "Warnings")
	toggle(page, "WarnEnemy", "Enemy close")
	slider(page, "WarnRange", "Enemy distance")
	toggle(page, "WarnBoss", "Boss in the server")
	toggle(page, "WarnHunger", "Low hunger")
	W.statusRow(page, function() return nearestText end)
	Kit.section(page, "Safety")
	W.note(page, "This game has an anticheat and keeps a list of players it caught. F8 turns everything off, End unloads.")
	W.button(page, "Panic OFF", "Turn everything off.", panic)

	connect(Players.PlayerAdded, addPlayer)
	connect(Players.PlayerRemoving, removePlayer)
	for _, player in ipairs(Players:GetPlayers()) do addPlayer(player) end
	connect(Prompts.PromptShown, function(prompt) shown[prompt] = true end)
	connect(Prompts.PromptHidden, function(prompt)
		shown[prompt], misses[prompt] = nil, nil
		if gathering == prompt then releaseGather() end
	end)
	connect(Prompts.PromptTriggered, function(prompt, player)
		if player == LP and gathering == prompt then
			gathered += 1
			misses[prompt] = 0
		end
	end)

	local sinceDraw, sinceCreatures, sinceNodes = 0, 1, 2
	connect(RS.Heartbeat, function(dt)
		sinceDraw += dt
		sinceCreatures += dt
		sinceNodes += dt
		if sinceDraw < 0.1 or M.closed then return end
		sinceDraw = 0
		local char = LP.Character
		local root = char and rootOf(char)
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not root or not hum then releaseGather(); clearAll(); return end
		step("ninjas", drawNinjas, char, root.Position, now())
		step("gather", gatherTick, char, hum, now())
		if sinceCreatures >= 0.5 then
			sinceCreatures = 0
			step("creatures", drawCreatures, root.Position)
			step("hunger", hungerTick, char)
		end
		if sinceNodes >= 2 then
			sinceNodes = 0
			task.spawn(scanResources)
		end
	end)
	connect(UIS.InputBegan, function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.F8 then task.spawn(panic)
		elseif input.KeyCode == Enum.KeyCode.End then task.spawn(M.destroy) end
	end)
	G[GKEY], M.ready = M, true
	Shell.ready()
	local on = {}
	for key, value in pairs(CFG) do if value == true then on[#on + 1] = key end end
	table.sort(on)
	Log.info("boot " .. BUILD_VERSION .. " on: " .. table.concat(on, " "))
end

local ok, err = pcall(boot)
if not ok then Log.err("mount failed: " .. tostring(err)); M.destroy() end
return M
