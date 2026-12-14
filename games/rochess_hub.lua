-- RoChess Hub v2026-11-30.2 (2026-11-30)
-- Rungs 1-2 (read session, Hub UI) and 6 (normal App.onBoardMove online).
-- Server sees normal move packets AND the game's existing integrity telemetry.
-- Proof: dump 2026-10-27T07-16-25Z, 0020.lua:1350-1460,1922-2032; 0040.lua:15-130.
-- Puzzles use native puzzleMove/rushMove validation + nextPuzzle, 0037.lua:360-479,1273-1320,1991-2282.
-- Puzzle and bot replay toggles boot OFF (native calls); no forged scores or modified results.
-- No hooks, telemetry edits, arrows or built-in Bot searches. No safety/undetectability promise.
-- Chess Toggle boots OFF on fresh injection. User-authorized teleport continuation may resume ON.
-- Teleport handoff is short-lived, single-use and universe-guarded; no telemetry bypass.
-- Re-inject safe: self-teardown on load; P = panic, K = unload (outside text fields).
-- Move Hints draw an own overlay over BoardView.frame (0023.lua:286-340 colRow/squareAt); never game arrows/tints.
-- Changelog: start Stockfish on Reconnect Bridge and stop it on unload.
-- 11-30.1 move local Stockfish bridge port from 8765 to 18765 to avoid port collision.
-- 11-23.4 separate opt-in Play Again after online wins.
-- 11-23.3 opt-in Play Again after bot wins.
-- 11-23.2 independent visibility toggles for hint ranks 2 and 3.
-- 11-23.1 compact hint badges show Stockfish evals instead of ! ratings.
-- 11-22.2 share searches, faster board/deadline scheduling and cached hint geometry; 11-22.1 hints share engine settings and use one analysis-board search; 11-16.7 scoped normal-identity native calls with restore on errors; 11-16.6 hint transparency slider; 11-16.5 retry alternatives when bridge busy; 11-16.4 hint #1 uses the exact Chess Toggle search, alternatives from MultiPV; 11-16.3 hint arrows, piece names, rank colours; 11-16.2 hint overlay inset fix + !!!/!!/! power scale; 11-16.1 Best Move Hints (MultiPV 3); .3 add Auto Puzzle and Auto Puzzle Sprint; .2 teleport resume; .1 Stockfish.
local BUILD_VERSION = "2026-11-30.2"
local GKEY = "__ROCHESS_HUB"
-- Second RoChess! universe 10773907070 / place 130878180532794: same App/Session/Engine/Puzzle
-- seams, dump 2026-11-09T23-07-39Z (App 0022.lua:1412-1440, Puzzle 0040.lua:360,2397-2422).
local SUPPORTED_GAMES = { [10768845402] = true, [10773907070] = true }
local SUPPORTED_PLACES = { [139717576471404] = true, [130878180532794] = true }
if not SUPPORTED_GAMES[game.GameId] and not SUPPORTED_PLACES[game.PlaceId] then return end
local G = getgenv()
local HOST = G.__R3ST_HOST
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local CONFIG_FILE = "rochess_hub_config.json"
local BRIDGE_LEASE = "rochess_bridge_lease.txt"
local Log = { info = function() end, err = function() end }
pcall(function() Log = loadfile("log.lua")()("rochess_hub") end)
if not (HOST and HOST.ui) then Log.err("Hub host required"); return end
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
local Kit = HOST.ui
assert(Kit.SHELL_CONTRACT == "1", "R3ST shell contract mismatch")
-- Native closures can lazily require game modules while rendering a move.
-- Use normal game identity (not elevated RobloxScript identity), then restore
-- the caller even if a native require throws. Never change the game closures.
local function callGame(fn, ...)
    local previous = getthreadidentity()
    local result = table.pack(xpcall(function(...)
        setthreadidentity(2)
        return fn(...)
    end, debug.traceback, ...))
    local restored, why = pcall(setthreadidentity, previous)
    if not restored then error("Failed to restore thread identity: " .. tostring(why), 0) end
    if not result[1] then error(result[2], 0) end
    return table.unpack(result, 2, result.n)
end
local App = callGame(require, game:GetService("ReplicatedStorage").ChessClient.App)
local Engine = callGame(require, game:GetService("ReplicatedStorage").Chess.Engine)
local cfg = { hints = false, hint2 = true, hint3 = true, hintFade = 0, enabled = false, autoReplayBot = false, autoReplayOnline = false, autoPuzzle = false, autoSprint = false, resumeOnTeleport = true, analysisOnly = false, fullStrength = true, elo = 2000,
    thinkMs = 1000, delayMs = 500, jitterMs = 250 }
local bounds = { hintFade = {0,90}, elo = {1320,3190}, thinkMs = {50,10000}, delayMs = {0,10000}, jitterMs = {0,5000} }
do
    local ok, raw = pcall(readfile, CONFIG_FILE)
    if ok then
        local decoded, saved = pcall(HttpService.JSONDecode, HttpService, raw)
        if decoded and type(saved) == "table" then
            for key, value in next, cfg do
                if key ~= "enabled" and key ~= "autoReplayBot" and key ~= "autoReplayOnline"
                    and key ~= "autoPuzzle" and key ~= "autoSprint"
                    and type(saved[key]) == type(value) then
                    if type(value) == "number" then
                        local v = saved[key]
                        if v == v and math.abs(v) < math.huge then cfg[key] = math.clamp(math.floor(v), bounds[key][1], bounds[key][2]) end
                    else cfg[key] = saved[key] end
                end
            end
        end
    end
end
cfg.enabled = false
local continued = false
if G.__ROCHESS_TELEPORT_RESUME then
    G.__ROCHESS_TELEPORT_RESUME = nil
    local ok, raw = pcall(readfile, "rochess_teleport_resume.json")
    if ok then
        local decoded, marker = pcall(HttpService.JSONDecode, HttpService, raw)
        if decoded and type(marker) == "table" and type(marker.expires) == "number"
            and marker.expires >= os.time() and marker.expires <= os.time()+300
            and marker.sourceJob ~= game.JobId and cfg.resumeOnTeleport then
            cfg.enabled = marker.enabled == true
            continued = true
        end
    end
    pcall(writefile, "rochess_teleport_resume.json", "{}")
end
local state = { alive = true, busy = false, generation = 0, conns = {}, live = {},
    bridge = "Connecting", engine = "Stockfish", message = cfg.enabled and "Resuming chess after teleport" or "OFF - turn on when ready", best = "-",
    teleport = "Not queued", teleporting = false,
    detail = "No analysis yet", fen = "-", ply = 0, kind = "idle", turn = "-", moves = 0,
    health = false, nextHealth = 0, retryAt = 0, analyzedKey = nil, attemptedKey = nil,
    pending = nil, requestCount = 0, staleCount = 0, nextPuzzle = nil, advancedSession = nil, lastPuzzleAttempt = nil }
local hintTick, runTick
local hint = { busy = false, key = nil, shownKey = nil, lines = {}, retryAt = 0, settingsRevision = 0, status = "OFF", gui = nil, boxes = {} }
local function showHintRank(rank)
    return rank == 1 or (rank == 2 and cfg.hint2) or (rank == 3 and cfg.hint3)
end
local function updateHintResultStatus()
    local parts = {}
    for i, line in ipairs(hint.lines) do
        if showHintRank(i) then parts[#parts+1] = line.summary end
    end
    hint.status = #parts > 0 and table.concat(parts, "  |  ") or "No legal moves"
end
local function puzzleKind(kind) return kind == "puzzle" or kind == "rush" end
local function active(kind)
    if kind == "puzzle" then return cfg.autoPuzzle end
    if kind == "rush" then return cfg.autoSprint end
    return cfg.enabled
end
local Shell, handle
local function saveConfig()
    local ok, raw = pcall(HttpService.JSONEncode, HttpService, cfg)
    if ok then pcall(writefile, CONFIG_FILE, raw) end
end
local function invalidate()
    state.generation += 1
    state.pending = nil
    state.nextPuzzle = nil
    state.analyzedKey = nil
    state.retryAt = 0
end
local function setEnabled(value)
    if not state.alive then return false end
    cfg.enabled = value == true
    if cfg.enabled then state.attemptedKey = nil end
    invalidate()
    state.message = cfg.enabled and "Reading current game" or "OFF - no moves will be made"
    Log.info("Chess Toggle=" .. tostring(cfg.enabled) .. " analysisOnly=" .. tostring(cfg.analysisOnly))
    return true
end
local function setSetting(key, value)
    if key == "enabled" then return setEnabled(value) end
    if cfg[key] == nil or type(value) ~= type(cfg[key]) then return false end
    if key == "autoReplayBot" or key == "autoReplayOnline" then
        cfg[key] = value
        Log.info(key .. "=" .. tostring(value))
        return true
    end
    if key == "hint2" or key == "hint3" then
        cfg[key] = value
        hint.layout = nil
        if hint.shownKey then updateHintResultStatus() end
        return true
    end
    if key == "autoPuzzle" or key == "autoSprint" then
        cfg[key] = value
        if value then
            cfg[key == "autoPuzzle" and "autoSprint" or "autoPuzzle"] = false
            state.attemptedKey = nil
            state.advancedSession = nil
            state.lastPuzzleAttempt = nil
        end
        invalidate()
        state.message = value and "Puzzle automation armed - open the mode in game" or "Puzzle automation OFF"
        Log.info(key .. "=" .. tostring(value))
        return true
    end
    if bounds[key] then
        if value ~= value or math.abs(value) == math.huge then return false end
        value = math.clamp(math.floor(value), bounds[key][1], bounds[key][2])
    end
    if key == "hints" or key == "thinkMs" or key == "elo" or key == "fullStrength" then
        hint.settingsRevision += 1
        hint.key, hint.shownKey, hint.retryAt, hint.alt = nil, nil, 0, nil
        if key == "hints" then hint.status = value and "Waiting for your turn" or "OFF" end
    end
    cfg[key] = value
    if key ~= "hintFade" and key ~= "hints" then invalidate() end
    return true
end
local function destroy()
    if not state.alive then return end
    saveConfig() -- flush choices before clearing runtime; enabled never resumes
    state.alive = false
    invalidate()
    for _, conn in ipairs(state.conns) do pcall(function() conn:Disconnect() end) end
    if hint.gui then pcall(function() hint.gui:Destroy() end); hint.gui = nil end
    if state.bridgeLease then pcall(writefile, BRIDGE_LEASE, "0") end
    if Shell then Shell.destroy() end
    if G[GKEY] == handle then G[GKEY] = nil end
    Log.info("unloaded; pending moves cancelled")
end
local http = request or (syn and syn.request) or http_request
local function fetch(path, payload)
    if type(http) ~= "function" then error("Executor HTTP request unavailable") end
    local headers = { ["Content-Type"] = "application/json" }
    local options = { Url = "http://127.0.0.1:18765" .. path, Method = payload and "POST" or "GET", Headers = headers, Timeout = 16 }
    if payload then
        local ok, token = pcall(readfile, "rochess_bridge_token.txt")
        if not ok then error("Start tools/start_rochess_bridge.ps1 on this PC first") end
        headers["X-R3ST-Token"] = string.gsub(token, "%s", "")
        options.Body = HttpService:JSONEncode(payload)
    end
    local result = http(options)
    if type(result) ~= "table" then error("Local bridge did not reply") end
    local ok, data = pcall(HttpService.JSONDecode, HttpService, result.Body or "")
    if not ok or type(data) ~= "table" then error("Invalid local bridge reply") end
    if result.StatusCode ~= 200 or data.ok ~= true then error(tostring(data.error or ("HTTP " .. tostring(result.StatusCode)))) end
    return data
end
local function snapshot()
    local s = App.session
    if not s or not s.engine or type(s.ucis) ~= "table" then return nil end
    local fen = s.engine:getFen()
    local pz = puzzleKind(s.kind) and s.pz or nil
    local positionKey = tostring(s) .. ":" .. tostring(s.id) .. ":" .. #s.ucis .. ":" .. fen
        .. (pz and (":" .. tostring(pz.step)) or "")
    return { session = s, fen = fen, ply = #s.ucis, id = s.id, kind = s.kind, pz = pz,
        step = pz and pz.step, token = pz and pz.token, run = pz and pz.run,
        generation = state.generation, attemptKey = positionKey, key = positionKey .. (pz and (":" .. tostring(pz.token)) or ""),
        startFen = s.startFen or Engine.START_FEN }
end
local function current(snap)
    if not state.alive or not active(snap.kind) or state.teleporting or state.generation ~= snap.generation then return false end
    local s = App.session
    if s ~= snap.session or s.id ~= snap.id or s.kind ~= snap.kind or #s.ucis ~= snap.ply
        or s.engine:getFen() ~= snap.fen or s.over or s.viewPly ~= #s.ucis then return false end
    if snap.pz then
        local pz = s.pz
        return pz == snap.pz and pz.step == snap.step and pz.token == snap.token and pz.run == snap.run
            and not (pz.busy or pz.done or pz.wrong or pz.revealing)
            and App.pages.current == (snap.kind == "puzzle" and "puzzles" or "rush")
            and (not pz.run or not pz.run.deadline or pz.run.deadline > os.clock())
    end
    return true
end
local function eligible(snap)
    local s = snap.session
    if s.over then return false, "Game over - waiting for next game" end
    if puzzleKind(snap.kind) then
        local pz = s.pz
        if not pz then return false, "Waiting for puzzle state" end
        if App.pages.current ~= (snap.kind == "puzzle" and "puzzles" or "rush") then return false, "Puzzle page closed - paused" end
        if pz.done then return false, "Puzzle complete - waiting for next" end
        if pz.busy or pz.revealing then return false, "Waiting for puzzle animation / server reply" end
        if pz.wrong then return false, "Waiting for wrong-move recovery" end
        if pz.run and pz.run.deadline and pz.run.deadline <= os.clock() then return false, "Sprint time is up" end
        if not s:isMyTurn() then return false, "Waiting for puzzle opponent's move" end
    elseif snap.kind ~= "online" and snap.kind ~= "bot" and snap.kind ~= "analysis" then
        return false, "Waiting for a game (midgame is supported)"
    end
    if s.viewPly ~= #s.ucis then return false, "Viewing history - return to latest move" end
    if not cfg.analysisOnly then
        if snap.kind == "analysis" then return false, "Enable Analysis only for the analysis board" end
        if not s:isMyTurn() then return false, "Opponent's turn - watching moves" end
    end
    return true
end
local function timeBudget(s)
    if s.kind == "rush" and s.pz and s.pz.run and s.pz.run.deadline then
        local remaining = math.max(0, (s.pz.run.deadline - os.clock()) * 1000)
        return math.max(10, math.min(cfg.thinkMs, math.floor(remaining * 0.25))), remaining
    end
    if not s.clocks or #s.ucis < 2 then return cfg.thinkMs, math.huge end
    local color = s.myColor or s.engine.side
    local remain = s:clockFor(color, workspace:GetServerTimeNow())
    return math.max(10, math.min(cfg.thinkMs, math.floor(math.max(10, remain - 600) * 0.25))), remain
end
local function searchElo(kind)
    if not cfg.fullStrength and not puzzleKind(kind) then return cfg.elo end
    return nil
end
local function budgetFor(snap)
    if not snap.budget then snap.budget, snap.remaining = timeBudget(snap.session) end
    return snap.budget, snap.remaining
end
local function primaryPV(snap)
    return snap.kind == "analysis" and cfg.hints and 3 or 1
end
local flight, cached = nil, {}
local function protected(fn, ...)
    local ok, err = xpcall(fn, debug.traceback, ...)
    if not ok and state.alive then
        handle.panic()
        state.message = "Paused after error - " .. tostring(err)
        Log.err(err)
    end
end
local function searchFor(snap, budget, multipv, done)
    local moves = snap.session.ucis
    local elo = searchElo(snap.kind)
    local key = table.concat({snap.key, snap.startFen, table.concat(moves, " "), budget, elo or "full", multipv}, "|")
    local result = cached[multipv]
    if result and result.key == key then
        task.defer(function() protected(done, true, result.reply) end)
        return true
    end
    if flight then
        if flight.key ~= key then return false end -- defer incompatible work, without a competing POST
        table.insert(flight.waiters, done)
        return true
    end
    state.requestCount += 1
    local requestId = tostring(state.requestCount) .. ":" .. snap.ply .. ":" .. snap.generation
    local payload = { start_fen = snap.startFen, moves = table.clone(moves), movetime_ms = budget,
        request_id = requestId, elo = elo, multipv = multipv }
    local job = { key = key, waiters = {done} }
    flight = job
    task.defer(function()
        local ok, reply = xpcall(function() return fetch("/analyse", payload) end, tostring)
        if ok and reply.request_id ~= requestId then ok, reply = false, "Mismatched engine reply" end
        if ok then cached[multipv] = { key = key, reply = reply } end
        flight = nil
        for _, waiter in ipairs(job.waiters) do protected(waiter, ok, reply) end
    end)
    return true
end
local function analyse(snap)
    local budget = budgetFor(snap)
    state.busy = true
    local accepted = searchFor(snap, budget, primaryPV(snap), function(ok, result)
        state.busy = false
        if not state.alive then return end
        if not current(snap) then state.staleCount += 1; return end
        if not ok then
            state.message = "Engine error - " .. tostring(result)
            state.retryAt = os.clock() + 4
            Log.err(state.message)
            return
        end
        state.analyzedKey = snap.key
        if type(result.bestmove) ~= "string" then state.message = "No legal move / terminal position"; return end
        local move = snap.session.engine:moveFromUci(result.bestmove)
        if not move then state.message = "Discarded illegal engine move"; return end
        local chosen = result.bestmove
        local expected = snap.pz and type(snap.pz.sol) == "table" and snap.pz.sol[snap.step]
        -- A puzzle may accept one exact line even when Stockfish finds an equally good alternative.
        -- Only use an already-provided legal move; never reveal answers or alter native judging.
        if type(expected) == "string" and snap.session.engine:moveFromUci(expected) then chosen = expected end
        state.best = chosen
        state.detail = "Depth " .. tostring(result.depth or "-") .. " | " .. (result.mate and ("Mate " .. result.mate) or ("Score " .. tostring(result.score_cp or "-") .. " cp")) .. " (side to move)"
            .. (chosen ~= result.bestmove and " | Native puzzle line" or "")
        if cfg.analysisOnly then state.message = "Analysis ready - no moves sent"; return end
        local _, remaining = timeBudget(snap.session)
        local delay = math.max(0, cfg.delayMs + (math.random() * 2 - 1) * cfg.jitterMs)
        delay = math.min(delay, math.max(0, remaining - 500))
        local pending = { snap = snap, uci = chosen, due = os.clock() + delay / 1000 }
        state.pending = pending
        state.message = "Move ready - waiting " .. string.format("%.2f", delay / 1000) .. " s"
        task.delay(delay / 1000, function()
            if state.pending == pending then runTick() end
        end)
    end)
    if accepted then state.message = "Thinking (" .. budget .. " ms)"
    else state.busy = false end
end
local function moveTick(snap)
    if not (cfg.enabled or cfg.autoPuzzle or cfg.autoSprint) then return end
    if state.teleporting then state.message = "Teleporting - moves paused"; return end
    if not snap then state.message = "Waiting for board state"; return end
    if not active(snap.kind) then state.pending = nil; state.message = "Waiting for enabled mode - start it in game"; return end
    if snap.pz and snap.pz.wrong and state.lastPuzzleAttempt == snap.session then
        setSetting(snap.kind == "puzzle" and "autoPuzzle" or "autoSprint", false)
        state.message = "Puzzle answer rejected - automation stopped; review the move"
        saveConfig()
        return
    end
    -- Only request the next regular puzzle after native judging confirms solved.
    -- Sprint owns its own 0.35 s transition; never advance its run or change its score here.
    if snap.kind == "puzzle" and snap.pz and snap.pz.done and snap.pz.outcome == "solved" and not cfg.analysisOnly then
        state.pending = nil
        if App.pages.current ~= "puzzles" then state.nextPuzzle = nil; return end
        if state.advancedSession == snap.session then state.message = "Loading next puzzle - use native Next if loading fails"; return end
        if not state.nextPuzzle or state.nextPuzzle.session ~= snap.session then
            state.nextPuzzle = {session = snap.session, due = os.clock()+0.8, generation = state.generation}
        end
        local nextPuzzle = state.nextPuzzle
        if os.clock() >= nextPuzzle.due and nextPuzzle.generation == state.generation then
            state.advancedSession = snap.session
            state.nextPuzzle = nil
            -- Public Puzzle dispatcher returns before the unrelated base App.debug handler.
            callGame(App.debug, {type = "nextPuzzle"})
            state.message = "Loading next puzzle"
        end
        return
    end
    state.nextPuzzle = nil
    local can, reason = eligible(snap)
    if not can then state.pending = nil; state.message = reason; return end
    if not state.health then state.message = "Bridge offline - click Reconnect bridge"; return end
    local pending = state.pending
    if pending then
        if not current(pending.snap) then state.pending = nil; state.staleCount += 1
        elseif os.clock() >= pending.due then
            state.pending = nil
            if state.attemptedKey == pending.snap.attemptKey then return end
            -- Normal game path, including its existing telemetry. Never use plain-UCI helper or spoof input.
            local s = App.session
            local legal = s.engine:moveFromUci(pending.uci)
            if not legal or not s:isMyTurn() or cfg.analysisOnly then return end
            state.attemptedKey = pending.snap.attemptKey -- no retry after native rollback/token changes
            if puzzleKind(s.kind) then state.lastPuzzleAttempt = s end
            local from, to = Engine.moveSquares64(legal)
            local accepted = callGame(App.onBoardMove, from, to, Engine.movePromo(legal), false)
            state.message = accepted and "Move applied locally - watching server state" or "Move rejected locally - toggle OFF/ON to retry"
            if accepted then state.moves += 1 end
            Log.info("move=" .. pending.uci .. " locallyApplied=" .. tostring(accepted) .. " ply=" .. pending.snap.ply)
        end
        return
    end
    if state.attemptedKey == snap.attemptKey and not cfg.analysisOnly then
        state.message = "Move already submitted - waiting for native state; OFF/ON retries"
        return
    end
    if state.busy or os.clock() < state.retryAt or state.analyzedKey == snap.key then return end
    analyse(snap)
end
local function replayWin()
    if not (cfg.autoReplayBot or cfg.autoReplayOnline) or not cfg.enabled or cfg.analysisOnly
        or state.teleporting or not state.health then return false end
    local s, modals = App.session, App.modals
    if not s or not s.over or s.cancelled or state.replayedSession == s
        or App.pages.current ~= "game" then return false end
    local won = (s.myColor == 1 and s.result == "1-0") or (s.myColor == -1 and s.result == "0-1")
    if not won or not modals or type(modals.isOpen) ~= "function" or not modals.isOpen("GameOver") then return false end
    -- GameOver's PlayAgain uses rematch for bots and newGame for online, never the online rematch offer.
    -- Nov 9 dump: 0033:851-949; 0022:2373-2414.
    local action
    if s.kind == "bot" and cfg.autoReplayBot and type(s.bot) == "string" then
        action = App.rematch
    elseif s.kind == "online" and cfg.autoReplayOnline and type(App.newFlow) == "function" and App.newFlow() then
        action = App.newGame
    end
    if type(action) ~= "function" then return false end
    state.replayedSession = s
    state.pending = nil
    Log.info("Play Again dispatch: kind=" .. s.kind .. " result=" .. s.result)
    callGame(action)
    return true
end
runTick = function()
    if not state.alive or state.ticking then return end
    state.ticking = true
    protected(function()
        if replayWin() then return end
        local snap = snapshot()
        if snap then
            state.fen, state.ply, state.kind = snap.fen, snap.ply, snap.kind
            state.turn = snap.session.engine.side == 1 and "White" or "Black"
        end
        moveTick(snap)
        -- A synchronous native move may have changed the position in moveTick.
        if not snap or (App.session == snap.session and #snap.session.ucis == snap.ply) then hintTick(snap) end
    end)
    state.ticking = false
end
-- Display the engine's position evaluation from the moving side's perspective.
local function evalText(l)
    local mate = tonumber(l.mate)
    if mate then return (mate < 0 and "-M" or "M") .. math.abs(mate) end
    local cp = tonumber(l.score_cp)
    return cp and string.format("%+.2f", cp / 100) or "--"
end
local function sqIndex(name) -- "e2" -> BoardView square index (a1 = 1)
    return (string.byte(name, 2) - 49) * 8 + (string.byte(name, 1) - 96)
end
local PIECE_NAMES = { p = "Pawn", n = "Knight", b = "Bishop", r = "Rook", q = "Queen", k = "King" }
local function fenPiece(fen, square) -- piece name on "e2" from FEN placement
    local rank, file = 8, 1
    local want = string.byte(square, 2) - 48
    for ch in string.gmatch(string.match(fen, "^%S+") or "", ".") do
        if ch == "/" then rank -= 1; file = 1
        elseif tonumber(ch) then file += tonumber(ch)
        else
            if rank == want and file == string.byte(square, 1) - 96 then return PIECE_NAMES[string.lower(ch)] or "Piece" end
            file += 1
        end
    end
    return "Piece"
end
local HINT_COLORS = { {40, 230, 90}, {255, 200, 40}, {80, 170, 255} } -- 1 green, 2 gold, 3 blue
local function ensureGui()
    if hint.gui and hint.gui.Parent then return end
    local gui = Instance.new("ScreenGui")
    gui.Name = HttpService:GenerateGUID(false)
    gui.IgnoreGuiInset = true
    gui.ResetOnSpawn = false
    gui.DisplayOrder = 50
    gui.Enabled = false
    hint.boxes, hint.layout = {}, nil
    local fades = {}
    hint.fades, hint.appliedFade = fades, nil
    for i = 1, 3 do
        local color = Color3.fromRGB(table.unpack(HINT_COLORS[i]))
        local z = (4 - i) * 10 -- #1 drawn on top
        local function frame(alpha, parent)
            local f = Instance.new("Frame")
            f.BackgroundColor3 = color; f.BackgroundTransparency = alpha
            fades[#fades+1] = { f, "BackgroundTransparency", alpha }
            f.BorderSizePixel = 0; f.Visible = false; f.ZIndex = z
            f.Parent = parent or gui
            return f
        end
        local function outlined(alpha)
            local f = frame(alpha)
            local stroke = Instance.new("UIStroke")
            fades[#fades+1] = { stroke, "Transparency", 0 }
            stroke.Color = color; stroke.Thickness = i == 1 and 3 or 2; stroke.Parent = f
            return f
        end
        local from, to = outlined(0.84), outlined(0.74)
        local shaft = frame(i == 1 and 0.1 or 0.3)
        shaft.AnchorPoint = Vector2.new(0.5, 0.5)
        local heads = { frame(i == 1 and 0.1 or 0.3), frame(i == 1 and 0.1 or 0.3) }
        for _, h in ipairs(heads) do h.AnchorPoint = Vector2.new(0.5, 0.5) end
        local function label(parent, pos, sz)
            local t = Instance.new("TextLabel")
            t.BackgroundColor3 = Color3.fromRGB(15, 15, 15); t.BackgroundTransparency = 0.1
            fades[#fades+1] = { t, "BackgroundTransparency", 0.1 }
            fades[#fades+1] = { t, "TextTransparency", 0 }
            t.TextColor3 = color; t.Font = Enum.Font.GothamBlack; t.TextScaled = true
            t.Position = pos; t.Size = sz; t.ZIndex = z + 2; t.Parent = parent
            local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.2, 0); c.Parent = t
            return t
        end
        local badge = label(from, UDim2.fromScale(0.06, 0.06), UDim2.fromScale(0.30, 0.30))
        badge.Text = tostring(i)
        local tag = label(to, UDim2.fromScale(0.10, 0.64), UDim2.fromScale(0.80, 0.30))
        hint.boxes[i] = { from = from, to = to, shaft = shaft, heads = heads, tag = tag }
    end
    gui.Parent = (gethui and gethui()) or game:GetService("CoreGui")
    hint.gui = gui
end
local function hideHints()
    if hint.gui and hint.gui.Enabled then hint.gui.Enabled = false end
end
local function paintHints()
    if not cfg.hints or state.teleporting or not hint.shownKey or not hint.lines[1] then hideHints(); return end
    local board, s = App.board, App.session
    local frame = board and board.frame
    if not (frame and frame.Visible and s == hint.shownSession and not s.over
        and s.viewPly == #s.ucis and #s.ucis == hint.shownPly) then hideHints(); return end
    local size = frame.AbsoluteSize.X / 8
    if size <= 0 then hideHints(); return end
    ensureGui()
    if hint.appliedFade ~= cfg.hintFade then
        hint.appliedFade = cfg.hintFade
        local t = cfg.hintFade / 100 -- fade each element from its own base alpha
        for _, e in ipairs(hint.fades) do e[1][e[2]] = 1 - (1 - e[3]) * (1 - t) end
    end
    -- Executor GUI containers may not honour IgnoreGuiInset; work in this overlay's own space.
    local origin = frame.AbsolutePosition - hint.gui.AbsolutePosition
    local last = hint.layout
    if last and last.board == board and last.frame == frame and last.flipped == board.flipped
        and last.x == origin.X and last.y == origin.Y and last.size == size and last.lines == hint.lines then
        if not hint.gui.Enabled then hint.gui.Enabled = true end
        return
    end
    local function corner(sq)
        local col, row = board:colRow(sq)
        return Vector2.new(origin.X + col * size, origin.Y + row * size)
    end
    for i, b in ipairs(hint.boxes) do
        local l = showHintRank(i) and hint.lines[i]
        if not l then
            b.from.Visible = false; b.to.Visible = false; b.shaft.Visible = false
            b.heads[1].Visible = false; b.heads[2].Visible = false
        else
            local a = corner(sqIndex(string.sub(l.move, 1, 2)))
            local z = corner(sqIndex(string.sub(l.move, 3, 4)))
            for part, pos in pairs({ from = a, to = z }) do
                b[part].Position = UDim2.fromOffset(pos.X, pos.Y)
                b[part].Size = UDim2.fromOffset(size, size)
                b[part].Visible = true
            end
            -- Arrow: centre of piece square -> just short of target centre, with a V head.
            local half = Vector2.new(size / 2, size / 2)
            local p0, p1 = a + half, z + half
            local dir = (p1 - p0).Unit
            local tip = p1 - dir * size * 0.18
            local len = (tip - p0).Magnitude
            local width = size * (i == 1 and 0.13 or 0.09)
            local angle = math.deg(math.atan2(dir.Y, dir.X))
            local mid = (p0 + tip) / 2
            b.shaft.Position = UDim2.fromOffset(mid.X, mid.Y)
            b.shaft.Size = UDim2.fromOffset(len, width)
            b.shaft.Rotation = angle
            b.shaft.Visible = true
            local headLen = size * 0.34
            for k, h in ipairs(b.heads) do
                -- GUI rotation pivots on the centre: place each bar's centre back from the tip.
                local theta = math.rad(angle + 180 + (k == 1 and 35 or -35))
                local c = tip + Vector2.new(math.cos(theta), math.sin(theta)) * (headLen / 2 - width / 2)
                h.Size = UDim2.fromOffset(headLen, width)
                h.Rotation = math.deg(theta)
                h.Position = UDim2.fromOffset(c.X, c.Y)
                h.Visible = true
            end
            b.tag.Text = l.eval
        end
    end
    hint.layout = { board = board, frame = frame, flipped = board.flipped,
        x = origin.X, y = origin.Y, size = size, lines = hint.lines }
    if not hint.gui.Enabled then hint.gui.Enabled = true end
end
function hintTick(snap)
    if not cfg.hints then hint.shownKey = nil; hint.status = "OFF"; return end
    if not snap or state.teleporting then
        hint.key, hint.shownKey, hint.alt = nil, nil, nil
        hint.status = "Waiting for a board"
        return
    end
    local s = snap.session
    local mine = snap.kind == "analysis" or s:isMyTurn()
    if s.over or s.viewPly ~= #s.ucis or not mine then
        hint.key, hint.shownKey, hint.alt = nil, nil, nil
        hint.status = s.over and "Game over" or (not mine and "Opponent's turn") or "Viewing history"
        return
    end
    if hint.shownKey and hint.shownKey ~= snap.key then hint.shownKey = nil end
    if hint.busy or os.clock() < hint.retryAt or not state.health then return end
    if hint.alt then
        local alt = hint.alt
        if alt.key ~= snap.key then hint.alt = nil
        else alt.run(snap); return end
    end
    if hint.key == snap.key then return end
    -- Analysis uses one MultiPV search; clocked play keeps a separate single-PV primary.
    local pv = primaryPV(snap)
    local budget, remaining = budgetFor(snap)
    local cap = remaining == math.huge and 10000 or math.floor(math.max(10, remaining - 600) * 0.25)
    local altMs = math.min(budget, cap - budget)
    local revision = hint.settingsRevision
    local function publish(lines)
        for _, l in ipairs(lines) do
            local from, to = string.sub(l.move, 1, 2), string.sub(l.move, 3, 4)
            l.eval = evalText(l)
            l.summary = fenPiece(snap.fen, from) .. " " .. from .. "->" .. to .. " " .. l.eval
        end
        hint.lines = lines
        hint.shownKey, hint.shownSession, hint.shownPly = snap.key, s, snap.ply
        updateHintResultStatus()
    end
    local function fail(result)
        local busy = string.find(result, "busy") ~= nil
        hint.key = nil
        hint.retryAt = os.clock() + (busy and 0.4 or 3)
        hint.status = busy and "Engine busy - retrying" or ("Engine error - " .. result)
    end
    local function fresh()
        if not state.alive or not cfg.hints or state.teleporting or hint.settingsRevision ~= revision then return false end
        local now = snapshot()
        if not now or now.key ~= snap.key or s.over or s.viewPly ~= #s.ucis
            or (snap.kind ~= "analysis" and not s:isMyTurn()) then hint.key = nil; return false end
        return true
    end
    local function addAlternatives(lines, result)
        for _, l in ipairs(type(result.lines) == "table" and result.lines or {}) do
            if #lines == 3 then break end
            if type(l) == "table" and type(l.move) == "string" and l.move ~= lines[1].move
                and s.engine:moveFromUci(l.move) then lines[#lines+1] = table.clone(l) end
        end
    end
    hint.busy, hint.key = true, snap.key
    local accepted = searchFor(snap, budget, pv, function(ok, result)
        hint.busy = false
        if not fresh() then return end
        if not ok then fail(result); return end
        if type(result.bestmove) ~= "string" or not s.engine:moveFromUci(result.bestmove) then
            publish({}); return
        end
        local lines = { { move = result.bestmove, score_cp = result.score_cp, mate = result.mate } }
        if pv == 3 then addAlternatives(lines, result) end
        publish(lines)
        if pv == 1 and altMs >= 50 then
            local attempts = 0
            hint.alt = {key = snap.key, run = function(latest)
                hint.busy = true
                local started = searchFor(latest, altMs, 3, function(okAlt, resultAlt)
                    hint.busy = false
                    if not fresh() then return end
                    if not okAlt and attempts < 8 and string.find(resultAlt, "busy") then
                        hint.retryAt = os.clock() + 0.4
                        return
                    end
                    hint.alt = nil
                    if not okAlt then return end
                    -- New list so the overlay notices newly published alternatives.
                    local ranked = {lines[1]}
                    addAlternatives(ranked, resultAlt)
                    if #ranked == 1 then return end
                    -- Keep the primary first, but show each search's original evaluation.
                    publish(ranked)
                end)
                if started then attempts += 1 else hint.busy = false end
            end}
        end
    end)
    if accepted then hint.status = "Analysing top 3" else hint.busy, hint.key = false, nil end
end
local function checkHealth()
    state.busy = true
    task.spawn(function()
        local ok, reply = xpcall(function() return fetch("/health") end, tostring)
        state.busy = false
        if not state.alive then return end
        state.health = ok and reply.service == "r3st-rochess-bridge-v2"
        if state.health then
            state.engine = reply.engine or "Stockfish"
            state.bridge = state.engine
            state.bridgePendingUntil = nil
        elseif state.bridgePendingUntil and os.clock() < state.bridgePendingUntil then
            state.bridge = "Starting Stockfish"
        else
            state.bridgePendingUntil = nil
            state.bridge = state.bridgeLease and "Bridge offline - retry Reconnect bridge"
                or "Bridge offline - open Potassium with RoChess"
        end
    end)
end
local function reconnectBridge()
    state.nextHealth = 0
    if state.health or (state.bridgePendingUntil and os.clock() < state.bridgePendingUntil) then return end
    local ok, session = pcall(readfile, "rochess_bridge_session.txt")
    if not ok or type(session) ~= "string" or #session ~= 32 or not session:match("^[0-9a-f]+$") then return end
    local lease = session .. " " .. HttpService:GenerateGUID(false):lower()
    if not pcall(writefile, BRIDGE_LEASE, lease) then
        state.bridge = "Could not request Stockfish"
        return
    end
    state.bridgeLease = lease
    state.nextBeat = os.clock() + 2
    state.bridgePendingUntil = os.clock() + 8
    state.bridge = "Starting Stockfish"
end
handle = { build = BUILD_VERSION, embedded = true, ready = false, destroy = destroy,
    setEnabled = function(v) local ok = setEnabled(v); saveConfig(); return ok end,
    panic = function()
        setEnabled(false); setSetting("hints", false)
        cfg.autoReplayBot = false; cfg.autoReplayOnline = false
        cfg.autoPuzzle = false; cfg.autoSprint = false; saveConfig()
    end,
    set = function(k,v) local ok = setSetting(k,v); if ok then saveConfig() end; return ok end,
    status = function() return { build = BUILD_VERSION, hints = cfg.hints, hintStatus = hint.status, enabled = cfg.enabled, autoPuzzle = cfg.autoPuzzle, autoSprint = cfg.autoSprint, analysisOnly = cfg.analysisOnly,
        bridge = state.bridge, health = state.health, message = state.message, bestmove = state.best,
        fen = state.fen, ply = state.ply, kind = state.kind, busy = state.busy, pending = state.pending ~= nil,
        moves = state.moves, requests = state.requestCount, stale = state.staleCount, teleport = state.teleport, continued = continued, settings = table.clone(cfg) } end }
G[GKEY] = handle
local ok, err = xpcall(function()
    Shell = Kit.moduleShell({ id = "rochess", title = "RoChess", version = BUILD_VERSION,
        subtitle = "Local Stockfish - exact board state", gameId = game.GameId, placeId = game.PlaceId,
        tabs = { "Chess", "Settings" }, cfg = cfg, save = saveConfig, live = state.live, conns = state.conns,
        onUnload = destroy, onSettings = function() Shell.show("Settings") end, hint = "P stops chess | K unloads | RightShift hides Hub" })
    -- Register once per client lifetime; never clear another script's teleport queue.
    local queueTeleport = queueonteleport or queue_on_teleport
    if type(queueTeleport) == "function" then
        if not G.__ROCHESS_TELEPORT_QUEUED then
            local queued = pcall(queueTeleport, [[
                task.spawn(function()
                    local G = getgenv()
                    if G.__ROCHESS_TELEPORT_BOOT then return end
                    G.__ROCHESS_TELEPORT_BOOT = true
                    if not game:IsLoaded() then game.Loaded:Wait() end
                    local gid, pid = game.GameId, game.PlaceId
                    if gid ~= 10768845402 and gid ~= 10773907070 and pid ~= 139717576471404 and pid ~= 130878180532794 then return end
                    G.__ROCHESS_TELEPORT_RESUME = true
                    local ok, err = xpcall(function()
                        local chunk, why = loadfile("../scripts/hub.lua")
                        if not chunk then chunk, why = loadfile("hub.lua") end
                        assert(chunk, why)()
                    end, tostring)
                    if not ok then pcall(writefile, "logs/rochess_teleport_error.log", tostring(err)) end
                end)
            ]])
            G.__ROCHESS_TELEPORT_QUEUED = queued
        end
        state.teleport = G.__ROCHESS_TELEPORT_QUEUED and "Hub auto-reload queued" or "Queue failed - reinject may be needed"
    else state.teleport = "Executor teleport queue unavailable" end
    local player = game:GetService("Players").LocalPlayer
    state.conns[#state.conns+1] = player.OnTeleport:Connect(function(phase)
        if phase == Enum.TeleportState.Started or phase == Enum.TeleportState.InProgress then
            state.teleporting = true
            saveConfig()
            local marker = { enabled = cfg.enabled and cfg.resumeOnTeleport, sourceJob = game.JobId, expires = os.time()+300 }
            local encoded, raw = pcall(HttpService.JSONEncode, HttpService, marker)
            if encoded then pcall(writefile, "rochess_teleport_resume.json", raw) end
            invalidate()
        elseif phase == Enum.TeleportState.Failed then
            state.teleporting = false
            pcall(writefile, "rochess_teleport_resume.json", "{}")
        end
    end)
    local W = Shell.W
    local main = Shell.page("Chess")
    W.section(main, "Play")
    W.toggle(main, { label = "Chess Toggle", key = "enabled", set = setEnabled,
        desc = "Reads the current position, including moves already played." })
    W.toggle(main, { label = "Analysis only", key = "analysisOnly", set = function(v) return setSetting("analysisOnly", v) end,
        desc = "Show the engine move without moving a piece." })
    W.toggle(main, { label = "Play Again after bot wins", key = "autoReplayBot", set = function(v) return setSetting("autoReplayBot", v) end,
        desc = "After you beat a bot, start a rematch with colors swapped. Requires Chess Toggle." })
    W.toggle(main, { label = "Play Again after online wins", key = "autoReplayOnline", set = function(v) return setSetting("autoReplayOnline", v) end,
        desc = "After you win online, queue a new opponent using the same time control. Requires Chess Toggle." })
    W.statusRow(main, function() return state.message end)
    W.section(main, "Move hints")
    W.toggle(main, { label = "Best Move Hints", key = "hints", set = function(v) return setSetting("hints", v) end,
        desc = "Stockfish top 3. Eval is in pawns for the moving side; M3 means mate in 3, -M3 means mated in 3. Never moves." })
    W.toggle(main, { label = "Show 2nd best move", key = "hint2", set = function(v) return setSetting("hint2", v) end })
    W.toggle(main, { label = "Show 3rd best move", key = "hint3", set = function(v) return setSetting("hint3", v) end })
    W.slider(main, { label = "Hint transparency (%)", key = "hintFade", min = 0, max = 90, step = 5,
        set = function(v) return setSetting("hintFade", v) end })
    W.statusRow(main, function() return hint.status end)
    W.section(main, "Puzzles")
    W.toggle(main, { label = "Auto Puzzle", key = "autoPuzzle", set = function(v) return setSetting("autoPuzzle",v) end,
        desc = "Open Puzzles in game. Solves and loads the next after success." })
    W.toggle(main, { label = "Auto Puzzle Sprint", key = "autoSprint", set = function(v) return setSetting("autoSprint",v) end,
        desc = "Start Sprint in game. Solves each board; native Sprint handles scoring." })
    W.note(main, "Puzzles use full-strength Stockfish and a legal provided solution when available. Shared think time / delay apply. Analysis only blocks moves. P stops all.")
    W.section(main, "Live board")
    W.statusRow(main, function() return state.bridge .. " | " .. state.kind .. " | " .. state.turn .. " to move | Ply " .. state.ply end)
    W.statusRow(main, function() return "Best move: " .. state.best .. " | Moves applied: " .. state.moves end)
    W.statusRow(main, function() return state.detail end)
    W.note(main, "Use assistance only where allowed. Online play sends the game's normal integrity telemetry.")
    local settings = Shell.page("Settings")
    W.section(settings, "Engine strength")
    W.toggle(settings, { label = "Full strength", key = "fullStrength", set = function(v) return setSetting("fullStrength", v) end,
        desc = "OFF uses the Elo target below. ON ignores it." })
    W.slider(settings, { label = "Elo target (approximate)", key = "elo", min = 1320, max = 3190, step = 10,
        set = function(v) return setSetting("elo",v) end })
    W.note(settings, "Stockfish 19 supports Elo 1320-3190. This is not a guaranteed RoChess rating.")
    W.slider(settings, { label = "Think time (ms)", key = "thinkMs", min = 50, max = 10000, step = 50,
        set = function(v) return setSetting("thinkMs",v) end })
    W.section(settings, "Move timing")
    W.slider(settings, { label = "Delay after thinking (ms)", key = "delayMs", min = 0, max = 10000, step = 50,
        set = function(v) return setSetting("delayMs",v) end })
    W.slider(settings, { label = "Random delay +/- (ms)", key = "jitterMs", min = 0, max = 5000, step = 50,
        set = function(v) return setSetting("jitterMs",v) end })
    W.note(settings, "Total = think time + delay +/- jitter, clamped near flagfall. Jitter is not detection protection.")
    W.statusRow(settings, function() return "Delay range: " .. math.max(0,cfg.delayMs-cfg.jitterMs) .. "-" .. (cfg.delayMs+cfg.jitterMs) .. " ms after search" end)
    W.section(settings, "Between games")
    W.toggle(settings, { label = "Keep chess on after teleport", key = "resumeOnTeleport", set = function(v) return setSetting("resumeOnTeleport",v) end,
        desc = "Reload Hub and resume your choice in the next RoChess game." })
    W.statusRow(settings, function() return state.teleport end)
    W.section(settings, "Connection")
    W.button(settings, "Reconnect bridge", "Start Stockfish for this RoChess session", reconnectBridge)
    state.conns[#state.conns+1] = UserInputService.InputBegan:Connect(function(input, processed)
        if processed or UserInputService:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.P then handle.panic()
        elseif input.KeyCode == Enum.KeyCode.K then destroy() end
    end)
    state.conns[#state.conns+1] = RunService.RenderStepped:Connect(function() pcall(paintHints) end)
    Shell.ready()
    handle.ready = true
    task.spawn(function()
        while state.alive do
            protected(function()
                local now = os.clock()
                if now >= (state.nextPaint or 0) then
                    state.nextPaint = now + 0.15
                    for _, painter in ipairs(state.live) do painter() end
                end
                if state.bridgeLease and now >= state.nextBeat then
                    state.nextBeat = now + 2
                    pcall(writefile, BRIDGE_LEASE, state.bridgeLease)
                end
                if not state.busy and now >= state.nextHealth then
                    state.nextHealth = now + (state.bridgePendingUntil and 1 or 10)
                    checkHealth()
                end
            end)
            runTick()
            task.wait((cfg.enabled or cfg.autoPuzzle or cfg.autoSprint or cfg.hints) and 0.05 or 0.15)
        end
    end)
    Log.info("boot " .. BUILD_VERSION .. " resumed: Chess=" .. tostring(cfg.enabled) .. " teleportContinuation=" .. tostring(continued) .. " AutoReplayBot=OFF AutoReplayOnline=OFF AutoPuzzle=OFF AutoSprint=OFF fullStrength=" .. tostring(cfg.fullStrength) .. " elo=" .. cfg.elo)
end, tostring)
if not ok then Log.err(err); destroy(); error(err, 0) end
return handle
