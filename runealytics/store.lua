-- What the plugin keeps on this computer: the login of each linked character, and
-- the sessions the website does not have yet. The game keeps one store for all
-- characters on a computer, so every entry has the character's name in it.
local settings = require("settings")

local store = {}

local function tokenKey(name)
    return "token:" .. name:lower()
end

local function sessionPrefix(name)
    return "session:" .. name:lower() .. ":"
end

function store.token(name)
    return PersistentDB:GetString(tokenKey(name))
end

function store.setToken(name, token)
    if token then
        PersistentDB:SetString(tokenKey(name), token)
    else
        PersistentDB:Delete(tokenKey(name))
    end
end

-- The time of day in seconds, or nil if the game does not offer it.
function store.clock()
    if os and os.time then
        return os.time()
    end
    return nil
end

-- A running session as it is saved and sent. "now" is the plugin's own clock.
function store.pack(session, now)
    local clock = store.clock()
    local skills = {}
    for skill, entry in pairs(session.skills) do
        skills[skill] = { gained = entry.gained, xp = entry.xp }
    end
    return {
        key = session.key,
        seconds = math.floor(session.active),
        elapsed = math.floor(session.last - session.start),
        endedAt = clock and math.floor(clock - (now - session.last)) or 0,
        skills = skills,
    }
end

function store.save(name, saved)
    PersistentDB:SetStructuredData(sessionPrefix(name) .. saved.key, saved)
end

function store.remove(name, saved)
    PersistentDB:Delete(sessionPrefix(name) .. saved.key)
end

-- All saved sessions of a character, oldest first. More than the maximum are dropped.
function store.sessions(name)
    local prefix, list = sessionPrefix(name), {}
    PersistentDB:IterateEntries(function(key, value)
        if key:sub(1, #prefix) == prefix and type(value) == "table" and value.key and value.skills then
            list[#list + 1] = value
        end
        return false -- keep looking
    end)
    table.sort(list, function(a, b)
        if a.endedAt ~= b.endedAt then
            return a.endedAt < b.endedAt
        end
        return a.key < b.key
    end)
    while #list > settings.maxSaved do
        store.remove(name, table.remove(list, 1))
    end
    return list
end

return store
