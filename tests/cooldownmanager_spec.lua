local T = require("testlib")
local Stubs = require("wow_stubs")
local describe, it = T.describe, T.it

local ROWS = { "EssentialCooldownViewer", "UtilityCooldownViewer", "BuffIconCooldownViewer", "BuffBarCooldownViewer" }
local BORDER = "UI-HUD-CoolDownManager-IconOverlay"

-- Loads the addon with the game's Cooldown Manager, three icons a row, then logs in.
local function start(savedOptions)
    local ns = Stubs.LoadAddon()
    Stubs.NewCooldownManager()
    Stubs.Login(savedOptions)
    return ns
end

-- The frame an icon's art is in: the icon itself, or on the bar row the frame beside the bar.
local function art(icon)
    return icon.Icon.kind == "Frame" and icon.Icon or icon
end

local function border(icon)
    for _, region in ipairs({ art(icon):GetRegions() }) do
        if region:GetAtlas() == BORDER then return region end
    end
    error("an icon without a border")
end

-- Every icon the four rows show, with its row's name.
local function icons()
    local all = {}
    for _, name in ipairs(ROWS) do
        for _, icon in ipairs(Stubs.CooldownIcons(name)) do all[#all + 1] = { row = name, icon = icon } end
    end
    return all
end

local function borderAlphas()
    local alphas = {}
    for index, entry in ipairs(icons()) do alphas[index] = border(entry.icon):GetAlpha() end
    return alphas
end

local function all(count, alpha)
    local alphas = {}
    for index = 1, count do alphas[index] = alpha end
    return alphas
end

-- Everything on an icon the feature could change: each texture, mask and frame in it, however deep,
-- except the border's alpha.
local function snapshot(icon)
    local shot = {}
    local function add(region)
        local points = {}
        for i, p in ipairs(region.points) do points[i] = { p[1], p[3], p[4], p[5] } end
        local masks = 0
        for _ in pairs(region.masks or {}) do masks = masks + 1 end
        shot[#shot + 1] = { kind = region.kind, atlas = region.atlas, texture = region.texture, shown = region.shown,
            alpha = region.atlas ~= BORDER and region:GetAlpha() or nil, blend = region:GetBlendMode(),
            width = region.width, height = region.height, points = points, layer = { region:GetDrawLayer() },
            masks = masks, parent = region.parent ~= nil }
    end
    local function walk(frame)
        for _, region in ipairs({ frame:GetRegions() }) do add(region) end
        for _, child in ipairs({ frame:GetChildren() }) do
            add(child)
            walk(child)
        end
    end
    add(icon)
    walk(icon)
    return shot
end

local function snapshots()
    local shots = {}
    for index, entry in ipairs(icons()) do shots[index] = snapshot(entry.icon) end
    return shots
end

-- The four rows' alphas: 0 is see-through.
local function rowAlphas()
    local alphas = {}
    for index, name in ipairs(ROWS) do alphas[index] = _G[name]:GetAlpha() end
    return alphas
end

describe("cooldown manager's hide conditions", function()
    -- Each hide condition, its options' end, and how the character gets into its state and out again.
    local CONDITIONS = {
        { key = "Resting", into = function() Stubs.SetCharacter({ resting = true }, "PLAYER_UPDATE_RESTING") end,
            out = function() Stubs.SetCharacter({ resting = false }, "PLAYER_UPDATE_RESTING") end },
        { key = "Mounted", into = function() Stubs.SetCharacter({ mounted = true }, "PLAYER_MOUNT_DISPLAY_CHANGED") end,
            out = function() Stubs.SetCharacter({ mounted = false }, "PLAYER_MOUNT_DISPLAY_CHANGED") end },
        { key = "DeadOrFlying", into = function() Stubs.SetCharacter({ dead = true }, "PLAYER_DEAD") end,
            out = function() Stubs.SetCharacter({ dead = false }, "PLAYER_UNGHOST") end },
        { key = "Solo", into = function() Stubs.SetGroup(false) end, out = function() Stubs.SetGroup(true) end },
    }
    local ROW_KEYS = { "Essential", "Utility", "Buffs", "Bars" }

    -- In a group, alive, on foot and out of town, so no condition holds at login.
    local function startGrouped(savedOptions)
        Stubs.LoadAddon()
        Stubs.NewCooldownManager()
        Stubs.state().inGroup = true
        Stubs.Login(savedOptions)
    end

    for _, condition in ipairs(CONDITIONS) do
        for index, row in ipairs(ROW_KEYS) do
            it("hides the " .. row .. " row only while " .. condition.key .. ", with its box ticked", function()
                startGrouped({ ["cooldownHide" .. row .. condition.key] = true })
                T.same(rowAlphas(), { 1, 1, 1, 1 })
                condition.into()
                Stubs.RunTimers()
                local expected = { 1, 1, 1, 1 }
                expected[index] = 0
                T.same(rowAlphas(), expected)
                condition.out()
                Stubs.RunTimers()
                T.same(rowAlphas(), { 1, 1, 1, 1 })
            end)
        end
    end

    it("hides a row while any of its ticked conditions holds", function()
        startGrouped({ cooldownHideUtilityResting = true, cooldownHideUtilityMounted = true })
        Stubs.SetCharacter({ resting = true }, "PLAYER_UPDATE_RESTING")
        Stubs.SetCharacter({ mounted = true }, "PLAYER_MOUNT_DISPLAY_CHANGED")
        Stubs.RunTimers()
        T.same(rowAlphas(), { 1, 0, 1, 1 })
        Stubs.SetCharacter({ resting = false }, "PLAYER_UPDATE_RESTING")
        Stubs.RunTimers()
        T.same(rowAlphas(), { 1, 0, 1, 1 }, "still mounted")
        Stubs.SetCharacter({ mounted = false }, "PLAYER_MOUNT_DISPLAY_CHANGED")
        Stubs.RunTimers()
        T.same(rowAlphas(), { 1, 1, 1, 1 })
    end)

    it("hides the rows from login when the condition holds already", function()
        Stubs.LoadAddon()
        Stubs.NewCooldownManager()
        Stubs.Login({ cooldownHideBarsSolo = true })
        T.same(rowAlphas(), { 1, 1, 1, 0 })
    end)

    it("hides and shows the rows in combat too", function()
        startGrouped({ cooldownHideEssentialMounted = true, cooldownHideBuffsSolo = true })
        Stubs.SetCombat(true)
        Stubs.SetCharacter({ mounted = true }, "PLAYER_MOUNT_DISPLAY_CHANGED")
        Stubs.SetGroup(false)
        Stubs.RunTimers()
        T.same(rowAlphas(), { 0, 1, 0, 1 })
        Stubs.SetCharacter({ mounted = false }, "PLAYER_MOUNT_DISPLAY_CHANGED")
        Stubs.RunTimers()
        T.same(rowAlphas(), { 1, 1, 0, 1 })
    end)

    it("keeps a row hidden after it rebuilds", function()
        startGrouped({ cooldownHideEssentialMounted = true })
        Stubs.SetCharacter({ mounted = true }, "PLAYER_MOUNT_DISPLAY_CHANGED")
        Stubs.RunTimers()
        Stubs.RebuildCooldownRow("EssentialCooldownViewer", 5)
        Stubs.RunTimers()
        T.same(rowAlphas(), { 0, 1, 1, 1 })
    end)

    it("leaves a row the game hides hidden, and doesn't show it when the condition ends", function()
        startGrouped({ cooldownHideEssentialMounted = true })
        local essential = Stubs.state().rawFrames[_G.EssentialCooldownViewer]
        essential:Hide()
        Stubs.SetCharacter({ mounted = true }, "PLAYER_MOUNT_DISPLAY_CHANGED")
        Stubs.RunTimers()
        Stubs.SetCharacter({ mounted = false }, "PLAYER_MOUNT_DISPLAY_CHANGED")
        Stubs.RunTimers()
        T.falsy(essential:IsShown())
    end)

    it("shows every row while Edit Mode is open, and hides them again after", function()
        startGrouped({ cooldownHideEssentialMounted = true, cooldownHideUtilityMounted = true })
        Stubs.SetCharacter({ mounted = true }, "PLAYER_MOUNT_DISPLAY_CHANGED")
        Stubs.RunTimers()
        Stubs.OpenEditMode()
        Stubs.NextFrame()
        T.same(rowAlphas(), { 1, 1, 1, 1 })
        Stubs.CloseEditMode()
        Stubs.RunTimers()
        T.same(rowAlphas(), { 0, 0, 1, 1 })
    end)

    it("shows every row while the game's Cooldown Manager settings are open", function()
        startGrouped({ cooldownHideBuffsResting = true })
        Stubs.SetCharacter({ resting = true }, "PLAYER_UPDATE_RESTING")
        Stubs.RunTimers()
        Stubs.ShowCooldownSettings(true)
        Stubs.RunTimers()
        T.same(rowAlphas(), { 1, 1, 1, 1 })
        Stubs.ShowCooldownSettings(false)
        Stubs.RunTimers()
        T.same(rowAlphas(), { 1, 1, 0, 1 })
    end)

    -- Edit Mode applies a layout (at login, on a layout or spec change): it sets each row's alpha to
    -- the layout's Opacity, then says so with event.
    for _, change in ipairs({ { "EDIT_MODE_LAYOUTS_UPDATED" }, { "PLAYER_SPECIALIZATION_CHANGED", "player" } }) do
        it("keeps a row hidden when Edit Mode applies its opacity (" .. change[1] .. "), and shows it at that after",
            function()
                startGrouped({ cooldownHideEssentialMounted = true })
                Stubs.SetCharacter({ mounted = true }, "PLAYER_MOUNT_DISPLAY_CHANGED")
                Stubs.RunTimers()
                Stubs.state().rawFrames[_G.EssentialCooldownViewer]:SetAlpha(0.8)
                Stubs.Fire(change[1], change[2])
                Stubs.RunTimers()
                T.same(rowAlphas(), { 0, 1, 1, 1 })
                Stubs.SetCharacter({ mounted = false }, "PLAYER_MOUNT_DISPLAY_CHANGED")
                Stubs.RunTimers()
                T.same(rowAlphas(), { 0.8, 1, 1, 1 })
            end)
    end

    it("keeps the opacity Edit Mode gave a row while it showed", function()
        startGrouped({ cooldownHideUtilityMounted = true })
        Stubs.SetCharacter({ mounted = true }, "PLAYER_MOUNT_DISPLAY_CHANGED")
        Stubs.RunTimers()
        Stubs.OpenEditMode()
        Stubs.NextFrame()
        Stubs.state().rawFrames[_G.UtilityCooldownViewer]:SetAlpha(0.5) -- its Opacity slider
        Stubs.CloseEditMode()
        Stubs.RunTimers()
        T.same(rowAlphas(), { 1, 0, 1, 1 })
        Stubs.SetCharacter({ mounted = false }, "PLAYER_MOUNT_DISPLAY_CHANGED")
        Stubs.RunTimers()
        T.same(rowAlphas(), { 1, 0.5, 1, 1 })
    end)

    it("puts back a row's former alpha once its boxes are unticked", function()
        local ns = Stubs.LoadAddon()
        Stubs.NewCooldownManager()
        Stubs.Login()
        local utility = Stubs.state().rawFrames[_G.UtilityCooldownViewer]
        utility:SetAlpha(0.6)
        ns.Options:Set("cooldownHideUtilitySolo", true)
        Stubs.RunTimers()
        T.eq(_G.UtilityCooldownViewer:GetAlpha(), 0)
        ns.Options:Set("cooldownHideUtilitySolo", false)
        Stubs.RunTimers()
        T.eq(_G.UtilityCooldownViewer:GetAlpha(), 0.6)
    end)

    it("hears nothing while no box is ticked", function()
        local ns = Stubs.LoadAddon()
        Stubs.NewCooldownManager()
        Stubs.Login()
        T.falsy(Stubs.Listens("PLAYER_UPDATE_RESTING"))
        T.falsy(Stubs.Listens("PLAYER_MOUNT_DISPLAY_CHANGED"))
        T.falsy(Stubs.Listens("PLAYER_UNGHOST"))
        T.same(Stubs.state().registry["CooldownViewerSettings.OnShow"] or {}, {})
        ns.Options:Set("cooldownHideBarsMounted", true)
        T.truthy(Stubs.Listens("PLAYER_MOUNT_DISPLAY_CHANGED"))
        T.falsy(Stubs.Listens("PLAYER_UPDATE_RESTING"))
        T.eq(#Stubs.state().registry["CooldownViewerSettings.OnShow"], 1)
        ns.Options:Set("cooldownHideBarsMounted", false)
        T.falsy(Stubs.Listens("PLAYER_MOUNT_DISPLAY_CHANGED"))
        T.same(Stubs.state().registry["CooldownViewerSettings.OnShow"], {})
    end)

    it("starts with every box unticked", function()
        local ns = Stubs.LoadAddon()
        Stubs.NewCooldownManager()
        Stubs.Login()
        for _, row in ipairs(ROW_KEYS) do
            for _, condition in ipairs(CONDITIONS) do
                T.eq(ns.Options:Get("cooldownHide" .. row .. condition.key), false, row .. condition.key)
            end
        end
        T.same(rowAlphas(), { 1, 1, 1, 1 })
    end)

    it("works when the game loads its Cooldown Manager after QoL", function()
        Stubs.LoadAddon()
        Stubs.Login({ cooldownHideEssentialSolo = true })
        Stubs.NewCooldownManager()
        Stubs.Fire("ADDON_LOADED", "Blizzard_CooldownViewer")
        Stubs.RunTimers()
        T.same(rowAlphas(), { 0, 1, 1, 1 })
    end)

    it("leaves the icon borders as they are", function()
        local ns = Stubs.LoadAddon()
        Stubs.NewCooldownManager()
        Stubs.Login({ cooldownHideEssentialSolo = true })
        T.same(rowAlphas(), { 0, 1, 1, 1 })
        T.same(borderAlphas(), all(12, 1), "the borders stay")
        ns.Options:Set("hideCooldownManagerBorders", true)
        Stubs.RunTimers()
        T.same(borderAlphas(), all(12, 0))
        T.same(rowAlphas(), { 0, 1, 1, 1 })
    end)

    it("doesn't hide a row for the reminders' boxes", function()
        Stubs.LoadAddon()
        Stubs.NewCooldownManager()
        Stubs.Login({ reminders = true, reminderHideSolo = true, reminderHideMounted = true })
        Stubs.SetCharacter({ mounted = true }, "PLAYER_MOUNT_DISPLAY_CHANGED")
        Stubs.RunTimers()
        T.same(rowAlphas(), { 1, 1, 1, 1 })
    end)
end)

describe("cooldown manager", function()
    it("leaves the icons alone while off", function()
        start()
        local before = snapshots()
        Stubs.RebuildCooldownRow("EssentialCooldownViewer", 3)
        Stubs.RunTimers()
        T.same(borderAlphas(), all(12, 1))
        T.same(snapshots(), before)
    end)

    it("hides the border on every icon of all four rows", function()
        start({ hideCooldownManagerBorders = true })
        T.same(borderAlphas(), all(12, 0))
    end)

    it("hides it the moment the option goes on, and changes nothing else on an icon", function()
        local ns = start()
        local before = snapshots()
        ns.Options:Set("hideCooldownManagerBorders", true)
        Stubs.RunTimers()
        T.same(borderAlphas(), all(12, 0))
        T.same(snapshots(), before)
    end)

    it("hides it on icons a row hands out after a rebuild, new ones too", function()
        start({ hideCooldownManagerBorders = true })
        for _, name in ipairs(ROWS) do Stubs.RebuildCooldownRow(name, 5) end
        Stubs.RunTimers()
        T.same(borderAlphas(), all(20, 0))
    end)

    it("hides it on new icons in combat too", function()
        start({ hideCooldownManagerBorders = true })
        Stubs.SetCombat(true)
        Stubs.RebuildCooldownRow("BuffIconCooldownViewer", 4)
        Stubs.RunTimers()
        T.same(borderAlphas(), all(13, 0))
    end)

    it("puts the border back when turned off, also on icons a row isn't showing", function()
        local ns = start({ hideCooldownManagerBorders = true })
        Stubs.RebuildCooldownRow("UtilityCooldownViewer", 1)
        Stubs.RunTimers()
        ns.Options:Set("hideCooldownManagerBorders", false)
        Stubs.RunTimers()
        T.same(borderAlphas(), all(10, 1))
        Stubs.RebuildCooldownRow("UtilityCooldownViewer", 3)
        Stubs.RunTimers()
        T.same(borderAlphas(), all(12, 1))
    end)

    it("puts back the alpha the border had", function()
        local ns = start()
        local first = border(Stubs.CooldownIcons("EssentialCooldownViewer")[1])
        first:SetAlpha(0.5)
        ns.Options:Set("hideCooldownManagerBorders", true)
        Stubs.RunTimers()
        T.eq(first:GetAlpha(), 0)
        ns.Options:Set("hideCooldownManagerBorders", false)
        Stubs.RunTimers()
        T.eq(first:GetAlpha(), 0.5)
    end)

    it("does nothing without the game's Cooldown Manager, and picks it up once the game loads it", function()
        local ns = Stubs.LoadAddon()
        Stubs.Login({ hideCooldownManagerBorders = true })
        ns.Options:Set("hideCooldownManagerBorders", false)
        ns.Options:Set("hideCooldownManagerBorders", true)
        Stubs.RunTimers()

        Stubs.NewCooldownManager()
        Stubs.Fire("ADDON_LOADED", "Blizzard_CooldownViewer")
        Stubs.RunTimers()
        T.same(borderAlphas(), all(12, 0))
    end)

    it("does no harm while the game's Cooldown Manager is switched off, and hides the borders once it's on", function()
        local ns = Stubs.LoadAddon()
        Stubs.NewCooldownManager(0)
        for _, name in ipairs(ROWS) do Stubs.state().rawFrames[_G[name]]:Hide() end
        Stubs.Login({ hideCooldownManagerBorders = true })
        ns.Options:Set("hideCooldownManagerBorders", false)
        ns.Options:Set("hideCooldownManagerBorders", true)
        Stubs.RunTimers()
        T.same(borderAlphas(), {})

        for _, name in ipairs(ROWS) do
            Stubs.state().rawFrames[_G[name]]:Show()
            Stubs.RebuildCooldownRow(name, 3)
        end
        Stubs.RunTimers()
        T.same(borderAlphas(), all(12, 0))
    end)

    it("works on the rows a client has", function()
        Stubs.LoadAddon()
        Stubs.NewCooldownManager()
        _G.BuffBarCooldownViewer, _G.UtilityCooldownViewer = nil, nil
        Stubs.Login({ hideCooldownManagerBorders = true })
        for _, name in ipairs({ "EssentialCooldownViewer", "BuffIconCooldownViewer" }) do
            for _, icon in ipairs(Stubs.CooldownIcons(name)) do T.eq(border(icon):GetAlpha(), 0, name) end
        end
    end)

    for _, client in ipairs({ "retail", "classicEra" }) do
        it("leaves the rows alone on " .. client, function()
            Stubs.LoadAddon({ client = client })
            Stubs.NewCooldownManager()
            Stubs.Login({ cooldownHideEssentialMounted = true, cooldownHideBarsSolo = true })
            Stubs.SetCharacter({ mounted = true }, "PLAYER_MOUNT_DISPLAY_CHANGED")
            Stubs.RunTimers()
            T.same(rowAlphas(), { 1, 1, 1, 1 })
        end)

        it("leaves the icons alone on " .. client, function()
            Stubs.LoadAddon({ client = client })
            Stubs.NewCooldownManager()
            Stubs.Login({ hideCooldownManagerBorders = true })
            Stubs.RebuildCooldownRow("EssentialCooldownViewer", 4)
            Stubs.RunTimers()
            T.same(borderAlphas(), all(13, 1))
        end)
    end
end)
