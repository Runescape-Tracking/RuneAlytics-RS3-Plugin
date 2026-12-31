-- Finds out which drops are yours, and from what. The game does not say so directly.
-- There are four signs that a monster gave you something:
--   an object of yours appears on the ground where an NPC has just gone;
--   coins arrive in your money pouch, for example by a gold accumulator;
--   the chat says that your spring cleaner broke an item down;
--   you gain Prayer, Herblore or Farming XP without using anything you carry or that lies
--   on the ground: bones, herbs or seeds were used up at once. The game doesn't say which.
-- Things you drop yourself are recognised by leaving your backpack.
local settings = require("settings")

local loot = {
    last = nil, -- what happened to the last object of yours, for the panel
}

local near = {}      -- the NPCs around you by their unique number, as they were last seen
local gone = {}      -- NPCs that just disappeared: name, id, place, at, items
local fresh = {}     -- objects of yours that just appeared, not matched yet
local dropped = {}   -- objects that just left your backpack
local taken = {}     -- coins that just left the ground
local usedAt = {}    -- when an object of yours left the ground
local foughtAt = {}  -- when you gained combat XP
local backpack = nil -- how many of each object you carry, or nil when unknown
local purses = {}    -- how many coins each other inventory holds, such as the money pouch

-- In the game's console, to see on a test world why a drop is missing.
local function report(message)
    if settings.testWorld and log then
        log("RuneAlytics: " .. message)
    end
end

local function distance(a, b)
    if a.level ~= b.level then
        return math.huge
    end
    return math.max(math.abs(a.x - b.x), math.abs(a.z - b.z))
end

-- Forgets everything, for example after logging in or changing worlds: then all NPCs
-- disappear and old objects appear again, which looks just like a kill.
function loot.reset()
    near, gone, fresh, dropped, taken, usedAt, foughtAt, backpack = {}, {}, {}, {}, {}, {}, {}, nil
end

local function describe(npc)
    local tile = npc.coordGrid
    return {
        name = npc.displayName:gsub("<[^>]*>", ""), id = npc.configID, x = tile.x, z = tile.z, level = tile.level,
    }
end

-- An NPC disappeared. It may be dead, or just out of sight.
local function left(npc, now)
    if npc.name:find("%S") then
        npc.at, npc.items, npc.cleaned, npc.used, npc.itemAt = now, {}, {}, {}, nil
        gone[#gone + 1] = npc
    end
end

-- The game says that an NPC is removed. By then it can be too late to read it, and what
-- was seen last is used.
function loot.npcGone(npc, now)
    local _, uid = pcall(function() return npc.uid end)
    local readable, seen = pcall(describe, npc)
    seen = readable and seen or near[uid]
    near[uid] = nil
    if seen then
        left(seen, now)
    end
end

-- Looks at all NPCs around you. One that is no longer there, became another NPC or is
-- suddenly somewhere else has gone, also when the game did not say so.
function loot.look(npcs, now)
    local seen = {}
    for _, npc in ipairs(npcs) do
        if npc.isValid then
            local new, old = describe(npc), near[npc.uid]
            seen[npc.uid] = new
            if old and (old.id ~= new.id or distance(old, new) > settings.lootRange) then
                left(old, now)
            end
        end
    end
    for uid, old in pairs(near) do
        if not seen[uid] then
            left(old, now)
        end
    end
    near = seen
end

-- An object appeared on the ground, or more of it on the same tile. "player" is the
-- player's own tile: what comes into view far away was lying there already.
function loot.appeared(stack, object, count, isOwner, player, now)
    if count <= 0 then
        return
    end
    local tile = stack.coordGrid
    if not isOwner then
        report(object.name .. " belongs to somebody else")
    elseif distance(tile, player) > settings.lootSight then
        report(object.name .. " is too far away")
    else
        fresh[#fresh + 1] = {
            id = object.id, name = object.name, count = count,
            x = tile.x, z = tile.z, level = tile.level, at = now,
        }
    end
end

-- An object left the ground: picked up, or out of sight. Coins you pick up arrive in the
-- money pouch as well, but were already counted when they fell.
function loot.disappeared(object, count, isOwner, now)
    if isOwner and count > 0 then
        usedAt[#usedAt + 1] = { at = now }
    end
    if object.id == settings.coins and count > 0 then
        taken[#taken + 1] = { count = count, at = now }
    end
end

-- The backpack changed. What there is less of may have been dropped.
function loot.backpackChanged(inventory, now)
    local holds = {}
    for _, slot in pairs(inventory:GetSlots() or {}) do
        if slot.obj and slot.count > 0 then
            local held = holds[slot.obj.id] or { count = 0, cost = slot.obj.cost }
            held.count = held.count + slot.count
            holds[slot.obj.id] = held
        end
    end
    for id, before in pairs(backpack or {}) do
        local left = holds[id] and holds[id].count or 0
        if left < before.count then
            dropped[#dropped + 1] = { id = id, count = before.count - left, cost = before.cost, at = now }
        end
    end
    backpack = holds
end

-- Another inventory changed. "counts" is false when more coins say nothing about a kill,
-- for example right after logging in.
function loot.purseChanged(id, coins, player, counts, now)
    local gain = coins - (purses[id] or coins)
    purses[id] = coins
    if gain > 0 and counts then
        fresh[#fresh + 1] = {
            id = settings.coins, name = "Coins", count = gain, arrived = true,
            x = player.x, z = player.z, level = player.level, at = now,
        }
    end
end

-- Combat XP: without it, other XP near an NPC has nothing to do with a kill.
function loot.fought(now)
    if #foughtAt == 0 or now - foughtAt[#foughtAt].at >= 1 then
        foughtAt[#foughtAt + 1] = { at = now }
    end
end

-- XP in a skill that uses up bones, herbs or seeds.
function loot.gained(skill, xp, player, now)
    fresh[#fresh + 1] = {
        name = skill .. " XP", skill = skill, count = xp, arrived = true, used = true,
        x = player.x, z = player.z, level = player.level, at = now,
    }
end

-- What the spring cleaner calls it in the chat, in its different modes.
local CLEANED = { "dismantled", "disassembled", "broken down", "alchemised", "alched", "destroyed" }

-- On a test world the panel shows other lines with these words, to learn what the game says.
local HINTS = { "spring", "bury", "buried", "crush", "consum", "scatter", "bones", "ashes", "destroy", "convert", "broke" }

-- "2 x Rune dagger" or "Rune dagger x 2"
local function nameAndCount(text)
    local count, name = text:match("^%s*(%d+) x (.-)%s*$")
    if not count then
        name, count = text:match("^%s*(.-) x (%d+)%s*$")
    end
    return name, tonumber(count)
end

-- A message of the game itself. Only the name and number of a cleaned item are used.
function loot.message(text, player, now)
    local plain = text:gsub("<[^>]*>", "")
    local list
    for _, word in ipairs(CLEANED) do
        list = list or plain:match("^[%a ]*" .. word .. ": (.+)$")
    end
    if not list then
        for _, word in ipairs(settings.testWorld and HINTS or {}) do
            if plain:lower():find(word) then
                loot.last = 'Chat: "' .. plain:sub(1, 90) .. '"'
                report("not understood: " .. plain)
                break
            end
        end
        return
    end
    -- 1,000 -> 1000, and without the sentences after it.
    list = list:gsub("(%d),(%d%d%d)", "%1%2"):gsub("%. .*$", ""):gsub("%.$", "")
    for part in list:gmatch("[^,]+") do
        local name, count = nameAndCount(part)
        if name and name ~= "" and count > 0 then
            fresh[#fresh + 1] = {
                name = name, count = count, arrived = true, cleaned = true,
                x = player.x, z = player.z, level = player.level, at = now,
            }
        else
            report("not understood: " .. plain)
        end
    end
end

-- Whether something you carried or that lay on the ground was used at that moment.
local function wasUsed(object)
    for _, list in ipairs({ dropped, usedAt }) do
        for _, entry in ipairs(list) do
            if math.abs(entry.at - object.at) <= settings.lootSettle then
                return true
            end
        end
    end
    return false
end

local function wasFighting(object)
    for _, entry in ipairs(foughtAt) do
        if math.abs(entry.at - object.at) <= settings.lootWait then
            return true
        end
    end
    return false
end

local function wasDropped(object)
    for _, entry in ipairs(dropped) do
        if entry.id == object.id and entry.count >= object.count and math.abs(entry.at - object.at) <= settings.lootSettle then
            entry.count = entry.count - object.count
            return true
        end
    end
    return false
end

-- The coins that were not picked up from the ground or made with High or Low Level Alchemy.
local function givenCoins(object)
    for _, entry in ipairs(taken) do
        if math.abs(entry.at - object.at) <= settings.lootSettle then
            local both = math.min(entry.count, object.count)
            entry.count, object.count = entry.count - both, object.count - both
        end
    end
    for _, entry in ipairs(dropped) do
        local high, low = entry.cost * 6 // 10, entry.cost * 4 // 10
        if math.abs(entry.at - object.at) <= settings.lootSettle and (object.count == high or object.count == low) then
            return 0
        end
    end
    return object.count
end

-- The NPC that disappeared closest to the object, in place and in time. What arrived
-- without touching the ground has no place, so then the time counts most.
local function source(object)
    local range = object.arrived and settings.lootSight or settings.lootRange
    local best, bestScore = nil, math.huge
    for _, npc in ipairs(gone) do
        local tiles, seconds = distance(npc, object), math.abs(npc.at - object.at)
        local score = seconds + tiles / (object.arrived and 10 or 1)
        if tiles <= range and seconds <= settings.lootWait and score < bestScore then
            best, bestScore = npc, score
        end
    end
    return best
end

-- Why nothing fitted, for the panel.
local function nearest(object)
    local best, tiles = nil, math.huge
    for _, npc in ipairs(gone) do
        if distance(npc, object) < tiles then
            best, tiles = npc, distance(npc, object)
        end
    end
    if best then
        return string.format("%s was %d tiles and %d s away", best.name, tiles, math.floor(math.abs(best.at - object.at)))
    end
    return "no monster seen"
end

local function add(npc, object, now)
    if object.used then
        npc.used[object.skill] = (npc.used[object.skill] or 0) + object.count
    elseif object.cleaned then
        npc.cleaned[object.name] = (npc.cleaned[object.name] or 0) + object.count
    else
        local id = tostring(object.id)
        npc.items[id] = npc.items[id] or { name = object.name, count = 0 }
        npc.items[id].count = npc.items[id].count + object.count
    end
    npc.itemAt = now
    loot.last = "Last drop: " .. object.name .. " from " .. npc.name
    report(object.name .. " from " .. npc.name)
end

-- Finds the NPC of one object. Returns true when there is nothing left to do with it.
local function settle(object, now)
    local age = now - object.at
    if age < settings.lootSettle then
        return false -- the events of one kill come in any order
    end
    if not object.checked then
        object.checked = true
        if object.used then
            object.count = (wasUsed(object) or not wasFighting(object)) and 0 or object.count
        elseif object.arrived and not object.cleaned then
            object.count = givenCoins(object)
        end
        if object.count == 0 or not object.arrived and wasDropped(object) then
            return true
        end
    end
    local npc = source(object)
    if npc then
        add(npc, object, now)
        return true
    elseif age >= settings.lootWait then
        -- Coins also come from trading and much else.
        if not object.arrived then
            loot.last = "Not counted: " .. object.name .. ", " .. nearest(object)
        end
        report(object.name .. " appeared, but no monster disappeared near it")
        return true
    end
    return false
end

local function forgetOld(list, now)
    for i = #list, 1, -1 do
        if now - list[i].at > 2 * settings.lootSettle then
            table.remove(list, i)
        end
    end
end

-- Returns the kills that are complete:
-- { npc =, npcId =, items = { ["526"] = { name =, count = } }, cleaned = { ["Rune dagger"] = 1 },
--   used = { prayer = 4 } }
-- A monster gets lootWait seconds, because its drops do not all come at once.
function loot.step(now)
    for i = #fresh, 1, -1 do
        if settle(fresh[i], now) then
            table.remove(fresh, i)
        end
    end
    local kills = {}
    for i = #gone, 1, -1 do
        local npc = gone[i]
        local done = now - npc.at > settings.lootWait + settings.lootSettle
        if npc.itemAt and done and now - npc.itemAt > settings.lootSettle then
            kills[#kills + 1] = { npc = npc.name, npcId = npc.id, items = npc.items, cleaned = npc.cleaned, used = npc.used }
            table.remove(gone, i)
        elseif not npc.itemAt and now - npc.at > 2 * settings.lootWait then
            table.remove(gone, i)
        end
    end
    forgetOld(dropped, now)
    forgetOld(taken, now)
    forgetOld(usedAt, now)
    while foughtAt[1] and now - foughtAt[1].at > 2 * settings.lootWait do
        table.remove(foughtAt, 1)
    end
    return kills
end

return loot
