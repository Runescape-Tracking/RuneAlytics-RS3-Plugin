-- lua5.4 tests/live.lua http://127.0.0.1:8033 CODE
-- Plays a short training session against a real copy of the website.
package.path = "runealytics/?.lua;tests/?.lua;" .. package.path
local game = require("game")
local site, code = arg[1], arg[2]
assert(site:match("^http://127%.0%.0%.1"), "only for a copy of the website on this computer")
game.server = nil
local real = function(r)
    local body, out = os.tmpname(), os.tmpname()
    local f = io.open(body, "w"); f:write(r.body); f:close()
    local headers = ""
    for k, v in pairs(r.headers) do headers = headers .. string.format(" -H '%s: %s'", k, v) end
    local p = io.popen(string.format("curl -s --noproxy '*' -o %s -w '%%{http_code}' -X POST%s --data-binary @%s '%s%s'", out, headers, body, site, r.path))
    r.responseCode = tonumber(p:read("a")); p:close()
    f = io.open(out); r.data = f:read("a"); f:close(); os.remove(body); os.remove(out)
    print(r.path, r.responseCode, r.data)
    r.done(r)
end
game.reset(); game.clock = os.time(); game.server = real
game.login("Zezima", { [14] = 900000, [8] = 40000 })
game.openPanel(); game.type("WRONG222"); game.press("Link this character")
game.type(code); game.press("Link this character")
for i = 1, 200 do game.gain(14, 850); if i % 3 == 0 then game.gain(8, 300) end; game.run(2.4) end
print(game.text())
game.press("Start a new session"); game.gain(8, 5000); game.run(120)
if arg[3] == "unlink" then game.press("Unlink this character") end
