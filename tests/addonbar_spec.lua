local T = require("testlib")
local Stubs = require("wow_stubs")
local describe, it = T.describe, T.it

-- Loads QoL with LibDBIcon and the named addon buttons (made as their addons load, before login),
-- then logs in. options.client: another client; options.noLibrary: no addon loaded LibDBIcon;
-- options.own: buttons addons make on their own, name -> Stubs.NewOwnAddonButton's options.
local function start(savedOptions, names, options)
    options = options or {}
    local ns = Stubs.LoadAddon({ client = options.client })
    if not options.noLibrary then
        Stubs.LoadLibDBIcon()
        for _, name in ipairs(names or {}) do Stubs.NewAddonButton(name, options.dbs and options.dbs[name]) end
    end
    for name, own in pairs(options.own or {}) do Stubs.NewOwnAddonButton(name, own) end
    Stubs.Login(savedOptions)
    return ns
end

local function lib() return _G.LibStub("LibDBIcon-1.0") end
-- A LibDBIcon button by its library name, else a button made without the library by its frame name.
local function button(name)
    local library = _G.LibStub and _G.LibStub("LibDBIcon-1.0", true)
    return library and library:GetMinimapButton(name) or _G[name]
end
local function bar(ns) return ns.AddonBar.bar end

-- Turns an option on (or sets it) as the settings page does, and lets the change run.
local function set(ns, key, value)
    ns.Options:Set(key, value)
    Stubs.RunTimers()
end

-- A button's place in the bar: its top-left corner's offset from the bar's, or nil when it isn't in
-- the bar.
local function slot(ns, name)
    local frame = button(name)
    if frame:GetParent() ~= bar(ns) then return nil end
    T.eq(frame:GetNumPoints(), 1, name .. " has one point")
    local point, relativeTo, relativePoint, x, y = frame:GetPoint(1)
    T.eq(point, "TOPLEFT")
    T.eq(relativeTo, bar(ns))
    T.eq(relativePoint, "TOPLEFT")
    return { x, y }
end

-- The names of the buttons the player sees in the bar, row by row from the top, left to right.
local function seen(ns)
    local frame = bar(ns)
    if not frame or not frame:IsShown() then return {} end
    local shown = {}
    for _, child in ipairs({ frame:GetChildren() }) do
        local name = child:GetName() and (child:GetName():gsub("^LibDBIcon10_", ""))
        local place = name and slot(ns, name)
        if place and button(name):IsShown() then shown[#shown + 1] = { name = name, x = place[1], y = place[2] } end
    end
    table.sort(shown, function(a, b)
        -- One row: a smaller button sits centred in its cell, a little lower.
        if math.abs(a.y - b.y) > 2 then return a.y > b.y end
        return a.x < b.x
    end)
    local names = {}
    for index, entry in ipairs(shown) do names[index] = entry.name end
    return names
end

-- Whether a button is where LibDBIcon alone puts it: on the minimap, at its saved angle.
local function atMinimap(name)
    local frame = button(name)
    local point = { frame:GetPoint(1) }
    return frame:GetParent() == _G.Minimap and frame:GetNumPoints() == 1 and point[1] == "CENTER"
        and point[2] == _G.Minimap
end

describe("Addon bar", function()
    it("is off by default and leaves the addon buttons at the minimap", function()
        local ns = start(nil, { "Details", "Questie" })
        T.eq(ns.Options:Get("addonBar"), false)
        T.truthy(atMinimap("Details"))
        T.truthy(atMinimap("Questie"))
        T.same(seen(ns), {})
    end)

    it("gathers the addon buttons in the bar, sorted by name, when ticked", function()
        local ns = start(nil, { "questie", "Details", "BugSack" })
        set(ns, "addonBar", true)
        T.same(seen(ns), { "BugSack", "Details", "questie" })
        T.truthy(bar(ns):IsShown())
    end)

    it("starts with the bar on when it was saved on", function()
        local ns = start({ addonBar = true }, { "Details", "BugSack" })
        T.same(seen(ns), { "BugSack", "Details" })
    end)

    it("puts every button back where its addon had it when unticked", function()
        local ns = start({ addonBar = true }, { "Details", "Questie" }, { dbs = { Questie = { minimapPos = 10 } } })
        set(ns, "addonBar", false)
        T.truthy(atMinimap("Details"))
        T.truthy(atMinimap("Questie"))
        local _, _, _, x = button("Questie"):GetPoint(1)
        T.truthy(math.abs(x - math.cos(math.rad(10)) * 105) < 0.01, "at its saved angle")
        T.falsy(bar(ns):IsShown(), "an empty bar doesn't show")
        T.eq(button("Questie").dragButtons.LeftButton, true, "dragged around the minimap again")
    end)

    it("keeps a button in the bar when its library places it on the minimap again", function()
        local ns = start({ addonBar = true }, { "Details", "Questie" })
        local before = slot(ns, "Questie")
        lib():Refresh("Questie")
        T.same(slot(ns, "Questie"), before)
        lib():SetButtonToPosition(button("Questie"), 40)
        T.same(slot(ns, "Questie"), before)
        Stubs.Fire("PLAYER_LOGIN")
        T.same(seen(ns), { "Details", "Questie" })
    end)

    it("takes the buttons in when the library places them at login after the bar did", function()
        local ns = Stubs.LoadAddon()
        Stubs.LoadLibDBIcon()
        Stubs.NewAddonButton("Questie")
        Stubs.NewAddonButton("Details")
        -- QoL listens to PLAYER_LOGIN before the library's frame here: the library places them after.
        Stubs.Login({ addonBar = true })
        T.same(seen(ns), { "Details", "Questie" })
    end)

    it("leaves a hidden button hidden, without a place, and shows it in its place again", function()
        local ns = start({ addonBar = true }, { "Details", "Questie", "BugSack" })
        lib():Hide("Details")
        T.falsy(button("Details"):IsShown())
        T.same(seen(ns), { "BugSack", "Questie" })
        T.same(slot(ns, "Questie"), { 12 + 31 + 2, -12 }, "takes the hidden one's place")
        lib():Show("Details")
        T.same(seen(ns), { "BugSack", "Details", "Questie" })
    end)

    it("takes a button that is hidden at login once its addon shows it", function()
        local ns = start({ addonBar = true }, { "Questie", "Details" }, { dbs = { Details = { hide = true } } })
        T.same(seen(ns), { "Questie" })
        lib():Show("Details")
        T.same(seen(ns), { "Details", "Questie" })
    end)

    it("takes a button made after login in its place by name", function()
        local ns = start({ addonBar = true }, { "Questie", "BugSack" })
        Stubs.NewAddonButton("Details")
        T.same(seen(ns), { "BugSack", "Details", "Questie" })
    end)

    it("hides the bar when every button in it is hidden", function()
        local ns = start({ addonBar = true }, { "Details" })
        lib():Hide("Details")
        T.falsy(bar(ns):IsShown())
        lib():Show("Details")
        T.truthy(bar(ns):IsShown())
    end)

    it("shows the bar again when its only button is shown through a refresh, which places it first", function()
        local ns = start({ addonBar = true }, { "Details" })
        lib():Hide("Details")
        T.falsy(bar(ns):IsShown())
        button("Details").db.hide = false
        lib():Refresh("Details")
        T.truthy(bar(ns):IsShown())
        T.same(seen(ns), { "Details" })
    end)

    it("shows the bar again when the addon shows its only button itself", function()
        local ns = start({ addonBar = true }, { "Details" })
        button("Details"):Hide()
        T.falsy(bar(ns):IsShown())
        button("Details"):Show()
        T.same(seen(ns), { "Details" })
        button("Details"):SetShown(false)
        T.falsy(bar(ns):IsShown())
        button("Details"):SetShown(true)
        T.same(seen(ns), { "Details" })
    end)

    it("does nothing without LibDBIcon", function()
        local ns = start({ addonBar = true }, nil, { noLibrary = true })
        T.eq(bar(ns), nil)
        T.same(ns.AddonBar.Buttons(), {})
    end)

    it("starts once an addon loaded after QoL brings LibDBIcon", function()
        local ns = start({ addonBar = true }, nil, { noLibrary = true })
        Stubs.LoadLibDBIcon()
        Stubs.Fire("PLAYER_LOGIN") -- the library's own frame, which places its buttons once logged in
        Stubs.NewAddonButton("Details")
        Stubs.Fire("ADDON_LOADED", "Details")
        T.same(seen(ns), { "Details" })
        Stubs.NewAddonButton("BugSack")
        T.same(seen(ns), { "BugSack", "Details" })
    end)
end)

describe("Addon bar layout", function()
    local NAMES = { "A1", "A2", "A3", "A4", "A5", "A6", "A7", "A8", "A9", "B1" }
    local SIZE, GAP, PADDING = 31, 2, 12

    it("fills rows of eight, left to right and top to bottom, at the buttons' size with a small gap", function()
        local ns = start({ addonBar = true }, NAMES)
        T.same(slot(ns, "A1"), { PADDING, -PADDING })
        T.same(slot(ns, "A2"), { PADDING + SIZE + GAP, -PADDING })
        T.same(slot(ns, "A8"), { PADDING + 7 * (SIZE + GAP), -PADDING })
        T.same(slot(ns, "A9"), { PADDING, -(PADDING + SIZE + GAP) })
        T.same(slot(ns, "B1"), { PADDING + SIZE + GAP, -(PADDING + SIZE + GAP) })
        T.eq(button("A1"):GetWidth(), SIZE, "keeps its size")
        T.eq(bar(ns):GetWidth(), 2 * PADDING + 8 * SIZE + 7 * GAP)
        T.eq(bar(ns):GetHeight(), 2 * PADDING + 2 * SIZE + GAP)
    end)

    it("makes rows of the chosen length at once", function()
        local ns = start({ addonBar = true }, NAMES)
        set(ns, "addonBarPerRow", 1)
        T.same(slot(ns, "A2"), { PADDING, -(PADDING + SIZE + GAP) })
        T.eq(bar(ns):GetWidth(), 2 * PADDING + SIZE)
        T.eq(bar(ns):GetHeight(), 2 * PADDING + 10 * SIZE + 9 * GAP)
        set(ns, "addonBarPerRow", 20)
        T.eq(bar(ns):GetWidth(), 2 * PADDING + 10 * SIZE + 9 * GAP, "as wide as its buttons")
        T.eq(bar(ns):GetHeight(), 2 * PADDING + SIZE)
    end)

    it("grows right and down from its top-left corner", function()
        local ns = start({ addonBar = true }, { "A1" })
        local point = { bar(ns):GetPoint(1) }
        T.same(point, { "TOPLEFT", _G.Minimap, "BOTTOMLEFT", 0, -24 }, "just below the minimap")
        Stubs.NewAddonButton("A2")
        T.same({ bar(ns):GetPoint(1) }, point)
        T.same(slot(ns, "A1"), { PADDING, -PADDING })
    end)
end)

describe("Addon bar buttons", function()
    it("does nothing when a button in the bar is dragged, and leaves the addon's saved data alone", function()
        local ns = start({ addonBar = true }, { "Details" }, { dbs = { Details = { minimapPos = 10 } } })
        local db = button("Details").db
        local before = slot(ns, "Details")
        Stubs.DragTo(button("Details"), 100, 100)
        T.same(slot(ns, "Details"), before)
        T.eq(db.minimapPos, 10)
        T.eq(db.lock, nil, "not locked through the library")
    end)

    it("clicks as it does at the minimap", function()
        start({ addonBar = true }, { "Details" })
        button("Details"):Click()
        T.same(Stubs.state().addonButtonClicks, { { "Details", "LeftButton" } })
    end)

    it("keeps working through combat", function()
        local ns = start({ addonBar = true }, { "Details", "Questie" })
        Stubs.SetCombat(true)
        lib():Hide("Details")
        Stubs.NewAddonButton("BugSack")
        set(ns, "addonBarPerRow", 1)
        T.same(seen(ns), { "BugSack", "Questie" })
        Stubs.SetCombat(false)
    end)
end)

describe("Addon bar border", function()
    -- The bar's textures that show.
    local function drawn(ns)
        local count = 0
        for _, region in ipairs({ bar(ns):GetRegions() }) do
            if region.kind == "Texture" and region:IsShown() then count = count + 1 end
        end
        return count
    end

    it("is Forever's bronze band around a dark background by default", function()
        local ns = start({ addonBar = true }, { "Details" })
        T.eq(ns.Options:Get("addonBarBorder"), "bronze")
        local bronze, background = 0, false
        for _, region in ipairs({ bar(ns):GetRegions() }) do
            if region.texture == "Interface\\AddOns\\QoL\\Media\\MinimapSquareBorder" then bronze = bronze + 1 end
            if region.color and region.color[4] > 0.5 and region.color[1] == 0 then background = true end
        end
        T.eq(bronze, 8, "four corners and four sides")
        T.truthy(background)
    end)

    it("draws nothing around or behind the buttons when Transparent, at once", function()
        local ns = start({ addonBar = true }, { "Details" })
        set(ns, "addonBarBorder", "transparent")
        T.eq(drawn(ns), 0)
        T.same(slot(ns, "Details"), { 0, 0 }, "no room for a border")
        T.eq(bar(ns):GetWidth(), 31)
        set(ns, "addonBarBorder", "bronze")
        T.eq(drawn(ns), 9)
        T.same(slot(ns, "Details"), { 12, -12 })
    end)
end)

describe("Addon bar on mouse-over", function()
    local function lastFade(ns)
        local played = bar(ns).animationGroups[1].played
        return played[#played]
    end

    it("shows fully without it", function()
        local ns = start({ addonBar = true }, { "Details" })
        T.eq(bar(ns):GetAlpha(), 1)
    end)

    it("is invisible until the mouse comes over it, then fades in quickly", function()
        local ns = start({ addonBar = true }, { "Details" })
        set(ns, "addonBarMouseOver", true)
        T.eq(bar(ns):GetAlpha(), 0)
        Stubs.Hover(bar(ns))
        T.eq(bar(ns):GetAlpha(), 1)
        T.same({ lastFade(ns).from, lastFade(ns).to }, { 0, 1 })
        T.truthy(lastFade(ns).duration <= 0.2, "quickly")
    end)

    it("fades out a second after the mouse left it, not before", function()
        local ns = start({ addonBarMouseOver = true, addonBar = true }, { "Details" })
        Stubs.Hover(bar(ns))
        Stubs.Hover(nil)
        Stubs.RunTimers()
        T.eq(bar(ns):GetAlpha(), 1, "still there right after")
        Stubs.AdvanceTime()
        T.eq(bar(ns):GetAlpha(), 0)
        T.same({ lastFade(ns).from, lastFade(ns).to }, { 1, 0 })
    end)

    it("stays while the mouse is over one of its buttons", function()
        local ns = start({ addonBarMouseOver = true, addonBar = true }, { "Details", "Questie" })
        Stubs.Hover(bar(ns))
        Stubs.Hover(button("Details"))
        Stubs.AdvanceTime()
        T.eq(bar(ns):GetAlpha(), 1)
        Stubs.Hover(button("Questie"))
        Stubs.AdvanceTime()
        T.eq(bar(ns):GetAlpha(), 1)
        Stubs.Hover(nil)
        Stubs.AdvanceTime()
        T.eq(bar(ns):GetAlpha(), 0)
    end)

    it("shows when the mouse comes straight onto a button", function()
        local ns = start({ addonBarMouseOver = true, addonBar = true }, { "Details" })
        Stubs.Hover(button("Details"))
        T.eq(bar(ns):GetAlpha(), 1)
    end)

    it("ignores an earlier leave when the mouse came back", function()
        local ns = start({ addonBarMouseOver = true, addonBar = true }, { "Details" })
        Stubs.Hover(bar(ns))
        Stubs.Hover(nil)
        Stubs.Hover(bar(ns))
        Stubs.AdvanceTime()
        T.eq(bar(ns):GetAlpha(), 1)
    end)

    it("doesn't show for the minimap", function()
        local ns = start({ addonBarMouseOver = true, addonBar = true }, { "Details" })
        Stubs.Hover(_G.Minimap)
        T.eq(bar(ns):GetAlpha(), 0)
    end)

    it("leaves the buttons' own alpha alone", function()
        local ns = start({ addonBarMouseOver = true, addonBar = true }, { "Details" })
        Stubs.Hover(button("Details"))
        Stubs.Hover(nil)
        Stubs.AdvanceTime()
        T.eq(bar(ns):GetAlpha(), 0)
        T.eq(button("Details"):GetAlpha(), 1)
    end)

    it("shows fully again when unticked", function()
        local ns = start({ addonBarMouseOver = true, addonBar = true }, { "Details" })
        set(ns, "addonBarMouseOver", false)
        T.eq(bar(ns):GetAlpha(), 1)
    end)
end)

-- Logs in again with the saved variables QoL left (QoLDB), LibDBIcon and the named buttons.
local function reload(names)
    local saved = _G.QoLDB
    local ns = Stubs.LoadAddon()
    Stubs.LoadLibDBIcon()
    for _, name in ipairs(names) do Stubs.NewAddonButton(name) end
    _G.QoLDB = saved
    Stubs.Fire("ADDON_LOADED", "QoL")
    Stubs.Fire("PLAYER_LOGIN")
    Stubs.Fire("PLAYER_ENTERING_WORLD")
    Stubs.RunTimers()
    return ns
end

describe("Addon bar position", function()
    -- UIParent's middle is at 960, 540; the bar of one button is 55 across with its bronze border.
    it("moves only while unlocked, by a handle over it, and keeps its top-left corner", function()
        local ns = start({ addonBar = true }, { "Details" })
        local handle = ns.AddonBar.handle
        T.falsy(handle:IsShown())
        ns.AddonBar.SetUnlocked(true)
        T.truthy(ns.AddonBar.IsUnlocked())
        T.truthy(handle:IsShown())
        T.truthy(handle:GetFrameStrata() == "HIGH", "over the buttons")
        Stubs.DragTo(handle, 960 + 100, 540 - 50)
        -- Its middle at 1060, 490: its top-left corner at 1032.5, 517.5, rounded.
        T.eq(ns.Options:Get("addonBarX"), 73)
        T.eq(ns.Options:Get("addonBarY"), -22)
        T.same({ bar(ns):GetPoint(1) }, { "TOPLEFT", _G.UIParent, "CENTER", 73, -22 })
        ns.AddonBar.SetUnlocked(false)
        T.falsy(handle:IsShown())
        T.falsy(ns.AddonBar.IsUnlocked())
    end)

    it("doesn't move while locked", function()
        local ns = start({ addonBar = true }, { "Details" })
        ns.AddonBar.handle:Show() -- even if the handle were there
        Stubs.DragTo(ns.AddonBar.handle, 200, 200)
        T.eq(ns.Options:Get("addonBarX"), nil)
    end)

    it("is kept on the screen", function()
        local ns = start({ addonBar = true }, { "Details" })
        T.truthy(bar(ns):IsClampedToScreen())
        T.truthy(bar(ns):IsMovable())
    end)

    it("keeps its place across a reload", function()
        local ns = start({ addonBar = true }, { "Details" })
        ns.AddonBar.SetUnlocked(true)
        Stubs.DragTo(ns.AddonBar.handle, 960 + 100, 540 - 50)
        ns = reload({ "Details" })
        T.same({ bar(ns):GetPoint(1) }, { "TOPLEFT", _G.UIParent, "CENTER", 73, -22 })
        T.falsy(ns.AddonBar.IsUnlocked(), "locked after a reload")
    end)

    it("goes back below the minimap on Reset position", function()
        local ns = start({ addonBar = true, addonBarX = 73, addonBarY = -22 }, { "Details" })
        ns.AddonBar.ResetPosition()
        T.same({ bar(ns):GetPoint(1) }, { "TOPLEFT", _G.Minimap, "BOTTOMLEFT", 0, -24 })
        T.eq(ns.Options:Get("addonBarX"), nil)
    end)

    it("shows fully while unlocked, even on mouse-over", function()
        local ns = start({ addonBar = true, addonBarMouseOver = true }, { "Details" })
        T.eq(bar(ns):GetAlpha(), 0)
        ns.AddonBar.SetUnlocked(true)
        T.eq(bar(ns):GetAlpha(), 1)
        Stubs.Hover(bar(ns))
        Stubs.Hover(nil)
        Stubs.AdvanceTime()
        T.eq(bar(ns):GetAlpha(), 1, "doesn't fade while unlocked")
        ns.AddonBar.SetUnlocked(false)
        T.eq(bar(ns):GetAlpha(), 0)
    end)

    it("tells the page when it's unlocked or locked", function()
        local ns = start({ addonBar = true }, { "Details" })
        local heard = 0
        ns.AddonBar.OnChange(function() heard = heard + 1 end)
        ns.AddonBar.SetUnlocked(true)
        ns.AddonBar.SetUnlocked(false)
        T.eq(heard, 2)
    end)
end)

describe("Addon buttons kept at the minimap", function()
    it("lists this session's buttons by name, each in the bar unless kept", function()
        local ns = start({ addonBar = true }, { "questie", "Details" })
        T.same(ns.AddonBar.Buttons(), { { name = "Details", label = "Details", inBar = true },
            { name = "questie", label = "questie", inBar = true } })
    end)

    it("sends a button back to the minimap when taken out, and into the bar again", function()
        local ns = start({ addonBar = true }, { "Questie", "Details" }, { dbs = { Questie = { minimapPos = 10 } } })
        ns.AddonBar.SetInBar("Questie", false)
        T.truthy(atMinimap("Questie"))
        T.eq(button("Questie").dragButtons.LeftButton, true, "dragged around the minimap as without QoL")
        Stubs.DragTo(button("Questie"), 0, 0)
        T.eq(button("Questie").db.minimapPos, 90, "its addon saved the new spot")
        T.same(seen(ns), { "Details" })
        T.same(_G.QoLDB.addonBarKept, { Questie = true })
        T.same(ns.AddonBar.Buttons()[2], { name = "Questie", label = "Questie", inBar = false })
        ns.AddonBar.SetInBar("Questie", true)
        T.same(seen(ns), { "Details", "Questie" })
        T.same(_G.QoLDB.addonBarKept, {})
    end)

    it("keeps the choice across a reload and for an addon not loaded this session", function()
        local ns = start({ addonBar = true }, { "Questie", "Details" })
        ns.AddonBar.SetInBar("Questie", false)
        _G.QoLDB.addonBarKept.OldAddon = true
        ns = reload({ "Questie", "Details" })
        T.truthy(atMinimap("Questie"))
        T.same(seen(ns), { "Details" })
        T.same(_G.QoLDB.addonBarKept, { Questie = true, OldAddon = true })
        T.same(ns.AddonBar.Buttons(), { { name = "Details", label = "Details", inBar = true },
            { name = "Questie", label = "Questie", inBar = false } })
    end)

    it("saves nothing until a button is kept, and leaves a saved value it doesn't understand alone", function()
        local ns = start({ addonBar = true }, { "Details" })
        ns.AddonBar.Buttons()
        T.eq(_G.QoLDB.addonBarKept, nil)
        _G.QoLDB.addonBarKept = "a newer QoL's"
        ns = reload({ "Details" })
        T.same(seen(ns), { "Details" })
        ns.AddonBar.SetInBar("Details", false)
        T.eq(_G.QoLDB.addonBarKept, "a newer QoL's")
    end)

    it("keeps a button at the minimap that its addon makes after login", function()
        local ns = start({ addonBar = true }, { "Details" })
        ns.AddonBar.SetInBar("Questie", false)
        Stubs.NewAddonButton("Questie")
        T.truthy(atMinimap("Questie"))
        T.same(seen(ns), { "Details" })
    end)

    it("tells the page of a new button", function()
        local ns = start({ addonBar = true }, { "Details" })
        local heard = 0
        ns.AddonBar.OnChange(function() heard = heard + 1 end)
        Stubs.NewAddonButton("Questie")
        T.eq(heard, 1)
    end)

    it("hides the bar when every button is kept at the minimap", function()
        local ns = start({ addonBar = true }, { "Details" })
        ns.AddonBar.SetInBar("Details", false)
        T.falsy(bar(ns):IsShown())
    end)
end)

-- Buttons addons make on their own minimap, without LibDBIcon: Zygor's at load, CheapUpgrades' on
-- PLAYER_LOGIN, OpenMap's (made the same way) by tests after login.
local ZYGOR = "ZygorGuidesViewerMapIcon"
local CHEAP = "CheapUpgradesMinimapButton"
local OPENMAP = "OpenMapMinimapButton"
-- Points on the minimap (the nil frame: Stubs.NewOwnAddonButton and ownSpot fill it in).
local ZYGOR_SPOT = { "TOPLEFT", nil, "TOPLEFT", 3, -4 }
local CHEAP_SPOT = { "CENTER", nil, "CENTER", 52, -80 }

local function zygor(extra)
    local options = { addon = "ZygorGuidesViewerForever", title = "|cffe3a003Zygor|r Guides Viewer" }
    for key, value in pairs(extra or {}) do options[key] = value end
    return options
end
local function cheap()
    return { addon = "CheapUpgrades", title = "CheapUpgrades", width = 31, height = 31, at = "login" }
end

-- Asserts that a button made without the library is where its addon put it: on the minimap, at
-- point (its relative frame the minimap when unset).
local function ownSpot(name, point)
    local frame = _G[name]
    T.eq(frame:GetParent(), _G.Minimap, name .. " is on the minimap")
    T.eq(frame:GetNumPoints(), 1, name .. " has one point")
    T.same({ frame:GetPoint(1) }, { point[1], point[2] or _G.Minimap, point[3], point[4], point[5] })
end

describe("Addon buttons made without LibDBIcon", function()
    it("go in the bar with the LibDBIcon ones, in one list sorted by their addon's title", function()
        local ns = start({ addonBar = true }, { "Details", "Questie" },
            { own = { [ZYGOR] = zygor(), [CHEAP] = cheap(), AaaMinimapButton = { addon = "Aaa", title = "Zzz" } } })
        T.same(seen(ns), { CHEAP, "Details", "Questie", ZYGOR, "AaaMinimapButton" })
        T.same(ns.AddonBar.Buttons(), {
            { name = CHEAP, label = "CheapUpgrades", inBar = true },
            { name = "Details", label = "Details", inBar = true },
            { name = "Questie", label = "Questie", inBar = true },
            { name = ZYGOR, label = "Zygor Guides Viewer", inBar = true },
            { name = "AaaMinimapButton", label = "Zzz", inBar = true },
        })
    end)

    it("are listed under their frame name when their addon can't be told", function()
        local ns = start({ addonBar = true }, nil, { own = { [OPENMAP] = { addon = "OpenMap" } } })
        T.same(ns.AddonBar.Buttons(), { { name = OPENMAP, label = OPENMAP, inBar = true } })
    end)

    it("are taken when their addon makes them on PLAYER_LOGIN after QoL's handler", function()
        local ns = start({ addonBar = true }, nil, { own = { [CHEAP] = cheap() } })
        T.same(seen(ns), { CHEAP })
    end)

    it("are taken about two seconds after login when made later in the login", function()
        local ns = start({ addonBar = true }, { "Details" })
        Stubs.NewOwnAddonButton(OPENMAP, { addon = "OpenMap" })
        Stubs.RunTimers()
        T.same(seen(ns), { "Details" })
        Stubs.AdvanceTime()
        T.same(seen(ns), { "Details", OPENMAP })
    end)

    it("are taken when a load-on-demand addon loads after login, and not before", function()
        local ns = start({ addonBar = true }, { "Details" })
        Stubs.AdvanceTime()
        Stubs.NewOwnAddonButton(OPENMAP, { addon = "OpenMap" })
        Stubs.RunTimers()
        T.same(seen(ns), { "Details" })
        Stubs.Fire("ADDON_LOADED", "OpenMap")
        Stubs.RunTimers()
        T.same(seen(ns), { "Details", OPENMAP })
    end)

    it("are collected without LibDBIcon", function()
        local ns = start({ addonBar = true }, nil, { noLibrary = true, own = { [ZYGOR] = zygor() } })
        T.same(seen(ns), { ZYGOR })
        T.same(ns.AddonBar.Buttons(), { { name = ZYGOR, label = "Zygor Guides Viewer", inBar = true } })
    end)

    it("stay in the bar when their addon places them on the minimap again", function()
        local ns = start({ addonBar = true }, { "Details" }, { own = { [CHEAP] = cheap() } })
        local before = slot(ns, CHEAP)
        _G[CHEAP]:ClearAllPoints()
        _G[CHEAP]:SetPoint("CENTER", _G.Minimap, "CENTER", -80, 52)
        T.same(slot(ns, CHEAP), before)
    end)

    it("take no place while their addon hides them, and the bar hides with none shown", function()
        local ns = start({ addonBar = true }, nil, { own = { [ZYGOR] = zygor(), [CHEAP] = cheap() } })
        _G[ZYGOR]:Hide()
        T.same(seen(ns), { CHEAP })
        T.same(slot(ns, CHEAP), { 12, -12 })
        _G[CHEAP]:Hide()
        T.falsy(bar(ns):IsShown())
        _G[ZYGOR]:Show()
        T.same(seen(ns), { ZYGOR })
    end)

    it("don't move when dragged in the bar, and click as at the minimap", function()
        local ns = start({ addonBar = true }, nil, { own = { [ZYGOR] = zygor() } })
        local before = slot(ns, ZYGOR)
        Stubs.DragTo(_G[ZYGOR], 100, 100)
        T.same(slot(ns, ZYGOR), before)
        T.eq(_G[ZYGOR].center, nil, "not moved")
        _G[ZYGOR]:Click()
        T.same(Stubs.state().addonButtonClicks, { { ZYGOR, "LeftButton" } })
    end)

    it("keep working through combat", function()
        local ns = start({ addonBar = true }, nil, { own = { [ZYGOR] = zygor() } })
        Stubs.AdvanceTime()
        Stubs.SetCombat(true)
        Stubs.NewOwnAddonButton(OPENMAP, { addon = "OpenMap" })
        Stubs.Fire("ADDON_LOADED", "OpenMap")
        Stubs.RunTimers()
        _G[ZYGOR]:Hide()
        T.same(seen(ns), { OPENMAP })
        Stubs.SetCombat(false)
    end)

    it("go back where their addon had them when the bar is unticked, and in again", function()
        local ns = start({ addonBar = true }, nil, { own = { [ZYGOR] = zygor({ point = ZYGOR_SPOT }), [CHEAP] = cheap() } })
        set(ns, "addonBar", false)
        ownSpot(ZYGOR, ZYGOR_SPOT)
        ownSpot(CHEAP, CHEAP_SPOT)
        T.eq(_G[ZYGOR]:GetFrameLevel(), 8)
        T.eq(_G[ZYGOR].dragButtons.LeftButton, true, "dragged as without QoL")
        Stubs.DragTo(_G[ZYGOR], 100, 100)
        T.same(_G[ZYGOR].center, { 100, 100 }, "its addon moves it again")
        set(ns, "addonBar", true)
        T.same(seen(ns), { CHEAP, ZYGOR })
    end)

    it("aren't saved by the game's layout cache at their spot in the bar, and are again when given back", function()
        local ns = start(nil, nil, { own = { [ZYGOR] = zygor({ point = ZYGOR_SPOT }) } })
        Stubs.DragTo(_G[ZYGOR], 100, 100) -- the player placed it on the minimap before
        T.truthy(_G[ZYGOR]:IsUserPlaced())
        set(ns, "addonBar", true)
        T.falsy(_G[ZYGOR]:IsUserPlaced(), "the cache would save the bar's spot at logout")
        set(ns, "addonBar", false)
        T.truthy(_G[ZYGOR]:IsUserPlaced(), "where the player put it stays saved")
    end)

    it("are kept at the minimap by frame name, across a reload", function()
        local own = { [ZYGOR] = zygor({ point = ZYGOR_SPOT }), [CHEAP] = cheap() }
        local ns = start({ addonBar = true }, nil, { own = own })
        ns.AddonBar.SetInBar(ZYGOR, false)
        ownSpot(ZYGOR, ZYGOR_SPOT)
        T.same(_G.QoLDB.addonBarKept, { [ZYGOR] = true })
        T.same(seen(ns), { CHEAP })
        T.same(ns.AddonBar.Buttons()[2], { name = ZYGOR, label = "Zygor Guides Viewer", inBar = false })
        local saved = _G.QoLDB
        ns = Stubs.LoadAddon()
        for name, options in pairs(own) do Stubs.NewOwnAddonButton(name, options) end
        _G.QoLDB = saved
        Stubs.Fire("ADDON_LOADED", "QoL")
        Stubs.Fire("PLAYER_LOGIN")
        Stubs.RunTimers()
        Stubs.AdvanceTime()
        ownSpot(ZYGOR, ZYGOR_SPOT)
        T.same(seen(ns), { CHEAP })
        ns.AddonBar.SetInBar(ZYGOR, true)
        T.same(seen(ns), { CHEAP, ZYGOR })
    end)

    it("aren't taken twice by scanning again", function()
        local ns = start({ addonBar = true }, nil, { own = { [ZYGOR] = zygor({ point = ZYGOR_SPOT }), [CHEAP] = cheap() } })
        ns.AddonBar.SetInBar(CHEAP, false)
        Stubs.Fire("ADDON_LOADED", "Something")
        Stubs.Fire("ADDON_LOADED", "SomethingElse")
        Stubs.RunTimers()
        Stubs.AdvanceTime()
        T.same(seen(ns), { ZYGOR })
        T.eq(_G[CHEAP]:GetParent(), _G.Minimap, "a kept one stays kept")
        T.eq(#ns.AddonBar.Buttons(), 2)
        set(ns, "addonBar", false)
        ownSpot(ZYGOR, ZYGOR_SPOT)
    end)

    it("leave alone what isn't an addon button", function()
        local ns = start({ addonBar = true }, nil, { own = {
            [ZYGOR] = zygor(),
            ZygorGuidesViewerMapArrow = zygor({ kind = "Model", width = 40, height = 40 }),
            ZygorGuidesViewerMapArrowFrame = zygor({ kind = "Frame" }),
            ZGVMarker1Mini = zygor({ width = 20, height = 20 }),
            BigMinimapButton = { addon = "Big", width = 41, height = 20 },
            LibDBIcon10_NotRegistered = { addon = "Some" },
            MinimapZoomIn = { blizzard = true },
            FarButton = { addon = "Far", parent = "MinimapCluster" },
        } })
        local unnamed = _G.CreateFrame("Button", nil, _G.Minimap)
        unnamed:SetSize(20, 20)
        local ours = _G.CreateFrame("Button", "QoLMinimapThing", _G.Minimap)
        ours:SetSize(20, 20)
        Stubs.Fire("ADDON_LOADED", "Something")
        Stubs.RunTimers()
        Stubs.AdvanceTime()
        T.same(seen(ns), { ZYGOR })
        for _, name in ipairs({ "ZygorGuidesViewerMapArrow", "ZygorGuidesViewerMapArrowFrame", "ZGVMarker1Mini",
            "BigMinimapButton", "LibDBIcon10_NotRegistered", "MinimapZoomIn" }) do
            T.eq(_G[name]:GetParent(), _G.Minimap, name .. " stays on the minimap")
        end
        T.eq(unnamed:GetParent(), _G.Minimap)
        T.eq(ours:GetParent(), _G.Minimap)
        T.eq(_G.FarButton:GetParent(), _G.MinimapCluster)
        T.eq(#ns.AddonBar.Buttons(), 1)
    end)
end)

describe("Addon bar on other clients", function()
    for _, client in ipairs({ "classicEra", "retail" }) do
        it("works on " .. client, function()
            local ns = start({ addonBar = true }, { "Questie", "Details" }, { client = client })
            T.same(seen(ns), { "Details", "Questie" })
            set(ns, "addonBar", false)
            T.truthy(atMinimap("Details"))
        end)
    end
end)
