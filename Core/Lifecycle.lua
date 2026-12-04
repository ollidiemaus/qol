local addonName, ns = ...

-- Settings are ready on ADDON_LOADED; the features start on PLAYER_LOGIN, once the default UI
-- (action bars, micro menu, minimap, chat) exists. Once loaded, it stops listening.
local function onLoaded(_, loaded)
    if loaded ~= addonName or ns.db then return end
    ns.Events:Off("ADDON_LOADED", onLoaded)
    if type(QoLDB) ~= "table" then
        QoLDB = {}
    end
    ns.SavedData:Migrate(QoLDB)
    ns.Options:Init(QoLDB)
    ns.SettingsPanel:Init()
    -- Before login, for the unit frame addons that look for it as they build their frames.
    ns.ClickCast:Provide()
    -- Before login, for the addons that place their minimap buttons on PLAYER_LOGIN.
    ns.MinimapLayout:ProvideShape()
end
ns.Events:On("ADDON_LOADED", onLoaded)

ns.Events:On("PLAYER_LOGIN", function()
    ns.Merchant:Init()
    ns.Quests:Init()
    ns.FasterAutoLoot:Init()
    ns.AuctionSaleSound:Init()
    ns.Tooltips:Init()
    ns.HideFrames:Init()
    ns.BuffTooltips:Init()
    ns.CombatLog:Init()
    ns.ChatClassColors:Init()
    ns.SortOnOpen:Init()
    ns.SetMarks:Init()
    ns.MailBookmarks:Init()
    ns.ClassHealthBars:Init()
    ns.DruidManaBar:Init()
    ns.Threat:Init()
    ns.ScreenEdge:Init()
    ns.MinimapLayout:Init()
    ns.AddonBar:Init()
    ns.MapPins:Init()
    ns.Viewport:Init()
    ns.ActionBars:Init()
    ns.ButtonBorders:Init()
    ns.CooldownManager:Init()
    ns.Reminders:Init()
    ns.GroupFrames:Init()
    ns.BarPaging:Init()
    ns.RankUpgrades:Init()
    ns.BackButtons:Init()
    ns.FollowingBars:Init()
    ns.TriggerToggle:Init()
    ns.EquipmentSets:Init()
    ns.Ring:Init()
    ns.ClickCast:Init()
    ns.ReloadCommand:Init()
end)
