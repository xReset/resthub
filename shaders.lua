-- R3ST Shaders v2026-12-30.2 (2026-12-30)
-- 2026-12-30.2: bright instead of grey. Clear air no longer darkens the distance, contrast turns around the brightness the picture really has,
--   dark games open up much further, corners stay light. New sun rays taken from the picture itself, so trees and other meshes cut them.
--   Sunlit places get warm light, a blue sky stays blue. Beams traced through the air only on Ultra and Max: less GPU time.
--   Roblox effects: no grey haze in clear weather, stronger rays and glow.
-- 2026-12-30.1: no more blinking on meshes, thin things and skylines, in every game: guessed surfaces fade and settle over time, reflections
--   remember the last frames, a camera jump starts clean, attack effects and debris are left out, NPCs count as characters, a finer map.
--   Stronger light, shade, reflections, sun beams, glow and colour.
-- 2026-12-29.6: fast movement: samples are followed to where their point is seen now, and what slides most is looked at first.
--   "Adapt to the game" sees the game's own effects, burnt whites, crushed blacks and busy textures, and says what it does.
--   Fog and sun beams are back; .4 and .5 had lost them.
--   A teleport during the start no longer counts as a crash; late game cameras stay in step after minimising;
--   after a crash it starts small with automatic speed off too; a missing camera is waited for.
-- 2026-12-29.5: no measuring while "Adapt to the game" is off; automatic speed looks again after 4 minutes at most.
-- 2026-12-29.4: every game is measured (brightness, contrast, colour, sky) and gets its own exposure, glow and sky light. Neon lights
--   its surroundings, smooth light in dark rooms, soft rough reflections, relief and sun shine on surfaces, waves on water, real
--   drops on the screen. No more shards at the skyline, no black picture when it starts without sun beams. 13-18% less GPU time;
--   ray detail comes back when fewer rays did not help.
-- 2026-12-29.3: steadier picture. The camera is read again after games that move it late. Samples are kept by world direction instead of screen position, moving things never leave
--   samples behind, the box list and the samples change in the same frame, beams no longer shimmer,
--   no flash when the ray size changes. A game can keep settings of its own.
-- 2026-12-29.2: a GPU loop could run forever while the box data was missing and take the game down; every loop now ends.
--   Passes start one at a time, a crash is remembered and never repeats by itself, long frames switch to Roblox effects.
--   Faster rays, rain and start; new rain splashes and night stars.
-- 2026-12-29.1: first build. Ray traced light, reflections and light shafts on the GPU, rain, storm, snow and fog,
--   looks, time of day, automatic speed. Falls back to Roblox's own effects where the executor has no GPU shaders.
-- Rung 2 (client visuals only). Server sees: nothing. No remotes, no hooks, no character writes.
-- Reads: camera, parts, terrain and Lighting. Writes on the GPU path: only Lighting.ClockTime, and only while you pick a
--   time of day. Writes on the fallback path: three effects and an emitter under the camera, one Atmosphere if the game has none.
-- Re-inject safe: the old copy restores and ends itself. Everything off: the switch on the Look page, or `shaders off` in Admin.
--
-- HOW THE GPU PATH WORKS (docs/SHADERS.md has the measurements)
--   Wave draws a "Scene" shader after Roblox finished the picture and before the game's UI. The picture is in t0, but only for
--   a shader without bindings of its own; there is no depth. So this module builds its own geometry:
--     1. nearby parts become oriented boxes in a BVH the GPU can trace;
--     2. a grid of real workspace raycasts, refreshed a share per frame, covers meshes and terrain;
--     3. every pixel picks the box or the raycast plane that fits it. That gives position, normal and material.
--   Rays from there give bounce light, soft occlusion, reflections and light shafts. It runs in software on any GPU; no DXR.
--!nocheck
local BUILD_VERSION = "2026-12-30.2"
local GKEY = "__SHADERS"
local G = getgenv()
if type(G[GKEY]) == "table" and type(G[GKEY].destroy) == "function" then pcall(G[GKEY].destroy) end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local lp = Players.LocalPlayer

local Log
do
	local ok, factory = pcall(function() return loadfile("log.lua")() end)
	if ok and type(factory) == "function" then
		local made, logger = pcall(factory, "shaders", { print = false })
		if made and type(logger) == "table" then Log = logger end
	end
end
local function log(message) if Log then pcall(Log.info, message) end end
local function logErr(message) if Log then pcall(Log.err, message) end end

--==========================================================================
-- Settings
--==========================================================================
local CONFIG_FILE = "r3st_shaders_config.json"
local CFG = {
	on = false, look = "Natural", weather = "Match game", clock = "Match game",
	strength = 100, brightness = 0, contrast = 0, colour = 0, warmth = 0, glow = 50, sharpness = 35, detail = 50, adapt = true,
	light = true, reflections = true, shafts = true, wetGround = true, lensDrops = true,
	focus = false, grain = false, driverSharpen = false, compare = false,
	lightAmount = 100, reflectAmount = 100, shaftAmount = 100, weatherAmount = 100,
	quality = "High", autoSpeed = true, minFps = 60, key = "",
}
local CHOICES = {
	look = { "Natural", "Cinematic", "Vivid", "Golden", "Moody", "Dream" },
	weather = { "Match game", "Clear", "Rain", "Storm", "Snow", "Fog", "Changing" },
	clock = { "Match game", "Sunrise", "Day", "Sunset", "Night" },
	quality = { "Fast", "High", "Ultra", "Max" },
}
local RANGE = {
	strength = { 0, 100 }, brightness = { -50, 50 }, contrast = { -50, 50 }, colour = { -50, 50 }, warmth = { -50, 50 },
	glow = { 0, 100 }, sharpness = { 0, 100 }, detail = { 0, 100 }, lightAmount = { 0, 200 }, reflectAmount = { 0, 200 },
	shaftAmount = { 0, 200 }, weatherAmount = { 25, 150 }, minFps = { 30, 240 },
}
-- A game can have settings of its own; every other game keeps using the shared ones.
local GAME_FILE = string.format("r3st_shaders_game_%s.json", tostring(game.GameId))
local ownGame = false
local function loadConfig(file)
	local ok, raw = pcall(readfile, file)
	if not ok or type(raw) ~= "string" or raw == "" then return end
	local decoded, saved = pcall(function() return HttpService:JSONDecode(raw) end)
	if not decoded or type(saved) ~= "table" then log("settings file is unreadable; defaults used") return end
	if file == GAME_FILE and saved.own ~= true then return end
	ownGame = file == GAME_FILE
	for key, default in pairs(CFG) do
		local value = saved[key]
		if type(value) == type(default) then
			if CHOICES[key] then
				if table.find(CHOICES[key], value) then CFG[key] = value end
			elseif RANGE[key] then
				if value == value then CFG[key] = math.clamp(value, RANGE[key][1], RANGE[key][2]) end
			else
				CFG[key] = value
			end
		end
	end
end
local function writeConfig()
	local ok, reason = pcall(function()
		local out = table.clone(CFG)
		if ownGame then out.own = true end
		writefile(ownGame and GAME_FILE or CONFIG_FILE, HttpService:JSONEncode(out))
	end)
	if not ok then return false, tostring(reason) end
	return true
end
loadConfig(CONFIG_FILE)
loadConfig(GAME_FILE)
-- A GPU crash takes the whole game down, so no code runs afterwards. This note is on disk while a start is unproven;
-- if it is still there at the next start, the last one closed the game. It names the step and counts the crashes in a row.
local GUARD_FILE = "r3st_shaders_starting.txt"
local guard = { crashes = 0, step = "", seen = "", leaving = 0 }
do
	local ok, raw = pcall(readfile, GUARD_FILE)
	local crashes, step = string.match(ok and type(raw) == "string" and raw or "", "^(%d+) (.+)$")
	if crashes then guard.crashes, guard.step = tonumber(crashes) + 1, step end
end
local function note(step)
	if step and os.clock() < guard.leaving then return end -- a teleport ends this copy too, and that is no crash
	local text = ""
	if step then text = string.format("%d %s", guard.crashes, step)
	elseif guard.crashes > 0 then text = string.format("%d %s", guard.crashes - 1, guard.step) end -- same count next time
	if text == guard.seen then return end
	guard.seen = text
	pcall(writefile, GUARD_FILE, text)
end
local savePending, saveTurn = false, 0
local function saveSoon()
	saveTurn += 1
	savePending = true
	local mine = saveTurn
	task.delay(0.5, function()
		if mine ~= saveTurn or not savePending then return end
		savePending = false
		local ok, reason = writeConfig()
		if not ok then logErr("settings not saved: " .. tostring(reason)) end
	end)
end
local function flush()
	if not savePending then return true end
	saveTurn += 1
	savePending = false
	return writeConfig()
end

local function setOwnGame(own)
	if own == ownGame then return end
	flush()
	ownGame = own
	if own then
		log("own settings for this game")
	else
		pcall(writefile, GAME_FILE, "")
		local on = CFG.on
		loadConfig(CONFIG_FILE)
		CFG.on = on
		log("shared settings again")
	end
	saveSoon()
end
-- exposure, contrast, saturation, warmth | shadow tint, lift | highlight tint, glow | vignette, grain
local LOOKS = {
	Natural = { 0.08, 1.20, 1.24, 0.04, { 0.97, 1.00, 1.05 }, 0.000, { 1.03, 1.00, 0.97 }, 0.75, 0.03, 0 },
	Cinematic = { 0.05, 1.26, 1.08, 0.08, { 0.86, 1.00, 1.12 }, 0.002, { 1.08, 1.00, 0.90 }, 0.95, 0.24, 0.25 },
	Vivid = { 0.14, 1.22, 1.46, 0.00, { 0.98, 1.00, 1.04 }, 0.000, { 1.02, 1.01, 0.99 }, 0.90, 0.02, 0 },
	Golden = { 0.12, 1.18, 1.22, 0.40, { 1.00, 0.95, 0.98 }, 0.002, { 1.14, 1.02, 0.84 }, 1.15, 0.10, 0 },
	Moody = { -0.14, 1.20, 0.76, -0.10, { 0.88, 0.98, 1.10 }, 0.002, { 1.00, 1.00, 1.00 }, 0.70, 0.36, 0.35 },
	Dream = { 0.14, 0.98, 1.16, 0.08, { 1.05, 0.96, 1.10 }, 0.010, { 1.08, 0.99, 1.04 }, 1.60, 0.08, 0 },
}
local LOOK_TEXT = {
	Natural = "The game, cleaner and lit better", Cinematic = "Film colours, deep contrast",
	Vivid = "Strong, bright colours", Golden = "Warm evening light",
	Moody = "Dark and muted", Dream = "Soft glow, gentle shadows",
}
local CLOCKS = { Sunrise = 6.35, Day = 13.5, Sunset = 17.7, Night = 0.5 }
-- rain, snow, fog, wind, lightning, dimming
local WEATHERS = {
	Clear = { 0, 0, 0, 0.1, 0, 0 }, Rain = { 0.6, 0, 0.30, 0.25, 0, 0.18 }, Storm = { 1, 0, 0.55, 0.8, 1, 0.36 },
	Snow = { 0, 0.8, 0.38, 0.2, 0, 0.04 }, Fog = { 0, 0, 1, 0.1, 0, 0.08 },
}
-- trace scale, light rays, reflection steps, shaft steps, side of the direction map, boxes, raycast budget in ms
local QUALITY = {
	Fast = { 0.34, 1, 14, 8, 104, 192, 0.6 }, High = { 0.5, 1, 22, 12, 128, 320, 0.9 },
	Ultra = { 0.5, 2, 32, 18, 144, 384, 1.2 }, Max = { 0.75, 3, 44, 26, 176, 512, 1.9 },
}

--==========================================================================
-- HLSL. Wave wraps each `effect`, declares the uniforms from the Uniforms table and the textures from
-- BindingTypes (with a <name>Sampler). Names it already uses: Time, Resolution, Opacity, World, CameraPosition.
--==========================================================================
local HLSL = {}
HLSL.common = [==[
#define PI 3.14159265
#define FAR 4000.0
float luma(float3 c){ return dot(c, float3(0.2126, 0.7152, 0.0722)); }
float3 toLin(float3 c){ return pow(max(c, 0.0), 2.2); }
float3 toSrgb(float3 c){ return pow(max(c, 0.0), 1.0 / 2.2); }
float h12(float2 p){ float3 q = frac(float3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return frac((q.x + q.y) * q.z); }
float2 h22(float2 p){ float3 q = frac(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973)); q += dot(q, q.yzx + 33.33); return frac((q.xx + q.yz) * q.zy); }
float ign(float2 p){ return frac(52.9829189 * frac(dot(p, float2(0.06711056, 0.00583715)))); }
float vnoise(float2 p){ float2 i = floor(p), f = frac(p); f = f * f * (3.0 - 2.0 * f);
	return lerp(lerp(h12(i), h12(i + float2(1, 0)), f.x), lerp(h12(i + float2(0, 1)), h12(i + 1.0), f.x), f.y); }
float fbm(float2 p){ return vnoise(p) * 0.533 + vnoise(p * 2.03 + 7.1) * 0.267 + vnoise(p * 4.1 + 3.7) * 0.133 + vnoise(p * 8.3 + 1.9) * 0.067; }
float3 viewRay(float2 uv){ float2 n = float2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
	return normalize(CamF.xyz + CamR.xyz * (n.x * CamP.w * CamR.w) + CamU.xyz * (n.y * CamP.w)); }
// xy = uv, z = depth along the view direction (negative behind the camera)
float3 project(float3 p){ float3 v = p - CamP.xyz; float z = dot(v, CamF.xyz); float s = 1.0 / max(abs(z), 1e-3);
	return float3(0.5 + 0.5 * dot(v, CamR.xyz) * s / (CamP.w * CamR.w), 0.5 - 0.5 * dot(v, CamU.xyz) * s / CamP.w, z); }
float2 octWrap(float2 v){ return (1.0 - abs(v.yx)) * float2(v.x >= 0.0 ? 1.0 : -1.0, v.y >= 0.0 ? 1.0 : -1.0); }
float2 octEnc(float3 n){ n /= abs(n.x) + abs(n.y) + abs(n.z); return n.z >= 0.0 ? n.xy : octWrap(n.xy); }
float3 octDec(float2 f){ float3 n = float3(f, 1.0 - abs(f.x) - abs(f.y)); float t = saturate(-n.z);
	n.x += n.x >= 0.0 ? -t : t; n.y += n.y >= 0.0 ? -t : t; return normalize(n); }
float3 clouds(float3 d){ float2 p = d.xz / (max(d.y, 0.0) + 0.22) * 1.3 + CamF.w * 0.012; float n = fbm(p + fbm(p * 0.7) * 1.4); float3 base = lerp(SkyH.rgb, SkyT.rgb, 0.35);
	return base * lerp(0.62, 1.12, smoothstep(0.25, 0.75, n)) + SunC.rgb * SunD.w * pow(saturate(dot(d, SunD.xyz)), 6.0) * 0.5; }
float3 skyColour(float3 d){ float up = saturate(d.y); float3 c = lerp(SkyH.rgb, SkyT.rgb, pow(up, 0.55));
	float s = saturate(dot(d, SunD.xyz)); c += SunC.rgb * SunD.w * (pow(s, 900.0) * 6.0 + pow(s, 24.0) * 0.22 + pow(s, 5.0) * 0.08);
	return lerp(c, SkyH.rgb * 0.55, saturate(-d.y * 3.0)); }
// G buffer: xy normal, z distance, w = exposure to the sky in 1/15 steps + reflectivity
// + 16 when the surface is a guess from samples and not a box the tree knows
struct Surf { float3 p; float3 n; float dist; float open; float refl; float sky; float guess; };
]==]

-- Boxes: 4 float4 each. [centre, half x] [axis X, half y] [axis Y, half z] [linear colour, material].
-- material = reflectivity (0-.99) + 1 when the box is the part's true shape + 2 when it glows; negative = a ball.
HLSL.trace = [==[
#define MAXNODE 1024 // every loop here has a fixed end: a GPU loop that never ends takes the game down
struct Hit { float t; float3 n; float3 alb; float refl; float exact; float glow; };
bool hitBox(float4 a, float4 b, float4 c, float mat, float3 ro, float3 rd, float tmax, out float t, out float3 n){
	t = tmax; n = 0;
	float3 o = ro - a.xyz;
	if (mat < 0.0){
		float B = dot(o, rd), C = dot(o, o) - a.w * a.w, D = B * B - C;
		if (D < 0.0 || C < 0.0) return false;
		t = -B - sqrt(D); if (t <= 0.0 || t >= tmax) return false;
		n = normalize(o + rd * t); return true; }
	float3 z = cross(b.xyz, c.xyz), h = float3(a.w, b.w, c.w);
	float3 lo = float3(dot(o, b.xyz), dot(o, c.xyz), dot(o, z)), ld = float3(dot(rd, b.xyz), dot(rd, c.xyz), dot(rd, z));
	ld = float3(abs(ld.x) < 1e-6 ? 1e-6 : ld.x, abs(ld.y) < 1e-6 ? 1e-6 : ld.y, abs(ld.z) < 1e-6 ? 1e-6 : ld.z);
	float3 inv = 1.0 / ld, k = abs(inv) * h, m = -lo * inv, t1 = m - k, t2 = m + k;
	float tn = max(max(t1.x, t1.y), t1.z), tf = min(min(t2.x, t2.y), t2.z);
	if (tn > tf || tn <= 0.0 || tn >= tmax) return false;
	t = tn;
	n = t1.x >= t1.y && t1.x >= t1.z ? b.xyz * -sign(ld.x) : (t1.y >= t1.z ? c.xyz * -sign(ld.y) : z * -sign(ld.z));
	return true; }
// approx = false leaves out the bounding boxes of meshes; any = true stops at the first hit
bool traceScene(float3 ro, float3 rd, float tmax, bool any, bool approx, out Hit h){
	h = (Hit)0; h.t = tmax; int best = -1; float3 inv = 1.0 / float3(abs(rd.x) < 1e-6 ? 1e-6 : rd.x, abs(rd.y) < 1e-6 ? 1e-6 : rd.y, abs(rd.z) < 1e-6 ? 1e-6 : rd.z);
	float t; float3 n; int i = 0, count = min((int)Nodes[0].x, MAXNODE);
	[loop] for (int guard = 0; guard < MAXNODE && i < count; guard++){
		float4 lo = Nodes[i * 2 + 1], hi = Nodes[i * 2 + 2];
		float3 a = (lo.xyz - ro) * inv, b = (hi.xyz - ro) * inv; float3 mn = min(a, b), mx = max(a, b);
		float tn = max(max(mn.x, mn.y), max(mn.z, 0.0)), tf = min(min(mx.x, mx.y), min(mx.z, h.t));
		if (tn > tf){ int to = (int)lo.w; if (to <= i) break; i = to; continue; } // only ever forwards
		if (hi.w >= 0.0){
			uint first = (uint)hi.w / 8u, num = (uint)hi.w % 8u;
			[loop] for (uint j = 0; j < num; j++){
				uint k = (first + j) * 4u; float mat = Boxes[k + 3u].w;
				if ((approx || frac(abs(mat) * 0.5) >= 0.5) && hitBox(Boxes[k], Boxes[k + 1u], Boxes[k + 2u], mat, ro, rd, h.t, t, n)){ h.t = t; h.n = n; best = (int)(first + j); if (any) return true; } } }
		i++; }
	uint groups = min((uint)max(Movers[0].x, 0.0), 24u); bool mover = false;
	if (groups > 1u){ float3 to = Movers[0].yzw - ro; float along = clamp(dot(to, rd), 0.0, h.t), wide = Movers[2].z; float3 off = to - rd * along; if (dot(off, off) > wide * wide) groups = 0u; } // one ball around them all
	[loop] for (uint g = 0; g < groups; g++){ // moving things, one ball around each character
		float4 ball = Movers[1u + g * 2u]; float3 to = ball.xyz - ro; float along = clamp(dot(to, rd), 0.0, h.t); float3 off = to - rd * along;
		if (dot(off, off) > ball.w * ball.w) continue;
		float2 span = Movers[2u + g * 2u].xy; uint first = min((uint)max(span.x, 0.0), 96u), num = min((uint)max(span.y, 0.0), 96u - first);
		[loop] for (uint d = first; d < first + num; d++){ uint k = 52u + d * 4u; if (hitBox(Movers[k], Movers[k + 1u], Movers[k + 2u], Movers[k + 3u].w, ro, rd, h.t, t, n)){ h.t = t; h.n = n; best = (int)d; mover = true; if (any) return true; } } }
	if (best < 0) return false;
	float4 m; if (mover) m = Movers[52u + (uint)best * 4u + 3u]; else m = Boxes[(uint)best * 4u + 3u]; float w = abs(m.w);
	h.alb = m.rgb; h.refl = frac(w); h.exact = fmod(floor(w), 2.0); h.glow = w >= 2.0 ? 1.0 : 0.0; return true; }
float3 shadeHit(Hit h, float3 p){
	if (h.glow > 0.5) return h.alb * 3.0;
	float3 amb = lerp(SkyH.rgb * 0.5, SkyT.rgb, h.n.y * 0.5 + 0.5) * 0.55; float nl = saturate(dot(h.n, SunD.xyz)); Hit s; float vis = 1.0;
	if (nl * SunD.w > 0.02) vis = traceScene(p + h.n * 0.05, SunD.xyz, 160.0, true, false, s) ? 0.0 : 1.0;
	return h.alb * (amb + SunC.rgb * SunD.w * nl * vis); }
]==]
HLSL.surf = [==[
Surf loadSurf(float2 uv){ Surf s; uint w, h; GBuf.GetDimensions(w, h); float4 g = GBuf.Load(int3(min(uv * float2(w, h), float2(w, h) - 1.0), 0));
	s.n = octDec(g.xy); s.dist = g.z; s.sky = g.z >= FAR * 0.9 ? 1.0 : 0.0; s.guess = g.w > 15.99 ? 1.0 : 0.0; g.w -= 16.0 * s.guess; s.open = floor(g.w + 0.002) / 15.0; s.refl = saturate(frac(g.w + 0.002)); s.p = CamP.xyz + viewRay(uv) * g.z; return s; }
]==]

-- The game's picture. No bindings: with any, Wave puts them in t0 instead.
HLSL.copy = [==[
Texture2D GamePicture : register(t0);
float4 effect(float2 uv){ uint w, h; GamePicture.GetDimensions(w, h); return float4(GamePicture.Load(int3(uv * float2(w, h), 0)).rgb, 1.0); }
]==]
HLSL.probe = [==[
Texture2D GamePicture : register(t0);
float4 effect(float2 uv){ uint w, h; GamePicture.GetDimensions(w, h); return float4(w, h, dot(GamePicture.Load(int3(uv * float2(w, h), 0)).rgb, 0.3333), 1.0); }
]==]
-- Hits is a map of world directions around the camera (octahedral, straight down at the rim), not of the screen: turning the
-- camera neither loses nor moves a sample. xyz = the point hit; w = 0 for "not looked yet" or
-- 1 + hit + 2 open sky + 4 in the tree + 8 reflectivity (4 bits) + 128 and 32768 normal (8 bits each).
-- Wave's own camera against ours, for the log: are the rays and the picture from the same frame?
HLSL.sync = "float4 effect(float2 uv){ return float4(CameraPosition - CamP.xyz, dot(abs(CameraPosition), 1.0) > 0.01 ? 1.0 : 0.0); }"
HLSL.grid = [==[
float4 cellAt(int2 c, out float open, out float inTree, out float refl, out float3 n){ int N = (int)Grid.x;
	if (c.x < 0 || c.x >= N) c = int2(c.x < 0 ? -1 - c.x : 2 * N - 1 - c.x, N - 1 - c.y);
	if (c.y < 0 || c.y >= N) c = int2(N - 1 - c.x, c.y < 0 ? -1 - c.y : 2 * N - 1 - c.y);
	c = clamp(c, 0, N - 1); float4 a = Hits[(uint)(c.y * N + c.x)]; uint v = (uint)max(a.w, 0.0); open = 0.0; inTree = 0.0; refl = 0.0; n = 0.0;
	if (v == 0u){ a.w = -1.0; return a; } v -= 1u; a.w = (float)(v & 1u); open = (float)((v >> 1) & 1u); inTree = (float)((v >> 2) & 1u); refl = (float)((v >> 3) & 15u) / 15.0;
	n = octDec(float2((v >> 7) & 255u, (v >> 15) & 255u) / 255.0 * 2.0 - 1.0); return a; }
float2 cellOf(float3 d){ return (octEnc(d.xzy) * 0.5 + 0.5) * Grid.x; }
]==]
-- What the nine samples around a map cell agree on, worked out once per cell instead of once per pixel.
-- x = open to the sky, y = all looked at, z = something was hit, w = something the tree does not know.
HLSL.cells = [==[
float4 effect(float2 uv){ int2 mid = (int2)floor(uv * Grid.x); float op, it, rf; float3 no; float open = 0.0, ow = 0.0; float3 say = float3(1, 0, 0);
	[loop] for (uint j = 0; j < 9; j++){ int2 o = int2(j % 3u, j / 3u) - 1; float4 a = cellAt(mid + o, op, it, rf, no); if (a.w < 0.0){ say.x = 0.0; continue; }
		if (a.w > 0.5){ float w = exp(-dot(o, o) * 0.9); open += op * w; ow += w; say.y = 1.0; if (it < 0.5) say.z = 1.0; } }
	return float4(ow > 0.0 ? open / ow : 1.0, say); }
]==]
-- Per map cell: how far away the sample for this direction is stored. Only drawn while running.
HLSL.follow = [==[
// A sample keeps the cell it was taken in, but running moves where its point is seen. Follow it: the error at one cell says where to look
// next. Several starts along the way we came, because something near may now cover what the first cell saw. The nearest match wins.
int2 follow(float3 d, float3 ro, float2 cell){ int2 best = (int2)floor(cell); float3 step0 = ro - OldP.xyz; float pace = length(step0); if (pace > 25.0) pace = 0.0;
	float bd = 1e9, op, it, rf; float3 no; const float REACH[5] = { 0.0, 0.12, 0.3, 0.7, 1.6 };
	[loop] for (int k = 0; k < 5; k++){ int2 c = (int2)floor(cellOf(normalize(d + step0 / max(pace, 1e-3) * REACH[k] * min(pace * 0.6, 1.0))));
		[loop] for (int i = 0; i < 4; i++){ float4 a = cellAt(c, op, it, rf, no); if (a.w < 0.0) break; float3 to = a.xyz - ro; float dist = length(to); float2 e = cellOf(to / max(dist, 1e-3)) - cell;
			if (dot(e, e) < 0.8){ if (a.w < 0.5) dist = FAR; if (dist < bd){ bd = dist; best = c; } break; }
			if (dot(e, e) > Grid.x * Grid.x * 0.06) break; int2 next = c - (int2)round(e); if (all(next == c)) break; c = next; } }
	return best; }
float4 effect(float2 uv){ int2 c = (int2)floor(uv * Grid.x); float2 oct = (c + 0.5) / Grid.x * 2.0 - 1.0; return float4(follow(octDec(oct).xzy, CamP.xyz, c + 0.5) - c, 0.0, 0.0); }
]==]
HLSL.gbuffer = [==[
float4 effect(float2 uv){
	float3 d = viewRay(uv), ro = CamP.xyz; Hit h; bool box = traceScene(ro, d, FAR * 0.8, false, false, h);
	float2 cell = cellOf(d); int2 mid = (int2)floor(cell); if (Grid.y > 0.12){ int2 gone = (int2)round(Shift.Load(int3(clamp(mid, 0, (int)Grid.x - 1), 0)).xy); mid += gone; cell += (float2)gone; } float tight = Grid.x * Grid.x / 12.566;
	float op, it, rf; float3 no; float4 near9 = Cells.Load(int3(clamp(mid, 0, (int)Grid.x - 1), 0));
	bool known = box ? (h.exact > 0.5 && near9.w < 0.5) : (near9.y > 0.5 && near9.w < 0.5); // a miss is sky when the tree knows everything around it
	if (known && !box) return float4(octEnc(-d), FAR, 0.0);
	float bw = -1.0, bt = FAR, br = 0.0, open = 0.0, ow = 0.0; float3 bn = -d; bool bsky = true;
	if (known){ ow = 1.0; open = Cells.SampleLevel(CellsSampler, cell / Grid.x, 0).x; }
	else { float3 here = Scene.SampleLevel(SceneSampler, uv, 0).rgb;
	[loop] for (int y = -1; y <= 1; y++) [loop] for (int x = -1; x <= 1; x++){
		float4 a = cellAt(mid + int2(x, y), op, it, rf, no); if (a.w < 0.0) continue;
		float3 to = a.xyz - ro; float hd = length(to); float3 off = to / max(hd, 1e-3) - d; float w = exp(-dot(off, off) * tight * 0.9);
		float3 at = project(a.xyz); if (at.z > 0.0 && all(at.xy > 0.0) && all(at.xy < 1.0)) w *= exp(-dot(abs(Scene.SampleLevel(SceneSampler, at.xy, 0).rgb - here), 1.0) * 7.0) + 0.002; else w *= 0.05;
		if (a.w < 0.5){ if (w > bw){ bw = w; bsky = true; bt = FAR; bn = -d; br = 0.0; } continue; }
		float dn = dot(d, no); float t = abs(dn) > 0.02 ? dot(to, no) / dn : hd;
		if (t < hd * 0.45 || t > hd * 2.2){ w *= 0.05; t = hd; }
		open += op * w; ow += w; if (it > 0.5) continue; // the tree knows this part exactly, so a miss there is a real miss
		if (w > bw){ bw = w; bsky = false; bt = t; bn = dn > 0.0 ? -no : no; br = rf; } }
	if (bw < 0.0 && !box){ Hit u; if (traceScene(ro, d, FAR * 0.8, false, true, u)){ h = u; box = true; } } } // not looked there yet: the rough box beats empty sky
	bool useBox = box && !(bt < h.t * 0.97 - 0.3 && bw > 0.12 && !bsky);
	if (!useBox && bsky) return float4(octEnc(-d), FAR, 16.0);
	float3 n = useBox ? h.n : bn; float t2 = useBox ? h.t : bt; float refl = useBox ? h.refl : br; float o = ow > 1e-4 ? saturate(open / ow) : 1.0;
	if (useBox && Wx.w > 0.5){ Hit u; if (traceScene(ro + d * t2 + n * 0.06, float3(0.02, 1.0, 0.03), 220.0, true, false, u)) o = 0.0; else o = max(o, 0.75); }
	return float4(octEnc(n), min(t2, FAR * 0.89), floor(o * 15.0 + 0.5) + min(refl, 0.95) + (useBox && h.exact > 0.5 ? 0.0 : 16.0)); }
]==]
-- Reads the game's own picture, so every game gets its own exposure and sky. Four pixels: [mean and mean square of log2 brightness,
-- share of ground, colourfulness] [sky above, share] [sky at the horizon, share] [share too dark, share too bright, how busy the textures are, 1 = written]. The script reads them back.
HLSL.meter = [==[
float4 effect(float2 uv){ uint which = (uint)(uv.x * 4.0); float4 sum = 0.0; float n = 0.0;
	[loop] for (uint i = 0; i < 384; i++){ float2 at = float2((i % 24u + 0.5) / 24.0, (i / 24u + 0.5) / 16.0); float3 c = toLin(Scene.SampleLevel(SceneSampler, at, 0).rgb); bool sky = GBuf.SampleLevel(GBufSampler, at, 0).z >= FAR * 0.88;
		if (which == 3){ if (sky) continue; float y = luma(c), b = luma(Scene.SampleLevel(SceneSampler, at + 2.0 / Rt.xy, 0).rgb); sum += float4(y < 0.0025, y > 0.80, min(abs(luma(toSrgb(c)) - b), 0.25), 0.0); n += 1.0; }
		else if (which == 0){ if (sky) continue; float l = log2(luma(c) + 0.002), m = max(c.r, max(c.g, c.b)); sum += float4(l, l * l, 0.0, (m - min(c.r, min(c.g, c.b))) / (m + 0.02)); n += 1.0; }
		else { float3 d = viewRay(at); if (!sky || dot(d, SunD.xyz) > 0.95 || (which == 1 ? d.y < 0.30 : abs(d.y - 0.08) > 0.14)) continue; sum.rgb += c; n += 1.0; } }
	sum /= max(n, 1.0); if (which == 3) sum.a = 1.0; else if (which == 0) sum.b = n / 384.0; else sum.a = n / 384.0; return sum; }
]==]
-- Meshes, terrain and thin things have guessed edges, and a guess changes from frame to frame. x = share of sky around a pixel, y = how much
-- of the surroundings lies on the same surface; both follow the surface and settle over time. Every effect fades with them instead of blinking.
HLSL.mask = [==[
float4 effect(float2 uv){ Surf s = loadSurf(uv); float2 e = 1.06 / (Grid.x * CamP.w) * float2(1.0 / CamR.w, 1.0); float2 sum = float2(s.sky, 1.0); float n = 1.0;
	[loop] for (int i = 0; i < 12; i++){ float2 at = uv + float2(cos(i * 2.39996), sin(i * 2.39996)) * sqrt((i + 0.5) / 12.0) * e; if (any(at < 0.0) || any(at > 1.0)) continue; Surf q = loadSurf(at); n += 1.0; sum.x += q.sky;
		if (s.sky > 0.5 || q.sky > 0.5) sum.y += s.sky * q.sky; else sum.y += smoothstep(0.6, 0.9, dot(s.n, q.n)) * exp(-max(abs(dot(q.p - s.p, s.n)) - 0.1 - s.dist * 0.008, 0.0) / (0.1 + s.dist * 0.01)); }
	float2 now = sum / n;
]==]
HLSL.maskend = "return float4(now, 0, 1); }"
HLSL.maskold = [==[
	if (Dyn.x > 0.5) return float4(now, 0, 1);
	float3 v = s.p - OldP.xyz; float z = dot(v, OldF.xyz); if (z < 0.05) return float4(now, 0, 1);
	float2 at = float2(0.5 + 0.5 * dot(v, OldR.xyz) / (z * OldP.w * OldR.w), 0.5 - 0.5 * dot(v, OldU.xyz) / (z * OldP.w)); if (any(at < 0.0) || any(at > 1.0)) return float4(now, 0, 1);
	float2 old = Past.SampleLevel(PastSampler, at, 0).xy; float2 k = 1.0 - pow(float2(0.90, now.y < old.y ? 0.80 : 0.94), Grid.z); return float4(saturate(lerp(old, now, k)), 0, 1); } // doubt comes quickly, trust slowly
]==]
HLSL.trust = "float trust(float2 uv, Surf s){ return s.guess < 0.5 ? 1.0 : smoothstep(0.40, 0.88, Mask.SampleLevel(MaskSampler, uv, 0).y); }"
HLSL.light = [==[
float4 effect(float2 uv){
	Surf s = loadSurf(uv); if (s.sky > 0.5 || s.dist > 700.0) return float4(0, 0, 0, 1);
	float2 px = uv * Rt.zw; float3 up = abs(s.n.y) < 0.95 ? float3(0, 1, 0) : float3(1, 0, 0); float3 tx = normalize(cross(up, s.n)), ty = cross(s.n, tx);
	float3 o = s.p + s.n * (0.04 + s.dist * 0.0015); float3 sum = 0.0; float occ = 0.0; int rays = clamp((int)Dyn.y, 1, 4); float reach = 9.0 + s.dist * 0.05;
	[loop] for (int i = 0; i < rays; i++){
		float2 r = frac(h22(floor(px) + 17.0 * i) + float2(0.75487766, 0.56984029) * (Dyn.w + i * 7.0)); float a = r.x * 2.0 * PI, q = sqrt(r.y);
		float3 d = normalize(tx * (cos(a) * q) + ty * (sin(a) * q) + s.n * sqrt(max(0.0, 1.0 - r.y))); Hit h;
		if (!traceScene(o, d, 70.0, false, true, h)) continue;
		float near = saturate(1.0 - h.t / reach); occ += near * near * (h.exact > 0.5 || h.t < 0.0 ? 1.0 : 0.35);
		float3 p = o + d * h.t; float3 at = project(p); float3 rad;
		if (h.glow < 0.5 && at.z > 0.0 && all(at.xy > 0.01) && all(at.xy < 0.99) && abs(loadSurf(at.xy).dist - length(p - CamP.xyz)) < 0.6 + 0.03 * at.z) rad = toLin(Scene.SampleLevel(SceneSampler, at.xy, 0).rgb);
		else rad = shadeHit(h, p);
		sum += rad * min(1.0, 1.8 / max(rad.r, max(rad.g, max(rad.b, 1e-3)))) * saturate(1.15 - h.t / 70.0); } // one very bright hit must not become a blotch
	sum /= rays; occ /= rays; float sh = 0.0; float nl = saturate(dot(s.n, SunD.xyz));
	if (nl * SunD.w > 0.03){ float2 r = frac(h22(floor(px) + 91.0) + float2(0.75487766, 0.56984029) * Dyn.w) * 2.0 - 1.0; Hit h;
		if (traceScene(o, normalize(SunD.xyz + (tx * r.x + ty * r.y) * 0.035), 14.0, false, false, h)) sh = saturate(1.0 - h.t / 14.0) * 0.45 * SunD.w; }
	return lerp(float4(0, 0, 0, 1), min(max(float4(sum, saturate(1.0 - occ) * (1.0 - sh)), 0.0), 16.0), trust(uv, s)); }
]==]
HLSL.history = [==[
float4 effect(float2 uv){
	float4 now = Light.SampleLevel(LightSampler, uv, 0), lo = now, hi = now, mean = now * 0.0; float2 e = 1.0 / Rt.zw;
	[unroll] for (int y = -1; y <= 1; y++) [unroll] for (int x = -1; x <= 1; x++){ float4 v = Light.SampleLevel(LightSampler, uv + float2(x, y) * e * 1.5, 0); mean += v / 9.0; lo = min(lo, v); hi = max(hi, v); }
	Surf s = loadSurf(uv); if (s.sky > 0.5) return now; if (Dyn.x > 0.5) return mean;
	float3 v = s.p - OldP.xyz; float z = dot(v, OldF.xyz); if (z < 0.05) return mean;
	float2 at = float2(0.5 + 0.5 * dot(v, OldR.xyz) / (z * OldP.w * OldR.w), 0.5 - 0.5 * dot(v, OldU.xyz) / (z * OldP.w));
	if (any(at < 0.0) || any(at > 1.0)) return mean;
	float4 span = (hi - lo) * 0.35 + 0.02; float4 old = clamp(Past.SampleLevel(PastSampler, at, 0), lo - span, hi + span);
	float moved = saturate(length((at - uv) * Rt.zw) * 0.06); return min(max(lerp(old, now, 1.0 - pow(1.0 - lerp(0.05, 0.13, moved), Grid.z)), 0.0), 16.0); }
]==]
HLSL.keep = "float4 effect(float2 uv){ return Light.SampleLevel(LightSampler, uv, 0); }"
HLSL.blur = [==[
float4 effect(float2 uv){
	Surf s = loadSurf(uv); if (s.sky > 0.5) return float4(0, 0, 0, 1);
	float2 e = Step.x / Rt.zw; float4 sum = 0.0; float w = 0.0; const float k[2] = { 0.40, 0.30 };
	[loop] for (int y = -1; y <= 1; y++) [loop] for (int x = -1; x <= 1; x++){
		float2 at = uv + float2(x, y) * e; if (any(at < 0.0) || any(at > 1.0)) continue; Surf q = loadSurf(at); if (q.sky > 0.5) continue;
		float a = k[abs(x)] * k[abs(y)] * pow(saturate(dot(s.n, q.n)), 24.0) * exp(-abs(dot(q.p - s.p, s.n)) / (0.06 + s.dist * 0.006));
		sum += Light.SampleLevel(LightSampler, at, 0) * a; w += a; }
	float4 mid = Light.SampleLevel(LightSampler, uv, 0); if (w > 1e-4) sum /= w; else sum = mid; if (Step.x > 4.0) sum.a = mid.a; /* the widest step smooths light, not contact shadows */ return sum; }
]==]
-- Water: puddles sit where a slow noise is low, and only on flat ground the sky can reach.
HLSL.wet = [==[
float puddle(float3 p, float3 n, float open){ float flat0 = smoothstep(0.93, 0.995, n.y) * open; if (flat0 < 0.004) return 0.0; float f = fbm(p.xz * 0.055) * 0.7 + fbm(p.xz * 0.21 + 9.0) * 0.3;
	return flat0 * smoothstep(0.66 - 0.36 * Wx.z, 0.60 - 0.36 * Wx.z, f) * saturate(Wx.z * 2.0); }
// Slope of three waves that cross; far away they flatten, or the water would sparkle.
float2 waves(float2 p, float t){ float2 g = 0.0; const float4 W[3] = { float4(0.8, 0.6, 0.55, 1.1), float4(-0.45, 0.89, 1.25, 1.7), float4(0.97, -0.26, 2.6, 2.6) };
	p += (fbm(p * 0.12 + t * 0.05) - 0.5) * 5.0; [loop] for (int i = 0; i < 3; i++) g += W[i].xy * cos(dot(p, W[i].xy) * W[i].z + t * W[i].w) * (0.5 - 0.12 * i); return g; }
float2 ripples(float2 p, float t){ float2 sum = 0.0;
	[loop] for (int k = 0; k < 2; k++){ float2 q = p * (1.1 + k * 0.7) + k * 13.7; float2 c = floor(q);
		[loop] for (int y = -1; y <= 1; y++) [loop] for (int x = -1; x <= 1; x++){ float2 g = c + float2(x, y); float2 r = h22(g + k * 31.0); float life = frac(t * (0.9 + r.x * 0.5) + r.y);
			float2 v = q - g - 0.2 - 0.6 * h22(g + floor(t * (0.9 + r.x * 0.5) + r.y) * 7.3); float d = length(v); float ring = d - life * 1.1;
			sum += v / max(d, 1e-3) * sin(ring * 26.0) * exp(-ring * ring * 60.0) * (1.0 - life) * (1.0 - life); } }
	return sum; }
]==]
HLSL.reflect = [==[
float4 effect(float2 uv){
	Surf s = loadSurf(uv); if (s.sky > 0.5 || s.dist > 450.0) return 0.0;
	float3 v = viewRay(uv), n = s.n; float pud = Wx.z > 0.02 ? puddle(s.p, s.n, s.open) : 0.0; float damp = Wx.z * s.open * 0.10 * saturate(n.y + 0.3);
	float fade = saturate(1.0 - s.dist / 60.0);
	if (pud > 0.01 && Wx.x > 0.01){ float2 r = ripples(s.p.xz, CamF.w) * 0.10 * Wx.x * fade; n = normalize(n + float3(r.x, 0.0, r.y)); }
	if (abs(s.refl - 0.6) < 0.03 && s.n.y > 0.97){ float2 g = waves(s.p.xz, CamF.w) * 0.075 * saturate(1.2 - s.dist / 220.0); n = normalize(n + float3(g.x, 0.0, g.y)); }
	float cosv = saturate(-dot(v, n)), f5 = pow(1.0 - cosv, 5.0); float base = max(s.refl, damp); float amount = max(base * 0.50 + saturate(base * 6.0) * saturate(base * 2.5 + 0.1) * 0.65 * f5, pud * lerp(0.24, 0.94, f5));
	amount *= saturate(1.5 - s.dist / 300.0) * trust(uv, s); if (amount < 0.012) return 0.0;
	float3 d = reflect(v, n); if (dot(d, s.n) < 0.02) d = normalize(d + s.n * (0.04 - dot(d, s.n)));
	float rough = (1.0 - pud) * 0.045 * saturate(1.0 - s.refl); if (rough > 0.001) d = normalize(d + (float3(h22(uv * Rt.zw), h12(uv * Rt.zw + 5.0)) - 0.5) * rough);
	float3 o = s.p + s.n * (0.05 + s.dist * 0.002); Hit h; bool box = traceScene(o, d, 400.0, false, true, h); float tmax = box ? h.t : 260.0; float3 col = 0.0, seen0 = 0.0; float found = 0.0;
	// Screen rays find what is not a box: characters, meshes, terrain.
	int steps = clamp((int)Dyn.z, 4, 64); float t = 0.6 + ign(uv * Rt.zw) * 0.6, last = 0.0;
	[loop] for (int i = 0; i < steps && t < tmax; i++){
		float3 p = o + d * t; float3 at = project(p); if (at.z < 0.1 || any(at.xy < 0.0) || any(at.xy > 1.0)) break;
		float here = length(p - CamP.xyz), there = loadSurf(at.xy).dist;
		if (there < here - 0.05 && there > here - max(1.2, (t - last) * 1.5)){ seen0 = toLin(Scene.SampleLevel(SceneSampler, at.xy, 0).rgb); float2 rim = smoothstep(0.0, 0.10, at.xy) * smoothstep(0.0, 0.10, 1.0 - at.xy); found = rim.x * rim.y; break; }
		last = t; t *= 1.0 + 4.2 / steps; t += 0.12; }
	if (found < 0.999){
		if (box){ float3 p = o + d * h.t, at = project(p); bool seen = at.z > 0.1 && all(at.xy > 0.0) && all(at.xy < 1.0) && dot(h.n, v) < 0.25;
			if (seen) seen = abs(loadSurf(at.xy).dist - length(p - CamP.xyz)) < 0.5 + 0.02 * at.z;
			col = seen ? toLin(Scene.SampleLevel(SceneSampler, at.xy, 0).rgb) : shadeHit(h, p);
			col = lerp(col, SkyH.rgb, 1.0 - exp(-h.t * Fog.x)); }
		else { float3 at = project(CamP.xyz + d * 3000.0); bool seen = at.z > 0.0 && all(at.xy > 0.0) && all(at.xy < 1.0) && loadSurf(at.xy).sky > 0.5; float3 sky = skyColour(d);
			if (seen){ float2 edge = smoothstep(0.0, 0.08, at.xy) * smoothstep(0.0, 0.08, 1.0 - at.xy); sky = lerp(sky, toLin(Scene.SampleLevel(SceneSampler, at.xy, 0).rgb), edge.x * edge.y); }
			if (Wy2.z > 0.01) sky = lerp(sky, clouds(float3(d.x, abs(d.y), d.z)), Wy2.z);
			col = sky; } }
	col = lerp(col, seen0, found); // what leaves the picture fades out, it does not blink
	return float4(min(max(col, 0.0), 6.0), saturate(amount)); }
]==]
-- Rough surfaces get a rough reflection: neighbours on the same surface are averaged. Mirrors and puddles stay sharp.
HLSL.reflsoft = [==[
float4 effect(float2 uv){ float4 here = Light.SampleLevel(LightSampler, uv, 0); if (here.a < 0.01) return here; Surf s = loadSurf(uv); float pud = Wx.z > 0.02 ? puddle(s.p, s.n, s.open) : 0.0;
	float wide = (1.0 - pud) * saturate(1.15 - s.refl * 1.6); if (wide < 0.05) return here; float2 e = (0.8 + 1.4 * wide) / Rt.zw; float3 sum = here.rgb * here.a; float a = here.a, w = 1.0;
	[loop] for (int i = 0; i < 12; i++){ float2 at = uv + float2(cos(i * 2.39996), sin(i * 2.39996)) * sqrt((i + 0.5) / 3.0) * e; if (any(at < 0.0) || any(at > 1.0)) continue; Surf q = loadSurf(at);
		if (q.sky > 0.5) continue; float k = pow(saturate(dot(s.n, q.n)), 24.0) * exp(-abs(dot(q.p - s.p, s.n)) / (0.06 + s.dist * 0.006)); float4 c = Light.SampleLevel(LightSampler, at, 0); c.rgb = min(c.rgb, 2.5); sum += c.rgb * c.a * k; a += c.a * k; w += k; }
	return float4(sum / max(a, 1e-4), a / w); }
]==]
HLSL.shafts = [==[
float4 effect(float2 uv){
	Surf s = loadSurf(uv); float3 d = viewRay(uv); float far0 = min(s.dist, 320.0); int steps = clamp((int)Fog.w, 4, 32); float dt = far0 / steps;
	uint2 q = (uint2)(uv * floor(Rt.xy * 0.25)) & 3u; float jit = (float)((q.x * 5u + q.y * 11u + (q.x ^ q.y) * 2u) & 15u) / 16.0 + 0.03; float mu = dot(d, SunD.xyz);
	float phase = 0.20 * (1.0 - 0.5776) / pow(max(1.0 + 0.5776 - 1.52 * mu, 1e-3), 1.5) + 0.05 * saturate(Fog.z * 2.5); float3 sum = 0.0; float tr = 1.0; Hit h;
	[loop] for (int i = 0; i < steps; i++){ float t = (i + jit) * dt; float3 p = CamP.xyz + d * t;
		float dens = Fog.x * lerp(1.0, exp(-max(p.y - Fog.y, 0.0) * 0.035) * 1.6, 0.7) * smoothstep(0.0, 170.0, t + 160.0 * saturate(Fog.z * 2.5)) + Fog.z * 0.0009; float vis = 0.0;
		if (SunD.w > 0.02) vis = traceScene(p, SunD.xyz, 220.0, true, false, h) ? 0.0 : 1.0;
		float3 li = SunC.rgb * SunD.w * vis * phase * (1.0 + Fog.z * 2.6) + lerp(SkyH.rgb, SkyT.rgb, 0.25) * 0.62 * saturate(Fog.z * 2.5);
		float a = exp(-dens * dt); sum += li * tr * (1.0 - a) * lerp(0.9, 1.6, saturate(Fog.z * 2.5)); tr *= a; }
	return min(max(float4(sum, tr), 0.0), 16.0); }
]==]
-- The beams start at one of sixteen depths per 4x4 pixels, the same every frame. This averages one such block.
HLSL.fogblur = [==[
float4 effect(float2 uv){ uint w, h; Beams.GetDimensions(w, h); int2 size = int2(w, h), p = (int2)(uv * size); float here = min(loadSurf(uv).dist, 320.0); float4 sum = 0.0; float k = 0.0;
	[loop] for (int y = -1; y <= 2; y++) [loop] for (int x = -1; x <= 2; x++){ int2 c = clamp(p + int2(x, y), 0, size - 1); float far0 = min(loadSurf((c + 0.5) / size).dist, 320.0);
		float a = exp(-abs(far0 - here) / (0.5 + here * 0.12)) + 0.0005; sum += Beams.Load(int3(c, 0)) * a; k += a; }
	return sum / k; }
]==]
-- Sun rays from the picture: bright sky near the sun, smeared away from it. What stands in front cuts them, whatever it is made of.
-- First 10 small steps, then 14 large ones that each cover what the small ones smoothed: 140 samples for 24, and no noise. x = light.
HLSL.rays = [==[
float seen(float2 at){ at = clamp(at, 0.002, 0.998); float2 q = (at - Sun2.xy) * float2(CamR.w, 1.0); float near = exp(-dot(q, q) * 14.0); if (near < 0.004) return 0.0;
	float y = luma(toLin(Scene.SampleLevel(SceneSampler, at, 0).rgb)); return near * Mask.SampleLevel(MaskSampler, at, 0).x * smoothstep(0.30, 1.0, y / max(luma(SkyH.rgb), 0.02)); }
float4 effect(float2 uv){ float2 to = (Sun2.xy - uv) / 14.0; float sum = 0.0; [loop] for (int i = 0; i < 10; i++) sum += seen(uv + to * (i / 10.0)); return float4(sum / 10.0, 0, 0, 1); }
]==]
HLSL.raysoft = [==[
float4 effect(float2 uv){ float2 to = Sun2.xy - uv; float sum = 0.0, w = 1.0, all0 = 0.0;
	[loop] for (int i = 0; i < 14; i++){ sum += Beams.SampleLevel(BeamsSampler, saturate(uv + to * (i / 14.0)), 0).x * w; all0 += w; w *= 0.96; }
	return float4(sum / all0 * exp(-length(to * float2(CamR.w, 1.0)) * 1.0), 0, 0, 1); }
]==]
-- Rain and snow stop under a roof. One answer per rain layer, small and smooth.
HLSL.roof = [==[
float4 effect(float2 uv){ float3 d = viewRay(uv); float hz = max(length(d.xz), 1e-3); float4 open = 1.0; const float R[4] = { 5.0, 11.0, 24.0, 52.0 }; Hit h;
	[loop] for (int i = 0; i < 4; i++) if (traceScene(CamP.xyz + d * (R[i] / hz), float3(0.02, 1.0, 0.03), 160.0, true, false, h)) open *= i == int4(0, 1, 2, 3) ? 0.0 : 1.0;
	return open; }
]==]
HLSL.fall = [==[
float rainLayer(float3 d, float dist, float r, float t, float k){ float hz = max(length(d.xz), 1e-3); if (dist * hz < r) return 0.0; float y = CamP.y + d.y / hz * r; float ang = atan2(d.x, d.z);
	float cols = floor(r * 9.0); float x = ang / (2.0 * PI) * cols + (y * Wy.w) * 0.9; float c = floor(x); float2 rnd = h22(float2(c, k * 17.0)); float v = y * 0.16 + t * (4.6 + rnd.x * 1.4) + rnd.y * 40.0; float cell = floor(v);
	float on = step(h12(float2(c, cell + k * 91.0)), Wx.x * 0.62); float s = frac(v); float w = abs(frac(x) - 0.5) * 2.0; float px = CamP.w * 2.0 / Rt.y * r; float thick = clamp(0.018 / (6.2832 * r / cols), 0.02, 0.5) + px / (6.2832 * r / cols);
	return on * smoothstep(thick, 0.0, w) * smoothstep(0.0, 0.12, s) * smoothstep(0.62, 0.2, s) * smoothstep(0.86, 0.45, abs(d.y)); }
float snowLayer(float3 d, float dist, float r, float t, float k){ float hz = max(length(d.xz), 1e-3); if (dist * hz < r) return 0.0; float y = CamP.y + d.y / hz * r; float ang = atan2(d.x, d.z); float n = floor(6.2832 * r / 1.15);
	float2 q = float2(ang / 6.2832 * n + sin(t * 0.5 + y * 0.35 + k) * 0.35 + t * Wy.w * 0.8, y / 1.15 + t * (1.5 + 0.25 * k)); q.y += h12(float2(floor(q.x), k + 5.0)) * 9.0; float2 c = floor(q); float2 h = h22(c + k * 47.0);
	float2 v = (frac(q) - 0.1 - 0.8 * h) * 1.15; float size = 0.035 + 0.05 * h.x; float px = CamP.w * 2.0 / Rt.y * r; return step(h12(c + k * 7.0), Wx.y * 0.75) * smoothstep(size + px, size * 0.25, length(v)) * smoothstep(0.9, 0.5, abs(d.y)) * saturate(size / (px * 1.5)); }
float4 effect(float2 uv){ Surf s = loadSurf(uv); float3 d = viewRay(uv); float t = CamF.w, a = 0.0, b = 0.0; float4 roof = Roof.SampleLevel(RoofSampler, uv, 0); const float R[4] = { 5.0, 11.0, 24.0, 52.0 };
	[loop] for (int i = 0; i < 4; i++){ if (roof[i] < 0.01) continue;
		[branch] if (Wx.x > 0.005) a += rainLayer(d, s.dist, R[i], t, i) * roof[i] * (0.20 - 0.025 * i);
		[branch] if (Wx.y > 0.005) b = max(b, snowLayer(d, s.dist, R[i], t, i) * roof[i] * (0.92 - 0.12 * i)); }
	return float4(a, b, 0, 1); }
]==]
HLSL.bright = [==[
float4 effect(float2 uv){ float2 e = 1.0 / Rt.xy; float3 sum = 0.0; float w = 0.0; uint gw, gh; GBuf.GetDimensions(gw, gh); float4 g0 = GBuf.Load(int3(uv * float2(gw, gh), 0)); float sky = g0.w > 15.99 ? Mask.SampleLevel(MaskSampler, uv, 0).x : (g0.z >= FAR * 0.9 ? 1.0 : 0.0);
	[unroll] for (int y = 0; y < 2; y++) [unroll] for (int x = 0; x < 2; x++){ float3 c = Scene.SampleLevel(SceneSampler, uv + (float2(x, y) * 2.0 - 1.0) * e, 0).rgb;
		c = toLin(c); float m = max(c.r, max(c.g, c.b)); m *= 1.0 + 0.45 * (m - min(c.r, min(c.g, c.b))) / (m + 0.05); /* coloured light before white walls */ c *= smoothstep(Blm.x, Blm.x + 0.5, m) * (1.0 + 1.8 * m) * Blm.y; c *= lerp(1.0, lerp(0.12, 1.0, smoothstep(0.94, 1.0, min(m, 1.0))), sky); /* a bright sky must not veil the ground */ float k = 1.0 / (1.0 + luma(c)); sum += c * k; w += k; }
	return float4(sum / w, 1.0); }
]==]
HLSL.down = [==[
float4 effect(float2 uv){ float2 e = Step.yz; float3 c = Glow.SampleLevel(GlowSampler, uv, 0).rgb * 4.0;
	c += Glow.SampleLevel(GlowSampler, uv + e * float2(-1, -1), 0).rgb + Glow.SampleLevel(GlowSampler, uv + e * float2(1, -1), 0).rgb + Glow.SampleLevel(GlowSampler, uv + e * float2(-1, 1), 0).rgb + Glow.SampleLevel(GlowSampler, uv + e, 0).rgb;
	c += 2.0 * (Glow.SampleLevel(GlowSampler, uv + e * float2(1.6, 0), 0).rgb + Glow.SampleLevel(GlowSampler, uv - e * float2(1.6, 0), 0).rgb + Glow.SampleLevel(GlowSampler, uv + e * float2(0, 1.6), 0).rgb + Glow.SampleLevel(GlowSampler, uv - e * float2(0, 1.6), 0).rgb);
	return float4(c / 16.0, 1.0); }
]==]
HLSL.soft = [==[
float4 soft(Texture2D t, SamplerState q, float2 uv){ uint w, h; t.GetDimensions(w, h); float2 e = 1.0 / float2(w, h);
	return (t.SampleLevel(q, uv + e * float2(-0.75, -0.75), 0) + t.SampleLevel(q, uv + e * float2(0.75, -0.75), 0) + t.SampleLevel(q, uv + e * float2(-0.75, 0.75), 0) + t.SampleLevel(q, uv + e * 0.75, 0)) * 0.25; }
]==]
-- Average brightness around each pixel, ground and sky apart (xy and zw), so the skyline gets no halo.
HLSL.tone = [==[
float4 effect(float2 uv){ float4 sum = 0.0; uint gw, gh; GBuf.GetDimensions(gw, gh);
	[loop] for (uint i = 0; i < 9; i++){ float2 at = saturate(uv + (float2(i % 3u, i / 3u) - 1.0) * 2.7 / Rt.xy); float l = log2(luma(toLin(Scene.SampleLevel(SceneSampler, at, 0).rgb)) + 0.002);
		sum += GBuf.Load(int3(min(at * float2(gw, gh), float2(gw, gh) - 1.0), 0)).z >= FAR * 0.88 ? float4(0, 0, l, 1) : float4(l, 1, 0, 0); }
	return sum / 9.0; }
]==]
HLSL.tonedown = [==[
float4 effect(float2 uv){ float4 sum = 0.0; float w = 0.0;
	[loop] for (int y = -2; y <= 2; y++) [loop] for (int x = -2; x <= 2; x++){ float k = exp(-(x * x + y * y) * 0.28); sum += Glow.SampleLevel(GlowSampler, uv + Step.yz * float2(x, y) * 1.5, 0) * k; w += k; }
	return sum / w; }
]==]
-- The glow sizes added up once, small, instead of sixteen reads for every pixel of the picture.
HLSL.bloom = [==[
float4 effect(float2 uv){ return float4(soft(Glow1, Glow1Sampler, uv).rgb * 0.40 + soft(Glow2, Glow2Sampler, uv).rgb * 0.34 + soft(Glow3, Glow3Sampler, uv).rgb * 0.30 + soft(Glow4, Glow4Sampler, uv).rgb * 0.26 + soft(Glow5, Glow5Sampler, uv).rgb * 0.22, 1.0); }
]==]
HLSL.tonemix = "float4 effect(float2 uv){ return soft(Tone2, Tone2Sampler, uv) * 0.45 + soft(Tone3, Tone3Sampler, uv) * 0.55; }"
HLSL.final = [==[
// Joint upsample: the four low resolution neighbours, kept only where they lie on the same surface.
void join(float2 uv, Surf s, out float4 lit, out float4 refl){ float2 at = uv * Rt.zw - 0.5, f = frac(at); int2 b = (int2)floor(at); float w = 0.0; lit = 0.0; refl = 0.0;
	[unroll] for (int y = 0; y < 2; y++) [unroll] for (int x = 0; x < 2; x++){ int2 c = clamp(b + int2(x, y), 0, (int2)Rt.zw - 1); Surf g = loadSurf((c + 0.5) / Rt.zw);
		float k = (x ? f.x : 1.0 - f.x) * (y ? f.y : 1.0 - f.y) * (exp(-abs(dot(g.p - s.p, s.n)) / (0.05 + s.dist * 0.006)) * pow(saturate(dot(g.n, s.n)), 8.0) + 0.0005); lit += Lit.Load(int3(c, 0)) * k; refl += Refl.Load(int3(c, 0)) * k; w += k; }
	lit /= max(w, 1e-5); refl /= max(w, 1e-5); }
// The same for the fog, which has no surface to match, only a distance.
float4 joinFog(float2 uv, Surf s){ uint fw, fh; Fogg.GetDimensions(fw, fh); float2 size = float2(fw, fh), at = uv * size - 0.5, f = frac(at); int2 b = (int2)floor(at); float4 sum = 0.0; float w = 0.0;
	[unroll] for (int y = 0; y < 2; y++) [unroll] for (int x = 0; x < 2; x++){ int2 c = clamp(b + int2(x, y), 0, (int2)size - 1); float far0 = min(loadSurf((c + 0.5) / size).dist, 320.0), here = min(s.dist, 320.0);
		float k = (x ? f.x : 1.0 - f.x) * (y ? f.y : 1.0 - f.y) * (exp(-abs(far0 - here) / (0.5 + here * 0.12)) + 0.0005); sum += Fogg.Load(int3(c, 0)) * k; w += k; }
	return sum / max(w, 1e-6); }
// Contrast adaptive sharpening after AMD FidelityFX CAS (five taps).
float3 sharp(float2 uv, float amount, out float2 slope){ float2 e = 1.0 / Rt.xy; float3 c = Scene.SampleLevel(SceneSampler, uv, 0).rgb; slope = 0.0; if (amount + Srf.x < 0.01) return c;
	float3 n = Scene.SampleLevel(SceneSampler, uv - float2(0, e.y), 0).rgb, u = Scene.SampleLevel(SceneSampler, uv + float2(0, e.y), 0).rgb, l = Scene.SampleLevel(SceneSampler, uv - float2(e.x, 0), 0).rgb, r = Scene.SampleLevel(SceneSampler, uv + float2(e.x, 0), 0).rgb;
	slope = float2(luma(r) - luma(l), luma(n) - luma(u)) / (luma(c) + 0.08); float mn = min(c.g, min(min(n.g, u.g), min(l.g, r.g))), mx = max(c.g, max(max(n.g, u.g), max(l.g, r.g))); float a = sqrt(saturate(min(mn, 1.0 - mx) / max(mx, 1e-3)));
	float w = -a * lerp(0.0, 0.2, amount); return saturate((c + (n + u + l + r) * w) / (1.0 + 4.0 * w)); }
float2 lens(float2 uv, float t, out float mask, out float shine){ mask = 0.0; shine = 0.0; float2 off = 0.0; float asp = CamR.w;
	[loop] for (int k = 0; k < 2; k++){ float2 g = float2(asp, 1.0) * (6.0 + k * 7.0); float2 q = uv * g; q.y -= k == 0 ? t * 0.10 : 0.0; float2 c = floor(q); float2 r = h22(c + k * 57.0);
		float life = frac(t * 0.07 * (1.0 + r.x) + r.y * 9.0); float size = (0.05 + 0.12 * r.x) * smoothstep(0.0, 0.08, life) * smoothstep(1.0, 0.5, life) * step(0.62, h12(c + 3.0 + k));
		float2 v = frac(q) - 0.3 - 0.4 * r; v.y *= 0.82; float d = length(v); if (size < 0.004 || d > size) continue; float q1 = d / size, m = smoothstep(1.0, 0.8, q1); off = -v / g * m * (1.0 + 2.2 * q1 * q1); mask = max(mask, m); shine += m * (0.55 * smoothstep(0.34, 0.0, length(v / size + float2(0.34, 0.40))) + 0.16 * smoothstep(0.45, 1.0, q1) * saturate(v.y / size + 0.2)); }
	return off; }
float splash(float2 p, float t){ float sum = 0.0;
	[unroll] for (int k = 0; k < 2; k++){ float2 q = p * (0.9 + 0.5 * k) + k * 5.3; float2 c = floor(q); float2 r = h22(c + k * 19.0); float x = t * (1.5 + r.x) + r.y * 7.0; float life = frac(x);
		float d = length(q - c - 0.25 - 0.5 * h22(c + floor(x) * 3.1)); float ring = (d - life * 0.22) * 34.0; sum += exp(-ring * ring) * (1.0 - life) * (1.0 - life) + smoothstep(0.05, 0.0, d) * step(life, 0.12); }
	return sum; }
float3 stars(float3 d, float t){ float3 q = d * 150.0, c = floor(q); float2 r = h22(c.xy + c.z * 37.7); float2 v = h22(c.yz + c.x * 11.3);
	float on = step(0.986, r.x), size = length(q - c - 0.3 - 0.4 * float3(v, r.y)); float px = 150.0 * CamP.w * 2.0 / Rt.y; float glint = 0.7 + 0.3 * sin(t * (1.0 + 4.0 * r.y) + r.y * 60.0);
	float band = exp(-pow(dot(d, normalize(float3(0.62, 0.35, -0.70))) * 3.6, 2.0)); float dust = fbm(d.xz / (d.y + 0.6) * 5.0);
	return on * smoothstep(0.10 + px, 0.0, size) * glint * (0.25 + 0.9 * v.x) * lerp(float3(0.75, 0.85, 1.2), float3(1.2, 0.95, 0.75), v.y) + band * dust * dust * float3(0.020, 0.024, 0.042); }
float4 effect(float2 uv0){
	float t = CamF.w; float3 original = Scene.SampleLevel(SceneSampler, uv0, 0).rgb; if (Mix.y > 0.5 && uv0.x < 0.5) return float4(uv0.x > 0.499 ? 1.0 : original, 1.0);
	float drop = 0.0, shine = 0.0; float2 uv = uv0; [branch] if (Wy.y > 0.01) uv += lens(uv0, t, drop, shine) * min(Wy.y * 1.5, 1.0); uv = clamp(uv, 0.0005, 0.9995);
	Surf s = loadSurf(uv); float3 d = viewRay(uv); float2 slope; float3 c = sharp(uv, Gr3.x * (1.0 - drop), slope);
	[branch] if (Gr3.w > 0.01){ float coc = saturate(abs(s.dist - Mix.z) / max(Mix.z, 4.0) - 0.35) * Gr3.w * 0.006; if (coc > 0.0004){ float3 sum = c; float w = 1.0;
		[loop] for (int i = 0; i < 24; i++){ float a = i * 2.39996323, r = sqrt((i + 0.5) / 24.0) * coc; float2 at = uv + float2(cos(a) / CamR.w, sin(a)) * r; float3 q = Scene.SampleLevel(SceneSampler, at, 0).rgb; float k = (loadSurf(at).dist > Mix.z * 0.7 ? 1.0 : 0.15) * (1.0 + 2.0 * pow(luma(q), 4.0)); sum += q * k; w += k; }
		c = sum / w; } }
	float3 lin = toLin(c); float here = log2(luma(lin) + 0.002); float m = max(lin.r, max(lin.g, lin.b)); lin /= max(1.0 - 0.8 * m, 0.2); // open up the highlights, closed again below
	float sk = s.guess > 0.5 ? smoothstep(0.1, 0.9, Mask.SampleLevel(MaskSampler, uv, 0).x) : s.sky, tr = trust(uv, s);
	float4 tone = soft(Tone, ToneSampler, uv);
	// At a skyline the picture decides, not the samples: is this pixel as bright as the sky here, or as the ground? For every pixel, or it blinks.
	[branch] if (min(tone.y, tone.w) > 0.02){ float a = tone.x / tone.y, b = tone.z / tone.w; float says = smoothstep(0.15, 0.85, (here - a) / (abs(b - a) < 0.01 ? 0.01 : b - a)); sk = lerp(sk, says, smoothstep(0.5, 1.6, abs(b - a)) * smoothstep(0.02, 0.25, min(tone.y, tone.w))); if (s.guess > 0.5) tr *= 1.0 - sk; }
	float around = lerp(tone.y < 0.02 ? here : tone.x / max(tone.y, 1e-3), tone.w < 0.02 ? here : tone.z / max(tone.w, 1e-3), sk);
	[branch] if (s.sky < 0.5){
		float hid = 0.0, l = luma(lin); float3 alb = lin / (l + Srf.z); alb /= max(1.0, max(alb.r, max(alb.g, alb.b)));
		float4 li = float4(0, 0, 0, 1), r = 0.0; if (Amt.x + Amt.y > 0.001) join(uv, s, li, r);
		if (Amt.x > 0.001){ float k = Amt.x * saturate(1.4 - s.dist / 500.0); lin = lin * lerp(1.0, li.a * li.a * 0.75 + li.a * 0.25, min(k, 1.0)) + alb * max(lerp(luma(li.rgb), li.rgb, 1.45), 0.0) * 0.85 * k; }
		// The picture's own texture as relief, and the sun's shine on it. Both fade out with distance.
		float lift = Srf.x * tr * saturate(1.3 - s.dist / 90.0); float2 bend = clamp(slope, -0.5, 0.5) * lift; float3 bump = normalize(s.n + (CamR.xyz * -bend.x + CamU.xyz * -bend.y) * 0.8);
		float nl = saturate(dot(s.n, SunD.xyz)), lit0 = SunD.w * smoothstep(0.04, 0.30, l); lin *= 1.0 + clamp(dot(bump - s.n, SunD.xyz) * 0.9 * lit0 * step(0.02, nl), -0.25, 0.35);
		[branch] if (Srf.y * lit0 * nl > 0.004){ float gloss = lerp(14.0, s.guess > 0.5 ? 40.0 : 260.0, saturate(s.refl * 2.4)); float3 half0 = normalize(SunD.xyz - d); float f = 0.04 + 0.5 * s.refl + 0.6 * pow(1.0 - saturate(dot(half0, -d)), 5.0);
			lin += SunC.rgb * min(pow(saturate(dot(bump, half0)), gloss) * (gloss + 8.0) / 25.0 * f * nl * lit0 * Srf.y, 3.0) * tr * tr; }
		[branch] if (Wx.z > 0.01 && Wy.z > 0.5){ float up = saturate(s.n.y * 0.7 + 0.5) * s.open; float pud = saturate(r.a * 2.5); float k = Wx.z * up; float g = luma(lin); lin = max(lerp(g, lin, 1.0 + 0.22 * k), 0.0) * (1.0 - 0.36 * k) * (1.0 - 0.22 * pud); }
		[branch] if (Wx.x > 0.01 && Wy.z > 0.5 && s.n.y > 0.8 && s.dist < 60.0) lin += splash(s.p.xz, t) * s.open * Wx.x * saturate(1.3 - s.dist / 46.0) * (SkyH.rgb * 0.55 + 0.012);
		[branch] if (Wy.x > 0.004){ float cover = Wy.x * s.open * smoothstep(0.52, 0.80, s.n.y + (fbm(s.p.xz * 0.45) - 0.5) * 0.35); cover *= smoothstep(1.05 - 1.2 * Wy.x, 1.25 - 1.1 * Wy.x, fbm(s.p.xz * 0.16 + 4.0) + 0.45);
		if (cover > 0.01){ float g = luma(lin); float lit = saturate(g / (g + 0.10)); float sparkle = pow(h12(floor(s.p.xz * 26.0) + floor(d.xz * 40.0)), 90.0) * saturate(1.0 - s.dist / 40.0); float grainy = 0.94 + 0.12 * fbm(s.p.xz * 3.1);
			float3 white = lerp(SkyH.rgb * 0.75, SkyH.rgb * 1.25 + SunC.rgb * SunD.w * 0.6, lit) * grainy; lin = lerp(lin, white * float3(0.97, 0.99, 1.03) * (0.5 + 0.9 * lit) + sparkle * SunD.w, cover * 0.94); hid = cover; } }
		if (Amt.y > 0.001){ float a = saturate(r.a * Amt.y) * (1.0 - hid); lin = lerp(lin, r.rgb * 0.92, a); } }
	else [branch] if (SunC.w > 0.01 && d.y > 0.0) lin += stars(d, t) * SunC.w * smoothstep(0.0, 0.25, d.y) * saturate(1.0 - luma(lin) * 8.0);
	// Local exposure: dark places open up, bright ones keep their colour, texture stands out against its surroundings.
	float toGoal = Ada.y - around; lin *= exp2(clamp(toGoal * Ada.w * (toGoal > 0.0 ? 1.0 : 0.45) * lerp(1.0, 0.3, sk) + clamp(here - around, -2.0, 2.0) * Ada.z, -1.0, 1.2));
	// Sunlight against shade: what stands out bright gets the sun's colour, what lies in shade stays a little cooler.
	{ float sunny = smoothstep(-0.2, 1.3, here - around); float k = Srf.w * (1.0 - sk); lin *= 1.0 + k * lerp(float3(-0.03, 0.0, 0.05), SunC.rgb, sunny); }
	[branch] if (s.sky > 0.5 && Wy2.z > 0.01) lin = lerp(lin, clouds(d), Wy2.z * smoothstep(-0.12, 0.02, d.y));
	float4 v = float4(0, 0, 0, 1); [branch] if (Amt.z > 0.5){ [branch] if (Fog.z > 0.02) v = joinFog(uv, s); else v = Fogg.SampleLevel(FoggSampler, uv, 0); } /* thin haze has no edges to protect */ float keepSky = lerp(v.a, lerp(1.0, v.a, 0.75), sk); keepSky = lerp(1.0, keepSky, saturate(Fog.z * 5.0)); /* clear air takes no light away, or the distance turns grey */ lin = lin * keepSky + v.rgb * lerp(1.0, lerp(0.12, 1.0, saturate(Wy2.z * 2.0)), sk);
	float3 glow = Bloom.SampleLevel(BloomSampler, uv, 0).rgb; lin += glow * Gr2.w * 0.72;
	[branch] if (Sun2.w > 0.001) lin += lerp(luma(SunC.rgb), SunC.rgb, 0.7) * Sun2.w * Rays.SampleLevel(RaysSampler, uv, 0).x;
	if (Sun2.z > 0.001){ float2 q = (uv - Sun2.xy) * float2(CamR.w, 1.0); float r = length(q); float3 fl = SunC.rgb * (0.26 * exp(-r * 6.0) + 0.05 * exp(-abs(q.y) * 90.0) * exp(-abs(q.x) * 2.2)); float2 g = uv - 0.5, k2 = (0.5 - Sun2.xy);
		[unroll] for (int i = 0; i < 3; i++){ float2 z = (g - k2 * (0.35 + i * 0.42)) * float2(CamR.w, 1.0); float rr = 0.018 + 0.016 * i; fl += SunC.rgb * float3(0.6 + 0.2 * i, 0.8, 1.1 - 0.2 * i) * smoothstep(rr, rr * 0.6, length(z)) * 0.022; }
		lin += fl * Sun2.z; }
	[branch] if (Wx.x + Wx.y > 0.005){ float2 ab = Fall.SampleLevel(FallSampler, uv, 0).xy; float3 air = SkyH.rgb * 0.8 + SunC.rgb * SunD.w * 0.16 + 0.05; lin = lerp(lin, air * 1.25, saturate(ab.x)); lin = lerp(lin, air * 0.9 + 0.55, saturate(ab.y)); }
	lin += shine * Wy.y * (SkyH.rgb + 0.08);
	lin = lerp(luma(lin), lin, 1.0 - 0.24 * Wy2.z); // overcast light has less colour
	lin *= 1.0 - Wy2.y * lerp(0.75, 1.0, sk); lin += lin * Wy2.x * 2.6 + Wy2.x * float3(0.03, 0.035, 0.05);
	float air = lerp(1.0, 0.35, sk); lin *= exp2(Gr0.x) * float3(1.0 + 0.22 * Gr0.w * air, 1.0 + 0.02 * Gr0.w * air, 1.0 - 0.24 * Gr0.w * air); // a warm look must not turn a blue sky green
	m = max(lin.r, max(lin.g, lin.b)); lin /= 1.0 + 0.8 * m; // exact inverse of the step above
	float3 g = toSrgb(lin); g = saturate(g + Gr1.w * (1.0 - g)); /* S curve through this game's own middle. Bent per channel it turns blue skies green, so part of it only scales brightness. */ { float p = Ada.x, q = max(1.0 + (Gr0.y - 1.0) * 1.5, 0.3), k = pow(p / (1.0 - p), q - 1.0); float4 v0 = float4(g, luma(g)); float4 up = pow(max(v0, 1e-4), q), dn = pow(max(1.0 - v0, 0.0), q); up = up / (up + dn * k);
		float3 same = g * (up.w / max(v0.w, 1e-3)); same /= max(1.0, max(same.r, max(same.g, same.b))); g = lerp(up.rgb, same, lerp(0.35, 0.85, sk)); } float y = luma(g); float sat = max(g.r, max(g.g, g.b)) - min(g.r, min(g.g, g.b));
	g = lerp(y, g, Gr0.z * lerp(1.0, 0.88, sat * step(1.0, Gr0.z))); g *= lerp(1.0, lerp(Gr1.rgb, Gr2.rgb, smoothstep(0.05, 0.75, y)), air);
	float2 e = (uv0 - 0.5) * float2(1.0, 0.85); g *= 1.0 - Gr3.y * smoothstep(0.12, 0.62, dot(e, e) * 1.6);
	g += (h12(uv0 * Rt.xy + frac(t) * 311.0) - 0.5) * (Gr3.z * 0.045 + 1.0 / 255.0);
	return float4(lerp(original, saturate(g), Mix.x), 1.0); }
]==]

--==========================================================================
-- Weather, time of day and light. Both engines read this model.
--==========================================================================
local state = {
	alive = true, running = false, mode = "off", detail = "Ready", fade = 0, fps = 60,
	rain = 0, snow = 0, fog = 0, wind = 0.1, storm = 0, dim = 0, wet = 0, cover = 0, flash = 0,
	seen = "Clear", weatherNow = "Clear", time = 0, moved = true,
}
local sun = { dir = Vector3.yAxis, power = 0, beam = 0, colour = { 1, 1, 1 }, top = { 0.2, 0.4, 0.8 }, low = { 0.6, 0.7, 0.8 } }
local connections = {}
local function connect(signal, fn)
	local connection = signal:Connect(fn)
	connections[#connections + 1] = connection
	return connection
end
local clamp, floor, max, min = math.clamp, math.floor, math.max, math.min
local function smooth(a, b, x) x = clamp((x - a) / (b - a), 0, 1) return x * x * (3 - 2 * x) end
local function mix(a, b, t) return a + (b - a) * t end
local function toward(value, target, dt, seconds) return mix(value, target, 1 - math.exp(-dt / seconds)) end

local WORDS = {
	{ "Storm", { "storm", "thunder" } }, { "Snow", { "snow", "blizzard" } }, { "Rain", { "rain", "downpour" } },
	{ "Fog", { "foggy", "mist" } },
}
local function weatherWord(text)
	text = string.lower(text)
	for _, row in ipairs(WORDS) do
		for _, word in ipairs(row[2]) do
			-- "rain" must not match "brain", "train" or "terrain".
			local at = string.find(text, word, 1, true)
			if at and (at == 1 or not string.match(string.sub(text, at - 1, at - 1), "%a")) then return row[1] end
		end
	end
	return nil
end
-- What the game says the weather is: a named value first, then emitters and sounds that are really playing.
local function detectWeather()
	local containers = { workspace, Lighting, game:GetService("ReplicatedStorage") }
	for _, container in ipairs(containers) do
		for name, value in pairs(container:GetAttributes()) do
			local lower = string.lower(name)
			if value == true then
				local found = weatherWord(name)
				if found then return found end
			elseif type(value) == "string" and string.find(lower, "weather", 1, true) then
				return weatherWord(value) or "Clear"
			end
		end
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("StringValue") and string.find(string.lower(child.Name), "weather", 1, true) then
				return weatherWord(child.Value) or "Clear"
			elseif child:IsA("BoolValue") and child.Value then
				local found = weatherWord(child.Name)
				if found then return found end
			end
		end
	end
	local places = { workspace, workspace.CurrentCamera, game:GetService("SoundService") }
	for _, place in ipairs(places) do
		for _, child in ipairs(place:GetChildren()) do
			local found = weatherWord(child.Name)
			if found then
				if child:IsA("Sound") then
					if child.IsPlaying and child.Volume > 0 then return found end
				elseif child:IsA("ParticleEmitter") then
					if child.Enabled then return found end
				elseif child:IsA("BasePart") then
					local emitter = child:FindFirstChildWhichIsA("ParticleEmitter", true)
					if emitter and emitter.Enabled then return found end
				end
			end
		end
	end
	return "Clear"
end

local CYCLE = { "Clear", "Rain", "Storm", "Rain", "Clear", "Fog", "Clear", "Snow" }
local cycleAt, cycleUntil, detectAt, strikeAt, strikeStart = 1, 0, 0, 0, -10
local function stepWeather(dt, instant)
	local now, pick = state.time, CFG.weather
	if pick == "Match game" then
		if now >= detectAt then
			detectAt = now + 3
			local ok, found = pcall(detectWeather)
			state.seen = ok and found or "Clear"
		end
		pick = state.seen
	elseif pick == "Changing" then
		if cycleUntil == 0 then cycleUntil = now + 90 end
		if now >= cycleUntil then
			cycleAt = cycleAt % #CYCLE + 1
			cycleUntil = now + math.random(90, 180)
		end
		pick = CYCLE[cycleAt]
	end
	state.weatherNow = pick
	local goal, amount = WEATHERS[pick], CFG.weatherAmount / 100
	local speed = instant and 0.001 or 2.2
	state.rain = toward(state.rain, min(goal[1] * amount, 1.2), dt, speed)
	state.snow = toward(state.snow, min(goal[2] * amount, 1.2), dt, speed)
	state.fog = toward(state.fog, goal[3] * amount, dt, speed)
	state.wind = toward(state.wind, goal[4], dt, speed)
	state.storm = toward(state.storm, goal[5], dt, speed)
	state.dim = toward(state.dim, goal[6], dt, speed)
	-- Ground reacts slower than the air: it gets wet in seconds, dries in half a minute, snow settles gradually.
	local wet = clamp(goal[1] * 1.3, 0, 1)
	local cover = clamp(goal[2] * amount * 1.15, 0, 1)
	state.wet = toward(state.wet, wet, dt, instant and 0.001 or (wet > state.wet and 7 or 28))
	state.cover = toward(state.cover, cover, dt, instant and 0.001 or (cover > state.cover and 12 or 18))
	if state.storm > 0.3 then
		if strikeAt == 0 then strikeAt = now + 3 end
		if now >= strikeAt then strikeStart, strikeAt = now, now + math.random(70, 190) / 10 end
	else
		strikeAt = 0
	end
	local age = now - strikeStart
	-- One soft double flash. Never a strobe: strikes are at least seven seconds apart.
	state.flash = age < 1.2 and (math.exp(-age * 9) * 0.5 + (age > 0.16 and math.exp(-(age - 0.16) * 5) * 0.34 or 0)) * state.storm or 0
end

local clock = { owned = false, original = nil, last = nil }
local function releaseClock()
	if not clock.owned then return end
	clock.owned = false
	-- Restore only if the value is still ours; otherwise the game has moved on.
	if clock.last and math.abs(Lighting.ClockTime - clock.last) < 0.01 then Lighting.ClockTime = clock.original end
end
local function stepClock(dt)
	local target = CLOCKS[CFG.clock]
	if not target then return releaseClock() end
	local now = Lighting.ClockTime
	if not clock.owned then
		clock.owned, clock.original, clock.last = true, now, now
	elseif math.abs(now - clock.last) > 0.005 then
		clock.original = now -- the game's own day and night cycle kept running
	end
	local distance = (target - clock.last + 12) % 24 - 12
	local value = math.abs(distance) < 0.004 and target or (clock.last + distance * (1 - math.exp(-dt * 2.4))) % 24
	if value ~= now then Lighting.ClockTime = value end
	clock.last = Lighting.ClockTime
end

-- What the game's own picture looks like, measured on the GPU a few times a second. The sky is kept as a factor on our own sky
-- model, so it stays right when the time or the weather changes while no sky is in view.
local ours = {} -- effects the fallback engine added
local sense = { known = false, mean = -3.2, spread = 1.5, vivid = 0.4, ground = 0, top = { 1, 1, 1 }, low = { 1, 1, 1 }, baseTop = { 0.14, 0.32, 0.74 }, baseLow = { 0.5, 0.64, 0.8 },
	dark = 0, bright = 0, busy = 0.03, goalDark = 0, goalBright = 0, goalBusy = 0.03, own = { glow = 0, rays = 0, colour = 0, contrast = 0 }, goalMean = -3.2, goalSpread = 1.5, goalVivid = 0.4, goalTop = { 1, 1, 1 }, goalLow = { 1, 1, 1 }, disc = true, haze = 1 }
local function readSense(v)
	if v[16] < 0.5 then return end -- not drawn yet
	for i = 1, 16 do if v[i] ~= v[i] or math.abs(v[i]) > 1000 then return end end
	if v[3] > 0.08 then
		sense.goalMean, sense.goalSpread, sense.goalVivid = clamp(v[1], -9, 0), math.sqrt(max(v[2] - v[1] * v[1], 0)), clamp(v[4], 0, 1)
		sense.goalDark, sense.goalBright, sense.goalBusy = clamp(v[13], 0, 1), clamp(v[14], 0, 1), clamp(v[15], 0, 0.25)
	end
	sense.outside = sense.outside or v[8] > 0.015 or v[12] > 0.015
	if not sense.outside then
		local room = clamp(2 ^ sense.goalMean * 1.5 / 0.5, 0.01, 1)
		for i = 1, 3 do sense.goalTop[i], sense.goalLow[i] = room * 0.28 / sense.baseTop[i], room * 0.4 / sense.baseLow[i] end
	end
	local topSeen, lowSeen = v[8] > 0.015, v[12] > 0.015
	for i = 1, 3 do
		local top, low = clamp(v[4 + i] / sense.baseTop[i], 0.08, 5), clamp(v[8 + i] / sense.baseLow[i], 0.08, 3)
		if topSeen or lowSeen then
			sense.goalTop[i] = topSeen and top or mix(sense.goalTop[i], low, 0.5)
			sense.goalLow[i] = lowSeen and low or mix(sense.goalLow[i], top, 0.5)
		end
	end
	if not sense.known then
		sense.known, sense.mean, sense.spread, sense.vivid = true, sense.goalMean, sense.goalSpread, sense.goalVivid
		sense.usual, sense.dark, sense.bright, sense.busy = sense.goalMean, sense.goalDark, sense.goalBright, sense.goalBusy
		for i = 1, 3 do sense.top[i], sense.low[i] = sense.goalTop[i], sense.goalLow[i] end
	end
end
-- Effects the game already has. Ours on top would be glow on glow.
local function readOwn()
	local glow, rays, colour, contrast = 0, 0, 0, 0
	for _, place in ipairs({ Lighting, workspace.CurrentCamera }) do
		for _, child in ipairs(place:GetChildren()) do
			if child:IsA("PostEffect") and child.Enabled and not ours[child] then
				if child:IsA("BloomEffect") then
					glow = max(glow, clamp(child.Intensity, 0, 1) * clamp((2 - child.Threshold) / 1.2, 0, 1) * clamp(child.Size / 30, 0.3, 1))
				elseif child:IsA("SunRaysEffect") then
					rays = max(rays, clamp(child.Intensity / 0.2, 0, 1))
				elseif child:IsA("ColorCorrectionEffect") then
					colour += child.Saturation
					contrast += child.Contrast
				end
			end
		end
	end
	local own = sense.own
	own.glow, own.rays, own.colour, own.contrast = glow, rays, clamp(colour, -1, 1), clamp(contrast, -1, 1)
end
-- What to do about it. 1 and 0 mean: leave it as it is.
local tune = { light = 0, contrast = 0, colour = 0, glow = 1, rays = 1, relief = 1, sharp = 1 }
local function stepTune()
	local own, known = sense.own, sense.known
	if not CFG.adapt then
		tune.light, tune.contrast, tune.colour, tune.glow, tune.rays, tune.relief, tune.sharp = 0, 0, 0, 1, 1, 1, 1
		return
	end
	-- Half of what the game usually is and half of here: a cave in a bright game stays a cave.
	local mean = known and mix(sense.usual, sense.mean, 0.6) or -3
	tune.light = known and clamp((-2.8 - mean) * 0.28, -0.16, sun.night and 0.7 or 1.1) or 0
	if tune.light > 0 then tune.light *= 1 - clamp((sense.bright - 0.04) * 4, 0, 0.8) end -- lamps and white walls must not burn out
	tune.contrast = known and clamp((1.5 - sense.spread) * 0.12, -0.08, 0.14) - clamp((sense.dark - 0.2) * 0.25, 0, 0.12) or 0
	if tune.contrast > 0 then tune.contrast *= 1 - clamp(own.contrast * 3, 0, 1) end
	tune.colour = known and clamp((0.42 - sense.vivid) * 0.30, -0.10, 0.12) or 0
	if tune.colour > 0 then tune.colour *= 1 - clamp(math.abs(own.colour) * 4, 0, 1) end -- a game that is grey on purpose stays grey
	tune.glow = (1 - 0.65 * own.glow) * (1 - clamp((sense.bright - 0.08) * 2.5, 0, 0.5))
	tune.rays = 1 - 0.35 * own.rays
	-- Busy textures get grainy from relief and sharpening, plain ones do not.
	local busy = smooth(0.045, 0.11, sense.busy)
	tune.relief, tune.sharp = 1 - 0.55 * busy, 1 - 0.5 * busy
end
local function adaptText()
	if not CFG.adapt then return "Off: every game gets the same treatment." end
	if state.mode ~= "gpu" and state.mode ~= "native" then return "Starts to measure when shaders are on." end
	local did = {}
	if tune.light > 0.06 then did[#did + 1] = "opens dark places" elseif tune.light < -0.05 then did[#did + 1] = "holds back the light" end
	if tune.contrast > 0.03 then did[#did + 1] = "adds contrast" elseif tune.contrast < -0.03 then did[#did + 1] = "keeps shadows readable" end
	if tune.colour > 0.03 then did[#did + 1] = "adds colour" elseif tune.colour < -0.03 then did[#did + 1] = "calms the colours" end
	if tune.glow < 0.8 then did[#did + 1] = sense.own.glow > 0.3 and "less glow, the game has its own" or "less glow" end
	if tune.rays < 0.75 then did[#did + 1] = "fewer sun beams, the game has its own" end
	if tune.relief < 0.8 then did[#did + 1] = "softer detail on busy textures" end
	if state.mode == "gpu" and not sense.known then return "Measuring this game." end
	return #did == 0 and "This game needs no correction." or "Here: " .. table.concat(did, ", ") .. "."
end
local function stepSense(dt)
	-- The eye takes a moment to adjust; fast enough for a doorway, too slow to see pumping.
	sense.mean, sense.spread, sense.vivid = toward(sense.mean, sense.goalMean, dt, 1.4), toward(sense.spread, sense.goalSpread, dt, 2), toward(sense.vivid, sense.goalVivid, dt, 2)
	sense.dark, sense.bright, sense.busy = toward(sense.dark, sense.goalDark, dt, 2), toward(sense.bright, sense.goalBright, dt, 1), toward(sense.busy, sense.goalBusy, dt, 4)
	if sense.known then sense.usual = toward(sense.usual, sense.goalMean, dt, 45) end
	for i = 1, 3 do
		sense.top[i], sense.low[i] = toward(sense.top[i], sense.goalTop[i], dt, 1.5), toward(sense.low[i], sense.goalLow[i], dt, 1.5)
	end
	if state.time > (sense.lookAt or 0) then
		sense.lookAt = state.time + 2
		local sky, air = Lighting:FindFirstChildOfClass("Sky"), Lighting:FindFirstChildOfClass("Atmosphere")
		sense.disc = not (sky and sky.CelestialBodiesShown == false) -- no flare where the game shows no sun
		sense.haze = air and clamp(1 - (air.Density or 0) * 1.6, 0.25, 1) or 1 -- the game already has haze of its own
		readOwn()
	end
	stepTune()
end

local function stepLight()
	local dir = Lighting:GetSunDirection()
	local high = dir.Y
	local day = smooth(-0.05, 0.16, high)
	local gold = smooth(-0.12, 0.06, high) * (1 - smooth(0.12, 0.5, high))
	local cloudy = 1 - clamp(state.rain * 0.75 + state.fog * 0.6 + state.snow * 0.45, 0, 0.94)
	local gain = clamp(Lighting.Brightness / 2.5, 0.35, 1.3)
	sun.night = high <= -0.03
	if not sun.night then
		sun.dir, sun.power = dir, day * cloudy * gain
		sun.colour[1], sun.colour[2], sun.colour[3] = 1.55, mix(1.45, 0.74, gold), mix(1.25, 0.30, gold)
	else
		sun.dir, sun.power = Lighting:GetMoonDirection(), 0.20 * cloudy * smooth(-0.03, -0.16, high)
		sun.colour[1], sun.colour[2], sun.colour[3] = 0.55, 0.70, 1.0
	end
	-- Rays are strongest while the sun is low, when its light on the ground is already weak.
	sun.beam = sun.night and sun.power * 0.9 or smooth(-0.05, 0.03, high) * cloudy * (0.65 + 0.35 * gold)
	if sun.dir.Y < 0.01 then sun.power = 0 end
	local grey = (1 - cloudy) ^ 0.6
	local function sky(out, r, g, b)
		local y = r * 0.21 + g * 0.71 + b * 0.08
		local from = out == sun.top and sense.top or sense.low
		if CFG.adapt then r, g, b = r * from[1], g * from[2], b * from[3] y = r * 0.21 + g * 0.71 + b * 0.08 end
		out[1], out[2], out[3] = mix(r, y * 0.85, grey), mix(g, y * 0.87, grey), mix(b, y * 0.92, grey)
	end
	local top, low = sense.baseTop, sense.baseLow
	top[1], top[2], top[3] = mix(0.010, 0.14, day), mix(0.016, 0.32, day), mix(0.045, 0.74, day)
	low[1], low[2], low[3] = mix(0.022, 0.50, day) + gold * 0.42, mix(0.032, 0.64, day) + gold * 0.02, max(mix(0.070, 0.80, day) - gold * 0.30 * day, 0.05)
	sky(sun.top, top[1], top[2], top[3])
	sky(sun.low, low[1], low[2], low[3])
end

--==========================================================================
-- Geometry for the GPU: a raycast grid and a box tree
--==========================================================================
local REFLECT = {
	Glass = 0.35, Ice = 0.35, Glacier = 0.25, Foil = 0.5, Metal = 0.3, DiamondPlate = 0.25, CorrodedMetal = 0.08, Marble = 0.22,
	Granite = 0.10, SmoothPlastic = 0.10, Plastic = 0.06, Wood = 0.04, WoodPlanks = 0.05, Water = 0.6, CeramicTiles = 0.2,
	Neon = 0, ForceField = 0,
}
local function reflectOf(material, extra) return clamp(max(REFLECT[material.Name] or 0.015, extra or 0), 0, 0.94) end
local function linear(c) return c ^ 2.2 end

local BOX_BYTES, DYNAMIC = 64, 96
local GROUPS, HEAD_BYTES = 24, 13 * 64 -- the moving boxes start with a count and up to 24 balls of two rows each
local world = { exact = {}, statics = 0, dynamic = {}, at = {}, order = {}, seen = {}, seenCount = 0, characters = {}, crowd = {} }

-- Writes one part as an oriented box. exact = the box is the part's true shape.
local function writeBox(target, offset, part, exact, ball)
	local x, y, z, r00, r01, _, r10, r11, _, r20, r21 = part.CFrame:GetComponents()
	local size, colour = part.Size, part.Color
	local glow = part.Material == Enum.Material.Neon
	local material = reflectOf(part.Material, part.Reflectance) + (exact and 1 or 0) + (glow and 2 or 0)
	local w = buffer.writef32
	w(target, offset, x) w(target, offset + 4, y) w(target, offset + 8, z) w(target, offset + 12, (ball and min(size.X, size.Y, size.Z) or size.X) / 2)
	w(target, offset + 16, r00) w(target, offset + 20, r10) w(target, offset + 24, r20) w(target, offset + 28, size.Y / 2)
	w(target, offset + 32, r01) w(target, offset + 36, r11) w(target, offset + 40, r21) w(target, offset + 44, size.Z / 2)
	w(target, offset + 48, linear(colour.R)) w(target, offset + 52, linear(colour.G)) w(target, offset + 56, linear(colour.B))
	w(target, offset + 60, ball and -material or material)
end
-- nil = leave it out; otherwise exact, ball
local function shapeOf(part)
	if part:IsA("Part") then
		if part.Shape == Enum.PartType.Block then return not part:FindFirstChildOfClass("SpecialMesh"), false end
		if part.Shape == Enum.PartType.Ball then return true, true end
		return false, false
	end
	return false, false
end
-- Attack effects, debris and shells come and go many times a second. For their first moment small new parts count as what is behind them.
local born = setmetatable({}, { __mode = "k" })
local YOUNG = 1.2
local function young(part)
	local at = born[part]
	if not at then return false end
	if state.time - at < YOUNG then return part.Size.Magnitude < 40 end
	born[part] = nil
	return false
end
local function usable(part)
	return part:IsA("BasePart") and not part:IsA("Terrain") and part.Transparency < 0.6 and part.LocalTransparencyModifier < 0.5
end

-- Runs inside a coroutine: `rest()` yields when this frame's share of time is used up.
local function buildTree(eye, limit, rest)
	local params = OverlapParams.new()
	params.MaxParts = 900
	local found, score = {}, {}
	local function consider(part, boost)
		if score[part] or not usable(part) or young(part) then return end
		local size = part.Size
		local big, exact, ball = max(size.X, size.Y, size.Z), shapeOf(part)
		if big < 0.6 or (not exact and big > 44) then return end
		local far = max((part.Position - eye).Magnitude - big * 0.5, 2)
		score[part] = size.Magnitude / far * boost * (world.at[part] and 1.5 or 1) -- what is in stays in, so the list does not blink
		found[#found + 1] = { part = part, exact = exact, ball = ball, score = score[part] }
	end
	for _, part in ipairs(workspace:GetPartBoundsInRadius(eye, 60, params)) do consider(part, 1) rest() end
	params.MaxParts = 2600
	for _, part in ipairs(workspace:GetPartBoundsInRadius(eye, 280, params)) do consider(part, 1) rest() end
	for part in pairs(world.seen) do
		if part.Parent then consider(part, 2.5) end
		rest()
	end
	world.seen, world.seenCount = {}, 0
	table.sort(found, function(a, b) return a.score > b.score end)
	rest()
	local list, moving, characters, at, order = {}, {}, {}, {}, {}
	-- Players and everything else with a Humanoid move all the time: boxes of their own, the nearest first, never samples.
	local crowd, models = {}, {}
	local function join(character)
		if characters[character] then return end
		characters[character] = true
		local root = character:FindFirstChild("HumanoidRootPart") or character:FindFirstChild("Torso")
		local far = root and (root.Position - eye).Magnitude or math.huge
		if far < 150 then crowd[#crowd + 1] = { character, root, world.crowd[character] and far - 12 or far } end
	end
	for _, player in ipairs(Players:GetPlayers()) do if player.Character then join(player.Character) end end
	for _, row in ipairs(found) do
		local model = row.part:FindFirstAncestorOfClass("Model")
		if model and models[model] == nil then
			models[model] = model:FindFirstChildOfClass("Humanoid") ~= nil
			if models[model] then join(model) end
			rest()
		end
	end
	table.sort(crowd, function(a, b) return a[3] < b[3] end)
	local near = {}
	for _, row in ipairs(crowd) do
		local limbs = {}
		for _, limb in ipairs(row[1]:GetChildren()) do
			if limb.Name ~= "HumanoidRootPart" and usable(limb) then limbs[#limbs + 1] = limb end
		end
		if #moving + #limbs > DYNAMIC then break end -- whole characters only, or limbs would blink
		near[row[1]] = true
		for _, limb in ipairs(limbs) do moving[#moving + 1] = { limb, false, false, row[1] } end
	end
	for _, row in ipairs(found) do
		if #list >= limit then break end
		local part = row.part
		local model = part:FindFirstAncestorOfClass("Model")
		if part.Parent and not characters[model] and not (part.Parent:IsA("Accessory")) then
			local cf, was = part.CFrame, world.at[part]
			at[part] = cf
			if (not part.Anchored and part.AssemblyLinearVelocity.Magnitude > 0.5)
				or (was and ((was.Position - cf.Position).Magnitude > 0.05 or (was.LookVector - cf.LookVector).Magnitude > 0.02)) then
				if #moving < DYNAMIC then moving[#moving + 1] = { part, row.exact, row.ball, model or part } end
			else
				local half = part.Size / 2
				order[#order + 1] = part
				local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
				local reach = row.ball and Vector3.one * min(half.X, half.Y, half.Z) or Vector3.new(
					math.abs(r.X) * half.X + math.abs(u.X) * half.Y + math.abs(l.X) * half.Z,
					math.abs(r.Y) * half.X + math.abs(u.Y) * half.Y + math.abs(l.Y) * half.Z,
					math.abs(r.Z) * half.X + math.abs(u.Z) * half.Y + math.abs(l.Z) * half.Z)
				row.at, row.lo, row.hi = cf.Position, cf.Position - reach, cf.Position + reach
				list[#list + 1] = row
			end
		end
		rest()
	end
	local count = #list
	local boxes, nodes, nodeCount = buffer.create(max(count, 1) * BOX_BYTES), buffer.create(16 + max(count * 2, 1) * 32), 0
	local written, exact = 0, {}
	local function split(first, last)
		local lo, hi = list[first].lo, list[first].hi
		for i = first + 1, last do lo, hi = lo:Min(list[i].lo), hi:Max(list[i].hi) end
		local at = 16 + nodeCount * 32
		nodeCount += 1
		buffer.writef32(nodes, at, lo.X) buffer.writef32(nodes, at + 4, lo.Y) buffer.writef32(nodes, at + 8, lo.Z)
		buffer.writef32(nodes, at + 16, hi.X) buffer.writef32(nodes, at + 20, hi.Y) buffer.writef32(nodes, at + 24, hi.Z)
		if last - first < 3 then
			buffer.writef32(nodes, at + 28, written * 8 + (last - first + 1))
			for i = first, last do
				writeBox(boxes, written * BOX_BYTES, list[i].part, list[i].exact, list[i].ball)
				if list[i].exact then exact[list[i].part] = true end
				written += 1
			end
		else
			buffer.writef32(nodes, at + 28, -1)
			local span = hi - lo
			local axis = (span.X >= span.Y and span.X >= span.Z) and "X" or (span.Y >= span.Z and "Y" or "Z")
			local part = table.move(list, first, last, 1, {})
			table.sort(part, function(a, b) return a.at[axis] < b.at[axis] end)
			rest()
			-- Cut where both halves have the least surface: fewer boxes for a ray to visit.
			local n, right = #part, {}
			local low, high = part[n].lo, part[n].hi
			local function area(a, b) local d = b - a return d.X * d.Y + d.Y * d.Z + d.Z * d.X end
			for i = n, 2, -1 do
				low, high = low:Min(part[i].lo), high:Max(part[i].hi)
				right[i] = area(low, high) * (n - i + 1)
			end
			local cut, best = floor(n / 2), math.huge
			low, high = part[1].lo, part[1].hi
			for i = 1, n - 1 do
				low, high = low:Min(part[i].lo), high:Max(part[i].hi)
				local cost = area(low, high) * i + right[i + 1]
				if cost < best then cut, best = i, cost end
			end
			rest()
			-- The half nearer to the camera goes first, so what lies behind it is skipped.
			if math.abs(part[1].at[axis] - eye[axis]) <= math.abs(part[n].at[axis] - eye[axis]) then
				table.move(part, 1, n, first, list)
			else
				table.move(part, cut + 1, n, first, list)
				table.move(part, 1, cut, first + n - cut, list)
				cut = n - cut
			end
			split(first, first + cut - 1)
			split(first + cut, last)
		end
		buffer.writef32(nodes, at + 12, nodeCount) -- where to go when a ray misses this node
	end
	if count > 0 then split(1, count) end
	buffer.writef32(nodes, 0, nodeCount) -- travels with the nodes, so the GPU never walks a tree that is not there yet
	return { characters = characters, crowd = near, boxes = boxes, nodes = nodes, statics = count, dynamic = moving, exact = exact, at = at, order = order }
end

--==========================================================================
-- GPU engine
--==========================================================================
local gpu
local u, uVersion = {}, {}
local function setU(name, a, b, c, d)
	local value = u[name]
	if not value then value = { 0, 0, 0, 0 } u[name], uVersion[name] = value, 1 end
	if value[1] ~= a or value[2] ~= b or value[3] ~= c or value[4] ~= d then
		value[1], value[2], value[3], value[4] = a, b, c, d
		uVersion[name] += 1
	end
end
local UNIFORMS = { "CamP", "CamR", "CamU", "CamF", "OldP", "OldR", "OldU", "OldF", "SunD", "SunC", "SkyT", "SkyH", "Grid", "Dyn",
	"Rt", "Wx", "Wy", "Wy2", "Fog", "Amt", "Gr0", "Gr1", "Gr2", "Gr3", "Mix", "Sun2", "Ada", "Srf", "Blm" }
for _, name in ipairs(UNIFORMS) do setU(name, 0, 0, 0, 0) end

-- name, code, target, bindings, own size. Drawn in this order.
local PASSES = {
	{ "copy", { "copy" }, "Scene", {} },
	{ "cells", { "common", "grid", "cells" }, "Cells", { Hits = "Hits" } },
	{ "follow", { "common", "grid", "follow" }, "Shift", { Hits = "Hits" } },
	{ "gbuffer", { "common", "trace", "grid", "gbuffer" }, "GBuf", { Scene = "Scene", Cells = "Cells", Shift = "Shift", Boxes = "Boxes", Nodes = "Nodes", Movers = "Movers", Hits = "Hits" } },
	{ "mask", { "common", "surf", "mask", "maskold" }, "Mask", { GBuf = "GBuf", Past = "PMask" } },
	{ "maskkeep", { "keep" }, "PMask", { Light = "Mask" } },
	{ "meter", { "common", "meter" }, "Meter", { Scene = "Scene", GBuf = "GBuf" } },
	{ "light", { "common", "trace", "surf", "trust", "light" }, "Raw", { Mask = "Mask", Scene = "Scene", GBuf = "GBuf", Boxes = "Boxes", Nodes = "Nodes", Movers = "Movers" }, on = "light" },
	{ "history", { "common", "surf", "history" }, "Acc", { Light = "Raw", Past = "Past", GBuf = "GBuf" }, on = "light" },
	{ "keep", { "keep" }, "Past", { Light = "Acc" }, on = "light" },
	{ "blur1", { "common", "surf", "blur" }, "BlurA", { Light = "Acc", GBuf = "GBuf" }, on = "light", step = 1 },
	{ "blur2", { "common", "surf", "blur" }, "BlurB", { Light = "BlurA", GBuf = "GBuf" }, on = "light", step = 2.4 },
	{ "blur3", { "common", "surf", "blur" }, "BlurC", { Light = "BlurB", GBuf = "GBuf" }, on = "light", step = 5.2 },
	{ "reflect", { "common", "trace", "surf", "trust", "wet", "reflect" }, "Refl", { Mask = "Mask", Scene = "Scene", GBuf = "GBuf", Boxes = "Boxes", Nodes = "Nodes", Movers = "Movers" }, on = "reflections" },
	{ "reflhistory", { "common", "surf", "history" }, "RAcc", { Light = "Refl", Past = "RPast", GBuf = "GBuf" }, on = "reflections" },
	{ "reflkeep", { "keep" }, "RPast", { Light = "RAcc" }, on = "reflections" },
	{ "reflsoft", { "common", "surf", "wet", "reflsoft" }, "Refs", { Light = "RAcc", GBuf = "GBuf" }, on = "reflections" },
	{ "shafts", { "common", "trace", "surf", "shafts" }, "Fogg", { GBuf = "GBuf", Boxes = "Boxes", Nodes = "Nodes", Movers = "Movers" } },
	{ "fogblur", { "common", "surf", "fogblur" }, "Fogs", { Beams = "Fogg", GBuf = "GBuf" } },
	{ "rays", { "common", "rays" }, "Rays", { Scene = "Scene", Mask = "Mask" }, on = "rays" },
	{ "raysoft", { "common", "raysoft" }, "Rayb", { Beams = "Rays" }, on = "rays" },
	{ "roof", { "common", "trace", "roof" }, "Roof", { Boxes = "Boxes", Nodes = "Nodes", Movers = "Movers" }, on = "falling" },
	{ "fall", { "common", "surf", "fall" }, "Fall", { GBuf = "GBuf", Roof = "Roof" }, on = "falling" },
	{ "tone1", { "common", "tone" }, "Tone1", { Scene = "Scene", GBuf = "GBuf" } },
	{ "tone2", { "tonedown" }, "Tone2", { Glow = "Tone1" } },
	{ "tone3", { "tonedown" }, "Tone3", { Glow = "Tone2" } },
	{ "tonemix", { "soft", "tonemix" }, "Tone", { Tone2 = "Tone2", Tone3 = "Tone3" } },
	{ "bright", { "common", "bright" }, "Glow1", { Scene = "Scene", GBuf = "GBuf", Mask = "Mask" }, on = "glow" },
	{ "down2", { "down" }, "Glow2", { Glow = "Glow1" }, on = "glow" },
	{ "down3", { "down" }, "Glow3", { Glow = "Glow2" }, on = "glow" },
	{ "down4", { "down" }, "Glow4", { Glow = "Glow3" }, on = "glow" },
	{ "down5", { "down" }, "Glow5", { Glow = "Glow4" }, on = "glow" },
	{ "bloom", { "soft", "bloom" }, "Bloom", { Glow1 = "Glow1", Glow2 = "Glow2", Glow3 = "Glow3", Glow4 = "Glow4", Glow5 = "Glow5" }, on = "glow" },
	{ "final", { "common", "surf", "trust", "soft", "final" }, nil, { Mask = "Mask", Scene = "Scene", GBuf = "GBuf", Lit = "BlurC", Refl = "Refs", Fogg = "Fogs", Rays = "Rayb",
		Bloom = "Bloom", Fall = "Fall", Tone = "Tone" } },
}
-- Size: "full", "trace" (follows the quality setting), or a divider of the full picture.
local TARGETS = { Scene = "full", GBuf = "geometry", Raw = "trace", Acc = "trace", Past = "trace", BlurA = "trace", BlurB = "trace", BlurC = "trace",
	Refl = "trace", Refs = "trace", RAcc = "trace", RPast = "trace", Mask = 3, PMask = 3, Fogg = 4, Fogs = 4, Rays = 4, Rayb = 4, Roof = 4, Bloom = 4, Glow1 = 4, Glow2 = 8, Glow3 = 16, Glow4 = 32, Glow5 = 64, Tone1 = 8, Tone2 = 16, Tone3 = 32, Tone = 16, Fall = 2, Meter = "meter", Cells = "cells", Shift = "cells" }
-- Passes that remember the last frame. Without them (engine.plain) the picture is only a little grainier.
local MEMORY = { history = true, keep = true, reflhistory = true, reflkeep = true, maskkeep = true }
local PLAIN = { Acc = "Raw", RAcc = "Refl" }
local BASE_Z = -1000

local function gpuSupported()
	return type(Drawing) == "table" and type(Drawing.new) == "function" and type(buffer) == "table"
		and pcall(function()
			local test = Drawing.new("RenderTarget")
			test:Remove()
		end)
end
local function viewport()
	local size = workspace.CurrentCamera.ViewportSize
	return max(floor(size.X), 16), max(floor(size.Y), 16)
end
-- Reads one half float from what Readback gives.
local function half(data, at)
	local bits = string.unpack("<I2", data, at)
	local power, part = floor(bits / 1024) % 32, bits % 1024 / 1024
	if power == 31 then return 0 end -- infinite or not a number
	return (bits >= 32768 and -1 or 1) * (power == 0 and 0 or math.ldexp(1 + part, power - 15))
end
local function targetSize(kind, width, height, scale, side)
	if kind == "cells" then return Vector2.new(side, side) elseif kind == "meter" then return Vector2.new(4, 1) end
	if kind == "full" then return Vector2.new(width, height) end
	if type(kind) == "number" then return Vector2.new(max(floor(width / kind), 2), max(floor(height / kind), 2)) end
	-- Above 2560x1440 the rays stop growing with the screen; the final picture stays full size.
	local most = min(1, math.sqrt(3686400 / (width * height)))
	scale = kind == "geometry" and clamp(scale * 2, 0.5, 1) * most or scale * most
	return Vector2.new(max(floor(width * scale), 8), max(floor(height * scale), 8))
end
local function destroyGpu()
	local old = gpu
	gpu = nil
	if not old then return end
	old.dead = true
	for i = #old.all, 1, -1 do
		pcall(function() old.all[i].Visible = false end)
		pcall(function() old.all[i]:Remove() end)
	end
end
local function make(engine, kind)
	local object = Drawing.new(kind)
	engine.all[#engine.all + 1] = object
	return object
end
local function compile(object, name)
	local ok, reason = object:Compile()
	if not ok then error(name .. ": " .. tostring(reason or object.LastError), 0) end
end

-- Builds one thing per frame so turning shaders on does not freeze the game. Errors if this executor cannot run them.
local function buildGpu(engine)
	local function pause()
		RunService.Heartbeat:Wait()
		if engine.dead then error("stopped", 0) end
	end
	local width, height = viewport()
	engine.width, engine.height = width, height
	-- Is the finished game picture really there? Ask a 4x4 target before building anything else.
	local small = make(engine, "RenderTarget")
	small.Size, small.Format = Vector2.new(4, 4), "RGBA16F"
	compile(small, "probe target")
	engine.small = small
	local probe = make(engine, "Shader")
	probe.Source, probe.Stage, probe.FullScreen, probe.Blend = HLSL.probe, "Scene", true, "Opaque"
	probe.Position, probe.Size, probe.RenderTarget, probe.ZIndex = Vector2.zero, small.Size, small, BASE_Z
	compile(probe, "probe")
	probe.Visible = true
	local answer
	for _ = 1, 40 do
		pause()
		local data = small:Readback()
		-- 16 bytes: two half floats hold the picture's size; zero means nothing was bound.
		if type(data) == "string" and #data >= 8 and string.unpack("<I2", data, 1) ~= 0 then
			answer = Vector2.new(half(data, 1), half(data, 3))
			break
		end
	end
	probe.Visible = false
	if not answer then error("the game picture is not available to shaders here", 0) end
	-- Half floats round above 2048, so compare loosely.
	if math.abs(answer.X - width) > 8 + width * 0.02 or math.abs(answer.Y - height) > 8 + height * 0.02 then
		error(string.format("the picture is %dx%d, the window %dx%d", answer.X, answer.Y, width, height), 0)
	end

	local quality = QUALITY[CFG.quality]
	engine.quality, engine.qualityName, engine.scale = quality, CFG.quality, quality[1] * engine.speed
	engine.side, engine.limit = quality[5], quality[6]
	for name, count in pairs({ Hits = engine.side * engine.side, Boxes = engine.limit * 4, Nodes = engine.limit * 4 + 1, Movers = (13 + DYNAMIC) * 4 }) do
		local object = make(engine, "Buffer")
		object.Element, object.Count = "float4", count
		object.Data = string.rep("\0", count * 16)
		compile(object, name)
		engine.res[name] = object
	end
	for name, kind in pairs(TARGETS) do
		local object = make(engine, "RenderTarget")
		object.Size = targetSize(kind, width, height, engine.scale, engine.side)
		object.Format = name == "Scene" and "RGBA8" or "RGBA16F"
		compile(object, name)
		engine.res[name] = object
	end
	for index, spec in ipairs(PASSES) do
		if engine.plain and MEMORY[spec[1]] then continue end
		engine.step = spec[1]
		engine.building = string.format("Getting ready %d of %d", index, #PASSES)
		pause()
		local parts = {}
		for i, piece in ipairs(spec[2]) do parts[i] = HLSL[engine.plain and piece == "maskold" and "maskend" or piece] end
		local source = table.concat(parts, "\n")
		local shader = make(engine, "Shader")
		local pass = { name = spec[1], shader = shader, target = spec[3], on = spec.on, step = spec.step, uses = {}, sent = {}, glow = spec[4].Glow }
		local uniforms, bindings, types = {}, {}, {}
		for _, name in ipairs(UNIFORMS) do
			if string.find(source, "%f[%w]" .. name .. "%f[%W]") then
				uniforms[name] = u[name]
				pass.uses[#pass.uses + 1] = name
			end
		end
		if string.find(source, "%f[%w]Step%f[%W]") then uniforms.Step, pass.stepped = { pass.step or 0, 0, 0, 0 }, true end
		for name, resource in pairs(spec[4]) do
			if engine.plain and name == "Past" then continue end
			if engine.plain then resource = PLAIN[resource] or resource end
			bindings[name] = engine.res[resource]
			types[name] = TARGETS[resource] and { Type = "Texture" } or { Type = "Buffer", Element = "float4" }
		end
		shader.Source, shader.Stage, shader.FullScreen, shader.Blend = source, "Scene", true, "Opaque"
		if next(uniforms) then shader.Uniforms = uniforms end
		if next(bindings) then shader.BindingTypes, shader.Bindings = types, bindings end
		shader.Position, shader.ZIndex = Vector2.zero, BASE_Z + index
		shader.Size = pass.target and engine.res[pass.target].Size or Vector2.new(width, height)
		if pass.target then shader.RenderTarget = engine.res[pass.target] end
		compile(shader, pass.name)
		engine.passes[#engine.passes + 1] = pass
	end
	engine.sizes += 1
	engine.ready, engine.wokeAt = true, state.time
end

local function resizeGpu(engine, width, height, scale)
	engine.width, engine.height, engine.scale = width, height, scale
	engine.sizes += 1
	for name, kind in pairs(TARGETS) do
		local object, size = engine.res[name], targetSize(kind, width, height, scale, engine.side)
		if object.Size ~= size then
			local ok, reason = object:Resize(size)
			if ok == false then error("resize " .. name .. ": " .. tostring(reason), 0) end
		end
	end
	for _, pass in ipairs(engine.passes) do
		pass.shader.Size = pass.target and engine.res[pass.target].Size or Vector2.new(width, height)
	end
end

local UP = Vector3.new(4, 220, 6)
-- What rays pass through: invisible parts found so far, every character and whatever moves. Movers are boxes of their own;
-- a sample of one would hang in the air where it was.
local function refreshFilter(engine)
	local list, keep = {}, {}
	for _, part in ipairs(engine.hidden) do
		if part.Parent and (part.Transparency >= 0.6 or part.LocalTransparencyModifier >= 0.5) then keep[#keep + 1] = part list[#list + 1] = part end
	end
	engine.hidden, engine.known = keep, {}
	for _, player in ipairs(Players:GetPlayers()) do
		if player.Character then
			engine.known[player.Character] = true
			list[#list + 1] = player.Character
		end
	end
	for character in pairs(world.characters) do
		if character.Parent and not engine.known[character] then
			engine.known[character] = true
			list[#list + 1] = character
		end
	end
	for _, row in ipairs(world.dynamic) do list[#list + 1] = row[1] end
	engine.params = RaycastParams.new()
	engine.params.FilterType = Enum.RaycastFilterType.Exclude
	engine.params.FilterDescendantsInstances = list
end
local function octByte(x) return clamp(floor((x * 0.5 + 0.5) * 255 + 0.5), 0, 255) end
local BESIDE = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
local function castGrid(engine, camera, deadline)
	local cf, side = camera.CFrame, engine.side
	local eye, right, upward, forward = cf.Position, cf.RightVector, cf.UpVector, cf.LookVector
	local tall = math.tan(math.rad(camera.FieldOfView) / 2) * 1.1 -- a little past the edge of the picture
	local wide = tall * engine.width / engine.height
	for _, player in ipairs(Players:GetPlayers()) do
		local character = player.Character
		if character and not engine.known[character] then
			engine.known[character] = true
			engine.params:AddToFilter(character)
		end
	end
	local params, w, expose, data, stamps, owners = engine.params, buffer.writef32, u.Wx[4] > 0.5, engine.hits, engine.stamps, engine.owners
	local tick, cursor, cast = engine.tick + 1, engine.cursor, 0
	engine.tick = tick
	-- While running, a near surface slides over the map and the sky does not: look again first where most has changed.
	local step, reach = engine.lastEye and eye - engine.lastEye or Vector3.zero, engine.reach
	engine.lastEye = eye
	engine.pace = step.Magnitude < 25 and mix(engine.pace, step.Magnitude, 0.3) or 0 -- a jump that far is a teleport
	local pace, slide = engine.pace, 1.4 / side
	local running = pace > 0.12
	-- A sample of something that is gone would hang in the air: look there again at once.
	local queue, owned = engine.queue, side * side
	for _ = 1, 160 do
		engine.swept = (engine.swept + 1) % owned
		local part = owners[engine.swept]
		if part and (not part.Parent or part.Transparency >= 0.6) and #queue < 400 then
			owners[engine.swept] = nil
			queue[#queue + 1] = engine.swept
		end
	end
	for try = 1, running and 2400 or 1200 do
		if try % 8 == 0 and os.clock() > deadline then break end
		local again = table.remove(queue)
		-- An even spread of screen points that never repeats; each one names the map cell to look at.
		cursor = (cursor + 1) % 1048576
		local sx, sy = (cursor * 0.7548776662 % 1) * 2 - 1, (cursor * 0.5698402910 % 1) * 2 - 1
		local view = forward + right * (sx * wide) + upward * (sy * tall)
		local size = math.abs(view.X) + math.abs(view.Y) + math.abs(view.Z)
		local ox, oy = view.X / size, view.Z / size
		if view.Y < 0 then
			ox, oy = (1 - math.abs(oy)) * (ox >= 0 and 1 or -1), (1 - math.abs(ox)) * (oy >= 0 and 1 or -1)
		end
		local cx, cy = clamp(floor((ox * 0.5 + 0.5) * side), 0, side - 1), clamp(floor((oy * 0.5 + 0.5) * side), 0, side - 1)
		local cell = cy * side + cx
		if again then cell, cx, cy = again, again % side, again // side end
		local last = not again and stamps[cell]
		if last then
			local age = tick - last
			if age < (running and 3 or 6) or (running and age < 45 and pace * age < slide * (reach[cell] or 0)) then continue end
		end
		stamps[cell] = tick
		cast += 1
		-- Always the ray through the middle of the cell, so looking again from the same place gives the same answer.
		ox, oy = (cx + 0.5) / side * 2 - 1, (cy + 0.5) / side * 2 - 1
		local up = 1 - math.abs(ox) - math.abs(oy)
		if up < 0 then
			ox, oy = (1 - math.abs(oy)) * (ox >= 0 and 1 or -1), (1 - math.abs(ox)) * (oy >= 0 and 1 or -1)
		end
		local ray = Vector3.new(ox, up, oy).Unit
		local from, hit, clear = eye, nil, false
		for _ = 1, 4 do
			hit = workspace:Raycast(from, ray * 1800, params)
			if not hit then clear = true break end
			local part = hit.Instance
			if part:IsA("Terrain") then break end
			local clearPart = part.Transparency >= 0.6 or part.LocalTransparencyModifier >= 0.5
			if not clearPart and not young(part) then break end
			if clearPart and #engine.hidden < 1500 then
				params:AddToFilter(part)
				engine.hidden[#engine.hidden + 1] = part
			else
				from = hit.Position + ray * 0.1
			end
			hit = nil
		end
		local at = cell * 16
		if hit then
			local p, n, part = hit.Position, hit.Normal, hit.Instance
			local terrain = part:IsA("Terrain")
			local open = not (expose and workspace:Raycast(p + n * 0.1, UP, params))
			local full = math.abs(n.X) + math.abs(n.Y) + math.abs(n.Z)
			local nx, ny = n.X / full, n.Y / full
			if n.Z < 0 then nx, ny = (1 - math.abs(ny)) * (nx >= 0 and 1 or -1), (1 - math.abs(nx)) * (ny >= 0 and 1 or -1) end
			local base = 2 + (open and 2 or 0) + floor(min(reflectOf(hit.Material, not terrain and part.Reflectance or 0), 1) * 15 + 0.5) * 8
				+ octByte(nx) * 128 + octByte(ny) * 32768
			w(data, at, p.X) w(data, at + 4, p.Y) w(data, at + 8, p.Z) w(data, at + 12, base + (world.exact[part] and 4 or 0))
			owners[cell] = not terrain and part or nil
			local far = (p - eye).Magnitude
			reach[cell] = far
			-- What is near will cover the cells beside it next.
			for _, beside in ipairs(BESIDE) do
				local other = cell + beside[1] + beside[2] * side
				if reach[other] and reach[other] > far then reach[other] = far end
			end
			if not terrain and world.seenCount < 700 and not world.seen[part] then
				world.seen[part] = true
				world.seenCount += 1
			end
		elseif clear then -- after four invisible walls in a row the old answer stays
			local p = eye + ray * 1800
			w(data, at, p.X) w(data, at + 4, p.Y) w(data, at + 8, p.Z) w(data, at + 12, 3)
			owners[cell], reach[cell] = nil, 1800
		end
	end
	engine.cursor, engine.cast = cursor, engine.cast + cast
	engine.dirty = engine.dirty or cast > 0
	-- At high frame rates every frame would only make garbage; after a new tree it must be this one.
	if engine.dirty and (engine.force or state.time - engine.sentAt > 1 / 75) then
		engine.res.Hits:Upload(buffer.tostring(data), 0)
		engine.dirty, engine.force, engine.sentAt = false, false, state.time
	end
end
-- The tree and the samples must agree in the same frame on which parts are in the tree, or a part blinks out.
local function markOwners(engine)
	local data = engine.hits
	for cell, part in pairs(engine.owners) do
		local at = cell * 16 + 12
		local value = buffer.readf32(data, at)
		local has, wants = floor((value - 1) / 4) % 2 == 1, world.exact[part] == true
		if has ~= wants then buffer.writef32(data, at, value + (wants and 4 or -4)) end
	end
end

-- The camera is suddenly somewhere else: a round starts, a respawn, a cutscene. Nothing seen before fits, so forget it, look around with
-- several times the rays, and let the effects come back once most of the picture is known. Without this old samples blink for a second.
local function jumped(engine, eye)
	buffer.fill(engine.hits, 0, 0)
	engine.stamps, engine.owners, engine.reach, engine.queue = {}, {}, {}, {}
	engine.builder, engine.builtAt = nil, nil
	world.seen, world.seenCount = {}, 0
	engine.dirty, engine.force, engine.freshFor = true, true, 3
	engine.jumpAt, engine.jumps, engine.settled, engine.waiting, engine.trail, engine.pace = state.time, engine.jumps + 1, 0, true, 0, 0
end
local function stepTree(engine, eye, budget)
	local now = state.time
	if not engine.builder and (not engine.builtAt or now - engine.builtAt > (engine.changed and 0.5 or 2.5) or (eye - engine.builtFrom).Magnitude > 25) then
		engine.builtAt, engine.builtFrom, engine.changed = now, eye, false
		engine.builder = coroutine.create(function()
			return buildTree(eye, engine.limit, function()
				if os.clock() > engine.treeDeadline then coroutine.yield() end
			end)
		end)
	end
	if engine.builder then
		engine.treeDeadline = os.clock() + budget
		local ok, result = coroutine.resume(engine.builder)
		if not ok then
			engine.builder = nil
			error("geometry: " .. tostring(result), 0)
		elseif result then
			engine.builder = nil
			if result.statics > 0 then
				-- Always whole buffers: what a partial upload does to the rest is not known.
				engine.res.Boxes:Upload(buffer.tostring(result.boxes), 0)
				engine.res.Nodes:Upload(buffer.tostring(result.nodes), 0)
			end
			world.statics, world.dynamic, world.exact = result.statics, result.dynamic, result.exact
			world.at, world.order, engine.checked, engine.builds = result.at, result.order, 0, engine.builds + 1
			world.characters, world.crowd = result.characters, result.crowd
			markOwners(engine)
			engine.dirty, engine.force = true, true
			refreshFilter(engine)
		end
	end
	-- Doors and platforms: look at a few boxes a frame and rebuild early when one has moved.
	for _ = 1, min(#world.order, 24) do
		engine.checked = engine.checked % #world.order + 1
		local part = world.order[engine.checked]
		if not part.Parent or (part.Position - world.at[part].Position).Magnitude > 0.05 then engine.changed = true end
	end
	-- Moving boxes, with one ball around each character so rays can skip it whole.
	local moving, live, groups, first, owner = engine.moving, 0, 0, 0, nil
	local function close()
		if live == first then return end
		local centre, reach = Vector3.zero, 0
		for i = first, live - 1 do centre += engine.at[i] end
		centre /= live - first
		for i = first, live - 1 do reach = max(reach, (engine.at[i] - centre).Magnitude + engine.half[i]) end
		local at, w = 16 + groups * 32, buffer.writef32
		w(moving, at, centre.X) w(moving, at + 4, centre.Y) w(moving, at + 8, centre.Z) w(moving, at + 12, reach)
		w(moving, at + 16, first) w(moving, at + 20, live - first)
		groups += 1
		first = live
	end
	for _, row in ipairs(world.dynamic) do
		local part = row[1]
		if part.Parent and part.LocalTransparencyModifier < 0.5 then
			if row[4] ~= owner or live - first >= 16 then
				if groups < GROUPS - 1 then close() end
				owner = row[4]
			end
			writeBox(moving, HEAD_BYTES + live * BOX_BYTES, part, row[2], row[3])
			engine.at[live], engine.half[live] = part.Position, part.Size.Magnitude / 2
			live += 1
		end
	end
	close()
	local centre, wide = Vector3.zero, 0
	for g = 0, groups - 1 do centre += Vector3.new(buffer.readf32(moving, 16 + g * 32), buffer.readf32(moving, 20 + g * 32), buffer.readf32(moving, 24 + g * 32)) end
	if groups > 0 then centre /= groups end
	for g = 0, groups - 1 do
		local ball = Vector3.new(buffer.readf32(moving, 16 + g * 32), buffer.readf32(moving, 20 + g * 32), buffer.readf32(moving, 24 + g * 32))
		wide = max(wide, (ball - centre).Magnitude + buffer.readf32(moving, 28 + g * 32))
	end
	buffer.writef32(moving, 4, centre.X) buffer.writef32(moving, 8, centre.Y) buffer.writef32(moving, 12, centre.Z) buffer.writef32(moving, 40, wide)
	if live > 0 or engine.live > 0 then
		buffer.writef32(moving, 0, groups)
		engine.res.Movers:Upload(buffer.tostring(moving), 0)
	end
	engine.live = live
end

local function projectSun(cf, tall, aspect)
	local x, y, z = sun.dir:Dot(cf.RightVector), sun.dir:Dot(cf.UpVector), sun.dir:Dot(cf.LookVector)
	if z < 0.05 then return 0.5, 0.5, false end
	local sx, sy = 0.5 + 0.5 * x / (z * tall * aspect), 0.5 - 0.5 * y / (z * tall)
	return sx, sy, sx > -0.15 and sx < 1.15 and sy > -0.15 and sy < 1.15
end

local function sleepPasses(engine)
	for _, pass in ipairs(engine.passes) do
		if pass.visible then
			pass.shader.Visible = false
			pass.visible = false
		end
	end
end
local destroyNative
-- Measures, never changes anything: how many frames our camera is away from the one the picture was drawn with.
local function checkSync(engine)
	task.spawn(function()
		pcall(function()
			local shader = make(engine, "Shader")
			shader.Source, shader.Stage, shader.FullScreen, shader.Blend = HLSL.sync, "Scene", true, "Opaque"
			shader.Uniforms = { CamP = u.CamP }
			shader.Position, shader.Size, shader.RenderTarget, shader.ZIndex = Vector2.zero, engine.small.Size, engine.small, BASE_Z + 90
			compile(shader, "sync")
			local found, blank = {}, 0
			for _ = 1, 3000 do
				RunService.Heartbeat:Wait()
				if engine.dead or #found >= 9 or blank >= 9 then break end
				local now, old = u.CamP, u.OldP
				local step = Vector3.new(now[1] - old[1], now[2] - old[2], now[3] - old[3])
				shader:SetUniform("CamP", now)
				shader.Visible = step.Magnitude > 0.08 and step.Magnitude < 5
				engine.steady = shader.Visible and (engine.steady or 0) + 1 or 0
				if engine.steady > 6 then
					engine.steady = 0
					local data = engine.small:Readback()
					if type(data) == "string" and #data >= 8 then
						if half(data, 7) < 0.5 then blank += 1 else
							found[#found + 1] = Vector3.new(half(data, 1), half(data, 3), half(data, 5)):Dot(step) / step:Dot(step)
						end
					end
				end
			end
			if not engine.dead then shader.Visible = false end
			table.sort(found)
			if #found > 0 then
				log(string.format("camera offset %.2f frames (from %.2f to %.2f, %d samples)", found[floor((#found + 1) / 2)], found[1], found[#found], #found))
			elseif blank > 0 then log("camera offset unknown: the executor gives no camera") end
		end)
	end)
end
local WARM_FRAMES, PROVEN = 3, 8
-- Turns the passes on one after the other, so a start is never one big jump and the note names the pass that failed.
local function wake(engine, rawDt)
	if engine.awake < #engine.passes then
		engine.held += 1
		if engine.held >= WARM_FRAMES and rawDt < 0.25 then
			engine.awake += 1
			engine.held = 0
			engine.building = string.format("Starting %d of %d", engine.awake, #engine.passes)
			note("drawing " .. engine.passes[engine.awake].name)
		end
	elseif not engine.warm then
		engine.held += 1
		if engine.held >= WARM_FRAMES then
			engine.warm, engine.warmAt = true, state.time
			state.mode = "gpu"
			destroyNative()
			note("running")
			log(string.format("ray tracing ready quality=%s %dx%d in %.1fs", CFG.quality, engine.width, engine.height, os.clock() - engine.began))
		end
	elseif not engine.proven and state.time - engine.warmAt > PROVEN then
		engine.proven = true
		guard.crashes = 0
		note(nil)
		checkSync(engine)
	end
	if engine.proven and engine.reports < 12 and state.time > engine.reportAt then
		engine.reportAt, engine.reports = state.time + 30, engine.reports + 1
		log(string.format("fps %.0f, ray size %d%%, %.0f rays a frame, %d boxes, %d moving, %d rebuilds, cpu %.2f ms, %d late cameras, %d jumps, weather %s", state.fps, engine.speed * 100,
			engine.cast / max(engine.tick - engine.castTick, 1), world.statics, engine.live, engine.builds, engine.cpu, engine.late, engine.jumps, state.weatherNow))
		engine.cast, engine.castTick = 0, engine.tick
	end
end
-- Long frames in a row mean the graphics card is close to being reset by Windows. Stop before that.
local function watch(engine, rawDt)
	if rawDt < 0.7 then
		if state.time - engine.stallAt > 12 then engine.stalls = 0 end
		return
	end
	engine.stalls += rawDt > 1.6 and 2 or 1
	engine.stallAt = state.time
	engine.speedAt, engine.fullFps = 4, nil
	log(string.format("long frame %.1fs at %s", rawDt, engine.warm and "running" or engine.building))
	if engine.stalls >= 4 then error("the graphics card could not keep up", 0) end
end

-- Readback waits for the card, so it runs beside the frames. When it fails the built-in values stay in use.
local function measure(engine)
	if not CFG.adapt or engine.metering or state.time < engine.meterAt or engine.awake < #engine.passes then return end
	engine.metering, engine.meterAt = true, state.time + 0.35
	task.spawn(function()
		local ok, reason = pcall(function()
			local data = engine.res.Meter:Readback()
			if engine.dead or type(data) ~= "string" or #data < 32 then return end
			local v = {}
			for i = 1, 16 do v[i] = half(data, i * 2 - 1) end
			readSense(v)
		end)
		engine.metering = false
		if not ok and not engine.dead then
			engine.meterAt = math.huge
			log("picture measuring is off: " .. tostring(reason))
		end
	end)
end
local function setCamera(engine, cf, tall, aspect)
	local eye, right, up, look = cf.Position, cf.RightVector, cf.UpVector, cf.LookVector
	setU("CamP", eye.X, eye.Y, eye.Z, tall)
	setU("CamR", right.X, right.Y, right.Z, aspect)
	setU("CamU", up.X, up.Y, up.Z, 0)
	setU("CamF", look.X, look.Y, look.Z, state.time % 3600)
	engine.sentCamera, engine.sentTall = cf, tall
end
local CAMERA = { "CamP", "CamR", "CamU", "CamF" }
-- Some games move their camera after every render step, for shake or a camera of their own. Rays through yesterday's camera
-- do not fit the picture and flicker at every edge, so the camera is read again as late as possible.
local function lateCamera()
	local engine, camera = gpu, workspace.CurrentCamera
	if not (engine and engine.ready and engine.sentCamera and camera) or engine.wantWidth then return end
	local cf, tall = camera.CFrame, math.tan(math.rad(camera.FieldOfView) / 2)
	if cf == engine.sentCamera and tall == engine.sentTall then return end
	setCamera(engine, cf, tall, engine.width / engine.height)
	engine.late += 1
	for _, pass in ipairs(engine.passes) do
		if pass.visible then
			for _, name in ipairs(CAMERA) do
				if pass.sent[name] and pass.sent[name] ~= uVersion[name] then
					pass.shader:SetUniform(name, u[name])
					pass.sent[name] = uVersion[name]
				end
			end
		end
	end
end

local function stepGpu(engine, dt)
	local camera = workspace.CurrentCamera
	local cf, eye = camera.CFrame, camera.CFrame.Position
	local quality, width, height = engine.quality, viewport()
	local scale = clamp(quality[1] * engine.speed, 0.16, 1)
	if width ~= engine.width or height ~= engine.height then
		-- While the window is dragged or minimised nothing is drawn; new textures are made once it holds still.
		if engine.wantWidth ~= width or engine.wantHeight ~= height then
			engine.wantWidth, engine.wantHeight, engine.wantAt = width, height, state.time + 0.2
			sleepPasses(engine)
		end
		if state.time < engine.wantAt or width < 200 or height < 120 then return end
		resizeGpu(engine, width, height, scale)
		engine.wantWidth = nil
	else
		engine.wantWidth = nil -- minimised and back at the old size
		if math.abs(scale - engine.scale) > 0.001 then resizeGpu(engine, width, height, scale) end
	end
	local tall, aspect = math.tan(math.rad(camera.FieldOfView) / 2), width / height
	local weather = CFG.weatherAmount / 100
	local wet = CFG.wetGround and state.wet or 0

	for _, name in ipairs({ "P", "R", "U", "F" }) do local now = u["Cam" .. name] setU("Old" .. name, now[1], now[2], now[3], now[4]) end
	setCamera(engine, cf, tall, aspect)
	if engine.first then
		for _, name in ipairs({ "P", "R", "U", "F" }) do local now = u["Cam" .. name] setU("Old" .. name, now[1], now[2], now[3], now[4]) end
		engine.first = false
	end
	setU("Wx", state.rain, state.snow, wet, (state.rain + state.snow + wet + state.cover) > 0.01 and 1 or 0)
	local frame = os.clock()
	if not engine.params then refreshFilter(engine) end
	if engine.lastEye and (eye - engine.lastEye).Magnitude > 25 then jumped(engine, eye) end
	local hurry = state.time - engine.jumpAt < 0.35 and 4 or 1
	stepTree(engine, eye, quality[7] / 1000 * 0.45 * hurry)
	castGrid(engine, camera, os.clock() + quality[7] / 1000 * (engine.speed < 0.7 and 0.6 or 1) * max(hurry, (1 + 0.5 * smooth(0.3, 1.5, engine.pace)) * clamp(dt * 90, 1, 1.5)))
	if engine.waiting and (not engine.builder or state.time - engine.jumpAt > 0.6) and state.time - engine.jumpAt > 0.1 then engine.waiting = false end
	if not engine.waiting then engine.settled = min(engine.settled + dt / 0.35, 1) end
	engine.cpu = toward(engine.cpu, (os.clock() - frame) * 1000, dt, 0.5)

	engine.frame = (engine.frame + 1) % 4096
	measure(engine)
	setU("SunD", sun.dir.X, sun.dir.Y, sun.dir.Z, sun.power)
	setU("SunC", sun.colour[1], sun.colour[2], sun.colour[3], sun.night and clamp(sun.power * 5, 0, 1) * (1 - state.fog) or 0)
	setU("SkyT", sun.top[1], sun.top[2], sun.top[3], 0)
	setU("SkyH", sun.low[1], sun.low[2], sun.low[3], 0)
	engine.trail = max(engine.pace, engine.trail * 0.95) -- old samples outlast the run
	setU("Grid", engine.side, engine.trail > 0.12 and engine.trail or 0, clamp(dt * 60, 0.2, 3), 0) -- z: memory runs on time, not on frames
	if engine.fresh ~= engine.sizes then engine.fresh, engine.freshFor = engine.sizes, 3 end
	engine.freshFor = max(engine.freshFor - (engine.waiting and 0 or 1), 0)
	setU("Dyn", engine.freshFor > 0 and 1 or 0, quality[2], quality[3], engine.frame)
	local trace = engine.res.Raw.Size
	setU("Rt", width, height, trace.X, trace.Y)

	-- Slow helpers: fog floor, focus distance and whether the sun is in view. One ray each, four times a second.
	if state.time > engine.lookAt then
		engine.lookAt = state.time + 0.25
		local down = workspace:Raycast(eye, Vector3.new(0, -400, 0), engine.params)
		engine.floorGoal = down and down.Position.Y or eye.Y - 12
		local ahead = CFG.focus and workspace:Raycast(eye, cf.LookVector * 600, engine.params)
		engine.focusGoal = ahead and ahead.Distance or 600
		engine.sunClear = sun.power > 0.05 and sense.disc and not workspace:Raycast(eye, sun.dir * 1500, engine.params)
	end
	engine.floor = engine.floor and toward(engine.floor, engine.floorGoal, dt, 0.8) or engine.floorGoal
	engine.focus = toward(engine.focus, engine.focusGoal, dt, 0.18)
	local sunX, sunY, inView = projectSun(cf, tall, aspect)
	engine.flare = toward(engine.flare, inView and engine.sunClear and sun.power or 0, dt, 0.12)

	-- Rays need the sun in front of the camera, not in the picture: they fade out while it leaves.
	local reach = max(math.abs(sunX - 0.5), math.abs(sunY - 0.5))
	local ahead = sun.dir:Dot(cf.LookVector) > 0.05 and 1 - smooth(0.55, 1.05, reach) or 0
	engine.rays = CFG.shafts and 1.5 * (sense.known and clamp(2 ^ (sense.usual + 2.9), 0.10, 1) or 0.7) * sun.beam * ahead * tune.rays * (sense.disc and 1 or 0.4) * CFG.shaftAmount / 100 or 0
	-- Beams traced through the air cost a lot and show little without fog, so only the two best qualities have them in clear weather.
	local traced = CFG.shafts and quality[4] >= 18
	local shaftsOn = traced or state.fog > 0.01
	setU("Fog", (traced and 0.00085 or 0) * sense.haze * tune.rays * CFG.shaftAmount / 100 + state.fog * 0.0060, engine.floor, state.fog, quality[4])
	local calm = (1 - 0.35 * smooth(1.2, 4, engine.pace)) * smooth(0, 1, engine.settled)
	setU("Amt", CFG.light and CFG.lightAmount / 100 * calm or 0, CFG.reflections and CFG.reflectAmount / 100 * calm or 0, shaftsOn and 1 or 0, 0)
	setU("Wy", state.cover, CFG.lensDrops and min(state.rain * weather, 1) or 0, CFG.wetGround and 1 or 0, state.wind)
	setU("Wy2", state.flash, state.dim * (sun.night and 0.3 or 1), clamp(state.rain * 1.6 + state.snow * 1.25 + state.fog * 0.7, 0, 0.96), 0)
	local look = LOOKS[CFG.look]
	-- Every game starts somewhere else: dark ones open up, flat ones get contrast, grey ones colour, loud ones stay as they are.
	local on = CFG.adapt and sense.known
	local overcast = clamp(state.rain + state.snow + state.fog, 0, 1)
	local ev, contrast, colour = tune.light, tune.contrast, tune.colour
	local detail = CFG.detail / 100 * tune.relief
	local usual = on and mix(sense.usual, sense.mean, 0.6) or -3
	local goal, pull = on and clamp(mix(-2.7, usual, 0.45), -5, -2.2) or -3, (on and 0.32 or 0.12) + 0.22 * overcast
	-- Contrast turns around where the average ends up after all lifting. A middle above it would darken the whole picture.
	local lands = sense.mean + ev + look[1] + clamp((goal - sense.mean) * pull, -1, 1.2)
	setU("Ada", on and clamp((2 ^ lands) ^ (1 / 2.2) * 0.95, 0.10, 0.5) or 0.36, goal, 0.30 * detail, pull)
	local rush = (1 - 0.5 * smooth(1.2, 4, engine.pace)) * smooth(0, 1, engine.settled) -- at a sprint the detail is unseen and its errors are not
	setU("Srf", 1.5 * detail * rush, (CFG.light and 0.9 or 0) * (1 - overcast) * smooth(0, 1, engine.settled), on and clamp(2 ^ sense.mean, 0.012, 0.12) or 0.12, 0.30 * min(sun.power * 1.4, 1) * (sun.night and 0 or 1) * (1 - overcast))
	setU("Blm", on and clamp(2 ^ (sense.mean + 2.7), 0.16, 0.92) or 0.55, sun.night and 1.4 or clamp(1.1 - 2 ^ (sense.mean + 0.6) * 0.8, 0.45, 1), 0, 0)
	setU("Gr0", look[1] + CFG.brightness / 100 + ev, (look[2] + contrast) * (1 + CFG.contrast / 125), (look[3] + colour) * (1 + CFG.colour / 60), look[4] + CFG.warmth / 60)
	setU("Gr1", look[5][1], look[5][2], look[5][3], look[6])
	setU("Gr2", look[7][1], look[7][2], look[7][3], look[8] * CFG.glow / 50 * tune.glow)
	setU("Gr3", CFG.driverSharpen and 0 or CFG.sharpness / 100 * tune.sharp, look[9], CFG.grain and 1 or look[10], CFG.focus and 1 or 0)
	setU("Mix", state.fade * CFG.strength / 100, CFG.compare and 1 or 0, engine.focus, 0)
	setU("Sun2", sunX, sunY, engine.flare, engine.rays)

	for index, pass in ipairs(engine.passes) do
		local shader, wanted = pass.shader, true
		if pass.on == "glow" then wanted = CFG.glow > 0 elseif pass.on == "rays" then wanted = engine.rays > 0.001 elseif pass.on == "falling" then wanted = state.rain + state.snow > 0.001 elseif pass.on then wanted = CFG[pass.on] end
		if pass.name == "meter" then
			wanted = CFG.adapt and (engine.metering or state.time > engine.meterAt - 0.12)
		elseif pass.name == "follow" then
			wanted = engine.trail > 0.12
		elseif pass.name == "fogblur" or pass.name == "shafts" then
			wanted = shaftsOn -- the last pass ignores their picture while they sleep
		end
		wanted = wanted and index <= engine.awake
		if wanted then
			for _, name in ipairs(pass.uses) do
				if pass.sent[name] ~= uVersion[name] then
					shader:SetUniform(name, u[name])
					pass.sent[name] = uVersion[name]
				end
			end
			if pass.stepped and pass.sizes ~= engine.sizes then
				pass.sizes = engine.sizes
				local from = pass.glow and engine.res[pass.glow].Size or trace
				shader:SetUniform("Step", { pass.step or 0, 1 / from.X, 1 / from.Y, 0 })
			end
		end
		if pass.visible ~= wanted then
			shader.Visible = wanted
			pass.visible = wanted
		end
	end
	if state.time > engine.checkAt then
		engine.checkAt = state.time + 2
		for _, pass in ipairs(engine.passes) do
			local problem = pass.shader.LastError
			if type(problem) == "string" and problem ~= "" then error(pass.name .. ": " .. problem, 0) end
		end
	end
end

-- Lowers the ray resolution, never the picture, when the game drops under the wanted frame rate.
local SPEEDS = { 1, 0.8, 0.64, 0.5 }
local function stepSpeed(engine, dt)
	if not CFG.autoSpeed then
		if guard.crashes == 0 then engine.speed, engine.speedAt = 1, 1 end -- after a crash it stays small until it has proven itself
		return
	end
	if state.fps < CFG.minFps * 0.95 then
		engine.slow, engine.quick = engine.slow + dt, 0
	elseif state.fps > CFG.minFps * 1.3 then
		engine.slow, engine.quick = 0, engine.quick + dt
	elseif state.fps > CFG.minFps * 0.98 then
		-- A frame rate cap can hide the spare power, so try again now and then.
		engine.slow, engine.quick = 0, engine.quick + dt * 0.3
	else
		engine.slow, engine.quick = 0, 0
	end
	if engine.slow > 2 and engine.speedAt < #SPEEDS and state.time > engine.lockUntil then
		if engine.speedAt == 1 then engine.fullFps = state.fps end
		engine.speedAt += 1
		engine.slow = 0
		engine.patience = min(engine.patience * 2, 120) -- a step that had to be taken back is retried later each time
	elseif engine.slow > 2 and engine.speedAt == #SPEEDS and engine.fullFps and state.fps < engine.fullFps * 1.05 then
		-- Half the rays and no gain: the game's own scripts are the limit, so give the detail back.
		log(string.format("fewer rays did not help (%.0f to %.0f fps); full detail for %d s", engine.fullFps, state.fps, engine.lock))
		engine.speedAt, engine.slow, engine.fullFps = 1, 0, nil
		engine.lockUntil, engine.lock = state.time + engine.lock, min(engine.lock * 2, 240)
	elseif engine.quick > engine.patience and engine.speedAt > 1 then
		engine.speedAt -= 1
		engine.quick = 0
	end
	if engine.speed ~= SPEEDS[engine.speedAt] and engine.warm then
		log(string.format("ray size %d%% to %d%% at %.0f fps", engine.speed * 100, SPEEDS[engine.speedAt] * 100, state.fps))
	end
	engine.speed = SPEEDS[engine.speedAt]
end

local function newGpu()
	local engine = {
		all = {}, res = {}, passes = {}, speed = 1, speedAt = 1, slow = 0, quick = 0, patience = 8, lock = 60, lockUntil = 0, queue = {}, swept = 0, jumpAt = -10, jumps = 0, settled = 1, waiting = false, freshFor = 0, frame = 0, cursor = 0, tick = 0, cast = 0, builds = 0, late = 0, reports = 0, reportAt = 0, castTick = 0, checked = 0, sentAt = -1, meterAt = 0, hidden = {}, known = {}, stamps = {}, reach = {}, pace = 0, trail = 0, owners = {}, at = {}, half = {},
		sizes = 0, awake = 0, held = 0, stalls = 0, stallAt = 0, began = os.clock(),
		plain = state.plain, live = 0, cpu = 0, lookAt = 0, checkAt = 0, focus = 60, focusGoal = 60, flare = 0, rays = 0, first = true, building = "Getting ready",
	}
	if guard.crashes > 0 then engine.speed, engine.speedAt = 0.5, 4 end -- after a crash, start small and grow
	local quality = QUALITY[CFG.quality]
	engine.hits, engine.moving = buffer.create(quality[5] * quality[5] * 16), buffer.create(HEAD_BYTES + DYNAMIC * BOX_BYTES)
	world.statics, world.dynamic, world.seen, world.seenCount, world.exact, world.at, world.order = 0, {}, {}, 0, {}, {}, {}
	world.characters, world.crowd = {}, {}
	return engine
end

--==========================================================================
-- Roblox engine: the same looks and weather with Roblox's own effects
--==========================================================================
local native
function destroyNative()
	local old = native
	native = nil
	if not old then return end
	table.clear(ours)
	for _, object in pairs(old.objects) do pcall(function() object:Destroy() end) end
end
local function newNative()
	native = { objects = {}, covered = false, coverAt = 0, bare = Lighting:FindFirstChildOfClass("Atmosphere") == nil }
	local function add(name, class, parent)
		if not native then return end
		local ok, object = pcall(Instance.new, class)
		if not ok then return end
		pcall(function() object.Parent = parent end)
		native.objects[name] = object
		ours[object] = true
	end
	local camera = workspace.CurrentCamera
	add("grade", "ColorCorrectionEffect", camera)
	add("bloom", "BloomEffect", camera)
	add("rays", "SunRaysEffect", camera)
	add("focus", "DepthOfFieldEffect", camera)
	native.add = add
	add("cloud", "Part", camera)
	local cloud = native.objects.cloud
	if not cloud then return end
	cloud.Anchored, cloud.CanCollide, cloud.CanTouch, cloud.CanQuery = true, false, false, false
	cloud.Transparency, cloud.Size = 1, Vector3.new(70, 1, 70)
	for _, name in ipairs({ "rain", "snow" }) do
		add(name, "ParticleEmitter", cloud)
		local e = native.objects[name]
		if e then
			local rain = name == "rain"
			e.EmissionDirection, e.Rate, e.LightInfluence = Enum.NormalId.Bottom, 0, 0.6
			e.Lifetime = NumberRange.new(rain and 0.8 or 7)
			e.Speed = rain and NumberRange.new(75, 90) or NumberRange.new(5, 8)
			e.Size = NumberSequence.new(rain and 0.5 or 0.28)
			e.Squash = NumberSequence.new(rain and 3 or 0)
			e.Orientation = rain and Enum.ParticleOrientation.FacingCameraWorldUp or Enum.ParticleOrientation.FacingCamera
			e.Transparency = NumberSequence.new(rain and 0.7 or 0.15)
			e.Color = ColorSequence.new(Color3.fromRGB(215, 226, 240))
			e.SpreadAngle = rain and Vector2.new(2, 2) or Vector2.new(25, 25)
			e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		end
	end
end
local function stepNative()
	local o, look, camera = native.objects, LOOKS[CFG.look], workspace.CurrentCamera
	local k, eye = state.fade * CFG.strength / 100, camera.CFrame.Position
	if CFG.compare then k = 0 end
	local cool = state.rain * 0.10 + state.snow * 0.05
	local warmth = look[4] + CFG.warmth / 60 - cool
	if o.grade then
		if o.grade.Parent ~= camera then
			for _, name in ipairs({ "grade", "bloom", "rays", "focus", "cloud" }) do if o[name] then o[name].Parent = camera end end
		end
		o.grade.Brightness = ((look[1] + CFG.brightness / 100) * 0.35 + max(look[2] - 1, 0) * 0.22 - state.dim * 0.28 + state.flash * 0.35) * k
		o.grade.Contrast = ((look[2] - 1) * 0.9 + CFG.contrast / 125) * k
		o.grade.Saturation = ((look[3] - 1) + CFG.colour / 60 - state.rain * 0.18 - state.fog * 0.12) * k
		local tint = look[7]
		local most = max(tint[1] * (1 + warmth * 0.12), tint[2], tint[3] * (1 - warmth * 0.22)) -- a tint may only colour, not darken
		o.grade.TintColor = Color3.new(1, 1, 1):Lerp(Color3.new(clamp(tint[1] * (1 + warmth * 0.12) / most, 0, 1),
			clamp(tint[2] / most, 0, 1), clamp(tint[3] * (1 - warmth * 0.22) / most, 0, 1)), k)
	end
	if o.bloom then o.bloom.Intensity, o.bloom.Size, o.bloom.Threshold = 0.75 * look[8] * CFG.glow / 50 * tune.glow * k, 40, 1.05 end
	if o.rays then o.rays.Intensity, o.rays.Spread = CFG.shafts and 0.24 * CFG.shaftAmount / 100 * tune.rays * sun.beam * k or 0, 1 end
	if o.focus then
		o.focus.Enabled = CFG.focus and k > 0
		o.focus.FarIntensity, o.focus.NearIntensity, o.focus.InFocusRadius, o.focus.FocusDistance = 0.35 * k, 0, 45, 25
	end
	-- Haze only in fog, rain and snow. In clear weather it lays grey over everything.
	local murk = clamp(state.fog + state.rain * 0.3 + state.snow * 0.3, 0, 1)
	if native.bare and murk > 0.02 and not o.air then
		native.add("air", "Atmosphere", Lighting)
	elseif o.air and murk <= 0.02 then
		ours[o.air] = nil
		o.air:Destroy()
		o.air = nil
	end
	if o.air then
		o.air.Density = (0.10 + murk * 0.50) * k
		o.air.Haze = murk * 4 * k
		o.air.Color = Color3.new(clamp(sun.low[1], 0, 1), clamp(sun.low[2], 0, 1), clamp(sun.low[3], 0, 1))
	end
	if o.cloud then
		if state.time > native.coverAt then
			native.coverAt = state.time + 0.3
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { o.cloud, lp and lp.Character }
			native.covered = workspace:Raycast(eye, Vector3.new(0, 120, 0), params) ~= nil
		end
		o.cloud.CFrame = CFrame.new(eye + Vector3.new(0, 34, 0))
		local open = native.covered and 0 or 1
		if o.rain then o.rain.Rate = state.rain * 900 * open * k end
		if o.snow then o.snow.Rate = state.snow * 380 * open * k end
	end
end

--==========================================================================
-- Run loop
--==========================================================================
local BIND = "R3ST_Shaders"
local bound, starting, lateConnections = false, 0, {}
local function stopAll()
	starting += 1
	if bound then
		pcall(function() RunService:UnbindFromRenderStep(BIND) end)
		bound = false
	end
	for _, connection in ipairs(lateConnections) do connection:Disconnect() end
	lateConnections = {}
	destroyGpu()
	destroyNative()
	note(nil)
	releaseClock()
	state.running, state.mode, state.detail, state.fade = false, "off", "Ready", 0
end
local function useNative(reason)
	destroyGpu()
	if not native then newNative() end
	state.mode = "native"
	state.detail = "Roblox effects. This executor has no GPU shaders."
	note(nil)
	log("using Roblox effects: " .. reason)
end
local startGpu
function startGpu()
	starting += 1
	local mine = starting
	destroyGpu()
	local engine = newGpu()
	gpu = engine
	state.mode, state.detail = "loading", engine.building
	note("preparing")
	task.spawn(function()
		local ok, reason = pcall(buildGpu, engine)
		if mine ~= starting or gpu ~= engine then return end
		if not ok and not engine.plain and (MEMORY[engine.step] or engine.step == "mask") then
			-- These two passes feed each other. Without them the light is only a little grainier.
			state.plain = true
			log("light history is off: " .. tostring(reason))
			return startGpu()
		end
		if ok then
			state.detail = engine.building -- wake() finishes the start
		else
			logErr("GPU shaders stopped: " .. tostring(reason))
			useNative(tostring(reason))
			state.detail = "Roblox effects. GPU shaders failed; see shaders.log."
		end
	end)
end
local function frame(dt)
	if not state.running or not workspace.CurrentCamera then return end -- some games swap the camera object
	local rawDt = dt
	dt = clamp(dt, 0.0005, 0.25)
	state.time += dt
	state.fps = toward(state.fps, 1 / dt, dt, 0.6)
	local ok, reason = pcall(function()
		stepClock(dt)
		stepWeather(dt, state.jump)
		state.jump = false
		stepSense(dt)
		stepLight()
		if state.mode ~= "loading" then
			local rate = dt / 0.35
			state.fade = clamp(state.fade + (CFG.on and rate or -rate), 0, 1)
		end
		if native then stepNative() end
		if gpu and gpu.ready then
			if gpu.qualityName ~= CFG.quality then return startGpu() end
			watch(gpu, rawDt)
			stepSpeed(gpu, dt)
			wake(gpu, rawDt)
			stepGpu(gpu, dt)
			state.detail = not gpu.warm and gpu.building or string.format("Ray tracing at %d x %d, %d objects", gpu.res.Raw.Size.X, gpu.res.Raw.Size.Y, world.statics + gpu.live)
		elseif gpu then
			state.detail = gpu.building
		end
	end)
	if not ok then
		logErr("frame stopped: " .. tostring(reason))
		if gpu then
			useNative("frame error")
			state.detail = "Roblox effects. GPU shaders stopped: " .. tostring(reason)
		else
			stopAll()
			state.detail = "Stopped after an error; see shaders.log."
		end
	elseif not CFG.on and state.fade <= 0 then
		stopAll()
	end
end
local function start()
	if state.running then return end
	state.running, state.jump, state.fade = true, true, 0
	detectAt, strikeAt, strikeStart = 0, 0, state.time - 10
	if guard.crashes >= 2 then
		useNative(string.format("the GPU version closed the game %d times", guard.crashes))
		state.detail = "Roblox effects. The GPU version closed the game twice. Pick a quality on the Speed tab to try it again."
	elseif gpuSupported() then startGpu() else useNative("no GPU shader support") end
	RunService:BindToRenderStep(BIND, Enum.RenderPriority.Last.Value + 1000000, frame)
	bound = true
	lateConnections[#lateConnections + 1] = workspace.DescendantAdded:Connect(function(part)
		if part:IsA("BasePart") then born[part] = state.time end
	end)
	for _, name in ipairs({ "RenderStepped", "PreAnimation" }) do
		pcall(function()
			lateConnections[#lateConnections + 1] = RunService[name]:Connect(function()
				if not state.running then return end
				local fine, reason = pcall(lateCamera)
				if not fine and gpu then
					logErr("late camera: " .. tostring(reason))
					useNative("camera error")
				end
			end)
		end)
	end
end
local function setOn(on)
	if not state.alive then return false, "Shaders are unloaded" end
	CFG.on = on and true or false
	saveSoon()
	if CFG.on then
		start()
	elseif state.mode == "loading" then
		stopAll()
	end
	log("switched " .. (CFG.on and "on" or "off"))
	return true, CFG.on and "Shaders on" or "Shaders off"
end
-- For Admin and the page. Names are matched without case, so "shaders golden" works.
local function set(key, value)
	if CFG[key] == nil then return false, "No such setting" end
	if CHOICES[key] then
		for _, name in ipairs(CHOICES[key]) do
			if string.lower(name) == string.lower(tostring(value)) then
				CFG[key] = name
				saveSoon()
				if key == "quality" and guard.crashes >= 2 then
					guard.crashes = 1 -- asked for again: one more try, small first
					if state.running and gpuSupported() then startGpu() end
				end
				return true, name
			end
		end
		return false, "Pick one of: " .. table.concat(CHOICES[key], ", ")
	elseif RANGE[key] then
		value = tonumber(value)
		if not value or value ~= value then return false, "Needs a number" end
		CFG[key] = clamp(value, RANGE[key][1], RANGE[key][2])
	elseif type(value) == type(CFG[key]) then
		if key == "on" then return setOn(value) end
		CFG[key] = value
	else
		return false, "Wrong kind of value"
	end
	saveSoon()
	return true, tostring(CFG[key])
end
-- One word from Admin: a look, a weather, a time of day or a quality.
local function pick(word)
	word = string.lower(word)
	for _, key in ipairs({ "look", "weather", "clock", "quality" }) do
		for _, name in ipairs(CHOICES[key]) do
			if string.lower(name) == word then
				set(key, name)
				if not CFG.on then setOn(true) end
				return true, name
			end
		end
	end
	return false, "Unknown. Try: golden, rain, snow, storm, night, ultra"
end

--==========================================================================
-- Hub page
--==========================================================================
local HOST = type(G.__R3ST_HOST) == "table" and typeof(G.__R3ST_HOST.host) == "Instance" and G.__R3ST_HOST or nil
local shell
local guiConnections = {}
local SWATCH = {
	Natural = { { 116, 170, 222 }, { 104, 148, 92 } }, Cinematic = { { 24, 74, 92 }, { 214, 138, 74 } },
	Vivid = { { 32, 142, 255 }, { 255, 92, 122 } }, Golden = { { 255, 196, 92 }, { 176, 84, 74 } },
	Moody = { { 92, 104, 118 }, { 30, 34, 42 } }, Dream = { { 246, 190, 226 }, { 142, 158, 240 } },
}
local function rgb(row) return Color3.fromRGB(row[1], row[2], row[3]) end

local function buildGui()
	local Kit = HOST and HOST.ui
	if type(Kit) ~= "table" then log("open this module from the Hub") return end
	shell = Kit.moduleShell({ id = "shaders", title = "Shaders", version = BUILD_VERSION, subtitle = "Ray traced light, weather and colour",
		hostGlobal = HOST, conns = guiConnections, tabs = { "Look", "Weather", "Light", "Speed" }, icon = "eye", cfg = CFG,
		save = writeConfig, onUnload = function() return G[GKEY].destroy() end })
	local W, COL, new = shell.W, Kit.COL, Kit.new
	local pages = {}
	for _, name in ipairs({ "Look", "Weather", "Light", "Speed" }) do pages[name] = shell.page(name) end

	-- A grid of choices. Each one can carry a two-colour swatch so a look is recognised before its name is read.
	local function choices(page, key, perRow, height, swatches, text)
		local names, cells = CHOICES[key], {}
		for i, name in ipairs(names) do
			local column = (i - 1) % perRow
			if column == 0 then cells.row = W.row(page, height + 8) end
			local cell = new("TextButton", { Name = "Choice_" .. name, Text = "", AutoButtonColor = false, BorderSizePixel = 0, BackgroundColor3 = COL.row,
				Position = UDim2.new(column / perRow, column * 8 / perRow, 0, 0), Size = UDim2.new(1 / perRow, -(perRow - 1) * 8 / perRow, 0, height) }, cells.row)
			Kit.corner(cell, Kit.RADIUS.control)
			local edge = Kit.stroke(cell, COL.line)
			local left = 0
			if swatches then
				local patch = new("Frame", { BackgroundColor3 = COL.white, BorderSizePixel = 0, Position = UDim2.fromOffset(8, 8), Size = UDim2.new(1, -16, 0, height - 40) }, cell)
				Kit.corner(patch, Kit.RADIUS.small)
				new("UIGradient", { Rotation = 24, Color = ColorSequence.new(rgb(swatches[name][1]), rgb(swatches[name][2])) }, patch)
				left = height - 30
			end
			local label = Kit.label(cell, name, Kit.TYPE.small, COL.text, 0, left, 0, swatches and 22 or height, Enum.TextXAlignment.Center)
			label.Size = UDim2.new(1, 0, 0, swatches and 22 or height)
			Kit.role(label, "control")
			Kit.interactive(cell, edge, COL.row, { edge = function() return CFG[key] == name and COL.accent or COL.line end })
			cell.Activated:Connect(function()
				set(key, name)
				cells.paint()
			end)
			cells[name] = { edge = edge, label = label, cell = cell }
		end
		local shown
		function cells.paint()
			if shown == CFG[key] then return end
			shown = CFG[key]
			for _, name in ipairs(names) do
				local cell, on = cells[name], name == shown
				Kit.tween(cell.edge, { Color = on and COL.accent or COL.line, Thickness = on and 2 or 1 }, Kit.MOTION.fast)
				Kit.tween(cell.label, { TextColor3 = on and COL.accentText or COL.text }, Kit.MOTION.fast)
				Kit.tween(cell.cell, { BackgroundColor3 = on and COL.accentSoft or COL.row }, Kit.MOTION.fast)
			end
		end
		cells.paint()
		guiConnections[#guiConnections + 1] = RunService.Heartbeat:Connect(function()
			if shown ~= CFG[key] and page.Visible then cells.paint() end
		end)
		if text then W.statusRow(page, text) end
	end

	-- Preview: a small landscape that shows the time, weather and look now in use.
	local look = pages.Look
	W.section(look, "Shaders")
	local scene = new("Frame", { Name = "Preview", BackgroundColor3 = COL.white, BorderSizePixel = 0, ClipsDescendants = true,
		Size = UDim2.new(1, 0, 0, 128) }, W.row(look, 136))
	Kit.corner(scene, Kit.RADIUS.control)
	local sky = new("UIGradient", { Rotation = 90 }, scene)
	local disc = new("Frame", { Name = "Disc", BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(26, 26) }, scene)
	Kit.corner(disc, Kit.RADIUS.pill)
	local halo = new("Frame", { Name = "Halo", BorderSizePixel = 0, BackgroundTransparency = 0.82, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(54, 54) }, disc)
	Kit.corner(halo, Kit.RADIUS.pill)
	local hills = {}
	for i, row in ipairs({ { 0.18, 210, 96 }, { 0.62, 300, 104 }, { 0.98, 230, 88 }, { 0.36, 420, 128 } }) do
		local hill = new("Frame", { Name = "Hill" .. i, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(row[1], 0, 0, row[3]), Size = UDim2.fromOffset(row[2], row[2]) }, scene)
		Kit.corner(hill, Kit.RADIUS.pill)
		hills[i] = hill
	end
	hills[4].Position = UDim2.new(0.36, 0, 0, 104)
	local drops = {}
	for i = 1, 26 do
		drops[i] = new("Frame", { Name = "Drop", BorderSizePixel = 0, BackgroundColor3 = COL.white, BackgroundTransparency = 1, Size = UDim2.fromOffset(1, 10) }, scene)
	end
	local caption = Kit.label(scene, "", Kit.TYPE.small, COL.white, 12, 100, 0, 20)
	caption.Size = UDim2.new(1, -24, 0, 20)
	Kit.role(caption, "control")
	local previewClock, previewAt = Lighting.ClockTime, 0
	local function paintPreview(dt)
		previewAt += dt
		local goal = CLOCKS[CFG.clock] or Lighting.ClockTime
		previewClock = (previewClock + ((goal - previewClock + 12) % 24 - 12) * (Kit.reduceMotion and 1 or 1 - math.exp(-dt * 4))) % 24
		local high = math.sin((previewClock - 6) / 12 * math.pi)
		local day, gold = smooth(-0.15, 0.35, high), smooth(-0.3, 0.05, high) * (1 - smooth(0.15, 0.6, high))
		local goals = WEATHERS[state.running and state.weatherNow or WEATHERS[CFG.weather] and CFG.weather or "Clear"]
		local grey = clamp(goals[1] * 0.6 + goals[3] * 0.6 + goals[2] * 0.3, 0, 0.85)
		local chosen = LOOKS[CFG.look]
		local function tone(r, g, b)
			local y = r * 0.3 + g * 0.59 + b * 0.11
			r, g, b = mix(r, y * 0.85, grey), mix(g, y * 0.87, grey), mix(b, y * 0.92, grey)
			if CFG.on then
				local s, w = chosen[3], chosen[4]
				r, g, b = mix(y, r, s) * chosen[7][1] * (1 + w * 0.3), mix(y, g, s) * chosen[7][2], mix(y, b, s) * chosen[7][3] * (1 - w * 0.4)
			end
			return Color3.new(clamp(r, 0, 1), clamp(g, 0, 1), clamp(b, 0, 1))
		end
		sky.Color = ColorSequence.new(tone(mix(0.04, 0.28, day), mix(0.06, 0.55, day), mix(0.16, 0.88, day)),
			tone(mix(0.10, 0.70, day) + gold * 0.35, mix(0.13, 0.82, day) - gold * 0.12, mix(0.28, 0.92, day) - gold * 0.40))
		local night = high < 0
		local arc = night and ((previewClock + 6) % 24) / 12 or (previewClock - 6) / 12
		disc.Position = UDim2.new(clamp(arc, 0, 1) * 0.84 + 0.08, 0, 0, 98 - math.abs(high) * 72)
		disc.BackgroundColor3 = night and Color3.fromRGB(226, 232, 250) or Color3.fromRGB(255, floor(238 - gold * 60), floor(190 - gold * 90))
		disc.BackgroundTransparency, halo.BackgroundColor3 = grey * 0.9, disc.BackgroundColor3
		halo.BackgroundTransparency = 0.8 + grey * 0.2
		local snowed = state.running and state.cover or goals[2]
		for i, hill in ipairs(hills) do
			local shade = (i == 4 and 0.55 or 0.8) * mix(0.18, 1, day)
			hill.BackgroundColor3 = tone(0.30 * shade, 0.52 * shade, 0.34 * shade):Lerp(tone(0.92 * shade + 0.1, 0.95 * shade + 0.1, shade + 0.1), clamp(snowed, 0, 1) * 0.9)
		end
		local rain, snow = goals[1], goals[2]
		for i, drop in ipairs(drops) do
			local on = i / #drops <= max(rain, snow)
			drop.BackgroundTransparency = on and (snow > 0 and 0.15 or 0.45) or 1
			if on then
				local seed = (i * 0.6180339) % 1
				local fall = (previewAt * (snow > 0 and 0.16 + seed * 0.08 or 1.5 + seed * 0.5) + seed * 7) % 1
				if Kit.reduceMotion then fall = seed end
				drop.Size = snow > 0 and UDim2.fromOffset(3, 3) or UDim2.fromOffset(1, 12)
				drop.Position = UDim2.new((i - 0.5) / #drops + (snow > 0 and math.sin(previewAt + i) * 0.01 or 0), 0, fall * 1.1 - 0.08, 0)
			end
		end
		caption.Text = CFG.look .. "  |  " .. (state.running and state.weatherNow or CFG.weather)
	end
	paintPreview(0)
	guiConnections[#guiConnections + 1] = RunService.Heartbeat:Connect(function(dt)
		if look.Visible and Kit.isVisible(look) then paintPreview(min(dt, 0.1)) end
	end)
	W.toggle(look, { label = "Use shaders", desc = "Off gives you the normal game back", fullRow = true, stateText = true,
		get = function() return CFG.on end, set = setOn })
	W.statusRow(look, function() return state.detail end)
	W.section(look, "Look")
	choices(look, "look", 3, 76, SWATCH, function() return LOOK_TEXT[CFG.look] end)
	W.section(look, "Fine tune")
	local function percent(value) return string.format("%d%%", value) end
	local function signed(value) return value == 0 and "0" or string.format("%+d", value) end
	W.slider(look, { label = "Strength", key = "strength", min = 0, max = 100, step = 1, fmt = percent })
	for _, row in ipairs({ { "Brightness", "brightness" }, { "Contrast", "contrast" }, { "Colour", "colour" }, { "Warmth", "warmth" } }) do
		W.slider(look, { label = row[1], key = row[2], min = -50, max = 50, step = 1, fmt = signed })
	end
	W.slider(look, { label = "Glow", key = "glow", min = 0, max = 100, step = 1, fmt = percent })
	W.slider(look, { label = "Sharpness", key = "sharpness", min = 0, max = 100, step = 1, fmt = percent })
	W.slider(look, { label = "Surface detail", key = "detail", min = 0, max = 100, step = 1, fmt = percent })
	W.toggle(look, { label = "Adapt to the game", desc = "Measures light, colour, sky and the game's own effects, and corrects only what is needed", key = "adapt" })
	W.statusRow(look, adaptText)
	W.section(look, "Camera")
	W.toggle(look, { label = "Background blur", desc = "Blurs what is far behind the thing you look at", key = "focus" })
	W.toggle(look, { label = "Film grain", key = "grain" })
	W.toggle(look, { label = "Before and after", desc = "Left half shows the normal game", key = "compare" })
	W.button(look, "Reset the look", nil, function()
		for _, key in ipairs({ "brightness", "contrast", "colour", "warmth" }) do CFG[key] = 0 end
		CFG.strength, CFG.glow, CFG.sharpness, CFG.detail, CFG.adapt = 100, 50, 35, 50, true
		CFG.focus, CFG.grain, CFG.compare = false, false, false
		saveSoon()
	end, true)

	local weather = pages.Weather
	W.section(weather, "Weather")
	choices(weather, "weather", 3, 38, nil, function()
		if CFG.weather == "Match game" then return "Follows the game. Now: " .. state.seen .. "." end
		if CFG.weather == "Changing" then return "Changes every few minutes. Now: " .. state.weatherNow .. "." end
		return "Only you see it."
	end)
	W.slider(weather, { label = "Amount", key = "weatherAmount", min = 25, max = 150, step = 5, fmt = percent })
	W.toggle(weather, { label = "Wet ground", desc = "Puddles that reflect, and darker wet surfaces", key = "wetGround" })
	W.toggle(weather, { label = "Drops on the screen", key = "lensDrops" })
	W.section(weather, "Time of day")
	choices(weather, "clock", 3, 38, nil, function() return CFG.clock == "Match game" and "Follows the game." or "Only you see it. The game's own time comes back when you turn this off." end)

	local light = pages.Light
	W.section(light, "Bounced light")
	W.toggle(light, { label = "Ray traced light", desc = "Soft shadows in corners, and colour that spreads from walls and neon", key = "light" })
	W.slider(light, { label = "Light amount", key = "lightAmount", min = 0, max = 200, step = 5, fmt = percent })
	W.section(light, "Reflections")
	W.toggle(light, { label = "Ray traced reflections", desc = "Metal, glass, water and puddles", key = "reflections" })
	W.slider(light, { label = "Reflection amount", key = "reflectAmount", min = 0, max = 200, step = 5, fmt = percent })
	W.section(light, "Sun beams")
	W.toggle(light, { label = "Sun beams", desc = "Rays from the sun, cut by trees, walls and roofs", key = "shafts" })
	W.slider(light, { label = "Sun beam amount", key = "shaftAmount", min = 0, max = 200, step = 5, fmt = percent })

	local speed = pages.Speed
	W.section(speed, "Quality")
	choices(speed, "quality", 4, 38, nil, function()
		if gpu and gpu.ready then return string.format("%s\n%d FPS, %.1f ms of processor time", state.detail, state.fps + 0.5, gpu.cpu) end
		return state.detail
	end)
	W.toggle(speed, { label = "Keep the game smooth", desc = "Lowers ray detail when FPS drops under your limit", key = "autoSpeed" })
	W.slider(speed, { label = "Lowest FPS", key = "minFps", min = 30, max = 240, step = 5 })
	W.section(speed, "AMD")
	W.toggle(speed, { label = "Radeon sharpening is on", desc = "Turns off this sharpening so the picture is not sharpened twice", key = "driverSharpen" })
	W.note(speed, "Fluid Motion Frames and Anti-Lag in AMD Software work with this. Turn them on there.")
	W.section(speed, "This game")
	W.toggle(speed, { label = "Own settings for this game", desc = "Everything you change is kept for this game only", get = function() return ownGame end, set = setOwnGame })
	W.section(speed, "Shortcut")
	W.keybind(speed, { label = "Shaders on or off", get = function() return CFG.key ~= "" and Enum.KeyCode[CFG.key] or false end,
		set = function(code)
			CFG.key = code and code.Name or ""
			saveSoon()
		end })

	for _, page in pairs(pages) do page.CanvasSize = UDim2.fromOffset(0, Kit.height(page)) end
	shell.ready()
end

local function detach()
	if shell then
		shell.destroy()
		shell = nil
	end
	for _, connection in ipairs(guiConnections) do pcall(function() connection:Disconnect() end) end
	guiConnections = {}
end
local function mount(hostContract)
	detach()
	HOST = hostContract
	buildGui()
	return true
end
local function destroy()
	if not state.alive then return end
	local ok, reason = flush()
	if not ok then logErr("settings not saved: " .. tostring(reason)) end
	state.alive = false
	stopAll()
	for _, connection in ipairs(connections) do pcall(function() connection:Disconnect() end) end
	detach()
	if G[GKEY] and G[GKEY].destroy == destroy then G[GKEY] = nil end
	log("unload")
end

G[GKEY] = {
	destroy = destroy, detach = detach, mount = mount, flush = flush, build = BUILD_VERSION, embedded = HOST ~= nil,
	setOwnGame = setOwnGame, setEnabled = setOn, isEnabled = function() return CFG.on end, set = set, pick = pick,
	get = function(key) return CFG[key] end,
	status = function() return { mode = state.mode, detail = state.detail, fps = state.fps, weather = state.weatherNow } end,
}
connect(UserInputService.InputBegan, function(input, typing)
	if typing or CFG.key == "" or UserInputService:GetFocusedTextBox() then return end
	if input.KeyCode.Name == CFG.key then setOn(not CFG.on) end
end)
pcall(function()
	connect(lp.OnTeleport, function(at)
		if at == Enum.TeleportState.Failed then
			guard.leaving = 0
		elseif at == Enum.TeleportState.Started or at == Enum.TeleportState.InProgress then
			note(nil)
			guard.leaving = os.clock() + 60
		end
	end)
end)
if guard.crashes > 0 then
	-- Never start by itself what closed the game last time.
	logErr(string.format("the game closed while shaders were starting (%s), %d in a row", guard.step, guard.crashes))
	note(nil)
	if guard.crashes == 1 then -- after two, start() uses Roblox's effects, which are safe to resume
		CFG.on = false
		state.detail = "Off: the game closed while shaders were starting. Switch on to try again, smaller first."
		saveSoon()
	end
end
buildGui()
if CFG.on then start() end
log(string.format("boot on=%s look=%s weather=%s quality=%s", tostring(CFG.on), CFG.look, CFG.weather, CFG.quality))
