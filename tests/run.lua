-- lua5.4 tests/run.lua
package.path = "runealytics/?.lua;tests/?.lua;" .. package.path
local game = require("game")
local MINING, HP = 14, 3
local count, failed = 0, 0

local function test(label, fn)
    count = count + 1
    game.reset()
    local ok, err = xpcall(fn, debug.traceback)
    if not ok then failed = failed + 1; print("FAILED " .. label .. "\n" .. err) else print("ok     " .. label) end
end
local function has(text, part) assert(text:find(part, 1, true), "expected '" .. part .. "' in:\n" .. text) end
local function hasNot(text, part) assert(not text:find(part, 1, true), "did not expect '" .. part .. "' in:\n" .. text) end
local function is(a, b) assert(a == b, "expected " .. tostring(b) .. ", got " .. tostring(a)) end

local function answer(code, body) return function(r) r.responseCode = code; r.data = body or '{"ok":true}'; r.done(r) end end
local function savedSessions() local n = 0; for k in pairs(game.db) do if k:find("^session:") then n = n + 1 end end; return n end
local function link()
    game.server = answer(200, '{"ok":true,"token":"secret' .. game.name .. '"}')
    game.openPanel(); game.type("abcd2345"); game.press("Link")
    game.requests = {}; game.server = nil
end

test("XP and XP per hour are tracked without a link, and nothing is sent", function()
    game.login("Zezima", { [MINING] = 50000 })
    game.openPanel()
    game.gain(MINING, 1000); game.run(119.4); game.gain(MINING, 2000); game.run(5)
    has(game.text(), "Zezima"); has(game.text(), "XP gained: 3000"); has(game.text(), "Mining: 3000"); has(game.text(), "/h")
    is(#game.requests, 0)
end)

test("the XP you log in with, and XP from elsewhere, is not a gain", function()
    game.login("Zezima", { [MINING] = 50000 })
    game.gain(MINING, 100)
    game.state(20); game.run(5)
    game.xp[MINING] = game.xp[MINING] + 70000 -- on mobile
    game.state(30); game.run(2)
    game.gain(MINING, 50); game.openPanel()
    has(game.text(), "XP gained: 150")
end)

test("logging out through a loading screen also forgets the XP", function()
    game.login("Zezima", { [MINING] = 50000 })
    game.state(40); game.state(20); game.run(5)
    game.xp[MINING] = 90000
    game.state(30); game.run(2); game.openPanel()
    has(game.text(), "XP gained: 0")
end)

test("skills that arrive late after logging in are not a gain", function()
    game.name = "Zezima"; game.xp = {}; game.state(30); game.run(3)
    game.xp = { [HP] = 1154, [MINING] = 50000 }; game.run(3); game.openPanel()
    has(game.text(), "XP gained: 0")
end)

test("linking sends the code and the name, and saves the login for that character", function()
    game.login("Iron\194\160<col=ff0000>Bob</col>")
    game.server = answer(200, '{"ok":true,"token":"secret"}')
    game.openPanel(); game.type(" abcd2345 "); game.press("Link")
    local r = game.requests[1]
    is(r.base .. r.path, "https://runealytics.com/api/rs3/plugin/link")
    is(r.body, '{"name":"Iron Bob","verification_code":"ABCD2345","version":"0.1.1"}')
    is(game.db["token:iron bob"], "secret")
    has(game.text(), "Linked."); has(game.text(), "[Unlink]"); hasNot(game.text(), "[Link]")
end)

test("a wrong code shows what the website says", function()
    game.login("Zezima"); game.server = answer(403, '{"ok":false,"message":"That code is wrong or too old."}')
    game.openPanel(); game.type("WRONG222"); game.press("Link")
    has(game.text(), "That code is wrong"); is(game.db["token:zezima"], nil)
    game.requests = {}; game.type("abc"); game.press("Link")
    has(game.text(), "8 characters"); is(#game.requests, 0)
end)

test("a linked session is sent with its login, at most once a minute, and only when it changed", function()
    game.login("Zezima", { [MINING] = 50000 }); link()
    game.server = answer(200)
    game.run(60)
    for _ = 1, 120 do game.gain(MINING, 10); game.run(0.4) end
    assert(#game.requests == 2 or #game.requests == 3, "sent in two minutes: " .. #game.requests)
    is(game.requests[1].headers.Authorization, "Bearer secretZezima")
    has(game.requests[1].body, '"test":true'); has(game.requests[1].body, '"mining":{"gained":')
    game.run(120); local n = #game.requests; game.run(600); is(#game.requests, n)
    has(game.requests[n].body, '"gained":1200,"xp":51200')
    local key = game.requests[1].body:match('"session":"(%x+)"')
    is(game.requests[n].body:match('"session":"(%x+)"'), key)
end)

test("without internet nothing is lost and the plugin waits longer each time", function()
    game.login("Zezima", { [MINING] = 50000 }); link()
    game.server = answer(0, "")
    game.run(60); game.gain(MINING, 500); game.run(1800)
    assert(#game.requests >= 4 and #game.requests <= 7, "tries: " .. #game.requests)
    game.requests = {}; game.server = answer(200); game.run(900)
    is(#game.requests, 1); has(game.requests[1].body, '"gained":500')
end)

test("a request that never gets an answer does not block the next, and a late answer is ignored", function()
    game.login("Zezima", { [MINING] = 50000 }); link()
    game.server = nil
    game.run(60); game.gain(MINING, 500); game.run(30); is(#game.requests, 1)
    game.gain(MINING, 500); game.run(90); is(#game.requests, 2)
    game.requests[1].responseCode = 401; game.requests[1].done(game.requests[1])
    is(game.db["token:zezima"], "secretZezima")
end)

test("sessions from before linking are sent after linking, with when they were", function()
    game.login("Zezima", { [MINING] = 50000 })
    game.gain(MINING, 700); game.run(40); game.closePanel()
    game.state(20); game.start(); game.run(3600)
    game.login("Zezima", { [MINING] = 90000 }); is(savedSessions(), 1)
    link(); game.server = answer(200); game.run(5)
    is(#game.requests, 1); has(game.requests[1].body, '"gained":700')
    local ago = tonumber(game.requests[1].body:match('"ago":(%d+)')); assert(ago >= 3600 and ago < 3700, ago)
    is(savedSessions(), 0)
end)

test("characters on one computer stay apart", function()
    game.login("Zezima", { [MINING] = 50000 }); link(); game.gain(MINING, 700)
    game.state(20); game.login("Durial321", { [MINING] = 1000 })
    game.server = answer(200); game.gain(MINING, 5); game.run(200)
    is(#game.requests, 0) -- Durial321 is not linked, and Zezima's session waits
    game.openPanel(); has(game.text(), "XP gained: 5"); has(game.text(), "[Link]")
    game.state(20); game.login("Zezima", { [MINING] = 50700 }); game.run(5)
    has(game.requests[1].body, '"gained":700'); is(game.requests[1].headers.Authorization, "Bearer secretZezima")
end)

test("an answer that comes after switching character does not touch the new one", function()
    game.login("Zezima", { [MINING] = 50000 }); link(); game.run(60); game.gain(MINING, 700); game.run(1)
    is(#game.requests, 1)
    game.state(20); game.login("Durial321", { [MINING] = 1000 }); game.gain(MINING, 5)
    answer(401, '{"ok":false,"message":"no longer linked"}')(game.requests[1])
    is(game.db["token:zezima"], nil); is(game.db["token:durial321"], nil); game.run(5)
end)

test("a link that ended on the website stops the sending and keeps tracking", function()
    game.login("Zezima", { [MINING] = 50000 }); link(); game.server = answer(401, '{"ok":false,"message":"This game is no longer linked."}')
    game.run(60); game.gain(MINING, 700); game.run(300)
    is(#game.requests, 1); game.openPanel(); has(game.text(), "no longer linked"); has(game.text(), "XP gained: 700"); has(game.text(), "[Link]")
end)

test("a session the website can never read is not sent forever", function()
    game.login("Zezima", { [MINING] = 50000 }); link(); game.server = answer(422, '{"ok":false}')
    game.gain(MINING, 700); game.openPanel(); game.press("New session"); game.run(600)
    is(#game.requests, 1); is(savedSessions(), 0)
end)

test("unlinking in the game tells the website and forgets the login", function()
    game.login("Zezima"); link(); game.openPanel(); game.server = answer(200); game.press("Unlink")
    is(game.requests[1].path, "/api/rs3/plugin/unlink"); is(game.requests[1].body, "{}"); is(game.db["token:zezima"], nil)
end)

test("without web access nothing is sent and the panel says why", function()
    game.permission = false
    game.login("Zezima", { [MINING] = 50000 }); game.gain(MINING, 700); game.run(120); game.openPanel()
    has(game.text(), "Allow web access"); hasNot(game.text(), "[Link]"); is(#game.requests, 0)
end)

test("a long break starts a new session, a short one does not count as training", function()
    game.login("Zezima", { [MINING] = 50000 }); game.gain(MINING, 100); game.run(1200); game.gain(MINING, 100); game.openPanel()
    has(game.text(), "XP gained: 200"); has(game.text(), "Training time: 5 min")
    game.run(1900); game.gain(MINING, 30); game.openPanel(); has(game.text(), "XP gained: 30"); is(savedSessions(), 1)
end)

test("the code box and every button fit in the window the game opens at first", function()
    local function low(kind) local y = 0; for _, c in ipairs(game.components) do if c.kind ~= kind and not c.hidden then y = math.max(y, c.y + c.h) end end; return y end
    game.login("Zezima", { [MINING] = 50000 }); game.gain(MINING, 700); game.openPanel()
    assert(low("text") <= 240, "too low: " .. low("text")); has(game.text(), "[Link]"); has(game.text(), "Get a code")
    link(); game.openPanel(); assert(low("text") <= 240); has(game.text(), "[Unlink]"); has(game.text(), "[New session]")
end)

test("the code box appears as soon as web access is allowed, with the panel open", function()
    game.permission = false; game.login("Zezima"); game.openPanel(); hasNot(game.text(), "[Link]")
    game.permission = true; game.run(1.1); has(game.text(), "[Link]")
end)

test("closing the panel is harmless and it opens again", function()
    game.login("Zezima", { [MINING] = 50000 }); game.openPanel(); game.closePanel(); game.gain(MINING, 9); game.run(5)
    game.openPanel(); has(game.text(), "XP gained: 9")
end)

test("no more than 50 sessions are kept on the computer", function()
    game.login("Zezima", { [MINING] = 50000 }); game.openPanel()
    for _ = 1, 60 do game.gain(MINING, 5); game.press("New session") end
    is(savedSessions(), 50); game.start(); game.login("Zezima", { [MINING] = 60000 }); is(savedSessions(), 50)
end)

test("the version is the same in both files and the site is the only address", function()
    local f = assert(io.open("runealytics/plugin.json")); local manifest = f:read("a"); f:close()
    has(manifest, '"version": "' .. require("settings").version .. '"')
    local n = 0; for url in manifest:gmatch("https?://[%w%.]+") do n = n + 1; is(url, "https://runealytics.com") end; is(n, 1)
end)

print(string.format("%d tests, %d failed", count, failed))
os.exit(failed == 0)
