-- Eat Blobs Hub v2026-12-29.3 (2026-12-29)
-- Changelog: .3 Smarter Autoplay: runs out of split range instead of past it, sees corners, hunts from further away,
--   does not pace around as a giant; splits, also twice or into a group, when the win beats the risk.
--   .2 The mouse never steers while Autoplay is on, also not in the drawn blob or the pause menu.
--   .1 Autoplay, auto split, dodge, virus guard, size colors, split range, merge timers, wide view.
-- Proof: dump 139165800763587/2026-12-29T09-17-33Z (PASS) + read-only live probes 2026-12-29.
--   Snapshots: Remotes.Snapshot -> Net.decode; every cell, virus and pellet in view with exact mass (0022, 0002:3149).
--   Steering: the render step sends Input(x, y, viewHalfW, viewHalfH, seq, frozen) 30 times a second (0002:8175).
--   The same aim goes to Predict.sent first, which moves the drawn blob on this screen (0002:8167, 0010).
--   Split and respawn: Action "split" n through the game's own function, Action "play" (0002:3817, 2182).
--   Rules: Config 0020, Motion 0021. Meals, split distance and view range measured live.
-- Posture: rung 6. No extra steering messages: the aim inside the game's own message is replaced. Splits and respawns
--   are the messages the keys and Play button send. The server and other players see how the blob moves.
--   No client check found in the dump; what the server checks is unknown.
-- Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-12-29.3"
local G, GKEY = getgenv(), "__EAT_BLOBS_HUB"
local HOST = G.__R3ST_HOST
local GAME_ID, PLACE_ID = 10781620822, 139165800763587
if game.GameId ~= GAME_ID and game.PlaceId ~= PLACE_ID then return end
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local RS = game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("eat_blobs_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end

-- BRAIN BEGIN (plain math: no Roblox calls, so tests/test_eat_blobs_hub.py can play whole matches with it)
local Brain = {}
do
    local EAT, MIN_SPLIT, MAX_CELLS = 1.3, 24, 32       -- Config 0020:20-24
    local MERGE = 0.5
    local HEADINGS, HORIZONS, WEIGHT = 32, {0.25, 0.6, 1.1, 1.8, 2.6}, {1, 1, 0.9, 0.7, 0.5}
    local sqrt, exp, max, min, cos, sin = math.sqrt, math.exp, math.max, math.min, math.cos, math.sin
    local COS, SIN = {}, {}
    for i = 1, HEADINGS do local a = (i - 1) * 2 * math.pi / HEADINGS; COS[i], SIN[i] = cos(a), sin(a) end

    local function radius(m) return 10 * sqrt(max(m, 0)) end              -- 0020:145
    local function speed(m) return 2000 * radius(max(m, 1)) ^ -0.38 end   -- 0020:149
    local function lunge(m) return 260 + 1.5 * radius(m) end              -- 0020:27-28; live splits fit this
    Brain.radius, Brain.speed, Brain.lunge = radius, speed, lunge
    local T = {tail = 1.5, double = 0.4, hunt = 1, wait = 3, keep = 0.12, risk = 1, fear = 0.6, virus = 2, escape = 1.05, chase = 0.55, depth = 0.8, last = 0.5, flee = 1, share = 0.4, grow = 1.25, rim = 16, twice = 1, roam = 0.006}      -- tuned with sim/run.py
    Brain.tuning = T

    -- A cell is swallowed when its centre is about a third of its radius inside the eater (58 live meals).
    local function touch(big, small) return radius(big) - 0.33 * radius(small) end
    local function canEat(big, small) return big > EAT * small end
    -- Centre distance at which `big` can eat `small` with one split; nil when its half is too small.
    local function splitReach(big, small)
        if big < MIN_SPLIT or not canEat(big / 2, small) then return nil end
        return lunge(big) + touch(big / 2, small)
    end
    -- The same with two splits in a row: good players do this for a big meal.
    local function doubleReach(big, small)
        if big < 2 * MIN_SPLIT or not canEat(big / 4, small) then return nil end
        return lunge(big) + 0.85 * lunge(big / 2) + touch(big / 4, small)
    end
    Brain.touch, Brain.canEat, Brain.splitReach = touch, canEat, splitReach

    local function hit(x) return x <= 0 and 1 + T.depth * math.log(1 - x) or exp(-x - T.tail * x * x) end

    local function graze(x) return x <= 0 and 1 + min(-x, 4) * 0.5 or exp(-x) end      -- viruses keep a wide soft edge

    -- world = {cells, others, viruses, food = {{x, y, m}}, clumps = {{x, y, n}}, arena, caution = 0..1}
    -- cell/other = {x, y, vx, vy, m}. Returns a prepared copy used by every question below.
    function Brain.prepare(world)
        local total, cx, cy, big, small = 0, 0, 0, nil, nil
        for _, c in ipairs(world.cells) do
            c.r = radius(c.m); total += c.m; cx += c.x * c.m; cy += c.y * c.m
            if not big or c.m > big.m then big = c end
            if not small or c.m < small.m then small = c end
        end
        if total <= 0 then return nil end
        local s = {world = world, total = total, x = cx / total, y = cy / total, big = big, small = small, n = #world.cells}
        table.sort(world.cells, function(a, b) return a.m > b.m end)
        s.lead = table.move(world.cells, 1, min(#world.cells, 8), 1, {})
        s.spread = 0
        for _, c in ipairs(s.lead) do s.spread = max(s.spread, sqrt((c.x - s.x) ^ 2 + (c.y - s.y) ^ 2) + c.r) end
        for _, c in ipairs(s.lead) do        -- the size this cell can suddenly have: touching cells merge
            local m = c.m
            for _, o in ipairs(world.cells) do
                if o ~= c and (o.x - c.x) ^ 2 + (o.y - c.y) ^ 2 < (o.r + c.r) ^ 2 * 1.1 then m += o.m end
            end
            c.full = m > c.m and radius(m) or c.r
        end
        s.threats, s.prey = {}, {}
        -- For each of my cells that can eat p: where to meet it, and its mass weighed by how soon that is.
        function s.plan(p)
            p.hunts = {}
            for i = 1, min(#s.lead, 4) do
                local c = s.lead[i]
                if canEat(c.m, p.m * 1.05) then
                    local v, dx, dy = speed(c.m), p.x - c.x, p.y - c.y
                    local d = max(sqrt(dx * dx + dy * dy), 1)
                    local reach = touch(c.m, p.m)
                    local jump = c.m / 2 >= MIN_SPLIT and s.n <= 4 and canEat(c.m / 2, p.m * 1.08) and 0.9 * lunge(c.m) + touch(c.m / 2, p.m)
                    local gap = max(d - max(reach, jump or 0), 0)
                    local away = (p.vx * dx + p.vy * dy) / d
                    -- it will notice me and turn away, unless the wall is behind it
                    local wall = sqrt(p.x * p.x + p.y * p.y) > world.arena - 500 and 0.4 or 1
                    local close = v - max(away, 0.55 * p.s * wall)
                    local t = gap <= 0 and 0 or gap / max(close, v * 0.12)
                    local tx, ty = dx + p.vx * min(t, 1.2) * 0.7, dy + p.vy * min(t, 1.2) * 0.7
                    local len = max(sqrt(tx * tx + ty * ty), 1)
                    table.insert(p.hunts, {x = tx / len, y = ty / len, worth = T.hunt * p.m * 0.8 * exp(-t / T.wait)})
                end
            end
        end
        for _, e in ipairs(world.others) do e.r = radius(e.m); e.s = speed(e.m) end
        for _, e in ipairs(world.others) do     -- full = its size once its touching pieces merge, which can happen any moment
            e.full = e.m
            for _, o in ipairs(world.others) do
                if o ~= e and o.owner == e.owner and (o.x - e.x) ^ 2 + (o.y - e.y) ^ 2 < (o.r + e.r) ^ 2 * 1.2 then e.full += o.m end
            end
            local d = sqrt((e.x - s.x) ^ 2 + (e.y - s.y) ^ 2)
            e.d = d
            if canEat(e.full * 1.04, small.m) and d < 900 + e.r + (doubleReach(e.full, small.m) or splitReach(e.full, small.m) or 0) then table.insert(s.threats, e) end
            if canEat(big.m, e.m * 1.05) and d < 3500 + big.r then table.insert(s.prey, e) end
        end
        table.sort(s.threats, function(a, b) return a.d - a.r < b.d - b.r end)
        table.sort(s.prey, function(a, b) return a.m / (a.d + 300) > b.m / (b.d + 300) end)
        -- Where to wander when nothing is close: to the most food on legs, else to the middle. Keeps a giant from pacing.
        local gx, gy = -s.x / world.arena * 0.6, -s.y / world.arena * 0.6
        for _, e in ipairs(world.others) do
            if canEat(big.m, e.m * 1.05) and e.m > 0.001 * total then
                local pull = min(e.m / total * 12, 1) * exp(-e.d / 5000) / max(e.d, 1)
                gx += (e.x - s.x) * pull; gy += (e.y - s.y) * pull
            end
        end
        local length = max(sqrt(gx * gx + gy * gy), 0.3)
        s.goalX, s.goalY = gx / length, gy / length
        for i = #s.threats, 15, -1 do s.threats[i] = nil end
        for i = #s.prey, 11, -1 do s.prey[i] = nil end
        for _, p in ipairs(s.prey) do s.plan(p) end
        return s
    end

    local function clampArena(x, y, r, arena)
        local limit, d = max(arena - r * 0.5, 0), sqrt(x * x + y * y)
        if d > limit then return x / d * limit, y / d * limit, d - limit end
        return x, y, 0
    end

    -- Several cells aim close by, so they drift together and merge; spread out when chased.
    local function aimRange(s, loss)
        if loss > 0.25 then return 900 + s.spread end
        return s.n > 1 and 220 + s.spread * 0.9 or 700
    end

    -- Expected share of my mass lost when the blob heads (hx, hy). Every cell walks to the same aim point.
    local function danger(s, hx, hy, viruses)
        local world, loss, cause, worst = s.world, 0, nil, 0
        local range = aimRange(s, s.fear or 0)
        local ax, ay = s.x + hx * range, s.y + hy * range
        local chase = 0.35 + T.chase * world.caution
        for _, c in ipairs(s.lead) do
            local v, share = speed(c.m), c.m / s.total
            local dx, dy = hx, hy
            if s.n > 1 then
                dx, dy = ax - c.x, ay - c.y
                local d = max(sqrt(dx * dx + dy * dy), 1)
                dx, dy = dx / d, dy / d
            end
            for _, e in ipairs(s.threats) do
                if canEat(e.full * 1.04, c.m) then
                    local real = canEat(e.m * 1.04, c.m)
                    local size = real and e.m or e.full             -- a merge that has not happened yet counts for less
                    local weight = real and 1 or MERGE
                    local near, far, peak = touch(size, c.m), splitReach(size * T.grow, c.m), 0     -- one meal from now it may be able to
                    local final = 0
                    local later = real and e.full > e.m and splitReach(e.full * 1.04, c.m)
                    local double = real and doubleReach(e.m, c.m)
                    local interest = min(1, 0.35 + 5 * c.m / e.full)            -- big blobs rarely split for crumbs
                    for i, t in ipairs(HORIZONS) do
                        local x, y = clampArena(c.x + dx * v * t, c.y + dy * v * t, c.r, world.arena)
                        local px, py = c.x - e.x, c.y - e.y
                        local pd = max(sqrt(px * px + py * py), 1)
                        local ex = e.x + (px / pd * e.s * chase + e.vx * (1 - chase) * 0.6) * t
                        local ey = e.y + (py / pd * e.s * chase + e.vy * (1 - chase) * 0.6) * t
                        local d = sqrt((x - ex) ^ 2 + (y - ey) ^ 2)
                        local p = hit((d - near) / (60 + 0.3 * c.r))
                        if far then p = max(p, 0.75 * interest * hit((d - far - 60) / (70 + 110 * world.caution))) end
                        if double then p = max(p, T.double * interest * interest * hit((d - double) / (70 + 110 * world.caution))) end
                        if later then p = max(p, MERGE * 0.75 * interest * hit((d - later - 60) / (70 + 110 * world.caution))) end
                        peak = max(peak, p * WEIGHT[i] * weight)
                        final = p * weight            -- where this heading ends up: still in reach, or out of it
                    end
                    peak = peak * (1 - T.last) + final * T.last
                    if peak * share > worst then worst, cause = peak * share, e end
                    loss += peak * share
                end
            end
            if viruses and s.n < MAX_CELLS then
                for _, w in ipairs(world.viruses) do
                    if c.m > w.m * 0.97 then
                        local fx, fy = w.x - c.x, w.y - c.y
                        local along = fx * dx + fy * dy
                        local ahead = math.clamp(along, 0, v * 1.4)
                        local d = sqrt((fx - dx * ahead) ^ 2 + (fy - dy * ahead) ^ 2)
                        if along > 0 or d < c.full then
                            loss += T.virus * share * max(graze((d - c.r - 20) / T.rim), min(0.6 * graze((d - c.full - 10) / T.rim), 1)) * (1 - 0.5 * ahead / (v * 1.4))
                        end
                    end
                end
            end
        end
        return loss, cause
    end
    function Brain.danger(s, dx, dy) return danger(s, dx, dy, true) end

    -- Mass gained by heading (dx, dy), as a share of my own.
    local function gain(s, dx, dy)
        local world, got, target = s.world, 0, nil
        local v = speed(s.big.m)
        for _, f in ipairs(world.food) do
            local best = 0
            for i = 1, min(#s.lead, 5) do
                local c = s.lead[i]
                local fx, fy = f.x - c.x, f.y - c.y
                local along = fx * dx + fy * dy
                if along > 0 and math.abs(fx * dy - fy * dx) < c.r + 6 then
                    best = max(best, exp(-max(along - c.r, 0) / v / 1.3))
                end
            end
            got += best * f.m
        end
        local far = 0
        for _, k in ipairs(world.clumps) do
            local fx, fy = k.x - s.x, k.y - s.y
            local d = sqrt(fx * fx + fy * fy)
            local facing = (fx * dx + fy * dy) / max(d, 1)
            if facing > 0.6 then far += k.n * facing ^ 6 * exp(-max(d - s.big.r, 0) / v / 3) end
        end
        got += far * 0.06
        got += T.roam * s.total * (dx * s.goalX + dy * s.goalY)
        local bestPrey = 0
        for _, p in ipairs(s.prey) do
            for _, h in ipairs(p.hunts) do
                local toward = h.x * dx + h.y * dy
                if toward > 0.3 and h.worth * toward ^ 4 > bestPrey then bestPrey, target = h.worth * toward ^ 4, p end
            end
        end
        got += bestPrey
        -- away from the wall: half the food and no way out
        local edge = world.arena - sqrt(s.x * s.x + s.y * s.y) - s.big.r
        if edge < 700 then got -= s.total * 0.05 * (1 - edge / 700) * max(0, (s.x * dx + s.y * dy) / max(sqrt(s.x * s.x + s.y * s.y), 1)) end
        return got / s.total, target, bestPrey
    end

    -- Heading (hx, hy) for a moment, then the best turn: how much room is left to everything that can eat me?
    -- Sees corners and walls that a straight line misses. 0 = plenty of room.
    local TURNS = {0, 0.6, -0.6, 1.3, -1.3, 2.2, -2.2}
    local function trapped(s, hx, hy)
        local c, world = s.big, s.world
        local v, base, best = speed(c.m), math.atan2(hy, hx), nil
        for _, turn in ipairs(TURNS) do
            local tx, ty = cos(base + turn), sin(base + turn)
            local x, y, worst = c.x, c.y, 0
            for _, e in ipairs(s.hunters) do e.px, e.py = e.x, e.y end
            for step = 1, 6 do
                local dx, dy = hx, hy
                if step > 2 then dx, dy = tx, ty end
                x, y = clampArena(x + dx * v * 0.6, y + dy * v * 0.6, c.r, world.arena)
                for _, e in ipairs(s.hunters) do
                    local ex, ey = x - e.px, y - e.py
                    local d = max(sqrt(ex * ex + ey * ey), 1)
                    local go = min(e.s * 0.6 * 0.9, d)
                    e.px += ex / d * go; e.py += ey / d * go
                    worst = max(worst, hit((d - go - e.near) / 120), e.far and 0.6 * e.keen * hit((d - go - e.far) / 160) or 0)
                end
            end
            if not best or worst < best then best = worst end
        end
        return best
    end

    -- Best heading. `keep` is the last heading, so the blob does not shake between equal choices.
    function Brain.steer(s, keep)
        s.hunters = {}
        for _, e in ipairs(s.threats) do
            if #s.hunters < 6 and canEat(e.m * 1.04, s.big.m) and e.d < 2200 + e.r then
                e.near, e.far, e.keen = touch(e.m, s.big.m), splitReach(e.m * T.grow, s.big.m), min(1, 0.35 + 5 * s.big.m / e.m)
                table.insert(s.hunters, e)
            end
        end
        local fear, best = (3 + 9 * s.world.caution) * T.fear, nil
        for i = 1, HEADINGS do
            local dx, dy = COS[i], SIN[i]
            local loss, cause = danger(s, dx, dy, true)
            local got, target, prey = gain(s, dx, dy)
            if #s.hunters > 0 and T.flee > 0 then loss += T.flee * trapped(s, dx, dy) * s.big.m / s.total end
            local score = got - loss * fear
            if keep then score += (0.01 + T.keep * got) * (dx * keep.x + dy * keep.y) end
            if not best or score > best.score then
                best = {x = dx, y = dy, score = score, loss = loss, cause = cause, gain = got,
                    target = prey > got * s.total * 0.5 and target or nil}
            end
        end
        return best
    end

    -- The player steers (dx, dy); returns a safer heading only when theirs costs clearly more.
    function Brain.assist(s, dx, dy, dodge, guard)
        local threats, viruses = s.threats, s.world.viruses
        if not dodge then s.threats = {} end
        local mine = danger(s, dx, dy, guard)
        local best
        if mine > 0.3 then
            for i = 1, HEADINGS do
                local loss, cause = danger(s, COS[i], SIN[i], guard)
                local score = (COS[i] * dx + SIN[i] * dy) * 0.12 - loss
                if not best or score > best.score then best = {x = COS[i], y = SIN[i], score = score, loss = loss, cause = cause} end
            end
        end
        s.threats, s.world.viruses = threats, viruses
        return best and best.loss < mine * 0.7 and best or nil
    end

    -- How likely a piece of mass m at (x, y) is eaten soon after the split.
    local function exposed(s, x, y, m, skip, margin)
        local worst = 0
        for _, e in ipairs(s.world.others) do
            if e ~= skip and canEat(e.full * 1.06, m) then
                local d = sqrt((e.x - x) ^ 2 + (e.y - y) ^ 2)
                local near, far = touch(e.full, m) + 0.6 * margin, splitReach(e.full * 1.06, m)
                if d < near then return 1 end
                worst = max(worst, 0.5 * max(1 - (d - near) / 300, 0))
                if far and d < far + margin then
                    worst = max(worst, min(1, 0.3 + 5 * m / e.full) * (d < far and 1 or 1 - (d - far) / margin))
                end
            end
        end
        return worst
    end

    -- A split makes every big cell throw a half at the aim point. Returns the mass that is likely lost; nil = hits a virus.
    local function splitCost(s, ax, ay, prey, margin, twice)
        local lost = 0
        for _, c in ipairs(s.world.cells) do
            local m = c.m
            if m >= MIN_SPLIT then
                m = m / (twice and 4 or 2)
                local dx, dy = ax - c.x, ay - c.y
                local d = max(sqrt(dx * dx + dy * dy), 1)
                dx, dy = dx / d, dy / d
                local full, fed = 0.95 * lunge(c.m) + (twice and 0.9 * lunge(c.m / 2) or 0) + speed(m) * 0.5, m + prey.m
                local x, y = clampArena(c.x + dx * full, c.y + dy * full, c.r, s.world.arena)
                for _, w in ipairs(s.world.viruses) do
                    if fed > w.m * 0.95 then
                        local wx, wy = w.x - c.x, w.y - c.y
                        local along = math.clamp(wx * dx + wy * dy, 0, full)
                        if (wx - dx * along) ^ 2 + (wy - dy * along) ^ 2 < (radius(fed) + 25) ^ 2 then return nil end
                    end
                end
                lost += fed * exposed(s, x, y, m, prey, margin)
            end
            lost += (twice and c.m >= MIN_SPLIT and 3 or 1) * m * exposed(s, c.x, c.y, m, prey, margin)
        end
        return lost
    end

    -- Everything else a half eats on the way, so a group of small pieces counts as one meal.
    local function alongPath(s, c, ux, uy, half, reach, prey)
        local extra, r = 0, radius(half)
        for _, e in ipairs(s.world.others) do
            if e ~= prey and canEat(half, e.m * 1.08) then
                local fx, fy = e.x - c.x, e.y - c.y
                local along = fx * ux + fy * uy
                if along > c.r and along < reach and math.abs(fx * uy - fy * ux) < r * 0.8 then extra += e.m end
            end
        end
        return extra
    end

    -- One split that eats something and wins clearly more than it puts at risk. {x, y, prey} = where to aim.
    function Brain.strike(s, minShare, maxPieces)
        if s.n * 2 > maxPieces then return nil end
        local best
        local margin = 60 + 220 * s.world.caution
        for _, p in ipairs(s.prey) do
            for i = 1, min(#s.lead, 4) do
                local c = s.lead[i]
                local half = c.m / 2
                if c.m >= MIN_SPLIT * 1.02 and canEat(half, p.m * 1.08) and p.m >= minShare * T.share * s.total * 0.3 then
                    local hr, hv, reach = radius(half), speed(half), touch(half, p.m) * 0.96
                    local away = sqrt((p.x - c.x) ^ 2 + (p.y - c.y) ^ 2)
                    if away > touch(c.m, p.m) + 25 then
                        for _, t in ipairs({0.15, 0.3, 0.45, 0.6}) do
                            local run = 0.35 * p.s * t / max(away, 1)
                            local px = p.x + p.vx * t * 0.65 + (p.x - c.x) * run
                            local py = p.y + p.vy * t * 0.65 + (p.y - c.y) * run
                            local fx, fy = px - c.x, py - c.y
                            local d = sqrt(fx * fx + fy * fy)
                            local travel = 0.88 * lunge(c.m) * (1 - exp(-6 * t)) + hv * t
                            if travel + reach >= d then
                                local ux, uy = fx / max(d, 1), fy / max(d, 1)
                                local lost = splitCost(s, px + ux * 400, py + uy * 400, p, margin)
                                local meal = p.m + (lost and alongPath(s, c, ux, uy, half, travel, p) or 0)
                                local win = lost and meal * 0.8 - lost * T.risk or 0
                                if win > 0 and meal >= minShare * T.share * s.total and (not best or win > best.win) then
                                    best = {win = win, x = c.x + ux * (d + 400), y = c.y + uy * (d + 400), prey = p}
                                end
                                break
                            end
                        end
                    end
                end
            end
        end
        -- Two splits in a row reach much further, for a prize that is worth four pieces.
        if best or T.twice == 0 or s.n > 1 then return best end
        local c = s.big
        local piece = c.m / 4
        if piece < MIN_SPLIT then return nil end
        for _, p in ipairs(s.prey) do
            if canEat(piece, p.m * 1.1) and p.m >= 0.08 * s.total then
                local away = max(sqrt((p.x - c.x) ^ 2 + (p.y - c.y) ^ 2), 1)
                local t = 0.5
                local run = 0.5 * p.s * t / away
                local px, py = p.x + p.vx * t * 0.6 + (p.x - c.x) * run, p.y + p.vy * t * 0.6 + (p.y - c.y) * run
                local fx, fy = px - c.x, py - c.y
                local d = max(sqrt(fx * fx + fy * fy), 1)
                local travel = 0.82 * (lunge(c.m) + lunge(c.m / 2)) + 0.5 * speed(piece) * t
                if travel + touch(piece, p.m) * 0.9 >= d then
                    local lost = splitCost(s, px + fx / d * 400, py + fy / d * 400, p, margin, true)
                    local win = lost and p.m * 0.7 - lost * T.risk or 0
                    if win > 0 and (not best or win > best.win) then
                        best = {win = win, twice = true, x = c.x + fx / d * (d + 400), y = c.y + fy / d * (d + 400), prey = p}
                    end
                end
            end
        end
        return best
    end

    -- Last resort: about to be swallowed whole, and a lunge saves half.
    function Brain.escape(s, plan)
        local c, e = s.big, plan.cause
        if s.n > 2 or not e or plan.loss < T.escape or c.m < 2 * MIN_SPLIT or not canEat(e.m, c.m) then return nil end
        local gap = sqrt((e.x - c.x) ^ 2 + (e.y - c.y) ^ 2) - touch(e.m, c.m)
        if gap > 0.35 * e.s then return nil end
        local best
        for i = 1, HEADINGS do
            local far = lunge(c.m) + 0.4 * speed(c.m / 2)
            local x, y, over = clampArena(c.x + COS[i] * far, c.y + SIN[i] * far, c.r, s.world.arena)
            local room = 1e9
            for _, o in ipairs(s.world.others) do
                if canEat(o.m, c.m / 2) then
                    room = min(room, sqrt((o.x - x) ^ 2 + (o.y - y) ^ 2) - (splitReach(o.m, c.m / 2) or touch(o.m, c.m / 2)))
                end
            end
            if not best or room - over > best.room then best = {x = x, y = y, room = room - over} end
        end
        return best and best.room > -0.4 * lunge(e.m) and best or nil
    end

    function Brain.aim(s, plan)
        local range = aimRange(s, plan.loss)
        return s.x + plan.x * range, s.y + plan.y * range
    end
end
-- BRAIN END

local DEFAULTS = {Autoplay = false, Respawn = true, Attack = true, StayOnline = true, Caution = 80,
    AutoSplit = false, Dodge = false, Guard = false,
    Colors = true, Masses = true, Reach = true, MyReach = true, Merge = true, Arrows = true, Wide = true, Zoom = 200}
local LIMITS = {Caution = {0, 100, 5}, Zoom = {200, 400, 10}}
local CFG = table.clone(DEFAULTS)
local FILE = "eat_blobs_hub_config.json"
local function valid(key, value: any)
    if type(value) ~= type(DEFAULTS[key]) then return nil end
    if type(value) == "number" then
        if value ~= value or math.abs(value) == math.huge then return nil end
        local lim = LIMITS[key]
        return math.clamp(math.floor(value / lim[3] + 0.5) * lim[3], lim[1], lim[2])
    end
    return value
end
local okConfig, data = pcall(function() return Http:JSONDecode(readfile(FILE)) end)
if okConfig and type(data) == "table" then
    for key in pairs(DEFAULTS) do local value = valid(key, data[key]); if value ~= nil then CFG[key] = value end end
end

local M = {build = BUILD_VERSION, cfg = CFG, ready = false, closed = false, lastError = nil, Brain = Brain,
    lives = 0, deaths = 0, kills = 0, splits = 0, best = 0, mass = 0, state = "Waiting for the game"}
local conns, live = {}, {}
local Shell, layer, screen
local function saveConfig()
    local ok, err = pcall(function() writefile(FILE, Http:JSONEncode(CFG)) end)
    if not ok then Log.err("config save failed"); return false, tostring(err) end
    return true
end
local function connect(signal, fn) local c = signal:Connect(fn); table.insert(conns, c); return c end

-- The running game client: its own functions hold the state, found by shape so a small update does not break it. ----
local STATES = {menu = true, spawning = true, playing = true, dead = true, spectating = true}
local net              -- {config, remotes, snap, menuAt, idxAt, lists, client, ui, foods, grid, render, inputAt, profile}
local proxy            -- stands in for the Input remote inside the render step only
local nextBind = 0
local function upvalues(fn) local ok, t = pcall(debug.getupvalues, fn); return ok and type(t) == "table" and t or {} end
local function isClient(fn) return string.find(tostring(debug.info(fn, "s")), "AgarClient$") ~= nil end
local function listener(remote)
    for _, c in ipairs(getconnections(remote.OnClientEvent)) do
        if type(c.Function) == "function" and isClient(c.Function) then return c.Function end
    end
    return nil
end
local function has(t, ...)
    if type(t) ~= "table" then return false end
    for _, key in ipairs({...}) do if rawget(t, key) == nil then return false end end
    return true
end

local function bind()
    local shared = RS:FindFirstChild("AgarShared")
    local remotes = shared and shared:FindFirstChild("Remotes")
    if not remotes then return "the game" end
    local n = {remotes = remotes, config = require(shared.Config), lists = {}}
    n.snap, n.msg = listener(remotes.Snapshot), listener(remotes.Msg)
    if not n.snap or not n.msg then return "the game client" end
    for i, v in pairs(upvalues(n.snap)) do
        if type(v) == "string" and STATES[v] then n.menuAt = i
        elseif type(v) == "number" and v % 1 == 0 then n.idxAt = i
        elseif has(v, "decode", "maxZoom", "split") then n.client = v
        elseif type(v) == "table" and type(v[1]) == "table" and v[1].ents then table.insert(n.lists, v) end
    end
    local food
    for _, v in pairs(upvalues(n.msg)) do
        if has(v, "eaten", "cull", "add") then food = v elseif has(v, "touch", "hud", "menu") then n.ui = v end
    end
    if not (n.menuAt and n.idxAt and n.client and #n.lists > 0 and food and n.ui) then return "the first game data" end
    for _, v in pairs(upvalues(food.eaten)) do
        local _, first = next(v)
        if has(first, "key", "x", "y") then n.foods = v
        elseif type(first) == "table" then local _, flag = next(first); if flag == true then n.grid = v end end
    end
    if not n.foods or not n.grid then return "the food map" end
    for _, fn in ipairs(getgc(false)) do
        if type(fn) == "function" and islclosure(fn) and isClient(fn) then
            local held, at = upvalues(fn), nil
            for i, v in pairs(held) do if v == remotes.Input then at = i end end
            if at then
                n.render, n.inputAt = fn, at
                for _, v in pairs(held) do if has(v, "settings", "setBind") then n.profile = v elseif has(v, "sent", "takeOwnEvents") then n.predict = v end end
                break
            end
        end
    end
    if not n.render or not n.predict then return "the steering code" end
    net = n
    return nil
end

-- These tables start empty, so they are looked up again until they hold something.
local function lazy(name, test)
    if net[name] then return net[name] end
    for _, v in pairs(upvalues(net.msg)) do
        if type(v) == "table" then local _, first = next(v); if type(first) == "table" and test(first) then net[name] = v; return v end end
    end
    return nil
end
local function owners() return lazy("owners", function(o) return o.name ~= nil and o.uid ~= nil and o.skin ~= nil end) or {} end
local function bodies() return lazy("bodies", function(o) return o.kind ~= nil and o.owner ~= nil and o.tr ~= nil end) or {} end
local function menuState() return net and debug.getupvalue(net.snap, net.menuAt) end
local function myIndex() return debug.getupvalue(net.snap, net.idxAt) end
local function playing() return net ~= nil and menuState() == "playing" and (CFG.Autoplay or not net.client.paused) end
local function ally(owner)
    local info, party = owners()[owner], net.ui.party
    return info ~= nil and (info.uid or 0) ~= 0 and party ~= nil and party.uids ~= nil and party.uids[info.uid] == true
end
local function nameOf(owner) local info = owners()[owner]; return info and tostring(info.name) or "a blob" end

-- What is around me -----------------------------------------------------------------------------------------------
local tracks = {}      -- id -> {x, y, t, vx, vy, seen, born, m}
local lastT, viewMass, viewCells = 0, 0, 0
local GRID = 400

local function newest()
    local best
    for _, list in ipairs(net.lists) do local s = list[#list]; if s and (not best or s.t > best.t) then best = s end end
    return best
end

local function look(snap)
    local mine, lead = myIndex(), math.clamp(workspace:GetServerTimeNow() - snap.t, 0, 0.3) + 0.06
    local world = {cells = {}, others = {}, viruses = {}, food = {}, clumps = {}, caution = CFG.Caution / 100,
        arena = net.config.arenaRadius(net.config.MODE_BY_ID[net.client.mode])}
    local loose, total, big = {}, 0, nil
    for id, e in pairs(snap.ents) do
        local k = tracks[id]
        if not k then k = {x = e.x, y = e.y, t = snap.t, vx = 0, vy = 0, born = snap.t, m = e.m}; tracks[id] = k end
        if snap.t > k.t then
            local dt = snap.t - k.t
            k.vx += ((e.x - k.x) / dt - k.vx) * 0.6; k.vy += ((e.y - k.y) / dt - k.vy) * 0.6
            k.x, k.y, k.t = e.x, e.y, snap.t
        end
        k.seen = snap.t
        local at = {x = e.x + k.vx * lead, y = e.y + k.vy * lead, vx = k.vx, vy = k.vy, m = e.m, owner = e.o, id = id}
        if e.k == 2 then table.insert(world.viruses, at)
        elseif e.k == 1 then table.insert(loose, at)
        elseif e.o == mine then
            table.insert(world.cells, at); total += e.m
            if not big or e.m > big.m then big = at end
        elseif not ally(e.o) then table.insert(world.others, at) end
    end
    for id, k in pairs(tracks) do if k.seen ~= snap.t then tracks[id] = nil end end
    viewMass, viewCells = total, #world.cells
    M.mass = total; M.best = math.max(M.best, total)
    if not big then return nil end
    local r = Brain.radius(big.m)
    local reach = Brain.speed(big.m) * 2.2 + r
    for _, e in ipairs(loose) do if Brain.canEat(big.m, e.m) then table.insert(world.food, e) end end
    local gx, gy = math.floor(big.x / GRID), math.floor(big.y / GRID)
    local span = 7 + math.floor(r / GRID)
    for ix = gx - span, gx + span do
        for iy = gy - span, gy + span do
            local slots = net.grid[(ix + 1024) * 2048 + iy + 1024]
            if slots and next(slots) then
                local x, y = (ix + 0.5) * GRID, (iy + 0.5) * GRID
                if math.sqrt((x - big.x) ^ 2 + (y - big.y) ^ 2) < reach + 280 then
                    for slot in pairs(slots) do
                        local f = net.foods[slot]
                        if f and (f.x - big.x) ^ 2 + (f.y - big.y) ^ 2 < reach * reach then table.insert(world.food, {x = f.x, y = f.y, m = 1}) end
                    end
                else
                    local count = 0
                    for _ in pairs(slots) do count += 1 end
                    table.insert(world.clumps, {x = x, y = y, n = count})
                end
            end
        end
    end
    return world
end

-- Steering --------------------------------------------------------------------------------------------------------
local aim              -- {x, y, at}: replaces the pointer in the game's own message
local wanted           -- where the player points: {x, y}
local strike           -- {x, y, fire, stop}
local plan, scene, lastSplit = nil, nil, 0

-- Where the blob goes. With Autoplay on the pointer is never used: newest aim, or hold still until there is one.
local function pick(x, y, frozen)
    wanted = {x = x, y = y}
    if M.closed or not playing() then return x, y, frozen end
    local now = os.clock()
    if strike and now < strike.stop then return strike.x, strike.y, false end
    if CFG.Autoplay then
        if aim then return aim.x, aim.y, false end
        return 0, 0, true
    end
    if aim and now - aim.at < 0.4 then return aim.x, aim.y, false end
    return x, y, frozen
end

local function sight(halfW, halfH)      -- what the game itself sends at full zoom out
    if M.closed or not CFG.Wide or not playing() or viewMass <= 0 or halfH <= 0 then return halfW, halfH end
    local full = net.config.viewHalfHeight(viewMass, viewCells) * 2
    if full > halfH then return halfW * full / halfH, full end
    return halfW, halfH
end

local sentHook, sentReal
local function attach()
    local real, predict, chosen = net.remotes.Input, net.predict, nil
    sentReal = predict.sent
    sentHook = function(x, y, at, frozen)      -- runs just before the message, so both get the same aim
        chosen = table.pack(pick(x, y, frozen))
        return sentReal(chosen[1], chosen[2], at, chosen[3])
    end
    proxy = {FireServer = function(_, x, y, halfW, halfH, seq, frozen)
        local to = chosen or table.pack(pick(x, y, frozen))
        chosen = nil
        local ok, w, h = pcall(sight, halfW, halfH)
        if not ok then M.routeError = tostring(w); w, h = halfW, halfH end
        return real:FireServer(to[1], to[2], w, h, seq, to[3])
    end}
    predict.sent = sentHook
    debug.setupvalue(net.render, net.inputAt, proxy)
    assert(debug.getupvalue(net.render, net.inputAt) == proxy and predict.sent == sentHook, "steering hook did not hold")
end
local function detach()
    if sentHook and net and net.predict.sent == sentHook then net.predict.sent = sentReal end
    if proxy and net and debug.getupvalue(net.render, net.inputAt) == proxy then
        debug.setupvalue(net.render, net.inputAt, net.remotes.Input)
    end
    proxy, sentHook = nil, nil
end

local function throwAt(x, y, now, times)      -- aim first, so the server already looks there when the split arrives
    strike = {x = x, y = y, fire = now + 0.05, stop = now + 0.2, times = times or 1}
    lastSplit = now
end

local function think()
    local now = os.clock()
    if strike and strike.fire and now >= strike.fire then
        strike.fire = nil
        if playing() then net.client.split(strike.times); M.splits += 1 end
    end
    if not playing() then aim, plan, scene, strike = nil, nil, nil, nil; viewMass = 0; return end
    local snap = newest()
    if not snap or snap.t == lastT then return end
    if snap.t > lastT and snap.t - lastT < 0.045 then return end
    lastT = snap.t
    local world = look(snap)
    local s = world and Brain.prepare(world)
    scene = s
    if not s then return end
    local canSplit = now - lastSplit > 0.45
    if CFG.Autoplay then
        s.fear = plan and plan.loss or 0
        plan = Brain.steer(s, plan)
        local x, y = Brain.aim(s, plan)
        aim = {x = x, y = y, at = now}
        if plan.cause and plan.loss > 0.25 then M.state = "Running from " .. nameOf(plan.cause.owner)
        elseif plan.target then M.state = "Chasing " .. nameOf(plan.target.owner)
        else M.state = "Eating pellets" end
        if canSplit then
            local kill = CFG.Attack and Brain.strike(s, s.n == 1 and 0.06 or 0.1, 8)
            local out = not kill and Brain.escape(s, plan)
            if kill then M.state = "Splitting onto " .. nameOf(kill.prey.owner); throwAt(kill.x, kill.y, now, kill.twice and 2 or 1)
            elseif out then M.state = "Splitting away"; throwAt(out.x, out.y, now) end
        end
        return
    end
    plan, aim = nil, nil
    M.state = "Autoplay is off"
    if (CFG.Dodge or CFG.Guard) and wanted then
        local dx, dy = wanted.x - s.x, wanted.y - s.y
        local d = math.sqrt(dx * dx + dy * dy)
        local safer = d > 1 and Brain.assist(s, dx / d, dy / d, CFG.Dodge, CFG.Guard)
        if safer then aim = {x = s.x + safer.x * (900 + s.spread), y = s.y + safer.y * (900 + s.spread), at = now} end
    end
    if CFG.AutoSplit and canSplit then
        local kill = Brain.strike(s, 0.06, 8)
        if kill then throwAt(kill.x, kill.y, now, kill.twice and 2 or 1) end
    end
end
M.think = think

local stateNow, stateSince, nextPlay = nil, 0, 0
local function respawn()
    local now, state = os.clock(), menuState()
    if state ~= stateNow then stateNow, stateSince = state, now end
    if not (CFG.Autoplay and CFG.Respawn) or (state ~= "dead" and state ~= "menu") then return end
    local menu = net.ui.menu
    if now - stateSince < 2 or now < nextPlay or not menu.showing then return end      -- a shop or settings page is open
    nextPlay = now + 6
    M.state = "Starting a new life"
    local profile = net.profile and net.profile.data
    net.remotes.Action:FireServer("play", menu.name(), menu.color(), profile and profile.skin or "")
end
M.respawn = respawn

local zoomed           -- {original, ours}
local function zoomStep()
    local client = net.client
    if CFG.Zoom > 200 and not zoomed then
        local z = {original = client.maxZoom}
        function z.ours() return playing() and math.max(z.original(), CFG.Zoom / 100) or z.original() end
        client.maxZoom = z.ours; zoomed = z
    elseif CFG.Zoom <= 200 and zoomed then
        if client.maxZoom == zoomed.ours then client.maxZoom = zoomed.original end
        zoomed = nil
    end
end

-- Drawing: rings on our own screen layer ------------------------------------------------------------------------------
local RED, ORANGE, GREEN = Color3.fromRGB(255, 60, 60), Color3.fromRGB(255, 165, 50), Color3.fromRGB(60, 220, 90)
local CYAN, WHITE = Color3.fromRGB(40, 200, 255), Color3.fromRGB(255, 255, 255)
local rings, labels, arrows = {}, {}, {}
local used = {ring = 0, label = 0, arrow = 0}

local function short(m)
    if m >= 1000 then return string.format("%.1fk", m / 1000) end
    return string.format("%d", m)
end
local function ring(x, y, r, color, thick, fade)
    used.ring += 1
    local e = rings[used.ring]
    if not e then
        e = {frame = Instance.new("Frame")}
        e.frame.AnchorPoint = Vector2.new(0.5, 0.5); e.frame.BackgroundTransparency = 1
        local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(1, 0); corner.Parent = e.frame
        e.stroke = Instance.new("UIStroke"); e.stroke.Parent = e.frame
        e.frame.Parent = screen; rings[used.ring] = e
    end
    e.frame.Visible = true
    e.frame.Position = UDim2.fromOffset(x, y); e.frame.Size = UDim2.fromOffset(r * 2, r * 2)
    e.stroke.Color = color; e.stroke.Thickness = thick; e.stroke.Transparency = fade
end
local function text(pool, kind, x, y, words, color, size)
    used[kind] += 1
    local e = pool[used[kind]]
    if not e then
        e = Instance.new("TextLabel"); e.AnchorPoint = Vector2.new(0.5, 0.5); e.Size = UDim2.fromOffset(160, 20)
        e.BackgroundTransparency = 1; e.Font = Enum.Font.GothamBold
        e.TextStrokeColor3 = Color3.new(0, 0, 0); e.TextStrokeTransparency = 0.2
        e.Parent = screen; pool[used[kind]] = e
    end
    e.Visible = true; e.Position = UDim2.fromOffset(x, y); e.TextColor3 = color; e.TextSize = size
    if e.Text ~= words then e.Text = words end
end
local function hideRest()
    for i = used.ring + 1, #rings do rings[i].frame.Visible = false end
    for i = used.label + 1, #labels do labels[i].Visible = false end
    for i = used.arrow + 1, #arrows do arrows[i].Visible = false end
end

local function draw()
    used.ring, used.label, used.arrow = 0, 0, 0
    local cam = workspace.CurrentCamera
    if not cam or not net or not playing() or not scene then hideRest(); return end
    local function project(x, y) return cam:WorldToViewportPoint(Vector3.new(x * 0.1, 0, y * 0.1)) end
    local origin, step = project(scene.x, scene.y), project(scene.x + 100, scene.y)
    local scale = math.abs(step.X - origin.X) / 100
    local view, mine = cam.ViewportSize, myIndex()
    local big, small = scene.big, scene.small
    for id, b in pairs(bodies()) do
        if b.kind == 0 and not b.dying then
            local at, r = project(b.x, b.y), b.r * scale
            local onScreen = at.X > -r and at.Y > -r and at.X < view.X + r and at.Y < view.Y + r
            if b.owner == mine then
                local k = tracks[id]
                if onScreen and CFG.Merge and scene.n > 1 and k then
                    local left = k.born + net.config.mergeTime(b.m) - lastT
                    text(labels, "label", at.X, at.Y + r * 0.45, left > 0 and string.format("%.0fs", math.ceil(left)) or "merge", WHITE, 14)
                end
                if onScreen and CFG.MyReach and b.m >= 24 and scene.n <= 4 then ring(at.X, at.Y, (Brain.lunge(b.m) * 0.9 + Brain.radius(b.m / 2)) * scale, CYAN, 1, 0.65) end
            elseif not ally(b.owner) then
                local eatsAll, eatsSome = Brain.canEat(b.m, big.m), Brain.canEat(b.m, small.m)
                local color = eatsAll and RED or eatsSome and ORANGE or Brain.canEat(big.m, b.m) and GREEN or nil
                if onScreen then
                    if CFG.Colors and color then
                        local bySplit = color == GREEN and Brain.canEat(big.m / 2, b.m)
                        ring(at.X, at.Y, r + 2, color, (bySplit or color == RED) and 5 or 3, 0.1)
                    end
                    if CFG.Masses and r > 9 then text(labels, "label", at.X, at.Y + r * 0.45, short(b.m), color or WHITE, math.clamp(r * 0.35, 11, 22)) end
                    local far = CFG.Reach and eatsSome and Brain.splitReach(b.m, eatsAll and big.m or small.m)
                    if far then ring(at.X, at.Y, far * scale, RED, 2, 0.55) end
                elseif CFG.Arrows and eatsSome then
                    local dx, dy = at.X - view.X / 2, at.Y - view.Y / 2
                    local fit = math.min((view.X / 2 - 60) / math.max(math.abs(dx), 1), (view.Y / 2 - 60) / math.max(math.abs(dy), 1))
                    text(arrows, "arrow", view.X / 2 + dx * fit, view.Y / 2 + dy * fit, "! " .. short(b.m), eatsAll and RED or ORANGE, 18)
                end
            end
        end
    end
    hideRest()
end

-- Lifecycle ---------------------------------------------------------------------------------------------------------
local function release()
    aim, strike, plan, scene = nil, nil, nil, nil
    if zoomed and net and net.client.maxZoom == zoomed.ours then net.client.maxZoom = zoomed.original end
    zoomed = nil
end
local function panic()
    for key, value in pairs(DEFAULTS) do if type(value) == "boolean" then CFG[key] = false end end
    CFG.Zoom = 200
    release(); saveConfig()
end
M.panic = panic

function M.destroy()
    if M.closed then return end
    M.closed = true; M.ready = false
    if Shell then Shell.W.flush() end
    for _, c in ipairs(conns) do c:Disconnect() end
    release(); detach()
    if layer then layer:Destroy(); layer, screen = nil, nil end
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end

local function guarded(name, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and M.lastError ~= name then M.lastError, M.lastDetail = name, tostring(err); Log.err(name .. ": " .. tostring(err)) end
    return ok
end

local function onMessage(kind, value)
    if kind == "spawned" then M.lives += 1; table.clear(tracks); lastT = 0
    elseif kind == "kill" then M.kills += 1
    elseif kind == "died" then
        M.deaths += 1
        local p = plan
        Log.info(string.format("died mass=%.0f best=%.0f splits=%d kills=%d autoplay=%s loss=%.2f by=%s", M.mass, M.best, M.splits, M.kills,
            tostring(CFG.Autoplay), p and p.loss or -1, p and p.cause and string.format("%.0f", p.cause.m) or "?"))
    end
end

local function connectGame()
    if net or os.clock() < nextBind then return net ~= nil end
    nextBind = os.clock() + 2
    local ok, waiting = pcall(bind)
    if ok and not waiting then ok, waiting = pcall(attach) end
    if not ok then net = nil end
    if not ok or waiting then
        M.state = "Waiting for " .. (ok and waiting or "the game")
        if not ok and M.bindError ~= waiting then M.bindError = waiting; Log.err("bind: " .. tostring(waiting)) end
        return false
    end
    connect(net.remotes.Msg.OnClientEvent, onMessage)
    Log.info("connected to the game")
    return true
end

local function boot()
    layer = Instance.new("Folder"); layer.Name = "EB_Layer"; layer.Parent = game:GetService("CoreGui")
    screen = Instance.new("ScreenGui"); screen.Name = "EB_Marks"; screen.IgnoreGuiInset = true
    screen.ResetOnSpawn = false; screen.Parent = layer

    Shell = Kit.moduleShell({id = "eat-blobs", title = "Eat Blobs", version = BUILD_VERSION,
        subtitle = "Autoplay, splits and warnings", gameId = GAME_ID, placeId = PLACE_ID,
        tabs = {"Autoplay", "Assist", "View", "Settings"}, cfg = CFG, save = saveConfig, live = live, conns = conns,
        onUnload = M.destroy, keep = {layer}, onSettings = function() Shell.show("Settings") end})
    local W = Shell.W
    local function toggle(page, label, key, desc)
        W.toggle(page, {label = label, key = key, desc = desc, set = function(value) CFG[key] = value end})
    end
    local function slider(page, label, key)
        local lim = LIMITS[key]
        W.slider(page, {label = label, key = key, min = lim[1], max = lim[2], step = lim[3],
            get = function() return CFG[key] end, set = function(value) CFG[key] = value end})
    end

    local auto = Shell.page("Autoplay")
    W.section(auto, "Autoplay")
    toggle(auto, "Autoplay", "Autoplay", "Plays for you: eats, hunts, runs and avoids viruses. Your mouse does nothing while it is on.")
    toggle(auto, "Split to eat", "Attack", "Splits onto smaller blobs when every piece stays safe.")
    toggle(auto, "Start again after dying", "Respawn", "Presses Play for you, also from the main menu.")
    toggle(auto, "Stay online", "StayOnline", "Stops Roblox from kicking you for being idle.")
    slider(auto, "Caution (%)", "Caution")
    W.note(auto, "Higher keeps more distance from big blobs. It can still be eaten.")
    W.section(auto, "Now")
    W.statusRow(auto, function() return M.state end)
    W.statusRow(auto, function() return string.format("Mass: %s | best: %s", short(M.mass), short(M.best)) end)
    W.statusRow(auto, function() return string.format("Blobs eaten: %d | splits: %d | deaths: %d", M.kills, M.splits, M.deaths) end)

    local assist = Shell.page("Assist")
    W.section(assist, "While you steer")
    toggle(assist, "Auto split", "AutoSplit", "Splits onto a smaller blob the moment it is in range and safe.")
    toggle(assist, "Auto dodge", "Dodge", "Turns you away when a bigger blob can reach you.")
    toggle(assist, "Virus guard", "Guard", "Steers around viruses that would pop you.")

    local view = Shell.page("View")
    W.section(view, "Blobs")
    toggle(view, "Size colors", "Colors", "Red eats you, orange eats your small pieces, green you can eat. Thick green: also after a split.")
    toggle(view, "Mass of everyone", "Masses", "The exact mass on every blob.")
    toggle(view, "Their split range", "Reach", "Red circle: inside it they can split onto you.")
    toggle(view, "My split range", "MyReach", "Blue circle around you.")
    toggle(view, "Merge timers", "Merge", "Seconds until your pieces can merge. Estimated.")
    toggle(view, "Warnings at the edge", "Arrows", "Shows where a dangerous blob is when it is off screen.")
    W.section(view, "Camera")
    toggle(view, "Wide sight", "Wide", "Always asks for the blobs you would see at full zoom out.")
    slider(view, "Zoom out limit (%)", "Zoom")
    W.note(view, "Scroll to zoom. 200% is the game's own limit. Far blobs may not show above that.")

    local settings = Shell.page("Settings")
    W.section(settings, "Session")
    W.note(settings, "F8 turns everything off. End unloads.")
    W.button(settings, "Panic OFF", "Turn everything off.", panic)

    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then panic() elseif input.KeyCode == Enum.KeyCode.End then M.destroy() end
    end)
    connect(LP.Idled, function()
        if not (CFG.Autoplay and CFG.StayOnline) then return end
        pcall(function()
            local user = game:GetService("VirtualUser")
            user:CaptureController(); user:ClickButton2(Vector2.new())
        end)
    end)
    connect(RunService.Heartbeat, function()
        if M.closed or not connectGame() then return end
        guarded("think", think)
        guarded("respawn", respawn); guarded("zoom", zoomStep)
    end)
    connect(RunService.RenderStepped, function() if not M.closed then guarded("draw", draw) end end)
    G[GKEY] = M; M.ready = true
    Shell.ready()
    local on = {}
    for key, value in pairs(CFG) do if value == true then table.insert(on, key) end end
    table.sort(on)
    Log.info("boot " .. BUILD_VERSION .. " on=" .. table.concat(on, ",") .. " caution=" .. CFG.Caution)
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed: " .. tostring(err)); M.destroy(); return end
return M
