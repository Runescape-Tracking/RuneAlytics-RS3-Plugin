-- lua5.4 tests/run.lua
package.path = "runealytics/?.lua;tests/?.lua;" .. package.path
local game = require("game")
local MINING, HP = 14, 3
local count, failed = 0, 0
local say = print; print = function() end -- the plugin's own lines in the game's console

local function test(label, fn)
    count = count + 1
    game.reset()
    local ok, err = xpcall(fn, debug.traceback)
    if not ok then failed = failed + 1; say("FAILED " .. label .. "\n" .. err) else say("ok     " .. label) end
end
local function has(text, part) assert(text:find(part, 1, true), "expected '" .. part .. "' in:\n" .. text) end
local function hasNot(text, part) assert(not text:find(part, 1, true), "did not expect '" .. part .. "' in:\n" .. text) end
local function is(a, b) assert(a == b, "expected " .. tostring(b) .. ", got " .. tostring(a)) end

-- The first tile.
local function xp(n) has(game.text(), "\n" .. n .. " ") end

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
    xp("3000"); has(game.text(), "Mining +3000"); has(game.text(), " / hour")
    is(#game.requests, 0)
end)

test("the XP you log in with, and XP from elsewhere, is not a gain", function()
    game.login("Zezima", { [MINING] = 50000 })
    game.gain(MINING, 100)
    game.state(20); game.run(5)
    game.xp[MINING] = game.xp[MINING] + 70000 -- on mobile
    game.state(30); game.run(2)
    game.gain(MINING, 50); game.openPanel()
    xp("150")
end)

test("logging out through a loading screen also forgets the XP", function()
    game.login("Zezima", { [MINING] = 50000 })
    game.state(40); game.state(20); game.run(5)
    game.xp[MINING] = 90000
    game.state(30); game.run(2); game.openPanel()
    xp("0")
end)

test("skills that arrive late after logging in are not a gain", function()
    game.name = "Zezima"; game.xp = {}; game.state(30); game.run(3)
    game.xp = { [HP] = 1154, [MINING] = 50000 }; game.run(3); game.openPanel()
    xp("0")
end)

test("linking sends the code and the name, and saves the login for that character", function()
    game.login("Iron\194\160<col=ff0000>Bob</col>")
    game.server = answer(200, '{"ok":true,"token":"secret"}')
    game.openPanel(); game.type(" abcd2345 "); game.press("Link")
    local r = game.requests[1]
    is(r.base .. r.path, "https://runealytics.com/api/rs3/plugin/link")
    is(r.body, '{"name":"Iron Bob","verification_code":"ABCD2345","version":"0.7.1"}')
    is(game.db["token:iron bob"], "secret")
    has(game.text(), "Linked (testing)"); has(game.text(), "[Unlink]"); hasNot(game.text(), "[Link]")
end)

test("a wrong code shows what the website says", function()
    game.login("Zezima"); game.server = answer(403, '{"ok":false,"message":"That code is wrong or too old."}')
    game.openPanel(); game.type("WRONG222"); game.press("Link")
    has(game.text(), "That code is wrong"); is(game.db["token:zezima"], nil)
    game.requests = {}; game.type("abc"); game.press("Link")
    has(game.text(), "8 characters"); is(#game.requests, 0)
end)

test("a linked session is sent with its login, at most every 10 seconds, and only when it changed", function()
    game.login("Zezima", { [MINING] = 50000 }); link()
    game.server = answer(200)
    game.run(60)
    for _ = 1, 120 do game.gain(MINING, 10); game.run(0.4) end
    assert(#game.requests >= 11 and #game.requests <= 13, "sent in two minutes: " .. #game.requests)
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
    game.openPanel(); xp("5"); has(game.text(), "[Link]")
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
    is(#game.requests, 1); game.openPanel(); has(game.text(), "no longer linked"); xp("700"); has(game.text(), "[Link]")
end)

test("a session the website can never read is not sent forever", function()
    game.login("Zezima", { [MINING] = 50000 }); link(); game.server = answer(422, '{"ok":false}')
    game.gain(MINING, 700); game.openPanel(); game.press("New session"); game.run(600)
    is(#game.requests, 1); is(savedSessions(), 0)
end)

test("a linked character is online while playing, and offline right after logging out", function()
    game.login("Zezima", { [MINING] = 50000 }); game.run(300); is(#game.beats, 0) -- not linked
    link(); game.run(1); is(#game.beats, 1)
    is(game.beats[1].path, "/api/rs3/plugin/heartbeat"); is(game.beats[1].headers.Authorization, "Bearer secretZezima")
    is(game.beats[1].body, '{"members":false,"online":true,"version":"0.7.1"}')
    game.run(600); is(#game.beats, 11); is(#game.requests, 0) -- without gaining any XP
    game.state(37); game.state(40); game.state(30); game.run(5); is(#game.beats, 11) -- another world
    game.state(20); is(#game.beats, 12); is(game.beats[12].body, '{"members":false,"online":false,"version":"0.7.1"}')
    game.run(300); is(#game.beats, 12)
    game.state(30); game.run(2); is(#game.beats, 13); has(game.beats[13].body, '"online":true')
    game.permission = false; game.run(300); is(#game.beats, 13)
end)

test("a heartbeat to a link that ended forgets it, but not a newer link", function()
    game.login("Zezima"); link(); game.run(1); local old = game.beats[1]
    game.db["token:zezima"] = "newer"; answer(401, '{"ok":false,"message":"no longer linked"}')(old); is(game.db["token:zezima"], "newer")
    game.heart = answer(401, '{"ok":false,"message":"no longer linked"}'); game.run(120)
    is(game.db["token:zezima"], nil); game.openPanel(); has(game.text(), "no longer linked"); has(game.text(), "[Link]")
    local n = #game.beats; game.run(300); is(#game.beats, n)
end)

test("XP is sent the moment it is gained", function()
    game.login("Zezima", { [MINING] = 50000 }); link(); game.server = answer(200); game.run(60)
    game.gain(MINING, 25); is(#game.requests, 1); has(game.requests[1].body, '"gained":25')
end)

test("quests and achievements are sent once, and again when they change", function()
    local function quest(name, started, finished, more) local q = { name = name, configName = "Q_" .. name:upper(), deprecated = false, type = 0, questPoints = 2, difficulty = 1, isMembers = true, hasStartedQuest = started, hasFinishedQuest = finished }
        for k, v in pairs(more or {}) do q[k] = v end; return q end
    game.quests = { [3] = quest("Cook", true, true), [200] = quest("Duck", true, false), [999] = quest("Last", false, false), [5] = quest("Old", true, true, { deprecated = true }), [6] = quest("Season", true, true, { type = 1 }) }
    game.achievements = { [1] = { name = "A", configName = "CHEEVO_A", progress = -2, runeScore = 10 }, [7000] = { name = "B", configName = "CHEEVO_B", progress = 4, runeScore = 5 },
        [8] = { name = "Gone", configName = "CHEEVO_C", progress = -4, runeScore = 5 }, [9] = { name = "L", configName = "LEAGUE_TASK_L", progress = -2, runeScore = 5 } }
    game.login("Zezima"); game.run(400); is(#game.journals, 0) -- not linked
    link(); game.run(300); is(#game.journals, 1)
    is(game.journals[1].path, "/api/rs3/plugin/progress"); is(game.journals[1].headers.Authorization, "Bearer secretZezima")
    is(game.journals[1].body, '{"achievements":{"done":1,"score":10,"total":2},"quests":{"Q_COOK":{"difficulty":1,"members":true,"name":"Cook","points":2,"state":2},'
        .. '"Q_DUCK":{"difficulty":1,"members":true,"name":"Duck","points":2,"state":1},"Q_LAST":{"difficulty":1,"members":true,"name":"Last","points":2,"state":0}},"test":true,"version":"0.7.1"}')
    game.run(600); is(#game.journals, 1)
    game.quests[200].hasFinishedQuest = true; game.run(130); is(#game.journals, 2); has(game.journals[2].body, '"name":"Duck","points":2,"state":2')
end)

local function kills() local n, last = 0, ""; for k, v in pairs(game.db) do if k:find("^kill:") then n = n + 1; last = v end end; return n, last end

test("a drop is matched with the NPC that is gone, and sent once", function()
    game.login("Zezima"); link(); game.run(10)
    game.drop(526, "Bones", 1, 101, 100); game.npcGone("<col=ff>Goblin", 1769, 100, 100); game.npcGone("Rat", 7, 104, 100)
    game.run(0.6); game.drop(995, "Coins", 30, 100, 100); game.more(995, "Coins", 30, 45, 100, 100); game.run(10)
    is(#game.loot, 1); is(game.loot[1].path, "/api/rs3/plugin/loot"); is(kills(), 0)
    local body = game.loot[1].body:gsub('"%x+":{"ago"', '"KEY":{"ago"')
    is(body, '{"kills":{"KEY":{"ago":0,"cleaned":{},"items":{"526":{"count":1,"name":"Bones"},"995":{"count":45,"name":"Coins"}},"npc":"Goblin","npcId":1769,"used":{}}},"test":true,"version":"0.7.1"}')
    game.run(120); is(#game.loot, 1)
end)

test("what is not a drop of yours is left out", function()
    game.login("Zezima"); link(); game.run(10)
    game.npcGone("Goblin", 1, 100, 100); game.drop(526, "Bones", 1, 100, 100, true); game.run(10)          -- somebody else's
    game.drop(526, "Bones", 1, 100, 100); game.run(10)                                                      -- nothing died
    game.npcGone("Goblin", 1, 100, 100); game.drop(526, "Bones", 1, 120, 100); game.run(10)                -- far away
    game.carry({ 1511, "Logs", 1 }, { 995, "Coins", 50 }); game.run(5)                                      -- dropped by the player
    game.carry({ 995, "Coins", 50 }); game.npcGone("Goblin", 1, 100, 100); game.drop(1511, "Logs", 1, 100, 100); game.run(10)
    is(#game.loot, 0); is(kills(), 0)
    game.npcGone("Goblin", 1, 100, 100); game.state(37); game.state(30); game.drop(526, "Bones", 1, 100, 100); game.run(10) -- another world
    is(kills(), 0)
    game.npcGone("Goblin", 1, 100, 100); game.drop(1511, "Logs", 1, 100, 100); game.run(15); is(#game.loot, 1) -- a real one again
end)

test("a drop seconds before or after its monster disappears still counts", function()
    game.login("Zezima"); link(); game.run(10); game.openPanel()
    game.drop(536, "Dragon bones", 1, 100, 100); game.run(4); game.npcGone("Boss", 5, 103, 100); game.run(15)
    is(#game.loot, 1); has(game.loot[1].body, '"npc":"Boss"'); has(game.text(), "Last drop: Dragon bones from Boss")
    game.npcGone("Boss", 5, 103, 100); game.run(4); game.drop(536, "Dragon bones", 1, 100, 100); game.run(15); is(#game.loot, 2)
    game.drop(536, "Dragon bones", 1, 100, 100); game.run(10); is(#game.loot, 2); has(game.text(), "Not counted: Dragon bones, no monster seen")
end)

test("two monsters that die together keep their own drops", function()
    game.login("Zezima"); link(); game.run(10)
    game.npcGone("Cow", 5, 100, 100); game.npcGone("Imp", 6, 105, 100)
    game.drop(526, "Bones", 1, 100, 100); game.drop(592, "Ashes", 1, 105, 100); game.run(12)
    is(#game.loot, 1); has(game.loot[1].body, '"items":{"526":{"count":1,"name":"Bones"}},"npc":"Cow"'); has(game.loot[1].body, '"items":{"592":{"count":1,"name":"Ashes"}},"npc":"Imp"')
end)

test("coins that go straight to the money pouch belong to the monster", function()
    game.login("Zezima"); link(); game.run(10); game.pouch(1000)
    game.npcGone("Goblin", 1, 100, 110); game.pouch(1250); game.run(12)
    is(#game.loot, 1); has(game.loot[1].body, '"995":{"count":250,"name":"Coins"}')
    game.npcGone("Goblin", 1, 100, 100); game.drop(995, "Coins", 30, 100, 100); game.run(1)             -- picked up by hand: once
    game.taken(995, 30, 100, 100); game.pouch(1280); game.run(12)
    is(#game.loot, 2); has(game.loot[2].body, '"995":{"count":30,"name":"Coins"}')
    game.pouch(5000); game.run(12); is(#game.loot, 2)                                                   -- no monster
    game.carry({ 1, "Rune dagger", 1, 8000 }); game.npcGone("Goblin", 1, 100, 100)
    game.carry(); game.pouch(9800); game.run(12); is(#game.loot, 2)                                     -- High Level Alchemy
    game.state(30); game.pouch(20000); game.npcGone("Goblin", 1, 100, 100); game.run(12); is(#game.loot, 2) -- just arrived
end)

test("items a spring cleaner breaks down are read from the chat", function()
    game.login("Zezima"); link(); game.run(10)
    game.npcGone("Dragon", 1, 100, 100)
    game.chat("<col=ffcb05>Item dismantled: <col=00ff00>Water battlestaff</col> x 1. Springs left: 1,200.")
    game.chat("Items broken down: 2 x Rune dagger, 1 x Adamant bar."); game.chat("Item sent to bank: Battlestaff x 1.")
    game.chat("Item dismantled: Gold x 99.", "Some player"); game.chat("Nothing interesting happens."); game.run(12)
    is(#game.loot, 1); has(game.loot[1].body, '"cleaned":{"Adamant bar":1,"Rune dagger":2,"Water battlestaff":1},"items":{}')
end)

test("a monster is found when the game removes it unreadable, or says nothing", function()
    game.login("Zezima"); link(); game.run(10)
    game.npcs = { game.npc(1, "Goblin", 11, 102, 100), game.npc(2, "Cow", 12, 90, 100) }; game.run(1)
    game.npcUnreadable(1); game.npcs = { game.npcs[2] }; game.drop(526, "Bones", 1, 102, 100); game.run(15)
    is(#game.loot, 1); has(game.loot[1].body, '"npc":"Goblin"')
    game.npcs = {}; game.drop(1739, "Cowhide", 1, 90, 100); game.run(15); is(#game.loot, 2); has(game.loot[2].body, '"npc":"Cow"')
    -- The same monster is dead here and back over there.
    game.npcs = { game.npc(3, "Boss", 13, 100, 100) }; game.run(1); game.npcs = { game.npc(3, "Boss", 13, 100, 115) }
    game.drop(536, "Dragon bones", 1, 100, 100); game.run(15); is(#game.loot, 3); has(game.loot[3].body, '"npc":"Boss"')
end)

test("drops of one kill that come seconds apart stay together", function()
    game.login("Zezima"); link(); game.run(10); game.pouch(10); game.openPanel()
    game.npcGone("Goblin", 1, 100, 100); game.pouch(60); game.run(5); game.drop(526, "Bones", 1, 100, 100); game.run(15)
    is(#game.loot, 1); has(game.loot[1].body, '"526"'); has(game.loot[1].body, '"count":50')
    game.npcGone("Rat", 1, 100, 112); game.drop(526, "Bones", 1, 100, 100); game.run(10); has(game.text(), "Rat was 12 tiles and 0 s away")
end)

test("bones that are buried on the drop count as the XP they gave", function()
    local PRAYER = 5
    local function fight() game.gain(HP, 10) end
    game.login("Zezima", { [PRAYER] = 1000 }); link(); game.server = answer(200); game.run(10)
    game.npcGone("Goblin", 1, 100, 100); fight(); game.gain(PRAYER, 5); game.run(20)
    is(#game.loot, 1); has(game.loot[1].body, '"items":{},"npc":"Goblin","npcId":1,"used":{"prayer":5}')
    game.carry({ 526, "Bones", 1 }); game.run(5); game.npcGone("Goblin", 1, 100, 100)
    game.carry(); fight(); game.gain(PRAYER, 5); game.run(20); is(#game.loot, 1)                                  -- from the backpack
    game.npcGone("Goblin", 1, 100, 100); game.drop(526, "Bones", 1, 100, 100); game.run(1); game.taken(526, 1, 100, 100); fight(); game.gain(PRAYER, 5); game.run(20)
    is(#game.loot, 2); has(game.loot[2].body, '"526"'); has(game.loot[2].body, '"used":{}')              -- from the ground: once
    fight(); game.gain(PRAYER, 5); game.run(20); is(#game.loot, 2)                                                -- no monster
    game.run(20); game.npcGone("Banker", 2, 100, 100); game.gain(PRAYER, 5); game.run(20); is(#game.loot, 2)     -- no fight
end)

test("the panel says what is needed for broken down items, and shows unknown chat on a test world", function()
    game.login("Zezima"); link(); game.run(5); game.openPanel(); hasNot(game.text(), "chatAccess")
    game.chat("Your bones are crushed."); game.run(2); has(game.text(), 'Chat: "Your bones are crushed."')
    game.chatAllowed = false; game.run(2); has(game.text(), "ppe runealytics chatAccess")
end)

test("kills wait on this computer until the website has them", function()
    game.login("Zezima"); game.run(10)
    for _ = 1, 25 do game.npcGone("Goblin", 1, 100, 100); game.drop(526, "Bones", 1, 100, 100); game.run(10) end
    is(kills(), 25); is(#game.loot, 0)
    game.start(); game.login("Zezima"); link()
    game.lootServer = answer(500); game.run(30); is(#game.loot, 1); is(kills(), 25)
    local first = game.loot[1].body
    game.lootServer = answer(200); game.run(300); is(kills(), 0); is(#game.loot, 3)
    is(select(2, first:gsub('"npc"', "")), 20); is(select(2, game.loot[3].body:gsub('"npc"', "")), 5)
    has(first, '"ago":2')
end)

test("the heartbeat says whether the world is for members", function()
    game.login("Zezima"); link(); game.run(5); has(game.beats[#game.beats].body, '"members":false')
    game.members = true; game.run(65); has(game.beats[#game.beats].body, '"members":true')
    game.state(20); has(game.beats[#game.beats].body, '"members":false,"online":false')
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
    xp("200"); has(game.text(), " 5m\n")
    game.run(1900); game.gain(MINING, 30); game.openPanel(); xp("30"); is(savedSessions(), 1)
end)

test("in every window everything fits, nothing overlaps, and a bigger one shows more skills", function()
    local function check(what)
        local solid = {}
        for _, c in ipairs(game.components) do
            if not c.hidden and c.kind ~= "rectangle" and (c.kind ~= "text" or c.content ~= "") then
                assert(c.x >= 0 and c.x + c.w <= game.width, what .. ": too wide")
                assert(c.y + c.h <= game.height, what .. ": below the window at " .. c.y + c.h)
                solid[#solid + 1] = c
            end
        end
        -- Where the letters are, not the whole box around them. Lines of one skill stand close together.
        local function area(c)
            local w = c.kind == "text" and c.h <= 18 and #c.content * 7 or c.w
            assert(w <= c.w, what .. ": '" .. (c.content or "") .. "' does not fit in " .. c.w)
            local x = c.right and c.x + c.w - w or c.centred and c.x + (c.w - w) / 2 or c.x
            return x, x + w, c.kind == "text" and c.y + 2 or c.y, c.kind == "text" and c.y + c.h - 2 or c.y + c.h
        end
        for i, a in ipairs(solid) do for j = i + 1, #solid do
            local b = solid[j]
            local ax, ar, ay, ab = area(a); local bx, br, by, bb = area(b)
            assert(ab <= by or bb <= ay or ar <= bx or br <= ax, what .. ": '" .. (a.content or "") .. "' and '" .. (b.content or "") .. "' overlap")
        end end
    end
    local function rows() local n = 0; for _, c in ipairs(game.components) do if c.kind == "sprite" and not c.hidden then n = n + 1 end end; return n - 1 end
    game.login("Zezima", { [MINING] = 50000 }); game.openPanel(); check("nothing trained"); has(game.text(), "Train a skill"); hasNot(game.text(), "Zezima")
    for s = 0, 9 do game.gain(s, 700 - s) end; game.run(90)
    for _, size in ipairs({ { 200, 250 }, { 260, 420 }, { 400, 700 } }) do
        game.width, game.height = size[1], size[2]; game.permission = true; game.server = nil; game.db["token:zezima"] = nil; require("website").message = nil; game.run(200)
        game.openPanel(); check("not linked"); has(game.text(), "[Link]"); has(game.text(), "[New session]"); has(game.text(), "Get your code"); has(game.text(), " 0.7.1")
        game.server = answer(403, '{"ok":false,"message":"That code is wrong or too old. Get a new one on runealytics.com."}'); game.type("WRONG222"); game.press("Link"); check("wrong code")
        link(); game.openPanel(); check("linked"); has(game.text(), "[New session] [Unlink]")
        assert(rows() >= (size[2] == 250 and 2 or 7), "skills shown: " .. rows())
        game.permission = false; game.openPanel(); check("no web access")
    end
    game.width, game.height = 200, 250
end)

test("the code box appears as soon as web access is allowed, with the panel open", function()
    game.permission = false; game.login("Zezima"); game.openPanel(); hasNot(game.text(), "[Link]")
    game.permission = true; game.run(1.1); has(game.text(), "[Link]")
end)

test("closing the panel is harmless and it opens again", function()
    game.login("Zezima", { [MINING] = 50000 }); game.openPanel(); game.closePanel(); game.gain(MINING, 9); game.run(5)
    game.openPanel(); xp("9")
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

say(string.format("%d tests, %d failed", count, failed))
os.exit(failed == 0)
