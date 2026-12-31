-- The panel in the game's Plugins window. It only shows what "view" gives it, and
-- calls "actions" when a button is pressed.
--
-- The window is small at first (about 200 x 250), so everything a player needs comes
-- first and only the list of skills may fall off the bottom.
local settings = require("settings")

local panel = {}

local WHITE = Vector4.new(1.0, 1.0, 1.0, 1.0)
local GREY = Vector4.new(0.7, 0.7, 0.7, 1.0)
local GREEN = Vector4.new(0.35, 0.85, 0.45, 1.0)
local CARD = Vector4.new(0.0, 0.0, 0.0, 0.45)
local TRACK = Vector4.new(1.0, 1.0, 1.0, 0.12)

local MARGIN = 10
local LINE = 20
local BUTTON = 28
local GAP = 6
local SKILL = 27           -- one skill: a line of text and its bar
local LETTERS = 22         -- about this many fit in one line
local LONGEST_NAME = 12    -- a longer skill name would touch its number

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
    return perHour and short(perHour) .. "/h" or ""
end

local function skillName(skill)
    local name = skill:sub(1, 1):upper() .. skill:sub(2)
    return #name > LONGEST_NAME and name:sub(1, LONGEST_NAME - 2) .. "." or name
end

local function block(parent, colour, height)
    local rectangle = ui.Rectangle.new(parent)
    rectangle:SetSize(-2 * MARGIN, height, 1.0, 0.0)
    rectangle.colour = colour
    rectangle.fill = true
    return rectangle
end

-- One line of text. "inset" is the space on both sides.
local function text(parent, colour, inset, right)
    local component = ui.Text.new(parent)
    component:SetSize(-2 * inset, LINE, 1.0, 0.0)
    component.font = id.Font.MUSEO_SANS_15PT_REGULAR
    component.colour = colour
    component.content = ""
    if right then
        component:AlignTo(ui.AlignMode.BOTTOMRIGHT, ui.AlignMode.TOPLEFT)
    end
    return component
end

-- A button of half the width: two of them share a row.
local function button(parent, label, onPress)
    local component = ui.Button.new(parent)
    component:SetSize(-13, BUTTON, 0.5, 0.0)
    component.stylesheetID = id.StyleSheet.BUTTON_DEFAULT
    component.label = label
    component:Subscribe(ui.Hook.ONBUTTONPRESSED, onPress)
    return component
end

-- Puts everything below the status text, which has 1 to 4 lines. The code box takes
-- no space while it is hidden.
local function place(lines, showCode)
    local y = parts.statusTop
    parts.status:SetSize(-2 * MARGIN, lines * LINE, 1.0, 0.0)
    y = y + lines * LINE + GAP
    if showCode then
        parts.code:SetPos(MARGIN, y)
        y = y + BUTTON + GAP
    end
    parts.link:SetPos(MARGIN, y)
    parts.unlink:SetPos(MARGIN, y)
    parts.reset:SetPos(3, y, 0.5, 0.0)
    y = y + BUTTON + GAP
    for _, row in ipairs(parts.skills) do
        row.name:SetPos(MARGIN, y)
        row.gained:SetPos(MARGIN, y)
        row.track:SetPos(MARGIN, y + LINE)
        row.bar:SetPos(MARGIN, y + LINE)
        y = y + SKILL
    end
    parts.lines, parts.showCode = lines, showCode
end

-- Fills the empty layer the game gives us each time the panel opens.
function panel.open(parent, actions)
    local new = { skills = {} }
    local y = GAP
    new.title = text(parent, WHITE, MARGIN)
    new.title:SetPos(MARGIN, y)
    -- Shows at a glance which version the game is really running.
    new.version = text(parent, GREY, MARGIN, true)
    new.version:SetPos(MARGIN, y)
    new.version.content = settings.version
    y = y + LINE + 2

    local inset = MARGIN + GAP
    new.card = block(parent, CARD, 2 * LINE + GAP)
    new.card:SetPos(MARGIN, y)
    new.total = text(parent, GREEN, inset)
    new.total:SetPos(inset, y + 3)
    new.rate = text(parent, GREEN, inset, true)
    new.rate:SetPos(inset, y + 3)
    new.time = text(parent, GREY, inset)
    new.time:SetPos(inset, y + 3 + LINE)
    y = y + 2 * LINE + 2 * GAP

    new.status = text(parent, GREY, MARGIN)
    new.status:SetPos(MARGIN, y)
    new.statusTop = y

    -- Linking and unlinking share the same place; one of them is shown.
    new.code = ui.InputField.new(parent)
    new.code:SetSize(-2 * MARGIN, BUTTON, 1.0, 0.0)
    new.code.stylesheetID = id.StyleSheet.INPUT_DEFAULT
    new.code:Setup(ui.TextContentVisibilityMode.VISIBLE, ui.InputFieldFilterMode.ALPHANUMERIC, 8)
    new.code.emptyText = "Type your code here"
    new.link = button(parent, "Link", function()
        actions.link(new.code.content)
    end)
    new.unlink = button(parent, "Unlink", actions.unlink)
    new.reset = button(parent, "New session", actions.newSession)

    for i = 1, settings.skillRows do
        new.skills[i] = {
            name = text(parent, WHITE, MARGIN),
            gained = text(parent, WHITE, MARGIN, true),
            track = block(parent, TRACK, 3),
            bar = block(parent, GREEN, 3),
        }
    end
    parts = new
    place(2, false)
end

local function showSkill(row, entry, most)
    row.name.content = entry and skillName(entry.skill) or ""
    row.gained.content = entry and (short(entry.gained) .. "  " .. rate(entry.perHour)) or ""
    row.track.hidden = not entry
    row.bar.hidden = not entry
    if entry then
        local share = entry.gained / most
        row.bar:SetSize(math.floor(-2 * MARGIN * share), 3, share, 0.0)
    end
end

local function show(view)
    local showCode = view.canLink and not view.linked
    local lines = math.min(4, math.max(1, math.ceil(#view.status / LETTERS)))
    if parts.showCode ~= showCode or parts.lines ~= lines then
        place(lines, showCode)
    end
    parts.title.content = view.name or "Log in to start"
    parts.total.content = short(view.gained) .. " XP"
    parts.rate.content = rate(view.perHour)
    parts.time.content = duration(view.active) .. " of training"
    parts.status.content = view.status
    parts.code.hidden = not showCode
    parts.link.hidden = not showCode
    parts.unlink.hidden = not view.linked
    local most = 1
    for _, entry in ipairs(view.skills) do
        most = math.max(most, entry.gained)
    end
    for i, row in ipairs(parts.skills) do
        showSkill(row, view.skills[i], most)
    end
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
