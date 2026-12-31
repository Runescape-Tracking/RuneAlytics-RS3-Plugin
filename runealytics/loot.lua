-- Finds out which drops are yours, and from what. The game does not say so directly.
-- There are three signs that a monster gave you something:
--   an object of yours appears on the ground where an NPC has just gone;
--   coins arrive in your money pouch, for example by a gold accumulator;
--   the chat says that your spring cleaner broke an item down.
-- Things you drop yourself are recognised by leaving your backpack.
local settings = require("settings")

local loot = {
    last = nil, -- what happened to the last object of yours, for the panel
}

local gone = {}      -- NPCs that just disappeared: name, id, place, at, items
local fresh = {}     -- objects of yours that just appeared, not matched yet
local dropped = {}   -- objects that just left your backpack
local taken = {}     -- coins that just left the ground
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
    gone, fresh, dropped, taken, backpack = {}, {}, {}, {}, nil
end

-- An NPC disappeared. It may be dead, or just out of sight.
function loot.npcGone(npc, now)
    local name = npc.displayName:gsub("<[^>]*>", "")
    local tile = npc.coordGrid
    if name:find("%S") then
        gone[#gone + 1] = {
            name = name, id = npc.configID, x = tile.x, z = tile.z, level = tile.level,
            at = now, items = {}, cleaned = {}, itemAt = nil,
        }
    end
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
function loot.disappeared(object, count, now)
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

-- What the spring cleaner calls it in the chat, in its different modes.
local CLEANED = { "dismantled", "disassembled", "broken down", "alchemised", "alched", "destroyed" }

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
        if plain:lower():find("spring") then
            report("not understood: " .. plain)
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

local function add(npc, object, now)
    if object.cleaned then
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
        if object.arrived and not object.cleaned then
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
            loot.last = "Not counted: " .. object.name .. ", no monster seen"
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
-- { npc =, npcId =, items = { ["526"] = { name =, count = } }, cleaned = { ["Rune dagger"] = 1 } }
function loot.step(now)
    for i = #fresh, 1, -1 do
        if settle(fresh[i], now) then
            table.remove(fresh, i)
        end
    end
    local kills = {}
    for i = #gone, 1, -1 do
        local npc = gone[i]
        if npc.itemAt and now - npc.itemAt > settings.lootSettle then
            kills[#kills + 1] = { npc = npc.name, npcId = npc.id, items = npc.items, cleaned = npc.cleaned }
            table.remove(gone, i)
        elseif not npc.itemAt and now - npc.at > settings.lootWait + settings.lootSettle then
            table.remove(gone, i)
        end
    end
    forgetOld(dropped, now)
    forgetOld(taken, now)
    return kills
end

return loot
