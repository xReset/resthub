-- DRIVE:Highway Hub v2026-10-30.4
-- Rungs 1/2: player reads and owned UI; 3: native Paint/PassGhost consumers.
-- Rung 5: private driver tune/input; no proved attribute-based tuning seam.
-- Native TuneFactory.derive and ctx.changed refit rebuild bound functions.
-- Crash guard = predictive auto-braking, NOT invulnerability or wall noclip.
-- Player contact guard uses the native local PassGhost attribute consumer.
-- No remotes, reward claims, global hooks, velocity writes or shared tune mutation.
-- Motion is replicated and visible; server acceptance/tolerances are unknown.
-- Evidence and limitations: games/drive-highway/DRIVE_HIGHWAY.md.
-- Re-inject safe: self-teardown on load; K = unload; Delete = panic.
local BUILD_VERSION = "2026-10-30.4"
if game.GameId ~= 10768476566 and game.PlaceId ~= 120511086614436 then return end
local G = getgenv()
local HOST = G.__R3ST_HOST
if not (HOST and HOST.ui and HOST.host and HOST.host.Parent) then return end
local Log = loadfile("log.lua")()("drive_highway_hub", { print = false })
local GKEY = "__DRIVE_HIGHWAY_HUB"
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
local Players = game:GetService("Players")
local Http = game:GetService("HttpService")
local UIS = game:GetService("UserInputService")
local Tags = game:GetService("CollectionService")
local LP = Players.LocalPlayer
local CONFIG_FILE = "drive_highway_hub_config.json"

-- CORE BEGIN
local Core = {}
Core.defaults = { enabled = false, power = 1, gearing = 1, grip = 1, brakes = 1,
	roll = 1, downforce = 1, nitrous = 1, guard = false, contact = false,
	limiter = false, maxMph = 100, reaction = 1.5, paint = false, hue = 0.72 }
Core.limits = { power = { 1, 3 }, gearing = { 1, 1.25 }, grip = { 1, 2 },
	brakes = { 1, 2 }, roll = { 1, 2 }, downforce = { 1, 3 }, nitrous = { 1, 2 },
	maxMph = { 20, 220 }, reaction = { 0.5, 3 }, hue = { 0, 1 } }
function Core.profile(saved)
	local out = table.clone(Core.defaults)
	if type(saved) ~= "table" then return out end
	for key, default in next, out do
		local v = rawget(saved, key)
		if type(v) == type(default) then
			if type(v) == "boolean" then out[key] = v
			elseif v == v and math.abs(v) < math.huge then
				out[key] = math.clamp(v, Core.limits[key][1], Core.limits[key][2])
			end
		end
	end
	return out
end
function Core.overrides(base, p)
	-- Do not clone bound functions: their upvalues still refer to the old tune.
	-- Native derive deep-copies data and rebinds gearRatio/inputRpm/speedAt.
	local out = {}
	if not p.enabled then return out end
	local thrust = p.power * p.gearing
	if type(base.electric) == "table" and (thrust ~= 1 or p.gearing ~= 1) then
		error("Electric power/gearing adapter is not proven; use stock multipliers")
	end
	if thrust ~= 1 then
		out.fullLoadTorque = {}
		for i, point in ipairs(base.fullLoadTorque) do
			out.fullLoadTorque[i] = { point[1], point[2] * thrust }
		end
		out.clutchCapacity = base.clutchCapacity * thrust
		if base.clutchBiteCapacity then out.clutchBiteCapacity = base.clutchBiteCapacity * thrust end
	end
	if p.gearing ~= 1 then out.finalDrive = base.finalDrive / p.gearing end
	if p.grip ~= 1 then out.tyre = { muX = base.tyre.muX * p.grip, muY = base.tyre.muY * p.grip } end
	if p.brakes ~= 1 then
		out.brakeTorque = {}
		for i, torque in next, base.brakeTorque do out.brakeTorque[i] = torque * p.brakes end
	end
	if p.roll ~= 1 then
		out.arbRollFront = base.arbRollFront * p.roll
		out.arbRollRear = base.arbRollRear * p.roll
	end
	if p.downforce ~= 1 then out.aero = { downforceAt200 = base.aero.downforceAt200 * p.downforce } end
	if p.nitrous ~= 1 then
		out.nitrousShotPS = base.nitrousShotPS * p.nitrous
		if base.nitrousMaxTorque then out.nitrousMaxTorque = base.nitrousMaxTorque * p.nitrous end
	end
	return out
end
function Core.brakeDistance(speedStuds, reaction)
	-- 8 m/s^2 assumed deceleration, not a claim about every car's grip.
	return math.clamp(math.abs(speedStuds) * reaction + speedStuds * speedStuds * 0.2452 / 16, 8, 650)
end
function Core.limit(controls, mph, p, obstacle)
	if p.guard and obstacle then
		controls.throttle = 0
		controls.brake = math.max(tonumber(controls.brake) or 0, 1)
		controls.nitrous = false
	elseif p.limiter and mph > p.maxMph then
		controls.throttle = 0
		controls.nitrous = false
		if mph > p.maxMph + 4 then controls.brake = math.max(tonumber(controls.brake) or 0, 0.25) end
	end
end
-- CORE END

local cfg = { default = Core.profile(), profiles = {}, esp = false, espRange = 2000 }
local S = { alive = true, conns = {}, live = {}, revision = 0, esp = {},
	status = "Sit in a RacerCar DriverSeat", guardStatus = "Off", pending = true }
local Shell
local function guard(tag, fn, ...)
	if not S.alive or type(fn) ~= "function" then return false end
	local ok, result = pcall(fn, ...)
	if not ok then Log.err(tag, result) end
	return ok, result
end
local function profile() return S.key and cfg.profiles[S.key] or cfg.default end
local function dirty()
	S.revision += 1
	S.dirtyAt = os.clock()
	S.saveFailed = false
end
local function save()
	local ok, raw = pcall(Http.JSONEncode, Http, cfg)
	local written, reason = false, raw
	if ok then written, reason = pcall(writefile, CONFIG_FILE, raw) end
	if not written then
		S.saveFailed = true
		if not S.dirtyAt then S.dirtyAt = os.clock() end
		Log.info("Config write failed")
		return false, reason
	end
	S.saveFailed, S.dirtyAt = false, nil
	return true
end
local function loadConfig()
	local ok, raw = pcall(readfile, CONFIG_FILE)
	if not ok then return end
	local decoded, data = pcall(Http.JSONDecode, Http, raw)
	if not decoded or type(data) ~= "table" then return end
	cfg.default = Core.profile(data.default)
	cfg.esp = data.esp == true
	if type(data.espRange) == "number" and data.espRange == data.espRange then
		cfg.espRange = math.clamp(data.espRange, 100, 5000)
	end
	if type(data.profiles) == "table" then
		for id, value in next, data.profiles do
			if type(id) == "string" and #id <= 100 then cfg.profiles[id] = Core.profile(value) end
		end
	end
end
local function setProfile(key, value)
	if not S.alive then return end
	local p = table.clone(profile())
	p[key] = value
	p = Core.profile(p)
	if S.key then cfg.profiles[S.key] = p else cfg.default = p end
	S.applyAt = os.clock() + 0.2
	dirty()
end
local function driving()
	local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
	local seat = hum and hum.SeatPart
	local car = seat and seat.Parent
	if seat and seat.Name == "DriverSeat" and car and Tags:HasTag(car, "RacerCar")
		and car:GetAttribute("Owner") == LP.UserId then return car end
	return nil
end
local function owns(b)
	if not b or driving() ~= b.car or not b.root.Parent then return false end
	if type(isnetworkowner) ~= "function" then return false end
	local ok, yes = pcall(isnetworkowner, b.root)
	return ok and yes == true
end
local function notify(b)
	if b.ctx.changed and type(b.ctx.changed.Fire) == "function" then b.ctx.changed:Fire("refit", {}) end
end
local function restoreAttribute(b, key)
	local r = b.attrs[key]
	if r then
		if b.car.Parent and b.car:GetAttribute(key) == r.applied then b.car:SetAttribute(key, r.base) end
		b.attrs[key] = nil
	end
end
local function attribute(b, key, value)
	local r = b.attrs[key]
	if value == nil then restoreAttribute(b, key); return end
	local current = b.car:GetAttribute(key)
	if r and current ~= r.applied then b.attrs[key] = nil; b.blocked[key] = true; return end
	if b.blocked[key] then return end
	if not r then r = { base = current }; b.attrs[key] = r end
	if current ~= value then b.car:SetAttribute(key, value) end
	r.applied = value
end
local function restoreTune(b)
	if b.applied and b.ctx.tune == b.applied then
		b.ctx.tune = b.base
		notify(b)
	end
	b.applied = nil
end
local function unbind()
	local b = S.bound
	S.bound = nil
	if not b then return end
	if b.wrapper and rawget(b.input, "update") == b.wrapper then rawset(b.input, "update", b.originalField) end
	pcall(restoreTune, b)
	for _, key in ipairs({ "Paint", "PassGhost" }) do pcall(restoreAttribute, b, key) end
	S.guardStatus = "Off"
end
local function obstacle(b, p)
	local velocity = b.root.AssemblyLinearVelocity
	if velocity.Magnitude < 8 then return false end
	local forward = b.root.CFrame.LookVector
	local along = velocity:Dot(forward)
	local direction = along < 0 and -forward or forward
	local distance = Core.brakeDistance(along, p.reaction)
	-- Three horizontal rays avoid hitting the road under the car. They cannot
	-- guarantee detection of every streamed/non-queryable traffic collider.
	local origin = b.root.Position + Vector3.new(0, 1, 0)
	local right = b.root.CFrame.RightVector
	for _, x in ipairs({ -2.5, 0, 2.5 }) do
		local hit = workspace:Raycast(origin + right * x, direction * distance, b.rays)
		if hit and hit.Normal:Dot(direction) < -0.15 then return true end
	end
	return false
end
local function installInput(b)
	if b.wrapper then return end
	b.originalField = rawget(b.input, "update")
	local original = b.input.update
	if type(original) ~= "function" then return end
	b.wrapper = function(self, ...)
		local results = table.pack(original(self, ...))
		if S.alive and S.bound == b and owns(b) and not b.ctx.controls.blocked and not b.ctx.controls.exitHold then
			local ok, err = pcall(function()
				local p = profile()
				local blocked = p.guard and obstacle(b, p) or false
				S.guardStatus = p.guard and (blocked and "Braking for obstacle" or "Watching ahead") or "Off"
				Core.limit(b.ctx.controls, b.root.AssemblyLinearVelocity.Magnitude * 0.2452 * 2.2369363, p, blocked)
			end)
			if not ok and not b.inputError then b.inputError = true; Log.err("input guard", err) end
		end
		return table.unpack(results, 1, results.n)
	end
	rawset(b.input, "update", b.wrapper)
end
local function scan(car)
	if type(getgc) ~= "function" then S.status = "getgc unavailable"; return nil end
	-- Once per seat/retry, never a per-frame GC walk; yields and cancels on seat change.
	for i, holder in ipairs(getgc(true)) do
		if type(holder) == "table" and getmetatable(holder) == nil then
			local ctx, systems = rawget(holder, "ctx"), rawget(holder, "presim")
			if type(ctx) == "table" and getmetatable(ctx) == nil and rawget(ctx, "car") == car
				and rawget(ctx, "isLocalDriver") == true and type(systems) == "table" then
				local chassis, input
				for _, record in next, systems do
					if type(record) == "table" then
						if rawget(record, "path") == "Sim/Vehicle" then
							local sys = rawget(record, "sys")
							chassis = type(sys) == "table" and rawget(sys, "chassis")
						elseif rawget(record, "path") == "Input/Gate" then input = rawget(record, "sys") end
					end
				end
				if chassis and input and ctx.root and type(ctx.tune) == "table"
					and type(ctx.controls) == "table" and ctx.changed and type(ctx.changed.Fire) == "function" then
					local rays = RaycastParams.new()
					rays.FilterType = Enum.RaycastFilterType.Exclude
					rays.FilterDescendantsInstances = { car, LP.Character }
					rays.RespectCanCollide = true
					return { car = car, ctx = ctx, root = ctx.root, chassis = chassis,
						input = input, base = ctx.tune, attrs = {}, blocked = {}, rays = rays }
				end
			end
		end
		if i % 2000 == 0 then
			if not S.alive or driving() ~= car then return nil end
			task.wait()
		end
	end
	return nil
end
local function tune(b, p)
	if b.ctx.tune ~= b.applied and b.ctx.tune ~= b.base then
		-- Game refit replaced our copy. New game tune becomes the baseline.
		b.base = b.ctx.tune; b.applied = nil; b.revision = nil
	end
	if b.revision == S.revision or (S.applyAt and os.clock() < S.applyAt) then return end
	if not p.enabled then restoreTune(b)
	else
		local overrides = Core.overrides(b.base, p)
		if next(overrides) == nil then restoreTune(b)
		else
			local derived = S.factory.derive(b.base, overrides, b.ctx.hardpoints)
			b.applied = derived
			b.ctx.tune = derived
			notify(b)
		end
	end
	b.revision = S.revision
	Log.info(string.format("tune enabled=%s power=%.2f gearing=%.2f grip=%.2f brakes=%.2f roll=%.2f downforce=%.2f nitrous=%.2f guard=%s contact=%s limiter=%s paint=%s",
		tostring(p.enabled), p.power, p.gearing, p.grip, p.brakes, p.roll, p.downforce, p.nitrous,
		tostring(p.guard), tostring(p.contact), tostring(p.limiter), tostring(p.paint)))
end
local function clearESP()
	for player, item in next, S.esp do
		item.gui:Destroy(); S.esp[player] = nil
	end
end
local function updateESP()
	if not cfg.esp then clearESP(); return end
	local host = LP:FindFirstChildOfClass("PlayerGui")
	if not host or not host.Parent then clearESP(); return end
	local seen = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LP then
			local character = player.Character
			local part = character and (character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart"))
			if part and part:IsA("BasePart") then
				seen[player] = true
				local item = S.esp[player]
				if not item then
					local gui = Instance.new("BillboardGui")
					item = { gui = gui }; S.esp[player] = item
					gui.Name = "DrivePlayerTag"; gui.AlwaysOnTop = true
					gui.ResetOnSpawn = false; gui.LightInfluence = 0
					gui.Size = UDim2.fromOffset(240, 40); gui.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
					local label = Instance.new("TextLabel")
					label.Size = UDim2.fromScale(1, 1); label.BackgroundTransparency = 1
					label.TextColor3 = Color3.fromRGB(205, 178, 255); label.TextStrokeTransparency = 0.25
					label.Font = Enum.Font.GothamBold; label.TextSize = 13; label.Parent = gui
					item.label = label
				end
				-- Independent of Hub visibility; ownership remains with this module.
				item.gui.Parent = host
				item.gui.Adornee = part; item.gui.MaxDistance = cfg.espRange
				local camera = workspace.CurrentCamera
				local distance = camera and (camera.CFrame.Position - part.Position).Magnitude or 0
				item.label.Text = string.format("%s (@%s)\n%.0f studs", player.DisplayName, player.Name, distance)
			end
		end
	end
	for player, item in next, S.esp do
		if not seen[player] then item.gui:Destroy(); S.esp[player] = nil end
	end
end
local function panic()
	cfg.esp = false
	for _, p in next, cfg.profiles do
		p.enabled = false; p.guard = false; p.contact = false; p.limiter = false; p.paint = false
	end
	for key, value in next, Core.defaults do
		if type(value) == "boolean" then cfg.default[key] = false end
	end
	dirty(); S.panic = false
end
local function tick()
	if S.panic then panic() end
	if S.dirtyAt and not S.saveFailed and os.clock() - S.dirtyAt > 0.5 then save() end
	local car = driving()
	if S.bound and (S.bound.car ~= car or not owns(S.bound)
		or S.key ~= S.bound.car:GetAttribute("CarId")) then unbind() end
	if car and not S.bound and os.clock() >= (S.retryAt or 0) then
		S.retryAt = os.clock() + 5
		S.status = "Finding local driver systems"
		local b = scan(car)
		if b and S.alive then
			local id = car:GetAttribute("CarId")
			S.key = type(id) == "string" and id or nil
			if S.key and not cfg.profiles[S.key] then cfg.profiles[S.key] = Core.profile(cfg.default) end
			if owns(b) then S.bound = b; S.revision += 1 end
		end
	end
	local b = S.bound
	if b then
		local p = profile()
		if p.guard or p.limiter then installInput(b)
		elseif b.wrapper then
			if rawget(b.input, "update") == b.wrapper then rawset(b.input, "update", b.originalField) end
			b.wrapper = nil; S.guardStatus = "Off"
		end
		tune(b, p)
		-- Native Dresser watches Paint; native CarContact reads PassGhost.
		attribute(b, "Paint", p.paint and Color3.fromHSV(p.hue, 0.8, 0.95) or nil)
		attribute(b, "PassGhost", p.contact and true or nil)
		S.status = "Local driver ready | " .. tostring(S.key or "unknown car")
	else
		if not car then S.status = "Sit in your owned RacerCar DriverSeat" end
	end
	updateESP()
end
local function destroy()
	if not S.alive then return true end
	local saved, reason = save()
	if saved == false then return false, reason end
	if Shell then
		local stopped, why = Shell.destroy()
		if stopped == false then return false, why end
	end
	S.alive = false
	for _, conn in ipairs(S.conns) do pcall(function() conn:Disconnect() end) end
	if S.worker and coroutine.running() ~= S.worker then pcall(task.cancel, S.worker) end
	pcall(unbind); pcall(clearESP)
	if G[GKEY] == S or G[GKEY] == S.handle then G[GKEY] = nil end
	Log.info("destroyed; owned state restored")
	return true
end
S.destroy = destroy
G[GKEY] = S
local function boot()
	loadConfig()
	local Kit = HOST.ui
	Shell = Kit.moduleShell({ id = "drive-highway", title = "DRIVE:Highway", version = BUILD_VERSION,
		subtitle = "Private car tuning, predictive braking, local paint and player names",
		gameId = 10768476566, placeId = 120511086614436, tabs = { "Drive", "Tune", "Style", "Players", "Notes" },
		live = S.live, conns = S.conns, guard = guard, onUnload = destroy, reloadSafe = true })
	local W = Shell.W
	local drive, tuning, style, players, notes = Shell.page("Drive"), Shell.page("Tune"), Shell.page("Style"), Shell.page("Players"), Shell.page("Notes")
	local function toggle(page, label, key, desc)
		W.toggle(page, { label = label, desc = desc, get = function() return profile()[key] end,
			set = function(v) setProfile(key, v) end,
			ready = function() return S.bound ~= nil, S.bound and "Driver bound; live behavior unverified" or "Waiting for owned driver seat" end })
	end
	local function slider(page, label, key, tradeoff)
		local range = Core.limits[key]
		W.slider(page, { label = label, min = range[1], max = range[2], step = key == "maxMph" and 1 or 0.05,
			get = function() return profile()[key] end, set = function(v) setProfile(key, v) end, tradeoff = tradeoff })
	end
	W.section(drive, "Driver assistance")
	W.statusRow(drive, function() return "Adapter: " .. S.status end)
	toggle(drive, "Crash guard (auto brake)", "guard", "Predictive braking; not invulnerability. Cannot guarantee stopping.")
	W.statusRow(drive, function() return "Crash guard: " .. S.guardStatus end)
	slider(drive, "Reaction time (seconds)", "reaction", "Longer = earlier braking; three forward rays, not full collision prediction.")
	toggle(drive, "Player-car contact guard", "contact", "Local native PassGhost path only; does not protect against traffic or walls.")
	toggle(drive, "Speed limiter", "limiter", "Cuts throttle/nitrous above the target; adds gentle braking above +4 mph.")
	slider(drive, "Limit (mph)", "maxMph")
	W.button(drive, "Panic: restore stock", "Disable all profiles and player tags", function() S.panic = true end)
	W.section(tuning, "Saved per CarId; first run is stock")
	toggle(tuning, "Tuning enabled", "enabled", "Only your owned driver chassis. Stock RPM/audio and native simulation remain.")
	slider(tuning, "Power multiplier", "power", "Visible replicated motion. Electric power/gearing support is not proven.")
	slider(tuning, "Taller gearing", "gearing", "Same RPM, longer gearing including reverse; torque/clutch compensate wheel thrust.")
	slider(tuning, "Tyre grip", "grip")
	slider(tuning, "Brake strength", "brakes")
	slider(tuning, "Anti-roll stiffness", "roll", "Reduces suspension roll; cannot recover a flipped car.")
	slider(tuning, "Downforce multiplier", "downforce", "Native speed-dependent aero; zero stock downforce remains zero.")
	slider(tuning, "Nitrous strength", "nitrous", "Stock bottle duration, cooldown, input and ownership remain unchanged.")
	W.section(style, "Local preview only")
	toggle(style, "Paint preview", "paint", "Native Paint/Dresser input; no garage purchase or saved ownership change.")
	slider(style, "Paint hue", "hue", "0 red, 0.33 green, 0.67 blue. Restore checks for other writers.")
	W.section(players, "Named player ESP")
	W.toggle(players, { label = "Player names", desc = "Display name, @username and distance; no targeting or remote calls.",
		get = function() return cfg.esp end, set = function(v) cfg.esp = v == true; dirty() end })
	W.slider(players, { label = "Tag range (studs)", min = 100, max = 5000, step = 100,
		get = function() return cfg.espRange end, set = function(v) cfg.espRange = math.clamp(v, 100, 5000); dirty() end })
	W.section(notes, "Rolls and money: evidence, not promises")
	W.note(notes, "Crate roll invokes the server and consumes its car/tier/duplicate/refund response. Changing the spin animation or local odds table does not improve the reward.")
	W.note(notes, "ScoreClient tracks normal driving rewards and receives score_paid/score_sync. No arbitrary cash, rare-roll or reward-spoof control is included. Server validation and motion tolerances are unknown.")
	W.note(notes, "Crash guard is only auto-braking. Fast motion is visible to others. Native Net inspects executor environments and telemetry listens to errors; no bypass or concealment is installed.")
	W.note(notes, "K unloads; Delete restores stock. Saved per-car toggles resume next load. Local deployment is not a live gameplay test.")
	Shell.ready()
	S.handle = { build = BUILD_VERSION, embedded = true, destroy = destroy,
		flush = function() if S.dirtyAt then return save() end return true end,
		panic = function() S.panic = true end, status = function() return S.status end }
	G[GKEY] = S.handle
	Log.session("build=" .. BUILD_VERSION .. " saved player-tags=" .. tostring(cfg.esp))
	S.conns[#S.conns + 1] = UIS.InputBegan:Connect(function(input, processed)
		if processed or UIS:GetFocusedTextBox() then return end
		if input.KeyCode == Enum.KeyCode.Delete then S.panic = true
		elseif input.KeyCode == Enum.KeyCode.K then S.unload = true end
	end)
	S.worker = task.spawn(function()
		-- Game closures are called only after shell mount, on this worker.
		local ok, factory = pcall(function()
			return require(game:GetService("ReplicatedStorage").Modules.Game.Racer.Sim.TuneFactory)
		end)
		if ok and type(factory) == "table" and type(factory.derive) == "function" then S.factory = factory
		else S.status = "TuneFactory unavailable"; Log.info(S.status); return end
		while S.alive do
			if S.unload then destroy(); break end
			local worked, err = pcall(tick)
			if not worked then
				pcall(unbind)
				S.status = "Adapter error; restore attempted (see file log)"
				if not S.failed then Log.err("worker", err); S.failed = true end
			end
			task.wait(0.2)
		end
	end)
end
local ok, err = pcall(boot)
if not ok then Log.err("boot", err); destroy() end
