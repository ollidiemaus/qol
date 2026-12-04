local addonName, ns = ...
local Options = ns.Options

-- The addon bar: a bar of our own on UIParent that holds the addon buttons, other addons' buttons
-- at the minimap, in rows of "Buttons per row", sorted by their label. Two kinds, in one list:
-- - LibDBIcon-1.0's: named and labelled by their library name. The buttons there at login are
--   taken first, later ones as the library makes them (LibDBIcon_IconCreated).
-- - The ones an addon makes itself (Zygor's, CheapUpgrades'), found among the minimap's children:
--   a named Button at most 40 units each way that the game's code, QoL and LibDBIcon didn't make and
--   that isn't on DENYLIST. Named by their frame, labelled by their addon's title (else the frame's
--   name). The minimap is looked at when QoL starts at login, on the next frame and 2 seconds later
--   (buttons made in other addons' PLAYER_LOGIN), and the frame after each ADDON_LOADED; one made
--   at another time is taken at the next /reload.
-- The player keeps a button at the minimap by its name (QoLDB.addonBarKept, name -> true, the same
-- on every character); every other button, a new one too, goes in the bar.
-- Taking a button reparents it to the bar and anchors it at its place in the grid. Addons place
-- their buttons on the minimap again on their own (the library on show, refresh, login, its radius),
-- so a SetPoint hook on each held button puts it back in the bar. A button its addon hides takes no
-- place; hooks on its Show, Hide and SetShown lay the bar out again. Its drag is unregistered while held, which
-- writes nothing to the addon's saved data (the library's Lock would). Giving a button back returns
-- it to the parent it had: the library places its own from the addon's saved position (Refresh);
-- one made without it gets the anchors it had when it was taken.
-- These are other addons' frames, not Blizzard's, and none is protected: all of it runs in combat
-- too, without ns.Later.
-- The bar grows right and down from its top-left corner, which the player places (the page's
-- Unlock button shows a mover over it), saved as an offset from the screen's middle; without one
-- it sits just below the minimap. Its border is Forever's bronze band of the square minimap
-- (Media/MinimapSquareBorder.tga, cut into nine pieces) around a dark background, or nothing.
-- With "Show on mouse-over" it is invisible until the mouse is over it or one of its buttons, and
-- fades out a second after the mouse left both: the leave starts one timer, which checks where the
-- mouse is; nothing runs every frame.
local AddonBar = {}
ns.AddonBar = AddonBar

local SWITCH, PER_ROW_KEY, BORDER_KEY, MOUSE_OVER_KEY = "addonBar", "addonBarPerRow", "addonBarBorder",
    "addonBarMouseOver"
local X_KEY, Y_KEY = "addonBarX", "addonBarY" -- no default: nil is just below the minimap
local LIBRARY = "LibDBIcon-1.0"
local LIBRARY_PREFIX = "^LibDBIcon10_" -- the library's buttons' frame names
local MAX_SIZE = 40      -- a button made without the library: at most this wide and high
local LATER_LOOK = 2     -- seconds after login, the last look at the minimap for it
-- Frame names (patterns) of named Buttons on the minimap that are an addon's pins, not its button.
local DENYLIST = {
    "^ZGVMarker%d+Mini", -- Zygor's waypoint markers (20×20)
}
local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local GAP = 2           -- between buttons
local BELOW_MINIMAP = 24 -- the default spot's distance below the minimap, clear of a row of elements there
local FADE_IN, FADE_OUT, FADE_DELAY = 0.15, 0.3, 1 -- seconds

-- The bronze band: Media/MinimapSquareBorder.tga's outer 48 of 512 pixels hold the band and its
-- rounded corners; drawn 16 units wide, its inside is clear 13 units in.
local ART = "Interface\\AddOns\\QoL\\Media\\MinimapSquareBorder"
local SLICE = 48 / 512
local CORNER = 16
local BACKGROUND_INSET = 4
local PADDING = { bronze = 12, transparent = 0 } -- between the bar's edge and its buttons

local bar, handle, fade, fadeAlpha
local border = {}
-- The buttons in the bar: button -> { name, label, parent and level (the ones it had), and for one
-- made without the library the points it had }.
local held = {}
-- The buttons made without the library this session: frame name -> button; and their labels.
local ownButtons, labels = {}, {}
local lookQueued = false
local hooked = {}
local placing = false
-- Where the player put the bar (Core/Mover.lua): its top-left corner's offset from the screen's
-- middle, or just below the minimap.
local mover = ns.NewMover({ xKey = X_KEY, yKey = Y_KEY, point = "TOPLEFT", placeDefault = function(frame)
    frame:SetPoint("TOPLEFT", Minimap, "BOTTOMLEFT", 0, -BELOW_MINIMAP)
end })
local registered -- the library whose new buttons we hear of

local function library()
    return LibStub and LibStub(LIBRARY, true) or nil
end

-- Whether the player keeps a button at the minimap. QoLDB.addonBarKept is missing until the first
-- one is kept; something else there (a newer QoL's) is left alone and keeps none.
local function isKept(name)
    local set = ns.db.addonBarKept
    return type(set) == "table" and set[name] == true
end

local function wanted(name)
    return Options:Get(SWITCH) == true and not isKept(name)
end

-- By label, without case, then by name: one order for both kinds.
local function byLabel(first, second)
    local a, b = first.label:lower(), second.label:lower()
    if a ~= b then return a < b end
    if first.label ~= second.label then return first.label < second.label end
    return first.name < second.name
end

local function style()
    return Options:Get(BORDER_KEY) == "transparent" and "transparent" or "bronze"
end

-- Buttons per row: the page's slider gives MIN_PER_ROW to MAX_PER_ROW.
AddonBar.MIN_PER_ROW, AddonBar.MAX_PER_ROW = 1, 20

local function perRow()
    local count = tonumber(Options:Get(PER_ROW_KEY)) or Options:GetDefault(PER_ROW_KEY)
    return math.max(AddonBar.MIN_PER_ROW, math.min(AddonBar.MAX_PER_ROW, math.floor(count)))
end

-- Who hears of changes to the buttons, the In bar choices or the mover state (the page).
local listeners = {}

function AddonBar.OnChange(fn)
    listeners[#listeners + 1] = fn
end

local function changed()
    for _, fn in ipairs(listeners) do fn() end
end

------------------------------------------------------------------------------------------------
-- Layout

local function heldByLabel(a, b)
    return byLabel(held[a], held[b])
end

-- Puts the shown buttons in rows, sorted by label, and sizes the bar around them; hides it when
-- none shows.
local function layout()
    if not bar then return end
    local shown = {}
    for button in pairs(held) do
        if button:IsShown() then shown[#shown + 1] = button end
    end
    if #shown == 0 then
        bar:Hide()
        return
    end
    table.sort(shown, heldByLabel)
    local cellWidth, cellHeight = 0, 0
    for _, button in ipairs(shown) do
        cellWidth = math.max(cellWidth, button:GetWidth())
        cellHeight = math.max(cellHeight, button:GetHeight())
    end
    local columns = math.min(perRow(), #shown)
    local rows = math.ceil(#shown / columns)
    local padding = PADDING[style()]
    placing = true
    for index, button in ipairs(shown) do
        local column, row = (index - 1) % columns, math.floor((index - 1) / columns)
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", bar, "TOPLEFT",
            padding + column * (cellWidth + GAP) + (cellWidth - button:GetWidth()) / 2,
            -(padding + row * (cellHeight + GAP) + (cellHeight - button:GetHeight()) / 2))
    end
    placing = false
    bar:SetSize(2 * padding + columns * cellWidth + (columns - 1) * GAP,
        2 * padding + rows * cellHeight + (rows - 1) * GAP)
    bar:Show()
end

local function showBorder()
    local bronze = style() == "bronze"
    for _, texture in ipairs(border) do texture:SetShown(bronze) end
end

------------------------------------------------------------------------------------------------
-- Show on mouse-over

-- Counts the mouse's comings and goings, so that a fade-out timer from an earlier leave does nothing.
local moves = 0

local function hides()
    return Options:Get(MOUSE_OVER_KEY) == true and not mover:IsUnlocked()
end

local function fadeTo(target)
    fade:Stop()
    local from = bar:GetAlpha()
    if from == target then return end
    fadeAlpha:SetFromAlpha(from)
    fadeAlpha:SetToAlpha(target)
    fadeAlpha:SetDuration(target > from and FADE_IN or FADE_OUT)
    fade.target = target
    fade:Play()
end

-- Fully shown, or invisible while it hides and the mouse isn't over it: at once, on a change.
local function updateAlpha()
    if not bar then return end
    fade:Stop()
    bar:SetAlpha((hides() and not bar:IsMouseOver()) and 0 or 1)
end

local function entered()
    moves = moves + 1
    if bar and hides() then fadeTo(1) end
end

local function left()
    moves = moves + 1
    if not (bar and hides()) then return end
    local leave = moves
    C_Timer.After(FADE_DELAY, function()
        if leave ~= moves or not hides() or bar:IsMouseOver() then return end
        fadeTo(0)
    end)
end

------------------------------------------------------------------------------------------------
-- The bar

local function newPiece(u1, u2, v1, v2)
    local texture = bar:CreateTexture(nil, "BORDER")
    texture:SetTexture(ART)
    texture:SetTexCoord(u1, u2, v1, v2)
    border[#border + 1] = texture
    return texture
end

-- Forever's bronze band in nine pieces (the middle is the background), so that it keeps its width
-- whatever the bar's size.
local function newBorder()
    local background = bar:CreateTexture(nil, "BACKGROUND")
    background:SetColorTexture(0, 0, 0, 0.75)
    background:SetPoint("TOPLEFT", bar, "TOPLEFT", BACKGROUND_INSET, -BACKGROUND_INSET)
    background:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -BACKGROUND_INSET, BACKGROUND_INSET)
    border[#border + 1] = background
    local far = 1 - SLICE
    local corners = {
        { "TOPLEFT", 0, SLICE, 0, SLICE }, { "TOPRIGHT", far, 1, 0, SLICE },
        { "BOTTOMLEFT", 0, SLICE, far, 1 }, { "BOTTOMRIGHT", far, 1, far, 1 },
    }
    local pieces = {}
    for _, corner in ipairs(corners) do
        local texture = newPiece(corner[2], corner[3], corner[4], corner[5])
        texture:SetSize(CORNER, CORNER)
        texture:SetPoint(corner[1], bar, corner[1])
        pieces[corner[1]] = texture
    end
    -- Top, bottom, left and right: each between the two corners on its side.
    local top = newPiece(SLICE, far, 0, SLICE)
    top:SetPoint("TOPLEFT", pieces.TOPLEFT, "TOPRIGHT")
    top:SetPoint("BOTTOMRIGHT", pieces.TOPRIGHT, "BOTTOMLEFT")
    local bottom = newPiece(SLICE, far, far, 1)
    bottom:SetPoint("TOPLEFT", pieces.BOTTOMLEFT, "TOPRIGHT")
    bottom:SetPoint("BOTTOMRIGHT", pieces.BOTTOMRIGHT, "BOTTOMLEFT")
    local leftSide = newPiece(0, SLICE, SLICE, far)
    leftSide:SetPoint("TOPLEFT", pieces.TOPLEFT, "BOTTOMLEFT")
    leftSide:SetPoint("BOTTOMRIGHT", pieces.BOTTOMLEFT, "TOPRIGHT")
    local rightSide = newPiece(far, 1, SLICE, far)
    rightSide:SetPoint("TOPLEFT", pieces.TOPRIGHT, "BOTTOMLEFT")
    rightSide:SetPoint("BOTTOMRIGHT", pieces.BOTTOMRIGHT, "TOPRIGHT")
end

-- What the mouse drags while the bar is unlocked (the buttons take the mouse themselves): a
-- highlight over the bar and its buttons, shown only then.
local function newHandle()
    handle = CreateFrame("Frame", nil, bar)
    handle:SetAllPoints(bar)
    handle:SetFrameStrata("HIGH")
    handle:EnableMouse(true)
    local highlight = handle:CreateTexture(nil, "OVERLAY")
    highlight:SetAllPoints(handle)
    highlight:SetColorTexture(0.25, 0.6, 1, 0.35)
    handle:Hide()
    AddonBar.handle = handle
end

local function newBar()
    bar = CreateFrame("Frame", nil, UIParent)
    bar:SetSize(1, 1)
    -- The mouse's motion only, for the mouse-over: clicks go through to what's below.
    bar:SetMouseMotionEnabled(true)
    bar:SetScript("OnEnter", entered)
    bar:SetScript("OnLeave", left)
    newBorder()
    newHandle()
    fade = bar:CreateAnimationGroup()
    fade:SetToFinalAlpha(true) -- no flash of the alpha before OnFinished sets it
    fadeAlpha = fade:CreateAnimation("Alpha")
    fade:SetScript("OnFinished", function(self) bar:SetAlpha(self.target or 1) end)
    bar:Hide()
    mover:Attach(bar, handle)
    showBorder()
    updateAlpha()
    AddonBar.bar = bar
end

------------------------------------------------------------------------------------------------
-- Buttons

-- Once per button: the hooks that keep a held button in the bar and count it as the bar's for the
-- mouse-over. They do nothing while the button isn't held.
local function hook(button)
    if hooked[button] then return end
    hooked[button] = true
    hooksecurefunc(button, "SetPoint", function()
        if held[button] and not placing then layout() end
    end)
    -- The calls, not OnShow and OnHide: those don't run while the bar is hidden (its only shown
    -- button hidden), so a button shown then would never show the bar again.
    local function relayout()
        if held[button] then layout() end
    end
    hooksecurefunc(button, "Show", relayout)
    hooksecurefunc(button, "Hide", relayout)
    hooksecurefunc(button, "SetShown", relayout)
    button:HookScript("OnEnter", function() if held[button] then entered() end end)
    button:HookScript("OnLeave", function() if held[button] then left() end end)
end

-- The anchors a button made without the library has, to put back when it is given back.
local function pointsOf(button)
    local points = {}
    for index = 1, button:GetNumPoints() do points[index] = { button:GetPoint(index) } end
    return points
end

local function take(button, name, label)
    if held[button] then return end
    if not bar then newBar() end
    local info = { name = name, label = label, parent = button:GetParent(), level = button:GetFrameLevel() }
    if ownButtons[name] == button then
        info.points = pointsOf(button)
        -- One its addon drags with StartMoving (Zygor's) is user-placed: the game's layout cache would
        -- save its spot in the bar at logout and put it there at the next login.
        info.userPlaced = button:IsUserPlaced()
        if info.userPlaced then button:SetUserPlaced(false) end
    end
    held[button] = info
    hook(button)
    button:SetParent(bar)
    button:RegisterForDrag()
end

local function giveBack(button, name)
    local info = held[button]
    held[button] = nil
    button:SetParent(info.parent or Minimap)
    -- A new parent can give it another frame level; its addon set its own when it made it.
    button:SetFrameLevel(info.level)
    button:RegisterForDrag("LeftButton")
    if info.points then
        button:ClearAllPoints()
        for _, point in ipairs(info.points) do
            button:SetPoint(point[1], point[2], point[3], point[4], point[5])
        end
        if info.userPlaced then button:SetUserPlaced(true) end
        return
    end
    local lib = library()
    if lib.Refresh then
        lib:Refresh(name)
    else
        lib:SetButtonToPosition(button, button.db and button.db.minimapPos)
    end
end

local function place(button, name, label)
    if wanted(name) then
        take(button, name, label)
    elseif held[button] then
        giveBack(button, name)
    end
end

-- Takes the buttons that belong in the bar and gives back the rest.
local function sync()
    local lib = library()
    if lib then
        for _, name in ipairs(lib:GetButtonList()) do
            local button = lib:GetMinimapButton(name)
            if button then place(button, name, name) end
        end
    end
    for name, button in pairs(ownButtons) do place(button, name, labels[button]) end
    layout()
end

local function onIconCreated(_, button, name)
    if button and name and wanted(name) then
        take(button, name, name)
        layout()
    end
    changed()
end

------------------------------------------------------------------------------------------------
-- Buttons made without the library

-- The addon's title without its colours, or nil.
local function titleOf(addon)
    local title = addon and getMetadata and getMetadata(addon, "Title")
    if type(title) ~= "string" then return nil end
    title = title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    title = strtrim(title)
    return title ~= "" and title or nil
end

-- Whether a child of the minimap is an addon button its addon made itself; its label if it is.
local function ownLabel(frame)
    local name = frame:GetName()
    if type(name) ~= "string" or frame:GetObjectType() ~= "Button" or name:find(LIBRARY_PREFIX) then return nil end
    if frame:GetWidth() > MAX_SIZE or frame:GetHeight() > MAX_SIZE then return nil end
    for _, pattern in ipairs(DENYLIST) do
        if name:find(pattern) then return nil end
    end
    -- The game's own frames are set by secure code; another addon's by that addon.
    local secure, addon = issecurevariable(name)
    if secure or addon == addonName then return nil end
    return titleOf(addon) or name
end

-- Finds the buttons addons made themselves on the minimap. Once found, a button stays known (held,
-- or kept on the minimap), so looking again takes none twice.
local function look()
    lookQueued = false
    local found = false
    for _, frame in ipairs({ Minimap:GetChildren() }) do
        if not labels[frame] then
            local label = ownLabel(frame)
            if label then
                ownButtons[frame:GetName()], labels[frame] = frame, label
                found = true
            end
        end
    end
    if found then
        sync()
        changed()
    end
end

-- On the next frame, once however many addons loaded in this one.
local function lookSoon()
    if lookQueued then return end
    lookQueued = true
    C_Timer.After(0, look)
end

-- Starts with the library once an addon has loaded it: at login, or as a later addon loads.
local function findLibrary()
    local lib = library()
    if not lib or registered == lib then return end
    registered = lib
    lib.RegisterCallback(AddonBar, "LibDBIcon_IconCreated", onIconCreated)
    sync()
    changed()
end

------------------------------------------------------------------------------------------------
-- For the settings page

-- This session's addon buttons, sorted by label: { name (what SetInBar takes), label, inBar }.
function AddonBar.Buttons()
    local lib = library()
    local list = {}
    if lib then
        for _, name in ipairs(lib:GetButtonList()) do
            list[#list + 1] = { name = name, label = name, inBar = not isKept(name) }
        end
    end
    for name, button in pairs(ownButtons) do
        list[#list + 1] = { name = name, label = labels[button], inBar = not isKept(name) }
    end
    table.sort(list, byLabel)
    return list
end

-- Keeps a button at the minimap (on false) or lets it go in the bar again. The set is made with the
-- first button kept; one that isn't a table (a newer QoL's) is left alone.
function AddonBar.SetInBar(name, on)
    local db = ns.db
    if db.addonBarKept == nil and not on then db.addonBarKept = {} end
    if type(db.addonBarKept) ~= "table" then return end
    db.addonBarKept[name] = (not on) or nil
    sync()
    changed()
end

-- The mover state, from the page's Unlock button; locking (the button again, or the settings window
-- closing) ends a drag still going on.
function AddonBar.IsUnlocked()
    return mover:IsUnlocked()
end

function AddonBar.SetUnlocked(on)
    if not mover:SetUnlocked(on) then return end
    if bar then
        handle:SetShown(mover:IsUnlocked())
        updateAlpha()
    end
    changed()
end

-- Back to just below the minimap.
function AddonBar.ResetPosition()
    mover:Reset()
end

function AddonBar:Init()
    Options:Watch({ SWITCH }, sync)
    Options:Watch({ PER_ROW_KEY }, layout)
    Options:Watch({ BORDER_KEY }, function()
        if not bar then return end
        showBorder()
        layout()
    end)
    Options:Watch({ MOUSE_OVER_KEY }, updateAlpha)
    findLibrary()
    look()
    lookSoon()
    C_Timer.After(LATER_LOOK, look)
    ns.Events:On("ADDON_LOADED", function()
        findLibrary()
        lookSoon()
    end)
end
