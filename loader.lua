-- R3ST Hub remote loader v2027-01-01.2
-- 2027-01-01.2: always starts the newest release, also in the minutes after it came out.
-- 2027-01-01.1: also downloads the data files a game module needs.
-- 2026-12-29.1: also downloads the Shaders page.
-- 2026-12-24.3: a failure that was already sent says so instead of asking the person to pass it on.
-- 2026-12-24.2: startup steps and failures reach the developer (asks once); a failed start retries when a fix is out.
-- 2026-12-24.1: a Hub that does not start says so on screen; a stuck download ends and never blocks the next run.
-- 2026-12-23.1: start the error reporter before the Hub; loader failures reach the same log.
-- Public bootstrap: immutable release fetch, SHA-256 verification, verified cache fallback.
-- 2026-12-23.2: downloads only changed files, all at once; shows progress and failures; announces new releases.
-- Rung 2: distribution/bootstrap only; no game state or Roblox remotes touched.

local LOADER_VERSION = 13
local OWNER, REPO, CHANNEL = "xReset", "resthub", "main"
local RAW_ROOT = ("https://raw.githubusercontent.com/%s/%s/"):format(OWNER, REPO)
local MANIFEST_URL = RAW_ROOT .. CHANNEL .. "/manifest.json"
local REFS_URL = ("https://github.com/%s/%s/info/refs?service=git-upload-pack"):format(OWNER, REPO)
local LOG_FILE = "logs/resthub_loader.log"
local LOCK_KEY = "__RESTHUB_LOADER"
local MAX_MANIFEST_BYTES = 128 * 1024
local MAX_SOURCE_BYTES = 2 * 1024 * 1024
local DOWNLOAD_ATTEMPTS = 3
local STAGE_SECONDS = 60 -- all files together
local LOCK_SECONDS = 120 -- a start older than this is dead; running the script again must work
local HttpService = game:GetService("HttpService")
local G = getgenv()

local previous = G[LOCK_KEY]
if type(previous) == "table" and previous.running == true
    and os.time() - (tonumber(previous.started) or 0) < LOCK_SECONDS then
    return
end
local run = { running = true, version = LOADER_VERSION, started = os.time() }
G[LOCK_KEY] = run

local function ensureLogFolder()
    pcall(function()
        if type(makefolder) == "function" and type(isfolder) == "function" and not isfolder("logs") then
            makefolder("logs")
        end
    end)
end

local tell
local function log(level, message)
    if level ~= "ERROR" then tell(level, message) end -- a failure is told by fail()
    ensureLogFolder()
    local clean = tostring(message):gsub("[\r\n]+", " | ")
    local line = ("[%s] [%s] loader=%d %s\n"):format(os.date("%Y-%m-%d %H:%M:%S"), level, LOADER_VERSION, clean)
    pcall(function()
        if type(isfile) == "function" and isfile(LOG_FILE) and type(appendfile) == "function" then
            appendfile(LOG_FILE, line)
        elseif type(writefile) == "function" then
            writefile(LOG_FILE, line)
        end
    end)
end

-- Startup steps join the Hub's activity log as soon as the reporter runs. It enforces the person's choice.
local steps = {}
function tell(level, message)
    local reporter = G.__R3ST_ERRORS
    if type(reporter) ~= "table" then
        if #steps < 40 then steps[#steps + 1] = { level, message } end
        return
    end
    pcall(function()
        for _, step in ipairs(steps) do reporter.log("loader", step[1], step[2]) end
        table.clear(steps)
        if message then reporter.log("loader", level, message) end
    end)
end

-- Small progress card. Purely cosmetic: every call is protected and nothing waits on it.
local card = {}
function card.close()
    if card.gui then pcall(function() card.gui:Destroy() end) end
    card.gui = nil
end
function card.open()
    pcall(function()
        local parent = game:GetService("CoreGui")
        if type(cloneref) == "function" then parent = cloneref(parent) end
        local function make(class, props, owner)
            local object = Instance.new(class)
            for key, value in pairs(props) do object[key] = value end
            if owner then object.Parent = owner end
            return object
        end
        local gui = make("ScreenGui", { Name = "R3ST_Loader", ResetOnSpawn = false, IgnoreGuiInset = true,
            DisplayOrder = 2147483647 })
        -- Some executors keep scripts out of CoreGui; the card must show there too.
        if not pcall(function() gui.Parent = parent end) then
            if not (type(gethui) == "function" and pcall(function() gui.Parent = gethui() end)) then
                gui.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui", 5)
            end
        end
        card.gui = gui
        local box = make("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -32),
            Size = UDim2.fromOffset(360, 78), BackgroundColor3 = Color3.fromRGB(17, 17, 23), BorderSizePixel = 0 }, gui)
        make("UICorner", { CornerRadius = UDim.new(0, 12) }, box)
        make("UIStroke", { Color = Color3.fromRGB(50, 50, 66) }, box)
        make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(16, 12), Size = UDim2.new(1, -32, 0, 20),
            Text = "R3ST Hub", TextColor3 = Color3.fromRGB(240, 240, 245), Font = Enum.Font.GothamBold, TextSize = 15,
            TextXAlignment = Enum.TextXAlignment.Left }, box)
        card.text = make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(16, 33),
            Size = UDim2.new(1, -32, 1, -52), Text = "Checking for updates...", TextColor3 = Color3.fromRGB(160, 160, 174),
            Font = Enum.Font.GothamMedium, TextSize = 13, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
            TextXAlignment = Enum.TextXAlignment.Left }, box)
        card.track = make("Frame", { Position = UDim2.new(0, 16, 1, -14), Size = UDim2.new(1, -32, 0, 4),
            BackgroundColor3 = Color3.fromRGB(37, 37, 49), BorderSizePixel = 0 }, box)
        make("UICorner", { CornerRadius = UDim.new(1, 0) }, card.track)
        card.fill = make("Frame", { Size = UDim2.fromScale(0.05, 1), BackgroundColor3 = Color3.fromRGB(102, 84, 218),
            BorderSizePixel = 0 }, card.track)
        make("UICorner", { CornerRadius = UDim.new(1, 0) }, card.fill)
        card.box = box
    end)
end
function card.show(text, part)
    pcall(function()
        if not card.gui then return end
        card.text.Text = text
        if part then card.fill.Size = UDim2.fromScale(math.clamp(part, 0.05, 1), 1) end
    end)
end
function card.failed(message, ask, told)
    pcall(function()
        local plain = "Send this to the developer: " .. tostring(message):gsub("%s+", " "):sub(1, 180)
        local text = string.lower(tostring(message))
        if text:find("download failed", 1, true) or text:find("http", 1, true) or text:find("no supported", 1, true) then
            plain = "Could not reach GitHub. Check your connection, then run the script again."
        elseif text:find("hub did not start", 1, true) or text:find("hub runtime error", 1, true) then
            plain = "The Hub could not start. Send this to the developer: " .. tostring(message):gsub("%s+", " "):sub(1, 180)
        elseif text:find("crypt.hash", 1, true) then
            plain = "Your executor cannot run the Hub. It needs Potassium. " .. tostring(message):sub(1, 90)
        elseif text:find("sha%-256 mismatch") then
            plain = "A new version is still being published. Wait a minute, then run the script again."
        end
        if told and plain:find("Send this to the developer", 1, true) then
            plain = "The Hub could not start. The developer has been told, so you need to do nothing. "
                .. "It starts by itself when a fix is out: stay in the game, or run the script again later."
        end
        if not card.gui then
            game:GetService("StarterGui"):SetCore("SendNotification", { Title = "R3ST Hub", Text = plain, Duration = 30 })
            return
        end
        card.box.Size = UDim2.fromOffset(420, ask and 200 or 128)
        card.track.Visible = false
        card.text.TextColor3 = Color3.fromRGB(255, 120, 120)
        card.text.Text = plain .. " (Details: " .. LOG_FILE .. ")"
        local gui = card.gui
        if ask then
            card.text.Size = UDim2.new(1, -32, 0, 128)
            card.text.Text = plain .. "\n\nSend this and later Hub logs to the developer, so it gets fixed? Names, IDs and folders are removed."
            for index, answer in ipairs({ { "Allow", true }, { "No thanks", false } }) do
                local press = Instance.new("TextButton")
                press.Size, press.Position = UDim2.fromOffset(110, 28), UDim2.new(1, -126 - (index - 1) * 118, 1, -38)
                press.BackgroundColor3 = answer[2] and Color3.fromRGB(102, 84, 218) or Color3.fromRGB(37, 37, 49)
                press.BorderSizePixel, press.Font, press.TextSize = 0, Enum.Font.GothamMedium, 13
                press.Text, press.TextColor3, press.Parent = answer[1], Color3.fromRGB(240, 240, 245), card.box
                Instance.new("UICorner", press).CornerRadius = UDim.new(0, 8)
                press.Activated:Connect(function() ask(answer[2]); pcall(function() gui:Destroy() end) end)
            end
        end
        task.delay(ask and 180 or 30, function() pcall(function() gui:Destroy() end) end)
    end)
end

local fetch, fetchManifest, decodeJson
-- The reporter may not have been staged yet: use the copy of an earlier start, else the newest one.
local function startReporter()
    if type(G.__R3ST_ERRORS) == "table" then return true end
    local readable, body = pcall(readfile, "r3st_errors.lua")
    if not readable or type(body) ~= "string" or #body < 100 then body = fetch(RAW_ROOT .. CHANNEL .. "/r3st_errors.lua", MAX_SOURCE_BYTES) end
    local chunk = type(body) == "string" and loadstring(body, "=resthub/r3st_errors.lua")
    return chunk and pcall(chunk) and type(G.__R3ST_ERRORS) == "table"
end
-- After a failed start: run the newest loader by itself once a different release is out (or the network is back).
local function retryLater()
    task.spawn(function()
        for _ = 1, 30 do
            task.wait(120)
            if G[LOCK_KEY] ~= run then return end
            local raw = fetchManifest()
            local latest = raw and decodeJson(raw, "manifest")
            if latest and type(latest.release) == "string" and latest.release ~= run.release then
                local body = fetch(RAW_ROOT .. CHANNEL .. "/loader.lua", MAX_SOURCE_BYTES)
                local chunk = body and loadstring(body, "=resthub")
                if chunk and G[LOCK_KEY] == run then card.close(); pcall(chunk); return end
            end
        end
    end)
end
local function fail(message)
    run.running = false
    run.error = tostring(message)
    log("ERROR", message)
    local reporting, started = pcall(startReporter)
    tell("ERR", message)
    local reporter = reporting and started and G.__R3ST_ERRORS or nil
    local ask = reporter and type(reporter.asked) == "function" and not reporter.asked() and reporter.setShare or nil
    -- Allowed before: the log carries this failure, so nobody has to copy an error text.
    local told = reporter and not ask and type(reporter.shared) == "function" and reporter.shared() == true
    card.failed(message, ask, told)
    retryLater()
    error("resthub: " .. tostring(message), 0)
end

local function isInteger(value)
    return type(value) == "number" and value == math.floor(value)
end

local function fetchOnce(url)
    local lastStatus
    if type(request) == "function" then
        local ok, response = pcall(request, {
            Url = url,
            Method = "GET",
            Headers = { ["Cache-Control"] = "no-cache", ["User-Agent"] = "resthub-loader/" .. LOADER_VERSION },
        })
        if ok and type(response) == "table" then
            local status = tonumber(response.StatusCode)
            local body = response.Body
            if response.Success == true and status and status >= 200 and status < 300 and type(body) == "string" then
                return body
            end
            lastStatus = "HTTP " .. tostring(status or response.StatusMessage or "request failed")
        end
    end
    if type(httpget) == "function" then
        local ok, body = pcall(httpget, url)
        if ok and type(body) == "string" then return body end
        return nil, lastStatus or tostring(body)
    end
    return nil, lastStatus or "no supported HTTP function"
end

function fetch(url, maxBytes)
    local lastError = "unknown download failure"
    for attempt = 1, DOWNLOAD_ATTEMPTS do
        local body, err = fetchOnce(url)
        if type(body) == "string" then
            if #body == 0 then
                lastError = "empty response"
            elseif #body > maxBytes then
                return nil, ("response exceeds %d bytes"):format(maxBytes)
            else
                return body
            end
        else
            lastError = tostring(err)
        end
        if attempt < DOWNLOAD_ATTEMPTS then task.wait(0.35 * attempt) end
    end
    return nil, lastError
end

-- raw.githubusercontent serves a branch up to 5 minutes late: a reload right after a release brought the old Hub back
-- (2027-01-01). What git itself asks for the newest commit is never cached, and a commit's own files are always right.
function fetchManifest()
    local refs = fetchOnce(REFS_URL)
    local head = type(refs) == "string" and refs:match("(%x+) HEAD")
    if head and #head >= 40 then
        local raw = fetchOnce(RAW_ROOT .. head:sub(-40) .. "/manifest.json")
        if type(raw) == "string" and #raw > 0 and #raw <= MAX_MANIFEST_BYTES and decodeJson(raw, "manifest") then return raw end
    end
    return fetch(MANIFEST_URL, MAX_MANIFEST_BYTES)
end

function decodeJson(raw, label)
    local ok, value = pcall(HttpService.JSONDecode, HttpService, raw)
    if not ok or type(value) ~= "table" then return nil, label .. " is not valid JSON object" end
    return value
end

local function sha256(body)
    if type(crypt) ~= "table" or type(crypt.hash) ~= "function" then
        return nil, "Potassium crypt.hash is unavailable"
    end
    local ok, digest = pcall(crypt.hash, body, "sha256")
    if not ok or type(digest) ~= "string" or #digest ~= 64 then
        return nil, "crypt.hash returned an invalid SHA-256 digest"
    end
    return string.lower(digest)
end

local function verify(body, expected)
    local actual, err = sha256(body)
    if not actual then return false, err end
    if actual ~= string.lower(expected) then
        return false, ("SHA-256 mismatch expected=%s actual=%s"):format(expected, actual)
    end
    return true, actual
end

card.open()
do -- What this executor lacks explains most failed starts. Names of functions only.
    local missing = {}
    for _, name in ipairs({ "request", "httpget", "crypt", "readfile", "writefile", "appendfile", "isfile", "makefolder", "loadfile",
        "getcustomasset", "gethui", "cloneref", "getconnections", "queueonteleport" }) do
        local found, value = pcall(function() return getfenv()[name] end)
        if not found or value == nil then missing[#missing + 1] = name end
    end
    log("INFO", ("start gameId=%s placeId=%s missing functions: %s"):format(tostring(game.GameId), tostring(game.PlaceId),
        #missing > 0 and table.concat(missing, " ") or "none"))
end
local manifestRaw, manifestFetchError = fetchManifest()
if not manifestRaw then fail("manifest download failed: " .. tostring(manifestFetchError)) end
local manifest, manifestDecodeError = decodeJson(manifestRaw, "manifest")
if not manifest then fail(manifestDecodeError) end

if manifest.schema ~= 1 then fail("unsupported manifest schema " .. tostring(manifest.schema)) end
if not isInteger(manifest.minLoader) or manifest.minLoader > LOADER_VERSION then
    fail(("release requires loader %s; this loader is %d"):format(tostring(manifest.minLoader), LOADER_VERSION))
end
if type(manifest.release) ~= "string" or #manifest.release < 1 or #manifest.release > 80 then fail("invalid release name") end
if type(manifest.revision) ~= "string" or not manifest.revision:match("^[0-9a-fA-F]+$") or #manifest.revision ~= 40 then
    fail("manifest revision must be a full 40-character git commit SHA")
end
run.release = manifest.release
if type(manifest.files) ~= "table" or type(manifest.modules) ~= "table" then fail("manifest files/modules missing") end

local selected
for _, module in ipairs(manifest.modules) do
    if type(module) ~= "table" or type(module.id) ~= "string" or type(module.path) ~= "string" then
        fail("invalid module entry")
    end
    -- A matching place never overrides a declared foreign universe.
    local identityMatch
    if isInteger(module.gameId) then
        identityMatch = module.gameId == game.GameId
    else
        identityMatch = isInteger(module.placeId) and module.placeId == game.PlaceId
    end
    if identityMatch then
        if selected then fail("manifest has multiple modules matching this experience") end
        selected = module
    end
end

local required = { "hub.lua", "r3st_ui.lua", "anims.lua" }
-- Older releases predate the shared logger. New modules need it on fresh installs.
if manifest.files["log.lua"] then required[#required + 1] = "log.lua" end
-- Current Hub delegates lifecycle work to this module; stage it before startup.
if manifest.files["r3st_runtime.lua"] then required[#required + 1] = "r3st_runtime.lua" end
if selected then required[#required + 1] = selected.path end
local optional = { "telemetry.lua" }
if manifest.files["r3st_errors.lua"] then optional[#optional + 1] = "r3st_errors.lua" end
if manifest.files["r3st_art.lua"] then optional[#optional + 1] = "r3st_art.lua" end
if manifest.files["admin.lua"] then optional[#optional + 1] = "admin.lua" end
if manifest.files["shaders.lua"] then optional[#optional + 1] = "shaders.lua" end
-- Data a module reads at runtime: verified and cached like code, never compiled. Without it the module still starts.
local data = {}
if selected and type(selected.data) == "table" then
    for _, remotePath in ipairs(selected.data) do data[remotePath] = true; optional[#optional + 1] = remotePath end
end
local releaseRoot = RAW_ROOT .. manifest.revision .. "/"
local staged = {}
local specs = {}

local function validateSpec(remotePath)
    if type(remotePath) ~= "string" or remotePath:find("..", 1, true) or remotePath:sub(1, 1) == "/" then
        fail("unsafe manifest path " .. tostring(remotePath))
    end
    local spec = manifest.files[remotePath]
    if type(spec) ~= "table" then fail("missing file specification for " .. remotePath) end
    if type(spec.sha256) ~= "string" or not spec.sha256:match("^[0-9a-fA-F]+$") or #spec.sha256 ~= 64 then
        fail("invalid SHA-256 for " .. remotePath)
    end
    if type(spec.localName) ~= "string" or spec.localName:find("..", 1, true)
        or spec.localName:find("[/\\]") or not spec.localName:match("^[%w%._%-]+$") then
        fail("unsafe cache filename for " .. remotePath)
    end
    if data[remotePath] and not spec.localName:match("%.json$") then fail("unsafe data file " .. remotePath) end
    specs[remotePath] = spec
    return spec
end

-- A cached file whose bytes already match this release needs no download.
-- Returns an error instead of failing: files are staged side by side, and only the
-- main thread may stop the boot.
local function stageFile(remotePath)
    local spec = specs[remotePath]
    local cacheOk, cached = pcall(readfile, spec.localName)
    if cacheOk and type(cached) == "string" and #cached <= MAX_SOURCE_BYTES and verify(cached, spec.sha256) then
        staged[remotePath] = { body = cached, source = "verified-cache" }
        return nil
    end
    local body, problem = fetch(releaseRoot .. remotePath, MAX_SOURCE_BYTES)
    if body then
        local valid, verifyError = verify(body, spec.sha256)
        if valid then
            staged[remotePath] = { body = body, source = "network" }
            return nil
        end
        problem = verifyError
    end
    return tostring(problem)
end

-- Validate and acquire every mandatory file before changing any cache file.
do
    local all, problems, done = {}, {}, 0
    for _, remotePath in ipairs(required) do validateSpec(remotePath); all[#all + 1] = remotePath end
    for _, remotePath in ipairs(optional) do validateSpec(remotePath); all[#all + 1] = remotePath end
    card.show("Getting the latest version...", 0.1)
    for _, remotePath in ipairs(all) do
        task.spawn(function()
            local ran, problem = pcall(stageFile, remotePath)
            problems[remotePath] = not ran and tostring(problem) or problem
            done = done + 1
            card.show(("Getting the latest version (%d of %d)"):format(done, #all), 0.1 + 0.8 * done / #all)
        end)
    end
    local started = os.clock()
    while done < #all and os.clock() - started < STAGE_SECONDS do task.wait() end
    for _, remotePath in ipairs(all) do
        if not staged[remotePath] and not problems[remotePath] then problems[remotePath] = "download failed: timed out" end
    end
    for _, remotePath in ipairs(required) do
        if problems[remotePath] then fail("unable to obtain verified " .. remotePath .. ": " .. problems[remotePath]) end
    end
    for _, remotePath in ipairs(optional) do
        if problems[remotePath] then log("WARN", "optional file unavailable " .. remotePath .. ": " .. problems[remotePath]) end
    end
    local fresh = 0
    for _, item in pairs(staged) do if item.source == "network" then fresh = fresh + 1 end end
    run.downloaded = fresh
end

-- Compile every executable before publishing the staged release to cache.
local compiled = {}
for remotePath, item in pairs(staged) do
    if data[remotePath] then continue end
    local chunk, compileError = loadstring(item.body, "=resthub/" .. remotePath)
    if not chunk then
        if not table.find(optional, remotePath) then fail("compile failed for " .. remotePath .. ": " .. tostring(compileError)) end
        log("WARN", "optional compile failed for " .. remotePath .. ": " .. tostring(compileError))
        staged[remotePath] = nil
    else
        compiled[remotePath] = chunk
    end
end

for remotePath, item in pairs(staged) do
    if item.source == "network" then
        local ok, writeError = pcall(writefile, specs[remotePath].localName, item.body)
        if not ok then fail("cache write failed for " .. remotePath .. ": " .. tostring(writeError)) end
    end
end

if type(compiled["r3st_errors.lua"]) == "function" then
    local okErrors, errorsError = pcall(compiled["r3st_errors.lua"])
    if not okErrors then log("WARN", "error reporter failed: " .. tostring(errorsError)) end
end
tell("INFO", ("files ready release=%s downloaded=%d"):format(manifest.release, run.downloaded or 0))

card.show("Starting...", 1)
local hubChunk = compiled["hub.lua"]
if type(hubChunk) ~= "function" then fail("verified hub chunk missing") end
local okHub, hubResult = xpcall(hubChunk, debug.traceback)
if not okHub then fail("hub runtime error: " .. tostring(hubResult)) end
-- The Hub reports a refused start by returning nothing; its reason is in its own log.
if type(hubResult) ~= "table" then
    local readable, reason = pcall(readfile, "logs/r3st_reload.log")
    reason = readable and type(reason) == "string" and reason:match("FAILED[^\r\n]*") or "no reason was logged"
    fail("hub did not start: " .. reason:sub(1, 300))
end

card.close()

-- Diagnostics never blocks Hub startup. It is itself inert without an explicit,
-- ignored local opt-in config and private HTTPS endpoint.
if type(compiled["telemetry.lua"]) == "function" then
    task.spawn(function()
        local ok, telemetryError = pcall(compiled["telemetry.lua"])
        if not ok then log("WARN", "telemetry client error: " .. tostring(telemetryError)) end
    end)
end

run.running = false
run.release = manifest.release
run.revision = manifest.revision
run.module = selected and selected.id or "none"
log("INFO", ("boot release=%s revision=%s gameId=%s placeId=%s module=%s downloaded=%d"):format(
    manifest.release, manifest.revision:sub(1, 12), tostring(game.GameId), tostring(game.PlaceId), run.module, run.downloaded))

-- While playing, look at the release pointer now and then and let the Hub offer an update.
-- Reads the same public manifest as a normal start and sends nothing.
local UPDATE_CHECK_SECONDS = 600
local hub = G.__R3ST_HUB
if type(hub) == "table" and type(hub.updateReady) == "function" then
    task.spawn(function()
        while true do
            task.wait(UPDATE_CHECK_SECONDS)
            if G[LOCK_KEY] ~= run or G.__R3ST_HUB ~= hub then return end
            local raw = fetchManifest()
            local latest = raw and decodeJson(raw, "manifest")
            if latest and type(latest.release) == "string" and #latest.release <= 80 and latest.release ~= run.release then
                pcall(hub.updateReady, latest.release)
            end
        end
    end)
end
