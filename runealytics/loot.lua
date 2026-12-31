-- Finds out which drops are yours, and from what. The game does not say so directly:
-- it only tells that an object appeared on the ground, whether it belongs to you, and
-- that an NPC is gone. An object of yours that appears where an NPC has just gone is
-- its drop. Things you drop yourself are recognised by leaving your backpack.
local settings = require("settings")

local loot = {}

local gone = {}      -- NPCs that just disappeared: name, id, place, at, items
local fresh = {}     -- objects of yours that just appeared, not matched yet
local dropped = {}   -- objects that just left your backpack
local backpack = nil -- how many of each object you carry, or nil when unknown

-- Forgets everything, for example after logging in or changing worlds: then all NPCs
-- disappear and old objects appear again, which looks just like a kill.
function loot.reset()
    gone, fresh, dropped, backpack = {}, {}, {}, nil
end

-- An NPC disappeared. It may be dead, or just out of sight.
function loot.npcGone(npc, now)
    local tile = npc.coordGrid
    gone[#gone + 1] = {
        name = npc.displayName:gsub("<[^>]*>", ""), id = npc.configID,
        x = tile.x, z = tile.z, level = tile.level, at = now, items = {}, any = false,
    }
end

-- An object appeared on the ground, or more of it on the same tile.
function loot.appeared(stack, object, count, isOwner, now)
    if not isOwner or count <= 0 then
        return
    end
    local tile = stack.coordGrid
    fresh[#fresh + 1] = {
        id = object.id, name = object.name, count = count,
        x = tile.x, z = tile.z, level = tile.level, at = now,
    }
end

-- The backpack changed. What there is less of may have been dropped.
function loot.backpackChanged(inventory, now)
    local holds = {}
    for _, slot in pairs(inventory:GetSlots() or {}) do
        if slot.obj and slot.count > 0 then
            holds[slot.obj.id] = (holds[slot.obj.id] or 0) + slot.count
        end
    end
    for id, count in pairs(backpack or {}) do
        if (holds[id] or 0) < count then
            dropped[#dropped + 1] = { id = id, count = count - (holds[id] or 0), at = now }
        end
    end
    backpack = holds
end

local function wasDropped(object)
    for _, entry in ipairs(dropped) do
        if entry.id == object.id and entry.count >= object.count and math.abs(entry.at - object.at) <= settings.lootWait then
            entry.count = entry.count - object.count
            return true
        end
    end
    return false
end

-- The nearest NPC that disappeared around the time the object appeared.
local function source(object)
    local best, bestDistance = nil, settings.lootRange + 1
    for _, npc in ipairs(gone) do
        local distance = math.max(math.abs(npc.x - object.x), math.abs(npc.z - object.z))
        if npc.level == object.level and math.abs(npc.at - object.at) <= settings.lootWait and distance < bestDistance then
            best, bestDistance = npc, distance
        end
    end
    return best
end

local function forgetOld(list, now, age)
    for i = #list, 1, -1 do
        if now - list[i].at > age then
            table.remove(list, i)
        end
    end
end

-- Returns the kills that are complete: { npc =, npcId =, items = { ["526"] = { name =, count = } } }
function loot.step(now)
    -- Everything gets a moment, because the events of one kill come in any order.
    for i = #fresh, 1, -1 do
        local object = fresh[i]
        if now - object.at >= settings.lootWait then
            table.remove(fresh, i)
            local npc = not wasDropped(object) and source(object)
            if npc then
                local id = tostring(object.id)
                npc.items[id] = npc.items[id] or { name = object.name, count = 0 }
                npc.items[id].count = npc.items[id].count + object.count
                npc.any = true
            end
        end
    end
    local kills = {}
    -- An object may come lootWait after the NPC, and then waits that long itself.
    local done = 2 * settings.lootWait + 1
    for _, npc in ipairs(gone) do
        if npc.any and now - npc.at > done then
            kills[#kills + 1] = { npc = npc.name, npcId = npc.id, items = npc.items }
        end
    end
    forgetOld(gone, now, done)
    forgetOld(dropped, now, done)
    return kills
end

return loot
