-- Reads the quests and achievements of the character that is playing. The game has
-- no list of them, so every number is tried once and the ones that exist are kept.
-- A few are read at a time, so the game never has to wait.
local settings = require("settings")

local journal = {}

local QUEST_NORMAL = 0          -- not a seasonal quest or a tutorial
local ACHIEVEMENT_COMPLETE = -2
local ACHIEVEMENT_DEPRECATED = -4

local found = nil               -- the numbers that exist; nil until all were tried once
local reading = nil             -- the round that is going on, or nil

local function readQuest(id, into)
    local quest = config.Quest.FromID(id)
    if not quest or quest.deprecated or quest.type ~= QUEST_NORMAL or quest.name == "" then
        return false
    end
    into.quests[quest.configName] = {
        name = quest.name,
        state = quest.hasFinishedQuest and 2 or quest.hasStartedQuest and 1 or 0,
        points = quest.questPoints,
        difficulty = quest.difficulty,
        members = quest.isMembers,
    }
    into.questCount = into.questCount + 1
    return true
end

local function readAchievement(id, into)
    local achievement = config.Achievement.FromID(id)
    -- Tasks of a league are in the same list, but belong to another game mode.
    if not achievement or achievement.name == "" or achievement.configName:find("^LEAGUE") then
        return false
    end
    local progress = achievement.progress
    if progress == ACHIEVEMENT_DEPRECATED then
        return false
    end
    into.achievements.total = into.achievements.total + 1
    if progress == ACHIEVEMENT_COMPLETE then
        into.achievements.done = into.achievements.done + 1
        into.achievements.score = into.achievements.score + achievement.runeScore
    end
    return true
end

local function everyNumber()
    local list = {}
    for id = 0, settings.lastQuest do
        list[#list + 1] = { read = readQuest, id = id }
    end
    for id = 0, settings.lastAchievement do
        list[#list + 1] = { read = readAchievement, id = id }
    end
    return list
end

-- Forgets the round that is going on, for example because another character logged in.
function journal.reset()
    reading = nil
end

-- Reads the next few. Returns everything once a round is complete, otherwise nil.
function journal.step()
    if not reading then
        reading = {
            list = found or everyNumber(),
            at = 1,
            exists = {},
            result = { quests = {}, questCount = 0, achievements = { done = 0, total = 0, score = 0 } },
        }
    end
    local last = math.min(#reading.list, reading.at + settings.journalStep - 1)
    for i = reading.at, last do
        local entry = reading.list[i]
        -- A number that does not exist may give nothing or an error.
        local ok, exists = pcall(entry.read, entry.id, reading.result)
        if ok and exists then
            reading.exists[#reading.exists + 1] = entry
        end
    end
    reading.at = last + 1
    if reading.at <= #reading.list then
        return nil
    end
    local complete = reading
    reading = nil
    if complete.result.questCount == 0 then
        return nil -- not available right now
    end
    found = complete.exists
    return { quests = complete.result.quests, achievements = complete.result.achievements }
end

return journal
