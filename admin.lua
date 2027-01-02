-- R3ST Admin v2027-01-02.4
-- 2027-01-02.4: Poll recovery also retries a voice state stuck in Joining/Leaving after a
-- failed reconnect, instead of stopping at "joining" forever.
-- 2027-01-02.3: Failed voice reconnects back off 5s -> 30s instead of retrying every few
-- seconds while the account or channel still refuses voice.
-- 2027-01-02.2: Voice mic-state log line uses the real tag (no "mic mic") and logs
-- at most once a second instead of on every AudioDeviceInput.Active flip.
-- 2027-01-02.1: Voice keepalive matches novcban_open's backend: hides the Roblox VC HUD
-- and suspension prompt, re-holds listeners after a join, always refreshes the session,
-- watches ADI Active/IsReady, and retries recovery after a suspension ends.
-- 2027-01-01.3: Keep core StateChanged listeners; sync ADI.Active + SetUserActive so
-- the mic is live on the new audio API.
-- 2027-01-01.2: Mic lookup no longer scans LocalPlayer descendants every frame.
-- 2027-01-01.1: Voice keepalive verifies the mic is really open and retries, covers
-- every local AudioDeviceInput, and rejoins voice if switched off during a refresh.
-- 2026-12-31.2: Voice has its own tab: clearer status, what it blocks, and a button that turns it off and mutes you.
-- 2026-12-31.1: Voice session keepalive on the Admin page and `voice` command: keeps the voice
-- channel connected, restores it when it drops, and saves the switch. No extra script needed.
-- 2026-12-29.2: `shaders` command and View rows for the Shaders page.
-- 2026-12-24.1: Admin is one file and lives on its Hub page. The separate loader, core and rejoin files
-- are gone, so it works wherever the Hub works. Walk speed is only written while Speed is on, and the
-- game's own speed comes back. Settings and keys follow you to other games; what was running does not.
--
-- The page has every feature. The ] command bar runs the same functions: type help for the list.
-- Without a Hub (after `rejoin`) only the command bar runs; the Hub takes this copy over when it loads.
-- Critical Strike kicks for Admin: the Hub never starts it there on its own.
-- Rung 3-4: local character movement, camera and lighting. No remotes. Log: workspace/logs/admin.log
--
--  Detection-aware:
--   * speed / noclip / goto use the confirmed Screening=true bypass
--     (server accepted this game's movement under that state).
--   * goto and clicktp are instant CFrame TP (brief Screening on Gakuran).
--   * antivoid (Gakuran only): dump 2026-08-14 SpawnServiceUtils
--     VOID_MARGIN_STUDS=50, GetVoidThresholdY = FallenPartsDestroyHeight - 50.
--     Engine destroys parts at FallenPartsDestroyHeight first — that is the
--     stuck-until-rejoin bug. Rescue Y is ABOVE destroy height, not the game
--     death plane (which is 50 below it, already too late).
-- ==========================================================

-- 2026-10-26: Reversible, event-driven lowquality / normalquality commands.
-- Quality touches public visual properties only: no remotes, script disabling,
-- physics changes, hidden flags, quality slider or streaming/distance changes.
-- Generic renderer settings, not a game-specific behaviour adapter. Effects may
-- carry gameplay cues; use normalquality to restore them. FPS gains need live measurement.
-- Changelog: 2026-11-02.1-freecam-restore Return from freecam without leaving an elevated camera.
local BUILD_VERSION = "2027-01-02.4"
if not game:IsLoaded() then game.Loaded:Wait() end
local ADMIN_LOG_FILE = "logs/admin.log"

local Players          = game:GetService("Players")
local GuiService       = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local RunService       = game:GetService("RunService")
local Stats            = game:GetService("Stats")
local Lighting         = game:GetService("Lighting")
local VirtualUser
pcall(function() VirtualUser = game:GetService("VirtualUser") end)
local lp               = Players.LocalPlayer or Players.PlayerAdded:Wait()

-- Gakuran-specific bypass (Screening=true escape hatch) only applies here.
-- Other games: plain WalkSpeed, no attribute writes.
local GAKURAN_PLACEID = 128736949265057
local CS_PLACEID = 8246089782
local isGakuran = game.PlaceId == GAKURAN_PLACEID
local isCriticalStrike = game.PlaceId == CS_PLACEID

-- persistent state / re-run safe
local G = (getgenv and getgenv()) or _G
if G.Admin and G.Admin.destroy then pcall(G.Admin.destroy) end
pcall(function()
    if G.__CS_SHIELD and G.__CS_SHIELD.uninstall then G.__CS_SHIELD.uninstall() end
    G.__CS_SHIELD = nil
end)
pcall(cleardrawcache)
G.Admin = {}
local S = G.Admin
S.build = BUILD_VERSION

-- Stealth: never name our GUIs "Admin*"/"Esp*" — games scan gethui()/CoreGui for known exploit
-- GUI names. Generate innocuous lowercase names once, persisted in getgenv so a re-inject reuses
-- the same names (cross-instance name-sweep still matches).
local UI = G.__adm_ui
if type(UI) ~= "table" then
    local function rndName()
        local t = {}
        for _ = 1, math.random(7, 11) do t[#t + 1] = string.char(math.random(97, 122)) end
        return table.concat(t)
    end
    UI = { cmd = rndName(), esp = rndName(), fps = rndName() }
    G.__adm_ui = UI
end

S.conns      = {}
S.host       = G.__R3ST_HOST -- the page this copy opens on; nil without a Hub
S.speedOn    = false
S.speed      = 30
S.gotoSpeed      = 150       -- persist/compat
S.gotoConn       = nil       -- leftover; stopGoto clears if set
S.afkOn          = true      -- anti-AFK autoloads on startup
S.afkMethod      = "off"
S.afkBlockedCount = 0
S.fpsOn          = false
S.fullbrightOn   = false
S.nofogOn        = false
S.fbBrightness   = 2
S.spectateTarget = nil
S.freecamOn      = false
S.freecamSpeed   = 60
S.freecamSens    = 0.003
S.clickTpOn      = false
S.clickTpDist    = 2000
S.clickTpMode    = "hold"    -- hold | toggle
S.clickTpHeld    = false
S.clickTpArmed   = false
S.noclipOn       = false
S.antiVoidOn     = false
S.airwalkOn      = false
S.voiceSessionOn = false
S.tpYOffset      = 3
S.bindCapture    = nil       -- action name when UI waits for key press
S.binds          = {
    bar     = Enum.KeyCode.RightBracket,
    clicktp = Enum.KeyCode.V,
    -- noclip has no default key: N fired from chat typing and game input.
    -- Bind it explicitly with `bind noclip <key>` if wanted.
}

local Log = (function()
    local ok, chunk = pcall(function()
        if type(loadfile) ~= "function" then return nil end
        return loadfile("log.lua")
    end)
    if ok and type(chunk) == "function" then
        local ok2, factory = pcall(chunk)
        if ok2 and type(factory) == "function" then
            local ok3, logger = pcall(factory, "admin")
            if ok3 and type(logger) == "table" and logger.info then
                pcall(function() logger.info("admin start build=" .. BUILD_VERSION) end)
                return logger
            end
        end
    end
    local function fallback(level, message)
        local line = string.format("[%s] [%s] %s\n", os.date("%H:%M:%S"), level, tostring(message))
        pcall(function()
            if makefolder and isfolder and not isfolder("logs") then makefolder("logs") end
            if appendfile and isfile and isfile(ADMIN_LOG_FILE) then
                appendfile(ADMIN_LOG_FILE, line)
            elseif writefile then
                writefile(ADMIN_LOG_FILE, line)
            end
        end)
    end
    return {
        info = function(m) fallback("INFO", m) end,
        warn = function(m) fallback("WARN", m) end,
        err = function(m, e) fallback("ERR", tostring(m) .. (e and (" | " .. tostring(e)) or "")) end,
        step = function(m) fallback("STEP", m) end,
    }
end)()
local function log(m) S.said = tostring(m); Log.info(m) end

local function track(c) table.insert(S.conns, c) return c end
local function clearConns()
    for _, c in ipairs(S.conns) do pcall(function() c:Disconnect() end) end
    table.clear(S.conns)
end

-- ---------- voice session keepalive ----------
-- Keeps an active voice channel connected and restores it if the session ends.
-- Self-contained so the Hub and Admin need no extra script.
local vcSession = (function()
    local CONFIG = {
        LEAVE_JOIN_WAIT = 2.5,
        JOIN_GROUP_CALLS = 3,
        JOIN_GROUP_FALLBACK_CALLS = 1,
        RECOVER_COOLDOWN = 2.0,
        RECOVER_BACKOFF_BASE = 5.0,
        RECOVER_BACKOFF_MAX = 30.0,
        RECOVER_ATTEMPTS = 3,
        RECOVER_VERIFY_WAIT = 0.9,
        RECOVER_RETRY_WAIT = 0.6,
        POLL_SEC = 0.5,
        RESCAN_SEC = 2.0,
        VC_HUD_SCAN_SEC = 2.0,
        EVENT_LOG_GAP = 0.1,
    }

    local function findService(name)
        local ok, value = pcall(function() return game:GetService(name) end)
        if ok and value then return value end
        ok, value = pcall(function() return game:FindService(name) end)
        if ok then return value end
        return nil
    end

    local function proxyService(name)
        local raw = findService(name)
        if not raw then return nil end
        if type(cloneref) == "function" then
            local ok, clone = pcall(cloneref, raw)
            if ok and clone then return clone end
        end
        return raw
    end

    local EventHttp = game:GetService("HttpService")
    local VCS = proxyService("VoiceChatService")
    local VCI = proxyService("VoiceChatInternal")
    local NotificationService = findService("NotificationService")
    local RobloxReplicatedStorage = findService("RobloxReplicatedStorage")
    local CoreGui = findService("CoreGui")

    local V = {
        alive = true, enabled = false, runId = 0, busy = false, pending = false, scheduled = false,
        refreshing = false, sawJoined = false,
        vciConns = {}, vciBound = {}, coreConns = {}, coreConnSet = {}, ownFns = {},
        adiConns = {}, adiBound = {}, adiTracked = {},
        hidden = {}, coreGuiConn = nil, adi = nil,
        eventObserver = nil, eventObserverFn = nil,
        eventObserverFailed = false, groupId = nil, lastGroupId = nil,
        lastRecoverAt = -1e9, lastEventLogAt = -1e9, lastScanAt = -1e9, lastMuteLogAt = -1e9,
        lastHudScanAt = -1e9, lastAdiSnap = "", lastAdiSnapAt = -1e9, inMuteWrite = false,
        lastPublishFailAt = -1e9, lastMicLiveNote = "", leftForRefresh = false,
        failCount = 0, nextRetryAt = -1e9,
        lastState = "?",
        stats = { eventsHeld = 0, reconnects = 0, joinOk = 0, joinFail = 0, groupOk = 0, groupFail = 0,
            muteFixed = 0, connsHeld = 0, hudHidden = 0 },
    }

    local function note(text) Log.info("voice: " .. tostring(text)) end

    local function read(inst, key)
        if not inst then return nil end
        local ok, value = pcall(function() return inst[key] end)
        if ok then return value end
        if type(gethiddenproperty) == "function" then
            ok, value = pcall(gethiddenproperty, inst, key)
            if ok then return value end
        end
        return nil
    end

    local function callMethod(obj, key, ...)
        if not obj then return false, "missing" end
        local okRead, fn = pcall(function() return obj[key] end)
        if not okRead or type(fn) ~= "function" then
            fn = nil
            if type(gethiddenproperty) == "function" then
                local okHidden, hidden = pcall(gethiddenproperty, obj, key)
                if okHidden and type(hidden) == "function" then fn = hidden end
            end
        end
        if type(fn) ~= "function" then return false, "missing" end
        local args = table.pack(...)
        return pcall(function() return fn(obj, table.unpack(args, 1, args.n)) end)
    end

    local function stateWord(value)
        local text = tostring(value or "")
        if text == "" then return "?" end
        if text:find("Joining", 1, true) then return "joining" end
        if text:find("Joined", 1, true) then return "joined" end
        if text:find("Leaving", 1, true) then return "leaving" end
        if text:find("Ended", 1, true) then return "ended" end
        if text:find("Failed", 1, true) then return "failed" end
        if text:find("Idle", 1, true) then return "idle" end
        return text
    end

    local function currentState()
        local value = read(VCI, "VoiceChatState")
        if value == nil then value = read(VCS, "VoiceChatState") end
        return stateWord(value)
    end

    local setMicLive

    local function publishOn(reason)
        local ok, result = callMethod(VCI, "PublishPause", false)
        if (not ok or result == false) and VCS then
            local ok2, result2 = callMethod(VCS, "PublishPause", false)
            if ok2 and result2 ~= false then ok, result = ok2, result2 end
        end
        local okPaused, paused = callMethod(VCI, "IsPublishPaused")
        if (not okPaused or type(paused) ~= "boolean") and VCS then
            local ok2, paused2 = callMethod(VCS, "IsPublishPaused")
            if ok2 then okPaused, paused = ok2, paused2 end
        end
        local pausedKnown = okPaused and type(paused) == "boolean"
        local done = pausedKnown and paused == false or (not pausedKnown and ok and result ~= false)
        if done then
            if setMicLive then setMicLive(true) end
        else
            local now = os.clock()
            if now - V.lastPublishFailAt >= 2.0 then
                V.lastPublishFailAt = now
                note("open mic failed reason=" .. tostring(reason) .. " paused=" .. tostring(paused))
            end
        end
        return done
    end

    local function isLocalAdi(adi)
        if not adi then return false end
        local ok, isAdi = pcall(function() return adi:IsA("AudioDeviceInput") end)
        if not (ok and isAdi) then return false end
        if adi.Parent == lp then return true end
        if read(adi, "Player") == lp then return true end
        local parent = adi.Parent
        if parent and parent:IsA("Player") and parent.UserId == lp.UserId then return true end
        return false
    end

    local function scanAllAdis()
        local okAll, all = pcall(function() return game:GetDescendants() end)
        if okAll and type(all) == "table" then
            for _, d in ipairs(all) do
                local okA, isAdi = pcall(function() return d:IsA("AudioDeviceInput") end)
                if okA and isAdi then V.adiTracked[d] = true end
            end
        end
    end

    local function localAdis()
        local out, seen = {}, {}
        local function add(adi)
            if not adi or seen[adi] or not isLocalAdi(adi) then return end
            seen[adi] = true
            out[#out + 1] = adi
        end
        local okFirst, first = pcall(function() return lp:FindFirstChildOfClass("AudioDeviceInput") end)
        if okFirst then add(first) end
        local okChildren, children = pcall(function() return lp:GetChildren() end)
        if okChildren and type(children) == "table" then
            for _, child in ipairs(children) do add(child) end
        end
        for adi in pairs(V.adiTracked) do add(adi) end
        return out
    end

    -- New Audio API: CoreVoiceManager marks the local mic live by setting
    -- ADI.Active and firing SetUserActive. PublishPause alone leaves it silent.
    setMicLive = function(active)
        if read(VCS, "UseNewAudioApi") ~= true then return 0, false end
        local want = active == true
        local touched = 0
        for _, adi in ipairs(localAdis()) do
            if pcall(function() adi.Active = want end) then touched = touched + 1 end
        end
        local fired = false
        if RobloxReplicatedStorage then
            local okF, ev = pcall(function() return RobloxReplicatedStorage:FindFirstChild("SetUserActive") end)
            if okF and ev then
                local okFire = pcall(function() ev:FireServer(want) end)
                fired = okFire and true or false
            end
        end
        local line = "active=" .. tostring(want) .. " adis=" .. tostring(touched) .. " remote=" .. tostring(fired)
        if line ~= V.lastMicLiveNote then
            V.lastMicLiveNote = line
            note("mic " .. line)
        end
        return touched, fired
    end

    local bindAdi

    local function snapshotAdi(tag)
        local adi = V.adi or localAdis()[1]
        if not adi then return end
        local line = string.format("Muted=%s Active=%s IsReady=%s path=%s",
            tostring(read(adi, "Muted")), tostring(read(adi, "Active")),
            tostring(read(adi, "IsReady")), tostring(adi.Name))
        if line ~= V.lastAdiSnap then
            V.lastAdiSnap = line
            local now = os.clock()
            if (now - V.lastAdiSnapAt) >= 1.0 then
                V.lastAdiSnapAt = now
                note("mic " .. tostring(tag) .. " " .. line)
            end
        end
    end

    local function restoreMute(reason)
        if not V.alive or not V.enabled then return end
        for _, adi in ipairs(localAdis()) do
            if bindAdi then bindAdi(adi) end
            if read(adi, "Muted") == true then
                local canLog = (os.clock() - V.lastMuteLogAt) >= 0.25
                if canLog then V.lastMuteLogAt = os.clock() end
                V.inMuteWrite = true
                local ok = pcall(function() adi.Muted = false end)
                V.inMuteWrite = false
                if ok then
                    V.stats.muteFixed = V.stats.muteFixed + 1
                    if canLog then note("mic active again reason=" .. tostring(reason)) end
                end
            end
        end
    end

    local function stopAdiWatch()
        for _, conn in ipairs(V.adiConns) do pcall(function() conn:Disconnect() end) end
        table.clear(V.adiConns)
        table.clear(V.adiBound)
        V.adi = nil
    end

    bindAdi = function(adi)
        if not adi or V.adiBound[adi] then return end
        V.adiBound[adi] = true
        for _, prop in ipairs({ "Muted", "Active", "IsReady" }) do
            local okSig, sig = pcall(function() return adi:GetPropertyChangedSignal(prop) end)
            if okSig and typeof(sig) == "RBXScriptSignal" then
                local okConn, conn = pcall(function()
                    return sig:Connect(function()
                        if not V.alive or not V.enabled then return end
                        if prop == "Muted" then
                            if read(adi, "Muted") == true then restoreMute("change") end
                        elseif prop == "Active" then
                            if read(adi, "Active") == true then V.sawJoined = true end
                            snapshotAdi(prop)
                        else
                            snapshotAdi(prop)
                        end
                    end)
                end)
                if okConn and conn then V.adiConns[#V.adiConns + 1] = conn end
            end
        end
        local okAnc, anc = pcall(function() return adi.AncestryChanged end)
        if okAnc and typeof(anc) == "RBXScriptSignal" then
            local okConn, conn = pcall(function()
                return anc:Connect(function(_, parent)
                    if not V.alive or parent ~= nil then return end
                    note("mic lost")
                    if V.adi == adi then V.adi = nil end
                end)
            end)
            if okConn and conn then V.adiConns[#V.adiConns + 1] = conn end
        end
    end

    local function startAdiWatch()
        stopAdiWatch()
        local okBeat, beat = pcall(function()
            return RunService.Heartbeat:Connect(function()
                if V.alive and V.enabled and not V.inMuteWrite then restoreMute("tick") end
            end)
        end)
        if okBeat and beat then V.adiConns[#V.adiConns + 1] = beat end
        scanAllAdis()
        for _, adi in ipairs(localAdis()) do bindAdi(adi) end
        local okAdded, added = pcall(function()
            return lp.ChildAdded:Connect(function(child)
                if not (V.alive and V.enabled) then return end
                if child:IsA("AudioDeviceInput") then
                    V.adiTracked[child] = true
                    note("mic found")
                    bindAdi(child)
                    if not V.adi then V.adi = child end
                    restoreMute("child added")
                end
            end)
        end)
        if okAdded and added then V.adiConns[#V.adiConns + 1] = added end
        local okGame, gameConn = pcall(function()
            return game.DescendantAdded:Connect(function(child)
                if not (V.alive and V.enabled) then return end
                local okA, isAdi = pcall(function() return child:IsA("AudioDeviceInput") end)
                if not (okA and isAdi) then return end
                V.adiTracked[child] = true
                if isLocalAdi(child) then
                    note("mic found")
                    bindAdi(child)
                    if not V.adi or V.adi.Parent == nil then V.adi = child end
                    restoreMute("descendant added")
                end
            end)
        end)
        if okGame and gameConn then V.adiConns[#V.adiConns + 1] = gameConn end
        V.adi = V.adi or localAdis()[1]
        snapshotAdi("bind")
        restoreMute("start")
    end

    -- Roblox's own VC HUD and suspension prompt stay hidden while armed, like
    -- novcban_open. The mic chrome can reappear without a signal; re-hide it.
    local VC_HUD_NAMES = {
        RobloxVoiceChatPromptGui = true,
        aqovydlnz = true,
        whteqjz = true,
        ifutbeah = true,
    }

    local function uiPropFor(inst)
        local okL, layer = pcall(function() return inst:IsA("LayerCollector") end)
        if okL and layer then return "Enabled" end
        local okG, gui = pcall(function() return inst:IsA("GuiObject") end)
        if okG and gui then return "Visible" end
        return nil
    end

    local function hideGuiInst(inst, reason)
        if not inst or V.hidden[inst] then return end
        local prop = uiPropFor(inst)
        if not prop then return end
        if read(inst, prop) == false then return end
        if pcall(function() inst[prop] = false end) then
            V.hidden[inst] = { prop = prop, value = true }
            V.stats.hudHidden = V.stats.hudHidden + 1
            note("hid voice UI " .. tostring(inst.Name) .. " (" .. tostring(reason) .. ")")
        end
    end

    local function hideVcHud(reason)
        if not CoreGui then return end
        local prompt = CoreGui:FindFirstChild("RobloxVoiceChatPromptGui", true)
        if prompt then
            local target = prompt
            local okL, layer = pcall(function() return prompt:IsA("LayerCollector") end)
            if not (okL and layer) then
                local okAnc, anc = pcall(function() return prompt:FindFirstAncestorWhichIsA("LayerCollector") end)
                if okAnc and anc then target = anc end
            end
            hideGuiInst(target, reason)
        end
        for name in pairs(VC_HUD_NAMES) do
            if name ~= "RobloxVoiceChatPromptGui" then
                local inst = CoreGui:FindFirstChild(name, true)
                if inst then hideGuiInst(inst, reason) end
            end
        end
        local mic = CoreGui:FindFirstChild("toggle_mic_mute", true)
        if mic then hideGuiInst(mic, reason) end
    end

    local function hideVcTarget(inst, reason)
        if not inst then return end
        if inst.Name == "toggle_mic_mute" then
            hideGuiInst(inst, reason)
            return
        end
        if VC_HUD_NAMES[inst.Name] then
            local target = inst
            local okL, layer = pcall(function() return inst:IsA("LayerCollector") end)
            if not (okL and layer) then
                local okAnc, anc = pcall(function() return inst:FindFirstAncestorWhichIsA("LayerCollector") end)
                if okAnc and anc then target = anc end
            end
            hideGuiInst(target, reason)
            return
        end
        local okAnc, prompt = pcall(function() return inst:FindFirstAncestor("RobloxVoiceChatPromptGui") end)
        if okAnc and prompt then hideGuiInst(prompt, reason) end
    end

    local function rehideTracked()
        for inst in pairs(V.hidden) do
            if inst.Parent ~= nil then
                local info = V.hidden[inst]
                if info and read(inst, info.prop) ~= false then
                    pcall(function() inst[info.prop] = false end)
                end
            end
        end
    end

    local function restoreHiddenGui()
        local n = 0
        for inst, info in pairs(V.hidden) do
            if inst.Parent ~= nil and info.value ~= nil then
                if pcall(function() inst[info.prop] = info.value end) then n = n + 1 end
            end
        end
        table.clear(V.hidden)
        if n > 0 then note("voice UI restored n=" .. n) end
    end

    local function unbindCoreGuiWatch()
        if V.coreGuiConn then
            pcall(function() V.coreGuiConn:Disconnect() end)
            V.coreGuiConn = nil
        end
    end

    local function bindCoreGuiWatch()
        unbindCoreGuiWatch()
        if not CoreGui then return end
        local ok, conn = pcall(function()
            return CoreGui.DescendantAdded:Connect(function(inst)
                if not V.alive or not V.enabled then return end
                task.defer(function()
                    if V.alive and V.enabled then hideVcTarget(inst, "spawn") end
                end)
            end)
        end)
        if ok and conn then V.coreGuiConn = conn end
    end

    local function eventField(event, key)
        if event == nil then return nil end
        local ok, value = pcall(function() return event[key] end)
        if ok then return value end
        return nil
    end

    local function decodeDetail(detail)
        if type(detail) ~= "string" or detail == "" then return nil end
        local ok, decoded = pcall(function() return EventHttp:JSONDecode(detail) end)
        if ok and type(decoded) == "table" then return decoded end
        return nil
    end

    local EVENT_NAMESPACES = { VoiceModeration = true, VoiceNotifications = true }
    local INTERVENTION_NAMESPACES = { FeatureIntervention = true, ExperienceIntervention = true }

    local function isChannelEvent(event)
        local nsValue = eventField(event, "namespace")
        if nsValue == nil then return false, nil, nil end
        local namespace = tostring(nsValue)
        local detail = eventField(event, "detail")
        if EVENT_NAMESPACES[namespace] then
            local decoded = decodeDetail(detail)
            local kind = type(decoded) == "table" and tostring(decoded.type or "?") or "?"
            return true, namespace, kind
        end
        if INTERVENTION_NAMESPACES[namespace] then
            local decoded = decodeDetail(detail)
            if type(decoded) == "table" and tostring(decoded.abuseVector or "") == "voice" then
                return true, namespace, tostring(decoded.type or "?")
            end
        end
        return false, namespace, nil
    end

    local function ensureEventObserver(sig)
        if V.eventObserver or V.eventObserverFailed then return end
        local fn = function(event)
            if not V.alive or not V.enabled then return end
            local held, namespace, kind = isChannelEvent(event)
            if not held then return end
            local now = os.clock()
            if (now - V.lastEventLogAt) >= CONFIG.EVENT_LOG_GAP then
                V.lastEventLogAt = now
                V.stats.eventsHeld = V.stats.eventsHeld + 1
                note("channel notice held: " .. tostring(namespace) .. "/" .. tostring(kind))
            end
            task.spawn(function()
                if V.alive and V.enabled then publishOn("channel notice") end
            end)
        end
        V.ownFns[fn] = true
        local ok, conn = pcall(function() return sig:Connect(fn) end)
        if ok and conn then
            V.eventObserver = conn
            V.eventObserverFn = fn
        else
            V.eventObserverFailed = true
            note("channel observer unavailable")
        end
    end

    local function holdConnectionsOn(sig, label, reason)
        if typeof(sig) ~= "RBXScriptSignal" or type(getconnections) ~= "function" then return 0 end
        local ok, list = pcall(getconnections, sig)
        if not ok or type(list) ~= "table" then return 0 end
        local held = 0
        for _, conn in ipairs(list) do
            if not V.coreConnSet[conn] then
                local fn = nil
                pcall(function() fn = conn.Function end)
                if not V.ownFns[fn] then
                    local active = true
                    pcall(function() active = conn.Enabled end)
                    if active == true then
                        local disabled = pcall(function() conn:Disable() end)
                        if disabled then
                            V.coreConnSet[conn] = true
                            V.coreConns[#V.coreConns + 1] = { conn = conn, label = label }
                            V.stats.connsHeld = V.stats.connsHeld + 1
                            held = held + 1
                        end
                    end
                end
            end
        end
        if held > 0 then note("listener holds n=" .. held .. " " .. tostring(label) .. " (" .. tostring(reason) .. ")") end
        return held
    end

    local function applyHolds(reason)
        if NotificationService then
            local eventSignal = read(NotificationService, "RobloxEventReceived")
            if typeof(eventSignal) == "RBXScriptSignal" then
                ensureEventObserver(eventSignal)
                holdConnectionsOn(eventSignal, "channel events", reason)
            end
        end
        if VCI then
            -- StateChanged stays connected: CoreVoiceManager's handler syncs the mic
            -- (ADI.Active + SetUserActive) on Joined. Only moderation is held.
            holdConnectionsOn(read(VCI, "LocalPlayerModerated"), "session notices", reason)
        end
    end

    local function restoreHolds(reason)
        local count = 0
        for i = #V.coreConns, 1, -1 do
            local row = V.coreConns[i]
            if pcall(function() row.conn:Enable() end) then count = count + 1 end
        end
        table.clear(V.coreConns)
        table.clear(V.coreConnSet)
        if count > 0 then note("listener holds released n=" .. count .. " (" .. tostring(reason) .. ")") end
    end

    local function dropEventObserver(reason)
        if V.eventObserver then
            pcall(function() V.eventObserver:Disconnect() end)
            V.eventObserver = nil
            V.eventObserverFn = nil
            note("channel observer released (" .. tostring(reason) .. ")")
        end
    end

    local function unbindVciSignals()
        for _, conn in ipairs(V.vciConns) do pcall(function() conn:Disconnect() end) end
        table.clear(V.vciConns)
        table.clear(V.vciBound)
    end

    local reconnectVoice
    local queueReconnect

    local function bindVciSignal(name, fn)
        if not VCI or V.vciBound[name] then return end
        local sig = read(VCI, name)
        if typeof(sig) ~= "RBXScriptSignal" then return end
        local ok, conn = pcall(function() return sig:Connect(fn) end)
        if ok and conn then
            V.vciConns[#V.vciConns + 1] = conn
            V.vciBound[name] = true
        end
    end

    local function bindVciSignals()
        unbindVciSignals()
        if not VCI then return end
        local onNotice = function(...)
            if not V.alive or not V.enabled then return end
            local args = { ... }
            local text = {}
            for i = 1, math.min(#args, 4) do text[i] = tostring(args[i]) end
            note("session notice " .. table.concat(text, ","))
            queueReconnect("session notice", false, 0.75)
        end
        V.ownFns[onNotice] = true
        bindVciSignal("LocalPlayerModerated", onNotice)

        local onState = function(_, newState)
            if not V.alive or not V.enabled then return end
            local nextWord = stateWord(newState)
            if nextWord ~= V.lastState then
                V.lastState = nextWord
                note("state " .. nextWord)
            end
            if nextWord == "joined" then
                V.sawJoined = true
                if not V.busy then
                    task.spawn(function()
                        if V.alive and V.enabled and not V.busy then publishOn("joined") end
                    end)
                end
            elseif (nextWord == "ended" or nextWord == "failed" or nextWord == "leaving")
                and V.sawJoined and not V.busy then
                queueReconnect("state " .. nextWord, false, 0.25)
            end
        end
        V.ownFns[onState] = true
        bindVciSignal("StateChanged", onState)
    end

    local function getGroupId(reason)
        if not VCI then return nil end
        local ok, gid = callMethod(VCI, "GetGroupId")
        if ok and type(gid) == "string" and gid ~= "" then
            if V.lastGroupId ~= gid then
                V.lastGroupId = gid
                note("group " .. gid .. " (" .. tostring(reason) .. ")")
            end
            V.groupId = gid
            return gid
        end
        return nil
    end

    local function joinGroupCalls(gid, calls, reason)
        if not gid or gid == "" or calls <= 0 then return 0, 0 end
        local okCount, failCount = 0, 0
        for _ = 1, calls do
            local ok, result = callMethod(VCI, "JoinByGroupIdToken", gid, false, true)
            if not ok or result == false then
                ok, result = callMethod(VCI, "JoinByGroupId", gid, false)
            end
            if ok and result ~= false then okCount = okCount + 1 else failCount = failCount + 1 end
        end
        V.stats.groupOk = V.stats.groupOk + okCount
        V.stats.groupFail = V.stats.groupFail + failCount
        if failCount > 0 then
            note("group join " .. tostring(reason) .. " ok=" .. okCount .. " fail=" .. failCount)
        end
        return okCount, failCount
    end

    local function joinVoice(reason)
        local ok, result = callMethod(VCS, "joinVoice")
        if ok and result ~= false then
            V.stats.joinOk = V.stats.joinOk + 1
            return true
        end
        V.stats.joinFail = V.stats.joinFail + 1
        note("join failed " .. tostring(reason) .. " " .. tostring(result))
        return false
    end

    reconnectVoice = function(reason, initial, runId)
        runId = runId or V.runId
        if not V.alive or not V.enabled or V.runId ~= runId then return end
        V.busy, V.refreshing, V.pending = true, true, false
        V.stats.reconnects = V.stats.reconnects + 1
        V.lastRecoverAt = os.clock()
        local started = os.clock()
        note("reconnect begin (" .. tostring(reason) .. ") state=" .. currentState())
        local gid = getGroupId("begin")
        publishOn("begin")

        if initial then
            local okLeave, left = callMethod(VCS, "leaveVoice")
            if okLeave and left ~= false then V.leftForRefresh = true end
            if V.runId == runId then task.wait(CONFIG.LEAVE_JOIN_WAIT) end
            if V.runId == runId then gid = getGroupId("after leave") or gid end
        end

        if V.alive and V.enabled and V.runId == runId and not gid then
            joinVoice("no group")
            task.wait(0.35)
            if V.runId == runId then gid = getGroupId("after join") end
        end

        local attempts = initial and 1 or CONFIG.RECOVER_ATTEMPTS
        for attempt = 1, attempts do
            if not V.alive or not V.enabled or V.runId ~= runId then break end
            local label = tostring(reason) .. "#" .. attempt
            if gid then joinGroupCalls(gid, attempt == 1 and CONFIG.JOIN_GROUP_CALLS or 1, label) end
            task.wait(0.1)
            if not V.alive or not V.enabled or V.runId ~= runId then break end
            joinVoice(label)
            task.wait(0.1)
            if gid and V.runId == runId then
                joinGroupCalls(gid, CONFIG.JOIN_GROUP_FALLBACK_CALLS, label .. ":post")
            end
            publishOn("reconnect")
            restoreMute("reconnect")
            task.wait(CONFIG.RECOVER_VERIFY_WAIT)
            if not V.alive or not V.enabled or V.runId ~= runId then break end
            local word = currentState()
            if word == "joined" or word == "?" then
                V.sawJoined = true
                break
            end
            if attempt < attempts then
                note("reconnect retry state=" .. word)
                task.wait(CONFIG.RECOVER_RETRY_WAIT)
            end
        end

        if V.alive and V.enabled and V.runId == runId then
            publishOn("done")
            restoreMute("done")
            hideVcHud("reconnect")
            applyHolds("after join")
            local word = currentState()
            local joined = word == "joined" or word == "?"
            if joined then
                V.sawJoined = true
                V.failCount, V.nextRetryAt = 0, -1e9
            else
                V.failCount = (V.failCount or 0) + 1
                local wait = math.min(CONFIG.RECOVER_BACKOFF_BASE * (2 ^ math.min(V.failCount - 1, 6)),
                    CONFIG.RECOVER_BACKOFF_MAX)
                V.nextRetryAt = os.clock() + wait
                note("voice next retry in " .. string.format("%.0f", wait) .. "s")
            end
            note("reconnect done state=" .. word .. " elapsed=" .. string.format("%.2f", os.clock() - started))
        end

        if V.runId == runId then
            V.busy, V.refreshing = false, false
            if V.alive and V.enabled and V.pending then
                V.pending = false
                queueReconnect("queued", false, CONFIG.RECOVER_COOLDOWN)
            end
        end
    end

    local function restoreVoiceAfterStop(reason)
        if currentState() == "joined" then return true end
        local gid = getGroupId("stop " .. tostring(reason)) or V.lastGroupId
        note("reconnect after stop (" .. tostring(reason) .. ") state=" .. currentState())
        if gid then joinGroupCalls(gid, 1, "off") end
        joinVoice("off")
        if currentState() ~= "joined" then
            if gid then joinGroupCalls(gid, 1, "off retry") end
            joinVoice("off retry")
        end
        publishOn("off")
        note("reconnect after stop done state=" .. currentState())
        return currentState() == "joined"
    end

    queueReconnect = function(reason, initial, delay)
        if not V.alive or not V.enabled then return end
        if V.busy then V.pending = true; return end
        if V.scheduled then return end
        V.scheduled = true
        local runId = V.runId
        task.spawn(function()
            if delay and delay > 0 then task.wait(delay) end
            if V.runId ~= runId then return end
            V.scheduled = false
            if V.busy then V.pending = true; return end
            if not initial then
                local waitFor = CONFIG.RECOVER_COOLDOWN - (os.clock() - V.lastRecoverAt)
                if waitFor > 0 then task.wait(waitFor) end
            end
            if not V.alive or not V.enabled or V.runId ~= runId then return end
            if V.busy then V.pending = true; return end
            reconnectVoice(reason, initial, runId)
        end)
    end

    local function statusText()
        if not V.enabled then return "Off" end
        local word = currentState()
        local held = V.stats.eventsHeld
        local suffix = held > 0 and (" - " .. held .. " channel notices held") or ""
        if word == "joined" then return "Connected to voice" .. suffix end
        if word == "?" then return "Waiting for voice" .. suffix end
        return "Reconnecting (" .. word .. ")" .. suffix
    end

    local function snapshot()
        return { enabled = V.enabled, state = currentState(), group = V.groupId,
            eventsHeld = V.stats.eventsHeld, reconnects = V.stats.reconnects }
    end

    local function setEnabled(on, reason)
        if not V.alive then return end
        on = on == true
        if V.enabled == on then return end
        V.enabled = on
        if on then
            V.runId = V.runId + 1
            V.busy, V.pending, V.scheduled, V.refreshing = false, false, false, false
            V.leftForRefresh = false
            V.lastRecoverAt = -1e9
            V.failCount, V.nextRetryAt = 0, -1e9
            V.lastState = currentState()
            V.sawJoined = V.lastState == "joined"
            note("on (" .. tostring(reason) .. ") state=" .. V.lastState)
            hideVcHud("start")
            bindCoreGuiWatch()
            applyHolds("start")
            bindVciSignals()
            startAdiWatch()
            publishOn("start")
            queueReconnect(tostring(reason or "start"), true, 0)
        else
            V.runId = V.runId + 1
            V.busy, V.pending, V.scheduled, V.refreshing, V.sawJoined = false, false, false, false, false
            V.failCount, V.nextRetryAt = 0, -1e9
            unbindVciSignals()
            dropEventObserver(reason)
            restoreHolds(reason)
            table.clear(V.ownFns)
            stopAdiWatch()
            restoreHiddenGui()
            unbindCoreGuiWatch()
            if currentState() ~= "joined" then restoreVoiceAfterStop(reason) end
            V.leftForRefresh = false
            note("off (" .. tostring(reason) .. ")")
        end
    end

    local function destroy()
        if not V.alive then return end
        if V.enabled then setEnabled(false, "unload") end
        V.alive = false
    end

    task.spawn(function()
        while V.alive do
            task.wait(CONFIG.POLL_SEC)
            if not V.alive then break end
            if V.enabled then
                local now = os.clock()
                if (now - V.lastScanAt) >= CONFIG.RESCAN_SEC then
                    V.lastScanAt = now
                    applyHolds("rescan")
                end
                if (now - V.lastHudScanAt) >= CONFIG.VC_HUD_SCAN_SEC then
                    V.lastHudScanAt = now
                    hideVcHud("poll")
                end
                rehideTracked()
                restoreMute("poll")
                if not V.busy and not V.refreshing then
                    local okPaused, paused = callMethod(VCI, "IsPublishPaused")
                    if okPaused and paused == true then
                        publishOn("poll")
                        restoreMute("poll")
                    end
                    local word = currentState()
                    if word == "joined" then
                        V.sawJoined = true
                        V.failCount, V.nextRetryAt = 0, -1e9
                    elseif (word == "ended" or word == "failed"
                            or ((word == "joining" or word == "leaving") and V.nextRetryAt > 0))
                        and (now - V.lastRecoverAt) >= CONFIG.RECOVER_COOLDOWN
                        and now >= V.nextRetryAt then
                        queueReconnect("poll " .. word, false, 0)
                    end
                end
            end
        end
    end)

    return {
        setEnabled = setEnabled,
        destroy = destroy,
        reconnect = function(reason)
            if V.alive and V.enabled then
                V.nextRetryAt = -1e9
                queueReconnect(reason or "manual", false, 0)
            end
        end,
        statusText = statusText,
        snapshot = snapshot,
        isEnabled = function() return V.enabled end,
        muteLocalMics = function()
            scanAllAdis()
            local newApi = read(VCS, "UseNewAudioApi") == true
            local found, open = 0, 0
            for _, adi in ipairs(localAdis()) do
                found = found + 1
                pcall(function()
                    adi.Muted = true
                    if newApi then adi.Active = false end
                end)
                local ok, muted = pcall(function() return adi.Muted end)
                if not ok or muted ~= true then open = open + 1 end
            end
            if found > 0 and newApi and RobloxReplicatedStorage then
                local okF, ev = pcall(function() return RobloxReplicatedStorage:FindFirstChild("SetUserActive") end)
                if okF and ev then pcall(function() ev:FireServer(false) end) end
            end
            return found, open
        end,
    }
end)()

-- ---------- character helpers ----------
local function getChar() return lp.Character end
local function getHum()
    local ch = getChar()
    return ch and ch:FindFirstChildOfClass("Humanoid")
end
local function getHRP()
    local ch = getChar()
    return ch and ch:FindFirstChild("HumanoidRootPart")
end

-- ---------- Screening bypass, ref-counted so speed / noclip / goto don't fight ----------
-- keep Screening=true while speed, noclip, or an active gotoConn is set.
local function wantsScreening()
    return isGakuran and (S.speedOn or S.noclipOn or (S.gotoConn ~= nil))
end
local function syncScreening()
    if not isGakuran then return end
    local ch = getChar()
    if not ch then return end
    if wantsScreening() then
        pcall(function() ch:SetAttribute("Screening", true) end)
    else
        pcall(function() ch:SetAttribute("Screening", nil) end)
    end
end

-- ---------- speed core ----------
local function applySpeed()
    local hum, ch = getHum(), getChar()
    if not (hum and ch) then return end
    syncScreening()
    if S.speedOn then
        if S.normalSpeed == nil then S.normalSpeed = hum.WalkSpeed end
        hum.WalkSpeed = S.speed
    elseif S.normalSpeed then
        -- Only undo our own write: most games do not walk at 16.
        hum.WalkSpeed = S.normalSpeed
        S.normalSpeed = nil
    end
end

local function bindCharacter(ch)
    local hum = ch:FindFirstChildOfClass("Humanoid") or ch:WaitForChild("Humanoid", 5)
    if not hum then return end
    S.normalSpeed = nil -- a new character starts at the game's own speed
    applySpeed()
    -- One write per frame right before physics. Reacting to WalkSpeed.Changed
    -- ping-pongs with games that set WalkSpeed every frame themselves, which
    -- flickers their walk/run animation state and makes the character bounce.
    track(RunService.PreSimulation:Connect(function()
        if S.speedOn and hum.Parent and hum.WalkSpeed ~= S.speed then hum.WalkSpeed = S.speed end
    end))
    if isGakuran then
        track(ch:GetAttributeChangedSignal("Screening"):Connect(function()
            if wantsScreening() and ch:GetAttribute("Screening") ~= true then
                pcall(function() ch:SetAttribute("Screening", true) end)
            end
        end))
    end
end

local function refreshBind()
    clearConns()
    local ch = getChar()
    if ch then bindCharacter(ch) end
    track(lp.CharacterAdded:Connect(function(newChar)
        task.wait(0.15)
        bindCharacter(newChar)
    end))
end

local function setSpeed(n)
    S.speed = math.clamp(math.floor(n), 1, 500)
    S.speedOn = true
    applySpeed()
    log("loopspeed ON @ " .. S.speed)
end
local function disableSpeed()
    S.speedOn = false
    applySpeed()
    log("loopspeed OFF")
end
local function toggleSpeed()
    if S.speedOn then disableSpeed() else setSpeed(S.speed) end
end

-- ---------- fuzzy player finder (username + display name) ----------
-- exact -> prefix -> substring. "res" matches "resetyv".
local function findPlayer(query)
    if not query or query == "" then return nil end
    query = query:lower()
    local players = Players:GetPlayers()
    -- exact
    for _, p in ipairs(players) do
        if p ~= lp and (p.Name:lower() == query or p.DisplayName:lower() == query) then return p end
    end
    -- prefix
    for _, p in ipairs(players) do
        if p ~= lp and (p.Name:lower():sub(1, #query) == query
                     or p.DisplayName:lower():sub(1, #query) == query) then return p end
    end
    -- substring
    for _, p in ipairs(players) do
        if p ~= lp and (p.Name:lower():find(query, 1, true)
                     or p.DisplayName:lower():find(query, 1, true)) then return p end
    end
    return nil
end

-- ---------- goto / clicktp: instant CFrame TP; HQ noclip (Stepped) ----------
local noclipSteppedConn, noclipDescConn, noclipCharAddedConn

local function stopGoto()
    if S.gotoConn then
        pcall(function() S.gotoConn:Disconnect() end)
        S.gotoConn = nil
        syncScreening()
    end
end

local function teleportToPos(worldPos)
    local hrp = getHRP()
    if not hrp then log("no HumanoidRootPart") return false end
    if isGakuran then
        local ch = getChar()
        if ch then pcall(function() ch:SetAttribute("Screening", true) end) end
    end
    hrp.CFrame = CFrame.new(worldPos) * hrp.CFrame.Rotation
    hrp.AssemblyLinearVelocity = Vector3.zero
    pcall(function() hrp.AssemblyAngularVelocity = Vector3.zero end)
    syncScreening()
    return true
end

-- Cached BasePart list for the current character — avoids a fresh GetDescendants() alloc
-- every Stepped frame. Populated on strip, kept current via DescendantAdded.
local noclipParts = {}

local function stripNoclipParts(ch)
    table.clear(noclipParts)
    if not ch then return end
    for _, part in ipairs(ch:GetDescendants()) do
        if part:IsA("BasePart") then
            noclipParts[#noclipParts + 1] = part
            pcall(function() part.CanCollide = false end)
        end
    end
end

local function hookNoclipDesc(ch)
    if noclipDescConn then
        pcall(function() noclipDescConn:Disconnect() end)
        noclipDescConn = nil
    end
    if not ch then return end
    stripNoclipParts(ch)
    noclipDescConn = ch.DescendantAdded:Connect(function(inst)
        if inst:IsA("BasePart") then
            noclipParts[#noclipParts + 1] = inst
            pcall(function() inst.CanCollide = false end)
        end
    end)
end

local function setNoclipHumStates(hum, noclipActive)
    if not hum then return end
    pcall(function()
        hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, not noclipActive)
        hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, not noclipActive)
    end)
end

local function clearNoclipConns()
    if noclipSteppedConn then
        pcall(function() noclipSteppedConn:Disconnect() end)
        noclipSteppedConn = nil
    end
    if noclipDescConn then
        pcall(function() noclipDescConn:Disconnect() end)
        noclipDescConn = nil
    end
    if noclipCharAddedConn then
        pcall(function() noclipCharAddedConn:Disconnect() end)
        noclipCharAddedConn = nil
    end
end

local function restoreNoclipCollide(ch)
    if not ch then return end
    -- Skip HumanoidRootPart: R15 keeps HRP CanCollide=false; forcing true causes stuck physics.
    for _, name in ipairs({
        "Head", "Torso", "UpperTorso", "LowerTorso",
        "Left Arm", "Right Arm", "Left Leg", "Right Leg",
        "LeftUpperArm", "LeftLowerArm", "LeftHand",
        "RightUpperArm", "RightLowerArm", "RightHand",
        "LeftUpperLeg", "LeftLowerLeg", "LeftFoot",
        "RightUpperLeg", "RightLowerLeg", "RightFoot",
    }) do
        local part = ch:FindFirstChild(name)
        if part and part:IsA("BasePart") then
            pcall(function() part.CanCollide = true end)
        end
    end
end

local function setNoclip(on)
    on = on and true or false
    if S.noclipOn == on then return end
    S.noclipOn = on
    if on then
        clearNoclipConns()
        hookNoclipDesc(getChar())
        setNoclipHumStates(getHum(), true)
        -- Re-assert against anything that re-enables collision (ragdoll/equip/animation).
        -- Uses the cached noclipParts list (kept current by hookNoclipDesc's DescendantAdded)
        -- instead of a fresh GetDescendants() alloc every frame, and skips parts that are
        -- already CanCollide=false so the common case is a cheap property read, not a set+pcall.
        noclipSteppedConn = RunService.Stepped:Connect(function()
            if not S.noclipOn then return end
            for i = 1, #noclipParts do
                local part = noclipParts[i]
                if part.Parent and part.CanCollide then
                    pcall(function() part.CanCollide = false end)
                end
            end
        end)
        noclipCharAddedConn = lp.CharacterAdded:Connect(function(newChar)
            if not S.noclipOn then return end
            task.wait(0.15)
            if not S.noclipOn then return end
            hookNoclipDesc(newChar)
            local hum = newChar:FindFirstChildOfClass("Humanoid")
                or newChar:WaitForChild("Humanoid", 5)
            setNoclipHumStates(hum, true)
        end)
        syncScreening()
        log("noclip ON")
    else
        clearNoclipConns()
        setNoclipHumStates(getHum(), false)
        restoreNoclipCollide(getChar())
        syncScreening()
        log("noclip OFF")
    end
end
S.setNoclip = setNoclip

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local blockcastSize = Vector3.new(1, 1, 1)

local function raycastFromMouse(maxDist)
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    local mpos = UserInputService:GetMouseLocation()
    local inset = GuiService:GetGuiInset()
    local ray = cam:ViewportPointToRay(mpos.X - inset.X, mpos.Y - inset.Y)
    local ch = getChar()
    rayParams.FilterDescendantsInstances = ch and { ch } or {}
    local dist = maxDist or S.clickTpDist
    local hit = workspace:Raycast(ray.Origin, ray.Direction * dist, rayParams)
    if hit then return hit.Position end
    -- Thin raycast misses on edges/thin geometry (railings, signage, angled roof lips). Fall
    -- back to a small blockcast (~1 stud) only when the exact raycast found nothing — same
    -- filter, same distance, just forgiving of a near-miss instead of leaving clicktp dead.
    local ok, blockHit = pcall(function()
        return workspace:Blockcast(CFrame.new(ray.Origin), blockcastSize, ray.Direction * dist, rayParams)
    end)
    if ok and blockHit then return blockHit.Position end
    return nil
end

local function clickTpHoldActive()
    if S.clickTpMode == "click" then return true end
    if S.clickTpMode ~= "hold" then return false end
    local key = S.binds.clicktp
    if not key then return true end
    return S.clickTpHeld or UserInputService:IsKeyDown(key)
end

local function clickTeleport()
    local pos = raycastFromMouse()
    if not pos then log("clicktp: no surface under cursor") return false end
    log("clicktp -> "
        .. tostring(math.floor(pos.X)) .. ","
        .. tostring(math.floor(pos.Y)) .. ","
        .. tostring(math.floor(pos.Z)))
    return teleportToPos(pos + Vector3.new(0, S.tpYOffset, 0))
end
S.clickTeleport = clickTeleport

local function setClickTp(on)
    S.clickTpOn = on
    if not on then
        S.clickTpHeld = false
        S.clickTpArmed = false
    end
    local mode = S.clickTpMode
    local key = S.binds.clicktp
    if on then
        if mode == "click" then
            log("clicktp ON (left-click to teleport)")
        elseif mode == "toggle" then
            log("clicktp ON (toggle + " .. (key and key.Name or "?") .. ", then click)")
        else
            log("clicktp ON (hold " .. (key and key.Name or "?") .. " + click)")
        end
    else
        log("clicktp OFF")
    end
end
S.setClickTp = setClickTp

local function gotoPlayer(p)
    stopGoto()
    local tgtChar = p.Character
    local tgtHRP = tgtChar and tgtChar:FindFirstChild("HumanoidRootPart")
    local pos = tgtHRP and tgtHRP.Position
    -- StreamingEnabled games stream a far player's parts out but keep the model
    -- and its pivot (Project Slayers 2, 2026-09-23): go to the pivot, and the
    -- parts stream back in on arrival.
    if not pos and tgtChar then
        local ok, cf = pcall(tgtChar.GetPivot, tgtChar)
        if ok and cf and cf.Position.Magnitude > 1 then pos = cf.Position end
    end
    if not pos then log("target has no character") return false end
    if not teleportToPos(pos + Vector3.new(0, S.tpYOffset, 0)) then return false end
    log("goto " .. p.Name .. " (" .. p.DisplayName .. ")")
    return true
end

-- Gakuran antivoid. Dump SpawnServiceUtils (0882.lua):
--   VOID_MARGIN_STUDS = 50
--   VOID_CHECK_INTERVAL = 0.2  (server/client poll — too slow for a fall)
--   GetVoidThresholdY = workspace.FallenPartsDestroyHeight - 50
-- Engine kill is FallenPartsDestroyHeight. Game death flag is 50 BELOW that.
-- Rescue must fire ABOVE destroy height. Last grounded CFrame, else SpawnLocation.
do
    local VOID_MARGIN = 50
    local RESCUE_ABOVE_DESTROY = 80
    local PREDICT_SEC = 0.15
    local SAFE_ABOVE_DESTROY = 200
    local antiVoidConn = nil
    local lastSafe = nil
    local lastRescueAt = 0
    local lastLogAt = 0

    local function destroyY()
        local y = workspace.FallenPartsDestroyHeight
        if type(y) ~= "number" then y = -500 end
        return y
    end

    local function gameVoidY()
        return destroyY() - VOID_MARGIN
    end

    local function isDead(ch)
        if not ch then return true end
        if ch:GetAttribute("Dead") == true then return true end
        if lp:GetAttribute("Dead") == true then return true end
        return false
    end

    local function recordSafe(hrp, hum)
        if not hrp then return end
        local y = hrp.Position.Y
        if y < destroyY() + SAFE_ABOVE_DESTROY then return end
        if hum then
            local st = hum:GetState()
            if st == Enum.HumanoidStateType.Freefall
                or st == Enum.HumanoidStateType.FallingDown
                or st == Enum.HumanoidStateType.Dead then
                return
            end
            if hum.FloorMaterial == Enum.Material.Air then return end
        end
        lastSafe = hrp.CFrame
    end

    local function mapFallback()
        local spawn = workspace:FindFirstChildOfClass("SpawnLocation")
        if spawn and spawn:IsA("BasePart") then
            return spawn.CFrame * CFrame.new(0, 4, 0)
        end
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= lp and p.Character then
                local r = p.Character:FindFirstChild("HumanoidRootPart")
                if r and r.Position.Y > destroyY() + SAFE_ABOVE_DESTROY then
                    return r.CFrame * CFrame.new(0, 3, 0)
                end
            end
        end
        return CFrame.new(0, 8, 0)
    end

    local function lowestY(ch, hrp)
        local y = hrp.Position.Y
        for _, part in ipairs(ch:GetChildren()) do
            if part:IsA("BasePart") then
                local py = part.Position.Y - part.Size.Y * 0.5
                if py < y then y = py end
            end
        end
        return y
    end

    local function rescueNow(hrp)
        local now = os.clock()
        if now - lastRescueAt < 0.05 then return end
        lastRescueAt = now
        local dest = lastSafe or mapFallback()
        local pos = dest.Position
        if pos.Y < destroyY() + SAFE_ABOVE_DESTROY then
            dest = mapFallback()
            pos = dest.Position
        end
        teleportToPos(pos + Vector3.new(0, 3, 0))
        if now - lastLogAt > 1 then
            lastLogAt = now
            log(string.format(
                "antivoid rescue y=%.1f destroy=%.1f gameVoid=%.1f",
                hrp.Position.Y, destroyY(), gameVoidY()))
        end
    end

    local function tick()
        if not S.antiVoidOn then return end
        local ch = getChar()
        local hrp = getHRP()
        local hum = getHum()
        if not (ch and hrp and hum) then return end
        if isDead(ch) then return end
        recordSafe(hrp, hum)
        local dy = destroyY()
        local y = lowestY(ch, hrp)
        local vy = hrp.AssemblyLinearVelocity.Y
        local eta = math.huge
        if vy < -1 then
            eta = (y - dy) / -vy
        end
        if y <= dy + RESCUE_ABOVE_DESTROY or eta < PREDICT_SEC or y <= gameVoidY() + RESCUE_ABOVE_DESTROY then
            rescueNow(hrp)
        end
    end

    local function setAntiVoid(on)
        on = on and true or false
        if not isGakuran then
            S.antiVoidOn = false
            if antiVoidConn then
                pcall(function() antiVoidConn:Disconnect() end)
                antiVoidConn = nil
            end
            return
        end
        S.antiVoidOn = on
        if on then
            if not antiVoidConn then
                antiVoidConn = RunService.Heartbeat:Connect(tick)
            end
            log("antivoid ON (rescue " .. tostring(RESCUE_ABOVE_DESTROY)
                .. " studs above FallenPartsDestroyHeight)")
        else
            if antiVoidConn then
                pcall(function() antiVoidConn:Disconnect() end)
                antiVoidConn = nil
            end
            log("antivoid OFF")
        end
    end
    S.setAntiVoid = setAntiVoid
    S._antiVoidDestroy = function()
        S.antiVoidOn = false
        if antiVoidConn then
            pcall(function() antiVoidConn:Disconnect() end)
            antiVoidConn = nil
        end
    end
end

refreshBind()

-- ---------- saved positions: per-place file, persistent across restarts ----------
-- File admin_positions_<placeId>.txt, lines "slot=x,y,z". Auto-loaded at inject
-- for THIS place only (filename carries the placeId, so games never mix).
-- do-block: keeps these locals off the main-chunk register budget (Luau 200-local
-- cap — adding them top-level broke compile at tryClickTp).
do
local POS_FILE = "admin_positions_" .. tostring(game.PlaceId) .. ".txt"
S.savedPos = {}

local function loadSavedPositions()
    if not isfile or not readfile then return end
    local ok, raw = pcall(readfile, POS_FILE)
    if not ok or not raw or raw == "" then return end
    local n = 0
    for line in raw:gmatch("[^\r\n]+") do
        local slot, x, y, z = line:match("^(%d+)=([%-%d%.]+),([%-%d%.]+),([%-%d%.]+)$")
        slot, x, y, z = tonumber(slot), tonumber(x), tonumber(y), tonumber(z)
        if slot and x and y and z then
            S.savedPos[slot] = Vector3.new(x, y, z)
            n = n + 1
        end
    end
    if n > 0 then log("positions loaded: " .. n .. " slot(s) for this game") end
end

local function writeSavedPositions()
    if not writefile then log("no writefile — positions not persistent") return end
    local lines = {}
    for slot, pos in pairs(S.savedPos) do
        table.insert(lines, string.format("%d=%.2f,%.2f,%.2f", slot, pos.X, pos.Y, pos.Z))
    end
    table.sort(lines)
    pcall(function() writefile(POS_FILE, table.concat(lines, "\n")) end)
end

local function savePosition(slot)
    slot = tonumber(slot)
    if not slot or slot < 1 or slot > 9 then log("usage: savepos <1-9>") return false end
    local hrp = getHRP()
    if not hrp then log("no HumanoidRootPart") return false end
    S.savedPos[slot] = hrp.Position
    writeSavedPositions()
    log(string.format("saved pos %d (%.0f, %.0f, %.0f)", slot, hrp.Position.X, hrp.Position.Y, hrp.Position.Z))
    return true
end

local function loadPosition(slot)
    slot = tonumber(slot)
    if not slot or slot < 1 or slot > 9 then log("usage: loadpos <1-9>") return false end
    local pos = S.savedPos[slot]
    if not pos then log("pos " .. slot .. " empty — savepos " .. slot .. " first") return false end
    if not teleportToPos(pos) then return false end
    log("loaded pos " .. slot)
    return true
end
S.savePosition = savePosition
S.loadPosition = loadPosition

loadSavedPositions()
end

-- ==========================================================
--  ESP (universal box/name/distance) + Gakuran health bars
--  One Heartbeat loop, per-player Drawing objects reused.
--  Health bar only draws on Gakuran (reads Humanoid.Health/
--  MaxHealth directly -- standard replicated props, confirmed
--  via HealthServiceClient dump, no permission gate needed).
-- ==========================================================
local ESP = {
    enabled = false,
    maxDistance = 500,
    entries = {},
    feat = { skeleton = true, boxes = false, names = true, distance = true, health = true },
}
S.ESP = ESP

local FULL_COLOR = Color3.fromRGB(80, 220, 90)
local HALF_COLOR = Color3.fromRGB(230, 200, 60)
local LOW_COLOR  = Color3.fromRGB(230, 60, 60)
local LOW_PULSE_COLOR = Color3.fromRGB(255, 255, 255)

local function adminGuiParent()
    return (gethui and gethui()) or game:GetService("CoreGui")
end

-- Text + health render via a native BillboardGui (Roblox's SDF/vector font =
-- crisp at any size). The Drawing lib rasterizes text as a bitmap -> pixelated,
-- so it's used ONLY for the 2D screen-space box, which is a shape not text.
local espGuiParent = adminGuiParent()
local BAR_PX_W, BAR_PX_H = 64, 8   -- health bar size in the billboard (px)

-- skeleton bone pairs (part names). R15 = 14 segments, R6 = 5. We pre-allocate
-- 14 lines per player and just hide the unused ones on R6 rigs.
local R15_BONES = {
    { "Head", "UpperTorso" }, { "UpperTorso", "LowerTorso" },
    { "UpperTorso", "LeftUpperArm" }, { "LeftUpperArm", "LeftLowerArm" }, { "LeftLowerArm", "LeftHand" },
    { "UpperTorso", "RightUpperArm" }, { "RightUpperArm", "RightLowerArm" }, { "RightLowerArm", "RightHand" },
    { "LowerTorso", "LeftUpperLeg" }, { "LeftUpperLeg", "LeftLowerLeg" }, { "LeftLowerLeg", "LeftFoot" },
    { "LowerTorso", "RightUpperLeg" }, { "RightUpperLeg", "RightLowerLeg" }, { "RightLowerLeg", "RightFoot" },
}
local R6_BONES = {
    { "Head", "Torso" },
    { "Torso", "Left Arm" }, { "Torso", "Right Arm" },
    { "Torso", "Left Leg" }, { "Torso", "Right Leg" },
}
local SKEL_LINES = 14
local SKEL_COLOR = Color3.fromRGB(235, 235, 235)

local HAS_DRAWING = type(Drawing) == "table" and type(Drawing.new) == "function"

local function stubDraw()
    return setmetatable({ Visible = false }, {
        __index = function(_, k)
            if k == "Remove" then return function() end end
            return nil
        end,
        __newindex = function() end,
    })
end

local function newLine()
    if not HAS_DRAWING then return stubDraw() end
    local l = Drawing.new("Line")
    l.Thickness, l.Color, l.Transparency, l.Visible = 1, SKEL_COLOR, 1, false
    return l
end

local function newBox()
    if not HAS_DRAWING then return stubDraw() end
    local b = Drawing.new("Square")
    b.Thickness, b.Filled, b.Color, b.Visible = 1, false, Color3.fromRGB(255, 60, 60), false
    return b
end

local function makeEntry(p)
    local bill = Instance.new("BillboardGui")
    bill.Name = UI.esp
    bill.Size = UDim2.fromOffset(220, 46)
    bill.StudsOffset = Vector3.new(0, 2.6, 0)   -- float above the head
    bill.AlwaysOnTop = true
    bill.LightInfluence = 0
    bill.MaxDistance = ESP.maxDistance
    bill.Enabled = false
    bill.Parent = espGuiParent

    local nameLbl = Instance.new("TextLabel")
    nameLbl.BackgroundTransparency = 1
    nameLbl.Size = UDim2.new(1, 0, 0, 18)
    nameLbl.Position = UDim2.fromOffset(0, 0)
    nameLbl.Font = Enum.Font.GothamBold
    nameLbl.TextSize = 15
    nameLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
    nameLbl.TextStrokeTransparency = 0.4
    nameLbl.Parent = bill

    local skel = {}
    for i = 1, SKEL_LINES do skel[i] = newLine() end
    local e = { box = newBox(), bill = bill, nameLbl = nameLbl, skel = skel, skelRig = nil }

    if isGakuran then
        local hpBg = Instance.new("Frame")
        hpBg.AnchorPoint = Vector2.new(0.5, 0)
        hpBg.Position = UDim2.new(0.5, 0, 0, 20)
        hpBg.Size = UDim2.fromOffset(BAR_PX_W, BAR_PX_H)
        hpBg.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
        hpBg.BorderSizePixel = 0
        hpBg.Parent = bill
        local hpFill = Instance.new("Frame")
        hpFill.Size = UDim2.new(1, 0, 1, 0)
        hpFill.BackgroundColor3 = FULL_COLOR
        hpFill.BorderSizePixel = 0
        hpFill.Parent = hpBg
        e.hpBg, e.hpFill = hpBg, hpFill
    end

    local distLbl = Instance.new("TextLabel")
    distLbl.BackgroundTransparency = 1
    distLbl.Size = UDim2.new(1, 0, 0, 15)
    distLbl.Position = UDim2.fromOffset(0, isGakuran and 30 or 20)
    distLbl.Font = Enum.Font.GothamBold
    distLbl.TextSize = 13
    distLbl.TextColor3 = Color3.fromRGB(210, 210, 210)
    distLbl.TextStrokeTransparency = 0.4
    distLbl.Parent = bill
    e.distLbl = distLbl

    ESP.entries[p] = e
end
local function killEntry(p)
    local e = ESP.entries[p]
    if not e then return end
    pcall(function() e.box:Remove() end)
    pcall(function() e.bill:Destroy() end)
    for _, l in ipairs(e.skel) do pcall(function() l:Remove() end) end
    ESP.entries[p] = nil
end
local function hideEntry(e)
    e.box.Visible = false
    e.bill.Enabled = false
    for _, l in ipairs(e.skel) do l.Visible = false end
end

-- Cache stable rig parts per character. Screen points still refresh every render
-- frame, preserving ESP cadence and rendered output.
local function updateSkeleton(e, ch, camera)
    local rig = e.skelRig
    if rig and rig.character ~= ch then
        e.skelRig = nil
        rig = nil
    elseif rig then
        for _, part in ipairs(rig.parts) do
            if part.Parent ~= ch then
                rig = nil
                break
            end
        end
    end

    if not rig then
        local bones = ch:FindFirstChild("UpperTorso") and R15_BONES or R6_BONES
        local parts, points, names = {}, {}, {}
        local seen = {}
        for _, bone in ipairs(bones) do
            for _, name in ipairs(bone) do
                if not seen[name] then
                    local part = ch:FindFirstChild(name)
                    if not part then
                        -- Incomplete/custom rigs retain the original dynamic lookup path:
                        -- a missing part can appear later without changing rendered behavior.
                        local cache = {}
                        local function scr(partName)
                            local c = cache[partName]
                            if c == nil then
                                local current = ch:FindFirstChild(partName)
                                if current then
                                    local v, on = camera:WorldToViewportPoint(current.Position)
                                    c = { Vector2.new(v.X, v.Y), on }
                                else
                                    c = false
                                end
                                cache[partName] = c
                            end
                            return c
                        end
                        for i, line in ipairs(e.skel) do
                            local b = bones[i]
                            if b then
                                local a, d = scr(b[1]), scr(b[2])
                                if a and d and a[2] and d[2] then
                                    line.From, line.To, line.Visible = a[1], d[1], true
                                else
                                    line.Visible = false
                                end
                            else
                                line.Visible = false
                            end
                        end
                        return
                    end
                    seen[name] = true
                    names[#names + 1] = name
                    parts[#parts + 1] = part
                    points[name] = {}
                end
            end
        end
        rig = { character = ch, bones = bones, parts = parts, points = points, names = names }
        e.skelRig = rig
    end

    for i, name in ipairs(rig.names) do
        local v, on = camera:WorldToViewportPoint(rig.parts[i].Position)
        local point = rig.points[name]
        point.value = Vector2.new(v.X, v.Y)
        point.onScreen = on
    end

    for i, line in ipairs(e.skel) do
        local b = rig.bones[i]
        if b then
            local a, d = rig.points[b[1]], rig.points[b[2]]
            if a.onScreen and d.onScreen then
                line.From, line.To, line.Visible = a.value, d.value, true
            else
                line.Visible = false
            end
        else
            line.Visible = false
        end
    end
end

local camera = workspace.CurrentCamera
local function espUpdate()
    if not ESP.enabled then return end
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= lp then
            local ch = p.Character
            local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
            local hum = ch and ch:FindFirstChildOfClass("Humanoid")
            if not ESP.entries[p] then makeEntry(p) end
            local e = ESP.entries[p]

            if hrp and hum and hum.Health > 0 then
                local dist = (camera.CFrame.Position - hrp.Position).Magnitude
                if dist <= ESP.maxDistance then
                    -- native billboard (auto-tracks the head, crisp text)
                    local adornee = ch:FindFirstChild("Head") or hrp
                    if e.bill.Adornee ~= adornee then e.bill.Adornee = adornee end
                    e.bill.Enabled = true

                    e.nameLbl.Text = p.DisplayName
                    e.nameLbl.Visible = ESP.feat.names

                    e.distLbl.Text = string.format("%dm", math.floor(dist / 3))
                    e.distLbl.Visible = ESP.feat.distance

                    if e.hpBg then
                        if ESP.feat.health and hum.MaxHealth > 0 then
                            local ratio = math.clamp(hum.Health / hum.MaxHealth, 0, 1)
                            local color
                            if ratio > 0.66 then color = FULL_COLOR
                            elseif ratio > 0.33 then color = HALF_COLOR
                            else
                                local pulse = 0.5 + 0.5 * math.sin(os.clock() * 8)
                                color = LOW_COLOR:Lerp(LOW_PULSE_COLOR, pulse * 0.25)
                            end
                            e.hpFill.Size = UDim2.new(math.max(0.02, ratio), 0, 1, 0)
                            e.hpFill.BackgroundColor3 = color
                            e.hpBg.Visible = true
                        else
                            e.hpBg.Visible = false
                        end
                    end

                    -- 2D screen-space box (Drawing) -- needs on-screen point
                    local pos, onScreen = camera:WorldToViewportPoint(hrp.Position)
                    if ESP.feat.boxes and onScreen then
                        local halfH = (ch.GetExtentsSize and ch:GetExtentsSize().Y or 5) * 0.5
                        local topPos = camera:WorldToViewportPoint(hrp.Position + Vector3.new(0, halfH + 2, 0))
                        local botPos = camera:WorldToViewportPoint(hrp.Position - Vector3.new(0, halfH, 0))
                        local h = math.max(4, (Vector2.new(topPos.X, topPos.Y) - Vector2.new(botPos.X, botPos.Y)).Magnitude)
                        local w = h * 0.55
                        local center = Vector2.new(pos.X, (topPos.Y + botPos.Y) / 2)
                        e.box.Size = Vector2.new(w, h)
                        e.box.Position = center - Vector2.new(w / 2, h / 2)
                        e.box.Visible = true
                    else
                        e.box.Visible = false
                    end

                    -- skeleton
                    if ESP.feat.skeleton then
                        updateSkeleton(e, ch, camera)
                    else
                        for _, l in ipairs(e.skel) do l.Visible = false end
                    end
                else
                    hideEntry(e)
                end
            else
                hideEntry(e)
            end
        end
    end
end

local function setEspEnabled(on)
    ESP.enabled = on
    if not on then
        for _, e in pairs(ESP.entries) do hideEntry(e) end
    end
end
S.setEspEnabled = setEspEnabled

local PERSIST_FILE = "admin_settings.txt"
local pendingPersist = nil

function S.savePersistedState()
    if not writefile then return end
    local f = ESP.feat
    local lines = {
        "placeId=" .. tostring(game.PlaceId),
        "speedOn=" .. tostring(S.speedOn),
        "speed=" .. tostring(S.speed),
        "gotoSpeed=" .. tostring(S.gotoSpeed),
        "esp=" .. tostring(ESP.enabled),
        "feat_skeleton=" .. tostring(f.skeleton),
        "feat_boxes=" .. tostring(f.boxes),
        "feat_names=" .. tostring(f.names),
        "feat_distance=" .. tostring(f.distance),
        "feat_health=" .. tostring(f.health),
        "afk=" .. tostring(S.afkOn),
        "fps=" .. tostring(S.fpsOn),
        "lowQuality=" .. tostring(S.lowQualityOn == true),
        "fullbright=" .. tostring(S.fullbrightOn),
        "nofog=" .. tostring(S.nofogOn),
        "fbBrightness=" .. tostring(S.fbBrightness),
        "freecamSpeed=" .. tostring(S.freecamSpeed),
        "freecamSens=" .. tostring(S.freecamSens),
        "clickTpOn=" .. tostring(S.clickTpOn),
        "clickTpDist=" .. tostring(S.clickTpDist),
        "clickTpMode=" .. tostring(S.clickTpMode),
        "tpYOffset=" .. tostring(S.tpYOffset),
        "noclipOn=" .. tostring(S.noclipOn),
        "airwalkOn=" .. tostring(S.airwalkOn == true),
        "antiVoidOn=" .. tostring(S.antiVoidOn == true),
        "voiceSessionOn=" .. tostring(S.voiceSessionOn == true),
    }
    -- Set only by `respawn fresh`, consumed once on the next load. Roblox caches
    -- a player's character appearance for the whole session, so a death-respawn
    -- always rebuilds the avatar the server already had. Only a new session
    -- refetches it, which means the position has to survive the teleport.
    if S.pendingRespawnCF then
        local p = S.pendingRespawnCF.Position
        table.insert(lines, string.format("respawnCF=%.3f,%.3f,%.3f", p.X, p.Y, p.Z))
    end
    for action, key in pairs(S.binds) do
        table.insert(lines, "bind_" .. action .. "=" .. (key and key.Name or "none"))
    end
    pcall(function() writefile(PERSIST_FILE, table.concat(lines, "\n")) end)
end

function S.restorePersistedState()
    if not isfile or not readfile then return end
    if not isfile(PERSIST_FILE) then return end
    local raw = readfile(PERSIST_FILE)
    if not raw or raw == "" then return end

    local data = {}
    for line in raw:gmatch("[^\r\n]+") do
        local k, v = line:match("^([^=]+)=(.*)$")
        if k then data[k] = v end
    end

    local savedPlace = tonumber(data.placeId)
    if savedPlace and savedPlace ~= game.PlaceId then
        -- Another game: keys and preferences stay, whatever was running there does not.
        for _, key in ipairs({ "speedOn", "esp", "fullbright", "nofog", "clickTpOn", "noclipOn", "airwalkOn", "antiVoidOn", "respawnCF" }) do data[key] = nil end
    end

    pendingPersist = data
end

local setFpsEnabled, setFullbright, setNofog

local function applyPersistedState()
    local data = pendingPersist
    if not data then return end
    pendingPersist = nil

    local gs = tonumber(data.gotoSpeed)
    if gs then S.gotoSpeed = math.clamp(gs, 16, 1000) end

    for _, key in ipairs({ "skeleton", "boxes", "names", "distance", "health" }) do
        local v = data["feat_" .. key]
        if v ~= nil then ESP.feat[key] = (v == "true") end
    end

    if data.esp == "true" then setEspEnabled(true) end

    local n = tonumber(data.speed)
    if n then S.speed = math.clamp(math.floor(n), 1, 500) end
    if data.speedOn == "true" then setSpeed(S.speed) end
    if data.afk == "false" then S.afkOn = false end

    if data.fps == "true" then setFpsEnabled(true) end
    if data.lowQuality == "true" then S.setLowQuality(true) end
    if data.fullbright == "true" then setFullbright(true) end
    if data.nofog == "true" then setNofog(true) end
    local fb = tonumber(data.fbBrightness)
    if fb then S.fbBrightness = math.clamp(fb, 0.5, 10) end
    local fcs = tonumber(data.freecamSpeed)
    if fcs then S.freecamSpeed = math.clamp(fcs, 5, 500) end
    local fcn = tonumber(data.freecamSens)
    if fcn then S.freecamSens = math.clamp(fcn, 0.0005, 0.02) end

    local ctd = tonumber(data.clickTpDist)
    if ctd then S.clickTpDist = math.clamp(ctd, 50, 10000) end
    local thy = tonumber(data.tpYOffset)
    if thy then S.tpYOffset = math.clamp(thy, 0, 50) end
    if data.clickTpMode == "toggle" or data.clickTpMode == "hold" or data.clickTpMode == "click" then
        S.clickTpMode = data.clickTpMode
    end
    if data.clickTpOn == "true" then setClickTp(true) end
    if data.noclipOn == "true" then setNoclip(true) end
    if data.airwalkOn == "true" and S.setAirwalk then S.setAirwalk(true) end
    if data.antiVoidOn == "true" and S.setAntiVoid then S.setAntiVoid(true) end
    S.voiceSessionOn = data.voiceSessionOn == "true"
    if S.voiceSessionOn and vcSession then vcSession.setEnabled(true, "restore") end

    for k, v in pairs(data) do
        local action = k:match("^bind_(.+)$")
        -- noclip key binds are never restored: a saved N kept toggling noclip from
        -- ordinary game key presses. Noclip is command-only (`noclip on|off`).
        if action == "noclip" then action = nil end
        if action then
            if v == "none" or v == "" then
                S.binds[action] = nil
            else
                local key = Enum.KeyCode[v]
                if key then S.binds[action] = key end
            end
        end
    end

    -- `respawn fresh` teleported us to get a new session (and therefore a
    -- re-fetched avatar). Put us back where we were, then clear the marker so a
    -- later plain rejoin does not inherit it.
    local rx, ry, rz = tostring(data.respawnCF or ""):match("^(-?[%d%.]+),(-?[%d%.]+),(-?[%d%.]+)$")
    if rx then
        local target = CFrame.new(tonumber(rx), tonumber(ry), tonumber(rz))
        S.pendingRespawnCF = nil
        task.spawn(function()
            local deadline = os.clock() + 20
            local root
            repeat
                root = getHRP()
                if root then break end
                task.wait(0.25)
            until os.clock() > deadline
            if not root then log("respawn fresh: no HumanoidRootPart after rejoin") return end
            -- Same short re-assert window the in-place respawn uses: the game
            -- sets its own spawn CFrame a few frames after the parts appear.
            local hold = os.clock() + 1.5
            repeat
                root.CFrame = target
                root.AssemblyLinearVelocity = Vector3.zero
                pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
                task.wait(0.1)
            until os.clock() > hold
            log("respawn fresh: avatar re-fetched, position restored")
        end)
        pcall(S.savePersistedState)
    end

    log("settings restored")
end
track(RunService.RenderStepped:Connect(espUpdate))
track(Players.PlayerRemoving:Connect(killEntry))

-- ==========================================================
--  Command bar GUI (minimal, typing-first)
-- ==========================================================
local function mk(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end

local barStyle = {
    kit = G.__R3ST_HOST and G.__R3ST_HOST.ui,
    open = false,
    generation = 0,
    motion = { fast = 0.10, base = 0.14, slow = 0.20 },
    colors = {
        panel = Color3.fromRGB(20, 20, 24), line = Color3.fromRGB(58, 58, 70),
        text = Color3.fromRGB(242, 242, 247), dim = Color3.fromRGB(152, 152, 164),
        good = Color3.fromRGB(72, 205, 57), bad = Color3.fromRGB(255, 120, 120),
    },
}
if barStyle.kit then
    barStyle.colors = barStyle.kit.COL
    barStyle.motion = barStyle.kit.MOTION
end
-- Studio tokens: older kits lack the accent ladder, so fill gaps without
-- mutating the shared kit table.
do
    local base = barStyle.colors
    local function pick(k, r, g, b) return base[k] or Color3.fromRGB(r, g, b) end
    barStyle.colors = setmetatable({
        bg = pick("bg", 9, 9, 13), card = pick("card", 26, 26, 35),
        row = pick("row", 37, 37, 49), rowHover = pick("rowHover", 49, 49, 64),
        lineSoft = pick("lineSoft", 36, 36, 48), lineStrong = pick("lineStrong", 86, 88, 112),
        faint = pick("faint", 104, 106, 126), white = pick("white", 255, 255, 255),
        accent = pick("accent", 84, 66, 196), accentSoft = pick("accentSoft", 30, 24, 58),
        accentText = pick("accentText", 168, 152, 250), warn = pick("warn", 251, 191, 36),
    }, { __index = base })
    local kf = barStyle.kit and barStyle.kit.FONT
    barStyle.font = {
        bold = kf and kf.bold or Enum.Font.GothamBold,
        semi = kf and kf.semi or Enum.Font.GothamMedium,
        mono = kf and kf.mono or Enum.Font.Code,
    }
end

local parentGui = adminGuiParent()

-- HARD KILL any previous instance's GUI even if getgenv was wiped
do
    local containers = { parentGui }
    local okCore, coreGui = pcall(function() return game:GetService("CoreGui") end)
    if okCore and coreGui ~= parentGui then table.insert(containers, coreGui) end
    for _, c in ipairs(containers) do
        for _, gui in ipairs(c:GetChildren()) do
            if gui.Name == UI.cmd or gui.Name == UI.esp then
                pcall(function() gui:Destroy() end)
            end
        end
    end
end

local screen = mk("ScreenGui", {
    Name = UI.cmd,
    ResetOnSpawn = false,
    DisplayOrder = 100,
    IgnoreGuiInset = true,
}, parentGui)

local bar = mk("Frame", {
    Size = UDim2.fromOffset(420, 38),
    Position = UDim2.new(0.5, -210, 1, -76),
    BackgroundColor3 = barStyle.colors.panel,
    BackgroundTransparency = 0.04,
    BorderSizePixel = 0,
    Visible = false,
}, screen)
mk("UICorner", { CornerRadius = UDim.new(0, 12) }, bar)
mk("UIStroke", { Color = barStyle.colors.line, Thickness = 1 }, bar)

-- Prompt chip: accent tile so the bar reads as the hub's command line.
do
    local chip = mk("TextLabel", {
        Size = UDim2.fromOffset(56, 26),
        Position = UDim2.fromOffset(7, 6),
        BackgroundColor3 = barStyle.colors.accentSoft,
        BorderSizePixel = 0,
        Text = "R3ST ›",
        TextColor3 = barStyle.colors.accentText,
        Font = barStyle.font.bold,
        TextSize = 12,
    }, bar)
    mk("UICorner", { CornerRadius = UDim.new(0, 8) }, chip)
end

local box = mk("TextBox", {
    Size = UDim2.new(1, -82, 1, 0),
    Position = UDim2.fromOffset(72, 0),
    BackgroundTransparency = 1,
    Text = "",
    PlaceholderText = "",
    PlaceholderColor3 = barStyle.colors.dim,
    TextColor3 = barStyle.colors.text,
    TextXAlignment = Enum.TextXAlignment.Left,
    Font = barStyle.font.semi,
    TextSize = 14,
    ClearTextOnFocus = false,
}, bar)

-- ghost suffix label for inline tab-completion ("sp" -> shows greyed "eed").
-- sibling of the box inside `bar`, overlaid after the typed text.
local BOX_X = box.Position.X.Offset
local ghost = mk("TextLabel", {
    Size = UDim2.new(1, -82, 1, 0),
    Position = UDim2.fromOffset(BOX_X, 0),
    BackgroundTransparency = 1,
    Text = "",
    TextColor3 = barStyle.colors.faint,
    TextXAlignment = Enum.TextXAlignment.Left,
    Font = barStyle.font.semi,
    TextSize = 14,
    ZIndex = box.ZIndex + 1,
}, bar)

-- One line above the bar: how the typed command works, or why it was refused.
S.hint = mk("TextLabel", {
    Size = UDim2.fromOffset(420, 24), Position = UDim2.new(0.5, -210, 1, -106),
    BackgroundColor3 = barStyle.colors.bg, BackgroundTransparency = 0.1, BorderSizePixel = 0,
    Text = "", TextColor3 = barStyle.colors.dim, Font = barStyle.font.semi, TextSize = 13,
    TextTruncate = Enum.TextTruncate.AtEnd, Visible = false,
}, screen)
mk("UICorner", { CornerRadius = UDim.new(0, 8) }, S.hint)
function S.showHint(text, color)
    S.hint.Text = text or ""
    S.hint.TextColor3 = color or barStyle.colors.dim
    S.hint.Visible = text ~= nil and text ~= ""
end

-- ==========================================================
--  QoL: FPS overlay, anti-AFK, lighting, spectate, freecam
-- ==========================================================
local lightingSaved, lightingPinConn, afkConn, fpsConn, freecamConn
local afkDisabledConns = {}
local afkProactiveConn = nil
local afkProactiveInputs = {}
local spectateConns = {}
local freecamKeys = {}
local freecamYaw, freecamPitch = 0, 0
local savedCam = { Type = nil, Subject = nil }

local FREE_MOVE = {
    [Enum.KeyCode.W] = true,
    [Enum.KeyCode.A] = true,
    [Enum.KeyCode.S] = true,
    [Enum.KeyCode.D] = true,
    [Enum.KeyCode.E] = true,
    [Enum.KeyCode.Q] = true,
    [Enum.KeyCode.Space] = true,
    [Enum.KeyCode.LeftControl] = true,
}

local function clearSpectateConns()
    for _, c in ipairs(spectateConns) do pcall(function() c:Disconnect() end) end
    table.clear(spectateConns)
end

local function saveLightingSnapshot()
    if lightingSaved then return end
    lightingSaved = {
        Brightness = Lighting.Brightness,
        Ambient = Lighting.Ambient,
        OutdoorAmbient = Lighting.OutdoorAmbient,
        FogEnd = Lighting.FogEnd,
        FogStart = Lighting.FogStart,
        GlobalShadows = Lighting.GlobalShadows,
    }
end

local function stopLightingPin()
    if lightingPinConn then
        pcall(function() lightingPinConn:Disconnect() end)
        lightingPinConn = nil
    end
end

local function applyLightingState()
    if not S.fullbrightOn and not S.nofogOn then
        stopLightingPin()
        if lightingSaved then
            for k, v in pairs(lightingSaved) do
                pcall(function() Lighting[k] = v end)
            end
            lightingSaved = nil
        end
        return
    end
    saveLightingSnapshot()
    if S.fullbrightOn then
        Lighting.Brightness = S.fbBrightness
        Lighting.Ambient = Color3.fromRGB(255, 255, 255)
        Lighting.OutdoorAmbient = Color3.fromRGB(255, 255, 255)
        Lighting.GlobalShadows = false
    elseif lightingSaved then
        Lighting.Brightness = lightingSaved.Brightness
        Lighting.Ambient = lightingSaved.Ambient
        Lighting.OutdoorAmbient = lightingSaved.OutdoorAmbient
        Lighting.GlobalShadows = lightingSaved.GlobalShadows
    end
    if S.nofogOn then
        Lighting.FogEnd = 1e9
        Lighting.FogStart = 1e9
    elseif lightingSaved then
        Lighting.FogEnd = lightingSaved.FogEnd
        Lighting.FogStart = lightingSaved.FogStart
    end
    if not lightingPinConn then
        lightingPinConn = RunService.RenderStepped:Connect(applyLightingState)
    end
end

setFullbright = function(on)
    S.fullbrightOn = on
    applyLightingState()
    log("fullbright " .. (on and ("ON @ " .. S.fbBrightness) or "OFF"))
end
S.setFullbright = setFullbright

setNofog = function(on)
    S.nofogOn = on
    applyLightingState()
    log("nofog " .. (on and "ON" or "OFF"))
end
S.setNofog = setNofog

local fpsLabel = mk("TextLabel", {
    Name = UI.fps,
    Size = UDim2.fromOffset(200, 22),
    Position = UDim2.fromOffset(8, 8),
    BackgroundColor3 = barStyle.colors.panel,
    BackgroundTransparency = 0.15,
    BorderSizePixel = 0,
    Text = "FPS --  ping --ms",
    TextColor3 = barStyle.colors.text,
    TextXAlignment = Enum.TextXAlignment.Left,
    Font = barStyle.font.mono,
    TextSize = 13,
    Visible = false,
}, screen)
mk("UICorner", { CornerRadius = UDim.new(0, 8) }, fpsLabel)
mk("UIStroke", { Color = barStyle.colors.line, Thickness = 1 }, fpsLabel)
mk("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, fpsLabel)

-- FPS + ping: Stats.FrameTime (Shift+F5) + Data Ping (Shift+F3), same as engine overlays.
local fpsSum, fpsSamples = 0, 0
local pingSum, pingSamples = 0, 0
local fpsDisplay, pingDisplay = 0, 0
local fpsWindowStart = os.clock()

local function statsItemValue(...)
    local node = Stats
    for i = 1, select("#", ...) do
        local name = select(i, ...)
        if not node then return nil end
        node = node:FindFirstChild(name)
    end
    if not node or not node.GetValue then return nil end
    local ok, v = pcall(function() return node:GetValue() end)
    if ok and type(v) == "number" and v == v then return v end
    return nil
end

local function normalizePingMs(v)
    if not v or v ~= v or v < 0 then return nil end
    -- Data Ping is ms; values under 1 are probably seconds (GetNetworkPing path)
    if v < 1 then return math.round(v * 1000) end
    return math.round(v)
end

local function readDataPingMs()
    local v = statsItemValue("Network", "ServerStatsItem", "Data Ping")
        or statsItemValue("PerformanceStats", "Ping")
    return normalizePingMs(v)
end

local function readNetworkPingMs()
    local ok, sec = pcall(function() return lp:GetNetworkPing() end)
    if ok and type(sec) == "number" and sec >= 0 then
        return math.round(sec * 1000)
    end
    return nil
end

local function readEngineFps()
    local ft = Stats.FrameTime
    if type(ft) == "number" and ft > 0.000001 then
        return math.round(math.clamp(1 / ft, 0, 1000))
    end
    return nil
end

local function fpsHeartbeat()
    local f = readEngineFps()
    if f then
        fpsSum = fpsSum + f
        fpsSamples = fpsSamples + 1
    end

    local ping = readDataPingMs() or readNetworkPingMs()
    if ping then
        pingSum = pingSum + ping
        pingSamples = pingSamples + 1
    end

    local now = os.clock()
    if now - fpsWindowStart < 1 then return end
    fpsWindowStart = now

    if fpsSamples > 0 then
        fpsDisplay = math.round(fpsSum / fpsSamples)
    end
    if pingSamples > 0 then
        pingDisplay = math.round(pingSum / pingSamples)
    end
    fpsSum, fpsSamples = 0, 0
    pingSum, pingSamples = 0, 0

    fpsLabel.Text = string.format("FPS %d  ping %dms", fpsDisplay, pingDisplay)
end

setFpsEnabled = function(on)
    S.fpsOn = on
    fpsLabel.Visible = on
    if fpsConn then
        pcall(function() fpsConn:Disconnect() end)
        fpsConn = nil
    end
    if on then
        fpsSum, fpsSamples = 0, 0
        pingSum, pingSamples = 0, 0
        fpsDisplay, pingDisplay = 0, 0
        fpsWindowStart = os.clock()
        fpsLabel.Text = "FPS --  ping --ms"
        fpsConn = RunService.Heartbeat:Connect(fpsHeartbeat)
    end
    log("fps overlay " .. (on and "ON (Stats.FrameTime + Data Ping)" or "OFF"))
end
S.setFpsEnabled = setFpsEnabled

-- QUALITY_CONTROLLER_BEGIN
-- Function scope avoids the main chunk's 200-local limit. No frame connection:
-- one budgeted initial pass, then a coalesced queue for newly streamed instances.
;(function()
    local saved = setmetatable({}, { __mode = "k" })
    local queue, queued = {}, {}
    local generation = 0
    local connections = {}
    local pumping = false
    S.lowQualityOn = false

    local function writeOwned(obj, key, value)
        local ok, original = pcall(function() return obj[key] end)
        if not ok or original == value then return end
        local props = saved[obj]
        if props and props[key] then return end
        if not pcall(function() obj[key] = value end) then return end
        if not props then props = {}; saved[obj] = props end
        props[key] = { original = original, applied = value }
    end

    local function reduce(obj)
        if obj:IsA("Terrain") then
            writeOwned(obj, "WaterWaveSize", 0)
            writeOwned(obj, "WaterWaveSpeed", 0)
            writeOwned(obj, "WaterReflectance", 0)
            writeOwned(obj, "Decoration", false) -- may be unavailable to the executor
        elseif obj:IsA("BasePart") then
            writeOwned(obj, "CastShadow", false)
            writeOwned(obj, "Reflectance", 0)
            writeOwned(obj, "Material", Enum.Material.SmoothPlastic)
        elseif obj:IsA("ParticleEmitter") or obj:IsA("Trail") or obj:IsA("Beam")
            or obj:IsA("Smoke") or obj:IsA("Fire") or obj:IsA("Sparkles")
            or obj:IsA("PostEffect") then
            writeOwned(obj, "Enabled", false)
        elseif obj:IsA("Light") then
            writeOwned(obj, "Shadows", false)
        end
    end

    local function disconnect()
        for _, conn in ipairs(connections) do conn:Disconnect() end
        table.clear(connections)
        table.clear(queue)
        table.clear(queued)
    end

    local function restore()
        local restored, skipped = 0, 0
        for obj, props in pairs(saved) do
            for key, record in pairs(props) do
                local ok, current = pcall(function() return obj[key] end)
                if ok and current == record.applied then
                    if pcall(function() obj[key] = record.original end) then
                        restored = restored + 1
                    end
                else
                    skipped = skipped + 1 -- another writer owns this value now
                end
            end
        end
        table.clear(saved)
        return restored, skipped
    end

    local function pump()
        if pumping then return end
        pumping = true
        local token = generation
        task.defer(function()
            local ok, err = xpcall(function()
                local start = os.clock()
                while token == generation and S.lowQualityOn and #queue > 0 do
                    local batch = queue
                    queue = {}
                    for _, obj in ipairs(batch) do
                        if token ~= generation or not S.lowQualityOn then return end
                        queued[obj] = nil
                        if obj:IsDescendantOf(workspace) or obj:IsDescendantOf(Lighting) then
                            reduce(obj)
                        end
                        if os.clock() - start >= 0.004 then
                            task.wait()
                            start = os.clock()
                        end
                    end
                end
            end, debug.traceback)
            if token == generation then pumping = false end
            if not ok then Log.err("quality worker", err) end
        end)
    end

    local function enqueue(obj)
        if not S.lowQualityOn or queued[obj] then return end
        queued[obj] = true
        queue[#queue + 1] = obj
        pump()
    end

    S.setLowQuality = function(on)
        on = on == true
        if S.lowQualityOn == on then return end
        generation = generation + 1
        local token = generation
        S.lowQualityOn = on
        disconnect()
        pumping = false
        -- All writes happen on task threads, never directly in signal callbacks.
        task.spawn(function()
            if token ~= generation then return end
            local restored, skipped = restore()
            if not on then
                log("normalquality: restored=" .. restored .. " newer_values_kept=" .. skipped)
                return
            end
            writeOwned(Lighting, "GlobalShadows", false)
            writeOwned(Lighting, "EnvironmentDiffuseScale", 0)
            writeOwned(Lighting, "EnvironmentSpecularScale", 0)
            local start = os.clock()
            for _, root in ipairs({ workspace, Lighting }) do
                if token ~= generation then return end
                connections[#connections + 1] = root.DescendantAdded:Connect(enqueue)
                for _, obj in ipairs(root:GetDescendants()) do
                    if token ~= generation then return end
                    enqueue(obj)
                    if os.clock() - start >= 0.004 then
                        task.wait()
                        start = os.clock()
                    end
                end
            end
            if token ~= generation then return end
            log("lowquality ON: shadows/materials/effects reduced; distance unchanged; effects may hide gameplay cues")
        end)
    end

    S.restoreQuality = function()
        generation = generation + 1
        S.lowQualityOn = false
        disconnect()
        pumping = false
        restore() -- synchronous teardown: next inject must capture normal originals
    end
end)()
-- QUALITY_CONTROLLER_END

local function afkTeardown()
    if afkConn then
        pcall(function() afkConn:Disconnect() end)
        afkConn = nil
    end
    if afkProactiveConn then
        pcall(function() afkProactiveConn:Disconnect() end)
        afkProactiveConn = nil
    end
    for _, c in ipairs(afkProactiveInputs) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(afkProactiveInputs)
    for _, conn in ipairs(afkDisabledConns) do
        pcall(function()
            if conn.Enable then conn:Enable() end
        end)
    end
    table.clear(afkDisabledConns)
    S.afkMethod = "off"
    S.afkBlockedCount = 0
end

local function setAfk(on)
    S.afkOn = on
    if on and S.afkMethod ~= "off" then
        if (#afkDisabledConns > 0)
            or (S.afkMethod == "virtualuser_proactive" and afkProactiveConn)
            or (S.afkMethod == "virtualuser_reactive" and afkConn) then
            log("anti-AFK already active mode=" .. S.afkMethod)
            return
        end
    end
    afkTeardown()

    if on then
        local GC = getconnections or G.get_signal_cons
        local blocked = 0
        if type(GC) == "function" then
            local ok, conns = pcall(GC, lp.Idled)
            if ok and type(conns) == "table" then
                for _, conn in ipairs(conns) do
                    local disabled = false
                    pcall(function()
                        if conn.Disable then
                            conn:Disable()
                            disabled = true
                        end
                    end)
                    if disabled then
                        blocked = blocked + 1
                        afkDisabledConns[#afkDisabledConns + 1] = conn
                    end
                end
            end
        end

        if blocked > 0 then
            S.afkMethod = "block"
            S.afkBlockedCount = blocked
            -- belt-and-suspenders: block may have disabled a non-kick connection
            -- (executor-dependent); reactive VirtualUser fallback costs nothing
            if VirtualUser and not isCriticalStrike then
                afkConn = lp.Idled:Connect(function()
                    pcall(function()
                        VirtualUser:CaptureController()
                        VirtualUser:ClickButton2(Vector2.new())
                    end)
                end)
                S.afkMethod = "block+virtualuser"
            end
            log("anti-AFK ON mode=" .. S.afkMethod .. " disabled=" .. blocked)
            return
        end

        if isCriticalStrike then
            S.afkOn = false
            S.afkMethod = "unavailable"
            Log.warn("anti-AFK unavailable on Critical Strike (no block, VirtualUser conflicts)")
            return
        end

        if not VirtualUser then
            S.afkOn = false
            S.afkMethod = "unavailable"
            Log.warn("anti-AFK unavailable (no getconnections block, no VirtualUser)")
            return
        end

        local lastInput = os.clock()
        local function bumpInput()
            lastInput = os.clock()
        end
        local proactiveOk = false
        pcall(function()
            afkProactiveInputs[#afkProactiveInputs + 1] = UserInputService.InputBegan:Connect(bumpInput)
            afkProactiveInputs[#afkProactiveInputs + 1] = UserInputService.InputChanged:Connect(bumpInput)
            if UserInputService.WindowFocused then
                afkProactiveInputs[#afkProactiveInputs + 1] = UserInputService.WindowFocused:Connect(bumpInput)
            end
            afkProactiveConn = RunService.Heartbeat:Connect(function()
                if os.clock() - lastInput >= 1140 then
                    pcall(function()
                        VirtualUser:CaptureController()
                        VirtualUser:ClickButton2(Vector2.new())
                    end)
                    lastInput = os.clock()
                end
            end)
            proactiveOk = true
        end)

        if proactiveOk then
            S.afkMethod = "virtualuser_proactive"
            log("anti-AFK ON mode=virtualuser_proactive")
            return
        end

        for _, c in ipairs(afkProactiveInputs) do
            pcall(function() c:Disconnect() end)
        end
        table.clear(afkProactiveInputs)
        if afkProactiveConn then
            pcall(function() afkProactiveConn:Disconnect() end)
            afkProactiveConn = nil
        end

        afkConn = lp.Idled:Connect(function()
            pcall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton2(Vector2.new())
            end)
        end)
        S.afkMethod = "virtualuser_reactive"
        log("anti-AFK ON mode=virtualuser_reactive")
        return
    end

    log("anti-AFK OFF")
end
S.setAfk = setAfk

local function restoreCamera()
    local cam = workspace.CurrentCamera
    if not cam then return end
    cam.CameraType = savedCam.Type or Enum.CameraType.Custom
    local hum = getHum()
    cam.CameraSubject = hum or savedCam.Subject
end

local function stopFreecam()
    if not S.freecamOn then return end
    S.freecamOn = false
    table.clear(freecamKeys)
    if freecamConn then
        pcall(function() freecamConn:Disconnect() end)
        freecamConn = nil
    end
    local rec = savedCam.Freecam
    savedCam.Freecam = nil
    local cam = workspace.CurrentCamera
    if rec and cam == rec.Camera then
        -- Return the pose before handing control back; Custom can otherwise keep
        -- the freecam altitude as its new zoom distance. Never rewind a game writer.
        if cam.CameraType == Enum.CameraType.Scriptable then
            if cam.CFrame == rec.LastCFrame and cam.CameraSubject == rec.Subject then
                cam.CFrame = rec.CFrame
            end
            cam.CameraType = rec.Type
        end
    end
end
S.stopFreecam = stopFreecam

local function stopSpectate()
    if not S.spectateTarget then return end
    S.spectateTarget = nil
    clearSpectateConns()
    if not S.freecamOn then restoreCamera() end
end
S.stopSpectate = stopSpectate

local function spectatePlayer(p)
    if S.freecamOn then stopFreecam() end
    stopSpectate()

    local function bindSubject()
        local hum = p.Character and p.Character:FindFirstChildOfClass("Humanoid")
        if not hum then return false end
        local cam = workspace.CurrentCamera
        if cam.CameraType == Enum.CameraType.Scriptable then
            savedCam.Type = Enum.CameraType.Custom
        else
            savedCam.Type = cam.CameraType
        end
        savedCam.Subject = cam.CameraSubject
        cam.CameraType = Enum.CameraType.Custom
        cam.CameraSubject = hum
        return true
    end

    if not bindSubject() then
        log("target has no character")
        return false
    end

    S.spectateTarget = p
    table.insert(spectateConns, p.CharacterAdded:Connect(function()
        task.wait(0.15)
        if S.spectateTarget == p then bindSubject() end
    end))
    table.insert(spectateConns, p.CharacterRemoving:Connect(function()
        if S.spectateTarget == p then stopSpectate() end
    end))
    table.insert(spectateConns, Players.PlayerRemoving:Connect(function(who)
        if who == p then stopSpectate() end
    end))
    return true
end
S.spectatePlayer = spectatePlayer

local function setFreecam(on)
    if on then
        if S.freecamOn then return end
        if S.spectateTarget then stopSpectate() end
        local cam = workspace.CurrentCamera
        if not cam then return end
        savedCam.Freecam = { Camera = cam, Type = cam.CameraType, Subject = cam.CameraSubject,
            CFrame = cam.CFrame, LastCFrame = cam.CFrame }
        local look = cam.CFrame.LookVector
        freecamYaw = math.atan2(-look.X, -look.Z)
        freecamPitch = math.asin(math.clamp(look.Y, -1, 1))
        table.clear(freecamKeys)
        cam.CameraType = Enum.CameraType.Scriptable
        S.freecamOn = true
        if freecamConn then pcall(function() freecamConn:Disconnect() end) end
        freecamConn = RunService.RenderStepped:Connect(function(dt)
            if not S.freecamOn then return end
            local c = workspace.CurrentCamera
            if not c or not savedCam.Freecam or c ~= savedCam.Freecam.Camera then
                stopFreecam()
                return
            end

            local move = Vector3.zero
            if freecamKeys[Enum.KeyCode.W] then move = move - Vector3.zAxis end
            if freecamKeys[Enum.KeyCode.S] then move = move + Vector3.zAxis end
            if freecamKeys[Enum.KeyCode.A] then move = move - Vector3.xAxis end
            if freecamKeys[Enum.KeyCode.D] then move = move + Vector3.xAxis end
            if freecamKeys[Enum.KeyCode.E] or freecamKeys[Enum.KeyCode.Space] then
                move = move + Vector3.yAxis
            end
            if freecamKeys[Enum.KeyCode.Q] or freecamKeys[Enum.KeyCode.LeftControl] then
                move = move - Vector3.yAxis
            end

            local speed = S.freecamSpeed
            if freecamKeys[Enum.KeyCode.LeftShift] then speed = speed * 2 end
            if freecamKeys[Enum.KeyCode.C] then speed = speed * 0.35 end

            local rot = CFrame.Angles(0, freecamYaw, 0) * CFrame.Angles(freecamPitch, 0, 0)
            local dir = Vector3.zero
            if move.Magnitude > 0 then dir = move.Unit end
            local worldMove = rot:VectorToWorldSpace(dir) * speed * dt
            local pos = c.CFrame.Position + worldMove
            c.CFrame = CFrame.new(pos) * rot
            savedCam.Freecam.LastCFrame = c.CFrame
        end)
        log("freecam ON  (WASD QE, Shift fast, C slow)")
    else
        stopFreecam()
        log("freecam OFF")
    end
end
S.setFreecam = setFreecam

track(UserInputService.InputChanged:Connect(function(input)
    if not S.freecamOn then return end
    if input.UserInputType == Enum.UserInputType.MouseMovement then
        local d = input.Delta
        freecamYaw = freecamYaw - d.X * S.freecamSens
        freecamPitch = math.clamp(freecamPitch - d.Y * S.freecamSens, -1.45, 1.45)
    end
end))

track(UserInputService.InputEnded:Connect(function(input)
    if S.clickTpOn and S.clickTpMode == "hold" and S.binds.clicktp
        and input.KeyCode == S.binds.clicktp then
        S.clickTpHeld = false
    end
    if not S.freecamOn then return end
    if input.UserInputType == Enum.UserInputType.Keyboard and FREE_MOVE[input.KeyCode] then
        freecamKeys[input.KeyCode] = nil
    end
    if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.C then
        freecamKeys[input.KeyCode] = nil
    end
end))

local function flash(ok)
    local stroke = bar:FindFirstChildOfClass("UIStroke")
    if not stroke then return end
    stroke.Color = ok and barStyle.colors.good or barStyle.colors.bad
    task.delay(0.25, function()
        if stroke.Parent then stroke.Color = barStyle.colors.line end
    end)
end

-- ---------- command registry (single source of truth) ----------
-- Add a future command here (name + aliases + help) and it AUTOMATICALLY gets
-- inline ghost-completion, prefix autocorrect, and a help line -- no other list
-- to keep in sync. Only the dispatch branch in runCommand needs adding by hand.
local COMMANDS = {
    { name = "speed",     aliases = { "spd", "walkspeed", "ws", "loopspeed" },
      help = "speed <n> | speed off      -- loopspeed" },
    { name = "goto",      aliases = { "tp", "to" },
      help = "goto <name>                -- teleport to player, fuzzy match" },
    { name = "gotospeed", aliases = {},
      help = "gotospeed <n>              -- set glide speed (studs/s)" },
    { name = "esp",       aliases = {},
      help = "esp on|off|menu            -- see players through walls" },
    { name = "lowquality", aliases = {},
      help = "lowquality                 -- fewer effects/shadows/materials; same distance (may hide cues)" },
    { name = "normalquality", aliases = {},
      help = "normalquality              -- restore quality changes; keep newer game values" },
    { name = "fps",       aliases = {},
      help = "fps on|off                 -- FPS + ping overlay" },
    { name = "afk",       aliases = { "antiafk" },
      help = "afk on|off                 -- anti idle kick" },
    { name = "fullbright", aliases = { "fb" },
      help = "fullbright on|off|[n]      -- lighting boost" },
    { name = "nofog",     aliases = {},
      help = "nofog on|off               -- remove fog" },
    { name = "shaders",   aliases = { "shader", "rtx" },
      help = "shaders on|off|menu|<look, weather, time or quality> -- ray traced light and weather" },
    { name = "voice",     aliases = { "voicechat", "vcsession" },
      help = "voice on|off|mute|status|refresh -- keep voice connected; mute turns it off first" },
    { name = "spectate",  aliases = { "spec" },
      help = "spectate <name>|off        -- camera follow player" },
    { name = "unspectate", aliases = { "unspec" },
      help = "unspectate                 -- return camera to self" },
    { name = "freecam",   aliases = { "fcam" },
      help = "freecam on|off|speed|sens  -- fly camera (WASD+QE)" },
    { name = "clicktp",   aliases = { "ctp" },
      help = "clicktp on|off|dist|height|mode -- instant TP on click" },
    { name = "noclip",    aliases = { "nc" },
      help = "noclip on|off              -- walk through walls" },
    { name = "airwalk",   aliases = { "aw" },
      help = "airwalk on|off             -- hold Space mid-air = invisible floor" },
    { name = "respawn",   aliases = { "re" },
      help = "respawn [fresh]            -- reset + TP back; 'fresh' rejoins to re-fetch your avatar" },
    { name = "menu",      aliases = { "panel", "ui", "hub" },
      help = "menu [binds|players|view|help] -- open the Admin page" },
    { name = "bind",      aliases = { "binds", "keybind" },
      help = "bind <action> <key> | binds  -- set a key" },
    { name = "savepos",   aliases = { "saveposition", "sp" },
      help = "savepos <1-9>              -- save position (per-game, persistent)" },
    { name = "loadpos",   aliases = { "loadposition", "lp" },
      help = "loadpos <1-9>              -- teleport to saved position" },
    { name = "rejoin",    aliases = {},
      help = "rejoin                     -- rejoin server, re-attaches everything" },
    { name = "kill",      aliases = { "unload", "exit" },
      help = "kill                       -- unload admin" },
    { name = "help",      aliases = {},
      help = "help                       -- list every command" },
}

-- derive every lookup from COMMANDS so nothing drifts out of sync
S.usage = {}                -- name or alias -> "speed <n> | speed off: loopspeed"
local PRIMARY_WORDS = {}   -- ordered canonical names -> completion targets
local ALL_WORDS = {}       -- canonical + aliases -> autocorrect set
local aliasSetOf = {}      -- name -> {name+aliases = true} for dispatch checks
for _, c in ipairs(COMMANDS) do
    table.insert(PRIMARY_WORDS, c.name)
    ALL_WORDS[c.name] = true
    S.usage[c.name] = c.help:gsub("%s+%-%-%s+", ": ")
    for _, a in ipairs(c.aliases) do S.usage[a] = S.usage[c.name] end
    local set = { [c.name] = true }
    for _, a in ipairs(c.aliases) do ALL_WORDS[a] = true; set[a] = true end
    aliasSetOf[c.name] = set
end
local SPEED_ALIASES = aliasSetOf["speed"]
local GOTO_ALIASES  = aliasSetOf["goto"]


-- unique-prefix resolve, like tab-complete: "sp" -> "speed" only if no other
-- known word starts with "sp". Ambiguous or no match -> returned unchanged.
local function resolveCmd(cmd)
    if ALL_WORDS[cmd] then return cmd end
    local match
    for w in pairs(ALL_WORDS) do
        if w:sub(1, #cmd) == cmd then
            if match then return cmd end   -- ambiguous, bail
            match = w
        end
    end
    return match or cmd
end

-- ---------- inline tab-completion ----------
local TextService = game:GetService("TextService")

-- returns the full word being completed, or nil. Only completes the first
-- token (the command) and only while no space has been typed yet.
local function completionFor(text)
    if text == "" or text:find("%s") then return nil end
    local typed = text:lower()
    for _, w in ipairs(PRIMARY_WORDS) do
        if #w > #typed and w:sub(1, #typed) == typed then return w end
    end
    return nil
end

local currentGhostWord = nil   -- full word the ghost currently offers (for Tab)

local function updateGhost()
    local text = box.Text
    local full = completionFor(text)
    currentGhostWord = full
    local word = full or resolveCmd(text:lower():match("^%S*"))
    S.showHint(text ~= "" and S.usage[word] or nil)
    if not full then ghost.Text = "" return end
    -- measure typed width so the greyed suffix lines up right after the caret
    -- text; ghost is inside `bar`, so start from the box's own left offset
    local w = TextService:GetTextSize(text, box.TextSize, box.Font, Vector2.new(9999, 34)).X
    ghost.Position = UDim2.fromOffset(BOX_X + math.floor(w), 0)
    ghost.Text = full:sub(#text + 1)
end

-- ---------- keybind registry ----------
local BIND_ACTIONS = {
    bar = true, clicktp = true, noclip = true, speed = true, fps = true,
    esp = true, freecam = true, fullbright = true, nofog = true,
}
local BIND_ORDER = { "bar", "clicktp", "noclip", "speed", "fps", "esp", "freecam", "fullbright", "nofog" }
local BIND_LABELS = {
    bar = "Command bar", clicktp = "ClickTP hold", noclip = "Noclip", speed = "Speed",
    fps = "FPS overlay", esp = "ESP", freecam = "Freecam",
    fullbright = "Fullbright", nofog = "No fog",
}

local KEY_ALIASES = {
    ["["] = "RightBracket", ["]"] = "RightBracket",
    bracket = "RightBracket", rightbracket = "RightBracket",
    leftshift = "LeftShift", rightshift = "RightShift",
    lshift = "LeftShift", rshift = "RightShift",
    leftctrl = "LeftControl", rightctrl = "RightControl",
    lctrl = "LeftControl", rctrl = "RightControl",
    space = "Space", escape = "Escape", esc = "Escape",
    leftalt = "LeftAlt", rightalt = "RightAlt", alt = "LeftAlt",
    shift = "LeftShift", ctrl = "LeftControl", control = "LeftControl",
}

local function bindKeyName(key)
    return key and key.Name or "none"
end

local function parseKeyToken(token)
    if not token or token == "" then return nil end
    token = token:gsub("^%s+", ""):gsub("%s+$", ""):lower():gsub("%s+", "")
    if token == "none" or token == "off" or token == "clear" then return false end
    local enumName = KEY_ALIASES[token]
    if not enumName then
        if token:match("^f%d+$") then
            enumName = token:upper()
        elseif #token == 1 then
            enumName = token:upper()
        else
            enumName = token:sub(1, 1):upper() .. token:sub(2)
        end
    end
    local key = Enum.KeyCode[enumName]
    if key then return key end
    return nil
end

local function listBinds()
    log("--- binds ---")
    for _, action in ipairs(BIND_ORDER) do
        log("  " .. action .. " -> " .. bindKeyName(S.binds[action]))
    end
    if S.clickTpOn then
        if S.clickTpMode == "click" then
            log("  clicktp active: click mode (left-click)")
        else
            log("  clicktp active: " .. S.clickTpMode .. " + " .. bindKeyName(S.binds.clicktp))
        end
    end
end

local setAirwalk   -- defined after inputBlocked()

local function setBind(action, key)
    if not BIND_ACTIONS[action] then
        log("unknown bind action: " .. tostring(action))
        log("actions: " .. table.concat(BIND_ORDER, ", "))
        return false
    end
    S.binds[action] = key
    log("bind " .. action .. " -> " .. bindKeyName(key))
    pcall(S.savePersistedState)
    return true
end

-- The Admin page in the Hub. Returns false (with a reason in the log) when no Hub is open.
function S.openPage(tab)
    local hub = G.__R3ST_HUB
    if not S.shell or type(hub) ~= "table" or type(hub.open) ~= "function" then
        log("open the Hub for this page")
        return false
    end
    hub.open("Admin")
    S.shell.show(tab or "Main")
    return true
end
-- scripts/shaders.lua owns the effects; this only calls it. No word flips it, like the switch on its page.
function S.shaders(word)
    word = (word or ""):lower():match("^%s*(.-)%s*$")
    local hub, shaders = G.__R3ST_HUB, G.__SHADERS
    if word == "menu" or type(shaders) ~= "table" then
        if type(hub) ~= "table" or type(hub.open) ~= "function" then
            log("shaders: open the Hub first")
            return false
        end
        hub.open("Shaders")
        shaders = G.__SHADERS
        if word == "menu" then return true end
        if type(shaders) ~= "table" then log("shaders: not loaded") return false end
    end
    local ok, text
    if word == "" then ok, text = shaders.setEnabled(not shaders.isEnabled())
    elseif word == "on" or word == "off" then ok, text = shaders.setEnabled(word == "on")
    else ok, text = shaders.pick(word) end
    log("shaders: " .. tostring(text))
    return ok
end
local function cancelBindCapture() S.bindCapture = nil end

local function inputBlocked()
    if S.bindCapture then return true end
    -- Any focused TextBox (Roblox chat, game UI) is typing, never a bind press.
    if UserInputService:GetFocusedTextBox() then return true end
    return box:IsFocused() and bar.Visible
end

local setBar

local function fireActionBind(action)
    if action == "bar" then
        setBar(not barStyle.open)
    elseif action == "speed" then
        toggleSpeed()
    elseif action == "fps" then
        setFpsEnabled(not S.fpsOn)
    elseif action == "esp" then
        setEspEnabled(not ESP.enabled)
        log("esp " .. (ESP.enabled and "on" or "off"))
    elseif action == "freecam" then
        setFreecam(not S.freecamOn)
    elseif action == "fullbright" then
        setFullbright(not S.fullbrightOn)
    elseif action == "nofog" then
        setNofog(not S.nofogOn)
    elseif action == "noclip" then
        setNoclip(not S.noclipOn)
    elseif action == "clicktp" and S.clickTpMode == "toggle" then
        S.clickTpArmed = not S.clickTpArmed
        log("clicktp " .. (S.clickTpArmed and "armed" or "disarmed"))
    end
end

local function onBindKeyDown(key)
    if inputBlocked() then return end
    if S.clickTpOn and S.clickTpMode == "hold" and S.binds.clicktp == key then
        S.clickTpHeld = true
    end
    for action, bound in pairs(S.binds) do
        if bound == key then
            if action == "clicktp" then
                if S.clickTpMode == "toggle" then fireActionBind(action) end
            else
                fireActionBind(action)
            end
            return
        end
    end
end

local function tryClickTp(input)
    if not S.clickTpOn or input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
    if inputBlocked() then return end
    local want = clickTpHoldActive()
        or (S.clickTpMode == "toggle" and S.clickTpArmed)
    if not want then
        if S.clickTpMode == "hold" then
            log("clicktp: hold " .. bindKeyName(S.binds.clicktp) .. " while clicking")
        end
        return
    end
    clickTeleport()
    if S.clickTpMode == "toggle" then S.clickTpArmed = false end
end

-- ---------- airwalk: hold Space mid-air -> stand on an invisible client floor ----------
-- Anchored local Part under the feet (client-created, never replicates). Y locks at the
-- height where Space caught you airborne; XZ follows the character every Heartbeat so
-- you can't walk off the edge. Space on the ground still jumps normally -- the floor
-- only appears once the humanoid is in Freefall. Release Space -> floor gone, gravity
-- back. No velocity spoofing, no Screening, nothing game-specific.
-- IIFE (not a do-block): do-block locals still live in the main chunk's register
-- budget and blew the Luau 200-local-register cap; a function body gets its own.
setAirwalk = (function()
    local hbConn, downConn, upConn, charConn
    local floorPart
    local spaceDown = false
    local FLOOR_SIZE = Vector3.new(8, 1, 8)
    local floorName = (function()
        local t = {}
        for _ = 1, math.random(7, 11) do t[#t + 1] = string.char(math.random(97, 122)) end
        return table.concat(t)
    end)()

    local function disengage()
        if floorPart then
            pcall(function() floorPart:Destroy() end)
            floorPart = nil
        end
        local hum = getHum()
        if hum then
            pcall(function() hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, true) end)
        end
    end

    local function engage()
        local hrp, hum = getHRP(), getHum()
        if not (hrp and hum) then return end
        local feetY = hrp.Position.Y - hrp.Size.Y / 2 - (hum.HipHeight or 0)
        local part = Instance.new("Part")
        part.Name = floorName
        part.Anchored = true
        part.Transparency = 1
        part.CanCollide = true
        part.CanQuery = false   -- game/our raycasts (clicktp) never see it
        part.CanTouch = false   -- no Touched events into game scripts
        part.Size = FLOOR_SIZE
        part.CFrame = CFrame.new(hrp.Position.X, feetY - FLOOR_SIZE.Y / 2, hrp.Position.Z)
        part.Parent = workspace
        floorPart = part
        -- kill downward speed so a fast fall lands on the floor instead of tunneling through
        pcall(function()
            local v = hrp.AssemblyLinearVelocity
            if v.Y < 0 then hrp.AssemblyLinearVelocity = Vector3.new(v.X, 0, v.Z) end
        end)
        -- held Space would bunny-hop straight off the floor; jump returns on disengage
        pcall(function() hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, false) end)
    end

    local function step()
        if not floorPart then
            -- engage only once airborne so Space on the ground still jumps normally
            if spaceDown and not S.freecamOn then
                local hum = getHum()
                if hum and hum:GetState() == Enum.HumanoidStateType.Freefall then
                    engage()
                end
            end
            return
        end
        local hrp = getHRP()
        if not hrp then
            disengage()
            return
        end
        floorPart.CFrame = CFrame.new(hrp.Position.X, floorPart.Position.Y, hrp.Position.Z)
    end

    local function clearAirwalkConns()
        for _, c in ipairs({ hbConn, downConn, upConn, charConn }) do
            pcall(function() c:Disconnect() end)
        end
        hbConn, downConn, upConn, charConn = nil, nil, nil, nil
    end

    return function(on)
        on = on and true or false
        if S.airwalkOn == on then return end
        S.airwalkOn = on
        if on then
            spaceDown = false
            -- NOT gp-filtered: Gakuran marks movement keys gameProcessed. inputBlocked()
            -- still keeps Space typed into the command bar from engaging.
            downConn = UserInputService.InputBegan:Connect(function(input)
                if input.UserInputType ~= Enum.UserInputType.Keyboard
                    or input.KeyCode ~= Enum.KeyCode.Space then return end
                if inputBlocked() then return end
                spaceDown = true
            end)
            upConn = UserInputService.InputEnded:Connect(function(input)
                if input.UserInputType ~= Enum.UserInputType.Keyboard
                    or input.KeyCode ~= Enum.KeyCode.Space then return end
                spaceDown = false
                if floorPart then disengage() end
            end)
            charConn = lp.CharacterAdded:Connect(function()
                spaceDown = false
                -- old humanoid is gone with the old character; just drop the floor
                if floorPart then
                    pcall(function() floorPart:Destroy() end)
                    floorPart = nil
                end
            end)
            hbConn = RunService.Heartbeat:Connect(step)
            log("airwalk ON -- hold Space while in the air")
        else
            clearAirwalkConns()
            spaceDown = false
            disengage()
            log("airwalk OFF")
        end
    end
end)()
S.setAirwalk = setAirwalk

-- Same server when it still has room. This file starts itself again there, without a page until the Hub loads.
function S.rejoin()
    S.savePersistedState()
    if not S.rejoinQueued and type(queueonteleport) == "function" then
        S.rejoinQueued = pcall(queueonteleport, 'pcall(function() loadstring(readfile("admin.lua"), "=admin.lua")() end)')
    end
    task.defer(function()
        local TS, placeId, jobId = game:GetService("TeleportService"), game.PlaceId, game.JobId
        local ok = jobId and jobId ~= "" and pcall(function() TS:TeleportToPlaceInstance(placeId, jobId, lp) end)
        if not ok then TS:Teleport(placeId, lp) end
    end)
end

local function runCommand(text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return true end
    local cmd, arg = text:match("^(%S+)%s*(.*)$")
    cmd = resolveCmd(cmd:lower())

    if cmd == "help" then return S.openPage("Commands") end

    if aliasSetOf["shaders"][cmd] then return S.shaders(arg) end

    if aliasSetOf["voice"][cmd] then
        local sub = (arg or ""):lower():match("^%s*(.-)%s*$")
        if sub == "off" or sub == "false" or sub == "0" then
            S.setVoiceSession(false, "command")
            log("voice session: off")
            return true
        elseif sub == "refresh" or sub == "reconnect" or sub == "rejoin" then
            if not S.voiceSessionOn then S.setVoiceSession(true, "command") end
            vcSession.reconnect("command")
            log("voice session: reconnecting")
            return true
        elseif sub == "status" then
            log("voice session: " .. S.voiceStatus():gsub("\n", ". "))
            return true
        elseif sub == "mute" then
            log("voice session: " .. S.voiceMute())
            return true
        elseif sub == "" or sub == "on" or sub == "true" or sub == "1" then
            S.setVoiceSession(true, "command")
            log("voice session: on")
            return true
        end
        log("usage: voice on|off|mute|status|refresh")
        return false
    end

    if cmd == "respawn" or cmd == "re" then
        local hrp = getHRP()
        if not hrp then log("respawn: no HumanoidRootPart") return false end
        local savedCF = hrp.CFrame
        local char = getChar()

        -- `respawn fresh` / `re fresh`: killing the character can NEVER change how
        -- it looks. Roblox resolves a player's appearance once per session and the
        -- server reuses that HumanoidDescription for every LoadCharacter, so a
        -- death-respawn rebuilds the avatar you joined with -- not the one you are
        -- wearing now, and not one the game re-skinned through its own UI. The
        -- only client-reachable way to re-fetch it is a new session, so this hands
        -- off to the proven `rejoin` path and carries the position across.
        local sub = (arg or ""):lower():match("^(%S*)")
        if sub == "fresh" or sub == "new" or sub == "avatar" then
            S.pendingRespawnCF = savedCF
            log("respawn fresh: rejoining to re-fetch avatar, position saved")
            S.rejoin()
            return true
        end
        if S.respawnConn then pcall(function() S.respawnConn:Disconnect() end) end
        S.respawnConn = track(lp.CharacterAdded:Connect(function(newChar)
            if S.respawnConn then pcall(function() S.respawnConn:Disconnect() end) S.respawnConn = nil end
            -- Instance writes leave the signal thread: Potassium sandboxes those.
            task.spawn(function()
                local root = newChar:FindFirstChild("HumanoidRootPart")
                    or newChar:WaitForChild("HumanoidRootPart", 10)
                if not root then log("respawn: new character has no HumanoidRootPart") return end
                newChar:WaitForChild("Humanoid", 5)
                -- The game sets its own spawn CFrame, sometimes a few frames after
                -- the parts appear, so re-assert ours for a short window.
                local deadline = os.clock() + 1.5
                repeat
                    if isGakuran then pcall(function() newChar:SetAttribute("Screening", true) end) end
                    root.CFrame = savedCF
                    root.AssemblyLinearVelocity = Vector3.zero
                    pcall(function() root.AssemblyAngularVelocity = Vector3.zero end)
                    task.wait(0.1)
                until os.clock() > deadline
                syncScreening()
                log("respawn: position restored")
            end)
        end))
        task.spawn(function()
            local hum = getHum()
            if hum then pcall(function() hum.Health = 0 end) end
            task.wait(0.4)
            local stillHum = getHum()
            if stillHum and stillHum.Health > 0 then
                pcall(function() stillHum:ChangeState(Enum.HumanoidStateType.Dead) end)
                if char then pcall(function() char:BreakJoints() end) end
            end
        end)
        log("respawn: resetting, position saved")
        return true
    end

    if cmd == "menu" or cmd == "panel" or cmd == "ui" or cmd == "hub" then
        local tab = ({ bind = "Keys", binds = "Keys", keybind = "Keys", help = "Commands", voice = "Voice", players = "Players", view = "View" })[(arg or ""):lower():match("%S*")]
        return S.openPage(tab)
    end

    if SPEED_ALIASES[cmd] then
        local a = (arg or ""):lower()
        if a == "off" or a == "false" or a == "0" then disableSpeed() return true end
        local n = tonumber(a)
        if n then setSpeed(n) return true end
        log("usage: speed <number> | speed off")
        return false
    end

    if GOTO_ALIASES[cmd] then
        if arg == "" then log("usage: goto <name>") return false end
        local p = findPlayer(arg)
        if not p then log("no player matching '" .. arg .. "'") return false end
        return gotoPlayer(p)
    end

    if aliasSetOf["savepos"][cmd] then
        return S.savePosition(arg)
    end

    if aliasSetOf["loadpos"][cmd] then
        return S.loadPosition(arg)
    end

    if cmd == "gotospeed" then
        local n = tonumber(arg)
        if n then S.gotoSpeed = math.clamp(n, 16, 1000) log("glide speed = " .. S.gotoSpeed) return true end
        log("usage: gotospeed <number>")
        return false
    end

    if cmd == "esp" then
        local a = (arg or ""):lower()
        if a == "off" then
            setEspEnabled(false)
            log("esp off") return true
        end
        if a == "menu" then
            return S.openPage("View")
        end
        setEspEnabled(true)
        log("esp on" .. (isGakuran and " (+ healthbars)" or ""))
        return true
    end

    if cmd == "lowquality" or cmd == "normalquality" then
        S.setLowQuality(cmd == "lowquality")
        S.savePersistedState()
        return true
    end

    if cmd == "fps" then
        local a = (arg or ""):lower()
        if a == "off" or a == "false" or a == "0" then setFpsEnabled(false) return true end
        setFpsEnabled(true)
        return true
    end

    if cmd == "afk" or cmd == "antiafk" then
        local a = (arg or ""):lower()
        if a == "off" or a == "false" or a == "0" then setAfk(false) return true end
        setAfk(true)
        return true
    end

    if cmd == "fullbright" or cmd == "fb" then
        local a = (arg or ""):lower()
        if a == "off" or a == "false" or a == "0" then setFullbright(false) return true end
        if a == "on" or a == "" then setFullbright(true) return true end
        local n = tonumber(a)
        if n then
            S.fbBrightness = math.clamp(n, 0.5, 10)
            setFullbright(true)
            return true
        end
        log("usage: fullbright on|off|[brightness]")
        return false
    end

    if cmd == "nofog" then
        local a = (arg or ""):lower()
        if a == "off" or a == "false" or a == "0" then setNofog(false) return true end
        setNofog(true)
        return true
    end

    if cmd == "spectate" or cmd == "spec" then
        local a = (arg or ""):lower()
        if a == "" or a == "off" then stopSpectate(); log("spectate off") return true end
        local p = findPlayer(arg)
        if not p then log("no player matching '" .. arg .. "'") return false end
        if spectatePlayer(p) then log("spectating " .. p.Name) return true end
        return false
    end

    if cmd == "unspectate" or cmd == "unspec" then
        stopSpectate()
        log("spectate off")
        return true
    end

    if cmd == "freecam" or cmd == "fcam" then
        local sub, val = (arg or ""):match("^(%S+)%s*(.*)$")
        sub = (sub or ""):lower()
        if sub == "" or sub == "on" then setFreecam(true) return true end
        if sub == "off" then setFreecam(false) return true end
        if sub == "speed" then
            local n = tonumber(val)
            if n then
                S.freecamSpeed = math.clamp(n, 5, 500)
                log("freecam speed = " .. S.freecamSpeed)
                return true
            end
        elseif sub == "sens" or sub == "sensitivity" then
            local n = tonumber(val)
            if n then
                S.freecamSens = math.clamp(n, 0.0005, 0.02)
                log("freecam sens = " .. S.freecamSens)
                return true
            end
        end
        log("usage: freecam on|off|speed <n>|sens <n>")
        return false
    end

    if cmd == "clicktp" or cmd == "ctp" then
        local sub, val = (arg or ""):match("^(%S+)%s*(.*)$")
        sub = (sub or ""):lower()
        if sub == "" or sub == "on" then setClickTp(true) return true end
        if sub == "off" then setClickTp(false) return true end
        if sub == "dist" then
            local n = tonumber(val)
            if n then
                S.clickTpDist = math.clamp(n, 50, 10000)
                log("clicktp dist = " .. S.clickTpDist)
                return true
            end
        elseif sub == "height" or sub == "y" then
            local n = tonumber(val)
            if n then
                S.tpYOffset = math.clamp(n, 0, 50)
                log("tp height = " .. S.tpYOffset)
                return true
            end
        elseif sub == "mode" then
            local m = (val or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
            if m == "hold" or m == "toggle" or m == "click" then
                S.clickTpMode = m
                S.clickTpArmed = false
                S.clickTpHeld = false
                log("clicktp mode = " .. m)
                return true
            end
        end
        log("usage: clicktp on|off|dist <n>|height <n>|mode hold|toggle|click")
        return false
    end

    if cmd == "noclip" or cmd == "nc" then
        local sub = (arg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
        if sub == "" then setNoclip(not S.noclipOn) return true end
        if sub == "on" then setNoclip(true) return true end
        if sub == "off" then setNoclip(false) return true end
        log("usage: noclip on|off")
        return false
    end

    if cmd == "airwalk" or cmd == "aw" then
        local sub = (arg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
        if sub == "" then setAirwalk(not S.airwalkOn) return true end
        if sub == "on" then setAirwalk(true) return true end
        if sub == "off" then setAirwalk(false) return true end
        log("usage: airwalk on|off")
        return false
    end

    if cmd == "bind" or cmd == "binds" or cmd == "keybind" then
        if arg == "" or arg:lower() == "list" or arg:lower() == "menu" then
            return S.openPage("Keys")
        end
        local action, keytok = arg:match("^(%S+)%s*(.*)$")
        action = (action or ""):lower()
        keytok = (keytok or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if keytok == "" then
            if BIND_ACTIONS[action] then
                log("bind " .. action .. " -> " .. bindKeyName(S.binds[action]))
                return true
            end
            log("unknown bind action: " .. action)
            log("actions: " .. table.concat(BIND_ORDER, ", "))
            return false
        end
        if not BIND_ACTIONS[action] then
            log("unknown bind action: " .. action)
            log("actions: " .. table.concat(BIND_ORDER, ", "))
            return false
        end
        local key = parseKeyToken(keytok)
        if key == nil then
            log("unknown key: " .. keytok .. "  (try f1, leftshift, ] )")
            return false
        end
        if key == false then return setBind(action, nil) end
        return setBind(action, key)
    end

    if cmd == "rejoin" then
        log("rejoining...")
        S.rejoin()
        return true
    end

    if cmd == "kill" or cmd == "unload" or cmd == "exit" then
        log("unloading...")
        task.defer(function() S.destroy() end)
        return true
    end

    log("unknown command: " .. cmd)
    return false
end

-- ---------- bar visibility ----------
setBar = function(visible)
    barStyle.open = visible
    barStyle.generation = barStyle.generation + 1
    local generation = barStyle.generation
    if barStyle.tween then barStyle.tween:Cancel() end
    local reduced = barStyle.kit and barStyle.kit.reduceMotion
    local duration = visible and (barStyle.motion.base or 0.20)
        or (barStyle.motion.exit or 0.14)
    local target = UDim2.new(0.5, -210, 1, visible and -76 or 20)
    if visible and not bar.Visible then
        bar.Position = UDim2.new(0.5, -210, 1, 20)
    end
    bar.Visible = true
    if reduced then
        bar.Position = target
        bar.Visible = visible
    else
        barStyle.tween = game:GetService("TweenService"):Create(bar,
            TweenInfo.new(duration, Enum.EasingStyle.Quad,
                visible and Enum.EasingDirection.Out or Enum.EasingDirection.In),
            { Position = target })
        barStyle.tween:Play()
        if not visible then
            task.delay(duration, function()
                if generation == barStyle.generation and bar.Parent then bar.Visible = false end
            end)
        end
    end
    if visible then
        task.spawn(function()
            task.wait()             -- let the ']' keypress finish before focusing
            if generation ~= barStyle.generation or not bar.Parent then return end
            box.Text = ""
            ghost.Text = ""
            currentGhostWord = nil
            box:CaptureFocus()
            box.Text = ""
        end)
    else
        box:ReleaseFocus()
        S.showHint(nil)
        ghost.Text = ""
        currentGhostWord = nil
    end
end

-- live ghost update as you type
track(box:GetPropertyChangedSignal("Text"):Connect(updateGhost))

local function acceptGhost()
    if not currentGhostWord then return false end
    box.Text = currentGhostWord
    if not box:IsFocused() then box:CaptureFocus() end   -- Tab can drop focus; regrab
    box.CursorPosition = #currentGhostWord + 1
    updateGhost()
    return true
end

box.FocusLost:Connect(function(enterPressed)
    if enterPressed then
        S.said = nil
        local ran, ok = pcall(runCommand, box.Text)
        if not ran then Log.err("command", ok) S.said, ok = "that command failed, see logs/admin.log", false end
        flash(ok)
        if not ok then
            S.showHint(S.said or "that did not work", barStyle.colors.bad)
            task.defer(function() if bar.Parent and barStyle.open then box:CaptureFocus() end end)
            return
        end
        box.Text = ""
        ghost.Text = ""
        currentGhostWord = nil
        setBar(false)
    end
end)

-- Tab / Right-arrow-at-end accept the ghost completion. NOT gp-filtered: a
-- focused TextBox flags these as gameProcessed, so we must inspect them anyway.
track(UserInputService.InputBegan:Connect(function(input, gp)
    if S.bindCapture and input.UserInputType == Enum.UserInputType.Keyboard then
        if input.KeyCode == Enum.KeyCode.Escape then
            cancelBindCapture()
        elseif input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.Delete then
            setBind(S.bindCapture, nil)
            cancelBindCapture()
        else
            setBind(S.bindCapture, input.KeyCode)
            cancelBindCapture()
        end
        return
    end

    tryClickTp(input)

    -- hold-key for clicktp: track even when game marks key as processed
    if input.UserInputType == Enum.UserInputType.Keyboard
        and S.clickTpOn and S.clickTpMode == "hold"
        and S.binds.clicktp and input.KeyCode == S.binds.clicktp then
        S.clickTpHeld = true
    end

    if S.freecamOn and input.UserInputType == Enum.UserInputType.Keyboard then
        if FREE_MOVE[input.KeyCode]
            or input.KeyCode == Enum.KeyCode.LeftShift
            or input.KeyCode == Enum.KeyCode.C then
            freecamKeys[input.KeyCode] = true
        end
    end
    if box:IsFocused() and bar.Visible then
        if input.KeyCode == Enum.KeyCode.Tab then
            acceptGhost()
            return
        elseif input.KeyCode == Enum.KeyCode.Right
            and currentGhostWord
            and box.CursorPosition == #box.Text + 1 then
            acceptGhost()
            return
        end
    end
    -- bind keys: ignore gameProcessed (Gakuran marks movement keys processed)
    if input.UserInputType == Enum.UserInputType.Keyboard and not inputBlocked() then
        local ok, err = pcall(onBindKeyDown, input.KeyCode)
        if not ok then Log.err("bind key", err) end
    end
    if gp then return end
    if input.KeyCode == Enum.KeyCode.Escape and bar.Visible then
        setBar(false)
    end
end))

-- ---------- teardown ----------
S.destroy = function()
    S.restoreQuality()
    stopGoto()
    setNoclip(false)
    setAirwalk(false)
    stopFreecam()
    stopSpectate()
    S.clickTpHeld = false
    S.clickTpArmed = false
    setFpsEnabled(false)
    setAfk(false)
    if vcSession then pcall(vcSession.destroy) end
    S.voiceSessionOn = false
    S.fullbrightOn = false
    S.nofogOn = false
    applyLightingState()
    if S.speedOn then pcall(disableSpeed) end
    clearConns()
    for p in pairs(ESP.entries) do killEntry(p) end
    pcall(cleardrawcache)   -- catch any Drawing leaks not in ESP.entries
    local ch, hum = getChar(), getHum()
    if ch then pcall(function() ch:SetAttribute("Screening", nil) end) end
    S.bindCapture = nil
    S.detach()
    if screen then screen:Destroy() end
    S._ready = false
    S._screen = nil
    if G.Admin == S then G.Admin = nil end
    return true
end

S.placeId = game.PlaceId
S.jobId = game.JobId
S._screen = screen

function S.setVoiceSession(on, reason)
    local want = on == true
    S.voiceSessionOn = want
    if vcSession then vcSession.setEnabled(want, reason or "toggle") end
    pcall(S.savePersistedState)
    return true
end

-- Page and command text only: reads the keepalive's own snapshot, never drives it.
function S.voiceStatus()
    local snap = vcSession.snapshot()
    if not snap.enabled then return "Off" end
    local text = ({ joined = "Connected to voice", joining = "Joining voice", ["?"] = "Waiting for voice",
        idle = "Waiting for voice" })[snap.state] or "Voice dropped, reconnecting"
    return string.format("%s\nNotices blocked: %d. Reconnects: %d.", text, snap.eventsHeld, snap.reconnects)
end

-- Keepalive reopens the mic, so it has to be off before a mute can last.
function S.voiceMute()
    S.setVoiceSession(false, "mute")
    local found, open = vcSession.muteLocalMics()
    if found == 0 then return "Keepalive is off. No mic found to mute." end
    if open > 0 then return "Keepalive is off, but the mic did not mute. Mute it in Roblox." end
    return "Keepalive is off and your mic is muted"
end

function S.getHealthSnapshot()
    return {
        ready = S._ready == true,
        placeId = game.PlaceId,
        afkOn = S.afkOn,
        afkMethod = S.afkMethod,
        afkBlockedCount = S.afkBlockedCount,
        afkDisabledLive = #afkDisabledConns,
        hasGetconnections = type(getconnections) == "function"
            or type(G.get_signal_cons) == "function",
        hasVirtualUser = VirtualUser ~= nil,
        isGakuran = isGakuran,
        isCriticalStrike = isCriticalStrike,
        voiceSessionOn = S.voiceSessionOn == true,
        voiceSession = vcSession and vcSession.snapshot() or nil,
    }
end

-- ---------- Hub page ----------
-- Every row calls the same function as its command. The page can be closed and opened again
-- (detach / mount) while features keep running; only `destroy` ends them.
local function hubNotify(text)
    local hub = G.__R3ST_HUB
    if type(hub) == "table" and type(hub.notify) == "function" then hub.notify(text) end
end
function S.detach()
    local shell = S.shell
    S.shell, S.bindCapture = nil, nil
    if shell then pcall(shell.destroy) end
    for _, c in ipairs(S.pageConns or {}) do pcall(function() c:Disconnect() end) end
    S.pageConns = nil
end
function S.mount(host)
    S.detach()
    local kit = host and host.ui
    if type(kit) ~= "table" then return false, "the Hub kit is missing" end
    S.pageConns = {}
    local shell = kit.moduleShell({
        id = "admin", title = "Admin", version = BUILD_VERSION, subtitle = "Works in every game",
        hostGlobal = host, conns = S.pageConns, tabs = { "Main", "Voice", "Players", "View", "Keys", "Commands" },
        icon = "terminal", onUnload = function() return S.destroy() end,
    })
    S.shell = shell
    local W = shell.W
    local function toggle(page, label, desc, get, set)
        W.toggle(page, { label = label, desc = desc, fullRow = true, stateText = true, get = get,
            set = function(on) set(on) S.savePersistedState() end })
    end
    local function slider(page, label, key, min, max, step, apply, fmt)
        W.slider(page, { label = label, min = min, max = max, step = step, fmt = fmt,
            get = function() return S[key] end,
            set = function(v) S[key] = v if apply then apply(v) end S.savePersistedState() end })
    end

    local main = shell.page("Main")
    W.section(main, "Movement")
    toggle(main, "Speed", "Keeps your walk speed at the number below", function() return S.speedOn end,
        function(on) if on then setSpeed(S.speed) else disableSpeed() end end)
    slider(main, "Walk speed", "speed", 1, 500, 1, function(v) if S.speedOn then setSpeed(v) end end)
    toggle(main, "Air walk", "Hold Space in the air to stand on it", function() return S.airwalkOn end, setAirwalk)
    toggle(main, "Noclip", "Walk through walls", function() return S.noclipOn end, setNoclip)
    if isGakuran and S.setAntiVoid then
        toggle(main, "Anti void", "Puts you back before you fall out of the map", function() return S.antiVoidOn end, S.setAntiVoid)
    end
    W.section(main, "Click teleport")
    toggle(main, "Click teleport", "Teleports you to where you click", function() return S.clickTpOn end, setClickTp)
    local modes = { Hold = "hold", ["Key then click"] = "toggle", ["Every click"] = "click" }
    W.chips(W.row(main, 34), { names = { "Hold", "Key then click", "Every click" },
        get = function() for name, mode in pairs(modes) do if mode == S.clickTpMode then return name end end end,
        set = function(name)
            S.clickTpMode, S.clickTpArmed, S.clickTpHeld = modes[name], false, false
            S.savePersistedState()
        end })
    slider(main, "Reach", "clickTpDist", 50, 10000, 50)
    W.section(main, "Positions")
    local slot = 1
    W.chips(W.row(main, 34), { names = { "1", "2", "3", "4", "5" },
        get = function() return tostring(slot) end, set = function(name) slot = tonumber(name) end })
    W.statusRow(main, function()
        local pos = S.savedPos[slot]
        return pos and string.format("Slot %d: %d, %d, %d", slot, pos.X, pos.Y, pos.Z) or "Slot " .. slot .. " is empty"
    end)
    W.button(main, "Save where I stand", nil, function() S.savePosition(slot) end, true)
    W.button(main, "Go to this slot", nil, function() S.loadPosition(slot) end, true)
    W.section(main, "Session")
    toggle(main, "Anti-AFK", "Stops the idle kick", function() return S.afkOn end, setAfk)
    W.button(main, "Respawn here", "Resets you and puts you back on this spot", function() runCommand("respawn") end, true)
    W.button(main, "Refresh my avatar", "Rejoins, then puts you back on this spot", function() runCommand("respawn fresh") end, true)
    W.button(main, "Rejoin this server", nil, function() runCommand("rejoin") end, true)

    local voice = shell.page("Voice")
    W.section(voice, "Voice keepalive")
    toggle(voice, "Session keepalive", "Keeps you in voice chat and rejoins if it drops",
        function() return S.voiceSessionOn == true end, function(on) S.setVoiceSession(on, "page") end)
    W.statusRow(voice, S.voiceStatus)
    W.button(voice, "Reconnect voice", "Rejoins now. Turns keepalive on if it is off.", function()
        if not S.voiceSessionOn then S.setVoiceSession(true, "reconnect") end
        vcSession.reconnect("page")
        hubNotify("Reconnecting voice")
    end, true)
    W.section(voice, "Microphone")
    W.note(voice, "Keepalive holds your mic open, so muting in Roblox does not last. Use this button to go silent.")
    W.button(voice, "Turn off and mute me", "Stops keepalive, then mutes your mic.", function() hubNotify(S.voiceMute()) end, true)
    W.section(voice, "Good to know")
    W.note(voice, "While on, Roblox voice moderation notices and other Roblox notifications are blocked. "
        .. "Limits on your account still apply when you rejoin.")
    W.note(voice, "After a Hub teleport, open the Admin page once to start keepalive again.")

    local people = shell.page("Players")
    W.section(people, "Players")
    local picked
    local function pickedPlayer()
        local p = picked and Players:FindFirstChild(picked)
        if not p then hubNotify("Pick a player first") end
        return p
    end
    W.picker(people, { placeholder = "Search players...", empty = "Nobody else is here", refresh = 1,
        items = function()
            local list = {}
            for _, p in ipairs(Players:GetPlayers()) do
                if p ~= lp then list[#list + 1] = { id = p.Name, label = p.DisplayName, desc = "@" .. p.Name } end
            end
            table.sort(list, function(a, b) return a.label:lower() < b.label:lower() end)
            return list
        end,
        get = function() return picked end, set = function(id) picked = id end })
    W.section(people, "With this player")
    W.button(people, "Teleport to them", nil, function() local p = pickedPlayer() if p then gotoPlayer(p) end end, true)
    W.button(people, "Watch them", "Your camera follows them", function() local p = pickedPlayer() if p then spectatePlayer(p) end end, true)
    W.button(people, "Stop watching", nil, stopSpectate, true)
    W.statusRow(people, function() return S.spectateTarget and "Watching " .. tostring(S.spectateTarget) or "Not watching anyone" end)

    local view = shell.page("View")
    W.section(view, "Players through walls")
    toggle(view, "ESP", "Shows other players through walls", function() return ESP.enabled end, setEspEnabled)
    for _, row in ipairs({ { "skeleton", "Skeleton" }, { "boxes", "Boxes" }, { "names", "Names" }, { "distance", "Distance" }, isGakuran and { "health", "Health bars" } or nil }) do
        toggle(view, row[2], nil, function() return ESP.feat[row[1]] end, function(on) ESP.feat[row[1]] = on end)
    end
    W.section(view, "Light")
    toggle(view, "Full bright", "Lights up dark places", function() return S.fullbrightOn end, setFullbright)
    slider(view, "Brightness", "fbBrightness", 0.5, 10, 0.5, function() if S.fullbrightOn then setFullbright(true) end end)
    toggle(view, "No fog", nil, function() return S.nofogOn end, setNofog)
    W.section(view, "Shaders")
    W.toggle(view, { label = "Shaders", desc = "Ray traced light, weather and colour", fullRow = true, stateText = true,
        get = function() local s = G.__SHADERS return type(s) == "table" and s.isEnabled() or false end,
        set = function(on) S.shaders(on and "on" or "off") end })
    W.button(view, "Open Shaders", nil, function() S.shaders("menu") end, true)
    W.section(view, "Camera")
    toggle(view, "Free camera", "Fly with WASD, Q and E", function() return S.freecamOn end, setFreecam)
    slider(view, "Camera speed", "freecamSpeed", 5, 500, 5)
    W.section(view, "Performance")
    toggle(view, "FPS counter", nil, function() return S.fpsOn end, setFpsEnabled)
    toggle(view, "Low quality", "Fewer effects and shadows; may hide visual cues", function() return S.lowQualityOn == true end, function(on) S.setLowQuality(on) end)

    local keys = shell.page("Keys")
    W.section(keys, "Keys")
    for _, action in ipairs(BIND_ORDER) do
        W.keybind(keys, { label = BIND_LABELS[action], get = function() return S.binds[action] end,
            capturing = function() return S.bindCapture == action end,
            onCapture = function() S.bindCapture = action end, onCancel = cancelBindCapture })
    end
    W.note(keys, "Click a key, then press the new one. Escape cancels, Backspace clears it. The noclip key is not kept after a reload.")

    local commands = shell.page("Commands")
    W.section(commands, "Command bar")
    W.button(commands, "Open the command bar", nil, function() setBar(true) end, true)
    W.note(commands, "Its key is on the Keys page. Tab completes a word, short names work too.")
    W.section(commands, "Commands")
    for _, c in ipairs(COMMANDS) do W.note(commands, S.usage[c.name]) end

    for _, page in ipairs({ main, people, view, keys, commands }) do page.CanvasSize = UDim2.fromOffset(0, kit.height(page)) end
    shell.ready()
    log("page mounted")
    return true
end

S._ready = true

S.restorePersistedState()
applyPersistedState()
setAfk(S.afkOn)
S.flush = function() S.savePersistedState() return true end
if S.host then S.mount(S.host) end

log("admin ready build=" .. BUILD_VERSION .. " page=" .. tostring(S.shell ~= nil))
