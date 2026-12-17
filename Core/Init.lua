local addonName, ns = ...

ns.name = addonName
ns.version = "dev"
do
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if getMetadata then
        local ok, version = pcall(getMetadata, addonName, "Version")
        if ok and type(version) == "string" and version ~= "" then
            ns.version = version
        end
    end
end

local PREFIX = "|cff33ff99Quality of Life|r: "

function ns.Print(message)
    local text = PREFIX .. tostring(message)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage(text)
    else
        print(text)
    end
end

-- Midnight-era clients (Forever and retail 12.x) hand out "secret" values in combat. Addon code
-- may pass them on but not compare or do arithmetic with them, so every game value we compute with
-- goes through this first.
function ns.IsUsable(value)
    if value == nil then return false end
    if issecretvalue and issecretvalue(value) then return false end
    return true
end

-- Whether a UNIT_AURA's updateInfo can change which buffs the unit has: a full update or none given,
-- a buff added (or an aura we can't tell is one), or any aura removed (its kind isn't said). An
-- update of an aura already there (a refreshed duration, a new stack count) can't.
function ns.BuffsMayHaveChanged(updateInfo)
    if type(updateInfo) ~= "table" then return true end
    local full = updateInfo.isFullUpdate
    if (issecretvalue and issecretvalue(full)) or full then return true end
    local removed = updateInfo.removedAuraInstanceIDs
    if removed and removed[1] ~= nil then return true end
    local added = updateInfo.addedAuras
    if added then
        for _, aura in ipairs(added) do
            local helpful = aura.isHelpful
            if not ns.IsUsable(helpful) or helpful then return true end
        end
    end
    return false
end

-- Whether the character knows a spell at any rank (the reminders' and the tracked buffs' lines): the
-- client's answer for the spell's name is the rank it knows, taken only if it knows that spell, as the
-- name can be an NPC's too. It asks the client each time; a caller on a busy path keeps the answer
-- until SPELLS_CHANGED.
function ns.KnowsAnyRank(spellID)
    local book = C_SpellBook
    if book.IsSpellKnownOrInSpellBook(spellID) == true then return true end
    local name, lookup = C_Spell.GetSpellName(spellID), C_Spell.GetSpellIDForSpellIdentifier
    if not (ns.IsUsable(name) and lookup) then return false end
    local found = lookup(name)
    return ns.IsUsable(found) and book.IsSpellKnownOrInSpellBook(found) == true
end

-- Whether the client is WoW Forever, for the features that are Forever's only (Retail may have the
-- same frames, so the project decides, not the frames).
function ns.IsForever()
    return WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT
end

-- Forever's controller interface (Enable Controller UI in the controller settings) brings action
-- bars of its own. The game hides the standard bars then and never shows them while it's on, so the
-- features for those bars stand aside.
function ns.IsControllerUI()
    local getStyle = C_InputInterfaceStyle and C_InputInterfaceStyle.GetCurrentStyle
    local styles = Enum and Enum.InputDeviceInterfaceType
    if not (getStyle and styles and styles.Gamepad ~= nil) then return false end
    return getStyle() == styles.Gamepad
end

-- Runs fn when the player turns the controller interface on or off: the game switches without a
-- reload. Not on clients without the event.
function ns.OnControllerUIChange(fn)
    ns.Events:On("INPUT_DEVICE_INTERFACE_TRANSITION", fn)
end

-- In the controller interface, the window that has the controller (the game's settings, its menu,
-- bags, our settings window...), or nil: Forever's GamepadFrameControlsManager keeps it as its active
-- frame while it is open. A hidden one left behind doesn't count.
local function controllerWindow()
    if not ns.IsControllerUI() then return nil end
    local manager = GamepadMode and GamepadMode.FrameControlsManager
    local frame = manager and manager.GetActiveFrame and manager:GetActiveFrame()
    if type(frame) == "table" and type(frame.IsShown) == "function" and frame:IsShown() == true then return frame end
    return nil
end

function ns.ControllerWindowOpen()
    return controllerWindow() ~= nil
end

-- The same, but for our settings window: what is changed in it applies while it's open.
function ns.ControllerGameWindowOpen()
    local window = controllerWindow()
    return window ~= nil and window ~= QoLSettings
end

-- The bar on a page (1 to 3) that a setting of the game gives to its stance or possess bar, if any.
-- The Enums name each as Page1LeftBar and so on. Top isn't asked for: nobody here needs it.
local OVERRIDE_BARS = { left = "Left", right = "Right", bottom = "Bottom" }

local function overriddenBar(cvar, values, page)
    local value = tonumber(C_CVar.GetCVar(cvar))
    for name, part in pairs(OVERRIDE_BARS) do
        if value == values["Page" .. page .. part .. "Bar"] then return name end
    end
    return nil
end

function ns.GamepadStanceBar(page)
    return overriddenBar("GamepadStanceBarOverride", Enum.GamepadStanceBarOverride, page)
end

function ns.GamepadPossessBar(page)
    return overriddenBar("GamepadPossessBarOverride", Enum.GamepadPossessBarOverride, page)
end

function ns.FormatMoney(copper)
    if GetMoneyString then
        return GetMoneyString(copper, true)
    end
    return tostring(copper)
end
