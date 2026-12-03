local T = require("testlib")
local Stubs = require("wow_stubs")
local describe, it = T.describe, T.it

-- Strings that are the same in both languages.
local SAME = {
    ADDON_TITLE = true, SECTION_TOOLTIPS = true, PIXELS = true, CATEGORY_VIEWPORT = true, TRACKED_BUFF_POSITION = true,
    SECTION_QUESTS = true, CATEGORY_CHAT = true, CATEGORY_MINIMAP = true, MINIMAP_POSITION = true, BORDER_BRONZE = true,
    MAP_DUNGEON = true, MAP_ZEPPELIN = true, MAP_PORTAL = true, MAP_PLACE_IN_ZONE = true, CATEGORY_CONTROLLER = true,
    CATEGORY_RING = true, CLICK_CAST_ALT = true, SECTION_BUFFS = true, INFO_VERSION = true, VENDOR_STACK = true,
    MINIMAP_PERFORMANCE_PING = true, MINIMAP_OFFSET_Y = true, PERFORMANCE_SHOW_FPS = true,
    PERFORMANCE_SHOW_PING = true, GROUP_SYSTEM = true, MINIMAP_ELEMENT = true, FLIP_HORIZONTAL = true, BACK_BUTTON_ON_BAR = true,
    THREAT_COLORS_NORMAL = true, THREAT_COLORS_TANK = true,
    ADDON_BUTTON = true, BORDER_TRANSPARENT = true, SECTION_ADDON_BAR_POSITION = true,
}

-- Strings in English only: the probe's developer output, and the Draw distance section for now.
local ENGLISH_ONLY = { PROBE_COMBAT = true, PROBE_SAVED = true, SECTION_DRAW_DISTANCE = true,
    WORLD_DISTANCE_TIP_RETAIL = true }
for _, key in ipairs({ "WORLD_DISTANCE", "HORIZON_START", "HORIZON_END", "OBJECT_FADE_SCALE", "OBJECT_CULL_SIZE",
    "OBJECT_CULL_DISTANCE" }) do
    ENGLISH_ONLY[key], ENGLISH_ONLY[key .. "_TIP"] = true, true
end
for _, key in ipairs({ "WORLD_DISTANCE", "HORIZON_START", "HORIZON_END" }) do
    ENGLISH_ONLY[key .. "_TIP_CLASSIC_ERA"] = true
end

local function strings(locale)
    return Stubs.LoadAddon({ locale = locale }).L
end

local function placeholders(text)
    local found = {}
    for placeholder in text:gmatch("%%[%d%.]*[sd]") do found[#found + 1] = placeholder end
    return table.concat(found, " ")
end

describe("locales", function()
    it("translate every English string into German, with the same placeholders", function()
        local english = strings("enUS")
        local german = strings("deDE")
        local count = 0
        for key, value in pairs(english) do
            count = count + 1
            if not SAME[key] and not ENGLISH_ONLY[key] then
                T.truthy(german[key] ~= value, "German for " .. key)
            end
            T.eq(placeholders(german[key]), placeholders(value), "placeholders of " .. key)
        end
        T.truthy(count > 50, "found the English strings")
    end)

    it("show the key for a missing string instead of failing", function()
        local L = strings("enUS")
        T.eq(L.NOT_A_REAL_KEY, "NOT_A_REAL_KEY")
    end)
end)
