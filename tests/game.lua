-- A stand-in for the game, written from developer.runescape.com/rs. It has only what
-- the plugin uses, and fails loudly when the plugin uses something undocumented.
local game = { name = "Zezima", loggedIn = false, xp = {}, permission = true, db = {}, beats = {}, journals = {}, loot = {}, bag = {}, quests = {}, achievements = {}, clock = 1800000000, requests = {}, components = {}, width = 200, height = 250 }

local function strict(label, t)
    return setmetatable(t, { __index = function(_, k) error(label .. "." .. tostring(k) .. " is not in the documentation", 2) end })
end

SkillType = strict("SkillType", {})
for i, n in ipairs({ "ATTACK", "DEFENCE", "STRENGTH", "HITPOINTS", "RANGED", "PRAYER", "MAGIC", "COOKING", "WOODCUTTING", "FLETCHING", "FISHING",
    "FIREMAKING", "CRAFTING", "SMITHING", "MINING", "HERBLORE", "AGILITY", "THIEVING", "SLAYER", "FARMING", "RUNECRAFTING", "HUNTER",
    "CONSTRUCTION", "SUMMONING", "DUNGEONEERING", "DIVINATION", "INVENTION", "ARCHAEOLOGY", "NECROMANCY" }) do
    SkillType[n] = i - 1
end
GameState = strict("GameState", { BOOT = 0, INIT = 1, LOGINSCREEN = 10, LOBBY = 20, ACCOUNT_CREATE = 23, GAME = 30, RECONNECTING = 35, RECONNECTING_FULL = 36, SWITCH_WORLD = 37, LOADING = 40 })
PluginPermissions = strict("PluginPermissions", { httpAccess = 1, chatAccess = 2, trackingAccess = 3 })
local function image(name) return { image = name } end
local skillImages = {}
for _, n in ipairs({ "attack", "defence", "strength", "constitution", "ranged", "prayer", "magic", "cooking", "woodcutting", "fletching", "fishing",
    "firemaking", "crafting", "smithing", "mining", "herblore", "agility", "thieving", "slayer", "farming", "runecrafting", "hunter",
    "construction", "summoning", "dungeoneering", "divination", "invention", "archaeology", "necromancy" }) do
    local f = assert(io.open("runealytics/resources/skills/" .. n .. ".png"), "no picture of " .. n); f:close()
    skillImages[n] = image("skills/" .. n .. ".png")
end
Plugin = strict("Plugin", { resources = strict("resources", { dot = image("dot.png"), skills = strict("skills", skillImages) }), urls = strict("Plugin.urls", { site = "https://runealytics.com" }), HasPermission = function(p) return p == 1 and game.permission or p == 2 and game.chatAllowed end })

World = strict("World", { IsAvailable = function() return game.loggedIn end, IsMembers = function() return game.members == true end })
Player = strict("Player", {
    IsAvailable = function() return game.loggedIn end,
    GetEntity = function() return game.loggedIn and { isValid = true, displayName = game.name, coordGrid = strict("CoordGrid", { x = 100, z = 100, level = 0 }) } or nil end,
    GetXPUncapped = function(s) assert(type(s) == "number"); return game.xp[s] or 0 end,
})

local function copy(v)
    if type(v) ~= "table" then return v end
    local c = {}
    for k, x in pairs(v) do assert(type(k) == "string", "saved tables need named entries"); c[k] = copy(x) end
    return c
end
local function setter(kind) return function(_, k, v) assert(type(v) == kind, k .. " should be a " .. kind); game.db[k] = copy(v); return true end end
PersistentDB = strict("PersistentDB", {
    SetString = setter("string"), SetStructuredData = setter("table"),
    GetString = function(_, k) local v = game.db[k]; return type(v) == "string" and v or nil end,
    Delete = function(_, k) local had = game.db[k] ~= nil; game.db[k] = nil; return had end,
    IterateEntries = function(_, fn) local n = 0; for k, v in pairs(game.db) do n = n + 1; if fn(k, copy(v)) then break end end; return n end,
})

local function answerOk(r) r.responseCode = 200; r.data = '{"ok":true}'; r.done(r) end
HTTPRequest = strict("HTTPRequest", { new = function(base, path)
    local r = { base = base, path = path, headers = {}, responseCode = 0, data = "" }
    function r:AddHeader(k, v) self.headers[k] = v end
    function r:Post(body, done) assert(game.permission, "no permission"); self.body = body; self.done = done
        -- Heartbeats apart, so that every other test counts only what it is about.
        if path:find("heartbeat", 1, true) then game.beats[#game.beats + 1] = self; if game.heart then game.heart(self) end; return end
        if path:find("progress", 1, true) then game.journals[#game.journals + 1] = self; answerOk(self); return end
        if path:find("loot", 1, true) then game.loot[#game.loot + 1] = self; if game.lootServer then game.lootServer(self) else answerOk(self) end; return end
        game.requests[#game.requests + 1] = self
        if game.server then game.server(self) end end
    return r
end })

NPCList = strict("NPCList", { All = function() return game.npcs end })

local handlers = {}
Event = setmetatable({}, { __index = function(_, e)
    assert(({ Logic = 1, ServerLogic = 1, NPCEntityRemoved = 1, ObjStackEntityRemoved = 1, ChatMessage = 1, ObjStackEntityAdded = 1, ObjStackEntityChanged = 1, InventoryUpdated = 1, GameStateChanged = 1, ContentLayerReady = 1 })[e], e .. " is not a known event")
    return { Subscribe = function(_, fn) handlers[e] = fn end }
end })

Vector4 = { new = function(...) return { ... } end }
id = { Font = strict("Font", { MUSEO_SANS_15PT_REGULAR = 1 }), StyleSheet = strict("StyleSheet", { BUTTON_DEFAULT = 1, INPUT_DEFAULT = 2 }) }
local function component(kind) return { new = function(parent)
    assert(parent == game.layer)
    local real = { kind = kind, hidden = false, content = "" }
    -- x, y, w and h as they come out in the window the game opens at first.
    function real:SetPos(x, y, px) self.x = x + game.width * (px or 0); self.y = y end
    function real:SetSize(w, h, pw) self.w = w + game.width * (pw or 0); self.h = h end
    function real:AlignTo(h) self.right = h == 2; self.centred = h == 1 end
    function real:Setup() end
    function real:Subscribe(_, fn) self.press = fn end
    local c = setmetatable({}, { __index = real, __newindex = function(_, k, v) if real.gone then error("component is gone") end; real[k] = v end })
    game.components[#game.components + 1] = real
    return c
end } end
-- About 7 wide for each letter, and lines break at spaces only.
-- Quests and achievements by their number. A number without one is an error, as the strictest reading.
local function numbered(list, fields) return { FromID = function(n)
    local e = game[list][n]; if not e then error("no config " .. n) end
    return setmetatable({}, { __index = function(_, k) assert(fields[k], list .. " have no " .. k); return e[k] end })
end } end
Inventory = strict("Inventory", { Find = function(inv) assert(inv == 93 or inv == 623); return strict("Inv", { isValid = true, GetTotal = function(_, n) assert(inv == 623 and n == 995); return game.coins end, GetSlots = function()
    local slots = {}
    for _, e in ipairs(game.bag) do slots[#slots + 1] = { obj = strict("Obj", { id = e[1], name = e[2], cost = e[4] or 1 }), count = e[3] } end
    slots[#slots + 1] = { count = 0 }
    return slots
end }) end })
config = strict("config", { Inv = strict("config.Inv", { INV = { id = 93 }, BANK = { id = 95 } }), Quest = numbered("quests", { name = 1, configName = 1, deprecated = 1, type = 1, questPoints = 1, difficulty = 1, isMembers = 1, hasStartedQuest = 1, hasFinishedQuest = 1 }),
    Achievement = numbered("achievements", { name = 1, configName = 1, progress = 1, runeScore = 1 }), Font = strict("Font", { MUSEO_SANS_15PT_REGULAR = { GetStringLineCount = function(_, t, width)
    local lines, used = 1, 0
    for word in t:gmatch("%S+") do
        local w = #word * 7
        if used > 0 and used + 7 + w > width then lines, used = lines + 1, w else used = used + (used > 0 and 7 or 0) + w end
    end
    return lines
end } }) })
ui = strict("ui", { Sprite = component("sprite"), Text = component("text"), Rectangle = component("rectangle"), AlignMode = strict("AlignMode", { TOPLEFT = 0, CENTRE = 1, BOTTOMRIGHT = 2, JUSTIFY = 3 }), Button = component("button"), InputField = component("input"),
    Hook = strict("Hook", { ONBUTTONPRESSED = 1 }), TextContentVisibilityMode = strict("V", { VISIBLE = 1 }), InputFieldFilterMode = strict("F", { ALPHANUMERIC = 1 }) })

function game.fire(e, payload) handlers[e](payload) end

-- Lets the game run for this many seconds: 50 Logic updates a second, a server tick every 0.6.
local tick = 0
function game.run(seconds)
    for _ = 1, math.floor(seconds * 50) do
        tick = tick + 1
        if tick % 50 == 0 then game.clock = game.clock + 1 end
        game.fire("Logic", { logicTick = tick })
        if tick % 30 == 0 then game.fire("ServerLogic") end
    end
end
function game.state(new) local old = game.now or 10; game.now = new; game.loggedIn = new == 30; game.fire("GameStateChanged", { oldState = old, newState = new }) end
function game.login(name, xp) game.name = name; game.xp = { [3] = 1154, [14] = 0 }; for k, v in pairs(xp or {}) do game.xp[k] = v end; game.state(30); game.run(2) end
function game.gain(skill, n) game.xp[skill] = (game.xp[skill] or 0) + n; game.run(0.6) end
function game.openPanel() game.closePanel(); game.layer = { width = game.width, height = game.height }; game.fire("ContentLayerReady", { component = game.layer }) end
function game.closePanel() for _, c in ipairs(game.components) do c.gone = true end; game.components = {} end
local function tile(x, z) return strict("CoordGrid", { x = x, z = z, level = 0 }) end
function game.npcGone(name, id, x, z) game.fire("NPCEntityRemoved", { npcEntity = strict("NPCEntity", { uid = {}, isValid = true, displayName = name, configID = id, coordGrid = tile(x, z) }) }) end
function game.npc(uid, name, id, x, z) return strict("NPCEntity", { uid = uid, isValid = true, displayName = name, configID = id, coordGrid = tile(x, z) }) end
-- Removed so early that nothing of it can be read any more.
function game.npcUnreadable(uid) game.fire("NPCEntityRemoved", { npcEntity = strict("NPCEntity", { uid = uid, isValid = false }) }) end
function game.taken(id, count, x, z) game.fire("ObjStackEntityRemoved", { objStackEntity = strict("ObjStackEntity", {}), objType = strict("Obj", { id = id }), count = count, isOwner = true }) end
-- Inventory 623 stands for the money pouch.
function game.pouch(coins) game.coins = coins; game.fire("InventoryUpdated", { inv = { id = 623 }, slotsUpdated = { 1 } }) end
function game.chat(text, sender) game.fire("ChatMessage", { chatMessage = text, senderNameUnfiltered = sender or "" }) end
function game.drop(id, name, count, x, z, other) game.fire("ObjStackEntityAdded", { objStackEntity = strict("ObjStackEntity", { coordGrid = tile(x, z) }), objType = strict("Obj", { id = id, name = name }), count = count, isOwner = not other }) end
function game.more(id, name, old, new, x, z) game.fire("ObjStackEntityChanged", { objStackEntity = strict("ObjStackEntity", { coordGrid = tile(x, z) }), objType = strict("Obj", { id = id, name = name }), oldCount = old, newCount = new, isOwner = true }) end
function game.carry(...) game.bag = { ... }; game.fire("InventoryUpdated", { inv = { id = 93 }, slotsUpdated = { 1 } }) end
-- What the player reads, one row per line.
function game.text()
    local rows = {}
    for i, c in ipairs(game.components) do
        local t = c.kind == "button" and "[" .. c.label .. "]" or c.content
        if not c.hidden and c.kind ~= "rectangle" and c.kind ~= "sprite" and t ~= "" then rows[#rows + 1] = { y = c.y, x = c.right and 999 or c.x, i = i, t = t } end
    end
    table.sort(rows, function(a, b) if a.y ~= b.y then return a.y < b.y elseif a.x ~= b.x then return a.x < b.x end return a.i < b.i end)
    local t = "\n"
    for i, r in ipairs(rows) do t = t .. (i == 1 and "" or rows[i - 1].y == r.y and " " or "\n") .. r.t end
    return t
end
function game.press(label) for _, c in ipairs(game.components) do if c.label == label and not c.hidden then c.press(c); return end end error("no button " .. label) end
function game.type(t) for _, c in ipairs(game.components) do if c.kind == "input" then c.content = t end end end

-- Starts the plugin, as turning it on or reloading it does.
function game.start()
    os.time = function() return game.clock end
    for m in pairs(package.loaded) do if ({ settings = 1, loot = 1, json = 1, journal = 1, tracker = 1, store = 1, website = 1, panel = 1, main = 1 })[m] then package.loaded[m] = nil end end
    game.requests, game.beats, game.journals, game.loot, handlers = {}, {}, {}, {}, {}
    require("main")
end
function game.reset() game.db = {}; game.npcs = {}; game.chatAllowed = true; game.permission = true; game.quests, game.achievements = {}, {}; game.server = nil; game.lootServer = nil; game.bag = {}; game.members = false; game.heart = nil; game.now = 10; game.loggedIn = false; game.closePanel(); game.start() end
return game
