local _, ns = ...
local L = ns.L
local Options = ns.Options

-- A page of the settings window (UI/SettingsWindow.lua) with the options in two columns, or in rows
-- across the whole page ("wide", for sliders). It looks like the game's own settings pages: the
-- title with a Defaults button, section headers, and each option as its name with a checkbox, a
-- dropdown, a slider, a color swatch or a text box, from the game's own templates, a key binding's
-- two keys, as in the game's Key Bindings, or a button that opens something. A few lines of text can
-- say what a page's options are for. Every name uses the same font; an option that belongs to
-- another one sits indented below it and is greyed out while it can't apply. A page that is one
-- thing of its own below its title (the rings' editor) can have its switch in the title bar instead
-- of the Defaults button ("title"). A table across the page sets the same few things for each of a
-- list of things (the minimap's elements, the action bars): a line each, a column for each thing it
-- sets, with checkboxes, dropdowns and number boxes with arrows. A page's own rows fit the window;
-- what's below the title scrolls once a list the player adds to (a table's lines) makes it too long.
--
-- A row with a value (all but a key binding and a button) gets, sets and resets it with functions
-- of its own, so the page and its Defaults button needn't know where the value is kept. An option's
-- row keeps it in ns.Options, and the page follows Options:Watch, so it also shows changes made
-- elsewhere; a row can be backed by something else instead. The window parents and shows the page,
-- and refreshes it when it does.
local Page = {}
Page.__index = Page
ns.SettingsPage = Page

local MARGIN = 8          -- between the page's sides and the columns
local GUTTER = 24         -- between the two columns
local TOP = 54            -- the title bar above the columns
local HEADER_HEIGHT = 36
local SECTION_GAP = 16    -- above a section that follows another one, so each reads as a group
local ROW_HEIGHT = 26
local LABEL_X = 7         -- names start where the section titles do
local INDENT = 15
local LABEL_GAP = 8       -- between a name and its control
local DROPDOWN_WIDTH = 160
local SLIDER_WIDTH = 250
local SLIDER_VALUE_ROOM = 50 -- right of a slider in a column, for its value
local NUMBER_WIDTH = 36      -- a slider's box for its value, in that room
local BOX_ART_LEFT = 5       -- InputBoxTemplate's left edge art reaches this far left of the box
local WIDE_CONTROL_X = -80   -- in a wide row the control starts there from the middle, as on the game's list
local TITLE_ROW_Y, TITLE_ROW_RIGHT, TITLE_ROW_WIDTH = 14, 28, 300 -- an option in the title bar
local STEP_WIDTH = 14       -- an arrow of a number field, around the game's slider arrow
local FIELD_WIDTH = 2 * STEP_WIDTH + BOX_ART_LEFT + NUMBER_WIDTH
local CELL_GAP = 10         -- between a table's columns
local LINE_ICON_SIZE = 18   -- an icon before a table line's name
local REMOVE_SIZE = 16      -- a table line's X
local REMOVE_ATLAS = "common-icon-redx"
local KEY_WIDTH, KEY_HEIGHT = 160, 22 -- a key binding's buttons, as in the game's Key Bindings
local BUTTON_WIDTH, BUTTON_HEIGHT = 160, 22
local BUTTON_MIN_WIDTH = 96  -- a row's button with a short text, as wide as Defaults
local BUTTON_TEXT_ROOM = 40  -- around a row's button text, for the button art's ends
local RESET_WIDTH = 96   -- a row's Reset button, at the end of a wide row (as wide as Defaults)
local TEXT_WIDTH, TEXT_HEIGHT = 160, 20
local TEXT_TOP = 12      -- above a paragraph, between it and the title's divider
local CONFIRM_SECONDS = 3
local SCROLL_BAR_X, SCROLL_BAR_Y = -7, -2 -- the scroll bar, in the margin right of the rows
-- The room the settings window gives a page (as the game's settings do): its rows have to fit, but for
-- the lines the player adds, checked by the tests.
Page.MAX_HEIGHT = 600
-- Where the rows start, below the title and its divider.
Page.TOP = TOP
-- A number field's width, for a table's column of them.
Page.NUMBER_FIELD_WIDTH = FIELD_WIDTH

-- Key binding rows: the frame of ours that takes the keyboard while a button waits for a key, and
-- { control, slot } of that button.
local listener, waiting

local function fontColor(color, r, g, b)
    if color and color.GetRGB then return { color:GetRGB() } end
    return { r, g, b }
end

local function playToggle(checked)
    if PlaySound and SOUNDKIT then
        PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    end
end

local function showTooltip(owner, title, text)
    if not text then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1)
    GameTooltip:AddLine(text, nil, nil, nil, true)
    GameTooltip:Show()
end

local function hideTooltip()
    GameTooltip:Hide()
end

------------------------------------------------------------------------------------------------
-- The page

-- options: defaults (false for a page without a Defaults button).
function Page.New(title, options)
    local frame = CreateFrame("Frame")
    frame:Hide()
    local page = setmetatable({ title = title, frame = frame, controls = {}, headers = {}, texts = {}, keys = {},
        tables = {}, y = { left = 0, right = 0 } }, Page)

    local titleText = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
    titleText:SetPoint("TOPLEFT", frame, "TOPLEFT", 7, -22)
    titleText:SetJustifyH("LEFT")
    titleText:SetText(title)

    local divider = frame:CreateTexture(nil, "ARTWORK")
    divider:SetAtlas("Options_HorizontalDivider", true)
    divider:SetPoint("TOP", frame, "TOP", 0, -50)

    if not (options and options.defaults == false) then page:CreateDefaultsButton() end

    -- Leaving the page (or closing the window) stops waiting for a key.
    frame:HookScript("OnHide", function()
        if waiting and waiting.control.page == page then page:StopWaiting() end
        page:Say(nil)
    end)
    Options:Watch(function(key) return page.keys[key] ~= nil end, function()
        if frame:IsVisible() then page:Refresh() end
    end)
    return page
end

-- Resets the page's rows after a second click: the game asks before resetting too, with a
-- dialog of its own that addons can't use without spreading taint.
function Page:CreateDefaultsButton()
    local button = CreateFrame("Button", nil, self.frame, "UIPanelButtonTemplate")
    button:SetSize(96, 22)
    button:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -36, -16)
    local text = SETTINGS_DEFAULTS or L.DEFAULTS
    button:SetText(text)
    -- clicks counts the first clicks, so a timer only ends the confirmation it was started for.
    local confirming, clicks = false, 0
    local function stop()
        confirming = false
        button:SetText(text)
    end
    button:SetScript("OnClick", function()
        if confirming then
            stop()
            self:SetDefaults()
            return
        end
        confirming, clicks = true, clicks + 1
        local this = clicks
        button:SetText(L.DEFAULTS_CONFIRM)
        C_Timer.After(CONFIRM_SECONDS, function()
            if confirming and clicks == this then stop() end
        end)
    end)
    button:SetScript("OnEnter", function() showTooltip(button, text, L.DEFAULTS_TIP) end)
    button:SetScript("OnLeave", hideTooltip)
    self.frame:SetScript("OnHide", stop)
    self.defaultsButton = button
end

-- Each row's reset gets a table the rows share for this one click, so that rows which reset the
-- same thing (a game slider) do it once.
function Page:SetDefaults()
    local done = {}
    for _, control in ipairs(self.controls) do
        if control.reset then control.reset(done) end
    end
    self:Refresh()
end

-- Shows the rows' values, greys out what can't apply and hides a table's cells and lines that don't.
function Page:Refresh()
    for _, text in ipairs(self.texts) do
        if text.shown then text.string:SetShown(text.shown()) end
    end
    local normal = fontColor(NORMAL_FONT_COLOR, 1, 0.82, 0)
    local grey = fontColor(GRAY_FONT_COLOR, 0.5, 0.5, 0.5)
    local white = fontColor(HIGHLIGHT_FONT_COLOR, 1, 1, 1)
    for _, control in ipairs(self.controls) do
        local enabled = control.enabled == nil or control.enabled() == true
        local color = enabled and normal or grey
        if control.shown then control.row:SetShown(control.shown()) end
        -- A table's cell has its line's name.
        if control.text then
            control.text:SetText(control.name())
            control.text:SetTextColor(color[1], color[2], color[3])
        end
        control.widget:SetEnabled(enabled)
        if control.kind == "checkbox" then
            control.widget:SetChecked(control.get() == true)
        elseif control.kind == "slider" then
            control.refreshing = true
            control.widget:SetValue(control.get())
            control.refreshing = false
        elseif control.kind == "color" then
            control.widget:SetColorRGB(Page.ParseColor(control.get()))
            control.widget:SetAlpha(enabled and 1 or 0.5)
        elseif control.kind == "binding" then
            control.refreshKeys(enabled)
        elseif control.kind == "dropdown" then
            control.widget:GenerateMenu()
        end
        if control.resetButton then
            control.resetButton:SetEnabled(enabled and not (control.isDefault and control.isDefault()))
        end
        if control.box then
            -- A disabled box doesn't grey its text itself.
            local boxColor = enabled and white or grey
            control.box:SetEnabled(enabled)
            control.box:SetTextColor(boxColor[1], boxColor[2], boxColor[3])
            if not control.box:HasFocus() then control.box:SetText(control.boxCurrent()) end
        end
    end
    for _, settingsTable in ipairs(self.tables) do settingsTable:Layout() end
    self:FitBody()
end

-- How far down the columns reach in the body. page.y holds it for each column.
local function bodyBottom(page)
    return math.max(page.y.left, page.y.right)
end

-- How far down the page reaches, with the room its tables keep for lines that don't show.
function Page:Height()
    return TOP + bodyBottom(self)
end

-- Lets both columns go on at the same height (for sections that belong side by side).
function Page:Align()
    local y = bodyBottom(self)
    self.y.left, self.y.right = y, y
end

------------------------------------------------------------------------------------------------
-- The body: everything below the title, in a scroll frame. It's a real ScrollFrame because Forever's
-- controller navigation scrolls one with the right stick (the window tells it which) and its cursor
-- keeps to the rows in view. A page without rows below its title (the rings' and the bindings'
-- editors) has none.

local function bodyOf(page)
    if page.body then return page.body end
    local Window, frame = ns.SettingsWindow, page.frame
    local scroll = CreateFrame("ScrollFrame", nil, frame, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -TOP)
    scroll:SetSize(Window.PAGE_WIDTH, Window.PAGE_HEIGHT - TOP)
    -- The flavor's own scroll bar, from the template.
    local bar = scroll.ScrollBar
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", SCROLL_BAR_X, SCROLL_BAR_Y)
    bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", SCROLL_BAR_X, -SCROLL_BAR_Y)
    bar:SetHideIfUnscrollable(true)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(Window.PAGE_WIDTH, 1)
    scroll:SetScrollChild(body)
    scroll:EnableMouseWheel(true)
    -- Over the title too.
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) scroll:GetScript("OnMouseWheel")(scroll, delta) end)
    page.scroll, page.body = scroll, body
    return body
end

-- Makes the body as high as what it shows: without the room a table at its end keeps for lines that
-- don't show. The page stays where it was scrolled to, moved up only as far as it got shorter.
function Page:FitBody()
    if not self.body then return end
    local height, last = bodyBottom(self), self.tables[#self.tables]
    if last and last.bottom == height then height = last.shownBottom end
    self.body:SetHeight(height)
    self.scroll:UpdateScrollChildRect()
    local furthest = math.max(0, height - self.scroll:GetHeight())
    if self.scroll:GetVerticalScroll() > furthest then self.scroll:SetVerticalScroll(furthest) end
end

function Page:ScrollToTop()
    if self.scroll then self.scroll:SetVerticalScroll(0) end
end

------------------------------------------------------------------------------------------------
-- Rows

-- column: "left", "right", "wide" (across both, below what either holds so far) or "title" (in the
-- title bar).
local function newRow(page, column, height)
    if column == "title" then
        local row = CreateFrame("Frame", nil, page.frame)
        -- In the title bar, where the other pages have their Defaults button; the rows below don't move.
        -- A second one goes to the left of the first.
        local right = TITLE_ROW_RIGHT + (page.titleRows or 0) * TITLE_ROW_WIDTH
        page.titleRows = (page.titleRows or 0) + 1
        row:SetPoint("TOPRIGHT", page.frame, "TOPRIGHT", -right, -TITLE_ROW_Y)
        row:SetSize(TITLE_ROW_WIDTH, height)
        return row
    end
    local body = bodyOf(page)
    local row = CreateFrame("Frame", nil, body)
    if column == "wide" then
        local y = bodyBottom(page)
        row:SetPoint("TOPLEFT", body, "TOPLEFT", MARGIN, -y)
        row:SetPoint("TOPRIGHT", body, "TOPRIGHT", -MARGIN, -y)
        row:SetHeight(height)
        page.y.left, page.y.right = y + height, y + height
        return row
    end
    local y = page.y[column]
    if column == "left" then
        row:SetPoint("TOPLEFT", body, "TOPLEFT", MARGIN, -y)
        row:SetPoint("TOPRIGHT", body, "TOP", -GUTTER / 2, -y)
    else
        row:SetPoint("TOPLEFT", body, "TOP", GUTTER / 2, -y)
        row:SetPoint("TOPRIGHT", body, "TOPRIGHT", -MARGIN, -y)
    end
    row:SetHeight(height)
    page.y[column] = y + height
    return row
end

-- Leaves SECTION_GAP free in a column (in "wide", below both) that already has rows.
local function sectionGap(page, column)
    if column == "wide" then
        local y = bodyBottom(page)
        if y > 0 then page.y.left, page.y.right = y + SECTION_GAP, y + SECTION_GAP end
    elseif page.y[column] and page.y[column] > 0 then
        page.y[column] = page.y[column] + SECTION_GAP
    end
end

function Page:Header(column, text, tooltip)
    sectionGap(self, column)
    local row = newRow(self, column, HEADER_HEIGHT)
    local title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    title:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", LABEL_X, 8)
    title:SetPoint("RIGHT", row, "RIGHT")
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText(text)
    if tooltip then
        row:EnableMouse(true)
        row:SetScript("OnEnter", function() showTooltip(row, text, tooltip) end)
        row:SetScript("OnLeave", hideTooltip)
    end
    self.headers[#self.headers + 1] = { column = column, text = text }
end

-- How an option's row gets, sets and resets its value: through ns.Options, by the option's key.
local function optionBacking(key)
    return {
        get = function() return Options:Get(key) end,
        set = function(value) Options:Set(key, value) end,
        reset = function() Options:Set(key, Options:GetDefault(key)) end,
    }
end

-- The light over a row, or a table's line, while the mouse is on it.
local function newHighlight(frame)
    local highlight = frame:CreateTexture(nil, "BACKGROUND")
    highlight:SetAllPoints(frame)
    highlight:SetColorTexture(1, 1, 1, 0.1)
    highlight:Hide()
    return highlight
end

-- An option's name at the start of a row or a table's line (indented for one that depends on the
-- one above): one line that never wraps, as what doesn't fit goes in the tooltip.
local function newName(frame, indent, text)
    local name = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    name:SetPoint("LEFT", frame, "LEFT", LABEL_X + (indent and INDENT or 0), 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    name:SetText(text)
    return name
end

-- A row with an option's name, a hover highlight and its tooltip. label: the name, or a function
-- giving it (asked again on each refresh). options: indent (below the option it belongs to), enabled
-- (a function; the control is greyed out while it returns false), title (the tooltip's, instead of
-- the name), resetButton (a Reset button at the end of the row, which resets just this one; its
-- tooltip says resetTooltip). key: the option, or for a value kept elsewhere { get = function,
-- set = function(value), reset = function(done), isDefault = function }, where get gives what the
-- control shows (a checkbox's true or false), reset is what the Defaults button does (done: the
-- table the rows share for one Defaults click, nil for the row's Reset button) and isDefault whether
-- the value is already what reset sets (Reset is greyed out then); nil for a key binding or a
-- button. The row gets, sets and resets its value with control.get, control.set and control.reset.
local function optionRow(page, column, kind, key, label, tooltip, options)
    options = options or {}
    local row = newRow(page, column, ROW_HEIGHT)
    local highlight = newHighlight(row)

    local function name()
        if type(label) == "function" then return label() end
        return label
    end
    local text = newName(row, options.indent, name())
    -- In the title bar the name goes next to its control.
    if column == "title" then text:SetJustifyH("RIGHT") end

    local backing = key
    if type(key) == "string" then
        backing = optionBacking(key)
        page.keys[key] = true
    else
        key = nil
    end
    local control = { kind = kind, key = key, name = name, tooltip = tooltip, column = column, row = row,
        text = text, indent = options.indent == true, enabled = options.enabled, page = page }
    if backing then
        control.get, control.set, control.reset = backing.get, backing.set, backing.reset
        control.isDefault = backing.isDefault
    end
    function control.title() return options.title or name() end
    function control.enter()
        highlight:Show()
        showTooltip(row, control.title(), tooltip)
    end
    function control.leave()
        highlight:Hide()
        hideTooltip()
    end
    row:EnableMouse(true)
    row:SetScript("OnEnter", control.enter)
    row:SetScript("OnLeave", control.leave)
    if options.resetButton then
        local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        button:SetSize(RESET_WIDTH, BUTTON_HEIGHT)
        button:SetPoint("RIGHT", row, "RIGHT")
        local resetText = RESET or L.RESET
        button:SetText(resetText)
        button:SetScript("OnClick", function()
            control.reset()
            page:Refresh()
        end)
        -- Its tooltip says where it goes, so it shows while greyed out too.
        if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
        button:SetScript("OnEnter", function()
            highlight:Show()
            showTooltip(button, resetText, options.resetTooltip)
        end)
        button:SetScript("OnLeave", control.leave)
        control.resetButton = button
    end
    page.controls[#page.controls + 1] = control
    return control
end

-- Puts an option's control at the right of its row (in a wide row, where the game's list has it),
-- with its name ending before it.
local function place(control, widget, rightSpace)
    if control.column == "wide" then
        widget:SetPoint("LEFT", control.row, "CENTER", WIDE_CONTROL_X, 0)
    else
        widget:SetPoint("RIGHT", control.row, "RIGHT", -(rightSpace or 0), 0)
    end
    control.text:SetPoint("RIGHT", widget, "LEFT", -LABEL_GAP, 0)
    control.widget = widget
end

-- How far apart two numbers may be and count as equal: the float error in a step like 0.1.
local FLOAT_ERROR = 1e-9

-- The number of decimals a slider's step has: none for whole steps, at most 6 (to allow for the
-- float error in a step like 0.1).
local function decimalsOf(step)
    local decimals = 0
    while decimals < 6 and math.abs(step * 10 ^ decimals - math.floor(step * 10 ^ decimals + 0.5)) > FLOAT_ERROR do
        decimals = decimals + 1
    end
    return decimals
end

-- A row's input box, which commit(text) reads when it loses the keyboard (Enter, Tab, a click
-- elsewhere); then, and on Escape, it shows current() again, what the row now has. A refresh leaves it
-- alone while it has the keyboard. Tab and Shift+Tab go on to the page's next and previous box that
-- shows (a table hides some), along nextEditBox and previousEditBox, the links the template's own
-- EditBox_OnTabPressed follows.
local function newTextBox(page, control, width, commit, current)
    local box = CreateFrame("EditBox", nil, control.row, "InputBoxTemplate")
    box:SetSize(width, TEXT_HEIGHT)
    box:SetAutoFocus(false)
    box:SetScript("OnEnterPressed", box.ClearFocus)
    box:SetScript("OnEscapePressed", function()
        box:SetText(current())
        box:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", function()
        box:HighlightText(0, 0)
        commit(box:GetText() or "")
        box:SetText(current())
    end)
    box:SetScript("OnEnter", control.enter)
    box:SetScript("OnLeave", control.leave)
    box:SetScript("OnTabPressed", function()
        local link = IsShiftKeyDown() and "previousEditBox" or "nextEditBox"
        local other = box[link]
        while other and not other:IsVisible() do other = other[link] end
        if other then other:SetFocus() end
    end)
    if page.lastTextBox then
        page.lastTextBox.nextEditBox, box.previousEditBox = box, page.lastTextBox
    end
    page.lastTextBox = box
    control.box, control.boxCurrent = box, current
    return box
end

-- A checkbox for control, in its row: a click on the row toggles it too, as on the game's pages.
local function newCheckbox(control)
    local checkbox = CreateFrame("CheckButton", nil, control.row, "SettingsCheckboxTemplate")
    checkbox:SetScript("OnClick", function(button)
        local checked = button:GetChecked() and true or false
        control.set(checked)
        playToggle(checked)
    end)
    checkbox:SetScript("OnEnter", control.enter)
    checkbox:SetScript("OnLeave", control.leave)
    control.row:SetScript("OnMouseUp", function()
        if checkbox:IsEnabled() then checkbox:Click() end
    end)
    return checkbox
end

function Page:Checkbox(column, key, label, tooltip, options)
    local control = optionRow(self, column, "checkbox", key, label, tooltip, options)
    place(control, newCheckbox(control))
    return control
end

-- The choice after value, back to the first after the last.
local function nextChoice(value, choices)
    for index, choice in ipairs(choices) do
        if choice.value == value then
            return choices[index % #choices + 1]
        end
    end
    return choices[1]
end

-- choices: { { value = ..., label = ... }, ... } in the order the menu lists them.
-- With Forever's controller interface on, a click steps to the next choice instead of opening the
-- game's menu: in that interface the menu brings controller wiring of its own (a prompted binding
-- footer, binding groups, suspending the focus of the window that has the controller), and the
-- game stopped responding when its settings closed after one was opened from our page, back when
-- the pages were in them (see docs/dev/settings-window.md).
local function newDropdown(control, choices)
    control.choices = choices
    local dropdown = CreateFrame("DropdownButton", nil, control.row, "WowStyle2DropdownTemplate")
    dropdown:SetWidth(DROPDOWN_WIDTH)
    dropdown:SetupMenu(function(_, root)
        local create = root.CreateHighlightRadio or root.CreateRadio
        for _, choice in ipairs(choices) do
            create(root, choice.label,
                function() return control.get() == choice.value end,
                function() control.set(choice.value) end)
        end
    end)
    local openMenu = dropdown.OpenMenu
    function dropdown:OpenMenu(...)
        if not ns.IsControllerUI() then return openMenu(self, ...) end
        if self:IsEnabled() then control.set(nextChoice(control.get(), choices).value) end
    end
    dropdown:HookScript("OnEnter", control.enter)
    dropdown:HookScript("OnLeave", control.leave)
    return dropdown
end

function Page:Dropdown(column, key, label, choices, tooltip, options)
    local control = optionRow(self, column, "dropdown", key, label, tooltip, options)
    place(control, newDropdown(control, choices))
    return control
end

-- A value from minValue to maxValue in steps of options.step (1 when not given), one step per click
-- on its arrows. format turns the value into the text shown right of the slider (L.PIXELS, for one).
-- With options.textBox (and no format) the value is in a box there instead, where an exact one can be typed: a
-- number is set to the nearest step in range, anything else puts back the value.
function Page:Slider(column, key, label, minValue, maxValue, format, tooltip, options)
    local control = optionRow(self, column, "slider", key, label, tooltip, options)
    local step = options and options.step or 1
    local decimals = decimalsOf(step)
    local function show(value) return string.format("%." .. decimals .. "f", value) end
    -- To the nearest step, through show so 0.1 steps don't drift (0.30000000000000004). Halfway goes
    -- up, with room for the float error that puts 2.05 just below it ((2.05 - 1) / 0.1 is 10.4999...).
    local function round(value)
        value = minValue + math.floor((value - minValue) / step + 0.5 + FLOAT_ERROR) * step
        return math.max(minValue, math.min(maxValue, tonumber(show(value))))
    end
    local slider = CreateFrame("Frame", nil, control.row, "MinimalSliderWithSteppersTemplate")
    -- The template is taller than a row; at a row's height it doesn't take the mouse from the next.
    slider:SetSize(SLIDER_WIDTH, ROW_HEIGHT)
    local formatters = {}
    if format and not (options and options.textBox) then
        formatters[MinimalSliderWithSteppersMixin.Label.Right] = function(value) return format(round(value)) end
    end
    slider:Init(control.get(), minValue, maxValue, math.floor((maxValue - minValue) / step + 0.5), formatters)
    slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
        if control.refreshing then return end
        control.set(round(value))
        if control.box then control.box:SetText(control.boxCurrent()) end
    end, control)
    for _, part in ipairs({ slider, slider.Slider, slider.Back, slider.Forward }) do
        part:HookScript("OnEnter", control.enter)
        part:HookScript("OnLeave", control.leave)
    end
    place(control, slider, SLIDER_VALUE_ROOM)
    if options and options.textBox then
        -- Through the slider, so a typed value goes where a dragged one does; the same value sets nothing.
        local box = newTextBox(self, control, NUMBER_WIDTH, function(text)
            local number = tonumber(strtrim(text))
            if number then slider:SetValue(round(number)) end
        end, function() return show(control.get()) end)
        box:SetPoint("LEFT", slider, "RIGHT", LABEL_GAP + BOX_ART_LEFT, 0)
    end
    return control
end

-- An option's number in a box with an arrow on either side, one step of 1 per click, on a field that
-- takes the row's greying through its own SetEnabled. A typed number goes to the nearest whole one,
-- anything else puts back the value; either way it stays from minValue to maxValue.
local function numberField(page, control, minValue, maxValue)
    local function setClamped(value)
        control.set(math.max(minValue, math.min(maxValue, value)))
    end
    local field = CreateFrame("Frame", nil, control.row)
    field:SetSize(FIELD_WIDTH, ROW_HEIGHT)

    local function arrow(atlas, delta)
        local button = CreateFrame("Button", nil, field)
        button:SetSize(STEP_WIDTH, ROW_HEIGHT)
        local art = button:CreateTexture(nil, "BACKGROUND")
        art:SetAtlas(atlas, true)
        art:SetPoint("CENTER", button, "CENTER")
        button.art = art
        button:SetScript("OnClick", function() setClamped(control.get() + delta) end)
        button:SetScript("OnEnter", control.enter)
        button:SetScript("OnLeave", control.leave)
        return button
    end
    field.Back = arrow("Minimal_SliderBar_Button_Left", -1)
    field.Forward = arrow("Minimal_SliderBar_Button_Right", 1)
    field.Forward:SetPoint("RIGHT", field, "RIGHT")
    field.Back:SetPoint("LEFT", field, "LEFT")

    local box = newTextBox(page, control, NUMBER_WIDTH, function(text)
        local number = tonumber(strtrim(text))
        -- number == number: tonumber takes "nan".
        if number and number == number then setClamped(math.floor(number + 0.5)) end
    end, function() return tostring(control.get()) end)
    box:SetPoint("RIGHT", field.Forward, "LEFT")

    function field:SetEnabled(enabled)
        for _, button in ipairs({ self.Back, self.Forward }) do
            button:SetEnabled(enabled)
            button.art:SetAlpha(enabled and 1 or 0.5)
        end
    end
    return field
end

-- "AARRGGBB", the format the game's color swatches save, to r, g, b from 0 to 1.
function Page.ParseColor(hex)
    if type(hex) == "string" and #hex == 8 then
        local r, g, b = tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16), tonumber(hex:sub(7, 8), 16)
        if r and g and b then return r / 255, g / 255, b / 255 end
    end
    return 0, 0, 0
end

function Page.FormatColor(r, g, b)
    local function byte(value) return math.floor(math.max(0, math.min(1, value)) * 255 + 0.5) end
    return ("ff%02x%02x%02x"):format(byte(r), byte(g), byte(b))
end

-- A color, saved as "AARRGGBB". A click opens the game's color picker; cancelling it puts the color
-- back. A click on the name opens it too.
function Page:Color(column, key, label, tooltip, options)
    local control = optionRow(self, column, "color", key, label, tooltip, options)
    local swatch = CreateFrame("Button", nil, control.row, "ColorSwatchTemplate")
    -- The template passes clicks on to its parent, the row, which would open the picker again.
    swatch:SetPropagateMouseClicks(false)
    local function pick()
        local r, g, b = Page.ParseColor(control.get())
        ColorPickerFrame:SetupColorPickerAndShow({
            r = r, g = g, b = b, hasOpacity = false,
            swatchFunc = function() control.set(Page.FormatColor(ColorPickerFrame:GetColorRGB())) end,
            cancelFunc = function() control.set(Page.FormatColor(ColorPickerFrame:GetPreviousValues())) end,
        })
    end
    swatch:SetScript("OnClick", pick)
    swatch:HookScript("OnEnter", control.enter)
    swatch:HookScript("OnLeave", control.leave)
    control.row:SetScript("OnMouseUp", function()
        if swatch:IsEnabled() then pick() end
    end)
    place(control, swatch)
    return control
end

------------------------------------------------------------------------------------------------
-- Tables
--
-- A table across the page is a section of its own: its title, if it has one, a line of captions over
-- its columns, then a line for each thing it sets, with that thing's name in the first column and in
-- each of the others a control or nothing. A cell can show only while it applies (an element's font
-- size while the element isn't hidden), and so can a whole line: an extra line, indented below the
-- line it belongs to, with a control of its own. Lines that don't show leave no gap: the lines below
-- move up, each time the page refreshes. The page keeps the room of all its lines, so that what's
-- below the table stays put. Every name fits its column on one line: what more there is to say
-- goes in the tooltip, the name's for its line and a caption's for its column.

local Table = {}
Table.__index = Table

-- columns: { caption = text, width = number, tooltip = text } for each column from the left; the
-- first one is the names', which takes the room the others leave unless it has a width. title: a
-- section header above it; without one it goes on the section above, after a gap, unless joined.
-- onDrop: what dropping something on the table (a drag, or a click while the cursor holds it) does.
function Page:Table(columns, title, joined, onDrop)
    if title then
        self:Header("wide", title)
    elseif not joined then
        sectionGap(self, "wide")
    end
    local frame = newRow(self, "wide", ROW_HEIGHT)
    -- frame: the captions' line; the lines hang below it, outside its rectangle, as the controller's
    -- cursor would stop on a frame around them all (it takes drops). top, bottom: where the table is in
    -- the page's body, with the room it keeps; shownBottom: where the lines that show end.
    local bottom = bodyBottom(self)
    local settingsTable = setmetatable({ page = self, frame = frame, top = bottom - ROW_HEIGHT, bottom = bottom,
        shownBottom = bottom, columns = {}, captions = {}, lines = {}, onDrop = onDrop }, Table)
    settingsTable:TakeDrops(frame)
    local others = 0
    for index = 2, #columns do others = others + CELL_GAP + columns[index].width end
    local x = 0
    for index, info in ipairs(columns) do
        local width = info.width or (ns.SettingsWindow.PAGE_WIDTH - 2 * MARGIN - others)
        settingsTable.columns[index] = { x = x, width = width, caption = info.caption }
        -- The names' caption starts where the names do.
        local inset = index == 1 and LABEL_X or 0
        local holder = CreateFrame("Frame", nil, frame)
        holder:SetPoint("TOPLEFT", frame, "TOPLEFT", x + inset, 0)
        holder:SetSize(width - inset, ROW_HEIGHT)
        local caption = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        caption:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 4)
        caption:SetPoint("RIGHT", holder, "RIGHT")
        caption:SetJustifyH("LEFT")
        caption:SetWordWrap(false)
        caption:SetText(info.caption)
        if info.tooltip then
            holder:EnableMouse(true)
            holder:SetScript("OnEnter", function() showTooltip(holder, info.caption, info.tooltip) end)
            holder:SetScript("OnLeave", hideTooltip)
        end
        settingsTable.captions[index] = caption
        x = x + width + CELL_GAP
    end
    self.tables[#self.tables + 1] = settingsTable
    return settingsTable
end

-- Lets frame take what's dropped on the table, if it takes drops.
function Table:TakeDrops(frame)
    local onDrop = self.onDrop
    if not onDrop then return end
    frame:SetScript("OnReceiveDrag", onDrop)
    frame:SetScript("OnMouseUp", function()
        if GetCursorInfo() then onDrop() end
    end)
end

-- An X that does onClick, in Forever's red (its character creation removes with it).
local function newRemoveButton(control, onClick)
    local button = CreateFrame("Button", nil, control.row)
    button:SetSize(REMOVE_SIZE, REMOVE_SIZE)
    button:SetNormalAtlas(REMOVE_ATLAS)
    button:SetHighlightAtlas(REMOVE_ATLAS, "ADD")
    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", control.enter)
    button:SetScript("OnLeave", control.leave)
    return button
end

-- A control in a line's cell, for an option like a row's (or a value kept elsewhere, as optionRow
-- takes it), named after the line and the column.
local function newCell(settingsTable, line, column, cell)
    local page, info = settingsTable.page, settingsTable.columns[column]
    local frame = CreateFrame("Frame", nil, line.frame)
    frame:SetPoint("TOPLEFT", line.frame, "TOPLEFT", info.x, 0)
    frame:SetSize(info.width, ROW_HEIGHT)
    local key, backing = cell.key, cell.key or {}
    if type(key) == "string" then
        backing = optionBacking(key)
        page.keys[key] = true
    else
        key = nil
    end
    local control = { kind = cell.kind, key = key, name = line.name, tooltip = cell.tooltip, column = "wide",
        row = frame, shown = cell.shown, enabled = cell.enabled, page = page, get = backing.get, set = backing.set,
        reset = backing.reset, isDefault = backing.isDefault }
    function control.title() return ("%s: %s"):format(line.name(), info.caption) end
    function control.enter()
        line.highlight:Show()
        showTooltip(frame, control.title(), cell.tooltip)
    end
    function control.leave()
        line.highlight:Hide()
        hideTooltip()
    end
    frame:EnableMouse(true)
    frame:SetScript("OnEnter", control.enter)
    frame:SetScript("OnLeave", control.leave)
    local widget
    if cell.kind == "checkbox" then
        widget = newCheckbox(control)
    elseif cell.kind == "dropdown" then
        widget = newDropdown(control, cell.choices)
        widget:SetWidth(info.width)
    elseif cell.kind == "remove" then
        widget = newRemoveButton(control, cell.onClick)
    else
        widget = numberField(page, control, cell.min, cell.max)
    end
    widget:SetPoint("LEFT", frame, "LEFT")
    control.widget = widget
    page.controls[#page.controls + 1] = control
    return control
end

-- A value, or what a function giving it gives now.
local function now(value)
    if type(value) == "function" then return value() end
    return value
end

-- A line: its name, the name's tooltip, and cells: { [column] = cell } (the names' column is 1), a
-- cell being { kind = "checkbox", "dropdown", "number" or "remove" (an X), key = the option (or a
-- value kept elsewhere, as optionRow takes it), tooltip, choices (a dropdown's, as Page:Dropdown
-- takes them), min and max (a number's), onClick (an X's), shown (a function: the cell is hidden while
-- it returns false), enabled (a function: greyed out while it returns false) }. options: indent (an
-- extra line, below the one it belongs to), shown (a function: the line is left out while it returns
-- false), icon (a texture before the name), enabled (a function: the name and icon are greyed out
-- while it returns false), footer (the line stays below the lines added after it). The name and the
-- icon can be functions giving them, asked again on each refresh, for a line that shows one thing
-- after another.
function Table:Line(label, tooltip, cells, options)
    options = options or {}
    local frame = CreateFrame("Frame", nil, self.frame)
    frame:SetHeight(ROW_HEIGHT)
    local highlight = newHighlight(frame)
    local names = self.columns[1]
    local text = newName(frame, options.indent, now(label))
    local icon
    if options.icon then
        icon = frame:CreateTexture(nil, "ARTWORK")
        icon:SetSize(LINE_ICON_SIZE, LINE_ICON_SIZE)
        icon:SetPoint("LEFT", frame, "LEFT", LABEL_X + (options.indent and INDENT or 0), 0)
        icon:SetTexture(now(options.icon))
        text:ClearAllPoints()
        text:SetPoint("LEFT", icon, "RIGHT", LABEL_GAP / 2, 0)
    end
    text:SetPoint("RIGHT", frame, "LEFT", names.x + names.width, 0)
    local line = { frame = frame, label = text, icon = icon, iconOf = options.icon, tooltip = tooltip,
        indent = options.indent, highlight = highlight, cells = {}, shown = options.shown, enabled = options.enabled,
        footer = options.footer }
    function line.name() return now(label) end
    frame:EnableMouse(true)
    frame:SetScript("OnEnter", function()
        highlight:Show()
        showTooltip(frame, line.name(), tooltip)
    end)
    frame:SetScript("OnLeave", function()
        highlight:Hide()
        hideTooltip()
    end)
    self:TakeDrops(frame)
    for column = 2, #self.columns do
        if cells[column] then line.cells[column] = newCell(self, line, column, cells[column]) end
    end
    self.lines[#self.lines + 1] = line
    self.bottom = self.top + ROW_HEIGHT * (#self.lines + 1)
    self.page.y.left, self.page.y.right = self.bottom, self.bottom
    self:Layout()
    return line
end

-- Stacks the lines that show below the captions, the footers last, each with its name and icon as
-- they are now.
function Table:Layout()
    local y = ROW_HEIGHT
    local normal = fontColor(NORMAL_FONT_COLOR, 1, 0.82, 0)
    local grey = fontColor(GRAY_FONT_COLOR, 0.5, 0.5, 0.5)
    local function stack(line)
        local shown = line.shown == nil or line.shown() == true
        line.frame:SetShown(shown)
        line.frame:ClearAllPoints()
        if not shown then return end
        line.frame:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, -y)
        line.frame:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", 0, -y)
        y = y + ROW_HEIGHT
        local enabled = line.enabled == nil or line.enabled() == true
        local color = enabled and normal or grey
        line.label:SetText(line.name())
        line.label:SetTextColor(color[1], color[2], color[3])
        if line.icon then
            line.icon:SetTexture(now(line.iconOf))
            line.icon:SetDesaturated(not enabled)
        end
    end
    for _, line in ipairs(self.lines) do
        if not line.footer then stack(line) end
    end
    for _, line in ipairs(self.lines) do
        if line.footer then stack(line) end
    end
    self.shownBottom = self.top + y
end

------------------------------------------------------------------------------------------------
-- Key bindings
--
-- A row works like one in the game's Key Bindings: two buttons with the command's keys. A click on
-- one waits for a key (a click on it again, or Escape, stops waiting), a right-click clears it.
-- While a button waits, a frame of ours above the window takes the keyboard, as the game's own
-- KeybindListener does. Gamepad buttons stay with the controller cursor, which needs them (in
-- Forever's controller interface A on the button again stops waiting); the Steam Deck's back
-- buttons send keys anyway. A key is taken from whatever had it, as in Key Bindings, and the
-- bindings are saved right away: the game's settings save them when they close, and these aren't
-- theirs. Not in combat.

-- The binding's context, as the game's Key Bindings pass it to GetBindingKey and SetBinding.
local function contextFor(command)
    local lookup = C_KeyBindings and C_KeyBindings.GetBindingContextForAction
    if lookup then return lookup(command) end
end

-- Puts key in the command's first or second slot, keeping its other key, like the game's
-- KeybindListener. Returns the command that had the key, if another one.
local function bind(command, slot, key)
    local context = contextFor(command)
    local key1, key2 = GetBindingKey(command, nil, context)
    local keys = { key1, key2 }
    for index = 1, 2 do
        if keys[index] then SetBinding(keys[index], nil, context) end
    end
    local previous = GetBindingAction(key, nil, context)
    SetBinding(key, nil, context)
    keys[slot] = key
    for index = 1, 2 do
        if keys[index] then SetBinding(keys[index], command, context) end
    end
    if previous ~= "" and previous ~= command then return previous end
end

local function unbind(command, slot)
    local context = contextFor(command)
    local key = select(slot, GetBindingKey(command, nil, context))
    if key then SetBinding(key, nil, context) end
end

-- As the game's settings do when they close: into the set in use (the account's or the
-- character's). It fires UPDATE_BINDINGS.
local function saveBindings()
    if SaveBindings and GetCurrentBindingSet then SaveBindings(GetCurrentBindingSet()) end
end

function Page:StopWaiting()
    waiting = nil
    listener:Hide()
    self:Refresh()
end

local function keyPressed(key)
    if not waiting then return end
    local control, slot = waiting.control, waiting.slot
    local page = control.page
    if key == "ESCAPE" then
        page:StopWaiting()
        page:Say(nil)
        return
    end
    -- A modifier alone: wait for the key that goes with it.
    if IsKeyPressIgnoredForBinding(key) then return end
    local chord = CreateKeyChordStringUsingMetaKeyState(key)
    local previous = bind(control.command, slot, chord)
    saveBindings()
    page:StopWaiting()
    if previous then
        page:Say(L.BINDING_MOVED:format(GetBindingText(chord), control.title(), GetBindingName(previous)))
    else
        page:Say(L.BINDING_SET:format(GetBindingText(chord), control.title()))
    end
end

local function newListener()
    local frame = CreateFrame("Frame")
    frame:Hide()
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:EnableKeyboard(true)
    frame:SetScript("OnKeyDown", function(_, key) keyPressed(key) end)
    ns.Events:On("PLAYER_REGEN_DISABLED", function()
        if not waiting then return end
        local page = waiting.control.page
        page:StopWaiting()
        page:Say(L.BINDING_COMBAT)
    end)
    return frame
end

local function bindingClicked(control, slot, mouseButton)
    local page = control.page
    if InCombatLockdown() then
        page:Say(L.BINDING_COMBAT)
        return
    end
    if mouseButton == "RightButton" then
        unbind(control.command, slot)
        saveBindings()
        page:StopWaiting()
        page:Say(nil)
    elseif mouseButton == "LeftButton" then
        local again = waiting and waiting.control == control and waiting.slot == slot
        if again then
            page:StopWaiting()
            page:Say(nil)
            return
        end
        waiting = { control = control, slot = slot }
        listener:Show()
        page:Refresh()
        page:Say(L.BINDING_WAIT:format(control.title()))
    end
end

-- The key in a binding button, or "Not Bound" in grey, as the game's Key Bindings show them.
local function showKey(button, key)
    if key then
        button:SetText(GetBindingText(key))
        button:SetAlpha(1)
    else
        button:SetText("|cff808080" .. (NOT_BOUND or L.NOT_BOUND) .. "|r")
        button:SetAlpha(0.8)
    end
end

-- A binding command's two keys (command as Bindings.xml names it). label may be a function, for a
-- name that follows an option; options.title then names the binding in its tooltip and the note.
function Page:Binding(column, command, label, tooltip, options)
    local control = optionRow(self, column, "binding", nil, label, tooltip, options)
    control.command, control.buttons = command, {}
    listener = listener or newListener()
    for slot = 1, 2 do
        local button = CreateFrame("Button", nil, control.row, "KeyBindingFrameBindingButtonTemplate")
        button:SetSize(KEY_WIDTH, KEY_HEIGHT)
        button:SetScript("OnClick", function(_, mouseButton) bindingClicked(control, slot, mouseButton) end)
        button:SetScript("OnEnter", control.enter)
        button:SetScript("OnLeave", control.leave)
        control.buttons[slot] = button
    end
    control.buttons[2]:SetPoint("LEFT", control.buttons[1], "RIGHT", 0, 0)
    function control.refreshKeys(enabled)
        if not enabled and waiting and waiting.control == control then
            waiting = nil
            listener:Hide()
            control.page:Say(nil)
        end
        local keys = { GetBindingKey(command, nil, contextFor(command)) }
        for slot, button in ipairs(control.buttons) do
            button:SetEnabled(enabled)
            showKey(button, keys[slot])
            button:SetSelected(waiting ~= nil and waiting.control == control and waiting.slot == slot)
        end
    end
    place(control, control.buttons[1], KEY_WIDTH)
    return control
end

-- A line of text (a character's name), in the game's input box. It's saved without spaces around it.
function Page:TextBox(column, key, label, tooltip, options)
    local control = optionRow(self, column, "text", key, label, tooltip, options)
    local box = newTextBox(self, control, TEXT_WIDTH, function(text) control.set(strtrim(text)) end, control.get)
    place(control, box)
    return control
end

-- A button named text, for something that isn't an option (onClick does it).
function Page:Button(column, label, text, tooltip, onClick, options)
    local control = optionRow(self, column, "button", nil, label, tooltip, options)
    local button = CreateFrame("Button", nil, control.row, "UIPanelButtonTemplate")
    button:SetText(text)
    -- As wide as its text needs, up to a dropdown's width, so a short text leaves the row's name room.
    button:SetSize(math.min(BUTTON_WIDTH, math.max(BUTTON_MIN_WIDTH, button:GetTextWidth() + BUTTON_TEXT_ROOM)),
        BUTTON_HEIGHT)
    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", control.enter)
    button:SetScript("OnLeave", control.leave)
    place(control, button)
    return control
end

-- A few lines that say what the options below are for, wrapped to the column. The text is
-- measured at the column's width (the window's page less the margins) to know the row's height.
-- options.shown: a function; while it's false the row stays, empty.
function Page:Text(column, text, options)
    local width = ns.SettingsWindow.PAGE_WIDTH - 2 * MARGIN
    if column ~= "wide" then width = (width - GUTTER) / 2 end
    local paragraph = bodyOf(self):CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    paragraph:SetWidth(width - LABEL_X)
    paragraph:SetJustifyH("LEFT")
    paragraph:SetText(text)
    sectionGap(self, column)
    local row = newRow(self, column, TEXT_TOP + paragraph:GetStringHeight())
    paragraph:SetPoint("TOPLEFT", row, "TOPLEFT", LABEL_X, -TEXT_TOP)
    self.texts[#self.texts + 1] = { column = column, text = text, string = paragraph,
        shown = options and options.shown }
end

-- A line of small text below the key bindings: hint while nothing happens, else what they report.
function Page:Note(column, hint)
    local row = newRow(self, column, ROW_HEIGHT)
    local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", row, "LEFT", LABEL_X, 0)
    text:SetPoint("RIGHT", row, "RIGHT")
    text:SetJustifyH("LEFT")
    self.note, self.hint = text, hint
    self:Say(nil)
end

function Page:Say(message)
    if self.note then self.note:SetText(message or self.hint) end
end
