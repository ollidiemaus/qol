local _, ns = ...
local L = ns.L

-- The settings window (/qol, or the button on our information page under Options > AddOns): a
-- window of our own (ns.NewWindow, with the flat background of the game's settings) laid out like
-- the game's settings, with the list of pages, in groups, on the left and the page shown on the
-- right. The art is the game's own (Options_InnerFrame, the list's headers and highlights), which Forever draws in
-- bronze like the window's frame. The pages are UI/SettingsPage.lua's, and get the room the game's
-- settings give a page. Being outside the game's settings, nothing of ours runs inside them: on
-- Forever, with the controller interface on, the game froze now and then when they closed after a
-- change in them (see docs/dev/settings-window.md).
local Window = {}
Window.__index = Window
ns.SettingsWindow = Window

-- The game's settings panel (Blizzard_SettingsPanel.xml, 920×724) without its tabs, search box and
-- buttons: the inner frame (Options_InnerFrame, 886×618, drawn at its own size), the list in it and
-- the page right of the list.
local WIDTH, HEIGHT = 920, 696
local INNER_X, INNER_Y = 17, -60
local LIST_X, LIST_Y = 18, -72
local LIST_WIDTH = 199
local PAGE_GAP = 16    -- between the list and the page
local PAGE_RIGHT = 22  -- right of the page
local PAGE_HEIGHT = 601
-- A page's room, for a page that lays itself out (the rings' editor).
Window.PAGE_WIDTH = WIDTH - LIST_X - LIST_WIDTH - PAGE_GAP - PAGE_RIGHT
Window.PAGE_HEIGHT = PAGE_HEIGHT
-- The list as the game's draws it (Blizzard_CategoryList): a header for each group, a button for
-- each of its pages below it, and a spacer between groups, less than the game's 18 so that all of
-- Forever's pages fit.
local HEADER_HEIGHT = 30
local HEADER_LABEL_X = 20
local HEADER_ARTS = 3  -- Options_CategoryHeader_1 to _3, taken in turn
local BUTTON_WIDTH, BUTTON_HEIGHT = 175, 20
local BUTTON_GAP = 2
local GROUP_GAP = 10
local LABEL_X = 36

-- A list button as the game's list shows it: white on the selected page's highlight, else gold,
-- with the hover highlight under the mouse.
local function paint(button, selected)
    local texture = button.highlight
    if selected then
        button.label:SetFontObject("GameFontHighlight")
        texture:SetAtlas("Options_List_Active", true)
        texture:Show()
        return
    end
    button.label:SetFontObject("GameFontNormal")
    if button.over then
        texture:SetAtlas("Options_List_Hover", true)
        texture:Show()
    else
        texture:Hide()
    end
end

-- Classic Era has no flat portrait frame: there the game's portrait frame, in Classic Era's own art.
local function template()
    if C_XMLUtil.GetTemplateInfo("PortraitFrameFlatTemplate") then return "PortraitFrameFlatTemplate" end
    return "PortraitFrameTemplate"
end

function Window.New()
    local frame = ns.NewWindow("QoLSettings", L.ADDON_TITLE, WIDTH, HEIGHT, template())
    -- entries: the list from the top, a { group = true, header, label } for a group's header and a
    -- { key } for a page's button; bottom: where the list ends so far.
    local window = setmetatable({ frame = frame, pages = {}, buttons = {}, order = {}, entries = {}, groups = 0 },
        Window)

    local inner = frame:CreateTexture(nil, "OVERLAY", nil, 2)
    inner:SetAtlas("Options_InnerFrame", true)
    inner:SetPoint("TOPLEFT", INNER_X, INNER_Y)

    local list = CreateFrame("Frame", nil, frame)
    list:SetPoint("TOPLEFT", LIST_X, LIST_Y)
    list:SetSize(LIST_WIDTH, PAGE_HEIGHT)
    window.list = list

    local container = CreateFrame("Frame", nil, frame)
    container:SetPoint("TOPLEFT", list, "TOPRIGHT", PAGE_GAP, 0)
    container:SetPoint("RIGHT", frame, "RIGHT", -PAGE_RIGHT, 0)
    container:SetHeight(PAGE_HEIGHT)
    window.container = container

    frame:SetScript("OnShow", function()
        window:Select(window.selected)
        window:ShareController()
    end)
    frame:SetScript("OnHide", function()
        -- In combat it has given the controller back already.
        if not InCombatLockdown() then window:SetController(false) end
    end)
    -- Forever's controller navigation calls it when the window gets the controller.
    function frame.OnSmartNavFocus() window:ScrollWithStick() end
    ns.OnControllerUIChange(function() window:ShareController() end)
    -- Sent just before the game starts to refuse addons in combat. Kept through combat, the controller
    -- couldn't be given back when the window closes, and the D-pad would stay off the action bars.
    function window.onRestriction(_, restriction, state)
        if restriction ~= Enum.AddOnRestrictionType.Combat then return end
        if state ~= Enum.AddOnRestrictionState.Activating then return end
        window:SetController(false)
        window:ShareController()
    end
    return window
end

-- Joins the game's windows that have the controller, so its cursor gets into ours, or leaves them. The
-- game only does it itself for windows opened with ShowUIPanel.
function Window:SetController(has)
    local manager = GamepadMode and GamepadMode.FrameControlsManager
    if not (manager and manager.FrameShown and manager.FrameHidden) or has == (self.hasController or false) then
        return
    end
    self.hasController = has
    if has then
        ns.Events:On("ADDON_RESTRICTION_STATE_CHANGED", self.onRestriction)
        manager:FrameShown(self.frame)
    else
        ns.Events:Off("ADDON_RESTRICTION_STATE_CHANGED", self.onRestriction)
        manager:FrameHidden(self.frame)
    end
end

-- Has the controller while the window is open in Forever's controller interface, out of combat.
function Window:ShareController()
    ns.Later("settingsWindowController", function()
        self:SetController(self.frame:IsShown() and ns.IsControllerUI())
    end)
end

-- A group's header at the end of the list: the pages added after it are the group's. A header's
-- art reaches down behind the buttons below it, so it's the list's own: the buttons, child frames,
-- draw over it, and each header over the one before, where its art fades out.
function Window:AddGroup(title)
    local y = self.bottom and self.bottom + BUTTON_GAP + GROUP_GAP or 0
    local header = self.list:CreateTexture(nil, "BACKGROUND", nil, self.groups)
    header:SetAtlas(("Options_CategoryHeader_%d"):format(self.groups % HEADER_ARTS + 1), true)
    header:SetPoint("TOPLEFT", self.list, "TOPLEFT", 0, -y)
    local label = self.list:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
    label:SetPoint("LEFT", self.list, "TOPLEFT", HEADER_LABEL_X, -y - HEADER_HEIGHT / 2 - 1)
    label:SetText(title)
    self.groups = self.groups + 1
    self.entries[#self.entries + 1] = { group = true, header = header, label = label }
    self.bottom = y + HEADER_HEIGHT
end

-- A page (a SettingsPage) and its button at the end of the list. The first page added is the one
-- shown first.
function Window:Add(key, title, page)
    local button = CreateFrame("Button", nil, self.list)
    button:SetSize(BUTTON_WIDTH, BUTTON_HEIGHT)
    local y = (self.bottom or 0) + BUTTON_GAP
    button:SetPoint("TOPLEFT", self.list, "TOPLEFT", 0, -y)
    self.bottom = y + BUTTON_HEIGHT
    button.highlight = button:CreateTexture(nil, "BACKGROUND")
    button.highlight:SetPoint("CENTER")
    button.highlight:Hide()
    button.label = button:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    button.label:SetPoint("TOPLEFT", LABEL_X, 1)
    button.label:SetPoint("BOTTOMRIGHT", 0, 1)
    button.label:SetJustifyH("LEFT")
    button.label:SetText(title)
    button:SetScript("OnClick", function()
        if self.selected == key then
            page:ScrollToTop()
            return
        end
        if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
        self:Select(key)
    end)
    button:SetScript("OnEnter", function()
        button.over = true
        paint(button, self.selected == key)
    end)
    button:SetScript("OnLeave", function()
        button.over = false
        paint(button, self.selected == key)
    end)

    page.frame:SetParent(self.container)
    page.frame:SetAllPoints(self.container)
    page.frame:Hide()
    self.order[#self.order + 1] = key
    self.entries[#self.entries + 1] = { key = key }
    self.pages[key], self.buttons[key] = page, button
    self.selected = self.selected or key
end

-- Shows a page (by its key; the first one for an unknown key) from its top, up to date, and lights its
-- button.
function Window:Select(key)
    if not self.pages[key] then key = self.order[1] end
    if not key then return end
    self.selected = key
    for other, page in pairs(self.pages) do
        if other ~= key then page.frame:Hide() end
    end
    for other, button in pairs(self.buttons) do
        paint(button, other == key)
    end
    local page = self.pages[key]
    page.frame:Show()
    page:ScrollToTop()
    page:Refresh()
    self:ScrollWithStick()
end

-- Tells Forever's controller navigation to scroll the shown page with the right stick (none for a page
-- that doesn't scroll), as the game's windows do. It ignores a window that doesn't have the controller
-- and refuses addons in combat, so it waits for combat to end.
function Window:ScrollWithStick()
    if not (SmartNavigation and SmartNavigation.SetScrollFrameForFrame and ns.IsControllerUI()) then return end
    ns.Later("settingsWindowStick", function()
        SmartNavigation:SetScrollFrameForFrame(self.frame, self.pages[self.selected].scroll)
    end)
end

-- key: the page to show (else the one it was on).
function Window:Open(key)
    if self.frame:IsShown() then
        if key and key ~= self.selected then self:Select(key) end
        self.frame:Raise()
        return
    end
    if self.pages[key] then self.selected = key end
    ns.ShowWindow(self.frame)
end

-- Closes the window, or opens it; with key, on another page it goes there instead of closing.
function Window:Toggle(key)
    if self.frame:IsShown() and (not key or key == self.selected) then
        self.frame:Hide()
        return
    end
    self:Open(key)
end
