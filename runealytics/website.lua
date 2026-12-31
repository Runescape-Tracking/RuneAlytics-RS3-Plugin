-- Everything that goes to runealytics.com, and nothing else does: linking a
-- character with a code, its XP sessions, its drops, its quests and achievements,
-- whether it is playing, and unlinking. Nothing is sent before the player links, and
-- only while the player allows web access.
local settings = require("settings")
local json = require("json")
local store = require("store")

local website = {
    message = nil,       -- what the panel tells the player about the last request
    waitingSince = nil,  -- when the open request was sent; one at a time
    retryAt = 0,         -- not before this moment after a failure
    retryWait = settings.retryFirst,
}

local requestNumber = 0

function website.allowed()
    return Plugin.HasPermission(PluginPermissions.httpAccess)
end

function website.busy(now)
    if website.waitingSince and now - website.waitingSince > settings.requestTimeout then
        website.waitingSince = nil
    end
    return website.waitingSince ~= nil
end

local function newRequest(path, token)
    local request = HTTPRequest.new(Plugin.urls.site, "/api/rs3/plugin/" .. path)
    request:AddHeader("Content-Type", "application/json")
    request:AddHeader("Accept", "application/json")
    if token then
        request:AddHeader("Authorization", "Bearer " .. token)
    end
    return request
end

-- Sends one request. onAnswer gets the HTTP status (0 without an answer) and the text.
local function post(path, token, body, now, onAnswer)
    website.waitingSince = now
    requestNumber = requestNumber + 1
    local number = requestNumber
    newRequest(path, token):Post(json.encode(body), function(answer)
        -- The answer to a request that was already given up is ignored.
        if number ~= requestNumber or not website.waitingSince then
            return
        end
        website.waitingSince = nil
        onAnswer(answer.responseCode or 0, answer.data or "")
    end)
end

function website.link(name, code, now)
    if website.busy(now) then
        website.message = "One moment, still sending."
        return
    end
    website.message = "Linking..."
    post("link", nil, { verification_code = code, name = name, version = settings.version }, now, function(status, answer)
        local token = json.field(answer, "token")
        if status == 200 and token then
            store.setToken(name, token)
            website.retryAt = 0
            website.message = "Your XP is now saved."
        elseif status >= 400 and status < 500 then
            website.message = json.field(answer, "message") or "That did not work. Try again."
        else
            website.message = "The website did not answer. Try again in a moment."
        end
    end)
end

-- Tells the website that the character is playing, or stopped. Returns false when it
-- is not linked. A lost one does no harm, so it does not wait for other requests.
function website.heartbeat(name, online)
    local token = store.token(name)
    if not token or not website.allowed() then
        return false
    end
    -- Only members can be on a members world, so this shows that the player is one.
    local members = online and World.IsAvailable() and World.IsMembers()
    local body = { online = online, members = members, version = settings.version }
    newRequest("heartbeat", token):Post(json.encode(body), function(answer)
        -- Unlinked on the website. The player may have linked again in the meantime.
        if answer.responseCode == 401 and store.token(name) == token then
            store.setToken(name, nil)
            if online then
                website.message = json.field(answer.data or "", "message")
            end
        end
    end)
    return true
end

function website.unlink(name, now)
    local token = store.token(name)
    if not token then
        return
    end
    store.setToken(name, nil)
    website.message = "Unlinked. Saved sessions stay on the website."
    if website.allowed() and not website.busy(now) then
        post("unlink", token, {}, now, function() end)
    end
end

function website.canSend(name, now)
    return website.allowed() and now >= website.retryAt and not website.busy(now) and store.token(name) ~= nil
end

-- Sends a session. onDone is called with true once the website has it, and also when
-- it can never be accepted, so that the same session is not sent forever.
function website.send(name, saved, now, onDone)
    local clock = store.clock()
    local body = {
        session = saved.key,
        seconds = saved.seconds,
        elapsed = saved.elapsed,
        skills = saved.skills,
        test = settings.testWorld,
        version = settings.version,
    }
    if clock and saved.endedAt > 0 then
        body.ago = math.max(0, clock - saved.endedAt)
    end
    post("xp", store.token(name), body, now, function(status, answer)
        if status == 200 or status == 422 then
            website.retryWait = settings.retryFirst
            onDone(true)
        elseif status == 401 then
            store.setToken(name, nil)
            website.message = json.field(answer, "message")
            onDone(false)
        else
            website.retryAt = now + website.retryWait
            website.retryWait = math.min(website.retryWait * 2, settings.retryMax)
            onDone(false)
        end
    end)
end

-- Sends kills to "loot", or quests and achievements to "progress". onDone is called
-- like that of a session.
function website.sendTo(path, name, body, now, onDone)
    post(path, store.token(name), body, now, function(status, answer)
        if status == 401 then
            store.setToken(name, nil)
            website.message = json.field(answer, "message")
        elseif status == 200 or status == 422 then
            website.retryWait = settings.retryFirst
        else
            website.retryAt = now + website.retryWait
            website.retryWait = math.min(website.retryWait * 2, settings.retryMax)
        end
        onDone(status == 200 or status == 422)
    end)
end

return website
