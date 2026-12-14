-- STAND OUT Hub v2026-11-30.1 (2026-11-30)
-- Changelog: Six Pistols auto aim (UPD 1.5): every cursor move via the shared Utility aim lease;
-- head-first (x1.5), linear 0.48s+0.075s lead, 150st (0402.lua:182-217, 0370.lua:45-184,9295).
-- 2026-11-29.8 Full speed during moves and hits: Stepped WalkSpeed floor at your pre-slow speed
-- (72 native WalkSpeed writes in PlayerController 0949.lua; ragdoll/seat/anchor stay native).
-- 2026-11-29.7 Face target on M1/M2: rotate own HRP toward nearest enemy within 12st for 0.4s,
-- ping-led, so the server front hitbox (0949.lua:5541-5598) covers strafing targets.
-- 2026-11-29.6 Auto block coverage: enemy/stand Action animation threats, optional close-range Guard,
-- unblocked-damage log. Logs: 14 presses in ~8 min; ~220ms ping made reactive M1 blocks late.
-- 2026-11-29.5 Ol' Reliable outcome-tuned lead: per-shot target health probe, moving-target hit rate
-- hill-climbs the latency scale (0.4..2); latency cap 0.22 -> 0.30 base for ~220ms ping.
-- 2026-11-29.4 Auto Block / Perfect Block resume their saved state on inject (user request).
-- 2026-11-29.3 Move in time stop (local PlayerController freeze, 0949.lua:18374-18468); auto block
-- outcome/refusal telemetry; Ol' Reliable calibration limited to own muzzle and bounded to ping model.
-- 2026-11-29.2 Ol' Reliable hit rate: aim stays engaged 0.6s after each shot for server ProjectileAim/
-- CombatReturn pulls (0949.lua:1872-1873,37600-37625); strafe-aware lead from 0.3s net window motion.
-- 2026-11-29.1 Auto Block + Perfect Block timed from the server ServerMeleeAnimSync "Start" broadcast
-- (Contact/Elapsed seconds, 0352.lua:160-233,448-512) through native PlayerController blockPress/
-- blockStop (0949.lua:4011-4036,9913-10110). Ol' Reliable consistency: sticky target across shots,
-- per-frame shared aim solution, per-frame velocity sampling, bounded per-shot log lines.
-- (2026-11-26.4 changelog claimed an unimplemented SilentAimAllM1 mode; never shipped, removed.)
-- 2026-11-26.3 Upgrade Mandom "Ol' Reliable" silent aim: ping/windup latency lead with airborne
-- gravity arc, passive Game.Effects Projectile_* spawn-offset/delay self-calibration, blended EMA
-- velocity tracking (players + Game.NPCs), muzzle-origin multi-part LOS, full server
-- castStreamingAimRay parallax optimization, 360° closest fallback, FOV up to 1200, per-shot aim
-- consistency cache, and live lock-dot HUD indicator.
-- 2026-11-26.2 Add Stand Out-compatible local walkspeed slider (owned LocalPlayer.Data.DefaultSpeed
-- lease) and Mandom "Ol' Reliable" silent aim (owned Utility.getAimRay/getFilteredMouseHit/
-- getClosestMouse wrapper with RevolverRound Sine-In lead, FOV/LOS, and optional FOV ring).
-- Clean up idle Rohan trace log noise on focus loss / character removal when AutoTrace is OFF.
-- 2026-11-26.1 Add Wild Turkey ESP (Game.Players wild turkeys with variant/size/health,
-- Lucky gold highlight, tamed-mount/dead filters, and receive-only WorldEvents TurkeySpawn pings).
-- 2026-11-16.3 Bypass global/normal/flashstep client dash intervals on native input;
-- retire prior dash motion through native cleanup. Add owned heavy-attack no-slow.
-- 2026-11-16.1 Keep Escape/Trace armed while idle/paused; retire interrupted ink.
-- .6 Trace Rohan's visible reference with owned native mouse inputs,
-- acknowledged strokes and native Submit. No forged score/session data.
-- .5 Play native NPC Go Fish turns, including mid-match attachment, using
-- visible own cards + public memory. No hidden hand, wagers, PvP or guaranteed wins.
-- .4 Play native dirt/seed/cover stages, fix replant input, add QTE keyboard
-- fallback and phase/availability logs; move painting out of restricted signal callbacks.
-- .3 Add owned native light-attack no-slow; leave teleport and broader locks unchanged.
-- .2 Compact Hub pages; focus/visible-session input gates, card-close reset,
-- read-only-table-safe teardown. .1 Awareness/objective locator, local dash/backward sprint, public card advice,
-- native grab prompts, nearby meteor pickup and active-pot Auto Garden.
-- Rungs 1/2: reads + owned adornments. Local limiters (4/5): shared Weapons.DashCooldown,
-- profile DashCD, eligible LightWalkFraction/HeavyWalkSpeed/HeavyRecoveryWalkFraction,
-- LocalPlayer.Data.DefaultSpeed, and Utility aim wrapper for Mandom "Ol' Reliable" / aimed M1s.
-- Silent aim proof (2026-11-26T23-14-49Z): 0389.lua:3840-3842,4629-4632,7107-7117,12150-12172,
-- 12312,12410-12420,14334-14465 (Mandom, Emperor, Glory Days/Lyin' Eyes, Aerosmith, Beach Boy, BIG);
-- 0357.lua:7157-7175 (Ol' Reliable 6-8 shots, [BASIC ATTACK]); 0339.lua:851-910,8522-8523
-- (RevolverRound Range=125, Duration=0.4, Sine/In, Game.Effects.Projectile_*);
-- 0399.lua:2760-2802,3627-3960,4137-4267,9821-9826 (Utility.canTrackTarget/getAimRay/
-- castStreamingAimRay/getFilteredMouseHit/getStreamingAimPacket/resolveStreamingAim/getClosestMouse);
-- 0949.lua:1636-1755,6943-6982,7205,7371-7466,7565,7721,32175-32213,35988-35998,37607,37621-37623
-- (lightAim, LightAttack & Aim paths); attributes.jsonl ServerMelee=true (melee M1s server-authoritative).
-- WalkSpeed proof (2026-11-26T23-14-49Z): 0949.lua:6186-6195,11318,11455,26506,35663-35675,35774-35795
-- (PlayerController listens to LocalPlayer.Data.DefaultSpeed.Changed); 0945.lua:440; 0343.lua:1762.
-- Turkey proof (2026-11-26T23-14-49Z): Game.Players Turkey_* models (TurkeyVariant, TurkeySize,
-- Config/Group/AnimationProfile=Turkey, CombatLifeEnded/_NPCDeathFinalized); 0014.lua:650-652;
-- 0135.lua:139,831 (TurkeyMount); 0168.lua:356-385 & 0099.lua:1076-1125 (WorldEvents TurkeySpawn).
-- Fresh 2026-11-16 proof: 0390:1570,1857-1864; 0860:5784-5793,8070,8385-8394,11109.
-- Light proof (original capture): 0387:1697-1698; 0845:5735-5744,6293-6310,7150-7159.
-- Dash adapter proof: 0860:5593-5596,10150-10224,10845-11179,22825-22831,29793.
-- Owned startDash wrapper clears only the three cooldown flags; native cancellation
-- replaces an active dash. Owned Utility aim wrapper redirects aimed attack direction only;
-- camera origin and normal remote paths stay intact. Server acceptance is unverified.
-- AutoEscape/MeteorPickup/AutoGarden/AutoFish: rung 6 via native UI/prompt handlers; server sees their
-- ordinary inputs. Auto Garden dirt/seed/cover/replant use native Space (0112:3281-3413).
-- QTE keyboard fallback uses native TokenInfo/defaults (0132:17-96,1110-1155).
-- Automation boots OFF each injection. No invented session/progress/reward/remote payloads.
-- File logging only; no direct remote calls or executor hooks. Client-only choices resume visibly;
-- automation never restores ON. Re-inject safe: self-teardown on load; F8 = panic OFF; End = unload.
local BUILD_VERSION = "2026-11-30.1"

-- CORE BEGIN
local Core = {}
Core.symbols = {"Jelly", "Fish", "Beyond", "Humu", "Shark", "Frog", "Seal", "Bass"}
local SYMBOLS = {}
for _, symbol in ipairs(Core.symbols) do SYMBOLS[symbol] = true end
function Core.number(value, low, high)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
        and value >= low and value <= high
end
function Core.restore(owned, field)
    field = field or "DashCD"
    local blocked = 0
    for object, row in pairs(owned) do
        if rawget(object, field) == row.applied then
            if table.isfrozen(object) then blocked += 1 else rawset(object, field, row.original) end
        end
        owned[object] = nil
    end
    return blocked
end
function Core.patch(profiles, owned)
    if type(profiles) ~= "table" or getmetatable(profiles) ~= nil then return 0 end
    local count = 0
    for _, profile in next, profiles do
        if type(profile) == "table" and getmetatable(profile) == nil and not table.isfrozen(profile)
            and Core.number(rawget(profile, "DashCD"), 0, 30) then
            local old = owned[profile]
            if not old then
                owned[profile] = {original = profile.DashCD, applied = 0}
                profile.DashCD = 0
            end
            if profile.DashCD == 0 then count += 1 end
        end
    end
    return count
end
function Core.patchField(object, field, value, owned)
    if type(object) ~= "table" or getmetatable(object) ~= nil or table.isfrozen(object) then return false end
    local lease = owned[object]
    if lease and rawget(object, field) ~= lease.applied then return false end
    if not lease then
        lease = {original = rawget(object, field)}
        owned[object] = lease
    end
    lease.applied = value
    rawset(object, field, value)
    return true
end
function Core.patchDashCooldown(weapons, owned)
    if type(weapons) ~= "table" or getmetatable(weapons) ~= nil
        or not Core.number(rawget(weapons, "DashCooldown"), 0, 30) then return 0 end
    return Core.patchField(weapons, "DashCooldown", 0, owned) and 1 or 0
end
function Core.releaseDash(lease)
    local controller, restored = lease.controller, true
    if controller and rawget(controller, "startDash") == lease.wrapper then
        if table.isfrozen(controller) then restored = false else rawset(controller, "startDash", lease.original) end
    end
    lease.controller, lease.original, lease.wrapper = nil, nil, nil
    return restored
end
function Core.bindDash(controller, lease, allowed, onFailure)
    if lease.controller then
        if lease.controller == controller then return rawget(controller, "startDash") == lease.wrapper end
        if not Core.releaseDash(lease) then return false end
    end
    if type(controller) ~= "table" or getmetatable(controller) ~= nil or table.isfrozen(controller) then return false end
    local original, getStates, cancel = rawget(controller, "startDash"), rawget(controller, "getStates"), rawget(controller, "cancelDashForHit")
    if type(original) ~= "function" or type(getStates) ~= "function" or type(cancel) ~= "function" then return false end
    local reported = false
    local function wrapper(self, ...)
        -- No timer, frame loop, injected input or new combat call. Only native
        -- dash invocations re-enter; preserve their arguments and all return values.
        local ok = pcall(function()
            if self ~= controller or not allowed() then return end
            local state = getStates(self)
            if type(state) ~= "table" or getmetatable(state) ~= nil or table.isfrozen(state) then return end
            for _, key in ipairs({"GlobalDashCD", "DashCooldown", "FlashstepCD", "Dashing", "Flashstepping"}) do
                local value = rawget(state, key)
                if value ~= nil and type(value) ~= "boolean" then return end
            end
            if state.Stunned or state.Blocking or state.BlockCooldown or state.CombatDisabled or state.Piloting then return end
            if state.Dashing or state.Flashstepping then
                -- Native cleanup retires previous normal/flash tokens and movers.
                -- It may refuse during time-stop: never layer a new dash over it.
                cancel(self)
                if state.Dashing or state.Flashstepping then return end
            end
            if not allowed() then return end
            rawset(state, "GlobalDashCD", false)
            rawset(state, "DashCooldown", false)
            rawset(state, "FlashstepCD", false)
        end)
        if not ok and not reported then
            reported = true
            if onFailure then onFailure() end
        end
        return original(self, ...)
    end
    lease.controller, lease.original, lease.wrapper = controller, original, wrapper
    rawset(controller, "startDash", wrapper)
    return true
end
function Core.patchHeavy(profiles, speed, owned)
    if type(profiles) ~= "table" or getmetatable(profiles) ~= nil or not Core.number(speed, 0.000001, 1000000) then return 0 end
    local count, seen = 0, {}
    for _, profile in next, profiles do
        if type(profile) ~= "table" or getmetatable(profile) ~= nil or table.isfrozen(profile) or seen[profile] then continue end
        seen[profile] = true
        local speedLease, fractionLease = owned.speeds[profile], owned.fraction[profile]
        if speedLease and rawget(profile, "HeavyWalkSpeed") ~= speedLease.applied then continue end
        if fractionLease and rawget(profile, "HeavyRecoveryWalkFraction") ~= fractionLease.applied then continue end
        local source = speedLease and speedLease.original or rawget(profile, "HeavyWalkSpeed")
        local fraction = rawget(profile, "HeavyRecoveryWalkFraction")
        if fractionLease then fraction = fractionLease.original end
        local recovery = rawget(profile, "HeavyRecoveryWalkSpeed")
        if type(source) ~= "table" or getmetatable(source) ~= nil or #source < 1 or #source > 32
            or (fraction ~= nil and not Core.number(fraction, 0.000001, 1000000))
            or (fraction == nil and not Core.number(recovery, 0.000001, 1000000)) then continue end
        local supported, speeds = true, {}
        for index, value in next, source do
            if not Core.number(index, 1, #source) or index % 1 ~= 0 or not Core.number(value, 0.000001, 1000000) then
                supported = false; break
            end
            speeds[index] = math.max(value, speed)
        end
        for index = 1, #source do if rawget(source, index) == nil then supported = false; break end end
        if not supported then continue end
        -- Native consumers read the array for windup and the fraction for recovery.
        -- Use the native ground-speed getter, not a Humanoid write or an invented cap.
        local wantedFraction = math.max(1, fraction or recovery / speed)
        if Core.patchField(profile, "HeavyWalkSpeed", speeds, owned.speeds)
            and Core.patchField(profile, "HeavyRecoveryWalkFraction", wantedFraction, owned.fraction) then count += 1 end
    end
    return count
end
function Core.patchLight(profiles, owned)
    if type(profiles) ~= "table" or getmetatable(profiles) ~= nil then return 0 end
    local count, seen = 0, {}
    for _, profile in next, profiles do
        if type(profile) == "table" and getmetatable(profile) == nil and not table.isfrozen(profile) and not seen[profile] then
            seen[profile] = true
            local speeds, fraction = rawget(profile, "LightWalkSpeed"), rawget(profile, "LightWalkFraction")
            local supported = type(speeds) == "table" and getmetatable(speeds) == nil and #speeds > 0
                and (fraction == nil or Core.number(fraction, 0.000001, 1))
            if supported then
                -- 16 is the native normalization denominator (0845:7155), not a guessed
                -- server tolerance. Skip faster/special/zero-lock profiles, never lower them.
                for index, speed in next, speeds do
                    if not Core.number(index, 1, #speeds) or index % 1 ~= 0 or not Core.number(speed, 0.000001, 16) then
                        supported = false; break
                    end
                end
                for index = 1, #speeds do if rawget(speeds, index) == nil then supported = false; break end end
            end
            if supported then
                if not owned[profile] and fraction ~= 1 then
                    owned[profile] = {original = fraction, applied = 1}
                    rawset(profile, "LightWalkFraction", 1)
                end
                if owned[profile] and rawget(profile, "LightWalkFraction") == 1 then count += 1 end
            end
        end
    end
    return count
end
function Core.releaseRun(lease)
    local restored = true
    if lease.state and rawget(lease.state, "HoldingRun") == true then
        if table.isfrozen(lease.state) then restored = false else rawset(lease.state, "HoldingRun", lease.original) end
    end
    lease.state = nil; lease.original = nil
    return restored
end
function Core.holdRun(state, wanted, lease)
    if lease.state and (lease.state ~= state or not wanted) then Core.releaseRun(lease) end
    if not wanted or type(state) ~= "table" or getmetatable(state) ~= nil or table.isfrozen(state) then return end
    local current = rawget(state, "HoldingRun")
    if not lease.state and (current == nil or current == false) then
        lease.state = state; lease.original = current; state.HoldingRun = true
    end
    -- Native false means a gameplay gate won. Never continuously rewrite that decision.
end
function Core.escapeIndex(session)
    if type(session) ~= "table" or type(session.Config) ~= "table"
        or type(session.Sequence) ~= "table" or session.InputPending then return nil end
    local cfg = session.Config
    -- Other QTE subgames have different input protocols; never treat them as grab sequences.
    if cfg.Mode ~= nil or cfg.Theme == "RippleBreath" or cfg.Theme == "CaesarLastHamon" then return nil end
    local length, progress = #session.Sequence, session.Progress
    if length < 1 or length > 128 or not Core.number(progress, 0, length - 1) or progress % 1 ~= 0 then return nil end
    return progress + 1
end
function Core.fishEvent(known, event)
    if type(event) ~= "table" then return end
    local symbol = event.Symbol
    if not SYMBOLS[symbol] then return end
    if event.Kind == "Ask" and event.By == "Darby" then
        known[symbol] = math.max(known[symbol] or 0, 1)
    elseif event.Kind == "Give" then
        if event.From == "Darby" then known[symbol] = 0
        elseif event.From == "You" and Core.number(event.Count, 1, 4) then
            known[symbol] = math.min(4, (known[symbol] or 0) + event.Count)
        end
    elseif event.Kind == "Book" and event.By == "Darby" then known[symbol] = 0
    elseif event.Kind == "GoFish" and event.By == "You" then known[symbol] = 0 end
end
function Core.chooseFish(hand, known)
    local best, score, confirmed
    for _, symbol in ipairs(Core.symbols) do
        local held = hand[symbol]
        if Core.number(held, 1, 4) then
            local seen = (known[symbol] or 0) > 0
            local value = held + (seen and 10 or 0)
            if score == nil or value > score then best, score, confirmed = symbol, value, seen end
        end
    end
    return best, confirmed
end
-- Mid-match bootstrap from the five native LAST PLAYS lines (0137:588-600,970-993).
-- Parse only canonical NPC messages and eight symbols; never retain raw text/IDs.
function Core.seedFish(known, lines)
    local requested
    for _, text in ipairs(lines) do
        if type(text) == "string" and #text <= 160 then
            if text == "Go fish." and requested then known[requested] = 0; requested = nil end
            for _, symbol in ipairs(Core.symbols) do
                if text == "D'Arby: any " .. symbol .. "?" then known[symbol] = math.max(known[symbol] or 0, 1)
                elseif text == "You: any " .. symbol .. "?" then requested = symbol
                elseif text == "D'Arby makes a book of " .. symbol .. "." or text == "You make a book of " .. symbol .. "!" then known[symbol] = 0
                elseif text == "D'Arby drew the " .. symbol .. " he asked for." then known[symbol] = math.min(4, (known[symbol] or 0) + 1)
                else
                    local given = tonumber(text:match("^You hand over (%d+) " .. symbol .. "%.$"))
                    local taken = tonumber(text:match("^D'Arby hands you (%d+) " .. symbol .. "%.$"))
                    if Core.number(given, 1, 4) then known[symbol] = math.min(4, (known[symbol] or 0) + given)
                    elseif Core.number(taken, 1, 4) then known[symbol] = 0 end
                end
            end
        end
    end
end
-- Own read budget 512 segments; native accuracy bounds 64 strokes/128 points/24
-- length (fresh 0240:231-264). No fixed picture, hidden upvalues or invented ink.
function Core.tracePlan(segments)
    if type(segments) ~= "table" or #segments < 1 or #segments > 512 then return nil end
    local strokes, length = {}, 0
    for _, segment in ipairs(segments) do
        if type(segment) ~= "table" then return nil end
        for i = 1, 4 do if not Core.number(segment[i], 0, 1) then return nil end end
        local a, b = {segment[1], segment[2]}, {segment[3], segment[4]}
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local distance = math.sqrt(dx * dx + dy * dy)
        if distance <= 0 then return nil end
        length = length + distance
        if length > 24 then return nil end
        local stroke = strokes[#strokes]
        local last = stroke and stroke[#stroke]
        if last and #stroke < 128 and math.abs(last[1] - a[1]) <= 0.000001 and math.abs(last[2] - a[2]) <= 0.000001 then
            stroke[#stroke + 1] = b
        else
            strokes[#strokes + 1] = {a, b}
            if #strokes > 64 then return nil end
        end
    end
    return strokes
end
function Core.advice(view, known)
    if type(view) ~= "table" or type(view.Hand) ~= "table" then return "Waiting for native Go Fish events" end
    local action = view.Action
    if type(action) == "table" then
        if action.Kind == "Draw" then return "Draw from the deck after native animations finish" end
        if action.Kind == "Give" and SYMBOLS[action.Symbol] then return "Give your " .. action.Symbol .. " cards" end
        return "Wait for the native turn / animation"
    end
    if view.Turn ~= "You" then return "D'Arby's turn" end
    local best, confirmed = Core.chooseFish(view.Hand, known)
    if not best then return "No known playable card; wait for native refill" end
    return "Ask " .. best .. (confirmed and " [publicly known holding]" or " [largest own set; uncertain]")
end
-- Native default token keys: 0132:17-58. Overrides follow 0132:75-96.
function Core.escapeKey(session, index)
    local token = session.Sequence[index]
    local overrides = type(session.Config) == "table" and session.Config.TokenInfo
    local info = type(overrides) == "table" and overrides[token]
    if info then
        if type(info) ~= "table" then return nil end
        local key = info.KeyCode
        return typeof(key) == "EnumItem" and key.Name or (type(key) == "string" and key or nil)
    end
    return ({E = "E", Q = "Q", R = "R", F = "F", W = "W", A = "A", S = "S", D = "D", Space = "Space"})[token]
end
function Core.virtualKey(name)
    if type(name) ~= "string" then return nil end
    if name:match("^[A-Z]$") then return string.byte(name) end
    return ({Space = 32, Up = 38, Down = 40, Left = 37, Right = 39,
        Zero = 48, One = 49, Two = 50, Three = 51, Four = 52,
        Five = 53, Six = 54, Seven = 55, Eight = 56, Nine = 57})[name]
end
function Core.turkeyLabel(name, displayName, variant, size)
    local base
    if type(displayName) == "string" and displayName ~= "" and displayName ~= name then
        base = displayName:sub(1, 60)
    elseif type(variant) == "string" and variant ~= "" and variant ~= "Normal" then
        base = variant:sub(1, 32) .. " Turkey"
    else
        base = "Turkey"
    end
    local special = (type(variant) == "string" and variant ~= "" and variant ~= "Normal")
        or base:lower():find("lucky", 1, true) ~= nil
    if Core.number(size, 0.01, 100) then
        base = base .. string.format(" (%.2fx)", size)
    end
    return base, special
end
function Core.restoreWalkSpeed(lease)
    local obj, restored = lease.obj, true
    if obj and lease.applied ~= nil then
        local okRead, cur = pcall(function() return obj.Value end)
        if okRead and cur == lease.applied then
            restored = pcall(function() obj.Value = lease.original end)
        end
    end
    lease.obj, lease.original, lease.applied = nil, nil, nil
    return restored
end
function Core.applyWalkSpeed(speedObj, enabled, targetSpeed, lease)
    if not enabled then
        Core.restoreWalkSpeed(lease)
        return false, "Custom walkspeed OFF"
    end
    if speedObj == nil or not Core.number(targetSpeed, 10, 80) then
        Core.restoreWalkSpeed(lease)
        return false, "Native Data.DefaultSpeed unavailable"
    end
    if lease.obj and lease.obj ~= speedObj then Core.restoreWalkSpeed(lease) end
    local okRead, cur = pcall(function() return speedObj.Value end)
    if not okRead or not Core.number(cur, 0, 500) then
        return false, "Native Data.DefaultSpeed unreadable"
    end
    if lease.obj ~= speedObj then
        lease.obj = speedObj; lease.original = cur
    elseif cur ~= lease.applied then
        lease.original = cur
    end
    local okWrite = pcall(function() speedObj.Value = targetSpeed end)
    if not okWrite then return false, "DefaultSpeed write failed" end
    lease.applied = targetSpeed
    return true, string.format("DefaultSpeed %.0f (native %.0f) | live unverified", targetSpeed, lease.original)
end
-- Exact RevolverRound flight profile (0339.lua:851-870, 8522-8523):
-- Range = 125 studs, Duration = 0.4s, EasingStyle.Sine / EasingDirection.In:
-- d(t) = 125 * (1 - cos((t / 0.4) * pi / 2))  =>  t(d) = 0.4 * (2 / pi) * acos(1 - d / 125).
Core.REVOLVER_RANGE = 125
Core.REVOLVER_DURATION = 0.4
function Core.revolverTravelTime(distance)
    if not Core.number(distance, 0, Core.REVOLVER_RANGE) then return nil end
    local frac = math.clamp(distance / Core.REVOLVER_RANGE, 0, 1)
    return Core.REVOLVER_DURATION * (2 / math.pi) * math.acos(1 - frac)
end
function Core.predictRevolverAim(origin, targetPos, targetVel, leadEnabled, extraLatency, airborne, gravity)
    local delta = targetPos - origin
    local dist = delta.Magnitude
    local t = Core.revolverTravelTime(dist) or 0
    if not leadEnabled or not targetVel then return targetPos, t end
    local latency = Core.number(extraLatency, 0, 0.35) and extraLatency or 0
    local g = Core.number(gravity, 0, 500) and gravity or 196.2
    local vx, vy, vz = targetVel.X, targetVel.Y, targetVel.Z
    if not (Core.number(vx, -200, 200) and Core.number(vy, -200, 200) and Core.number(vz, -200, 200)) then
        return targetPos, t
    end
    local horizMag = Vector3.new(vx, 0, vz).Magnitude
    if horizMag < 0.35 and (not airborne or math.abs(vy) < 1) then
        return targetPos, t
    end
    local aim, totalT = targetPos, t + latency
    for _ = 1, 3 do
        local d = (aim - origin).Magnitude
        local clampedD = d <= Core.REVOLVER_RANGE and d or (dist <= Core.REVOLVER_RANGE and Core.REVOLVER_RANGE or nil)
        local stepT = clampedD and Core.revolverTravelTime(clampedD) or nil
        if not stepT then return targetPos, t end
        t = stepT
        totalT = t + latency
        local dy
        if airborne then
            dy = math.clamp(vy * totalT - 0.5 * g * totalT * totalT, -12, 10)
        else
            dy = math.clamp(vy, -15, 15) * totalT * 0.25
        end
        local offset = Vector3.new(vx * totalT, dy, vz * totalT)
        if offset.Magnitude > 28 then offset = offset.Unit * 28 end
        aim = targetPos + offset
    end
    return aim, totalT
end
-- Six Pistols (Nov 30 capture 0402.lua:182-217 GunConfig; 0370.lua:9295-9311 Revolver Shot):
-- linear ShotEasing, ProjectileDuration 0.48s over ProjectileRange 45, FireDelay 0.075s,
-- headshots x1.5. Bullet Control kicks reach TargetRange 105; Bullet Ride ShotRange 150.
Core.SIX_RANGE = 150
Core.SIX_SHOT_RANGE = 45
Core.SIX_DURATION = 0.48
Core.SIX_FIRE_DELAY = 0.075
function Core.predictLinearAim(origin, targetPos, targetVel, leadEnabled, extraLatency, airborne, gravity)
    local function travel(d) return Core.SIX_DURATION * math.clamp(d / Core.SIX_SHOT_RANGE, 0, 1) + Core.SIX_FIRE_DELAY end
    local t = travel((targetPos - origin).Magnitude)
    if not leadEnabled or typeof(targetVel) ~= "Vector3" then return targetPos, t end
    local vx, vy, vz = targetVel.X, targetVel.Y, targetVel.Z
    if not (Core.number(vx, -200, 200) and Core.number(vy, -200, 200) and Core.number(vz, -200, 200)) then return targetPos, t end
    local latency = Core.number(extraLatency, 0, 0.35) and extraLatency or 0
    local g = Core.number(gravity, 0, 500) and gravity or 196.2
    local aim, totalT = targetPos, t + latency
    for _ = 1, 3 do
        totalT = travel((aim - origin).Magnitude) + latency
        local dy = airborne and math.clamp(vy * totalT - 0.5 * g * totalT * totalT, -12, 10) or math.clamp(vy, -15, 15) * totalT * 0.25
        local offset = Vector3.new(vx * totalT, dy, vz * totalT)
        if offset.Magnitude > 28 then offset = offset.Unit * 28 end
        aim = targetPos + offset
    end
    return aim, totalT
end
function Core.blendVelocity(instVel, prevPos, curPos, dt, prevSmooth)
    local validInst = typeof(instVel) == "Vector3"
        and Core.number(instVel.X, -160, 160) and Core.number(instVel.Y, -160, 160) and Core.number(instVel.Z, -160, 160)
        and instVel.Magnitude <= 160
    local dispVel = nil
    if typeof(prevPos) == "Vector3" and typeof(curPos) == "Vector3" and Core.number(dt, 0.01, 0.4) then
        local candidate = (curPos - prevPos) / dt
        if candidate.Magnitude <= 160 then dispVel = candidate end
    end
    local raw
    if validInst and dispVel then
        raw = instVel.Magnitude < 0.25 and dispVel or (instVel * 0.65 + dispVel * 0.35)
    elseif validInst then
        raw = instVel
    elseif dispVel then
        raw = dispVel
    else
        raw = Vector3.zero
    end
    if typeof(prevSmooth) == "Vector3" and prevSmooth.Magnitude <= 160 then
        if (raw - prevSmooth).Magnitude > 65 then return raw end
        return raw * 0.65 + prevSmooth * 0.35
    end
    return raw
end
-- Net velocity over the recent window (~0.3s) of {pos, at} samples.
function Core.windowVelocity(hist, now)
    if type(hist) ~= "table" or #hist < 2 then return nil end
    local newest = hist[#hist]
    local oldest
    for _, sample in ipairs(hist) do
        if now - sample.at <= 0.35 then oldest = sample; break end
    end
    if not oldest or oldest == newest then return nil end
    local dt = newest.at - oldest.at
    if dt < 0.08 then return nil end
    local v = (newest.pos - oldest.pos) / dt
    if v.Magnitude > 160 then return nil end
    return v
end
-- Strafe-aware lead: a target reversing direction (A/D spam) is led by its net window
-- motion, not its instantaneous velocity, so jitter does not throw shots past it.
function Core.leadVelocity(smooth, windowVel)
    if typeof(smooth) ~= "Vector3" then return windowVel or Vector3.zero end
    if typeof(windowVel) ~= "Vector3" then return smooth end
    local sh = Vector3.new(smooth.X, 0, smooth.Z)
    local wh = Vector3.new(windowVel.X, 0, windowVel.Z)
    if sh.Magnitude < 0.5 then return smooth end
    if sh:Dot(wh) <= 0 then return Vector3.new(wh.X, smooth.Y, wh.Z) end
    local agree = sh.Unit:Dot(wh.Magnitude > 0.01 and wh.Unit or sh.Unit)
    local w = math.clamp(agree, 0, 1)
    local h = sh * w + wh * (1 - w)
    return Vector3.new(h.X, smooth.Y, h.Z)
end
-- Hill-climb the latency scale from observed moving-target hit rates (one step per window).
-- Returns newScale, newDirection. Keeps direction while the rate improves; reverses otherwise.
function Core.leadScaleStep(scale, direction, rate, prevRate)
    local s = Core.number(scale, 0.4, 2) and scale or 1
    local d = (direction == -1) and -1 or 1
    if type(rate) ~= "number" then return s, d end
    if rate >= 0.85 then return s, d end
    if type(prevRate) == "number" and rate < prevRate then d = -d end
    return math.clamp(s + d * 0.15, 0.4, 2), d
end
function Core.faceYaw(fromPos, targetPos, targetVel, horizon)
    local aim = targetPos
    if typeof(targetVel) == "Vector3" and Core.number(horizon, 0, 0.6) then
        local flat = Vector3.new(targetVel.X, 0, targetVel.Z)
        if flat.Magnitude <= 80 then aim = targetPos + flat * horizon end
    end
    local d = Vector3.new(aim.X - fromPos.X, 0, aim.Z - fromPos.Z)
    if d.Magnitude < 0.5 then return nil end
    return d.Unit
end
function Core.speedFloor(base, freeSpeed, freeAge)
    local b = Core.number(base, 1, 200) and base or 16
    if Core.number(freeSpeed, 1, 200) and Core.number(freeAge, 0, 3) then return math.max(b, freeSpeed) end
    return b
end
function Core.rayMissDistance(origin, endpoint, point)
    local seg = endpoint - origin
    local len = seg.Magnitude
    if len <= 0.001 then return (point - origin).Magnitude end
    local dir = seg / len
    local proj = math.max(0, (point - origin):Dot(dir))
    return (point - (origin + dir * proj)).Magnitude
end
-- ServerMeleeAnimSync Start (0352.lua:160-233): Contact = seconds from swing start to hit
-- contact (clamped 0..3), Elapsed = seconds already played when the server relayed it.
function Core.meleeRemaining(contact, elapsed)
    local c = Core.number(contact, 0, 3) and contact or 0
    local e = Core.number(elapsed, 0, 3) and elapsed or 0
    return math.max(c - e, 0)
end
-- Seconds from receipt until block input should leave this client. Perfect block aims to
-- reach the server `lead` seconds before contact: one leg already spent receiving, one to send.
function Core.blockPressDelay(remaining, ping, leadSeconds, perfect)
    if not perfect then return 0 end
    local p = Core.number(ping, 0, 0.5) and ping or 0.05
    local lead = Core.number(leadSeconds, 0, 0.5) and leadSeconds or 0.04
    return math.max((Core.number(remaining, 0, 3) and remaining or 0) - 2 * p - lead, 0)
end
-- Threat only when the attacker is within range; facing is required unless very close.
function Core.blockThreat(selfPos, attackerPos, attackerLook, range)
    if typeof(selfPos) ~= "Vector3" or typeof(attackerPos) ~= "Vector3" then return false end
    local delta = selfPos - attackerPos
    local dist = delta.Magnitude
    if not Core.number(range, 1, 100) or dist > range then return false end
    if dist <= 5 or typeof(attackerLook) ~= "Vector3" then return true end
    local flat = Vector3.new(delta.X, 0, delta.Z)
    local look = Vector3.new(attackerLook.X, 0, attackerLook.Z)
    if flat.Magnitude < 0.01 or look.Magnitude < 0.01 then return true end
    return flat.Unit:Dot(look.Unit) >= 0.2
end
function Core.releaseOlReliableAim(lease)
    local util, restored = lease.utility, true
    if util and type(lease.wrappers) == "table" and type(lease.originals) == "table" then
        for field, wrapper in pairs(lease.wrappers) do
            if rawget(util, field) == wrapper then
                if table.isfrozen(util) then restored = false else rawset(util, field, lease.originals[field]) end
            end
        end
    end
    lease.utility, lease.originals, lease.wrappers = nil, nil, nil
    return restored
end
function Core.bindOlReliableAim(utility, lease, isActive, pickTarget)
    if lease.utility then
        if lease.utility == utility then
            return type(lease.wrappers) == "table" and rawget(utility, "getAimRay") == lease.wrappers.getAimRay
        end
        if not Core.releaseOlReliableAim(lease) then return false end
    end
    if type(utility) ~= "table" or getmetatable(utility) ~= nil or table.isfrozen(utility) then return false end
    local origRay = rawget(utility, "getAimRay")
    local origHit = rawget(utility, "getFilteredMouseHit")
    local origClosest = rawget(utility, "getClosestMouse")
    if type(origRay) ~= "function" or type(origHit) ~= "function" or type(origClosest) ~= "function" then return false end
    local function resolveRayDir(aimPoint, camPos, overrideDir)
        if typeof(overrideDir) == "Vector3" and overrideDir.Magnitude > 0.001 then
            return overrideDir.Unit
        end
        local delta = aimPoint - camPos
        if delta.Magnitude > 0.001 then return delta.Unit end
        return nil
    end
    local function wrapRay(self, camera, useCenter)
        if self == utility then
            local ok, active = pcall(isActive)
            if ok and active then
                local okPick, aimPoint, _, _, _, camPos, overrideDir = pcall(pickTarget, camera, false)
                if okPick and typeof(aimPoint) == "Vector3" and typeof(camPos) == "Vector3" then
                    local dir = resolveRayDir(aimPoint, camPos, overrideDir)
                    if dir then return Ray.new(camPos, dir) end
                end
            end
        end
        return origRay(self, camera, useCenter)
    end
    local function wrapHit(self, range, useCenter)
        if self == utility then
            local ok, active = pcall(isActive)
            if ok and active then
                local okPick, aimPoint = pcall(pickTarget, nil, true)
                if okPick and typeof(aimPoint) == "Vector3" then
                    return CFrame.new(aimPoint)
                end
            end
        end
        return origHit(self, range, useCenter)
    end
    local function wrapClosest(self, char, mouse, camera)
        local result = origClosest(self, char, mouse, camera)
        if self == utility and type(result) == "table" then
            local ok, active = pcall(isActive)
            if ok and active then
                local okPick, aimPoint, targetModel, screenDist, worldDist, camPos, overrideDir = pcall(pickTarget, camera, false)
                if okPick and typeof(aimPoint) == "Vector3" and targetModel and typeof(camPos) == "Vector3" then
                    local dir = resolveRayDir(aimPoint, camPos, overrideDir)
                    if dir then
                        result[1] = screenDist
                        result[2] = targetModel
                        result[3] = worldDist
                        result[5] = CFrame.new(aimPoint)
                        result[7] = dir
                    end
                end
            end
        end
        return result
    end
    lease.utility = utility
    lease.originals = {getAimRay = origRay, getFilteredMouseHit = origHit, getClosestMouse = origClosest}
    lease.wrappers = {getAimRay = wrapRay, getFilteredMouseHit = wrapHit, getClosestMouse = wrapClosest}
    rawset(utility, "getAimRay", wrapRay)
    rawset(utility, "getFilteredMouseHit", wrapHit)
    rawset(utility, "getClosestMouse", wrapClosest)
    return true
end
-- CORE END

local G, GKEY = getgenv(), "__STAND_OUT_HUB"
local HOST = G.__R3ST_HOST
if game.GameId ~= 8172250815 and game.PlaceId ~= 128828638194450 then return end
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local CS = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local LP = Players.LocalPlayer
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("stand_out_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end
local DEFAULTS = {Players = true, NPCs = false, Turkeys = true, Drops = true, SpawnedItems = true, QuestLocator = true,
    ThroughWalls = true, Health = true, States = true, NoDashRecovery = false, LightNoSlow = false, HeavyNoSlow = false,
    CustomWalkSpeed = false, MoveSpeed = 24, TimeStopMove = false, FullSpeed = false, MeleeFace = false,
    OlReliableAim = false, SixPistolsAim = false, OlReliableLead = true, OlReliableLOS = true, OlReliableNPCs = true, OlReliableAnyAngle = true, OlReliableShowFOV = false, OlReliableFOV = 450,
    AutoBlock = false, PerfectBlock = false, AutoBlockRange = 14, ParryLeadMs = 40, BlockAnims = true, BlockGuard = false,
    CardCounter = true, AutoFish = false, AutoTrace = false, RunBackwards = false, AutoEscape = false, MeteorPickup = false, AutoGarden = false, GardenReplant = false, Range = 1500, MaxMarkers = 60, TextSize = 13}
local LIMITS = {Range = {50, 5000}, MaxMarkers = {10, 100}, TextSize = {11, 20}, MoveSpeed = {10, 80}, OlReliableFOV = {60, 1200}, AutoBlockRange = {6, 30}, ParryLeadMs = {0, 200}}
local CFG = table.clone(DEFAULTS)
local FILE = "stand_out_hub_config.json"
local function valid(key, value)
    if type(value) ~= type(DEFAULTS[key]) then return nil end
    if type(value) == "number" then
        local bounds = LIMITS[key]
        if not bounds or not Core.number(value, -1000000, 1000000) then return nil end
        return math.floor(math.clamp(value, bounds[1], bounds[2]) + 0.5)
    end
    return value
end
local okConfig, data = pcall(function() return Http:JSONDecode(readfile(FILE)) end)
if okConfig and type(data) == "table" then
    for key in pairs(DEFAULTS) do local v = valid(key, data[key]); if v ~= nil then CFG[key] = v end end
end
-- Server-visible automation must be explicitly armed this injection, never restored ON.
CFG.AutoEscape = false; CFG.MeteorPickup = false; CFG.AutoGarden = false; CFG.GardenReplant = false; CFG.AutoFish = false; CFG.AutoTrace = false
-- Auto/perfect block resume ON at the user's explicit request (2026-11-29); F8 still disarms.
local M ={build = BUILD_VERSION, cfg = CFG, ready = false, closed = false, visible = 0}
local conns, live, markers, owned = {}, {}, {}, {}
local Shell, layer, configOwner, questAnchor, questGui, questLabel
local candidates, scanAge, paintAge = {}, 2, 0
local dashStatus = "Zero-interval dash bypass OFF"
local lightOwned, lightStatus = {}, "Light-attack no-slow OFF"
local dashCooldownOwned, heavyOwned, dashLease = {}, {speeds = {}, fraction = {}}, {}
local heavyStatus = "Heavy-attack no-slow OFF"
local walkSpeedLease, walkSpeedStatus, walkSpeedApplying = {}, "Custom walkspeed OFF", false
local walkSpeedConn, walkSpeedObj = nil, nil
local olReliable = {
    lease = {}, utility = nil, loading = false, status = "Ol' Reliable silent aim OFF",
    graceUntil = 0, lastTarget = nil, lastDist = nil, lastAimPoint = nil, lastLeadMs = 0,
    ring = nil, dot = nil,
    cacheAt = 0, cacheCam = nil, cacheShot = false, cache = nil,
    velTrack = setmetatable({}, {__mode = "k"}),
    lastShotAt = 0, lastShotHrpCF = nil,
    spawnOffset = nil, calibratedDelay = nil,
    effectsConn = nil, effectsFolder = nil, calLogged = false,
    stickyModel = nil, stickyAt = 0, shotLogs = 0,
    probes = {}, leadScale = 1, leadDir = 1, prevRate = nil, win = {n = 0, hit = 0}, stillN = 0, stillHit = 0,
    totalN = 0, totalHit = 0,
}
local blockState = {conn = nil, remote = nil, owned = false, pressAt = nil, releaseAt = 0, logs = 0,
    blocks = 0, lastSwing = nil, status = "Auto block OFF",
    seen = 0, outOfRange = 0, busy = 0, rejected = 0, hits = 0, clean = 0, pressHp = nil, pressInfo = nil}
local runLease, controller, controllerCharacter = {}, nil, nil
local runStatus = "Backward sprint OFF"
local RUN_BINDING = "R3ST_StandOut_Backwards"
local runBound, controllerLoading = false, false
local fish = {known = {}, view = nil, active = false}
local turkey = {spawns = {}, remote = nil, conn = nil}
local nativeQte, nativeEvents, adaptersLoading = nil, nil, false
local availability = {}
local escapeSession, escapeIndex, escapeMissed = nil, nil, false
local escapeStatus, pickupStatus = "Auto Escape OFF", "Meteor pickup OFF"
local shownPrompts, attemptedPrompts = {}, setmetatable({}, {__mode = "k"})
local holdingPrompt, holdEnds, holdCharacter
local PPS = game:GetService("ProximityPromptService")
local gardenState, gardenStatus = nil, "Auto Garden OFF"
local nativeInput = {held = nil, diagnostics = {}, pumping = false}
function nativeInput.status(feature, message)
    if nativeInput.diagnostics[feature] ~= message then
        nativeInput.diagnostics[feature] = message
        Log.info("automation " .. feature .. " " .. message)
    end
    return message
end
function nativeInput.traceCapable()
    return type(mousemoverel) == "function" and type(mouse1press) == "function"
        and type(mouse1release) == "function" and type(firesignal) == "function"
end
function nativeInput.releasePen()
    local pen = nativeInput.pen
    nativeInput.pen = nil
    if pen and not pcall(pen.release) then Log.err("automation pen release failed; physical release may be required") end
end
function nativeInput.stopTrace(reason, disarm)
    local state = nativeInput.traceState
    local wasActive = CFG.AutoTrace or state ~= nil or nativeInput.pen ~= nil
    if state then nativeInput.traceBlockedToken = state.token end
    nativeInput.traceState = nil
    nativeInput.releasePen()
    if disarm then CFG.AutoTrace = false end
    nativeInput.traceStatus = (wasActive or disarm) and nativeInput.status("trace", reason) or reason
end
function nativeInput.bindTrace()
    local remotes = RS:FindFirstChild("Remotes")
    local remote = remotes and remotes:FindFirstChild("Bounty")
    if nativeInput.traceRemote == remote then return end
    if nativeInput.traceConnection then nativeInput.traceConnection:Disconnect() end
    nativeInput.traceRemote, nativeInput.traceConnection = remote, nil
    nativeInput.traceReference = nil
    nativeInput.stopTrace("Waiting for native Rohan drawing contest", false)
    if remote and remote:IsA("RemoteEvent") then
        nativeInput.traceConnection = remote.OnClientEvent:Connect(function(kind, _, action, payload)
            if kind ~= "Incident" or type(payload) ~= "table" then return end
            if action == "DrawingOpen" then
                -- Public reference supplied to native openContest (0011:1345-1349).
                -- Copy geometry only; never retain the packet or its incident ID.
                nativeInput.traceReference = nil
                local segments = {}
                if type(payload.Strokes) ~= "table" or #payload.Strokes > 64 then return end
                for _, stroke in ipairs(payload.Strokes) do
                    if type(stroke) ~= "table" or #stroke < 2 or #stroke > 128 then return end
                    for i = 2, #stroke do
                        local a, b = stroke[i - 1], stroke[i]
                        if typeof(a) ~= "Vector2" or typeof(b) ~= "Vector2" or #segments >= 512 then return end
                        segments[#segments + 1] = {a.X, a.Y, b.X, b.Y}
                    end
                end
                local strokes = Core.tracePlan(segments)
                if strokes then nativeInput.traceReference = {token = payload.Token, strokes = strokes} end
                return
            end
            local reference = nativeInput.traceReference
            if action == "DrawingClose" and reference and reference.token == payload.Token then nativeInput.traceReference = nil end
            local state = nativeInput.traceState
            if not state or payload.Token ~= state.token then return end
            -- Primitive acknowledgement only; native code owns IDs, sampling and sends.
            if action == "DrawingClose" then state.closed = true
            elseif action == "DrawingStroke" and state.phase == "ack" then
                state.ack = {accepted = payload.Accepted == true, nextIndex = payload.Next}
            end
        end)
        table.insert(conns, nativeInput.traceConnection)
    end
end
function nativeInput.keyboard()
    return type(keypress) == "function" and type(keyrelease) == "function"
end
function nativeInput.release(owner)
    local held = nativeInput.held
    if held and (owner == nil or held.owner == owner) then
        nativeInput.held = nil
        if not pcall(held.release, held.code) then Log.err("automation key release failed; physical release may be required") end
    end
end
function nativeInput.pulse(name, owner)
    local code = Core.virtualKey(name)
    if not nativeInput.keyboard() then return false, "Keyboard input unavailable" end
    if not code then return false, "Native key has no supported virtual-key mapping" end
    if nativeInput.held or UIS:IsKeyDown(Enum.KeyCode[name]) then return false, "Waiting for held key release" end
    local held = {code = code, owner = owner, release = keyrelease}
    nativeInput.held = held
    if not pcall(keypress, code) then
        nativeInput.release(owner)
        return false, "Native key press failed"
    end
    task.delay(0.05, function()
        -- A retired timer must never release a later key lease, even the same key.
        if nativeInput.held == held then nativeInput.release(owner) end
    end)
    return true
end
function nativeInput.activate(button, feature, guard)
    -- Native handlers can taint the calling thread. Never return to Hub painting
    -- on a thread that invoked one; their own pending/paused gates still apply.
    task.spawn(function()
        if M.closed or not CFG[feature] then return end
        local ok = pcall(function()
            if guard and not guard() then return end
            firesignal(button.Activated)
        end)
        if not ok then
            if feature == "AutoEscape" or feature == "AutoTrace" then
                -- The submitted prompt/finished drawing remains gated; no blind retry.
                nativeInput.status(feature, "Native activation failed; armed for the next session")
            else
                CFG[feature] = false
                nativeInput.status(feature, "Native activation failed; disarmed")
            end
        end
    end)
end
local windowFocused = true
local COLORS = {Players = Color3.fromRGB(240, 145, 135), NPCs = Color3.fromRGB(150, 195, 255),
    Turkeys = Color3.fromRGB(255, 165, 85), TurkeysSpecial = Color3.fromRGB(255, 225, 75),
    Drops = Color3.fromRGB(255, 209, 115), SpawnedItems = Color3.fromRGB(170, 240, 160)}
local function writeConfig()
    local ok, err = pcall(function() writefile(FILE, Http:JSONEncode(CFG)) end)
    if not ok then Log.err("config save failed"); return false, tostring(err) end
    return true
end
configOwner = Kit.configWriter({write = writeConfig, delay = 0.5})
local function saveConfig() return configOwner.save(true) end
local function connect(signal, fn)
    local c = signal:Connect(fn); table.insert(conns, c); return c
end
local function anchor(object)
    if object:IsA("BasePart") then return object end
    if object:IsA("Model") then
        return object:FindFirstChild("HumanoidRootPart") or object.PrimaryPart or object:FindFirstChildWhichIsA("BasePart", true)
    end
    return nil
end
local function clearTurkeySpawns()
    for i = #turkey.spawns, 1, -1 do
        local entry = turkey.spawns[i]
        if entry.gui then entry.gui:Destroy() end
        if entry.anchor then entry.anchor:Destroy() end
        turkey.spawns[i] = nil
    end
end
local function clearMarkers()
    for object, entry in pairs(markers) do entry.gui:Destroy(); entry.glow:Destroy(); markers[object] = nil end
    clearTurkeySpawns()
    M.visible = 0
end
local function resetFish() fish = {known = {}, view = nil, active = false} end
local function bindTurkeySpawns()
    local remotes = RS:FindFirstChild("Remotes")
    local remote = remotes and remotes:FindFirstChild("WorldEvents")
    if turkey.remote == remote then return end
    if turkey.conn then turkey.conn:Disconnect() end
    turkey.remote, turkey.conn = remote, nil
    if remote and remote:IsA("RemoteEvent") then
        -- Receive-only listener matching 0168.lua:365-385 & 0099.lua:1076-1125; never sends.
        turkey.conn = connect(remote.OnClientEvent, function(action, text, color, position)
            if M.closed or not CFG.Turkeys or action ~= "TurkeySpawn" or typeof(position) ~= "Vector3" then return end
            if not Core.number(position.X, -1000000, 1000000) or not Core.number(position.Y, -1000000, 1000000)
                or not Core.number(position.Z, -1000000, 1000000) then return end
            local note = type(text) == "string" and text:sub(1, 80) or "Turkey spawn"
            local special = note:lower():find("lucky", 1, true) ~= nil
            local tint = typeof(color) == "Color3" and color or (special and COLORS.TurkeysSpecial or COLORS.Turkeys)
            if #turkey.spawns >= 8 then
                local oldest = table.remove(turkey.spawns, 1)
                if oldest.gui then oldest.gui:Destroy() end
                if oldest.anchor then oldest.anchor:Destroy() end
            end
            table.insert(turkey.spawns, {
                position = position,
                label = special and "Lucky Turkey spawn" or "Turkey spawn",
                color = tint,
                expires = os.clock() + 25,
            })
        end)
    end
end
local function questTarget()
    local position = LP:GetAttribute("VisibleQuestTrackerPosition")
    if typeof(position) ~= "Vector3" then return nil end
    if not Core.number(position.X, -1000000, 1000000) or not Core.number(position.Y, -1000000, 1000000)
        or not Core.number(position.Z, -1000000, 1000000) then return nil end
    local name = LP:GetAttribute("VisibleQuestTrackerName")
    return position, type(name) == "string" and name:sub(1, 80) or "Current objective"
end
local function paintQuest()
    local position, name = questTarget()
    local char = LP.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local enabled = CFG.QuestLocator and position ~= nil and root ~= nil
    questGui.Enabled = enabled
    if not enabled then return end
    -- Only the owned invisible beacon moves. The player, NPC and native arrow never move.
    questAnchor.Position = position
    questGui.AlwaysOnTop = CFG.ThroughWalls
    questLabel.TextSize = CFG.TextSize
    questLabel.Text = name .. string.format("\nObjective | %.0f studs", (position - root.Position).Magnitude)
end
local function dashApply(enabled)
    if Core.restore(owned) + Core.restore(dashCooldownOwned, "DashCooldown") > 0 then Log.err("Dash restore blocked: native data became read-only") end
    if not enabled then
        if not Core.releaseDash(dashLease) then Log.err("Dash adapter restore blocked: native controller became read-only") end
        dashStatus = "Zero-interval dash bypass OFF"; nativeInput.dashStatus = nil; return
    end
    local mods = RS:FindFirstChild("Modules")
    local object = mods and mods:FindFirstChild("Weapons")
    if not object then dashStatus = "Weapons module unavailable"; return end
    local ok, weapons = pcall(require, object)
    -- require can yield. A departing generation must never write after teardown.
    if M.closed or not CFG.NoDashRecovery then return end
    if not ok or type(weapons) ~= "table" or getmetatable(weapons) ~= nil then
        dashStatus = "Unsupported Weapons module"; return
    end
    local count = Core.patch(rawget(weapons, "weaponInfo"), owned)
    local normal = Core.patchDashCooldown(weapons, dashCooldownOwned)
    dashStatus = count + normal > 0 and ("Normal dash " .. (normal > 0 and "recovery removed" or "field unavailable")
        .. " | flashstep " .. count .. " profiles | server acceptance unverified")
        or "No supported mutable dash cooldown fields"
    nativeInput.bindDash()
end
local function lightApply(enabled)
    if Core.restore(lightOwned, "LightWalkFraction") > 0 then Log.err("Light-attack restore blocked: native profile became read-only") end
    if not enabled then lightStatus = "Light-attack no-slow OFF"; return end
    local mods = RS:FindFirstChild("Modules")
    local object = mods and mods:FindFirstChild("Weapons")
    if not object then lightStatus = "Weapons module unavailable"; return end
    local ok, weapons = pcall(require, object)
    if M.closed or not CFG.LightNoSlow then return end
    if not ok or type(weapons) ~= "table" or getmetatable(weapons) ~= nil then
        lightStatus = "Unsupported Weapons module"; return
    end
    local count = Core.patchLight(rawget(weapons, "weaponInfo"), lightOwned)
    lightStatus = count > 0 and ("Native ground speed during light attacks | " .. count .. " profiles | live unverified")
        or "No eligible mutable light-attack profiles"
end
local function observedStates(object)
    if not CFG.States then return "" end
    local labels = {}
    for _, key in ipairs({"Stunned", "TimeStopped", "Rewind", "PassedOut", "Blocking"}) do
        if object:GetAttribute(key) == true then table.insert(labels, key) end
    end
    return #labels > 0 and (" [" .. table.concat(labels, ", ") .. "]") or ""
end
local function isWildTurkey(object, playerChars)
    if not object or not object:IsA("Model") or (playerChars and playerChars[object]) then return false end
    if object:GetAttribute("TurkeyMount") == true then return false end
    if object:GetAttribute("CombatLifeEnded") == true or object:GetAttribute("_NPCDeathFinalized") == true then return false end
    return type(object:GetAttribute("TurkeyVariant")) == "string"
        or object:GetAttribute("Config") == "Turkey"
        or object:GetAttribute("Group") == "Turkey"
        or object:GetAttribute("AnimationProfile") == "Turkey"
        or object.Name:match("^Turkey_%d+$") ~= nil
end
local function scan()
    local nextCandidates, seen, playerChars = {}, {}, {}
    local function add(object, kind, label, special)
        if not seen[object] and object.Parent and anchor(object) then
            seen[object] = true
            table.insert(nextCandidates, {object = object, kind = kind, label = label, special = special})
        end
    end
    for _, player in ipairs(Players:GetPlayers()) do
        if player.Character then playerChars[player.Character] = true end
        if player ~= LP and player.Character then add(player.Character, "Players", player.DisplayName) end
    end
    local world = workspace:FindFirstChild("Game")
    if world then
        -- Wild turkeys live in Workspace.Game.Players (2026-11-26 dump; 0014.lua:650-652),
        -- not Workspace.Game.NPCs. Check NPCs as fallback and exclude player characters/mounts.
        local gamePlayers = world:FindFirstChild("Players")
        if gamePlayers then
            for _, object in ipairs(gamePlayers:GetChildren()) do
                if isWildTurkey(object, playerChars) then
                    local hum = object:FindFirstChildOfClass("Humanoid")
                    local label, special = Core.turkeyLabel(object.Name, hum and hum.DisplayName,
                        object:GetAttribute("TurkeyVariant"), object:GetAttribute("TurkeySize"))
                    add(object, "Turkeys", label, special)
                end
            end
        end
        local npcs = world:FindFirstChild("NPCs")
        if npcs then
            for _, object in ipairs(npcs:GetChildren()) do
                if isWildTurkey(object, playerChars) then
                    local hum = object:FindFirstChildOfClass("Humanoid")
                    local label, special = Core.turkeyLabel(object.Name, hum and hum.DisplayName,
                        object:GetAttribute("TurkeyVariant"), object:GetAttribute("TurkeySize"))
                    add(object, "Turkeys", label, special)
                else
                    add(object, "NPCs", object.Name)
                end
            end
        end
        for _, name in ipairs({"SpawnedItems", "WorldEventDrops"}) do
            local folder = world:FindFirstChild(name)
            if folder then for _, object in ipairs(folder:GetChildren()) do add(object, "SpawnedItems", object.Name) end end
        end
    end
    for _, object in ipairs(workspace:GetChildren()) do
        if object.Name == "DroppedItem" then add(object, "Drops", "Dropped item") end
    end
    for _, object in ipairs(CS:GetTagged("WorldDrop")) do
        if object:IsDescendantOf(workspace) and object.Name == "DroppedItem" then add(object, "Drops", "Dropped item") end
    end
    candidates = nextCandidates
end
local function paintTurkeySpawns(root, streamedTurkeys)
    if not CFG.Turkeys or not root or not layer then clearTurkeySpawns(); return 0 end
    local now, active = os.clock(), 0
    for i = #turkey.spawns, 1, -1 do
        local entry = turkey.spawns[i]
        local superseded = false
        for _, pos in ipairs(streamedTurkeys) do
            if (pos - entry.position).Magnitude <= 30 then superseded = true; break end
        end
        if now >= entry.expires or superseded then
            if entry.gui then entry.gui:Destroy() end
            if entry.anchor then entry.anchor:Destroy() end
            table.remove(turkey.spawns, i)
        else
            local distance = (entry.position - root.Position).Magnitude
            if distance <= CFG.Range then
                if not entry.anchor then
                    local p = Instance.new("Part"); p.Name = "R3ST_StandOut_TurkeySpawn"
                    p.Size = Vector3.new(0.1, 0.1, 0.1); p.Transparency = 1
                    p.Anchored = true; p.CanCollide = false; p.CanTouch = false; p.CanQuery = false
                    p.Position = entry.position; p.Parent = workspace
                    local gui = Instance.new("BillboardGui"); gui.Name = "StandOutTurkeySpawn"; gui.Adornee = p
                    gui.Size = UDim2.fromOffset(270, 54); gui.StudsOffsetWorldSpace = Vector3.new(0, 3, 0); gui.Parent = layer
                    local lbl = Instance.new("TextLabel"); lbl.Size = UDim2.fromScale(1, 1)
                    lbl.BackgroundTransparency = 1; lbl.TextStrokeTransparency = 0.25; lbl.Font = Enum.Font.BuilderSans
                    lbl.Parent = gui
                    entry.anchor, entry.gui, entry.lbl = p, gui, lbl
                end
                entry.gui.Enabled = true; entry.gui.AlwaysOnTop = CFG.ThroughWalls; entry.gui.MaxDistance = CFG.Range
                entry.lbl.TextSize = CFG.TextSize; entry.lbl.TextColor3 = entry.color
                entry.lbl.Text = entry.label .. string.format("\n%.0f studs | %.0fs", distance, math.max(0, entry.expires - now))
                active += 1
            elseif entry.gui then
                entry.gui.Enabled = false
            end
        end
    end
    return active
end
local function paint()
    paintQuest()
    local char = LP.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then clearMarkers(); return end
    local visible, streamedTurkeys = {}, {}
    for _, row in ipairs(candidates) do
        local object = row.object
        local part = object.Parent and anchor(object)
        local hum = object:FindFirstChildOfClass("Humanoid")
        local aliveTurkey = row.kind ~= "Turkeys" or (object:GetAttribute("TurkeyMount") ~= true
            and object:GetAttribute("CombatLifeEnded") ~= true and object:GetAttribute("_NPCDeathFinalized") ~= true)
        if CFG[row.kind] and part and object:IsDescendantOf(workspace) and (not hum or hum.Health > 0) and aliveTurkey then
            if row.kind == "Turkeys" then table.insert(streamedTurkeys, part.Position) end
            local distance = (part.Position - root.Position).Magnitude
            if distance <= CFG.Range then
                table.insert(visible, {row = row, part = part, hum = hum, distance = distance})
            end
        end
    end
    table.sort(visible, function(a, b) return a.distance < b.distance end)
    local keep, count = {}, 0
    for i = 1, math.min(#visible, CFG.MaxMarkers) do
        local item = visible[i]
        local row, object = item.row, item.row.object
        keep[object] = true; count += 1
        local entry = markers[object]
        if not entry then
            local gui = Instance.new("BillboardGui"); gui.Name = "StandOutMarker"
            gui.Size = UDim2.fromOffset(270, 54); gui.StudsOffsetWorldSpace = Vector3.new(0, 3, 0); gui.Parent = layer
            local label = Instance.new("TextLabel"); label.Size = UDim2.fromScale(1, 1)
            label.BackgroundTransparency = 1; label.TextStrokeTransparency = 0.25; label.Font = Enum.Font.BuilderSans
            label.Parent = gui
            local glow = Instance.new("Highlight"); glow.Name = "StandOutHighlight"; glow.FillTransparency = 0.86; glow.Parent = layer
            entry = {gui = gui, label = label, glow = glow}; markers[object] = entry
        end
        local color = row.special and COLORS.TurkeysSpecial or COLORS[row.kind]
        local health = CFG.Health and item.hum and string.format(" | %.0f/%.0f HP", item.hum.Health, item.hum.MaxHealth) or ""
        entry.gui.Adornee = item.part; entry.gui.AlwaysOnTop = CFG.ThroughWalls; entry.gui.MaxDistance = CFG.Range
        entry.label.TextSize = CFG.TextSize; entry.label.TextColor3 = color
        entry.label.Text = row.label .. observedStates(object) .. string.format("\n%.0f studs", item.distance) .. health
        entry.glow.Adornee = object; entry.glow.FillColor = color; entry.glow.OutlineColor = color
        entry.glow.DepthMode = CFG.ThroughWalls and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
    end
    for object, entry in pairs(markers) do
        if not keep[object] then entry.gui:Destroy(); entry.glow:Destroy(); markers[object] = nil end
    end
    M.visible = count + paintTurkeySpawns(root, streamedTurkeys)
end
local function fishReceive(action, payload)
    if action == "Close" or action == "FishResult" then resetFish(); fish.finished = true; return end
    if not (CFG.CardCounter or CFG.AutoFish) then return end
    if action ~= "Fish" or type(payload) ~= "table" then return end -- NPC only, never PvP Peer actions.
    if type(payload.Denied) == "string" then
        CFG.AutoFish = false
        fish.status = nativeInput.status("fish", "Native request denied; auto play disarmed (no blind retry)")
        return
    end
    if payload.Started then resetFish(); fish.active = true end
    if type(payload.Paused) == "boolean" then fish.paused = payload.Paused end
    if type(payload.Events) == "table" then
        -- Bounded public NPC events; never retain payloads/IDs/player names here.
        for i = 1, math.min(#payload.Events, 100) do
            local event = payload.Events[i]
            if type(event) == "table" then
                if event.Kind == "Deal" then resetFish(); fish.active = true; fish.paused = payload.Paused == true end
                Core.fishEvent(fish.known, event)
                if type(event.View) == "table" then
                    local view = event.View
                    local hand = {}
                    if type(view.Hand) == "table" then
                        for _, symbol in ipairs(Core.symbols) do
                            if Core.number(view.Hand[symbol], 0, 4) then hand[symbol] = view.Hand[symbol] end
                        end
                    end
                    local nativeAction = view.Action
                    fish.view = {Hand = hand, Turn = view.Turn,
                        Action = type(nativeAction) == "table" and {Kind = nativeAction.Kind, Symbol = nativeAction.Symbol} or nil}
                    fish.active = true
                end
                if event.Kind == "End" then resetFish(); fish.finished = true end
            end
        end
    end
end
function nativeInput.bindFish()
    local remotes = RS:FindFirstChild("Remotes")
    local remote = remotes and remotes:FindFirstChild("StandStorage")
    if nativeInput.fishRemote == remote then return end
    if nativeInput.fishConnection then nativeInput.fishConnection:Disconnect() end
    nativeInput.fishRemote, nativeInput.fishConnection = remote, nil
    resetFish()
    if remote and remote:IsA("RemoteEvent") then nativeInput.fishConnection = connect(remote.OnClientEvent, fishReceive) end
end
local function releaseRun()
    if not Core.releaseRun(runLease) then Log.err("Run intent restore blocked: native state became read-only") end
end
local function resolveController()
    local character = LP.Character
    if controllerCharacter == character and controller then return end
    if controllerLoading then return end
    local folder = character and character:FindFirstChild("Core")
    local object = folder and folder:FindFirstChild("PlayerController")
    if not object or not object:IsA("ModuleScript") then runStatus = "Waiting for native PlayerController"; return end
    controllerLoading = true
    task.spawn(function()
        local ok, value = pcall(require, object)
        controllerLoading = false
        if M.closed or LP.Character ~= character or not (CFG.RunBackwards or CFG.HeavyNoSlow or CFG.NoDashRecovery or CFG.AutoBlock or CFG.PerfectBlock) then return end
        if ok and type(value) == "table" and type(value.getStates) == "function" then
            controller, controllerCharacter = value, character
            if CFG.NoDashRecovery then nativeInput.bindDash() end
        else runStatus = "Unsupported native PlayerController" end
    end)
end
function nativeInput.bindDash()
    if M.closed or not CFG.NoDashRecovery then return end
    resolveController()
    if not controller or controllerCharacter ~= LP.Character then
        nativeInput.dashStatus = "Waiting for native PlayerController; zero-interval bypass not active"; return
    end
    local character = controllerCharacter
    local function allowed()
        if M.closed or not CFG.NoDashRecovery or LP.Character ~= character or controllerCharacter ~= character then return false end
        local hum, root = character:FindFirstChildOfClass("Humanoid"), character:FindFirstChild("HumanoidRootPart")
        return windowFocused and not UIS:GetFocusedTextBox() and hum and hum.Health > 0 and not hum.Sit and root and not root.Anchored
            and not character:FindFirstChild("MobilityLocks")
            and not (character:GetAttribute("TimeStopped") and not character:GetAttribute("TimestopImmune"))
            and not character:GetAttribute("Stunned") and not character:GetAttribute("PassedOut") and not character:GetAttribute("Rewind")
    end
    local bound = Core.bindDash(controller, dashLease, allowed, function()
        nativeInput.dashStatus = "Dash adapter read/cleanup failed; native path retained"
        Log.err("Zero-interval dash preparation failed; native path retained (details omitted)")
    end)
    nativeInput.dashStatus = bound and "Zero client cooldown interval armed | native dash input only | server acceptance unverified"
        or "Unsupported/replaced native dash methods; zero-interval bypass not active"
end
local function heavyRestore()
    if Core.restore(heavyOwned.speeds, "HeavyWalkSpeed") + Core.restore(heavyOwned.fraction, "HeavyRecoveryWalkFraction") > 0 then
        Log.err("Heavy-attack restore blocked: native profile became read-only")
    end
end
local function heavyApply(enabled)
    if not enabled then heavyRestore(); heavyStatus = "Heavy-attack no-slow OFF"; return end
    resolveController()
    local character = LP.Character
    if not controller or controllerCharacter ~= character or type(controller.getGroundWalkSpeed) ~= "function" then
        heavyRestore(); heavyStatus = "Waiting for native ground-speed getter"; return
    end
    local okSpeed, speed = pcall(controller.getGroundWalkSpeed, controller, false)
    if not okSpeed or not Core.number(speed, 0.000001, 1000000) then
        heavyRestore(); heavyStatus = "Native ground speed unavailable; no override"; return
    end
    local mods = RS:FindFirstChild("Modules")
    local object = mods and mods:FindFirstChild("Weapons")
    if not object then heavyRestore(); heavyStatus = "Weapons module unavailable"; return end
    local ok, weapons = pcall(require, object)
    if M.closed or not CFG.HeavyNoSlow or LP.Character ~= character or controllerCharacter ~= character then return end
    if not ok or type(weapons) ~= "table" or getmetatable(weapons) ~= nil then
        heavyRestore(); heavyStatus = "Unsupported Weapons module"; return
    end
    local count = Core.patchHeavy(rawget(weapons, "weaponInfo"), speed, heavyOwned)
    heavyStatus = count > 0 and ("Native ground speed for heavy windup/recovery | " .. count .. " profiles | live unverified")
        or "No eligible mutable heavy-attack profiles"
end
local function runBackwardsStep()
    if M.closed or not CFG.RunBackwards then releaseRun(); return end
    local character = LP.Character
    if not controller or controllerCharacter ~= character then releaseRun(); return end
    local state = controller:getStates()
    local hum = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    local wanted = type(state) == "table" and hum and hum.Health > 0 and root
        and windowFocused and not UIS:GetFocusedTextBox() and not hum.Sit and not root.Anchored
        and not character:FindFirstChild("MobilityLocks") and not character:GetAttribute("YoYoCamouflaged")
        and not character:GetAttribute("Stunned") and not character:GetAttribute("TimeStopped")
        and not character:GetAttribute("PassedOut") and not character:GetAttribute("Rewind")
        and not character:GetAttribute("SkillWalkSpeedOverride")
        and not (state.Stunned or state.CombatDisabled or state.Blocking or state.Swinging or state.HeavySwinging
            or state.Dashing or state.Rolling or state.Piloting or state.Swimming or state.Crouching)
        and hum.MoveDirection.Magnitude > 0.05 and hum.MoveDirection:Dot(root.CFrame.LookVector) <= 0.05
    Core.holdRun(state, wanted == true, runLease)
    runStatus = wanted and "Backward sprint input held | native run gates preserved" or "Waiting for backward movement"
end
local function runApply(enabled)
    if runBound then RunService:UnbindFromRenderStep(RUN_BINDING); runBound = false end
    releaseRun()
    if not enabled then runStatus = "Backward sprint OFF"; return end
    resolveController()
    -- Native PlayerController binds at 1999 (0845:391). Supply held-run intent before it.
    RunService:BindToRenderStep(RUN_BINDING, 1998, function()
        local ok = pcall(runBackwardsStep)
        if not ok then releaseRun(); runStatus = "Backward sprint error; disarmed"; CFG.RunBackwards = false end
    end)
    runBound = true
end
-- Time stop freeze is a local PlayerController lock (0949.lua:18374-18468): WalkSpeed=0,
-- JumpPower=0, Stunned=true, stand movers disabled. ClientPositionReporter keeps sending
-- CFrame/velocity (0053.lua:95-153). We only re-supply Humanoid speed/jump while frozen;
-- Stunned (skills/attacks) stays native. Server acceptance of frozen movement is unknown.
local tsMove = {conn = nil, active = false, jump = 50, status = "Time stop movement OFF"}
local function isLocallyTimeStopped(char)
    if not char or char:GetAttribute("TimestopImmune") then return false end
    return char:GetAttribute("TimeStopped") == true or workspace:GetAttribute("TimeScale") == 0
end
local function tsMoveStep()
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then tsMove.active = false; return end
    local now = os.clock()
    local playerData = LP:FindFirstChild("Data")
    local default = playerData and playerData:FindFirstChild("DefaultSpeed")
    local base = CFG.CustomWalkSpeed and CFG.MoveSpeed
        or (default and (default:IsA("NumberValue") or default:IsA("IntValue")) and default.Value) or 16
    if not Core.number(base, 1, 200) then base = 16 end
    local frozen = isLocallyTimeStopped(char)
    local skillActive = playerData and playerData:FindFirstChild("SkillActive")
    local busy = frozen or char:GetAttribute("Stunned") == true
        or (skillActive and skillActive:IsA("BoolValue") and skillActive.Value == true)
    -- Remember the speed you had while unhindered (walk or sprint) to hold it through a slow.
    if not busy and hum.WalkSpeed >= base - 0.01 then
        tsMove.free, tsMove.freeAt = hum.WalkSpeed, now
        if hum.JumpPower > 0 then tsMove.jump = hum.JumpPower end
    end
    local want = (frozen and CFG.TimeStopMove) or CFG.FullSpeed
    if not want then
        if tsMove.active then tsMove.active = false; tsMove.status = "Armed" end
        return
    end
    local root = char:FindFirstChild("HumanoidRootPart")
    if root and root.Anchored then
        tsMove.status = "Frozen by anchoring; cannot move"
        return
    end
    -- Ragdoll/knockdown and seats are physics states, not speed caps; leave them native.
    if hum.Sit or hum.PlatformStand then return end
    local speed = Core.speedFloor(base, tsMove.free, now - (tsMove.freeAt or -1))
    if hum.WalkSpeed < speed - 0.01 then
        hum.WalkSpeed = speed
        tsMove.active = true
        tsMove.status = string.format("Holding %.0f studs/s %s | server acceptance unverified", speed, frozen and "in time stop" or "through slow")
    end
    if frozen and CFG.TimeStopMove and hum.JumpPower ~= tsMove.jump then hum.JumpPower = tsMove.jump end
end
-- Melee is server-hitboxed in front of the character (BasicAttack carries no target,
-- 0949.lua:5541-5598); ClientPositionReporter sends our CFrame (0053.lua:95-153). Facing the
-- target through the swing is the client-side lever. Rotation only; position never changes.
local meleeFace = {conn = nil, untilAt = 0, target = nil, status = "Face target OFF", turns = 0}
local function meleeFaceTarget()
    local char = LP.Character
    local myRoot = char and char:FindFirstChild("HumanoidRootPart")
    local world = workspace:FindFirstChild("Game")
    if not myRoot or not world then return nil end
    local best, bestDist
    for _, name in ipairs({"Players", "NPCs"}) do
        local folder = world:FindFirstChild(name)
        if folder then
            for _, model in ipairs(folder:GetChildren()) do
                if model ~= char and model:IsA("Model") and model:GetAttribute("TurkeyMount") ~= true
                    and model:GetAttribute("CombatLifeEnded") ~= true then
                    local hum = model:FindFirstChildOfClass("Humanoid")
                    local root = model:FindFirstChild("HumanoidRootPart")
                    if hum and hum.Health > 0 and root and root:IsA("BasePart") then
                        local d = (root.Position - myRoot.Position).Magnitude
                        if d <= 12 and (not bestDist or d < bestDist) then best, bestDist = root, d end
                    end
                end
            end
        end
    end
    return best
end
local function meleeFaceStep()
    if os.clock() > meleeFace.untilAt then return end
    local char = LP.Character
    local myRoot = char and char:FindFirstChild("HumanoidRootPart")
    local target = meleeFace.target
    if not myRoot or myRoot.Anchored or not target or not target.Parent then return end
    if isLocallyTimeStopped(char) and not CFG.TimeStopMove then return end
    local okPing, ping = pcall(function() return LP:GetNetworkPing() end)
    local horizon = math.clamp(((okPing and Core.number(ping, 0, 0.5) and ping) or 0.08) + 0.08, 0.05, 0.35)
    local dir = Core.faceYaw(myRoot.Position, target.Position, target.AssemblyLinearVelocity, horizon)
    if not dir then return end
    local pos = myRoot.Position
    myRoot.CFrame = CFrame.lookAt(pos, pos + dir)
end
local function meleeFaceTrigger()
    if not CFG.MeleeFace or M.closed then return end
    local target = meleeFaceTarget()
    if not target then return end
    meleeFace.target = target
    meleeFace.untilAt = os.clock() + 0.4
    meleeFace.turns += 1
    meleeFace.status = "Facing " .. tostring(target.Parent and target.Parent.Name) .. " | server hitbox unverified"
end
local function meleeFaceApply(enabled)
    if not enabled then
        if meleeFace.conn then meleeFace.conn:Disconnect(); meleeFace.conn = nil end
        meleeFace.target, meleeFace.untilAt = nil, 0
        meleeFace.status = "Face target OFF"
        return
    end
    if meleeFace.conn then return end
    meleeFace.status = "Armed: M1/M2 near an enemy turns you toward them"
    meleeFace.conn = RunService.Stepped:Connect(function()
        if M.closed or not CFG.MeleeFace then return end
        pcall(meleeFaceStep)
    end)
end
local function tsMoveApply(enabled)
    if not enabled then
        if tsMove.conn then tsMove.conn:Disconnect(); tsMove.conn = nil end
        -- Hand the freeze back to native: still frozen -> zero, as native left it.
        local char = LP.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if tsMove.active and hum and isLocallyTimeStopped(char) then
            pcall(function() hum.WalkSpeed = 0; hum.JumpPower = 0 end)
        end
        tsMove.active = false
        tsMove.status = "Time stop movement OFF"
        return
    end
    if tsMove.conn then return end
    tsMove.status = "Armed; waiting for time stop"
    -- Stepped runs before physics, after native attribute handlers wrote zero.
    tsMove.conn = RunService.Stepped:Connect(function()
        if M.closed or not (CFG.TimeStopMove or CFG.FullSpeed) then return end
        local ok = pcall(tsMoveStep)
        if not ok then tsMove.status = "Time stop movement step failed" end
    end)
end
local function walkSpeedApply(enabled)
    if walkSpeedApplying then return end
    if not enabled then
        if walkSpeedConn then walkSpeedConn:Disconnect(); walkSpeedConn = nil end
        walkSpeedObj = nil
        walkSpeedApplying = true
        Core.restoreWalkSpeed(walkSpeedLease)
        walkSpeedApplying = false
        walkSpeedStatus = "Custom walkspeed OFF"
        return
    end
    local playerData = LP:FindFirstChild("Data")
    local defaultSpeed = playerData and playerData:FindFirstChild("DefaultSpeed")
    if not defaultSpeed or not (defaultSpeed:IsA("NumberValue") or defaultSpeed:IsA("IntValue")) then
        walkSpeedStatus = "Waiting for LocalPlayer.Data.DefaultSpeed"
        return
    end
    if walkSpeedObj ~= defaultSpeed then
        if walkSpeedConn then walkSpeedConn:Disconnect(); walkSpeedConn = nil end
        walkSpeedObj = defaultSpeed
        walkSpeedConn = connect(defaultSpeed.Changed, function(newValue)
            if M.closed or walkSpeedApplying or not CFG.CustomWalkSpeed then return end
            if Core.number(newValue, 0, 500) and newValue ~= walkSpeedLease.applied then
                walkSpeedApply(true)
            end
        end)
    end
    walkSpeedApplying = true
    local _, status = Core.applyWalkSpeed(defaultSpeed, true, CFG.MoveSpeed, walkSpeedLease)
    walkSpeedApplying = false
    walkSpeedStatus = status
end
local OL_RELIABLE_BLOCKING_SKILLS = {Deadeye = true, Rewind = true}
local function destroyOlReliableRing()
    local ring, dot = olReliable.ring, olReliable.dot
    olReliable.ring, olReliable.dot = nil, nil
    if ring then pcall(function() ring.Visible = false; ring:Remove() end) end
    if dot then pcall(function() dot.Visible = false; dot:Remove() end) end
end
local function unbindOlReliableTelemetry()
    local conn = olReliable.effectsConn
    olReliable.effectsConn, olReliable.effectsFolder = nil, nil
    if conn then pcall(function() conn:Disconnect() end) end
end
local function aimEnabled() return CFG.OlReliableAim == true or CFG.SixPistolsAim == true end
local function bindOlReliableTelemetry()
    if M.closed or not CFG.OlReliableAim then unbindOlReliableTelemetry(); return end
    local world = workspace:FindFirstChild("Game")
    local effects = world and world:FindFirstChild("Effects")
    if not effects then return end
    if olReliable.effectsFolder == effects and olReliable.effectsConn then return end
    unbindOlReliableTelemetry()
    olReliable.effectsFolder = effects
    olReliable.effectsConn = effects.ChildAdded:Connect(function(child)
        if M.closed or not CFG.OlReliableAim then return end
        local now = os.clock()
        local shotAt = olReliable.lastShotAt
        if not shotAt or shotAt <= 0 then return end
        local dt = now - shotAt
        if dt < 0.025 or dt > 0.45 then return end
        if not child or type(child.Name) ~= "string" or child.Name:sub(1, 11) ~= "Projectile_" then return end
        local pos
        if child:IsA("BasePart") then
            pos = child.Position
        elseif child:IsA("Model") then
            local pp = child.PrimaryPart or child:FindFirstChildWhichIsA("BasePart")
            pos = pp and pp.Position or nil
        end
        if typeof(pos) ~= "Vector3" then return end
        local char = LP.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp or not hrp:IsA("BasePart") then return end
        local refCF = olReliable.lastShotHrpCF or hrp.CFrame
        -- Own muzzle only: another player's Projectile_* near us must not poison calibration.
        if (pos - hrp.Position).Magnitude > 7 and (pos - refCF.Position).Magnitude > 7 then return end
        local localOff = refCF:PointToObjectSpace(pos)
        if localOff.Magnitude <= 7 then
            if olReliable.spawnOffset then
                olReliable.spawnOffset = olReliable.spawnOffset * 0.65 + localOff * 0.35
            else
                olReliable.spawnOffset = localOff
            end
        end
        if dt > 0.3 then return end
        local clampedDt = math.clamp(dt, 0.025, 0.3)
        if olReliable.calibratedDelay then
            olReliable.calibratedDelay = olReliable.calibratedDelay * 0.7 + clampedDt * 0.3
        else
            olReliable.calibratedDelay = clampedDt
        end
        olReliable.lastShotAt = 0
        if not olReliable.calLogged then
            olReliable.calLogged = true
            local off = olReliable.spawnOffset or Vector3.zero
            Log.info(string.format("ol_reliable calibrated offset=(%.2f,%.2f,%.2f) delay=%.0fms",
                off.X, off.Y, off.Z, olReliable.calibratedDelay * 1000))
        end
    end)
end
local function hasOlReliableEquipped()
    local char = LP.Character
    local playerData = LP:FindFirstChild("Data")
    local skillsFolder = playerData and playerData:FindFirstChild("Skills")
    local hasSkill, slotInUse, blockingInUse = false, false, false
    if skillsFolder then
        for _, child in ipairs(skillsFolder:GetChildren()) do
            local okVal, val = pcall(function() return child.Value end)
            if okVal and val == "Ol' Reliable" then
                hasSkill = true
                if child:GetAttribute("InUse") == true then slotInUse = true end
            elseif child:GetAttribute("InUse") == true and okVal and OL_RELIABLE_BLOCKING_SKILLS[val] then
                blockingInUse = true
            end
        end
    end
    local standVal = playerData and playerData:FindFirstChild("Stand")
    local standOverride = playerData and playerData:FindFirstChild("StandOverride")
    local hasRevolver = char ~= nil and (char:FindFirstChild("Revolver") ~= nil or char:FindFirstChild("RingoStuff") ~= nil)
    local isMandom = hasRevolver
        or (char and char:GetAttribute("StandAltName") == "Mandom")
        or (standOverride and standOverride:IsA("StringValue") and standOverride.Value == "Mandom")
        or (standVal and standVal:IsA("StringValue") and standVal.Value == "Mandom")
    return hasSkill or isMandom, slotInUse, blockingInUse
end
local function hasSixPistolsEquipped()
    local char = LP.Character
    if not char then return false end
    -- GunConfig RigName / AmmoAttribute (0402.lua:184,200); Data.Stand value from the Players tree.
    if char:FindFirstChild("Six Pistols Equipment") or char:GetAttribute("SixPistolsAmmo") ~= nil then return true end
    local playerData = LP:FindFirstChild("Data")
    local standVal = playerData and playerData:FindFirstChild("Stand")
    return standVal ~= nil and standVal:IsA("StringValue") and standVal.Value == "Six Pistols"
end
local function sixPistolsMode() return CFG.SixPistolsAim == true and hasSixPistolsEquipped() end
local function isOlReliableActive()
    if M.closed or not aimEnabled() then return false end
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not char or not hum or hum.Health <= 0 then return false end
    if char:GetAttribute("Stunned") == true or char:GetAttribute("PassedOut") == true then return false end
    -- Six Pistols: every cursor-aimed move (M1, Bullet Control, Crossfire, Bullet Ride, Rapid Fire)
    -- reads the same Utility aim seam (0412.lua:4507-4537 SixPistolsDrawn branch).
    if sixPistolsMode() then return true end
    if not CFG.OlReliableAim then return false end
    local equipped, slotInUse, blockingInUse = hasOlReliableEquipped()
    if not equipped then return false end
    if slotInUse then return true end
    if blockingInUse then return false end
    local playerData = LP:FindFirstChild("Data")
    local skillActive = playerData and playerData:FindFirstChild("SkillActive")
    if skillActive and skillActive:IsA("BoolValue") and skillActive.Value == true then return true end
    -- Server ProjectileAim / CombatReturn "Aim" pulls can land after SkillActive drops
    -- (0949.lua:1872-1873,37600-37625); keep the last burst aimed through its flight.
    return os.clock() <= math.max(olReliable.graceUntil, olReliable.burstUntil or 0)
end
local function olReliableLOSClear(origin, goal, targetModel, ignoreList)
    local delta = goal - origin
    if delta.Magnitude <= 0.5 then return true end
    local ok, clear = pcall(function()
        local filter = table.clone(ignoreList)
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.IgnoreWater = true
        params.FilterDescendantsInstances = filter
        for _ = 1, 10 do
            local hit = workspace:Raycast(origin, delta, params)
            if not hit then return true end
            local inst = hit.Instance
            if targetModel and inst:IsDescendantOf(targetModel) then return true end
            local skip = false
            if inst:IsA("BasePart") then
                if inst.Transparency >= 0.85 or inst.CanCollide == false or inst.CanQuery == false then
                    skip = true
                elseif inst:FindFirstAncestorOfClass("Accessory") then
                    skip = true
                end
            end
            if skip then
                table.insert(filter, inst)
                params.FilterDescendantsInstances = filter
            else
                return (hit.Position - origin).Magnitude >= delta.Magnitude - 1.25
            end
        end
        return false
    end)
    return not ok or clear
end
local function olReliablePing()
    local ok, val = pcall(function() return LP:GetNetworkPing() end)
    if ok and Core.number(val, 0, 0.25) and val > 0 then return val end
    return nil
end
local function olReliableTargetParts(model, headFirst)
    local parts, seen = {}, {}
    -- Six Pistols rounds deal x1.5 on headshots (0370.lua:9298-9299,88), so try Head first.
    for _, name in ipairs(headFirst and {"Head", "Torso", "UpperTorso", "HumanoidRootPart"} or {"Torso", "UpperTorso", "HumanoidRootPart", "Head"}) do
        local p = model:FindFirstChild(name)
        if p and p:IsA("BasePart") and not seen[p] then
            seen[p] = true
            table.insert(parts, p)
        end
    end
    return parts
end
local function selectOlReliableTarget(camera, isShot)
    local char = LP.Character
    local cam = camera or workspace.CurrentCamera
    if not char or not cam then return nil end
    local now = os.clock()
    -- One solution per frame: getFilteredMouseHit, getAimRay (streaming packet) and
    -- getClosestMouse inside one native fire must agree on target and direction.
    -- Shots always solve fresh; follow-up non-shot reads in the same frame reuse it.
    if not isShot and olReliable.cache and olReliable.cacheCam == cam and (now - olReliable.cacheAt) < 0.012 then
        local c = olReliable.cache
        return c[1], c[2], c[3], c[4], c[5], c[6]
    end
    local world = workspace:FindFirstChild("Game")
    local gamePlayers = world and world:FindFirstChild("Players")
    local gameNPCs = CFG.OlReliableNPCs and world and world:FindFirstChild("NPCs") or nil
    if not gamePlayers and not gameNPCs then return nil end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    local muzzlePart = char:FindFirstChild("Right Arm") or char:FindFirstChild("Head") or hrp
    if not muzzlePart then return nil end
    local six = sixPistolsMode()
    local aimRange = six and Core.SIX_RANGE or Core.REVOLVER_RANGE
    local muzzlePos
    if six then
        muzzlePos = muzzlePart.Position
    else
        muzzlePos = (hrp and olReliable.spawnOffset) and hrp.CFrame:PointToWorldSpace(olReliable.spawnOffset) or muzzlePart.Position
    end
    local camPos = cam.CFrame.Position
    if isShot and hrp and (now - olReliable.lastShotAt) > 0.20 then
        olReliable.lastShotAt = now
        olReliable.lastShotHrpCF = hrp.CFrame
    end
    local cursorPos
    if UIS.MouseBehavior == Enum.MouseBehavior.LockCenter then
        cursorPos = cam.ViewportSize * 0.5
    else
        cursorPos = UIS:GetMouseLocation()
    end
    local playerChars = nil
    if not CFG.OlReliableNPCs then
        playerChars = {}
        for _, p in ipairs(Players:GetPlayers()) do
            if p.Character then playerChars[p.Character] = true end
        end
    end
    local effects = world:FindFirstChild("Effects")
    local stands = world:FindFirstChild("Stands")
    local losIgnore = {char}
    local serverIgnore = {char}
    if effects then
        table.insert(losIgnore, effects)
        table.insert(serverIgnore, effects)
    end
    if stands then table.insert(losIgnore, stands) end
    local ownStandVal = stands and stands:FindFirstChild(LP.Name)
    if ownStandVal and ownStandVal:IsA("ObjectValue") and ownStandVal.Value then
        table.insert(serverIgnore, ownStandVal.Value)
    end
    local util = olReliable.utility
    local canTrack = util and rawget(util, "canTrackTarget")
    local bestModel, bestPart, bestHum, bestScreen, bestWorld
    local fallModel, fallPart, fallHum, fallScreen, fallWorld
    local seenModels = {}
    local candInfo = {}
    local containers = {}
    if gamePlayers then table.insert(containers, gamePlayers) end
    if gameNPCs then table.insert(containers, gameNPCs) end
    for _, folder in ipairs(containers) do
        for _, model in ipairs(folder:GetChildren()) do
            if not seenModels[model] and model ~= char and model.Name ~= LP.Name and model:IsA("Model")
                and (not playerChars or playerChars[model])
                and model:GetAttribute("TurkeyMount") ~= true
                and model:GetAttribute("CombatLifeEnded") ~= true
                and model:GetAttribute("_NPCDeathFinalized") ~= true then
                seenModels[model] = true
                local hum = model:FindFirstChildOfClass("Humanoid")
                local parts = hum and hum.Health > 0 and olReliableTargetParts(model, six) or nil
                if hum and parts and #parts > 0 then
                    local primaryPart = parts[1]
                    local track = olReliable.velTrack[model]
                    if not track then
                        olReliable.velTrack[model] = {part = primaryPart, pos = primaryPart.Position, at = now, smooth = primaryPart.AssemblyLinearVelocity,
                            hist = {{pos = primaryPart.Position, at = now}}}
                    else
                        track.part = primaryPart
                        local dt = now - track.at
                        if dt >= 0.01 then
                            track.smooth = Core.blendVelocity(primaryPart.AssemblyLinearVelocity, track.pos, primaryPart.Position, dt, track.smooth)
                            track.pos, track.at = primaryPart.Position, now
                        end
                    end
                    local allowed = true
                    if type(canTrack) == "function" then
                        local okTrack, tracked = pcall(canTrack, util, char, model)
                        if okTrack and tracked == false then allowed = false end
                    end
                    if allowed then
                        local chosenPart, chosenDist = nil, nil
                        for _, p in ipairs(parts) do
                            local d = (p.Position - muzzlePos).Magnitude
                            if d <= aimRange then
                                if not CFG.OlReliableLOS or olReliableLOSClear(muzzlePos, p.Position, model, losIgnore) then
                                    chosenPart, chosenDist = p, d
                                    break
                                end
                            end
                        end
                        if chosenPart and chosenDist then
                            local sp, onScreen = cam:WorldToViewportPoint(chosenPart.Position)
                            local screenDist = (onScreen and sp.Z > 0) and (Vector2.new(sp.X, sp.Y) - cursorPos).Magnitude or 9999
                            candInfo[model] = {chosenPart, hum, screenDist, chosenDist,
                                onScreen and sp.Z > 0 and screenDist <= CFG.OlReliableFOV}
                            if onScreen and sp.Z > 0 and screenDist <= CFG.OlReliableFOV then
                                if bestScreen == nil or screenDist < bestScreen - 0.5
                                    or (math.abs(screenDist - bestScreen) <= 0.5 and chosenDist < bestWorld) then
                                    bestModel, bestPart, bestHum, bestScreen, bestWorld = model, chosenPart, hum, screenDist, chosenDist
                                end
                            elseif CFG.OlReliableAnyAngle then
                                if fallWorld == nil or chosenDist < fallWorld then
                                    fallModel, fallPart, fallHum, fallScreen, fallWorld = model, chosenPart, hum, screenDist, chosenDist
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    local bestInFov = bestModel ~= nil
    if not bestModel and fallModel then
        bestModel, bestPart, bestHum, bestScreen, bestWorld = fallModel, fallPart, fallHum, fallScreen, fallWorld
    end
    -- Sticky lock: keep the last shot's target through a burst unless a FOV target is
    -- clearly closer to the cursor (60px), so 6-8 shots do not split between targets.
    local sticky = olReliable.stickyModel
    local stickyInfo = sticky and candInfo[sticky]
    local usedSticky = false
    if stickyInfo and sticky ~= bestModel and (now - olReliable.stickyAt) <= 0.75
        and (stickyInfo[5] or (not bestInFov and CFG.OlReliableAnyAngle))
        and (not bestInFov or not stickyInfo[5] or stickyInfo[3] <= (bestScreen or 0) + 60) then
        bestModel, bestPart, bestHum, bestScreen, bestWorld = sticky, stickyInfo[1], stickyInfo[2], stickyInfo[3], stickyInfo[4]
        bestInFov = stickyInfo[5] == true
        usedSticky = true
    end
    if not bestModel or not bestPart then
        olReliable.lastTarget, olReliable.lastDist, olReliable.lastAimPoint, olReliable.lastLeadMs = nil, nil, nil, 0
        if isShot and olReliable.shotLogs < 40 then
            olReliable.shotLogs += 1
            Log.info(six and "six_pistols shot no_target (none valid in 150st/LOS/FOV)" or "ol_reliable shot no_target (none valid in 125st/LOS/FOV)")
        end
        return nil
    end
    local track = olReliable.velTrack[bestModel]
    local vel = Core.leadVelocity((track and track.smooth) or bestPart.AssemblyLinearVelocity,
        track and Core.windowVelocity(track.hist, now))
    -- Calibrated click->visible delay ranged 25..250ms between sessions (2026-11-29 logs), so it
    -- only refines the ping model within +-40ms instead of replacing it.
    local ping = olReliablePing()
    local extraLatency = ping and math.clamp(ping * 1.5 + 0.04, 0.04, 0.3) or 0.08
    if olReliable.calibratedDelay then
        extraLatency = math.clamp(olReliable.calibratedDelay, extraLatency - 0.04, extraLatency + 0.04)
    end
    -- Outcome-tuned: hit/miss of past moving-target shots scales the latency horizon.
    -- predictRevolverAim treats latency > 0.35 as invalid, so clamp below it.
    extraLatency = math.clamp(extraLatency * (olReliable.leadScale or 1), 0.02, 0.34)
    local airborne = bestHum ~= nil and bestHum.FloorMaterial == Enum.Material.Air
    local gravity = Core.number(workspace.Gravity, 1, 500) and workspace.Gravity or 196.2
    local predict = six and Core.predictLinearAim or Core.predictRevolverAim
    local aimPoint, totalT = predict(muzzlePos, bestPart.Position, vel, CFG.OlReliableLead, six and (ping or 0.08) or extraLatency, airborne, gravity)
    if CFG.OlReliableLOS and aimPoint ~= bestPart.Position and not olReliableLOSClear(muzzlePos, aimPoint, bestModel, losIgnore) then
        local halfAim = bestPart.Position + (aimPoint - bestPart.Position) * 0.5
        aimPoint = olReliableLOSClear(muzzlePos, halfAim, bestModel, losIgnore) and halfAim or bestPart.Position
    end
    local rawDelta = aimPoint - camPos
    local rayDir = rawDelta.Magnitude > 0.001 and rawDelta.Unit or nil
    if rayDir and (aimPoint - muzzlePos).Magnitude > 0.5 then
        local function castEnd(origin, dir, extraIgnore)
            local okCast, pos = pcall(function()
                local filter = table.clone(serverIgnore)
                if extraIgnore then table.insert(filter, extraIgnore) end
                local params = RaycastParams.new()
                params.FilterType = Enum.RaycastFilterType.Exclude
                params.IgnoreWater = true
                params.FilterDescendantsInstances = filter
                for _ = 1, 10 do
                    local hit = workspace:Raycast(origin, dir * 1000, params)
                    if not hit then return origin + dir * 1000 end
                    if hit.Instance:IsA("BasePart") and hit.Instance.Transparency >= 1 then
                        table.insert(filter, hit.Instance)
                        params.FilterDescendantsInstances = filter
                    else
                        return hit.Position
                    end
                end
                return origin + dir * 1000
            end)
            return okCast and pos or (origin + dir * 1000)
        end
        local bulletDir = (aimPoint - muzzlePos).Unit
        local candidatesDir = {rayDir}
        local farPoint = castEnd(muzzlePos, bulletDir, bestModel)
        local compDelta = farPoint - camPos
        if compDelta.Magnitude > 0.001 then table.insert(candidatesDir, compDelta.Unit) end
        local surfPoint = castEnd(muzzlePos, bulletDir, nil)
        local surfDelta = surfPoint - camPos
        if surfDelta.Magnitude > 0.001 then table.insert(candidatesDir, surfDelta.Unit) end
        local bestDir, bestScore = rayDir, math.huge
        for _, candDir in ipairs(candidatesDir) do
            local hitNil = castEnd(camPos, candDir, nil)
            local hitNoModel = castEnd(camPos, candDir, bestModel)
            local score = Core.rayMissDistance(muzzlePos, hitNil, aimPoint)
                + 0.25 * Core.rayMissDistance(muzzlePos, hitNoModel, aimPoint)
            if score + 0.01 < bestScore then
                bestScore, bestDir = score, candDir
            end
        end
        rayDir = bestDir
    end
    olReliable.lastTarget = bestModel.Name
    olReliable.lastDist = bestWorld
    olReliable.lastAimPoint = aimPoint
    olReliable.lastLeadMs = math.floor((totalT or 0) * 1000 + 0.5)
    olReliable.cache = {aimPoint, bestModel, bestScreen, bestWorld, camPos, rayDir}
    olReliable.cacheAt, olReliable.cacheCam, olReliable.cacheShot = now, cam, isShot == true
    if isShot then
        olReliable.burstUntil = now + 0.6
        -- One outcome probe per real shot (server pulls repeat within ~50ms).
        if bestHum and now - (olReliable.lastProbeAt or 0) > 0.08 then
            olReliable.lastProbeAt = now
            table.insert(olReliable.probes, {hum = bestHum, hp = bestHum.Health, due = now + (totalT or 0.3) + 0.35,
                moving = vel.Magnitude >= 3, scale = olReliable.leadScale})
            if #olReliable.probes > 24 then table.remove(olReliable.probes, 1) end
        end
        olReliable.stickyModel, olReliable.stickyAt = bestModel, now
        if olReliable.shotLogs < 150 and now - (olReliable.lastShotLogAt or 0) > 0.05 then
            olReliable.shotLogs += 1
            olReliable.lastShotLogAt = now
            Log.info(string.format((six and "six_pistols" or "ol_reliable") .. " shot target=%s part=%s dist=%.0f lead=%dms speed=%.1f %s%s",
                bestModel.Name, bestPart.Name, bestWorld or 0, olReliable.lastLeadMs, vel.Magnitude,
                bestInFov and "fov" or "closest", usedSticky and " sticky" or ""))
        end
    end
    return aimPoint, bestModel, bestScreen, bestWorld, camPos, rayDir
end
local function sampleOlReliableVelocity()
    local now = os.clock()
    for model, track in pairs(olReliable.velTrack) do
        local part = track.part
        if not part or not part.Parent or not model.Parent then
            olReliable.velTrack[model] = nil
        else
            local dt = now - track.at
            if dt >= 0.01 then
                track.smooth = Core.blendVelocity(part.AssemblyLinearVelocity, track.pos, part.Position, dt, track.smooth)
                track.pos, track.at = part.Position, now
                local hist = track.hist
                if hist then
                    table.insert(hist, {pos = part.Position, at = now})
                    while #hist > 2 and now - hist[1].at > 0.4 do table.remove(hist, 1) end
                end
            end
        end
    end
end
local function olReliableOutcomes()
    local now = os.clock()
    local i = 1
    while i <= #olReliable.probes do
        local pr = olReliable.probes[i]
        if now >= pr.due then
            table.remove(olReliable.probes, i)
            local hp = pr.hum and pr.hum.Parent and pr.hum.Health
            if hp then
                local hit = hp < pr.hp - 0.5
                olReliable.totalN += 1
                if hit then olReliable.totalHit += 1 end
                if pr.moving then
                    local w = olReliable.win
                    w.n += 1
                    if hit then w.hit += 1 end
                    if w.n >= 6 then
                        local rate = w.hit / w.n
                        local old = olReliable.leadScale
                        olReliable.leadScale, olReliable.leadDir = Core.leadScaleStep(old, olReliable.leadDir, rate, olReliable.prevRate)
                        olReliable.prevRate = rate
                        Log.info(string.format("ol_reliable moving hit rate %d/%d scale %.2f -> %.2f (total %d/%d)",
                            w.hit, w.n, old, olReliable.leadScale, olReliable.totalHit, olReliable.totalN))
                        w.n, w.hit = 0, 0
                    end
                else
                    olReliable.stillN += 1
                    if hit then olReliable.stillHit += 1 end
                end
            end
        else
            i += 1
        end
    end
end
local function updateOlReliableRing()
    if M.closed or not aimEnabled() then
        if olReliable.ring then pcall(function() olReliable.ring.Visible = false end) end
        if olReliable.dot then pcall(function() olReliable.dot.Visible = false end) end
        return
    end
    if hasOlReliableEquipped() or sixPistolsMode() then
        selectOlReliableTarget(workspace.CurrentCamera, false)
    else
        olReliable.lastTarget, olReliable.lastDist, olReliable.lastAimPoint, olReliable.lastLeadMs = nil, nil, nil, 0
    end
    if not CFG.OlReliableShowFOV then
        if olReliable.ring then pcall(function() olReliable.ring.Visible = false end) end
        if olReliable.dot then pcall(function() olReliable.dot.Visible = false end) end
        return
    end
    if not olReliable.ring then
        if type(Drawing) ~= "table" or type(Drawing.new) ~= "function" then return end
        local ok, circle = pcall(Drawing.new, "Circle")
        if not ok or not circle then return end
        pcall(function()
            circle.Thickness = 1.5; circle.NumSides = 48; circle.Filled = false
            circle.Transparency = 0.7; circle.Color = Color3.fromRGB(255, 215, 110)
        end)
        olReliable.ring = circle
    end
    if not olReliable.dot and type(Drawing) == "table" and type(Drawing.new) == "function" then
        local okDot, dot = pcall(Drawing.new, "Circle")
        if okDot and dot then
            pcall(function()
                dot.Radius = 4; dot.NumSides = 16; dot.Filled = true
                dot.Transparency = 0.9; dot.Color = Color3.fromRGB(80, 255, 130); dot.Visible = false
            end)
            olReliable.dot = dot
        end
    end
    pcall(function()
        local cam = workspace.CurrentCamera
        local pos
        if UIS.MouseBehavior == Enum.MouseBehavior.LockCenter and cam then
            pos = cam.ViewportSize * 0.5
        else
            pos = UIS:GetMouseLocation()
        end
        local activeLock = isOlReliableActive() and olReliable.lastTarget ~= nil
        olReliable.ring.Color = activeLock and Color3.fromRGB(80, 255, 130) or Color3.fromRGB(255, 215, 110)
        olReliable.ring.Position = pos
        olReliable.ring.Radius = CFG.OlReliableFOV
        olReliable.ring.Visible = true
        if olReliable.dot then
            local aimPt = olReliable.lastAimPoint
            if cam and typeof(aimPt) == "Vector3" then
                local sp, onScreen = cam:WorldToViewportPoint(aimPt)
                if onScreen and sp.Z > 0 then
                    olReliable.dot.Position = Vector2.new(sp.X, sp.Y)
                    olReliable.dot.Color = activeLock and Color3.fromRGB(80, 255, 130) or Color3.fromRGB(255, 215, 110)
                    olReliable.dot.Visible = true
                else
                    olReliable.dot.Visible = false
                end
            else
                olReliable.dot.Visible = false
            end
        end
    end)
end
local function olReliableApply(enabled)
    if not enabled then
        if not Core.releaseOlReliableAim(olReliable.lease) then
            Log.err("Ol' Reliable aim restore blocked: native Utility became read-only")
        end
        unbindOlReliableTelemetry()
        olReliable.lastTarget, olReliable.lastDist, olReliable.lastAimPoint, olReliable.lastLeadMs = nil, nil, nil, 0
        olReliable.cacheAt, olReliable.cacheShot, olReliable.cache = 0, false, nil
        olReliable.lastShotAt, olReliable.lastShotHrpCF = 0, nil
        olReliable.stickyModel, olReliable.stickyAt, olReliable.burstUntil = nil, 0, 0
        table.clear(olReliable.velTrack); table.clear(olReliable.probes)
        olReliable.status = "Ol' Reliable silent aim OFF"
        destroyOlReliableRing()
        return
    end
    bindOlReliableTelemetry()
    if olReliable.utility then
        local bound = Core.bindOlReliableAim(olReliable.utility, olReliable.lease, isOlReliableActive, selectOlReliableTarget)
        olReliable.status = bound
            and "Armed for Mandom Ol' Reliable (125st, Sine-In + latency lead) | live unverified"
            or "Unsupported/replaced native Utility aim methods"
        updateOlReliableRing()
        return
    end
    if olReliable.loading then return end
    local mods = RS:FindFirstChild("Modules")
    local object = mods and mods:FindFirstChild("Utility")
    if not object or not object:IsA("ModuleScript") then
        olReliable.status = "Native ReplicatedStorage.Modules.Utility unavailable"
        return
    end
    olReliable.loading = true
    olReliable.status = "Binding native Utility aim adapter..."
    task.spawn(function()
        local ok, value = pcall(require, object)
        olReliable.loading = false
        if M.closed or not aimEnabled() then return end
        if ok and type(value) == "table" and getmetatable(value) == nil then
            olReliable.utility = value
            local bound = Core.bindOlReliableAim(value, olReliable.lease, isOlReliableActive, selectOlReliableTarget)
            olReliable.status = bound
                and "Armed for Mandom Ol' Reliable (125st, Sine-In + latency lead) | live unverified"
                or "Unsupported native Utility aim methods"
            updateOlReliableRing()
        else
            olReliable.status = "Unsupported native Utility module"
        end
    end)
end
local function blockKeyHeld()
    local controls = controller and rawget(controller, "Controls")
    local key = type(controls) == "table" and controls.Block
    if typeof(key) ~= "EnumItem" then return false end
    local ok, held = pcall(function()
        if key.EnumType == Enum.KeyCode then return UIS:IsKeyDown(key) end
        if key.EnumType == Enum.UserInputType then return UIS:IsMouseButtonPressed(key) end
        return false
    end)
    return ok and held == true
end
local function blockOutcome()
    local hp0, info = blockState.pressHp, blockState.pressInfo
    blockState.pressHp, blockState.pressInfo = nil, nil
    if not hp0 then return end
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return end
    local lost = hp0 - hum.Health
    if lost > 0.5 then blockState.hits += 1 else blockState.clean += 1 end
    if blockState.logs < 120 then
        blockState.logs += 1
        Log.info(string.format("auto_block result %s hp_lost=%.1f %s", lost > 0.5 and "HIT" or "clean", math.max(lost, 0), info or ""))
    end
end
local function blockRelease(reason)
    blockState.pressAt, blockState.releaseAt = nil, 0
    if not blockState.owned then return end
    blockState.owned = false
    blockOutcome()
    -- The player took over the block key: their native InputEnded owns the release.
    if blockKeyHeld() then return end
    local c = controller
    if c and type(c.blockStop) == "function" then
        local ok = pcall(c.blockStop, c, true)
        if not ok then Log.err("auto_block native release failed (" .. tostring(reason) .. ")") end
    end
end
local function blockPressNative(remainingMs)
    local c = controller
    if not c or controllerCharacter ~= LP.Character or type(c.blockPress) ~= "function" or type(c.blockStop) ~= "function" then
        blockState.status = "Waiting for native PlayerController block methods"
        return
    end
    local okStates, states = pcall(c.getStates, c)
    if not okStates or type(states) ~= "table" then return end
    -- Native or player block already active: never take ownership of it.
    if states.HoldingBlock or states.Blocking then blockState.busy += 1; return end
    local ok = pcall(c.blockPress, c, nil)
    local _, after = pcall(c.getStates, c)
    if ok and type(after) == "table" and (after.HoldingBlock or after.Blocking) then
        blockState.owned = true
        blockState.blocks += 1
        local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
        blockState.pressHp = hum and hum.Health or nil
        blockState.pressInfo = string.format("mode=%s attacker=%s contact_in=%dms ping=%dms",
            CFG.PerfectBlock and "perfect" or "hold", tostring(blockState.lastSwing), remainingMs or -1,
            math.floor((olReliablePing() or 0) * 1000 + 0.5))
    else
        -- Native gates refused (swinging, stunned, dashing, repress cooldown, skill lock).
        blockState.rejected += 1
        if blockState.logs < 120 then
            blockState.logs += 1
            local why = {}
            for _, k in ipairs({"Swinging", "Stunned", "ParryStun", "Dashing", "BlockCooldown", "CombatDisabled", "Piloting"}) do
                if type(after) == "table" and after[k] then table.insert(why, k) end
            end
            Log.info("auto_block rejected by native gates: " .. (#why > 0 and table.concat(why, ",") or "unknown")
                .. " attacker=" .. tostring(blockState.lastSwing))
        end
    end
end
local function onMeleeSync(kind, payload)
    if kind ~= "Start" or M.closed or not (CFG.AutoBlock or CFG.PerfectBlock) or type(payload) ~= "table" then return end
    local char = LP.Character
    local myRoot = char and char:FindFirstChild("HumanoidRootPart")
    local actor, body = payload.Actor, payload.Body
    if not myRoot or typeof(actor) ~= "Instance" then return end
    if actor == char or actor:IsDescendantOf(char) or body == char then return end
    blockState.seen += 1
    local src = (typeof(body) == "Instance" and body:IsA("Model")) and body or actor
    local root = src:FindFirstChild("HumanoidRootPart") or (actor:IsA("Model") and actor:FindFirstChild("HumanoidRootPart"))
    if not root or not root:IsA("BasePart") then return end
    if not Core.blockThreat(myRoot.Position, root.Position, root.CFrame.LookVector, CFG.AutoBlockRange) then
        blockState.outOfRange += 1
        return
    end
    local now = os.clock()
    local ping = olReliablePing() or 0.05
    local remaining = Core.meleeRemaining(payload.Contact, payload.Elapsed)
    local delay = Core.blockPressDelay(remaining, ping, CFG.ParryLeadMs / 1000, CFG.PerfectBlock)
    local contactAt = now + math.max(remaining - ping, 0)
    blockState.lastSwing = src.Name
    blockState.lastThreatAt = now
    blockState.pressAt = math.min(blockState.pressAt or math.huge, now + delay)
    blockState.releaseAt = math.max(blockState.releaseAt, contactAt + 0.3)
    blockState.pressRemainingMs = math.floor(remaining * 1000 + 0.5)
end
-- Coverage beyond ServerMeleeAnimSync: skills/barrages/stand M1s replicate as ordinary
-- Animator tracks. Action-priority tracks on a nearby facing enemy count as a threat with
-- unknown contact: press now, hold for the clip (max 1s).
local animConns = setmetatable({}, {__mode = "k"})
local ACTION_PRIORITY = {}
for _, name in ipairs({"Action", "Action2", "Action3", "Action4"}) do
    local ok, item = pcall(function() return Enum.AnimationPriority[name] end)
    if ok and item then ACTION_PRIORITY[item] = true end
end
local function threatRoot(model)
    local root = model and model:FindFirstChild("HumanoidRootPart")
    return root and root:IsA("BasePart") and root or nil
end
local function onEnemyAnim(owner, track)
    if M.closed or not (CFG.AutoBlock or CFG.PerfectBlock) or not CFG.BlockAnims then return end
    if typeof(track) ~= "Instance" or not track:IsA("AnimationTrack") then return end
    local okPri, pri = pcall(function() return track.Priority end)
    if not okPri or not ACTION_PRIORITY[pri] then return end
    local char = LP.Character
    local myRoot = char and char:FindFirstChild("HumanoidRootPart")
    local root = threatRoot(owner)
    if not myRoot or not root then return end
    if not Core.blockThreat(myRoot.Position, root.Position, root.CFrame.LookVector, CFG.AutoBlockRange) then return end
    local now = os.clock()
    local len = math.clamp(tonumber(track.Length) or 0.6, 0.3, 1)
    blockState.animSeen = (blockState.animSeen or 0) + 1
    blockState.lastSwing = owner.Name
    blockState.lastThreatAt = now
    blockState.pressAt = math.min(blockState.pressAt or math.huge, now)
    blockState.releaseAt = math.max(blockState.releaseAt, now + len + 0.15)
    blockState.pressRemainingMs = -1
end
local function bindEnemyAnims()
    local world = workspace:FindFirstChild("Game")
    local folders = {world and world:FindFirstChild("Players"), world and world:FindFirstChild("Stands")}
    for _, folder in ipairs(folders) do
        if folder then
            for _, model in ipairs(folder:GetChildren()) do
                local target = model:IsA("ObjectValue") and model.Value or model
                if typeof(target) == "Instance" and target:IsA("Model") and target ~= LP.Character
                    and model.Name ~= LP.Name and not animConns[target] then
                    local hum = target:FindFirstChildOfClass("Humanoid") or target:FindFirstChildWhichIsA("AnimationController")
                    local animator = hum and hum:FindFirstChildOfClass("Animator")
                    if animator then
                        -- Stand models attack for their owner; range/facing use the stand's own root.
                        animConns[target] = animator.AnimationPlayed:Connect(function(track) onEnemyAnim(target, track) end)
                    end
                end
            end
        end
    end
end
local function unbindEnemyAnims()
    for model, conn in pairs(animConns) do pcall(function() conn:Disconnect() end); animConns[model] = nil end
end
-- Guard: hold block while a hostile player is close and facing you, except after your own input.
local function guardThreat()
    local char = LP.Character
    local myRoot = char and char:FindFirstChild("HumanoidRootPart")
    local world = workspace:FindFirstChild("Game")
    local players = world and world:FindFirstChild("Players")
    if not myRoot or not players then return nil end
    local guardRange = math.min(CFG.AutoBlockRange, 10)
    for _, model in ipairs(players:GetChildren()) do
        if model ~= char and model:IsA("Model") and Players:GetPlayerFromCharacter(model) then
            local hum = model:FindFirstChildOfClass("Humanoid")
            local root = threatRoot(model)
            if hum and hum.Health > 0 and root and Core.blockThreat(myRoot.Position, root.Position, root.CFrame.LookVector, guardRange) then
                return model
            end
        end
    end
    return nil
end
local function bindDamageWatch()
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum or blockState.dmgHum == hum then return end
    if blockState.dmgConn then pcall(function() blockState.dmgConn:Disconnect() end) end
    blockState.dmgHum, blockState.dmgHp = hum, hum.Health
    blockState.dmgConn = hum.HealthChanged:Connect(function(hp)
        local prev = blockState.dmgHp or hp
        blockState.dmgHp = hp
        local lost = prev - hp
        if lost <= 0.5 or blockState.owned or M.closed then return end
        blockState.unblocked = (blockState.unblocked or 0) + 1
        if blockState.logs < 120 then
            blockState.logs += 1
            local since = blockState.lastThreatAt and (os.clock() - blockState.lastThreatAt) or -1
            Log.info(string.format("auto_block unblocked hp_lost=%.1f last_threat=%s %.2fs ago (none seen if >1s)",
                lost, tostring(blockState.lastSwing), since))
        end
    end)
end
local function blockApply(enabled)
    if not enabled then
        unbindEnemyAnims()
        if blockState.dmgConn then pcall(function() blockState.dmgConn:Disconnect() end) end
        blockState.dmgConn, blockState.dmgHum = nil, nil
        blockRelease("off")
        if blockState.conn then pcall(function() blockState.conn:Disconnect() end) end
        blockState.conn, blockState.remote = nil, nil
        blockState.status = "Auto block OFF"
        return
    end
    resolveController()
    local mods = RS:FindFirstChild("Modules")
    local sync = mods and mods:FindFirstChild("ServerMeleeAnimSync")
    local remote = sync and sync:FindFirstChild("Remote")
    if not remote or not remote:IsA("RemoteEvent") then
        blockState.status = "Native ServerMeleeAnimSync remote unavailable; no block input"
        return
    end
    bindDamageWatch()
    if CFG.BlockAnims then bindEnemyAnims() else unbindEnemyAnims() end
    if blockState.remote ~= remote then
        if blockState.conn then pcall(function() blockState.conn:Disconnect() end) end
        blockState.remote = remote
        blockState.conn = remote.OnClientEvent:Connect(onMeleeSync)
    end
    if workspace:GetAttribute("ServerMeleeAnimSync") == false then
        blockState.status = "Server melee sync disabled on this server; swings are not announced"
    else
        blockState.status = string.format("Armed (%s, %dst) | live unverified", CFG.PerfectBlock and "perfect block" or "hold block", CFG.AutoBlockRange)
    end
end
local function blockStep()
    if not (CFG.AutoBlock or CFG.PerfectBlock) then return end
    local now = os.clock()
    if CFG.BlockGuard and now >= (blockState.guardPausedUntil or 0) then
        local g = guardThreat()
        if g then
            blockState.lastSwing = g.Name
            if not blockState.owned and not blockState.pressAt then blockState.pressAt = now; blockState.pressRemainingMs = -2 end
            blockState.releaseAt = math.max(blockState.releaseAt, now + 0.2)
        end
    end
    if blockState.pressAt and now >= blockState.pressAt then
        blockState.pressAt = nil
        if now < blockState.releaseAt then blockPressNative(blockState.pressRemainingMs) end
    end
    if blockState.owned and not blockState.pressAt and now >= blockState.releaseAt then blockRelease("done") end
end
local function resolveAutomation()
    if adaptersLoading or (not CFG.AutoEscape and not CFG.MeteorPickup) then return end
    local scripts = LP:FindFirstChild("PlayerScripts")
    local core = scripts and scripts:FindFirstChild("Core")
    if not core then return end
    adaptersLoading = true
    task.spawn(function()
        for _, pair in ipairs({{"QTE", CFG.AutoEscape}, {"WorldEvents", CFG.MeteorPickup}}) do
            local object = pair[2] and core:FindFirstChild(pair[1])
            if object and object:IsA("ModuleScript") then
                local ok, value = pcall(require, object)
                if M.closed then adaptersLoading = false; return end
                if ok and type(value) == "table" then
                    if pair[1] == "QTE" then nativeQte = value else nativeEvents = value end
                end
            end
        end
        adaptersLoading = false
    end)
end
local function stopPickup()
    local prompt = holdingPrompt
    holdingPrompt, holdEnds, holdCharacter = nil, nil, nil
    if prompt then pcall(function() prompt:InputHoldEnd() end) end
end
local function resetEscape()
    escapeSession, escapeIndex, escapeMissed = nil, nil, false
end
local function nativeButtonReady(gui, button)
    if not windowFocused or not gui or not gui:IsA("ScreenGui") or not gui.Enabled
        or not button or not button:IsA("GuiButton") or not button.Active then return false end
    local object = button
    while object and object ~= gui do
        if object:IsA("GuiObject") and not object.Visible then return false end
        if object:IsA("CanvasGroup") and object.GroupTransparency >= 1 then return false end
        object = object.Parent
    end
    return object == gui
end
-- Native NPC controls (capture 2026-11-15T15:57:34Z): 0137:652-688,790-805,
-- 1416-1762,3163-3383,3412-3627; GuiNavigation Activated: 0275:185-228.
-- The native callback owns turn/queue/waiting/time-stop gates and request data.
-- Only a count reaches the opponent fan (0137:2121-2130,1269-1300); no heap hooks.
function nativeInput.fishStep()
    if not CFG.AutoFish then return end
    local function status(message) fish.status = nativeInput.status("fish", message) end
    if fish.finished then status("Native match ended; starting/wagering remains manual"); return end
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not windowFocused or UIS:GetFocusedTextBox() or not hum or hum.Health <= 0 or fish.paused then
        status("Paused: focus, typing, native pause or character unavailable"); return
    end
    if type(firesignal) ~= "function" then
        CFG.AutoFish = false; status("Native signal input unavailable; auto play disarmed"); return
    end
    local gui = LP.PlayerGui:FindFirstChild("DarbyGoFish")
    local stage = gui and gui:FindFirstChild("Stage")
    local board = stage and stage:FindFirstChild("Board")
    local leave = stage and stage:FindFirstChild("LeaveTable")
    local result = stage and stage:FindFirstChild("Result")
    if not gui or not gui.Enabled or not board or not board.Visible then
        fish.gui, fish.submitted = nil, nil
        status("Open a native NPC Go Fish match; no autoqueue or wagers"); return
    end
    -- Native LeaveTable is visible exactly for PvP (0137:resetBoard). Never act there.
    if not leave or leave.Visible ~= false or not result or result.Visible then
        status("PvP or result screen excluded; no input"); return
    end
    if fish.gui ~= gui then
        fish.gui, fish.submitted = gui, nil
        if not fish.active then
            local logFrame = board:FindFirstChild("Log")
            local lines = {}
            for i = 1, 5 do
                local line = logFrame and logFrame:FindFirstChild("Line" .. i)
                lines[i] = line and line.Text or ""
            end
            Core.seedFish(fish.known, lines)
        end
    end
    local handFrame = board:FindFirstChild("Hand")
    local stacks = handFrame and handFrame:FindFirstChild("Stacks")
    local pile = board:FindFirstChild("Pile")
    local plate = board:FindFirstChild("PilePlate")
    local countLabel = plate and plate:FindFirstChild("PileCount")
    local pileCount = countLabel and tonumber(countLabel.Text:match("^(%d+) LEFT$"))
    if countLabel and countLabel.Text == "PILE EMPTY" then pileCount = 0 end
    if not stacks or not Core.number(pileCount, 0, 32) then status("Waiting for native card layout"); return end
    local choices, signature = {}, {}
    for _, symbol in ipairs(Core.symbols) do
        local button = stacks:FindFirstChild(symbol)
        local badge = button and button:FindFirstChild("Badge")
        local label = badge and badge:FindFirstChild("Count")
        local held = label and tonumber(label.Text:match("^x([1-4])$")) or 0
        signature[#signature + 1] = tostring(held)
        if held > 0 and nativeButtonReady(gui, button) and button.Interactable ~= false then choices[symbol] = held end
    end
    local symbol, confirmed = Core.chooseFish(choices, fish.known)
    local draw = nativeButtonReady(gui, pile) and pile.Interactable ~= false
    if (not draw and not symbol) or (draw and symbol) then status("Waiting for native turn / animations"); return end
    local action = draw and "Draw" or "Card"
    local stamp = action .. ":" .. table.concat(signature, ",") .. ":" .. tostring(pileCount)
    if fish.submitted == stamp then return end -- No timeout-based retry or invented acknowledgement.
    fish.submitted = stamp
    local target, owner = draw and pile or stacks:FindFirstChild(symbol), fish
    status("Attempt native " .. (draw and "Draw" or ("card " .. symbol .. (confirmed and " [public match]" or " [largest eligible set; uncertain]"))) .. "; awaiting native change")
    nativeInput.activate(target, "AutoFish", function()
        local current = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
        local allowed = fish == owner and windowFocused and not UIS:GetFocusedTextBox() and current and current.Health > 0
            and not fish.paused and LP.PlayerGui:FindFirstChild("DarbyGoFish") == gui
            and leave.Visible == false and not result.Visible and nativeButtonReady(gui, target) and target.Interactable ~= false
        if not allowed and fish == owner and fish.submitted == stamp then fish.submitted = nil end
        return allowed
    end)
end
-- Rohan: fresh 0011:433-442,1199-1264,1345-1349,1545-1561,
-- 1612-1640,1681-1756,1836-1899. Copy public DrawingOpen.Strokes geometry:
-- rendered RefLine offsets are rounded pixels and cannot recover exact vertices.
-- Use real mouse inputs, never direct DrawingStroke/Submit or command sigils.
function nativeInput.traceStep()
    if not CFG.AutoTrace then return end
    local function stop(reason)
        nativeInput.traceBlockedToken = LP:GetAttribute("RohanDrawingToken")
        nativeInput.stopTrace(reason .. "; armed for a fresh contest", false)
    end
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not windowFocused or UIS:GetFocusedTextBox() or not hum or hum.Health <= 0 then
        if nativeInput.traceState then stop("Focus/typing/character changed") end
        return
    end
    if not nativeInput.traceCapable() then stop("Native mouse/signal input unavailable"); return end
    local gui = LP.PlayerGui:FindFirstChild("HeavensDoorBook")
    local root = gui and gui:FindFirstChild("Root")
    local panel = root and root:FindFirstChild("DrawingContest")
    local writer = panel and panel:FindFirstChild("Writer")
    local board = writer and writer:FindFirstChild("DrawCanvas")
    local canvas = board and board:FindFirstChild("InkArea")
    local clock = panel and panel:FindFirstChild("Clock")
    local submit = panel and panel:FindFirstChild("SubmitDrawing")
    local token = LP:GetAttribute("RohanDrawingToken")
    local visible = gui and gui.Enabled and canvas and canvas.Active and token ~= nil
    local ancestor = canvas
    while visible and ancestor and ancestor ~= gui do
        if ancestor:IsA("GuiObject") and not ancestor.Visible then visible = false end
        if ancestor:IsA("CanvasGroup") and ancestor.GroupTransparency >= 1 then visible = false end
        ancestor = ancestor.Parent
    end
    visible = visible and ancestor == gui
    local state = nativeInput.traceState
    if not visible or not nativeButtonReady(gui, submit) then
        if state then stop("Native contest hidden/closed") end
        return
    end
    if state and (state.panel ~= panel or state.token ~= token or state.closed) then stop("Native contest changed/closed"); return end
    if state and state.finished then return end
    local remaining = clock and tonumber(clock.Text:match("^(%d+%.%d)s$"))
    if not remaining then
        if state then stop("Native drawing phase changed") end
        return -- Preparing / START IN / judging are not playable.
    end
    if remaining <= 0 then stop("Native timer ended; no forced submit"); return end
    if not state then
        if nativeInput.traceBlockedToken == token then return end
        if UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then return end
        for _, child in ipairs(canvas:GetChildren()) do
            if child.Name == "InkLine" or child.Name == "DoneLine" then stop("Existing ink; arm before a fresh contest"); return end
        end
        local reference = nativeInput.traceReference
        if not reference or reference.token ~= token then
            nativeInput.traceStatus = nativeInput.status("trace", "Reference packet not observed; arm before a fresh contest")
            return
        end
        if canvas.AbsoluteSize.X < 1 or canvas.AbsoluteSize.Y < 1 then return end
        state = {panel = panel, token = token, strokes = reference.strokes, stroke = 1, point = 1, phase = "move",
            position = canvas.AbsolutePosition, size = canvas.AbsoluteSize}
        nativeInput.traceState = state
    end
    if state.position ~= canvas.AbsolutePosition or state.size ~= canvas.AbsoluteSize then stop("Canvas moved/resized"); return end
    if UIS.MouseBehavior ~= Enum.MouseBehavior.Default then stop("Native cursor locked; no cursor-lock override"); return end
    if state.phase == "ack" then
        local ack = state.ack
        if not ack then
            if os.clock() - state.sentAt > 3 then stop("Stroke acknowledgement not observed; no blind retry") end
            return
        end
        if not ack.accepted or not Core.number(ack.nextIndex, state.stroke + 1, state.stroke + 1) then stop("Stroke rejected/out of sequence"); return end
        state.stroke, state.point, state.phase, state.ack = state.stroke + 1, 1, "move", nil
    end
    if state.stroke > #state.strokes then
        state.finished = true
        nativeInput.traceStatus = nativeInput.status("trace", "All strokes acknowledged; attempting native Submit, outcome unverified")
        nativeInput.activate(submit, "AutoTrace", function()
            return nativeInput.traceState == state and LP:GetAttribute("RohanDrawingToken") == state.token
                and nativeButtonReady(gui, submit) and windowFocused and not UIS:GetFocusedTextBox()
                and LP.Character == char and hum.Health > 0
        end)
        return
    end
    local point = state.strokes[state.stroke][state.point]
    local target = state.position + Vector2.new(point[1] * state.size.X, point[2] * state.size.Y)
    if state.phase == "move" then
        if state.point == 1 and UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then return end
        local delta = target - UIS:GetMouseLocation()
        if not pcall(mousemoverel, delta.X, delta.Y) then stop("Native cursor move failed"); return end
        state.phase, state.movedAt = "settle", os.clock()
        return
    end
    if os.clock() - state.movedAt < 0.02 then return end
    if (UIS:GetMouseLocation() - target).Magnitude > 1.25 then stop("Cursor feedback mismatch; no blind input"); return end
    if state.point == 1 then
        if UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then stop("Another mouse press owns the canvas"); return end
        nativeInput.pen = {release = mouse1release}
        if not pcall(mouse1press) then stop("Native pen press failed"); return end
        nativeInput.traceStatus = nativeInput.status("trace", "Tracing native stroke " .. state.stroke .. "/" .. #state.strokes)
    elseif state.point == #state.strokes[state.stroke] then
        state.phase, state.sentAt = "ack", os.clock()
        nativeInput.releasePen() -- Native finishDrawing/u19 samples and sends.
        return
    end
    state.point, state.phase = state.point + 1, "move"
end
local function autoEscapeStep()
    if not CFG.AutoEscape then return end
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not windowFocused or not hum or hum.Health <= 0 or UIS:GetFocusedTextBox() then return end
    if type(nativeQte) ~= "table" or type(nativeQte.GetSession) ~= "function" then
        escapeStatus = nativeInput.status("escape", "Waiting for native QTE module"); return
    end
    -- GetSession falls through to other subgame requires when no grab exists
    -- (0132:1232-1234). Do not call that code while the native UI is absent.
    local gui = LP.PlayerGui:FindFirstChild("QTE")
    if not gui or not gui.Enabled then
        escapeStatus = nativeInput.status("escape", "Armed; waiting for a supported grab / key-sequence QTE")
        return
    end
    local ok, session = pcall(nativeQte.GetSession, nativeQte)
    if not ok then
        escapeStatus = nativeInput.status("escape", "Native QTE state unavailable; still armed")
        return
    end
    if M.closed or not CFG.AutoEscape then return end
    local index = Core.escapeIndex(session)
    if not index then escapeStatus = nativeInput.status("escape", "Waiting for a supported grab / key-sequence QTE"); return end
    if session == escapeSession and index == escapeIndex and not escapeMissed then
        escapeStatus = "Waiting for native progress acknowledgement"; return
    end
    -- Retiring layers fade alongside the current one. Pick the newest SessionLayer epoch.
    local layerNow, epoch = nil, -1
    for _, child in ipairs(gui:GetChildren()) do
        local number = tonumber(child.Name:match("^SessionLayer_(%d+)$"))
        if number and number > epoch and child.Visible then layerNow, epoch = child, number end
    end
    local button = layerNow and layerNow:FindFirstChild("QTEButton_" .. index)
    if not nativeButtonReady(gui, button) or not button:IsA("TextButton") then return end
    -- Prefer the exact native button; keyboard fallback uses only its native
    -- default/TokenInfo binding, never a token guessed from display text.
    if type(firesignal) == "function" then
        escapeSession, escapeIndex, escapeMissed = session, index, false
        nativeInput.activate(button, "AutoEscape")
    else
        local ok, reason = nativeInput.pulse(Core.escapeKey(session, index), "AutoEscape")
        if not ok then escapeStatus = nativeInput.status("escape", reason); return end
        escapeSession, escapeIndex, escapeMissed = session, index, false
    end
    escapeStatus = nativeInput.status("escape", "Submitted native escape prompt " .. index .. " / " .. #session.Sequence)
end
local function meteorSite(position)
    local active = nativeEvents and rawget(nativeEvents, "Active")
    if type(active) ~= "table" or getmetatable(active) ~= nil then return false end
    for _, event in next, active do
        local meteors = type(event) == "table" and rawget(event, "Meteors")
        if type(meteors) == "table" and getmetatable(meteors) == nil then
            for _, meteor in next, meteors do
                local state = type(meteor) == "table" and rawget(meteor, "State")
                if type(state) == "table" and (state.Id == "Meteor" or tostring(state.Id):match("^RainMeteor%d+$"))
                    and state.Phase == "Loot" and typeof(state.Position) == "Vector3"
                    and (position - state.Position).Magnitude <= 48 then return true end
            end
        end
    end
    return false
end
local function pickupEligible(prompt, root)
    if not shownPrompts[prompt] or not prompt.Parent or not prompt.Enabled or not prompt:IsDescendantOf(workspace)
        or prompt:GetAttribute("WorldEventDrop") ~= true or prompt.ObjectText ~= "Arrow Part"
        or not Core.number(prompt.MaxActivationDistance, 0, 100) or not Core.number(prompt.HoldDuration, 0, 30) then return false end
    local parent = prompt.Parent
    local part = parent:IsA("Attachment") and parent.Parent or anchor(parent)
    local position = parent:IsA("Attachment") and parent.WorldPosition or (part and part.Position)
    return position and (position - root.Position).Magnitude <= prompt.MaxActivationDistance and meteorSite(position)
end
local function meteorPickupStep()
    if not CFG.MeteorPickup then stopPickup(); return end
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not windowFocused or not hum or hum.Health <= 0 or not root or UIS:GetFocusedTextBox()
        or LP:GetAttribute("QTEInputLocked") or LP:GetAttribute("DialogueInputLocked")
        or char:GetAttribute("Stunned") or char:GetAttribute("TimeStopped") then stopPickup(); return end
    if holdingPrompt then
        if holdCharacter ~= char or not pickupEligible(holdingPrompt, root) then stopPickup(); return end
        if os.clock() >= holdEnds then stopPickup(); pickupStatus = "Held native pickup; waiting for world removal" end
        return
    end
    pickupStatus = nativeEvents and "Waiting for nearby shown meteor Arrow Part prompts" or "Waiting for native meteor state"
    for prompt in pairs(shownPrompts) do
        if not prompt.Parent then shownPrompts[prompt] = nil
        elseif not attemptedPrompts[prompt] and pickupEligible(prompt, root) then
            attemptedPrompts[prompt] = true -- One native attempt per streamed prompt; no retry spam.
            holdingPrompt, holdCharacter = prompt, char
            holdEnds = os.clock() + prompt.HoldDuration
            prompt:InputHoldBegin()
            pickupStatus = "Holding nearby meteor pickup for native " .. prompt.HoldDuration .. "s"
            return
        end
    end
end
local function gardenReceive(action, payload)
    if type(payload) ~= "table" then return end
    if action == "GrowingStart" then
        nativeInput.release("AutoGarden")
        gardenState = {token = payload.Token, model = payload.Model, phase = payload.Phase,
            version = payload.Version, paused = payload.Paused == true, harvested = false, replanted = false}
    elseif gardenState and payload.Token == gardenState.token then
        local state = gardenState
        -- Match native Update's >= version gate (0112:2820); retain no payloads.
        if payload.Version ~= nil and (not Core.number(payload.Version, 0, 1e12)
            or (type(state.version) == "number" and payload.Version < state.version)) then return end
        if action == "GrowingClosed" then nativeInput.release("AutoGarden"); gardenState = nil
        elseif action == "GrowingUpdate" then
            state.phase, state.version, state.paused = payload.Phase, payload.Version, payload.Paused == true
        elseif action == "GrowingComplete" then
            nativeInput.release("AutoGarden")
            state.phase = "Complete"
            state.offer = type(payload.Again) == "table" and type(payload.Again.Crop) == "string"
        end
    end
end
function nativeInput.bindGarden()
    local remotes = RS:FindFirstChild("Remotes")
    local remote = remotes and remotes:FindFirstChild("Gardening")
    if nativeInput.gardenRemote == remote then return end
    if nativeInput.gardenConnection then nativeInput.gardenConnection:Disconnect() end
    nativeInput.gardenRemote, nativeInput.gardenConnection = remote, nil
    gardenState = nil
    if remote and remote:IsA("RemoteEvent") then nativeInput.gardenConnection = connect(remote.OnClientEvent, gardenReceive) end
end
local function autoGardenStep()
    if not CFG.AutoGarden then return end
    local state, char = gardenState, LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not windowFocused or not hum or hum.Health <= 0 or UIS:GetFocusedTextBox() then
        nativeInput.release("AutoGarden"); gardenStatus = nativeInput.status("garden", "Paused: focus, typing or character unavailable"); return
    end
    if not state then gardenStatus = nativeInput.status("garden", "Open your pot; waiting for a fresh native session"); return end
    if state.paused then nativeInput.release("AutoGarden"); gardenStatus = nativeInput.status("garden", "Native pot interaction paused"); return end
    if not state or typeof(state.model) ~= "Instance" or not state.model:IsDescendantOf(workspace)
        or state.model:GetAttribute("OwnerUserId") ~= LP.UserId then return end
    local gui = LP.PlayerGui:FindFirstChild("GrowingInterface")
    local presentation = gui and gui.Enabled and gui:FindFirstChild("Presentation")
    local footer = presentation and presentation:FindFirstChild("Footer")
    if not footer then return end
    if state.phase == "Clip" and type(firesignal) == "function" then
        local button = footer:FindFirstChild("AutoHarvest")
        if state.harvested then return end
        if nativeButtonReady(gui, button) then
            state.harvested = true
            nativeInput.activate(button, "AutoGarden")
            gardenStatus = nativeInput.status("garden", "Submitted native ClipAll; awaiting completion")
        end
        return
    end
    local button = footer:FindFirstChild("Action")
    if not nativeButtonReady(gui, button) then return end
    if state.phase == "Complete" then
        if not CFG.GardenReplant or not state.offer or state.replanted then return end
        local label = button:FindFirstChild("Label")
        if not label or not label.Text:lower():find("plant again", 1, true) then return end
        local ok, reason = nativeInput.pulse("Space", "AutoGarden")
        if not ok then gardenStatus = nativeInput.status("garden", reason); return end
        state.replanted = true
        gardenStatus = nativeInput.status("garden", "Accepted native Plant again offer; uses owned seeds")
        return
    end
    if state.phase ~= "Pour" and state.phase ~= "Cover" and state.phase ~= "Clip" then
        gardenStatus = nativeInput.status("garden", "Waiting for a supported native pot phase"); return
    end
    -- Native Space: tapPour for dirt/seed, selectedIndex for Cover/Clip.
    -- Native code owns targeting, prediction, timing, retries and all remote data.
    -- One press per acknowledged version/phase: duplicate/stale packets never
    -- fabricate progress, restart pouring or spam the same mound.
    local stamp = state.phase .. ":" .. tostring(state.version)
    if state.submitted == stamp then return end
    local ok, reason = nativeInput.pulse("Space", "AutoGarden")
    if not ok then gardenStatus = nativeInput.status("garden", reason); return end
    state.submitted = stamp
    gardenStatus = nativeInput.status("garden", "Submitted native " .. state.phase .. " action; awaiting acknowledgement")
end
local function movementStatus()
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not hum or not root then return "Waiting for character" end
    local velocity = root.AssemblyLinearVelocity
    local horizontal = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
    return string.format("WalkSpeed %.1f | horizontal %.1f studs/s", hum.WalkSpeed, horizontal) .. observedStates(char)
end
local function panic()
    for _, key in ipairs({"Players", "NPCs", "Turkeys", "Drops", "SpawnedItems", "QuestLocator", "CustomWalkSpeed", "TimeStopMove", "FullSpeed", "MeleeFace", "OlReliableAim", "AutoBlock", "PerfectBlock", "NoDashRecovery", "LightNoSlow", "HeavyNoSlow", "CardCounter", "AutoFish", "AutoTrace", "RunBackwards", "AutoEscape", "MeteorPickup", "AutoGarden", "GardenReplant"}) do CFG[key] = false end
    nativeInput.stopTrace("Tracing OFF (panic)", false)
    nativeInput.release(); resetEscape(); stopPickup(); escapeStatus = "Auto Escape OFF"; pickupStatus = "Meteor pickup OFF"
    gardenState = nil; gardenStatus = "Auto Garden OFF"
    if questGui then questGui.Enabled = false end
    walkSpeedApply(false); olReliableApply(false); blockApply(false); tsMoveApply(false); meleeFaceApply(false)
    runApply(false); dashApply(false); lightApply(false); heavyApply(false); clearMarkers(); resetFish(); saveConfig()
end
function M.destroy()
    if M.closed then return end
    -- Flush chosen settings before runtime cleanup; never save cleanup defaults.
    if Shell then Shell.W.flush() end
    configOwner.flush(); configOwner.close()
    M.closed = true; M.ready = false
    for _, c in ipairs(conns) do c:Disconnect() end
    nativeInput.stopTrace("Tracing unloaded", true)
    nativeInput.traceReference = nil
    nativeInput.release(); stopPickup(); resetEscape(); gardenState = nil; shownPrompts = {}; nativeQte = nil; nativeEvents = nil
    blockApply(false); tsMoveApply(false); meleeFaceApply(false)
    walkSpeedApply(false); olReliableApply(false); olReliable.utility = nil; olReliable.graceUntil = 0
    olReliable.spawnOffset = nil; olReliable.calibratedDelay = nil; olReliable.calLogged = false
    runApply(false)
    if not Core.releaseDash(dashLease) then Log.err("Dash adapter restore blocked: native controller became read-only") end
    controller = nil; controllerCharacter = nil
    if Core.restore(owned) + Core.restore(dashCooldownOwned, "DashCooldown") > 0 then Log.err("Dash restore blocked: native data became read-only") end
    if Core.restore(lightOwned, "LightWalkFraction") > 0 then Log.err("Light-attack restore blocked: native profile became read-only") end
    heavyRestore()
    clearMarkers(); candidates = {}; resetFish()
    if questAnchor then questAnchor:Destroy() end
    if layer then layer:Destroy() end
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end
local function boot()
    local scripts = LP:FindFirstChild("PlayerScripts")
    local core = scripts and scripts:FindFirstChild("Core")
    local remotes = RS:FindFirstChild("Remotes")
    availability.AutoEscape = core ~= nil and core:FindFirstChild("QTE") ~= nil
    availability.MeteorPickup = core ~= nil and core:FindFirstChild("WorldEvents") ~= nil
    availability.AutoGarden = remotes ~= nil and remotes:FindFirstChild("Gardening") ~= nil
    availability.GardenReplant = availability.AutoGarden
    layer = Instance.new("Folder"); layer.Name = "StandOutAwareness"; layer.Parent = game:GetService("CoreGui")
    questAnchor = Instance.new("Part"); questAnchor.Name = "R3ST_StandOut_Objective"
    questAnchor.Size = Vector3.new(0.1, 0.1, 0.1); questAnchor.Transparency = 1
    questAnchor.Anchored = true; questAnchor.CanCollide = false; questAnchor.CanTouch = false; questAnchor.CanQuery = false
    questAnchor.Parent = workspace
    questGui = Instance.new("BillboardGui"); questGui.Name = "StandOutObjective"; questGui.Adornee = questAnchor
    questGui.Size = UDim2.fromOffset(280, 54); questGui.Enabled = false; questGui.Parent = layer
    questLabel = Instance.new("TextLabel"); questLabel.Size = UDim2.fromScale(1, 1); questLabel.BackgroundTransparency = 1
    questLabel.TextStrokeTransparency = 0.25; questLabel.TextColor3 = Color3.fromRGB(255, 230, 115)
    questLabel.Font = Enum.Font.BuilderSans; questLabel.Parent = questGui
    Shell = Kit.moduleShell({id = "stand-out", title = "STAND OUT", version = BUILD_VERSION,
        subtitle = "Awareness, combat helpers and local movement", gameId = 8172250815, placeId = 128828638194450,
        tabs = {"World", "Move", "Tools", "Setup"}, keep = {layer}, cfg = CFG,
        save = saveConfig, live = live, conns = conns, onUnload = function() task.spawn(M.destroy) end,
        onSettings = function() Shell.show("Setup") end})
    local W = Shell.W
    local function toggle(page, label, key, desc)
        W.toggle(page, {label = label, key = key, desc = desc,
            ready = function()
                -- Recheck streamed adapters: a missing object at boot is not permanent.
                local ps = LP:FindFirstChild("PlayerScripts")
                local nativeCore = ps and ps:FindFirstChild("Core")
                local nativeRemotes = RS:FindFirstChild("Remotes")
                if key == "CustomWalkSpeed" then
                    local playerData = LP:FindFirstChild("Data")
                    local defaultSpeed = playerData and playerData:FindFirstChild("DefaultSpeed")
                    if not defaultSpeed or not (defaultSpeed:IsA("NumberValue") or defaultSpeed:IsA("IntValue")) then
                        return false, "Native LocalPlayer.Data.DefaultSpeed unavailable"
                    end
                end
                if key == "OlReliableAim" or key == "SixPistolsAim" then
                    local mods = RS:FindFirstChild("Modules")
                    local utilMod = mods and mods:FindFirstChild("Utility")
                    if not utilMod or not utilMod:IsA("ModuleScript") then
                        return false, "Native ReplicatedStorage.Modules.Utility unavailable"
                    end
                end
                if key == "AutoBlock" or key == "PerfectBlock" then
                    local mods = RS:FindFirstChild("Modules")
                    local sync = mods and mods:FindFirstChild("ServerMeleeAnimSync")
                    if not sync or not sync:FindFirstChild("Remote") then return false, "Native ServerMeleeAnimSync remote unavailable" end
                    local characterCore = LP.Character and LP.Character:FindFirstChild("Core")
                    local nativeController = characterCore and characterCore:FindFirstChild("PlayerController")
                    if not nativeController or not nativeController:IsA("ModuleScript") then return false, "Native PlayerController unavailable" end
                end
                if key == "NoDashRecovery" or key == "HeavyNoSlow" then
                    local mods = RS:FindFirstChild("Modules")
                    local weapons = mods and mods:FindFirstChild("Weapons")
                    if not weapons or not weapons:IsA("ModuleScript") then return false, "Native Weapons module unavailable" end
                    local characterCore = LP.Character and LP.Character:FindFirstChild("Core")
                    local nativeController = characterCore and characterCore:FindFirstChild("PlayerController")
                    if not nativeController or not nativeController:IsA("ModuleScript") then return false, "Native PlayerController unavailable" end
                end
                if key == "AutoEscape" then availability[key] = nativeCore ~= nil and nativeCore:FindFirstChild("QTE") ~= nil end
                if key == "AutoFish" then availability[key] = nativeRemotes ~= nil and nativeRemotes:FindFirstChild("StandStorage") ~= nil end
                if key == "AutoTrace" then availability[key] = nativeRemotes ~= nil and nativeRemotes:FindFirstChild("Bounty") ~= nil end
                if key == "AutoGarden" or key == "GardenReplant" then availability[key] = nativeRemotes ~= nil and nativeRemotes:FindFirstChild("Gardening") ~= nil end
                if availability[key] == false then
                    return false, nativeInput.status(key, "Native game adapter unavailable; no input will be sent")
                end
                if key == "AutoTrace" and not nativeInput.traceCapable() then
                    return false, nativeInput.status(key, "Native mouse movement/press/release and signal input required")
                end
                if key == "AutoFish" and type(firesignal) ~= "function" then
                    return false, nativeInput.status(key, "Native signal input unavailable; no Go Fish input will be sent")
                end
                if key == "GardenReplant" and not nativeInput.keyboard() then
                    return false, nativeInput.status(key, "Native Space input unavailable (keypress/keyrelease required)")
                end
                if (key == "AutoEscape" or key == "AutoGarden") and type(firesignal) ~= "function" and not nativeInput.keyboard() then
                    return false, nativeInput.status(key, "Native signal and keyboard input unavailable")
                end
                return true
            end, set = function(value)
            CFG[key] = value
            if key == "CustomWalkSpeed" then walkSpeedApply(value) end
            if key == "OlReliableAim" or key == "SixPistolsAim" then olReliableApply(aimEnabled()) end
            if key == "OlReliableShowFOV" then updateOlReliableRing() end
            if key == "TimeStopMove" or key == "FullSpeed" then tsMoveApply(CFG.TimeStopMove or CFG.FullSpeed) end
            if key == "MeleeFace" then meleeFaceApply(value) end
            if key == "AutoBlock" or key == "PerfectBlock" then
                blockApply(CFG.AutoBlock or CFG.PerfectBlock)
                Log.info("automation toggle " .. key .. "=" .. tostring(value))
            end
            if key == "NoDashRecovery" then dashApply(value) end
            if key == "LightNoSlow" then lightApply(value) end
            if key == "HeavyNoSlow" then heavyApply(value) end
            if key == "RunBackwards" then runApply(value) end
            if key == "CardCounter" and not CFG.AutoFish then resetFish() end
            if key == "AutoFish" then
                if value then nativeInput.bindFish(); fish.finished = nil end
                fish.gui, fish.submitted = nil, nil
                fish.status = value and "Auto Go Fish armed this session" or "Auto Go Fish OFF"
            end
            if key == "AutoTrace" then
                if value then nativeInput.bindTrace() end
                nativeInput.stopTrace(value and "Rohan tracing armed; open a fresh contest" or "Rohan tracing OFF", false)
            end
            if key == "AutoEscape" then nativeInput.release(key); resetEscape(); escapeStatus = value and "Auto Escape armed this session" or "Auto Escape OFF" end
            if key == "AutoGarden" then
                nativeInput.release(key)
                if value then nativeInput.bindGarden() end
                gardenStatus = value and "Auto Garden armed this session" or "Auto Garden OFF"
            end
            if key == "GardenReplant" and not value then nativeInput.release("AutoGarden") end
            if key == "AutoEscape" or key == "AutoGarden" or key == "GardenReplant" or key == "AutoFish" or key == "AutoTrace" then
                Log.info("automation toggle " .. key .. "=" .. tostring(value))
            end
            if key == "Turkeys" then
                if value then bindTurkeySpawns() else clearTurkeySpawns() end
            end
            if key == "MeteorPickup" then stopPickup(); pickupStatus = value and "Meteor pickup armed this session" or "Meteor pickup OFF" end
            if value and (key == "AutoEscape" or key == "MeteorPickup") then resolveAutomation() end
            -- State only: the executor-owned heartbeat worker paints safely.
        end})
    end
    local page = Shell.page("World")
    W.section(page, "Streamed entities and loot")
    toggle(page, "Players", "Players", "Names, distance, health and observed state; excludes your character.")
    toggle(page, "NPCs", "NPCs", "Separate native NPC folder; not every NPC is hostile.")
    toggle(page, "Wild turkeys", "Turkeys", "Wild turkeys in Game.Players (variant, size, health; Lucky highlighted gold) plus receive-only TurkeySpawn pings when unstreamed. Excludes tamed mounts and dead turkeys.")
    toggle(page, "Dropped items", "Drops", "Real DroppedItem objects and WorldDrop tags. Unknown item type stays unknown.")
    toggle(page, "Spawned items and event drops", "SpawnedItems", "Only actual streamed items, never empty spawn nodes or ReplicatedStorage assets.")
    W.statusRow(page, function() return M.lastError or (tostring(M.visible) .. " markers | streamed client data only") end)
    W.note(page, "ESP only observes. Optional nearby meteor pickup has its own session-OFF control. No teleport, hidden inventory inspection or full-map streaming claim.")
    local movement = Shell.page("Move")
    W.section(movement, "Local walkspeed (Stand Out native)")
    toggle(movement, "Custom walkspeed", "CustomWalkSpeed", "Updates LocalPlayer.Data.DefaultSpeed so PlayerController applies your walkspeed cleanly across walking, sprinting and respawns while preserving native stun, crouch, time-stop and skill locks. Restores original value on OFF/F8/unload.")
    W.slider(movement, {label = "Walkspeed", key = "MoveSpeed", min = 10, max = 80, step = 1,
        get = function() return CFG.MoveSpeed end,
        set = function(value) CFG.MoveSpeed = value; if CFG.CustomWalkSpeed then walkSpeedApply(true) end end})
    W.statusRow(movement, function() return walkSpeedStatus end)
    W.statusRow(movement, movementStatus)
    W.section(movement, "Native dash, zero client cooldown interval")
    toggle(movement, "Zero-interval dash bypass", "NoDashRecovery", "Remove client global, normal and flashstep cooldown gates on each native dash input. Retire the previous dash through native cleanup before re-entry; no added timer or input spammer. Native injury/stun/skill guards and server validation still apply. Server acceptance unverified.")
    W.statusRow(movement, function() return dashStatus end)
    W.statusRow(movement, function() return nativeInput.dashStatus or "Zero-interval dash bypass OFF" end)
    W.section(movement, "Attack no-slow")
    toggle(movement, "Light-attack no-slow", "LightNoSlow", "Use the native ground-speed fraction of 1 for eligible light attacks. Preserves native stun/time-stop/skill gates. Not heavy, block, hit or ability no-slow; faster/special profiles are skipped. Server effect unverified.")
    W.statusRow(movement, function() return lightStatus end)
    toggle(movement, "Heavy-attack no-slow", "HeavyNoSlow", "Use the native ground-speed getter for eligible heavy windup and recovery profiles. No forced Humanoid speed or input. Preserves faster profiles and native stun, block, hit, skill and movement locks. Refreshes for later swings; server effect unverified.")
    W.statusRow(movement, function() return heavyStatus end)
    W.section(movement, "Run backwards (not autosprint)")
    W.section(movement, "Melee hit help")
    toggle(movement, "Face target on M1 / M2", "MeleeFace", "When you press M1 or M2 with an enemy player/NPC within 12 studs, turns your character toward them (leading their movement by your ping) for 0.4s so the server's front hitbox covers them. Rotation only; never moves you.")
    W.statusRow(movement, function() return meleeFace.status .. " | turns " .. meleeFace.turns end)
    W.section(movement, "Full speed")
    toggle(movement, "Full speed during moves and hits", "FullSpeed", "Every frame, if a skill, attack, block or hit-stun lowered your WalkSpeed, raises it back to the speed you had just before (walk or sprint, at least your base). Never lowers speed. Ragdoll, seats, anchoring and a few native Move(0)/Controls:Disable() stops stay native. Server tolerance is unverified.")
    W.section(movement, "Time stop")
    toggle(movement, "Move in time stop", "TimeStopMove", "While you are time-stopped (TimeStopped / TimeScale 0, not immune), keeps Humanoid WalkSpeed and JumpPower at your normal values. Skills and attacks stay natively locked. Cannot help if the server anchors you; the server may rubber-band you.")
    W.statusRow(movement, function() return tsMove.status end)
    toggle(movement, "Run backwards", "RunBackwards", "Supplies native held-sprint intent only while moving backward relative to your character. No forward autorun or WalkSpeed writes. Native stun/skill/seat gates stay; camouflaged sprint is excluded.")
    W.statusRow(movement, function() return runStatus end)
    W.note(movement, "ClientPositionReporter transmits native CFrame/velocity; server movement tolerances for high WalkSpeed values are unverified. No active stamina consumer or fall-damage bypass was found.")
    local aim = Shell.page("Tools")
    W.section(aim, "Mandom: Ol' Reliable silent aim")
    toggle(aim, "Ol' Reliable silent aim", "OlReliableAim", "Redirects native Utility aim rays and mouse hit only while Mandom's Skill 2 ('Ol' Reliable') is active. Uses RevolverRound Sine-In + ping/windup latency lead (125st range, 0.4s), passive Projectile_* self-calibration, and server-ray parallax optimization while preserving camera origin.")
    toggle(aim, "Lead moving targets", "OlReliableLead", "Predicts horizontal motion, ping/windup delay, and airborne gravity arc over RevolverRound Sine-In travel time.")
    toggle(aim, "Require line of sight", "OlReliableLOS", "Checks multi-part visibility (Torso, HRP, Head) from muzzle, ignores transparent/non-colliding/accessory parts, and steps lead back if occluded.")
    toggle(aim, "Target NPCs / turkeys", "OlReliableNPCs", "Include fightable NPCs in Game.Players and Game.NPCs plus wild turkeys (excludes mounts, teammates and dead targets).")
    toggle(aim, "360° / Closest fallback", "OlReliableAnyAngle", "If no valid target is inside the FOV circle, lock the closest visible target within 125 studs regardless of camera angle.")
    toggle(aim, "Show aim FOV ring", "OlReliableShowFOV", "Draws the silent-aim FOV circle (green when locked & active) plus a lock-point dot on the predicted aim spot.")
    W.slider(aim, {label = "Silent aim FOV", key = "OlReliableFOV", min = 60, max = 1200, step = 10,
        get = function() return CFG.OlReliableFOV end,
        set = function(value) CFG.OlReliableFOV = value; updateOlReliableRing() end})
    W.statusRow(aim, function()
        if not aimEnabled() then return olReliable.status end
        if olReliable.lastTarget and olReliable.lastDist then
            local calTag = olReliable.calibratedDelay and "cal" or "est"
            return string.format("Locked: %s (%.0fst, %dms %s) | hits %d/%d, lead x%.2f | %s", olReliable.lastTarget, olReliable.lastDist,
                olReliable.lastLeadMs or 0, calTag, olReliable.totalHit, olReliable.totalN, olReliable.leadScale, isOlReliableActive() and "ACTIVE" or "STANDBY")
        end
        return olReliable.status
    end)
    W.note(aim, "Only activates while Mandom / Ol' Reliable is equipped and Skill 2 is active. Press 2 then fire M1 normally. Passively self-calibrates muzzle offset and shot delay from your first spawned Projectile_*. Restores native Utility methods on OFF, F8 panic or unload.")
    W.section(aim, "Six Pistols: auto aim (all moves)")
    toggle(aim, "Six Pistols auto aim", "SixPistolsAim", "While Six Pistols is equipped, redirects the native cursor aim for every move: Revolver Shot and Rapid Fire go for the head (x1.5) with linear 0.48s lead; Bullet Control lines, Crossfire Formation and Bullet Ride kicks are placed on the target so the last Pistol's auto-kick (105st) lands. Shares the FOV, lead, LOS and NPC options above.")
    W.note(aim, "Direct revolver range is 45 studs. Past that, place Bullet Control/Crossfire on the target and shoot the first Pistol for up to +105% ricochet damage. Aiming at placed Pistols is not automated: their runtime instances are not in the dump yet.")
    local block = Shell.page("Tools")
    W.section(block, "Auto block / perfect block")
    toggle(block, "Auto block", "AutoBlock", "Holds native block when a nearby attacker's melee swing is announced by the server (ServerMeleeAnimSync), and releases 0.3s after the announced contact. Uses the native PlayerController block path, so stand block skills, stun and cooldown gates still apply. Remembers your choice across injections.")
    toggle(block, "Perfect block timing", "PerfectBlock", "Instead of blocking at once, presses block just before the announced contact (minus 2x ping and the lead below) to land inside the parry window. The server decides parries; timing is unverified live.")
    toggle(block, "Also react to attack animations", "BlockAnims", "Also blocks when a nearby facing enemy (or their stand) starts an action animation: skills, barrages and stand M1s that the server melee sync does not announce. Holds for the clip, up to 1s.")
    toggle(block, "Guard when enemy is close", "BlockGuard", "Holds block whenever an enemy player is within 10 studs and facing you. Your own M1/M2, 1-6, Q, E or R releases it for 0.7s. Beats high ping, but you attack less.")
    W.slider(block, {label = "Block range (studs)", key = "AutoBlockRange", min = 6, max = 30, step = 1,
        get = function() return CFG.AutoBlockRange end, set = function(value) CFG.AutoBlockRange = value end})
    W.slider(block, {label = "Perfect block lead (ms)", key = "ParryLeadMs", min = 0, max = 200, step = 5,
        get = function() return CFG.ParryLeadMs end, set = function(value) CFG.ParryLeadMs = value end})
    W.statusRow(block, function()
        if not (CFG.AutoBlock or CFG.PerfectBlock) then return blockState.status end
        return string.format("%s | swings %d, anims %d | blocks %d (clean %d, hit %d), refused %d, unblocked %d%s", blockState.status,
            blockState.seen, blockState.animSeen or 0, blockState.blocks, blockState.clean, blockState.hits, blockState.rejected, blockState.unblocked or 0,
            blockState.owned and " | BLOCKING" or "")
    end)
    W.note(block, "Covers server-synced melee swings only (M1/heavy). Projectiles, grabs and unannounced skills are not detected. If you hold your block key, the native release stays yours.")
    local escape = Shell.page("Tools")
    W.section(escape, "Native grab escape sequences")
    toggle(escape, "Auto Escape", "AutoEscape", "Stay armed while idle; activate the exact native QTE button when a supported grab appears, then wait for acknowledged progress. Boots OFF each injection. No guessed keys or forged success.")
    W.statusRow(escape, function() return escapeStatus end)
    W.note(escape, "Supports the shared key-sequence QTE, including Rohan traps. Arm wrestling, karaoke, lockpicking, breathing and other separate modes are excluded. Server-effective success remains unverified; not a universal perfect-escape guarantee.")
    local meteor = Shell.page("Tools")
    W.section(meteor, "Nearby meteor Arrow Parts")
    toggle(meteor, "Auto pickup meteor fragments", "MeteorPickup", "Only shown WorldEventDrop / Arrow Part prompts within native activation range and a known landed meteor site. Holds the native duration. Boots OFF each injection.")
    W.statusRow(meteor, function() return pickupStatus end)
    W.note(meteor, "Walk to the meteor yourself. No teleport, forced streaming, extended range, hold/LOS bypass or fabricated reward calls. One attempt per real prompt. Unknown identity/state means no pickup.")
    local garden = Shell.page("Tools")
    W.section(garden, "Auto Garden — active pot helper")
    toggle(garden, "Auto Garden", "AutoGarden", "Play your open pot's dirt pour, seed drop and cover stages through native Space input; use native Auto harvest. Waits for acknowledged progress. Boots OFF; no purchases or growth edits.")
    toggle(garden, "Accept native Plant again offer", "GardenReplant", "Only with Auto Garden ON, accept the game's replant offer for your completed pot. Consumes your existing seeds; boots OFF. No crop substitution or purchases.")
    W.statusRow(garden, function() return gardenStatus end)
    W.note(garden, "Open an owned pot to start. Dirt / seed / cover use keypress and keyrelease; missing keyboard input is reported, not faked. Replant remains separate opt-in. Move between pots yourself; no whole-farm routing or growth-time bypass.")
    local quest = Shell.page("World")
    W.section(quest, "Follow the game's current objective")
    toggle(quest, "Current objective locator", "QuestLocator", "Reads the same target as the native quest arrow. Adds a labelled world beacon and distance; updates automatically as the native objective changes.")
    W.statusRow(quest, function()
        if not CFG.QuestLocator then return "Objective locator OFF" end
        local position, name = questTarget()
        return position and ("Native target: " .. name) or "No native objective position available"
    end)
    W.note(quest, "Locator only: no autoquest, NPC dialogue, combat, purchases, PvP completion or teleport. A quest arrow does not establish a safe teleport or a universal quest solver.")
    local darby = Shell.page("World")
    W.section(darby, "Go Fish: public card memory")
    toggle(darby, "Card counting advice", "CardCounter", "Remembers publicly revealed NPC holdings and your hand. Advice alone does not play, wager or send requests.")
    toggle(darby, "Auto play NPC Go Fish", "AutoFish", "Play Ask/Draw/Give through enabled native cards/deck. Known public matches first, then largest own set. Can attach mid-match; boots OFF. No wagers, new-match clicks, PvP or guaranteed wins.")
    W.statusRow(darby, function() return CFG.AutoFish and (fish.status or "Waiting for native NPC Go Fish controls") or "Auto Go Fish OFF" end)
    W.statusRow(darby, function()
        if not CFG.CardCounter then return "Counter OFF" end
        return fish.active and Core.advice(fish.view, fish.known) or "Start a native NPC Go Fish match to observe events"
    end)
    W.note(darby, "Four matching cards form a book; first to three books wins. Advice favors known matches, then your largest set. Unknown opponent cards/deck order mean no guaranteed wins.")
    W.note(darby, "The opponent fan contains anonymous backs, not a proven hidden hand. Auto play reads your visible card counts and public events/history; native controls pace each input. Unknown cards/deck order mean best-effort strategy, not perfect play. Complete-match server acceptance remains unverified.")
    local tracing = Shell.page("Tools")
    W.section(tracing, "Rohan: native reference tracing")
    toggle(tracing, "Auto trace Rohan drawing", "AutoTrace", "Stay armed for fresh contests. Trace the visible reference with native mouse strokes and Submit after acknowledgement. Boots OFF. Focus loss releases input; interrupted contests wait for a fresh one without switching OFF. No wagers or forged accuracy.")
    W.statusRow(tracing, function() return CFG.AutoTrace and (nativeInput.traceStatus or "Waiting for Rohan contest") or "Rohan tracing OFF" end)
    W.note(tracing, "Copies the native reference packet, not a fixed picture or rounded lines. Arm before opening, then hide Hub (RightShift) to avoid covering the canvas. Pixel sampling/server judging still apply: no 100% guarantee. Existing ink is never erased. F8 releases the pen; a submitted partial stroke cannot be undone.")
    local settings = Shell.page("Setup")
    W.section(settings, "Awareness preferences")
    toggle(settings, "Through walls", "ThroughWalls", "Label and outline occlusion.")
    toggle(settings, "Show health", "Health", "Only native Humanoid health; unknown health is not invented.")
    toggle(settings, "Observed status", "States", "Replicated boolean states only; not a predicted parry window.")
    for _, spec in ipairs({{"Range", "ESP range", 50, 5000, 50}, {"MaxMarkers", "Marker budget", 10, 100, 10}, {"TextSize", "Label size", 11, 20, 1}}) do
        local key = spec[1]
        W.slider(settings, {label = spec[2], key = key, min = spec[3], max = spec[4], step = spec[5],
            get = function() return CFG[key] end, set = function(value) CFG[key] = value end})
    end
    W.note(settings, "F8 = all features OFF. End = unload and restore owned config. Hiding or changing Hub pages does not stop enabled features.")
    W.button(settings, "Panic OFF", "Disable features and restore owned local weapon data.", function() task.spawn(panic) end)
    nativeInput.bindFish()
    nativeInput.bindTrace()
    bindTurkeySpawns()
    connect(LP.CharacterRemoving, function()
        nativeInput.stopTrace("Character removed; armed for a fresh contest", false)
        nativeInput.release(); releaseRun(); heavyRestore()
        olReliable.graceUntil = 0; olReliable.lastTarget = nil; olReliable.lastDist = nil; olReliable.lastAimPoint = nil; olReliable.lastLeadMs = 0
        olReliable.cacheAt = 0; olReliable.cacheShot = false; olReliable.cache = nil; olReliable.lastShotAt = 0; olReliable.lastShotHrpCF = nil
        olReliable.stickyModel, olReliable.stickyAt, olReliable.burstUntil = nil, 0, 0
        table.clear(olReliable.velTrack)
        -- The dying character's native block state dies with it; drop ownership, send nothing.
        blockState.owned, blockState.pressAt, blockState.releaseAt = false, nil, 0
        if not Core.releaseDash(dashLease) then Log.err("Dash adapter restore blocked: native controller became read-only") end
        controller = nil; controllerCharacter = nil; resetFish(); resetEscape(); stopPickup(); gardenState = nil
    end)
    connect(PPS.PromptShown, function(prompt) shownPrompts[prompt] = true end)
    connect(PPS.PromptHidden, function(prompt)
        shownPrompts[prompt] = nil
        if holdingPrompt == prompt then stopPickup() end
    end)
    nativeInput.bindGarden()
    local qteRemote = remotes and remotes:FindFirstChild("QTE")
    if qteRemote and qteRemote:IsA("RemoteEvent") then
        connect(qteRemote.OnClientEvent, function(action, id, progress)
            -- Match 0132:1294-1308: numeric second arg is legacy progress; End without
            -- a third arg is unscoped. Explicit foreign sessions must not clear our gate.
            local sessionId = type(id) ~= "number" and id or nil
            if action == "End" and progress == nil then sessionId = nil end
            if escapeSession and sessionId ~= nil and tostring(sessionId) ~= tostring(escapeSession.Id) then return end
            if action == "End" then resetEscape()
            elseif action == "Miss" and escapeSession then escapeMissed = true end
        end)
    end
    connect(UIS.WindowFocusReleased, function()
        windowFocused = false; nativeInput.stopTrace("Focus lost; input paused, still armed", false)
        nativeInput.release(); stopPickup(); releaseRun()
    end)
    connect(UIS.WindowFocused, function() windowFocused = true end)
    connect(UIS.InputBegan, function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if CFG.MeleeFace and (input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.MouseButton2) then
            meleeFaceTrigger()
        end
        if CFG.BlockGuard and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.MouseButton2
            or (input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode.Value >= Enum.KeyCode.One.Value and input.KeyCode.Value <= Enum.KeyCode.Six.Value)
            or input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.R or input.KeyCode == Enum.KeyCode.Q) then
            -- Your attack wins: drop the guard and stay out for 0.7s.
            blockState.guardPausedUntil = os.clock() + 0.7
            if blockState.owned then blockRelease("own input") end
        end
        if input.KeyCode == Enum.KeyCode.F8 then
            task.spawn(panic)
        elseif input.KeyCode == Enum.KeyCode.End then
            task.spawn(M.destroy)
        elseif CFG.OlReliableAim and input.KeyCode == Enum.KeyCode.Two and hasOlReliableEquipped() then
            olReliable.graceUntil = os.clock() + 0.6
        elseif aimEnabled() and input.UserInputType == Enum.UserInputType.MouseButton1 and isOlReliableActive() then
            olReliable.cacheAt, olReliable.cacheShot, olReliable.cache = 0, false, nil
            olReliable.lastShotAt = os.clock()
            local char = LP.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            olReliable.lastShotHrpCF = hrp and hrp.CFrame or nil
        end
    end)
    connect(RunService.Heartbeat, function(dt)
        if M.closed then return end
        -- Block timing and aim velocity need frame precision, not the paint budget.
        if CFG.AutoBlock or CFG.PerfectBlock then
            local okBlock = pcall(blockStep)
            if not okBlock then blockRelease("step error"); blockState.status = "Auto block step failed; released" end
        end
        if aimEnabled() and next(olReliable.velTrack) then pcall(sampleOlReliableVelocity) end
        if aimEnabled() and #olReliable.probes > 0 then pcall(olReliableOutcomes) end
        -- Pen motion needs frame pacing, not the 6 Hz awareness paint budget.
        -- At most one bounded executor-owned worker; no signal-thread UI writes.
        if CFG.AutoTrace and not nativeInput.tracePumping then
            nativeInput.tracePumping = true
            task.spawn(function()
                local ok = M.closed or not CFG.AutoTrace or pcall(nativeInput.traceStep)
                nativeInput.tracePumping = false
                if not ok then nativeInput.stopTrace("Native tracing update failed; armed for a fresh contest (payload omitted)", false) end
            end)
        end
        scanAge += dt; paintAge += dt
        if paintAge < 0.15 then return end
        paintAge = 0
        if nativeInput.pumping then return end
        nativeInput.pumping = true
        task.spawn(function()
            if M.closed then nativeInput.pumping = false; return end
            local stage = "scan"
            local ok, failure = pcall(function()
                if scanAge >= 1 then
                    scanAge = 0; scan()
                    if CFG.Turkeys then bindTurkeySpawns() end
                    if CFG.CustomWalkSpeed then walkSpeedApply(true) end
                    if CFG.TimeStopMove or CFG.FullSpeed then tsMoveApply(true) end
                    if CFG.MeleeFace then meleeFaceApply(true) end
                    if aimEnabled() then olReliableApply(true) end
                    if CFG.AutoGarden then nativeInput.bindGarden() end
                    if CFG.AutoFish or CFG.CardCounter then nativeInput.bindFish() end
                    if CFG.AutoTrace then nativeInput.bindTrace() end
                    if CFG.RunBackwards or CFG.HeavyNoSlow or CFG.NoDashRecovery then resolveController() end
                    if CFG.AutoBlock or CFG.PerfectBlock then blockApply(true) end
                    if CFG.NoDashRecovery then nativeInput.bindDash() end
                    if CFG.HeavyNoSlow then heavyApply(true) end
                    if (CFG.AutoEscape and not nativeQte) or (CFG.MeteorPickup and not nativeEvents) then resolveAutomation() end
                end
                stage = "paint"; paint(); updateOlReliableRing()
                stage = "escape"; autoEscapeStep()
                stage = "meteor"; meteorPickupStep()
                stage = "garden"; autoGardenStep()
                stage = "fish"; nativeInput.fishStep()
            end)
            nativeInput.pumping = false
            if not ok then
                M.lastError = "Update failed; Escape/Trace remain armed, other automation disarmed"
                local reason = type(failure) == "string" and failure:find("lacking capability", 1, true)
                    and "restricted_instance_access" or "runtime_error"
                Log.err("automation update failed stage=" .. stage .. " reason=" .. reason .. "; Escape/Trace still armed, other automation disarmed (native payloads omitted)")
                CFG.MeteorPickup = false; CFG.AutoGarden = false; CFG.GardenReplant = false; CFG.AutoFish = false
                nativeInput.stopTrace("Automation update stopped; armed for a fresh contest", false)
                nativeInput.release(); stopPickup(); clearMarkers()
            end
        end)
    end)
    G[GKEY] = M
    scan(); paint(); runApply(CFG.RunBackwards); dashApply(CFG.NoDashRecovery)
    if not M.closed then walkSpeedApply(CFG.CustomWalkSpeed) end
    if not M.closed then olReliableApply(aimEnabled()) end
    if not M.closed then lightApply(CFG.LightNoSlow) end
    if not M.closed then heavyApply(CFG.HeavyNoSlow) end
    if M.closed then return end
    M.ready = true; Shell.ready()
    Log.info("boot " .. BUILD_VERSION .. " resumed players=" .. tostring(CFG.Players) .. " NPCs=" .. tostring(CFG.NPCs) .. " turkeys=" .. tostring(CFG.Turkeys) .. " autoBlock=" .. tostring(CFG.AutoBlock) .. " perfectBlock=" .. tostring(CFG.PerfectBlock) .. " timeStopMove=" .. tostring(CFG.TimeStopMove)
        .. " drops=" .. tostring(CFG.Drops) .. " spawned=" .. tostring(CFG.SpawnedItems) .. " questLocator=" .. tostring(CFG.QuestLocator)
        .. " walkSpeed=" .. tostring(CFG.CustomWalkSpeed) .. "(" .. tostring(CFG.MoveSpeed) .. ") olReliableAim=" .. tostring(CFG.OlReliableAim) .. " sixPistolsAim=" .. tostring(CFG.SixPistolsAim)
        .. " lightNoSlow=" .. tostring(CFG.LightNoSlow) .. " heavyNoSlow=" .. tostring(CFG.HeavyNoSlow) .. " localDash=" .. tostring(CFG.NoDashRecovery)
        .. " autoEscape=false meteorPickup=false autoGarden=false gardenReplant=false autoFish=false autoTrace=false backwards=" .. tostring(CFG.RunBackwards) .. " counter=" .. tostring(CFG.CardCounter))
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed " .. BUILD_VERSION .. ": " .. tostring(err)); M.destroy(); return end
return M
