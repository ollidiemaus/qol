local _, ns = ...
local Options = ns.Options

-- The look of the game's Cooldown Manager, on WoW Forever: its icons without their border, in all
-- four rows (essential and utility cooldowns, tracked buff icons, tracked buff bars), and its rows
-- hidden while a ticked hide condition holds (Hide rows, below).
-- The border is an unnamed texture of the icon's template, found by its atlas; the game sets it
-- once and never touches it again, so it only gets alpha 0, and its former alpha back when the
-- option goes off. Only widget methods on that texture, always from ns.Later; nothing is written
-- on the game's rows or icons (the Cooldown Manager keys a table by secret aura instance IDs, so
-- its frames must stay untainted): what we changed is kept in weak tables of our own.
-- A row hands its pooled icons out again on every rebuild and builds new ones as it grows, so each
-- row's RefreshLayout gets a secure hook, which only asks for another pass. The rows are left
-- alone, without a hook, until the player turns the option on.
local CooldownManager = {}
ns.CooldownManager = CooldownManager

local KEY = "hideCooldownManagerBorders"
local ADDON = "Blizzard_CooldownViewer"
local BORDER_ATLAS = "ui-hud-cooldownmanager-iconoverlay"

-- The game's rows, by global name.
local ROWS = { "EssentialCooldownViewer", "UtilityCooldownViewer", "BuffIconCooldownViewer", "BuffBarCooldownViewer" }

-- Whether the client is WoW Forever and has the Cooldown Manager's rows.
function CooldownManager.IsAvailable()
    if not ns.IsForever() then return false end
    for _, name in ipairs(ROWS) do
        if _G[name] then return true end
    end
    return false
end

-- Per icon we looked at: its border, or false for one without.
local borders = setmetatable({}, { __mode = "k" })
-- Per border we hid: its alpha before.
local saved = setmetatable({}, { __mode = "k" })
-- The rows (by name) whose rebuilds we hear of.
local hooked = {}

local function borderAmong(...)
    for index = 1, select("#", ...) do
        local region = select(index, ...)
        local atlas = region.GetAtlas and region:GetAtlas()
        if type(atlas) == "string" and atlas:lower() == BORDER_ATLAS then return region end
    end
    return nil
end

-- On the bar row the icon's art sits in a frame of its own beside the bar (item.Icon).
local function borderOf(item)
    local border = borders[item]
    if border == nil then
        border = borderAmong(item:GetRegions())
        local holder = item.Icon
        if not border and holder and type(holder.GetRegions) == "function" then
            border = borderAmong(holder:GetRegions())
        end
        border = border or false
        borders[item] = border
    end
    return border
end

local function hide(item)
    local border = borderOf(item)
    if border and saved[border] == nil then
        saved[border] = border:GetAlpha()
        border:SetAlpha(0)
    end
end

local function apply()
    CooldownManager:Apply()
end

-- A texture's alpha may change in combat, and icons come up there too.
local function schedule()
    ns.Later("cooldownManagerBorders", apply, true)
end

-- Also the rows' hook, which runs inside the game's rebuild and stays for the session: it touches
-- no frame, and asks for nothing while the option is off.
local function scheduleIfOn()
    if Options:Get(KEY) then schedule() end
end

function CooldownManager:Apply()
    if not Options:Get(KEY) then
        for border, alpha in pairs(saved) do
            border:SetAlpha(alpha)
            saved[border] = nil
        end
        return
    end
    for _, name in ipairs(ROWS) do
        local row = _G[name]
        if row then
            if not hooked[name] and type(row.RefreshLayout) == "function" then
                hooked[name] = true
                hooksecurefunc(row, "RefreshLayout", scheduleIfOn)
            end
            local pool = row.itemFramePool
            if pool and pool.EnumerateActive then
                for item in pool:EnumerateActive() do hide(item) end
            end
        end
    end
end

------------------------------------------------------------------------------------------------
-- Hide rows: per row, a box per hide condition (Core/HideConditions.lua). While a ticked condition
-- holds, the row's frame gets alpha 0, and its former alpha back once none does. The game's own
-- SetShown (Edit Mode's visibility setting) is left alone, so a row the game hides stays hidden; while
-- Edit Mode or the game's Cooldown Manager settings are open, the game shows every row, and so do we.
-- Alpha is a widget method on the row; what we changed is kept in a table of ours. A condition's
-- events, and Edit Mode's and the settings' callbacks, are heard only while one of its boxes is ticked.

-- The rows' boxes, in the table's order: the row's global name, and its options' part (with its
-- caption, L.COOLDOWN_ROW_<KEY>, and the game's name for it, L.COOLDOWN_ROW_<KEY>_TIP).
local HIDE_ROWS = {
    { name = "EssentialCooldownViewer", key = "Essential" },
    { name = "UtilityCooldownViewer", key = "Utility" },
    { name = "BuffIconCooldownViewer", key = "Buffs" },
    { name = "BuffBarCooldownViewer", key = "Bars" },
}
CooldownManager.HIDE_ROWS = HIDE_ROWS

-- The hide conditions, in the table's order: the shared condition's name, its options' part and its
-- strings (L.COOLDOWN_HIDE_<TEXT> and _TIP).
local HideConditions = ns.HideConditions
local HIDE_CONDITIONS = {
    HideConditions.With("resting", { key = "Resting", text = "COOLDOWN_HIDE_RESTING" }),
    HideConditions.With("mounted", { key = "Mounted", text = "COOLDOWN_HIDE_MOUNTED" }),
    HideConditions.With("deadOrFlying", { key = "DeadOrFlying", text = "COOLDOWN_HIDE_DEAD_OR_FLYING" }),
    HideConditions.With("solo", { key = "Solo", text = "COOLDOWN_HIDE_SOLO" }),
}
CooldownManager.HIDE_CONDITIONS = HIDE_CONDITIONS

-- The option that hides the row while the condition holds: cooldownHide<Row><Condition>.
function CooldownManager.HideKey(row, condition)
    return "cooldownHide" .. row.key .. condition.key
end

local hideKeys = {}
for _, row in ipairs(HIDE_ROWS) do
    for _, condition in ipairs(HIDE_CONDITIONS) do hideKeys[#hideKeys + 1] = CooldownManager.HideKey(row, condition) end
end

-- Per row we made see-through (by name): its alpha before.
local rowAlphas = {}

-- Whether the game shows every row now, for Edit Mode or its Cooldown Manager settings.
local function editing()
    local manager, settings = _G.EditModeManagerFrame, _G.CooldownViewerSettings
    return (manager ~= nil and manager:IsShown()) or (settings ~= nil and settings:IsShown())
end

local function rowHidden(row)
    for _, condition in ipairs(HIDE_CONDITIONS) do
        if Options:Get(CooldownManager.HideKey(row, condition)) and condition.holds() then return true end
    end
    return false
end

function CooldownManager:ApplyRows()
    local showAll = editing()
    for _, row in ipairs(HIDE_ROWS) do
        local frame = _G[row.name]
        if frame then
            local before = rowAlphas[row.name]
            if not showAll and rowHidden(row) then
                if before == nil then
                    rowAlphas[row.name] = frame:GetAlpha()
                    frame:SetAlpha(0)
                end
            elseif before ~= nil then
                frame:SetAlpha(before)
                rowAlphas[row.name] = nil
            end
        end
    end
end

local function applyRows()
    CooldownManager:ApplyRows()
end

-- A row's alpha may change in combat: getting dismounted or a group changing happen there.
local function scheduleRows()
    ns.Later("cooldownManagerRows", applyRows, true)
end

-- Per hide condition, the group of its events.
local conditionEvents = {}
for _, condition in ipairs(HIDE_CONDITIONS) do
    conditionEvents[condition] = ns.Events:NewGroup(condition.events, scheduleRows)
end

-- Edit Mode opening and closing, and the game's Cooldown Manager settings: callbacks on the game's
-- EventRegistry, under an owner of ours.
local REGISTRY_EVENTS = { "EditMode.Enter", "EditMode.Exit", "CooldownViewerSettings.OnShow",
    "CooldownViewerSettings.OnHide" }
local registryOwner, registered = {}, false

local function setRegistry(on)
    if on == registered then return end
    registered = on
    for _, event in ipairs(REGISTRY_EVENTS) do
        if on then
            EventRegistry:RegisterCallback(event, scheduleRows, registryOwner)
        else
            EventRegistry:UnregisterCallback(event, registryOwner)
        end
    end
end

-- Whether any of the condition's boxes is ticked (any condition's, without one).
local function ticked(condition)
    for _, row in ipairs(HIDE_ROWS) do
        for _, each in ipairs(HIDE_CONDITIONS) do
            if (condition == nil or each == condition) and Options:Get(CooldownManager.HideKey(row, each)) then
                return true
            end
        end
    end
    return false
end

-- Hears what the ticked boxes need, then applies them (restoring the rows once none is ticked).
local function updateRows()
    for _, condition in ipairs(HIDE_CONDITIONS) do conditionEvents[condition]:SetOn(ticked(condition)) end
    setRegistry(ticked())
    scheduleRows()
end

function CooldownManager:Init()
    if not ns.IsForever() then return end
    Options:Watch({ KEY }, schedule)
    Options:Watch(hideKeys, updateRows)
    -- Should the game load its Cooldown Manager after us.
    ns.Events:On("ADDON_LOADED", function(_, name)
        if name ~= ADDON then return end
        scheduleIfOn()
        if ticked() then scheduleRows() end
    end)
    scheduleIfOn()
    if ticked() then updateRows() end
end
