local _, ns = ...
local Options = ns.Options

-- The addon bar: a bar of our own on UIParent that holds the addon buttons, the buttons other
-- addons put at the minimap through LibDBIcon-1.0, in rows of "Buttons per row", sorted by their library
-- name. Only LibDBIcon's buttons: without the library (no addon loaded it) there is nothing to hold.
-- The buttons there at login are taken first, later ones as the library makes them
-- (LibDBIcon_IconCreated). The player keeps a button at the minimap by its name
-- (QoLDB.addonBarKept, name -> true, the same on every character); every other button, a new one
-- too, goes in the bar.
-- Taking a button reparents it to the bar and anchors it at its place in the grid. The library
-- places its buttons on the minimap again on its own (show, refresh, login, its radius), so a
-- SetPoint hook on each held button puts it back in the bar. A button its addon hides takes no
-- place; hooks on its Show, Hide and SetShown lay the bar out again. Its drag is unregistered while held, which
-- writes nothing to the addon's saved data (the library's Lock would). Giving a button back returns
-- it to the minimap and lets the library place it from the addon's saved position (Refresh).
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

local bar, mover, fade, fadeAlpha
local border = {}
-- The buttons in the bar: button -> { name, parent (the one it had) }.
local held = {}
local hooked = {}
local placing, unlocked, dragging = false, false, false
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

local function byName(first, second)
    if first:lower() ~= second:lower() then return first:lower() < second:lower() end
    return first < second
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

local function heldByName(a, b)
    return byName(held[a].name, held[b].name)
end

-- Puts the shown buttons in rows, sorted by name, and sizes the bar around them; hides it when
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
    table.sort(shown, heldByName)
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
    return Options:Get(MOUSE_OVER_KEY) == true and not unlocked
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
-- Position

local function place()
    if dragging or not bar then return end
    bar:ClearAllPoints()
    local x, y = Options:Get(X_KEY), Options:Get(Y_KEY)
    if type(x) == "number" and type(y) == "number" then
        bar:SetPoint("TOPLEFT", UIParent, "CENTER", x, y)
    else
        bar:SetPoint("TOPLEFT", Minimap, "BOTTOMLEFT", 0, -BELOW_MINIMAP)
    end
end

local function round(value)
    return math.floor(value + 0.5)
end

-- Saves where the drag left the bar's top-left corner.
local function saveDrag()
    local x, y = bar:GetCenter()
    local middleX, middleY = UIParent:GetCenter()
    if not (x and middleX) then return end
    local width, height = bar:GetSize()
    Options:Set(X_KEY, round(x - width / 2 - middleX))
    Options:Set(Y_KEY, round(y + height / 2 - middleY))
end

local function stopDragging()
    if not dragging then return end
    bar:StopMovingOrSizing()
    dragging = false
    saveDrag()
    place()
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

-- What the mouse drags while the bar is unlocked: a highlight over the bar and its buttons.
local function newMover()
    mover = CreateFrame("Frame", nil, bar)
    mover:SetAllPoints(bar)
    mover:SetFrameStrata("HIGH")
    mover:EnableMouse(true)
    mover:RegisterForDrag("LeftButton")
    local highlight = mover:CreateTexture(nil, "OVERLAY")
    highlight:SetAllPoints(mover)
    highlight:SetColorTexture(0.25, 0.6, 1, 0.35)
    mover:SetScript("OnDragStart", function()
        if not unlocked then return end
        dragging = true
        bar:StartMoving()
    end)
    mover:SetScript("OnDragStop", stopDragging)
    mover:Hide()
    AddonBar.mover = mover
end

local function newBar()
    bar = CreateFrame("Frame", nil, UIParent)
    bar:SetSize(1, 1)
    bar:SetMovable(true)
    bar:SetClampedToScreen(true)
    -- The mouse's motion only, for the mouse-over: clicks go through to what's below.
    bar:SetMouseMotionEnabled(true)
    bar:SetScript("OnEnter", entered)
    bar:SetScript("OnLeave", left)
    newBorder()
    newMover()
    fade = bar:CreateAnimationGroup()
    fade:SetToFinalAlpha(true) -- no flash of the alpha before OnFinished sets it
    fadeAlpha = fade:CreateAnimation("Alpha")
    fade:SetScript("OnFinished", function(self) bar:SetAlpha(self.target or 1) end)
    bar:Hide()
    place()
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

local function take(button, name)
    if held[button] then return end
    if not bar then newBar() end
    held[button] = { name = name, parent = button:GetParent(), level = button:GetFrameLevel() }
    hook(button)
    button:SetParent(bar)
    button:RegisterForDrag()
end

local function giveBack(button, name)
    local info = held[button]
    held[button] = nil
    button:SetParent(info.parent or Minimap)
    -- A new parent can give it another frame level; the library set its own when it made it.
    button:SetFrameLevel(info.level)
    button:RegisterForDrag("LeftButton")
    local lib = library()
    if lib.Refresh then
        lib:Refresh(name)
    else
        lib:SetButtonToPosition(button, button.db and button.db.minimapPos)
    end
end

-- Takes the buttons that belong in the bar and gives back the rest.
local function sync()
    local lib = library()
    if not lib then return end
    for _, name in ipairs(lib:GetButtonList()) do
        local button = lib:GetMinimapButton(name)
        if button then
            if wanted(name) then
                take(button, name)
            elseif held[button] then
                giveBack(button, name)
            end
        end
    end
    layout()
end

local function onIconCreated(_, button, name)
    if button and name and wanted(name) then
        take(button, name)
        layout()
    end
    changed()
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

-- This session's addon buttons, sorted by name: { name, inBar }.
function AddonBar.Buttons()
    local lib = library()
    local list = {}
    if not lib then return list end
    for _, name in ipairs(lib:GetButtonList()) do
        list[#list + 1] = { name = name, inBar = not isKept(name) }
    end
    table.sort(list, function(a, b) return byName(a.name, b.name) end)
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
    return unlocked
end

function AddonBar.SetUnlocked(on)
    on = on == true
    if on == unlocked then return end
    unlocked = on
    if bar then
        if not on then stopDragging() end
        mover:SetShown(on)
        updateAlpha()
    end
    changed()
end

-- Back to just below the minimap.
function AddonBar.ResetPosition()
    if bar then stopDragging() end
    Options:Set(X_KEY, nil)
    Options:Set(Y_KEY, nil)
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
    Options:Watch({ X_KEY, Y_KEY }, place)
    findLibrary()
    if not registered then
        local function onLoaded()
            findLibrary()
            if registered then ns.Events:Off("ADDON_LOADED", onLoaded) end
        end
        ns.Events:On("ADDON_LOADED", onLoaded)
    end
end
