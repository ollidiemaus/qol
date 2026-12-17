-- Just enough of the WoW API to load the addon in plain Lua and drive it with events.
--
-- Grep it rather than read it:
--   grep -n '^function Stubs\.' tests/wow_stubs.lua   what a spec can do (events, clicks, keys, combat)
--   grep -n '^ *---' tests/wow_stubs.lua              the faked API's areas inside install()
--   grep -nw 'UnitClass' tests/wow_stubs.lua          whether one API is faked (C_* members too)
-- Each part starts with a comment that says what it fakes and which state.* fields drive it.
local Stubs = {}

-- A stand-in for a secret value: issecretvalue() is true only for this.
Stubs.SECRET = setmetatable({}, { __tostring = function() return "<SECRET>" end })

local state
Stubs.state = function() return state end
-- A SecureHandlerAttributeTemplate frame's _onattributechanged snippet; defined with the snippets.
local runAttributeHandler

local function noop() end

-- Unknown widget methods do nothing, so UI code runs; methods whose results matter are real.
local function permissive(object)
    return setmetatable(object, {
        __index = function(_, key)
            -- SetNamePlateFrame tells a nameplate: only Stubs.NewPooledNamePlate has it.
            if type(key) == "string" and key:find("^%u") and key ~= "SetNamePlateFrame" then return noop end
            return nil
        end,
    })
end

-- The kinds of regions that aren't frames.
local REGION_KINDS = { Texture = true, MaskTexture = true, FontString = true }

local function newRegion(kind, parent, template)
    local region = { kind = kind, parent = parent, template = template, shown = true, points = {}, width = 0,
        height = 0, events = {}, scripts = {}, hooks = {}, effectiveScale = 1, enabled = true }
    function region:GetName() return self.name end
    function region:GetObjectType() return self.kind end
    function region:SetParent(newParent)
        if state.combat and self.protected then
            error("ADDON_ACTION_BLOCKED: SetParent on a protected frame in combat")
        end
        self.parent = newParent
    end
    function region:GetParent() return self.parent end
    -- The frames in it (not its textures and font strings).
    function region:GetChildren()
        local frame, children = state.rawFrames[self] or self, {}
        for _, other in ipairs(state.regions) do
            if other.parent == frame and not REGION_KINDS[other.kind] then children[#children + 1] = other end
        end
        return unpack(children)
    end
    -- Its textures, masks and font strings (not the frames in it).
    function region:GetRegions()
        local frame, regions = state.rawFrames[self] or self, {}
        for _, other in ipairs(state.regions) do
            if other.parent == frame and REGION_KINDS[other.kind] then regions[#regions + 1] = other end
        end
        return unpack(regions)
    end
    local function checkShow(self)
        if state.combat and self.protected then
            error("ADDON_ACTION_BLOCKED: Show or Hide on a protected frame in combat")
        end
    end
    -- A frame's own OnShow and OnHide, then their hooks, run when it is shown or hidden (not those of
    -- the frames under it). As in the game, not while its parent doesn't show: it doesn't become
    -- visible or invisible then.
    function region:SetShown(shown)
        checkShow(self)
        local was = self.shown
        self.shown = shown and true or false
        if was == self.shown then return end
        if self.parent and not self.parent:IsVisible() then return end
        local name = self.shown and "OnShow" or "OnHide"
        if self.scripts[name] then self.scripts[name](self) end
        if self.hooks[name] then self.hooks[name](self) end
    end
    function region:Show() self:SetShown(true) end
    function region:Hide() self:SetShown(false) end
    function region:IsShown() return self.shown end
    function region:IsVisible()
        local node = self
        while node do
            if not node.shown then return false end
            node = node.parent
        end
        return true
    end
    function region:ClearAllPoints() self.points = {} end
    function region:SetPoint(point, relativeTo, relativePoint, x, y)
        if state.combat and self.protected then
            error("ADDON_ACTION_BLOCKED: SetPoint on a protected frame in combat")
        end
        -- SetPoint(point, x, y): offsets from the same point of the parent.
        if type(relativeTo) == "number" then relativeTo, relativePoint, x, y = nil, point, relativeTo, relativePoint end
        self.points[#self.points + 1] = { point, relativeTo, relativePoint, x or 0, y or 0 }
    end
    function region:SetAllPoints(relativeTo)
        self:ClearAllPoints()
        self:SetPoint("TOPLEFT", relativeTo, "TOPLEFT", 0, 0)
        self:SetPoint("BOTTOMRIGHT", relativeTo, "BOTTOMRIGHT", 0, 0)
    end
    function region:GetNumPoints() return #self.points end
    function region:GetPoint(index)
        local p = self.points[index or 1]
        if not p then return nil end
        return p[1], p[2], p[3], p[4], p[5]
    end
    -- Where a point was set, by anchor point name.
    function region:PointFor(point)
        for _, p in ipairs(self.points) do
            if p[1] == point then return p end
        end
        return nil
    end
    function region:SetWidth(width) self.width = width end
    function region:SetHeight(height) self.height = height end
    function region:SetSize(width, height) self.width, self.height = width, height end
    function region:GetWidth() return self.width end
    function region:GetHeight() return self.height end
    function region:GetSize() return self.width, self.height end
    function region:GetEffectiveScale() return self.effectiveScale end
    -- Where the middle is: set by secure code's SetPoint (Stubs' frame handles), else the parent's.
    function region:GetCenter()
        if self.center then return self.center[1], self.center[2] end
        if self.parent then return self.parent:GetCenter() end
        return nil
    end
    function region:SetRotation(radians) self.rotation = radians end
    function region:EnableGamePadStick(enabled) self.gamePadStick = enabled end
    function region:SetScale(scale) self.scale = scale end
    function region:GetScale() return self.scale or 1 end
    function region:SetFrameLevel(level) self.frameLevel = level end
    function region:SetFrameStrata(strata) self.strata = strata end
    function region:GetFrameStrata()
        if self.strata then return self.strata end
        if self.parent then return self.parent:GetFrameStrata() end
        return "MEDIUM"
    end
    function region:EnableKeyboard(enabled) self.keyboard = enabled end
    function region:SetPropagateKeyboardInput(propagate)
        if state.combat then error("ADDON_ACTION_BLOCKED: SetPropagateKeyboardInput in combat") end
        self.propagateKeyboard = propagate
    end
    function region:GetFrameLevel() return self.frameLevel or 1 end
    function region:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
    function region:SetVertexColor(r, g, b, a) self.vertexColor = { r, g, b, a } end
    function region:SetAtlas(atlas) self.atlas = atlas end
    function region:GetAtlas() return self.atlas end
    -- A file replaces an atlas (GetAtlas is nil afterwards) but not its texture coordinates.
    function region:SetTexture(texture) self.texture, self.atlas = texture, nil end
    function region:SetTexCoord(...) self.texCoord = { ... } end
    function region:SetBlendMode(mode) self.blendMode = mode end
    function region:GetBlendMode() return self.blendMode or "BLEND" end
    function region:SetAlpha(alpha) self.alpha = alpha end
    function region:GetAlpha() return self.alpha or 1 end
    function region:SetDrawLayer(layer, sublevel) self.drawLayer = { layer, sublevel or 0 } end
    function region:GetDrawLayer()
        local layer = self.drawLayer or { "ARTWORK", 0 }
        return layer[1], layer[2]
    end
    function region:AddMaskTexture(mask)
        self.masks = self.masks or {}
        self.masks[mask] = true
    end
    function region:RemoveMaskTexture(mask)
        if self.masks then self.masks[mask] = nil end
    end
    function region:SetMaskTexture(mask) self.mask = mask end
    function region:SetDesaturated(desaturated) self.desaturated = desaturated and true or false end
    function region:IsDesaturated() return self.desaturated == true end
    function region:SetTextColor(r, g, b) self.textColor = { r, g, b } end
    function region:GetTextColor()
        local c = self.textColor or { 1, 1, 1 }
        return c[1], c[2], c[3], 1
    end
    function region:SetMouseClickEnabled(enabled) self.mouseClickEnabled = enabled end
    function region:EnableMouse(enabled) self.mouseEnabled = enabled end
    -- EnableMouse takes the mouse's motion too; SetMouseMotionEnabled only that (OnEnter, OnLeave).
    function region:SetMouseMotionEnabled(enabled) self.mouseMotion = enabled end
    -- secretMouse: a part whose answer is secret, seen on Forever's party frames.
    function region:IsMouseMotionEnabled()
        if self.secretMouse then return Stubs.SECRET end
        return (self.mouseMotion or self.mouseEnabled) == true
    end
    -- EnableMouse takes the clicks too, unless SetMouseClickEnabled says otherwise. secretClicks: a
    -- part whose answer is secret, as secretMouse.
    function region:IsMouseClickEnabled()
        if self.secretClicks then return Stubs.SECRET end
        if self.mouseClickEnabled ~= nil then return self.mouseClickEnabled end
        return self.mouseEnabled == true
    end
    function region:EnableMouseWheel(enabled) self.mouseWheel = enabled end
    -- Moving by the mouse (Stubs.DragTo): moving is true between StartMoving and StopMovingOrSizing.
    function region:SetMovable(movable) self.movable = movable end
    function region:IsMovable() return self.movable == true end
    function region:SetClampedToScreen(clamped) self.clamped = clamped and true or false end
    function region:IsClampedToScreen() return self.clamped == true end
    -- A frame moved with StartMoving is user-placed, as in the game: the game's layout cache saves
    -- where it is at logout and places it there at the next login.
    function region:StartMoving()
        if not self.movable then error("StartMoving on a frame that isn't movable") end
        self.moving = true
        self.userPlaced = true
    end
    function region:SetUserPlaced(placed) self.userPlaced = placed and true or false end
    function region:IsUserPlaced() return self.userPlaced == true end
    function region:StopMovingOrSizing() self.moving = false end
    -- The mouse buttons that start a drag (Stubs.DragTo): all of them until RegisterForDrag says.
    function region:RegisterForDrag(...)
        self.dragButtons = {}
        for _, button in ipairs({ ... }) do self.dragButtons[button] = true end
    end
    -- An animation group with Alpha animations: Play runs them to their end at once (OnFinished
    -- runs), recording each one's from, to and duration in played.
    function region:CreateAnimationGroup()
        local owner = self
        local group = { animations = {}, scripts = {}, played = {} }
        function group:CreateAnimation(animationKind)
            local animation = { kind = animationKind }
            function animation:SetFromAlpha(alpha) self.from = alpha end
            function animation:SetToAlpha(alpha) self.to = alpha end
            function animation:SetDuration(seconds) self.duration = seconds end
            self.animations[#self.animations + 1] = animation
            return permissive(animation)
        end
        function group:SetScript(script, fn) self.scripts[script] = fn end
        function group:IsPlaying() return false end
        function group:Play()
            for _, animation in ipairs(self.animations) do
                self.played[#self.played + 1] = { from = animation.from, to = animation.to,
                    duration = animation.duration }
            end
            if self.scripts.OnFinished then self.scripts.OnFinished(self) end
        end
        owner.animationGroups = owner.animationGroups or {}
        owner.animationGroups[#owner.animationGroups + 1] = group
        return permissive(group)
    end
    -- Whether the mouse is over it (Stubs.Hover), or over a region in it.
    function region:IsMouseOver()
        local node = state.mouseOver
        while node do
            if node == self then return true end
            node = node.parent
        end
        return false
    end
    function region:SetEnabled(enabled) self.enabled = enabled and true or false end
    function region:IsEnabled() return self.enabled end
    -- textSets counts the SetText and SetFormattedText calls.
    function region:SetText(text)
        self.text = text
        self.textSets = (self.textSets or 0) + 1
    end
    -- A secret argument shows as "<SECRET>" in its format's place, so that a spec sees it got there:
    -- format() itself takes no secret in plain Lua.
    function region:SetFormattedText(format, ...)
        local args, index = { ... }, 0
        self.text = format:gsub("%%[%d%.]*[%a%%]", function(spec)
            if spec == "%%" then return "%" end
            index = index + 1
            if args[index] == Stubs.SECRET then return tostring(Stubs.SECRET) end
            return spec:format(args[index])
        end)
        self.textSets = (self.textSets or 0) + 1
    end
    function region:GetText() return self.text end
    -- 5 units a character, whatever the font.
    function region:GetStringWidth() return #(self.text or "") * 5 end
    -- A button's text, measured the same way.
    function region:GetTextWidth() return self:GetStringWidth() end
    -- Wrapped at the width SetWidth gave it, a line as high as the font.
    function region:GetStringHeight()
        local lines = 1
        if self.width and self.width > 0 then lines = math.max(1, math.ceil(self:GetStringWidth() / self.width)) end
        return lines * (self.fontHeight or 12)
    end
    -- Fonts: a font object (by name) brings its file, height and flags (state.fonts); SetFont sets
    -- them directly.
    -- Like the client, the font object the text already has changes nothing: a font SetFont gave it
    -- stays (seen in game 2026-10-12: a font size set back to Default showed only after a reload).
    function region:SetFontObject(font)
        if font == self.font then return end
        self.font = font
        local known = state.fonts[font]
        if known then self.fontFile, self.fontHeight, self.fontFlags = known[1], known[2], known[3] end
    end
    function region:GetFontObject() return self.font end
    function region:SetFont(file, height, flags) self.fontFile, self.fontHeight, self.fontFlags = file, height, flags end
    function region:GetFont() return self.fontFile, self.fontHeight, self.fontFlags end
    function region:SetJustifyH(justify) self.justifyH = justify end
    function region:GetJustifyH() return self.justifyH or "CENTER" end
    -- secretSecurity: the ObjectSecurity aspect, so both answers are secret.
    function region:IsProtected()
        if self.secretSecurity then return Stubs.SECRET end
        return self.protected == true
    end
    function region:IsForbidden()
        if self.secretSecurity then return Stubs.SECRET end
        return self.forbidden == true
    end
    function region:CreateTexture()
        local texture = newRegion("Texture", self)
        return texture
    end
    function region:CreateMaskTexture()
        return newRegion("MaskTexture", self)
    end
    function region:CreateFontString(_, _, font)
        local text = newRegion("FontString", self)
        if font then text:SetFontObject(font) end
        return text
    end
    local function checkKnown(event)
        if state.unknownEvents[event] then error("Attempt to register unknown event \"" .. event .. "\"") end
    end
    -- events[event] is true for every unit, or the set of units RegisterUnitEvent named.
    function region:RegisterEvent(event)
        checkKnown(event)
        self.events[event] = true
    end
    -- Like the game: at least one unit, none of them nil (the API's units aren't nilable), and
    -- registering the event again replaces the units.
    function region:RegisterUnitEvent(event, ...)
        checkKnown(event)
        local count = select("#", ...)
        if count < 1 then error("RegisterUnitEvent takes at least one unit") end
        local units = {}
        for index = 1, count do
            local unit = select(index, ...)
            if type(unit) ~= "string" then error("RegisterUnitEvent: unit " .. index .. " isn't a unit token") end
            units[unit] = true
        end
        self.events[event] = units
    end
    function region:UnregisterEvent(event) self.events[event] = nil end
    function region:SetScript(script, fn) self.scripts[script] = fn end
    function region:GetScript(script) return self.scripts[script] end
    -- Hooks run in the order they were made, as in the game.
    function region:HookScript(script, fn)
        local before = self.hooks[script]
        self.hooks[script] = before and function(...) before(...) fn(...) end or fn
    end
    -- Runs a script the way the game does: the handler, then the hooks.
    function region:RunScript(script, ...)
        if self.scripts[script] then self.scripts[script](self, ...) end
        if self.hooks[script] then self.hooks[script](self, ...) end
    end
    function region:Click()
        if self.kind == "CheckButton" then self.checked = not self.checked end
        self:RunScript("OnClick", "LeftButton")
    end
    -- A button's state textures: an atlas each, and a highlight texture made on first use.
    function region:SetNormalAtlas(atlas) self.normalAtlas = atlas end
    function region:SetPushedAtlas(atlas) self.pushedAtlas = atlas end
    function region:SetHighlightAtlas(atlas) self.highlightAtlas = atlas end
    function region:SetHighlightTexture(file, blendMode)
        self.highlight = self.highlight or newRegion("Texture", self)
        self.highlight:SetTexture(file)
        self.highlight:SetBlendMode(blendMode)
    end
    function region:GetHighlightTexture() return self.highlight end
    function region:SetChecked(checked) self.checked = checked and true or false end
    function region:GetChecked() return self.checked == true end
    -- A dropdown (DropdownButton): SetupMenu keeps the generator, GenerateMenu builds the menu as
    -- a list of radios { text, isSelected, select } and shows the selected one's text. A click
    -- calls OpenMenu, which counts the menus opened in menusOpened.
    function region:SetupMenu(generator) self.generator = generator end
    function region:OpenMenu()
        if not self:IsEnabled() then return end
        self:GenerateMenu()
        self.menusOpened = (self.menusOpened or 0) + 1
    end
    function region:GenerateMenu()
        local root = { radios = {} }
        function root:CreateRadio(text, isSelected, select)
            self.radios[#self.radios + 1] = { text = text, isSelected = isSelected, select = select }
        end
        self.generator(self, root)
        self.menu = root.radios
        self.text = nil
        for _, radio in ipairs(root.radios) do
            if radio.isSelected() then self.text = radio.text end
        end
    end
    state.regions[#state.regions + 1] = region
    return permissive(region)
end
Stubs.NewFrame = function(parent) return newRegion("Frame", parent) end

-- An edit box takes the keyboard with SetFocus (one at a time, state.focus) and gives it up with
-- ClearFocus, running OnEditFocusGained and OnEditFocusLost as the game does.
function Stubs.MakeEditBox(box)
    function box:SetFocus()
        local old = state.focus
        if old == self then return end
        state.focus = self
        if old then old:RunScript("OnEditFocusLost") end
        self:RunScript("OnEditFocusGained")
    end
    function box:ClearFocus()
        if state.focus ~= self then return end
        state.focus = nil
        self:RunScript("OnEditFocusLost")
    end
    function box:HasFocus() return state.focus == self end
    function box:HighlightText(start, stop) self.highlighted = { start, stop } end
    return box
end

-- Typing into an edit box: it takes the keyboard, and its text becomes text.
function Stubs.Type(box, text)
    box:SetFocus()
    box:SetText(text)
end

-- A ScrollFrame, with ScrollFrameTemplate's scroll bar: it scrolls as far as its child is higher than
-- itself, the wheel in steps of 30, and shows the bar while there is something to scroll if told to
-- with SetHideIfUnscrollable (else always). As in the game, SetVerticalScroll takes any offset.
function Stubs.MakeScrollFrame(frame)
    local child
    local offset = 0
    function frame:SetScrollChild(newChild) child = newChild child.parent = self end
    function frame:GetScrollChild() return child end
    function frame:GetVerticalScroll() return offset end
    function frame:SetVerticalScroll(newOffset) offset = newOffset end
    function frame:GetVerticalScrollRange() return math.max(0, (child and child:GetHeight() or 0) - self:GetHeight()) end
    if frame.template ~= "ScrollFrameTemplate" then return end
    frame.ScrollBar = newRegion("EventFrame", frame)
    function frame.ScrollBar:SetHideIfUnscrollable(hide) self.hideIfUnscrollable = hide end
    function frame.ScrollBar:IsShown() return not self.hideIfUnscrollable or frame:GetVerticalScrollRange() > 0 end
    frame:SetScript("OnMouseWheel", function(self, delta)
        self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), offset - 30 * delta)))
    end)
end

-- MinimalSliderWithSteppersTemplate: a slider with a step arrow on each side and its value in
-- RightText. As in the game, a new value (dragged, stepped or set) fires OnValueChanged, the same
-- value again doesn't.
function Stubs.BuildSlider(frame)
    frame.Slider = newRegion("Slider", frame)
    frame.Back = newRegion("Button", frame)
    frame.Forward = newRegion("Button", frame)
    frame.RightText = newRegion("FontString", frame)
    frame.callbacks = {}
    local function step(direction)
        return function() frame:SetValue(frame.value + direction * frame.step) end
    end
    frame.Back:SetScript("OnClick", step(-1))
    frame.Forward:SetScript("OnClick", step(1))
    function frame:Init(value, minValue, maxValue, steps, formatters)
        self.minValue, self.maxValue = minValue, maxValue
        self.step = (maxValue - minValue) / steps
        self.formatters = formatters
        self.value = nil
        self:SetValue(value)
    end
    function frame:RegisterCallback(event, fn, owner) self.callbacks[event] = { fn = fn, owner = owner } end
    function frame:SetValue(value)
        value = math.max(self.minValue, math.min(self.maxValue, value))
        if value == self.value then return end
        self.value = value
        local format = self.formatters and self.formatters[_G.MinimalSliderWithSteppersMixin.Label.Right]
        if format then self.RightText:SetText(format(value)) end
        local callback = self.callbacks.OnValueChanged
        if callback then callback.fn(callback.owner, value) end
    end
    function frame:GetValue() return self.value end
end

-- The player picks a color in the open color picker (r, g, b from 0 to 1), or cancels it.
function Stubs.PickColor(r, g, b)
    local picker = _G.ColorPickerFrame
    picker.picked = { r, g, b }
    picker.info.swatchFunc()
end

function Stubs.CancelColor()
    local picker = _G.ColorPickerFrame
    picker:Hide()
    picker.info.cancelFunc()
end

-- Makes a table a fake tooltip: it records lines, has an owner and the info it is being built from
-- (getterName and getterArgs, as the game's SetX methods record them).
local function makeTooltip(tooltip, owner, info)
    tooltip.lines, tooltip.owner, tooltip.info = {}, owner, info
    function tooltip:AddLine(text, r, g, b) self.lines[#self.lines + 1] = { left = text, color = { r, g, b } } end
    function tooltip:AddDoubleLine(left, right) self.lines[#self.lines + 1] = { left = left, right = right } end
    function tooltip:GetOwner() return self.owner end
    function tooltip:GetProcessingTooltipInfo() return self.info end
    return tooltip
end

function Stubs.NewTooltip(owner, info)
    local tooltip = makeTooltip({}, owner, info)
    function tooltip:Show() self.shown = true end
    return tooltip
end

-- Builds a tooltip like the game's data processor: cleared, then, unless a tooltip pre-call returns
-- true, each data line (unless a line pre-call drops it), the post calls for the tooltip type and
-- Show(). The game's sell price line reads "Sell Price: <price>c (game)".
function Stubs.ShowTooltip(typeName, data, tooltip)
    tooltip = tooltip or Stubs.NewTooltip()
    tooltip.lines = {}
    tooltip.info = tooltip.info or {}
    tooltip.info.tooltipData = data
    data.type = _G.Enum.TooltipDataType[typeName]
    for _, fn in ipairs(state.preCalls[data.type] or {}) do
        if fn(tooltip, data) then return tooltip end
    end
    for _, line in ipairs(data.lines or {}) do
        local dropped = false
        for _, fn in ipairs(state.linePreCalls[line.type] or {}) do
            if fn(tooltip, line) then dropped = true end
        end
        if not dropped and line.type == _G.Enum.TooltipDataLineType.SellPrice then
            tooltip:AddLine("Sell Price: " .. line.price .. "c (game)")
        elseif not dropped and line.text then
            tooltip:AddLine(line.text)
        end
    end
    for _, fn in ipairs(state.postCalls[data.type] or {}) do
        fn(tooltip, data)
    end
    tooltip:Show()
    return tooltip
end

-- A tooltip for the item in a bag slot, the way GameTooltip:SetBagItem(bag, slot) records it.
function Stubs.BagTooltip(bag, slot, owner)
    return Stubs.NewTooltip(owner, { getterName = "GetBagItem", getterArgs = { n = 2, bag, slot } })
end

-- Action bars are read-only to the addon: any write to a bar field fails the test.
function Stubs.NewActionBar(fields, numContainers)
    local raw = {
        numRows = 1, isHorizontal = true, addButtonsToTop = true, addButtonsToRight = true,
        buttonPadding = 2, minButtonPadding = 2, oldGridSettings = {}, shownButtonContainers = {},
    }
    for key, value in pairs(fields or {}) do raw[key] = value end
    for i = 1, numContainers or 12 do
        raw.shownButtonContainers[i] = Stubs.NewFrame(nil)
    end
    return setmetatable({}, {
        __index = raw,
        __newindex = function(_, key) error("the addon wrote bar field " .. tostring(key)) end,
    }), raw
end

-- An action button as ActionButtonTemplate builds it (45 units, or 30 for the stance and pet bars'
-- small buttons): the icon with its rounded mask, the frame and the textures drawn for it, the
-- cooldowns inset for the frame and the spell effects. Protected like the real buttons.
function Stubs.NewActionButton(small)
    local size = small and 30 or 45
    local frameWidth, frameHeight = small and 31.6 or 46, small and 30.9 or 45
    local button = newRegion("CheckButton", nil)
    button.protected = true
    button:SetSize(size, size)
    local function texture(atlas, width, height, blend, layer)
        local t = newRegion("Texture", button)
        t:SetAtlas(atlas)
        t:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
        t:SetSize(width or frameWidth, height or frameHeight)
        if blend then t:SetBlendMode(blend) end
        t:SetDrawLayer(layer or "OVERLAY")
        return t
    end
    button.icon = newRegion("Texture", button)
    button.icon:SetAllPoints(button)
    button.icon:SetDrawLayer("BACKGROUND")
    button.IconMask = newRegion("MaskTexture", button)
    button.icon:AddMaskTexture(button.IconMask)
    button.SlotBackground = newRegion("Texture", button)
    button.SlotBackground:SetDrawLayer("BACKGROUND")
    button.SlotArt = newRegion("Texture", button)
    button.SlotArt:SetDrawLayer("BACKGROUND")
    button.NormalTexture = texture("UI-HUD-ActionBar-IconFrame", 46, 45)
    button.PushedTexture = texture("UI-HUD-ActionBar-IconFrame-Down", 46, 45)
    button.HighlightTexture = texture("UI-HUD-ActionBar-IconFrame-Mouseover", nil, nil, "ADD", "HIGHLIGHT")
    button.CheckedTexture = texture("UI-HUD-ActionBar-IconFrame-Mouseover", nil, nil, "ADD")
    button.NewActionTexture = texture("UI-HUD-ActionBar-IconFrame-Mouseover")
    button.Flash = texture("UI-HUD-ActionBar-IconFrame-Flash", nil, nil, nil, "ARTWORK")
    button.Border = texture("UI-HUD-ActionBar-IconFrame-Border")
    if small then
        -- The pet bar's own spell highlight, not drawn for the frame.
        button.SpellHighlightTexture = texture("bags-newitem", 38, 38, "ADD")
    else
        button.SpellHighlightTexture = texture("UI-HUD-ActionBar-IconFrame-Mouseover", nil, nil, "ADD")
    end
    local function cooldown(inset)
        local c = newRegion("Cooldown", button)
        c:SetPoint("TOPLEFT", button.icon, "TOPLEFT", inset, -inset)
        c:SetPoint("BOTTOMRIGHT", button.icon, "BOTTOMRIGHT", -inset, inset)
        return c
    end
    button.cooldown = cooldown(3)
    button.lossOfControlCooldown = cooldown(3)
    button.chargeCooldown = cooldown(2)
    button.SpellCastAnimFrame = newRegion("Frame", button)
    button.InterruptDisplay = newRegion("Frame", button)
    return button
end

-- A unit frame's health bar, read-only to the addon like action bars: its color and desaturation
-- change only through the widget methods, which work in combat too. It starts the way Blizzard
-- leaves these bars: white (the texture's own green shows) and not desaturated. Forever and retail
-- lock its color (lockColor, set in the bar's OnLoad); Classic Era doesn't, so there a new value
-- turns it green again (HealthBar_OnValueChanged) before the OnValueChanged hooks run.
local function newHealthBar(unit)
    local raw = { unit = unit, color = { 1, 1, 1, 1 }, desaturated = false, lockColor = true, value = 1 }
    function raw.SetStatusBarColor(_, r, g, b, a)
        raw.color = { r, g, b, a or 1 }
        raw.colorSets = (raw.colorSets or 0) + 1
    end
    function raw.GetStatusBarColor() return raw.color[1], raw.color[2], raw.color[3], raw.color[4] end
    function raw.SetStatusBarDesaturated(_, desaturated) raw.desaturated = desaturated and true or false end
    function raw.IsStatusBarDesaturated() return raw.desaturated end
    function raw.HookScript(_, script, fn)
        if script ~= "OnValueChanged" then error("health bar HookScript: " .. tostring(script)) end
        raw.valueHook = fn
    end
    function raw.SetValue(bar, value)
        if value == raw.value then return end -- the game runs OnValueChanged only on a change
        raw.value = value
        if not raw.lockColor then raw.color = { 0, 1, 0, 1 } end
        if raw.valueHook then raw.valueHook(bar, value) end
    end
    return setmetatable({}, {
        __index = raw,
        __newindex = function(_, key) error("the addon wrote health bar field " .. tostring(key)) end,
    }), raw
end

-- A secure frame: protected, and so are the frames it is a child of. Its attributes, points and
-- visibility can't change in combat; a change runs its OnAttributeChanged.
local function makeSecure(frame)
    local node = frame
    while node do
        node.protected = true
        node = node.parent
    end
    frame.attributes = {}
    function frame:SetAttribute(attribute, value)
        if state.combat then error("ADDON_ACTION_BLOCKED: SetAttribute on a protected frame in combat") end
        self.attributes[attribute] = value
        runAttributeHandler(self, attribute, value)
        if self.scripts.OnAttributeChanged then self.scripts.OnAttributeChanged(self, attribute, value) end
        if self.hooks.OnAttributeChanged then self.hooks.OnAttributeChanged(self, attribute, value) end
    end
    function frame:GetAttribute(attribute) return self.attributes[attribute] end
    function frame:RegisterForClicks(...) self.clicks = { ... } end
end

-- A unit frame as SecureUnitButton_OnLoad sets it up: the game's Target on a left click and its
-- menu on a right click (with any modifiers), acting on release. Its health bar
-- (HealthBarsContainer.HealthBar) is Forever's TextStatusBar: it takes the mouse's motion, not its
-- clicks, and it and the container are protected (SecureFrameParentPropagationTemplate).
local function newUnitButton(unit, name)
    local frame = newRegion("Button", nil)
    makeSecure(frame)
    frame.name, frame.unit = name, unit
    frame.attributes = { unit = unit, ["*type1"] = "target", ["*type2"] = "menu" }
    frame.clicks = { "AnyUp" }
    frame.mouseEnabled = true
    local container = newRegion("Frame", frame)
    container.protected = true
    container.HealthBar = newRegion("StatusBar", container)
    container.HealthBar.protected, container.HealthBar.mouseMotion = true, true
    frame.HealthBarsContainer = container
    if name then _G[name] = frame end
    return frame
end

-- The player frame as Mainline's PlayerFrame.xml builds it, as far as the addon looks at it: the
-- art (PlayerFrameContainer: the frame texture and the threat glow, FrameFlash), the protected
-- frame the bars sit on (PlayerFrameContent.PlayerFrameContentMain) and the fields
-- PlayerFrame_ToPlayerArt keeps: state ("player" or "vehicle"), activeAlternatePowerBar (Blizzard's
-- third bar) and classPowerBar. Read-only to the addon; Stubs.DrawPlayerFrame and Stubs.PlayerFrame
-- change it the way Blizzard does.
local GLOW_ATLAS = { player = "UI-HUD-UnitFrame-Player-PortraitOn-InCombat",
    vehicle = "UI-HUD-UnitFrame-Player-PortraitOn-Vehicle-InCombat" }
local GLOW_OFFSET = { player = { -1.5, 1 }, vehicle = { -3.5, 1 } }

local function newPlayerFrame(raw)
    local container = newRegion("Frame", nil)
    local main = newRegion("Frame", nil)
    main.protected = true
    raw.state, raw.PlayerFrameContainer = "player", container
    raw.PlayerFrameContent = { PlayerFrameContentMain = main }
    container.FrameTexture = container:CreateTexture()
    container.FrameTexture:SetAtlas("UI-HUD-UnitFrame-Player-PortraitOn")
    container.FrameFlash = container:CreateTexture()
    container.FrameFlash:SetAtlas(GLOW_ATLAS.player)
    container.FrameFlash:SetPoint("CENTER", container, "CENTER", -1.5, 1)
    -- The portrait hit text CombatFeedback_Initialize gets, hidden until the player takes a hit.
    main.HitIndicator = newRegion("Frame", main)
    main.HitIndicator.HitText = main.HitIndicator:CreateFontString()
    main.HitIndicator.HitText:Hide()
    state.playerFrame = raw
    local frame = setmetatable({}, {
        __index = raw,
        __newindex = function(_, key) error("the addon wrote player frame field " .. tostring(key)) end,
    })
    state.rawFrames[frame] = raw
    return frame
end

-- A frame of the game's that fails the spec when the addon writes a field on it.
local function readOnly(raw, what)
    local frame
    -- Widget methods (SetAlpha, Hide) keep their state in the game's C side, not in the frame's Lua
    -- table: called on the frame, they act on the frame under it.
    local methods = setmetatable({}, { __mode = "k" })
    frame = setmetatable({}, {
        __index = function(_, key)
            local value = raw[key]
            if type(value) ~= "function" then return value end
            local method = methods[value]
            if not method then
                method = function(self, ...)
                    if self == frame then self = raw end
                    return value(self, ...)
                end
                methods[value] = method
            end
            return method
        end,
        __newindex = function(_, key) error("the addon wrote " .. what .. " field " .. tostring(key)) end,
    })
    state.rawFrames[frame] = raw
    return frame
end

-- The game's four Cooldown Manager rows (Blizzard_CooldownViewer), by global name: the icon size of
-- the row's item template and how far its border reaches past the icon. buff: with the debuff
-- border; bar: a bar with the icon in a frame of its own (item.Icon), the texture in that.
-- nameString and title: the global with Edit Mode's name for it, and that name.
local COOLDOWN_ROWS = {
    { name = "EssentialCooldownViewer", size = 50, border = { 9, 8 },
        nameString = "HUD_EDIT_MODE_SYSTEM_ESSENTIAL_COOLDOWNS", title = "Essential Cooldowns" },
    { name = "UtilityCooldownViewer", size = 30, border = { 6, 5 },
        nameString = "HUD_EDIT_MODE_SYSTEM_UTILITY_COOLDOWNS", title = "Utility Cooldowns" },
    { name = "BuffIconCooldownViewer", size = 40, border = { 8, 7 }, buff = true,
        nameString = "HUD_EDIT_MODE_SYSTEM_TRACKED_BUFFS", title = "Tracked Buffs" },
    { name = "BuffBarCooldownViewer", size = 30, border = { 6, 5 }, buff = true, bar = true,
        nameString = "HUD_EDIT_MODE_SYSTEM_TRACKED_BUFF_BARS", title = "Tracked Bars" },
}

-- An icon as the row's template builds it: the icon with its rounded mask, the border (an unnamed
-- texture, found by its atlas), the out-of-range shadow or the debuff border, the cooldown.
local function newCooldownItem(row, info)
    local item = newRegion("Frame", row)
    item:SetSize(info.bar and 220 or info.size, info.size)
    local holder = item
    if info.bar then
        holder = newRegion("Frame", item)
        holder:SetPoint("LEFT", item, "LEFT", 0, 0)
        holder:SetSize(info.size, info.size)
        item.Icon = readOnly(holder, "Cooldown Manager bar icon")
        item.Bar = newRegion("StatusBar", item)
    end
    holder.Icon = newRegion("Texture", holder)
    holder.Icon:SetAllPoints(holder)
    local mask = newRegion("MaskTexture", holder)
    mask:SetAtlas("UI-HUD-CoolDownManager-Mask")
    mask:SetAllPoints(holder)
    holder.Icon:AddMaskTexture(mask)
    local border = newRegion("Texture", holder)
    border:SetAtlas("UI-HUD-CoolDownManager-IconOverlay")
    border:SetPoint("TOPLEFT", holder, "TOPLEFT", -info.border[1], info.border[2])
    border:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", info.border[1], -info.border[2])
    border:SetDrawLayer("OVERLAY")
    if info.buff then
        item.DebuffBorder = newRegion("Frame", item)
        item.DebuffBorder.Texture = newRegion("Texture", item.DebuffBorder)
        item.DebuffBorder.Texture:SetAllPoints(item.DebuffBorder)
    else
        item.OutOfRange = newRegion("Texture", item)
        item.OutOfRange:SetAtlas("UI-CooldownManager-OORshadow")
        item.OutOfRange:SetAllPoints(item)
        item.OutOfRange:SetDrawLayer("OVERLAY")
    end
    if not info.bar then
        item.Cooldown = newRegion("Cooldown", item)
        item.Cooldown:SetAllPoints(item)
    end
    return readOnly(item, "Cooldown Manager icon")
end

-- Blizzard_CooldownViewer loaded: the four rows as globals, each with `count` icons (default 3)
-- from its pool. RefreshLayout is the game's: it takes every icon back and hands out as many as the
-- row shows now, old ones first, new ones as the template builds them. The addon can't write on a
-- row or an icon (state.rawFrames has the frames under them). state.cooldownRows[name]: the row's
-- count and its icons, handed out (active) and pooled (inactive).
function Stubs.NewCooldownManager(count)
    state.cooldownRows = {}
    for _, info in ipairs(COOLDOWN_ROWS) do
        local row = newRegion("Frame", _G.UIParent)
        local record = { count = count or 3, active = {}, inactive = {} }
        state.cooldownRows[info.name] = record
        row.itemFramePool = {
            EnumerateActive = function()
                local set = {}
                for _, item in ipairs(record.active) do set[item] = true end
                return pairs(set)
            end,
        }
        function row.RefreshLayout()
            for index = #record.active, 1, -1 do
                table.insert(record.inactive, table.remove(record.active, index))
            end
            for index = 1, record.count do
                record.active[index] = table.remove(record.inactive) or newCooldownItem(row, info)
            end
        end
        row.RefreshLayout()
        -- Edit Mode's name for the row: the global the template's systemNameString names.
        row.systemNameString = info.nameString
        _G[info.nameString] = info.title
        _G[info.name] = readOnly(row, "Cooldown Manager row")
    end
    -- The game's Cooldown Manager settings window, closed (Stubs.ShowCooldownSettings opens it).
    local settings = newRegion("Frame", _G.UIParent)
    settings:Hide()
    _G.CooldownViewerSettings = readOnly(settings, "Cooldown Manager settings")
end

-- The game's Cooldown Manager settings window opens (true) or closes, and tells EventRegistry.
function Stubs.ShowCooldownSettings(shown)
    state.rawFrames[_G.CooldownViewerSettings]:SetShown(shown)
    Stubs.TriggerRegistry(shown and "CooldownViewerSettings.OnShow" or "CooldownViewerSettings.OnHide")
end

-- The row (its global name) rebuilds with `count` icons, as after a change in the game's Cooldown
-- Manager settings.
function Stubs.RebuildCooldownRow(name, count)
    state.cooldownRows[name].count = count
    _G[name]:RefreshLayout()
end

-- The icons a row shows now, in order.
function Stubs.CooldownIcons(name)
    local icons = {}
    for index, item in ipairs(state.cooldownRows[name].active) do icons[index] = item end
    return icons
end

-- The world map: its canvas (1000 x 667 at zoom 1), its data providers and the map it shows.
-- Blizzard_WorldMap creates it; a test can drop it to load the map later (Stubs.LoadWorldMap).
function Stubs.NewWorldMap()
    local map = newRegion("Frame", _G.UIParent)
    map:Hide()
    map.providers = {}
    map.canvas = newRegion("Frame", map)
    map.canvas:SetSize(1000, 667)
    map.canvasScale = 1
    function map:AddDataProvider(provider)
        table.insert(self.providers, provider)
        provider:OnAdded(self)
    end
    function map:GetCanvas() return self.canvas end
    function map:GetCanvasScale() return self.canvasScale end
    function map:GetMapID() return self.mapID end
    function map:SetMapID(mapID)
        if self.mapID == mapID then return end
        self.mapID = mapID
        for _, provider in ipairs(self.providers) do provider:OnMapChanged() end
    end
    function map:GetPinFrameLevelsManager()
        return { GetValidFrameLevel = function(_, name) return name == "PIN_FRAME_LEVEL_DUNGEON_ENTRANCE" and 500 or 2 end }
    end
    return map
end

-- Opens the world map at a map, the way the game refreshes every provider when it shows.
function Stubs.OpenWorldMap(mapID)
    local map = _G.WorldMapFrame
    map.mapID = mapID
    map:Show()
    for _, provider in ipairs(map.providers) do provider:RefreshAllData(true) end
end

function Stubs.CloseWorldMap()
    local map = _G.WorldMapFrame
    map:Hide()
    for _, provider in ipairs(map.providers) do provider:OnHide() end
end

function Stubs.ZoomWorldMap(scale)
    local map = _G.WorldMapFrame
    map.canvasScale = scale
    for _, provider in ipairs(map.providers) do provider:OnCanvasScaleChanged() end
end

function Stubs.LoadWorldMap()
    _G.WorldMapFrame = Stubs.NewWorldMap()
    Stubs.Fire("ADDON_LOADED", "Blizzard_WorldMap")
end

-- The pins on the map: our buttons on the canvas that are shown, with where they are.
function Stubs.MapPins()
    local pins = {}
    for _, region in ipairs(state.regions) do
        if region.kind == "Button" and region.pin and region:IsVisible() then
            local point = region.points[1]
            pins[#pins + 1] = { pin = region.pin, button = region, x = point[4], y = point[5], size = region.width }
        end
    end
    return pins
end

local function split(delimiter, text)
    local parts = {}
    for part in (text .. delimiter):gmatch("(.-)" .. delimiter:gsub("%p", "%%%0")) do
        parts[#parts + 1] = part
    end
    return (unpack or table.unpack)(parts)
end

-- The frame templates a client lacks (the rest it has): Classic Era has neither the flat portrait
-- frame nor the large side tab, and the tab system is only in the shared XML of TBC Anniversary and
-- later clients. Forever's spell book is the new one, without Classic Era's skill line tabs.
local MISSING_TEMPLATES = {
    classicEra = { PortraitFrameFlatTemplate = true, LargeSideTabButtonTemplate = true,
        TabSystemTopButtonTemplate = true, TabSystemTemplate = true },
    forever = { SpellBookSkillLineTabTemplate = true },
}

local function hasTemplate(template)
    return not (MISSING_TEMPLATES[state.client] or {})[template]
end

-- The spell book: one line of state.spellBook's slots ({ id, passive, offSpec, flyout, future }),
-- or without it the known spells by ID. A flyout's slots: state.flyouts[id] = { { spellID, known } }.
local function bookSlots()
    if state.spellBook then return state.spellBook end
    local ids = {}
    for id, info in pairs(state.spells) do
        if not info.unknown then ids[#ids + 1] = id end
    end
    table.sort(ids)
    local slots = {}
    for index, id in ipairs(ids) do slots[index] = { id = id } end
    return slots
end

-- The game's aura container (CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")),
-- as Forever's Blizzard_CustomAuraContainer: a unit (SetUnit), enabled or not (SetEnabled), and aura
-- slots by key (AddAuraSlot(key, filter, { candidateFilters, initializeFrame }) returns the slot's
-- button, a Button child of the container, taking the mouse until told otherwise). The button keeps
-- the texture (SetIcon), cooldown (SetDurationCooldown) and font string (SetApplicationCount) handed
-- to it, each its own descendant or an error. The game fills it on its own, in and out of combat and
-- whether or not buff data is secret: an enabled slot on an enabled container shows the first buff on
-- its unit that the filter keeps (PLAYER: the player's own cast) whose spell ID is in
-- candidateFilters.includeSpellIDs (a set), with that buff's icon, cooldown and stacks above one, and
-- hides when there's none. While state.aurasWithheld, the addon may not change the button or what it
-- handed over (DenyTaintedAccessWhenAurasAreSecret), except in initializeFrame: that's an error.
-- state.noAuraContainer: the client can't make one (CreateFrame raises an error).
local auraFilling = false

local function guardSlotRegion(region)
    for key, value in pairs(region) do
        if type(value) == "function" and type(key) == "string"
            and (key:find("^Set") or key:find("^Clear") or key == "Show" or key == "Hide" or key == "EnableMouse") then
            region[key] = function(...)
                if state.aurasWithheld and not auraFilling then
                    error("Aura frames cannot be accessed when auras are secret while tainted", 2)
                end
                return value(...)
            end
        end
    end
end

local function descends(region, owner)
    local node = region and region.parent
    while node do
        if node == owner then return true end
        node = node.parent
    end
    return false
end

local function fillAuraContainer(container)
    local was = auraFilling
    auraFilling = true
    local unit = container.auraUnit
    local buffs = unit == "player" and state.buffs or state.unitBuffs[unit] or {}
    for _, slot in pairs(container.auraSlots) do
        local found
        if container.auraEnabled and slot.enabled and unit and unit ~= "none" then
            local include = slot.candidateFilters and slot.candidateFilters.includeSpellIDs
            for _, buff in ipairs(buffs) do
                local mine = not slot.filter:find("PLAYER") or buff.sourceUnit == "player"
                if mine and (not include or include[buff.spellId]) then
                    found = buff
                    break
                end
            end
        end
        local button = slot.button
        button:SetShown(found ~= nil)
        if found then
            if button.handedIcon then button.handedIcon:SetTexture(found.icon) end
            local cooldown = button.handedCooldown
            if cooldown then
                local duration, expires = found.duration or 0, found.expirationTime or 0
                if duration > 0 and expires > 0 then cooldown:SetCooldown(expires - duration, duration) else cooldown:Clear() end
            end
            if button.handedCount then
                local stacks = found.applications or 0
                button.handedCount:SetText(stacks > 1 and tostring(stacks) or "")
            end
        end
    end
    auraFilling = was
end

local function makeAuraContainer(container)
    container.auraUnit, container.auraEnabled, container.auraSlots = nil, true, {}
    function container:SetUnit(unit)
        assert(type(unit) == "string")
        self.auraUnit = unit
        fillAuraContainer(self)
    end
    function container:GetUnit() return self.auraUnit end
    function container:SetEnabled(enabled)
        self.auraEnabled = enabled
        fillAuraContainer(self)
    end
    function container:IsEnabled() return self.auraEnabled == true end
    function container:HasAuraSlot(key) return self.auraSlots[key] ~= nil end
    local function slotOf(self, key)
        local slot = self.auraSlots[key]
        if not slot then error(("aura slot '%s' was not found with this key."):format(tostring(key)), 3) end
        return slot
    end
    function container:AddAuraSlot(key, filter, options)
        assert(type(key) == "string" and key ~= "", "slotKey must be a non-empty string.")
        assert(type(filter) == "string")
        if self.auraSlots[key] then error(("aura slot '%s' already exists with this key."):format(key), 2) end
        options = options or {}
        local button = newRegion("Button", self)
        button.mouseEnabled = true
        local function hand(field, region, kind)
            if not descends(region, button) or region.kind ~= kind then
                error("bad object in function call (must be a descendant of owner)", 3)
            end
            button[field] = region
        end
        function button:SetIcon(texture) hand("handedIcon", texture, "Texture") end
        function button:SetDurationCooldown(cooldown) hand("handedCooldown", cooldown, "Cooldown") end
        function button:SetApplicationCount(fontString) hand("handedCount", fontString, "FontString") end
        function button:ClearIcon() self.handedIcon = nil end
        function button:ClearDurationCooldown() self.handedCooldown = nil end
        function button:ClearApplicationCount() self.handedCount = nil end
        button:Hide()
        self.auraSlots[key] = { filter = filter, candidateFilters = options.candidateFilters, enabled = true,
            button = button }
        if options.initializeFrame then
            local was = auraFilling
            auraFilling = true
            options.initializeFrame(button)
            auraFilling = was
        end
        -- What the addon makes on the button, and what it hands over, is the button's too.
        guardSlotRegion(button)
        for _, region in ipairs(state.regions) do
            if descends(region, button) then guardSlotRegion(region) end
        end
        fillAuraContainer(self)
        return button
    end
    function container:GetAuraSlotFrame(key) return slotOf(self, key).button end
    function container:IsAuraSlotEnabled(key) return slotOf(self, key).enabled end
    function container:SetAuraSlotEnabled(key, enabled)
        assert(type(enabled) == "boolean", "enabled must be a boolean.")
        slotOf(self, key).enabled = enabled
        fillAuraContainer(self)
    end
    function container:SetAuraSlotFilterString(key, filter)
        slotOf(self, key).filter = filter
        fillAuraContainer(self)
    end
    function container:SetAuraSlotCandidateFilters(key, candidateFilters)
        slotOf(self, key).candidateFilters = candidateFilters
        fillAuraContainer(self)
    end
end

-- The game fills every aura container on a UNIT_AURA for its unit.
local function fillAuraContainers(unit)
    for _, region in ipairs(state.regions) do
        if region.kind == "AuraContainer" and (unit == nil or region.auraUnit == unit) then fillAuraContainer(region) end
    end
end

-- Classic Era's spell book tabs: state.spellTabs ({ numSlots, offSpecID, shouldHide } each, the
-- slots of the book in turn), or one tab with every slot.
local function spellTabs()
    local tabs, offset = {}, 0
    for index, tab in ipairs(state.spellTabs or { { numSlots = #bookSlots() } }) do
        tabs[index] = { offset = offset, numSlots = tab.numSlots, offSpecID = tab.offSpecID or 0,
            shouldHide = tab.shouldHide == true }
        offset = offset + tab.numSlots
    end
    return tabs
end

-- Classic Era's tooltips, which have no data processor (Blizzard_SharedXMLGame loads it for every
-- game type but vanilla): the client builds a tooltip and then runs its scripts, the frame's own
-- handler first and then the hooks. Lines are { left, right } (text: left, as GameTooltip's stub has it); the line font strings are the
-- globals <name>TextLeft<n> and <name>TextRight<n>, and a right one counts once it is shown.
local function makeClassicTooltip(G, name)
    local tooltip = G[name] or {}
    tooltip.lines, tooltip.handlers, tooltip.hookList = {}, {}, {}
    local function fontString(n, side)
        local fs = {}
        function fs:SetText(text)
            local line = tooltip.lines[n]
            if side == "left" then line.left, line.text = text, text return end
            line.rightText = text
            if line.right then line.right = text end
        end
        function fs:GetText()
            local line = tooltip.lines[n]
            if side == "left" then return line.left end
            return line.right
        end
        function fs:SetTextColor(r, g, b) tooltip.lines[n][side .. "Color"] = { r, g, b } end
        function fs:Show() if side == "right" then tooltip.lines[n].right = tooltip.lines[n].rightText end end
        function fs:Hide() if side == "right" then tooltip.lines[n].right = nil end end
        return fs
    end
    local function addLine(left, right)
        local n = #tooltip.lines + 1
        tooltip.lines[n] = { text = left, left = left, right = right, rightText = right }
        G[name .. "TextLeft" .. n] = fontString(n, "left")
        G[name .. "TextRight" .. n] = fontString(n, "right")
    end
    function tooltip:GetName() return name end
    function tooltip:GetOwner() return self.owner end
    function tooltip:NumLines() return #self.lines end
    function tooltip:AddLine(text) addLine(text, nil) end
    function tooltip:AddDoubleLine(left, right) addLine(left, right) end
    function tooltip:Show() self.shown = true self.resized = (self.resized or 0) + 1 end
    function tooltip:GetItem() if self.itemID then return "Item " .. self.itemID, "item:" .. self.itemID end end
    function tooltip:GetSpell() if self.spellID then return "Spell " .. self.spellID, self.spellID end end
    function tooltip:GetUnit() if self.unit then return "Unit", self.unit end end
    function tooltip:HookScript(script, fn)
        self.hookList[script] = self.hookList[script] or {}
        table.insert(self.hookList[script], fn)
    end
    function tooltip:RunScript(script, ...)
        if self.handlers[script] then self.handlers[script](self, ...) end
        for _, fn in ipairs(self.hookList[script] or {}) do fn(self, ...) end
    end
    -- GameTooltip_OnTooltipAddMoney: one line for a price, three for a range.
    tooltip.handlers.OnTooltipAddMoney = function(self, cost, maxCost)
        if not maxCost or maxCost < 1 then
            self:AddLine(G.SELL_PRICE .. ": " .. cost .. "c (game)")
        else
            self:AddLine(G.SELL_PRICE .. ": (game)")
            self:AddLine("    Minimum: " .. cost .. "c")
            self:AddLine("    Maximum: " .. maxCost .. "c")
        end
    end
    G[name] = tooltip
end

-- Builds a Classic Era tooltip (GameTooltip unless options.tooltip names another) the way the client
-- does: it clears it, adds the game's sell price line for an item with a price (that of the stack,
-- options.maxPrice for a range; options.sellPrice false for none) and runs OnTooltipSetItem,
-- OnTooltipSetSpell or OnTooltipSetUnit. what is { item = id }, { spell = id } or { unit = token }.
function Stubs.ShowClassicTooltip(what, options)
    options = options or {}
    local tooltip = _G[options.tooltip or "GameTooltip"]
    tooltip.owner = options.owner
    tooltip.itemID, tooltip.spellID, tooltip.unit = what.item, what.spell, what.unit
    tooltip.lines, tooltip.resized = {}, 0
    tooltip:RunScript("OnTooltipCleared")
    if what.item then
        local price = state.prices[what.item]
        local count = type(options.owner) == "table" and options.owner.count or 1
        if options.sellPrice ~= false and price and price > 0 then
            tooltip:RunScript("OnTooltipAddMoney", price * count, options.maxPrice)
        end
        tooltip:RunScript("OnTooltipSetItem")
    elseif what.spell then
        tooltip:RunScript("OnTooltipSetSpell")
    else
        tooltip:RunScript("OnTooltipSetUnit")
    end
    return tooltip
end

-- Retail's hidden settings as /qol probe measured them (12.1.5 build 70575, 2026-10-28), where they
-- differ from Forever's: the camera distance and what View Distance and Ground Clutter set.
local function makeRetail(G)
    G.GetBuildInfo = function() return "12.1.5", "70575", "Oct 21 2026", 120105 end
    G.WOW_PROJECT_ID = G.WOW_PROJECT_MAINLINE
    G.C_ActionBar.IsHighestSpellRank = nil
    G.DruidComboPointBarFrame = newRegion("Frame")
    G.DruidComboPointBarFrame:Hide()
    state.cvars.cameraDistanceMaxZoomFactor, state.cvarDefaults.cameraDistanceMaxZoomFactor = "1.9", "1.9"
    state.cvarRanges.cameraDistanceMaxZoomFactor = { 1, 2.6 }
    local density = { 16, 16, 16, 40, 64, 80, 80, 128, 128, 256 }
    for step, settings in pairs(state.gameSliders.graphicsGroundClutter) do
        settings.groundEffectDensity = tostring(density[step + 1])
    end
    local view = state.gameSliders.graphicsViewDistance
    view[0].farclip, view[0].horizonClip = "1500", "1500"
    view[1].farclip, view[1].horizonClip = "2000", "2000"
end

-- A frame's pool of item buttons: released ones are hidden, and the last one released comes back first.
local function newItemButtonPool(parent, init)
    local active, free, pool = {}, {}, {}
    function pool:Acquire()
        local button = table.remove(free)
        if not button then
            button = newRegion("ItemButton", parent)
            init(button)
        end
        active[#active + 1] = button
        return button
    end
    function pool:ReleaseAll()
        for _, button in ipairs(active) do
            button:Hide()
            free[#free + 1] = button
        end
        active = {}
    end
    function pool:EnumerateActive()
        local index = 0
        return function()
            index = index + 1
            return active[index]
        end
    end
    return pool
end

-- Takes out what Classic Era (1.15.9) lacks: the tooltip data processor (its tooltips run scripts
-- instead, Stubs.ShowClassicTooltip), the spell book's skill
-- lines, toys, the addon compartment, combined bags, C_Container's sort and junk exclusion, Forever's controller interface, the player
-- frame's art container (Classic Era's frame is the old one, without a second mana bar), the
-- minimap's player coordinates and guild banks. Its UI still names the guild bank calls in dead
-- code; they are gone here, so a call to one fails the spec.
local function makeClassicEra(G)
    G.GetBuildInfo = function() return "1.15.9", "70576", "Oct 21 2026", 11509 end
    G.WOW_PROJECT_ID = G.WOW_PROJECT_CLASSIC
    G.PersonalResourceDisplayFrame = nil
    G.C_Container.GetContainerItemEquipmentSetInfo = nil
    G.C_Container.GetBackpackSellJunkDisabled = nil
    -- Its hidden settings as /qol probe measured them (1.15.9 build 70576, 2026-10-30): the game
    -- defaults and ranges, Ground Clutter's steps, and no View Distance slider. Each starts at its
    -- game default.
    local cvars, defaults = state.cvars, state.cvarDefaults
    for cvar, value in pairs({ groundEffectDist = "70", groundEffectDensity = "16", weatherDensity = "3",
        farclip = "2112", horizonStart = "777", horizonClip = "1600", lodObjectFadeScale = "100",
        lodObjectCullSize = "15", cameraDistanceMaxZoomFactor = "1" }) do
        cvars[cvar], defaults[cvar] = value, value
    end
    state.cvarRanges.groundEffectDist = { 70, 500 }
    cvars.graphicsViewDistance, state.cvarRanges.graphicsViewDistance = nil, nil
    state.gameSliders.graphicsViewDistance = nil
    local clutter = { 70, 70, 70, 110, 160, 185, 200, 260, 300, 320 }
    local density = { 16, 32, 48, 48, 64, 80, 80, 128, 128, 256 }
    for step, settings in pairs(state.gameSliders.graphicsGroundClutter) do
        settings.groundEffectDist = tostring(clutter[step + 1])
        settings.groundEffectDensity = tostring(density[step + 1])
    end
    G.TooltipDataProcessor = nil
    G.SELL_PRICE = "Sell Price"
    for _, name in ipairs({ "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2" }) do
        makeClassicTooltip(G, name)
    end
    -- Its spell book panel's four pieces (FileDataIDs of 1.15.9.70576).
    for piece, id in pairs({ TopLeft = 136839, TopRight = 136840, BotLeft = 136836, BotRight = 136837 }) do
        state.files["Interface\\Spellbook\\UI-SpellbookPanel-" .. piece] = id
    end
    G.C_SpellBook.GetNumSpellBookSkillLines = nil
    G.C_SpellBook.GetSpellBookSkillLineInfo = nil
    G.C_SpellBook.GetSpellBookItemInfo = nil
    G.C_ActionBar.IsHighestSpellRank = nil
    G.C_ToyBox, G.PlayerHasToy = nil, nil
    G.AddonCompartmentFrame = nil
    G.ContainerFrameCombinedBags, G.ContainerFrameContainer, G.BankPanel = nil, nil, nil
    G.EquipmentManager_GetLocationData = nil
    G.C_Container.SortBags = nil
    G.C_InputInterfaceStyle, G.GamepadMode, G.BuffFrameTooltip = nil, nil, nil
    -- false, not nil: a stub frame answers any other capitalized field with a no-op method. The
    -- player frame's raw table, as the addon may not write the frame.
    state.playerFrame.PlayerFrameContainer = false
    G.MinimapCluster.MinimapContainer.PlayerCoords = false
    -- Only its arena frames lock their health bars' color.
    for _, raw in pairs(state.healthBars) do raw.lockColor = nil end
    -- Its chat's social button is FriendsMicroButton (FloatingChatFrame.xml), no Quick Join, and the
    -- player's portrait hit text is PlayerHitIndicator, straight on the old player frame.
    G.QuickJoinToastButton = nil
    G.FriendsMicroButton = newRegion("Button", G.ChatFrame1ButtonFrame)
    state.playerFrame.PlayerFrameContent = false
    G.PlayerHitIndicator = G.PlayerFrame:CreateFontString()
    G.PlayerHitIndicator:Hide()
    -- Its quest greeting: no GetActiveQuestID, and GetAvailableQuestInfo stops before the quest ID
    -- (isTrivial, isDaily, isRepeatable, isLegendary), so a quest there is known by its title.
    -- QUEST_ACCEPTED carries the quest log index before the quest ID.
    G.GetActiveQuestID = nil
    G.GetAvailableQuestInfo = function() return false, false, false, false end
    G.GetAvailableTitle = function(i) return state.quest.greetingAvailable[i].title end
    G.C_QuestLog = { GetQuestInfo = function(questID) return state.quest.titles[questID] end }
    -- Its minimap (Blizzard_Minimap/Classic): the round border is MinimapBorder, with no compass
    -- underlay; the tracking button (MiniMapTracking) and the time of day icon (GameTimeFrame, as
    -- there is no calendar) sit on MinimapBackdrop, not on the cluster.
    local cluster = G.MinimapCluster
    cluster.Tracking, cluster.DielFrame, cluster.IndicatorFrame = false, false, false
    G.ToggleCalendar = nil
    G.Minimap:SetSize(140, 140)
    G.MinimapBackdrop = newRegion("Frame", G.Minimap)
    G.MinimapBackdrop:SetSize(192, 192)
    G.MinimapBorder = newRegion("Texture", G.MinimapBackdrop)
    G.MinimapCompassTextureUnderlay = nil
    G.MiniMapTracking = newRegion("Frame", G.MinimapBackdrop)
    G.MiniMapTracking:SetSize(33, 33)
    G.MiniMapTracking:SetPoint("TOPLEFT", G.MinimapBackdrop, "TOPLEFT", 3, -50)
    G.MiniMapTracking:Hide() -- the game shows it while something is tracked
    G.GameTimeFrame = newRegion("Frame", G.MinimapBackdrop)
    G.GameTimeFrame:SetSize(50, 50)
    G.GameTimeFrame:SetPoint("TOPRIGHT", G.MinimapBackdrop, "TOPRIGHT", -4, -23)
    G.MiniMapMailFrame = newRegion("Frame", G.Minimap)
    G.MiniMapMailFrame:SetSize(33, 33)
    G.MiniMapMailFrame:SetPoint("TOPRIGHT", G.Minimap, "TOPRIGHT", 24, -37)
    G.MiniMapMailFrame:EnableMouse(true)
    G.MiniMapMailFrame:Hide()
    G.GuildBankFrame_LoadUI, G.CanGuildBankRepair = nil, nil
    G.GetGuildBankWithdrawMoney, G.GetGuildBankMoney = nil, nil
    -- Its own circle mask atlas instead of Forever's.
    state.atlases.CircleMask, state.atlases.CircleMaskScalable = nil, { width = 64, height = 64 }
    -- No boat icon on the map's atlas (flightmasterferry); the garrison's ship icons are there.
    state.atlases.flightmasterferry = nil
    state.atlases["Ships_CargoShip-Map"] = { width = 94, height = 94 }
    -- Its world: no Zephras Isle, and Stormwind's and the Eastern Plaguelands' maps cover other
    -- parts of the Eastern Kingdoms than Forever's (left, right, top, bottom there).
    local getMapInfo, getMapRect = G.C_Map.GetMapInfo, G.C_Map.GetMapRectOnMap
    local rects = { ["1453>1415"] = { 0.38, 0.46, 0.66, 0.74 }, ["1423>1415"] = { 0.53, 0.67, 0.18, 0.33 } }
    G.C_Map.GetMapInfo = function(mapID)
        if mapID == 2521 then return nil end
        return getMapInfo(mapID)
    end
    G.C_Map.GetMapRectOnMap = function(mapID, topMapID)
        local rect = rects[mapID .. ">" .. topMapID]
        if not rect then return getMapRect(mapID, topMapID) end
        return rect[1], rect[2], rect[3], rect[4]
    end
    -- What it has instead of the skill lines: the spell book's tabs, read by slot.
    G.BOOKTYPE_SPELL = "spell"
    G.GetNumSpellTabs = function() return #spellTabs() end
    G.GetSpellTabInfo = function(index)
        local tab = spellTabs()[index]
        if not tab then return nil end
        return "Tab " .. index, 136243, tab.offset, tab.numSlots, false, tab.offSpecID, tab.shouldHide, 0
    end
    G.GetSpellBookItemInfo = function(slot, bookType)
        assert(bookType == "spell", "the player's spell book")
        local s = bookSlots()[slot]
        if not s then return nil end
        return s.future and "FUTURESPELL" or "SPELL", s.id
    end
    G.IsPassiveSpell = function(slot, bookType)
        assert(bookType == "spell", "the player's spell book")
        local s = bookSlots()[slot]
        return s ~= nil and s.passive == true
    end
end

local function install()
    local G = _G
    G.issecretvalue = function(value) return value == Stubs.SECRET end
    G.strsplit = split
    G.strtrim = function(text) return (text:gsub("^%s+", ""):gsub("%s+$", "")) end
    G.unpack = G.unpack or table.unpack
    G.GetLocale = function() return state.locale end
    -- version, build, date, interface
    G.GetBuildInfo = function() return "1.60.1", "70630", "Oct 21 2026", 16001 end
    -- Forever's project (Blizzard_ProjectConstants); Classic Era's is WOW_PROJECT_CLASSIC.
    G.WOW_PROJECT_MAINLINE, G.WOW_PROJECT_CLASSIC, G.WOW_PROJECT_CAMELOT = 1, 2, 18
    G.WOW_PROJECT_ID = G.WOW_PROJECT_CAMELOT
    G.date = os.date
    G.GetMoneyString = function(copper) return tostring(copper) .. "c" end
    G.NORMAL_FONT_COLOR = { r = 1, g = 0.82, b = 0 }
    G.NUM_BAG_SLOTS = 4
    G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
    G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) state.messages[#state.messages + 1] = text end }

    G.C_XMLUtil = { GetTemplateInfo = function(template)
        if hasTemplate(template) then return { type = "Frame", width = 0, height = 0, keyValues = {} } end
    end }
    -- The panel templates' tab functions: a tab as wide as its text (7 a letter), its sides and the
    -- padding (24 without one); a selected tab is disabled.
    G.PanelTemplates_TabResize = function(tab, padding)
        tab:SetWidth(#(tab:GetText() or "") * 7 + (padding or 24) + 32)
    end
    G.PanelTemplates_SelectTab = function(tab) tab:SetEnabled(false) end
    G.PanelTemplates_DeselectTab = function(tab) tab:SetEnabled(true) end
    G.CreateFrame = function(kind, name, parent, template)
        -- As the client: a template it doesn't have, alone or in a list, is an error.
        for each in tostring(template or ""):gmatch("[^,%s]+") do
            if not hasTemplate(each) then error("CreateFrame(): Couldn't find inherited node \"" .. each .. "\"", 2) end
        end
        if kind == "AuraContainer" and state.noAuraContainer then
            error("CreateFrame: Unknown frame type 'AuraContainer'", 2)
        end
        local frame = newRegion(kind or "Frame", parent, template)
        if name then
            G[name], frame.name = frame, name
            state.taint[name] = state.taint[name] or "QoL"
        end
        if kind == "AuraContainer" then makeAuraContainer(frame) end
        if template == "MinimalSliderWithSteppersTemplate" then Stubs.BuildSlider(frame) end
        if template == "ColorSwatchTemplate" then
            function frame:SetColorRGB(r, g, b) self.color = { r, g, b } end
        end
        if template and (template:find("SecureActionButtonTemplate") or template:find("SecureHandler")) then
            makeSecure(frame)
        end
        -- The game's key binding button: SetSelected lights it while it waits for a key.
        if template == "KeyBindingFrameBindingButtonTemplate" then
            function frame:SetSelected(selected) self.selected = selected end
        end
        -- The game's portrait frames: the close button, and the title (in titleText).
        if template == "PortraitFrameTemplate" or template == "PortraitFrameFlatTemplate" then
            frame.CloseButton = newRegion("Button", frame)
            function frame:SetTitle(title) self.titleText = title end
        end
        -- A tab of the game's tab system (TabSystemButtonMixin): Init names it, a selected tab is
        -- disabled, and a click calls SetTab on its parent, the tab system. Init sizes it as
        -- UpdateTabWidth does: the text held to the width it measures, the tab its sides and 20, or
        -- 10 wider than a longer text.
        if template == "TabSystemTopButtonTemplate" then
            function frame:Init(tabID, text)
                self.tabID, self.text = tabID, text
                self.Text = newRegion("FontString", self)
                self.Text:SetFontObject("GameFontNormalSmall")
                self.Text:SetText(text)
                local textWidth = self.Text:GetStringWidth()
                self.Text:SetWidth(textWidth)
                self:SetWidth(math.max(92, textWidth + 10))
                self:SetTabSelected(false)
            end
            function frame:SetTabSelected(selected)
                self.isSelected = selected
                self:SetEnabled(not selected)
            end
            frame:SetScript("OnClick", function(self)
                local system, was = self:GetParent(), self.isSelected
                system:SetTab(self.tabID, true)
                if not was and self.isSelected then system:PlayTabSelectSound() end
            end)
        end
        -- A top tab of the panel templates (Classic Era's TabButtonTemplate): PanelTemplates_SelectTab
        -- disables it, PanelTemplates_DeselectTab enables it again.
        if template == "PanelTopTabButtonTemplate" then
            frame.Text = frame:CreateFontString()
            frame:SetSize(115, 32)
        end
        -- A side tab (SidePanelTabButtonMixin): its icon, SetChecked showing the selected art, a mouse
        -- up calling the handler SetCustomOnMouseUpHandler gave, and tooltipText on hover.
        if template == "LargeSideTabButtonTemplate" then
            frame.Icon = newRegion("Texture", frame)
            frame.SelectedTexture = newRegion("Texture", frame)
            function frame:SetChecked(checked) self.SelectedTexture:SetShown(checked) end
            function frame:SetCustomOnMouseUpHandler(handler) self.customMouseUpHandler = handler end
            frame:SetScript("OnMouseUp", function(self, button, upInside)
                if self.customMouseUpHandler then self.customMouseUpHandler(self, button, upInside) end
            end)
            frame:SetScript("OnEnter", function(self)
                if not self.tooltipText then return end
                G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                G.GameTooltip:SetText(self.tooltipText)
                G.GameTooltip:Show()
            end)
            frame:SetScript("OnLeave", function() G.GameTooltip:Hide() end)
        end
        -- Classic Era's spell book side tab (a CheckButton): its empty NormalTexture, the template's
        -- OnClick for the spell book's own tabs, and self.tooltip on hover.
        if template == "SpellBookSkillLineTabTemplate" then
            -- The empty element may make no texture before a file is set, as the spell book does.
            function frame:SetNormalTexture(file)
                self.normalTexture = self.normalTexture or newRegion("Texture", self)
                self.normalTexture:SetTexture(file)
            end
            function frame:GetNormalTexture() return self.normalTexture end
            frame:SetScript("OnClick", function(self) G.SpellBookSkillLineTab_OnClick(self) end)
            frame:SetScript("OnEnter", function(self)
                G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                G.GameTooltip:SetText(self.tooltip)
            end)
            frame:SetScript("OnLeave", function() G.GameTooltip:Hide() end)
            frame:Hide()
        end
        if kind == "EditBox" then Stubs.MakeEditBox(frame) end
        -- The template's Tab, as Forever's EditBox_OnTabPressed: the previous box with Shift, else the next.
        if template == "InputBoxTemplate" then
            frame:SetScript("OnTabPressed", function(self)
                if self.previousEditBox and G.IsShiftKeyDown() then
                    self.previousEditBox:SetFocus()
                elseif self.nextEditBox then
                    self.nextEditBox:SetFocus()
                end
            end)
        end
        if kind == "StatusBar" then
            function frame:SetStatusBarTexture(texture) self.statusBarTexture = texture end
            -- rangeSets counts the SetMinMaxValues calls.
            function frame:SetMinMaxValues(minValue, maxValue)
                self.minValue, self.maxValue = minValue, maxValue
                self.rangeSets = (self.rangeSets or 0) + 1
            end
            function frame:GetMinMaxValues() return self.minValue or 0, self.maxValue or 1 end
            function frame:SetValue(value) self.value = value end
            function frame:GetValue() return self.value or 0 end
        end
        if kind == "ScrollFrame" then Stubs.MakeScrollFrame(frame) end
        if kind == "Cooldown" then
            function frame:SetCooldownFromDurationObject(duration) self.duration = duration end
            function frame:SetCooldown(start, duration) self.duration = { start = start, seconds = duration } end
            function frame:Clear() self.duration = nil end
            function frame:SetHideCountdownNumbers(hide) self.hideCountdownNumbers = hide == true end
            -- The countdown numbers' font string, in the game's font for them.
            function frame:GetCountdownFontString()
                if not self.countdownText then
                    self.countdownText = newRegion("FontString", self)
                    self.countdownText:SetFont("Fonts\\ARIALN.TTF", 18, "OUTLINE")
                end
                return self.countdownText
            end
        end
        return frame
    end
    -- The game's color picker: SetupColorPickerAndShow keeps the info; Stubs.PickColor picks a color.
    G.ColorPickerFrame = newRegion("Frame", nil)
    G.ColorPickerFrame:Hide()
    function G.ColorPickerFrame:SetupColorPickerAndShow(info)
        self.info, self.picked = info, { info.r, info.g, info.b }
        self:Show()
    end
    function G.ColorPickerFrame:GetColorRGB() return self.picked[1], self.picked[2], self.picked[3] end
    function G.ColorPickerFrame:GetPreviousValues() return self.info.r, self.info.g, self.info.b end
    G.UIParent = newRegion("Frame", nil)
    G.UIParent.center = { 960, 540 }
    G.WorldFrame = newRegion("Frame", nil)
    G.WorldFrame.protected = true
    G.WorldFrame:SetAllPoints(nil)
    G.GetPhysicalScreenSize = function() return state.screenWidth, state.screenHeight end
    G.GetFramerate = function() return state.framerate end
    G.GetNetStats = function() return 0, 0, state.latencyHome, state.latencyWorld end
    -- Cutscenes: shown while an in-engine cinematic or a movie plays.
    G.CinematicFrame = newRegion("Frame", nil)
    G.CinematicFrame:Hide()
    G.MovieFrame = newRegion("Frame", nil)
    G.MovieFrame:Hide()

    G.InCombatLockdown = function() return state.combat end
    G.ReloadUI = function() state.reloads = state.reloads + 1 end
    -- Errors handed to the game's error handler, in order.
    G.geterrorhandler = function() return function(err) state.errors[#state.errors + 1] = err end end
    -- Other addons that are loaded (state.loadedAddons, by folder), and our TOC's version
    -- (Stubs.LoadAddon({ version = ... }), else none, as in an unpackaged checkout).
    -- Other addons' TOC titles: state.addonTitles, by folder.
    G.C_AddOns = {
        IsAddOnLoaded = function(name) return state.loadedAddons[name] == true end,
        GetAddOnMetadata = function(addon, field)
            if field == "Version" then return state.version end
            if field == "Title" then return state.addonTitles[addon] end
            return nil
        end,
    }
    -- Whether a global was set by the game's own code, and else the addon that set it: state.taint,
    -- by name ("QoL" for the frames CreateFrame names; Stubs.NewOwnAddonButton's addon for its button).
    G.issecurevariable = function(tableOrName, name)
        local where = name ~= nil and tableOrName or G
        name = name ~= nil and name or tableOrName
        if where ~= G then return true, nil end
        local taint = state.taint[name]
        return taint == nil, taint
    end
    -- C_Timer.After(0) runs on the next RunTimers; a real delay waits for AdvanceTime.
    G.C_Timer = {
        After = function(seconds, fn)
            local queue = seconds > 0 and state.delayed or state.timers
            queue[#queue + 1] = fn
        end,
        -- Each AdvanceTime runs it once, until it is cancelled.
        NewTicker = function(_, fn)
            local ticker = { cancelled = false }
            function ticker.Cancel(self) self.cancelled = true end
            function ticker.IsCancelled(self) return self.cancelled end
            local function tick()
                if ticker.cancelled then return end
                fn(ticker)
                if not ticker.cancelled then state.delayed[#state.delayed + 1] = tick end
            end
            state.delayed[#state.delayed + 1] = tick
            return ticker
        end,
    }
    -- The interface style: Stubs.SetControllerUI switches to the controller interface.
    G.C_InputInterfaceStyle = { GetCurrentStyle = function() return state.interfaceStyle end }
    -- Forever's manager of the windows that have the controller: Stubs.SetControllerWindow sets the
    -- one it has, and a window of an addon's joins with FrameShown and leaves with FrameHidden, which
    -- the game refuses in combat.
    local manager = { GetActiveFrame = function() return state.controllerWindow end }
    function manager:FrameShown(frame)
        if state.combat then error("FrameShown refused to an addon in combat") end
        state.controllerWindow = frame
    end
    function manager:FrameHidden(frame)
        if state.combat then error("FrameHidden refused to an addon in combat") end
        if state.controllerWindow == frame then state.controllerWindow = nil end
    end
    G.GamepadMode = { FrameControlsManager = manager }
    G.C_EventUtils = { IsEventValid = function(event) return not state.unknownEvents[event] end }
    G.EventRegistry = {
        RegisterCallback = function(_, event, fn, owner)
            state.registry[event] = state.registry[event] or {}
            table.insert(state.registry[event], { fn = fn, owner = owner })
        end,
        UnregisterCallback = function(_, event, owner)
            local callbacks = state.registry[event] or {}
            for index = #callbacks, 1, -1 do
                if callbacks[index].owner == owner then table.remove(callbacks, index) end
            end
        end,
    }

    G.Enum = {
        AddOnRestrictionType = { Combat = 0, Encounter = 1 },
        AddOnRestrictionState = { Inactive = 0, Activating = 1, Active = 2 },
        ItemQuality = { Poor = 0, Common = 1 },
        BagSlotFlags = { ExcludeJunkSell = 64 },
        TooltipDataType = { Item = 0, Spell = 1, Unit = 2, Currency = 5, UnitAura = 7, Achievement = 12, Toy = 19,
            Quest = 23 },
        TooltipDataLineType = { SellPrice = 11 },
        InputDeviceInterfaceType = { Mkb = 0, Gamepad = 1 },
        PowerType = { Mana = 0, Rage = 1, Focus = 2, Energy = 3 },
        BagIndex = { Backpack = 0 },
        AuctionHouseNotification = { BidPlaced = 0, AuctionRemoved = 1, AuctionWon = 2, AuctionOutbid = 3,
            AuctionSold = 4, AuctionExpired = 5 },
    }
    G.TooltipDataProcessor = {
        AddTooltipPreCall = function(tooltipType, fn)
            state.preCalls[tooltipType] = state.preCalls[tooltipType] or {}
            table.insert(state.preCalls[tooltipType], fn)
        end,
        AddTooltipPostCall = function(tooltipType, fn)
            state.postCalls[tooltipType] = state.postCalls[tooltipType] or {}
            table.insert(state.postCalls[tooltipType], fn)
        end,
        AddLinePreCall = function(lineType, fn)
            state.linePreCalls[lineType] = state.linePreCalls[lineType] or {}
            table.insert(state.linePreCalls[lineType], fn)
        end,
    }

    --- Bags and items
    -- The server answers the sales asked for in one go together, on the next RunTimers: it empties the
    -- slots, at most state.sellLimit of them (nil: no limit; the rest stay), never an unsellable item's,
    -- and then says that the bags changed, if any did.
    local function answerSales()
        local asked, sold = state.salesAsked, 0
        state.salesAsked = nil
        for _, place in ipairs(asked) do
            local bag = state.bags[place.bag]
            if bag[place.slot] == place.item and not place.item.unsellable and sold < (state.sellLimit or math.huge) then
                bag[place.slot] = nil
                sold = sold + 1
            end
        end
        if sold > 0 then Stubs.Fire("BAG_UPDATE_DELAYED") end
    end
    local function requestSale(bag, slot)
        local item = state.bags[bag] and state.bags[bag][slot]
        if not item then return end
        if not state.salesAsked then
            state.salesAsked = {}
            state.timers[#state.timers + 1] = answerSales
        end
        table.insert(state.salesAsked, { bag = bag, slot = slot, item = item })
    end
    G.C_Container = {
        GetContainerNumSlots = function(bag) return state.bags[bag] and state.bags[bag].size or 0 end,
        GetContainerItemInfo = function(bag, slot) return state.bags[bag] and state.bags[bag][slot] end,
        GetContainerItemEquipmentSetInfo = function(bag, slot)
            local item = state.bags[bag] and state.bags[bag][slot]
            return item and item.inSet or false, ""
        end,
        -- At an open merchant: sells the slot's item (requestSale).
        UseContainerItem = function(bag, slot)
            table.insert(state.used, bag .. ":" .. slot)
            requestSale(bag, slot)
        end,
        -- The "sell junk" line of a bag's menu, unticked (state.excludedBags[bag], Stubs.ExcludeBag).
        GetBackpackSellJunkDisabled = function() return state.excludedBags[0] or false end,
        GetBagSlotFlag = function(bag, flag)
            return flag == G.Enum.BagSlotFlags.ExcludeJunkSell and state.excludedBags[bag] or false
        end,
        SortBags = function() state.sorts = state.sorts + 1 end,
        -- Puts the slot's item on the cursor (state.cursorInfo), as a drag from the bags does.
        PickupContainerItem = function(bag, slot)
            local item = state.bags[bag] and state.bags[bag][slot]
            if item then state.cursorInfo = { "item", item.itemID, "item:" .. item.itemID } end
        end,
    }
    -- An item's info: its quality and sell price as Stubs.SetBags set them (nothing without a price,
    -- or while Stubs.UnloadItem has it), its name and texture from state.items where it has them.
    G.C_Item = {
        RequestLoadItemDataByID = function(itemID) table.insert(state.itemRequests, itemID) end,
        GetItemInfo = function(itemID)
            local price = state.prices[itemID]
            if price == nil or state.unloadedItems[itemID] then return nil end
            local info = state.items[itemID] or {}
            return info.name or ("Item " .. itemID), nil, state.qualities[itemID] or 0, 1, 1, "Junk", "Junk", 1, "",
                info.texture or 0, price
        end,
    }

    --- Merchant
    G.C_MerchantFrame = {
        IsSellAllJunkEnabled = function() return state.sellAllEnabled end,
        -- Every grey item, also one in an equipment set, but for those in excluded bags.
        SellAllJunkItems = function()
            state.soldAll = state.soldAll + 1
            for bag = 0, 5 do
                for slot = 1, state.excludedBags[bag] and 0 or G.C_Container.GetContainerNumSlots(bag) do
                    local item = state.bags[bag][slot]
                    if item and item.quality == 0 and not item.hasNoValue then requestSale(bag, slot) end
                end
            end
        end,
    }
    G.CanMerchantRepair = function() return state.canRepair end
    G.GetRepairAllCost = function() return state.repairCost, state.repairCost > 0 end
    G.RepairAllItems = function(guild) table.insert(state.repairs, guild and "guild" or "own") end
    G.GetMoney = function() return state.money end
    G.IsInGuild = function() return state.inGuild end
    G.CanGuildBankRepair = function() return state.guildCanRepair end
    G.GetGuildBankWithdrawMoney = function() return state.guildLimit end
    G.GetGuildBankMoney = function() return state.guildMoney end
    -- The guild bank's loader, which Blizzard_GuildBankUI's bootstrap defines at startup.
    G.GuildBankFrame_LoadUI = function() end

    --- Loot: the loot window's slots, and the slots taken, in order. The game takes a slot later, so
    -- the window keeps its slots.
    G.GetNumLootItems = function() return state.lootSlots end
    G.LootSlot = function(slot) table.insert(state.looted, slot) end
    --- Sound files: each one played, { file, channel }, in order.
    G.PlaySoundFile = function(file, channel)
        table.insert(state.soundFiles, { file, channel })
        return true, #state.soundFiles
    end
    G.ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s."
    -- The clock: Stubs.Wait moves it on.
    G.GetTime = function() return state.now end

    --- Frames the addon hides
    G.MicroMenuContainer = newRegion("Frame", G.UIParent)
    G.BagsBar = newRegion("Frame", G.UIParent)
    -- The raid manager, the tab at the screen's edge in a group, and the group frames' container:
    -- on Forever both are UIParent's, the container not the manager's.
    G.CompactRaidFrameManager = newRegion("Frame", G.UIParent)
    G.CompactRaidFrameContainer = newRegion("Frame", G.UIParent)
    G.QuickJoinToastButton = newRegion("Frame", G.UIParent)
    -- Edit Mode, closed, with no frames yet (Stubs.NewEditModeFrame adds them).
    G.EditModeManagerFrame = newRegion("Frame", G.UIParent)
    G.EditModeManagerFrame:Hide()
    G.EditModeManagerFrame.registeredSystemFrames = {}
    --- The bags, opened as Blizzard's ContainerFrame.lua opens them. The player's ToggleAllBags and ToggleBag
    -- use its local functions; the game's windows and spells call the global OpenAllBags, or
    -- OpenAllBagsMatchingContext for the bags holding an item that fits. Every bag frame tells EventRegistry
    -- it opened from its OnShow, the combined bag too. Stubs.SetSeparateBags turns the combined bag off;
    -- the keyring (-1) and the bank bags (6 and up) always have a frame of their own. state.sorts counts
    -- C_Container.SortBags. A bag frame's Items are its slots' buttons, taken from a pool of its own each
    -- time the frame is generated, so a button can come back for another slot.
    local function newBagFrame()
        local frame = newRegion("Frame", G.UIParent)
        frame:Hide()
        frame.Items, frame.itemButtonPool = {}, newItemButtonPool(frame, function(button)
            function button:GetBagID() return self.bagID end
            function button:GetID() return self.slotID end
        end)
        table.insert(G.ContainerFrameContainer.ContainerFrames, frame)
        function frame:GetID() return self.bagID end
        frame.scripts.OnShow = function(self) Stubs.TriggerRegistry("ContainerFrame.OpenBag", self) end
        return frame
    end
    local function bagFrame(bagID)
        if state.combinedBags and bagID >= 0 and bagID <= 4 then return G.ContainerFrameCombinedBags end
        state.bagFrames[bagID] = state.bagFrames[bagID] or newBagFrame()
        return state.bagFrames[bagID]
    end
    -- Sets the frame's ID and its buttons before it shows it; the combined bag's ID is the backpack's, and
    -- it has the last bag's last slot first.
    G.ContainerFrame_GenerateFrame = function(frame, _, bagID)
        frame.bagID = bagID
        frame.itemButtonPool:ReleaseAll()
        frame.Items = {}
        for bag = frame == G.ContainerFrameCombinedBags and 4 or bagID, bagID, -1 do
            for slot = G.C_Container.GetContainerNumSlots(bag), 1, -1 do
                local button = frame.itemButtonPool:Acquire()
                button.bagID, button.slotID = bag, slot
                table.insert(frame.Items, button)
                button:Show()
            end
        end
        frame:Show()
    end
    local function openBag(bagID)
        local frame = bagFrame(bagID)
        if not frame:IsShown() then
            G.ContainerFrame_GenerateFrame(frame, 0, frame == G.ContainerFrameCombinedBags and 0 or bagID)
        end
    end
    local function openAll()
        for bagID = 0, state.combinedBags and 0 or 4 do openBag(bagID) end
    end
    -- Hides every bag open; returns how many were.
    local function closeAll()
        local closed = 0
        local function close(frame)
            if frame:IsShown() then
                frame:Hide()
                closed = closed + 1
            end
        end
        close(G.ContainerFrameCombinedBags)
        for _, frame in pairs(state.bagFrames) do close(frame) end
        return closed
    end
    local function anyBagOpen()
        if G.ContainerFrameCombinedBags:IsShown() then return true end
        for _, frame in pairs(state.bagFrames) do
            if frame:IsShown() then return true end
        end
        return false
    end
    G.NUM_TOTAL_BAG_FRAMES = 5
    G.ContainerFrameContainer = newRegion("Frame", G.UIParent)
    G.ContainerFrameContainer.ContainerFrames = {}
    G.ContainerFrameCombinedBags = newBagFrame()
    -- Not one of the container's frames.
    G.ContainerFrameContainer.ContainerFrames = {}
    --- The bank, closed: Stubs.OpenBank, Stubs.CloseBank and Stubs.TurnBankPage. state.bankPages lists each
    -- page's slots ({ bag, slot }), its buttons come from one pool. Forever announces a page through
    -- EventRegistry, retail (state.retailBank) through the panel's own callbacks.
    G.BankFrame = newRegion("Frame", G.UIParent)
    G.BankFrame:Hide()
    G.BankPanel = newRegion("Frame", G.BankFrame)
    G.BankFrame.BankPanel = G.BankPanel
    function G.BankPanel:RegisterCallback(event, fn, owner) G.EventRegistry:RegisterCallback("panel:" .. event, fn, owner) end
    function G.BankPanel:UnregisterCallback(event, owner) G.EventRegistry:UnregisterCallback("panel:" .. event, owner) end
    G.BankPanel.itemButtonPool = newItemButtonPool(G.BankPanel, function(button)
        function button:GetBankTabID() return self.bankTabID end
        function button:GetContainerSlotID() return self.containerSlotID end
    end)
    --- Equipment sets: state.equipmentSets[id] = { name, icon, locations = { [inventory slot] = location } },
    -- in the game's packed locations: Stubs.BagLocation, Stubs.BankLocation and Stubs.WornLocation.
    G.C_EquipmentSet = {
        GetEquipmentSetIDs = function()
            local ids = {}
            for id in pairs(state.equipmentSets) do ids[#ids + 1] = id end
            return ids
        end,
        GetEquipmentSetInfo = function(id)
            local set = state.equipmentSets[id]
            return set and set.name, set and set.icon, id, false
        end,
        GetItemLocations = function(id) return state.equipmentSets[id] and state.equipmentSets[id].locations end,
    }
    G.EquipmentManager_GetLocationData = function(location)
        local data = {}
        if location < 0 then return data end
        local function has(flag) return math.floor(location / flag) % 2 == 1 end
        data.isPlayer, data.isBags, data.isBank = has(0x100000), has(0x200000), has(0x400000)
        data.slot = location % 0x100
        if data.isBags then
            data.bag = math.floor(location % 0x100000 / 0x100)
            if data.isBank then data.bag = data.bag + G.NUM_TOTAL_EQUIPPED_BAG_SLOTS end
        end
        return data
    end
    G.ToggleAllBags = function()
        if closeAll() < (state.combinedBags and 1 or 5) then openAll() end
    end
    G.ToggleBag = function(bagID)
        local frame = bagFrame(bagID)
        if frame:IsShown() then frame:Hide() else openBag(bagID) end
    end
    -- Does nothing with a bag open already.
    G.OpenAllBags = function()
        if not anyBagOpen() then openAll() end
    end
    G.OpenAllBagsMatchingContext = function() openBag(0) end
    -- The mail frame, closed, with its Send Mail tab (hidden while the Inbox tab shows) and that tab's
    -- To and Subject boxes.
    G.MailFrame = newRegion("Frame", G.UIParent)
    G.MailFrame:Hide()
    G.SendMailFrame = newRegion("Frame", G.MailFrame)
    G.SendMailFrame:Hide()
    G.SendMailNameEditBox = Stubs.MakeEditBox(newRegion("EditBox", G.SendMailFrame))
    G.SendMailSubjectEditBox = Stubs.MakeEditBox(newRegion("EditBox", G.SendMailFrame))
    -- Chat: the combat log window and its tab, and the buttons next to ChatFrame1.
    G.ChatFrame2 = newRegion("Frame", G.UIParent)
    G.ChatFrame2Tab = newRegion("Button", G.UIParent)
    G.ChatFrame1ButtonFrame = newRegion("Frame", G.UIParent)
    G.ChatFrameMenuButton = newRegion("Button", G.ChatFrame1ButtonFrame)
    G.ChatFrameChannelButton = newRegion("Button", G.ChatFrame1ButtonFrame)
    G.ChatFrameToggleVoiceDeafenButton = newRegion("Button", G.UIParent)
    G.ChatFrameToggleVoiceMuteButton = newRegion("Button", G.UIParent)
    G.TextToSpeechButtonFrame = newRegion("Frame", G.UIParent)
    -- The tooltip the controller interface shows for new buffs.
    G.BuffFrameTooltip = makeTooltip(newRegion("GameTooltip", G.UIParent))
    G.BuffFrameTooltip:Hide()

    --- The minimap as Forever builds it: the cluster with its header bar and zone text button, the
    -- container with the map, the round frame and the coordinates under the map. Since 1.60.1 the
    -- header bar is the zone text button's own two textures (a spec removes BorderTop for that).
    G.MinimapCluster = newRegion("Frame", G.UIParent)
    local cluster = G.MinimapCluster
    cluster.BorderTop = newRegion("Frame", cluster)
    cluster.BorderTop:SetPoint("TOP", cluster, "TOP", 15, -4)
    cluster.ZoneTextButton = newRegion("Button", cluster)
    cluster.ZoneTextButton.StateTexture = newRegion("Texture", cluster.ZoneTextButton)
    cluster.ZoneTextButton.AddTexture = newRegion("Texture", cluster.ZoneTextButton)
    cluster.ZoneTextButton.AddTexture:Hide()
    cluster.ZoneTextButton:SetSize(135, 12)
    cluster.ZoneTextButton:SetPoint("LEFT", cluster.BorderTop, "LEFT", 4, 0)
    G.MinimapZoneText = newRegion("FontString", cluster.ZoneTextButton)
    G.MinimapZoneText:SetFontObject("GameFontNormal")
    G.MinimapZoneText:SetSize(130, 12)
    G.MinimapZoneText:SetPoint("LEFT", cluster.ZoneTextButton, "LEFT", 4, 0)
    G.MinimapZoneText:SetJustifyH("LEFT")
    G.MinimapZoneText:SetTextColor(1, 0.82, 0)
    local minimapContainer = newRegion("Frame", cluster)
    cluster.MinimapContainer = minimapContainer
    G.Minimap = newRegion("Minimap", minimapContainer)
    G.Minimap:SetSize(198, 198)
    G.Minimap:SetMaskTexture("ui-hud-minimap-frame-generic-mask")
    local backdrop = newRegion("Frame", G.Minimap)
    G.MinimapCompassTexture = newRegion("Texture", backdrop)
    G.MinimapCompassTextureUnderlay = newRegion("Texture", backdrop)
    -- 90×10, its text filling it in GameFontHighlightSmall (Blizzard_Minimap's Minimap.xml).
    minimapContainer.PlayerCoords = newRegion("Frame", minimapContainer)
    minimapContainer.PlayerCoords:SetSize(90, 10)
    minimapContainer.PlayerCoords:SetPoint("BOTTOM", G.Minimap, "BOTTOM", 0, -18)
    minimapContainer.PlayerCoords.CoordText = newRegion("FontString", minimapContainer.PlayerCoords)
    minimapContainer.PlayerCoords.CoordText:SetFontObject("GameFontHighlightSmall")
    -- The buttons around it: tracking left of the header bar, clock and calendar on its right, the
    -- addon compartment under the calendar, and Forever's day and night icon on the round frame.
    cluster.Tracking = newRegion("Frame", cluster)
    cluster.Tracking:SetSize(17, 17)
    cluster.Tracking:SetPoint("RIGHT", cluster.BorderTop, "LEFT", -2, 0)
    cluster.Tracking.Button = newRegion("Button", cluster.Tracking)
    cluster.Tracking.Button:SetPoint("CENTER", cluster.Tracking, "CENTER", 0, 0)
    -- A texture with no anchors of its own in the game's XML: it fills its parent.
    cluster.Tracking.Background = newRegion("Texture", cluster.Tracking)
    G.TimeManagerClockButton = newRegion("Button", cluster)
    G.TimeManagerClockButton:SetSize(40, 16)
    G.TimeManagerClockButton:SetPoint("TOPRIGHT", cluster.BorderTop, "TOPRIGHT", -4, 0)
    G.TimeManagerClockTicker = newRegion("FontString", G.TimeManagerClockButton)
    G.TimeManagerClockTicker:SetFontObject("WhiteNormalNumberFont")
    G.GameTimeFrame = newRegion("Button", cluster)
    G.GameTimeFrame:SetSize(19, 18)
    G.GameTimeFrame:SetPoint("TOPLEFT", cluster.BorderTop, "TOPRIGHT", 1, 0)
    G.AddonCompartmentFrame = newRegion("Button", cluster)
    G.AddonCompartmentFrame:SetSize(16, 16)
    G.AddonCompartmentFrame:SetPoint("TOPLEFT", G.GameTimeFrame, "BOTTOMLEFT", 0, 0)
    cluster.DielFrame = newRegion("Frame", cluster)
    cluster.DielFrame:SetSize(42, 42)
    cluster.DielFrame:SetPoint("CENTER", cluster, "CENTER", 63, 72)
    -- The box with the mail icon, which hangs on the zone text's button. The game lays it out each
    -- time mail comes or goes (Stubs.SetMail); its own size is fixed.
    local indicator = newRegion("Frame", cluster)
    cluster.IndicatorFrame = indicator
    indicator:SetSize(32, 24)
    indicator:SetPoint("TOPLEFT", cluster.ZoneTextButton, "BOTTOMLEFT", 0, 0)
    indicator.MailFrame = newRegion("Frame", indicator)
    indicator.MailFrame:EnableMouse(true)
    indicator.MailFrame:Hide()
    function indicator:Layout()
        self.MailFrame:ClearAllPoints()
        self.MailFrame:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0)
    end
    -- Forever's calendar button is GameTimeFrame; the calendar's bootstrap defines this at startup.
    G.ToggleCalendar = function() end
    G.C_Texture = {
        GetAtlasInfo = function(atlas) return state.atlases[atlas] end,
    }
    G.GetFileIDFromPath = function(path) return state.files[path] end

    --- Key bindings: state.bindings[key] = command (the saved ones), state.overrides[key] = { owner,
    -- command } (override bindings). Changing bindings is blocked in combat.
    local function sortedKeys(map)
        local keys = {}
        for key in pairs(map) do keys[#keys + 1] = key end
        table.sort(keys)
        return keys
    end
    G.GetBindingKey = function(command)
        local keys = {}
        for _, key in ipairs(sortedKeys(state.bindings)) do
            if state.bindings[key] == command then keys[#keys + 1] = key end
        end
        return (unpack or table.unpack)(keys)
    end
    G.GetBindingAction = function(key, checkOverride)
        local override = checkOverride and (state.priorityOverrides[key] or state.overrides[key])
        if override then return override.command end
        return state.bindings[key] or ""
    end
    G.SetBinding = function(key, command)
        if state.combat then error("ADDON_ACTION_BLOCKED: binding changed in combat") end
        state.bindings[key] = command
        return true
    end
    -- Saving the bindings counts the saves of each set in state.bindingSaves.
    G.GetCurrentBindingSet = function() return 1 end
    G.SaveBindings = function(set)
        if state.combat then error("ADDON_ACTION_BLOCKED: bindings saved in combat") end
        state.bindingSaves[set] = (state.bindingSaves[set] or 0) + 1
    end
    G.GetBindingText = function(key) return key end
    G.GetBindingName = function(command) return G["BINDING_NAME_" .. command] or command end
    G.NOT_BOUND = "Not Bound"
    local metaKeys = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true }
    -- As BindingUtil.lua has it: the Key Bindings ignore Left and Right too.
    local ignoredKeys = { UNKNOWN = true, BUTTON1 = true, BUTTON2 = true }
    G.IsKeyPressIgnoredForBinding = function(key) return metaKeys[key] == true or ignoredKeys[key] == true end
    G.CreateKeyChordStringUsingMetaKeyState = function(key)
        return (state.alt and "ALT-" or "") .. (state.ctrl and "CTRL-" or "") .. (state.shift and "SHIFT-" or "")
            .. (state.meta and "META-" or "") .. key
    end
    local function override(owner, key, command)
        if state.combat then error("ADDON_ACTION_BLOCKED: binding changed in combat") end
        state.overrides[key] = command and { owner = owner, command = command } or nil
        state.overrideCalls = state.overrideCalls + 1
    end
    G.SetOverrideBinding = function(owner, _, key, command) override(owner, key, command) end
    G.SetOverrideBindingClick = function(owner, _, key, button, mouseButton)
        override(owner, key, "CLICK " .. button .. ":" .. (mouseButton or "LeftButton"))
    end
    G.ClearOverrideBindings = function(owner)
        if state.combat then error("ADDON_ACTION_BLOCKED: binding changed in combat") end
        for _, map in ipairs({ state.overrides, state.priorityOverrides }) do
            for _, key in ipairs(sortedKeys(map)) do
                if map[key].owner == owner then map[key] = nil end
            end
        end
    end

    --- The game's own Click Casting: state.clickBindings is its profile, { type, actionID, button,
    -- modifiers }. Modifiers are bits here (Shift 1, Ctrl 2, Alt 4), named by GetStringFromModifiers.
    G.Enum.ClickBindingType = { None = 0, Spell = 1, Macro = 2, Interaction = 3, PetAction = 4 }
    G.Enum.GamepadStanceBarOverride = { None = 1, Page1LeftBar = 2, Page1RightBar = 3, Page1BottomBar = 4,
        Page2TopBar = 5, Page2LeftBar = 6, Page2RightBar = 7, Page2BottomBar = 8, Page3TopBar = 9,
        Page3LeftBar = 10, Page3RightBar = 11, Page3BottomBar = 12 }
    G.Enum.GamepadPossessBarOverride = { SpecialPageTopBar = 1, Page1LeftBar = 2, Page1RightBar = 3,
        Page1BottomBar = 4, Page2TopBar = 5, Page2LeftBar = 6, Page2RightBar = 7, Page2BottomBar = 8 }
    G.Enum.ClickBindingInteraction = { Target = 1, OpenContextMenu = 2 }
    G.C_ClickBindings = {
        GetProfileInfo = function()
            local copy = {}
            for index, info in ipairs(state.clickBindings) do
                copy[index] = { type = info.type, actionID = info.actionID, button = info.button, modifiers = info.modifiers }
            end
            return copy
        end,
    }
    G.GetStringFromModifiers = function(modifiers)
        local names = {}
        for _, pair in ipairs({ { 4, "ALT" }, { 2, "CTRL" }, { 1, "SHIFT" } }) do
            if modifiers % (pair[1] * 2) >= pair[1] then names[#names + 1] = pair[2] end
        end
        return table.concat(names, "-")
    end

    --- The controller interface's own bindings: state.gamepadBindings[key] = command.
    G.Enum.BindingContext = { None = 0, GamepadModeInGameCore = 1 }
    G.C_KeyBindings = {
        GetBindingContextForAction = function() return G.Enum.BindingContext.None end,
        GetBindingByKey = function(key, context)
            if context == G.Enum.BindingContext.GamepadModeInGameCore then return state.gamepadBindings[key] end
            return state.bindings[key]
        end,
    }

    --- Action slots: state.actions[slot] = { texture, usable (default true), noMana, count, cooldown,
    -- current, autoRepeat, spell (the ID it holds), macro (its index), casts (the spell a macro casts) }.
    -- state.cursor is what PickupAction took. PlaceAction records the slot; with a spell on the cursor
    -- it puts it in the slot and picks up the spell that was there. Forever's slots go past 180 for
    -- the controller bars, so GetActionInfo and FindSpellActionButtons take any slot.
    local function action(slot)
        assert(type(slot) == "number" and slot >= 1 and slot <= 180, "valid action slot")
        return state.actions[slot]
    end
    G.C_ActionBar = {
        HasAction = function(slot) return action(slot) ~= nil end,
        GetActionTexture = function(slot) return (action(slot) or {}).texture end,
        IsUsableAction = function(slot)
            local a = action(slot)
            if not a then return false, false end
            return a.usable ~= false, a.noMana == true
        end,
        GetActionDisplayCount = function(slot) return (action(slot) or {}).count or "" end,
        GetActionCooldownDuration = function(slot) return (action(slot) or {}).cooldown or { seconds = 0 } end,
        IsCurrentAction = function(slot) return (action(slot) or {}).current == true end,
        IsAutoRepeatAction = function(slot) return (action(slot) or {}).autoRepeat == true end,
        -- Forever's: only whether a client has it matters to the addon.
        IsHighestSpellRank = function() return true end,
        -- As the game: nothing when no slot has it, and a macro casting it counts.
        FindSpellActionButtons = function(id)
            local slots = {}
            for slot, a in pairs(state.actions) do
                if a.spell == id or a.casts == id then slots[#slots + 1] = slot end
            end
            if #slots == 0 then return nil end
            table.sort(slots)
            return slots
        end,
    }
    G.GetActionInfo = function(slot)
        local a = state.actions[slot]
        if a and a.spell then return "spell", a.spell, "spell" end
        if a and a.macro then return "macro", a.macro end
        return nil
    end
    G.IsModifiedClick = function(name) return state.modifiedClicks[name] == true end
    G.PickupAction = function(slot) state.cursor = action(slot) and slot end
    G.PlaceAction = function(slot)
        state.placed[#state.placed + 1] = slot
        local held = state.cursorInfo
        if not (held and held[1] == "spell") then return end
        local old = state.actions[slot]
        state.actions[slot] = { spell = held[4] }
        state.cursorInfo = old and old.spell and { "spell", 1, "spell", old.spell, old.spell } or nil
    end
    G.GetCursorInfo = function()
        if state.cursorInfo then return unpack(state.cursorInfo) end
        if state.cursor then return "action", state.cursor end
        return nil
    end
    G.ClearCursor = function() state.cursor, state.cursorInfo = nil, nil end
    -- An action's tooltip: its name (state.actions[slot].name) on the first line.
    G.C_TooltipInfo = {
        GetAction = function(slot)
            local a = action(slot)
            return a and { lines = { { leftText = a.name } } } or nil
        end,
    }

    --- What a ring holds, as this character has it. state.spells[id] = { name, texture, usable,
    -- noMana, consumable, charges, count, cooldown } for the spells it knows, and unknown = true for
    -- one the game has but it doesn't know (the rank it unlearned); state.items[id] = { name,
    -- texture, count, equipped, usable, consumable, stack, cooldown = { start, duration } } for the
    -- items (count 0: not in the bags); state.toys[id] = { usable } for the toys it has (item data
    -- in state.items); state.mounts[id] = { name, spellID, texture, usable, collected, hidden,
    -- active } (active: the one ridden; summoning or dismissing only records, in state.usedActions);
    -- state.macros = { { name, texture, spell, item }, ... }. Picking one up puts it in
    -- state.cursorInfo, as GetCursorInfo returns it.
    local function spell(id) return state.spells[id] end
    local function item(id) return state.items[id] end
    G.C_Spell = {
        GetSpellTexture = function(id) return (spell(id) or state.gameSpells[id] or {}).texture end,
        GetSpellName = function(id) return (spell(id) or state.gameSpells[id] or {}).name end,
        IsSpellUsable = function(id)
            local info = spell(id) or {}
            return info.usable ~= false, info.noMana == true
        end,
        IsConsumableSpell = function(id) return (spell(id) or {}).consumable == true end,
        GetSpellCharges = function(id) return (spell(id) or {}).charges end,
        GetSpellDisplayCount = function(id) return (spell(id) or {}).count or "" end,
        GetSpellCooldownDuration = function(id) return (spell(id) or {}).cooldown or { seconds = 0 } end,
        PickupSpell = function(id)
            if spell(id) then state.cursorInfo = { "spell", 1, "spell", id, id } end
        end,
    }
    -- state.spells[id].unloaded: its subtext isn't there until RequestLoadSpellData, unless neverLoads
    -- (a spec then loads it itself and fires SPELL_DATA_LOAD_RESULT). requested: it was asked for.
    G.C_Spell.GetSpellSubtext = function(id)
        local info = spell(id) or {}
        if not info.unloaded then return info.subtext end
    end
    G.C_Spell.IsSpellDataCached = function(id) return not (spell(id) or {}).unloaded end
    G.C_Spell.RequestLoadSpellData = function(id)
        if spell(id) then spell(id).requested = true end
        if spell(id) and not spell(id).neverLoads then spell(id).unloaded = nil end
    end
    -- A name's highest rank the character knows, or what state.spellIdentifiers[name] says instead,
    -- for the answers that aren't: an NPC's spell, or a spell it doesn't know.
    G.C_Spell.GetSpellIDForSpellIdentifier = function(identifier)
        local answer = state.spellIdentifiers and state.spellIdentifiers[identifier]
        if answer then return answer end
        local found, highest
        for id, info in pairs(state.spells) do
            local rank = tonumber((info.subtext or ""):match("%d+")) or 0
            if info.name == identifier and not info.unknown and (not highest or rank > highest) then
                found, highest = id, rank
            end
        end
        return found
    end
    G.Enum.SpellBookSpellBank = { Player = 0, Pet = 1 }
    G.Enum.SpellBookItemType = { None = 0, Spell = 1, FutureSpell = 2, PetAction = 3, Flyout = 4 }
    G.C_SpellBook = {
        IsSpellKnownOrInSpellBook = function(id) return spell(id) ~= nil and not spell(id).unknown end,
        GetNumSpellBookSkillLines = function() return 1 end,
        GetSpellBookSkillLineInfo = function()
            return { itemIndexOffset = 0, numSpellBookItems = #bookSlots(), shouldHide = false }
        end,
        GetSpellBookItemInfo = function(slot)
            local s = bookSlots()[slot]
            if not s then return nil end
            return { actionID = s.id, itemType = s.flyout and 4 or s.future and 2 or 1, isPassive = s.passive == true,
                isOffSpec = s.offSpec == true }
        end,
    }
    G.GetFlyoutInfo = function(id)
        local slots = state.flyouts[id]
        return "Flyout " .. id, "", slots and #slots or 0, slots ~= nil
    end
    G.GetFlyoutSlotInfo = function(id, slot)
        local s = state.flyouts[id][slot]
        return s.spellID, s.spellID, s.known ~= false
    end
    -- An item with a use has a spell (state.items[id].use, its spell ID); state.equipped[slot] = id.
    G.C_Item.GetItemSpell = function(id)
        local info = item(id)
        if info and info.use then return "Use " .. tostring(info.name), info.use end
    end
    G.GetInventoryItemID = function(_, slot) return state.equipped[slot] end
    G.C_Item.GetItemCount = function(id) return (item(id) or {}).count or 0 end
    G.C_Item.IsEquippedItem = function(id) return (item(id) or {}).equipped == true end
    G.C_Item.GetItemIconByID = function(id) return (item(id) or {}).texture end
    G.C_Item.GetItemNameByID = function(id) return (item(id) or {}).name end
    G.C_Item.IsUsableItem = function(id)
        local info = item(id) or {}
        return info.usable ~= false, false
    end
    G.C_Item.IsConsumableItem = function(id) return (item(id) or {}).consumable == true end
    G.C_Item.GetItemMaxStackSizeByID = function(id) return (item(id) or {}).stack or 1 end
    G.C_Item.GetItemCooldown = function(id)
        local cooldown = (item(id) or {}).cooldown or { 0, 0 }
        return cooldown[1], cooldown[2], true
    end
    -- By ID or link: the ID, then state.items[id]'s texture, classID and subclassID where it has them.
    G.C_Item.GetItemInfoInstant = function(link)
        local id = type(link) == "number" and link or tonumber(tostring(link):match("item:(%d+)"))
        local info = id and item(id)
        if not info then return id end
        return id, nil, nil, nil, info.texture, info.classID, info.subclassID
    end
    -- The weapons in the player's hands: state.equipped[16] (main hand) and [17] (off hand) are item
    -- IDs, their kind in state.items[id] = { texture, classID, subclassID } (classID 2 a weapon,
    -- subclassID 20 of it a fishing pole; classID 4 armor, a shield or a held item).
    -- state.weaponBuffs[weapon slot] (0 main hand, 1 off hand): true while that hand has a weapon
    -- buff, "permanent" for an enchantment that isn't one, or Stubs.SECRET. Stubs.Equip and
    -- Stubs.SetWeaponBuffs change them and fire the game's events.
    G.GetInventoryItemTexture = function(_, slot)
        local id = state.equipped[slot]
        return id and (item(id) or {}).texture
    end
    G.C_Item.GetWeaponEnchantInfo = function(slot)
        local has = state.weaponBuffs[slot]
        if not has then return {} end
        return { { hasEnchant = has == "permanent" or has, enchantType = has == "permanent" and 1 or 2,
            timeLeft = 1800000, charges = 0, enchantID = 1, enchantIconID = 136000 } }
    end
    G.C_Item.PickupItem = function(id) state.cursorInfo = { "item", id, "item:" .. id } end
    G.PlayerHasToy = function(id) return state.toys[id] ~= nil end
    -- The toy box lists the toys this character has, by ID (its filter shows them all).
    G.C_ToyBox = {
        IsToyUsable = function(id) return (state.toys[id] or {}).usable ~= false end,
        PickupToyBoxItem = function(id) state.cursorInfo = { "item", id, "item:" .. id } end,
        GetNumFilteredToys = function() return #sortedKeys(state.toys) end,
        GetToyFromIndex = function(index) return sortedKeys(state.toys)[index] or -1 end,
        GetToyInfo = function(id)
            local info = item(id) or {}
            return id, info.name, info.texture
        end,
    }
    G.C_MountJournal = {
        GetMountInfoByID = function(id)
            local m = state.mounts[id]
            if not m then return nil end
            return m.name, m.spellID, m.texture, m.active == true, m.usable ~= false, 0, false, false, nil, m.hidden == true,
                m.collected ~= false, id
        end,
        GetMountIDs = function() return sortedKeys(state.mounts) end,
        GetMountFromSpell = function(spellID)
            for id, m in pairs(state.mounts) do
                if m.spellID == spellID then return id end
            end
            return nil
        end,
        SummonByID = function(id) table.insert(state.usedActions, "summon:" .. tostring(id)) end,
        Dismiss = function() table.insert(state.usedActions, "dismiss") end,
    }
    local function macroIndex(nameOrIndex)
        if type(nameOrIndex) == "number" then return state.macros[nameOrIndex] and nameOrIndex end
        for index, m in ipairs(state.macros) do
            if m.name == nameOrIndex then return index end
        end
        return nil
    end
    G.GetMacroIndexByName = function(name) return macroIndex(name) or 0 end
    -- All of state.macros are the account's.
    G.GetNumMacros = function() return #state.macros, 0 end
    G.MAX_ACCOUNT_MACROS = 120
    G.GetMacroInfo = function(nameOrIndex)
        local m = state.macros[macroIndex(nameOrIndex) or 0]
        if m then return m.name, m.texture, "" end
    end
    G.GetMacroSpell = function(index) return (state.macros[index] or {}).spell end
    G.GetMacroItem = function(index)
        local id = (state.macros[index] or {}).item
        if id then return "Item " .. id, "item:" .. id end
    end
    G.PickupMacro = function(nameOrIndex)
        local index = macroIndex(nameOrIndex)
        if index then state.cursorInfo = { "macro", index } end
    end

    G.GetCursorPosition = function() return state.cursorX, state.cursorY end
    -- Two sticks, as the controller settings name them.
    G.C_GamePad = {
        GetDeviceMappedState = function() return state.gamepad end,
        StickIndexToConfigName = function(index) return ({ [0] = "Movement", [1] = "Camera" })[index] end,
    }
    -- The game's Lua 5.1 has math.atan2; newer Lua only math.atan(y, x).
    G.math.atan2 = G.math.atan2 or function(y, x) return math.atan(y, x) end
    -- Secure handlers: the wrapped snippets, which Stubs.SecureClick runs.
    G.SecureHandlerWrapScript = function(frame, script, header, preBody, postBody)
        if state.combat then error("ADDON_ACTION_BLOCKED: script wrapped in combat") end
        frame = state.rawFrames[frame] or frame
        if frame.secretSecurity then error("attempt to perform boolean test on a secret boolean value") end
        frame.wraps = frame.wraps or {}
        frame.wraps[script] = { header = header, pre = preBody, post = postBody }
        -- The game sets the wrapper with SetScript, which turns clicks on, on a frame that only
        -- followed the mouse too (seen on Forever's health and mana bars).
        if script == "OnEnter" or script == "OnLeave" then frame.mouseClickEnabled = true end
    end
    -- A frame reference is the frame's handle.
    G.SecureHandlerSetFrameRef = function(frame, label, ref)
        frame:SetAttribute("frameref-" .. label, Stubs.Handle(state.rawFrames[ref] or ref))
    end
    G.SecureHandlerExecute = function(frame, body, ...) return Stubs.Execute(frame, body, ...) end
    --- State drivers: Stubs.SetStance moves them. One evaluates right away when registered.
    G.RegisterStateDriver = function(frame, id, conditions)
        if state.combat then error("ADDON_ACTION_BLOCKED: RegisterStateDriver in combat") end
        local driver = { frame = frame, id = id, conditions = conditions }
        state.stateDrivers[#state.stateDrivers + 1] = driver
        Stubs.RunStateDriver(driver)
    end
    --- Forever's controller slots: three pages of 28 from 181, and how the game maps a button to its
    -- slot on a page (ActionBindingUtil.lua).
    G.C_GamepadUI = { GetFirstGamepadActionStorageSlotIndex = function() return 181 end }
    G.GamepadActionBarBindingUtil = {
        GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID = function(page, slotID)
            if slotID >= 5 and slotID < 9 then return nil end
            local slot = G.C_GamepadUI.GetFirstGamepadActionStorageSlotIndex() + (page - 1) * 28 + slotID - 1
            return slotID >= 5 and slot - 4 or slot
        end,
    }

    --- Settings the client keeps (C_CVar), as strings. cvarReads counts the GetCVar calls.
    G.C_CVar = {
        GetCVar = function(name)
            state.cvarReads = state.cvarReads + 1
            return state.cvars[name]
        end,
        GetCVarDefault = function(name) return state.cvarDefaults[name] end,
        -- As the game's: value, defaultValue, isStoredServerAccount, isStoredServerCharacter,
        -- isLockedFromUser, isSecure (state.cvarSecure: the game won't change it in combat), isReadOnly.
        GetCVarInfo = function(name)
            if state.cvars[name] == nil then return nil end
            return state.cvars[name], state.cvarDefaults[name], false, false, false,
                state.cvarSecure[name] == true, false
        end,
        -- As the game: a setting it doesn't know, a value outside the setting's range
        -- (state.cvarRanges) or a secure setting in combat is quietly ignored, and one in
        -- state.cvarWhole drops a fraction. Every call is recorded. A game slider's CVar
        -- (state.gameSliders: per step from 0, the settings it sets) sets the settings behind it,
        -- also when it already had that step, unless state.gameSliderRewrites is false.
        SetCVar = function(name, value)
            table.insert(state.cvarSets, name .. "=" .. tostring(value))
            if state.cvars[name] == nil or (state.cvarSecure[name] and state.combat) then return end
            local range, number = state.cvarRanges[name], tonumber(value)
            if range and not (number and number >= range[1] and number <= range[2]) then return end
            if number and state.cvarWhole[name] then value = math.floor(number) end
            local changed = tonumber(state.cvars[name]) ~= tonumber(value)
            state.cvars[name] = tostring(value)
            local steps = state.gameSliders[name]
            if steps and (changed or state.gameSliderRewrites) then
                for cvar, stepValue in pairs(steps[tonumber(value)] or {}) do state.cvars[cvar] = stepValue end
            end
        end,
    }

    --- Quest givers: state.quest holds what the NPC offers; every call the addon makes is recorded.
    local quest = function() return state.quest end
    local function record(call) table.insert(state.quest.calls, call) end
    G.IsShiftKeyDown = function() return state.shift end
    G.IsControlKeyDown = function() return state.ctrl end
    G.IsAltKeyDown = function() return state.alt end
    G.UnitGUID = function(unit)
        if unit == "npc" then return quest().npc end
        return state.guids[unit]
    end
    G.C_GossipInfo = {
        GetActiveQuests = function() return quest().gossipActive end,
        GetAvailableQuests = function() return quest().gossipAvailable end,
        SelectActiveQuest = function(questID) record("gossipActive:" .. questID) end,
        SelectAvailableQuest = function(questID) record("gossipAvailable:" .. questID) end,
    }
    G.GetNumActiveQuests = function() return #quest().greetingActive end
    G.GetActiveTitle = function(i) local q = quest().greetingActive[i] return q.title, q.isComplete end
    G.GetActiveQuestID = function(i) return quest().greetingActive[i].questID end
    G.SelectActiveQuest = function(i) record("greetingActive:" .. i) end
    G.GetNumAvailableQuests = function() return #quest().greetingAvailable end
    G.GetAvailableQuestInfo = function(i) return false, 0, false, false, quest().greetingAvailable[i].questID end
    G.SelectAvailableQuest = function(i) record("greetingAvailable:" .. i) end
    G.AcceptQuest = function() record("accept") end
    G.QuestGetAutoAccept = function() return quest().autoAccept end
    G.QuestIsFromAdventureMap = function() return false end
    G.IsQuestCompletable = function() return quest().completable end
    G.GetQuestMoneyToGet = function() return quest().money end
    G.CompleteQuest = function() record("complete") end
    G.GetNumQuestChoices = function() return quest().choices end
    G.GetQuestReward = function(choice) record("reward:" .. choice) end

    --- The world map: a MapCanvas with its data providers, at state.worldMap.
    G.Enum.UIMapType = { Cosmic = 0, World = 1, Continent = 2, Zone = 3 }
    G.CreateFromMixins = function(...)
        local object = {}
        for i = 1, select("#", ...) do
            for key, value in pairs((select(i, ...))) do object[key] = value end
        end
        return object
    end
    G.MapCanvasDataProviderMixin = {
        OnAdded = function(self, map) self.owningMap = map end,
        GetMap = function(self) return self.owningMap end,
        OnMapChanged = function(self) self:RefreshAllData() end,
        RefreshAllData = noop, RemoveAllData = noop, OnShow = noop, OnHide = noop, OnCanvasScaleChanged = noop,
    }
    G.C_Map = {
        GetMapInfo = function(mapID) return state.maps[mapID] end,
        GetMapRectOnMap = function(mapID, topMapID)
            local rect = state.mapRects[mapID .. ">" .. topMapID]
            if not rect then return nil end
            return rect[1], rect[2], rect[3], rect[4]
        end,
        GetAreaInfo = function(areaID) return state.areas[areaID] end,
    }
    G.WorldMapFrame = Stubs.NewWorldMap()
    G.GameTooltip = { lines = {} }
    function G.GameTooltip:SetOwner(owner) self.owner, self.lines, self.shown = owner, {}, false end
    function G.GameTooltip:SetText(text) self.lines = { { text = text } } end
    function G.GameTooltip:AddLine(text, r, g, b) table.insert(self.lines, { text = text, color = { r, g, b } }) end
    function G.GameTooltip:SetAction(slot) self.action, self.lines = slot, {} end
    function G.GameTooltip:SetSpellByID(id) self.spell, self.lines = id, {} end
    function G.GameTooltip:SetItemByID(id) self.item, self.lines = id, {} end
    function G.GameTooltip:SetToyByItemID(id) self.toy, self.lines = id, {} end
    function G.GameTooltip:SetMountBySpellID(id) self.mountSpell, self.lines = id, {} end
    function G.GameTooltip:IsOwned(owner) return self.owner == owner end
    function G.GameTooltip:Show() self.shown = true end
    function G.GameTooltip:Hide() self.shown = false end

    --- The player's buffs: state.buffs = { { name, spellId, icon }, ... } in the game's order (a name
    -- may be Stubs.SECRET). state.aurasWithheld: the game keeps buff data secret, as Forever does in
    -- combat; reading a buff then raises the client's error, as it does there for tainted code.
    -- Stubs.SetBuffs and Stubs.WithholdAuras change them and fire UNIT_AURA.
    -- Other units' buffs: state.unitBuffs[unit], the same, set by Stubs.SetUnitBuffs. Each buff may
    -- also have sourceUnit (who cast it), applications (stacks), duration and expirationTime, any of
    -- them Stubs.SECRET. The PLAYER filter keeps the player's own casts (sourceUnit "player").
    G.C_Secrets = { ShouldAurasBeSecret = function() return state.aurasWithheld == true end }
    G.C_UnitAuras = {
        GetAuraDataByIndex = function(unit, index, filter)
            if state.aurasWithheld then error("Auras cannot be accessed when secret while tainted") end
            filter = filter or "HELPFUL"
            if filter:find("HARMFUL") then return nil end
            local buffs = unit == "player" and state.buffs or state.unitBuffs[unit] or {}
            if filter:find("PLAYER") then
                local own = {}
                for _, buff in ipairs(buffs) do
                    if buff.sourceUnit == "player" then own[#own + 1] = buff end
                end
                buffs = own
            end
            local buff = buffs[index]
            if not buff then return nil end
            return { name = buff.name, spellId = buff.spellId, icon = buff.icon, auraInstanceID = index,
                sourceUnit = buff.sourceUnit, applications = buff.applications or 0, duration = buff.duration or 0,
                expirationTime = buff.expirationTime or 0 }
        end,
    }
    -- state.inGroup: in a party or raid. Stubs.SetGroup changes it.
    G.IsInGroup = function() return state.inGroup == true end

    --- The player's character: state.resting, state.mounted, state.dead (or a ghost), state.onTaxi (on a
    -- flight path), state.level and state.maxLevel (GetMaxPlayerLevel). Stubs.SetCharacter changes them
    -- and fires the game's event.
    G.IsResting = function() return state.resting == true end
    G.IsMounted = function() return state.mounted == true end
    G.UnitIsDeadOrGhost = function(unit)
        if unit == "player" then return state.dead == true end
        local dead = (state.members[unit] or {}).dead
        if dead == Stubs.SECRET then return dead end
        return dead == true
    end
    --- Group members other than the player: state.members[unit] = { dead, offline, outOfRange }, any of
    -- them Stubs.SECRET. As Forever's client (SecretReturns), UnitInRange's answers are always secret to
    -- an addon, whatever outOfRange says. Stubs.SetMember changes them and fires the game's event.
    G.UnitIsConnected = function(unit)
        local offline = (state.members[unit] or {}).offline
        if offline == Stubs.SECRET then return offline end
        return offline ~= true
    end
    G.UnitInRange = function()
        return Stubs.SECRET, Stubs.SECRET
    end
    G.UnitOnTaxi = function(unit) return unit == "player" and state.onTaxi == true end
    G.UnitLevel = function(unit) return unit == "player" and state.level or 0 end
    G.GetMaxPlayerLevel = function() return state.maxLevel end

    --- Units: state.units[unit] = { isPlayer, treatAsPlayer, class }; a unit that isn't there doesn't exist.
    G.UnitIsPlayer = function(unit)
        local info = state.units[unit]
        if info and info.isPlayer ~= nil then return info.isPlayer end
        return false
    end
    G.UnitTreatAsPlayerForDisplay = function(unit)
        local info = state.units[unit]
        return info ~= nil and info.treatAsPlayer == true
    end
    -- On Forever (state.regionalNames) a character's surname comes where retail gives the realm.
    G.UnitName = function(unit)
        local info = state.units[unit]
        if not info then return nil end
        return info.name, info.surname
    end
    G.RegionalUniqueNamesEnabled = function() return state.regionalNames == true end
    G.GetNormalizedRealmName = function() return state.realm end
    G.UnitClass = function(unit)
        local info = state.units[unit]
        if not (info and info.class) then return nil end
        return "Localized " .. tostring(info.class), info.class, 1
    end
    -- Power: info.powerType (an Enum.PowerType, mana when not set), info.mana and info.maxMana, and
    -- info.power and info.maxPower for the other types.
    G.UnitPowerType = function(unit)
        local info = state.units[unit]
        return info and info.powerType or G.Enum.PowerType.Mana
    end
    G.UnitPower = function(unit, powerType)
        local info = state.units[unit] or {}
        if powerType == G.Enum.PowerType.Mana then return info.mana or 0 end
        return info.power or 0
    end
    G.UnitPowerMax = function(unit, powerType)
        local info = state.units[unit] or {}
        if powerType == G.Enum.PowerType.Mana then return info.maxMana or 0 end
        return info.maxPower or 0
    end
    -- Mana only, on the one curve the addon uses. Secret when the mana or its maximum is.
    G.CurveConstants = { ScaleTo100 = {} }
    G.UnitPowerPercent = function(unit, powerType, _, curve)
        assert(powerType == G.Enum.PowerType.Mana, "UnitPowerPercent: the stub fakes mana only")
        assert(curve == G.CurveConstants.ScaleTo100, "UnitPowerPercent: the stub fakes CurveConstants.ScaleTo100 only")
        local value, maxValue = G.UnitPower(unit, powerType), G.UnitPowerMax(unit, powerType)
        if value == Stubs.SECRET or maxValue == Stubs.SECRET then return Stubs.SECRET end
        return value / maxValue * 100
    end
    G.AbbreviateLargeNumbers = function(value)
        if value == Stubs.SECRET then return Stubs.SECRET end
        return tostring(value)
    end
    G.RAID_CLASS_COLORS = {
        MAGE = { r = 0.25, g = 0.78, b = 0.92 },
        PRIEST = { r = 1, g = 1, b = 1 },
        ROGUE = { r = 1, g = 0.96, b = 0.41 },
        WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
    }

    --- Threat: state.threat[unit] = { isTanking, status (0-3), rawPercent, lead }, the player's place
    -- on that enemy's threat list (none: not on it). Stubs.SetThreat changes it and fires the game's
    -- event. state.units[unit].dead, state.classification[unit] ("normal" when not set), and the tank
    -- state: state.tankAura (a stance or form) and state.role (UnitGroupRolesAssigned).
    G.UnitExists = function(unit) return state.units[unit] ~= nil end
    G.UnitIsDead = function(unit)
        local info = state.units[unit]
        return info ~= nil and info.dead == true
    end
    G.UnitClassification = function(unit) return state.classification[unit] or "normal" end
    G.UnitDetailedThreatSituation = function(unit, mob)
        local info = unit == "player" and state.threat[mob]
        if not info then return nil end
        return info.isTanking == true, info.status, info.rawPercent, info.rawPercent, 0
    end
    G.UnitThreatPercentageOfLead = function(unit, mob)
        local info = unit == "player" and state.threat[mob]
        return info and info.lead or 0
    end
    -- The game's colors (Blizzard's GetThreatStatusColor).
    local THREAT_COLORS = { [0] = { 0.69, 0.69, 0.69 }, { 1, 1, 0.47 }, { 1, 0.6, 0 }, { 1, 0, 0 } }
    G.GetThreatStatusColor = function(status)
        local color = THREAT_COLORS[status]
        return color[1], color[2], color[3]
    end
    G.UnitHasEffectivelyTankAura = function(unit) return unit == "player" and state.tankAura == true end
    G.UnitGroupRolesAssigned = function(unit) return unit == "player" and state.role or "NONE" end
    -- As UnitUtil.lua has it, without retail's specializations.
    G.PlayerUtil = {
        IsPlayerEffectivelyTank = function()
            return G.UnitHasEffectivelyTankAura("player") or G.UnitGroupRolesAssigned("player") == "TANK"
        end,
    }
    -- The nameplate (the game's base frame, its UnitFrame on it) a nameplate unit has.
    G.C_NamePlate = { GetNamePlateForUnit = function(unit) return state.plates[unit] end }

    --- Unit frames (secure unit buttons), each with the health bar UnitFrame_Initialize stores in
    -- frame.healthbar. state.rawFrames maps a read-only frame (PlayerFrame) to the frame under it.
    state.healthBars, state.rawFrames = {}, {}
    for name, unit in pairs({ PlayerFrame = "player", TargetFrame = "target", TargetFrameToT = "targettarget",
        FocusFrame = "focus", FocusFrameToT = "focustarget" }) do
        local bar, raw = newHealthBar(unit)
        state.healthBars[name] = raw
        raw.bar = bar
        newUnitButton(unit, name).healthbar = bar
    end
    -- The target and focus frames' name background and the game's numeric threat on top of it
    -- (TargetFrame.xml), hidden as the game keeps it unless threatShowNumeric is on.
    for _, name in ipairs({ "TargetFrame", "FocusFrame" }) do
        local frame = G[name]
        local content = newRegion("Frame", frame)
        local main, contextual = newRegion("Frame", content), newRegion("Frame", content)
        content.TargetFrameContentMain, content.TargetFrameContentContextual = main, contextual
        main.ReputationColor = main:CreateTexture()
        local threat = newRegion("Frame", contextual)
        threat:SetSize(49, 18)
        threat:SetPoint("BOTTOM", main.ReputationColor, "TOP", 0, 0)
        threat:Hide()
        contextual.NumericalThreat = threat
        frame.TargetFrameContent = content
    end
    G.PlayerFrame = newPlayerFrame(G.PlayerFrame)
    -- The Personal Resource Display's container for its class bar: that bar, once built, sits under
    -- it and still registers as PlayerFrame.classPowerBar. Classic Era has no such display.
    G.PersonalResourceDisplayFrame = newRegion("Frame")
    G.PersonalResourceDisplayFrame.ClassFrameContainer = newRegion("Frame", G.PersonalResourceDisplayFrame)
    -- Retail's combo points on the player frame; makeRetail makes them. Forever has none.
    G.DruidComboPointBarFrame = nil
    -- The pet frame's portrait hit text, a global font string in a frame under it.
    G.PetHitIndicator = newRegion("Frame", newUnitButton("pet", "PetFrame")):CreateFontString()
    G.PetHitIndicator:Hide()
    -- The party frames from PartyFrame's pool (state.partyFrames, each with its pet's frame), and
    -- the boss frames.
    state.partyFrames = {}
    local active = {}
    for index = 1, 4 do
        local member = newUnitButton("party" .. index)
        member.PetFrame = newUnitButton("partypet" .. index)
        state.partyFrames[index], active[member] = member, true
    end
    G.PartyFrame = { PartyMemberFramePool = { EnumerateActive = function() return pairs(active) end } }
    for index = 1, 5 do newUnitButton("boss" .. index, "Boss" .. index .. "TargetFrame") end
    -- The raid-style frames' setup (Stubs.NewRaidFrame), and secure hooks on a function.
    G.CompactUnitFrame_SetUpFrame = noop
    -- state.attackable[unit]: true, or Stubs.SECRET for an answer the game keeps secret.
    G.UnitCanAttack = function(_, unit) return state.attackable and state.attackable[unit] or false end
    G.hooksecurefunc = function(target, name, hook)
        if type(target) == "string" then target, name, hook = G, target, name end
        -- The game's hook is the one write a read-only frame takes.
        target = state.rawFrames[target] or target
        local original = target[name]
        target[name] = function(...)
            original(...)
            hook(...)
        end
    end

    --- Action bar layout helpers: record what the addon asks for.
    G.GridLayoutUtil = {
        CreateStandardGridLayout = function(stride, xPadding, yPadding, xMultiplier, yMultiplier)
            return { kind = "standard", stride = stride, xPadding = xPadding, yPadding = yPadding,
                xMultiplier = xMultiplier, yMultiplier = yMultiplier }
        end,
        CreateVerticalGridLayout = function(stride, xPadding, yPadding, xMultiplier, yMultiplier)
            return { kind = "vertical", stride = stride, xPadding = xPadding, yPadding = yPadding,
                xMultiplier = xMultiplier, yMultiplier = yMultiplier }
        end,
        ApplyGridLayout = function(regions, anchor, layout)
            if state.combat then error("ADDON_ACTION_BLOCKED: button containers moved in combat") end
            table.insert(state.layouts, { regions = regions, anchor = anchor, layout = layout })
        end,
    }
    G.AnchorUtil = {
        CreateAnchor = function(point, relativeTo, relativePoint)
            return { point = point, relativeTo = relativeTo, relativePoint = relativePoint }
        end,
    }
    -- The game's slider template (MinimalSliderWithSteppersTemplate), with or without the Settings API.
    G.MinimalSliderWithSteppersMixin = { Label = { Right = 2 }, Event = { OnValueChanged = "OnValueChanged" } }
end

-- Retail's box beside the tracking button: smaller, and it holds the crafting orders icon too.
function Stubs.UseRetailMailBox()
    local cluster = MinimapCluster
    local box = cluster.IndicatorFrame
    box:SetSize(20, 15)
    box:ClearAllPoints()
    box:SetPoint("TOPRIGHT", cluster.Tracking, "BOTTOMRIGHT", 2, -1)
    box.CraftingOrderFrame = newRegion("Frame", box)
end

-- Mail comes or is read, as the game's mail frame handles UPDATE_PENDING_MAIL.
function Stubs.SetMail(unread)
    local box = MinimapCluster.IndicatorFrame
    local mail = box and box.MailFrame or MiniMapMailFrame
    mail:SetShown(unread)
    if box then mail:GetParent():Layout() end
end

-- Globals the addon or a test may leave behind.
local ADDON_GLOBALS = {
    "QoLDB", "SLASH_QOL1", "SLASH_QOL2", "SlashCmdList", "Settings",
    "CreateSettingsListSectionHeaderInitializer", "MinimalSliderWithSteppersMixin",
    "MainActionBar", "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarRight", "MultiBarLeft",
    "MultiBar5", "MultiBar6", "MultiBar7", "StanceBar", "PetActionBar",
    "SLASH_QOL_RELOAD1", "hash_SlashCmdList", "IsSecureCmd", "SLASH_OTHERADDON1", "SLASH_RELOAD1",
    "HUD_EDIT_MODE_ACTION_BAR_LABEL", "HUD_EDIT_MODE_STANCE_BAR_LABEL", "HUD_EDIT_MODE_PET_ACTION_BAR_LABEL",
    "GetMinimapShape", "HybridMinimap", "TimeManagerClockButton", "GameTimeFrame", "AddonCompartmentFrame",
    "ToggleCalendar", "MinimapBackdrop", "MinimapBorder", "MiniMapTracking", "MiniMapMailFrame",
    "TimeManagerClockTicker", "QoLNoAction", "ColorPickerFrame", "SettingsPanel", "GameMenuFrame",
    "GamepadMainActionBarFrame", "BINDING_HEADER_QOL", "CharacterFrame", "PaperDollFrame",
    "QoLRing", "QoLRingButton", "QoLRingEditor", "QoLSettings",
    "QoLTriggerToggle", "QoLTriggerToggleLT", "QoLTriggerToggleRT",
    "QoLClickCast", "QoLClickCastKeys", "QoLClickCastClicks", "QoLClickCastEditor", "ClickCastFrames", "ClickCastHeader",
    "Grid2Frame", "LibStub",
    "EssentialCooldownViewer", "UtilityCooldownViewer", "BuffIconCooldownViewer", "BuffBarCooldownViewer",
}
for index = 1, 5 do ADDON_GLOBALS[#ADDON_GLOBALS + 1] = "ArenaEnemyMatchFrame" .. index end
for index = 1, 8 do ADDON_GLOBALS[#ADDON_GLOBALS + 1] = "QoLTriggerToggleRelay" .. index end
for _, bar in ipairs({ "", "Left", "Right", "Bottom" }) do
    for index = 1, 4 do
        ADDON_GLOBALS[#ADDON_GLOBALS + 1] = "QoLBackButton" .. bar .. index
        ADDON_GLOBALS[#ADDON_GLOBALS + 1] = "BINDING_NAME_CLICK QoLBackButton" .. bar .. index .. ":LeftButton"
    end
end

-- The game sliders as Forever's probe measured them (2026-11-05): what each step sets, from step 1.
-- The client starts at step 5 of View Distance and Environment Detail, as Forever's first-run config
-- has it, and at step 3 of Ground Clutter, which sets its settings' game defaults.
local GAME_SLIDERS = {
    graphicsViewDistance = { start = 4,
        farclip = { 3000, 3000, 3000, 5000, 6000, 6000, 7000, 8000, 8000, 10000 },
        horizonStart = { 400, 600, 800, 1000, 1400, 1700, 1900, 2400, 3000, 4000 },
        horizonClip = { 3000, 3000, 3000, 5000, 6000, 6000, 7000, 8000, 8000, 10000 } },
    graphicsEnvironmentDetail = { start = 4,
        lodObjectCullSize = { 35, 30, 27, 22, 20, 19, 18, 17, 16, 14 },
        lodObjectFadeScale = { 50, 50, 80, 80, 90, 90, 100, 110, 125, 150 } },
    graphicsGroundClutter = { start = 2,
        groundEffectDist = { 40, 55, 70, 110, 160, 185, 200, 260, 300, 320 },
        groundEffectDensity = { 16, 16, 16, 32, 32, 32, 48, 48, 48, 48 } },
}

-- The game sliders' CVars in the state: their step (from 0), range and, per step, what it sets.
local function addGameSliders(s)
    for slider, columns in pairs(GAME_SLIDERS) do
        s.cvars[slider], s.cvarRanges[slider] = tostring(columns.start), { 0, 9 }
        local steps = {}
        for step = 0, 9 do
            steps[step] = {}
            for cvar, values in pairs(columns) do
                if cvar ~= "start" then steps[step][cvar] = tostring(values[step + 1]) end
            end
        end
        s.gameSliders[slider] = steps
    end
end

function Stubs.Reset(options)
    options = options or {}
    state = {
        -- The game client: "forever" (WoW Forever, the default) or "classicEra".
        client = options.client or "forever",
        locale = options.locale or "enUS",
        version = options.version, loadedAddons = {}, addonTitles = {}, taint = {},
        restricted = 0, regions = {}, timers = {}, delayed = {}, messages = {}, registry = {},
        preCalls = {}, postCalls = {}, linePreCalls = {},
        unknownEvents = options.unknownEvents or {},
        combat = false,
        resting = false, mounted = false, dead = false, onTaxi = false, level = 10, maxLevel = 60,
        -- GetBonusBarOffset: 0 outside a stance. Stubs.SetStance moves it and the state drivers.
        bonusBarOffset = 0, stateDrivers = {}, macroConditions = {},
        interfaceStyle = 0,
        screenWidth = 2560, screenHeight = 1440,
        framerate = 59.7, latencyHome = 45, latencyWorld = 38,
        bags = {}, prices = {}, qualities = {}, unloadedItems = {}, itemRequests = {}, used = {}, soldAll = 0, sellAllEnabled = true,
        excludedBags = {},
        sorts = 0, combinedBags = true, bagFrames = {},
        equipmentSets = {}, bankPages = { {} },
        canRepair = false, repairCost = 0, repairs = {}, money = 0,
        inGuild = false, guildCanRepair = false, guildLimit = 0, guildMoney = 0,
        lootSlots = 0, looted = {}, soundFiles = {},
        now = 1000, -- GetTime: seconds since the computer started
        layouts = {}, reloads = 0, errors = {},
        units = { player = { isPlayer = true, class = "MAGE", name = "Testmage" } }, realm = "TestRealm",
        guids = {}, -- UnitGUID by unit token (but "npc", the quest giver's)
        regionalNames = false,
        focus = nil,
        -- The client's files it knows by path (GetFileIDFromPath): path -> FileDataID.
        files = {},
        atlases = { ["ui-hud-minimap-frame-generic-mask"] = { width = 215, height = 226 },
            CircleMask = { width = 64, height = 64 }, flightmasterferry = { width = 32, height = 32 } },
        fonts = { GameFontNormal = { "Fonts\\FRIZQT__.TTF", 12, "" },
            GameFontHighlightSmall = { "Fonts\\FRIZQT__.TTF", 10, "" },
            WhiteNormalNumberFont = { "Fonts\\ARIALN.TTF", 10, "OUTLINE" } },
        -- The hidden settings with their ranges, measured in Forever's client (ground clutter fade
        -- and Always sharpen have none) and, for Draw distance, in retail's (farclip and the horizon
        -- have none), and their raid copies. The game sliders are added below.
        cvars = { GamepadStanceBarOverride = "1", GamepadPossessBarOverride = "1",
            chatClassColorOverride = "2", groundEffectDist = "70", groundEffectFade = "70",
            groundEffectDensity = "16", weatherDensity = "2", ResampleAlwaysSharpen = "0",
            farclip = "6000", horizonStart = "1400", horizonClip = "6000", lodObjectFadeScale = "90",
            lodObjectCullSize = "20", lodObjectCullDist = "30",
            cameraDistanceMaxZoomFactor = "1", RAIDgroundEffectDist = "70", RAIDgroundEffectFade = "70", RAIDgroundEffectDensity = "16",
            RAIDweatherDensity = "2", RAIDfarclip = "6000", raidFramesDisplayBuffs = "1" },
        cvarRanges = { groundEffectDist = { 40, 500 }, groundEffectDensity = { 16, 256 }, weatherDensity = { 0, 3 },
            lodObjectFadeScale = { 50, 5000 }, lodObjectCullSize = { 1, 100 }, lodObjectCullDist = { 1, 200 },
            cameraDistanceMaxZoomFactor = { 1, 4 } },
        -- The hidden settings' game defaults: each starts at its own, but those its game slider sets.
        cvarDefaults = { chatClassColorOverride = "2", groundEffectDist = "70", groundEffectFade = "70",
            groundEffectDensity = "16", weatherDensity = "2", ResampleAlwaysSharpen = "0",
            farclip = "1000", horizonStart = "800", horizonClip = "1600", lodObjectFadeScale = "100",
            lodObjectCullSize = "15", lodObjectCullDist = "30",
            cameraDistanceMaxZoomFactor = "1", raidFramesDisplayBuffs = "1" },
        cvarSecure = {}, cvarWhole = {}, cvarSets = {}, cvarReads = 0,
        gameSliders = {}, gameSliderRewrites = true,
        shift = false,
        quest = { npc = "Creature-0-1-0-1-3139-0001", gossipActive = {}, gossipAvailable = {}, greetingActive = {},
            greetingAvailable = {}, titles = {}, autoAccept = false, completable = true, money = 0, choices = 0,
            calls = {} },
        -- A few of Forever's maps; a retail client has none of them (state.maps = {}).
        maps = { [1413] = { name = "The Barrens", mapType = 3, parentMapID = 1414 },
            [1414] = { name = "Kalimdor", mapType = 2, parentMapID = 947 } },
        mapRects = {}, areas = {},
        -- The default bindings for the action bar's buttons and pages.
        bindings = {
            ["1"] = "ACTIONBUTTON1", ["2"] = "ACTIONBUTTON2", ["3"] = "ACTIONBUTTON3", ["4"] = "ACTIONBUTTON4",
            ["5"] = "ACTIONBUTTON5", ["6"] = "ACTIONBUTTON6",
            ["SHIFT-1"] = "ACTIONPAGE1", ["SHIFT-2"] = "ACTIONPAGE2", ["SHIFT-3"] = "ACTIONPAGE3",
            ["SHIFT-4"] = "ACTIONPAGE4", ["SHIFT-5"] = "ACTIONPAGE5", ["SHIFT-6"] = "ACTIONPAGE6",
            ["SHIFT-MOUSEWHEELUP"] = "PREVIOUSACTIONPAGE", ["SHIFT-MOUSEWHEELDOWN"] = "NEXTACTIONPAGE",
            W = "MOVEFORWARD", S = "MOVEBACKWARD", A = "TURNLEFT", D = "TURNRIGHT", Q = "STRAFELEFT",
            E = "STRAFERIGHT", SPACE = "JUMP",
        },
        -- The game's Click Casting as it starts: Target on a left click, its menu on a right click.
        clickBindings = { { type = 3, actionID = 1, button = "LeftButton", modifiers = 0 },
            { type = 3, actionID = 2, button = "RightButton", modifiers = 0 } },
        overrides = {}, priorityOverrides = {}, overrideCalls = 0, gamepadBindings = {}, bindingSaves = {},
        barClicks = {},
        actions = {}, modifiedClicks = {}, placed = {}, settingValues = {},
        spells = {}, items = {}, toys = {}, mounts = {}, macros = {}, flyouts = {}, equipped = {},
        -- Spells the client has data for that the character needn't know: id -> { name, texture }.
        gameSpells = {}, buffs = {}, unitBuffs = {}, members = {}, aurasWithheld = false, weaponBuffs = {}, inGroup = false,
        -- The cursor in UI units, the controller's sticks (nil: no controller) and the actions
        -- secure buttons used.
        cursorX = 500, cursorY = 400, gamepad = nil, usedActions = {},
        threat = {}, classification = {}, plates = {}, tankAura = false, role = "NONE",
    }
    addGameSliders(state)
    for _, name in ipairs(ADDON_GLOBALS) do _G[name] = nil end
    for name in pairs(_G) do
        if type(name) == "string" and name:find("^LibDBIcon10_") then _G[name] = nil end
    end
    _G.SlashCmdList = {}
    install()
    if state.client == "classicEra" then makeClassicEra(_G) end
    if state.client == "retail" then makeRetail(_G) end
end

local function tocFiles()
    local files = {}
    for rawLine in io.lines("QoL.toc") do
        local line = rawLine:gsub("\r", "")
        if line ~= "" and not line:find("^#") then
            files[#files + 1] = (line:gsub("\\", "/"))
        end
    end
    return files
end

-- Loads every file the TOC lists, in order, into a fresh namespace.
function Stubs.LoadAddon(options)
    Stubs.Reset(options)
    local ns = {}
    for _, path in ipairs(tocFiles()) do
        local chunk = assert(loadfile(path))
        chunk("QoL", ns)
    end
    return ns
end

-- Whether a frame gets the event: a unit event (first argument a unit) reaches a frame registered
-- with RegisterUnitEvent only for one of its units.
local function receives(region, event, unit)
    local registered = region.events[event]
    if not registered or not region.scripts.OnEvent then return false end
    return registered == true or (unit ~= nil and registered[unit] == true)
end

function Stubs.Fire(event, ...)
    if event == "UNIT_AURA" then fillAuraContainers((...)) end
    for _, region in ipairs(state.regions) do
        if receives(region, event, ...) then
            region.scripts.OnEvent(region, event, ...)
        end
    end
end

-- Whether any frame QoL made would get the event for the unit.
function Stubs.Listens(event, unit)
    for _, region in ipairs(state.regions) do
        if receives(region, event, unit) then return true end
    end
    return false
end

function Stubs.TriggerRegistry(event, ...)
    for _, callback in ipairs(state.registry[event] or {}) do
        callback.fn(callback.owner, ...)
    end
end

-- Moves GetTime's clock on.
function Stubs.Wait(seconds)
    state.now = state.now + seconds
end

-- Lets the delayed C_Timer callbacks come due, then runs everything that is due.
function Stubs.AdvanceTime()
    local delayed = state.delayed
    state.delayed = {}
    for _, fn in ipairs(delayed) do state.timers[#state.timers + 1] = fn end
    Stubs.RunTimers()
end

local function onUpdateDue()
    for _, region in ipairs(state.regions) do
        if region.scripts.OnUpdate and region:IsVisible() then return true end
    end
    return false
end

-- One drawn frame: the C_Timer callbacks that are due, then the OnUpdate of every visible frame,
-- elapsed seconds (0 if not given) after the last one.
function Stubs.NextFrame(elapsed)
    local timers = state.timers
    state.timers = {}
    for _, fn in ipairs(timers) do fn() end
    for _, region in ipairs(state.regions) do
        local onUpdate = region.scripts.OnUpdate
        if onUpdate and region:IsVisible() then onUpdate(region, elapsed or 0) end
    end
    Stubs.RenderEditMode()
end

-- Draws frames until no timer is due and no frame has an OnUpdate to run (each may start more).
function Stubs.RunTimers()
    local guard = 0
    while #state.timers > 0 or onUpdateDue() do
        Stubs.NextFrame()
        guard = guard + 1
        assert(guard < 100, "the addon keeps scheduling work, frame after frame")
    end
end

local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6,
    FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }

-- A key typed on the keyboard: the shown frames that take the keyboard get it, the highest strata
-- first, until one keeps it (it passes it on with SetPropagateKeyboardInput(true), also when set in
-- its OnKeyDown). Returns whether it reached the game's key bindings.
function Stubs.TypeKey(key)
    local takers = {}
    for _, region in ipairs(state.regions) do
        if region.keyboard and region:IsVisible() then takers[#takers + 1] = region end
    end
    table.sort(takers, function(a, b) return STRATA[a:GetFrameStrata()] > STRATA[b:GetFrameStrata()] end)
    for _, region in ipairs(takers) do
        if region.scripts.OnKeyDown then region.scripts.OnKeyDown(region, key) end
        if not region.propagateKeyboard then return false end
    end
    return true
end

-- The mouse moving onto a region (nil: onto the game world): OnLeave runs on the one it was over,
-- OnEnter on this one.
function Stubs.Hover(region)
    local was = state.mouseOver
    if was == region then return end
    state.mouseOver = region
    if was then was:RunScript("OnLeave") end
    if region then region:RunScript("OnEnter") end
end

-- The shown frame that takes the mouse's script: one that covers the screen (SetAllPoints on
-- UIParent) and takes the mouse, the highest strata first; else the region under the mouse, or the
-- first one around it with the script.
local function mouseTaker(script, enabled)
    local takers = {}
    for _, region in ipairs(state.regions) do
        local first, second = region.points[1], region.points[2]
        if region[enabled] and region.scripts[script] and region:IsVisible() and #region.points == 2
            and first[2] == _G.UIParent and second[2] == _G.UIParent then
            takers[#takers + 1] = region
        end
    end
    table.sort(takers, function(a, b) return STRATA[a:GetFrameStrata()] > STRATA[b:GetFrameStrata()] end)
    if takers[1] then return takers[1] end
    local node = state.mouseOver
    while node and not (node.scripts[script] and node:IsVisible()) do node = node.parent end
    return node
end

-- A mouse button ("LeftButton", "Button4", ...) pressed: OnMouseDown on the frame that takes it.
-- The player drags frame with the left button until its middle is at x, y (UIParent's middle is at
-- 960, 540): only a frame that takes the mouse can be dragged, and it moves only if its OnDragStart
-- starts moving it.
-- A frame that RegisterForDrag left without the left button gets no drag. The frame that moves can
-- be one the dragged frame is in (a mover on top of what it moves).
function Stubs.DragTo(frame, x, y)
    if frame:IsMouseClickEnabled() ~= true then error("a drag on a frame that takes no mouse input") end
    if frame.dragButtons and not frame.dragButtons.LeftButton then return end
    frame:RunScript("OnDragStart", "LeftButton")
    local mover = frame
    while mover and not mover.moving do mover = mover.parent end
    if mover then mover.center = { x, y } end
    frame:RunScript("OnDragStop")
end

function Stubs.PressMouse(button)
    local taker = mouseTaker("OnMouseDown", "mouseEnabled")
    if taker then taker:RunScript("OnMouseDown", button) end
end

-- The mouse wheel turned (1 up, -1 down): OnMouseWheel on the frame that takes it.
function Stubs.TurnWheel(delta)
    local taker = mouseTaker("OnMouseWheel", "mouseWheel")
    if taker then taker:RunScript("OnMouseWheel", delta) end
end

-- A controller button pressed, taken by every shown frame with an OnGamePadButtonDown.
function Stubs.PressGamePadButton(key)
    for _, region in ipairs(state.regions) do
        local script = region.scripts.OnGamePadButtonDown
        if script and region:IsVisible() then script(region, key) end
    end
end

function Stubs.SetControllerUI(on)
    state.interfaceStyle = on and 1 or 0
end

-- The equipment set list and its scroll bar as the layout file anchors them, but for the list's space
-- below (105: for New Set and, under it, Equip and Save).
local function anchorEquipmentSetList(pane, list, bar, bottom)
    list:SetPoint("TOPLEFT", pane, "TOPLEFT", 5, -8)
    list:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -20, bottom)
    bar:SetPoint("TOPLEFT", list, "TOPRIGHT", -5, -12)
    bar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 0, 0)
end

-- The game's own switch code for the equipment set tab: Equip and Save hidden in the controller
-- interface, shown for keyboard and mouse, and the list with its bug: one anchor and a height, the
-- anchor on a frame Forever's character window doesn't have (so on the screen). With
-- state.fixedEquipmentSetList, a later client's: the list keeps a width and, in the controller
-- interface, reaches down into the buttons' space.
local function switchEquipmentSetPane()
    local pane = _G.PaperDollFrame and _G.PaperDollFrame.EquipmentManagerPane
    if not pane then return end
    local controller = state.interfaceStyle == 1
    if pane.EquipSet then pane.EquipSet:SetShown(not controller) end
    if pane.SaveSet then pane.SaveSet:SetShown(not controller) end
    local list, bar = pane.ScrollBox, pane.ScrollBar
    if not (list and bar) then return end
    list:ClearAllPoints()
    bar:ClearAllPoints()
    if state.fixedEquipmentSetList then
        anchorEquipmentSetList(pane, list, bar, controller and 20 or 105)
        return
    end
    list:SetPoint("TOPLEFT", nil, "TOPLEFT", 4, controller and -5 or -27)
    list:SetHeight(controller and 352 or 331)
    bar:SetPoint("TOPLEFT", list, "TOPRIGHT", 8, controller and 0 or 17)
    bar:SetPoint("BOTTOMLEFT", list, "BOTTOMLEFT", 8, controller and 0 or 30)
end

-- Forever's character window (hidden) with its equipment set tab, laid out as its layout file does,
-- and switched by the game as it loads if the controller interface is on already. Call before Login.
function Stubs.NewCharacterWindow()
    local window = _G.CreateFrame("Frame", "CharacterFrame", _G.UIParent)
    window:Hide()
    window:SetScript("OnHide", function() Stubs.TriggerRegistry("CharacterFrame.Hide") end)
    local paperDoll = _G.CreateFrame("Frame", "PaperDollFrame", window)
    local pane = _G.CreateFrame("Frame", nil, paperDoll)
    paperDoll.EquipmentManagerPane = pane
    pane:SetSize(220, 460)
    local list = _G.CreateFrame("Frame", nil, pane)
    local bar = _G.CreateFrame("Frame", nil, pane)
    pane.ScrollBox, pane.ScrollBar = list, bar
    -- Anchored on both sides it has the pane's width between them; else the one set, none here.
    function list:GetWidth()
        if state.secretListWidth then return Stubs.SECRET end
        local left, right = self:PointFor("TOPLEFT"), self:PointFor("BOTTOMRIGHT")
        if left and right then return pane:GetWidth() + right[4] - left[4] end
        return self.width
    end
    anchorEquipmentSetList(pane, list, bar, 105)
    -- Equip and Save side by side under New Set (which is 50 up, 34 high).
    for key, x in pairs({ EquipSet = -50, SaveSet = 50 }) do
        local button = _G.CreateFrame("Button", nil, pane)
        button:SetSize(99, 28)
        button:SetPoint("BOTTOM", pane, "BOTTOM", x, 20)
        pane[key] = button
    end
    if state.interfaceStyle == 1 then switchEquipmentSetPane() end
    return window
end

-- The player switches interfaces: the game runs its switch code and fires the event.
function Stubs.SwitchInterface(controller)
    Stubs.SetControllerUI(controller)
    switchEquipmentSetPane()
    Stubs.Fire("INPUT_DEVICE_INTERFACE_TRANSITION")
end

-- A window of the game with the controller (shown), or none with nil.
function Stubs.SetControllerWindow(window)
    state.controllerWindow = window
end

local fireAttribute

-- UpdateAction, in the game's order: the slot's action is read, pressandholdaction is set for every
-- slot, the icon is drawn from what was read, and ping-receiver is set only if the button's action
-- then holds one (clearing it fires nothing). So a button moved during pressandholdaction gets the
-- old slot's icon drawn over the new one. button.icon is the icon the player sees.
local function updateBarButton(button, force)
    local id = button:GetID()
    if id == button.action and not force then return end
    button.action = id
    local read = state.actions[id]
    fireAttribute(button, "pressandholdaction", false)
    button.icon = read and read.texture
    if state.actions[button.action] then fireAttribute(button, "ping-receiver", true) end
end

-- One of the game's secure bar buttons. Following bars may change it only from secure code, so
-- its own SetID and SetAttribute fail; an attribute updates its action, as
-- ActionBarActionButtonMixin:OnAttributeChanged does.
local function newBarButton(group, slotID, buttonName)
    local button = newRegion("CheckButton", group)
    button.protected, button.attributes, button.pageUnitSlotID = true, {}, slotID
    button.name = buttonName
    button.wraps = {}
    local id = _G.GamepadActionBarBindingUtil.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID(1, slotID) or 0
    button.action = id
    function button:GetID() return id end
    function button:SetID() error("a game button's ID changed outside secure code") end
    -- What a secure handle's SetID reaches.
    function button:SetSecureID(newID) id = newID end
    function button:GetAttribute(name) return self.attributes[name] end
    function button:SetAttribute() error("ADDON_ACTION_BLOCKED: SetAttribute on a game button") end
    function button:GetGamepadPageUnitSlotID() return self.pageUnitSlotID end
    button:SetScript("OnAttributeChanged", function(self) updateBarButton(self) end)
    return button
end

-- A page unit's four pageable bars, as PageUnit.lua numbers them: topBar's slots are 1 to 8, of
-- which 5 to 8 are the reserved face buttons, and so on.
local BAR_ORDER = { "topBar", "leftBar", "rightBar", "bottomBar" }
-- The bars that take a place over those, hidden until the game shows them: the possess and stance
-- bars over the bar their settings name, the other three over Top (LB or RB held).
local OVERRIDE_BARS = { "possessBar", "stanceBar", "friendlyTargetingBar", "hostileTargetingBar", "shortcutsBar" }
-- Each pageable bar sits on an anchor of its own (TopCenteredAnchor.Bar and so on), as in
-- ActionBarTemplates.xml; the override bars start on Top's.
local ANCHORS = { topBar = "TopCenteredAnchor", leftBar = "LeftCenteredAnchor", rightBar = "RightCenteredAnchor",
    bottomBar = "BottomCenteredAnchor" }
local function newPageUnit(parent, prefix)
    local unit = _G.CreateFrame("Frame", nil, parent)
    unit.actionBars = {}
    unit.page = 1
    for _, key in ipairs(BAR_ORDER) do
        unit[ANCHORS[key]] = _G.CreateFrame("Frame", nil, unit)
    end
    local function newBar(key, slotOf)
        local actionBar = _G.CreateFrame("Frame", nil, unit[ANCHORS[key] or "TopCenteredAnchor"])
        actionBar.actionButtons = {}
        for index = 1, 8 do
            actionBar.actionButtons[index] = newBarButton(actionBar, slotOf(index), prefix .. key .. "Button" .. index)
        end
        unit.actionBars[key] = actionBar
        return actionBar
    end
    for barIndex, key in ipairs(BAR_ORDER) do
        newBar(key, function(index) return (barIndex - 1) * 8 + index end)
    end
    for _, key in ipairs(OVERRIDE_BARS) do
        newBar(key, function() return 0 end):Hide()
    end
    -- CallbackRegistryMixin, for ACTIVE_ACTION_BAR_UPDATED_EVENT, and the active bar (Top at first).
    unit.callbacks = {}
    unit.activeBar = unit.actionBars.topBar
    function unit:RegisterCallback(event, fn, owner)
        self.callbacks[event] = self.callbacks[event] or {}
        self.callbacks[event][owner] = fn
    end
    function unit:TriggerEvent(event, ...)
        for owner, fn in pairs(self.callbacks[event] or {}) do fn(owner, ...) end
    end
    function unit:GetActiveBar() return self.activeBar end
    return unit
end

-- As the game's stance bar: it shows while the character is in a stance on the page the game's
-- Stance bar setting names, with the stance's slots (265 on, eight a stance).
local function refreshStanceBar()
    local frame = _G.GamepadMainActionBarFrame
    if not frame then return end
    local unit = frame.PageUnit
    local setting = tonumber(state.cvars.GamepadStanceBarOverride)
    local offset = state.bonusBarOffset
    local page
    for name, value in pairs(_G.Enum.GamepadStanceBarOverride) do
        if value == setting then page = tonumber(name:match("^Page(%d)")) end
    end
    local active = offset > 0 and unit.page == page
    local stanceBar = unit.actionBars.stanceBar
    stanceBar:SetShown(active)
    if active then
        for index, button in ipairs(stanceBar.actionButtons) do
            button:SetSecureID(265 + (offset - 1) * 8 + index - 1)
        end
    end
end

-- The player flips a page unit (the bar's or the editor's) to page 1, 2 or 3: as
-- GamepadActionBarStandardButtonMixin:UpdateWithStorageId does, every button is reset to its slot on
-- that page, whatever it held, and updates. frame is GamepadMainActionBarFrame or the editor.
function Stubs.FlipPage(frame, page)
    local slotOnPage = _G.GamepadActionBarBindingUtil.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID
    frame.PageUnit.page = page
    refreshStanceBar()
    for _, key in ipairs(BAR_ORDER) do
        for _, button in ipairs(frame.PageUnit.actionBars[key].actionButtons) do
            button:SetSecureID(slotOnPage(page, button.pageUnitSlotID) or 0)
            updateBarButton(button, true)
        end
    end
end

-- Forever's controller action bar, with the anchors of its page unit: the middle of the d-pad
-- buttons (left) and of the face buttons (right). Call between LoadAddon and Login.
function Stubs.NewGamepadBar()
    local bar = _G.CreateFrame("Frame", "GamepadMainActionBarFrame", _G.UIParent)
    bar.PageUnit = newPageUnit(bar, "GamepadMain")
    bar.useCompactLayout = false
    -- The game's editor is a window with a page unit of its own.
    local editor = _G.CreateFrame("Frame", "GamepadActionBarEditFrame", _G.UIParent)
    editor:Hide()
    editor.PageUnit = newPageUnit(editor, "GamepadEdit")
    return bar
end

-- Secure code: frame handles that may do what restricted snippets may, in combat too.
local function descendants(region)
    local list = {}
    for _, other in ipairs(state.regions) do
        local node = other
        while node and node ~= region do node = node.parent end
        if node then list[#list + 1] = other end
    end
    return list
end

-- Shows or hides a frame and runs OnShow or OnHide of every frame under it that appears or goes.
local function setShownSecurely(region, shown)
    local list = descendants(region)
    local was = {}
    for index, other in ipairs(list) do was[index] = other:IsVisible() end
    region.shown = shown
    for index, other in ipairs(list) do
        local now = other:IsVisible()
        local script = now ~= was[index] and other.scripts[now and "OnShow" or "OnHide"]
        if script then script(other) end
    end
end

local handles = setmetatable({}, { __mode = "k" })
local runSnippet, runBody

-- A wrapped OnAttributeChanged's snippet runs first, in secure code, then the script itself, which
-- like its hooks is insecure code.
function fireAttribute(region, name, value)
    local wrap = region.wraps and region.wraps.OnAttributeChanged
    if wrap and wrap.pre then runBody(wrap.header, region, "self, name, value", wrap.pre, name, value) end
    runAttributeHandler(region, name, value)
    local script, hook = region.scripts.OnAttributeChanged, region.hooks.OnAttributeChanged
    if script or hook then
        local depth = state.restricted
        state.restricted = 0
        if script then script(region, name, value) end
        if hook then hook(region, name, value) end
        state.restricted = depth
    end
end

-- A handle is no frame outside secure code: insecure code that gets one (an attribute, the value
-- OnAttributeChanged gets) can't use it.
-- One handle per frame, as in the game, so snippets can compare them.
local handleOf = setmetatable({}, { __mode = "k" })
local function frameHandle(region)
    if handleOf[region] then return handleOf[region] end
    local methods = {}
    local handle = setmetatable({}, {
        __index = function(_, key)
            if state.restricted == 0 then error("a frame handle used outside secure code: " .. tostring(key)) end
            return methods[key]
        end,
    })
    handles[handle], handleOf[region] = region, handle
    -- A frame set as an attribute by insecure code reads as nil here; a handle stays a handle, to
    -- insecure code too.
    function methods:GetAttribute(name)
        local value = region.attributes and region.attributes[name]
        if type(value) == "table" and not handles[value] then return nil end
        return value
    end
    function methods:SetAttribute(name, value)
        region.attributes[name] = value
        fireAttribute(region, name, value)
    end
    function methods:GetID() return region:GetID() end
    function methods:SetID(id) region:SetSecureID(id) end
    function methods:GetFrameRef(label)
        local ref = region.attributes and region.attributes["frameref-" .. label]
        return handles[ref] and ref or nil
    end
    function methods:GetName() return region.name end
    -- In combat only a protected parent has a handle.
    function methods:GetParent()
        local parent = region.parent
        if not parent or (state.combat and not parent.protected) then return nil end
        return frameHandle(parent)
    end
    function methods:RunAttribute(name, ...)
        return runBody(region, region, "self, ...", region.attributes[name], ...)
    end
    -- Bindings a snippet makes, owned by its frame: priority ones win over the others.
    function methods:SetBindingClick(priority, key, target, mouseButton)
        target = handles[target] or target
        local map = priority and state.priorityOverrides or state.overrides
        map[key] = { owner = region, command = "CLICK " .. (type(target) == "string" and target or target.name)
            .. ":" .. (mouseButton or "LeftButton") }
    end
    function methods:ClearBindings()
        for _, map in ipairs({ state.overrides, state.priorityOverrides }) do
            for key, entry in pairs(map) do
                if entry.owner == region then map[key] = nil end
            end
        end
    end
    function methods:Show() setShownSecurely(region, true) end
    function methods:Hide() setShownSecurely(region, false) end
    function methods:IsShown() return region.shown end
    function methods:IsVisible() return region:IsVisible() end
    function methods:GetWidth() return region.width end
    function methods:ClearAllPoints() region.points, region.center = {}, nil end
    -- Points are kept as the frame's middle, for GetCenter and GetMousePosition.
    function methods:SetPoint(point, relativeTo, relativePoint, x, y)
        assert(point == "CENTER", "only CENTER points")
        if relativeTo == "$cursor" then
            region.center = { state.cursorX, state.cursorY }
        else
            assert(relativeTo == "$parent" and relativePoint == "CENTER", "$cursor or the parent's CENTER")
            local parentX, parentY = region.parent:GetCenter()
            region.center = { parentX + (x or 0), parentY + (y or 0) }
        end
        region.points[#region.points + 1] = { point, relativeTo, relativePoint, x or 0, y or 0 }
    end
    -- The cursor relative to the frame, 0 to 1 across it, or nil outside it.
    function methods:GetMousePosition()
        local x = (state.cursorX - region.center[1]) / region.width + 0.5
        local y = (state.cursorY - region.center[2]) / region.height + 0.5
        if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
        return x, y
    end
    return handle
end

local function leaveSnippet(...)
    state.restricted = state.restricted - 1
    return ...
end

local function compile(body, env)
    if setfenv then return setfenv(assert(loadstring(body)), env) end
    return assert(load(body, "snippet", "t", env))
end

-- The restricted environment, one per header as in the game, with owner its handle. signature:
-- what the snippet is called with, which differs per kind of snippet.
function runBody(header, frame, signature, body, ...)
    header.snippetEnv = header.snippetEnv or {
        owner = frameHandle(header), math = math, string = string, tostring = tostring, tonumber = tonumber,
        strmatch = string.match, GetGamePadState = function() return state.gamepad end,
        HasAction = function(slot) return state.actions[slot] ~= nil end,
        -- A slot's kind of action: a macro has macro = true.
        GetActionInfo = function(slot)
            local action = state.actions[slot]
            return action and (action.macro and "macro" or "spell") or nil
        end,
        SecureCmdOptionParse = function(text)
            local unit = text:match("^%[@([^,]+),harm%]")
            return state.attackable and state.attackable[unit] and "1" or nil
        end,
    }
    local chunk = compile("return (function(" .. signature .. ")\n" .. body .. "\nend)(...)", header.snippetEnv)
    state.restricted = state.restricted + 1
    return leaveSnippet(chunk(frameHandle(frame), ...))
end

function runSnippet(header, frame, body, ...)
    return runBody(header, frame, "self, button, down", body, ...)
end

-- SecureHandlerAttributeTemplate: an attribute set, by insecure code out of combat or by a snippet in
-- combat too, runs the frame's _onattributechanged in secure code (not for the snippet attributes).
function runAttributeHandler(region, name, value)
    local body = region.attributes and region.attributes._onattributechanged
    if not body or name:sub(1, 1) == "_" then return end
    if not tostring(region.template or ""):find("SecureHandlerAttributeTemplate") then return end
    runBody(region, region, "self, name, value", body, name, value)
end

function Stubs.Handle(region) return frameHandle(region) end

-- What a state driver's conditions give now, in the game's order: [bonusbar:N], or a word from
-- state.macroConditions (Stubs.SetMacroCondition), several in a row meaning any of them, and a default.
local function conditionHolds(condition)
    local number = condition:match("^bonusbar:(%d)$")
    if number then return tonumber(number) == state.bonusBarOffset end
    return state.macroConditions[condition] == true
end

local function driverValue(conditions)
    for clause in conditions:gmatch("[^;]+") do
        local value = clause:match("%]%s*(%S+)%s*$")
        if not value then return _G.strtrim(clause) end
        for condition in clause:gmatch("%[([^%]]+)%]") do
            if conditionHolds(condition) then return value end
        end
    end
    return nil
end

-- Sets the state attribute, then runs the frame's _onstate- snippet in secure code, in combat too.
local function runDriver(driver)
    local value = driverValue(driver.conditions)
    if value == driver.value then return end
    driver.value = value
    local frame = driver.frame
    frame.attributes["state-" .. driver.id] = value
    local body = frame.attributes["_onstate-" .. driver.id]
    if body then
        runSnippet(frame, frame, "local stateid, newstate = button, down\n" .. body, driver.id, value)
    end
end
Stubs.RunStateDriver = runDriver

-- The game enters or leaves a stance: 0 for none, otherwise the bonus bar offset.
function Stubs.SetStance(offset)
    state.bonusBarOffset = offset
    refreshStanceBar()
    for _, driver in ipairs(state.stateDrivers) do runDriver(driver) end
end

-- A macro condition comes true or stops being so ("possessbar", "vehicleui"...), in combat too.
function Stubs.SetMacroCondition(condition, holds)
    state.macroConditions[condition] = holds
    for _, driver in ipairs(state.stateDrivers) do runDriver(driver) end
end

-- The game shows or hides one of OVERRIDE_BARS ("friendlyTargetingBar"...): LB or RB is held, say.
-- The frames on it get their OnShow and OnHide, as the game's would ("leftBar" hidden: empty, with
-- the game's setting to hide empty bars).
function Stubs.ShowGameBar(key, shown)
    setShownSecurely(_G.GamepadMainActionBarFrame.PageUnit.actionBars[key], shown)
end

-- The game's compact layout, set in Edit Mode (out of combat): every anchor on Bottom's, and only
-- the game's active bar shown, which stays Top (the trigger toggle drives the bars). false: the full
-- layout, all four shown.
function Stubs.SetCompactLayout(on)
    local frame = _G.GamepadMainActionBarFrame
    frame.useCompactLayout = on
    for _, key in ipairs(BAR_ORDER) do
        setShownSecurely(frame.PageUnit.actionBars[key], not on or key == "topBar")
    end
end

-- The game picks its active bar ("topBar", "leftBar"...) by the triggers held, in combat too, as
-- GamepadActionBarPageUnitMixin:SetActiveActionBar does: in the compact layout only that bar shows.
function Stubs.SetActiveBar(key)
    local unit = _G.GamepadMainActionBarFrame.PageUnit
    unit.activeBar = unit.actionBars[key]
    if _G.GamepadMainActionBarFrame.useCompactLayout then
        for _, other in ipairs(BAR_ORDER) do setShownSecurely(unit.actionBars[other], other == key) end
    end
    unit:TriggerEvent("ACTIVE_ACTION_BAR_UPDATED_EVENT")
end

-- The stance or possess bar ("stanceBar", "possessBar") takes a bar's place ("leftBar"...), as
-- GamepadOverrideBarMixin does: put on that bar's anchor, which it hides. nil gives it back.
function Stubs.OverrideGameBar(key, place)
    local unit = _G.GamepadMainActionBarFrame.PageUnit
    local override = unit.actionBars[key]
    if override.overriding then setShownSecurely(unit.actionBars[override.overriding], true) end
    override.overriding = place
    if place then
        override:SetParent(unit[ANCHORS[place]])
        setShownSecurely(unit.actionBars[place], false)
    end
    setShownSecurely(override, place ~= nil)
end

-- The special page, with the possess bar's setting on SpecialPageTopBar: the four bars hide and the
-- possess bar shows on Top's anchor. false: back to page 1.
function Stubs.ShowSpecialPage(on)
    local unit = _G.GamepadMainActionBarFrame.PageUnit
    state.cvars.GamepadPossessBarOverride = tostring(_G.Enum.GamepadPossessBarOverride.SpecialPageTopBar)
    for _, key in ipairs(BAR_ORDER) do setShownSecurely(unit.actionBars[key], not on) end
    unit.actionBars.possessBar:SetParent(unit.TopCenteredAnchor)
    setShownSecurely(unit.actionBars.possessBar, on)
end

-- A snippet run on a frame's handle (SecureHandlerExecute), as a secure header's own code runs.
function Stubs.Execute(frame, body, ...)
    return runSnippet(frame, frame, body, ...)
end

-- A secure attribute as SecureButton_GetModifiedAttribute finds it with the modifiers held.
local function modifiedAttribute(button, name, suffix)
    local attributes = button.attributes
    local prefix = (state.alt and "alt-" or "") .. (state.ctrl and "ctrl-" or "") .. (state.shift and "shift-" or "")
    for _, key in ipairs({ prefix .. name .. suffix, "*" .. name .. suffix, prefix .. name .. "*", "*" .. name .. "*", name }) do
        if attributes[key] ~= nil then return attributes[key] end
    end
    return nil
end

local SUFFIXES = { LeftButton = "1", RightButton = "2", MiddleButton = "3", Button4 = "4", Button5 = "5" }
local MENUS = { menu = true, togglemenu = true }

-- The other types the game's secure template acts on itself (SECURE_ACTIONS).
local GAME_TYPES = {}
for _, name in ipairs({ "actionbar", "actionrelease", "pet", "flyout", "multispell", "spell", "toy", "item",
    "equipmentset", "macro", "cancelaura", "leavevehicle", "destroytotem", "stop", "focus", "assist", "maintank",
    "mainassist", "attribute", "raidtarget", "worldmarker", "teleporthome", "returnhome", "visithouse", "outfit" }) do
    GAME_TYPES[name] = true
end

local function used(action)
    state.usedActions[#state.usedActions + 1] = action
end

-- The action the button's attributes give the click, with the unit it's used on: "spell:774 on
-- party1", "target on party1", "menu on party1". A click type clicks its clickbutton, as
-- Button:Click does (going up).
local function useAction(button, mouseButton)
    local suffix = SUFFIXES[mouseButton] or ("-" .. mouseButton)
    -- The game sends a click on an attackable unit to the button *harmbutton names; a nameplate's
    -- click doesn't go this way, and ignores it.
    if not button.SetNamePlateFrame and state.attackable
        and state.attackable[modifiedAttribute(button, "unit", suffix)] then
        mouseButton = modifiedAttribute(button, "harmbutton", suffix) or mouseButton
        suffix = SUFFIXES[mouseButton] or ("-" .. mouseButton)
    end
    local actionType = modifiedAttribute(button, "type", suffix)
    local unit = modifiedAttribute(button, "unit", suffix)
    local on = unit and (" on " .. unit) or ""
    local clicked = actionType == "macro" and modifiedAttribute(button, "macrotext", suffix)
    clicked = clicked and clicked:match("^/click (%S+) LeftButton true$")
    if clicked then
        -- A game button pressed from a macro, as its own binding presses it (a button that's only
        -- released does nothing, as it acts going down).
        for _, region in ipairs(state.regions) do
            if region.name == clicked then
                state.barClicks[#state.barClicks + 1] = region
                used(region:GetID())
            end
        end
    elseif actionType == "action" then
        used(modifiedAttribute(button, "action", suffix))
    elseif actionType == "click" then
        local delegate = modifiedAttribute(button, "clickbutton", suffix)
        if delegate then Stubs.SecureClick(delegate, false, mouseButton) end
    elseif actionType == "target" or MENUS[actionType] then
        used((MENUS[actionType] and "menu" or "target") .. on)
    elseif GAME_TYPES[actionType] then
        local value = modifiedAttribute(button, actionType, suffix)
        -- Forever ignores a mount's spell cast by its ID.
        if actionType == "spell" and type(value) == "number" and _G.C_MountJournal
            and _G.C_MountJournal.GetMountFromSpell(value) then return end
        used(actionType .. ":" .. tostring(value) .. on)
    elseif actionType then
        -- A type the game doesn't know: the handler on the button itself, if it has one.
        local handler = rawget(button, actionType)
        if type(handler) == "function" then handler(button, unit, mouseButton) end
    end
end

-- One half of a click on a secure action button, as a CLICK binding sends it (key down, then up):
-- the wrapped OnClick snippet, then the action, on the half useOnKeyDown picks (the game's default
-- is the key going down). Actions used go to state.usedActions: an action slot, or "spell:133",
-- "item:item:6948", "toy:54452", "macro:Name" for the other types, and "summon:6" or "dismiss" for
-- what a handler of ours asks of the mount journal.
function Stubs.SecureClick(button, down, mouseButton)
    mouseButton = mouseButton or "LeftButton"
    local wrap = button.wraps and button.wraps.OnClick
    if wrap then
        local result = runSnippet(wrap.header, button, wrap.pre, mouseButton, down)
        if result == false then return end
        if result ~= nil then mouseButton = tostring(result) end
    end
    local onDown = button.attributes.useOnKeyDown ~= false
    if onDown ~= (down == true) then return end
    useAction(button, mouseButton)
end

-- A click on a unit frame let go over it, as SecureUnitButton_OnClick takes it: the game's Click
-- Casting first (its spells, macros and pet actions win, recorded as "game:<actionID> on party1";
-- its Target and menu clicks read the attributes of the button they belong to), then the frame's
-- attributes. A Target or menu click the game doesn't bind does nothing.
function Stubs.ClickUnitFrame(frame, mouseButton)
    frame = state.rawFrames[frame] or frame
    mouseButton = mouseButton or "LeftButton"
    local types = _G.Enum.ClickBindingType
    local modifiers = (state.shift and 1 or 0) + (state.ctrl and 2 or 0) + (state.alt and 4 or 0)
    local kind = types.None
    for _, info in ipairs(state.clickBindings) do
        if info.button == mouseButton and info.modifiers == modifiers then
            kind = info.type
            if kind == types.Interaction then
                mouseButton = info.actionID == _G.Enum.ClickBindingInteraction.Target and "LeftButton" or "RightButton"
            elseif kind ~= types.None then
                return used("game:" .. info.actionID .. " on " .. frame.attributes.unit)
            end
        end
    end
    local actionType = modifiedAttribute(frame, "type", SUFFIXES[mouseButton] or ("-" .. mouseButton))
    if (actionType == "target" or MENUS[actionType]) and kind == types.None then return end
    useAction(frame, mouseButton)
end

-- A click with the mouse over a region, on the frame the game's hit test finds: the first one up
-- from there that takes clicks. A unit button acts on it; any other frame runs its OnMouseUp, if it
-- has one, and the click ends there.
function Stubs.ClickOver(region, mouseButton)
    region = state.rawFrames[region] or region
    while region and not region:IsMouseClickEnabled() do region = region:GetParent() end
    if not region then return end
    if region.clicks then return Stubs.ClickUnitFrame(region, mouseButton) end
    region:RunScript("OnMouseUp", mouseButton)
end

-- The mouse moving onto a frame or off it: its wrapped OnEnter or OnLeave snippet runs.
local function runWrap(frame, script)
    frame = state.rawFrames[frame] or frame
    local wrap = frame.wraps and frame.wraps[script]
    if wrap and wrap.pre then runSnippet(wrap.header, frame, wrap.pre) end
end
function Stubs.PointAt(frame) runWrap(frame, "OnEnter") end
function Stubs.PointAway(frame) runWrap(frame, "OnLeave") end

-- A unit frame the game's own secure code hides (no unit any more), in combat too: its wrapped
-- OnHide snippet runs, and those of the frames shown in it.
function Stubs.HideUnitFrame(frame)
    frame = state.rawFrames[frame] or frame
    local shown = {}
    for _, region in ipairs(descendants(frame)) do
        if region:IsVisible() then shown[#shown + 1] = region end
    end
    frame.shown = false
    for _, region in ipairs(shown) do runWrap(region, "OnHide") end
end

-- Holds Shift, Ctrl, Alt and the Mac's Cmd as named ("SHIFT", "CTRL", "ALT", "META"); none lets them
-- all go.
function Stubs.Hold(...)
    state.shift, state.ctrl, state.alt, state.meta = false, false, false, false
    for _, modifier in ipairs({ ... }) do
        state[({ SHIFT = "shift", CTRL = "ctrl", ALT = "alt", META = "meta" })[modifier]] = true
    end
end

-- A raid-style frame for the unit as the game makes it (through CompactUnitFrame_SetUpFrame).
function Stubs.NewRaidFrame(unit)
    local frame = newUnitButton(unit)
    _G.CompactUnitFrame_SetUpFrame(frame, noop)
    return frame
end

-- A raid-style frame like NewRaidFrame's that fails the spec when the addon writes a field on it.
-- Its size is a raid frame's, 72 by 36. Stubs.SetFrameUnit hands it to another unit.
function Stubs.NewGroupFrame(unit)
    local raw = newUnitButton(unit)
    raw.width, raw.height = 72, 36
    local frame = readOnly(raw, "group frame")
    _G.CompactUnitFrame_SetUpFrame(frame, noop)
    return frame
end

-- A nameplate's unit frame, set up as the raid-style frames are.
function Stubs.NewNamePlate(index)
    local frame = newRegion("Button", nil)
    frame.name, frame.unit = "NamePlate" .. index .. "UnitFrame", "nameplate" .. index
    _G.CompactUnitFrame_SetUpFrame(frame, noop)
    return frame
end

-- Forever's nameplate unit frame, from a pool: no name, and set up before it has its unit, as
-- NamePlateBaseMixin:ApplyFrameOptions does. It isn't protected, so attributes change in combat.
function Stubs.NewPooledNamePlate(index)
    local frame = newUnitButton(nil)
    frame.SetNamePlateFrame = noop
    frame.protected = false
    function frame:SetAttribute(attribute, value)
        if state.combat and self.protected then error("ADDON_ACTION_BLOCKED: SetAttribute in combat") end
        self.attributes[attribute] = value
    end
    _G.CompactUnitFrame_SetUpFrame(frame, noop)
    -- The base nameplate C_NamePlate hands out (its UnitFrame), the health bar's other key
    -- (HealthBarsContainer.healthBar) and the level box anchored right of it
    -- (Camelot/Blizzard_NamePlateLevelFrame.xml), 20 wide.
    frame.plate = newRegion("Frame", nil)
    frame.plate.UnitFrame = frame
    local container = frame.HealthBarsContainer
    container.healthBar = container.HealthBar
    local level = newRegion("Frame", frame)
    level:SetPoint("TOPLEFT", container.healthBar, "TOPRIGHT", 5, 3)
    level:SetPoint("BOTTOMLEFT", container.healthBar, "BOTTOMRIGHT", 5, -2)
    level:SetWidth(20)
    level:SetFrameLevel(50)
    level.playerLevelDiffIcon = level:CreateTexture()
    level.playerLevelDiffIcon:SetAtlas("ui-hud-nameplates-levelindicator")
    level.playerLevelDiffText = level:CreateFontString()
    level.playerLevelDiffText:SetFont("Fonts\\FRIZQT__.TTF", 9, "OUTLINE")
    frame.PlayerLevelDiffFrame = level
    Stubs.SetPlateUnit(frame, "nameplate" .. index)
    return frame
end

-- The pooled plate gets another unit, as the game does in combat too, and says so.
function Stubs.SetPlateUnit(frame, unit)
    if frame.plate then
        if frame.unit and state.plates[frame.unit] == frame.plate then state.plates[frame.unit] = nil end
        state.plates[unit] = frame.plate
    end
    frame.unit, frame.attributes.unit = unit, unit
    Stubs.Fire("NAME_PLATE_UNIT_ADDED", unit)
end

-- The pooled plate's unit goes away (out of range, dead and gone): the game says so, then takes
-- the plate back into its pool.
function Stubs.RemovePlate(frame)
    local unit = frame.unit
    Stubs.Fire("NAME_PLATE_UNIT_REMOVED", unit)
    state.plates[unit] = nil
    frame.unit, frame.attributes.unit = nil, nil
end

-- The player's place on an enemy's threat list (nil: off it), and the game's event for it.
function Stubs.SetThreat(unit, info)
    state.threat[unit] = info
    Stubs.Fire("UNIT_THREAT_LIST_UPDATE", unit)
end

-- Forever's arena frames, loaded on demand.
function Stubs.LoadArenaUI()
    for index = 1, 5 do newUnitButton("arena" .. index, "ArenaEnemyMatchFrame" .. index) end
    Stubs.Fire("ADDON_LOADED", "Blizzard_Deprecated_ArenaUI")
end

-- A unit frame of another addon, a secure unit button of its own.
function Stubs.NewUnitButton(unit, name)
    return newUnitButton(unit, name)
end

-- A key with an override binding that clicks a button, going down (true), up (false) or both (nil).
function Stubs.PressOverride(key, down)
    local entry = assert(state.priorityOverrides[key] or state.overrides[key], "an override binding for " .. key)
    local name, mouseButton = entry.command:match("^CLICK ([^:]+):(.+)$")
    local button = assert(_G[name], name)
    if down ~= false then Stubs.SecureClick(button, true, mouseButton) end
    if down ~= true then Stubs.SecureClick(button, false, mouseButton) end
end

-- A key bound to a secure button, pressed and let go.
function Stubs.PressKey(button)
    Stubs.SecureClick(button, true)
    Stubs.SecureClick(button, false)
end

function Stubs.SetCursor(x, y)
    state.cursorX, state.cursorY = x, y
end

-- A controller with its camera stick (the second) at x, y; nil for no controller.
function Stubs.SetStick(x, y)
    if x == nil then
        state.gamepad = nil
        return
    end
    state.gamepad = { stickCount = 2, sticks = {
        { x = 0, y = 0, len = 0 },
        { x = x, y = y, len = math.sqrt(x * x + y * y) },
    } }
end

-- The player's buffs become these ({ name, spellId, icon } each), and the game says so.
function Stubs.SetBuffs(buffs)
    state.buffs = buffs
    Stubs.Fire("UNIT_AURA", "player")
end

-- A unit's buffs become these ({ name, spellId, icon, sourceUnit, applications, duration,
-- expirationTime } each), and the game says so. The player's are state.buffs.
function Stubs.SetUnitBuffs(unit, buffs)
    if unit == "player" then state.buffs = buffs else state.unitBuffs[unit] = buffs end
    Stubs.Fire("UNIT_AURA", unit)
end

-- A group member's state changes (changes: { dead, offline, outOfRange }, false to undo one), and the
-- game says so: UNIT_HEALTH for death, UNIT_CONNECTION, UNIT_IN_RANGE_UPDATE.
function Stubs.SetMember(unit, changes)
    local member = state.members[unit] or {}
    state.members[unit] = member
    for key, value in pairs(changes) do member[key] = value end
    if changes.dead ~= nil then Stubs.Fire("UNIT_HEALTH", unit) end
    if changes.offline ~= nil then Stubs.Fire("UNIT_CONNECTION", unit, changes.offline ~= true) end
    if changes.outOfRange ~= nil then Stubs.Fire("UNIT_IN_RANGE_UPDATE", unit, changes.outOfRange ~= true) end
end

-- The character joins a group (true) or leaves it (false), and the game says so.
function Stubs.SetGroup(inGroup)
    state.inGroup = inGroup
    Stubs.Fire("GROUP_ROSTER_UPDATE")
end

-- The game hands a raid-style frame to another unit, as CompactUnitFrame_SetUnit does on a roster
-- change (the frame's unit field), and says the roster changed.
function Stubs.SetFrameUnit(frame, unit)
    rawset(state.rawFrames[frame] or frame, "unit", unit)
    Stubs.Fire("GROUP_ROSTER_UPDATE")
end

-- The hands' weapon buffs become these ({ [0] = main hand, [1] = off hand }), and the game says so.
function Stubs.SetWeaponBuffs(buffs)
    state.weaponBuffs = buffs
    Stubs.Fire("WEAPON_ENCHANT_CHANGED")
end

-- The player equips itemID in the inventory slot (nil: takes it off), and the game says so.
function Stubs.Equip(slot, itemID)
    state.equipped[slot] = itemID
    Stubs.Fire("PLAYER_EQUIPMENT_CHANGED", slot, itemID == nil)
end

-- The game keeps the player's buff data secret (true) or gives it again (false). No event says so.
function Stubs.WithholdAuras(withheld)
    state.aurasWithheld = withheld
end

-- The player's character changes (changes: { resting, mounted, dead, onTaxi, level, maxLevel }), and
-- the game fires event with its arguments, if one is given.
function Stubs.SetCharacter(changes, event, ...)
    for field, value in pairs(changes) do state[field] = value end
    if event then Stubs.Fire(event, ...) end
end

function Stubs.SetCombat(inCombat)
    state.combat = inCombat
    if not inCombat then
        Stubs.Fire("PLAYER_REGEN_ENABLED")
    end
end

-- Loads the saved variables (options, rings, the characters seen, click casting's bindings,
-- following bars), logs
-- in and lets every deferred change run.
function Stubs.Login(savedOptions, savedRings, savedCharacters, savedClickCast, savedFollowingBars)
    _G.QoLDB = (savedOptions or savedRings or savedCharacters or savedClickCast or savedFollowingBars)
        and { options = savedOptions, rings = savedRings, characters = savedCharacters, clickCast = savedClickCast,
            followingBars = savedFollowingBars } or nil
    Stubs.Fire("ADDON_LOADED", "QoL")
    Stubs.Fire("PLAYER_LOGIN")
    Stubs.Fire("PLAYER_ENTERING_WORLD")
    Stubs.RunTimers()
end

-- LibDBIcon-1.0 as another addon loads it, behind LibStub (which doesn't exist until this runs).
-- Like the library: Register makes a 31×31 button named LibDBIcon10_<name> on the minimap (or, with
-- db.hide, none until Show), placed at db.minimapPos (degrees, 225 when unset) once logged in
-- (PLAYER_LOGIN places every button), and fires LibDBIcon_IconCreated(button, name); Show, Hide,
-- Refresh and SetButtonToPosition place it on the minimap again; a drag (OnDragStart, OnDragStop)
-- writes db.minimapPos, Lock writes db.lock. Returns the library.
local DBICON_RADIUS = 105

function Stubs.LoadLibDBIcon()
    local G = _G
    local lib = { objects = {}, notCreated = {}, callbacks = {}, loggedIn = false }
    local libraries = { ["LibDBIcon-1.0"] = lib }
    G.LibStub = setmetatable({ minors = { ["LibDBIcon-1.0"] = 55 } }, {
        __call = function(_, major, silent)
            if not libraries[major] and not silent then error("Cannot find a library instance of " .. major) end
            return libraries[major]
        end,
    })
    local function updatePosition(button, position)
        local angle = math.rad(position or 225)
        button:ClearAllPoints()
        button:SetPoint("CENTER", G.Minimap, "CENTER", math.cos(angle) * DBICON_RADIUS,
            math.sin(angle) * DBICON_RADIUS)
    end
    local function onDragStart(self) self.isMouseDown = true end
    local function onDragStop(self)
        self.isMouseDown = false
        self.db.minimapPos = 90
        updatePosition(self, self.db.minimapPos)
    end
    local function createButton(name, object, db)
        local button = newRegion("Button", G.Minimap)
        button.name = "LibDBIcon10_" .. name
        G[button.name] = button
        button.dataObject, button.db = object, db
        button:SetSize(31, 31)
        button:SetFrameStrata("MEDIUM")
        button:SetFrameLevel(8)
        button:EnableMouse(true)
        button:RegisterForDrag("LeftButton")
        button:SetScript("OnDragStart", onDragStart)
        button:SetScript("OnDragStop", onDragStop)
        button:SetScript("OnClick", function(self, mouseButton)
            if object.OnClick then object.OnClick(self, mouseButton) end
        end)
        lib.objects[name] = button
        if lib.loggedIn then
            updatePosition(button, db.minimapPos)
            button:SetShown(not db.hide)
        end
        for _, callback in ipairs(lib.callbacks.LibDBIcon_IconCreated or {}) do
            callback("LibDBIcon_IconCreated", button, name)
        end
        return button
    end
    -- CallbackHandler's: a function method is called with the event's name, then its arguments.
    function lib.RegisterCallback(_, event, method)
        lib.callbacks[event] = lib.callbacks[event] or {}
        table.insert(lib.callbacks[event], method)
    end
    function lib:Register(name, object, db)
        db = db or {}
        if db.hide then
            self.notCreated[name] = { object, db }
        else
            createButton(name, object, db)
        end
    end
    function lib:GetMinimapButton(name) return self.objects[name] end
    function lib:IsRegistered(name) return self.objects[name] ~= nil or self.notCreated[name] ~= nil end
    function lib:GetButtonList()
        local list = {}
        for name in pairs(self.objects) do list[#list + 1] = name end
        return list
    end
    function lib:Show(name)
        local waiting = self.notCreated[name]
        if waiting then
            self.notCreated[name] = nil
            createButton(name, waiting[1], waiting[2])
        end
        local button = self.objects[name]
        if button then
            button:Show()
            updatePosition(button, button.db.minimapPos)
        end
    end
    function lib:Hide(name)
        if self.objects[name] then self.objects[name]:Hide() end
    end
    function lib:Refresh(name, db)
        local button = self.objects[name]
        if not button then return end
        if db then button.db = db end
        updatePosition(button, button.db.minimapPos)
        button:SetShown(not button.db.hide)
    end
    function lib:SetButtonToPosition(button, position)
        updatePosition(self.objects[button] or button, position)
    end
    function lib:Lock(name)
        local button = self.objects[name]
        if button then
            button.db.lock = true
            button:SetScript("OnDragStart", nil)
            button:SetScript("OnDragStop", nil)
        end
    end
    -- Its own frame, which places the buttons on PLAYER_LOGIN.
    local events = newRegion("Frame", G.UIParent)
    events:RegisterEvent("PLAYER_LOGIN")
    events:SetScript("OnEvent", function()
        lib.loggedIn = true
        for _, button in pairs(lib.objects) do
            updatePosition(button, button.db.minimapPos)
            button:SetShown(not button.db.hide)
        end
    end)
    return lib
end

-- An addon's minimap button made through LibDBIcon (Stubs.LoadLibDBIcon first): its data object's
-- OnClick records the clicks in state.addonButtonClicks. Returns the button (nil while db.hide).
function Stubs.NewAddonButton(name, db)
    local lib = _G.LibStub("LibDBIcon-1.0")
    state.addonButtonClicks = state.addonButtonClicks or {}
    lib:Register(name, { type = "launcher", icon = 136000 + #lib:GetButtonList(),
        OnClick = function(_, mouseButton) table.insert(state.addonButtonClicks, { name, mouseButton }) end }, db)
    return lib:GetMinimapButton(name)
end

-- A minimap button an addon makes itself, without LibDBIcon (Zygor's, CheapUpgrades'): a frame of
-- options.kind ("Button") named name, on the frame named options.parent ("Minimap"), options.width ×
-- options.height (32 × 32), at options.point ({ "CENTER", nil, "CENTER", 52, -80 }; a nil frame is the
-- minimap), whose global the addon
-- options.addon set (options.blizzard: the game's own frame). options.title: that addon's TOC title.
-- Movable and dragged with the left button by StartMoving, as Zygor's; its clicks go to
-- state.addonButtonClicks as { name, button }. options.at = "login": the addon makes it on
-- PLAYER_LOGIN, in a handler that runs after QoL's (its frame is made after QoL's). Returns the
-- button, or nil until it is made.
function Stubs.NewOwnAddonButton(name, options)
    options = options or {}
    local G = _G
    state.addonButtonClicks = state.addonButtonClicks or {}
    if options.addon and options.title then state.addonTitles[options.addon] = options.title end
    local function make()
        local button = newRegion(options.kind or "Button", G[options.parent or "Minimap"])
        button.name = name
        G[name] = button
        if not options.blizzard then state.taint[name] = options.addon or "SomeAddon" end
        button:SetSize(options.width or 32, options.height or 32)
        button:SetFrameStrata("MEDIUM")
        button:SetFrameLevel(8)
        button:SetMovable(true)
        button:EnableMouse(true)
        button:RegisterForDrag("LeftButton")
        button:SetScript("OnDragStart", function(self) self:StartMoving() end)
        button:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
        button:SetScript("OnClick", function(_, mouseButton)
            table.insert(state.addonButtonClicks, { name, mouseButton })
        end)
        local point = options.point or { "CENTER", nil, "CENTER", 52, -80 }
        button:SetPoint(point[1], point[2] or G.Minimap, point[3], point[4], point[5])
        return button
    end
    if options.at ~= "login" then return make() end
    local events = newRegion("Frame", G.UIParent)
    events:RegisterEvent("PLAYER_LOGIN")
    events:SetScript("OnEvent", function(self)
        self:UnregisterEvent("PLAYER_LOGIN")
        make()
    end)
    return nil
end

-- The parts of the Settings API the panel uses, recording what was registered. Call before Login.
function Stubs.InstallSettings()
    local api = { settings = {}, controls = {}, categories = {}, headers = {} }

    local function newInitializer(setting, control, extra)
        local initializer = { setting = setting, control = control }
        for key, value in pairs(extra or {}) do initializer[key] = value end
        function initializer:SetParentInitializer(parent, predicate)
            self.parent, self.predicate = parent, predicate
        end
        api.controls[#api.controls + 1] = initializer
        if setting then setting.initializer = initializer end
        return initializer
    end

    local function newCategory(name, parent, frame)
        local category = { name = name, parent = parent, frame = frame, id = #api.categories + 100, headers = {} }
        function category:GetID() return self.id end
        local layout = {
            AddInitializer = function(_, initializer)
                if initializer.header then category.headers[#category.headers + 1] = initializer.header end
            end,
        }
        api.categories[#api.categories + 1] = category
        return category, layout
    end

    _G.Settings = {
        VarType = { Boolean = "boolean", String = "string", Number = "number" },
        -- The game's own settings, by variable: state.settingValues.
        GetValue = function(variable) return state.settingValues[variable] end,
        RegisterVerticalLayoutCategory = function(name) return newCategory(name) end,
        RegisterVerticalLayoutSubcategory = function(parent, name) return newCategory(name, parent) end,
        RegisterCanvasLayoutCategory = function(frame, name) return newCategory(name, nil, frame) end,
        RegisterCanvasLayoutSubcategory = function(parent, frame, name) return newCategory(name, parent, frame) end,
        RegisterProxySetting = function(category, variable, varType, name, default, get, set)
            assert(api.settings[variable] == nil, "setting registered twice: " .. variable)
            local setting = { category = category, variable = variable, varType = varType, name = name,
                default = default, get = get, set = set }
            api.settings[variable] = setting
            return setting
        end,
        CreateCheckbox = function(_, setting, tooltip) return newInitializer(setting, "checkbox", { tooltip = tooltip }) end,
        CreateSlider = function(_, setting, options, tooltip)
            return newInitializer(setting, "slider", { options = options, tooltip = tooltip })
        end,
        CreateSliderOptions = function(minValue, maxValue, rate)
            local options = { minValue = minValue, maxValue = maxValue, rate = rate }
            function options:SetLabelFormatter(_, formatter) self.formatter = formatter end
            return options
        end,
        CreateColorSwatch = function(_, setting, tooltip) return newInitializer(setting, "color", { tooltip = tooltip }) end,
        CreateDropdown = function(_, setting, options, tooltip)
            return newInitializer(setting, "dropdown", { options = options, tooltip = tooltip })
        end,
        CreateControlTextContainer = function()
            local container = { data = {} }
            function container:Add(value, label) table.insert(self.data, { value = value, label = label }) end
            function container:GetData() return self.data end
            return container
        end,
        RegisterAddOnCategory = function(category) api.registered = category end,
        OpenToCategory = function(id) api.opened = id end,
    }
    _G.CreateSettingsListSectionHeaderInitializer = function(text, tooltip) return { header = text, tooltip = tooltip } end
    return api
end

-- Puts a unit in the world (info: isPlayer, treatAsPlayer, class), or removes it with nil.
function Stubs.SetUnit(unit, info)
    state.units[unit] = info
end

-- The player frame's raw fields (state, activeAlternatePowerBar, classPowerBar, ...), for tests to
-- change the way Blizzard does.
function Stubs.PlayerFrame()
    return state.playerFrame
end

-- Blizzard draws the player frame again (PlayerFrame_UpdateArt, on entering the world and on the
-- vehicle events): the player's or a vehicle's art, which sets the threat glow's atlas and place.
function Stubs.DrawPlayerFrame(vehicle)
    local frame = state.playerFrame
    frame.state = vehicle and "vehicle" or "player"
    local container = frame.PlayerFrameContainer
    container.FrameFlash:SetAtlas(GLOW_ATLAS[frame.state])
    local offset = GLOW_OFFSET[frame.state]
    container.FrameFlash:SetPoint("CENTER", container, "CENTER", offset[1], offset[2])
end

-- The raw state of a unit frame's health bar (unit, color, desaturated), by frame name. Tests
-- change bar.unit here, the way Blizzard switches the player frame to a vehicle.
function Stubs.HealthBar(frameName)
    return state.healthBars[frameName]
end

-- The game moves a unit frame's health bar to a new health value, as its OnUpdate does.
function Stubs.SetHealth(frameName, value)
    local raw = state.healthBars[frameName]
    raw.SetValue(raw.bar, value)
end

-- The client hasn't loaded the item's info yet: C_Item.GetItemInfo returns nothing for it.
function Stubs.UnloadItem(itemID)
    state.unloadedItems[itemID] = true
end

-- The client loads the item's info, as after a request, and says so.
function Stubs.LoadItem(itemID)
    state.unloadedItems[itemID] = nil
    Stubs.Fire("GET_ITEM_INFO_RECEIVED", itemID, true)
end

local function slotInfo(item)
    return {
        itemID = item.itemID, quality = item.quality, stackCount = item.count or 1,
        hasNoValue = item.hasNoValue or false, isLocked = item.isLocked or false,
        inSet = item.inSet, unsellable = item.unsellable,
    }
end

-- The whole bag contents: items ={ { bag, slot, itemID, quality, count, price, hasNoValue, inSet, unsellable } }.
-- inSet: what the game answers to whether the slot's item is in an equipment set (may be SECRET).
-- unsellable: the merchant never takes it, though nothing says so.
function Stubs.SetBags(items)
    state.bags = {}
    for bag = 0, 5 do state.bags[bag] = { size = 16 } end
    for _, item in ipairs(items) do
        state.bags[item.bag][item.slot] = slotInfo(item)
        state.prices[item.itemID] = item.price
        state.qualities[item.itemID] = item.quality
    end
end

-- One slot's item changes, as when something is bought back or moved: fields as in Stubs.SetBags, nil
-- to empty it. The bags say so.
function Stubs.SetSlot(bag, slot, item)
    state.bags[bag][slot] = item and slotInfo(item) or nil
    Stubs.Fire("BAG_UPDATE_DELAYED")
end

-- The player excludes the bag (0: the backpack) from junk selling in its menu.
function Stubs.ExcludeBag(bag)
    state.excludedBags[bag] = true
end

-- The game's "Combine bags" setting turned off, or on again.
function Stubs.SetSeparateBags(separate)
    state.combinedBags = not separate
end

-- A bag collapsed or opened again in the controller interface's bags: the game generates the frame's
-- buttons anew while it's open.
function Stubs.CollapseBag()
    ContainerFrame_GenerateFrame(ContainerFrameCombinedBags, 0, 0)
end

-- Turns to a page of the bank.
function Stubs.TurnBankPage(page)
    BankPanel.itemButtonPool:ReleaseAll()
    for _, place in ipairs(state.bankPages[page]) do
        local button = BankPanel.itemButtonPool:Acquire()
        button.bankTabID, button.containerSlotID = place[1], place[2]
        button:Show()
    end
    if state.retailBank then
        Stubs.TriggerRegistry("panel:NewBankTabSelected", page)
    else
        Stubs.TriggerRegistry("BankPanelMixin.PageInfoChanged", page)
    end
end

-- Opens the bank on its first page.
function Stubs.OpenBank()
    BankFrame:Show()
    Stubs.TurnBankPage(1)
    Stubs.Fire("BANKFRAME_OPENED")
end

function Stubs.CloseBank()
    BankFrame:Hide()
    Stubs.Fire("BANKFRAME_CLOSED")
end

-- Packed item locations, as C_EquipmentSet.GetItemLocations gives them (Constants.lua). A bank bag's
-- number starts after the bags carried.
function Stubs.BagLocation(bag, slot) return 0x300000 + bag * 0x100 + slot end
function Stubs.BankLocation(bag, slot) return 0x600000 + (bag - NUM_TOTAL_EQUIPPED_BAG_SLOTS) * 0x100 + slot end
function Stubs.WornLocation(slot) return 0x100000 + slot end

-- Blizzard's EditModeSystemMixin:UpdateClampOffsets: the frame's clamp insets go from its edges to
-- its selection box's.
function Stubs.EditModeClamp(frame)
    local selection = frame.Selection
    frame:SetClampRectInsets(selection:GetLeft() - frame:GetLeft(), selection:GetRight() - frame:GetRight(),
        selection:GetTop() - frame:GetTop(), selection:GetBottom() - frame:GetBottom())
end

-- An Edit Mode frame at left, bottom with a size, its selection box `margin` bigger on every side
-- (smaller for a negative one), and Edit Mode's clamp. clampSets counts the SetClampRectInsets calls.
-- Like the game's, its own ClearAllPoints and SetPoint sit in its metatable, and Edit Mode puts Lua
-- of its own over both (EditModeSystemMixin:OnSystemLoad), counted in overrideCalls. anchorings
-- counts the own ClearAllPoints calls. The game lays a frame out only after its anchors changed
-- (Stubs.RenderEditMode, at the end of a drawn frame): laidOutUnder is the clamp it was laid out
-- under, so whether the clamp let it past the edge.
function Stubs.NewEditModeFrame(left, bottom, width, height, margin, protected)
    local frame = newRegion("Frame", _G.UIParent)
    frame.protected = protected
    frame.Selection = newRegion("Frame", frame)
    frame.rect = { left, bottom, width, height }
    frame.Selection.rect = { left - margin, bottom - margin, width + 2 * margin, height + 2 * margin }
    for _, region in ipairs({ frame, frame.Selection }) do
        function region:GetLeft() return self.rect[1] end
        function region:GetBottom() return self.rect[2] end
        function region:GetRight() return self.rect[1] + self.rect[3] end
        function region:GetTop() return self.rect[2] + self.rect[4] end
    end
    frame.clamp, frame.clampSets = { 0, 0, 0, 0 }, 0
    function frame:SetClampRectInsets(l, r, t, b)
        if state.combat and self.protected then
            error("ADDON_ACTION_BLOCKED: SetClampRectInsets on a protected frame in combat")
        end
        self.clamp = { l, r, t, b }
        self.clampSets = self.clampSets + 1
    end
    function frame:GetClampRectInsets() return self.clamp[1], self.clamp[2], self.clamp[3], self.clamp[4] end

    local ownSetPoint, ownClearAllPoints = frame.SetPoint, frame.ClearAllPoints
    local methods = setmetatable({}, getmetatable(frame))
    function methods.SetPoint(self, ...)
        ownSetPoint(self, ...)
        self.layoutDirty = true
    end
    function methods.ClearAllPoints(self)
        ownClearAllPoints(self)
        self.layoutDirty = true
        self.anchorings = self.anchorings + 1
    end
    setmetatable(frame, { __index = methods })
    frame.anchorings, frame.overrideCalls = 0, 0
    function frame:SetPoint(...)
        self.overrideCalls = self.overrideCalls + 1
        methods.SetPoint(self, ...)
    end
    function frame:ClearAllPoints()
        self.overrideCalls = self.overrideCalls + 1
        methods.ClearAllPoints(self)
    end

    methods.SetPoint(frame, "BOTTOMLEFT", _G.UIParent, "BOTTOMLEFT", left, bottom)
    table.insert(_G.EditModeManagerFrame.registeredSystemFrames, frame)
    Stubs.EditModeClamp(frame)
    Stubs.RenderEditMode()
    return frame
end

-- The game lays out the Edit Mode frames whose anchors changed, under the clamp they have now.
function Stubs.RenderEditMode()
    for _, frame in ipairs(_G.EditModeManagerFrame.registeredSystemFrames) do
        if frame.layoutDirty then
            frame.layoutDirty = false
            frame.laidOutUnder = { frame.clamp[1], frame.clamp[2], frame.clamp[3], frame.clamp[4] }
        end
    end
end

-- Edit Mode applies a layout to a frame (EditModeSystemMixin:UpdateSystem): ApplySystemAnchor
-- anchors it again with Edit Mode's SetPoint, then UpdateClampOffsets.
function Stubs.ApplyEditModeLayout(frame)
    local points = {}
    for index = 1, frame:GetNumPoints() do points[index] = { frame:GetPoint(index) } end
    frame:ClearAllPoints()
    for _, point in ipairs(points) do frame:SetPoint(unpack(point)) end
    Stubs.EditModeClamp(frame)
end

-- Edit Mode opens: Blizzard highlights every frame, which sets its clamp again, then tells
-- EventRegistry. Draw frames with Stubs.NextFrame while it's open (Stubs.RunTimers would never end).
function Stubs.OpenEditMode()
    local manager = _G.EditModeManagerFrame
    manager:Show()
    for _, frame in ipairs(manager.registeredSystemFrames) do Stubs.EditModeClamp(frame) end
    Stubs.TriggerRegistry("EditMode.Enter")
    Stubs.RenderEditMode()
end

-- Edit Mode closes: RevertAllChanges applies the saved layout again, then EventRegistry hears of it,
-- and the game draws the frame.
function Stubs.CloseEditMode()
    local manager = _G.EditModeManagerFrame
    for _, frame in ipairs(manager.registeredSystemFrames) do Stubs.ApplyEditModeLayout(frame) end
    manager:Hide()
    Stubs.TriggerRegistry("EditMode.Exit")
    Stubs.RenderEditMode()
end

return Stubs
