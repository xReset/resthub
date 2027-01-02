"""Execute the real loader with deterministic HTTP/hash/cache fakes.

Compilation and real SHA-256 checks are separate release-gate/network checks.
This suite verifies routing, dependency staging and failure ordering, not Roblox.
"""
import os
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
LUAU = Path(os.environ.get("RODEV_SOURCE") or Path(__file__).absolute().parents[2] / "RoDev") / "tools/luau.exe"


def literal(value):
    if isinstance(value, dict):
        return "{" + ",".join(f"[{literal(k)}]={literal(v)}" for k, v in value.items()) + "}"
    if isinstance(value, list):
        return "{" + ",".join(map(literal, value)) + "}"
    if isinstance(value, str):
        return json.dumps(value)
    return str(value).lower()


HARNESS = r'''
local manifest = __MANIFEST__
co_parked = {}
local bodies, digests, cache, fetched = {}, {}, {}, {}
local cacheWrites, compiled, hubRan = 0, 0, false
local reported, hubThrows, hubSilent
local g = {}
local fetches, active, peak, threads, updateWaits = 0, 0, 0, {}, 0
-- Cooperative threads: a download yields once, so side-by-side work is observable.
local function spawn(fn, ...)
    local co = coroutine.create(fn)
    table.insert(threads, co)
    local ok, err = coroutine.resume(co, ...)
    assert(ok, err)
end
local function pump()
    for _, co in ipairs(threads) do
        if coroutine.status(co) == "suspended" and not co_parked[co] then assert(coroutine.resume(co)) end
    end
end
for path,spec in pairs(manifest.files) do
    bodies[path] = "-- "..path
    digests[bodies[path]] = spec.sha256
end
local env = setmetatable({
    game = {GameId=969567031, PlaceId=120318126233314,
        GetService=function() return {JSONDecode=function() return manifest end} end},
    getgenv=function() return g end,
    task={wait=function(n)
        local co = coroutine.running()
        for _, own in ipairs(threads) do
            if own == co then
                if n and n >= 60 then co_parked[co] = true; updateWaits += 1 end
                coroutine.yield(); return
            end
        end
        pump()
    end, spawn=spawn, delay=function() end},
    crypt={hash=function(body, algorithm)
        assert(algorithm=="sha256")
        return digests[body] or string.rep("0",64)
    end},
    httpget=function(url)
        if url:find("/info/refs",1,true) then
            if refsDown then error("offline") end
            return "001e# service=git-upload-pack\n00000159"..string.rep("b",40).." HEAD\0multi_ack"
        end
        if url:match("/manifest.json$") then
            manifestFrom = url:match("/resthub/(%w+)/")
            if manifestFrom ~= "main" and commitDown then error("404") end
            return "manifest"
        end
        local prefix="https://raw.githubusercontent.com/xReset/resthub/"..manifest.revision.."/"
        assert(url:sub(1,#prefix)==prefix,"executable not fetched from immutable revision")
        local path=url:sub(#prefix+1)
        fetched[path]=true
        fetches+=1; active+=1; peak=math.max(peak,active)
        coroutine.yield()
        active-=1
        assert(bodies[path],"foreign or unknown file fetched: "..path)
        return bodies[path]
    end,
    readfile=function(path) assert(cache[path],"cache miss"); return cache[path] end,
    writefile=function(path,body)
        if path~="logs/resthub_loader.log" then
            cacheWrites+=1
            local required=3+(manifest.files["log.lua"] and 1 or 0)
                +(manifest.files["r3st_runtime.lua"] and 1 or 0)+(#manifest.modules>0 and 1 or 0)
            assert(compiled>=required,"cache changed before mandatory compilation")
            cache[path]=body
        end
    end,
    loadstring=function(body,name)
        assert(cacheWrites==0,"compilation after cache publication")
        compiled+=1
        return function()
            if name=="=resthub/r3st_errors.lua" then
                assert(not hubRan,"reporter must start before the Hub")
                g.__R3ST_ERRORS={log=function(tag,level,m) reported=tag..level..m end, flush=function() end}
            end
            if name=="=resthub/hub.lua" then
                if hubThrows then error("hub exploded") end
                if manifest.files["log.lua"] then assert(cache["log.lua"]) end
                if manifest.files["r3st_runtime.lua"] then assert(cache["r3st_runtime.lua"]) end
                hubRan=true
                if hubSilent then return nil end
                return {}
            end
        end
    end,
}, {__index=getfenv()})
__SETUP__
local function loader()
__LOADER__
end
setfenv(loader,env)
local ok,err=pcall(loader)
__ASSERT__
'''


class LoaderTests(unittest.TestCase):
    def run_loader(self, setup, assertions):
        manifest = json.loads((ROOT / "manifest.json").read_text())
        manifest["revision"] = "a" * 40
        script = (HARNESS.replace("__MANIFEST__", literal(manifest))
                  .replace("__SETUP__", setup)
                  .replace("__ASSERT__", assertions)
                  .replace("__LOADER__", (ROOT / "loader.lua").read_text()))
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "loader_test.luau"
            path.write_text(script)
            result = subprocess.run([str(LUAU), str(path)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_fresh_install_stages_logger_and_only_matching_module(self):
        self.run_loader("", '''
assert(ok,err)
assert(hubRan and g.__RESTHUB_LOADER.module=="bizarre-day-classic")
assert(cache["log.lua"] and cache["abd_item_esp.lua"])
assert(fetched["games/abd_item_esp.lua"])
for _,m in ipairs(manifest.modules) do
    if m.id~="bizarre-day-classic" then assert(not fetched[m.path]) end
end
''')

    def with_errors(self, setup, assertions):
        # Stands on its own until a published manifest carries the reporter.
        self.run_loader('manifest.files["r3st_errors.lua"]={sha256=string.rep("e",64),localName="r3st_errors.lua"}\n'
                        'bodies["r3st_errors.lua"]="-- errors"; digests["-- errors"]=string.rep("e",64)\n' + setup, assertions)

    def test_artwork_is_optional_and_a_broken_copy_never_blocks_the_hub(self):
        art = ('manifest.files["r3st_art.lua"]={sha256=string.rep("a",64),localName="r3st_art.lua"}\n'
               'bodies["r3st_art.lua"]="-- art"; digests["-- art"]=string.rep("a",64)\n')
        self.run_loader(art, 'assert(ok,err); assert(hubRan and cache["r3st_art.lua"])')
        self.run_loader(art + 'bodies["r3st_art.lua"]="corrupt"', 'assert(ok,err); assert(hubRan)')

    def test_reporter_starts_first_and_receives_hub_failure(self):
        self.with_errors("hubThrows=true", '''
assert(not ok and reported:find("^loaderERRhub runtime error") and reported:find("hub exploded"))
''')

    def test_broken_reporter_never_blocks_the_hub(self):
        self.with_errors('bodies["r3st_errors.lua"]="corrupt"', "assert(ok,err); assert(hubRan and not reported)")

    def test_universe_match_routes_other_places_in_same_game(self):
        self.run_loader("env.game.PlaceId=1", 'assert(ok,err); assert(hubRan and fetched["games/abd_item_esp.lua"])')

    def test_wideopen_routes_only_its_verified_module(self):
        for place in (109959833715820, 1):
            with self.subTest(place=place):
                self.run_loader(f'env.game.GameId=10766812776; env.game.PlaceId={place}', '''
assert(ok,err)
assert(hubRan and g.__RESTHUB_LOADER.module=="wideopen")
assert(cache["log.lua"] and cache["wideopen_hub.lua"])
assert(fetched["games/wideopen_hub.lua"])
for _,m in ipairs(manifest.modules) do
    if m.id~="wideopen" then assert(not fetched[m.path]) end
end
''')

    def test_corrupt_wideopen_does_not_publish_or_run(self):
        self.run_loader('''
env.game.GameId=10766812776; env.game.PlaceId=109959833715820
bodies["games/wideopen_hub.lua"]="corrupt"
''', '''
assert(not ok and tostring(err):find("SHA%-256 mismatch"))
assert(cacheWrites==0 and not hubRan)
assert(g.__RESTHUB_LOADER.running==false)
''')

    def test_new_game_modules_route_by_universe_only(self):
        cases = [
            ("rochess", 10768845402, (139717576471404, 130878180532794, 1), "rochess_hub.lua"),
            ("wideopen", 10766812776, (109959833715820, 1), "wideopen_hub.lua"),
            ("backseat-rally", 10769543742, (94278659624110, 1), "backseat_rally_hub.lua"),
        ]
        for module, universe, places, filename in cases:
            for place in places:
                with self.subTest(module=module, place=place):
                    self.run_loader(f'env.game.GameId={universe}; env.game.PlaceId={place}', f'''
assert(ok,err)
assert(hubRan and g.__RESTHUB_LOADER.module=="{module}")
assert(cache["log.lua"] and cache["{filename}"])
assert(fetched["games/{filename}"])
for _,m in ipairs(manifest.modules) do
    if m.id~="{module}" then assert(not fetched[m.path]) end
end
''')

    def test_foreign_universe_cannot_route_by_matching_rochess_place(self):
        self.run_loader('env.game.GameId=1; env.game.PlaceId=139717576471404', '''
assert(ok,err)
assert(hubRan and g.__RESTHUB_LOADER.module=="none")
for _,m in ipairs(manifest.modules) do assert(not fetched[m.path]) end
''')

    def test_corrupt_module_does_not_publish_or_run(self):
        self.run_loader('''
env.game.GameId=10768845402; env.game.PlaceId=139717576471404
bodies["games/rochess_hub.lua"]="corrupt"
''', '''
assert(not ok and tostring(err):find("SHA%-256 mismatch"))
assert(cacheWrites==0 and not hubRan)
assert(g.__RESTHUB_LOADER.running==false)
''')

    def test_corrupt_required_logger_does_not_publish_or_run(self):
        self.run_loader('bodies["log.lua"]="corrupt"', '''
assert(not ok and tostring(err):find("SHA%-256 mismatch"))
assert(cacheWrites==0 and not hubRan)
assert(g.__RESTHUB_LOADER.running==false)
''')

    def test_runtime_is_mandatory_before_any_cache_write(self):
        self.run_loader('bodies["r3st_runtime.lua"]="corrupt"', '''
assert(not ok and tostring(err):find("SHA%-256 mismatch"))
assert(cacheWrites==0 and not hubRan)
''')

    def test_every_registered_universe_routes_only_its_module(self):
        manifest = json.loads((ROOT / "manifest.json").read_text())
        for module in manifest["modules"]:
            with self.subTest(module=module["id"]):
                self.run_loader(f'env.game.GameId={module["gameId"]}; env.game.PlaceId=1', f'''
assert(ok,err)
assert(hubRan and cache["r3st_runtime.lua"] and fetched["{module['path']}"])
for _,m in ipairs(manifest.modules) do
    if m.path~="{module['path']}" then assert(not fetched[m.path]) end
end
''')

    def test_files_download_side_by_side(self):
        self.run_loader("", 'assert(ok,err); assert(fetches>=7 and peak==fetches, fetches.."/"..peak)')

    def test_unchanged_files_are_not_downloaded_again(self):
        self.run_loader("""
for path,spec in pairs(manifest.files) do cache[spec.localName]=bodies[path] end
cache["hub.lua"]="an older hub"
""", """
assert(ok,err)
assert(fetches==1 and fetched["hub.lua"] and hubRan, "only the changed file: "..fetches)
assert(g.__RESTHUB_LOADER.downloaded==1 and cache["hub.lua"]==bodies["hub.lua"])
""")

    def test_new_release_is_offered_to_the_running_hub_only(self):
        self.run_loader("""
offered={}
g.__R3ST_HUB={updateReady=function(release) table.insert(offered,release) end}
""", """
assert(ok,err); assert(updateWaits==1 and #offered==0)
local watcher; for co in pairs(co_parked) do watcher=co end
assert(coroutine.resume(watcher)); assert(#offered==0,"same release says nothing")
manifest.release="next"
assert(coroutine.resume(watcher)); assert(offered[1]=="next")
g.__R3ST_HUB={}
assert(coroutine.resume(watcher)); assert(coroutine.status(watcher)=="dead" and #offered==1)
""")

    def test_optional_pages_are_downloaded_and_a_broken_copy_never_blocks_the_hub(self):
        for name in ("admin.lua", "shaders.lua"):
            with self.subTest(name=name):
                page = (f'manifest.files["{name}"]={{sha256=string.rep("b",64),localName="{name}"}}\n'
                        f'bodies["{name}"]="-- page"; digests["-- page"]=string.rep("b",64)\n')
                self.run_loader(page, f'assert(ok,err); assert(hubRan and cache["{name}"])')
                self.run_loader(page + f'bodies["{name}"]="corrupt"', f'assert(ok,err); assert(hubRan and not cache["{name}"])')

    def test_module_data_is_cached_not_compiled_and_only_for_its_game(self):
        setup = """
for _,m in ipairs(manifest.modules) do if m.id=="%s" then m.data={"games/d.json"} end end
manifest.files["games/d.json"]={sha256=string.rep("b",64),localName="d.json"}
bodies["games/d.json"]="{}"; digests["{}"]=string.rep("b",64)
local plain=env.loadstring
env.loadstring=function(body,name) assert(body~="{}","data compiled"); return plain(body,name) end
"""
        self.run_loader(setup % "bizarre-day-classic", 'assert(ok,err); assert(hubRan and cache["d.json"]=="{}")')
        self.run_loader(setup % "bizarre-day-classic" + 'bodies["games/d.json"]="corrupt"',
                        'assert(ok,err); assert(hubRan and not cache["d.json"])')
        self.run_loader(setup % "clover", 'assert(ok,err); assert(hubRan and not fetched["games/d.json"])')

    def test_a_hub_that_refuses_to_start_is_reported(self):
        self.run_loader('hubSilent=true; cache["logs/r3st_reload.log"]="FAILED takeover blocked\\n"', '''
assert(not ok and tostring(err):find("takeover blocked",1,true),tostring(err)); assert(g.__RESTHUB_LOADER.running==false)
''')

    def test_a_refused_request_falls_back_to_the_other_download_function(self):
        self.run_loader('env.request=function() return {Success=false,StatusCode=403} end', 'assert(ok,err); assert(hubRan)')

    def test_the_newest_commit_decides_and_the_branch_is_the_fallback(self):
        self.run_loader("", 'assert(ok,err); assert(hubRan and manifestFrom==string.rep("b",40),manifestFrom)')
        for down in ("refsDown=true", "commitDown=true"):
            self.run_loader(down, 'assert(ok,err); assert(hubRan and manifestFrom=="main",manifestFrom)')

    def test_an_executor_without_hashing_is_named(self):
        self.run_loader('env.crypt=nil; setmetatable(env,{__index=function(_,k) if k=="crypt" then return nil end return getfenv()[k] end})',
                        'assert(not ok and tostring(err):find("crypt.hash",1,true),tostring(err)); assert(not hubRan)')

    def test_a_failed_start_asks_reports_and_retries_only_for_another_release(self):
        self.run_loader('''
hubSilent=true; manifest.files["r3st_errors.lua"]=nil
g.__R3ST_ERRORS={log=function(tag,level,m) reported=(reported or "")..level.." "..m.."\\n" end, asked=function() return false end, setShare=function() end}
''', '''
assert(not ok and reported:find("missing functions",1,true) and reported:find("ERR hub did not start",1,true),reported)
local watcher; for co in pairs(co_parked) do watcher=co end
assert(watcher,"no retry"); assert(coroutine.resume(watcher)); assert(coroutine.status(watcher)=="suspended","same release: keeps waiting")
manifest.release="fixed"; again=false
env.httpget=function(url) if url:find("manifest.json",1,true) then return "manifest" end assert(url:find("/main/loader.lua",1,true),url) return "new loader" end
env.loadstring=function(body) assert(body=="new loader"); return function() again=true end end
assert(coroutine.resume(watcher)); assert(again,"the fixed release was not started")
''')

    def test_a_failure_that_was_sent_does_not_ask_the_person_to_pass_it_on(self):
        for shared, want in (("true", "has been told"), ("false", "Send this to the developer")):
            self.run_loader("""
hubSilent=true; manifest.files["r3st_errors.lua"]=nil
env.Instance={new=function() error("no card") end}
env.game.GetService=function(_,name) return {JSONDecode=function() return manifest end,
    SetCore=function(_,_,data) shown=data.Text end} end
g.__R3ST_ERRORS={log=function() end, asked=function() return true end, shared=function() return %s end, setShare=function() end}
""" % shared, 'assert(not ok and shown and shown:find("%s",1,true),tostring(shown))' % want)

    def test_older_release_without_shared_logger_still_boots(self):
        self.run_loader('''
manifest.minLoader=3
manifest.files["log.lua"]=nil
manifest.files["r3st_runtime.lua"]=nil
manifest.modules={}
''', 'assert(ok,err); assert(hubRan and not fetched["log.lua"])')


if __name__ == "__main__":
    unittest.main()
