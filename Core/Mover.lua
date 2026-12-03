local _, ns = ...
local Options = ns.Options

-- A frame the player places with the mouse: the reminder row and the addon bar. A settings page's
-- Unlock button puts it in its mover state (SetUnlocked); only then does a drag on its handle move
-- it. The drag's end saves one point of the frame (its middle, or its top-left corner for a frame
-- that grows right and down) as an offset from UIParent's middle, rounded to whole units, in two
-- account-wide options with no default, and anchors that point there; so the place holds across
-- resolutions and UI scales about the screen's middle. Unset (the default, and after Reset), the
-- feature's placeDefault anchors it. Locking (the button, or the settings window's OnHide, which the
-- page hooks) ends a drag still going on, so a window closed mid-drag still saves. Nothing of this
-- is protected, so it works in combat too.
-- The mover exists before its frame (a feature makes its frame when it first needs it): it keeps the
-- state and places the frame once Attach gives it one. What else the mover state changes (the mouse,
-- placeholders, a highlight) the feature does after SetUnlocked.
local Mover = {}
Mover.__index = Mover

-- Where a frame's point is, from its middle, in halves of its width and height.
local POINT_FROM_MIDDLE = { CENTER = { 0, 0 }, TOPLEFT = { -1, 1 } }

-- options: xKey, yKey (the saved offset's options), point ("CENTER", the default, or "TOPLEFT"),
-- placeDefault (function(frame): anchors the frame where it sits unset).
function ns.NewMover(options)
    local mover = setmetatable({ xKey = options.xKey, yKey = options.yKey, point = options.point or "CENTER",
        placeDefault = options.placeDefault, unlocked = false, dragging = false }, Mover)
    Options:Watch({ mover.xKey, mover.yKey }, function() mover:Place() end)
    return mover
end

-- frame: what moves; handle: what the mouse drags (the frame itself unless given), which must take
-- the mouse while unlocked.
function Mover:Attach(frame, handle)
    self.frame = frame
    handle = handle or frame
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function()
        if not self.unlocked then return end
        self.dragging = true
        frame:StartMoving()
    end)
    handle:SetScript("OnDragStop", function() self:StopDragging() end)
    self:Place()
end

-- The saved offset, or nil.
function Mover:Offset()
    local x, y = Options:Get(self.xKey), Options:Get(self.yKey)
    if type(x) == "number" and type(y) == "number" then return x, y end
    return nil
end

-- Puts the frame where the offset says: when attached, when a drag ends, and when the offset changes.
function Mover:Place()
    local frame = self.frame
    if self.dragging or not frame then return end
    frame:ClearAllPoints()
    local x, y = self:Offset()
    if x then
        frame:SetPoint(self.point, UIParent, "CENTER", x, y)
    else
        self.placeDefault(frame)
    end
end

local function round(value)
    return math.floor(value + 0.5)
end

function Mover:StopDragging()
    if not self.dragging then return end
    local frame = self.frame
    frame:StopMovingOrSizing()
    self.dragging = false
    local x, y = frame:GetCenter()
    local middleX, middleY = UIParent:GetCenter()
    if x and middleX then
        local width, height = frame:GetSize()
        local from = POINT_FROM_MIDDLE[self.point]
        Options:Set(self.xKey, round(x + from[1] * width / 2 - middleX))
        Options:Set(self.yKey, round(y + from[2] * height / 2 - middleY))
    end
    self:Place()
end

function Mover:IsUnlocked()
    return self.unlocked
end

-- Returns whether the state changed; locking ends a drag still going on.
function Mover:SetUnlocked(on)
    on = on == true
    if on == self.unlocked then return false end
    self.unlocked = on
    if not on then self:StopDragging() end
    return true
end

-- Back to the default spot.
function Mover:Reset()
    self:StopDragging()
    Options:Set(self.xKey, nil)
    Options:Set(self.yKey, nil)
end
