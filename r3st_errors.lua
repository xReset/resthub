-- R3ST errors v2026-12-24.4 (2026-12-24)
-- 2026-12-24.4 Notices trouble without a report: kicks, freezes, low fps, controls that fail or get pressed again and again.
-- 2026-12-24.3 Repeats are counted, longer lines.
-- 2026-12-24.1 Activity log: what our scripts write to their logs is cleaned and sent too, after its own yes.
-- 2026-12-23.1 First build: Hub-wide error capture, cleaning, local log and consented upload.
-- Listens only: no hooks, no game remotes, no prints. Nothing leaves this PC until the
-- person allows it once (r3st_errors.json); the person never has to report anything.
-- REINJECT: a newer build replaces the resident one; the Hub that owns it destroys it.
local BUILD_VERSION = "2026-12-24.4"
local KEY = "__R3ST_ERRORS"
-- Write-only public intake. Nothing can be read back from it.
local ENDPOINT = "https://discord-bot.tail380340.ts.net/hub-errors"
local SETTINGS_FILE, QUEUE_FILE, LOG_FILE = "r3st_errors.json", "r3st_errors_queue.json", "logs/r3st_errors.log"
local MAX_ERRORS, MAX_WARNS, MAX_QUEUE, MAX_BATCH = 60, 25, 100, 8
local TICK, REPEAT_EVERY, MAX_BACKOFF = 5, 60, 600
local LOG_EVERY, MAX_LINES, MAX_LOG_BATCH, LINES_A_SECOND, MAX_ROW = 10, 600, 150, 30, 400
local G = getgenv()
local prior = G[KEY]
if type(prior) == "table" and prior.version == BUILD_VERSION and prior.alive() then return prior end
if type(prior) == "table" and type(prior.destroy) == "function" then pcall(prior.destroy) end

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local E = { version = BUILD_VERSION }
local alive, share, logs, owner, busy, dirty = true, nil, nil, nil, false, false
local queue, seen, trail, conns, private = {}, {}, {}, {}, {}
local errors, warns, dropped, trailAt = 0, 0, 0, 0
local windowAt, windowCount, lastRow, again = 0, 0, nil, 0
local nextSend, backoff, lastRepeat, lastSent, lastFailure = 0, 0, os.clock(), nil, nil
-- The activity log outlives a Hub reload, so one evening is one session. n counts every line: a gap is a dropped line.
local feed = type(G.__R3ST_FEED) == "table" and G.__R3ST_FEED or { session = HttpService:GenerateGUID(false), n = 0, rows = {} }
G.__R3ST_FEED = feed
local session = feed.session
local lineAt, lineCount, nextLog = 0, 0, 0
local context = function() return {} end
-- Only errors that name one of our own files are ours; the game's own errors are ignored.
local owned = {}
for _, file in ipairs({ "hub.lua", "r3st_ui.lua", "r3st_runtime.lua", "r3st_errors.lua", "anims.lua",
	"log.lua", "loader.lua", "admin.lua", "admin_core.lua", "admin_rejoin.lua" }) do
	owned[file] = true
end

local function remember(player)
	for _, name in ipairs({ player.Name, player.DisplayName, tostring(player.UserId) }) do
		if type(name) == "string" and #name >= 3 then
			-- Whole words only, but a display name may start or end with a symbol.
			local plain = name:gsub("%p", "%%%0")
			private[name] = (name:match("^[%w_]") and "%f[%w_]" or "") .. plain .. (name:match("[%w_]$") and "%f[^%w_]" or "")
			-- Games glue the account name onto their own names ("SomebodyCar"), so a long one goes anywhere.
			if name == player.Name and #name >= 6 then private[name] = plain end
		end
	end
end
local function clean(value, limit)
	local text = tostring(value)
	if #text > limit * 2 then -- cut at a space: half a name would slip past the filters below
		text = text:sub(1, limit * 2)
		text = text:match("^(.*)%s") or ("<long text>")
	end
	-- First: the patterns below cost length squared on one huge word.
	text = text:gsub("[%w_%-]+", function(word) if #word >= 40 then return "<token>" end end)
	text = text:gsub("\r", ""):gsub("[%z\1-\8\11-\31\127]", " ")
	text = text:gsub("%f[%a]%a[%w+.-]*://%S+", "<url>"):gsub("%f[%w._%%+-][%w._%%+-]+@[%w.-]+%.%a%a+", "<email>")
	-- Keep the file name, drop the folders (they hold the Windows user name).
	text = text:gsub("%a:[\\/][^\n\"'<>|:]*[\\/]", "")
	text = text:gsub("/(%a+)/[^/%s]+", function(root) if root == "home" or root == "Users" then return "<home>" end end)
	text = text:gsub("%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x", "<guid>")
	text = text:gsub("%d+%.%d+%.%d+%.%d+", "<ip>")
	for name, pattern in pairs(private) do
		if text:find(name, 1, true) then text = text:gsub(pattern, "<player>") end
	end
	text = text:gsub("%d+", function(digits) if #digits >= 7 then return "<id>" end end)
	text = text:sub(1, limit)
	if not utf8.len(text) then text = text:gsub("[\128-\255]", "?") end
	return text
end
local function locate(text)
	text = tostring(text or ""):sub(1, 6000)
	if not text:find(".lua", 1, true) then return end -- every game error passes here; stay cheap
	for file, line in text:gmatch("%f[%w_%-]([%w_%-]+%.lua)[%]\"']*:(%d+)") do
		if owned[file] then return file, tonumber(line) end
	end
end
local function recentTrail()
	local out = {}
	for i = math.max(1, trailAt - 14), trailAt do
		local item = trail[(i - 1) % 15 + 1]
		if item then out[#out + 1] = clean(item, 200) end
	end
	return out
end
local persistedAt = -1
local function persist(now)
	-- One write a second at most during an error storm; the loop writes the rest.
	if not now and os.clock() - persistedAt < 1 then dirty = true; return end
	dirty, persistedAt = false, os.clock()
	local ok, raw = pcall(HttpService.JSONEncode, HttpService, queue)
	if ok then pcall(writefile, QUEUE_FILE, raw) end
end
local function push(event)
	queue[#queue + 1] = event
	while #queue > MAX_QUEUE do table.remove(queue, 1); dropped += 1 end
	persist()
end
local function writeLocal(event)
	pcall(function()
		if makefolder and isfolder and not isfolder("logs") then makefolder("logs") end
		local line = ("[%s] %s %s %s\n"):format(os.date("%Y-%m-%d %H:%M:%S"), event.severity:upper(), event.source, event.message)
		if event.stack then line ..= event.stack .. "\n" end
		if appendfile and isfile and isfile(LOG_FILE) then appendfile(LOG_FILE, line) else writefile(LOG_FILE, line) end
	end)
end
local function newEvent(kind, severity, source, message, stack)
	local ok, where = pcall(context)
	where = ok and type(where) == "table" and where or {}
	local function short(value) return value ~= nil and clean(value, 80) or nil end
	return {
		id = HttpService:GenerateGUID(false), session = session, t = os.time(), count = 1,
		kind = kind, severity = severity, source = clean(source, 60), message = clean(message, 1000),
		stack = stack and stack ~= "" and clean(stack, 3000) or nil,
		placeId = game.PlaceId, gameId = game.GameId,
		hub = short(where.hub), module = short(where.module), moduleBuild = short(where.moduleBuild),
	}
end
local feedLine
local function capture(kind, severity, source, message, stack)
	message = tostring(message)
	local file, line = locate(message)
	if not file then file, line = locate(stack) end
	if file then severity = "error" end
	local key = tostring(file or source) .. "|" .. message:sub(1, 300):gsub("%d+", "#")
	local known = seen[key]
	if known then
		-- An uncaught error arrives on two engine signals; count only the one that saw it first.
		if known.kind == kind or kind == "log" then known.again += 1; known.last = os.time() end
		if stack and stack ~= "" and not known.event.stack then
			known.event.stack = clean(stack, 3000)
			dirty = true
		end
		return
	end
	local now = os.clock()
	if now - windowAt >= 1 then windowAt, windowCount = now, 0 end
	windowCount += 1
	if windowCount > 20 then dropped += 1; return end
	if severity ~= "warn" then errors += 1 else warns += 1 end
	if (severity ~= "warn" and errors > MAX_ERRORS) or (severity == "warn" and warns > MAX_WARNS) then
		dropped += 1
		return
	end
	local event = newEvent(kind, severity, source, message, stack)
	event.file, event.line, event.trail = file, line, recentTrail()
	if kind == "engine" or kind == "console" then -- not from a logger, so the run would not show it
		if share ~= false then pcall(feedLine, os.date("%H:%M:%S ") .. "uncaught ERR " .. message) end
	end
	seen[key] = { event = event, kind = kind, again = 0, last = event.t }
	writeLocal(event)
	if share ~= false then push(event) end
end

function feedLine(row)
	local now = os.clock()
	if now - lineAt >= 1 then lineAt, lineCount = now, 0 end
	lineCount += 1
	feed.n += 1
	if lineCount > LINES_A_SECOND then return end
	feed.rows[#feed.rows + 1] = { n = feed.n, text = clean(row, MAX_ROW) }
	if #feed.rows > MAX_LINES then table.remove(feed.rows, 1) end
end

-- A line repeated every frame must not push out the history, but how often it came does matter.
local function noteRepeats()
	if again > 0 and share ~= false then
		pcall(feedLine, os.date("%H:%M:%S ") .. ("(previous line %d more time%s)"):format(again, again == 1 and "" or "s"))
	end
	again = 0
end

-- Called by lib/log.lua for every module that uses the shared logger.
function E.log(tag, level, message, err, stack)
	if not alive then return end
	local text = tostring(message)
	if err ~= nil then text ..= " | " .. tostring(err) end
	local row = tostring(tag) .. " " .. tostring(level) .. " " .. text:sub(1, 600)
	if row == lastRow then
		again += 1
	else
		noteRepeats()
		lastRow = row
		trailAt += 1
		trail[(trailAt - 1) % 15 + 1] = os.date("%H:%M:%S ") .. row
		if share ~= false then pcall(feedLine, trail[(trailAt - 1) % 15 + 1]) end
	end
	if level == "ERR" or level == "WARN" then
		capture("log", level == "ERR" and "error" or "warn", tag, text, stack)
	end
end
function E.own(files)
	for _, file in ipairs(files) do if type(file) == "string" then owned[file] = true end end
end
function E.setContext(fn) context = fn end
function E.alive() return alive end
function E.shared() return share end
-- False until the person has said yes to the question that names the activity log.
function E.asked() return share == false or share == true and logs == true end

local function post(events, activity)
	local requestApi = request or http_request or (syn and syn.request)
	if type(requestApi) ~= "function" then return false, "this executor has no HTTP request function" end
	local encoded, body = pcall(HttpService.JSONEncode, HttpService, { schema = 1, client = BUILD_VERSION, events = events, log = activity })
	if not encoded then return false, "could not encode", true end
	local ok, response = pcall(requestApi, { Url = ENDPOINT, Method = "POST",
		Headers = { ["Content-Type"] = "application/json" }, Body = body })
	local code = ok and type(response) == "table" and tonumber(response.StatusCode) or 0
	if code >= 200 and code < 300 then return true end
	-- A batch the server refuses will never be accepted; retrying would block newer errors.
	return false, code == 0 and "no connection" or "server said " .. code, code == 400 or code == 413
end
local function collectRepeats()
	lastRepeat = os.clock()
	noteRepeats()
	for _, known in pairs(seen) do
		if known.again > 0 then
			local copy = table.clone(known.event)
			copy.id, copy.t, copy.count = HttpService:GenerateGUID(false), known.last, known.again
			copy.stack, copy.trail = nil, nil
			known.again = 0
			if share ~= false then push(copy) end
		end
	end
end
function E.flush()
	if not alive or share ~= true or busy or #queue == 0 then return false end
	busy = true
	local batch = {}
	for i = 1, math.min(#queue, MAX_BATCH) do batch[i] = queue[i] end
	local ok, why, refused = post(batch)
	busy = false
	if ok or refused then
		local gone = {}
		for _, event in ipairs(batch) do gone[event.id] = true end
		for i = #queue, 1, -1 do if gone[queue[i].id] then table.remove(queue, i) end end
		if alive then persist(true) end
	end
	if ok then lastSent, lastFailure, backoff = os.time(), nil, 0
	else lastFailure, backoff = why, math.min(MAX_BACKOFF, math.max(30, backoff * 2)) end
	nextSend = os.clock() + backoff
	return ok, why
end
local function sendLog()
	if share ~= true or logs ~= true or busy or #feed.rows == 0 then return false end
	busy = true
	local rows, last = {}, 0
	for i = 1, math.min(#feed.rows, MAX_LOG_BATCH) do
		rows[i] = { feed.rows[i].n, feed.rows[i].text }
		last = feed.rows[i].n
	end
	local ok, where = pcall(context)
	where = ok and type(where) == "table" and where or {}
	local function short(value) return value ~= nil and clean(value, 80) or nil end
	local boot = G.__RESTHUB_LOADER
	local sent, why, refused = post({}, { session = session, hub = short(where.hub), module = short(where.module),
		moduleBuild = short(where.moduleBuild), release = type(boot) == "table" and short(boot.release) or nil,
		placeId = game.PlaceId, gameId = game.GameId, owner = owner and 1 or nil, rows = rows })
	busy = false
	if sent or refused then
		while feed.rows[1] and feed.rows[1].n <= last do table.remove(feed.rows, 1) end
	end
	if sent then lastSent, lastFailure, backoff = os.time(), nil, 0
	else lastFailure, backoff = why, math.min(MAX_BACKOFF, math.max(30, backoff * 2)) end
	nextLog = os.clock() + (sent and #feed.rows == 0 and LOG_EVERY or backoff)
	return sent, why
end
E.flushLog = sendLog
-- Resolves true once the answer is saved. Turning it off also deletes what was waiting.
function E.setShare(value)
	share, logs = value == true, value == true
	if not share then table.clear(queue); table.clear(feed.rows); persist(true) end
	nextSend, nextLog = 0, 0
	return pcall(writefile, SETTINGS_FILE, HttpService:JSONEncode({ share = share, logs = logs, owner = owner }))
end
-- Nobody writes reports, so the Hub notices trouble itself. One notice is one issue with the run that led to it.
-- The text must come from our own source or go through the cleaner.
function E.notice(text)
	if not alive then return end
	E.log("noticed", "INFO", text)
	capture("auto", "report", "noticed", text)
	nextSend, nextLog = math.min(nextSend, os.clock() + backoff), math.min(nextLog, os.clock() + backoff)
end
-- A person used a switch or button. Doing the same thing over and over means it does not work for them.
local presses = {}
function E.control(name, value, failure)
	if not alive then return end
	name = tostring(name):sub(1, 80)
	E.log("control", "INFO", name .. " " .. tostring(value))
	if failure then E.notice(name .. " did not work: " .. tostring(failure)) return end
	local now, item = os.clock(), presses[name]
	if not item or now - item.at > 30 then item = { at = now, count = 0 }; presses[name] = item end
	item.count += 1
	if item.count == 6 then E.notice(name .. " used 6 times in 30 seconds") end
end
function E.status()
	return { alive = alive, version = BUILD_VERSION, share = share, logs = logs, session = session, lines = #feed.rows, queued = #queue, errors = errors, warnings = warns,
		dropped = dropped, lastSent = lastSent, lastFailure = lastFailure }
end
function E.destroy()
	if not alive then return end
	collectRepeats()
	persist(true)
	alive = false
	task.spawn(function() -- the last lines; what stays is sent by the next Hub in this session
		sendLog()
		-- Issues too: this may be the last time they play. The file keeps them, and the intake drops doubles.
		if share == true and #queue > 0 then post({ table.unpack(queue, 1, MAX_BATCH) }) end
	end)
	for _, conn in ipairs(conns) do pcall(function() conn:Disconnect() end) end
	if G[KEY] == E then G[KEY] = nil end
end

local function readJson(path)
	local ok, raw = pcall(readfile, path)
	if not ok or type(raw) ~= "string" or #raw > 1048576 then return end
	local decoded, value = pcall(HttpService.JSONDecode, HttpService, raw)
	return decoded and type(value) == "table" and value or nil
end
local settings = readJson(SETTINGS_FILE)
if settings and type(settings.share) == "boolean" then share = settings.share end
if settings and share == true then logs = settings.logs == true or nil end
if settings then owner = settings.owner == true or nil end -- set by hand on the developer's own PC
-- Errors from a session that crashed or was kicked before they could be sent.
for _, event in ipairs(share ~= false and readJson(QUEUE_FILE) or {}) do
	if type(event) == "table" and type(event.id) == "string" and #queue < MAX_QUEUE then queue[#queue + 1] = event end
end
pcall(function()
	for _, player in ipairs(Players:GetPlayers()) do remember(player) end
	conns[#conns + 1] = Players.PlayerAdded:Connect(remember)
end)
pcall(function()
	conns[#conns + 1] = game:GetService("ScriptContext").Error:Connect(function(message, stack)
		if alive and (locate(message) or locate(stack)) then capture("engine", "error", "uncaught", message, stack) end
	end)
end)
pcall(function()
	conns[#conns + 1] = game:GetService("LogService").MessageOut:Connect(function(message, kind)
		if alive and kind == Enum.MessageType.MessageError and locate(message) then
			capture("console", "error", "uncaught", message)
		end
	end)
end)
pcall(function() -- why the game threw them out, in the game's own words
	local gui = game:GetService("GuiService")
	conns[#conns + 1] = gui.ErrorMessageChanged:Connect(function()
		local ok, text = pcall(function() return gui:GetErrorMessage() end)
		local named, code = pcall(function() return gui:GetErrorCode().Name end)
		if ok and type(text) == "string" and text ~= "" then
			E.notice("kicked or disconnected" .. (named and " (" .. tostring(code) .. ")" or "") .. ": " .. text)
			task.spawn(function() sendLog(); E.flush() end) -- the game may be closed any second
		end
	end)
end)
-- How the game runs. A window in the background is slow on purpose, so only a focused one counts.
local frames, worst, frozen, slowMinutes, focused, healthAt, healthCount = 0, 0, 0, 0, true, os.clock(), 0
pcall(function()
	local input = game:GetService("UserInputService")
	conns[#conns + 1] = input.WindowFocused:Connect(function() focused = true; frames, healthAt = 0, os.clock() end)
	conns[#conns + 1] = input.WindowFocusReleased:Connect(function() focused = false end)
end)
pcall(function()
	conns[#conns + 1] = game:GetService("RunService").RenderStepped:Connect(function(took)
		frames += 1
		if focused and took > worst then worst = took end
		if focused and took >= 5 then frozen = took end
	end)
end)
function E.health()
	if frozen > 0 then E.notice(("game froze for %d s"):format(frozen)); frozen = 0 end
	local now = os.clock()
	if now - healthAt < 60 then return end
	local fps = frames / (now - healthAt)
	local memory, ping = 0, 0
	pcall(function() memory = game:GetService("Stats"):GetTotalMemoryUsageMb() end)
	pcall(function() ping = Players.LocalPlayer:GetNetworkPing() * 1000 end)
	healthCount += 1
	slowMinutes = focused and frames > 0 and fps < 15 and slowMinutes + 1 or 0
	if healthCount % 3 == 1 or slowMinutes > 0 then
		E.log("health", "INFO", ("fps=%d slowest=%dms memory=%dMB ping=%dms%s"):format(fps, worst * 1000, memory, ping,
			focused and "" or " in background"))
	end
	if slowMinutes == 2 then E.notice(("game ran under 15 fps for 2 minutes (fps=%d)"):format(fps)) end
	frames, worst, healthAt = 0, 0, now
end
G[KEY] = E
task.spawn(function()
	while alive do
		task.wait(TICK)
		if not alive then break end
		if dirty then persist(true) end
		pcall(E.health)
		if os.clock() - lastRepeat >= REPEAT_EVERY then collectRepeats() end
		if os.clock() >= nextSend then E.flush() end
		if alive and os.clock() >= nextLog then sendLog() end
	end
end)
return E
