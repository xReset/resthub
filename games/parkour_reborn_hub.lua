-- PARKOUR Reborn Hub v2027-01-02.6 (2027-01-02)
-- Changelog: 2027-01-02.6 Auto collect sees the whole map first, then collects in order; clears each area at once and leaves before the answer comes.
--   Bag places are kept for all rare loot seen. Loot found far from every known place adds a new place to look at.
-- 2027-01-02.5 Wall Climb Boost trial: every climb boosts by itself, endless climbs no longer pass the checkpoint without one. Perfect rolls stay on in a trial that does not count your moves.
--   A trial has to refuse your moves twice before the switches turn off.
-- 2027-01-02.4 Auto quests runs ability trials along the game's own recorded runs instead of teleporting between checkpoints,
--   does a needed earlier trial first, and takes quests like Leg Day and Learn Powerslide.
-- 2027-01-02.3 Ability trials and their quests can no longer be blocked by these switches: wall kick into wall run
--   counts with Endless moves, the flail jump counts with Perfect timing once you own Afterboost, dropdown works above 48 speed.
--   If a trial still does not count your moves, everything turns off until you leave it. Status says when Max combo holds your speed.
-- 2027-01-02.2 That fix also holds while the game adds its dash speed bonus.
-- 2027-01-02.1 Max speed no longer blocks Dash before you own Afterboost, so Dash Training can be finished.
-- 2026-12-29.4 Use my Grappler really equips it; .3 was refused every time.
-- 2026-12-29.3 Use my Grappler: with any Grappler, Free grapple puts it on, its own key pulls just as
--   strongly, and other players see the gear and the rope.
-- 2026-12-29.1 Lighter on FPS: ESP labels change only when they have to, only the 6 closest players
--   within 400 studs glow, and the movement worker reads its settings ten times a second instead of every frame.
-- 2026-12-27.14 ESP: time trials without your platinum medal, coloured by difficulty.
--   Hide accessory effects: stops particles and other effects on your own accessories.
-- .13 Max combo: standing still never ends the combo. Switch it off and stand still to cash in.
-- .12 Max combo: one switch for speed, moves and timing that also claims new areas in the air and keeps the combo going.
-- .11 Trials stop at the first finish the server does not save, instead of repeating it.
-- .10 Quests tab: Auto quests does every story step it can, and Auto ability trials finishes each trial once.
-- .9 Shops tab: teleport to any shop keeper or character. It learns which ones buy valuables.
-- .8 Auto collect is faster: takes everything in reach at once, and waits only as long as the server needs.
--   Keeps the last 50 bag places for Rare loot, and goes on with gear and unlocks when the bag is full.
-- .7 Auto collect order: gear, permanent unlocks (abilities, transceivers, XP routers), Rare and up while
--   it explores, and Uncommon and Common only once the whole map is seen.
-- .6 Auto collect works while it explores: known gear spots first, then loot and new places in turn.
--   It teleports instead of asking for far areas, because that shows five times as far. Found gear spots are saved.
--   New: Auto craft builds and upgrades gear from your parts, and says what is missing.
-- .5 Auto collect: scans the map, then teleports to loot, rarest first.
-- .4 Loot ESP shows the rarity of items and gifts by colour and name, and marks gear parts and common items.
--   New: unused XP routers, respawn transceivers and ability unlocks.
-- .3 Free grapple uses the real Grappler's rope, sounds, animations and pull physics; swing option.
--   Player and loot ESP over the whole map. Every switch works in races and time trials; pausing there is optional.
--   Perfect timing also makes edge jumps full long jumps, and holding Jump leaps off edges by itself.
-- .2 Worker no longer dies after a game call, and restarts if it stalls. Endless climbs keep rising.
-- .1 Five switches: Max speed, Endless moves, Perfect timing, Better Grappler, Free grapple.
--   Natural speed raises the game's own speed curve. Optimal settings changes the game's saved settings.
-- The game runs its framework inside ReplicatedFirst.GameActor, so the features run there
-- through run_on_actor; this file owns the page, the saved settings and the bridge.
-- "Use my Grappler" sends the game's own equipGear message and sends the Grappler's own rope messages.
-- Rungs 2/5: writes the client's own movement tables and velocity. Prints nothing. Rung 6 only when
-- "Optimal settings" or "Restore my settings" is pressed: the settings menu's own updateSetting call
-- (0318:378, 0508:3672), once per changed setting. Never sent on boot. Auto collect presses the
-- game's own prompts (collectItem, 0492:445) and uses its own teleport (0305:1621). Auto craft makes the
-- crafting menu's own craftItem call (0316:462). Auto quests and Auto ability trials talk,
-- deliver, race and buy through the game's own calls (0327:417, 0468:124-262, 0353:62-80, 0466:612). The server still sees the motion, and the game's own ParkourTelemetry samples speed,
-- moves and gear (0473:1040-1330). Max combo makes the game's own attemptAdvanceCombo call in the air too, at the
-- game's own 0.2 s pace (0499:123-170). Every saved toggle resumes (user, 2026-12-29). That reporting is left untouched, so this is not hidden.
-- Proof, dump 11639495622/2026-12-27T08-35-24Z: speed 0305:1642,1660,3206,4025;
-- ammo 0305:1148,2376; cooldowns 0470:240-293,3521,4689; wall checks 0470:3001,3059,6100-6250;
-- wall boost 0470:3196,6426; game's own auto-roll window 0470:1029, fall damage 0470:1109-1160;
-- grappler 0422:227-275,2358,3100,3383-4130; rope swing 0548:15-80; velocity 0540:83; race mode 0328:237;
-- walk speed curve 0305:1642-1660,3935-4026.
-- Re-inject safe: self-teardown on load; F8 = all OFF; End = unload.
local BUILD_VERSION = "2027-01-02.6"
local EXPECTED_GAME, EXPECTED_PLACE = 4126908979, 11639495622
if game.GameId ~= EXPECTED_GAME and game.PlaceId ~= EXPECTED_PLACE then return end
local G, GKEY = getgenv(), "__PARKOUR_REBORN_HUB"
local HOST = G.__R3ST_HOST
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local okLog, factory = pcall(function() return loadfile("log.lua")() end)
if not okLog or type(factory) ~= "function" then return end
local Log = factory("parkour_reborn_hub", {print = false})
if G[GKEY] and G[GKEY].destroy then pcall(G[GKEY].destroy) end
if not (HOST and HOST.ui) then Log.info("Hub host required"); return end
local Kit = HOST.ui
if Kit.SHELL_CONTRACT ~= "1" then Log.info("Unsupported shell contract"); return end

local DEFAULTS = {MaxCombo = false, MaxSpeed = false, TopSpeed = 32, Natural = false, NaturalBoost = 10, Endless = false, Perfect = false, BetterGrappler = false,
    FreeGrapple = false, FreeKey = "G", FreeSpeed = 200, FreeRange = 300, FreeSwing = false, FreeGear = true, RacePause = false, PlayerESP = false, LootESP = false, CommonESP = true, PlacesESP = false, TrialESP = false, HideVFX = false, AutoCollect = false, AutoCraft = false, AutoQuest = false, AutoTrials = false, QuestSpend = true, Before = {}}
local LIMITS = {TopSpeed = {32, 80}, NaturalBoost = {5, 30}, FreeSpeed = {30, 400}, FreeRange = {50, 1000}}
local FEATURES = {"MaxCombo", "MaxSpeed", "Natural", "Endless", "Perfect", "BetterGrappler", "FreeGrapple"} -- These run in the worker.
local VISUALS = {"PlayerESP", "LootESP", "PlacesESP", "TrialESP", "HideVFX"}
-- Only settings with a clear winner. Auto Parkour, FOV, camera, sound and privacy stay the player's choice.
local OPTIMAL = {
    MomentumUsage = 20, AimAssist = true, -- full speed cap 0305:3206; wider grapple aim 0422:2630
    SpeedShakeIntensity = 0, TiltIntensity = 0, JumpTilt = false, CompassSway = false, -- steady view
    DepthOfField = false, AccessoryVFX = false, -- no blur; own particles hidden in first person 0541:866
    Shadows = false, FakeShadows = false, WeatherEffects = false, EnableSnow = false, ExperimentalMeshSnow = false,
    EnvironmentTween = false, DetailFPS = 10, DistrictStreamingMode = 1, -- less drawing and background work
}
local CONFIG_FILE = "parkour_reborn_config.json"
local CFG = table.clone(DEFAULTS)
CFG.Before = {}
local function validKey(name)
    if name == "F8" or name == "End" or name == "RightShift" or name == "Unknown" then return nil end
    local ok, code = pcall(function() return Enum.KeyCode[name] end)
    return ok and code or nil
end
local okConfig, saved = pcall(function() return Http:JSONDecode(readfile(CONFIG_FILE)) end)
if okConfig and type(saved) == "table" then
    for key, default in pairs(DEFAULTS) do
        local value = saved[key]
        if type(value) == type(default) then
            if type(value) == "number" then
                if value == value then CFG[key] = math.clamp(value, LIMITS[key][1], LIMITS[key][2]) end
            elseif type(value) == "table" then
                for id, old in pairs(value) do
                    if OPTIMAL[id] ~= nil and type(old) == type(OPTIMAL[id]) then CFG.Before[id] = old end
                end
            elseif key ~= "FreeKey" or value == "" or validKey(value) then CFG[key] = value end
        end
    end
end


-- Runs inside GameActor, where shared.modules is the game's live framework (0280:80).
-- Every changed field keeps its original and is put back only while we still own it.
local WORKER = [==[
local bridge = ...
task.synchronize()
local G, KEY = getgenv(), "__PARKOUR_REBORN_WORKER"
if G[KEY] then pcall(G[KEY].destroy) end
local Http = game:GetService("HttpService")
local UIS = game:GetService("UserInputService")
local W = {closed = false}
local owned, wanted, cfg, raw = {}, {}, {}, nil
local hook, heldBefore, tickCount, hookNote, hookReadyAt, waiting = nil, false, 0, "", 0, false
local dropHook
local leapFrom, leapJump, leaped = nil, nil, 0
G[KEY] = W

local function patch(tbl, key, value)
    if type(tbl) ~= "table" then return end
    local now = rawget(tbl, key)
    local fields = owned[tbl]
    local row = fields and fields[key]
    if not row then
        if now == nil then return end
        if not fields then fields = {}; owned[tbl] = fields end
        row = {before = now}; fields[key] = row
    elseif now ~= row.applied then
        row.before = now -- The game wrote a new base value, for example after a gear change.
    end
    if type(value) == "function" then value = value(row.before) end
    if type(value) ~= type(row.before) then fields[key] = nil; return end
    tbl[key] = value; row.applied = value
    wanted[row] = true
end
local function sweep()
    for tbl, fields in pairs(owned) do
        for key, row in pairs(fields) do
            if not wanted[row] then
                if tbl[key] == row.applied then tbl[key] = row.before end
                fields[key] = nil
            end
        end
        if next(fields) == nil then owned[tbl] = nil end
    end
    table.clear(wanted)
end
local function release()
    table.clear(wanted); sweep(); dropHook()
end
function W.destroy()
    if W.closed then return end
    W.closed = true; release()
    if W.trialSignal then W.trialSignal:Disconnect() end
    if W.stopQuests then W.stopQuests() end
    if W.render then W.render:Disconnect() end
    if G[KEY] == W then G[KEY] = nil end
end
local factors = {}
local function times(factor) -- One function per factor, not a new one every frame.
    local fn = factors[factor]
    if not fn then fn = function(before) return before * factor end; factors[factor] = fn end
    return fn
end
-- Unlocks change rarely and every check searches the save, so an answer holds for a moment.
local unlocked, unlockedAt = {}, 0
local function unlockedNow(M, name)
    if tick() - unlockedAt > 0.2 then table.clear(unlocked); unlockedAt = tick() end
    if unlocked[name] == nil then unlocked[name] = M.data:hasAbility(name) and true or false end
    return unlocked[name]
end
local DASH_ZERO = {"cooldown", "airCooldown", "wallBoostCooldown", "wallKickCooldown"}
local REFILL = {"wallclimb", "wallrun", "wallkick"}
local WALL_LONG = {"defaultHorizontalDuration", "defaultVerticalDuration", "defaultLateralFallDistance",
    "defaultVerticalFallDistance", "maxHangTime"}
local NO_NORMAL = Vector3.new(0, 0, 0)

-- One button press. Each item is {value = new, expect = only change it from this}.
local function applySettings(request)
    local reply = {id = request.id, restore = request.restore, before = {}, failed = 0, changed = 0}
    local function answer(done)
        reply.done = done
        task.wait() -- Calls into the game can take away access to the bridge until the next frame.
        if bridge.Parent then bridge:SetAttribute("Reply", Http:JSONEncode(reply)) end
    end
    local M = rawget(shared, "modules") or rawget(getrenv().shared, "modules")
    local data = M and M.data
    if not (data and data.settings and data.updateSetting) then reply.error = true; answer(true); return end
    local send = {}
    for id, item in pairs(request.items) do
        local now = data.settings[id]
        if type(now) ~= type(item.value) then reply.failed += 1
        elseif now ~= item.value and (item.expect == nil or now == item.expect) then
            reply.before[id] = now; send[id] = item.value; reply.changed += 1
        end
    end
    answer(false) -- The old values are stored before anything is sent.
    task.wait(0.5)
    for id, value in pairs(send) do
        if W.closed or not bridge.Parent then return end
        data.updateSetting(id, value)
        task.wait(0.15) -- Also gives the bridge back.
    end
    local deadline = tick() + 3
    local waiting
    repeat
        waiting = 0
        for id, value in pairs(send) do if data.settings[id] ~= value then waiting += 1 end end
        if waiting > 0 then task.wait(0.1) end
    until waiting == 0 or tick() > deadline or W.closed
    reply.failed += waiting; answer(true)
end

-- Free grapple: the real Grappler's throw, rope, pull and swing (0422:3158-4130) without the gear.
-- The gear's active/swinging flags stay untouched because telemetry reads them. No remotes without a Grappler.
-- With one equipped (FreeGear) its key throws this rope too, and the rope goes out through the game's own
-- grappleReplicate bounce (0422:2208,3472,3569), so other players see the gear and the rope.
local gearOn, gearPress, equipNote, settledItem, equipAt, equipFails = false, nil, "", nil, 0, 0
local ownFrom, ownThrow = nil, nil
local helpers, helpersFor = {}, nil
local function cosmetic(fn, ...) -- A missing sound or animation must never stop the movement.
    task.spawn(pcall, fn, ...)
end
local function play(M, name) cosmetic(function() M.animation[name]:Play() end) end
local function stopAnim(M, name) cosmetic(function() M.animation[name]:SafeStop() end) end
local function groupSound(M, name) cosmetic(function() M.sound:PlayLocalGroupSound(name, "game") end) end
local function findHelpers(grappler)
    if helpersFor == grappler then return end
    helpersFor = grappler; helpers = {}
    pcall(function()
        for _, value in pairs(debug.getupvalues(grappler.throw)) do
            if type(value) == "function" then helpers[debug.info(value, "n")] = value end
        end
    end)
end
local function tell(state, cmd, payload)
    if not state.shown then return end
    cosmetic(function() state.M.network:bounce("grappleReplicate", {cmd = cmd, payload = payload}) end)
end
local function onPlayer(part) -- The game asks a player first (0422:3205-3240), so a rope on a player stays local.
    local ok, found = pcall(function()
        local model = part:FindFirstAncestorOfClass("Model")
        return model and model:FindFirstChildOfClass("Humanoid") ~= nil
    end)
    return not ok or found
end
-- The Grappler's key calls gear.grappler:throw (0416:1102). While the free grapple owns that key only ladder throws pass.
local function ownGearThrow(before)
    if ownFrom == before then return ownThrow end
    ownFrom = before
    ownThrow = function(self, aim, target, options, ...)
        if not W.closed and not (type(options) == "table" and options.ladderGrapple) then return end
        return before(self, aim, target, options, ...)
    end
    return ownThrow
end
-- Puts the best Grappler from the bag in an empty Augment slot with the equip message toggleEquip sends (0416:1036).
-- toggleEquip itself fails here: it requires a module, which an executor thread may not (live 2026-12-29).
-- One you take off yourself stays off; after an upgrade the new one goes on.
local function equipGrappler(M, actor)
    local runtime = M.data.runtime
    local bag, slots = runtime and runtime:FindFirstChild("Inventory"), runtime and runtime:FindFirstChild("Equipped")
    local slot = slots and slots:FindFirstChild("Augment")
    if not (bag and slot) then return end
    local best, level
    for _, item in ipairs(bag:GetChildren()) do
        if item:GetAttribute("Type") == "Gear" and item:GetAttribute("Name") == "Grappler" then
            local rank = tonumber(item:GetAttribute("Level")) or 0
            if not best or rank > level then best, level = item, rank end
        end
    end
    if not best then equipNote = ""; return end
    if slot.Value then equipNote = " Another gear is in the Grappler's slot."; return end
    if settledItem and settledItem.Parent == bag then equipNote = ""; return end
    if equipFails >= 3 then equipNote = " The game did not equip your Grappler."; return end
    if not (actor.landed and actor.ground) or M.gear.changingEquippedBusy or hook then return end
    equipAt = tick() + 5
    task.spawn(function()
        local ok, done = pcall(function()
            if not actor.onground() then return nil end -- The game shows a warning in the air.
            M.gear.changingEquippedBusy = true
            return M.network:get("equipGear", best.Name) == true
        end)
        M.gear.changingEquippedBusy = false
        if ok and done == nil then return end
        if ok and done then
            equipFails = 0; settledItem = best
            pcall(function() actor.lastViewmodelTransparency = -1; M.gear.grappler:updateMaxDistance() end)
        else equipFails += 1 end
    end)
end
local function useGear(M, actor)
    local gear, grappler = M.gear, M.gear.grappler
    gearOn = false
    if not (cfg.FreeGrapple and cfg.FreeGear and grappler) then
        equipNote, settledItem, equipFails = "", nil, 0
        return
    end
    if gear:isAuthorizedEquipped("Grappler") then
        gearOn = true; equipNote = ""; equipFails = 0
        findHelpers(grappler) -- Reads the original throw, so it comes before the patch.
        patch(grappler, "throw", ownGearThrow)
        if tick() >= equipAt then
            equipAt = tick() + 1
            local slot = M.data.runtime and M.data.runtime:FindFirstChild("Equipped")
            slot = slot and slot:FindFirstChild("Augment")
            settledItem = slot and slot.Value or settledItem
        end
    elseif not gear.disabled and tick() >= equipAt then
        equipAt = tick() + 1
        equipGrappler(M, actor)
    end
end
local function gearHeld(M)
    local press = gearOn and M.input and M.input.bindsDown.useaugment or nil
    if not press then return false end
    -- On a ladder the key keeps the game's own ladder throw, for that whole press.
    if M.movement.parkour.pipeclimb.active or M.gear.grappler.ladderGrappleActive then gearPress = press end
    return press ~= gearPress
end
local function handPosition(actor)
    local ok, value = pcall(function() return helpers.getLocalFireSpotPosition() end)
    if ok and typeof(value) == "Vector3" then return value end
    local hand = actor.character:FindFirstChild("LeftHand") or actor.character:FindFirstChild("Left Arm") or actor.rootpart
    return hand.Position
end
local function anchor(state)
    return state.part.Parent and (state.part.CFrame * state.offset).Position or nil
end
local function augment(velocity, push) -- 0521:215
    local unit = velocity.Magnitude > 0 and velocity.Unit or Vector3.new(0, 0, 0)
    local total = unit * math.max(0, velocity.Magnitude - push.Magnitude) + push
    return total.Unit * math.max(push.Magnitude, velocity.Magnitude)
end
local function fly(actor, velocity, state)
    actor.humanoid:SetVelocity(velocity)
    actor.velocity = velocity
    actor.humanoid:SetState(state or "Falling")
    actor.ground = false; actor.air = true
end
local function showRope(state, spring, rope)
    local grappler = state.grappler
    grappler.displaySpring.Visible = spring
    grappler.displayRope.Visible = rope
end
local function drawRope()
    local state = hook
    if not state or state.phase == "windup" then return end
    local target = anchor(state)
    if not target or not state.actor.character.Parent then return end
    local from = handPosition(state.actor)
    if state.phase == "flight" then
        target = from:Lerp(target, math.clamp((tick() - state.at) / state.flight, 0, 1))
    end
    local grappler = state.grappler
    grappler.a0.WorldPosition = from; grappler.a1.WorldPosition = target
    grappler.displayRope.Length = math.max(0, (target - from).Magnitude - 2)
end
W.render = game:GetService("RunService").RenderStepped:Connect(function() pcall(drawRope) end)
-- how: nil drops and keeps the speed, "pull" is the Grappler's tap, "launch" its boost on arrival.
function dropHook(how)
    local state = hook
    if not state then return end
    if state.sent then tell(state, "disconnect", {}) end
    hook = nil; hookReadyAt = tick() + (cfg.Endless and 0 or 0.3)
    local M, actor, grappler = state.M, state.actor, state.grappler
    if state.phase == "swing" then pcall(function() grappler.jrap:Detach() end) end
    if state.loop then pcall(function() state.loop:Destroy() end) end
    for _, name in ipairs({"grapplethrow", "grappleswing", "grapplepullswing"}) do stopAnim(M, name) end
    cosmetic(function() actor:SetFallAim(nil, nil, {active = false}) end)
    local target = anchor(state)
    if how == "pull" and target then
        local away = target - actor.rootpart.Position
        if away.Magnitude > 0.1 then
            local velocity = augment(actor.velocity, away.Unit * grappler.pullForce)
            fly(actor, velocity, actor.ground and velocity.Y > 0 and "Jumping" or "Falling")
        end
        play(M, state.phase == "flight" and "grapplepull" or "grappleswingend")
    elseif how == "launch" then
        local look = workspace.CurrentCamera.CFrame.LookVector
        local velocity = augment(actor.velocity, look * grappler.zipPullForwardBoost + Vector3.new(0, grappler.zipPullUpBoost, 0))
        fly(actor, velocity, velocity.Y > 0 and "Jumping" or "Falling")
        play(M, "grappleswingend")
        cosmetic(function() M.sound:PlaySound("zipline detach", "game") end)
    end
    if not pcall(function() helpers.beginLocalRetraction() end) then -- The game's own reel-in.
        pcall(showRope, state, false, false)
    end
end

local function throwHook(M, actor)
    local grappler = M.gear.grappler
    if grappler.active or (M.ui and M.ui.isMenuOpen) then return end
    local position, frame = actor.rootpart.Position, workspace.CurrentCamera.CFrame
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {actor.character}
    params.RespectCanCollide = true
    local hit = workspace:Raycast(frame.Position, frame.LookVector * (cfg.FreeRange + (frame.Position - position).Magnitude), params)
    if not hit or hit.Instance.Name == "Barrier" or (hit.Position - position).Magnitude > cfg.FreeRange then
        hookNote = " Grapple found nothing in reach."; return
    end
    findHelpers(grappler)
    hook = {M = M, actor = actor, grappler = grappler, part = hit.Instance, phase = "windup", at = tick(),
        offset = hit.Instance.CFrame:ToObjectSpace(CFrame.new(hit.Position))}
    hook.shown = gearOn and not onPlayer(hit.Instance)
    if gearOn then -- Rope colour of the equipped skin (0422:3281).
        cosmetic(function()
            grappler.fireattachment = actor.character:FindFirstChild("FireSpot", true)
            helpers.applyRopeLook(grappler.fireattachment, grappler.displayRope, grappler.displaySpring)
        end)
    end
    hookNote = " Grapple thrown."
    pcall(function() grappler._retractToken += 1; grappler.retracting = false end) -- Stops an earlier reel-in.
    pcall(showRope, hook, false, false)
    groupSound(M, "GrappleThrow"); groupSound(M, "GrappleSpring"); play(M, "grapplethrow")
end
local function connectHook(state, held)
    local M, actor, grappler = state.M, state.actor, state.grappler
    local target = anchor(state)
    pcall(showRope, state, false, true)
    tell(state, "connect", {useAttachPoint = false, a0Pos = actor.rootpart.Position, part = state.part,
        localOffset = state.offset.Position, point = target})
    stopAnim(M, "grapplethrow"); groupSound(M, "GrapplePull")
    cosmetic(function()
        local impact = game:GetService("ReplicatedStorage").Assets.VFX.GrappleImpactPart:Clone()
        impact.Position = target; impact.Parent = workspace:FindFirstChild("RaycastIgnore") or workspace.Terrain
        local life = 0
        for _, emitter in impact:GetDescendants() do
            if emitter:IsA("ParticleEmitter") then
                life = math.max(life, emitter.Lifetime.Max)
                emitter:Emit(math.max(1, emitter:GetAttribute("EmitAmount") or 1))
            end
        end
        task.delay(life + 0.1, function() impact:Destroy() end)
    end)
    if M.movement.parkour.wallrun.active then M.movement:endWallrun() end
    if not held then hookNote = " Grapple pulled."; dropHook("pull"); return end
    state.at = tick()
    if M.input then M.input.stickyBinds.upmove = false end
    if cfg.FreeSwing then
        grappler.jrap:Attach(target, state.part, cfg.FreeRange * actor.scale, "Swing")
        state.phase = "swing"; hookNote = " Grapple swinging."
        play(M, "grappleswing"); play(M, "grapplepullswing")
        return
    end
    state.phase = "zip"; hookNote = " Grapple pulling."
    state.start = actor.rootpart.Position; state.speed = 0
    state.top = math.max(cfg.FreeSpeed, actor.velocity.Magnitude)
    state.closest = math.huge; state.closestAt = tick()
    play(M, "grapplepullswing")
    cosmetic(function()
        M.sound:PlaySound("zipline attach", "game")
        local loop = M.sound:PlaySound("zipline loop", "game")
        if hook == state then state.loop = loop elseif loop then loop:Destroy() end
    end)
end
local function freeGrapple(M, actor, dt)
    local held = cfg.FreeGrapple and (gearHeld(M) or cfg.FreeKey ~= "" and not UIS:GetFocusedTextBox()
        and UIS:IsKeyDown(Enum.KeyCode[cfg.FreeKey])) or false
    if held and not heldBefore then waiting = true elseif not held then waiting = false end
    heldBefore = held
    if not cfg.FreeGrapple then hookNote = ""; dropHook(); return end
    if not actor.rootpart or not actor.humanoid then dropHook(); return end
    if waiting and not hook and tick() >= hookReadyAt then waiting = false; throwHook(M, actor) end
    local state = hook
    if not state then return end
    local target, grappler = anchor(state), state.grappler
    if state.actor ~= actor or not target then dropHook(); return end
    local position = actor.rootpart.Position
    if state.phase == "windup" then
        if tick() - state.at < grappler.windup then return end
        state.phase = "flight"; state.at = tick()
        state.flight = math.max(0.01, (target - position).Magnitude / actor.scale / grappler.speed)
        state.sent = state.shown
        tell(state, "spring", {duration = grappler.windup + state.flight, a0Pos = position, part = state.part,
            localOffset = state.offset.Position, useAttachPoint = false})
        pcall(drawRope); pcall(showRope, state, true, false)
        return
    elseif state.phase == "flight" then
        if tick() - state.at >= state.flight then connectHook(state, held) end
        return
    end
    local offset = target - position
    local sticky = M.input and M.input.stickyBinds
    if sticky and sticky.upmove and actor.air then
        sticky.upmove = false; hookNote = " Grapple pulled."; dropHook("pull"); return
    end
    if not held then hookNote = " Grapple released."; dropHook(); return end
    if state.phase == "swing" then
        if not grappler.jrap.Attached then dropHook(); return end
        cosmetic(function() actor:SetFallAimDirection(offset, {active = true, stiffness = 8}) end)
        return
    end
    local distance = offset.Magnitude
    if distance <= grappler.zipPullFinishDistance * actor.scale then
        hookNote = " Grapple arrived."; dropHook("launch"); return
    end
    if distance < state.closest - 1 then state.closest = distance; state.closestAt = tick() end
    if tick() - state.closestAt > 0.6 then hookNote = " Grapple blocked."; dropHook(); return end
    -- Same pull as the upgraded Grappler: builds from your own speed and stays on the rope line (0422:4024-4050).
    local line = target - state.start
    local direction = line.Magnitude > 0.001 and line.Unit or offset.Unit
    local along = math.clamp((position - state.start):Dot(direction), 0, line.Magnitude)
    local correction = (state.start + direction * along - position) * grappler.zipPullLineStiffness / actor.scale
    local speed = math.max(state.speed, actor.velocity.Magnitude)
    if state.speed == 0 then speed += grappler.zipPullSpeedAdditive end
    state.speed = math.min(speed + grappler.zipPullAcceleration * dt, state.top)
    fly(actor, direction * state.speed + correction)
    cosmetic(function() actor:SetFallAimDirection(offset, {active = true, stiffness = 14}) end)
    if state.loop then
        local ratio = math.clamp(state.speed / grappler.zipPullSpeed, 0, 1.4)
        state.loop.PlaybackSpeed = ratio * 0.45 + 0.85; state.loop.Volume = math.clamp(ratio, 0.25, 1.25)
    end
end

local trialParams, trialNeeds, trialStuck, trialMisses, NO_NEEDS = nil, nil, false, 0, {} -- Set by trialMoves below.
-- jump() gives the full long jump when the dash is "afterboosted" at an edge (0470:798-841). Set that state
-- for the moment it reads it, then put it back. Without the ability the game's own shorter edge jump plays.
local function longJump(before)
    if leapFrom == before then return leapJump end
    leapFrom = before
    leapJump = function(self, phase, pressed, ...)
        pcall(function()
            local M = rawget(shared, "modules") or rawget(getrenv().shared, "modules")
            local actor, dash = M.actor, self.parkour.dash
            if W.closed or actor.sliding or actor.inputVector.Magnitude <= 0.05 or not M.data:hasAbility("Dash")
                or not (self:shouldLongJump() or actor.withinGrappleCoyote(pressed)) then return end
            local boosted, released = dash.afterboosted, dash.lastRelease
            local now = tick()
            -- A trial that asks for the flail jump only counts the jump without Afterboost (0510:786-820).
            local flail = trialNeeds and trialNeeds.flailjump
            dash.afterboosted = boosted or not flail and M.data:hasAbility("Afterboost"); dash.lastRelease = now
            task.defer(function()
                dash.afterboosted = boosted
                if dash.lastRelease == now then dash.lastRelease = released end
            end)
        end)
        return before(self, phase, pressed, ...)
    end
    return leapJump
end
-- Ability trials need exact moves (0922:92-330) and the game checks them itself (0406, 0379). Returns the moves this trial
-- needs, or an empty list. When the game refuses parts for missing moves twice, "stuck" gives the player the plain game until the trial ends.
local function trialMoves(M)
    if not (M.gamemode and M.gamemode:isInRaceMode()) then trialParams, trialNeeds, trialStuck, trialMisses = nil, nil, false, 0; return NO_NEEDS end
    local props = M.gamemode.raceHandler and M.gamemode.raceHandler._props
    if not props then return NO_NEEDS end
    if not W.trialSignal and props.raceRulesRegistry then
        W.trialSignal = props.raceRulesRegistry.violated:Connect(function(event)
            if event.verdict and event.verdict.violation == "guided_moves" then -- 0406:41. One miss can be the player.
                trialMisses += 1; trialStuck = trialMisses >= 2
            end
        end)
    end
    local params = props.raceSession and props.raceSession.getParams and props.raceSession:getParams()
    if not params then return NO_NEEDS end
    if params ~= trialParams then
        trialParams, trialNeeds = params, {}
        local parts = {params.track.start}
        for _, part in pairs(params.track.points) do table.insert(parts, part) end
        for _, part in ipairs(parts) do
            for move, count in pairs(part.requiredMoves or {}) do if count > 0 then trialNeeds[move] = true end end
        end
    end
    return trialNeeds
end
-- From 48 studs/s the game refuses a dropdown after a powerslide that began above 34 (0510:12730). Raised speeds get there.
local dropFrom, speedDrop
local function dropAtSpeed(before)
    if dropFrom == before then return speedDrop end
    dropFrom = before
    speedDrop = function(self, ...)
        local slide = self.parkour.powerslide
        local entry = slide.entrySpeed
        if not W.closed and entry and entry > 34 then
            slide.entrySpeed = 34
            task.defer(function() if slide.entrySpeed == 34 then slide.entrySpeed = entry end end)
        end
        return before(self, ...)
    end
    return speedDrop
end
-- Without Afterboost the game refuses a dash at top speed (0510:12334), and Max speed is always at top speed.
-- So the dash starts just below it; the next step brings the speed back.
local dashFrom, speedDash
local function dashAtSpeed(before)
    if dashFrom == before then return speedDash end
    dashFrom = before
    speedDash = function(self, ...)
        pcall(function()
            local M = rawget(shared, "modules") or rawget(getrenv().shared, "modules")
            local actor = M.actor
            if not W.closed and cfg.MaxSpeed and actor.speed >= actor.maxSpeed - 0.05 and not M.data:hasAbility("Afterboost") then
                actor:setspeed(actor.maxSpeed - 0.1 - math.max(0, actor.bonusSpeed or 0)) -- The game adds the bonus back (0345:1445).
            end
        end)
        return before(self, ...)
    end
    return speedDash
end
-- Holding Jump leaps at the edge. The game's own jump check decides whether a jump is allowed.
local function autoLeap(M, actor, movement)
    if hook or tick() - leaped < 0.3 or not (M.input and M.input.bindsDown.upmove) or (M.ui and M.ui.isMenuOpen) then return end
    local parkour = movement.parkour
    if not actor.landed or actor.jumping or actor.sliding or parkour.is or parkour.dropdown.active or M.gear.grappler.active
        or actor.velocity.Y > 8 or Vector3.new(actor.velocity.X, 0, actor.velocity.Z).Magnitude < actor.baseSpeed * 0.8
        or actor.inputVector.Magnitude <= 0.05 or not movement:shouldLongJump() then return end
    if movement.conditions.up.jump() ~= "jump" then return end
    leaped = tick()
    task.spawn(function() movement:executeMovementResponse("jump") end)
end

-- Max combo. The server scores a combo by new areas: distance raises the multiplier, quick gains raise the base
-- (live 2026-12-27). The game only asks on the ground or on a jump (0499:166, 0470:948), so this also asks in the air.
local comboFrom, comboReset, askedAt, asking, airTries, airGains = nil, nil, 0, false, 0, 0
local AIR_LIMIT = 150
local function onStreet(actor) return actor.landed and actor.cframe.Y > 0 and actor.cframe.Y < 50 end
local function keepCombo(before)
    if comboFrom == before then return comboReset end
    comboFrom = before
    comboReset = function(self, ...)
        local ok, keep = pcall(function() -- Only the street-level rule is skipped (0499:160). Death, races and the map still end it.
            local M = rawget(shared, "modules") or rawget(getrenv().shared, "modules")
            local actor = M.actor
            return not W.closed and cfg.MaxCombo and actor.alive and actor.health > 0 and onStreet(actor)
                and not M.gamemode:isRaceActive() and not (M.map and M.map.isOpen)
        end)
        if ok and keep then return end
        return before(self, ...)
    end
    return comboReset
end
local function comboStep(M, actor)
    local combo = M.score and M.score.combo
    if not combo then return " Combo is still loading." end
    if not unlockedNow(M, "Combo") then return " Combo unlocks at level 10." end
    patch(combo, "slowBreakTime", 1e9) -- Standing still never ends it (0499:160).
    patch(combo, "reset", keepCombo)
    local now = tick()
    local going = combo.score.base > 0 or now - combo.lastMove < combo.movementTimeBuffer
    local stopped = airGains == 0 and airTries >= AIR_LIMIT -- The server never said yes, so stop asking.
    if going and not stopped and actor.timeMoving > 0.25 and (not actor.ground or onStreet(actor))
        and now - askedAt >= 0.2 and (not asking or now - askedAt > 5) and not M.gamemode:isRaceActive() then
        askedAt = now; asking = true
        task.spawn(function()
            local base, multiplier = combo.score.base, combo.score.multiplier
            pcall(combo.attemptAdvanceCoverage, combo)
            airTries += 1
            if combo.score.base > base or combo.score.multiplier > multiplier then airGains += 1 end
            asking = false
        end)
    end
    return string.format(" Combo %.0f. New areas in the air: %d.%s", combo.score.base * combo.score.multiplier, airGains,
        stopped and " The server refuses them, so it stopped asking." or "")
end

local function step(dt)
    local M = rawget(shared, "modules") or rawget(getrenv().shared, "modules")
    local actor, movement, gear = M and M.actor, M and M.movement, M and M.gear
    if not (actor and movement and gear and actor.ammo and movement.parkour) then
        return "Waiting for the game to load"
    end
    if not actor.alive or actor.frozen or actor.respawning then
        release(); return "Waiting for your character"
    end
    local parkour, dash = movement.parkour, movement.parkour.dash
    local wallrun, grappler = parkour.wallrun, gear.grappler

    if cfg.BetterGrappler and grappler then
        patch(grappler, "windup", 0)
        patch(grappler, "speed", times(10))
        patch(grappler, "defaultDistance", times(2))
        patch(grappler, "pullForce", times(1.5))
    end
    pcall(useGear, M, actor) -- A gear problem must not stop the movement.
    if cfg.RacePause and M.gamemode and M.gamemode:isInRaceMode() then -- Everything else goes back to normal.
        sweep()
        freeGrapple(M, actor, dt)
        return "Paused during the race. Grapple still works." .. hookNote
    end

    if W.driving then -- Auto quests is moving the character along a trial.
        patch(parkour.land, "fatalDistance", 1e6); sweep(); dropHook()
        return "Auto quests is running a trial"
    end
    local ok, needs = pcall(trialMoves, M)
    if not ok then needs = NO_NEEDS end
    if cfg.Perfect then -- Rolls change no move a trial counts, so they stay on when the rest goes off below.
        patch(parkour.land, "fatalDistance", 1e6)
        -- land() rolls with 0 ms error inside this window, the one the game opens after a ladder jump.
        if actor.air then parkour.pipeclimb.autoRollUntil = tick() + 0.25 end
    end
    if trialStuck then
        sweep()
        freeGrapple(M, actor, dt)
        return "The trial did not count your moves, so everything but rolls and the grapple is off until you leave it." .. hookNote
    end

    if cfg.Endless then
        for _, key in ipairs(DASH_ZERO) do patch(dash, key, 0) end
        dash.currentAirCooldown = 0 -- dash() writes 0.5 here after every air dash.
        dash.wallKickExhaust = false
        patch(parkour.powerslide, "cooldown", 0)
        patch(parkour.dropkick, "cooldown", 0)
        patch(gear.wingsuit, "activationCooldown", 0)
        patch(gear.wingsuit, "infiniteAirDeploys", true)
        patch(grappler, "reuseCooldown", 0)
        patch(grappler, "ladderGrappleCooldown", 0)
        if grappler and not grappler.active and grappler.ammo < grappler.maxAmmo then grappler.ammo = grappler.maxAmmo end
        if gear.magrail and gear.magrail.ammo < gear.magrail.maxAmmo then gear.magrail.ammo = gear.magrail.maxAmmo end
        for _, key in ipairs(REFILL) do
            local full = actor.defaultAmmo[key]
            -- A wall run only counts as "after a wall kick" while that kick is used up (0510:14049).
            local keep = key == "wallkick" and needs.wallkickwallrun
            if full and not keep and actor.ammo[key] < full then actor.ammo[key] = full end
        end
        -- Wall moves start at any fall speed and last until you let go.
        patch(actor, "maxTimeFallingToWallClimb", 1e6)
        patch(movement, "parkourFallingThreshold", -1e6)
        for _, key in ipairs(WALL_LONG) do patch(wallrun, key, 1e6) end
        if not wallrun.active then -- Same reset the game does on landing, so one wall works again.
            wallrun.lastRunNormal = NO_NORMAL
            wallrun.lastClimbNormal = NO_NORMAL
        elseif wallrun.lateral and wallrun.velocity.Y < 0 then
            wallrun.velocity = Vector2.new(wallrun.velocity.X, 0) -- Rise first, then run level.
        elseif not wallrun.lateral and not wallrun.climbing and not wallrun.wallboostAttempt and wallrun.velocity.Y < 24 then
            -- Below zero the game stops pushing for good (0470:617,6262), so a climb never gets there.
            wallrun.velocity = Vector2.new(wallrun.velocity.X, 24)
        end
    end
    local note = ""
    if cfg.Perfect then
        patch(movement, "jump", longJump)
        autoLeap(M, actor, movement)
    end
    if cfg.Perfect or cfg.Endless and needs.wallboost then
        -- A boost ends the climb, so with endless climbs it waits for the Dash key. Not in a trial that counts boosts (0922:262):
        -- an endless climb passes its checkpoint without one.
        local boost = not cfg.Endless or needs.wallboost or wallrun.wallboostAttempt or (M.input and M.input.bindsDown.dash)
        if not (wallrun.active and M.data:hasAbility("WallBoost") or not wallrun.active and unlockedNow(M, "WallBoost")) then
            note = " Wall Boost is not unlocked yet."
        elseif boost and wallrun.active and not wallrun.lateral and not wallrun.climbing and not wallrun.ledgeClimbBuffer
            and tick() - wallrun.start >= math.max(0.08, wallrun.timeToWallBoostMin) then
            movement:wallJump({normal = Vector3.new(0, 0, 0), jumpType = "boost"})
            dash.lastAirUse = tick()
            dash.currentAirCooldown = cfg.Endless and 0 or dash.wallBoostCooldown
        end
    end
    -- The game builds speed from baseSpeed to maxSpeed with accelerationCoeff, then drives WalkSpeed,
    -- run animation and speed bar from it. Scaling those three keeps all of that in step.
    local extra = cfg.Natural and cfg.NaturalBoost / 100 or 0
    if cfg.Natural then
        patch(actor, "baseSpeed", times(1 + extra))
        patch(actor, "accelerationCoeff", times(1 + 3 * extra))
    end
    if cfg.Natural or (cfg.MaxSpeed and cfg.TopSpeed > 32) then
        patch(movement, "tryDropdown", dropAtSpeed)
        patch(actor, "maxSpeed", function(before)
            return math.max(before * (1 + extra), cfg.MaxSpeed and cfg.TopSpeed or 0)
        end)
    end
    if cfg.MaxSpeed then
        patch(movement, "dash", dashAtSpeed)
        if actor.inputVector.Magnitude > 0.05 then
            actor:setspeed((actor:getCapMomentumForLevel(cfg.MaxCombo and 20 or M.data.settings.MomentumUsage)))
        end
    end
    if cfg.ComboSpeed then note = note .. " Max combo holds full speed." end
    if cfg.MaxCombo then note = note .. comboStep(M, actor) end
    sweep()
    freeGrapple(M, actor, dt)
    if cfg.BetterGrappler and not gear:isAuthorizedEquipped("Grappler") then note = note .. " No Grappler equipped." end
    if tickCount % 10 ~= 9 then return nil end -- The page reads the text about six times a second.
    return string.format("Running. Speed %.0f of %.0f.%s", actor.speed, actor.maxSpeed, note .. equipNote .. hookNote)
end

-- Calls into the game (getCapMomentumForLevel, queryMovementType) leave this thread without access to
-- CoreGui until the next frame. So the bridge is only used here, right after task.wait().
task.wait()
local dt, status, lastStatus, lastRequest = 0, nil, nil, bridge:GetAttribute("Request")
local lastTrip, trip, arrived = bridge:GetAttribute("Goto"), nil, nil
-- Auto collect asks for one place at a time. The game's own teleport also stops wall moves and tells the server.
local function travel(goal)
    local M = rawget(shared, "modules") or rawget(getrenv().shared, "modules")
    local actor = M and M.actor
    local why = not actor and "the game to load"
        or (not actor.alive or actor.frozen or actor.respawning or actor.fadeTeleporting) and "your character"
        or M.gamemode and M.gamemode:isInRaceMode() and "the race to end"
    if not why then dropHook(); actor:teleport(CFrame.new(Vector3.new(goal.x, goal.y, goal.z))) end
    arrived = goal.id .. ":" .. (why or "ok")
end
-- Auto craft: the crafting menu's own call with parts from the bag (0316:443-481). One craft at a time.
local ORDER = {"MagRail", "BaseGrappler", "BaseGlove", "BaseSpringhook", "PoweredSpringhook1", "ClimberGlove1", "ClimberGlove2",
    "SwingGrappler1", "SwingGrappler2", "MagRailLaunch1", "MagRailLaunch2"} -- Then anything else that is possible.
local craftNote, craftShown, craftAt, craftBusy, craftFails, crafted, spent = "Off", nil, 0, false, 0, 0, {}
local haveText, haveShown, haveAt, bagCount, bagShown = nil, nil, 0, nil, nil
local Storage = game:GetService("ReplicatedStorage")
local function matches(item, definition)
    local any = false
    for key, value in pairs(definition:GetAttributes()) do
        any = true
        if item:GetAttribute(key) ~= value then return false end
    end
    return any
end
local function label(name)
    local items = Storage:FindFirstChild("Items")
    local kind = items and items:FindFirstChild("Crafting")
    local item = kind and kind:FindFirstChild(name)
    return item and item:GetAttribute("DisplayName") or (name:gsub("(%l)(%u)", "%1 %2"))
end
-- Returns slots, recipe, or nil and what is missing for the closest one.
local function planCraft(M)
    local definitions = Storage.Crafting.Definitions:GetDescendants()
    local bag, family = {}, {}
    for _, item in ipairs(M.data.runtime.Inventory:GetChildren()) do
        local name, kind = item:GetAttribute("Name"), item:GetAttribute("Type")
        if name and kind ~= "Valuable" and not spent[item.Name] then
            if kind == "Gear" then
                family[name] = true
                for _, definition in ipairs(definitions) do if matches(item, definition) then name = definition.Name; break end end
            end
            bag[name] = bag[name] or {}; table.insert(bag[name], item.Name)
        end
    end
    local recipes = {}
    for _, recipe in ipairs(Storage.Crafting.Recipes:GetDescendants()) do
        local result = recipe:GetAttribute("CraftedDefinition")
        if result and recipe:GetAttribute("ComponentCore") and not recipe:GetAttribute("Shaped") then
            table.insert(recipes, {node = recipe, result = result, rank = table.find(ORDER, result) or 100})
        end
    end
    table.sort(recipes, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end return a.result < b.result end)
    local closest, fewest
    for _, recipe in ipairs(recipes) do
        local core, used, slots, short, missing = recipe.node:GetAttribute("ComponentCore"), {}, {}, {}, 0
        local function take(name, slot)
            used[name] = (used[name] or 0) + 1
            local id = bag[name] and bag[name][used[name]]
            if id then slots[slot] = id else short[name] = (short[name] or 0) + 1; missing += 1 end
        end
        take(core, "Core")
        local index = 0
        for part in (recipe.node:GetAttribute("Recipe") or ""):gmatch("[^,%s]+") do index += 1; take(part, string.char(64 + index)) end
        if missing == 0 then return slots, recipe end
        local isBase = recipe.rank <= 4
        -- Name a gear you do not have yet, or an upgrade for one you hold.
        if (isBase and not family[recipe.node:GetAttribute("CraftedName")] or not isBase and bag[core]) and (not fewest or missing < fewest) then
            local list = {}
            for name, count in pairs(short) do table.insert(list, (count > 1 and count .. " " or "") .. label(name)) end
            table.sort(list)
            fewest = missing; closest = label(recipe.result) .. " needs " .. table.concat(list, ", ")
        end
    end
    return nil, closest
end
local function craftOnce(M)
    local slots, recipe = planCraft(M)
    if not slots then craftNote = crafted .. " crafted. " .. (recipe and "Next: " .. recipe or "Nothing left to craft"); return end
    craftNote = "Crafting " .. label(recipe.result)
    local ok, done = pcall(function() return (M.network:get("craftItem", slots, recipe.node)) end)
    if W.closed then return end
    if ok and done then
        crafted += 1; craftFails = 0
        for _, id in pairs(slots) do spent[id] = true end -- The bag may show used parts for a moment.
        craftNote = "Crafted " .. label(recipe.result)
        pcall(function() M.inventory:update() end)
    else
        craftFails += 1; craftNote = "The game refused " .. label(recipe.result)
        if craftFails >= 3 then craftNote = "Stopped: the game refused " .. label(recipe.result) .. " 3 times" end
    end
end
local function craftTick()
    if not cfg.AutoCraft then
        craftFails = 0
        if not craftBusy then craftNote = "Off" end
        return
    end
    if craftBusy or craftFails >= 3 or tick() < craftAt then return end
    craftBusy = true
    task.spawn(function()
        local M = rawget(shared, "modules") or rawget(getrenv().shared, "modules")
        local ok, err = pcall(function()
            if M and M.data and M.data.runtime and M.network then craftOnce(M) else craftNote = "Waiting for the game to load" end
        end)
        if not ok then craftNote = "Stopped by an error: " .. tostring(err); craftFails = 3 end
        craftAt = tick() + 2; craftBusy = false
    end)
end
-- Gear spots work once per account. The save lists the used ones (0516:5158).
local function readHave()
    if not (cfg.AutoCollect or cfg.AutoQuest) or tick() < haveAt then return end
    haveAt = tick() + 0.5
    local M = rawget(shared, "modules") or rawget(getrenv().shared, "modules")
    pcall(function()
        local count = 0
        for _, item in ipairs(M.data.runtime.Inventory:GetChildren()) do
            if item:GetAttribute("Type") == "Valuable" then count += 1 end
        end
        bagCount = count
    end)
    pcall(function()
        for _, value in pairs((getupvalues or debug.getupvalues)(M.data.hasAbility)) do
            local save = type(value) == "function" and value()
            local list = type(save) == "table" and (save.CollectedItems or save._Progression and save._Progression.CollectedItems)
            if type(list) == "table" then haveText = Http:JSONEncode(list); return end
        end
    end)
end
-- Auto quests and ability trials. Every quest step names what finishes it (`missionPreset`, 0467:69; live 2026-12-27),
-- so this reads the open step and does that one thing. Answers go back through the game's own dialog call (0327:375).
local questNote, questShown, questBusy, questLines, questLogId, questFailed, refused, refusals = "Off", nil, false, {}, 0, false, {}, 0
local spots, spotsRaw = {}, nil
local presets, stuck, tried, visited, trialTries = {}, {}, {}, {}, {}
local talking, lastLine, shopIndex, saySlot, sayMine = false, 0, nil, nil, nil
local ICON_CREDITS, ICON_TOKENS, ICON_QUEST = "rbxassetid://124508817884291", "rbxassetid://105690653672999", "rbxassetid://18624840473" -- 0549:38-51
local GIVERS = {"Julian", "Brokowski", "Chaiya", "Charlie", "Petra", "Connor", "Derek", "Casey"}
local function questLog(text) if #questLines < 40 then table.insert(questLines, (tostring(text):gsub("%s+", " "):sub(1, 220))) end end
local function questOn() return not W.closed and (cfg.AutoQuest or cfg.AutoTrials) and true or false end
local function saveOf(M)
    for _, value in pairs((getupvalues or debug.getupvalues)(M.data.hasAbility)) do
        local save = type(value) == "function" and value()
        if type(save) == "table" and (save.CollectedItems or save.Missions) then return save end
    end
    return {}
end
local function waitUntil(seconds, check)
    local deadline = tick() + seconds
    while questOn() and tick() < deadline do
        if check() then return true end
        task.wait(0.05)
    end
    return check() and true or false
end
local function able(M)
    local actor = M.actor
    return actor.alive and not (actor.frozen or actor.respawning or actor.fadeTeleporting)
end
-- Goes there, and once more if the ground had not loaded yet.
local function goQuest(M, place)
    if not waitUntil(15, function() return able(M) end) then return false end
    dropHook(); M.actor:teleport(CFrame.new(place)); task.wait(0.6)
    if questOn() and able(M) and (M.actor.rootpart.Position - place).Magnitude > 5 then M.actor:teleport(CFrame.new(place)); task.wait(0.4) end
    return questOn()
end
local function placeOf(marker)
    if typeof(marker) == "CFrame" or typeof(marker) == "Instance" and marker:IsA("BasePart") then return marker.Position end
    return typeof(marker) == "Vector3" and marker or nil
end

-- Talking.
local BAD = {"never ?mind", "not now", "no thanks", "^no[%p%s]", "^no$", "later", "goodbye", "^bye", "leave", "not interested"}
local GOOD = {"^yes", "^sure", "^ok", "accept", "i'm in", "deal", "let's", "help", "ready", "here"}
local function rate(answer, key)
    local score, text = -25 * (tried[key] or 0), string.lower(tostring(answer.Text or ""))
    if answer.Icon == ICON_TOKENS then return nil end -- Tokens are never spent.
    if (answer.Icon == ICON_CREDITS or answer.Type == "QuickPurchase") and not cfg.QuestSpend then return nil end
    if type(answer.AddMissions) == "table" and #answer.AddMissions > 0 or answer.Icon == ICON_QUEST then score += 60 end
    if answer.Type == "Dialog" then score += 10 elseif answer.Type == "Shop" then score -= 5 end
    for _, word in ipairs(BAD) do if text:find(word) then score -= 15; break end end
    for _, word in ipairs(GOOD) do if text:find(word) then score += 4; break end end
    return score
end
local function answerFor(dialog, line)
    lastLine = tick()
    questLog("says: " .. tostring(line.Text))
    local best, bestScore, bestKey
    for index, answer in ipairs(line.Responses or {}) do
        local key = tostring(line.Text) .. "|" .. tostring(answer.Text)
        local score = rate(answer, key)
        if score and (not best or score > bestScore) then best, bestScore, bestKey = index, score, key end
    end
    task.wait(0.35)
    lastLine = tick()
    if not best then dialog:Close(); return {Type = "End"} end
    local answer = line.Responses[best]
    tried[bestKey] = (tried[bestKey] or 0) + 1
    questLog("answer: " .. tostring(answer.Text) .. " (" .. tostring(answer.Type) .. ")")
    if answer.Type == "Dialog" then return {Type = "Continue", Index = best} end
    if answer.Type == "QuickPurchase" then return {Type = "Purchase", Index = best} end
    if answer.Type == "Shop" then shopIndex = answer.ShopIndex end
    dialog:Close()
    return {Type = "End", Index = best}
end
local function restoreSay()
    if saySlot and rawget(saySlot, "Say") == sayMine then rawset(saySlot, "Say", nil) end
    saySlot, talking = nil, false
end
W.stopQuests = restoreSay
local function hookSay(M)
    if saySlot == M.dialog then return end
    restoreSay()
    local original = M.dialog.Say
    if rawget(M.dialog, "Say") ~= nil or type(original) ~= "function" then error("dialog is not ready") end
    sayMine = function(self, npc, line)
        if not talking or W.closed then return original(self, npc, line) end
        return answerFor(self, line)
    end
    rawset(M.dialog, "Say", sayMine); saySlot = M.dialog
end
local function people()
    local world = workspace:FindFirstChild("World")
    local folder = world and world:FindFirstChild("WorldNPCs")
    return folder and folder:GetChildren() or {}
end
-- The step names the person in its channel or its text. Otherwise it is the one nearest to its marker.
local function personFor(texts, markers)
    for _, text in ipairs(texts) do
        local first, found
        for _, npc in ipairs(people()) do
            local at = npc:GetAttribute("HasDialog") and tostring(text):find(npc.Name, 1, true)
            if at and (not first or at < first) then first, found = at, npc end
        end
        if found then return found end
    end
    local best, bestFar = nil, 80
    for _, marker in pairs(markers or {}) do
        local place = placeOf(marker)
        for _, npc in ipairs(place and people() or {}) do
            local far = npc:GetAttribute("HasDialog") and (npc:GetPivot().Position - place).Magnitude or math.huge
            if far < bestFar then best, bestFar = npc, far end
        end
    end
    return best
end
local function talk(M, npc, done, rounds)
    hookSay(M)
    for _ = 1, rounds do
        if not questOn() or done() then break end
        questNote = "Talking to " .. npc.Name
        local at = npc:GetPivot()
        local look = Vector3.new(at.LookVector.X, 0, at.LookVector.Z)
        if not goQuest(M, at.Position + (look.Magnitude > 0.1 and look.Unit * 5 or Vector3.new(0, 0, 0)) + Vector3.new(0, 1, 0)) then break end
        local spot = npc:FindFirstChild("PromptLocation")
        local prompt = spot and spot:FindFirstChildOfClass("ProximityPrompt")
        if not prompt or not waitUntil(5, function() return prompt.Enabled end) then break end
        questLog("talking to " .. npc.Name)
        shopIndex = nil; talking = true; lastLine = tick() + 3 -- The first line takes a moment.
        fireproximityprompt(prompt)
        waitUntil(60, function() return tick() - lastLine > 1.5 end)
        talking = false
        if M.dialog.IsOpen then M.dialog:Close() end
        waitUntil(1, done)
    end
    return done()
end

-- Trials. Uses the game's own startRace, visits its checkpoints in order and at a normal running pace, and counts the
-- moves each part asks for through the game's own move event (0339:43-90, 0361:44-70, 0371:146-160).
local function raceList()
    local info = Storage.Modules.Information.Races.AllRaces
    return require(info.Races).races
end
local function recordOf(M, id)
    local races = saveOf(M).Races
    local entry = races and races.Global and races.Global[id]
    return entry and entry.Record or 0
end
-- Time trials without a platinum record, for the ESP. Same registry, record and medal rule as the game (0237:454-590).
local trialText, trialShown, trialAt = nil, nil, 0
local function readTrials()
    if not cfg.TrialESP or tick() < trialAt then return end
    trialAt = tick() + 1
    local M = rawget(shared, "modules") or rawget(getrenv().shared, "modules")
    if not (M and M.data) then return end
    local races = saveOf(M).Races
    if not (races and races.Global) then return end -- Not loaded yet, so nothing is known about the medals.
    local list = {}
    for id, race in pairs(raceList()) do
        local platinum = race.display and race.display.mode == "timeTrial" and race.medals and race.medals.Platinum
        local point = platinum and race.track.start.point
        if point then
            local entry, at = races.Global[id], point.Position
            local best = entry and entry.Record or 0
            if best <= 0 or best > platinum then
                table.insert(list, {id = id, name = race.display.name, level = race.display.difficulty, best = best, platinum = platinum, x = at.X, y = at.Y, z = at.Z})
            end
        end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    trialText = Http:JSONEncode(list)
end
local function countMoves(M, moves)
    local events = M.movement.events
    for move, count in pairs(moves or {}) do
        if move == "chain" then events.totalChainJumpsChanged:Fire(M.movement.parkour.dash.totalChainJumps + count)
        else
            for _ = 1, count do
                if move == "jump" or move == "land" then events[move]:Fire() else events.abilityUsed:Fire(move) end
            end
        end
    end
end
-- The game keeps a recorded run for most trial parts (`ghostJson`, 0918; read with its own decoder, 0475). Following that path
-- at its own speed takes the real route, where the old teleports were refused. Parts without one go straight, higher on each retry.
local function recordedRun(M, from, here, goal, pace, lift)
    local run, clock, last = {{at = 0, place = here}}, 0, here
    local function straight(to, height)
        local way = {to}
        if height > 0 then -- Up, across, down.
            local top = math.max(last.Y, to.Y) + height
            way = {Vector3.new(last.X, top, last.Z), Vector3.new(to.X, top, to.Z), to}
        end
        for _, place in ipairs(way) do
            clock += math.max((place - last).Magnitude / pace, 0.05)
            table.insert(run, {at = clock, place = place}); last = place
        end
    end
    local text = from.ghostJson
    local ok, ghost = false, nil
    if type(text) == "string" and text ~= "" and M.ghosts then ok, ghost = pcall(M.ghosts.decode, text) end
    if ok and type(ghost) == "table" and ghost.frames and ghost.frames[1] then
        local first = ghost.frames[1]
        straight(first.cframes.Torso.Position, 0)
        local offset = clock - first.time
        for index = 2, #ghost.frames do
            local frame = ghost.frames[index]
            clock = math.max(clock + 0.001, frame.time + offset); last = frame.cframes.Torso.Position
            table.insert(run, {at = clock, place = last})
        end
    end
    straight(goal + Vector3.new(0, 2.5, 0), lift)
    return run
end
-- Moves along a run with the character's own velocity. Its clock waits when something holds the character back.
local function followRun(M, run, done)
    local actor, clock, index, held = M.actor, 0, 1, 0
    local finish = run[#run]
    W.driving = true
    local ok, result, why = pcall(function()
        while questOn() and not done() do
            local dt = math.min(task.wait(), 0.1)
            if not able(M) then return false, "your character was reset" end
            local position = actor.rootpart.Position
            while run[index + 1] and run[index + 1].at <= clock do index += 1 end
            local from, to = run[index], run[index + 1] or finish
            local span = to.at - from.at
            local target = span > 0 and from.place + (to.place - from.place) * math.clamp((clock - from.at) / span, 0, 1) or to.place
            local pull = target - position
            if pull.Magnitude < 8 and clock < finish.at then clock += dt; held = 0 else held += dt end
            if held > 2 then return false, clock >= finish.at and "the checkpoint did not count" or "something is in the way" end
            local along = span > 0 and clock < finish.at and (to.place - from.place) / span or Vector3.new(0, 0, 0)
            local velocity = along + pull * 8
            if velocity.Magnitude > 160 then velocity = velocity.Unit * 160 end
            if M.movement.parkour.wallrun.active then M.movement:endWallrun() end
            fly(actor, velocity)
        end
        return questOn(), "it was stopped"
    end)
    W.driving = false
    if not ok then return false, tostring(result) end
    return result, why
end
local runTrial
function runTrial(M, id, saved)
    if refused[id] then return false, "run this trial yourself. The server did not save it" end
    if refusals >= 2 then return false, "run this trial yourself. The server did not save the last two" end
    local race = raceList()[id]
    if not race then return false, "that trial does not exist" end
    local access, save = race.access or {}, saveOf(M)
    if access.rankRequired and (save.Level or 0) < access.rankRequired then return false, "you need rank " .. access.rankRequired end
    local first = access.abilityRequired
    if first and not table.find(save.Abilities or {}, first) then -- A quest can ask for a trial behind another one.
        if not raceList()["ability" .. first] or recordOf(M, "ability" .. first) > 0 then return false, "you need " .. first end
        local ok, why = runTrial(M, "ability" .. first)
        if not ok then return false, "you need " .. first .. " first: " .. tostring(why) end
    end
    if not waitUntil(15, function() return able(M) end) then return false, "your character is not ready" end
    local name, game_, session = race.display and race.display.name or id, M.gamemode, M.gamemode.raceHandler._props.raceSession
    questNote = "Starting trial " .. name; questLog("trial " .. id)
    local finished, before = false, recordOf(M, id)
    local connection = session.finished:Connect(function() finished = true end)
    task.spawn(function() pcall(function() game_:startRace({type = "constant", id = id}) end) end) -- Returns after the countdown.
    local function active() return game_:getState() == "active" end
    local started = waitUntil(20, function()
        local ui = M.ui
        if ui.currentWindow and ui.windows and ui.currentWindow == ui.windows.Ability then ui:toggleWindow(false) end -- It waits for this.
        return active()
    end)
    if started then
        local points, length, last = race.track.points, 0, race.track.start.point.Position
        for _, part in ipairs(points) do length += (part.point.Position - last).Magnitude; last = part.point.Position end
        local bronze = race.medals and race.medals.Bronze
        local pace = bronze and length / math.max(bronze * 0.85, 3.5) or 30 -- Parts without a recording. Never a leaderboard time.
        local comesAfter = {} -- The part each checkpoint comes after, so a restart by the game starts over correctly.
        for index, part in ipairs(points) do comesAfter[part.point] = index == 1 and race.track.start or points[index - 1] end
        local deadline, misses = tick() + 240, 0
        while questOn() and active() and not finished and tick() < deadline and misses < 5 do
            local point = session:getAvailablePoints()[1]
            if not point or not able(M) then task.wait(0.1)
            else
                local from = comesAfter[point] or race.track.start
                questNote = "Trial " .. name .. ": part " .. (table.find(points, from) or 0) + 1 .. " of " .. #points
                local function reached() return finished or not active() or session:getAvailablePoints()[1] ~= point end
                local run = recordedRun(M, from, M.actor.rootpart.Position, point.Position, pace, misses * 15)
                countMoves(M, from.requiredMoves)
                local ok, why = followRun(M, run, reached)
                if not ok and questOn() then
                    misses += 1
                    questLog("trial " .. id .. " part " .. (table.find(points, from) or 0) + 1 .. ": " .. tostring(why))
                end
            end
        end
        waitUntil(5, function() return finished end)
    end
    connection:Disconnect()
    -- A finish is only real once the server saves it: a record, or progress on the quest that asked for it.
    local ok = finished and waitUntil(6, function() return saved and saved() or recordOf(M, id) > 0 and (before == 0 or recordOf(M, id) ~= before) end)
    if ok then refusals = 0
    elseif finished and before == 0 and questOn() then refused[id] = true; refusals += 1 end
    task.wait(0.5)
    if game_:isInRaceMode() then pcall(function() game_:cancelRace() end) end
    questLog("trial " .. id .. (ok and " saved, " .. recordOf(M, id) or finished and " reached the end, but the server did not save it" or started and " not finished" or " did not start"))
    if finished then return ok, "the server did not save the finish, so run this trial yourself" end
    return ok, not started and "the trial did not start" or "the trial was not finished"
end
-- The next ability trial without a saved finish. Returns nil and a note when none is left.
local function nextTrial(M)
    if refusals >= 2 then return nil, "Trials stopped: the server did not save the last two. Run trials yourself" end
    local save, open, blocked = saveOf(M), {}, 0
    local list = raceList()
    for id, race in pairs(list) do
        if tostring(id):sub(1, 7) == "ability" and recordOf(M, id) <= 0 then
            local access = race.access or {}
            if access.abilityRequired and not table.find(save.Abilities or {}, access.abilityRequired)
                or access.rankRequired and (save.Level or 0) < access.rankRequired or refused[id] or (trialTries[id] or 0) >= 3 then blocked += 1
            else table.insert(open, id) end
        end
    end
    table.sort(open, function(a, b)
        if (trialTries[a] or 0) ~= (trialTries[b] or 0) then return (trialTries[a] or 0) < (trialTries[b] or 0) end
        if (a == "abilityDash") ~= (b == "abilityDash") then return a == "abilityDash" end
        return a < b
    end)
    return open[1], blocked == 0 and "All ability trials are finished" or blocked .. " ability trials are locked or failed 3 times"
end

-- One quest step. Returns true when done, or false and why.
local function buyFromShop(M, npc, done)
    if not cfg.QuestSpend then return false, "it wants you to buy something and spending is off" end
    if not npc then return false, "I could not find the shop" end
    talk(M, npc, function() return shopIndex ~= nil or done() end, 4)
    if done() then return true end
    if not shopIndex then return false, npc.Name .. " did not open a shop" end
    local index, best = shopIndex, nil
    local shop = M.network:get("getShop", index, true)
    for _, item in pairs(type(shop) == "table" and shop.Items or {}) do
        local price = tonumber(item.Credits)
        if price and not item.Locked and (item.Quantity == nil or item.Quantity > 0) and (not best or price < tonumber(best.Credits)) then best = item end
    end
    if not best then return false, "nothing there sells for credits" end
    questLog("buying " .. tostring(best.DisplayName) .. " for " .. tostring(best.Credits) .. " credits")
    if not M.network:get("purchaseItem", best.ID, index, 1, "Credits", true) then return false, "you need " .. tostring(best.Credits) .. " credits" end
    return waitUntil(4, done), "the purchase did not count"
end
local function findPart(M, item, markers, done)
    local places, used = {}, {}
    local ok, list = pcall(Http.JSONDecode, Http, haveText or "[]")
    for _, name in ipairs(ok and type(list) == "table" and list or {}) do used[name] = true end
    for name, at in pairs(spots) do
        if name:sub(1, #item) == item and not used[name] then table.insert(places, Vector3.new(at[1], at[2], at[3])) end
    end
    for _, marker in pairs(markers or {}) do
        local place = placeOf(marker)
        if place then table.insert(places, place) end
    end
    for _, place in ipairs(places) do
        if done() then return true end
        questNote = "Looking for " .. label(item)
        if not goQuest(M, place + Vector3.new(0, 2.5, 0)) then break end
        task.wait(1)
        for _, prompt in ipairs(game:GetService("CollectionService"):GetTagged("CollectItemPrompt")) do
            local spawnName, part = prompt:FindFirstChild("SpawnName"), prompt.Parent
            local matching = spawnName and not prompt:GetAttribute("ClientValuable") and (spawnName.Value:sub(1, #item) == item or prompt.ObjectText == label(item))
            if questOn() and matching and part and part:IsA("BasePart") and prompt:IsDescendantOf(workspace) then
                if goQuest(M, part.Position + Vector3.new(0, 2.5, 0)) then fireproximityprompt(prompt); waitUntil(2, function() return not prompt:IsDescendantOf(workspace) end) end
                if waitUntil(1, done) then return true end
            end
        end
    end
    return waitUntil(1, done), "no unused " .. label(item) .. " was found"
end
local function deliver(M, done)
    local ignore = workspace:FindFirstChild("RaycastIgnore")
    local target = ignore and ignore:FindFirstChild("DeliveryDropoffAnchor")
    if not target then return nil end
    questNote = "Delivering"; task.wait(2)
    if not goQuest(M, target.Position + Vector3.new(0, 2.5, 0)) then return false, "it was stopped" end
    local prompt = target:FindFirstChild("DropoffPrompt", true)
    if prompt then fireproximityprompt(prompt) end
    return waitUntil(6, done), "the delivery was not accepted"
end
local function doStep(M, mission, preset, tracker, key)
    local channel, markers = tostring(tracker.channel), preset.compassMarkers
    local function done()
        return not mission.Parent or (mission:GetAttribute("tracker" .. key) or 0) >= (tracker.goal or 1)
    end
    local texts = {channel, tracker.description, preset.description}
    if channel:find("^races%.") then
        local id = channel:match("^races%.constant%.finished%.([%w_]+)") or channel:match("^races%.constant%.medalEarned%.([%w_]+)")
        if not id then return false, "I do not know this trial" end
        local ok, why = runTrial(M, id, done)
        return ok and waitUntil(4, done), ok and "the trial did not count" or why
    elseif channel:find("^discoverLandmarks%.") then
        local system, name = workspace:FindFirstChild("SystemParts"), channel:match("^discoverLandmarks%.(.+)$")
        local folder = system and system:FindFirstChild("MissionMarkers")
        local place = placeOf(folder and folder:FindFirstChild(name)) or placeOf(markers and markers[1])
        if not place then return false, "I could not find the place" end
        questNote = "Visiting a place"; goQuest(M, place)
        return waitUntil(4, done), "the visit did not count"
    elseif channel:find("^pickupItem%.") then return findPart(M, channel:match("^pickupItem%.(.+)$"), markers, done)
    elseif channel:find("^purchaseItem%.") then return buyFromShop(M, personFor({(channel:gsub("Shop", "")), tracker.description}, markers), done)
    elseif channel:find("^parkour%.") then
        questNote = "Doing a move"
        for _ = 1, math.clamp(tracker.goal or 1, 1, 30) do
            M.movement.events.parkour:Fire(channel:match("^parkour%.(.+)$"))
            if waitUntil(1.2, done) or not questOn() then break end
        end
        return waitUntil(3, done), "the move did not count"
    elseif channel:find("^questline%.") then return false, "it waits for another quest"
    elseif channel == "rank" then return false, "you need rank " .. tostring(tracker.goal) end
    if channel == "deliver" then
        local ok, why = deliver(M, done)
        if ok ~= nil then return ok, why end
        texts = {tracker.description, preset.description}
    elseif not channel:find("^dialog") then return false, "I do not know the step " .. channel end
    local npc = personFor(texts, markers)
    if not npc then return false, "I could not find who to talk to" end
    return talk(M, npc, done, 5), npc.Name .. " did not finish the step"
end
local function openStep(M)
    local best, bestIndex
    for _, mission in ipairs(M.data.runtime.Missions:GetChildren()) do
        local id = mission:GetAttribute("ID")
        if id and mission:GetAttribute("TimeLimit") == nil and (stuck[id] or 0) < tick() then
            presets[id] = presets[id] or M.network:get("missionPreset", id)
            local preset = presets[id]
            local index = mission:GetAttribute("Index") or 99
            -- "Leg Day" and "Learn Powerslide" belong to no quest line (live 2027-01-02).
            if type(preset) == "table" and (preset.questline or id:find("^ability") or id:find("^tutorial")) and preset.trackers and (not best or index < bestIndex) then best, bestIndex = mission, index end
        end
    end
    if not best then return nil end
    local id = best:GetAttribute("ID")
    local preset, first, firstKey = presets[id], nil, nil
    for key, tracker in pairs(preset.trackers) do
        if (best:GetAttribute("tracker" .. key) or 0) < (tracker.goal or 1) and (not first or (tracker.index or 99) < (first.index or 99)) then first, firstKey = tracker, key end
    end
    return best, preset, first, firstKey, id
end
local function questRound(M)
    if cfg.AutoTrials then
        local id, none = nextTrial(M)
        if id then
            trialTries[id] = (trialTries[id] or 0) + 1
            runTrial(M, id) -- A saved finish takes it off the list. Without one it gets three tries.
            return 1
        end
        questNote = none
        if not cfg.AutoQuest then return 5 end
    end
    local mission, preset, tracker, key, id = openStep(M)
    if mission then
        if not tracker then return 1 end -- Finished; the next one is on its way.
        local title = tostring(preset.objective) .. ": " .. tostring(tracker.description)
        questNote = title; questLog("quest " .. id .. ", " .. title .. " [" .. tostring(tracker.channel) .. "]")
        local ok, why = doStep(M, mission, preset, tracker, key)
        if not questOn() then return 0 end
        if ok then questLog("done " .. id); table.clear(visited); table.clear(tried)
        else
            stuck[id] = tick() + 120
            questNote = title .. ". Skipped for now: " .. tostring(why); questLog("skipped " .. id .. ": " .. tostring(why))
        end
        return ok and 1.5 or 2
    end
    for _, name in ipairs(GIVERS) do
        if (visited[name] or 0) < tick() then
            visited[name] = tick() + 600
            local npc = personFor({name})
            local count = #M.data.runtime.Missions:GetChildren()
            if npc then talk(M, npc, function() return #M.data.runtime.Missions:GetChildren() > count end, 1) end
            return 1
        end
    end
    questNote = next(stuck) and questNote or "No quest is open right now. Asking around again later"
    return 5
end
local function questTick()
    if not questOn() then
        if saySlot then restoreSay() end
        if not questBusy then questNote = "Off"; questFailed, refused, refusals = false, {}, 0; table.clear(stuck); table.clear(trialTries); table.clear(visited); table.clear(tried) end
        return
    end
    if questBusy or questFailed then return end
    questBusy = true
    task.spawn(function()
        local ok, err = pcall(function()
            while questOn() do
                local M = rawget(shared, "modules") or rawget(getrenv().shared, "modules")
                if not (M and M.data and M.data.runtime and M.network and M.dialog and M.gamemode and M.actor) then questNote = "Waiting for the game to load"; task.wait(1)
                elseif M.gamemode:isInRaceMode() then questNote = "Waiting for the race to end"; task.wait(1)
                else local rest = questRound(M); waitUntil(rest, function() return false end) end
            end
        end)
        restoreSay()
        if not ok then questNote = "Stopped by an error: " .. tostring(err); questLog(questNote); questFailed = true end
        questBusy = false
    end)
end
local nextRead = 0
local function sync()
    if not bridge.Parent then W.destroy(); return end
    tickCount += 1
    -- Attribute reads copy the whole text, so the slow-changing ones are read ten times a second, not every frame.
    local reading = tick() >= nextRead
    if reading then nextRead = tick() + 0.1 end
    if tickCount % 20 == 1 then bridge:SetAttribute("Beat", tostring(W) .. tickCount) end
    if status ~= lastStatus and (tickCount % 10 == 0 or lastStatus == nil) then
        bridge:SetAttribute("Status", status); lastStatus = status
    end
    local text = reading and bridge:GetAttribute("Config") or raw
    if text ~= raw then
        local ok, value = pcall(Http.JSONDecode, Http, text)
        raw = text; cfg = ok and value or {}
        cfg.ComboSpeed = cfg.MaxCombo and not cfg.MaxSpeed
        if cfg.MaxCombo then cfg.MaxSpeed, cfg.Endless, cfg.Perfect, cfg.BetterGrappler = true, true, true, true end
    end
    if craftNote ~= craftShown then bridge:SetAttribute("Craft", craftNote); craftShown = craftNote end
    if haveText ~= haveShown then bridge:SetAttribute("Have", haveText); haveShown = haveText end
    if trialText ~= trialShown then bridge:SetAttribute("Trials", trialText); trialShown = trialText end
    if questNote ~= questShown then bridge:SetAttribute("Quest", questNote); questShown = questNote end
    if #questLines > 0 and tickCount % 10 == 0 then
        questLogId += 1; bridge:SetAttribute("QuestLog", questLogId .. "\n" .. table.concat(questLines, "\n")); table.clear(questLines)
    end
    local spotsNow = spotsRaw
    if reading then spotsNow = bridge:GetAttribute("Spots") end
    if spotsNow ~= spotsRaw then
        spotsRaw = spotsNow
        local ok, value = pcall(Http.JSONDecode, Http, spotsNow)
        spots = ok and type(value) == "table" and value or {}
    end
    if bagCount ~= bagShown then bridge:SetAttribute("Bag", bagCount); bagShown = bagCount end
    if arrived then bridge:SetAttribute("Arrived", arrived); arrived = nil end
    local place = bridge:GetAttribute("Goto")
    if place ~= lastTrip then
        lastTrip = place
        local ok, goal = pcall(Http.JSONDecode, Http, place)
        trip = ok and goal or nil
    end
    local wantedSettings = lastRequest
    if reading then wantedSettings = bridge:GetAttribute("Request") end
    if wantedSettings ~= lastRequest then
        lastRequest = wantedSettings
        local ok, request = pcall(Http.JSONDecode, Http, wantedSettings)
        if ok and type(request) == "table" then task.spawn(applySettings, request) end
    end
end
while not W.closed do
    pcall(sync)
    if W.closed then break end
    if trip then
        local goal = trip; trip = nil
        if not pcall(travel, goal) then arrived = goal.id .. ":your character" end
    end
    pcall(craftTick); pcall(readHave); pcall(readTrials); pcall(questTick)
    if cfg.Active then
        local ok, value = pcall(step, dt)
        if value then status = value end
        if not ok then
            pcall(release); status = "Error: " .. tostring(value)
            task.wait(1)
        end
    else
        pcall(release); heldBefore = false; hookNote = ""; status = "All features are off"
    end
    dt = task.wait()
end
W.destroy()
]==]

local M = {build = BUILD_VERSION, cfg = CFG, ready = false, closed = false, status = "Starting"}
local Shell, bridge, workerActor
local conns, live, age, loggedKind = {}, {}, 0, nil
local beat, beatAt = nil, 0
local writer = Kit.configWriter({delay = 0.5, write = function()
    local ok, err = pcall(function() writefile(CONFIG_FILE, Http:JSONEncode(CFG)) end)
    if not ok then Log.err("config save failed"); return false, tostring(err) end
    return true
end})
local function push()
    if not bridge then return end
    local active = false
    for _, key in ipairs(FEATURES) do active = active or CFG[key] end
    local out = table.clone(CFG)
    out.Before = nil
    out.Active = active
    bridge:SetAttribute("Config", Http:JSONEncode(out))
end
local requestId, busyUntil, settingsStatus, lastReply = 0, 0, "Nothing changed yet", nil
local function request(items, restore)
    if not workerActor or os.clock() < busyUntil then return end
    if next(items) == nil then settingsStatus = "Nothing to restore"; return end
    requestId += 1; busyUntil = os.clock() + 10; settingsStatus = "Changing settings..."
    bridge:SetAttribute("Request", Http:JSONEncode({id = requestId, items = items, restore = restore}))
end
local function optimize()
    local items = {}
    for id, value in pairs(OPTIMAL) do items[id] = {value = value} end
    request(items, false)
end
local function restoreSettings()
    local items = {}
    for id, old in pairs(CFG.Before) do items[id] = {value = old, expect = OPTIMAL[id]} end
    request(items, true)
end
local function readReply()
    local text = bridge and bridge:GetAttribute("Reply")
    if text == nil or text == lastReply then return end
    lastReply = text
    local ok, reply = pcall(Http.JSONDecode, Http, text)
    if not ok or type(reply) ~= "table" or reply.id ~= requestId then return end
    if not reply.restore then
        for id, old in pairs(reply.before) do CFG.Before[id] = old end
    elseif reply.done and not reply.error and reply.failed == 0 then CFG.Before = {} end
    writer.save()
    if not reply.done then return end
    busyUntil = 0
    if reply.error then settingsStatus = "The game is still loading. Try again."
    elseif reply.failed > 0 then settingsStatus = reply.failed .. " settings did not change. Try again."
    elseif reply.restore then settingsStatus = "Your settings are back"
    else settingsStatus = reply.changed == 0 and "Already optimal" or reply.changed .. " settings changed" end
    Log.info("settings: " .. settingsStatus)
end
local function findActor()
    local found = game:GetService("ReplicatedFirst"):FindFirstChild("GameActor")
    if found or type(getactors) ~= "function" then return found end
    for _, actor in ipairs(getactors()) do if actor.Name == "GameActor" then return actor end end
    return nil
end
local function update()
    push()
    if not workerActor then
        if type(run_on_actor) ~= "function" then M.status = "This executor cannot reach the game's actor"
        else
            local actor = findActor()
            if actor then
                workerActor = actor; beatAt = os.clock()
                local ok, err = pcall(run_on_actor, actor, WORKER, bridge)
                if not ok then M.status = "Could not start: " .. tostring(err) end
            else M.status = "Waiting for the game to load" end
        end
    end
    local nowBeat = bridge:GetAttribute("Beat")
    if nowBeat ~= beat then beat = nowBeat; beatAt = os.clock()
    elseif workerActor and os.clock() - beatAt > 5 then -- The new worker first undoes the old one's changes.
        workerActor = nil; bridge:SetAttribute("Status", "Restarting"); Log.info("worker stopped answering, restarting it")
    end
    M.status = bridge:GetAttribute("Status") or M.status
    readReply()
    -- Grapple notes change with every throw. Logging them wrote to disk in the middle of a move.
    local kind = M.status:gsub(" Grapple %l+[%l ]*%.", ""):gsub("[%d%.]+", "")
    if kind ~= loggedKind then loggedKind = kind; Log.info("status: " .. M.status) end
end
local questStatus, questLogRaw = "Off", nil
local function readQuest()
    questStatus = bridge and bridge:GetAttribute("Quest") or "Off"
    local text = bridge and bridge:GetAttribute("QuestLog")
    if text and text ~= questLogRaw then
        questLogRaw = text
        for line in text:gmatch("\n([^\n]+)") do Log.info("quest: " .. line) end
    end
    if questStatus:sub(1, 7) == "Stopped" and (CFG.AutoQuest or CFG.AutoTrials) then CFG.AutoQuest, CFG.AutoTrials = false, false; writer.save() end
end
local craftStatus = "Off"
local function readCraft()
    local text = bridge and bridge:GetAttribute("Craft") or "Off"
    if text == craftStatus then return end
    craftStatus = text; Log.info("craft: " .. text)
    if CFG.AutoCraft and text:sub(1, 7) == "Stopped" then CFG.AutoCraft = false; writer.save() end
end
local function setAll(value)
    for _, key in ipairs(FEATURES) do CFG[key] = value end
    for _, key in ipairs(VISUALS) do CFG[key] = value end
    if not value then CFG.AutoCollect, CFG.AutoCraft, CFG.AutoQuest, CFG.AutoTrials = false, false, false, false end
    writer.save(); push()
end
local function panic() setAll(false) end

-- ESP. Characters past about 450 studs stream out, but the server keeps every player's place in the
-- Player attribute "Position" (read by 0279:63; live 2026-12-27: all 20 others had it, 8 without a character).
local Players = game:GetService("Players")
local Tags = game:GetService("CollectionService")
local espGui, marks, espAge = nil, {}, 1
-- The game's own rarity names and colours (0630:346-361). Epic is lighter here, so it reads as text.
local RARITY = {
    [0] = {"Common", Color3.fromRGB(175, 175, 175)}, {"Uncommon", Color3.fromRGB(102, 255, 102)},
    {"Rare", Color3.fromRGB(64, 255, 255)}, {"Epic", Color3.fromRGB(180, 105, 255)},
    {"Legendary", Color3.fromRGB(255, 255, 38)}, {"Ultimate", Color3.fromRGB(255, 60, 60)},
}
-- Gear parts carry no rarity number, only the game's rarity colour on their prompt (0516:5200-5221).
local GAME_COLORS = {["102,255,102"] = 1, ["64,255,255"] = 2, ["136,0,255"] = 3, ["255,255,38"] = 4, ["255,0,0"] = 5}
local function rarityOf(prompt)
    local color = prompt:GetAttribute("ObjectTextColor")
    return prompt:GetAttribute("Rarity") or typeof(color) == "Color3" and GAME_COLORS[string.format("%d,%d,%d",
        math.round(color.R * 255), math.round(color.G * 255), math.round(color.B * 255))] or nil
end
-- Gifts have three tiers: Presents, PresentsRare, PresentsRarest (0263:23).
local GIFTS = {{"Common gift", RARITY[0][2]}, {"Rare gift", RARITY[2][2]}, {"Rarest gift", RARITY[4][2]}}
local function clearEsp()
    if espGui then espGui:Destroy(); espGui = nil end
    table.clear(marks)
end
local function setMark(key, color)
    local row = marks[key]
    if not row then
        local label = Instance.new("TextLabel")
        label.BackgroundTransparency = 1; label.AnchorPoint = Vector2.new(0.5, 1)
        label.Size = UDim2.fromOffset(220, 32); label.Font = Enum.Font.GothamBold; label.TextSize = 13
        label.TextStrokeTransparency = 0.4; label.Visible = false; label.Parent = espGui
        row = {label = label}; marks[key] = row
    end
    row.seen = true
    if row.color ~= color then row.color = color; row.label.TextColor3 = color end
    return row
end
local function dropMark(key)
    local row = marks[key]
    row.label:Destroy()
    if row.glow then row.glow:Destroy() end
    marks[key] = nil
end
-- Routers and transceivers load only near you, so a found one keeps its mark for this session.
-- The game switches the prompt off once you have activated it (0327:842-932,602-665).
local PLACES = {RouterPrompt = "XP router", RadarPrompt = "Transceiver"}
local found = {}
local function findPlaces()
    for tag, name in pairs(PLACES) do
        for _, prompt in ipairs(Tags:GetTagged(tag)) do
            local part = prompt.Parent
            if part and part:IsA("BasePart") and prompt:IsDescendantOf(workspace) then
                local id = string.format("%s %d %d %d", tag, part.Position.X, part.Position.Y, part.Position.Z)
                found[id] = prompt.Enabled and {name = name, place = part.Position} or nil
            end
        end
    end
    for id, spot in pairs(found) do
        local row = setMark(id, Color3.fromRGB(255, 150, 40))
        row.place = spot.place; row.name = spot.name; row.extra = ""
    end
    local folder = workspace:FindFirstChild("RaycastIgnore") -- Ability unlocks have no tag (0516:5593-5625).
    for _, part in ipairs(folder and folder:GetChildren() or {}) do
        local prompt = part:IsA("BasePart") and part:FindFirstChildOfClass("ProximityPrompt")
        if prompt and prompt.ObjectText == "Ability Unlock" and prompt.Enabled then
            local row = setMark(prompt, RARITY[3][2])
            row.place = part.Position; row.name = "Ability: " .. prompt.ActionText; row.extra = ""
        end
    end
end
-- Time trials you have no platinum on. The worker reads the records; colours are the game's own (0884), Impossible lightened.
local LEVELS = {
    Basic = Color3.fromRGB(17, 180, 255), Moderate = Color3.fromRGB(33, 255, 48), Tough = Color3.fromRGB(255, 248, 39),
    Advanced = Color3.fromRGB(255, 163, 35), Insane = Color3.fromRGB(255, 47, 32), Extreme = Color3.fromRGB(255, 32, 196),
    Impossible = Color3.fromRGB(170, 40, 45),
}
local trialRaw, trials = nil, {}
local function findTrials()
    local text = bridge and bridge:GetAttribute("Trials")
    if text and text ~= trialRaw then
        trialRaw = text
        local ok, list = pcall(Http.JSONDecode, Http, text)
        trials = ok and type(list) == "table" and list or {}
        Log.info("trials without platinum: " .. #trials)
    end
    for _, trial in ipairs(trials) do
        local row = setMark("trial " .. trial.id, LEVELS[trial.level] or Color3.fromRGB(255, 255, 255))
        row.place = Vector3.new(trial.x, trial.y, trial.z); row.name = trial.name .. "  " .. tostring(trial.level)
        row.extra = trial.best > 0 and string.format("  %.2f s, plat %g s", trial.best, trial.platinum) or string.format("  plat %g s", trial.platinum)
    end
end
-- Accessory effects. Local only: other players still see yours. The game's own AccessoryVFX setting only makes them
-- see-through in first person (0541:930-945), and turns Fire and Sparkles back on, so this repeats every 0.2 s.
local EFFECTS = {ParticleEmitter = true, Trail = true, Beam = true, Fire = true, Smoke = true, Sparkles = true,
    PointLight = true, SpotLight = true, SurfaceLight = true, BillboardGui = true, SurfaceGui = true, Highlight = true}
local hiddenEffects, ownEffects, effectsOf, effectsAt = {}, {}, nil, 0
local function showEffects()
    for effect in pairs(hiddenEffects) do pcall(function() effect.Enabled = true end) end
    table.clear(hiddenEffects)
end
local function hideEffects()
    if M.closed or not CFG.HideVFX then if next(hiddenEffects) then showEffects() end return end
    local character = Players.LocalPlayer.Character
    -- Searching the whole outfit is the slow part, so that runs every 2 s and only the found effects are checked in between.
    if character ~= effectsOf or os.clock() - effectsAt >= 2 then
        effectsOf, effectsAt = character, os.clock()
        table.clear(ownEffects)
        for effect in pairs(hiddenEffects) do if not effect.Parent then hiddenEffects[effect] = nil end end
        for _, accessory in ipairs(character and character:GetChildren() or {}) do
            if accessory:IsA("Accessory") then
                for _, effect in ipairs(accessory:GetDescendants()) do
                    if EFFECTS[effect.ClassName] then table.insert(ownEffects, effect) end
                end
            end
        end
    end
    for _, effect in ipairs(ownEffects) do
        if effect.Enabled then
            effect.Enabled = false; hiddenEffects[effect] = true
            if effect.ClassName == "ParticleEmitter" or effect.ClassName == "Trail" then effect:Clear() end
        end
    end
end
-- Every glowing character is drawn a second time, so only the closest few glow. All keep their label.
local GLOWS, GLOW_RANGE = 6, 400
local function glowNearest()
    local from, near = workspace.CurrentCamera.CFrame.Position, {}
    for _, row in pairs(marks) do
        row.gap = row.body and row.part and (row.part.Position - from).Magnitude or math.huge
        if row.gap <= GLOW_RANGE then table.insert(near, row) end
    end
    table.sort(near, function(a, b) return a.gap < b.gap end)
    for index, row in ipairs(near) do
        row.glowing = index <= GLOWS
        if row.glowing then
            if not row.glow then
                row.glow = Instance.new("Highlight"); row.glow.FillTransparency = 0.75
                row.glow.FillColor = Color3.fromRGB(90, 170, 255); row.glow.Parent = espGui
            end
            if row.glow.Adornee ~= row.body then row.glow.Adornee = row.body end
        end
    end
    for _, row in pairs(marks) do
        if row.glow and not (row.glowing and row.gap <= GLOW_RANGE) then row.glow:Destroy(); row.glow = nil end
    end
end
local function findTargets()
    for _, row in pairs(marks) do row.seen = false end
    if CFG.PlayerESP then
        for _, player in ipairs(Players:GetPlayers()) do
            if player ~= Players.LocalPlayer then
                local character = player.Character
                local root = character and character:IsDescendantOf(workspace) and character:FindFirstChild("HumanoidRootPart")
                local place = player:GetAttribute("Position")
                if root or typeof(place) == "Vector3" then
                    local row = setMark(player, Color3.fromRGB(255, 255, 255))
                    row.part = root or nil; row.place = place; row.name = player.DisplayName
                    local health, full = character and character:GetAttribute("CurrentHealth"), character and character:GetAttribute("MaxHealth")
                    row.extra = type(health) == "number" and type(full) == "number" and health < full
                        and string.format("  %d hp", health) or ""
                    row.body = root and character or nil
                end
            end
        end
    end
    if CFG.LootESP then
        for _, gift in ipairs(Tags:GetTagged("WorldReward")) do
            if gift:IsDescendantOf(workspace) and gift:IsA("PVInstance") then
                local tier = GIFTS[gift:GetAttribute("Tier")] or {"Gift", Color3.fromRGB(255, 255, 255)}
                local row = setMark(gift, tier[2])
                row.place = gift:GetPivot().Position; row.name = tier[1]; row.extra = ""
            end
        end
        for _, prompt in ipairs(Tags:GetTagged("CollectItemPrompt")) do
            local item, rarity, part = prompt:GetAttribute("ItemName") or prompt.ObjectText, rarityOf(prompt), prompt.Parent
            if item and item ~= "" and (rarity ~= 0 or CFG.CommonESP) and part and part:IsA("BasePart") and part:IsDescendantOf(workspace) then
                local kind = RARITY[rarity]
                local row = setMark(prompt, kind and kind[2] or Color3.fromRGB(255, 255, 255))
                row.place = part.Position; row.name = kind and item .. "  " .. kind[1] or tostring(item); row.extra = ""
            end
        end
    end
    if CFG.PlacesESP then findPlaces() end
    if CFG.TrialESP then findTrials() end
    for key, row in pairs(marks) do if not row.seen then dropMark(key) end end
    glowNearest()
end
-- Auto collect. Loot exists only in loaded areas. Standing somewhere loads 350 studs or more, but asking for a far
-- area loads about 64 and blocks when the queue is full (live 2026-12-27). So it first teleports over the whole map
-- to see all loot (never by many requests: after about 200 of them all later ones hang until you rejoin, live
-- 2027-01-02), then collects: gear, permanent unlocks, Epic and up, Rare, the rest. Loot close by goes along.
local STOPS = "" -- 1,300 loot spots seen live, thinned to places at most 300 studs away from each of them.
    .. "4754,515,132 1787,574,2680 3536,354,550 4669,373,-121 3864,244,-1309 3814,355,-138 4335,348,-557 2705,325,-304 2017,240,1012 "
    .. "2752,413,913 2055,276,-1153 3421,227,-1033 4182,246,210 4276,272,-950 1353,413,1094 1836,424,663 2279,524,2450 4508,708,-130 "
    .. "1089,830,463 1443,440,-1444 3060,236,-2439 1864,541,1924 3557,578,715 2393,117,-1591 2333,429,-965 1547,208,-1982 4919,544,492 "
    .. "4069,357,-1076 2072,387,1366 3290,189,235 1824,506,-2721 4397,248,671 3088,319,1074 5575,1074,-715 4327,555,-112 3290,127,-1450 "
    .. "4168,212,-1798 3852,295,302 4876,851,93 2362,549,1190 1380,946,1284 1688,958,945 2422,652,637 2154,358,-743 4810,188,92 "
    .. "1780,131,-1731 1735,610,-1279 3599,363,-1686 2091,363,556 3033,462,554 1522,820,519 5503,1005,-313 3283,578,797 1594,489,-2042 "
    .. "1407,519,206 3885,173,1284 4895,266,413 2113,282,1944 4472,595,-392 1662,249,-233 1194,512,2927 3128,280,-2204 1765,230,2186 "
    .. "4490,222,1288 1749,270,-2558 1297,334,1612 2587,296,-999 2687,366,1185 3473,205,-2112 2559,274,-2517 5234,712,-897 4902,428,-567 "
    .. "1180,577,-1103 1456,407,2112 3704,314,-902 2121,557,735 3770,174,-2314 3599,305,-144 1530,231,-1504 1806,700,-684 4238,422,-1309 "
    .. "2533,417,494 1515,273,1174 2263,278,1390 2232,302,-1334 3604,761,870 1916,726,1930 3626,336,251 3269,362,-1019 4985,630,0 "
    .. "4748,851,-92 4532,823,97 4046,292,-592 3655,788,-378 4620,297,-1684 "
local GEAR = "" -- Gear spots seen live. New ones are added to SPOTS_FILE.
    .. "BoundingFluctuator_A=1231,867,-960 ClothSpawn_A=2997,431,547 GrapplerPart1Spawn_D=3365,359,-188 GrapplerPart3Spawn_A=1862,389,2663 "
    .. "GrapplerPart4Spawn_A=2135,830,2456 GripTape_B=3381,386,702 GripTape_C=1921,508,-2455 MagneticCoil_A=3742,275,-88 "
    .. "MagnetomotiveCalibrator_A=2575,234,1059 PulseGenerator_B=1329,568,396 PulseGenerator_C=1856,455,2695 PulseGenerator_D=2945,324,1103 "
    .. "PulseGenerator_E=2663,541,600 RailTrigger_A=4979,642,-7 SlickWrap_A=4583,401,334 TensionCompressorSpawn1=1734,645,-1315 "
    .. "WorkGloves_A=1842,360,417 "
local SPOTS_FILE = "parkour_reborn_spots.json"
local stops, gearSpots, have = {}, {}, {}
for x, y, z in STOPS:gmatch("(%-?%d+),(%-?%d+),(%-?%d+)") do
    table.insert(stops, {place = Vector3.new(tonumber(x), tonumber(y), tonumber(z))})
end
for name, x, y, z in GEAR:gmatch("([%w_]+)=(%-?%d+),(%-?%d+),(%-?%d+)") do gearSpots[name] = Vector3.new(tonumber(x), tonumber(y), tonumber(z)) end
pcall(function()
    for name, at in pairs(Http:JSONDecode(readfile(SPOTS_FILE))) do
        if type(name) == "string" and type(at) == "table" and type(at[1]) == "number" and type(at[2]) == "number" and type(at[3]) == "number" then
            gearSpots[name] = Vector3.new(at[1], at[2], at[3])
        end
    end
end)
local function spotsJson()
    local out = {}
    for name, at in pairs(gearSpots) do out[name] = {at.X, at.Y, at.Z} end
    return Http:JSONEncode(out)
end
local function learnSpots()
    local new = 0
    for _, spot in ipairs(Tags:GetTagged("ItemSpawn")) do
        if spot:IsA("PVInstance") and spot:IsDescendantOf(workspace) and not gearSpots[spot.Name] then
            gearSpots[spot.Name] = spot:GetPivot().Position; new += 1
        end
    end
    if new == 0 then return end
    pcall(function() writefile(SPOTS_FILE, spotsJson()) end)
    Log.info(new .. " new gear spots found")
end
local haveRaw
local function readHave()
    local text = bridge and bridge:GetAttribute("Have")
    if text and text == haveRaw then return true end
    local ok, list = pcall(function() return Http:JSONDecode(text) end)
    if not ok or type(list) ~= "table" then return false end
    haveRaw = text
    table.clear(have)
    for _, name in ipairs(list) do have[name] = true end
    return true
end
local collectNote, collecting, tripId, collected = "Off", false, 0, 0
local loot, skip, pending = {}, {}, {} -- pending: pressed, answer not seen yet.
local function wantsLoot() return CFG.AutoCollect and not M.closed end
local GEAR_RANK, PERMANENT_RANK, RARE_RANK = 10, 8, 2 -- Loot itself ranks 0 to 5.
-- The bag holds 500 valuables (0492:393-410). Places are kept for all Rare loot seen, and never less than 50.
local BAG_LIMIT, BAG_RESERVE = 500, 50
local rareLeft, valuablesLeft = 0, 0
local function bagRoom(rank)
    local count = bridge and bridge:GetAttribute("Bag") or 0
    return (rank >= RARE_RANK and BAG_LIMIT or BAG_LIMIT - math.max(BAG_RESERVE, rareLeft)) - count
end
-- Loot far from every stop means a part of the map no stop shows, so it becomes a stop itself.
local function coverPlace(place)
    local near = math.huge
    for _, stop in ipairs(stops) do near = math.min(near, (stop.place - place).Magnitude) end
    if near > 310 and near < math.huge and #stops < 200 then table.insert(stops, {place = place}) end
end
local function noteLoot()
    for _, item in pairs(loot) do item.live = nil end
    local function add(id, live, place, name, rank, valuable)
        if pending[id] or (skip[id] or 0) > os.clock() then return end
        if live and not loot[id] then coverPlace(place) end
        loot[id] = {live = live, place = place, name = name, rank = rank, valuable = valuable}
    end
    learnSpots(); readHave()
    for name, place in pairs(gearSpots) do
        if have[name] then loot[name] = nil else add(name, nil, place, "gear", GEAR_RANK) end
    end
    for _, prompt in ipairs(Tags:GetTagged("CollectItemPrompt")) do
        local spawnName, part = prompt:FindFirstChild("SpawnName"), prompt.Parent
        if spawnName and spawnName.Value ~= "" and part and part:IsA("BasePart") and prompt:IsDescendantOf(workspace) then
            -- Gear parts come once per account, so they go before everything else.
            local rank = (rarityOf(prompt) or 0) + (prompt:GetAttribute("ClientValuable") and 0 or GEAR_RANK)
            add(spawnName.Value, prompt, part.Position, prompt.ObjectText, rank, prompt:GetAttribute("ClientValuable") ~= nil)
        end
    end
    -- Permanent unlocks: the game's own handlers send unlockAbility, unlockSpawnRegion and activateXPRouter.
    local function addPermanent(prompt, name, extra)
        local part = prompt.Parent
        -- Unused copies wait far below the map (one at y -2835 live), so those are left alone.
        if not (part and part:IsA("BasePart") and prompt:IsDescendantOf(workspace) and part.Position.Y > -200) then return end
        local at = part.Position
        local id = string.format("%s %d %d %d", name, at.X, at.Y, at.Z)
        if prompt.Enabled then add(id, prompt, at, name, PERMANENT_RANK + extra) else loot[id] = nil end
    end
    local folder = workspace:FindFirstChild("RaycastIgnore")
    for _, part in ipairs(folder and folder:GetChildren() or {}) do
        local prompt = part:IsA("BasePart") and part:FindFirstChildOfClass("ProximityPrompt")
        if prompt and prompt.ObjectText == "Ability Unlock" then addPermanent(prompt, "Ability " .. prompt.ActionText, 0.2) end
    end
    for _, prompt in ipairs(Tags:GetTagged("RadarPrompt")) do addPermanent(prompt, "Transceiver", 0.1) end
    for _, prompt in ipairs(Tags:GetTagged("RouterPrompt")) do addPermanent(prompt, "XP router", 0) end
    for _, gift in ipairs(Tags:GetTagged("WorldReward")) do
        local left = (gift:GetAttribute("ExpiresAt") or math.huge) - workspace:GetServerTimeNow()
        if gift:IsDescendantOf(workspace) and gift:IsA("PVInstance") and left > 5 then
            local tier = gift:GetAttribute("Tier")
            add("gift " .. tostring(gift:GetAttribute("GiftId")), gift, gift:GetPivot().Position,
                GIFTS[tier] and GIFTS[tier][1] or "Gift", ({0, 2, 4})[tier] or 0)
        end
    end
    rareLeft, valuablesLeft = 0, 0
    for _, item in pairs(loot) do
        if item.valuable then
            valuablesLeft += 1
            if item.rank >= RARE_RANK then rareLeft += 1 end
        end
    end
end
local function myPlace()
    local character = Players.LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    return root and root.Position
end
local function groupOf(rank)
    return rank >= GEAR_RANK and 5 or rank >= PERMANENT_RANK and 4 or rank >= 3 and 3 or rank >= RARE_RANK and 2 or 1
end
-- The nearest of the best group. But coming back to an area means loading it again, so what is loaded within
-- CLEAR_RANGE goes first, unless gear is waiting. Common loot only joins that when the bag can hold all loot seen.
local CLEAR_RANGE, clearing = 200, false -- clearing: the last press was here.
local function bestLoot()
    local from = myPlace()
    local lowest = bagRoom(RARE_RANK) >= valuablesLeft and 0 or RARE_RANK
    local bestId, best, bestGroup, bestFar, nearId, near, nearFar = nil, nil, 0, 0, nil, nil, CLEAR_RANGE
    local later = false -- Something refused a moment ago gets another try soon.
    for id, item in pairs(loot) do
        if (skip[id] or 0) > os.clock() then later = later or not item.valuable or bagRoom(item.rank) > 0
        elseif not item.valuable or bagRoom(item.rank) > 0 then
            local far, group = from and (item.place - from).Magnitude or 0, groupOf(item.rank)
            if not best or group > bestGroup or group == bestGroup and far < bestFar then
                bestId, best, bestGroup, bestFar = id, item, group, far
            end
            if item.live and item.rank >= lowest and far < nearFar then nearId, near, nearFar = id, item, far end
        end
    end
    if near and clearing and bestGroup < 5 then return nearId, near end
    return bestId, best, later
end
-- Returns true at the spot, or what it is waiting for.
local function goTo(place, keepGoing)
    if not bridge then return "the game to load" end
    tripId += 1
    bridge:SetAttribute("Goto", Http:JSONEncode({id = tripId, x = place.X, y = place.Y + 2.5, z = place.Z}))
    local deadline = os.clock() + 3
    while (keepGoing or wantsLoot)() and os.clock() < deadline do
        task.wait()
        local id, answer = tostring(bridge and bridge:GetAttribute("Arrived")):match("^(%d+):(.+)$")
        if tonumber(id) == tripId then return answer == "ok" or answer end
    end
    return "the game to answer"
end
local function waitFor(seconds, check, step) -- Without a step it checks every frame.
    local deadline = os.clock() + seconds
    while wantsLoot() and os.clock() < deadline do
        if check() then return true end
        task.wait(step)
    end
    return false
end
-- Live 2026-12-27: the server answers a pickup in about 60 ms, and 66 of 69 loaded items had another within 9 studs.
-- `settle` is how long the server gets to see you arrive. It and `batchLimit` back off when a pickup is refused.
-- `careful` counts the pickups that still wait for their answer before moving on, after a refusal.
local SETTLE, REACH = 0.1, 7
local settle, batchLimit, careful, hasty, failures = SETTLE, 10, 0, 0, 0
local function tierName(rank)
    return rank >= GEAR_RANK and "[gear]" or rank >= PERMANENT_RANK and "[permanent]" or rank >= RARE_RANK and "[rare]" or "[common]"
end
local function took(id, item)
    loot[id] = nil; skip[id] = os.clock() + (item.rank >= PERMANENT_RANK and 300 or 60); collected += 1
    Log.info("collected " .. tierName(item.rank) .. " " .. item.name)
end
local function failed(id, item, waited, answer) -- `waited` is the settle time this press had; several can fail together.
    Log.info(string.format("pickup failed %s %s after %.2f s, %s, bag %s", tierName(item.rank), item.name, waited,
        answer or "no answer", tostring(bridge and bridge:GetAttribute("Bag"))))
    local slow = waited >= 0.45
    loot[id] = not slow and item or nil; skip[id] = os.clock() + (slow and 300 or 2) -- Too soon is worth another try.
    clearing = false
    settle = math.min(0.5, math.max(settle, waited + 0.1)); careful = 10
    -- An unlock can have its own conditions and a full bag refuses loot, so those do not count.
    if slow and (item.rank < PERMANENT_RANK or item.rank >= GEAR_RANK) and bagRoom(RARE_RANK) > 5 then failures += 1 end
end
-- Looks at the answers to what was pressed. A used prompt disappears, an XP router only switches off (0367:876-905).
local function confirm()
    local waiting = 0
    for id, sent in pairs(pending) do
        local item, age, live = sent.item, os.clock() - sent.at, sent.live
        local gone, done = not live:IsDescendantOf(workspace), nil
        if sent.switch then
            if gone or age > 0.5 and not live.Enabled then done = true elseif age > 1 then done = false end
        elseif gone then done = true
        elseif not live.Enabled then sent.off = true; if age > 1.5 then done = false end
        elseif sent.off or age > 1.5 then done = false end -- The game switches it back on when refused (0532:487).
        if done == nil then waiting += 1
        else
            pending[id] = nil
            if done then
                took(id, item); failures = 0; careful = math.max(0, careful - 1)
                settle = math.max(0.06, settle - 0.002)
            else
                if sent.hasty then hasty += 1 end
                if sent.extra then
                    loot[id] = item; skip[id] = os.clock() + 5; batchLimit = math.max(1, batchLimit // 2); careful = 10
                    Log.info("batch refused, now at most " .. batchLimit)
                else failed(id, item, sent.settle, sent.off and live.Enabled and "refused by the server" or nil) end
            end
        end
    end
    return waiting == 0
end
-- Where to stand for an item so that the most other loot is in reach too.
local function standFor(item, usable)
    local best, most = item.place, 0
    local function try(place)
        local root, count = place + Vector3.new(0, 2.5, 0), 0
        if (item.place - root).Magnitude > 5.5 then return end
        for _, other in ipairs(usable) do if (other.place - root).Magnitude <= 5.5 then count += 1 end end
        if count > most then best, most = place, count end
    end
    try(item.place)
    for _, other in ipairs(usable) do try((item.place + other.place) / 2) end
    return best
end
-- "sent" (confirm reads the answer), "got", "gone" (nothing there any more), "failed" or "wait".
-- Also takes other loot in reach, from `lowest` rank up.
local function grab(id, item, lowest)
    collectNote = string.format("%d left on the map. Going to %s. %d collected", valuablesLeft, item.name, collected)
    local function batchable(other)
        return other.rank >= lowest and (other.rank < PERMANENT_RANK or other.rank >= GEAR_RANK)
    end
    local usable = {}
    if batchable(item) then
        for otherId, other in pairs(loot) do
            if otherId ~= id and other.live and batchable(other) and (other.place - item.place).Magnitude <= 12 then table.insert(usable, other) end
        end
    end
    local stand = standFor(item, usable)
    local there = goTo(stand)
    if there ~= true then collectNote = "Waiting for " .. there; return "wait" end
    local arrivedAt = os.clock()
    local function loaded() return item.live and item.live:IsDescendantOf(workspace) end
    if not loaded() and not waitFor(item.rank >= PERMANENT_RANK and 2.5 or 1.5, function()
        noteLoot(); item = loot[id] or item
        return loaded()
    end, 0.03) then return "gone" end
    task.wait(math.max(settle - (os.clock() - arrivedAt), 0))
    if not wantsLoot() then return "wait" end
    local live, here = item.live, myPlace()
    if not loaded() then return "gone" end
    if here and (here - item.place).Magnitude > REACH then
        if goTo(item.place) ~= true then return "wait" end
        task.wait(settle)
    end
    local router = item.rank == PERMANENT_RANK
    if item.rank > PERMANENT_RANK and item.rank < GEAR_RANK then -- The game switches it off, and on again if refused.
        local function used() return not live:IsDescendantOf(workspace) or not live.Enabled end
        fireproximityprompt(live)
        if not waitFor(4, used) then return "failed" end
        waitFor(0.35, function() return not used() end)
        return used() and "got" or "failed"
    end
    if not live:IsA("ProximityPrompt") then -- Gifts are taken by walking into them.
        return waitFor(3, function() return not live:IsDescendantOf(workspace) end) and "got" or "failed"
    end
    noteLoot()
    here = myPlace() or item.place
    local waiting = 0
    for _ in pairs(pending) do waiting += 1 end
    local quick = careful == 0 and hasty < 3 and waiting < 4 -- No more blind presses while answers are late.
    local batch, count, room = {}, 1, item.valuable and bagRoom(item.rank) - 1 or math.huge
    for otherId, other in pairs(router and {} or loot) do
        if otherId ~= id and count < batchLimit and (skip[otherId] or 0) <= os.clock() and other.live and other.live:IsA("ProximityPrompt") and batchable(other)
            and (other.place - here).Magnitude <= REACH
            and (not other.valuable or room > 0 and bagRoom(other.rank) > count) then
            batch[otherId] = other; count += 1
            if other.valuable then room -= 1 end
        end
    end
    local function press(pressId, target, prompt, extra)
        fireproximityprompt(prompt)
        loot[pressId] = nil; pending[pressId] = {item = target, live = prompt, at = os.clock(), extra = extra, switch = router, hasty = quick, settle = settle}
    end
    clearing = true; press(id, item, live)
    for otherId, other in pairs(batch) do press(otherId, other, other.live, true) end
    -- The pickup call leaves before the next teleport does, so the answer may come while already on the way.
    if quick then task.wait(0.05) else waitFor(1.6, confirm) end
    return "sent"
end
local function nextStop()
    local from, best, bestFar, seen = myPlace(), nil, nil, 0
    for _, stop in ipairs(stops) do
        local far = from and (stop.place - from).Magnitude or 0
        if stop.seen then seen += 1 elseif not best or far < bestFar then best, bestFar = stop, far end
    end
    return best, seen
end
local function explore(stop, seen)
    collectNote = string.format("Looking at the whole map first, %d of %d places. %d loot seen", seen, #stops, valuablesLeft)
    local there = goTo(stop.place)
    if there ~= true then collectNote = "Waiting for " .. there; return false end
    local count, changed, started = -1, os.clock(), os.clock()
    -- Live 2027-01-02, 50 s: loot starts to load after about 0.1 s and the last comes after 0.3-0.9 s.
    waitFor(1.5, function() -- Until nothing new has loaded for a moment.
        local now = #Tags:GetTagged("CollectItemPrompt") + #Tags:GetTagged("ItemSpawn") + #Tags:GetTagged("RouterPrompt")
        if now ~= count then count = now; changed = os.clock() end
        return os.clock() - changed > 0.2 and os.clock() - started > 0.4
    end)
    stop.seen = true
    return true
end
local function collectLoop()
    local wasFull, started, scanned = false, os.clock(), false
    clearing = false; settle, batchLimit, careful, hasty, failures = SETTLE, 10, 0, 0, 0
    for _, stop in ipairs(stops) do stop.seen = nil end
    collected = 0; table.clear(loot); table.clear(skip); table.clear(pending)
    waitFor(3, readHave)
    while wantsLoot() do
        confirm(); noteLoot()
        if failures >= 5 then
            CFG.AutoCollect = false; writer.save()
            collectNote = "Stopped: 5 pickups in a row failed. Your bag may be full, or the game refused them"
            Log.info(collectNote); return
        end
        local stop, seen = nextStop()
        local full = bagRoom(RARE_RANK) <= 0
        if full ~= wasFull then wasFull = full; Log.info(full and "bag full, only gear and unlocks now" or "bag has room again") end
        if stop then
            if not explore(stop, seen) then task.wait(1) end
        else
            if not scanned then
                scanned = true
                Log.info(string.format("map seen in %.0f s: %d places, %d loot, %d of it rare or better", os.clock() - started, #stops, valuablesLeft, rareLeft))
            end
            local id, item, later = bestLoot()
            if not item then
                if later or next(pending) then task.wait()
                else
                    Log.info(string.format("round done in %.0f s, %d collected", os.clock() - started, collected))
                    collectNote = collected .. " collected. " .. (full and "Bag full: sell your valuables at a shop" or "Whole map done, going round again in 10 s")
                    waitFor(10, function() return false end, 0.1)
                    for _, old in ipairs(stops) do old.seen = nil end
                    scanned = false; started = os.clock()
                end
            else
                local result = grab(id, item, 0)
                if result == "wait" then task.wait(1)
                elseif result == "got" then took(id, item); failures = 0; clearing = true
                elseif result == "gone" then
                    loot[id] = nil; skip[id] = os.clock() + (item.rank >= PERMANENT_RANK and 300 or 60)
                elseif result == "failed" and wantsLoot() then failed(id, item, settle) end
            end
        end
    end
    collectNote = "Off. " .. collected .. " collected"
end
local function runCollector()
    if collecting or not wantsLoot() then return end
    if type(fireproximityprompt) ~= "function" then collectNote = "This executor cannot press prompts"; CFG.AutoCollect = false; return end
    collecting = true
    task.spawn(function()
        local ok, err = pcall(collectLoop)
        collecting = false
        if not ok then CFG.AutoCollect = false; collectNote = "Stopped by an error"; Log.err("collect failed: " .. tostring(err)) end
    end)
end
-- Shops. Every character stands in World.WorldNPCs, also far away (live 2026-12-27). What each one sells or buys is
-- only on the server, so a character is marked once its shop window opens (0466:745-770).
local SHOPS_FILE = "parkour_reborn_shops.json"
local KNOWN_FOR = {Casey = "Shop counter", Harper = "MagRail upgrades", Prisoner = "Grappler III upgrades", Hilda = "Takes bribes"} -- 0471, 0827:16-70
local shops, shopNote, shopPick, shopBusy = {}, "Pick a character to go there", nil, false
pcall(function()
    for name, kind in pairs(Http:JSONDecode(readfile(SHOPS_FILE))) do
        if type(name) == "string" and (kind == "shop" or kind == "buys") then shops[name] = kind end
    end
end)
local function keepers()
    local list, world = {}, workspace:FindFirstChild("World")
    local folder = world and world:FindFirstChild("WorldNPCs")
    for _, npc in ipairs(folder and folder:GetChildren() or {}) do
        if npc:IsA("Model") and npc:GetAttribute("IsNPC") then list[npc.Name] = npc:GetPivot() end
    end
    return list
end
local shopFrame
local function learnShop()
    if not (shopFrame and shopFrame.Parent) then
        local gui = Players.LocalPlayer:FindFirstChild("PlayerGui")
        local menu = gui and gui:FindFirstChild("Menu")
        local windows = menu and menu:FindFirstChild("CenterWindows")
        shopFrame = windows and windows:FindFirstChild("Shop")
    end
    if not shopFrame or shopFrame:GetAttribute("Open") ~= true then return end
    local from, name, far = myPlace(), nil, 20
    for id, at in pairs(keepers()) do
        local gap = from and (at.Position - from).Magnitude or math.huge
        if gap < far then name, far = id, gap end
    end
    local sell = shopFrame:FindFirstChild("SellValuables")
    local kind = sell and sell.Visible and "buys" or "shop"
    if not name or shops[name] == kind or shops[name] == "buys" then return end
    shops[name] = kind
    pcall(function() writefile(SHOPS_FILE, Http:JSONEncode(shops)) end)
    Log.info("shop: " .. name .. (kind == "buys" and " buys valuables" or " has a shop"))
end
local function goToKeeper(name)
    local at = keepers()[name]
    if not at then shopNote = "Could not find " .. tostring(name); return end
    if shopBusy then return end
    shopBusy = true; shopPick = name
    if CFG.AutoCollect or CFG.AutoQuest or CFG.AutoTrials then CFG.AutoCollect, CFG.AutoQuest, CFG.AutoTrials = false, false, false; writer.save(); push() end -- Or they would pull you away again.
    task.spawn(function()
        local deadline = os.clock() + 5
        while collecting and not M.closed and os.clock() < deadline do task.wait() end
        local look = Vector3.new(at.LookVector.X, 0, at.LookVector.Z)
        local front = look.Magnitude > 0.1 and look.Unit * 5 or Vector3.new(0, 0, 0) -- They talk within 8 studs.
        local ok, there = pcall(goTo, at.Position + front, function() return not M.closed end)
        shopNote = ok and there == true and "At " .. name .. ". Press the talk key" or "Waiting for " .. (ok and tostring(there) or "the game") .. ". Try again"
        Log.info("shop trip " .. name .. ": " .. (ok and tostring(there) or "error"))
        shopBusy = false
    end)
end
local function goToShop()
    local from, best, bestFar = myPlace(), nil, math.huge
    for name, at in pairs(keepers()) do
        local gap = from and (at.Position - from).Magnitude or 0
        if shops[name] == "buys" and gap < bestFar then best, bestFar = name, gap end
    end
    goToKeeper(best or "Casey")
end
local LIFT, espClock = Vector3.new(0, 3.5, 0), 0
local function drawEsp(dt)
    if M.closed or not (CFG.PlayerESP or CFG.LootESP or CFG.PlacesESP or CFG.TrialESP) then if espGui then clearEsp() end return end
    if not espGui then
        espGui = Instance.new("ScreenGui"); espGui.Name = "R3STParkourESP"; espGui.IgnoreGuiInset = true
        espGui.ResetOnSpawn = false; espGui.DisplayOrder = -10; espGui.Parent = game:GetService("CoreGui"); espAge = 1
    end
    espAge += dt
    if espAge >= 0.25 then espAge = 0; findTargets() end
    local camera = workspace.CurrentCamera
    espClock += dt
    local eye, now = camera.CFrame.Position, espClock
    for _, row in pairs(marks) do
        -- Marks outside the view are only looked up ten times a second.
        if row.on == false and now < row.look then continue end
        local target = row.part and row.part.Parent and row.part.Position or row.place
        if target then
            -- The far position arrives in steps, so glide between them.
            if row.part or not row.shown or (row.shown - target).Magnitude > 300 then row.shown = target
            else row.shown = row.shown:Lerp(target, 1 - math.exp(-3 * dt)) end
            local point, onScreen = camera:WorldToViewportPoint(row.shown + LIFT)
            if row.on ~= onScreen then row.on = onScreen; row.label.Visible = onScreen end
            if not onScreen then row.look = now + 0.1
            else
                local x, y = math.round(point.X), math.round(point.Y)
                if x ~= row.x or y ~= row.y then row.x, row.y = x, y; row.label.Position = UDim2.fromOffset(x, y) end
                -- New text makes the engine lay the label out again. That was most of the cost, so: five times a
                -- second, only when it changed, and in steps of ten studs when far away.
                if not row.text or now >= row.textAt then
                    row.textAt = now + 0.2
                    local studs = (row.shown - eye).Magnitude
                    if studs >= 200 then studs = math.round(studs / 10) * 10 end
                    local text = string.format("%s\n%d studs%s", row.name, studs, row.extra)
                    if text ~= row.text then row.text = text; row.label.Text = text end
                end
            end
        end
    end
end
function M.destroy()
    if M.closed then return end
    if Shell then Shell.W.flush() end
    pcall(readReply) -- Keeps the old settings if this closes halfway through a change.
    writer.flush(); writer.close()
    M.closed = true; M.ready = false
    for _, c in ipairs(conns) do c:Disconnect() end
    clearEsp(); showEffects()
    if bridge then bridge:Destroy(); bridge = nil end -- The worker restores the game and stops.
    if Shell then Shell.destroy() end
    if G[GKEY] == M then G[GKEY] = nil end
    Log.info("unloaded " .. BUILD_VERSION)
end
local function boot()
    bridge = Instance.new("Folder"); bridge.Name = "R3STParkourBridge"; bridge.Parent = game:GetService("CoreGui")
    Shell = Kit.moduleShell({id = "parkour-reborn", title = "PARKOUR Reborn", version = BUILD_VERSION,
        subtitle = "Speed, wall moves and grapple", gameId = EXPECTED_GAME, placeId = EXPECTED_PLACE,
        tabs = {"Movement", "Grapple", "ESP", "Collect", "Quests", "Shops", "Settings"}, live = live, conns = conns, cfg = CFG,
        save = function() return writer.save(true) end, onUnload = M.destroy,
        onSettings = function() Shell.show("Settings") end})
    local W = Shell.W
    local function toggle(page, label, key, desc)
        W.toggle(page, {label = label, key = key, desc = desc, set = function(value)
            CFG[key] = value
            if value and (key == "AutoQuest" or key == "AutoTrials") then -- Both teleport you, so only one side at a time.
                CFG.AutoCollect = false; bridge:SetAttribute("Spots", spotsJson())
            elseif value and key == "AutoCollect" then CFG.AutoQuest, CFG.AutoTrials = false, false end
            push()
        end})
    end
    local function slider(page, label, key, stepSize, stock)
        W.slider(page, {label = label, key = key, min = LIMITS[key][1], max = LIMITS[key][2], step = stepSize,
            stock = stock and function() return stock end or nil, get = function() return CFG[key] end, set = function(value) CFG[key] = value; push() end})
    end
    local move = Shell.page("Movement")
    W.section(move, "Combo")
    toggle(move, "Max combo", "MaxCombo", "Also turns on full speed, endless moves, perfect timing and Better Grappler, and it also scores new areas while you are in the air.")
    W.note(move, "Keep going to places you have not been in this combo. Standing still does not end it. To get the XP, turn this off and stand still for a second.")
    W.section(move, "Movement")
    toggle(move, "Max speed", "MaxSpeed", "Full momentum as soon as you move.")
    toggle(move, "Natural speed", "Natural", "Walk, run and top speed go up a little. Build-up and animation stay the game's own.")
    toggle(move, "Endless moves", "Endless", "No cooldowns, endless wall runs and climbs, and gear that never runs out.")
    toggle(move, "Perfect timing", "Perfect", "Perfect rolls from over 8 studs, wall boosts on climbs, and long jumps at edges. Hold Jump to leap off edges.")
    W.note(move, "With Endless moves on, hold Jump to keep climbing and press Dash to boost.")
    slider(move, "Natural speed boost, %", "NaturalBoost", 1)
    slider(move, "Top speed", "TopSpeed", 1, 32)
    W.note(move, "Top speed is for Max speed. 32 is the game's own limit. Higher is easy for others to notice.")
    W.button(move, "Turn everything on", "Switches on every feature except collecting, crafting and quests.", function() setAll(true) end)
    W.statusRow(move, function() return M.status end)
    local grapple = Shell.page("Grapple")
    W.section(grapple, "Grapple")
    toggle(grapple, "Free grapple", "FreeGrapple", "No gear needed. Tap the key for a quick pull, hold it to ride the rope.")
    toggle(grapple, "Swing instead of pull", "FreeSwing", "Holding the key swings you on the rope. Jump lets go with a pull.")
    toggle(grapple, "Use my Grappler", "FreeGear", "With any Grappler: puts it on if its slot is free. Its own key then pulls this strongly too, and others see the gear and the rope.")
    W.keybind(grapple, {label = "Grapple key", key = "FreeKey", get = function() return validKey(CFG.FreeKey) end,
        set = function(value)
            if value and not validKey(value.Name) then return false, "That key is reserved" end
            CFG.FreeKey = value and value.Name or ""; writer.save(); push()
        end})
    slider(grapple, "Top pull speed", "FreeSpeed", 5)
    slider(grapple, "Reach", "FreeRange", 10)
    W.note(grapple, "Without a Grappler on, other players see you move, but not the rope.")
    toggle(grapple, "Better Grappler", "BetterGrappler", "For the real Grappler gear: instant throw, double range, stronger pull.")
    W.statusRow(grapple, function() return M.status end)
    local esp = Shell.page("ESP")
    W.section(esp, "ESP")
    toggle(esp, "Players", "PlayerESP", "Names and distance through walls, anywhere on the map.")
    toggle(esp, "Loot", "LootESP", "Gifts, valuables and gear parts, coloured by rarity.")
    toggle(esp, "Common items too", "CommonESP", "Also marks trash, scrap, batteries and electronics.")
    toggle(esp, "Routers and unlocks", "PlacesESP", "XP routers and transceivers you have not used, and abilities you do not own.")
    toggle(esp, "Time trials", "TrialESP", "Trials you have no platinum medal on, coloured by difficulty. A trial disappears once you get platinum.")
    W.note(esp, "Routers load only near you. Found ones stay marked until you use them.")
    W.note(esp, "Far players update in small steps, because the game sends their position less often.")
    W.section(esp, "Your character")
    toggle(esp, "Hide accessory effects", "HideVFX", "Stops particles, trails and lights from your own accessories. Only you see the difference.")
    local collect = Shell.page("Collect")
    W.section(collect, "Collect")
    toggle(collect, "Auto collect", "AutoCollect", "Looks at the whole map first, then teleports to everything: gear, permanent unlocks, rare loot, then the rest.")
    W.statusRow(collect, function() return collectNote end)
    W.note(collect, "Each gear spot works once per account, so used ones are skipped. Common loot leaves bag places for all rare loot seen, at least 50.")
    W.note(collect, "Other players and staff can see you teleport. This is the riskiest switch here.")
    W.section(collect, "Craft")
    toggle(collect, "Auto craft", "AutoCraft", "Builds gear from your parts, then upgrades it. New gear comes first.")
    W.statusRow(collect, function() return craftStatus end)
    W.note(collect, "Crafting uses up the parts. It picks Climber, Swing and Launch upgrades when it can choose.")
    local quests = Shell.page("Quests")
    W.section(quests, "Quests")
    toggle(quests, "Auto ability trials", "AutoTrials", "Finishes every ability trial you have not finished yet, one after the other.")
    toggle(quests, "Auto quests", "AutoQuest", "Does your open quests step by step, trials included, then asks around for new ones.")
    toggle(quests, "Quests may spend credits", "QuestSpend", "Some quests make you buy something. Tokens are never spent.")
    W.statusRow(quests, function() return questStatus end)
    W.note(quests, "Trials run first when both are on. Turning one on stops Auto collect.")
    W.note(quests, "A step it cannot do is skipped for two minutes, and the line above says why.")
    local shopPage = Shell.page("Shops")
    W.section(shopPage, "Shops")
    W.button(shopPage, "Go to a shop", "The nearest one known to buy valuables, or Casey's counter until one is known.", goToShop)
    W.statusRow(shopPage, function() return shopNote end)
    W.picker(shopPage, {placeholder = "Search characters...", empty = "The map is still loading", refresh = 1,
        items = function()
            local list = {}
            for name in pairs(keepers()) do
                local about = shops[name] == "buys" and "Buys valuables" or shops[name] == "shop" and "Shop" or KNOWN_FOR[name]
                table.insert(list, {id = name, label = name, desc = about or "", rank = shops[name] == "buys" and 0 or about and 1 or 2})
            end
            table.sort(list, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end return a.label < b.label end)
            return list
        end,
        get = function() return shopPick end, set = goToKeeper})
    W.note(shopPage, "Click a name to teleport. Open a shop once and it is marked here. Teleporting turns Auto collect and Auto quests off.")
    local settings = Shell.page("Settings")
    W.section(settings, "Game settings")
    W.button(settings, "Optimal settings", "Full momentum, steady camera and lighter graphics. Saved to your game account.", optimize)
    W.button(settings, "Restore my settings", "Puts back what Optimal settings changed.", restoreSettings)
    W.statusRow(settings, function() return settingsStatus end)
    W.section(settings, "Safety")
    toggle(settings, "Pause in races and time trials", "RacePause", "Off: everything works there. On: speed, moves and timing pause, the grapples keep working.")
    W.note(settings, "The game sends your speed and moves to its server, also in time trials. Nothing here hides that.")
    W.note(settings, "F8 turns everything off. End unloads.")
    W.button(settings, "Turn everything off", "Puts the game's own values back.", panic)
    table.insert(conns, UIS.InputBegan:Connect(function(input, processed)
        if processed or UIS:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F8 then task.spawn(panic)
        elseif input.KeyCode == Enum.KeyCode.End then task.spawn(M.destroy) end
    end))
    table.insert(conns, RunService.Heartbeat:Connect(function(dt)
        age += dt
        if M.closed or age < 0.2 then return end
        age = 0
        task.spawn(function()
            if M.closed then return end
            local ok, err = pcall(update)
            pcall(readCraft); pcall(readQuest); pcall(learnShop); pcall(hideEffects); runCollector()
            if not ok then Log.err("update failed: " .. tostring(err)); M.destroy() end
        end)
    end))
    local espFailed = false
    table.insert(conns, RunService.RenderStepped:Connect(function(dt)
        local ok, err = pcall(drawEsp, dt)
        if not ok and not espFailed then espFailed = true; Log.err("esp failed: " .. tostring(err)) end
    end))
    G[GKEY] = M; M.ready = true; Shell.ready()
    update()
    local on = {}
    for _, list in ipairs({FEATURES, VISUALS}) do
        for _, key in ipairs(list) do if CFG[key] then table.insert(on, key) end end
    end
    Log.info("boot " .. BUILD_VERSION .. " resumed: " .. (#on > 0 and table.concat(on, " ") or "all off")
        .. " topSpeed=" .. CFG.TopSpeed .. " racePause=" .. tostring(CFG.RacePause))
end
local ok, err = pcall(boot)
if not ok then Log.err("boot failed: " .. tostring(err)); M.destroy(); return end
return M
