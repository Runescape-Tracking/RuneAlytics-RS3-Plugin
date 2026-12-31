-- The XP tracker: turns "this skill now has this much XP" into a training session.
-- It knows nothing about the game or the website, so it can be tested on its own.
local settings = require("settings")

local Tracker = {}
Tracker.__index = Tracker

function Tracker.new()
    return setmetatable({
        known = {},    -- skill -> the XP we last saw
        session = nil, -- the session that is running, if any
    }, Tracker)
end

-- A name for a session or a kill that no other one has.
function Tracker.newKey()
    local key = {}
    for i = 1, 24 do
        key[i] = string.format("%x", math.random(0, 15))
    end
    return table.concat(key)
end

-- After logging in: XP gained elsewhere (such as on mobile) is not part of a session.
function Tracker:forgetXp()
    self.known = {}
end

-- A skill has this much XP now. Returns the gain, and the session that ended because
-- the player had not trained for a long time (or nil).
function Tracker:update(skill, xp, now)
    local before = self.known[skill]
    self.known[skill] = xp
    if before == nil or xp <= before then
        return 0, nil
    end

    local gain = xp - before
    local ended = nil
    if self.session and now - self.session.last > settings.newSessionAfter then
        ended = self:finish()
    end
    if not self.session then
        self.session = { key = Tracker.newKey(), start = now, last = now, active = 0, gained = 0, skills = {} }
    end

    local session = self.session
    session.active = session.active + math.min(now - session.last, settings.idleAfter)
    session.last = now
    session.gained = session.gained + gain
    local entry = session.skills[skill] or { gained = 0, xp = 0 }
    entry.gained = entry.gained + gain
    entry.xp = xp
    session.skills[skill] = entry
    return gain, ended
end

-- Ends the running session and returns it (or nil).
function Tracker:finish()
    local session = self.session
    self.session = nil
    return session
end

-- Active training time in seconds, up to this moment.
function Tracker:activeTime(now)
    local session = self.session
    if not session then
        return 0
    end
    return session.active + math.min(now - session.last, settings.idleAfter)
end

-- XP per hour for a gain in the running session, or nil while it is too early to tell.
function Tracker:perHour(gained, now)
    local active = self:activeTime(now)
    if active < settings.rateAfter then
        return nil
    end
    return math.floor(gained / active * 3600)
end

-- The trained skills, most XP first.
function Tracker:trained()
    local list = {}
    if self.session then
        for skill, entry in pairs(self.session.skills) do
            list[#list + 1] = { skill = skill, gained = entry.gained }
        end
        table.sort(list, function(a, b)
            if a.gained ~= b.gained then
                return a.gained > b.gained
            end
            return a.skill < b.skill
        end)
    end
    return list
end

return Tracker
