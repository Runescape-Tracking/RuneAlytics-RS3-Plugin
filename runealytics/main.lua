-- RuneAlytics for RuneScape: tracks the XP you gain, and can save your sessions and
-- drops on runealytics.com. The tracker works without the website.
--
--   settings.lua  every number the plugin uses
--   tracker.lua   turns XP into sessions
--   loot.lua      finds out which drops are yours, and from what
--   journal.lua   reads quests and achievements
--   store.lua     what is kept on this computer
--   website.lua   everything that is sent to runealytics.com
--   panel.lua     the panel in the Plugins window
local settings = require("settings")
local Tracker = require("tracker")
local store = require("store")
local website = require("website")
local loot = require("loot")
local journal = require("journal")
local json = require("json")
local panel = require("panel")

-- The website's name of each skill, and the game's.
local SKILLS = {
    attack = SkillType.ATTACK, defence = SkillType.DEFENCE, strength = SkillType.STRENGTH,
    constitution = SkillType.HITPOINTS, ranged = SkillType.RANGED, prayer = SkillType.PRAYER,
    magic = SkillType.MAGIC, cooking = SkillType.COOKING, woodcutting = SkillType.WOODCUTTING,
    fletching = SkillType.FLETCHING, fishing = SkillType.FISHING, firemaking = SkillType.FIREMAKING,
    crafting = SkillType.CRAFTING, smithing = SkillType.SMITHING, mining = SkillType.MINING,
    herblore = SkillType.HERBLORE, agility = SkillType.AGILITY, thieving = SkillType.THIEVING,
    slayer = SkillType.SLAYER, farming = SkillType.FARMING, runecrafting = SkillType.RUNECRAFTING,
    hunter = SkillType.HUNTER, construction = SkillType.CONSTRUCTION, summoning = SkillType.SUMMONING,
    dungeoneering = SkillType.DUNGEONEERING, divination = SkillType.DIVINATION,
    invention = SkillType.INVENTION, archaeology = SkillType.ARCHAEOLOGY, necromancy = SkillType.NECROMANCY,
}

local TICKS_PER_SECOND = 50 -- the game's fixed speed for the Logic event

local now = 0            -- the plugin's own clock, in seconds
local name = nil         -- the character that is playing, or nil
local tracker = Tracker.new()
local saved = {}         -- finished sessions of this character the website does not have
local changed = false    -- the running session has XP that is not saved yet
local unsent = false     -- the running session has XP that is not sent yet
local lastSave, lastSend = 0, 0
local lastHeartbeat = nil -- when the website last heard that "name" is playing; nil when it is not
local kills = {}          -- kills with a drop that the website does not have yet
local lastKills = 0       -- when kills were sent last
local quietUntil = 0      -- no drops are looked for before this moment
local journalAt = 0       -- when the next round of quests and achievements starts
local journalNew = nil    -- quests and achievements the website does not have yet
local journalSent = nil   -- the last ones it has, as text
local inGame = true       -- false on the login screen and in the lobby

-- The name as the website knows it: no colour tags, and normal spaces.
local function characterName()
    local entity = Player.GetEntity()
    if not entity or not entity.isValid then
        return nil
    end
    local plain = entity.displayName:gsub("<[^>]*>", ""):gsub("\194\160", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return plain ~= "" and plain or nil
end

local function saveRunning()
    if name and changed and tracker.session then
        store.save("session", name, store.pack(tracker.session, now))
        changed = false
    end
    lastSave = now
end

-- Puts a session that ended with the others that wait for the website.
local function keep(session)
    if name and session then
        local packed = store.pack(session, now)
        store.save("session", name, packed)
        saved[#saved + 1] = packed
        while #saved > settings.maxSaved do
            store.remove("session", name, table.remove(saved, 1))
        end
    end
    changed, unsent = false, false
end

-- The website shows the character as online while this keeps coming.
local function heartbeat()
    if inGame and (not lastHeartbeat or now - lastHeartbeat >= settings.heartbeatEvery) and website.heartbeat(name, true) then
        lastHeartbeat = now
    end
end

local function stopHeartbeat()
    if name and lastHeartbeat then
        website.heartbeat(name, false)
    end
    lastHeartbeat = nil
end

local function switchCharacter(newName)
    stopHeartbeat()
    keep(tracker:finish())
    name = newName
    tracker = Tracker.new()
    website.message = nil
    journal.reset()
    journalAt, journalNew, journalSent = 0, nil, nil
    loot.reset()
    loot.last = nil
    saved = store.list("session", name, settings.maxSaved)
    kills = store.list("kill", name, settings.maxKills)
end

-- Where the player is, or nil.
local function playerTile()
    local entity = Player.GetEntity()
    return entity and entity.isValid and entity.coordGrid or nil
end

-- Right after arriving somewhere, everything in sight appears at once. Those are not drops.
local function looting()
    return inGame and now >= quietUntil
end

-- Skills in which bones, herbs and seeds of a kill can be used up at once.
local USED_ON_DROP = { prayer = true, herblore = true, farming = true }
local COMBAT = { attack = true, strength = true, defence = true, constitution = true, ranged = true, magic = true, necromancy = true }

local function readXp()
    -- Every character has XP in Constitution. Without it the game has not sent the skills yet.
    if Player.GetXPUncapped(SkillType.HITPOINTS) <= 0 then
        return
    end
    for skill, id in pairs(SKILLS) do
        local gain, ended = tracker:update(skill, Player.GetXPUncapped(id), now)
        if ended then
            keep(ended)
        end
        if gain > 0 then
            changed, unsent = true, true
            if COMBAT[skill] then
                loot.fought(now)
            end
            local tile = USED_ON_DROP[skill] and playerTile()
            if tile and looting() then
                loot.gained(skill, gain, tile, now)
            end
        end
    end
end

-- Kills are kept without a link too, so that they are there once the player links.
local function readLoot()
    if looting() then
        loot.look(NPCList.All(), now)
    end
    for _, kill in ipairs(loot.step(now)) do
        kill.key = Tracker.newKey()
        kill.endedAt = store.clock() or 0
        store.save("kill", name, kill)
        kills[#kills + 1] = kill
        while #kills > settings.maxKills do
            store.remove("kill", name, table.remove(kills, 1))
        end
    end
end

local function sendKills(owner)
    local clock = store.clock()
    local body = { kills = {}, test = settings.testWorld, version = settings.version }
    local sent = {}
    for i = 1, math.min(#kills, settings.killsAtOnce) do
        local kill = kills[i]
        sent[kill.key] = kill
        body.kills[kill.key] = {
            npc = kill.npc, npcId = kill.npcId, items = kill.items, cleaned = kill.cleaned, used = kill.used,
            ago = clock and kill.endedAt > 0 and math.max(0, clock - kill.endedAt) or 0,
        }
    end
    lastKills = now
    website.sendTo("loot", owner, body, now, function(done)
        if not done then
            return
        end
        for _, kill in pairs(sent) do
            store.remove("kill", owner, kill)
        end
        -- The player may have switched character in the meantime.
        for i = #kills, 1, -1 do
            if sent[kills[i].key] then
                table.remove(kills, i)
            end
        end
    end)
end

-- Only for a linked character: nothing else uses it.
local function readJournal()
    if now < journalAt or journalNew or not website.allowed() or not store.token(name) then
        return
    end
    local complete = journal.step()
    if complete then
        journalAt = now + settings.journalEvery
        complete.test = settings.testWorld
        complete.version = settings.version
        if json.encode(complete) ~= journalSent then
            journalNew = complete
        end
    end
end

-- Sends one thing: first the sessions that ended, then the one that is running, then
-- drops, then quests and achievements.
local function sendNext()
    if not name or not website.canSend(name, now) then
        return
    end
    local owner = name
    if saved[1] then
        local first = saved[1]
        website.send(owner, first, now, function(done)
            if done then
                store.remove("session", owner, first)
                -- The player may have switched character in the meantime.
                if saved[1] == first then
                    table.remove(saved, 1)
                end
            end
        end)
    elseif unsent and now - lastSend >= settings.sendEvery then
        lastSend = now
        unsent = false
        website.send(owner, store.pack(tracker.session, now), now, function(done)
            if not done and owner == name and tracker.session then
                unsent = true
            end
        end)
    elseif kills[1] and now - lastKills >= settings.sendEvery then
        sendKills(owner)
    elseif journalNew then
        local body = journalNew
        website.sendTo("progress", owner, body, now, function(done)
            if done and journalNew == body then
                journalSent, journalNew = json.encode(body), nil
            end
        end)
    end
end

-- The connection in the panel: a short heading, and what to do or what went wrong.
local function connection(linked)
    if not name then
        return "Not playing", "Log in to a character to start."
    elseif not website.allowed() then
        return "Web access is off", "Allow web access for this plugin to save your XP."
    elseif linked then
        local detail = loot.last or website.message or ""
        if not Plugin.HasPermission(PluginPermissions.chatAccess) then
            detail = detail .. (detail == "" and "" or " · ") .. "Broken down items need chat: ppe runealytics chatAccess"
        end
        return settings.testWorld and "Linked (testing)" or "Linked", detail
    end
    return "Not linked", website.message or "Get your code on runealytics.com/rs3/plugin"
end

local function refreshPanel()
    if not panel.isOpen() then
        return
    end
    local skills = tracker:trained()
    for _, entry in ipairs(skills) do
        entry.perHour = tracker:perHour(entry.gained, now)
    end
    local gained = tracker.session and tracker.session.gained or 0
    local linked = name ~= nil and store.token(name) ~= nil
    local heading, detail = connection(linked)
    panel.refresh({
        gained = gained,
        perHour = tracker:perHour(gained, now),
        active = tracker:activeTime(now),
        skills = skills,
        linked = linked,
        canLink = name ~= nil and website.allowed(),
        heading = heading,
        detail = detail,
    })
end

local actions = {}

function actions.newSession()
    keep(tracker:finish())
    refreshPanel()
end

function actions.link(code)
    code = (code or ""):gsub("%s", ""):upper()
    if #code ~= 8 then
        website.message = "The code has 8 characters."
    elseif name then
        website.link(name, code, now)
    end
    refreshPanel()
end

function actions.unlink()
    if name then
        website.unlink(name, now)
        lastHeartbeat = nil
    end
    refreshPanel()
end

local ticks = 0
Event.Logic.Subscribe("runealyticsClock", function()
    ticks = ticks + 1
    now = ticks / TICKS_PER_SECOND
    if ticks % TICKS_PER_SECOND == 0 then
        refreshPanel()
    end
end)

-- About every 0.6 seconds while the game is running.
Event.ServerLogic.Subscribe("runealyticsXp", function()
    if not Player.IsAvailable() then
        return
    end
    local current = characterName()
    if not current then
        return
    end
    if current ~= name then
        switchCharacter(current)
    end
    readXp()
    readLoot()
    if now - lastSave >= settings.saveEvery then
        saveRunning()
    end
    heartbeat()
    readJournal()
    sendNext()
end)

local function appeared(event, count)
    local tile = playerTile()
    if tile and looting() then
        loot.appeared(event.objStackEntity, event.objType, count, event.isOwner, tile, now)
    end
end

Event.NPCEntityRemoved.Subscribe("runealyticsNpc", function(event)
    if looting() then
        loot.npcGone(event.npcEntity, now)
    end
end)

Event.ObjStackEntityAdded.Subscribe("runealyticsDrop", function(event)
    appeared(event, event.count)
end)

Event.ObjStackEntityChanged.Subscribe("runealyticsDrops", function(event)
    appeared(event, event.newCount - event.oldCount)
    loot.disappeared(event.objType, event.oldCount - event.newCount, event.isOwner, now)
end)

Event.ObjStackEntityRemoved.Subscribe("runealyticsTaken", function(event)
    loot.disappeared(event.objType, event.count, event.isOwner, now)
end)

Event.InventoryUpdated.Subscribe("runealyticsBackpack", function(event)
    local inventory = Inventory.Find(event.inv.id)
    if not inventory or not inventory.isValid then
        return
    end
    local tile = playerTile()
    if event.inv.id == config.Inv.INV.id then
        loot.backpackChanged(inventory, now)
    elseif tile and event.inv.id ~= config.Inv.BANK.id then
        loot.purseChanged(event.inv.id, inventory:GetTotal(settings.coins), tile, looting(), now)
    end
end)

-- Only comes when the player allows the plugin to read the chat. What players say is
-- skipped, and no message ever leaves this computer.
Event.ChatMessage.Subscribe("runealyticsChat", function(event)
    local tile = playerTile()
    if event.senderNameUnfiltered == "" and tile and looting() then
        loot.message(event.chatMessage, tile, now)
    end
end)

Event.GameStateChanged.Subscribe("runealyticsState", function(event)
    -- Switching worlds or a short connection loss is not logging out.
    inGame = event.newState ~= GameState.LOGINSCREEN and event.newState ~= GameState.LOBBY
    if not inGame then
        stopHeartbeat()
    end
    loot.reset()
    quietUntil = now + 2 * settings.lootSettle
    if event.newState ~= GameState.GAME and event.newState ~= GameState.LOADING then
        saveRunning()
        -- XP gained while away is not part of the session.
        tracker:forgetXp()
    end
end)

Event.ContentLayerReady.Subscribe("runealyticsPanel", function(event)
    panel.open(event.component, actions)
    refreshPanel()
end)
