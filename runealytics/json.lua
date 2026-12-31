-- Writes a Lua table as JSON. The game has no function for this. Only what the
-- plugin sends is supported: text, whole numbers, true/false and tables with names.
local json = {}

local function text(value)
    local escaped = value:gsub('[%c"\\]', function(c)
        return string.format("\\u%04x", c:byte())
    end)
    return '"' .. escaped .. '"'
end

function json.encode(value)
    local kind = type(value)
    if kind == "string" then
        return text(value)
    elseif kind == "number" then
        return string.format("%d", math.floor(value))
    elseif kind == "boolean" then
        return tostring(value)
    elseif kind == "table" then
        -- Sorted, so the same table always gives the same text.
        local names = {}
        for name in pairs(value) do
            names[#names + 1] = name
        end
        table.sort(names)
        local parts = {}
        for i, name in ipairs(names) do
            parts[i] = text(name) .. ":" .. json.encode(value[name])
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    error("json: cannot write a " .. kind)
end

-- Reads one text field from a flat JSON answer of the website, or nil.
function json.field(answer, name)
    return answer:match('"' .. name .. '"%s*:%s*"([^"]*)"')
end

return json
