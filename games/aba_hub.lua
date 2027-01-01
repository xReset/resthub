-- ABA Hub v2027-01-01.30 (2027-01-01)
-- Changelog: 2027-01-01.30 Recording fights is off until switched on.
-- 2027-01-01.29 No more dodging abilities with a dash, a jump or backwards: block, hit, counter, or the learned open play.
-- 2027-01-01.12 Counts M1s as the game does: an ability does not start a new string, a second without an M1 does.
-- 2027-01-01.11 Plays every other life without the judge in close fights, to compare; an ultimate beside it is answered, not walked away from.
-- 2027-01-01.10 No punches at somebody out of reach.
-- 2027-01-01.9 Launches as the last hit of a string and goes on in the air, attacks without asking the judge, knows more about every ability.
-- .51 Meruem: executes, his combos, Checkmate's second press. A fifth hit upwards is known as one, whatever it looks like.
-- .52 Stays with one enemy, hits after a launch although he is shown late, presses double-tap abilities again (Checkmate).
-- .50 A fighter trained for it may also go against the combo rules.
-- .49 A second network, trained inside the module itself, says when a rule is wrong (Skills.overrule).
--   .48 Every character has its own tuned numbers and rules (aba_knobs.json).
--   .6 Learns per ability where it lands from every use it sees, and spends abilities by that; steadier movement.
--   .5 Uses abilities whenever they can land.
--   .4 Realistic guesses for unmeasured abilities, cleaner copies of players, loads new training by itself.
--   .3 Choosing a character in the Hub switches the game to it.
--   .2 Autoplay selects once and waits for the round.
--   .1 Legit assists (defense, combos, aim, timing, escape, awaken), Auto Bot driven by a
--   network trained offline (games/aba/tools/aba-trainer) that keeps adapting here, movement, visuals.
-- Proof: dump 1458767429/2026-12-30T03-05-49Z (PASS) + read-only live recording of real fights 2026-12-29.
--   Facts and measurements: games/aba/ABA.md. Network and observation layout: aba-trainer/src/obs.rs.
-- Posture: presses the game's own InputActions (BaseContext.X:Fire) and calls its own Dodge(), so every
--   client gate and cooldown still applies; replaces the script global GetAim; wraps three client-decided
--   timing checks. Builds no remote calls of its own. SERVER SEES normal presses and an aim point.
--   Movement options add the same marker objects the game's speed loop reads. No prints.
-- Released with the data files listed in games/aba/release_data.json.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2027-01-01.30"
local G, GKEY = getgenv(), "__ABA_HUB"
local HOST = G.__R3ST_HOST
local GAME_ID, PLACE_ID = 578392296, 1458767429
if game.GameId ~= GAME_ID and game.PlaceId ~= PLACE_ID then return end
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local Tags = game:GetService("CollectionService")
local RS = game:GetService("ReplicatedStorage")
local Paths = game:GetService("PathfindingService")
local LP = Players.LocalPlayer
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("aba_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end

-- Settings --------------------------------------------------------------------------------------------
local DEFAULTS = {
    Defense = false, DodgeBreakers = true, Combo = false, AirCombo = false, UptiltHit = 3, AutoM1 = false, Aim = false, Timing = false, Escape = false, Awaken = false,
    Reaction = 140, DefendChance = 90, ComboHits = 3, AimCone = 35, AimRange = 60, TimingChance = 90, AwakenHp = 60,
    Bot = false, BotKey = "None", BotLearn = true, Record = false, BotCamera = true, Autoplay = false, Ranked = false, Pick = "best",
    Speed = 1, NoSlow = false, BlockRun = false, InfJump = false, NoJumpLag = false,
    Chams = true, Info = true, Cooldowns = true, Warnings = true, ViewRange = 250,
}
local LIMITS = {UptiltHit = {2, 4, 1}, Reaction = {60, 350, 10}, DefendChance = {10, 100, 5}, ComboHits = {1, 4, 1}, AimCone = {5, 90, 5},
    AimRange = {10, 150, 5}, TimingChance = {10, 100, 5}, AwakenHp = {10, 100, 5}, Speed = {1, 2, 0.05}, ViewRange = {50, 600, 25}}
local LEGIT = {Defense = true, DodgeBreakers = true, Combo = true, AirCombo = true, UptiltHit = 3, AutoM1 = false, Aim = true, Timing = true, Escape = true, Awaken = true,
    Reaction = 170, DefendChance = 85, ComboHits = 3, AimCone = 30, AimRange = 45, TimingChance = 80, AwakenHp = 60,
    Speed = 1, NoSlow = false, BlockRun = false, InfJump = false, NoJumpLag = false}
local STRONG = {Defense = true, DodgeBreakers = true, Combo = true, AirCombo = true, UptiltHit = 2, AutoM1 = true, Aim = true, Timing = true, Escape = true, Awaken = true,
    Reaction = 70, DefendChance = 100, ComboHits = 3, AimCone = 80, AimRange = 100, TimingChance = 100, AwakenHp = 60}
local CFG = table.clone(DEFAULTS)
local FILE, BRAIN_FILE, POLICY_FILE, SEED_FILE = "aba_hub_config.json", "aba_brain.json", "aba_policy.json", "aba_seed.json"
local FACTS_FILE = "aba_facts.json"

local function valid(key, value)
    if type(value) ~= type(DEFAULTS[key]) then return nil end
    if type(value) == "number" then
        if value ~= value or math.abs(value) == math.huge then return nil end
        local lim = LIMITS[key]
        return math.clamp(math.floor(value / lim[3] + 0.5) * lim[3], lim[1], lim[2])
    end
    return value
end
local function readJson(file)
    local ok, data = pcall(function() return isfile(file) and Http:JSONDecode(readfile(file)) or nil end)
    return ok and type(data) == "table" and data or nil
end
do
    local data = readJson(FILE)
    if data then for key in pairs(DEFAULTS) do local v = valid(key, data[key]); if v ~= nil then CFG[key] = v end end end
end

local M = {build = BUILD_VERSION, cfg = CFG, ready = false, closed = false, lastError = nil, status = "Starting", policy = nil,
    blocks = 0, dodges = 0, finishers = 0, uptilts = 0, slams = 0, airHits = 0, skills = 0, skillHits = 0, decisions = 0}
local conns, live = {}, {}
local Shell, layer
local clock = os.clock
local function saveConfig()
    local ok, err = pcall(function() writefile(FILE, Http:JSONEncode(CFG)) end)
    if not ok then Log.err("config save failed"); return false, tostring(err) end
    return true
end
local function connect(signal, fn) local c = signal:Connect(fn); table.insert(conns, c); return c end
local failed = {}
local function guard(name, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and failed[name] ~= err then failed[name] = err; M.lastError = name; Log.err(name .. ": " .. tostring(err)) end
end

-- Long-term memory --------------------------------------------------------------------------------------
-- moves  name -> {char, n, uses, delay, reach, dmg, stun, cd, heal, gb, evasive, counter}
-- chars  character -> {moves, ult, habits, m1, speed, modeLen, modeHeal, burst}     lights  extra M1 animation ids     fights  results
-- humans anonymous copies of how players act per situation: the trainer's sparring partners
-- routes the best combos seen in real fights: character -> {steps, share of a health bar}
-- style  how eager with openers and how careful the bot is, tested life by life: setting -> {lives, sum of its share of the damage}
-- tune   situation -> 19 learned nudges on top of the network
local N_ACT, N_PAT, N_OBS = 19, 10, 134
local PAT0 = {0.3, 0.2, 0.3, 0.4, 0.2, 0.3, 0.2, 0.4, 0.3, 0.5}
local brain = {moves = {}, chars = {}, lights = {}, humans = {}, tune = {}, fights = {}, style = {}, routes = {}, adapt = {}, links = {}, fore = {}, won = 0, lost = 0}
M.routes, M.bridges, M.answers = {}, {}, {}   -- whole combos of good players, and abilities joined by a dash, from aba_seed.json
local brainDirty, brainSaved = false, clock()
do
    local data = readJson(BRAIN_FILE)
    if data then for key, default in pairs(brain) do if type(data[key]) == type(default) then brain[key] = data[key] end end end
    for key, row in pairs(brain.tune) do   -- rows that never learned anything are not worth keeping
        local top = 0
        for _, v in ipairs(type(row) == "table" and row or {}) do top = math.max(top, math.abs(v)) end
        if top < 0.02 then brain.tune[key] = nil end
    end
    for i = #brain.fights, 1, -1 do   -- one death used to be counted several times
        local one = brain.fights[i]
        if type(one) == "table" and one.dealt == 0 and one.taken == 0 then
            table.remove(brain.fights, i); brainDirty = true
            local key = one.won and "won" or "lost"
            brain[key] = math.max(0, brain[key] - 1)
        end
    end
    local seed = readJson(SEED_FILE)   -- measured from recorded fights, only fills gaps
    if seed then
        for _, key in ipairs({"moves", "chars"}) do
            for name, row in pairs(type(seed[key]) == "table" and seed[key] or {}) do
                if not brain[key][name] then brain[key][name] = row elseif row.ctx and not brain[key][name].ctx then brain[key][name].ctx = row.ctx end
            end
        end
        for name, length in pairs(type(seed.windows) == "table" and seed.windows or {}) do
            brain.moves[name] = brain.moves[name] or {n = 0, uses = 0, name = name}
            brain.moves[name].window = brain.moves[name].window or length
        end
        -- measured frame by frame in recordings of people who play the character well; nothing learned in passing beats that.
        -- hold: stuns this long without damage, but only somebody already stunned and close; lock: its owner cannot act so long;
        -- flies: a flight along the camera that carries a combo into the air
        for name, row in pairs(type(seed.measured) == "table" and seed.measured or {}) do
            local m = brain.moves[name] or {n = 0, uses = 0, name = name}
            brain.moves[name] = m
            for key, value in pairs(row) do m[key] = value end
        end
        if brain.style.follow ~= 2 then brain.style.follow = 2; for _, m in pairs(brain.moves) do m.follow = nil end end   -- counted long throws too
        if brain.style.links ~= 2 then brain.links, brain.style.links = {}, 2 end   -- older seeds counted Decimate and Quick Work as "worm"
        if not next(brain.fore) and type(seed.fore) == "table" then for key, counts in pairs(seed.fore) do brain.fore[key] = table.clone(counts) end end
        M.answers = type(seed.answers) == "table" and seed.answers or {}
        for char, rows in pairs(type(seed.routes) == "table" and seed.routes or {}) do M.routes[char] = rows end
        for char, rows in pairs(type(seed.bridges) == "table" and seed.bridges or {}) do M.bridges[char] = rows end
        for char, rows in pairs(type(seed.links) == "table" and seed.links or {}) do   -- what connected after what, from recorded combos
            if type(brain.links[char]) ~= "table" then brain.links[char] = {} end
            for key, row in pairs(rows) do
                local own = brain.links[char][key]
                if type(own) ~= "table" or own[1] < row[1] then brain.links[char][key] = table.clone(row) end
            end
        end
        for _, id in ipairs(type(seed.lights) == "table" and seed.lights or {}) do brain.lights[id] = math.max(brain.lights[id] or 0, 3) end
    end
end
local function saveBrain()
    if not brainDirty then return true end
    brainDirty, brainSaved = false, clock()
    local ok, err = pcall(function() writefile(BRAIN_FILE, Http:JSONEncode(brain)) end)
    if not ok then Log.err("brain save failed: " .. tostring(err)) end
    return ok
end
-- Until 30.15 an ability that missed eight times was never pressed again, and those misses came from walking away from the target:
-- such moves start over.
if (brain.style.again or 0) < 1 then
    brain.style.again = 1; brainDirty = true
    for _, m in pairs(brain.moves) do if type(m) == "table" and (m.n or 0) == 0 and (m.uses or 0) > 2 then m.uses, m.ctx = 2, nil end end
end
M.brain, M.saveBrain = brain, saveBrain

-- What the community wiki says about 1700 moves of 234 characters, and its combos (tools/wiki_moves.py).
local Facts = {timing = {}, usual = {}, moves = {}, routes = {}, twins = {}, forms = {}, fling = {}}
local plain
do
    local seen = {}   -- asked for thousands of times a second, always the same few hundred names
    function plain(name)
        name = tostring(name)
        local out = seen[name]
        if not out then
            out = name:lower():gsub("%b[]", ""):gsub("%b()", ""):gsub("[^%w]", "")
            seen[name] = out
        end
        return out
    end
end
do
    local data = readJson(FACTS_FILE)
    for name, row in pairs(data and type(data.moves) == "table" and data.moves or {}) do Facts.moves[plain(name)] = row end
    Facts.respond = data and type(data.respond) == "table" and #data.respond.w == 7 and #data.respond.c == 7 and #data.respond.w[1] == 16 and data.respond or nil   -- tools/respond.py
    Facts.pages = {}
    for name in pairs(data and type(data.kits) == "table" and data.kits or {}) do Facts.pages[plain(name)] = true end
    Facts.things = data and type(data.things) == "table" and data.things or nil   -- tools/scene.py
    Facts.tells = data and type(data.tells) == "table" and type(data.tells.w) == "table" and #data.tells.w == 24 and data.tells or nil   -- tools/tells.py
    Facts.held = data and type(data["true"]) == "table" and type(data["true"].links) == "table" and data["true"] or nil   -- tools/combos.py: which links are true
    Facts.timing, Facts.usual = data and data.timing or {}, data and data.usual or {}   -- tools/timings.py: every recorded ability; the usual of its kind for the rest
    for name, rows in pairs(data and type(data.twins) == "table" and data.twins or {}) do Facts.twins[plain(name)] = rows end   -- one name, several characters
    for char, rows in pairs(data and type(data.forms) == "table" and data.forms or {}) do Facts.forms[plain(char)] = rows end   -- what a button turns into
    for char, list in pairs(data and type(data.combos) == "table" and data.combos or {}) do
        for _, steps in ipairs(list) do
            local route = {}
            for i, step in ipairs(steps) do route[i] = (step == "m" or step == "up" or step == "down") and step or plain(step) end
            table.insert(Facts.routes, {char = char, steps = route})
            -- four M1s, up, ability: it reaches somebody who was just flung up
            for i = 6, #route do if route[i - 1] == "up" and route[i - 2] == "m" and route[i - 5] == "m" and #route[i] > 3 and route[i] ~= "down" then Facts.fling[route[i]] = true end end
        end
    end
end
-- The kind of a move is taken as told, its numbers only until they were measured in a fight.
function Facts.apply(m)
    local row = m.name and Facts.moves[plain(m.name)]
    -- all recordings together know better than a few hits of my own (Almighty Push: 0.17 s learned, 2.54 s measured)
    local timed = m.name and m.char and Facts.timing[plain(m.name) .. "|" .. plain(m.char)]
    if timed then
        m.busy = timed.busy
        if timed.delay and (m.n or 0) < 3 + 3 * (timed.hits or 0) and not (row and row.delay) then
            if m.delay and math.abs(m.delay - timed.delay) > 0.4 then m.near, m.far = nil, nil end
            m.delay = timed.delay
        end
        if timed.counter ~= nil then m.counter = timed.counter end   -- the game's own mark in recordings
        m.fast = timed.delay and timed.delay <= 0.3 and (timed.hits or 0) >= 4 and timed.hits >= 0.7 * timed.uses or nil
        if (timed.hits or 0) >= 3 and (m.n or 0) < 3 then
            m.dmg = timed.dmg or m.dmg   -- seen in fights beats the wiki; a reach only when seen often: first hits are mostly close ones
            if timed.reach then m.reach = math.max(timed.reach, 6, timed.hits < 24 and row and row.range and math.min(row.range, 60) or 0) end
        elseif (timed.catches or 0) >= 2 and timed.reach then m.reach = math.max(m.reach or 0, timed.reach) end   -- a pull that hurts nobody: my own hits with it were only the close ones
    elseif row and not m.delay then
        local usual = Facts.usual[(row.shot and "shot" or "body") .. (row.gb and "|gb" or "") .. ((row.range or 0) >= 25 and "|far" or "|near")]
        if usual then m.guess = row.charge and math.max(usual.delay, 1.05) or usual.delay; m.busy = m.busy or usual.busy end
    end
    if not row then return end
    local own = plain(m.char or "?")
    if #own > 2 and plain(row.char or ""):find(own, 1, true) == nil then
        local found
        for _, twin in ipairs(Facts.twins[plain(m.name)] or {}) do if plain(twin.char):find(own, 1, true) then found = twin end end
        if not found and Facts.pages[own] then   -- this character has a page without that move: somebody else's numbers are no help
            if (m.n or 0) == 0 and m.told then m.gb, m.counter, m.extends, m.opener, m.dmg, m.reach, m.told = false, false, nil, nil, nil, nil, nil end
            return
        end
        row = found or row
    end
    m.told = m.char
    m.gb = m.gb and not row.exec or row.gb == true
    local met = timed and timed.guard   -- {held, broke}: what a guard did against it in recordings beats the page
    if met and met[1] >= 3 and met[1] >= 3 * met[2] then m.gb = false elseif met and met[2] >= 3 and met[2] >= 3 * met[1] then m.gb = true end
    if not (timed and timed.counter ~= nil) then m.counter = row.counter == true or m.counter end
    m.extends = row.ext == true or row.start == true or nil
    m.opener = row.start == true or nil
    m.escapes = row.evasive == true or nil   -- usable while being hit
    m.cd = m.cd or row.cd
    if row.late then m.gb = false end   -- only its last hit breaks a guard: the others are held (Soul Rend 11 of 12)
    m.air = row.air   -- works in the air
    m.safe, m.multi, m.leap = row.iframe, row.hits, row.leap   -- nobody can hit him during it; how many hits; it carries its user there
    m.exec, m.fed, m.wait, m.again = row.exec, row.fed, row.wait, row.again   -- kills below this much health; each landing adds to all damage; when to press it after a fling
    m.finish = row.m1dmg   -- its version after an M1 on a stunned enemy, often the one that kills
    if (m.n or 0) == 0 then
        m.dmg = row.dmg or m.dmg
        if not (timed and timed.reach and (timed.hits or 0) >= 3) then
            if row.range and row.range >= 8 then m.reach = math.min(row.range, 60) end
            if row.leap and (m.reach or 0) < 20 then m.reach = 20 end
        end
        m.delay, m.stun = row.delay or m.delay, row.stun or m.stun
    end
    if row.shot then m.shot = true end   -- flies: learned from close combos it looked like it reached two studs (Toji's Knife was never thrown)
end
for name, m in pairs(brain.moves) do
    if type(m) == "table" then m.name = m.name or name; if (m.reach or 0) > 90 then m.reach = 90 end; Facts.apply(m) end
end
M.facts = Facts

-- Two characters can own a move of the same name (Kido: Aizen, Rukia). The first keeps the plain name, the others get "name|character".
function Facts.key(name, char)
    local m = brain.moves[name]
    return m and char and m.char and m.char ~= char and name .. "|" .. char or name
end
local function moveInfo(name, char)
    local key = Facts.key(name, char)
    local m = brain.moves[key]
    if not m then
        m = {n = 0, uses = 0, gb = false, evasive = false, counter = name:lower():find("counter", 1, true) ~= nil or name:lower():find("parry", 1, true) ~= nil}
        m.name, m.char = name, char
        Facts.apply(m)
        brain.moves[key] = m; brainDirty = true
    end
    return m
end
local function learn(m, key, value, rate) m[key] = m[key] and m[key] + (value - m[key]) * rate or value; brainDirty = true end

-- Situation classes shared with aba-trainer/src/foes.rs: distance (<7, <16, <35, far) x enemy (free, attacking, blocking, stunned)
local function situation(dist, stunned, attacking, blocks)
    local band = dist < 7 and 0 or dist < 16 and 1 or dist < 35 and 2 or 3
    return band * 4 + (stunned and 3 or attacking and 1 or blocks and 2 or 0)
end
-- Understanding abilities: every use by anybody is remembered with its situation and what it did, per ability:
-- ctx[situation] = {uses, hits, damage}. Until an ability has its own history it is judged by how often abilities
-- in general landed there (446 recorded uses by good players, 2026-12-29, smoothed).
local M1_LAND, M1_GAP, M1_REST, STUN, DODGE_CD = 0.2, 0.37, 1.4, 0.52, 1.3   -- STUN: the game's own tag stays 0.52 s (0.6 was measured too long)
local UP_GAP, CHAIN = 0.65, 5
local Skills = {lands = {0.42, 0.26, 0.22, 0.55, 0.42, 0.36, 0.38, 0.48, 0.34, 0.45, 0.5, 0.6, 0.21, 0.4, 0.42, 0.5}}
-- Techs, found out in real fights for every ability of every character: where to look once its first hit landed (1 at the enemy,
-- 2 down at the ground, which throws the victim down instead of away) and how to follow it (1 run, 2 dash, 3 jump).
-- info.tech[kind][choice] = {times, times the combo went on}
Skills.techs = {aim = 2, after = 3}
local GameTags
function Skills.stunned(model)
    if GameTags == nil then
        local ok, lib = pcall(function() return require(game:GetService("ReplicatedStorage"):FindFirstChild("TagSystem2")) end)
        GameTags = ok and type(lib) == "table" and type(lib.HasTag) == "function" and lib or false
    end
    if not GameTags then return nil end
    local ok, held = pcall(GameTags.HasTag, GameTags, model, "creator")
    if not ok then return nil end
    return held and true or false
end
function Skills.try(info, kind)
    info.tech = info.tech or {}
    local rows = info.tech[kind]
    if type(rows) ~= "table" or #rows ~= Skills.techs[kind] then rows = {}; for i = 1, Skills.techs[kind] do rows[i] = {0, 0} end; info.tech[kind] = rows end
    local total, best, top = 0, 1, -1
    for _, row in ipairs(rows) do total += row[1] end
    for i, row in ipairs(rows) do
        local score = (row[2] + 1) / (row[1] + 2) + 0.35 * math.sqrt(math.log(total + 2) / (row[1] + 1)) - i * 0.001
        if score > top then best, top = i, score end
    end
    rows[best][1] += 1
    return best, rows[best]
end
-- Characters whose own M1 plays no animation (Gilgamesh): every swing is counted from the held button, also those that miss.
Skills.silent = {}
function Skills.swings(now, pressed)
    local me = M.me()
    if not pressed or (Skills.silent[me.char or ""] or 0) < 2 or now < me.stun or me.flags.UsingSkill or me.flags.NoAttack or me.flags.Dodging then return end
    if now - me.swing < (me.chain >= CHAIN and M1_GAP + M1_REST or 0.38) then return end
    me.chain = (now - me.swing > 1 or me.chain >= CHAIN) and 1 or me.chain + 1
    me.swing, me.swingKind = now, M.lastSwing or "hit"
    local foe, row = M.target(), Skills.m1row(me)
    local far = foe and foe.stun < now and (foe.root.Position - me.root.Position).Magnitude or 0
    if row and far > 12 and far < row[2] + 4 then
        row[3] += 1
        if row[3] > 60 then row[3] *= 0.5; row[4] *= 0.5 end
    end
    if me.swingKind == "up" then me.upT = now end
end
-- What is learned about playing one of my characters stays with it: brain.style.mine[character][kind]. A new character starts from the
-- average of the others (and of what was shared before), worth two tries. arms: number of settings, nil for a single {tries, sum}.
function Skills.mine(kind, char, arms)
    if type(brain.style.mine) ~= "table" then brain.style.mine = {} end
    local all = brain.style.mine
    char = char or "?"
    if type(all[char]) ~= "table" then all[char] = {} end
    local rows = all[char][kind]
    if type(rows) == "table" and #rows == (arms or 2) then return rows end
    local from = {brain.style[kind]}
    for name, other in pairs(all) do if name ~= char and type(other) == "table" then table.insert(from, other[kind]) end end
    rows = {}
    for i = 1, arms or 1 do
        local n, sum = 0, 0
        for _, list in ipairs(from) do
            local row = list
            if arms then row = type(list) == "table" and list[i] end
            if type(row) == "table" and type(row[1]) == "number" then n += row[1]; sum += row[2] end
        end
        local keep = n > 2 and 2 / n or 1
        rows[i] = {n * keep, sum * keep}
    end
    if not arms then rows = rows[1] end
    all[char][kind] = rows; brainDirty = true
    return rows
end
-- Where every ability of a character belongs, from its known combos (wiki and recorded people): what comes before it, and
-- whether it opens. Gilgamesh: Rapid Fire goes after four M1s and never after an uptilt, Pinpoint Shot goes after the uptilt.
Skills.books = {}
function Skills.book(char)
    local book = Skills.books[char]
    if book then return book end
    book = {opens = {}, inside = {}, after = {}, routes = {}}
    Skills.books[char] = book
    local own = plain(char)
    if #own < 3 then return book end
    local function read(steps)
        for i, step in ipairs(steps) do
            local prev, m = steps[i - 1], 0
            if prev == "up" then for k = i - 2, 1, -1 do if steps[k] ~= "m" then break end; m += 1 end; if m >= 4 then prev = "fling" end end
            if #step > 3 and step ~= "down" then
                if steps[i + 1] == "m" then book.after[step .. ">m"] = true end
                if prev then book.inside[step] = true; book.after[prev .. ">" .. step] = true else book.opens[step] = true end
            end
        end
    end
    for _, route in ipairs(Facts.routes) do if plain(route.char):find(own, 1, true) then read(route.steps); table.insert(book.routes, {steps = route.steps, dmg = 0.35}) end end
    for _, route in ipairs(M.routes[char] or {}) do read(route.steps) end
    return book
end
-- Known to belong inside combos, but nowhere right after this step.
function Skills.wrong(char, prev, name)
    local book = char and Skills.book(char)
    return book ~= nil and book.inside[name] == true and not book.after[prev .. ">" .. name] and Skills.link(char, prev, name) == 0
end
-- Moves that kill below some health, through a guard as well (Meruem's Tail Flick and Coil). Landing Consumption raises it.
function Skills.kills(info, by, of)
    return info ~= nil and info.exec ~= nil and by ~= nil and of ~= nil and of.hp / math.max(of.hum.MaxHealth, 1) <= info.exec * (1 + (by.fed or 0))
end
-- An extender: thrown at somebody who is free it is wasted for the combo.
function Skills.saved(char, info)
    local book, name = char and Skills.book(char), plain(info.name or "")
    return book ~= nil and book.inside[name] == true and not book.opens[name] and not info.opener and not info.gb
end
-- How often `name` was seen to connect right after `prev` ("up", "down", "fling", "m" or an ability) with this character.
function Skills.link(char, prev, name)
    if prev and char and Skills.book(char).after[prev .. ">" .. plain(name or "")] then
        local rows = brain.links[char]
        local row = type(rows) == "table" and rows[prev .. ">" .. plain(name)]
        return type(row) == "table" and math.max(row[1], 1) or 1
    end
    local rows = prev and char and brain.links[char]
    local row = type(rows) == "table" and rows[prev .. ">" .. plain(name or "")]
    return type(row) == "table" and row[1] or 0
end
-- One unbroken combo of somebody on one victim. The best ones per character become routes, also other people's.
function Skills.step(by, victim, token, share, t, info)
    local run = by.run
    if not run or run.victim ~= victim or t - run.t > 1.4 then run = {victim = victim, steps = {}, dmg = 0}; by.run = run end
    local gap = t - (run.t or t)
    run.t, run.dmg = t, run.dmg + share
    if token and by.char then   -- links: what connected after what, and how much later. Learned from everybody who plays the character
        if type(brain.links[by.char]) ~= "table" then brain.links[by.char] = {} end
        if run.prev then
            local key = run.prev .. ">" .. token
            local row = brain.links[by.char][key]
            if type(row) ~= "table" then row = {0, 0}; brain.links[by.char][key] = row end
            row[1] = math.min(row[1] + 1, 50); row[2] += (gap - row[2]) / math.min(row[1], 10)
        end
        run.prev = token == "up" and by.chain >= CHAIN and "fling" or token
        run.from = token == "m" and "m" .. math.clamp(by.chain, 1, CHAIN) or run.prev
    end
    if token then   -- does this ability keep a combo going? Counted for everybody who uses it
        if run.last then run.last.follow[2] += 1; run.last = nil end
        if run.tech then run.tech.aimRow[2] += 1; run.tech.afterRow[2] += 1; run.tech = nil end   -- the combo went on: these choices work
        if info then
            info.follow = info.follow or {0, 0}
            -- only from close by: hits from 40 studs away say nothing about how well it extends
            if (by.root.Position - victim.root.Position).Magnitude < 20 or #run.steps > 1 then info.follow[1] += 1; run.last = info end
            if by.player == LP and M.cfg.Bot then
                run.tech = {info = info}
                for kind in pairs(Skills.techs) do run.tech[kind], run.tech[kind .. "Row"] = Skills.try(info, kind) end
            end
            if info.follow[1] > 40 then info.follow[1] *= 0.7; info.follow[2] *= 0.7 end
        end
    end
    if token and by.player == LP then   -- did my launch lead anywhere?
        local row = Skills.mine("up", by.char)
        if run.up then row[2] += 1; run.up = nil end
        local fifth = Skills.mine("fifth", by.char)
        if run.fifth then fifth[2] += 1; run.fifth = nil end
        if token == "up" and by.chain >= CHAIN then
            run.fifth = true; fifth[1] += 1
            if fifth[1] > 40 then fifth[1] *= 0.7; fifth[2] *= 0.7 end
        end
        if token == "up" then
            run.up = true; row[1] += 1
            if row[1] > 40 then row[1] *= 0.7; row[2] *= 0.7 end
        end
    end
    if token and #run.steps < 40 then
        table.insert(run.steps, token)
        if token == "m" then   -- characters with their own swings: a launch shows in where the victim goes
            local at, low = #run.steps, victim.z
            task.delay(0.3, function() if not M.closed and run.steps[at] == "m" and victim.z - low > 8 then run.steps[at] = "up" end end)
        end
    end
    if by.player == LP and run.dmg > (M.bestCombo or 0) then M.bestCombo = run.dmg end
    if token and by.char and run.dmg > 0.3 and #run.steps >= 4 then
        local list = brain.routes[by.char] or {}
        brain.routes[by.char] = list
        if run.row then run.row.steps, run.row.dmg = table.clone(run.steps), math.floor(run.dmg * 100) / 100
        else run.row = {steps = table.clone(run.steps), dmg = math.floor(run.dmg * 100) / 100}; table.insert(list, run.row) end
        table.sort(list, function(a, b) return a.dmg > b.dmg end)
        for i = #list, 7, -1 do list[i] = nil end
        brainDirty = true
    end
end
function Skills.saw(info, sit, dmg)
    local ctx = info.ctx
    if type(ctx) ~= "table" or #ctx ~= 16 then ctx = {}; for k = 1, 16 do ctx[k] = {0, 0, 0} end; info.ctx = ctx end
    local row = ctx[sit + 1]
    row[1] += 1; row[2] += dmg > 0.01 and 1 or 0; row[3] += dmg
    if row[1] > 60 then for k = 1, 3 do row[k] *= 0.8 end end   -- recent play counts more
end
-- The game announced my ability and took it back at once: it will not come out now, whatever its cooldown says (live 2027-01-01:
-- Pounce stood at 20 of 20 and was pressed 80 times in 15 s, with the enemy beside it). Each refusal doubles the wait.
Skills.no = {}
function Skills.refuse(f, name, fake)
    for _, slot in pairs(f.slots) do
        if slot.item.Name == name or slot.name == name then
            local row, now = Skills.no[slot.item.Name], clock()
            if not fake then Skills.no[slot.item.Name] = nil; return end
            if not row or now - row.t > 8 then row = {n = 0}; Skills.no[slot.item.Name] = row end
            row.n += 1; row.t = now
            row.till = now + math.min(0.35 * 2 ^ (row.n - 1), 4)
            return
        end
    end
end
function Skills.refused(slot, now)
    local row = slot and slot.item and Skills.no[slot.item.Name]
    return row ~= nil and now < row.till
end
-- Chance that this ability lands in this situation, and how many uses that is based on.
function Skills.chance(info, sit)
    local ctx, base = info.ctx, Skills.lands[sit + 1]
    if type(ctx) ~= "table" or #ctx ~= 16 then return base, 0 end
    local uses, hits, expected = 0, 0, 0
    for k = 1, 16 do uses += ctx[k][1]; hits += ctx[k][2]; expected += ctx[k][1] * Skills.lands[k] end
    -- better or worse than the average ability overall, then corrected by what happened in exactly this situation
    local prior = math.clamp(base * (hits + 2) / (expected + 2), 0.02, 0.97)
    local row = ctx[sit + 1]
    return (row[2] + prior * 4) / (row[1] + 4), uses
end

-- Fighters: one record per character, kept by events -----------------------------------------------------
-- Measured in recorded fights: a chain is five hits. Space makes hit 2-4 an uptilt (both rise 19 studs); in the air,
-- moving back makes a hit a downtilt and the fifth a slam; the fifth is otherwise an air kick or, on the ground, a launcher.
local LIGHTS = {["1461128166"] = "hit", ["1461128859"] = "hit", ["1461136273"] = "hit", ["1461136875"] = "hit", ["1730596371"] = "hit",
    ["1461137417"] = "last", ["1461157246"] = "last", ["1461145506"] = "up", ["1470472673"] = "up",
    ["1461277837"] = "down", ["1461127258"] = "down", ["1470447472"] = "down",
    ["123396863449599"] = "up", ["105201515215510"] = "down"}   -- Maka & Soul
-- Played by whoever is hit (recorded: 3000 times, always in the moment of the stun). They had been learned as swings, so everybody who
-- was hit seemed to swing back: the bot guarded in the middle of its own combos and its hit counter ran while it was being hit.
local HURT = {["1461139102"] = true, ["1461138523"] = true, ["1461142361"] = true, ["1461140455"] = true, ["1461091042"] = true, ["1461098537"] = true,
    ["1461265895"] = true, ["1461267662"] = true, ["13803706801"] = true, ["1464929675"] = true, ["8313753739"] = true, ["9954081742"] = true,
    ["1357408709"] = true, ["1461027506"] = true, ["1459444591"] = true}   -- the last three: run, guard, dash
if (brain.style.lights or 0) < 2 then   -- learned before that was known: start over
    brain.style.lights, brain.lights, brainDirty = 2, {}, true
    local seed = readJson(SEED_FILE)
    for _, id in ipairs(seed and type(seed.lights) == "table" and seed.lights or {}) do brain.lights[id] = 3 end
    for _, row in pairs(brain.chars) do if type(row) == "table" then row.m1base, row.m1ult = nil, nil end end
end
for id in pairs(HURT) do brain.lights[id] = nil end
for id, n in pairs(brain.lights) do if type(n) == "number" and n >= 3 and not LIGHTS[id] then LIGHTS[id] = "hit" end end
local fighters, me = {}, nil       -- model -> record; me = my record
-- Marks of the game that say what somebody cannot do, and the longest they were ever true (98 % of 6,000 recorded ones are shorter).
-- Some stay on for good: an awakening left NoAttack on Yuji for 20 s, and the bot stood in its ultimate with four ready abilities.
-- People attacked up to 12 times under such a mark. So a mark is believed until it is older than that, or something proves it wrong;
-- if it was true after all, the refused press backs off by itself.
Skills.trust = {NoAttack = 1.5, SkillDisables = 3.4, Action = 6, ip = 4, i = 4, FORCEFIELD = 3.2, hyper = 6, Superarmor = 3, NoDodge = 3.5, NoJump = 3, JumpPenalty = 3, Slow = 4, Counter = 3}
function Skills.doubt(f, name, why)
    local n = f.flags[name]
    if not n then return end
    f.stale[name] = (f.stale[name] or 0) + n
    f.flags[name] = nil
    M.doubted = (M.doubted or 0) + 1
    if f == me or why ~= "old" then Log.info(string.format("mark %s on %s ignored (%s)", name, tostring(f.char), why)) end
end
function Skills.sweep(now)
    for _, f in pairs(fighters) do
        for name, most in pairs(Skills.trust) do
            if f.flags[name] and now - (f.since[name] or now) > most then Skills.doubt(f, name, "old") end
        end
    end
end
-- He does what the mark forbids, or is hurt although it protects him.
function Skills.disprove(f, now, names, least)
    for _, name in ipairs(names) do
        if f.flags[name] and now - (f.since[name] or now) > least then Skills.doubt(f, name, "disproved") end
    end
end
local damageQueue, casts = {}, {}
local stunBase
local stunSeen = {}
local memory = {}                  -- UserId -> {habits, human}: this session only, never saved with an id

local function habitsFor(char)
    local known = brain.chars[char] and brain.chars[char].habits
    return type(known) == "table" and #known == N_PAT and table.clone(known) or table.clone(PAT0)
end

-- One button, several moves. The game picks in this order (0018:3227-3300): in the air, space held, attack variant,
-- stunned, running, blocking, moving, standing still, plain.
local VARS = {AirVar = "air", SpaceVar = "space", EvasiveVariant = "evasive", RunVar = "run", BlockVar = "block", MoveVar = "move", NeutralVar = "still"}
local function readVersions(config, base, char)
    local list = {}
    for name, stance in pairs(VARS) do
        local value = config:FindFirstChild(name)
        if value and value:IsA("StringValue") and value.Value ~= "" then
            local info = value.Value == base.name and base or moveInfo(value.Value, char)
            info.gb = info.gb or Tags:HasTag(value, "Guardbreaks")
            info.char = info.char or char
            list[stance] = info
            base.vars = base.vars or {}
            base.vars[stance] = value.Value
            if stance == "air" then base.air = value.Value end
        end
    end
    return list
end
-- The move this button gives right now, and how to stand to get it.
local STANCES = {"space", "run", "move", "still"}
local worth
local function version(slot, air, free)
    local v = slot.versions
    if air then return v.air or slot.info, "air" end
    local best, stance = v.move or v.run or slot.info, v.move and "move" or v.run and "run" or "plain"
    if free then
        for _, name in ipairs(STANCES) do
            if v[name] and worth(v[name]) > worth(best) then best, stance = v[name], name end
        end
    end
    return best, stance
end
function worth(info) return ((info.dmg or 0.07) + (info.gb and 0.03 or 0)) / (0.35 + (info.delay or 0.35)) end

local function readMoves(f)
    local list = {}
    local pack = f.player and f.player:FindFirstChild("Backpack")
    if pack then
        -- the game's own rule (0018:3478-3512): a move with a Slot mark gets that button, the others fill the free buttons in order.
        -- Many characters (Shanks, Yoruichi, Zoro) have no marks at all.
        local items, slotOf, taken = pack:GetChildren(), {}, {}
        for pass = 1, 2 do
            for _, item in ipairs(items) do
                local config = item:IsA("Configuration") and not slotOf[item] and item:FindFirstChild(".Config")
                if config or pass == 2 and item:IsA("Configuration") and not slotOf[item] then
                    for slot = 1, 5 do
                        if pass == 1 and config:FindFirstChild("Slot" .. slot) or pass == 2 and not taken[slot] then
                            slotOf[item], taken[slot] = slot, true; break
                        end
                    end
                end
            end
        end
        for _, item in ipairs(items) do
            local config = slotOf[item] and item:FindFirstChild(".Config")
            if config then
                for slot = 1, 5 do
                    if slotOf[item] == slot then
                        local alias = config:FindFirstChild("NewName")
                        -- the button's move right now: weapons and stages rename it (Toji: Worm, Sudden Attack, Decimate, Quick Work)
                        local form = alias and alias:IsA("StringValue") and alias.Value ~= "" and alias.Value or item.Name
                        local info = moveInfo(form, f.char)
                        info.char = f.char or info.char
                        if info.told ~= info.char then Facts.apply(info) end   -- the same name belongs to somebody else's move too
                        info.gb = info.gb or Tags:HasTag(item, "Guardbreaks")
                        info.evasive = config:FindFirstChild("EvasiveVariant") ~= nil or info.escapes == true or (type(info.esc) == "table" and info.esc[2] > 0)
                        info.name = form
                        info.double = config:FindFirstChild("DoubleTap") ~= nil or nil   -- the game's own mark: its button does something again while it runs
                        list[slot] = {item = item, name = form, alias = alias and alias:IsA("StringValue") and alias or nil, form = alias and alias:IsA("StringValue") and alias.Value, info = info, versions = readVersions(config, info, f.char), cd = item:GetAttribute("COOLDOWN") or 20}
                    end
                end
            end
        end
    end
    f.slots, f.slotsDirty = list, false
    if f.char and next(list) then
        local names = {}
        for slot = 1, 5 do if list[slot] then table.insert(names, list[slot].name) end end
        if #names >= 3 then
            local entry = brain.chars[f.char] or {}
            brain.chars[f.char] = entry
            if f.mode then
                if table.concat(names) ~= table.concat(entry.moves or {}) then entry.ult = names end
            elseif not entry.moves or f.fresh then entry.moves = names end
        end
    end
end

local function dropFighter(model)
    local f = fighters[model]
    if not f then return end
    for _, c in ipairs(f.conns) do c:Disconnect() end
    fighters[model] = nil
    if me == f then me = nil end
end

local fighterOf
-- The fight recorder: ten rows a second of everybody in the match, every event in between, and for the bot what it did, why, and
-- what it saw coming. Local file only, players are P1, P2, ...; tools/fights.py reads it.
local Rec = {buf = {}, alias = {}, n = 0, bytes = 0}
M.rec = Rec
local function round2(v) return math.floor(v * 100 + 0.5) / 100 end
function Rec.name(f)
    if f.player == LP then return "BOT" end
    local id = f.player.UserId
    if not Rec.alias[id] then
        Rec.n += 1; Rec.alias[id] = "P" .. Rec.n
        Rec.who = Rec.who or {}
        table.insert(Rec.who, {id = id, p = Rec.alias[id], name = f.player.Name, shown = f.player.DisplayName})
    end
    return Rec.alias[id]
end
function Rec.ev(f, kind, value)
    if not (CFG.Record and f.player) then return end
    local list = f.ev
    if not list then list = {}; f.ev = list end
    if #list < 60 then list[#list + 1] = {round2(clock()), kind, value} end
end
function Rec.flush()
    if #Rec.buf == 0 or type(appendfile) ~= "function" then Rec.buf = {}; return end
    local text = table.concat(Rec.buf, "\n") .. "\n"
    Rec.buf = {}
    if not Rec.file or Rec.bytes > 30e6 then
        Rec.file, Rec.bytes = "logs/aba_fight_" .. os.time() .. ".jsonl", 0
        pcall(writefile, Rec.file, "")
        pcall(function()   -- the newest forty stay; tools/fights.py keep moves them to the training archive
            local old = {}
            for _, path in ipairs(listfiles("logs")) do local at = path:match("aba_fight_(%d+)%.jsonl$"); if at then table.insert(old, {tonumber(at), path}) end end
            table.sort(old, function(a, b) return a[1] > b[1] end)
            for i = 41, #old do delfile(old[i][2]) end
        end)
    end
    Rec.bytes += #text
    pcall(appendfile, Rec.file, text)
    -- who P1 is, beside the recordings and never in them: tools/fights.py people learns more from some and nothing from others
    if Rec.who and (Rec.told ~= Rec.file or Rec.whoN ~= #Rec.who) then
        Rec.told, Rec.whoN = Rec.file, #Rec.who
        local ok, line = pcall(Http.JSONEncode, Http, {file = Rec.file:match("[^/]+$"), who = Rec.who})
        if ok then pcall(function() if isfile("logs/aba_names.jsonl") then appendfile("logs/aba_names.jsonl", line .. "\n") else writefile("logs/aba_names.jsonl", line .. "\n") end end) end
    end
end
function Rec.step(now, bot, threat)
    if not CFG.Record then return end
    local row, others = {}, 0
    for _, f in pairs(fighters) do
        if f.player and f.root.Parent and (f.flags.Loaded or Tags:HasTag(f.model, "Loaded")) then
            local pos, look, vel, cds = f.root.Position, f.root.CFrame.LookVector, f.root.AssemblyLinearVelocity, {}
            for _, slot in pairs(f.slots) do cds[slot.name] = round2(slot.cd) end
            local guard = f.model:FindFirstChild("Blocking")
            local one = {p = Rec.name(f), ch = f.char, x = round2(pos.X), y = round2(pos.Y), z = round2(pos.Z), lx = round2(look.X), lz = round2(look.Z), vx = round2(vel.X), vz = round2(vel.Z),
                hp = round2(f.hp), mx = f.hum.MaxHealth, q = f.charge and round2(f.charge.Value), k = f.skill, b = guard ~= nil and guard.Value, cd = cds, ev = f.ev or {}, st = round2(math.max(f.stun - now, 0)), c = f.chain}
            f.ev = nil
            if f == me then
                one.on, one.v = bot.on, BUILD_VERSION
                if bot.on then
                    one.os = Skills.open.leads()
                    if one.os then one.nr = Skills.open.near end
                    if Skills.open.fresh then
                        Skills.open.fresh = nil; one.op = Skills.open.pick; one.ox = {}
                        for i = 1, 36 do one.ox[i] = math.floor(Skills.open.x[i] * 1000 + 0.5) / 1000 end
                    end
                    one.rs, one.jd = Skills.respond.on, not Skills.unjudged
                    one.cmd, one.why, one.pl = bot.cmd, bot.why, M.planned and round2(M.planned)
                    one.tg = bot.lock and bot.lock.player and Rec.name(bot.lock) or nil
                    local t = threat(now, 0)
                    if t then one.th = {t.by.player and Rec.name(t.by) or "?", t.by.skill or t.by.past and t.by.past.name or "M1", round2(t.lands - now), t.gb == true} end
                end
            else others += 1 end
            table.insert(row, one)
        end
    end
    if others == 0 then return end
    local helpers
    for _, f in pairs(fighters) do   -- summoned: name, where, health, what it casts, whether it is mine
        if not f.player and f.root.Parent and f.hp > 0 and Skills.minion(f) then
            local pos = f.root.Position
            helpers = helpers or {}
            if #helpers < 12 then table.insert(helpers, {n = f.model.Name, x = round2(pos.X), y = round2(pos.Y), z = round2(pos.Z), hp = round2(f.hp), k = f.skill, own = f.mine or nil, sw = round2(math.min(now - f.swing, 9))}) end
        end
    end
    for _, h in pairs(Skills.hazard.list) do
        if h.dist and h.dist < 45 and h.root.Parent and (h.body or h.dist < 16 and now - h.born > 0.4) then
            local pos = h.root.Position
            helpers = helpers or {}
            if #helpers < 16 then table.insert(helpers, {n = h.name, x = round2(pos.X), y = round2(pos.Y), z = round2(pos.Z), b = h.body or nil, d = Skills.hazard.danger(h) or nil, at = h.inst.Parent.Name}) end
        end
    end
    local ok, line = pcall(Http.JSONEncode, Http, {t = round2(now), f = row, s = helpers})
    if ok then table.insert(Rec.buf, line) end
    if #Rec.buf >= 50 then Rec.flush() end
end
-- The kit recorder: the server keeps the code of every ability to itself, so what it does is written down from the outside, for
-- every character anybody plays: marks and settings, animations, what it throws and how fast, states on both sides, how far it
-- carries its user, every hit. aba_kits/<character>.json, eight uses per ability; tools/fights.py kit reads it.
local Kits = {live = {}, files = {}, dirty = {}}
M.kits = Kits
function Kits.file(char)
    local key = plain(char)
    if not Kits.files[key] then Kits.files[key] = readJson("aba_kits/" .. key .. ".json") or {char = char, moves = {}, build = BUILD_VERSION} end
    return Kits.files[key], key
end
function Kits.start(f, name, info, item)
    if not (CFG.Record and f.char and f.player) then return end
    local file, key = Kits.file(f.char)
    local shown = info.name or name
    local move = file.moves[shown]
    if not move then move = {button = name, uses = {}, n = 0}; file.moves[shown] = move end
    if item and not move.marks then
        local ok, marks = pcall(Tags.GetTags, Tags, item)
        move.marks, move.settings, move.inside = ok and marks or {}, {}, {}
        for k, v in pairs(item:GetAttributes()) do move.settings[k] = tostring(v) end
        for _, c in ipairs(item:GetDescendants()) do if #move.inside < 40 then table.insert(move.inside, c.ClassName .. " " .. c.Name .. (c:IsA("ValueBase") and "=" .. tostring(c.Value) or "")) end end
    end
    move.n += 1
    if #move.uses >= 8 and move.n % 10 ~= 0 then return end
    local use = {air = f.z > 2, ult = f.mode or nil, anims = {}, thrown = {}, own = {}, his = {}, hits = {}, far = 0}
    if #move.uses >= 8 then table.remove(move.uses, 1) end
    table.insert(move.uses, use)
    Kits.live[f] = {use = use, t = clock(), from = f.root.Position, key = key, thrown = 0}
    Kits.dirty[key] = true
end
function Kits.ev(f, list, value)
    local one = Kits.live[f]
    if one and #one.use[list] < 24 then table.insert(one.use[list], {round2(clock() - one.t), value}) end
end
function Kits.step(now)
    for f, one in pairs(Kits.live) do
        if not f.root.Parent or now - one.t > 4 then Kits.live[f] = nil
        else one.use.far = math.max(one.use.far, round2((f.root.Position - one.from).Magnitude)) end
    end
end
function Kits.throw(part)
    local best, near = nil, 60
    local now = clock()
    if not next(Kits.live) then return end
    task.defer(function()
        local at = part:IsA("BasePart") and part.Position or part:IsA("Model") and part:GetPivot().Position
        if not at then return end
        for f, one in pairs(Kits.live) do
            local d = f.root.Parent and (f.root.Position - at).Magnitude or 99
            if d < near then best, near = one, d end
        end
        if not best or best.thrown >= 40 then return end
        best.thrown += 1
        for _, row in ipairs(best.use.thrown) do if row.name == part.Name then row.n += 1; row.last = round2(now - best.t); return end end
        if #best.use.thrown >= 8 then return end
        local row = {name = part.Name, n = 1, t = round2(now - best.t), away = round2(near), size = part:IsA("BasePart") and round2(part.Size.Magnitude) or nil}
        table.insert(best.use.thrown, row)
        task.wait(0.12)
        if part.Parent then row.speed = round2(((part:IsA("BasePart") and part.Position or part:GetPivot().Position) - at).Magnitude / (clock() - now)) end
    end)
end
function Kits.save()
    for key in pairs(Kits.dirty) do
        Kits.dirty[key] = nil
        pcall(function()
            if type(makefolder) == "function" and not (type(isfolder) == "function" and isfolder("aba_kits")) then makefolder("aba_kits") end
            writefile("aba_kits/" .. key .. ".json", Http:JSONEncode(Kits.files[key]))
        end)
    end
end
local function addFighter(model)
    if fighters[model] or not model:IsA("Model") then return end
    local hum, root = model:FindFirstChildOfClass("Humanoid"), model:FindFirstChild("HumanoidRootPart")
    if not (hum and root) then return end
    local player = Players:GetPlayerFromCharacter(model)
    local now = clock()
    local f = {model = model, hum = hum, root = root, player = player, char = model:GetAttribute("LastLoadedChar"), born = now, fresh = true,
        flags = {}, stale = {}, since = {}, conns = {}, slots = {}, slotsDirty = true, hp = hum.Health, swing = -9, dash = -9, stun = -9, hurt = -9, modeT = -9,
        chain = 0, combo = 0, comboT = -9, upT = -9, swingKind = "hit", z = 0, lastAnim = nil, animT = -9, skill = nil, skillT = 0, skillInfo = nil}
    fighters[model] = f
    if player == LP then me = f end
    local id = player and player.UserId
    if id then
        memory[id] = memory[id] or {}
        if memory[id].char ~= f.char then memory[id] = {char = f.char} end
        f.memory = memory[id]
        f.memory.habits = f.memory.habits or habitsFor(f.char)
    end
    f.habits = f.memory and f.memory.habits or table.clone(PAT0)
    local function on(signal, fn) table.insert(f.conns, signal:Connect(fn)) end
    local function flag(child, delta)
        local name = child.Name
        if delta > 0 and not f.flags[name] then f.since[name] = clock() end
        if delta < 0 and not f.flags[name] and f.stale[name] then f.stale[name] = f.stale[name] > 1 and f.stale[name] - 1 or nil end
        f.flags[name] = math.max(0, (f.flags[name] or 0) + delta)
        if f.flags[name] == 0 then f.flags[name] = nil end
        if name == "Dodging" and delta > 0 then f.dash = clock() elseif name == "Action" and delta > 0 then f.acted = clock() end
        -- the game's own mark after the fifth hit: right even for characters that swing without an animation
        if name == "NoAttack" and delta > 0 and not f.flags.UsingSkill and clock() - f.skillT > 1 and clock() - f.swing < 0.9 then
            f.chain, f.swing = CHAIN, math.max(f.swing, clock() - M1_LAND)
        end
        -- abilities that answer a hit show it on their owner for as long as it works: Toji's Knife 1.1 s, his Chain 2 s, for everybody
        if name == "Counter" and f.skillInfo and clock() - f.skillT < 4 then
            if delta > 0 then f.counterT = clock(); f.skillInfo.window = f.skillInfo.window or 0.8; brainDirty = true
            elseif f.counterT and clock() - f.counterT > 0.6 then learn(f.skillInfo, "window", clock() - f.counterT, 0.4); f.counterT = nil end
        end
        -- grabbed: "Action" on somebody who uses nothing himself. That is the moment to get away before, the damage comes much later
        -- (Toji's Throw: grabs after 0.34 s, hurts after 0.84 s)
        if name == "Action" and delta > 0 and not f.flags.UsingSkill and clock() - (f.skillT or -9) > 1.5 then
            for i = #casts, 1, -1 do
                local c = casts[i]
                local since = clock() - c.t
                if c.f ~= f and not c.stop and not c.grabbed and since > 0.1 and since < 2.5 and c.f.flags.Action and c.f.root.Parent and (c.f.root.Position - root.Position).Magnitude < 14 then
                    c.grabbed = true; learn(c.info, "grab", since, c.info.grab and 0.3 or 1); break
                end
            end
        end
        if name ~= "UsingSkill" then
            Kits.ev(f, "own", (delta > 0 and "+" or "-") .. name)
            for user, one in pairs(Kits.live) do if user ~= f and one.victim == f then Kits.ev(user, "his", (delta > 0 and "+" or "-") .. name) end end
        end
        Rec.ev(f, delta > 0 and "+" or "-", name .. (child:IsA("ValueBase") and "=" .. tostring(child.Value):sub(1, 40) or ""))
        if name == "UsingSkill" then
            if delta > 0 and child:IsA("StringValue") then
                local info = moveInfo(child.Value, f.char)
                -- a variant may be announced under the button's own name
                for _, slot in pairs(f.slots) do
                    if slot.item.Name == child.Value and slot.name ~= child.Value then info = slot.info end
                    if slot.info == info and slot.versions.air and f.z > 2 then info = slot.versions.air end
                end
                f.skill, f.skillT, f.skillInfo = child.Value, clock(), info
                Skills.disprove(f, clock(), {"NoAttack", "SkillDisables"}, 0.6)
                -- An ability does not start a new M1 string, only a second without an M1 does. Seen in the order of Maka's swing animations:
                -- up to 0.7 s after the last one the count went on 23 of 23 times with an ability between, after 1.3 s 9 of 253.
                if f.chain >= CHAIN then f.chain = 0 end
                local item
                for _, slot in pairs(f.slots) do if slot.item.Name == child.Value then item = slot.item end end
                Kits.start(f, child.Value, info, item)
                info.uses = (info.uses or 0) + 1
                if f == me then M.skills += 1; Skills.idle[info] = 0 end
                local cast = {f = f, info = info, t = f.skillT, hp = f.hp, dmg = 0, at = root.Position}
                local near, best = nil, 100
                for _, o in pairs(fighters) do
                    if o ~= f and o.hp > 0 and (o.flags.Loaded or not o.player) then
                        local d = (o.root.Position - root.Position).Magnitude
                        if d < best then near, best = o, d end
                    end
                end
                if near then
                    local t, guard = f.skillT, near.model:FindFirstChild("Blocking")
                    cast.far, cast.held, cast.near = best, t < near.stun, near
                    cast.sit = situation(best, t < near.stun, near.skill ~= nil or t - near.swing < 0.35, guard ~= nil and guard.Value)
                end
                table.insert(casts, cast)
            elseif delta < 0 then
                -- pressed while it cannot come out: announced and gone in the same moment, without "Action" (22 % of recorded casts)
                local fake = f.skillInfo ~= nil and clock() - f.skillT < 0.1 and not (f.acted and f.acted >= f.skillT)
                if fake then f.past, f.fakes = nil, (f.fakes or 0) + 1; f.skillInfo.uses = math.max(0, (f.skillInfo.uses or 1) - 1); M.fakes = (M.fakes or 0) + 1
                else f.past, f.pastT = f.skillInfo, f.skillT end   -- what it threw is still flying
                if f == me then Skills.refuse(f, f.skill, fake) end
                if not fake then f.castT = clock() end
                f.skill, f.skillInfo = nil, nil
                for i = #casts, 1, -1 do if casts[i].f == f and not casts[i].stop then casts[i].stop = clock(); if fake then table.remove(casts, i) end; break end end
            end
        end
    end
    for _, child in ipairs(model:GetChildren()) do if not child:IsA("BasePart") then flag(child, 1) end end
    on(model.ChildAdded, function(child)
        if not child:IsA("BasePart") then flag(child, 1) end
        if child:IsA("Model") then task.defer(function() if child.Parent and Skills.hazard.body(child) then Skills.hazard.add(child, f) end end) end
    end)
    on(model.ChildRemoved, function(child) if not child:IsA("BasePart") then flag(child, -1) end end)
    on(hum.AnimationPlayed, function(track)
        local t = clock()
        if t - f.born < 3 then return end   -- a new character preloads every animation
        local anim = track.Animation and track.Animation.AnimationId:match("%d+")
        if not anim then return end
        Rec.ev(f, "A", anim .. ":" .. track.Priority.Name)
        if Kits.live[f] and track.Priority ~= Enum.AnimationPriority.Core then Kits.ev(f, "anims", anim .. " " .. round2(track.Length or 0) .. "s") end
        -- remembered for the hit counter below: many characters swing with animations of their own
        local own = model:FindFirstChild("Anims")
        local idle = false
        for _, a in ipairs(own and own:GetChildren() or {}) do if a:IsA("Animation") and a.AnimationId:find(anim, 1, true) then idle = true end end
        if not idle and not HURT[anim] and t > f.stun and t - f.hurt > 0.3 and track.Priority ~= Enum.AnimationPriority.Core and track.Priority ~= Enum.AnimationPriority.Idle then
            f.recent = f.recent or {}
            table.insert(f.recent, {anim, t})
            if #f.recent > 5 then table.remove(f.recent, 1) end
        end
        if LIGHTS[anim] then
            f.chain = (t - f.swing > 1 or f.chain >= CHAIN) and 1 or f.chain + 1
            f.swing, f.swingKind = t, LIGHTS[anim]
            Skills.disprove(f, t, {"NoAttack"}, 0.6)
            if f == me and M.cfg.Bot and (f.swingKind == "hit" or f.swingKind == "last" and M.lastSwing == "up") then f.swingKind = M.lastSwing or "hit" end   -- own animations do not tell
            if f.swingKind == "up" then f.upT = t end
        elseif track.Priority == Enum.AnimationPriority.Action then f.lastAnim, f.animT = anim, t end
    end)
    on(hum.HealthChanged, function(hp)
        local old = f.hp
        f.hp = hp
        if CFG.Record and hp < old then
            local last = model:FindFirstChild("LastHit")
            local by = last and fighterOf(last.Value)
            Rec.ev(f, "L", by and by.player and Rec.name(by) or "?")
        end
        Rec.ev(f, "H", round2(hp))
        if hp < old then table.insert(damageQueue, {f = f, amount = old - hp, t = clock(), dead = hp <= 0})
        elseif old > 0 and hum.MaxHealth > 0 and (hp - old) / hum.MaxHealth > 0.05
            and (f.modeStart and clock() - f.modeStart < 1.5 or hp > hum.MaxHealth * 0.99 and hp - old > hum.MaxHealth * 0.25) then   -- an awakening fills the bar, no ability did that
            local entry = f.char and brain.chars[f.char]
            if entry then learn(entry, "modeHeal", (hp - old) / hum.MaxHealth, 0.3) end
        elseif f.skillInfo and old > 0 and hum.MaxHealth > 0 then
            local gain = (hp - old) / hum.MaxHealth
            if gain > 0.02 and gain < 0.6 then learn(f.skillInfo, "heal", gain, 0.3) end
        end
    end)
    -- The game counts every M1 that lands: the proof that somebody swung, whatever it looked like.
    on(model:GetAttributeChangedSignal("M1sTaken"), function()
        local t, last = clock(), model:FindFirstChild("LastHit")
        local by = last and fighterOf(last.Value)
        if not by or by == f or by.skill and t - by.skillT < 0.3 then return end
        by.m1Landed = t
        if t - by.swing < 0.42 then return end
        if by == me and me.char then Skills.silent[me.char] = (Skills.silent[me.char] or 0) + 1 end
        by.chain = (t - 0.2 - by.swing > 1 or by.chain >= CHAIN) and 1 or by.chain + 1
        by.swing, by.swingKind = t - 0.2, by == me and M.lastSwing or "hit"
        if by.swingKind == "up" then by.upT = t end
        for i = #(by.recent or {}), 1, -1 do
            local one = by.recent[i]
            if t - one[2] > 0.08 and t - one[2] < 0.4 then
                local n = (brain.lights[one[1]] or 0) + 1
                brain.lights[one[1]] = n; brainDirty = true
                if n >= 3 and not LIGHTS[one[1]] then LIGHTS[one[1]] = "hit" end
                break
            end
        end
    end)
    on(model:GetAttributeChangedSignal("ComboStunEndsAt"), function()
        local value = model:GetAttribute("ComboStunEndsAt")
        if type(value) ~= "number" then return end
        -- the value runs on a clock with a fixed offset: a plain M1's stun, by far the most common, is the yardstick
        local rel = value - workspace:GetServerTimeNow()
        local step = math.floor(rel * 20 + 0.5)
        stunSeen[step] = (stunSeen[step] or 0) + 1
        if not stunBase or stunSeen[step] > (stunSeen[math.floor(stunBase * 20 + 0.5)] or 0) then stunBase = rel end
        f.stunLen = math.clamp(STUN + rel - stunBase, 0.1, 3)
        f.stun = clock() + f.stunLen
        Rec.ev(f, "S", round2(rel))
        Skills.caught(f, clock())
        if f.stunLen > 1.2 then   -- a stun without damage (Maka's Witch Hunt, 1.7 s): the combo goes on, though nothing was hit
            for i = #casts, 1, -1 do
                local c = casts[i]
                if c.f ~= f and c.info.hold and clock() - c.t < 0.3 then
                    f.stun = clock() + math.max(f.stunLen, c.info.hold)
                    Skills.step(c.f, f, plain(c.info.name or ""), 0, clock(), c.info); M.holds = (M.holds or 0) + 1; break
                end
            end
        end
    end)
    on(model:GetAttributeChangedSignal("LastLoadedChar"), function()
        f.char = model:GetAttribute("LastLoadedChar"); f.slotsDirty = true
        if f.memory then f.memory.char = f.char end
    end)
    if player then
        local guard = model:FindFirstChild("Blocking")
        if guard then on(guard:GetPropertyChangedSignal("Value"), function() Rec.ev(f, "B", guard.Value) end) end
        local pack, charge = player:FindFirstChild("Backpack"), player:FindFirstChild("Charge")
        if pack then
            on(pack.DescendantAdded, function() f.slotsDirty = true end)
            on(pack.ChildRemoved, function() f.slotsDirty = true end)
        end
        if charge then
            f.charge, f.chargeValue = charge, charge.Value
            on(charge.Changed, function(value)
                -- the gauge only falls slowly while awakened
                if value < f.chargeValue and f.chargeValue - value < 3 then
                    local t = clock()
                    if t - f.modeT > 1 then f.modeStart, f.modeFrom = t, f.chargeValue end
                    f.modeT = t
                    local entry = f.char and brain.chars[f.char]
                    if entry and f.modeFrom and t - f.modeStart > 5 then
                        entry.modeLen = math.floor(charge.MaxValue * (t - f.modeStart) / math.max(f.modeFrom - value, 1) + 0.5)
                    end
                end
                f.chargeValue = value
            end)
        end
    end
end

function fighterOf(value)
    if typeof(value) ~= "Instance" then return nil end
    if value:IsA("Player") then value = value.Character end
    return value and fighters[value]
end
local function gap(a, b) return (a.root.Position - b.root.Position).Magnitude end
local function alive(f) return f.hp > 0 and f.root.Parent ~= nil and not f.flags.KO end
local function blocking(f) local b = f.model:FindFirstChild("Blocking"); return b ~= nil and b.Value == true end
local function gauge(f) return f.charge and f.charge.MaxValue > 0 and math.clamp(f.charge.Value / f.charge.MaxValue, 0, 1) or 0 end
local function immune(f) return (f.flags.ip or f.flags.i or f.flags.FORCEFIELD) ~= nil end
local function armored(f) return (f.flags.Superarmor or f.flags.hyper) ~= nil end
local function casting(f, now) return f.skill ~= nil and (f.flags.Action ~= nil or now - f.skillT < 0.4) end

-- Same rules as the game's own GetTarget: no markers, dead, team mates, or people still in the menu.
local function hostile(f)
    if f == me or not alive(f) or f.flags.NoTarg or Tags:HasTag(f.model, "FRIENDLYDUMMY") then return false end
    if f.player then
        if LP.Team and f.player.Team == LP.Team and LP.Team.Name ~= ".AFK" then return false end
        return f.flags.Loaded ~= nil or Tags:HasTag(f.model, "Loaded")
    end
    return true
end

-- Learning from everything visible -------------------------------------------------------------------------
local dealt, taken, lastDealt = 0, 0, -9
local attack                 -- my last swing or skill, judged hit or miss for the habit numbers
local fight = {}             -- numbers of the running fight

local function endFight(foe, won)
    if not (me and foe and foe.player) then return end
    if (fight.dealt or 0) < 0.01 and (fight.taken or 0) < 0.01 then return end   -- one death can be reported more than once
    table.insert(brain.fights, {me = me.char, foe = foe.char, won = won, bot = CFG.Bot, v = M.policy and M.policy.version or 0,
        dealt = math.floor((fight.dealt or 0) * 100) / 100, taken = math.floor((fight.taken or 0) * 100) / 100, t = os.time()})
    if #brain.fights > 500 then table.remove(brain.fights, 1) end
    if won then brain.won += 1 else brain.lost += 1 end
    local last = brain.fights[#brain.fights]
    if CFG.Bot and last.dealt + last.taken > 0.3 then Skills.restyle(last.dealt / (last.dealt + last.taken)) end
    fight = {}; brainDirty = true
    local scene = Skills.hazard
    if CFG.Record and scene then scene.flush(); Log.info(string.format("scene: %d things written, %d missed, %.2f ms per tenth of a second", scene.lines, scene.lost, scene.cost * 1000)) end
    Log.info(string.format("judge %s, respond %s, %d observations, dealt %.2f taken %.2f", Skills.unjudged and "off" or "on", Skills.respond.on and "on" or "off", Skills.respond.n, last.dealt, last.taken))
    Skills.unjudged = math.random() < 0.5
    Skills.open.on = math.random() < 0.67   -- every third life by the old rules, to compare (respond.py --live)
    Skills.open.near = math.random() < 0.5
    Skills.respond.on = math.random() < 0.5   -- every other life without it: simulated it costs 1.4 %, recorded people say it gains; only the real game can tell (respond.py --live)
    local unused = {}
    for _, slot in pairs(me.slots) do
        local t = Skills.idle[slot.info]
        if t and t > 10 then table.insert(unused, string.format("%s ready %.0f s", tostring(slot.info.name), t)); Skills.idle[slot.info] = 0 end
    end
    if CFG.Bot and #unused > 0 then
        local marks = {}
        for name in pairs(Skills.trust) do if me.flags[name] then table.insert(marks, name) end end
        Log.info("weak spot, never pressed: " .. table.concat(unused, ", ") .. " as " .. tostring(me.char) .. ", marks " .. table.concat(marks, " "))
    end
    if CFG.Bot and M.skills_ and M.skills_.adapt then
        local own, best = M.skills_.adapt.own[tostring(foe.player.UserId)] or {}, {}
        for key, rows in pairs(own) do
            local arm, top, n = nil, -math.huge, 0
            for name, row in pairs(rows) do n += row[1]; if row[2] > top then arm, top = name, row[2] end end
            table.insert(best, {n, string.format("%s=%s %+.2f", key, tostring(arm), top)})
        end
        table.sort(best, function(a, b) return a[1] > b[1] end)
        local text = {}
        for i = 1, math.min(6, #best) do text[i] = best[i][2] end
        Log.info("adapted " .. tostring(M.adapted or 0) .. " times: " .. table.concat(text, ", "))
    end
    Log.info(string.format("fight %s: %s against %s, bot=%s, total %d-%d, dealt %.2f taken %.2f, skills %d (%d hit) uptilts %d slams %d air hits %d, best combo %d%%, opener %d guard %d", won and "won" or "lost", tostring(me.char), tostring(foe.char), tostring(CFG.Bot), brain.won, brain.lost, last.dealt, last.taken, M.skills, M.skillHits, M.uptilts, M.slams, M.airHits, math.floor((M.bestCombo or 0) * 100), Skills.now.opener, Skills.now.cover))
end

-- How far a character's M1 reaches. Gilgamesh's and Gaara's fly and follow the enemy; Kirito's reach 25 studs awakened (recorded); learned for everybody from where M1s land. {share of far hits, usual far distance, my far tries, landed}
Skills.shooters = {gilgamesh = true, gaara = true}
Skills.floats = {gilgamesh = true}
function Skills.m1row(f)
    local entry = f.char and brain.chars[f.char]
    if not entry then return nil end
    local key = f.mode and "m1ult" or "m1base"
    if type(entry[key]) ~= "table" or #entry[key] ~= 4 then entry[key] = {Skills.shooters[plain(f.char)] and 0.6 or 0, 26, 0, 0} end
    return entry[key]
end
function Skills.m1reach(f)
    local row = Skills.m1row(f)
    if not row then return 8 end
    if row[1] < 0.15 and not Skills.shooters[plain(f.char)] then return 8 end   -- hits of abilities were counted as shots: Maka swung at the air from 24 studs
    if row[3] >= 8 then if row[4] / row[3] < 0.12 then return 8 end   -- my own shots settle it
    elseif row[1] < 0.3 and not Skills.shooters[plain(f.char)] then return 8 end
    return math.clamp(row[2], 12, 40)
end
local Adapt = {own = {}, open = {}}   -- learning inside the fight, below
-- A pull stuns without hurting (Erasure, Universal Pull, Shishi Sonson). Only damage used to count as a hit, so the bot believed
-- they reach 10 studs and come whenever, and dropped its guard in front of them. Called for every new stun.
function Skills.caught(f, now)
    local fresh = now - (f.caughtAt or -9) > 0.7
    f.caughtAt = now + math.max(0, f.stun - now)
    if not fresh or now - (f.hurt or -9) < 0.5 then return end
    local cast, count = nil, 0
    for _, c in ipairs(casts) do
        if c.f ~= f and c.near == f and not c.held and now - c.t < 1.6 and (not c.stop or now - c.stop < 0.6) then cast, count = c, count + 1 end
    end
    if count ~= 1 or cast.first or now - cast.t < 0.08 or now - cast.f.swing < 0.5 then return end
    task.delay(0.12, function()   -- the damage of an ordinary hit arrives a moment after its stun
        if cast.first or f.hurt and f.hurt > now - 0.1 or not f.root.Parent then return end
        cast.first, cast.y, cast.top, cast.high = now - cast.t, f.root.Position.Y, f.root.Position.Y, f.z > 9
        cast.reach, cast.victim, cast.catch = cast.far, f, true
        M.catches = (M.catches or 0) + 1
    end)
end
local function onDamage(hit)
    local victim, max = hit.f, math.max(hit.f.hum.MaxHealth, 1)
    local share = hit.amount / max
    victim.hurt = hit.t
    if hit.amount > 2 then Skills.disprove(victim, hit.t, {"ip", "i", "FORCEFIELD"}, 0.3) end
    local last = victim.model:FindFirstChild("LastHit")
    local by = last and fighterOf(last.Value)
    if by == victim then by = nil end
    if by then by.landed = hit.t end
    if Skills.hazard then Skills.hazard.saw(hit) end
    if by then
        local use = Kits.live[by]
        if use then
            use.victim = victim
            Kits.ev(by, "hits", {round2(share), round2(gap(by, victim)), round2(victim.root.Position.Y - by.root.Position.Y), blocking(victim) and "guard" or round2(victim.stunLen or 0)})
        end
        local cast
        for i = #casts, 1, -1 do
            local c = casts[i]
            if c.f == by and hit.t - c.t < 5 and (not c.stop or hit.t - c.stop < 1) then cast = c; break end
        end
        if by.swing > hit.t - 0.32 and hit.amount > (by.swingKind == "down" and 0.7 or 1.5) and not by.skill then   -- block chip is 0.6, a slam only 1
            victim.combo = hit.t - victim.comboT < 0.9 and victim.combo + 1 or 1
            victim.comboT = hit.t
            local row = Skills.m1row(by)
            if row and not immune(victim) then
                local far = gap(by, victim)
                row[1] += ((far > 15 and far < 45 and 1 or 0) - row[1]) * 0.06
                if far > 12 and far < 45 then
                    row[2] += (far + 2 - row[2]) * (far + 2 > row[2] and 0.4 or 0.04)
                    if by == me then row[4] += 1 end
                end
            end
            Skills.step(by, victim, by.swingKind == "up" and "up" or by.swingKind == "down" and "down" or "m", share, hit.t)
            local entry = by.char and brain.chars[by.char]
            if entry and by.swingKind == "hit" and hit.amount < 12 then learn(entry, "m1", share, 0.05) end
            if by == me then
                if by.swingKind == "up" then M.uptilts += 1 elseif by.swingKind == "down" and by.chain >= CHAIN then M.slams += 1 end
                if victim.z > 9 then M.airHits += 1 end
            end
        elseif cast then
            Skills.step(by, victim, not cast.first and plain(cast.info.name or "") or nil, share, hit.t, not cast.first and cast.info or nil)
            if not cast.first then
                cast.first, cast.y, cast.high = hit.t - cast.t, victim.root.Position.Y, victim.z > 9
                cast.top = cast.y
            end
            cast.reach = cast.reach or (cast.at - victim.root.Position).Magnitude
            if by == me and cast.dmg == 0 then M.skillHits += 1 end
            cast.dmg += share
            cast.victim = victim
            -- hurt straight through a standing block: this move breaks guard
            if blocking(victim) and share > 0.03 then cast.through = (cast.through or 0) + 1 end
        elseif by.modeStart and hit.t - by.modeStart < 1.5 and share > 0.03 and by.char and brain.chars[by.char] then
            learn(brain.chars[by.char], "burst", share, 0.3)
        elseif by.lastAnim and not HURT[by.lastAnim] and by.stun < hit.t and hit.amount > 3.5 and hit.amount < 5 and hit.t - by.animT > 0.15 and hit.t - by.animT < 0.27 then
            -- a character with its own M1 animations
            local n = (brain.lights[by.lastAnim] or 0) + 1
            brain.lights[by.lastAnim] = n; brainDirty = true
            if n >= 3 then LIGHTS[by.lastAnim] = "hit" end
        end
    end
    if me then
        if victim == me then if by then by.hitMe = hit.t end; Skills.hazard.hurt(hit.t, by); taken += share; Skills.net = (Skills.net or 0) - share; fight.taken = (fight.taken or 0) + share
        elseif by == me then
            dealt += share; Skills.net = (Skills.net or 0) + share; lastDealt = hit.t; fight.dealt = (fight.dealt or 0) + share
            if attack then attack.hit = true end
        end
        if hit.dead then
            if by == me then endFight(victim, true); M.killed = true elseif victim == me then endFight(by, false); M.died = true end
        end
    end
end

local function closeCasts(now)
    for i = #casts, 1, -1 do
        local c = casts[i]
        if c.victim and c.victim.root.Parent then c.top = math.max(c.top, c.victim.root.Position.Y) end
        if (c.stop and now - c.stop > 1.1) or now - c.t > 6 then
            table.remove(casts, i)
            if c.stop and c.stop - c.t > 0.12 then learn(c.info, "busy", math.min(c.stop - c.t, 5), 0.2) end
            if c.sit then Skills.saw(c.info, c.sit, c.dmg); brainDirty = true end
            if c.far and c.f == me then Skills.sawMine(c) end
            if c.arm then local row = c.info.tap[c.arm]; row[1] += 1; row[2] += c.dmg end
            if c.info.fed and c.f and c.dmg > 0.01 then c.f.fed = (c.f.fed or 0) + c.info.fed end
            if c.first and c.first > 0.08 and (c.dmg > 0.01 or c.catch) then
                local m = c.info
                local rate = math.max(0.15, 1 / ((m.n or 0) + 1))
                learn(m, "delay", c.first, rate); if c.dmg > 0.01 then learn(m, "dmg", c.dmg, rate) end
                learn(m, (c.reach or 0) < 20 and "near" or "far", c.first, 0.35)   -- what flies takes longer to arrive from afar
                -- the usual distance it hits from, leaning to the far side; one lucky long hit must not stretch it
                local reach = math.min(c.reach or 0, 90)
                m.reach = m.reach and m.reach + (reach - m.reach) * (reach > m.reach and 0.35 or 0.15) or reach
                if c.victim and c.victim.stunLen then learn(m, "stun", c.victim.stunLen, rate) end
                learn(m, "lift", c.top - c.y > 9 and 1 or 0, rate)
                if c.high then m.airHits = (m.airHits or 0) + 1 end
                m.n = (m.n or 0) + 1
                if c.through then m.breaks = (m.breaks or 0) + 1; if m.breaks >= 2 then m.gb = true end end
            end
        end
    end
end

-- Cooldown length per move, from the 0 -> 20 refill everyone's Backpack shows.
local function readCooldowns(f, now)
    if f.slotsDirty or f.player and not next(f.slots) and now - (f.slotsAt or -9) > 1 then f.slotsAt = now; readMoves(f) end
    for _, slot in pairs(f.slots) do
        local cd = slot.item:GetAttribute("COOLDOWN") or 20
        if slot.alias and slot.alias.Value ~= slot.form then f.slotsDirty = true end
        if cd < slot.cd - 0.5 then slot.usedAt = now
        elseif cd >= 20 and slot.cd < 20 and slot.usedAt then
            local len = now - slot.usedAt
            if len > 2 and len < 90 then slot.info.cd = slot.info.cd and math.min(slot.info.cd * 1.01, len) or len end
            slot.usedAt = nil
        end
        slot.cd = cd
    end
end

local function copyPlayer(f, foe, now)
    if not (f.memory and alive(f)) or now < f.stun then return end
    local to = foe.root.Position - f.root.Position
    local dist = to.Magnitude
    if dist > 80 or dist < 0.1 then return end
    -- only people in a fight: standing around in the lobby or between rounds teaches nothing
    if not (f.flags.Loaded or Tags:HasTag(f.model, "Loaded")) or now - math.max(f.hurt, f.landed or -9, f.swing, f.skillT) > 5 then return end
    local vel = f.root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
    local speed, along = vel.Magnitude, vel:Dot(to.Unit)
    local act
    if f.skill then
        if now - f.skillT >= 0.1 then return end
        act = 9
    elseif now - f.dash < 0.1 then act = along > speed * 0.6 and 6 or along < -speed * 0.6 and 7 or 8
    elseif now - f.dash < 0.35 then return
    elseif now - f.swing < 0.35 then act = f.swingKind == "up" and 11 or f.swingKind == "down" and 12 or 4
    elseif f.root.AssemblyLinearVelocity.Y > 30 and now - f.upT > 1.5 then act = 13
    elseif blocking(f) then act = 5
    elseif speed < 4 then act = 10
    else act = along > speed * 0.6 and 1 or along < -speed * 0.6 and 2 or 3 end
    local copy = f.memory.human
    if not copy then
        copy = {c = f.char, n = 0, t = {}}
        for i = 1, 16 do copy.t[i] = table.create(13, 0) end
        f.memory.human = copy
    end
    if act == 1 and speed > 20 and speed < 45 and brain.chars[f.char or ""] and not f.flags.SpeedMultiply then learn(brain.chars[f.char], "speed", speed, 0.01) end
    local row = copy.t[situation(dist, now < foe.stun, foe.skill ~= nil or now - foe.swing < 0.35, blocking(foe)) + 1]
    row[act] += 1
    copy.n += 1
    if copy.n == 300 then   -- half a minute of play: worth keeping
        table.insert(brain.humans, copy)
        if #brain.humans > 60 then
            local least, at = math.huge, 1
            for i = 1, #brain.humans - 1 do if brain.humans[i].n < least then least, at = brain.humans[i].n, i end end
            table.remove(brain.humans, at)
        end
    end
    brainDirty = true
end

-- Running habits of one enemy, mirrored from aba-trainer/src/obs.rs
local function habitStep(f, s, attacking)
    local p, foe = f.habits, s.foe
    local stunned = foe.stun > 0
    local function ema(i, v, r) p[i] += ((v and 1 or 0) - p[i]) * r end
    if not stunned then
        if s.dist < 9 then ema(1, foe.blocking, 0.03); ema(6, foe.swing, 0.03) end
        if attacking and s.dist < 15 then ema(2, foe.iframe, 0.05) end
        ema(4, s.closing > 3, 0.02); ema(5, s.closing < -3, 0.02); ema(7, foe.skill, 0.02)
    end
    if foe.skill and not f.wasSkill then ema(3, foe.gb, 0.25) end
    if f.wasStunned and not stunned then f.wake, f.wakeHit, f.wakeDodge = 0.4, false, false end
    if f.wake and f.wake > 0 then
        f.wakeHit = f.wakeHit or foe.swing or foe.skill
        f.wakeDodge = f.wakeDodge or foe.iframe
        f.wake -= 0.1
        if f.wake <= 0.001 then ema(8, f.wakeHit, 0.2); ema(9, f.wakeDodge, 0.2); f.wake = nil end
    end
    f.wasSkill, f.wasStunned = foe.skill, stunned
end

-- What the fighter sees. Mirrored from aba-trainer/src/obs.rs: change both and run tests/test_aba_hub.py --------
local snap = {me = {}, foe = {}, skills = {}, pat = nil}
for i = 1, 5 do snap.skills[i] = {} end
local clamp, min = math.clamp, math.min
local function bit(v) return v and 1 or 0 end
local function encode(s, o)
    local m, f = s.me, s.foe
    o[1], o[2], o[3], o[4], o[5], o[6] = m.hp, m.charge, bit(m.mode), min(m.stun, 1), bit(m.acting), bit(m.blocking)
    o[7], o[8], o[9] = min(m.dodgeCd / 1.5, 1), min(m.combo, 5) / 5, min(m.m1Cd / 0.5, 2)
    o[10], o[11], o[12] = bit(m.iframe), bit(m.armor), bit(m.locked)
    o[13], o[14], o[15], o[16], o[17] = f.hp, f.charge, bit(f.mode), min(f.stun, 1), bit(f.skill)
    o[18] = f.skill and min(f.elapsed, 1) or 0
    o[19] = f.skill and clamp((f.delay - f.elapsed) / 0.5, -1, 1) or 0
    o[20] = bit(f.skill and f.gb)
    o[21] = f.skill and min(f.reach / 40, 1) or 0
    o[22] = bit(f.swing)
    o[23] = f.swing and clamp((0.2 - f.swingT) / 0.2, -1, 1) or 0
    o[24], o[25], o[26], o[27] = bit(f.blocking), bit(f.iframe), bit(f.armor), min(f.sinceDodge / 2, 1)
    o[28] = min(f.combo, 5) / 5
    o[29], o[30], o[31] = min(s.dist / 30, 1), min(s.dist / 100, 1), math.exp(-s.dist / 5)
    o[32], o[33], o[34] = clamp(s.closing / 30, -1, 1), s.facing, bit(s.dist < 6.5)
    o[35], o[36] = min(s.sinceHit / 3, 1), m.hp - f.hp
    for i = 1, N_PAT do o[36 + i] = s.pat[i] end
    for i = 1, 5 do
        local k, at = s.skills[i], 30 + i * 16
        o[at + 1], o[at + 2], o[at + 3], o[at + 4] = bit(k.ready), k.cd, min(k.delay, 1.5), min(k.reach / 40, 1)
        o[at + 5], o[at + 6], o[at + 7], o[at + 8] = min(k.dmg * 5, 2), min(k.stun, 2) / 2, bit(k.gb), bit(k.evasive)
        o[at + 9], o[at + 10], o[at + 11], o[at + 12] = min(k.heal * 5, 2), bit(k.counter), bit(k.lift), bit(k.hitsAir)
        o[at + 13], o[at + 14] = k.altOk and min(k.altDmg * 5, 2) or 0, k.altOk and min(k.altDelay, 1.5) or 0
        o[at + 15], o[at + 16] = k.altOk and min(k.altReach / 40, 1) or 0, bit(k.altOk and k.altGb)
    end
    o[127], o[128], o[129], o[130] = bit(m.air), bit(f.air), clamp((f.z - m.z) / 20, -1.5, 1.5), min(m.z / 20, 1.5)
    o[131], o[132], o[133], o[134] = min(f.stun / 2, 1), min(m.sinceUp / 1.5, 1), bit(m.combo >= 4), bit(f.skill and f.counter)
end

-- Actions, 1-based here: approach retreat orbitL orbitR m1 block dodgeIn dodgeOut dodgeSide skill1-5 awaken hold uptilt down jump
local APPROACH, RETREAT, ORBIT_L, ORBIT_R, HIT, BLOCK, IN, OUT, SIDE, SKILL, AWAKEN, HOLD, UPTILT, DOWN, JUMP = 1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 15, 16, 17, 18, 19
local NAMES = {"closing in", "backing off", "circling", "circling", "M1", "blocking", "dashing in", "dashing out", "side dash",
    "skill 1", "skill 2", "skill 3", "skill 4", "skill 5", "awakening", "waiting", "uptilt", "downtilt", "jumping"}
local function legal(s, out)
    local m = s.me
    local stunned = m.stun > 0
    local free = not stunned and not m.acting
    for i = 1, 4 do out[i] = free end
    out[HIT], out[BLOCK] = free and not m.locked, free
    for i = IN, SIDE do out[i] = free and m.dodgeCd <= 0 end
    for i = 1, 5 do
        local k = s.skills[i]
        out[SKILL + i] = not m.locked and not m.acting and k.ready and (not stunned or k.evasive)
    end
    out[AWAKEN] = free and m.charge >= 1 and not m.mode
    out[HOLD] = true
    out[UPTILT], out[DOWN] = free and not m.locked and not m.air, free and not m.locked
    out[JUMP] = free and not m.air and m.jumpCd <= 0
end

-- Network -----------------------------------------------------------------------------------------------
local Net = {h1 = {}, h2 = {}, out = {}}
local policyText
local function loadPolicy(changed)   -- changed: only when a training run left a new file
    -- a character trained on its own (aba-trainer train --char NAME) has its own file
    if changed and not (me and me.char) then return false, "same fighter" end   -- dead: it used to fall back to the general fighter and respawn with that
    local own = me and me.char and POLICY_FILE:gsub("%.json$", "_" .. plain(me.char) .. ".json")
    local file = own and select(2, pcall(function() return isfile(own) end)) == true and own or POLICY_FILE
    local okText, text = pcall(function() return isfile(file) and readfile(file) end)
    if changed and (not okText or not text or text == policyText) then return false, "same fighter" end
    policyText = okText and text or nil
    local data = readJson(file)
    if not data then return false, "no trained fighter file" end
    local a, b, c = data.h1, data.h2, data.out
    if data.obs ~= N_OBS or c ~= N_ACT + 1 or type(data.p) ~= "table" or type(a) ~= "number" or type(b) ~= "number"
        or #data.p ~= N_OBS * a + a + a * b + b + b * c + c then
        return false, "trained fighter was made for another version"
    end
    local want, p, at = #data.p, data.p, 0
    local function block(rows, cols)
        local w = table.create(rows)
        for r = 1, rows do w[r] = table.move(p, at + 1, at + cols, 1, table.create(cols)); at += cols end
        return w
    end
    local function fill(net)
        net.w1 = block(N_OBS, a); net.b1 = block(1, a)[1]; net.w2 = block(a, b); net.b2 = block(1, b)[1]; net.w3 = block(b, c); net.b3 = block(1, c)[1]
        return net
    end
    fill(Net)
    Net.judge, Net.combo = nil, tonumber(data.combo)   -- combo: how much surer it must be to go against a combo; none: never
    if type(data.judge) == "table" and #data.judge == want then p, at = data.judge, 0; Net.judge = fill({h1 = {}, h2 = {}, out = {}}) end
    M.policy = {version = data.version or 0, fights = data.fights or 0, own = file ~= POLICY_FILE}
    return true
end
local function dense(x, w, bias, y, relu)
    local n = #bias
    for j = 1, n do y[j] = bias[j] end
    for i = 1, #w do
        local v = x[i]
        if v ~= 0 then
            local row = w[i]
            for j = 1, n do y[j] += v * row[j] end
        end
    end
    if relu then for j = 1, n do if y[j] < 0 then y[j] = 0 end end end
end
local function forward(x)
    dense(x, Net.w1, Net.b1, Net.h1, true); dense(Net.h1, Net.w2, Net.b2, Net.h2, true); dense(Net.h2, Net.w3, Net.b3, Net.out, false)
    return Net.out
end
-- Most choices come from the rules (reflex), not from the network. A second network, trained inside this very module, says when a rule
-- is wrong here (in a combo only for a fighter trained for it, `combo` in its file): below zero the first network's choice is taken instead. A verdict holds for a moment, so that it can matter.
function Skills.overrule(x, rule, now, sure)
    local net = Net.judge
    if not net and not Skills.asked then return false end
    local last = Skills.verdict
    if last and last.rule == rule and last.sure == sure and now - last.t < (sure and 0.1 or 0.3) then return last.no end
    local no
    if Skills.asked then no = Skills.asked(rule, sure or 0)   -- the trainer listens in
    else
        dense(x, net.w1, net.b1, net.h1, true); dense(net.h1, net.w2, net.b2, net.h2, true); dense(net.h2, net.w3, net.b3, net.out, false)
        no = net.out[rule] + (sure or 0) < 0
    end
    Skills.verdict = {rule = rule, t = now, no = no, sure = sure}
    if no then M.overruled = (M.overruled or 0) + 1 end
    return no
end
-- The ability to use right now, or nil. Expected damage = chance it lands here (learned) x its damage, against what the
-- same ability brings in an average moment: a good moment is taken, a bad one is left for later.
-- `sure`: it lands before the enemy can act, or breaks a block. An untried ability is worth a look.
-- The simulator cannot settle these two, real fights can: each life plays one setting of each, better ones come up more often.
Skills.arms = {opener = {0.12, 0.3, 0.6}, cover = {0.4, 0.7, 1}}   -- ability at a free enemy; answer an attack with a block
Skills.now = {opener = 2, cover = 3}
function Skills.eager() return Skills.knobs.opener > 0 and Skills.knobs.opener or Skills.arms.opener[Skills.now.opener] end
function Skills.restyle(share)   -- share of the damage of the last life that was mine, nil at the start
    for kind, list in pairs(Skills.arms) do
        local rows = Skills.mine(kind, me and me.char, #list)
        if share then
            local row = rows[Skills.now[kind]]
            row[1] += 1; row[2] += share
            if row[1] > 80 then row[1] *= 0.7; row[2] *= 0.7 end   -- opponents change
        end
        local lives, best, top = 0, 2, -math.huge
        for _, row in ipairs(rows) do lives += row[1] end
        for i, row in ipairs(rows) do
            local score = (row[2] + 0.6) / (row[1] + 2) + 0.18 * math.sqrt(math.log(lives + 2) / (row[1] + 1)) + math.random() * 0.02
            if score > top then best, top = i, score end
        end
        Skills.now[kind] = best
    end
    brainDirty = true
end   -- first called when my character is known, and again whenever it changes: see `think`

function Skills.pick(s, info, now)
    local m, f = s.me, s.foe
    if m.stun > 0 or m.acting or m.locked or f.iframe or (f.skill and f.counter) then return nil end
    local stunned = f.stun > 0
    if stunned and m.combo > 0 and m.combo < 4 and s.dist < 7.5 and m.m1Cd <= 0 then return nil end   -- finish the chain first
    if not stunned and f.swing and s.dist < 9 then return nil end
    local sit = situation(s.dist, stunned, f.skill or f.swing, f.blocking)
    local best, top, bestSure = nil, 0, false
    for i = 1, 5 do
        local k, move = s.skills[i], info[i]
        if move and k.ready and not k.counter and k.heal <= 0.02 and (k.gb or not f.blocking) and s.dist <= k.reach * 1.1
            and (f.z - m.z < 9 or k.hitsAir) then
            local chance, uses = Skills.chance(move, sit)
            local usual = 0
            for q = 1, 12 do usual += Skills.chance(move, q - 1) / 12 end
            local sure = f.blocking or (stunned and k.delay <= f.stun + 0.15)
            local spread = math.sqrt(chance * (1 - chance) / (uses + 4))
            local guess = chance + spread * (math.random() + math.random() + math.random() - 1.5)   -- doubt makes it try things
            local curious = uses < 8 and 1.5 or 1
            if sure or guess * curious >= usual * Skills.knobs.sure then
                local value = guess * curious * k.dmg / (0.35 + math.min(k.delay, 1.5)) * (sure and 2 or 1)
                if value > top then best, top, bestSure = i, value, sure end
            end
        end
    end
    return best, bestSure
end
M.skills_ = Skills
M.encode, M.legal, M.forward, M.situation, M.loadPolicy = encode, legal, forward, situation, loadPolicy

-- A move nobody measured yet counts as the middle of all measured moves. Same numbers as GUESS in aba-trainer/src/sim.rs.
local G_DELAY, G_REACH, G_DMG, G_STUN = 0.8, 30, 0.11, 0.63
-- Building the picture ------------------------------------------------------------------------------------
local function known(info) return (info.n or 0) > 0 end
local function fillSkill(k, slot, air)
    local info = slot and version(slot, air, true)
    k.ready = slot ~= nil and slot.cd >= 20
    k.cd = slot and clamp(1 - slot.cd / 20, 0, 1) or 1
    k.delay = info and (info.delay or G_DELAY) or 0
    k.reach = info and math.max(info.reach or G_REACH, info.shot and 45 or 8) or 0   -- hits so far were only close ones: not proof it ends there
    k.dmg = info and (info.dmg or ((info.uses or 0) > 6 and 0.03 or G_DMG)) or 0
    k.stun = info and (info.stun or G_STUN) or 0
    k.gb, k.evasive, k.counter = info and info.gb or false, info and info.evasive or false, info and info.counter or false
    k.heal = info and (info.dmg or 0) < 0.02 and info.heal or 0   -- a move that hurts is an attack, whatever it gives back
    k.lift = info ~= nil and (info.lift or 0) > 0.5
    k.hitsAir = info ~= nil and (not known(info) or (info.airHits or 0) > 0)
    local alt = slot and version(slot, not air, true)
    k.altOk = alt ~= nil
    if alt then k.altDmg, k.altDelay, k.altReach, k.altGb = alt.dmg or G_DMG, alt.delay or G_DELAY, known(alt) and alt.reach or G_REACH, alt.gb == true end
end
local function look(foe, now)
    local s, m, f = snap, snap.me, snap.foe
    local mp, fp = me.root.Position, foe.root.Position
    local to = fp - mp
    local dist = math.max(to.Magnitude, 0.1)
    s.dist = dist
    s.m1 = Skills.m1reach(me)
    s.closing = (me.root.AssemblyLinearVelocity - foe.root.AssemblyLinearVelocity):Dot(to / dist)
    s.facing = -foe.root.CFrame.LookVector:Dot(to / dist)
    s.sinceHit = now - math.max(me.hurt, foe.hurt)
    s.pat = foe.habits
    m.hp, m.charge, m.mode = clamp(me.hp / math.max(me.hum.MaxHealth, 1), 0, 1), gauge(me), me.mode
    m.stun = math.max(0, me.stun - now)
    m.acting = casting(me, now)
    m.blocking = blocking(me)
    m.dodgeCd = (me.flags.NoDodge or me.flags.Slow or me.flags.Action) and 1 or math.max(0, me.dash + DODGE_CD - now)
    m.combo = now - me.swing < 1 and me.chain % CHAIN or 0
    m.air, m.z, m.sinceUp = me.z > 1.5, me.z, now - me.upT
    m.jumpCd = (me.flags.JumpPenalty or me.flags.NoJump) and 1 or 0
    m.m1Cd = me.chain >= CHAIN and math.max(0, me.swing + (me.swingKind == "up" and me.z > 6 and 0.5 or M1_GAP + M1_REST) - now) or 0   -- launched and up with him: M1s go on at once
    m.iframe, m.armor = immune(me), armored(me)
    m.locked = (me.flags.NoAttack or me.flags.SkillDisables) ~= nil
    f.hp, f.charge, f.mode = clamp(foe.hp / math.max(foe.hum.MaxHealth, 1), 0, 1), gauge(foe), foe.mode
    f.stun = math.max(0, foe.stun - now)
    f.skill = casting(foe, now)
    local info = foe.skillInfo
    f.elapsed = f.skill and now - foe.skillT or 0
    f.delay = info and info.delay or G_DELAY
    f.gb = info ~= nil and (info.gb == true or Skills.kills(info, foe, me))
    f.reach = info and known(info) and info.reach or G_REACH
    f.counter = info ~= nil and info.counter == true or foe.flags.Counter ~= nil
    f.swing = now - foe.swing < M1_GAP
    f.swingT = f.swing and now - foe.swing or 0
    f.blocking, f.iframe, f.armor = blocking(foe), immune(foe), armored(foe)   -- a dash is no protection: 2272 measured
    f.sinceDodge = now - foe.dash
    f.air, f.z = foe.z > 1.5, foe.z
    f.combo = now - me.comboT < 0.9 and me.combo or 0
    local busy = me.skill ~= nil and now - me.skillT < 3
    for i = 1, 5 do
        fillSkill(s.skills[i], me.slots[i], me.z > 1.5)
        if busy or Skills.refused(me.slots[i], now) then s.skills[i].ready = false end
        local slot = me.slots[i]
        if slot and Skills.kills(version(slot, me.z > 1.5, true), me, foe) then s.skills[i].dmg, s.skills[i].gb = 1, true end
    end
    return s
end

-- Inputs: the game's own actions -----------------------------------------------------------------------------
local held = {}      -- action name -> release time
local function action(name)
    local scripts = LP:FindFirstChild("PlayerScripts")
    local context = scripts and scripts:FindFirstChild("BaseContext")
    return context and context:FindFirstChild(name), context
end
local function press(name, seconds)
    local input = action(name)
    if not input then return false end
    if not held[name] then input:Fire(true) end
    held[name] = clock() + seconds
    return true
end
-- An ability fires when its key is let go (0018:3106), not when it goes down: held for 0.12 s each one came out 0.15 s late
-- (700 recorded casts), 0.25 s when the command was repeated. Tapped for a frame, and again if nothing came out.
local tapped = {}
local function tap(name)
    if held[name] or clock() - (tapped[name] or -9) < 0.09 then return false end
    tapped[name] = clock()
    return press(name, 0.01)
end
local function release(name)
    if not held[name] then return end
    held[name] = nil
    local input = action(name)
    if input then input:Fire(false) end
end
local function releaseDue(now) for name, at in pairs(held) do if now >= at then release(name) end end end
local function releaseAll() for name in pairs(table.clone(held)) do release(name) end end

local senv, senvScript
local function gameScript()
    local gui = LP:FindFirstChild("PlayerGui")
    local s = gui and gui:FindFirstChild("LocalCharacterScriptNew")
    if s ~= senvScript then senv, senvScript = nil, s end
    if s and not senv and type(getsenv) == "function" then
        local ok, env = pcall(getsenv, s)
        if ok and type(env) == "table" and type(env.Dodge) == "function" then senv = env end
    end
    return senv
end
local function dodge(key)
    local env = gameScript()
    if not (env and me) then return false end
    task.spawn(function() guard("dodge", env.Dodge, key) end)   -- runs the game's own checks, then waits out its cooldown
    M.dodges += 1
    return true
end

-- Ground ahead ---------------------------------------------------------------------------------------------------
local rays = RaycastParams.new()
rays.FilterType = Enum.RaycastFilterType.Exclude
local function refreshRays()
    local skip = {}
    for _, name in ipairs({"Live", "Thrown"}) do local x = workspace:FindFirstChild(name); if x then table.insert(skip, x) end end
    rays.FilterDescendantsInstances = skip
end
local function floorAt(pos) return workspace:Raycast(pos + Vector3.new(0, 3, 0), Vector3.new(0, -45, 0), rays) ~= nil end
local function height(f)
    local hit = workspace:Raycast(f.root.Position, Vector3.new(0, -60, 0), rays)
    -- old-style bodies (R6) report no hip height although their legs are 2 studs: without this everybody seemed airborne
    local legs = f.hum.HipHeight > 0.1 and f.hum.HipHeight or 2
    return hit and math.max(0, hit.Distance - legs - f.root.Size.Y / 2 - 0.2) or 25
end
local function flat(v) v = v * Vector3.new(1, 0, 1); return v.Magnitude > 0.01 and v.Unit or Vector3.zero end
local function turn(v, degrees) return CFrame.Angles(0, math.rad(degrees), 0):VectorToWorldSpace(v) end

-- Aim: the game asks GetAim() for every M1 and aimed skill ----------------------------------------------------------
local target                       -- current target record (bot or assist)
local inCone, dropAim, keepAim
do
local aimWrap, aimOriginal, aimEnv
local function aimPoint()
    if not (target and me and hostile(target)) then return nil end
    local root = target.root
    local lead = min(gap(me, target) / 110, 0.35)
    return root.Position + root.AssemblyLinearVelocity * Vector3.new(1, 0.2, 1) * lead, root
end
function inCone(f, cone)
    local cam = workspace.CurrentCamera
    if not cam then return false end
    local to = f.root.Position - cam.CFrame.Position
    return to.Magnitude > 0.1 and cam.CFrame.LookVector:Dot(to.Unit) >= math.cos(math.rad(cone))
end
function dropAim()
    if aimEnv and aimEnv.GetAim == aimWrap then aimEnv.GetAim = aimOriginal end
    aimWrap, aimOriginal, aimEnv = nil, nil, nil
end
function keepAim()
    if not (CFG.Aim or CFG.Bot) then if aimWrap then dropAim() end; return end
    local env = gameScript()
    if not env or type(env.GetAim) ~= "function" or env == aimEnv then return end
    dropAim()
    local original = env.GetAim
    aimEnv, aimOriginal = env, original
    aimWrap = function(...)
        if not M.closed and (CFG.Bot or (CFG.Aim and target and me and gap(me, target) <= CFG.AimRange and inCone(target, CFG.AimCone))) then
            local at, part = aimPoint()
            if at then return CFrame.lookAt(at, at + (at - me.root.Position).Unit), part end
        end
        return original(...)
    end
    env.GetAim = aimWrap
end
end

-- Client-decided timing checks (0122): keep the game's visuals, answer with a hit --------------------------------------
local keepTiming
do
local wraps = {}
local function lucky() return CFG.Bot or (CFG.Timing and math.random() * 100 < CFG.TimingChance) end
local function wrapCheck(name, build)
    local remote = RS:FindFirstChild(name)
    if not remote or wraps[name] or type(getcallbackvalue) ~= "function" then return end
    local ok, original = pcall(getcallbackvalue, remote, "OnClientInvoke")
    if not ok or type(original) ~= "function" then return end
    local wrapped = build(original)
    wraps[name] = {remote = remote, original = original, wrapped = wrapped}
    remote.OnClientInvoke = wrapped
end
function keepTiming()
    if not (CFG.Timing or CFG.Bot) then
        for name, w in pairs(wraps) do
            local ok, now = pcall(getcallbackvalue, w.remote, "OnClientInvoke")
            if not ok or now == w.wrapped then w.remote.OnClientInvoke = w.original end
            wraps[name] = nil
        end
        return
    end
    wrapCheck("BlackFlashCheck", function(original)
        return function(a, b) local hit, done = original(a, b); if (tonumber(b) or 0) > 0 and lucky() then hit = true end; return hit, done end
    end)
    wrapCheck("KokushiboCheck", function(original)
        return function(a, b) local hit = original(a, b); return hit or lucky() end
    end)
    wrapCheck("NanamiCheck", function(original)
        return function(char, speed, inst)
            if not lucky() or type(speed) ~= "number" or speed <= 0 then return original(char, speed, inst) end
            task.spawn(original, char, speed, inst)
            local at = 0.005
            while at < 0.69 and inst:GetAttribute("NANAMIAIM") do   -- the bar slows near the 0.7 mark, as in 0122:374-462
                local step, off = task.wait() / speed, math.abs(0.7 - at)
                at += off < 0.025 and step / 8 or off < 0.05 and step / 4 or step
            end
            return inst:GetAttribute("NANAMIAIM") and true or false, nil, true
        end
    end)
end
end

-- Threats: the soonest attack that can reach me ----------------------------------------------------------------------
local function threat(now, slack)
    local worst, soonest = nil, math.huge
    for _, f in pairs(fighters) do
        local info, since = f.skillInfo, f.skillT
        if not f.skill then
            info, since = f.past, f.pastT
            if info and (not info.delay or (info.n or 0) == 0 or now > since + math.max(info.delay, info.far or 0) + 0.2) then info, f.past = nil, nil end
        end
        if info and f.skill and now - since < 0.05 and not f.flags.Action then info = nil end   -- maybe only a key press
        if f ~= me and (info or now - f.swing < 0.4) and hostile(f) and now > f.stun then
            local to = me.root.Position - f.root.Position
            local dist = to.Magnitude
            local facing = dist < 3 or f.root.CFrame.LookVector:Dot(to.Unit) > 0.2
            local lands, reach, gb, start, late
            if info and not info.counter and not ((info.heal or 0) > 0.02 and (info.dmg or 0) < 0.02) then
                -- never seen before: most of them reach far (recorded: 20 % of a health bar from 40 studs by one the bot had not met)
                start, reach, gb = since, math.max((info.reach or 45) * 1.15 + 2, 18), info.gb or Skills.kills(info, f, me)
                facing = facing or not f.skill
                lands = start + (dist < 20 and info.near or dist >= 20 and info.far or info.delay or info.guess or 0.6)
                if info.grab then lands = math.min(lands, start + info.grab) end
                facing = facing or dist < 10
                -- dangerous until the move is over, not until its usual moment: 33 of 65 openings hit a bot that had stopped guarding
                if now > lands then
                    late = now - lands
                    if f.flags.UsingSkill and now - start < 4 and dist < Skills.knobs.late then lands = now elseif now > lands + math.max(0.25, slack) then lands = nil end
                end
            elseif now - f.swing < 0.3 then
                -- everybody is shown where they were a moment ago: a runner's hit lands while he still looks 11-14 studs away
                local rush = (f.root.AssemblyLinearVelocity - me.root.AssemblyLinearVelocity):Dot(to / math.max(dist, 0.1))
                local far = Skills.m1reach(f)
                start, reach, gb, lands = f.swing, math.max(far, 9.5) + clamp(rush * 0.15, 0, 5.5), f.chain >= CHAIN, f.swing + M1_LAND + (far > 8 and dist / 120 or 0)   -- the fifth breaks a guard
            end
            if lands and facing and dist <= reach and lands < soonest then
                soonest = lands
                worst = {by = f, lands = lands, start = start, gb = gb, dist = dist, late = late, left = info and info.busy and start + info.busy - now or 0}
            end
        end
    end
    return worst
end
M.threat = threat

-- The strongest ready move for this moment; nil when nothing fits.
local function bestMove(foe, now, need, free)
    local dist = gap(me, foe)
    local air, rise = me.z > 1.5, foe.z - me.z
    local stunLeft = foe.stun - now
    local best, top = nil, 0
    for slot, s in pairs(me.slots) do
        local info = version(s, air, free)
        if s.cd >= 20 and not info.counter and ((info.heal or 0) <= 0.02 or (info.dmg or 0) >= 0.02) and (not need or info[need])
            and (rise < 9 or not known(info) or (info.airHits or 0) > 0) then
            local delay, reach = info.delay or G_DELAY, known(info) and info.reach or G_REACH * 0.7
            if dist <= reach * 0.95 then
                local value = (info.dmg or G_DMG) / (0.35 + delay)
                if stunLeft > 0 and delay <= stunLeft + 0.1 then value *= 2 end     -- a true combo
                if (info.uses or 0) > 8 and (info.n or 0) == 0 then value *= 0.2 end -- never seen to hurt anyone
                if stunLeft > 0 and (info.lift or 0) > 0.5 and me.chain < CHAIN then value *= 1.2 end   -- a launch keeps the combo going
                if value > top then best, top = slot, value end
            end
        end
    end
    return best
end

-- Assists while you play ------------------------------------------------------------------------------------------------
local guardState = {}
-- An ultimate or its cutscene: untouchable while acting, or just awakened. Nothing to gain near it.
local function unleashing(f, now)
    if not f.flags or now < f.stun or f == me then return false end   -- a summoned helper has no marks
    return (immune(f) and not f.flags.FORCEFIELD and (f.flags.Action or f.flags.FACECAM or f.flags.DontMove or f.skill) ~= nil) or (f.modeStart ~= nil and now - f.modeStart < 1.5)
end
Skills.unleashing = unleashing
-- Summoned helpers (Sung Jin Woo's ShadowKnightNPC): killing them gains nothing, so they are never the target.
-- Everything that appears in the map and is no fighter: helpers, beasts, turrets, clones. Live 2027-01-01: Pain's never came into the
-- fighters' folder, so looking for known names or health found none of them. Nothing here depends on a name or a place. What looks
-- like a body is kept clear of from the start; anything else once it was beside me when I was hit and nobody was near enough to have
-- done it. Learned per name as {seconds beside it, hits}, for every character that will ever summon something.
-- The same list is the scene recorder: one line per thing when it is gone, with who made it, which ability, where it went, how long
-- it lived, what it is made of and who was hurt beside it. logs/aba_scene_<time>.jsonl; tools/scene.py sorts them into categories.
-- Only changes are looked at, at most `budget` seconds of work per tenth of a second; what does not fit waits for the next round.
local Hazard = {list = {}, count = 0, order = {}, at = 0, budget = 0.0006, cost = 0, lost = 0, lines = 0, buf = {}, bytes = 0}
Skills.hazard = Hazard
function Hazard.body(inst)
    if not inst:IsA("Model") then return false end
    if inst:FindFirstChildOfClass("Humanoid") or inst:FindFirstChildOfClass("AnimationController") or inst:FindFirstChild("HumanoidRootPart") then return true end
    return inst:FindFirstChild("Torso") ~= nil or inst:FindFirstChild("Head") ~= nil
end
function Hazard.part(inst)
    if inst:IsA("BasePart") then return inst end
    if not inst:IsA("Model") then return nil end
    return inst:FindFirstChild("HumanoidRootPart") or inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true)
end
function Hazard.add(inst, holder)   -- holder: the fighter it is a part of
    if Hazard.count >= 300 then Hazard.lost += 1; return end
    if Hazard.list[inst] or fighters[inst] or not (inst:IsA("Model") or inst:IsA("BasePart")) then return end
    local h = {inst = inst, name = Hazard.plainName(inst.Name), born = clock(), last = clock(), holder = holder, way = {}, hits = {}, near = 0}
    Hazard.list[inst] = h
    table.insert(Hazard.order, h)
    Hazard.count += 1
end
function Hazard.plainName(name)   -- things named after a player count as one kind, and no name gets into a file
    for _, p in ipairs(Players:GetPlayers()) do
        local a, b = name:find(p.Name, 1, true)
        if a then name = name:sub(1, a - 1) .. "@" .. name:sub(b + 1) end
    end
    return name
end
function Hazard.drop(inst)
    local h = Hazard.list[inst]
    if not h then return end
    Hazard.list[inst] = nil; Hazard.count -= 1; h.gone = true
    if CFG.Record and h.seen and not h.left and h.at then Hazard.write(h) end
end
function Hazard.write(h)
    local o = h.owner
    local ok, line = pcall(Http.JSONEncode, Http, {t = round2(h.born), life = round2(clock() - h.born), n = h.name, c = h.class, at = h.place, b = h.body or nil, held = h.holder ~= nil or nil,
        ch = o and o.char, p = o and o.player and Rec.name(o) or nil, k = h.ability, dt = h.ability and round2(h.since) or nil, rel = h.rel, sz = h.size, sig = h.sig, way = h.way, near = round2(h.near), hits = h.hits,
        an = h.anchored or nil, map = h.still or nil})
    if not ok then return end
    table.insert(Hazard.buf, line); Hazard.lines += 1
    if #Hazard.buf >= 40 then Hazard.flush() end
end
function Hazard.flush()
    if #Hazard.buf == 0 or type(appendfile) ~= "function" then Hazard.buf = {}; return end
    local text = table.concat(Hazard.buf, "\n") .. "\n"
    Hazard.buf = {}
    if not Hazard.file or Hazard.bytes > 15e6 then
        Hazard.file, Hazard.bytes = "logs/aba_scene_" .. os.time() .. ".jsonl", 0
        pcall(writefile, Hazard.file, "")
    end
    Hazard.bytes += #text
    pcall(appendfile, Hazard.file, text)
end
-- What it is made of, looked at once: kinds of parts inside, its sounds and its settings.
function Hazard.describe(h)
    local inst, root = h.inst, h.root
    local sig, sounds, n = {}, {}, 0
    for _, d in ipairs(inst:GetDescendants()) do
        n += 1; if n > 60 then break end
        sig[d.ClassName] = (sig[d.ClassName] or 0) + 1
        if d:IsA("Sound") and #sounds < 4 then table.insert(sounds, (d.SoundId:match("%d+"))) end
    end
    if #sounds > 0 then sig.ids = sounds end
    for k, v in pairs(inst:GetAttributes()) do sig["@" .. k] = tostring(v):sub(1, 30) end
    h.sig = next(sig) and sig or nil
    h.class, h.place, h.anchored = inst.ClassName, inst.Parent and Hazard.plainName(inst.Parent.Name) or "?", root.Anchored
    h.size = {round2(root.Size.X), round2(root.Size.Y), round2(root.Size.Z)}
    local best, top = h.holder, 70
    if not best then
        for _, f in pairs(fighters) do   -- whoever just used something, the closest one
            if f.root.Parent and (f.skill or h.born - (f.pastT or -9) < 4 or h.born - f.swing < 0.5) then
                local d = gap(f, h)
                if d < top then best, top = f, d end
            end
        end
    end
    h.owner = best
    if best then
        local info = best.skill and best.skillInfo or h.born - (best.pastT or -9) < 4 and best.past or nil
        h.ability = info and info.name or h.born - best.swing < 0.5 and "M1" or nil
        h.since = h.born - (best.skill and best.skillT or info and best.pastT or best.swing)
        local at, face = root.Position - best.root.Position, best.root.CFrame.LookVector
        h.rel = {round2(at.X * face.X + at.Z * face.Z), round2(at.Y), round2(at.Z * face.X - at.X * face.Z)}   -- ahead, up, to the side
    end
end
function Hazard.watch(folder, holder)
    if not folder then return end
    connect(folder.ChildAdded, function(child) task.defer(function() if child.Parent then Hazard.add(child, holder) end end) end)
    connect(folder.ChildRemoved, Hazard.drop)
end
function Hazard.danger(h)
    local row = brain.harm[h.name]
    local near, hits = row and row[1] or 0, row and row[2] or 0
    local known = Facts.things and Facts.things[h.name]   -- from all recordings (tools/scene.py)
    if known then
        if known.kind == "effect" or known.kind == "mark" then return hits >= 4 and hits / (near + 2) > 0.8 end
        near, hits = near + math.min(known.near, 12), hits + known.hits * math.min(1, 12 / math.max(known.near, 0.1))
        if known.kind == "shot" and h.vel and h.vel.Magnitude > 15 then   -- flies: only if it comes at me
            local to = me.root.Position - h.at
            return hits / (near + 2) > 0.1 and h.vel.Unit:Dot(to.Unit) > 0.7
        end
        if known.kind == "zone" then return hits / (near + 2) > 0.2 and h.dist < (known.radius or 10) + 3 end
    end
    if h.body then return (hits + 1) / (near + 4) > 0.12 end   -- beside it for 5 s and never hit: harmless
    return hits >= 3 and hits / (near + 2) > 0.5
end
function Hazard.look(h, now)
    local inst = h.inst
    if not inst.Parent or fighters[inst] then h.left = fighters[inst] ~= nil; return Hazard.drop(inst) end
    local age = now - h.born
    if age < 0.1 then return end
    if not h.seen then
        h.seen, h.body, h.root = true, Hazard.body(inst), Hazard.part(inst)
        h.left = not h.root or inst.Name == "HumanoidRootPart" or Players:FindFirstChild(inst.Name) ~= nil   -- what stays of somebody who died
        if h.left then return Hazard.drop(inst) end
        Hazard.describe(h)
        local d = gap(me, h)
        h.mine = h.holder == me or h.owner == me and (h.born - me.skillT >= -0.1 and h.born - me.skillT < 3 and d < 20)
        h.still = h.root.Anchored and not h.body and h.root.Size.Magnitude > 60   -- scenery
    end
    if not h.root.Parent then return end
    local pos, dt = h.root.Position, math.min(now - h.last, 0.5)
    h.last = now
    h.vel = h.at and dt > 0.02 and (pos - h.at) / dt or h.vel
    h.at = pos
    if #h.way < 12 and age >= (h.next or 0) then   -- where it is after 0.1, 0.2, 0.4, 0.8 s and so on
        h.next = math.max(age * 1.7, age + 0.09)
        table.insert(h.way, {round2(age), round2(pos.X), round2(pos.Y), round2(pos.Z)})
    end
    for _, f in pairs(fighters) do
        if f ~= h.owner and f.root.Parent and f.hp > 0 and (f.root.Position - pos).Magnitude < 12 then h.near += dt; break end
    end
    h.dist = not h.mine and not h.still and gap(me, h) or nil
    if h.dist and h.dist < 16 then   -- stunned or not: hits are counted in both, and an effect of a combo must not look deadly
        local row = brain.harm[h.name]
        if not row then row = {0, 0}; brain.harm[h.name] = row end
        row[1] += dt
        if row[1] > 60 then row[1] *= 0.5; row[2] *= 0.5 end
    end
    if h.still or not h.body and age > 20 and not Hazard.danger(h) then Hazard.drop(inst) end   -- effects pile up by the hundred
end
function Hazard.step(now)
    if not me or not me.root.Parent then return end
    local began, order = os.clock(), Hazard.order
    local left = #order
    while left > 0 do
        left -= 1
        Hazard.at += 1
        if Hazard.at > #order then Hazard.at = 1 end
        local h = order[Hazard.at]
        if not h then break end
        if h.gone then order[Hazard.at] = order[#order]; order[#order] = nil; Hazard.at -= 1   -- the last one takes its place
        else Hazard.look(h, now) end
        if os.clock() - began > Hazard.budget then break end
    end
    Hazard.cost += (os.clock() - began - Hazard.cost) * 0.02
end
-- Somebody lost health: what was beside him? For the recording, of everybody.
function Hazard.saw(hit)
    local f = hit.f
    if not CFG.Record or not f.root.Parent then return end
    for _, h in pairs(Hazard.list) do
        if h.at and h.owner ~= f and #h.hits < 12 then
            local d = (f.root.Position - h.at).Magnitude
            if d < 18 + h.size[1] / 2 then table.insert(h.hits, {round2(hit.t - h.born), round2(d), round2(hit.amount), h.owner ~= nil and h.owner.landed == hit.t or false}) end
        end
    end
end
function Hazard.hurt(now, by)   -- I lost health: whoever gets the credit, could he have reached me?
    if by and by.root.Parent and (gap(me, by) < 13 or by.skill) then return end
    local done = {}
    for _, h in pairs(Hazard.list) do
        if h.dist and h.dist < 16 and now - h.born > 0.3 and not done[h.name] then   -- what the hit itself threw up is younger; ten of a kind count once
            done[h.name] = true
            local row = brain.harm[h.name] or {0, 0}; brain.harm[h.name] = row
            row[2] += 1; brainDirty = true
            if row[2] == 1 or row[2] == 3 then Log.info(string.format("danger learned: %s (%s) %d hits in %.1f s beside it", h.name, h.body and "body" or "thing", row[2], row[1])) end
        end
    end
end
-- The closest helper somebody else summoned. They hit for 20 to 34 health and stun (live 2027-01-01, Pain's paths): never worth a trade.
function Skills.swarm(reach)
    local best, top = nil, reach
    for _, o in pairs(fighters) do
        if o ~= me and (Skills.minion(o) or not o.player and o ~= target) and alive(o) and o.root.Parent then
            local d = gap(me, o)
            if o.mine == nil then o.mine = o.born - me.skillT >= 0 and o.born - me.skillT < 3 and d < 20 end   -- came out of my own ability
            if d < top and not o.mine then best, top = o, d end
        end
    end
    for _, h in pairs(Hazard.list) do
        if h.dist and h.root.Parent and h.dist < top + 3 then
            local d = gap(me, h)
            if d < top and Hazard.danger(h) then best, top = h, d end
        end
    end
    return best, top
end
function Skills.minion(f) return not f.player and (f.flags.NoPoints ~= nil or f.model.Name:find("NPC", 1, true) ~= nil) end
local function choose(range, cone, free)   -- free: the bot looks for the best fight, not just the nearest
    local best, top = nil, -math.huge
    local now = clock()
    for _, f in pairs(fighters) do
        if f ~= me and hostile(f) and not Skills.minion(f) then
            local dist = gap(me, f)
            if dist <= range and (not cone or inCone(f, cone)) then
                local score = -dist - f.hp * 0.05 + (f == target and 8 or 0)
                if free then
                    if immune(f) or unleashing(f, now) then score -= 60 end
                    if now < f.stun and dist < 40 then score += 10 end              -- held by somebody else, or by me
                    if now - (f.hitMe or -9) < 2 then score += 10 end               -- turning my back on him costs a full combo
                    for _, o in pairs(fighters) do                                  -- not into the middle of the others
                        if o ~= f and o ~= me and now > o.stun and hostile(o) and (o.root.Position - f.root.Position).Magnitude < 14 then score -= 8 end
                    end
                end
                if score > top then best, top = f, score end
            end
        end
    end
    return best
end

local function myKeyDodge(from)
    if UIS:IsKeyDown(Enum.KeyCode.A) then return Enum.KeyCode.A elseif UIS:IsKeyDown(Enum.KeyCode.D) then return Enum.KeyCode.D end
    -- otherwise the side with ground under it
    local cam = workspace.CurrentCamera
    local right = cam and flat(cam.CFrame.RightVector) or Vector3.xAxis
    local a, d = floorAt(me.root.Position - right * 15), floorAt(me.root.Position + right * 15)
    if a and d then return math.random() < 0.5 and Enum.KeyCode.A or Enum.KeyCode.D end
    return a and Enum.KeyCode.A or d and Enum.KeyCode.D or Enum.KeyCode.S
end

local function defend(now)
    local t = threat(now, 0)
    if guardState.blocking and (not t or t.gb) and now > guardState.untilT then release("Block"); guardState.blocking = false end
    if not t or now < me.stun or casting(me, now) or immune(me) then return end
    -- keep pressing when I am the one winning the exchange
    if target and now < target.stun and t.by == target then return end
    local id = tostring(t.by.model) .. t.start
    if guardState.id ~= id then
        guardState.id = id
        guardState.at = t.start + (CFG.Reaction + (math.random() - 0.5) * CFG.Reaction * 0.4) / 1000
        guardState.go = math.random() * 100 < CFG.DefendChance
        guardState.done = false
    end
    if not guardState.go or guardState.done or now < guardState.at then
        if guardState.blocking and t and not t.gb then guardState.untilT = math.max(guardState.untilT, t.lands + 0.12) end
        return
    end
    if t.gb then
        guardState.done = true
        if CFG.DodgeBreakers and now - me.dash > DODGE_CD and not (me.flags.NoDodge or me.flags.Slow) then
            if guardState.blocking then release("Block"); guardState.blocking = false end
            dodge(myKeyDodge(t.by))
        end
        return
    end
    guardState.done = true
    if not blocking(me) and press("Block", 3) then
        guardState.blocking = true
        guardState.untilT = t.lands + 0.15
        M.blocks += 1
    end
end

local comboAt, slamUntil = -9, -9
local function assist(now)
    local mouse = UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) and not UIS:GetFocusedTextBox()
    local stunned = now < me.stun
    if CFG.Escape and stunned and me.combo >= 2 and now - comboAt > 0.5 then
        for slot, s in pairs(me.slots) do
            if s.cd >= 20 and s.info.evasive then tap("Move" .. slot); comboAt = now; break end
        end
    end
    if stunned or casting(me, now) then return end
    if CFG.Awaken and not me.mode and gauge(me) >= 1 and target and gap(me, target) < 50 and now - comboAt > 1
        and not (me.flags.Action or threat(now, 0)) and (me.hp <= me.hum.MaxHealth * CFG.AwakenHp / 100 or now < target.stun) then
        comboAt = now; press("UseMode", 0.15); return
    end
    if not target or immune(target) then return end
    local dist = gap(me, target)
    if CFG.AutoM1 and dist < 7 and inCone(target, 60) and not guardState.blocking and not (target.skillInfo and target.skillInfo.counter) then press("MouseClick", 0.2) end
    -- uptilt on the chosen hit, then slam with the last one so a skill can follow
    local landing = now < target.stun and now - lastDealt < 0.6 and not armored(target)
    if CFG.AirCombo and mouse and landing then
        if me.z < 3 and me.chain == CFG.UptiltHit - 1 and now - me.swing > 0.1 then press("Space", 0.35)
        elseif me.z > 6 and me.chain == CHAIN - 1 then slamUntil = now + 0.3 end
    end
    if CFG.Combo and (mouse or held.MouseClick) and now - comboAt > 0.45 and not (me.flags.NoAttack or me.flags.SkillDisables) then
        local slot
        if landing and me.chain >= (CFG.AirCombo and CHAIN or CFG.ComboHits) and now - me.swing > 0.2 then
            slot = bestMove(target, now)
        elseif blocking(target) and dist < 14 then slot = bestMove(target, now, "gb") end
        if slot then tap("Move" .. slot); comboAt = now; M.finishers += 1 end
    end
end

-- Auto Bot -----------------------------------------------------------------------------------------------------------------
local bot = {on = false, cmd = HOLD, steer = 0, obs = table.create(N_OBS, 0), mask = {}, prob = {}, trace = {}, sprintAt = -9, stuck = 0, jump = false}
local botThink, startBot, stopBot
do
local MINE = {"Space", "Block", "Run", "Emote", "UseMode", "Move1", "Move2", "Move3", "Move4", "Move5", "MouseClick", "Dodge", "MobileJump"}
local function returnKeys()
    for binding, key in pairs(G.__ABA_BINDINGS or {}) do pcall(function() binding.KeyCode = key end) end
    G.__ABA_BINDINGS = nil
end
returnKeys()   -- an earlier copy that died while the bot was on
local function takeKeys()
    if G.__ABA_BINDINGS then return end
    local saved = {}
    G.__ABA_BINDINGS = saved
    for _, name in ipairs(MINE) do
        local input = action(name)
        if input then
            input:Fire(false)   -- whatever you were holding ends here
            for _, binding in ipairs(input:GetChildren()) do
                if binding:IsA("InputBinding") and binding.KeyCode ~= Enum.KeyCode.Unknown then
                    saved[binding] = binding.KeyCode
                    binding.KeyCode = Enum.KeyCode.Unknown
                end
            end
        end
    end
end

-- Learned nudges: one row for this enemy character, one for everybody.
local function tuneRow(key)
    local row = brain.tune[key]
    if type(row) ~= "table" or #row ~= N_ACT then
        row = table.create(N_ACT, 0); brain.tune[key] = row
        -- the first time with this character: half the average of the others and of what all had shared before
        local from, shared = {}, key:match(">(.*)$")
        table.insert(from, brain.tune[shared])
        for name in pairs(type(brain.style.mine) == "table" and brain.style.mine or {}) do
            local other = brain.tune[name .. ">" .. shared]
            if other ~= row then table.insert(from, other) end
        end
        for _, other in ipairs(from) do if #other == N_ACT then for a = 1, N_ACT do row[a] += other[a] * 0.5 / #from end end end
    end
    return row
end
local function judge(reward, value, over)
    local list = bot.trace
    local last = list[#list]
    if last and CFG.BotLearn then
        local delta = reward + (over and 0 or 0.997 * value) - last.v
        local weight = 0.05 * clamp(delta, -1, 1)
        for i = #list, 1, -1 do
            local e = list[i]
            local p, r1, r2, chosen = e.p, e.r1, e.r2, e.a
            for a = 1, N_ACT do
                local pa = p[a]
                if pa > 0 then
                    local step = weight * ((a == chosen and 1 or 0) - pa)
                    r1[a] = math.clamp(r1[a] * 0.9998 + step, -1.5, 1.5)
                    r2[a] = math.clamp(r2[a] * 0.9998 + step * 0.4, -1, 1)
                end
            end
            weight *= 0.9
            if not over and math.abs(weight) < 1e-4 then break end   -- nothing left to say to the older ones
        end
        brainDirty = true
    end
    if over then table.clear(list) end
end

-- Plain rules, used until a trained fighter is installed.
local function ruleChoice(s, now)
    local ok = bot.mask
    local t = threat(now, 0)
    if t then
        if not t.gb and ok[BLOCK] then return BLOCK elseif ok[SIDE] then return SIDE else return RETREAT end
    end
    if ok[AWAKEN] then return AWAKEN end
    if s.foe.counter and s.foe.skill then return RETREAT end
    if s.foe.stun > 0 and s.dist < 9 then   -- up on the third hit, slam on the fifth, then a skill
        if s.me.combo == 2 and ok[UPTILT] then return UPTILT elseif s.me.combo == 4 and s.me.air and ok[DOWN] then return DOWN end
        if s.me.combo > 0 and s.me.combo < 4 and ok[HIT] then return HIT end
    end
    local slot = (s.me.combo >= 4 or s.foe.stun > 0 or s.foe.blocking or s.dist > 12) and bestMove(target, now, s.foe.blocking and "gb" or nil, true)
    if slot and ok[SKILL + slot] then return SKILL + slot end
    if s.dist < 8 and ok[HIT] then return HIT end
    if s.dist > 16 and ok[IN] and math.random() < 0.08 then return IN end
    return ok[APPROACH] and APPROACH or HOLD
end

local slotInfo = {}
-- What a ready ability is worth keeping for. Pressing it costs its cooldown, so the best threshold is the income it brings per second
-- times that cooldown, and the income is what the moments above the threshold bring (renewal reward: r = E[max(x - r*C, 0)] per second).
-- Solved on the fly: every moment with the ability ready moves r towards it. Good moments that keep coming raise the threshold, an
-- ability that never finds one gets cheaper until it is used. That holds for every ability of every character, known or not.
-- Only for what the network left ready for `keep` seconds: pressed at every chance it cost 2 % of simulated wins (1500 fights).
-- True combos. How sure is it that `to` lands after `from` before the victim can move? Counted in every recording (tools/combos.py),
-- then by my own tries in the fight; for a link nobody tried the stun left against the time the move takes says it: 70 to 75 % held
-- when it fitted, 56 % when it was half a second short. The lists above only know what did connect: Witch Hunt in the middle of a
-- string "was seen" 12 times and failed 32 of 44.
function Skills.truth(char, from, to, left, delay)   -- share that held, tries, soonest press after the hit
    if not (char and from and to) then return 0.6, 0, 0 end
    local key, held = from .. ">" .. to, Facts.held
    local usual, punch = 0.6, to:match("^m%d$") or to == "up" or to == "down" or to == "fling"
    for _, step in ipairs(held and left and (punch and held.punch or held.skill) or {}) do
        if left - (punch and 0 or delay or G_DELAY) >= step[1] then usual = step[2] end
    end
    local row = held and held.links[plain(char)]; row = row and row[key]
    local mine = type(brain.style.truth) == "table" and brain.style.truth[char .. "|" .. key]
    local good, n = row and row[1] or 0, row and row[2] or 0
    if n > 12 then good, n = good * 12 / n, 12 end   -- my own tries must be able to change it
    if type(mine) == "table" then good += mine[2] * 2; n += mine[1] * 2 end
    return (good + usual * 3) / (n + 3), n, row and row[3] or 0
end
function Skills.from()   -- what holds him right now
    local run = me and me.run
    return run and run.victim == target and clock() - run.t < 1.4 and run.from or nil
end
-- Every press of mine at somebody I hold is a try; true when he never got free before it hit.
function Skills.prove(s, now)
    local run, b = me.run, bot.try
    if b then
        local hit = run and run.victim == b.foe and run.t > b.t + 0.04
        if not hit and b.foe.stun <= now and b.foe.z < 3 and now - b.t > 0.1 then b.broke = true end   -- thrown up he cannot act, stun or not
        if hit or now - b.t > 1.6 or me.stun > now or target ~= b.foe then
            if type(brain.style.truth) ~= "table" then brain.style.truth = {} end
            local key = me.char .. "|" .. b.key
            local row = brain.style.truth[key]
            if type(row) ~= "table" then row = {0, 0}; brain.style.truth[key] = row end
            if row[1] >= 20 then row[1] *= 0.5; row[2] *= 0.5 end
            local held = hit and not b.broke
            row[1] += 1; row[2] += held and 1 or 0
            M.links = M.links or {0, 0}; M.links[1] += 1; M.links[2] += held and 1 or 0
            if not held then Log.info(string.format("link %s %s (%.2f s after the hit, %.2f s stun left, %.0f studs): %d of %d held", b.key, hit and "hit late" or "missed", b.wait, b.left, b.dist, row[2], row[1])) end
            brainDirty, bot.try, b = true, nil, nil
        end
    end
    local swung, cast = me.swing ~= bot.trySwing, me.skillT ~= bot.trySkill
    bot.trySwing, bot.trySkill = me.swing, me.skillT
    if b or not (swung or cast) or not (run and run.victim == target and run.from and me.char) or now - run.t > 1.4 or s.foe.stun <= 0 then return end
    local to = cast and me.skillInfo and plain(me.skillInfo.name or "") or me.swingKind == "up" and (me.chain >= CHAIN and "fling" or "up") or me.swingKind == "down" and "down" or "m" .. clamp(me.chain, 1, CHAIN)
    if to == "" or now - math.max(cast and me.skillT or me.swing, 0) > 0.3 then return end
    bot.try = {key = run.from .. ">" .. to, t = now, foe = target, wait = now - run.t, left = s.foe.stun, dist = s.dist}
end
Skills.price = setmetatable({}, {__mode = "k"})
Skills.idle = setmetatable({}, {__mode = "k"})
function Skills.worthNow(s, k, info)   -- expected health won by pressing it now
    if s.dist > k.reach * 1.1 or s.foe.iframe or s.foe.blocking and not k.gb or s.foe.z - s.me.z > 9 and not k.hitsAir then return 0 end
    local sit = situation(s.dist, s.foe.stun > 0, s.foe.skill or s.foe.swing, s.foe.blocking)
    local x = Skills.mine1(info, sit, s.dist, s.foe.stun > 0) * (k.dmg + (info.extends and 0.05 or 0.02))
    return x - ((s.foe.stun > 0 or info.safe) and 0 or s.dist < 12 and 0.015 or 0.005)   -- what a miss costs next to him
end
function Skills.spend(s, now, danger)
    local dt = math.clamp(now - (bot.spendT or now), 0, 0.2); bot.spendT = now
    local m, f = s.me, s.foe
    if m.stun > 0 or m.acting or m.locked or s.dist > 55 or f.hp <= 0 then return nil end
    local best, top = nil, 0
    for i = 1, 5 do
        local k, info = s.skills[i], me.slots[i] and version(me.slots[i], me.z > 1.5, true)
        if info and k.ready and not k.counter and k.heal <= 0.02 and not info.flies and not info.hold then
            local cool = math.min(info.cd or 15, me.mode and 8 or 40)   -- an ultimate ends: what is not used by then is lost
            local x = Skills.worthNow(s, k, info)
            local r = Skills.price[info] or 0.3 * k.dmg / cool
            r += dt / 10 * (math.max(x - r * cool, 0) - r)
            Skills.price[info] = r
            Skills.idle[info] = (Skills.idle[info] or 0) + dt
            local over = x - r * cool * Skills.knobs.thrift
            if x > 0.02 and over > top and Skills.idle[info] > Skills.knobs.keep and bot.mask[SKILL + i] then best, top = i, over end
        end
    end
    if danger or f.stun > 0 or f.swing and s.dist < 9 or f.skill and f.counter then return nil end
    return best
end
-- The chance that I land it from here: what everybody does, corrected by my own tries at that distance. People hit a stunned enemy
-- from over 12 studs with 71-89 % because they pick the moment, the bot with 25-33 % (117 tries).
function Skills.mine1(info, sit, dist, stunned)
    local usual = Skills.chance(info, sit) * (stunned and dist > 12 and 0.5 or 1)
    local row = type(info.own) == "table" and info.own[(stunned and 4 or 0) + math.min(math.floor(dist / 9), 3) + 1]
    return row and (row[2] + usual * 4) / (row[1] + 4) or usual
end
function Skills.sawMine(c)
    local own = c.info.own
    if type(own) ~= "table" or #own ~= 8 then own = {}; for k = 1, 8 do own[k] = {0, 0} end; c.info.own = own end
    local row = own[(c.held and 4 or 0) + math.min(math.floor(c.far / 9), 3) + 1]
    if row[1] >= 24 then row[1] *= 0.5; row[2] *= 0.5 end   -- what was long ago counts less
    row[1] += 1; row[2] += c.dmg > 0.01 and 1 or 0
end
-- Next step of a combo somebody really landed: the shown ones (aba_seed.json, from recordings of good players) and the best ones
-- seen here. The end of my own combo so far is looked up inside them, so a combo can be joined anywhere. Two equal steps at least,
-- the longest match wins, then the damage that is still to come.
function Skills.route(s)
    local run, now = me.run, clock()
    if not (run and run.victim == target and now - run.t < 1.4 and me.char) then return nil end
    local steps, ready = run.steps, {}
    for i, slot in pairs(me.slots) do if s.skills[i] and s.skills[i].ready then ready[plain(slotInfo[i] and slotInfo[i].name or slot.name)] = i end end
    local best, top = nil, 0
    for _, list in ipairs({M.routes[me.char] or {}, Skills.book(me.char).routes, brain.routes[me.char] or {}}) do
        for _, route in ipairs(list) do
            local way = route.steps
            for at = 1, #way - 1 do
                local same = 0
                while same < 8 and same < at and same < #steps and way[at - same] == steps[#steps - same] do same += 1 end
                local next = way[at + 1]
                if (same >= 2 or same == #steps and same == 1) and (next == "m" or next == "up" or next == "down" or ready[next]) then
                    local value = same + (route.dmg or 0) * (1 - at / #way) * 3 + (ready[next] and 1 or 0)
                    if value > top then best, top = next, value end
                end
            end
        end
    end
    return best, best and ready[best]
end
-- The combo planner, the same for every character: looks up to nine steps ahead over what is known about this character's own
-- abilities (time to land, stun, damage, cooldown, how often a hit followed) and returns the first step of the plan that is worth
-- the most damage. `left` is the enemy's stun, `chain` the M1s already landed in this string.
-- Recorded: when a launch lands and the one who did it rises with the victim, the next M1 connects 0.7 to 0.8 s later, 97 % of 179
-- times, also after the fifth hit. The plain fifth kicks him 25 to 30 studs away: nobody follows that (1 of 26). `Skills.fifth`: how
-- often my own went on, 3 of 4 until counted.
local HITTIME, UPTIME = 0.38, 0.65
function Skills.fifth(char)
    local row = Skills.mine("fifth", char)
    return (row[2] + 3) / (row[1] + 4)
end
-- After four M1s space flings the enemy up (the fifth hit); some abilities reach him there and the combo starts over: Toji's Jump,
-- Sudden Attack and Knife. Told by the combo lists, then counted (`fling`: tries, went on).
function Skills.flings(info)
    local row = type(info.fling) == "table" and info.fling or {0, 0}
    if info.flies and Skills.knobs.tower >= 0.5 then   -- a flight is counted on its own: 4 of 25 connected in real fights
        row = type(brain.style.flights) == "table" and brain.style.flights or row
        return (row[2] + 1) / (row[1] + 4)
    end
    -- never tried, but made for it: throws up itself, flies, tracks, or carries its user there
    local known = Skills.link(me and me.char, "fling", info.name) > 0 and 0.65 or (info.airHits or 0) > 0 and 0.5
        or not Skills.wrong(me and me.char, "fling", plain(info.name or "")) and (info.extends or info.shot or info.leap or info.air) and 0.35 or 0.12
    return (row[2] + known * 3) / (row[1] + 3)
end
-- The same button's next move, for characters whose weapon changes (Worm, two seconds later Sudden Attack, Decimate, Quick Work).
function Skills.nextForm(char, name)
    local own = plain(char or "?")
    if Skills.formChar ~= own then
        Skills.formChar, Skills.formRows = own, nil
        if #own > 2 then for full, rows in pairs(Facts.forms) do if full:find(own, 1, true) then Skills.formRows = rows end end end
    end
    for i, row in ipairs(Skills.formRows or {}) do if plain(row[1]) == plain(name or "") then return Skills.formRows[i % #Skills.formRows + 1][1] end end
    return nil
end
function Skills.plan(s)
    local now = clock()
    local m, f = s.me, s.foe
    local m1 = me.char and brain.chars[me.char] and brain.chars[me.char].m1 or 0.035
    local up = Skills.mine("up", me.char)
    local lift, fifth = (up[2] + 2.4) / (up[1] + 3), Skills.fifth(me.char)   -- people: 80 % of 237 launches go on
    local function entry(info, slot, k)
        local hits = Skills.chance(info, situation(math.min(s.dist, 6), true, false, false))
        local follow = info.follow or {0, 0}
        local row = type(info.ctx) == "table" and info.ctx[4]   -- close, stunned: what it really did there
        local dmg, finish = k and k.dmg or info.dmg or G_DMG, info.finish
        if row and row[2] >= 1 then
            dmg = (row[3] + dmg * 2) / (row[2] + 2)
            finish = finish and (row[3] + finish * 2) / (row[2] + 2)
        end
        if info.hold then hits, dmg, finish = 0.95, 0.05, 0.05 end
        local delay = k and k.delay or info.delay or G_DELAY
        return {slot = slot, hits = hits, dmg = dmg, finish = finish or dmg, lock = math.max(info.hold and (info.lock or 1) or 0, info.busy or 0, delay + 0.15) + 0.1, delay = k and k.delay or info.delay or G_DELAY, stun = k and k.stun or info.stun or G_STUN,
            cd = info.cd or 15, slack = info.extends and 0.25 or 0.05,
            keeps = info.hold and 0.95 or (follow[2] + (Skills.link(me.char, plain(info.name or ""), "m") > 0 and 6 or info.extends and 2.4 or 1)) / (follow[1] + (Skills.link(me.char, plain(info.name or ""), "m") > 0 and 8 or 4)),
            low = Skills.wrong(me.char, "up", plain(info.name or "")) and Skills.wrong(me.char, "fling", plain(info.name or "")),
            goes = {Skills.truth(me.char, plain(info.name or ""), "m1")},
            reach = k and k.reach or math.max(info.reach or G_REACH, 8), air = k and k.hitsAir or not k and (info.n or 0) == 0, fling = info.flies and Skills.knobs.tower < 0.5 and 0.8 or Skills.flings(info), flies = info.flies, name = plain(info.name or "")}
    end
    local list, waits = {}, {}
    for i = 1, 5 do
        local k, info = s.skills[i], slotInfo[i]
        if info and not k.counter and k.heal <= 0.02 and (k.ready or (info.cd or 99) < 6) then
            local one = entry(info, i, k)
            if one.goes[2] >= 3 then one.keeps = one.goes[1] end
            table.insert(list, one)
            waits[#list] = k.ready and 0 or math.max(0, (info.cd or 15) * k.cd)
            local form, last = Skills.nextForm(me.char, info.name), one
            for _ = 1, 2 do   -- the next moves of a changing button
                local info2 = form and brain.moves[Facts.key(form, me.char)]
                if not info2 or info2.counter then break end
                last.next = entry(info2, i); last = last.next
                form = Skills.nextForm(me.char, form)
            end
        end
    end
    local hp = f.hp
    local budget = 1500   -- a plan costs well under a millisecond
    local links = {}   -- the same few pairs are asked for in every branch
    local function linked(prev, k, left)   -- how often this link holds, and whether anybody tried it
        if not prev then return k.hits, 0 end
        local row = links[prev]
        if not row then row = {}; links[prev] = row end
        local v = row[k]
        if not v then
            v = {Skills.truth(me.char, prev, k.name, left, k.delay)}; row[k] = v
            v[1] = math.min(0.97, v[1] + 0.1 / math.sqrt(v[2] + 1))   -- what was never tried is worth a try
        end
        return v[1], v[2]
    end
    bot.from = Skills.from()
    local go
    local since = now - me.swing   -- the count of the string goes on when the next M1 comes within a second of the last one
    local function use(n, depth, chain, at, high, done, p, delay)
        local k, was = list[n], waits[n]
        waits[n] = at + k.cd
        list[n] = k.next or k
        local dmg = math.min(chain >= 1 and k.finish or k.dmg, hp - done)   -- its version right after an M1; more than he has left counts for nothing
        local v = p * (dmg + k.keeps * go(depth - 1, (depth == 10 and since or 0.2) + k.lock < 1 and chain or 0, math.max(k.stun, 0.4), at + delay + 0.2, 5, high, done + dmg, k.name))
        waits[n], list[n] = was, k
        return v
    end
    function go(depth, chain, left, at, dist, high, done, prev)
        budget -= 1
        if depth == 0 or budget < 0 or done >= hp then return done >= hp and 0.5 or 0 end
        local best, first = 0, nil
        if dist < (s.m1 or 8) and left > 0.1 then
            if chain < 4 then
                local n = high and 1 or math.max(3 - chain, 1)   -- plain hits in one step, so the plan sees whole strings ahead
                local v = m1 * n + 0.97 * go(depth - 1, chain + n, 0.6, at + HITTIME * n, dist, high, done + m1 * n, "m")
                if v > best then best, first = v, HIT end
                if chain >= 1 and not high then
                    v = m1 + lift * go(depth - 1, chain + 1, 0.9, at + UPTIME, dist, true, done + m1, "up")
                    if v > best then best, first = v, UPTILT end
                end
            else
                local v = high and m1 * 0.3 + lift * go(depth - 1, 0, 1, at + 0.5, dist, false, done, "down") or m1 * 1.9
                if v > best then best, first = v, high and DOWN or HIT end
                if not high then
                    v = m1 * 1.9 + fifth * go(depth - 1, 0, 0.6, at + 0.8, 5, true, done + m1 * 1.9, "fling")
                    if v > best then best, first = v, UPTILT end
                    for n = 1, #list do
                        if waits[n] <= at + 0.5 and list[n].fling >= 0.3 then
                            v = m1 * 1.9 + use(n, depth, 0, at + 0.5, false, done + m1 * 1.9, list[n].fling, list[n].delay)
                            if v > best then best, first = v, UPTILT end
                        end
                    end
                end
            end
        end
        if depth == 10 and dist > math.max(s.m1 or 8, 8) and left > 0.15 and Skills.knobs.nearer >= 0.5 then   -- or get to him first
            local way = (dist - 6) / 30
            if left > way + 0.05 then
                local v = 0.9 * go(9, chain, left - way, at + way, 5, high, done, prev)
                if v > best then best, first = v, APPROACH end
            end
        end
        for n = 1, #list do
            local k = list[n]
            local able = not k.flies and waits[n] <= at and dist <= k.reach
            local sure, seen = 0, 0
            if able then sure, seen = linked(depth == 10 and bot.from or prev == "m" and "m" .. clamp(chain, 1, CHAIN) or prev, k, left) end
            if able and sure >= 0.45 and (seen >= 3 or k.delay <= left + k.slack and (not high or k.air and not k.low)) then
                local hits = depth == 10 and dist > 8 and Skills.knobs.nearer >= 0.5 and Skills.mine1(slotInfo[k.slot], situation(dist, true, false, false), dist, true) or k.hits
                local v = use(n, depth, chain, at, high, done, seen >= 3 and dist <= 12 and sure or math.min(hits, sure), k.delay)
                if v > best then best, first = v, SKILL + k.slot end
            end
        end
        return best, first
    end
    local value, first = go(10, m.combo, f.stun, 0, s.dist, m.air and f.z > 3, 0, me.run and me.run.victim == target and now - me.run.t < 1.4 and me.run.prev or nil)
    M.planned = value
    return first
end
-- Launching is only worth it when the next hit follows: counted over all my launches, a few tries first.
function Skills.launches()
    local row = Skills.mine("up", me.char)
    return (row[2] + 1.2) / (row[1] + 2) >= 0.45
end
-- Maka's Grigori: a flight of fixed length, about 75 studs a second along the camera as it was at the start, for 0.53 s; only then
-- M1s come out, 40 to 50 studs away. 43 recorded flights: started less than 38 studs from the enemy 0 of 25 hit, they went past him;
-- from 38 to 52 studs 10 of 13. So after a fling: stand still, look at where he will be, start when that is one flight away.
function Skills.flying() return (me.flags.ScytheWings or me.flags.Grigori) ~= nil end
-- Where somebody thrown will be 0.7 s later, from his speed over the last 0.15 s and the time since the throw. Fitted on 91 recorded
-- flings (they differ: 46 to 77 studs high): half of those kept back were within 4 studs; one fixed path was off by 10.
function Skills.track(now)
    local list = target.track or {}
    target.track = list
    table.insert(list, {now, target.root.Position})
    while #list > 2 and now - list[2][1] > 0.13 do table.remove(list, 1) end
    local old = list[1]
    target.drift = now - old[1] > 0.04 and (target.root.Position - old[2]) / (now - old[1]) or Vector3.zero
end
function Skills.later(now)
    local v, run = target.drift or Vector3.zero, me.run
    local since = clamp(run and now - run.t or 0.5, 0.2, 1)
    local up = v.Y > 12 and clamp(0.372 * v.Y + 0.215 * v.Y * since - 42.6 * since + 16.3, -25, 45) or clamp(v.Y, -60, 12) * 0.6
    if target.z < 3 then up = 0 end
    return target.root.Position + Vector3.new(v.X * 0.15, math.max(up, -target.z), v.Z * 0.15)
end
function Skills.leap(s, now)
    Skills.track(now)
    if Skills.knobs.tower >= 0.5 and not bot.leap and now - me.swing < 1.3 and (me.swingKind == "up" and me.chain == CHAIN - 1 or me.swingKind == "down" and me.chain >= CHAIN) then return nil end   -- he is up with me, not thrown away
    local run, b = me.run, bot.leap
    if b and now - b.t > 1.25 then   -- did an M1 land at the end of the flight?
        local hit, kind = run ~= nil and run.victim == b.foe and run.t > b.t + 0.45, b.opens and "flyins" or "flights"
        if type(brain.style[kind]) ~= "table" then brain.style[kind] = {0, 0} end
        brain.style[kind][1] += 1; if hit then brain.style[kind][2] += 1 end
        brainDirty, bot.leap = true, nil
        Log.info(string.format((b.opens and "opening " or "") .. "flight %.2f s after the throw, from %d studs, %d expected: %s", b.since, b.from, b.far, hit and "connected" or "missed"))
    end
    bot.leapWait = nil
    -- pressed: nothing else until it is in the air (a dash in the next frame cost 0.17 s)
    if b and bot.leap and now - b.t < 0.35 and s.me.stun <= 0 and not Skills.flying() and me.slots[b.slot] and me.slots[b.slot].cd >= 20 then bot.why = "flight"; return SKILL + b.slot end
    if not (run and run.victim == target) or now - run.t > 1.5 or bot.leap or s.me.stun > 0 or Skills.flying() then return nil end
    local slot
    for i = 1, 5 do
        local info = slotInfo[i]
        if info and info.flies and me.slots[i].cd >= 20 then slot = i end   -- not `ready`: that is false while the launch still locks me, and it guarded thin air then
    end
    local since = now - run.t
    bot.up = me.swingKind == "up" and me.chain >= CHAIN - 1 and run.t > me.swing - 0.15 and s.me.locked or bot.up and bot.upRun == run.t
    if bot.up then bot.upRun = run.t end
    if since > 0.4 and bot.up and target.drift.Y < 8 and s.foe.z < 6 or not bot.up and s.foe.stun > 0.1 and s.dist < (s.m1 or 8) then bot.up = nil; return nil end   -- not thrown after all: hit him
    if not slot or s.me.acting and not bot.up or not (bot.up or s.foe.z > 9 and target.drift.Y > 5
        or s.foe.stun > 0.25 and s.dist > 20 and (target.drift * Vector3.new(1, 0, 1)).Magnitude > 35) then return nil end   -- up, or knocked away along the ground
    if target.drift.Magnitude > 140 then bot.leapWait = now; return HOLD end   -- he teleported: see where he is first
    local spot = Skills.later(now)
    local far = (spot - me.root.Position).Magnitude
    local mid = (target.root.Position:Lerp(spot, 0.85) - me.root.Position).Magnitude   -- when M1s begin to work
    if far > 66 or since > 1.3 then return nil end
    bot.leapWait, bot.why = now, "flight"
    if s.me.locked or s.me.acting or far < (since > 0.8 and 43 or 47) or mid < 39 then
        return s.dist < 42 and RETREAT or HOLD   -- a few steps back make the distance sooner
    end
    bot.leap = {t = now, foe = target, since = since, far = far, from = s.dist, slot = slot}
    M.leaps = (M.leaps or 0) + 1
    return SKILL + slot
end
-- The same flight as an opener, on trial: 13 of them dealt 8.6 % of a bar and cost 4.9 in the next 4 s, other free moments at that
-- distance 4.2 and 8.3 % (181). It seldom connects at once (2 of 12), so that alone may not end the trial early.
function Skills.flyIn(s, now, danger)
    local m, f = s.me, s.foe
    if danger or bot.leap or not target.drift or m.acting or m.locked or m.stun > 0 or m.air or f.stun > 0 or f.iframe or f.blocking or f.counter or s.dist < 34 or s.dist > 52
        or math.abs(f.z - m.z) > 8 or Skills.flying() or Skills.knobs.flyin < 0.5 then return nil end
    local row = type(brain.style.flyins) == "table" and brain.style.flyins or {0, 0}
    if row[1] >= 40 and row[2] / row[1] < 0.1 and math.random() > 0.02 then return nil end   -- it does not work for me
    for i = 1, 5 do
        local info = slotInfo[i]
        if info and info.flies and me.slots[i].cd >= 20 then
            local far = (Skills.later(now) - me.root.Position).Magnitude
            if far < 39 or far > 46 or target.drift.Magnitude > 60 then return nil end
            bot.leap = {t = now, foe = target, since = 0, far = far, from = s.dist, slot = i, opens = true}
            bot.why = "flight"
            return SKILL + i
        end
    end
    return nil
end
function Skills.chase(s, now)
    if s.me.stun > 0 then return nil end
    if Skills.flying() then
        bot.flew, bot.why, bot.flewDash = now, "flight", bot.flewDash or 0
        if me.flags.Action then return s.dist < 15 and HIT or APPROACH end
        -- the flight is over and he moved aside: a dash covers the rest, the M1 comes out of it (without it: 10 studs short for 0.3 s)
        if s.dist > 8 and s.dist < 34 and math.abs(s.foe.z - s.me.z) < 16 and bot.flewDash < 1 and bot.mask[IN] then
            if me.flags.Dodging then bot.flewDash = 1 end
            return IN
        end
        return s.dist < 15 and HIT or APPROACH
    end
    bot.flewDash = nil
    -- arrived: four M1s in the air and the slam, as the good players do it
    local run = me.run
    if now - (bot.flew or -9) > 2.6 or not (run and run.victim == target and now - run.t < 1) or s.foe.z < 4 or s.me.acting or s.me.locked then return nil end
    bot.why = "flight"
    if s.dist > math.max(s.m1 or 8, 9) + 2 then return APPROACH end
    -- the string starts again with the flight: the hits before the throw do not count
    return me.chain >= CHAIN - 1 and me.swing > run.t - 0.5 and s.me.air and DOWN or HIT
end
-- Two abilities that only connect with a dash between them, at the right moment (Maka: Soul Rend, dash, Witch Hunt). The moment is
-- counted from the last hit of the first one; five are tried and the one that connects most is kept.
Skills.waits = {0.02, 0.1, 0.18, 0.26, 0.34}
function Skills.bridge(s, now)
    local run, b = me.run, bot.bridge
    if b then
        if run and run.victim == b.foe and run.steps[#run.steps] == b.to and #run.steps > b.n then
            b.row[2] += 1; brainDirty = true; bot.bridge = nil
            Log.info(string.format("%s, dash after %.2f s, %s: connected", b.from, b.wait, b.to))
            return nil
        elseif now - b.t > b.wait + 1.8 or s.me.stun > 0 or target ~= b.foe then bot.bridge = nil; return nil end
    elseif run and run.victim == target and now - run.t < 0.12 and s.me.stun <= 0 then
        local from = run.steps[#run.steps]
        for _, way in ipairs(M.bridges[me.char] or {}) do
            local slot
            for i, one in pairs(me.slots) do if plain(slotInfo[i] and slotInfo[i].name or one.name) == way.to and s.skills[i] and s.skills[i].ready then slot = i end end
            if from == way.from and slot then
                if type(brain.style.bridges) ~= "table" then brain.style.bridges = {} end
                local key = me.char .. "|" .. way.from .. ">" .. way.to
                local rows = brain.style.bridges[key]
                if type(rows) ~= "table" then rows = {}; for i = 1, #Skills.waits do rows[i] = {0, 0} end; brain.style.bridges[key] = rows end
                local pick, top, total = 1, -1, 0
                for _, row in ipairs(rows) do total += row[1] end
                for i, row in ipairs(rows) do
                    local score = (row[2] + 1) / (row[1] + 2) + 0.3 * math.sqrt(math.log(total + 2) / (row[1] + 1)) - i * 0.001
                    if score > top then pick, top = i, score end
                end
                rows[pick][1] += 1; brainDirty = true
                b = {from = from, to = way.to, slot = slot, foe = target, t = run.t, wait = Skills.waits[pick], row = rows[pick], n = #run.steps}
                bot.bridge = b
                break
            end
        end
    end
    if not b then return nil end
    if not b.dashed then
        if run and run.steps[#run.steps] == b.from then b.t = run.t end   -- it is still hitting
        if now - b.t < b.wait then return APPROACH end
        b.dashed = now
        return IN
    end
    if now - b.dashed < 0.06 then return IN end
    -- it only holds somebody stunned and close: press when he is in reach or the stun runs out
    if s.foe.stun > 0.09 and (s.dist > 8 or me.flags.NoAttack) then return APPROACH end
    return SKILL + b.slot
end
-- The whole combo, never left to the network: it launched itself off the ground, dashed past a stunned enemy and stood still
-- after its own abilities (14 recorded combos). Four M1s, an ability that lands inside the stun, four M1s again.
-- With several enemies `choose` changed its mind 7 to 13 times a minute (recorded), and every change threw away the combo, the guard and
-- the approach. So the bot stays with one enemy until he is gone, or until he is far off and another one is on it.
function Skills.lock(cand, now)
    local was = bot.lock
    if not (was and fighters[was.model] == was and hostile(was)) or Skills.minion(was) then
        bot.lock, bot.lockT, bot.lockAway = cand, now, nil
        return cand
    end
    if not cand or cand == was then bot.lockAway = nil; return was end
    local dist, other, run = gap(me, was), gap(me, cand), me.run
    local busy = now < was.stun and dist < 40 or now - (was.hitMe or -9) < 2 and dist < 30 or run ~= nil and run.victim == was and now - run.t < 1.5 and dist < 60
    local gone = dist > 45 or immune(was) or unleashing(was, now)
    local better = not immune(cand) and (gone and other < math.max(25, dist * 0.5) or dist > 22 and other < 25 and now - (cand.hitMe or -9) < 1.5)
    if busy or not better then bot.lockAway = nil; return was end
    bot.lockAway = bot.lockAway or now
    if now - bot.lockAway < 0.6 or now - bot.lockT < 2 then return was end
    bot.lock, bot.lockT, bot.lockAway = cand, now, nil
    M.switches = (M.switches or 0) + 1
    return cand
end
-- Abilities whose button works a second time while they run. Known ones (`again` in the facts: Meruem's Checkmate, 5 damage, then 35) are
-- always pressed again. Of all others marked by the game, any character's, it finds out by itself: pressing or leaving it, whichever
-- brought more damage, both tried once first.
-- Open play: what to do while nobody is stunned. Learned by tools/brain.py from real fights alone (aba_open.json): the health each of ten
-- things wins over the next 3 s. What this very opponent makes of each one corrects it during the fight.
local Open = {on = true, bias = {}, queue = {}, x = table.create(36, 0), q = table.create(10, 0), h1 = table.create(48, 0), h2 = table.create(48, 0), reach = {}}
Skills.open = Open
function Open.leads() return Open.on and Open.net ~= nil and Skills.knobs.open >= 0.5 end
function Open.load()
    local data = readJson("aba_open.json")
    if type(data) ~= "table" or type(data.heads) ~= "table" or #data.acts ~= 10 or #data.names ~= 36 then Open.net = nil; return false end
    Open.net, Open.choices = data, data.choices
    return true
end
function Open.forward(x)
    local d, q, h1, h2, width = Open.net, Open.q, Open.h1, Open.h2, Open.net.width
    for a = 1, 10 do q[a] = 0 end
    for _, p in ipairs(d.heads) do
        for pass = 1, 2 do
            local from, to, w, b, n = pass == 1 and x or h1, pass == 1 and h1 or h2, p[pass * 2 - 1], p[pass * 2], pass == 1 and 36 or width
            for j = 1, width do
                local sum, at = b[j], (j - 1) * n
                for i = 1, n do sum += w[at + i] * from[i] end
                to[j] = sum / (1 + math.exp(-sum))
            end
        end
        local w, b = p[5], p[6]
        for a = 1, 10 do
            local sum, at = b[a], (a - 1) * width
            for i = 1, width do sum += w[at + i] * h2[i] end
            q[a] += sum / (10 * #d.heads)
        end
    end
    return q
end
-- How often somebody dashes, guards, casts and swings lately, and since when he guards. Called every decision for both.
function Open.watch(f, now)
    local o = f.openSeen
    if not o then o = {h = {0, 0, 0, 0}, at = now, swing = f.swing, dash = f.dash, skill = f.skillT, guard = -9}; f.openSeen = o end
    local dt, guarding = math.min(now - o.at, 0.3), blocking(f)
    local k = math.exp(-dt / 10)
    for i = 1, 4 do o.h[i] *= k end
    if f.dash ~= o.dash then o.dash = f.dash; o.h[1] += 0.3 end
    if guarding then o.h[2] += dt / 3; if not o.was then o.guard = now end end
    if f.skillT ~= o.skill then o.skill = f.skillT; o.h[3] += 0.3 end
    if f.swing ~= o.swing then o.swing = f.swing; o.h[4] += 0.2 end
    o.was, o.at = guarding, now
    return o
end
local function fading(t) return math.exp(-math.max(t, 0) / 0.5) end
function Open.skills(f, dist)
    local n, far = 0, 0
    for _, slot in pairs(f.slots) do
        if slot.cd >= 20 then
            n += 1
            local key = plain(slot.name) .. "|" .. plain(f.char or "?")
            local row = Facts.timing[key]
            local page = Facts.moves[plain(slot.name)]
            far = math.max(far, row and row.reach or page and (page.range or 15) or 15)
        end
    end
    return n / 4, far >= dist and 1 or 0
end
function Open.see(f, now)   -- the order of NAMES in tools/brain.py
    local x, a, b = Open.x, me.root, f.root
    local m, e = Open.watch(me, now), Open.watch(f, now)
    local off = b.Position - a.Position
    local to, dist = flat(off), off.Magnitude
    local mv, hv, look = a.AssemblyLinearVelocity, b.AssemblyLinearVelocity, b.CFrame.LookVector
    local mi, hi = mv:Dot(to), hv:Dot(to)
    local hs = math.abs(hv.Z * to.X - hv.X * to.Z)
    x[1], x[2], x[3], x[4], x[5] = dist / 25, fading((dist - 5) / 8), (mi - hi) / 25, hs / 25, math.abs(mv.Z * to.X - mv.X * to.Z) / 25
    x[6], x[7], x[8] = clamp(off.Y / 10, -2, 2), -(look.X * to.X + look.Z * to.Z), math.sqrt(hi * hi + hs * hs) / 25
    x[9], x[10], x[11], x[12] = fading(now - f.swing), now - f.swing < 1 and f.chain / 5 or 0, fading(now - f.dash), now - f.dash > 1.3 and 1 or 0
    x[13], x[14] = e.was and 1 or 0, e.was and math.min(now - e.guard, 1.5) or 0
    x[15], x[16], x[17], x[18] = f.skill and 1 or 0, fading(now - (f.skillT or -9)), fading(now - (f.castT or -9)), fading(now - f.stun)
    x[19], x[20], x[21] = fading(now - me.swing), now - me.swing < 1 and me.chain / 5 or 0, now - me.dash > 1.3 and 1 or 0
    x[22], x[23], x[24] = m.was and 1 or 0, m.was and math.min(now - m.guard, 1.5) or 0, fading(now - me.stun)
    x[25], x[26] = me.hp / math.max(me.hum.MaxHealth, 1), f.hp / math.max(f.hum.MaxHealth, 1)
    x[27], x[28] = Open.skills(me, dist)
    x[29], x[30] = Open.skills(f, dist)
    for i = 1, 4 do x[30 + i] = math.min(e.h[i], 2) end
    x[35], x[36] = me.chain >= CHAIN and now - me.swing < 1.4 and 1 or 0, 1
    return x
end
function Open.slot(s)   -- the ability with the most to win here
    local slot, top = nil, 0
    for i = 1, 5 do
        local k, info = s.skills[i], me.slots[i] and version(me.slots[i], me.z > 1.5, true)
        if info and k.ready and (bot.mask[SKILL + i] or bot.spare and bot.spare[i]) and not k.counter and k.heal <= 0.02 and (k.gb or not s.foe.blocking) and s.dist <= math.max(k.reach, 6) and (s.foe.z - s.me.z < 9 or k.hitsAir) then
            local value = Skills.chance(info, situation(s.dist, false, s.foe.skill or s.foe.swing, s.foe.blocking)) * (k.dmg + (info.extends and 0.08 or 0.02))
            if value > top then slot, top = i, value end
        end
    end
    return slot
end
function Open.better(a)   -- how much better than foretold it goes against him, beside everything else
    local row, all = Open.bias[a], Open.bias[0]
    -- Four choices a second share the same three seconds, so their number proves little. Without a limit one bad minute ruled the
    -- fight: what was no longer chosen kept its old mark, guarding went from 25 to 84 % of the choices and lost 4 % of a bar each.
    return row and all and row[1] > 0.5 and clamp((row[2] / row[1] - all[2] / all[1]) * row[1] / (row[1] + 100), -0.02, 0.02) or 0
end
function Open.learn(now)   -- three seconds later: better or worse than expected against him
    local q = Open.queue
    while q[1] and now - q[1].t >= 3 do
        local o = table.remove(q, 1)
        local row = Open.bias[o.a] or {0, 0}
        Open.bias[o.a] = row
        local all = Open.bias[0] or {0, 0}   -- a strong enemy makes everything worse: only what differs from that says something about a choice
        Open.bias[0] = all
        local miss = clamp((Skills.net or 0) - o.net, -0.7, 0.7) - o.v
        for _, one in pairs(Open.bias) do one[1] *= 0.985; one[2] *= 0.985 end   -- also what was not chosen: old marks fade
        all[1] += 1; all[2] += miss
        row[1] += 1; row[2] += miss
    end
end
Open.cmds = {HIT, IN, IN, OUT, SIDE, BLOCK, 0, APPROACH, RETREAT, ORBIT_L}
-- What three seconds do not show: where it stands afterwards. 6693 free moments against good players: within 18 studs the bot wins as
-- much as it loses, from 18 on 4 to 9 % of a bar less every 3 s (it takes the same and deals half), and it spent 74 % of them out there,
-- guarding, sidestepping and backing off at 30 to 50 studs. Order of the ten choices.
Open.near = true
Open.pull = {0, 0.03, 0.03, -0.02, 0, -0.01, 0, 0.03, -0.02, 0}
function Open.decide(s, now, danger)
    local foe, mask = target, bot.mask
    if not Open.on or not Open.net or Skills.knobs.open < 0.5 then return nil end
    if Open.foe ~= foe then Open.foe, Open.bias, Open.pick = foe, foe.openBias or {}, nil; foe.openBias = Open.bias; table.clear(Open.queue) end
    Open.watch(me, now); Open.watch(foe, now); Open.learn(now)
    local began = foe.dash + foe.swing + (foe.skillT or 0) + (blocking(foe) and 1 or 0)   -- he started something: think again
    if not Open.pick or now - Open.t >= 0.25 or began ~= Open.began then
        local q = Open.forward(Open.scale(Open.see(foe, now)))
        local d, fist, slot = s.dist, s.me.m1Cd <= 0, Open.slot(s)
        local aside = bot.aside or ORBIT_L
        local may = {fist and mask[HIT] and d < math.max(9, s.m1 or 8) + clamp(s.closing * 0.2, 0, 5), fist and mask[IN] and d > 12 and d < 38 and not s.foe.blocking, mask[IN] and d > 9, mask[OUT], mask[SIDE],
            mask[BLOCK] and not (danger and danger.gb), slot ~= nil, mask[APPROACH] and d > 4, mask[RETREAT], mask[aside]}
        local best, top = nil, -math.huge
        for a = 1, 10 do
            local v = q[a] + Open.better(a) + (Open.near and d > 18 and Open.pull[a] or 0) + (a == Open.pick and 0.004 or 0)   -- a little loyalty, or it trembles between equals
                + (math.random() + math.random() - 1) * 0.012
            if may[a] and v > top then best, top = a, v end
        end
        Open.pick, Open.t, Open.began, Open.useSlot, Open.fresh = best, now, began, slot, true
        if best and #Open.queue < 20 then table.insert(Open.queue, {t = now, a = best, v = q[best], net = Skills.net or 0}) end
    end
    local a = Open.pick
    if not a then return nil end
    Open.picked = (Open.picked or 0) + 1
    bot.why = "open"
    if a == 7 then
        if mask[SKILL + Open.useSlot] or bot.spare[Open.useSlot] then return SKILL + Open.useSlot end
        Open.pick = nil; return APPROACH
    elseif a == 10 then return bot.aside or ORBIT_L
    elseif a == 6 then bot.guardTill = now + 0.25
    elseif (a >= 2 and a <= 5) and now - me.dash < 0.6 and me.dash >= Open.t - 0.05 then return a == 4 and RETREAT or APPROACH end   -- that dash is done
    return Open.cmds[a]
end
function Open.scale(x)
    local out, d = Open.scaled or table.create(36, 0), Open.net
    Open.scaled = out
    for i = 1, 36 do out[i] = clamp((x[i] - d.mean[i]) / d.std[i], -4, 4) end
    return out
end
Open.load()
Skills.firm = {open = true, ["keep clear"] = true, ladder = true, again = true, execute = true, flight = true, ["dash guard"] = true, lunge = true, ["wait for dash"] = true}   -- no choice but a must: the judge once stood still for the 2 s of Checkmate
function Skills.second(now)
    local info = me.skillInfo
    if not (me.skill and info and (info.again or info.double)) then return nil end
    if now - me.skillT < 0.3 or now - me.skillT > 5 then return nil end
    if not info.again then
        if type(info.tap) ~= "table" then info.tap = {{0, 0}, {0, 0}} end
        if bot.second ~= me.skillT then
            bot.second = me.skillT
            local function score(row) return (row[2] + 0.05) / (row[1] + 1) + 0.08 * math.sqrt(math.log(info.tap[1][1] + info.tap[2][1] + 2) / (row[1] + 1)) end
            bot.secondArm = score(info.tap[2]) >= score(info.tap[1]) and 2 or 1
            for i = #casts, 1, -1 do if casts[i].f == me and casts[i].info == info then casts[i].arm = bot.secondArm; break end end
        end
        if bot.secondArm == 1 then return nil end
    end
    for i = 1, 5 do
        local slot = me.slots[i]
        if slot and (slot.item.Name == me.skill or slot.name == me.skill or slot.info == info) then return SKILL + i end
    end
    return nil
end
-- My launching hit landed: he rises with me, but is shown on the ground for another 0.3 to 0.5 s, 10 to 15 studs below. Going by that
-- picture lost all three launches of a recorded match; people swing again anyway and land 83 % about 0.7 s after the launch.
function Skills.rising(now)
    local run = me.run
    if me.swingKind ~= "up" or not run or run.victim ~= target or now < me.stun or immune(target) then return false end
    local since, off = now - me.upT, target.root.Position - me.root.Position
    return since > (me.chain >= CHAIN and 0.5 or 0.35) and since < 1.35 and run.t > me.upT + 0.05 and me.z > 6
        and (off * Vector3.new(1, 0, 1)).Magnitude < 12 and off.Y < 9   -- the judge never saw this picture: no say in it
end
-- How good players build every long combo (Maka 40 of 46 times, most other characters too): three M1s, the fourth as an uptilt that lifts
-- both, the fifth as a slam, and an ability before landing. He lies there for 0.9 s (144 recorded slams) and the string starts again.
-- The fifth hit as a launcher throws him up alone instead.
function Skills.after(s, left)   -- the ability that goes on best with somebody who lies on the ground
    local slot, top = nil, 0
    for i = 1, 5 do
        local k, info = s.skills[i], slotInfo[i]
        if info and (k.ready or me.slots[i] and me.slots[i].cd >= 20) and not k.counter and k.heal <= 0.02 and not info.flies and not info.charge and k.delay <= left + 0.05 then
            local goes = info.hold and 0.25 or Skills.link(me.char, "down", info.name) > 0 and 0.16 or info.extends and 0.12 or 0
            local value = Skills.chance(info, situation(6, true, false, false)) * (k.dmg + goes)
            local sure, tries = Skills.truth(me.char, "down", plain(info.name or ""), left, k.delay)
            if tries >= 3 then value *= sure; if sure < 0.45 then goes = 0 else goes = math.max(goes, 0.1) end end
            if goes > 0 and value > top then slot, top = i, value end
        end
    end
    return slot
end
function Skills.tower(s, now)
    local m, f, run, mask = s.me, s.foe, me.run, bot.mask
    if Skills.knobs.tower < 0.5 or m.stun > 0 or m.acting or not run or run.victim ~= target or f.iframe then return nil end
    if me.swingKind == "down" and me.chain >= CHAIN and now - me.swing < 0.3 and run.t < me.swing and m.air then return DOWN end   -- on its way
    if me.swingKind == "down" and me.chain >= CHAIN and run.t > me.swing and now - me.swing < 1.6 and me.skillT < me.swing then
        local left = math.max(f.stun, f.z > 2 and 0.9 or 0)   -- still falling: the long stun begins when he lands
        if left <= 0 or m.locked then return left > 0 and APPROACH or nil end
        local slot = f.z < 3 and Skills.after(s, left)
        if slot then
            local k = s.skills[slot]   -- people press 0.6 to 0.75 s after the slam, still falling: it comes out beside him
            local fall = m.z > 2 and math.max(0, -me.root.AssemblyLinearVelocity.Y) * math.min(k.delay, 0.25) or 0
            if mask[SKILL + slot] and s.dist - fall <= math.max(k.reach, 8) and (m.z < 17 or k.delay > left - 0.3) then return SKILL + slot end
            return APPROACH
        end
        return s.dist < (s.m1 or 8) and m.m1Cd <= 0 and mask[HIT] and HIT or APPROACH
    end
    if me.swingKind == "up" and me.chain == CHAIN - 1 and run.t > me.upT + 0.05 and now - me.upT < 1.3 and me.skillT < me.upT then   -- on the way up: nothing but the slam
        local off = target.root.Position - me.root.Position
        if (off * Vector3.new(1, 0, 1)).Magnitude > 14 then return nil end
        if now - run.t > 0.36 and f.z < 3 and m.z < 3 then return nil end   -- nobody rose: it was a plain hit, go on with the string
        if m.air and mask[DOWN] and now - me.upT > 0.5 and (math.abs(off.Y) < 7 or now - me.upT > 0.8) then return DOWN end
        return HOLD
    end
    -- space goes down while the third is still on its way, or it comes too late for the fourth
    local third = m.combo == CHAIN - 3 and me.chain == CHAIN - 2 and me.swingKind == "hit" and now - me.swing > 0.05 and now - me.swing < 0.37
    if (m.combo == CHAIN - 2 or third) and not m.air and f.z < 4 and f.stun > 0.05 and now - run.t < 0.6 and s.dist < (s.m1 or 8) and m.m1Cd <= 0 and mask[UPTILT]
        and f.hp > 0.08 and Skills.launches() and Skills.after(s, 0.9) then return UPTILT end   -- the slam itself does 1 %, a plain fifth 7: only for what comes after
    return nil
end
-- Some links only hold when the next punch waits: after Witch Hunt 29 of 29 a second later, 0 of 11 pressed at once.
function Skills.soon(now)
    local from = Skills.from()
    if not from or Facts.held == nil then return false end
    local _, _, early = Skills.truth(me.char, from, "m1")
    return early > 0 and now - me.run.t < early - 0.05 and target.stun > now + 0.1
end
function Skills.combo(s, now)
    local m, f, mask = s.me, s.foe, bot.mask
    local run = me.run
    local up = now - me.upT < 1.2 and run ~= nil and run.victim == target and now - run.t < 1.3 and f.z > 3   -- both in the air after my launch
    if bot.flung and now - bot.flung.t > 1.7 then   -- did it go on after the fling?
        local row = type(bot.flung.info.fling) == "table" and bot.flung.info.fling or {0, 0}
        bot.flung.info.fling = row
        row[1] += 1; if run and run.t > bot.flung.t + 0.1 then row[2] += 1 end
        bot.flung, brainDirty = nil, true
    end
    local over = Skills.bridge(s, now) or Skills.chase(s, now) or Skills.tower(s, now)
    if over then return over end
    local info = me.past or me.skillInfo
    if info and info.hold and now - math.max(me.pastT or -9, me.skillT) < (info.lock or 1) and f.stun > 0 then   -- he is held, I am free in a moment: be close and press
        return s.dist > 5 and APPROACH or HIT
    end
    -- the fifth hit is on its way: nothing else gets out before it lands, and letting go of space would kick him away instead
    -- some characters swing without an animation (Gilgamesh): their fifth hit shows in the game's own marker
    if me.chain >= CHAIN and now - me.swing < 0.3 and m.stun <= 0 and not (run and run.t > me.swing + 0.1) and s.dist < math.max(11, s.m1 or 8) then return me.swingKind == "up" and UPTILT or HIT end
    if me.chain >= CHAIN and me.swingKind == "up" and m.locked and now - me.swing < 1.3 and run and run.victim == target and run.t > me.swing + 0.1 then return APPROACH end
    if me.chain >= CHAIN and me.swingKind == "up" and now - me.swing > 0.18 and now - me.swing < 1.3 and run and run.victim == target and run.t > me.swing + 0.1
        and m.stun <= 0 and not m.acting and not m.locked and not f.iframe then   -- flung up: go after him with what reaches
        local slot, top = nil, 0.1
        for i = 1, 5 do
            local info = slotInfo[i]
            if info and me.slots[i] and me.slots[i].cd >= 20 and mask[SKILL + i] and not s.skills[i].counter and s.skills[i].heal <= 0.02 then
                local value = Skills.flings(info) * ((info.dmg or 0.1) + 0.3)
                if value > top then slot, top = i, value end
            end
        end
        if slot and now - me.swing < (slotInfo[slot].wait or math.max(0, 0.95 - (slotInfo[slot].delay or G_DELAY))) then return APPROACH end   -- it reaches him at the peak or on the way down
        if slot and s.dist > math.max(s.skills[slot].reach, 12) then slot = nil end
        if slot then bot.flung = bot.flung or {info = slotInfo[slot], t = now}; return SKILL + slot end
        -- nothing reaches him up there: both float, and the next M1 lands 0.7 s after the throw (people: 28 of 39 went on so; the bot waited, 0 of 4)
        if now - run.t > 0.5 and s.dist < math.max(11, s.m1 or 8) and math.abs(f.z - m.z) < 9 then return HIT end
        return s.dist > 11 and mask[IN] and IN or APPROACH
    end
    if (f.stun <= 0 and not up) or f.iframe or m.stun > 0 or m.locked then return nil end
    local level = math.abs(f.z - m.z)
    local tech = run and run.victim == target and run.tech or nil
    if tech and not m.acting and (s.dist >= 8 or level >= 7) then   -- an ability threw him: follow the way that worked best
        if tech.after == 2 and s.dist > 7 and mask[IN] then return IN end
        if tech.after == 3 and f.z > 5 and mask[JUMP] then return JUMP end
    end
    if m.acting then   -- my ability has hit and is still ending: already walk in and press, the first free frame counts
        if not (run and run.victim == target and run.t > me.skillT) then return nil end
        if Skills.soon(now) then return s.dist > 4 and APPROACH or HOLD end
        return s.dist < math.max(11, s.m1 or 8) and level < 9 and HIT or APPROACH
    end
    local near = s.dist < (s.m1 or 8) and level < 9 and m.m1Cd <= 0
    if Skills.soon(now) then return s.dist > 4 and APPROACH or HOLD end
    local function fit(left)   -- the best ability that lands while the stun lasts
        local slot, top = nil, 0
        for i = 1, 5 do
            local k, info = s.skills[i], slotInfo[i]
            if info and k.ready and mask[SKILL + i] and not k.counter and k.heal <= 0.02 and s.dist <= k.reach and (f.z - m.z < 9 or k.hitsAir)
                and (k.delay <= left or (info.n or 0) == 0 and info.extends) then
                local value = Skills.mine1(info, situation(s.dist, true, false, false), s.dist, true) * (k.dmg + (info.extends and 0.12 or 0.04))
                if value > top then slot, top = i, value end
            end
        end
        return slot
    end
    -- knocked away and still stunned: 15 to 22 studs, more than 0.6 s left, a dash at once went on 58 % (38), anything else 39 % (74)
    if not up and s.dist > 14 and s.dist < 24 and f.stun > 0.45 and level < 9 and mask[IN] and not fit(f.stun) then return IN end
    if up then
        -- the ladder: an ability that extends in the half second after the launch (it starts a new string), then hits in the air
        -- with space held, and the slam as the last one
        if now - me.upT < 1.1 and now - me.upT > 0.15 then
            local slot, most = nil, 0   -- what a good player was seen to connect here
            for i = 1, 5 do
                local k, info = s.skills[i], slotInfo[i]
                local seen = info and k.ready and mask[SKILL + i] and not k.counter and Skills.link(me.char, "up", info.name) or 0
                if seen > most then slot, most = i, seen end
            end
            if slot then return SKILL + slot end
            if near and now - me.upT > 0.5 then return m.combo >= 4 and m.air and mask[DOWN] and DOWN or HIT end
            for i = 1, 5 do
                local k, info = s.skills[i], slotInfo[i]
                if info and info.extends and k.ready and mask[SKILL + i] and not k.counter and k.delay < 0.9 and s.dist <= k.reach and not Skills.wrong(me.char, "up", plain(info.name or ""))
                    and (k.hitsAir or (info.airTry or 0) < 3) then
                    if not k.hitsAir then info.airTry = (info.airTry or 0) + 1 end
                    return SKILL + i
                end
            end
        end
        if near then return m.combo >= 4 and m.air and mask[DOWN] and DOWN or HIT end
        return APPROACH
    end
    -- an ability in the middle of a string ends it (45 of 171 did, a good player 3 of 215): four M1s first, unless it kills
    if near and m.combo >= 1 and m.combo < CHAIN - 1 and f.stun > 0.05 then
        for i = 1, 5 do
            local k = s.skills[i]
            if k.ready and mask[SKILL + i] and not k.counter and k.delay <= f.stun and s.dist <= k.reach and k.dmg >= f.hp then return SKILL + i end
        end
        return mask[UPTILT] and Skills.plan(s) == UPTILT and UPTILT or HIT
    end
    if m.m1Cd <= 0 or s.dist >= 8 then
        local step = Skills.plan(s)
        local shown, slot = Skills.route(s)
        if slot and mask[SKILL + slot] and s.dist <= s.skills[slot].reach then M.shown = (M.shown or 0) + 1; return SKILL + slot end
        if near and shown == "up" and mask[UPTILT] and f.z < 4 and m.combo >= 1 then step = UPTILT
        elseif near and shown == "down" and m.air and mask[DOWN] then step = DOWN
        elseif near and shown == "m" and m.combo < 4 and step ~= DOWN and not (step and step > SKILL and step <= SKILL + 5) then step = HIT end
        if step and step > SKILL and step <= SKILL + 5 and mask[step] then return step end
        if step == APPROACH then return s.dist > 12 and mask[IN] and IN or APPROACH end
        if near and (step == HIT or step == UPTILT and mask[step] or step == DOWN and m.air and mask[step]) then return step end
    end
    local slot = fit(f.stun + 0.05)
    if slot then return SKILL + slot end
    if near then return HIT end
    if s.dist > 12 and f.stun > 0.35 and mask[IN] then return IN end
    return s.dist < 10 and m.m1Cd <= 0 and HIT or APPROACH
end
-- Abilities the network may not pick right now: counters nobody walks into, and what never lands from here.
function Skills.veto(s, now)
    local danger, from = threat(now, 0), Skills.from()
    bot.spare = bot.spare or {}; table.clear(bot.spare)
    local sit = situation(s.dist, s.foe.stun > 0, s.foe.skill or s.foe.swing, s.foe.blocking)
    for i = 1, 5 do
        slotInfo[i] = me.slots[i] and version(me.slots[i], me.z > 1.5, true) or nil
        local info, a = slotInfo[i], SKILL + i
        if info and bot.mask[a] then
            if s.skills[i].counter or (info.window or 0) >= 0.5 and s.foe.stun <= 0 and s.dist < 12 then bot.mask[a] = danger ~= nil and danger.dist < 14
            elseif info.flies then bot.mask[a] = false   -- `leap` starts it, everything else flies past him
            elseif info.hold then   -- true on a stunned enemy in reach, wasted on anybody else; an M1 still on its way would cut the stun short
                if s.foe.stun < 0.12 or s.dist > 7.5 or math.abs(s.foe.z - s.me.z) > 7 or now - me.swing < 0.3 and not (me.run and me.run.t > me.swing) then bot.mask[a] = false end
            -- slammed: he is beside me for another 0.25 s, then 20 studs below. Two of three Maka Chops went off up there and hit nothing
            elseif me.swingKind == "down" and s.foe.z > 3 and s.me.z > 6 and now - me.swing + s.skills[i].delay < 0.67 then bot.mask[a] = false
            elseif s.foe.stun > 0 and from and s.skills[i].heal <= 0.02 and s.skills[i].dmg < s.foe.hp and Skills.truth(me.char, from, plain(info.name or ""), s.foe.stun, s.skills[i].delay) < 0.45 then
                bot.mask[a] = false   -- he is free before it lands: go on with what holds
            elseif s.skills[i].heal <= 0.02 then
                local chance, uses = Skills.chance(info, sit)
                -- never for good: another try every ten seconds, and a button that changes its move must be pressed to get to the next one
                local bad = uses >= 8 and chance < Skills.lands[sit + 1] * 0.6 and not me.slots[i].alias and math.abs(now - (info.triedAt or -99)) < 10
                -- a proven way out of combos is kept for that, unless this enemy cannot start one now
                local keep = type(info.esc) == "table" and info.esc[2] > 0 and s.foe.stun <= 0 and s.me.hp > 0.1
                -- wasted from too far away: 12 seconds without it (recorded: a grab from 39 studs)
                local far = s.dist > s.skills[i].reach * 1.15 + math.max(s.closing, 0) * math.min(s.skills[i].delay, 0.8) + 2
                if me.chain >= CHAIN and me.swingKind == "up" and now - me.swing < 1.3 then far = false end
                -- an extender waits for a combo, unless it kills or Skills.open finds it worth more now: Maka Chop at a free enemy landed 26
                -- of 34 times and won 11 % of a bar, and the network wanted an ability in 61 % of the moments one reached, but got 17 %
                local saved = false
                if s.foe.stun <= 0 and not (bot.flung or me.chain >= CHAIN and me.swingKind == "up") and Skills.saved(me.char, info) and s.skills[i].dmg < s.foe.hp and (Skills.idle[info] or 0) < Skills.knobs.keep then saved = true end
                if s.foe.stun <= 0 and not bot.flung and s.dist > (Skills.closeOnly[plain(info.name or "")] or math.huge) and s.skills[i].dmg < s.foe.hp then far = true end
                local no = bad or keep or far or s.foe.iframe and not s.skills[i].evasive
                if no or saved then bot.spare[i] = bot.mask[a] and not no; bot.mask[a] = false end
            end
        end
    end
    -- no punches at somebody out of reach: the network held one a fifth of the time from afar and was open (judge's choices -1.7 +-0.9 % of a bar, 106 times)
    if s.dist > math.max(9, s.m1 or 8, Skills.knobs.lunge) + clamp(s.closing * 0.15, 0, 5.5) + 1 then bot.mask[HIT], bot.mask[UPTILT], bot.mask[DOWN] = false, false, false end
    -- pressed and nothing came out: 74 s of an hour were lost standing there
    local tried = bot.tried
    if tried and now - math.max(tried.t, me.swing + M1_GAP) > 0.35 and now - tried.last < 0.3 and me.skillT < tried.t then bot.off, bot.offT, bot.tried = tried.slot, now + 1.2, nil end
    if bot.off and now < bot.offT then bot.mask[SKILL + bot.off] = false end
    -- awakening that did not take: not again for a while instead of standing still for it
    if bot.cmd == AWAKEN and not s.me.mode then
        bot.wakeT = bot.wakeT or now
        if now - bot.wakeT > 0.2 then bot.wakeOff, bot.wakeT = now + 1.5, nil end   -- 0.5 s of standing still each time were hits
    else bot.wakeT = nil end
    -- it refills all health: early throws a health bar away
    if now < (bot.wakeOff or 0) or s.me.hp >= Skills.knobs.wake then bot.mask[AWAKEN] = false end
end

-- Numbers and rules that suit one character better than another. games/aba/tools/improve.py tries them night after night with this
-- very module in the simulator and writes the winners to aba_knobs.json, character by character. 1 = this rule is on.
Skills.usual = {wake = 0.55, temp = 0.2, calm = 0.3, guard = 0.35, hold = 0.6, dashguard = 0.35, dashin = 1, flyin = 1, dodge = 0, open = 1, rushfar = 13, reach = 8, opener = 0, sure = 0.95, early = 1, fists = 1, swing = 1, string = 1, answer = 1,
    approach = 1, freed = 1, chase = 1, rush = 1, pick = 1, away = 1, punish = 1, lunge = 13, poke = 0.15, pokefar = 18, spend = 1, thrift = 1, nearer = 1, keep = 6, late = 24, calmway = 1, respond = 1, dare = 0.25, margin = 0.08, tower = 0}   -- wake: awaken below this much health; opener: 0 = found out life by life
Skills.knobs = table.clone(Skills.usual)
function Skills.tuned(char)
    local data = readJson("aba_knobs.json")
    local row = data and char and data[char]
    local knobs = table.clone(Skills.usual)
    for key, value in pairs(type(row) == "table" and row or {}) do if knobs[key] and type(value) == "number" and value == value then knobs[key] = value end end
    Skills.knobs = knobs
end
Skills.closeOnly = {soulrend = 14}   -- at a free enemy: net +0.12 of a health bar from closer (20 uses), -0.05 from further away (33)
-- Trading M1s. 440 recorded swings at free enemies: who swings first lands 74 % when the other one swings a moment later, who swings
-- second 8 %; the answer to a swing that missed lands 76-91 %. So: first whenever he will be in reach, guard one that is already on
-- its way, and hit back the moment it is over.
-- The last hit of an M1 string breaks a guard, and he may hold it back until the guard is up: a broken guard is a full combo.
-- 1 while it is swinging, 2 while his next swing would be that hit, nil otherwise.
function Skills.finisher(f, now)
    if f == me or not alive(f) or now < f.stun or gap(me, f) > 15 then return nil end
    local late = now - f.swing
    if f.chain >= CHAIN then return late < 0.3 and 1 or nil end
    return f.chain == CHAIN - 1 and late < 1.6 and 2 or nil
end
-- Every decision passes here: no guard where it can be broken. Hit first, else a dash (it cannot be hit), a parry, or out of reach.
function Skills.unguard(cmd, now)
    if cmd ~= BLOCK then return cmd end
    local worst, by = nil, nil
    for _, f in pairs(fighters) do
        local kind = f.hum and hostile(f) and Skills.finisher(f, now)
        if kind and (not worst or kind < worst) then worst, by = kind, f end
    end
    if not worst then return cmd end
    local t = threat(now, 0)
    -- something that a guard does stop lands before he can swing again
    if worst == 2 and now - by.swing < M1_LAND + 0.01 then return cmd end   -- the fourth itself
    if worst == 2 and t and not t.gb and (t.by ~= by or t.start == by.swing) and t.lands >= now and t.lands < by.swing + M1_GAP + M1_LAND then return cmd end
    bot.guardTill, bot.why = 0, "breaker"
    M.unguarded = (M.unguarded or 0) + 1
    local mask, dist = bot.mask, gap(me, by)
    if worst == 2 and by == target and dist < 9 and mask[HIT] and not blocking(by) and now - me.swing > M1_GAP then return HIT end
    for i = 1, 5 do
        local slot = me.slots[i]
        if slot and slot.cd >= 20 and mask[SKILL + i] and tostring(slot.name):find("Parry", 1, true) then return SKILL + i end
    end
    local shield = Adapt.shield({me = {locked = me.flags.NoAttack ~= nil, acting = me.skill ~= nil}})
    if shield then return SKILL + shield end
    if mask[SIDE] then return worst == 1 and SIDE or OUT end
    return mask[RETREAT] and RETREAT or HOLD
end
-- A guard once up stays up for a while. Good players hold theirs 0.6 to 0.7 s (1577 recorded), the bot let go after 0.2 and was opened
-- within 0.7 s after every third one. Let go at once for somebody stunned, a guard breaker, or a hit that has a reason.
Skills.letgo = {open = true, lunge = true, fists = true, read = true, punish = true, combo = true, press = true, breaker = true, flight = true, ladder = true, summon = true, stunned = true}
function Skills.hold(s, cmd, now)
    if cmd == BLOCK or not blocking(me) then
        if not blocking(me) then bot.guardUp = nil elseif not bot.guardUp then bot.guardUp = now end
        return cmd
    end
    bot.guardUp = bot.guardUp or now
    if now - bot.guardUp >= Skills.knobs.hold or not bot.mask[BLOCK] or s.foe.stun > 0 or s.foe.iframe or s.foe.blocking or s.dist > 50 or Skills.letgo[bot.why or ""] then return cmd end
    if cmd == AWAKEN or (bot.why or ""):sub(1, 6) == "answer" then return cmd end
    local t = threat(now, 0)
    if t and t.gb then return cmd end
    bot.why = "hold"
    return BLOCK
end
-- M1s that fly and track (Gilgamesh: 15 of 24 landed from more than 12 studs): stay where only mine reach. They are shot at a
-- guard (chip, and the fifth breaks it), at somebody casting and at somebody above or below. Between two shots it steps away.
function Skills.shoot(s, now, danger)
    local m, f, mask = s.me, s.foe, bot.mask
    local range = s.m1 or 8
    if range <= 12 or f.iframe or s.dist > range + 1 or s.dist < 9 or math.abs(f.z - m.z) > 24 or m.locked then return nil end
    if danger and danger.lands - now < 0.5 then return nil end
    if m.m1Cd <= 0 and mask[HIT] then return HIT end
    if me.chain >= CHAIN and now - me.swing > 0.35 then   -- the pause after the fifth: time for an ability
        local slot = Skills.pick(s, slotInfo, now)
        if slot and mask[SKILL + slot] then return SKILL + slot end
    end
    if s.dist < 17 and mask[RETREAT] then return RETREAT end
    return mask[bot.aside or ORBIT_L] and (bot.aside or ORBIT_L) or nil
end
-- An ability that is out as fast as an M1 and hardly misses from here is the better first hit: it hurts more and starts the combo
-- (Meruem's Tail Flick lands after 0.2 s, 7 of 7, and sat ready for 22 s). Any character's, known by its measured time.
function Skills.quick(s)
    local best, top = nil, 0
    for i = 1, 5 do
        local k, info = s.skills[i], me.slots[i] and version(me.slots[i], me.z > 1.5, true)
        if info and k.ready and bot.mask[SKILL + i] and not k.counter and k.heal <= 0.02 and not info.flies and not info.hold and info.fast
            and s.dist <= math.min(k.reach, 12) and k.dmg > 0.05 and math.abs(s.foe.z - s.me.z) < 6 and k.dmg > top then best, top = i, k.dmg end
    end
    return best
end
function Skills.fists(s, now, danger)
    local m, f, mask = s.me, s.foe, bot.mask
    if f.stun <= 0 then
        local shot = Skills.shoot(s, now, danger)
        if shot then return shot end
    end
    if f.stun > 0 or f.iframe or f.armor or f.skill or m.m1Cd > 0 or not mask[HIT] or math.abs(f.z - m.z) > 7 then return nil end
    if danger and (danger.by ~= target or danger.start ~= target.swing) and danger.lands - now < 0.45 then return nil end   -- something worse is coming
    local late = now - target.swing
    if late < 0.21 then   -- too late to be first
        if s.dist < 11 and late < 0.14 then   -- his string starts: the counter takes it, learned like everything else
            if Adapt.swingT ~= target.swing then
                Adapt.swingT = target.swing
                local key = tostring(target.char) .. "|m1"
                Adapt.swingArm = Adapt.shield(s) and Adapt.choose(key, {counter = 0.06, guard = 0.03}, target) or nil
                if Adapt.swingArm then Adapt.start("m1", key, Adapt.swingArm, target, now, 0.9) end
            end
            local slot = Adapt.swingArm == "counter" and Adapt.shield(s)
            if slot then bot.why = "counter"; return SKILL + slot end
        end
        if target.chain >= CHAIN then return nil end   -- a guard does not hold his fifth
        if Skills.knobs.string >= 0.5 and s.dist < 11 and mask[BLOCK] then bot.guardTill = target.swing + 0.21; return BLOCK end
        return nil
    end
    bot.guardTill = 0
    local quick = not f.blocking and Skills.quick(s)
    if quick then return SKILL + quick end
    if late < 0.5 or target.chain >= CHAIN and late < M1_GAP + M1_REST then   -- the parry; after his fifth he can do nothing for a while
        return s.dist < math.max(9, s.m1 or 8) and HIT or s.dist < 16 and APPROACH or nil
    end
    if not f.blocking and (s.m1 or 8) > 8 and s.dist < s.m1 and s.dist > 5 then return HIT end   -- shoots its M1s: from out of his reach, always
    if f.blocking or bot.arm == "bait" and s.dist > 6 then return nil end
    -- people open from 9 to 18 studs, running: 0.7 to 1 M1 a second there, the bot 0.02. It lands half the time (recorded, both)
    if Skills.knobs.lunge > 0 and s.closing > 8 and s.dist > 8 and s.dist < Skills.knobs.lunge then return HIT end
    -- an ability opens better than an M1 (34-52 % against 23-30 %) and hurts three times as much
    local slot = s.dist > 4 and Skills.pick(s, slotInfo, now)
    if slot and mask[SKILL + slot] and math.random() < Skills.eager() then return SKILL + slot end
    return Skills.knobs.swing >= 0.5 and s.dist - s.closing * 0.2 < Skills.knobs.reach and s.dist < 14 and HIT or nil
end
-- Getting out of a combo. An evasive ability works while stunned; the game marks only some of them, so ready abilities are tried
-- while a combo runs and the ones that come out are remembered (`esc`: tries, worked). Not wasted on a single hit.
function Skills.escape(s, now)
    local m, f, e = s.me, s.foe, bot.esc
    if e then
        local out = me.skillT > e.t and me.skillT < e.till - 0.03
        if not out and now - e.t < 0.35 then return nil end
        e.info.esc[1] += 1
        if out then
            e.info.esc[2] += 1; e.info.evasive = true
            Log.info("escaped a combo with " .. tostring(e.info.name))
        end
        brainDirty, bot.esc = true, nil
        if out then return nil end
    end
    if m.stun < 0.15 or m.acting or me.flags.UsingSkill or not (f.combo >= 2 or m.hp < 0.35 and f.combo >= 1) then return nil end
    local pick, info, top = nil, nil, -1
    for i = 1, 5 do
        local slot = me.slots[i]
        local move = slot and version(slot, me.z > 1.5, true)
        if move and slot.cd >= 20 then
            local esc = type(move.esc) == "table" and move.esc or {0, 0}
            move.esc = esc
            local score = (esc[2] > 0 and 3 or 0) + (move.evasive and 2 or 0) + 1 / (esc[1] + 1)
            if (move.evasive and not (esc[1] >= 6 and esc[2] == 0) or esc[1] < 3 or esc[2] > 0) and score > top then pick, info, top = i, move, score end
        end
    end
    if not pick then return nil end
    bot.esc = {info = info, t = now, till = me.stun}
    return SKILL + pick
end
-- Learning inside the fight. The network is trained before it; people change what they do every few seconds. Every answer to an
-- attack and every way to approach is a small experiment, judged by the health both lost until it is over. What this opponent
-- punishes is dropped after one or two tries, what works is repeated until it stops working (old results fade fast).
-- brain.adapt keeps the averages per enemy character; `own` is this very opponent, this session only, never saved.
-- `own` stays in the brain file on this PC, so a rival is known again next time; it starts softer, people change.
Skills.adapt = Adapt
if type(brain.rivals) ~= "table" then brain.rivals = {} end
do
    local count = 0
    for id, keys in pairs(brain.rivals) do
        count += 1
        if count > 40 or type(keys) ~= "table" then brain.rivals[id] = nil else for _, rows in pairs(keys) do for _, row in pairs(rows) do row[1] = math.min(row[1], 2) end end end
    end
    Adapt.own = brain.rivals
    if (brain.style.split or 0) < 1 then   -- ways in were kept per own character only: their average is the start for a new one
        brain.style.split, brainDirty = 1, true
        for key, rows in pairs(table.clone(brain.adapt)) do
            local shared = key:match("^[^|>]+(>.*)$")
            if shared and type(rows) == "table" then
                local sum = brain.adapt[shared] or {}
                brain.adapt[shared] = sum
                for arm, row in pairs(rows) do
                    local was = sum[arm] or {0, 0}
                    sum[arm] = {was[1] + row[1], (was[1] * was[2] + row[1] * row[2]) / math.max(was[1] + row[1], 0.01)}
                end
            end
        end
    end
end
-- Five sources: this rival and everybody, both with my character ("Toji::Zoro|toru|far", "Toji>Zoro|far"); the same two over all my
-- characters; the recordings. The last three only say where to start: what Toji's Knife answers, Gilgamesh has to dash away from.
function Adapt.rows(key, foe, make, char)
    local id = foe.player and tostring(foe.player.UserId) or "0"
    local mine = (char or tostring(me.char)) .. (key:sub(1, 1) == ">" and "" or "::") .. key
    local function at(root, name)
        if type(root[name]) ~= "table" then
            if not make then return {} end
            root[name] = {}
        end
        return root[name]
    end
    local rival = at(Adapt.own, id)
    return {at(rival, mine), at(brain.adapt, mine), at(rival, key), at(brain.adapt, key), M.answers[key] or {}}
end
Adapt.weights = {{3, 20}, {0.4, 8}, {0.5, 1.5}, {0.5, 1.5}, {1, 4}}   -- per try, and at most; simulated: after 20 good and 3 bad results still picked 8 % (slower rows 17 %)
function Adapt.value(rows, arm, prior)   -- expected health won, and how unsure that is
    local n, sum = 5, 5 * prior
    for i, w in ipairs(Adapt.weights) do
        local row = rows[i][arm]
        if type(row) == "table" then local k = min(row[1] * w[1], w[2]); n += k; sum += k * row[2] end
    end
    return sum / n, 0.2 / math.sqrt(n)
end
function Adapt.choose(key, arms, foe, pool)
    local rows, wide = Adapt.rows(key, foe), pool and Adapt.rows(pool, foe)   -- wide: the same answer to his other attacks
    local best, top = nil, -math.huge
    for arm, prior in pairs(arms) do
        if wide then prior = Adapt.value(wide, arm, prior) end
        local mean, doubt = Adapt.value(rows, arm, prior)
        local score = mean + doubt * (math.random() + math.random() + math.random() - 1.5) * 1.6
        if score > top then best, top = arm, score end
    end
    return best
end
function Adapt.start(kind, key, arm, foe, now, len, pool) Adapt.open[kind] = {char = tostring(me.char), key = key, pool = pool, arm = arm, foe = foe, t = now, till = now + len, net = Skills.net or 0} end
function Adapt.close(kind, now)
    local o = Adapt.open[kind]
    if not o then return end
    Adapt.open[kind] = nil
    if not CFG.BotLearn or kind == "off" and o.arm ~= "press" and not o.used then return end   -- 112 of 257 were never carried out
    local result = clamp((Skills.net or 0) - o.net, -0.6, 0.6)
    if kind == "def" and result == 0 then result = 0.03 end   -- nothing lost
    for _, key in ipairs({o.key, o.pool}) do
        local list = Adapt.rows(key, o.foe, true, o.char)
        for i = 1, 4 do
            local rows = list[i]
            local row = type(rows[o.arm]) == "table" and rows[o.arm] or {0, 0}
            rows[o.arm] = row
            row[1] = row[1] * (i % 2 == 1 and 0.85 or 0.985) + 1
            row[2] += (result - row[2]) / row[1]
        end
    end
    brainDirty = true
    M.adapted = (M.adapted or 0) + 1
    Adapt.last = string.format("%s: %s %+.2f", o.key, o.arm, result)
    Rec.ev(me, "T", Adapt.last)
end
-- Closed when the time is up and no combo runs any more: what followed belongs to the choice.
function Adapt.step(s, now)
    for kind, o in pairs(Adapt.open) do
        if now > o.till + 4 or o.foe ~= target or now > o.till and s.me.stun <= 0 and s.foe.stun <= 0 then Adapt.close(kind, now) end
    end
end
function Adapt.place(dist) return dist < 10 and "near" or dist < 24 and "mid" or "far" end
-- A ready ability that takes the next hit for me and hits back.
function Adapt.shield(s)
    if s.me.locked or s.me.acting then return nil end
    for i = 1, 5 do
        local slot = me.slots[i]
        local info = slot and slot.cd >= 20 and not Skills.refused(slot, clock()) and version(slot, me.z > 1.5, true)
        if info and ((info.window or 0) >= 0.5 or info.counter and not tostring(info.name):find("Parry", 1, true)) then return i, info end
    end
    return nil
end
-- An attack is coming: which answer, decided once per attack.
function Adapt.answer(s, now, danger)
    local name = danger.by.skill or danger.by.past and danger.by.past.name
    if not name then return nil end   -- M1s have their own rules
    if Adapt.start0 ~= danger.start or not Adapt.plan then
        Adapt.start0 = danger.start
        local soon = danger.lands - now
        -- where to start, in health bars: 700 answers of the bot itself, recorded until 2027-01-01
        local near, mid = danger.dist < 10, danger.dist < 24
        local arms = {dash = near and -0.09 or mid and -0.02 or -0.04, back = near and -0.09 or mid and -0.04 or -0.03}
        if danger.dist >= 10 then arms.walk, arms.jump = mid and -0.15 or -0.08, mid and -0.11 or -0.04 end   -- near: -0.16 each (38 answers) against -0.09 (69)
        if not danger.gb then arms.block = near and -0.06 or 0.01 end
        if s.dist < 9 and danger.by == target and soon > 0.3 and not s.foe.armor and not s.foe.iframe then arms.hit = soon > 0.45 and -0.02 or -0.11 end
        if s.dist > 14 and soon > 0.35 then arms.through = -0.09 end   -- dash past it and be on him while he recovers
        if arms.block and danger.dist >= 10 then arms.dash, arms.walk, arms.jump, arms.through = nil, nil, nil, nil end   -- 0.4 to 1.2 s away: guard +0.6, all of these -4 to -15
        if soon < 0.2 and danger.gb then   -- nothing gets away from that any more: hit him while he does it, or be on the way out
            arms = s.dist < 9 and danger.by == target and {hit = 0.02, back = -0.02} or {back = 0.01, dash = 0}
        end
        -- Against the same ability from the same distance (619 casts at a free bot) every dodge did worse than anything else: dash -6.6
        -- +-2.1 % of a bar, jump -4.4, back -3.2, through -2.6, and it was hit more often; guard +1.3, the learned open play +2.0.
        if Skills.knobs.dodge < 0.5 then arms.dash, arms.back, arms.walk, arms.jump, arms.through = nil, nil, nil, nil, nil end
        if Adapt.shield(s) then arms.counter = 0.2 end   -- takes nothing and hits back; good Toji players answer nearly everything with Knife
        if next(arms) == nil then Adapt.close("def", now); Adapt.plan = "open"; return "open" end
        local key = tostring(danger.by.char) .. "|" .. plain(name) .. "|" .. Adapt.place(danger.dist)
        Adapt.close("def", now)
        local pool = "*|" .. (danger.gb and "gb|" or "") .. Adapt.place(danger.dist)
        Adapt.plan = Adapt.choose(key, arms, danger.by, pool)
        Adapt.start("def", key, Adapt.plan, danger.by, now, math.max(soon, 0) + 0.7, pool)
    end
    return Adapt.plan
end
-- Nobody is attacking: how to get in. One way for two seconds.
function Adapt.approach(s, now)
    local o = Adapt.open.off
    if o and now < o.till then return o.arm end
    if s.dist < 5 or s.dist > 55 then return nil end
    Adapt.close("off", now)
    local shots = 0
    for i = 1, 5 do local k = s.skills[i]; if k.ready and not k.counter and k.heal <= 0.02 and k.reach >= 20 then shots += 1 end end
    local arms = {press = s.dist < 24 and s.dist > 10 and -0.05 or 0, bait = (s.m1 or 8) > 12 and (Skills.knobs.calmway < 0.5 or s.dist < 10) and 0.01 or nil, circle = s.dist < 10 and 0 or nil, skill = shots > 0 and 0.03 or nil, dash = s.dist > 9 and 0 or nil, zone = shots > 1 and 0.01 or nil}
    local key, pool = ">" .. tostring(target.char) .. "|" .. Adapt.place(s.dist), ">|" .. Adapt.place(s.dist)   -- `rows` puts my character in front
    local arm = Adapt.choose(key, arms, target, pool)
    Adapt.start("off", key, arm, target, now, 2, pool)
    return arm
end
function Adapt.move(s, now, danger)
    local mask, arm = bot.mask, Adapt.approach(s, now)
    bot.arm = arm
    if not arm or arm == "press" then return nil end
    if (arm == "skill" or arm == "zone") and not s.foe.blocking then
        local slot = Skills.pick(s, slotInfo, now)
        if not slot then   -- the best one that reaches, in a good moment or not
            local top = 0
            for i = 1, 5 do
                local k = s.skills[i]
                if k.ready and not k.counter and k.heal <= 0.02 and s.dist <= k.reach and mask[SKILL + i] and k.dmg > top then slot, top = i, k.dmg end
            end
        end
        if slot and mask[SKILL + slot] then return SKILL + slot end
        if arm == "zone" and s.dist < 24 then return mask[RETREAT] and RETREAT or nil end
        return nil
    elseif arm == "bait" then   -- stay just out of reach until he misses; `fists` punishes that
        if s.dist < 12 then return mask[RETREAT] and RETREAT or nil end
        return s.dist > 17 and mask[APPROACH] and APPROACH or mask[bot.aside or ORBIT_L] and (bot.aside or ORBIT_L) or nil
    elseif arm == "circle" and s.dist < 24 and s.dist > 7 then return mask[bot.aside or ORBIT_L] and (bot.aside or ORBIT_L) or nil
    elseif arm == "dash" and s.dist > 9 and s.dist < 24 and mask[IN] then return IN end
    return nil
end
-- Foresight: what somebody does within the next 0.6 s, from where he stands, whether I am stunned or guarding, and what he did last.
-- Counted over everybody, over his character and over this very person; the closer ones win as soon as they have seen enough.
-- Tested on fights it had not seen: right 55 % of the time against 45 % for the best fixed guess, and "80 %" came true 88 %.
function Skills.foreKeys(f, dist, now)
    local place = dist < 9 and "near" or dist < 16 and "close" or dist < 28 and "mid" or "far"
    local at = place .. "|" .. (now < me.stun and "S" or blocking(me) and "B" or "F")
    local last = at .. "|" .. (f.did and now - f.didT < 1.2 and f.did or "-")
    local char = tostring(f.char)
    return {"*", place, at, last, char .. "|" .. at, char .. "|" .. last, "@" .. (f.player and f.player.UserId or 0) .. "|" .. char .. "|" .. last}
end
function Skills.foresee(f, dist, now)
    local p = {}
    for _, key in ipairs(Skills.foreKeys(f, dist, now)) do
        local counts, total = brain.fore[key], 0
        if type(counts) == "table" then
            for _, n in pairs(counts) do total += n end
            for label in pairs(counts) do p[label] = p[label] or 0 end
            for label, was in pairs(p) do p[label] = ((counts[label] or 0) + 6 * was) / (total + 6) end
        end
    end
    local sum = 0
    for _, slot in pairs(f.slots) do if slot.cd < 19 then p[plain(slot.name)] = nil end end   -- everybody's cooldowns are visible
    for _, v in pairs(p) do sum += v end
    if sum > 0 then for label, v in pairs(p) do p[label] = v / sum end end
    return p
end
function Skills.foreStep(f, dist, now)
    local did
    if f.skillT > (f.seenSkill or 0) and (f.skill == nil or now - f.skillT > 0.06) then
        f.seenSkill = f.skillT
        local info = f.skillInfo or f.past
        if info and now - f.skillT < 1 then did = plain(info.name or "") end
    elseif f.swing > (f.seenSwing or 0) then f.seenSwing = f.swing; did = "m1"
    elseif f.dash > (f.seenDash or 0) then f.seenDash = f.dash; did = "dash"
    elseif blocking(f) and not f.seenBlock then did = "block" end
    f.seenBlock = blocking(f)
    local was = f.watch
    if was and (did or now - was.t > 0.6) then
        for i, key in ipairs(was.keys) do
            local counts = brain.fore[key]
            if type(counts) ~= "table" then counts = {}; brain.fore[key] = counts end
            local total = 0
            for _, n in pairs(counts) do total += n end
            if total > (i >= 7 and 25 or 80) then for label, n in pairs(counts) do counts[label] = n > 0.3 and n * 0.6 or nil end end   -- habits change
            counts[did or "none"] = (counts[did or "none"] or 0) + (i >= 7 and 2 or 1)
        end
        f.watch, brainDirty = nil, true
    end
    if did then f.did, f.didT = did, now end
    if not f.watch and dist < 45 and now > f.stun then f.watch = {t = now, keys = Skills.foreKeys(f, dist, now)} end
end
-- Acting on it before anything is seen: whether guarding, leaving or hitting first pays is measured like every other answer.
function Skills.early(s, now, danger)
    local m, f = s.me, s.foe
    if danger or f.stun > 0 or f.iframe or f.blocking or m.stun > 0 or s.dist > 16 or now - target.swing < 0.5 or (s.m1 or 8) > 12 then return nil end
    local open = Adapt.open.pre
    if not (open and now < open.till - 0.35) then
        local p = Skills.foresee(target, s.dist, now)
        local hits, breaks = s.dist < 13 and p.m1 or 0, 0
        for _, slot in pairs(target.slots) do
            local info, chance = slot.info, p[plain(slot.name)] or 0
            if info and not info.counter and s.dist < (info.reach or 20) then if info.gb then breaks += chance else hits += chance end end
        end
        bot.fore = {hits, breaks}
        if hits + breaks < 0.35 then return nil end
        local kind = breaks > hits * 0.6 and "breaks" or "hits"
        local arms = {go = 0, away = kind == "breaks" and 0.015 or 0, guard = kind == "hits" and 0.02 or nil, first = s.dist < 9 and m.m1Cd <= 0 and 0.02 or nil}
        local key, pool = tostring(target.char) .. "|pre|" .. kind, "*|pre|" .. kind
        Adapt.close("pre", now)
        Adapt.start("pre", key, Adapt.choose(key, arms, target, pool), target, now, 0.75, pool)
        open = Adapt.open.pre
    end
    M.early = (M.early or 0) + 1
    local arm, mask = open.arm, bot.mask
    bot.why = "early " .. arm
    if arm == "guard" and mask[BLOCK] then bot.guardTill = now + 0.15; return BLOCK
    elseif arm == "away" then return mask[RETREAT] and RETREAT or nil
    elseif arm == "first" and mask[HIT] then return HIT end
    return nil
end
-- Stunned: the answer is already held down. The game sends a held M1 again every 0.05 s and the guard key is sent again here, so it
-- comes out in the first free moment on the server. Measured before: in 113 of 263 gaps between two hits nothing came out at all.
function Skills.ready(s, now)
    if s.dist > 18 then return nil end
    if bot.gapHurt ~= me.hurt then
        bot.gapHurt = me.hurt
        local last = target.chain == CHAIN - 1
        local arms = last and {hit = 0.03, dash = 0.03} or {guard = target.skill and -0.1 or -0.02, hit = -0.1, dash = -0.04}
        local key = tostring(target.char) .. "|gap" .. (last and "5" or target.skill and "s" or "")
        bot.gapArm = Adapt.choose(key, arms, target, "*|gap" .. (last and "5" or ""))
        bot.gapKey = key
    end
    bot.gapT, bot.gapRun = now, true
    return bot.gapArm == "hit" and s.dist < 10 and HIT or bot.gapArm == "guard" and BLOCK or nil
end
function Skills.freed(s, now)
    if not bot.gapRun then return nil end
    if now - (bot.gapT or -9) > 0.22 or s.foe.stun > 0 or s.dist > 14 then bot.gapRun = nil; return nil end
    local coming = threat(now, 0)
    if coming and coming.gb and bot.gapArm == "guard" then bot.gapRun = nil; return nil end
    if bot.gapKey then Adapt.start("gap", bot.gapKey, bot.gapArm, target, now, 1, "*|gap" .. (bot.gapKey:sub(-1) == "5" and "5" or "")); bot.gapKey = nil; M.gaps = (M.gaps or 0) + 1 end
    bot.why = "gap " .. tostring(bot.gapArm)
    if bot.gapArm == "dash" then
        bot.gapRun = nil
        return bot.mask[OUT] and OUT or bot.mask[SIDE] and SIDE or nil
    end
    if bot.gapArm == "hit" then return bot.mask[HIT] and s.dist < 10 and HIT or nil end
    bot.guardTill = now + 0.2
    return bot.mask[BLOCK] and BLOCK or nil
end
-- Reading him: the chance that he swings within the next 0.45 s, from what shows before the swing (tools/tells.py, fitted on all
-- recordings; the same list in the same order as `features` there). An M1 lands 0.2 s after it is seen, a guard needs 0.1 s and the
-- way to the server: a poke is only blocked by a guard that went up before it. The weights are corrected to this very person ten
-- times a second while fighting, and kept for the next time: on recordings left out that lowers the error by 4 % after one minute, 15 % after three.
Skills.tellX = table.create(24, 0)
function Skills.tellOf(f, now, x)
    local to = me.root.Position - f.root.Position
    local d = math.max(to.Magnitude, 0.1)
    local v = f.root.AssemblyLinearVelocity
    local w, look = v - me.root.AssemblyLinearVelocity, f.root.CFrame.LookVector
    local ux, uz = to.X / d, to.Z / d
    local c = clamp((w.X * ux + w.Z * uz) / 20, -1.5, 2)
    local dashed, swung = now - f.dash, now - f.swing
    local function b(v) return v and 1 or 0 end
    x[1], x[2], x[3], x[4], x[5], x[6], x[7] = 1, b(d < 5), b(d >= 5 and d < 8), b(d >= 8 and d < 11), b(d >= 11 and d < 14), b(d >= 14 and d < 18), b(d >= 18 and d < 24)
    x[8], x[9], x[10] = c, d < 16 and c or 0, look.X * ux + look.Z * uz
    x[11], x[12] = b(dashed < 0.35), b(dashed >= 0.35 and dashed < 0.9)
    x[13], x[14], x[15], x[16] = b(swung < 0.5), b(swung >= 0.5 and swung < 1), b(swung >= 1 and swung < 2), b(f.chain > 0 and f.chain < CHAIN and swung < 1)
    x[17], x[18], x[19], x[20], x[21] = b(now - (f.castT or -9) < 0.6), b(now >= me.stun and now - me.stun < 0.4), b(now - me.swing < 0.4), b(me.skill ~= nil), b(blocking(me))
    x[22], x[23], x[24] = b(math.abs(to.Y) > 6), b(blocking(f)), math.min(math.sqrt(v.X * v.X + v.Z * v.Z) / 20, 2)
    return x, d
end
function Skills.tell(f, now)
    local tells = Facts.tells
    if not tells then return 0 end
    local id = f.player and tostring(f.player.UserId)
    local own = f.tell
    if not own then   -- what I know about him from before, or nothing
        if type(brain.tells) ~= "table" then brain.tells = {} end
        own = id and type(brain.tells[id]) == "table" and #brain.tells[id] == 24 and brain.tells[id] or table.create(24, 0)
        f.tell, f.tellQ = own, {}
        if id then brain.tells[id] = own end
    end
    local w, q = tells.w, f.tellQ
    local function chance(x) local z = 0; for i = 1, 24 do z += x[i] * (w[i] + own[i]) end; return 1 / (1 + math.exp(-z)) end
    while q[1] and now - q[1].t > tells.ahead do   -- now it is known whether he did
        local old = table.remove(q, 1)
        if CFG.BotLearn and now - old.t < 1.5 then
            local err = (f.swing > old.t and f.swing <= old.t + tells.ahead and 1 or 0) - chance(old.x)
            for i = 1, 24 do own[i] = clamp(own[i] * 0.9998 + tells.rate * err * old.x[i], -3, 3) end
            M.tellN, M.tellErr = (M.tellN or 0) + 1, (M.tellErr or 0.15) * 0.99 + 0.01 * err * err
            brainDirty = true
        end
    end
    local x, d = Skills.tellOf(f, now, Skills.tellX)
    local p = chance(x)
    if d <= 30 and now >= me.stun and now >= f.stun and not f.skill and now - (q[#q] and q[#q].t or -9) > 0.095 then table.insert(q, {t = now, x = table.clone(x)}) end
    return p
end
-- The guard before the poke. Close enough and free to swing, mine goes out first: recorded, that wins more than any defence.
function Skills.poke(s, now, danger)
    local m, f, mask = s.me, s.foe, bot.mask
    local p = Skills.tell(target, now)
    bot.tell = p
    if danger or f.stun > 0 or f.iframe or f.skill or f.blocking or m.stun > 0 or m.acting or s.dist > Skills.knobs.pokefar or math.abs(f.z - m.z) > 9 then return nil end
    if p < Skills.knobs.poke then return nil end
    if s.dist < 8 and m.m1Cd <= 0 and mask[HIT] then return HIT end
    if target.chain >= CHAIN - 1 and now - target.swing < 1.1 then return nil end   -- the fifth goes through a guard
    if not mask[BLOCK] then return nil end
    bot.guardTill = now + 0.25
    return BLOCK
end
-- What to do right now against this very person. Health won over the next 2 s is a straight line of 16 things that can be seen, one
-- line per action. All recordings give the start (tools/respond.py), every own action of this fight is one more observation, and the
-- exact Bayesian update moves the line to this opponent. The draw from what is still unsure decides how much is tried out.
-- On recordings left out, per choice at the bot's own moments: as played -1.2 % of a bar, best answer +3.4 +-1.0, corrected in the fight +4.1 +-1.5.
local Respond = {acts = {"hit", "skill", "dash", "block", "in", "out", "side"}, x = table.create(16, 0), open = {}, on = true, n = 0}
Skills.respond = Respond
Respond.keep = {combo = true, execute = true, again = true, ladder = true, flight = true, breaker = true, ["keep clear"] = true, ["his counter"] = true, punish = true}
function Respond.of(f)
    local start = Facts.respond
    if f.respond or not start then return f.respond end
    local id = f.player and tostring(f.player.UserId)
    if type(brain.respond) ~= "table" then brain.respond = {} end
    local kept = id and brain.respond[id]
    local own = {m = {}, c = {}}
    for a = 1, 7 do
        own.m[a] = type(kept) == "table" and type(kept[a]) == "table" and #kept[a] == 16 and kept[a] or table.clone(start.w[a])
        own.c[a] = table.clone(start.c[a])
    end
    if id then
        local n = 0; for _ in pairs(brain.respond) do n += 1 end
        if not kept and n >= 60 then brain.respond[(next(brain.respond))] = nil end
        brain.respond[id] = own.m
    end
    f.respond = own
    return own
end
function Respond.see(s, now, f)   -- same numbers, same order as `seen` in tools/respond.py
    local x, d = Respond.x, s.dist
    local function b(v) return v and 1 or 0 end
    local p = Skills.tell(f, now)
    local his, mine = 0, 0
    for _, slot in pairs(f.slots) do if slot.cd >= 20 then his += 1 end end
    for _, slot in pairs(me.slots) do if slot.cd >= 20 then mine += 1 end end
    x[1], x[2], x[3], x[4], x[5] = 1, b(d < 6), b(d >= 6 and d < 9), b(d >= 9 and d < 14), b(d >= 14 and d < 20)
    x[6], x[7], x[8], x[9], x[10] = p, d < 9 and p or 0, Skills.tellX[8], Skills.tellX[10], b(blocking(f))
    x[11], x[12], x[13], x[14], x[15] = his / 4, mine / 4, b(me.chain > 0 and me.chain < CHAIN and now - me.swing < 1), b(now >= me.stun and now - me.stun < 0.4), b(now - f.dash < 0.5)
    x[16] = s.me.hp - s.foe.hp
    return x
end
function Respond.learn(own, a, x, y)
    local start = Facts.respond
    local m, c, cx, xcx, mean = own.m[a], own.c[a], table.create(16, 0), 0, 0
    for i = 1, 16 do
        local sum, row = 0, (i - 1) * 16
        for j = 1, 16 do sum += c[row + j] * x[j] end
        cx[i] = sum; xcx += x[i] * sum; mean += m[i] * x[i]
    end
    local err = (y - mean) / (1 + xcx)
    for i = 1, 16 do
        m[i] += cx[i] * err
        m[i] += (start.w[a][i] - m[i]) * start.fade
        local row = (i - 1) * 16
        for j = 1, 16 do
            c[row + j] -= cx[i] * cx[j] / (1 + xcx)
            c[row + j] += (start.c[a][row + j] - c[row + j]) * start.fade
        end
    end
    Respond.n += 1; brainDirty = true
end
-- What I really did, whoever decided it, and what came of it two seconds later.
function Respond.note(s, now, cmd)
    local q = Respond.open
    while q[1] and now - q[1].t > 2 do
        local o = table.remove(q, 1)
        if CFG.BotLearn and now - o.t < 3 and o.f.respond then Respond.learn(o.f.respond, o.a, o.x, clamp((Skills.net or 0) - o.net, -0.6, 0.6)) end
    end
    if not Facts.respond or not target or s.me.stun > 0 or s.foe.stun > 0 or s.me.acting or s.dist > 28 or math.abs(s.foe.z - s.me.z) > 12 then Respond.did = nil; return end
    local a = Respond.class(cmd)
    if a == Respond.did and now - (Respond.didT or 0) < 0.5 then return end
    Respond.did, Respond.didT = a, now
    if Respond.of(target) then table.insert(q, {t = now, a = a, f = target, x = table.clone(Respond.see(s, now, target)), net = Skills.net or 0}) end
end
function Respond.class(cmd)
    return (cmd == HIT or cmd == UPTILT or cmd == DOWN) and 1 or cmd > SKILL and cmd <= SKILL + 5 and 2 or cmd >= IN and cmd <= SIDE and 3 or cmd == BLOCK and 4 or cmd == APPROACH and 5 or cmd == RETREAT and 6 or 7
end
-- `usual`: what the rules and the network want. It only steps in where it expects clearly more: taking every choice, or any small gain, cost 3-6 % of
-- simulated wins, and the line is fitted on what people do, not on what the rules know about this very moment.
function Respond.pick(s, now, usual)
    local m, f, mask = s.me, s.foe, bot.mask
    if not Respond.on or Skills.knobs.respond < 0.5 or f.stun > 0 or m.stun > 0 or m.acting or f.iframe or s.dist > 28 or math.abs(f.z - m.z) > 12 then return nil end
    local own = Respond.of(target)
    if not own then return nil end
    local x, noise = Respond.see(s, now, target), Facts.respond.noise
    if now - (Respond.drawT or -9) > 0.5 then   -- one draw holds for half a second, so it does not waver
        Respond.drawT, Respond.draw = now, Respond.draw or {}
        for a = 1, 7 do Respond.draw[a] = (math.random() + math.random() + math.random() - 1.5) * 2 end
    end
    local slot, worth = nil, 0
    for i = 1, 5 do
        local info = me.slots[i] and version(me.slots[i], me.z > 1.5, true)
        local k = s.skills[i]
        if info and mask[SKILL + i] and k.ready and not k.counter and k.heal <= 0.02 and not info.flies and not info.hold then
            local v = Skills.worthNow(s, k, info)
            if v > worth then slot, worth = i, v end
        end
    end
    local aside = bot.aside or ORBIT_L
    local cmds = {s.dist < 13 and m.m1Cd <= 0 and HIT, slot and SKILL + slot, s.dist > 9 and IN or SIDE, not (target.chain == CHAIN - 1 and now - target.swing < 1.1) and BLOCK, APPROACH, RETREAT, aside}
    local best, top, now0 = nil, -math.huge, -math.huge
    local was = Respond.class(usual)
    for a = 1, 7 do
        if a == was or cmds[a] and mask[cmds[a]] then
            local w, c, v, var = own.m[a], own.c[a], 0, 0
            for i = 1, 16 do
                if x[i] ~= 0 then
                    v += w[i] * x[i]
                    local row, sum = (i - 1) * 16, 0
                    for j = 1, 16 do sum += c[row + j] * x[j] end
                    var += x[i] * sum
                end
            end
            v += Respond.draw[a] * math.sqrt(math.max(var, 0) * noise) * Skills.knobs.dare + (a == Respond.last and 0.006 or 0)
            if a == was then now0 = v end
            if v > top then best, top = a, v end
        end
    end
    Respond.last = best
    if not best or best == was or top - now0 < Skills.knobs.margin then return nil end
    if best == 4 then bot.guardTill = now + 0.25 end
    return cmds[best], Respond.acts[best]
end
-- His ability should have landed and has not: he still charges, or it went past me. He can do nothing until it is over, a hit stops it.
-- Live 2027-01-01: Gon walked around Pain for 2.5 s at 3 studs, until Almighty Push came out.
function Skills.punish(s, now, danger)
    local f, m, mask = s.foe, s.me, bot.mask
    if danger.by ~= target or not target.skill or (danger.late or 0) < 0.2 or f.armor or f.iframe or f.counter or f.blocking or m.locked or m.acting then return nil end
    if math.abs(f.z - m.z) > 7 then return nil end
    if s.dist < math.max(8, math.min(s.m1 or 8, 14)) then return m.m1Cd <= 0 and mask[HIT] and HIT or nil end
    if danger.left < 0.3 then return nil end
    if s.dist > 10 and s.dist < 24 and danger.left > 0.45 and mask[IN] then return IN end
    return s.dist < 8 + danger.left * 20 and mask[APPROACH] and APPROACH or nil
end
-- What the network leaves to these rules: awakening, heals, counters, when to spend an ability, no guarding thin air.
function Skills.reflex(s, pick, now)
    local mask, m, f = bot.mask, s.me, s.foe
    if m.stun > 0 then
        bot.why = "stunned"
        return Skills.escape(s, now) or Skills.ready(s, now)
    end
    local out = Skills.knobs.freed >= 0.5 and Skills.freed(s, now)
    if out then return out end
    bot.esc = nil
    local second = Skills.second(now)
    if second then bot.why = "again"; return second end
    -- somebody I threw is free again after half a second: going after him comes before everything else
    local fly = Skills.knobs.chase >= 0.5 and (Skills.leap(s, now) or Skills.chase(s, now))
    if fly then return fly end
    if not m.acting and not m.locked and m.combo < 4 and Skills.rising(now) then
        bot.why = "ladder"
        return HIT
    end
    local slam = (m.combo == CHAIN - 1 and me.swingKind == "up" or me.swingKind == "down" and me.chain >= CHAIN and now - me.swing < 1.6) and Skills.tower(s, now)
    if slam then bot.why = "ladder"; return slam end
    if m.acting then   -- many abilities only hit what they touch (Toji's Sudden Attack: 0 of 8 while the network walked away)
        local info = me.skillInfo
        return Skills.combo(s, now) or info and not info.counter and ((info.heal or 0) <= 0.02 or (info.dmg or 0) >= 0.02) and not f.counter and APPROACH or nil
    end
    if mask[AWAKEN] and m.hp < Skills.knobs.wake then return AWAKEN end   -- a full health bar, danger or not
    local danger = threat(now, 0)
    local open = Skills.flyIn(s, now, danger)
    if open then return open end
    -- He dashes at me: his M1 lands 0.2 to 0.6 s after the dash began, too soon to answer once it is seen. The bot guarded 5 % of 445
    -- recorded dashes and was opened by 42 %; people who guarded were opened by 19 %.
    if (f.sinceDodge or 9) < Skills.knobs.dashguard and f.stun <= 0 and not f.blocking and not f.skill and s.dist > 4 and s.dist < 45 and (s.closing or 0) > -5 and mask[BLOCK]
        and not (danger and danger.gb) and now - me.swing > 0.3 and now - (bot.lungeT or -9) > 0.6 then   -- not in my own dash punch: no guard comes up there
        bot.why, bot.guardTill = "dash guard", now + Skills.knobs.guard
        return BLOCK
    end
    -- The way in of good players: dash from 20 to 45 studs and punch during the dash. 159 of theirs with the punch inside 0.25 s opened
    -- 63 % and gained 8 % of a bar; the bot dashed without a punch 161 of 185 times and lost 6.5 % each.
    if Skills.knobs.dashin >= 0.5 and f.stun <= 0 and not f.blocking and not f.iframe and not f.counter and (s.m1 or 8) <= 12 and m.m1Cd <= 0 and not m.locked then
        if now - (bot.lungeT or -9) < 0.6 and s.dist < 45 and not (danger and danger.gb and danger.lands - now < 0.3) then bot.why = "lunge"; return HIT end
        if not Open.leads() and s.dist > 16 and s.dist < 38 and s.dist - math.max(s.closing or 0, 0) * 0.3 < 29 and mask[IN] and not danger and not f.skill and math.abs(f.z - m.z) < 6 and not (me.hp < me.hum.MaxHealth * 0.1) then
            bot.why = "lunge"; return IN
        end
    end
    -- His dash punch lands 0.2 s after it is seen and a guard needs 0.1 to 0.2 s: inside its range, with his dash ready and mine not, be
    -- on guard before it comes.
    if not Open.leads() and Skills.knobs.dashin >= 0.5 and f.stun <= 0 and not f.blocking and not f.iframe and not f.skill and not danger and s.facing > 0.5 and (f.sinceDodge or 0) > 1.1
        and s.dist > 11 and s.dist < 34 and not mask[IN] and mask[BLOCK] and not m.air and not Skills.swarm(14) then
        bot.why, bot.guardTill = "wait for dash", now + 0.15
        return BLOCK
    end
    bot.why = "reflex"
    -- keep clear of ultimates, whoever they are aimed at
    bot.avoid = nil
    for _, o in pairs(fighters) do
        if o ~= me and gap(me, o) < (o == target and 34 or 26) and Skills.unleashing(o, now) and hostile(o) then bot.avoid = o end
    end
    -- a helper beside me while I am not in a combo: out of its reach first, in front of him is the only other place to be
    if not bot.avoid and f.stun <= 0 then
        local o, far = Skills.swarm(14)
        if o and (o.skill or far < 11) and (s.dist > 7 or o.skill or far < 7) then bot.avoid = o end
    end
    if bot.avoid then bot.why = "keep clear" end
    -- walking away from one that has already begun beside me: -12.9 % of a bar over 2 s (29 times). Known attacks get the usual answer,
    -- which learns per ability; anything else a dash away.
    if bot.avoid and f.stun <= 0 and gap(me, bot.avoid) < 12 and Skills.unleashing(bot.avoid, now) then
        if danger then bot.avoid, bot.why = nil, "reflex" elseif mask[OUT] then return OUT end
    end
    if bot.avoid and mask[RETREAT] then
        return danger and not danger.gb and danger.lands - now < 0.35 and mask[BLOCK] and BLOCK or RETREAT
    end
    for i = 1, 5 do   -- it ends the fight, guard or not
        local k = s.skills[i]
        if k.ready and k.dmg >= 1 and mask[SKILL + i] and s.dist <= k.reach and not f.iframe and not f.counter and (math.abs(f.z - m.z) < 9 or k.hitsAir) then bot.why = "execute"; return SKILL + i end
    end
    Adapt.step(s, now)
    -- a guard that went up stays up until the attack is over: dropping it early takes the hit it was for
    -- he waits for a hit to answer: give him none
    if target.flags.Counter and f.stun <= 0 and not danger then
        bot.why = "his counter"
        return s.dist < 15 and mask[RETREAT] and RETREAT or mask[bot.aside or ORBIT_L] and (bot.aside or ORBIT_L) or nil
    end
    if not danger and f.stun <= 0 and not f.iframe and s.dist < 50 and Open.leads() then
        local on = Skills.combo(s, now)   -- he is up in the air, or held: not open play
        if on then bot.why = "combo"; return on end
        local open = Open.decide(s, now, danger)
        if open then return open end
    end
    Skills.respond.free = not danger
    local poke = Skills.knobs.poke < 1 and Skills.poke(s, now, danger)
    if poke then bot.why = "read"; return poke end
    local early = Skills.knobs.early >= 0.5 and Skills.early(s, now, danger)
    if early then return early end
    local fists = Skills.knobs.fists >= 0.5 and Skills.fists(s, now, danger)
    if fists then bot.why = "fists"; return fists end
    if danger and not danger.gb and now < (bot.guardTill or 0) and mask[BLOCK] then return BLOCK end
    if danger and f.stun <= 0 then
        local soon = danger.lands - now
        -- a parry stops everything, block breakers and ultimates too, when it starts just before the hit
        if soon > 0.04 and soon < 0.3 then
            for i = 1, 5 do
                local slot = me.slots[i]
                if slot and slot.cd >= 20 and s.skills[i] and s.skills[i].counter and tostring(slot.name):find("Parry", 1, true) and not m.locked then return SKILL + i end
            end
        end
        -- winding up right in front of me: my hit is out first and stops it
        if danger.by == target and soon > (danger.gb and 0.5 or 0.33) and s.dist < 7 and mask[HIT] and m.m1Cd <= 0 and not f.armor and not f.iframe and not f.blocking then return HIT end
        local punish = Skills.knobs.punish >= 0.5 and Skills.punish(s, now, danger)
        if punish then bot.why = "punish"; return punish end
        -- one decision per attack, so it does not waver
        if bot.answered ~= danger.start then bot.answered = danger.start; bot.answer = math.random() < Skills.arms.cover[Skills.now.cover] end
        local answer = Skills.knobs.answer >= 0.5 and Adapt.answer(s, now, danger)
        if answer then
            bot.why = "answer " .. answer
            if answer == "counter" then
                local slot, info = Adapt.shield(s)
                if slot and soon < math.max(0.3, (info.window or 0.8) - 0.25) and soon > 0.02 then return SKILL + slot end
                if not slot then answer = "dash" end
            end
            if answer == "open" then   -- it breaks a guard: go on as the learned open play says
                local go = danger.by == target and not m.acting and not m.locked and Open.decide(s, now, danger)
                if go then return go end
                bot.why = nil
            elseif answer == "counter" then return nil
            elseif answer == "block" then
                if soon < 0.6 and mask[BLOCK] then bot.guardTill = now + Skills.knobs.guard; return BLOCK end
            elseif answer == "hit" then
                if s.dist < 9 and mask[HIT] then return HIT end
            elseif soon < 1.2 then
                -- measured on 2272 dashes: a dash protects from nothing (as many hits during it as after it), it only moves. So the
                -- one that gets away goes at once, the one to the side late, when the attack has chosen its direction
                if answer == "back" and mask[OUT] then return OUT end
                if soon < 0.3 then
                    if answer == "dash" and mask[SIDE] then return SIDE
                    elseif answer == "through" and mask[IN] then return IN elseif answer == "jump" and mask[JUMP] then return JUMP end
                end
                if danger.by ~= target then return mask[RETREAT] and RETREAT or nil end
                return mask[bot.aside or ORBIT_L] and (bot.aside or ORBIT_L) or nil
            end
        elseif danger.gb then   -- his fifth M1
            if soon < 0.3 and soon > 0.05 and mask[SIDE] then return SIDE end
            if soon < 0.6 then return mask[RETREAT] and RETREAT or nil end
        elseif soon < 0.6 and bot.answer and mask[BLOCK] then bot.guardTill = now + Skills.knobs.guard; return BLOCK end
    end
    -- just out of somebody's combo and he is still on me, or he comes running: an M1 is seen too late to answer, guard before it
    local rush = f.stun <= 0 and s.dist < Skills.knobs.rushfar and not f.blocking and s.facing > 0.5 and (f.combo > 0 or s.dist > 6.5 and target.root.AssemblyLinearVelocity.Magnitude > 18 and s.closing > 12)
    if m.m1Cd <= 0 and mask[HIT] then rush = false end   -- `fists` swings first instead
    if not rush then bot.rush = nil elseif bot.rush == nil then bot.rush = math.random() < Skills.arms.cover[Skills.now.cover] end
    if rush and bot.rush and Skills.knobs.rush >= 0.5 and mask[BLOCK] then bot.guardTill = now + Skills.knobs.guard; return BLOCK end
    if not (danger and danger.by ~= target and danger.lands - now < 0.3) then
        local next = Skills.combo(s, now)
        if next then bot.why = "combo"; return next end
    end
    local spend = Skills.spend(s, now, danger)
    if spend and Skills.knobs.spend >= 0.5 then bot.why = "spend"; return SKILL + spend end
    if not danger and f.stun <= 0 and not f.iframe and s.dist < 55 and Skills.knobs.approach >= 0.5 then
        for i = 1, 5 do slotInfo[i] = me.slots[i] and version(me.slots[i], me.z > 1.5, true) or nil end
        local next = Adapt.move(s, now)
        if next then bot.why = "approach " .. tostring(bot.arm); if Adapt.open.off then Adapt.open.off.used = true end; return next end
    elseif f.stun > 0 then bot.arm = nil end
    -- both running at each other: the first swing wins, and it lands sooner than it looks
    if (pick == APPROACH or pick == HOLD) and mask[HIT] and not danger and f.stun <= 0 and not f.blocking and not f.iframe and m.m1Cd <= 0
        and s.closing > 12 and s.dist > 5 and s.dist < 6.5 + math.min(s.closing * 0.2, 7) then return HIT end
    for i = 1, 5 do
        local k = s.skills[i]
        if mask[SKILL + i] then
            if k.heal > 0.02 and m.hp < 0.65 and s.dist > 20 and not danger then return SKILL + i end
            if k.counter and danger and not danger.gb and danger.dist < 14 and danger.lands - now > 0.05 then return SKILL + i end
        end
        slotInfo[i] = me.slots[i] and version(me.slots[i], me.z > 1.5, true) or nil
    end
    if Skills.knobs.pick >= 0.5 and not (pick > SKILL and pick <= SKILL + 5) and not (f.stun > 0 and (pick == HIT or pick == UPTILT or pick == DOWN)) and not (danger and danger.lands - now < 0.7 and f.stun <= 0) then
        local slot, sure = Skills.pick(s, slotInfo, now)
        local new = slot and slotInfo[slot] and (slotInfo[slot].uses or 0) < 8   -- still finding out what it does
        if slot and mask[SKILL + slot] and (sure or math.random() < math.max(new and 0.15 or 0, Skills.eager())) then return SKILL + slot end
    end
    -- nobody attacking and nobody near: guarding or backing off only gives the distance away
    if (pick == BLOCK or pick == HOLD) and not danger and not f.skill and s.dist > 12 and mask[APPROACH] then return APPROACH end
    -- health does not come back: far away only somebody who throws things gains anything (recorded: 15 s of backing off, hit six times)
    if Skills.knobs.away >= 0.5 and (pick == RETREAT or pick == OUT) and not danger and s.dist > 20 and mask[APPROACH] then
        return math.random() < 0.85 and APPROACH or ORBIT_L
    end
    return nil
end

-- The judge learned in the simulator, and in real fights its vetoes cost health where it counts: beside an enemy -3.4 % of a bar over
-- the next 2 s (54 times), the attacks it stopped bring +2.7 %. So no veto on hitting somebody close or stunned.
function Skills.attacking(s, cmd)
    -- its vetoes at a free enemy: within 12 studs -5.1 +-1.8 % (112), from 12 to 40 -1.2 +-0.8 % (365). But it speaks up when things already
    -- go wrong, and the simulator loses 6 points without it: every other life goes without, respond.py --live compares them
    if Skills.unjudged and s.foe.stun <= 0 and s.dist < 40 then return true end
    return (cmd == HIT or cmd == UPTILT or cmd == DOWN or cmd > SKILL and cmd <= SKILL + 5) and (s.dist < 12 or s.foe.stun > 0) or s.foe.stun > 0 and (cmd == APPROACH or cmd == IN)
end
-- He is stunned and no rule knew what to do. Left to the network that cost 6.6 % of a bar (95 times, guarding beside him): hit, else
-- what lands before he is free, else be there.
function Skills.press(s, now)
    local m, f, mask = s.me, s.foe, bot.mask
    if f.stun <= 0.05 or f.iframe or m.stun > 0 or m.acting or s.dist > 45 or threat(now, 0) then return nil end
    if s.dist < (s.m1 or 8) and math.abs(f.z - m.z) < 9 and m.m1Cd <= 0 and mask[HIT] then return HIT end
    local slot, top = nil, 0.03
    for i = 1, 5 do
        local k, info = s.skills[i], slotInfo[i]
        if info and k.ready and mask[SKILL + i] and not k.counter and k.heal <= 0.02 and not info.flies and s.dist <= k.reach and k.delay <= f.stun + 0.1 then
            local value = Skills.mine1(info, situation(s.dist, true, false, false), s.dist, true) * k.dmg
            if value > top then slot, top = i, value end
        end
    end
    if slot then return SKILL + slot end
    if m.m1Cd > f.stun + 0.2 and s.dist < 12 then return mask[RETREAT] and RETREAT or nil end   -- nothing left: be gone when he is free (29 times walked in: -8.8 %)
    return s.dist > 12 and f.stun > 0.3 and mask[IN] and IN or mask[APPROACH] and APPROACH or nil
end

local function decide(now)
    local s = look(target, now)
    local attacking = now - me.swing < M1_GAP or me.skill ~= nil
    habitStep(target, s, attacking)
    Skills.foreStep(target, s.dist, now)
    -- outcome of my last attack
    if attack and now > attack.over then target.habits[10] += ((attack.hit and 1 or 0) - target.habits[10]) * 0.15; attack = nil end
    if attacking and not attack then
        attack = {over = now + (me.skillInfo and min((me.skillInfo.delay or 0.5) + 0.4, 2.5) or 0.35), hit = false}
    end
    local reward = 2 * (dealt - taken)
    dealt, taken = 0, 0
    Skills.prove(s, now)
    legal(s, bot.mask)
    Skills.veto(s, now)
    if not M.policy then return ruleChoice(s, now) end
    encode(s, bot.obs)
    local out = forward(bot.obs)
    local over = M.killed or M.died
    if over then reward += M.killed and 1 or -1; M.killed, M.died = nil, nil end
    judge(reward, out[N_ACT + 1], over)
    local where = situation(s.dist, s.foe.stun > 0, s.foe.skill or s.foe.swing, s.foe.blocking) .. (s.me.stun > 0 and "s" or s.me.mode and "u" or "") .. (s.me.air and "a" or "") .. (s.me.combo >= 1 and s.foe.stun > 0 and math.floor(s.me.combo) or "")
    local r1, r2 = tuneRow((me.char or "?") .. ">" .. (target.char or "?") .. "|" .. where), tuneRow((me.char or "?") .. ">*|" .. where)
    local prob, mask, top = bot.prob, bot.mask, -math.huge
    for a = 1, N_ACT do if mask[a] then prob[a] = (out[a] + r1[a] + r2[a]) / Skills.knobs.temp; top = math.max(top, prob[a]) end end
    local sum = 0
    for a = 1, N_ACT do prob[a] = mask[a] and math.exp(prob[a] - top) or 0; sum += prob[a] end
    local pick, roll = HOLD, math.random() * sum
    for a = 1, N_ACT do if prob[a] > 0 then pick = a; roll -= prob[a]; if roll <= 0 then break end end end
    -- moving, guarding: stay with a choice for a moment instead of changing direction ten times a second
    local calm = pick <= ORBIT_R or pick == BLOCK or pick == HOLD
    local was = bot.pick
    if calm and was and was ~= pick and mask[was] and (was <= ORBIT_R or was == BLOCK) and now - bot.pickAt < Skills.knobs.calm
        and (s.foe.stun > 0) == bot.pickStun and (s.dist < 9) == bot.pickNear then pick = was
    elseif was ~= pick then bot.pick, bot.pickAt, bot.pickStun, bot.pickNear = pick, now, s.foe.stun > 0, s.dist < 9 end
    local copy = table.create(N_ACT, 0)
    for a = 1, N_ACT do copy[a] = prob[a] / sum end
    table.insert(bot.trace, {a = pick, p = copy, v = out[N_ACT + 1], r1 = r1, r2 = r2})
    if #bot.trace > 12 then table.remove(bot.trace, 1) end
    local reflex = Skills.reflex(s, pick, now)
    -- the judge never swings first against a rule: 139 recorded tries cost 3 to 6 % of a bar each, the opener's own 80 earned 4
    if reflex and reflex ~= pick and not (pick == HIT and s.foe.stun <= 0) and not Skills.firm[bot.why or ""] and not Skills.attacking(s, reflex) and (bot.why ~= "combo" or Net.combo) and Skills.overrule(bot.obs, reflex, now, bot.why == "combo" and Net.combo or nil) then reflex = nil; bot.why = "judge" end
    if reflex then table.remove(bot.trace); return reflex end
    if bot.why ~= "stunned" and bot.why ~= "judge" then bot.why = "net" end   -- not the network's choice: nothing to praise or blame it for
    -- the network sees one enemy; anybody else about to hit me comes first
    local t = threat(now, 0)
    if t and t.by ~= target and pick ~= BLOCK and not (pick >= IN and pick <= SIDE) then
        if not t.gb and mask[BLOCK] then return BLOCK elseif mask[SIDE] then return SIDE end
    end
    local press = Skills.press(s, now)
    if press then bot.why = "press"; return press end
    return pick
end

-- Everybody is shown where they were a moment ago: walk and look at where he is by now.
function Skills.ahead(f) return f.root.Position + f.root.AssemblyLinearVelocity * Vector3.new(1, 0, 1) * 0.12 end
-- Bends the way around summoned helpers: pushed aside more the closer they are.
local function around(dir)
    if dir == Vector3.zero or target.stun > clock() then return dir end
    local o, far = Skills.swarm(20)
    if not o then return dir end
    local away = flat(me.root.Position - o.root.Position)
    if away == Vector3.zero or dir:Dot(away) > 0.3 then return dir end   -- already leaving it
    local side = turn(away, 90)
    if side:Dot(dir) < 0 then side = side * -1 end
    return flat(dir * (far / 20) + side * 1.2 * (1 - far / 20) + away * 1.2 * (1 - far / 20))
end
Skills.around = around
local function wanted(cmd)
    local to = flat(Skills.ahead(target) - me.root.Position)
    if clock() < (bot.stillUntil or 0) then return Vector3.zero end
    if cmd == HIT and target.stun <= clock() and Skills.m1reach(me) > 8 and gap(me, target) < Skills.m1reach(me) - 4 then   -- shoots while it moves: from outside his reach
        return gap(me, target) < 14 and (to * -1 + turn(to, bot.aside == ORBIT_L and 90 or -90) * 0.6).Unit or turn(to, bot.aside == ORBIT_L and 90 or -90)
    end
    if cmd == HIT or cmd == UPTILT then return to   -- the game reads "forward" from this: air kick instead of slam
    elseif cmd == DOWN then return me.z > 1.5 and gap(me, target) < 12 and -to or to   -- backwards, or it is a kick
    elseif cmd == APPROACH or cmd == IN or cmd == JUMP then
        return gap(me, target) > 3 and (cmd == APPROACH and around(to) or to) or Vector3.zero
    elseif cmd == RETREAT and bot.avoid and bot.avoid.root.Parent then return flat(me.root.Position - bot.avoid.root.Position)
    elseif cmd == RETREAT or cmd == OUT then return -to
    elseif cmd == ORBIT_L then return turn(to, 90) elseif cmd == ORBIT_R then return turn(to, -90) end
    return Vector3.zero
end

local function findSteer(dir)
    if dir == Vector3.zero then return 0 end
    local from = me.root.Position
    for _, degrees in ipairs({0, 35, -35, 70, -70, 110, -110, 150, -150, 180}) do
        if floorAt(from + turn(dir, degrees) * 7) then return degrees end
    end
    return 0
end

local function sprint(now)
    if me.hum.WalkSpeed > 20 or now - bot.sprintAt < 0.6 or me.flags.Slow or blocking(me) then return end
    bot.sprintAt = now
    local shared = type(getrenv) == "function" and getrenv()._G
    local settings = type(shared) == "table" and shared.PlayerSettings
    local input = action("Run")
    if not input then return end
    input:Fire(true)
    if type(settings) == "table" and settings.SprintMode == "Toggle" then input:Fire(false) end
end

local function perform(cmd, now)
    if cmd ~= BLOCK then release("Block") end
    local swing = cmd == HIT or cmd == UPTILT or cmd == DOWN
    if not swing then release("MouseClick") end
    local rising = Skills.rising(now)
    if cmd == HIT and me.z > 6 and (rising or target.z > 6) then press("Space", 0.3)   -- laddering: space held keeps both up
    elseif cmd ~= UPTILT then release("Space"); bot.spaceAt = nil end
    -- some M1s do not hold their owner in place: jump again in the air, after him
    if cmd == HIT and Skills.floats[plain(me.char or "")] and target.root.Position.Y - me.root.Position.Y > 3 and gap(me, target) < 25 and now - (bot.hop or -9) > 0.45 then
        bot.hop, bot.jumpUntil = now, now + 0.12; press("Space", 0.1)
    end
    -- The swing is a launcher only when space was already down as it began: 0 of 66 recorded ones pressed together with it, over half
    -- of those pressed 0.1 s before. So the click waits for space.
    if cmd == UPTILT and gap(me, target) < 9 then press("Space", 0.3); bot.spaceAt = bot.spaceAt or now end
    local early = cmd == UPTILT and now - (bot.spaceAt or now) < 0.085
    local rush = (me.root.AssemblyLinearVelocity - target.root.AssemblyLinearVelocity):Dot(flat(target.root.Position - me.root.Position))
    if swing then M.lastSwing = cmd == UPTILT and not early and "up" or cmd == DOWN and me.z > 1.5 and "down" or "hit" end
    if swing and bot.why == "lunge" then press("MouseClick", 0.3)   -- from afar: the dash carries the swing there
    elseif early then release("MouseClick")
    elseif swing then if rising or gap(me, target) < math.max(9, Skills.m1reach(me), Skills.knobs.lunge) + clamp(rush * 0.15, 0, 5.5) then press("MouseClick", 0.3) else release("MouseClick") end
    elseif cmd == BLOCK then
        -- the game drops the guard after a hit or a dash and does not raise it again while the key stays down
        if blocking(me) or not held.Block then bot.blockT = now
        elseif now - (bot.blockT or 0) > (now < me.stun and 0.05 or 0.13) then release("Block"); bot.blockT = now end   -- and pressed again at once
        press("Block", 0.3)
    elseif cmd == IN then
        dodge(Enum.KeyCode.W)
        if target.stun <= now and gap(me, target) > 12 and Skills.knobs.dashin >= 0.5 and not blocking(target) then bot.lungeT = now; press("MouseClick", 0.3) end
    elseif cmd == OUT then
        dodge(floorAt(me.root.Position - flat(target.root.Position - me.root.Position) * 15) and Enum.KeyCode.S or myKeyDodge(target))
    elseif cmd == SIDE then dodge(myKeyDodge(target))
    elseif cmd == AWAKEN then press("UseMode", 0.15)
    elseif cmd == JUMP then bot.jumpUntil = now + 0.15; press("Space", 0.1)
    elseif cmd > SKILL and cmd <= SKILL + 5 then
        local slot = cmd - SKILL
        local tried = bot.tried
        if not tried or tried.slot ~= slot or now - tried.last > 0.5 then tried = {slot = slot, t = now}; bot.tried = tried end
        tried.last = now
        if me.slots[slot] then me.slots[slot].info.triedAt = now end
        local _, stance = version(me.slots[slot], me.z > 1.5, true)
        -- stand the way the wanted version needs, then press
        if stance == "space" then press("Space", 0.25) elseif stance == "still" then bot.stillUntil = now + 0.2 end
        if stance == "space" or stance == "still" then
            task.delay(0.06, function() if bot.on and not M.closed then guard("skill", tap, "Move" .. slot) end end)
        else tap("Move" .. slot) end
    end
end

local function chaseRoute(now)
    if bot.routing or now - (bot.routeAt or -9) < 2 then return end
    bot.routing, bot.routeAt = true, now
    local from, to = me.root.Position, target.root.Position
    task.spawn(function()
        guard("route", function()
            local path = Paths:CreatePath({AgentRadius = 2.5, AgentCanJump = true})
            path:ComputeAsync(from, to)
            bot.route = path.Status == Enum.PathStatus.Success and path:GetWaypoints() or nil
            bot.point = 2
        end)
        bot.routing = false
    end)
end

function botThink(now)
    if not (me and alive(me)) then M.status = "Waiting to spawn"; bot.cmd = HOLD; releaseAll(); target = nil; return end
    if me.player and not (me.flags.Loaded or Tags:HasTag(me.model, "Loaded")) then M.status = "Waiting to join a match"; bot.cmd = HOLD; releaseAll(); target = nil; return end
    target = Skills.lock(choose(2000, nil, true), now)
    if not target then   -- only a summoned helper around: keep away from it
        for _, f in pairs(fighters) do if f ~= me and hostile(f) and Skills.minion(f) and gap(me, f) < 35 and (not target or gap(me, f) < gap(me, target)) then target = f end end
        if target then
            local t = threat(now, 0)
            bot.why, bot.cmd = "summon", t and not t.gb and t.lands - now < 0.35 and BLOCK or RETREAT
            M.status = "Running from " .. target.model.Name
            bot.jump, bot.route = false, nil
            perform(bot.cmd, now)
            if now >= me.stun then sprint(now) end
            bot.steer = me.z < 3 and findSteer(wanted(bot.cmd)) or 0
            return
        end
    end
    if not target then
        M.status = "No enemy to fight"; bot.cmd = HOLD; releaseAll()
        table.clear(bot.trace)
        return
    end
    -- the game sends the awakening key also while stunned; whether the server takes it shows in the log
    if now < me.stun and not me.mode and gauge(me) >= 1 and me.hp / math.max(me.hum.MaxHealth, 1) < Skills.knobs.wake and now - (bot.wakeStun or -9) > 0.3 then
        bot.wakeStun = now; press("UseMode", 0.1)
    elseif bot.wakeStun then
        if me.mode or now - bot.wakeStun > 1 then
            Log.info(string.format("awakening pressed while stunned: %s", me.mode and "worked" or "nothing")); bot.wakeStun = nil
        end
    end
    bot.why = nil
    Skills.respond.free = false
    local cmd = decide(now)
    if Skills.respond.free and not Skills.respond.keep[bot.why or ""] then
        local better, name = Skills.respond.pick(snap, now, cmd)
        if better then cmd = better; bot.why = "respond " .. name end
    end
    cmd = Skills.unguard(Skills.hold(snap, cmd, now), now)
    Skills.respond.note(snap, now, cmd)
    local dist = gap(me, target)
    if cmd > SKILL and cmd <= SKILL + 5 and not me.skill and Skills.refused(me.slots[cmd - SKILL], now) then cmd = dist < 9 and bot.mask[HIT] and HIT or APPROACH end   -- rules that press without asking the mask
    if dist > 55 then cmd = APPROACH elseif target.flags.FORCEFIELD and cmd == APPROACH and dist < 14 then cmd = RETREAT end
    bot.cmd = cmd
    M.decisions += 1
    M.status = string.format("%s, %d studs from %s", NAMES[cmd], dist, tostring(target.char or "target"))
    perform(cmd, now)
    if now >= me.stun and not me.skill then sprint(now) end
    -- getting there
    local dir = wanted(cmd)
    if cmd ~= ORBIT_L and cmd ~= ORBIT_R then   -- the side to step to when something unblockable comes: the one with floor, now and then the other
        if now - (bot.asideT or 0) > 2 then bot.asideT, bot.aside = now, math.random() < 0.5 and ORBIT_L or ORBIT_R end
    end
    bot.steer = me.z < 3 and findSteer(dir) or 0
    local high = target.root.Position.Y - me.root.Position.Y > 6 and target.z < 3 and dist < 25
    local ahead = dir ~= Vector3.zero and workspace:Raycast(me.root.Position - Vector3.new(0, 1.5, 0), turn(dir, bot.steer) * 4, rays) ~= nil
    bot.jump = (high and cmd == APPROACH) or ahead
    local speed = (me.root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude
    bot.stuck = dir ~= Vector3.zero and cmd == APPROACH and speed < 4 and now >= me.stun and bot.stuck + 0.1 or 0
    if bot.stuck > 0.5 then bot.jump = true end
    if bot.stuck > 1 then chaseRoute(now) end
    if bot.route and (dist < 18 or cmd ~= APPROACH or now - (bot.routeAt or 0) > 8) then bot.route = nil end
end

-- Every frame, after the player's own controls: the bot's movement wins.
local function botMove()
    if not (bot.on and me) or M.closed then return end
    local dir = Vector3.zero
    if target and alive(me) then
        dir = wanted(bot.cmd)
        local point = bot.route and bot.route[bot.point]
        if point then
            local to = point.Position - me.root.Position
            if flat(to) == Vector3.zero or (to * Vector3.new(1, 0, 1)).Magnitude < 3 then bot.point += 1 end
            dir = flat(to)
            if point.Action == Enum.PathWaypointAction.Jump then bot.jump = true end
        elseif dir ~= Vector3.zero then dir = turn(dir, bot.steer) end
    end
    LP:Move(dir, false)
    me.hum.Jump = target ~= nil and (bot.jump or clock() < (bot.jumpUntil or 0))
end
local rotation, rotationWas
local function botLook()
    if not (bot.on and me and target and alive(me)) or M.closed then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    if bot.leapWait or bot.leap and clock() - bot.leap.t < 0.2 then   -- about to fly: the direction is fixed at the start
        local line = Skills.later(clock()) - me.root.Position
        if line.Magnitude > 1 then
            cam.CFrame = CFrame.lookAt(me.root.Position - line.Unit * 13, me.root.Position)
            return
        end
    end
    -- many abilities fly along the camera, read when they fire (Enuma Elish: 3.3 s after the button): exactly at him the whole time.
    -- Recorded: the camera looked 63 degrees down for a combo trick, 35 were needed, and the beam went into the floor.
    local info = me.skill and me.skillInfo or Skills.flying() and {}
    if info and not info.counter and ((info.reach or 99) > 25 or gap(me, target) > 14) then
        local spot = target.root.Position + target.root.AssemblyLinearVelocity * Vector3.new(1, 0.2, 1) * 0.1
        local line = spot - me.root.Position
        if line.Magnitude > 1 then
            local eye = me.root.Position - line.Unit * 13
            cam.CFrame = CFrame.lookAt(eye, eye + line.Unit)
            M.aimed = (M.aimed or 0) + 1
            return
        end
    end
    if cam.CameraType ~= Enum.CameraType.Custom then return end
    if rotation then rotation.RotationType = Enum.RotationType.CameraRelative end   -- shift-lock's own way to face the camera
    local head, at = me.root.Position + Vector3.new(0, 3, 0), Skills.ahead(target)
    local dir = flat(at - head)
    if dir == Vector3.zero then return end
    local run = me.run
    if run and run.tech and run.tech.aim == 2 and me.skill and run.victim == target then
        cam.CFrame = CFrame.lookAt(head - dir * 5 + Vector3.new(0, 9, 0), me.root.Position + dir * 4 - Vector3.new(0, 6, 0)); return
    end
    if CFG.BotCamera then
        cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(head - dir * 13 + Vector3.new(0, 4, 0), at + Vector3.new(0, 1, 0)), 0.6)
    end
    -- dashes and facing are relative to the view: never let them drift far from the target
    if flat(cam.CFrame.LookVector):Dot(dir) < 0.985 then cam.CFrame = CFrame.lookAt(head - dir * 13 + Vector3.new(0, 4, 0), at) end
end
Skills.look = botLook

function stopBot()
    if not bot.on then return end
    bot.on = false
    pcall(function() RunService:UnbindFromRenderStep("ABA_Move") end)
    pcall(function() RunService:UnbindFromRenderStep("ABA_Look") end)
    releaseAll()
    local run = action("Run"); if run then pcall(function() run:Fire(false) end) end
    returnKeys()
    if rotation and rotationWas then rotation.RotationType = rotationWas end
    pcall(function() LP:Move(Vector3.zero, false) end)
    bot.cmd, bot.route, bot.lock = HOLD, nil, nil
    table.clear(bot.trace)
    M.status = "Off"
    Log.info("bot off, decisions=" .. M.decisions)
end
function startBot()
    if bot.on then return end
    releaseAll(); guardState = {}
    bot.on = true
    dealt, taken, M.killed, M.died = 0, 0, nil, nil
    takeKeys()
    pcall(function() rotation = getfenv().UserSettings():GetService("UserGameSettings"); rotationWas = rotation.RotationType end)
    RunService:BindToRenderStep("ABA_Move", Enum.RenderPriority.Input.Value + 5, function() guard("bot move", botMove) end)
    RunService:BindToRenderStep("ABA_Look", Enum.RenderPriority.Camera.Value + 5, function() guard("bot look", botLook) end)
    Log.info("bot on, fighter v" .. (M.policy and M.policy.version or 0))
end
end
local function setBot(value) CFG.Bot = value; if value then startBot() else stopBot() end end
M.setBot, M.bot = setBot, bot

-- Movement: markers the game's own speed loop reads -------------------------------------------------------------------------
local dropMarkers, keepMarkers
do
local markers = {}
local MARKS = {{"SlowBypass", "NoSlow"}, {"BlockAndRun", "BlockRun"}, {"InfiniteJump", "InfJump"}, {"NoJumpPenalty", "NoJumpLag"}}
function dropMarkers() for name, item in pairs(markers) do item:Destroy(); markers[name] = nil end end
function keepMarkers()
    if not me then dropMarkers(); return end
    local function want(name, class, on, value)
        local item = markers[name]
        if item and item.Parent ~= me.model then item:Destroy(); markers[name] = nil; item = nil end
        if on and not item and not me.model:FindFirstChild(name) then
            item = Instance.new(class); item.Name = name; item.Parent = me.model; markers[name] = item
        elseif not on and item then item:Destroy(); markers[name] = nil; return end
        if item and value and item.Value ~= value then item.Value = value end
    end
    want("SpeedMultiply", "NumberValue", CFG.Speed > 1.001, CFG.Speed)
    for _, row in ipairs(MARKS) do want(row[1], "Folder", CFG[row[2]]) end
end
end

-- Visuals ------------------------------------------------------------------------------------------------------------------
local clearCards, draw
do
local RED, WHITE, GOLD = Color3.fromRGB(255, 40, 40), Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 200, 40)
local cards = {}
local function dropCard(f) local c = cards[f]; if c then c.hl:Destroy(); c.bb:Destroy(); cards[f] = nil end end
function clearCards() for f in pairs(cards) do dropCard(f) end end
local function newCard()
    local hl = Instance.new("Highlight")
    hl.FillColor, hl.OutlineColor, hl.FillTransparency, hl.OutlineTransparency = RED, WHITE, 0.7, 0
    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop; hl.Parent = layer
    local bb = Instance.new("BillboardGui")
    bb.Size, bb.StudsOffsetWorldSpace, bb.AlwaysOnTop = UDim2.fromOffset(240, 64), Vector3.new(0, 5, 0), true
    bb.Parent = layer
    local label = Instance.new("TextLabel")
    label.Size, label.BackgroundTransparency, label.Font, label.TextSize = UDim2.fromScale(1, 1), 1, Enum.Font.GothamBold, 13
    label.TextColor3, label.TextStrokeTransparency, label.TextYAlignment = WHITE, 0.3, Enum.TextYAlignment.Bottom
    label.Parent = bb
    return {hl = hl, bb = bb, label = label}
end
function draw(now)
    local want = CFG.Chams or CFG.Info or CFG.Cooldowns or CFG.Warnings
    local eye = workspace.CurrentCamera and workspace.CurrentCamera.CFrame.Position
    if not (want and eye and layer) then clearCards(); return end
    for f in pairs(cards) do if fighters[f.model] ~= f then dropCard(f) end end
    for _, f in pairs(fighters) do
        if hostile(f) and (f.root.Position - eye).Magnitude <= CFG.ViewRange then
            local c = cards[f] or newCard()
            cards[f] = c
            if c.hl.Adornee ~= f.model then c.hl.Adornee = f.model; c.bb.Adornee = f.root end
            if c.hl.Enabled ~= CFG.Chams then c.hl.Enabled = CFG.Chams end
            local fill = f == target and GOLD or RED
            if c.hl.FillColor ~= fill then c.hl.FillColor = fill end
            local lines = {}
            if CFG.Warnings and f.skill then
                table.insert(lines, (f.skillInfo and f.skillInfo.gb and "BREAKS BLOCK: " or f.skillInfo and f.skillInfo.counter and "COUNTER: " or "") .. f.skill)
            end
            if CFG.Info then
                table.insert(lines, string.format("%s  %d HP  ult %s", tostring(f.char or f.model.Name), math.ceil(f.hp),
                    f.mode and "ACTIVE" or gauge(f) >= 1 and "READY" or math.floor(gauge(f) * 100) .. "%"))
            end
            if CFG.Cooldowns then
                local parts = {}
                for slot = 1, 5 do
                    local s = f.slots[slot]
                    if s then
                        local left = s.cd < 20 and (1 - s.cd / 20) * (s.info.cd or 15) or 0
                        table.insert(parts, left > 0 and string.format("%d:%.0fs", slot, math.max(left, 1)) or slot .. ":ready")
                    end
                end
                if #parts > 0 then table.insert(lines, table.concat(parts, "  ")) end
            end
            local text = table.concat(lines, "\n")
            if c.label.Text ~= text then c.label.Text = text end
            local color = CFG.Warnings and f.skill and f.skillInfo and f.skillInfo.gb and GOLD or WHITE
            if c.label.TextColor3 ~= color then c.label.TextColor3 = color end
        else dropCard(f) end
    end
end
end

-- Autoplay: gets you into the match by pressing the game's own menu buttons (0008, 1829) ------------------------------------
-- Off: you pick and queue yourself, the bot only fights. It never presses SELECT on a character with a price.
local Auto = {status = "Off", at = 0, skip = {}, tries = 0, keeps = true}
do
    local function click(button)
        if not button or type(firesignal) ~= "function" then return false end
        return pcall(firesignal, button.Activated)
    end
    local function find(root, ...)
        for _, name in ipairs({...}) do root = root and root:FindFirstChild(name) end
        return root
    end
    local buttons, buttonsFrom = {}, nil
    local function button(name)
        local box = find(LP, "PlayerGui", "HUD", "CharacterSelect", "Characters")
        if box ~= buttonsFrom or (buttons[name] and not buttons[name].Parent) or not next(buttons) then
            buttons, buttonsFrom = {}, box
            for _, b in ipairs(box and box:GetDescendants() or {}) do
                if b:IsA("ImageButton") and b.Name ~= "Icon" then buttons[b.Name] = b end
            end
        end
        return buttons[name]
    end
    local ownedText, owned = nil, {}
    function Auto.owned()   -- sorted names you have unlocked, random slots left out
        local value = find(LP, "ReplicatedStats", "Unlocked")
        local text = value and value.Value
        if text and text ~= ownedText then
            local ok, data = pcall(function() return Http:JSONDecode(text) end)
            if ok and type(data) == "table" then
                ownedText = text; owned = {}
                for name in pairs(data) do if not name:find("Random", 1, true) then table.insert(owned, name) end end
                table.sort(owned)
            end
        end
        return owned
    end
    function Auto.record(name)
        local won, n = 0, 0
        for _, one in ipairs(brain.fights) do if one.me == name then n += 1; if one.won then won += 1 end end end
        return won, n
    end
    -- Best record: win rate plus a bonus for characters it has hardly tried, so it keeps testing until one is clearly best.
    -- Ranked: bans take characters away, so there is an order. The chosen one, the trained ones, then whoever has the most fights.
    Auto.ladder = {"Toji", "Maka & Soul", "Gilgamesh"}
    function Auto.order(list)
        local place = {}
        for i, name in ipairs(Auto.ladder) do place[name] = 1000 - i end
        if CFG.Pick ~= "best" and CFG.Pick ~= "random" then place[CFG.Pick] = 2000 end
        local worth = {}
        for _, name in ipairs(list) do
            local won, n = Auto.record(name)
            worth[name] = place[name] or n + won * 2 + (brain.chars[name] and brain.chars[name].moves and 0.5 or 0)
        end
        table.sort(list, function(a, b) if worth[a] ~= worth[b] then return worth[a] > worth[b] end; return a < b end)
        return list
    end
    local function banned(b) local mark = b:FindFirstChild("CharBanned"); return mark ~= nil and mark.Visible end   -- "[BANNED]", read live in a ranked match
    function Auto.ranked()   -- inside a ranked match, not in its lobby
        if Auto.isRanked == nil then
            local ok, data = pcall(function() return game:GetService("TeleportService"):GetLocalPlayerTeleportData() end)
            Auto.isRanked = game.PlaceId == PLACE_ID and ok and type(data) == "table" and data.MatchType ~= nil
        end
        return Auto.isRanked
    end
    function Auto.pick(now)
        local list = {}
        for _, name in ipairs(Auto.owned()) do local b = (Auto.skip[name] or 0) < now and button(name); if b and not (Auto.ranked() and banned(b)) then table.insert(list, name) end end
        if #list == 0 then return nil end
        if Auto.ranked() then return Auto.order(list)[1] end
        if CFG.Pick == "random" then return list[math.random(#list)] end
        if CFG.Pick ~= "best" and table.find(list, CFG.Pick) then return CFG.Pick end
        local total = math.log(#brain.fights + 2)
        local best, top = nil, -math.huge
        for _, name in ipairs(list) do
            local won, n = Auto.record(name)
            local entry = brain.chars[name]
            -- untried characters whose moves were already seen in fights go first
            local score = (won + 1) / (n + 2) + 0.35 * math.sqrt(total / (n + 1)) + (entry and entry.moves and 0.1 or 0) + math.random() * 0.02
            if score > top then best, top = name, score end
        end
        return best
    end
    local function wait(now, seconds, text) Auto.at = now + seconds * (0.85 + math.random() * 0.3); Auto.status = text end
    local function shown(text, name)   -- the panel shows the character we clicked
        local a, b = tostring(text):lower():match("%w+"), name:lower():match("%w+")
        return a ~= nil and a == b
    end
    -- A running match cannot be joined: SELECT queues you, the server spawns you when the next round starts.
    -- A new round shows as a new map or mode, or as somebody's lives going back up.
    local mapWas, livesWas, roundAt = nil, {}, -99
    local function watchRound(now)
        local map = tostring(workspace:GetAttribute("MapName")) .. "|" .. tostring(workspace:GetAttribute("GameMode"))
        local playing, new = 0, mapWas ~= nil and map ~= mapWas
        mapWas = map
        for _, player in ipairs(Players:GetPlayers()) do
            local stock = player:FindFirstChild("Stock")
            local lives = stock and stock.Value or -99
            if livesWas[player] and lives > livesWas[player] and lives > 0 then new = true end
            livesWas[player] = lives
            if player ~= LP and player.Character and (player.Character:FindFirstChild("Loaded") or Tags:HasTag(player.Character, "Loaded")) then playing += 1 end
        end
        for player in pairs(livesWas) do if player.Parent == nil then livesWas[player] = nil end end
        if new then roundAt = now; Log.info("autoplay: new round, " .. map) end
        return playing
    end
    function Auto.inMatch() return me ~= nil and alive(me) and (me.flags.Loaded ~= nil or Tags:HasTag(me.model, "Loaded")) end
    -- Picked in the Hub: switch the game to it now, or right after this match, also with Autoplay off.
    function Auto.choose(id)
        CFG.Pick = id; Auto.name, Auto.pressed, Auto.at = nil, nil, 0
        Auto.skip[id] = nil
        Auto.switch = id ~= "best" and id ~= "random" or nil
        saveConfig()
    end
    -- Ranked 1v1 (place 2008032602, read live 2026-12-30): main menu RANKED, lobby "1v1" Join, "Enter Queue", the game moves you to
    -- the match and back to the lobby afterwards. The screens are different places, so the Hub has to come back after every move.
    local LOBBY = 2008032602
    function Auto.follow()
        local queue = queue_on_teleport or queueonteleport
        if Auto.followed or type(queue) ~= "function" then return end
        Auto.followed = true
        pcall(queue, [[
if not game:IsLoaded() then game.Loaded:Wait() end
task.wait(1.5)
local G = getgenv()
if game.GameId ~= 578392296 or G.__R3ST_HUB or G.__R3ST_BOOT_BUSY then return end
local ok, cfg = pcall(function() return game:GetService("HttpService"):JSONDecode(readfile("]] .. FILE .. [[")) end)
if ok and type(cfg) == "table" and cfg.Ranked == true then loadstring(readfile("hub.lua"), "=hub.lua")() end
]])
    end
    function Auto.lobby(now)
        local gui = find(LP, "PlayerGui", "LobbyGui")
        if not gui or not LP:GetAttribute("FullyLoaded") then wait(now, 1, "Loading the ranked lobby"); return end
        if CFG.Ranked then Auto.follow() end
        local screen, first = find(gui, "1v1"), find(gui, "First")
        local enter = find(screen, "EnterQueue")
        if not (screen and first and enter) then wait(now, 2, "The ranked lobby has changed"); return end
        local queued = enter.Text == "Leave Queue"
        if not CFG.Ranked then
            if queued and Auto.entered then click(enter); Log.info("ranked: left the queue") end
            Auto.entered = nil; wait(now, 1, "Off"); return
        end
        if queued then
            local size = find(screen, "QueueSize")
            wait(now, 1, string.format("In the ranked queue for %d s (%s)", now - (Auto.entered or now), size and size.Text or "?")); Auto.entered = Auto.entered or now; return
        end
        if not screen.Visible then click(find(first, "Modes", "1v1", "Enter")); wait(now, 1, "Opening ranked 1v1"); return end
        click(enter); Auto.entered = now; Log.info("ranked: entered the 1v1 queue"); wait(now, 2.5, "Entering the ranked queue")
    end
    -- Who to ban: whoever I lose to most, never one I want to play myself.
    function Auto.bans()
        local score, mine, list = {}, {}, {}
        for i, name in ipairs(Auto.order(table.clone(Auto.owned()))) do if i <= 3 then mine[name] = true end end
        for _, one in ipairs(brain.fights) do if one.foe then score[one.foe] = (score[one.foe] or 0) + (one.won and -1 or 1) end end
        for name, n in pairs(score) do if n > 0 and not mine[name] then table.insert(list, name) end end
        table.sort(list, function(a, b) if score[a] ~= score[b] then return score[a] > score[b] end; return a < b end)
        return list
    end
    local function sketch(root)   -- the screen as text, kept on this PC
        local out = {}
        for _, o in ipairs(root:GetDescendants()) do
            if #out < 6000 then
                local text = ""
                pcall(function() if o:IsA("GuiObject") then text = " visible=" .. tostring(o.Visible) end end)
                pcall(function() if o:IsA("TextLabel") or o:IsA("TextButton") then text ..= " text=" .. o.Text:sub(1, 80) end end)
                pcall(function() if o:IsA("ValueBase") then text ..= " value=" .. tostring(o.Value):sub(1, 200) end end)
                pcall(function() if next(o:GetAttributes()) then text ..= " " .. Http:JSONEncode(o:GetAttributes()):sub(1, 200) end end)
                table.insert(out, o:GetFullName():sub(#root:GetFullName() + 2) .. " [" .. o.ClassName .. "]" .. text)
            end
        end
        return table.concat(out, "\n")
    end
    function Auto.keep(gui)   -- what the ban screen looks like, before and after my clicks
        Auto.sketches = (Auto.sketches or 0) + 1
        pcall(writefile, "aba_kits/ban_screen_" .. Auto.sketches .. ".txt", sketch(gui))
        if Auto.sketches == 1 and type(decompile) == "function" then
            for i, o in ipairs(gui:GetDescendants()) do
                if o:IsA("LocalScript") or o:IsA("ModuleScript") then
                    task.spawn(function() local ok, text = pcall(decompile, o); if ok then pcall(writefile, "aba_kits/ban_source_" .. i .. ".txt", o:GetFullName() .. "\n" .. text) end end)
                end
            end
        end
    end
    function Auto.ban(now, gui)
        if not Auto.sketches or Auto.sketches < 4 and now - (Auto.sketchT or 0) > 4 then Auto.sketchT = now; Auto.keep(gui); Log.info("ranked: ban screen " .. Auto.sketches) end
        if not CFG.Ranked then return end
        if gui.Name == "MapBan" then   -- no map is worse for the bot: pass, so the match starts sooner (its own script fires MapBanner "Pass")
            if not Auto.passed then Auto.passed = true; click(find(gui, "Frame", "Pass")); Log.info("ranked: passed the map ban") end
            wait(now, 0.5, "Map ban"); return
        end
        -- a click on a character is the ban, a second click takes it back: each one once, and never one that is marked already
        Auto.banned = Auto.banned or {}
        local names, left = {}, nil
        for _, o in ipairs(gui:GetDescendants()) do
            if o:IsA("ImageButton") then names[o.Name] = names[o.Name] or o
            elseif o:IsA("TextLabel") and o.Name == "Remaining" then left = tonumber(o.Text:match("%d+")) end
        end
        if (left or 0) > 0 then
            for _, name in ipairs(Auto.bans()) do
                if names[name] and not Auto.banned[name] and not banned(names[name]) then
                    Auto.banned[name] = true; click(names[name])
                    Log.info("ranked: ban " .. name .. ", bans left before: " .. left); wait(now, 0.5, "Banning " .. name); return
                end
            end
        end
        wait(now, 0.5, "Bans done, waiting")
    end
    function Auto.step(now)
        if game.PlaceId == LOBBY then if now >= Auto.at then Auto.lobby(now) end; return end
        local bans
        if Auto.ranked() then for _, g in ipairs(LP.PlayerGui:GetChildren()) do if g:IsA("ScreenGui") and g.Name:find("Ban", 1, true) then bans = g end end end   -- "BanChooser" (0020:253)
        if bans then if now >= Auto.at then Auto.ban(now, bans) end; return end
        if CFG.Ranked then
            Auto.follow()
            if not Auto.ranked() then
                if now < Auto.at then return end
                local open = find(LP, "PlayerGui", "MainMenu", "RANKED")
                if open and type(firesignal) == "function" then pcall(firesignal, open.MouseButton1Click) elseif RS:FindFirstChild("Comp") then RS.Comp:FireServer() end
                Log.info("ranked: going to the ranked lobby"); wait(now, 15, "Going to the ranked lobby"); return
            end
        end
        if not (CFG.Autoplay or Auto.switch or CFG.Ranked) then Auto.status = "Off"; Auto.name, Auto.queued = nil, nil; return end
        local playing = watchRound(now)
        if now < Auto.at then return end
        local gui = LP:FindFirstChild("PlayerGui")
        if #game:GetService("NetworkClient"):GetChildren() == 0 then wait(now, 5, "Disconnected from the server, rejoin"); return end
        local menu, hud = find(gui, "MainMenu"), find(gui, "HUD")
        if menu and menu.Enabled and not LP:HasTag("PastMainMenu") then
            click(find(menu, "MainGame")); wait(now, 3, "Entering from the main menu"); return
        end
        if Auto.inMatch() then
            if Auto.name then Log.info("autoplay joined as " .. tostring(me.char)); Auto.name = nil end
            Auto.tries, Auto.queued, Auto.pressed, Auto.played = 0, nil, nil, me.char
            if CFG.Pick == me.char then Auto.switch = nil end
            Auto.status = "Playing " .. tostring(me.char) .. (Auto.switch and ", " .. CFG.Pick .. " is next" or ""); return
        end
        if not (hud and me and alive(me)) then Auto.name = nil; wait(now, 1, "Waiting to respawn"); return end
        local lives = LP:FindFirstChild("Stock")
        -- The character stays chosen: with lives left the game brings it back by itself (7.4 s, seen live), so only pick
        -- again when another one is wanted or the game let us down.
        if Auto.played and not Auto.switch and not Auto.queued then
            local again = lives ~= nil and lives.Value > 0
            if again or (Auto.keeps and (CFG.Pick == Auto.played)) then Auto.queued = {name = Auto.played, at = now, kept = not again, again = again} end
        end
        Auto.played = nil
        local afk = LP:FindFirstChild("AFK")
        if afk and afk.Value and (CFG.Autoplay or CFG.Ranked) then click(find(hud, "RightBotCorner", "Line1", "AFK")); wait(now, 2, "Leaving AFK"); return end
        local stock = LP:FindFirstChild("Stock")
        local panel, info = find(hud, "CharacterSelect"), find(hud, "CharacterSelect", "InfoBox")
        if not (panel and info) then wait(now, 1, "Waiting for the character screen"); return end
        local ask = find(hud, "Wait")
        local ask2 = find(hud, "Wait2")
        local asked = (ask ~= nil and ask.Visible) or (ask2 ~= nil and ask2.Visible)   -- "Select a character to join"
        if Auto.pressed and not panel.Visible then   -- SELECT closed the screen: that is the game's yes
            Auto.pressed, Auto.tries = nil, 0
            Auto.queued = {name = Auto.name, at = now}
            Auto.name, Auto.switch = nil, nil
            Log.info("autoplay selected " .. tostring(Auto.queued.name) .. ", players in the match: " .. playing)
        end
        if Auto.switch then Auto.queued = nil end
        local q = Auto.queued
        if q then
            local since = now - q.at
            local missed = roundAt > q.at and now - roundAt > 20             -- a round began without me
            local respawn = stock ~= nil and stock.Value >= 0 and min(since, now - roundAt) > (q.again and 20 or 10) and not q.kept  -- in this match with lives left, but not spawned
            local idle = playing == 0 and since > 45                          -- nobody is playing and nothing happened
            if not (missed or respawn or idle or (asked and since > 6)) then
                if q.again then wait(now, 0.5, "Respawning as " .. q.name); return end
                wait(now, 0.5, q.name .. " selected, waiting for the " .. (playing > 0 and "match to end (" .. playing .. " playing)" or "round to start")); return
            end
            if q.kept then Auto.keeps = false; Log.info("autoplay: the game forgot the character, picking after every match from now on") end
            Auto.queued = nil
        end
        if not panel.Visible then
            Auto.name = nil
            click(find(hud, "RightBotCorner", "Line1", "Characters")); wait(now, 1.2, "Opening the character screen"); return
        end
        if Auto.pressed then   -- SELECT was pressed and we are still here
            Auto.pressed = nil
            Auto.tries += 1
            local err = find(panel, "Error")
            if err and err.Visible and Auto.name then Auto.skip[Auto.name] = now + 60 end
            Auto.name = nil
            if Auto.tries >= 3 then Auto.tries = 0; wait(now, 10, "The game is not taking players yet"); return end
        end
        if not Auto.name then
            Auto.name = Auto.pick(now)
            if not Auto.name then wait(now, 5, "No unlocked character found"); return end
            click(button(Auto.name)); wait(now, 1, "Picking " .. Auto.name); return
        end
        local price, play, title = find(info, "Price"), find(info, "Play"), find(info, "Title1")
        if not (title and shown(title.Text, Auto.name)) or (price and price.Visible) or not (play and play.Visible and play.Text == "SELECT") then
            Log.info("autoplay skipped " .. Auto.name .. ": not selectable")
            Auto.skip[Auto.name] = now + 300; Auto.name = nil; wait(now, 1, "Trying another character"); return
        end
        click(play); Auto.pressed = true; wait(now, 2.5, "Joining as " .. Auto.name)
    end
end
M.auto = Auto
M.me, M.target = function() return me end, function() return target end

-- For a slam the game wants you moving back: borrowed for a quarter second, only with Air combos on.
local slamBound = false
local function keepSlam()
    local want = CFG.AirCombo and not bot.on
    if want == slamBound then return end
    slamBound = want
    if want then
        RunService:BindToRenderStep("ABA_Slam", Enum.RenderPriority.Input.Value + 4, function()
            if clock() < slamUntil and me and target and not M.closed then
                local cam = workspace.CurrentCamera
                if cam then LP:Move(-flat(cam.CFrame.LookVector), false) end
            end
        end)
    else pcall(function() RunService:UnbindFromRenderStep("ABA_Slam") end) end
end

-- Main loop: 10 times a second; block timing and key releases on every heartbeat -------------------------------------------------
local tick = 0
local function scan(now)
    local folder = workspace:FindFirstChild("Live")
    if not folder then return end
    for _, model in ipairs(folder:GetChildren()) do if not fighters[model] then addFighter(model) end end
    for model, f in pairs(fighters) do if model.Parent ~= folder or not f.root.Parent then dropFighter(model) end end
end
local function think(now)
    tick += 1
    if tick % 5 == 0 then scan(now); keepMarkers(); keepAim(); keepTiming(); keepSlam() end
    if tick % 100 == 1 then refreshRays() end
    if tick % 3 == 0 then Skills.sweep(now) end
    Skills.hazard.step(now)
    local newChar = me ~= nil and me.char ~= nil and me.char ~= bot.policyChar
    if newChar then   -- nothing half done with the last character may be booked on this one
        bot.policyChar, me.run, attack, fight, dealt, taken = me.char, nil, nil, {}, 0, 0
        table.clear(bot.trace); table.clear(Adapt.open); Adapt.plan, Adapt.swingArm = nil, nil
        for _, key in ipairs({"flung", "leap", "bridge", "esc", "arm", "gapArm", "gapKey", "gapRun", "tried", "off", "pick", "rush", "answer", "answered", "wakeT", "wakeOff"}) do bot[key] = nil end
        Skills.restyle(); Skills.tuned(me.char)
        if not loadPolicy() then M.policy = nil end   -- plain rules, never the last character's own network
    end
    if tick % 300 == 150 and me then Skills.tuned(me.char) end
    if tick % 300 == 0 and loadPolicy(true) then table.clear(bot.trace); Log.info("new fighter v" .. M.policy.version .. " loaded by itself" .. (M.policy.own and ", trained for " .. tostring(me and me.char) or "")) end
    if #damageQueue > 0 then
        local queue = damageQueue
        damageQueue = {}
        for _, hit in ipairs(queue) do onDamage(hit) end
    end
    if #casts > 0 then closeCasts(now) end
    for _, f in pairs(fighters) do
        local mode = now - f.modeT < 0.6
        if f.mode ~= mode then f.mode = mode; f.slotsDirty = true end
        f.z = height(f)
        readCooldowns(f, now)
        f.fresh = false
        -- everyone's play feeds the sparring partners, except the bot's own
        if f.player and not (f == me and bot.on) then
            local near, best = nil, 80
            for _, other in pairs(fighters) do
                if other ~= f and alive(other) then local d = gap(f, other); if d < best then near, best = other, d end end
            end
            if near then copyPlayer(f, near, now) end
            if f.memory and f.char and f.memory.human and f.memory.human.n % 100 == 0 and brain.chars[f.char] then brain.chars[f.char].habits = table.clone(f.habits) end
        end
    end
    if tick % 3 == 0 then guard("autoplay", Auto.step, now) end
    if bot.on then botThink(now)
    else
        target = me and alive(me) and choose(math.max(CFG.AimRange, 20), 90) or nil
        if me and target then Skills.foreStep(target, gap(me, target), now) end
        if me and target then habitStep(target, look(target, now), now - me.swing < M1_GAP or me.skill ~= nil) end
        dealt, taken = 0, 0
    end
    if tick % 2 == 0 then draw(now) end
    Rec.step(now, bot, threat)
    Kits.step(now)
    if tick % 300 == 0 then Kits.save() end
    if brainDirty and (now - brainSaved > 45 and not target or now - brainSaved > 150) then saveBrain() end
end

local function setAll(values) for key, value in pairs(values) do CFG[key] = value end; saveConfig() end
local function panic()
    setBot(false)
    for _, key in ipairs({"Autoplay", "Ranked", "Defense", "Combo", "AirCombo", "AutoM1", "Aim", "Timing", "Escape", "Awaken", "NoSlow", "BlockRun", "InfJump", "NoJumpLag",
        "Chams", "Info", "Cooldowns", "Warnings"}) do CFG[key] = false end
    CFG.Speed = 1
    releaseAll(); dropAim(); keepTiming(); dropMarkers(); clearCards(); saveConfig()
end
M.panic = panic

function M.destroy()
    if M.closed then return end
    if Shell then Shell.W.flush() end
    Rec.flush(); Kits.save(); stopBot(); releaseAll(); dropAim()
    pcall(function() RunService:UnbindFromRenderStep("ABA_Slam") end)
    local bots, timing = CFG.Bot, CFG.Timing
    CFG.Bot, CFG.Timing = false, false
    pcall(keepTiming)
    CFG.Bot, CFG.Timing = bots, timing
    M.closed = true; M.ready = false
    for _, c in ipairs(conns) do c:Disconnect() end
    for model in pairs(fighters) do dropFighter(model) end
    dropMarkers(); clearCards(); saveBrain()
    if layer then layer:Destroy(); layer = nil end
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end

local function recent()
    local won, n = 0, 0
    for i = #brain.fights, math.max(1, #brain.fights - 19), -1 do n += 1; if brain.fights[i].won then won += 1 end end
    return won, n
end
local function count(t) local n = 0; for _ in pairs(t) do n += 1 end; return n end

local function boot()
    layer = Instance.new("Folder"); layer.Name = "ABA_View"; layer.Parent = game:GetService("CoreGui")
    local okPolicy, why = loadPolicy()
    if not okPolicy then Log.info(why .. ", bot uses plain rules") end

    Shell = Kit.moduleShell({id = "aba", title = "ABA", version = BUILD_VERSION, subtitle = "Fight assists and a learning Auto Bot",
        gameId = GAME_ID, placeId = PLACE_ID, tabs = {"Fight", "Auto Bot", "Movement", "Visuals", "Settings"}, cfg = CFG, save = saveConfig,
        live = live, conns = conns, onUnload = M.destroy, keep = {layer}, onSettings = function() Shell.show("Settings") end})
    local W = Shell.W
    local function toggle(page, label, key, desc, set)
        W.toggle(page, {label = label, key = key, desc = desc, set = set or function(value) CFG[key] = value end})
    end
    local function slider(page, label, key)
        local lim = LIMITS[key]
        W.slider(page, {label = label, key = key, min = lim[1], max = lim[2], step = lim[3],
            get = function() return CFG[key] end, set = function(value) CFG[key] = value end})
    end

    local page = Shell.page("Fight")
    W.section(page, "Presets")
    W.button(page, "Legit", "Every assist on, with human reaction times. You play, it fixes the hard parts.", function() setAll(LEGIT) end)
    W.button(page, "Strong", "Fastest reactions and automatic M1s. Easy to notice.", function() setAll(STRONG) end)
    W.section(page, "Assists")
    toggle(page, "Auto defense", "Defense", "Blocks M1s and skills aimed at you.")
    toggle(page, "Dodge block breakers", "DodgeBreakers", "Dashes out of moves that go through a block.")
    toggle(page, "Combo finisher", "Combo", "Hold M1: after your hits land, the best ready skill follows. Uses a block breaker on blockers.")
    toggle(page, "Air combos", "AirCombo", "Hold M1: launches with an uptilt, keeps hitting in the air, slams them down, then the finisher follows.")
    toggle(page, "Auto M1", "AutoM1", "Swings by itself when an enemy is in reach and in front of you.")
    toggle(page, "Aim assist", "Aim", "Aimed skills and M1s go to the enemy near your crosshair.")
    toggle(page, "Perfect timing", "Timing", "Lands Black Flash and the other timed hits for you.")
    toggle(page, "Escape combos", "Escape", "Uses a move that works while stunned, if your character has one.")
    toggle(page, "Auto awaken", "Awaken", "Awakens when your bar is full and you are worn down or have the enemy stunned.")
    W.statusRow(page, function()
        if not me then return "Waiting for you to spawn" end
        return string.format("Blocks: %d | dodges: %d | finishers: %d | uptilts: %d | slams: %d", M.blocks, M.dodges, M.finishers, M.uptilts, M.slams)
    end)

    page = Shell.page("Auto Bot")
    W.section(page, "Auto Bot")
    toggle(page, "Auto Bot", "Bot", "Plays for you. Your movement, M1, dash and skill keys do nothing until it is off. The Hub, F8 and End still work.", setBot)
    W.keybind(page, {label = "On/off key",
        get = function() local ok, key = pcall(function() return Enum.KeyCode[CFG.BotKey] end); return ok and key or nil end,
        set = function(key) CFG.BotKey = key and key.Name or "None"; saveConfig() end})
    toggle(page, "Keep learning", "BotLearn", "Adjusts its choices from every fight and remembers them.")
    toggle(page, "Record fights", "Record", "Saves every fight on this PC to train on later.")
    toggle(page, "Follow with camera", "BotCamera", "Keeps the enemy in view. Off only turns when needed.")
    W.statusRow(page, function() return bot.on and M.status or "Bot off" end)
    W.section(page, "Autoplay")
    toggle(page, "Autoplay", "Autoplay", "Leaves AFK, picks a character you own, joins, and joins again after every death and round. Off: you queue yourself.")
    toggle(page, "Autoplay ranked 1v1", "Ranked", "Goes to ranked, queues for 1v1, bans, picks and queues again. Turns the Auto Bot on. If your character is banned it plays Toji, Maka, Gilgamesh, then whoever has the most fights.", function(value)
        CFG.Ranked = value
        if value then setBot(true) end
        Auto.at, Auto.isRanked = 0, nil
    end)
    W.note(page, "Choosing a character below switches to it in the game, or after the current match if one is running.")
    W.statusRow(page, function() return "Autoplay: " .. Auto.status end)
    W.picker(page, {label = "Character", placeholder = "Search your characters", empty = "Your unlocked characters have not loaded yet",
        get = function() return CFG.Pick end, set = Auto.choose,
        items = function()
            local list = {{id = "best", label = "Best record", desc = "tests all, keeps the winners"}, {id = "random", label = "Random"}}
            for _, name in ipairs(Auto.owned()) do
                local won, n = Auto.record(name)
                table.insert(list, {id = name, label = name, desc = n > 0 and won .. " won of " .. n or ""})
            end
            return list
        end})
    W.section(page, "Experience")
    W.statusRow(page, function()
        return M.policy and string.format("Fighter v%d, %s simulated fights", M.policy.version, tostring(M.policy.fights)) or "No trained fighter installed: plain rules"
    end)
    W.statusRow(page, function()
        local won, n = recent()
        return string.format("Real fights: %d won, %d lost | last %d: %d won", brain.won, brain.lost, n, won)
    end)
    W.statusRow(page, function()
        return string.format("Abilities used: %d, landed: %d", M.skills, M.skillHits)
    end)
    W.statusRow(page, function()
        return string.format("Knows %d moves, %d characters | copied players: %d", count(brain.moves), count(brain.chars), #brain.humans)
    end)
    W.button(page, "Load new training", "Reads the fighter file again after a training run.", function()
        local ok, reason = loadPolicy()
        table.clear(bot.trace)
        Log.info(ok and "fighter v" .. M.policy.version .. " loaded" or reason)
    end)
    W.button(page, "Forget bot habits", "Clears what it adjusted in real fights. Keeps move data and records.", function() table.clear(brain.tune); brainDirty = true; saveBrain() end)

    page = Shell.page("Movement")
    W.section(page, "Movement")
    slider(page, "Speed", "Speed")
    toggle(page, "No slowdown", "NoSlow", "Ignores slows from hits and skills.")
    toggle(page, "Run while blocking", "BlockRun", "Keeps running speed with block held.")
    toggle(page, "Infinite jump", "InfJump", "Jump again in the air.")
    toggle(page, "No jump delay", "NoJumpLag", "Removes the pause between jumps.")
    W.note(page, "Everyone can see these. Leave them off to look legit.")

    page = Shell.page("Visuals")
    W.section(page, "Enemies")
    toggle(page, "Enemy chams", "Chams", "Red through walls. Gold is the current target.")
    toggle(page, "Name, health, ult", "Info", "Character, HP and awakening bar.")
    toggle(page, "Cooldowns", "Cooldowns", "Which of their moves are ready.")
    toggle(page, "Skill warnings", "Warnings", "Names the move being used, gold if it breaks blocks.")
    slider(page, "View range", "ViewRange")

    page = Shell.page("Settings")
    W.section(page, "Assist tuning")
    slider(page, "Reaction time (ms)", "Reaction")
    slider(page, "Defend chance (%)", "DefendChance")
    slider(page, "Hits before finisher", "ComboHits")
    slider(page, "Uptilt on hit", "UptiltHit")
    slider(page, "Aim cone (degrees)", "AimCone")
    slider(page, "Aim range", "AimRange")
    slider(page, "Perfect timing chance (%)", "TimingChance")
    slider(page, "Awaken below health (%)", "AwakenHp")
    W.section(page, "Session")
    W.note(page, "F8 turns everything off. End unloads.")
    W.button(page, "Panic OFF", "Turn the bot, assists, movement and visuals off.", panic)

    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        local key = input.KeyCode
        if key == Enum.KeyCode.F8 then panic() elseif key == Enum.KeyCode.End then M.destroy()
        elseif CFG.BotKey ~= "None" and key.Name == CFG.BotKey then setBot(not CFG.Bot); saveConfig() end
    end)
    local age = 0
    connect(RunService.Heartbeat, function(dt)
        if M.closed then return end
        local now = clock()
        if next(held) then guard("release", releaseDue, now) end
        if me then   -- my own stun is known exactly: the game tags me while it lasts. Every gap in his combo counts
            local held = Skills.stunned(me.model)
            if held == false and now < me.stun and now - (me.stun - (me.stunLen or STUN)) > 0.08 then me.stun = now
            elseif held and now >= me.stun then me.stun = now + 0.03 end
        end
        if me and bot.on then Skills.swings(now, held.MouseClick ~= nil) end
        if me and not bot.on then
            if CFG.Defense then guard("defense", defend, now) elseif guardState.blocking then release("Block"); guardState.blocking = false end
            if CFG.Combo or CFG.AutoM1 or CFG.Escape or CFG.Awaken then guard("assist", assist, now) end
        end
        age += dt
        if bot.on and me and age >= 0.02 and age < 0.1 and now >= me.stun then   -- a new attack, or free again: answer this frame, not up to 0.1 s later
            local t = threat(now, 0)
            local fresh = (t and t.start or 0) + (me.run and me.run.t or 0)   -- a hit of mine landed: next step at once
            if target and target.root.Parent then   -- his swing is over, he comes into reach, or the last moment to dash
                local late, to = now - target.swing, target.root.Position - me.root.Position
                local dist = to.Magnitude
                local closing = (me.root.AssemblyLinearVelocity - target.root.AssemblyLinearVelocity):Dot(to / math.max(dist, 0.1))
                fresh += (late >= 0.21 and late < 0.5 and 1e6 or 0) + (dist < math.max(14, Skills.m1reach(me)) and dist - closing * 0.2 < Skills.m1reach(me) and 2e6 or 0) + (t and t.gb and t.lands - now < 0.3 and 4e6 or 0) + (bot.cmd == BLOCK and Skills.finisher(target, now) and 8e6 or 0)
            end
            -- my own move is over, his began or ended, his guard dropped: this frame as well
            fresh = tostring(fresh) .. (me.flags.Action and "a" or "") .. (me.flags.NoAttack and "n" or "") .. (me.flags.UsingSkill and "u" or "") .. (me.flags.Dodging and "d" or "")
                .. (target and ((target.flags.UsingSkill and "U" or "") .. (target.flags.Action and "A" or "") .. (target.flags.Counter and "C" or "") .. (target.stun > now and "S" or "") .. (target.flags.Dodging and "D" or "") .. (blocking(target) and "B" or "")) or "")
            if fresh ~= bot.seen or bot.wasStunned or bot.leapWait and now - bot.leapWait < 0.15 then age = 0.1 end
            bot.seen, bot.wasStunned = fresh, false
        elseif me and now < me.stun then
            bot.wasStunned = true
            if bot.on and bot.cmd == BLOCK and held.Block and not blocking(me) and now - (bot.blockT or 0) > 0.05 then
                release("Block"); press("Block", 0.3); bot.blockT = now
            end
        end
        if age >= 0.1 then age = math.min(age - 0.1, 0.05); guard("think", think, now) end
    end)
    guard("scan", scan, clock()); refreshRays()
    if brain.style.harm ~= 2 or type(brain.harm) ~= "table" then brain.style.harm, brain.harm, brainDirty = 2, {}, true end
    Skills.hazard.watch(workspace)
    for _, folder in ipairs(workspace:GetChildren()) do if folder:IsA("Folder") and folder.Name ~= "FriendlyNPCs" and folder.Name ~= "Lobby" and folder.Name ~= "Leaderboards" then Skills.hazard.watch(folder) end end
    local thrown = workspace:FindFirstChild("Thrown")
    if thrown then connect(thrown.ChildAdded, function(part) if CFG.Record then Kits.throw(part) end end) end
    G[GKEY] = M; M.ready = true
    if CFG.Bot then startBot() end
    Shell.ready()
    local on = {}
    for key, value in pairs(CFG) do if value == true then table.insert(on, key) end end
    table.sort(on)
    Log.info("boot " .. BUILD_VERSION .. " fighter=v" .. (M.policy and M.policy.version or 0) .. " speed=" .. CFG.Speed .. " on: " .. table.concat(on, ","))
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed: " .. tostring(err)); M.destroy(); return end
return M
