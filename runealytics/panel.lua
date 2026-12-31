-- The panel in the game's Plugins window. It only shows what "view" gives it, and
-- calls "actions" when a button is pressed. From top to bottom:
--
--   three tiles   XP, XP per hour and training time
--   connection    linked or not, and the code box while it is not
--   skills        as many as fit
--   buttons       at the bottom of the window
local settings = require("settings")

local panel = {}

local function hex(rgb, alpha)
    return Vector4.new((rgb >> 16) / 255, (rgb >> 8 & 255) / 255, (rgb & 255) / 255, alpha or 1.0)
end

local WHITE = hex(0xFFFFFF)
local GREY = hex(0xA9B2BD)
local GREEN = hex(0x4FD98A)
local AMBER = hex(0xF2B84B)
local TILE = hex(0x000000, 0.42)
local EDGE = hex(0xFFFFFF, 0.10)

local SKILL_COLOURS = {
    attack = 0xEF4444, strength = 0x22C55E, defence = 0x5B9BFA, constitution = 0xF87171, ranged = 0x84CC16,
    prayer = 0xF5B53D, magic = 0xB06BFA, cooking = 0xFB923C, woodcutting = 0x7DBB2C, fletching = 0x10B981,
    fishing = 0x38B0EE, firemaking = 0xF97316, crafting = 0xA07CFA, smithing = 0x9AA3AF, mining = 0xA5B4C6,
    herblore = 0x2FBF63, agility = 0x22C3DB, thieving = 0x9A5CF2, slayer = 0xE24A4A, farming = 0x4ADE80,
    runecrafting = 0x60A5FA, hunter = 0xE08A1E, construction = 0xC4763A, summoning = 0x38BDF8,
    dungeoneering = 0xD9772B, divination = 0xA78BFA, invention = 0xEAB308, archaeology = 0xC99A72, necromancy = 0x2DD4BF,
}

local MARGIN = 8
local GAP = 6
local LINE = 18
local TILE_HEIGHT = 42
local BUTTON = 26
local SKILL = 36           -- one skill: two lines of text next to its icon, and its bar
local ICON = 22
local SMALLEST = 250       -- the height of the window when the game first opens it

local parts = nil -- everything in the open panel; nil while it is closed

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
        return minutes .. "m"
    end
    return string.format("%dh %02dm", minutes // 60, minutes % 60)
end

local function skillName(skill)
    return skill:sub(1, 1):upper() .. skill:sub(2)
end

local function block(parent, colour, filled)
    local rectangle = ui.Rectangle.new(parent)
    rectangle.colour = colour
    rectangle.fill = filled
    return rectangle
end

local function text(parent, colour, horizontal)
    local component = ui.Text.new(parent)
    component.font = id.Font.MUSEO_SANS_15PT_REGULAR
    component.colour = colour
    component.content = ""
    component.isShadowed = true
    component:AlignTo(horizontal or ui.AlignMode.TOPLEFT, ui.AlignMode.CENTRE)
    return component
end

-- A picture is only decoration: the panel also works when the game can't load it.
local function setImage(sprite, image)
    pcall(function()
        sprite.sprite = image
    end)
end

-- A white picture from the "resources" folder in the given colour.
local function picture(parent, image, colour, size)
    local sprite = ui.Sprite.new(parent)
    sprite:SetSize(size, size)
    sprite.colour = colour
    setImage(sprite, image)
    return sprite
end

local function button(parent, label, onPress)
    local component = ui.Button.new(parent)
    component.stylesheetID = id.StyleSheet.BUTTON_DEFAULT
    component.label = label
    component:Subscribe(ui.Hook.ONBUTTONPRESSED, onPress)
    return component
end

-- One of the three tiles at the top, each a third of the width.
local function tile(parent, column, label, colour)
    local share = 1 / 3
    local spaces = (2 * MARGIN + 2 * GAP) / 3 -- what each tile gives up for the empty space
    local x = math.floor(MARGIN + column * (GAP - spaces) + 0.5)
    local width = -math.floor(spaces + 0.5)
    local new = { background = block(parent, TILE, true), edge = block(parent, EDGE, false) }
    new.value = text(parent, colour, ui.AlignMode.CENTRE)
    new.label = text(parent, GREY, ui.AlignMode.CENTRE)
    new.label.content = label
    for _, component in ipairs({ new.background, new.edge }) do
        component:SetPos(x, MARGIN, share * column, 0.0)
        component:SetSize(width, TILE_HEIGHT, share, 0.0)
    end
    new.value:SetPos(x, MARGIN + 3, share * column, 0.0)
    new.value:SetSize(width, LINE, share, 0.0)
    new.label:SetPos(x, MARGIN + 3 + LINE, share * column, 0.0)
    new.label:SetSize(width, LINE, share, 0.0)
    return new
end

local function skillRow(parent)
    return {
        icon = picture(parent, Plugin.resources.skills.attack, WHITE, ICON),
        name = text(parent, WHITE),
        rate = text(parent, GREY),
        gained = text(parent, GREEN, ui.AlignMode.BOTTOMRIGHT),
        track = block(parent, EDGE, true),
        bar = block(parent, WHITE, true),
    }
end

-- Fills the empty layer the game gives us each time the panel opens.
function panel.open(parent, actions)
    local new = { parent = parent, skills = {} }
    new.total = tile(parent, 0, "XP", GREEN)
    new.rate = tile(parent, 1, "XP/h", WHITE)
    new.time = tile(parent, 2, "Time", WHITE)

    new.dot = picture(parent, Plugin.resources.dot, AMBER, 10)
    new.heading = text(parent, WHITE)
    -- Shows at a glance which version the game is really running.
    new.version = text(parent, GREY, ui.AlignMode.BOTTOMRIGHT)
    new.version.content = settings.version
    new.detail = text(parent, GREY)

    new.code = ui.InputField.new(parent)
    new.code.stylesheetID = id.StyleSheet.INPUT_DEFAULT
    new.code:Setup(ui.TextContentVisibilityMode.VISIBLE, ui.InputFieldFilterMode.ALPHANUMERIC, 8)
    new.code.emptyText = "Your code"
    new.link = button(parent, "Link", function()
        actions.link(new.code.content)
    end)

    new.empty = text(parent, GREY, ui.AlignMode.CENTRE)
    for i = 1, settings.skillRows do
        new.skills[i] = skillRow(parent)
    end

    new.reset = button(parent, "New session", actions.newSession)
    new.unlink = button(parent, "Unlink", actions.unlink)
    parts = new
end

local function placeSkill(row, y)
    local left = MARGIN + ICON + GAP
    row.icon:SetPos(MARGIN, y + 5)
    row.name:SetPos(left, y)
    row.name:SetSize(-left - MARGIN, LINE, 1.0, 0.0)
    row.rate:SetPos(left, y + LINE - 3)
    row.rate:SetSize(-left - MARGIN, LINE - 2, 1.0, 0.0)
    row.gained:SetPos(MARGIN, y)
    row.gained:SetSize(-2 * MARGIN, LINE, 1.0, 0.0)
    row.track:SetPos(MARGIN, y + SKILL - 5)
    row.track:SetSize(-2 * MARGIN, 2, 1.0, 0.0)
    row.bar:SetPos(MARGIN, y + SKILL - 5)
end

-- Puts everything below the tiles in its place. "lines" is the height of the detail text.
local function place(lines, showCode, linked, height)
    local y = MARGIN + TILE_HEIGHT + GAP
    parts.dot:SetPos(MARGIN + 1, y + 4)
    parts.heading:SetPos(MARGIN + 17, y)
    parts.heading:SetSize(-2 * MARGIN - 17, LINE, 1.0, 0.0)
    parts.version:SetPos(MARGIN, y)
    parts.version:SetSize(-2 * MARGIN, LINE, 1.0, 0.0)
    y = y + LINE
    parts.detail:SetPos(MARGIN, y)
    parts.detail:SetSize(-2 * MARGIN, math.max(1, lines) * LINE, 1.0, 0.0)
    y = y + lines * LINE + GAP
    if showCode then
        parts.code:SetPos(MARGIN, y)
        parts.code:SetSize(-2 * MARGIN - GAP - 56, BUTTON, 1.0, 0.0)
        parts.link:SetPos(-MARGIN - 56, y, 1.0, 0.0)
        parts.link:SetSize(56, BUTTON)
        y = y + BUTTON + GAP
    end

    local bottom = height - MARGIN - BUTTON
    parts.rowsThatFit = math.max(0, (bottom - y) // SKILL)
    parts.empty:SetPos(MARGIN, y)
    parts.empty:SetSize(-2 * MARGIN, math.max(LINE, bottom - y), 1.0, 0.0)
    for _, row in ipairs(parts.skills) do
        placeSkill(row, y)
        y = y + SKILL
    end

    -- "New session" is wider, and takes the whole width while there is nothing to unlink.
    parts.reset:SetPos(MARGIN, bottom)
    parts.reset:SetSize(linked and -MARGIN - GAP // 2 or -2 * MARGIN, BUTTON, linked and 0.6 or 1.0, 0.0)
    parts.unlink:SetPos(GAP // 2, bottom, 0.6, 0.0)
    parts.unlink:SetSize(-MARGIN - GAP // 2, BUTTON, 0.4, 0.0)
end

local function showSkill(row, entry, most)
    for _, component in pairs(row) do
        component.hidden = not entry
    end
    if not entry then
        return
    end
    local colour = hex(SKILL_COLOURS[entry.skill])
    setImage(row.icon, Plugin.resources.skills[entry.skill])
    row.icon.colour = colour
    row.bar.colour = colour
    row.name.content = skillName(entry.skill)
    row.gained.content = "+" .. short(entry.gained)
    row.rate.content = entry.perHour and short(entry.perHour) .. " / hour" or ""
    local share = entry.gained / most
    row.bar:SetSize(math.floor(-2 * MARGIN * share), 2, share, 0.0)
end

local function show(view)
    local width = math.max(200, parts.parent.width) - 2 * MARGIN
    local height = math.max(SMALLEST, parts.parent.height)
    local showCode = view.canLink and not view.linked
    local lines = view.detail == "" and 0 or config.Font.MUSEO_SANS_15PT_REGULAR:GetStringLineCount(view.detail, width)
    local layout = table.concat({ lines, tostring(showCode), tostring(view.linked), height }, " ")
    if parts.layout ~= layout then
        place(lines, showCode, view.linked, height)
        parts.layout = layout
    end

    parts.total.value.content = short(view.gained)
    parts.rate.value.content = view.perHour and short(view.perHour) or "-"
    parts.time.value.content = duration(view.active)
    parts.dot.colour = view.linked and GREEN or AMBER
    parts.heading.content = view.heading
    parts.detail.content = view.detail
    parts.code.hidden = not showCode
    parts.link.hidden = not showCode
    parts.unlink.hidden = not view.linked

    parts.empty.hidden = #view.skills > 0 or parts.rowsThatFit == 0
    parts.empty.content = "Train a skill to start"
    local most = 1
    for _, entry in ipairs(view.skills) do
        most = math.max(most, entry.gained)
    end
    for i, row in ipairs(parts.skills) do
        showSkill(row, i <= parts.rowsThatFit and view.skills[i] or nil, most)
    end
end

function panel.isOpen()
    return parts ~= nil
end

-- The game removes our texts when the window closes and does not tell us. Writing to
-- them then fails, and the panel counts as closed until it is opened again.
function panel.refresh(view)
    if not parts then
        return
    end
    local ok, problem = pcall(show, view)
    if not ok then
        parts = nil
        if settings.testWorld and log then
            log("RuneAlytics panel closed: " .. tostring(problem))
        end
    end
end

return panel
