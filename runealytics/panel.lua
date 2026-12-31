-- The panel in the game's Plugins window. It only shows what "view" gives it, and
-- calls "actions" when a button is pressed.
local settings = require("settings")

local panel = {}

local WHITE = Vector4.new(1.0, 1.0, 1.0, 1.0)
local GREY = Vector4.new(0.7, 0.7, 0.7, 1.0)
local GREEN = Vector4.new(0.35, 0.85, 0.45, 1.0)

local MARGIN = 10
local LINE = 20
local BUTTON = 30

local parts = nil -- the texts and buttons of the open panel; nil while it is closed

-- 1234567 -> 1.23M
local function short(number)
    if number >= 1000000000 then
        return string.format("%.2fB", number / 1000000000)
    elseif number >= 1000000 then
        return string.format("%.2fM", number / 1000000)
    elseif number >= 10000 then
        return string.format("%.1fK", number / 1000)
    end
    return string.format("%d", number)
end

local function duration(seconds)
    local minutes = math.floor(seconds / 60)
    if minutes < 60 then
        return minutes .. " min"
    end
    return math.floor(minutes / 60) .. " h " .. (minutes % 60) .. " min"
end

local function rate(perHour)
    return perHour and short(perHour) .. "/h" or "-"
end

-- One line of text over the full width. Returns the text and the next free height.
local function line(parent, y, colour, height)
    local text = ui.Text.new(parent)
    text:SetPos(MARGIN, y)
    text:SetSize(-2 * MARGIN, height or LINE, 1.0, 0.0)
    text.font = id.Font.MUSEO_SANS_15PT_REGULAR
    text.colour = colour
    text.content = ""
    return text, y + (height or LINE)
end

local function button(parent, y, label, onPress)
    local component = ui.Button.new(parent)
    component:SetPos(MARGIN, y)
    component:SetSize(-2 * MARGIN, BUTTON, 1.0, 0.0)
    component.stylesheetID = id.StyleSheet.BUTTON_DEFAULT
    component.label = label
    component:Subscribe(ui.Hook.ONBUTTONPRESSED, onPress)
    return component, y + BUTTON + 6
end

-- Fills the empty layer the game gives us each time the panel opens.
function panel.open(parent, actions)
    local y = MARGIN
    local new = { skills = {} }
    new.title, y = line(parent, y, WHITE)
    new.total, y = line(parent, y, GREEN)
    new.time, y = line(parent, y, GREY)
    y = y + 6
    for i = 1, settings.skillRows do
        new.skills[i], y = line(parent, y, WHITE)
    end
    y = y + 6
    new.reset, y = button(parent, y, "Start a new session", actions.newSession)
    y = y + 6
    new.status, y = line(parent, y, GREY, 3 * LINE)

    -- Linking and unlinking share the same place; one of them is shown.
    new.code = ui.InputField.new(parent)
    new.code:SetPos(MARGIN, y)
    new.code:SetSize(-2 * MARGIN, BUTTON, 1.0, 0.0)
    new.code.stylesheetID = id.StyleSheet.INPUT_DEFAULT
    new.code:Setup(ui.TextContentVisibilityMode.VISIBLE, ui.InputFieldFilterMode.ALPHANUMERIC, 8)
    new.code.emptyText = "Code from runealytics.com"
    new.unlink = button(parent, y, "Unlink this character", actions.unlink)
    new.link = button(parent, y + BUTTON + 6, "Link this character", function()
        actions.link(new.code.content)
    end)
    parts = new
end

local function show(view)
    parts.title.content = view.name or "Log in to start tracking"
    parts.total.content = "XP gained: " .. short(view.gained) .. "   " .. rate(view.perHour)
    parts.time.content = "Training time: " .. duration(view.active)
    for i, text in ipairs(parts.skills) do
        local entry = view.skills[i]
        if entry then
            local name = entry.skill:sub(1, 1):upper() .. entry.skill:sub(2)
            text.content = name .. ": " .. short(entry.gained) .. "   " .. rate(entry.perHour)
        else
            text.content = ""
        end
    end
    parts.status.content = view.status
    parts.code.hidden = view.linked or not view.canLink
    parts.link.hidden = view.linked or not view.canLink
    parts.unlink.hidden = not view.linked
end

function panel.isOpen()
    return parts ~= nil
end

-- The game removes our texts when the window closes and does not tell us. Writing to
-- them then fails, and the panel counts as closed until it is opened again.
function panel.refresh(view)
    if parts and not pcall(show, view) then
        parts = nil
    end
end

return panel
