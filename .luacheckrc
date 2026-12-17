std = "lua51"
max_line_length = 140
self = false -- methods often ignore self (event handlers, mixin-style APIs)
-- .lua/, .luarocks/ and .install/ are the toolchains the CI actions install into the workspace.
exclude_files = { ".git/", ".claude/", ".release/", ".lua/", ".luarocks/", ".install/" }

-- Globals the addon defines.
globals = {
    "QoLAPI",
    "QoLDB",
    "SLASH_QOL1",
    "SLASH_QOL2",
    "SlashCmdList",
    "SLASH_QOL_RELOAD1",
    "hash_SlashCmdList",
    "GetMinimapShape", -- answers "SQUARE" while the minimap is square
    "BINDING_HEADER_QOL", -- Bindings.xml's header; BackButtons.lua names its bindings through _G
    "ClickCastFrames", -- the shared click casting table and header, when no other addon has them
    "ClickCastHeader",
}

-- WoW API the addon reads. Keep this list explicit: an unexpected global is usually a typo.
read_globals = {
    "WOW_PROJECT_ID", "WOW_PROJECT_CLASSIC", "WOW_PROJECT_MAINLINE", "WOW_PROJECT_CAMELOT",
    -- Click casting
    "C_ClickBindings", "GetStringFromModifiers", "SHIFT_KEY_TEXT", "CTRL_KEY_TEXT", "ALT_KEY_TEXT",
    "PartyFrame", "CompactUnitFrame_SetUpFrame", "hooksecurefunc", "SecureHandlerSetFrameRef",
    "Grid2Frame", -- Grid2's frames module: its frames join click casting
    "LibStub", -- another addon's LibDBIcon-1.0: the addon bar holds its buttons
    -- Threat badges
    "UnitDetailedThreatSituation", "UnitThreatPercentageOfLead", "GetThreatStatusColor", "PlayerUtil",
    "UnitExists", "UnitIsDead", "UnitClassification", "C_NamePlate",
    -- Lua extensions in the WoW client
    "issecretvalue", "strsplit", "strtrim", "date",
    "GetFileIDFromPath",
    -- Frames and UI
    "CreateFrame", "UIParent", "WorldFrame", "DEFAULT_CHAT_FRAME", "EventRegistry",
    "Settings", "CreateSettingsListSectionHeaderInitializer", "MinimalSliderWithSteppersMixin",
    "ColorPickerFrame",
    "SETTINGS_DEFAULTS", "RESET", "NORMAL_FONT_COLOR", "GRAY_FONT_COLOR", "HIGHLIGHT_FONT_COLOR", "PlaySound", "SOUNDKIT",
    "GridLayoutUtil", "AnchorUtil", "TooltipDataProcessor",
    "MicroMenuContainer", "NUM_TOTAL_BAG_FRAMES", "ContainerFrameContainer", "ContainerFrameCombinedBags",
    "ContainerFrame_GenerateFrame", "BankPanel", "EquipmentManager_GetLocationData",
    "BagsBar", "QuickJoinToastButton", "CompactRaidFrameManager", "MinimapCluster", "Minimap", "MinimapZoneText", "MinimapCompassTexture",
    "MinimapCompassTextureUnderlay", "HybridMinimap", "TimeManagerClockButton",
    "TimeManagerClockTicker", "GameTimeFrame", "AddonCompartmentFrame", "ToggleCalendar", "MiniMapTracking", "MiniMapMailFrame", "MinimapBorder", "WorldMapFrame", "MapCanvasDataProviderMixin", "CreateFromMixins",
    "GameTooltip", "SELL_PRICE",
    "ChatFrame2", "ChatFrame2Tab", "ChatFrameMenuButton", "ChatFrameChannelButton", "ChatFrameToggleVoiceDeafenButton",
    "ChatFrameToggleVoiceMuteButton", "TextToSpeechButtonFrame", "BuffFrameTooltip", "CharacterFrame", "PaperDollFrame",
    "InCombatLockdown", "IsInGroup", "IsResting", "IsMounted", "UnitIsDeadOrGhost", "UnitIsConnected", "UnitInRange", "UnitOnTaxi", "UnitLevel", "GetMaxPlayerLevel",
    "UnitCanAttack", "GetPhysicalScreenSize", "ReloadUI", "IsSecureCmd", "geterrorhandler", "CinematicFrame", "MovieFrame",
    "IsShiftKeyDown", "GamepadMainActionBarFrame", "GamepadMode", "SmartNavigation", "QoLSettings", "SettingsPanel", "GameMenuFrame", "GetCursorPosition", "GetCursorInfo", "GetActionInfo",
    "SecureHandlerWrapScript", "SecureHandlerExecute", "RegisterStateDriver", "GamepadActionBarEditFrame", "GamepadActionBarBindingUtil", "EditModeManagerFrame",
    "MailFrame", "SendMailFrame", "SendMailNameEditBox", "SendMailSubjectEditBox",
    -- Performance
    "GetFramerate", "GetNetStats",
    -- Key bindings
    "GetBindingKey", "GetBindingAction", "SetOverrideBinding", "SetOverrideBindingClick", "ClearOverrideBindings",
    "IsModifiedClick", "SetBinding", "GetBindingText", "GetBindingName", "IsKeyPressIgnoredForBinding",
    "CreateKeyChordStringUsingMetaKeyState", "NOT_BOUND", "SaveBindings", "GetCurrentBindingSet",
    -- Action slots, and what goes on a ring
    "PickupAction", "PlaceAction", "ClearCursor", "PlayerHasToy", "GetMacroInfo", "GetMacroIndexByName",
    "GetMacroSpell", "GetMacroItem", "PickupMacro", "GetNumMacros", "MAX_ACCOUNT_MACROS", "GetInventoryItemID", "GetInventoryItemTexture",
    "GetFlyoutInfo", "GetFlyoutSlotInfo", "SPELLBOOK_FONT_COLOR",
    -- Classic Era's spell book and tabs
    "GetNumSpellTabs", "GetSpellTabInfo", "GetSpellBookItemInfo", "IsPassiveSpell", "BOOKTYPE_SPELL",
    "PanelTemplates_TabResize", "PanelTemplates_SelectTab", "PanelTemplates_DeselectTab",
    -- Strings and formatting
    "GetLocale", "GetMoneyString", "AbbreviateLargeNumbers",
    -- Units
    "UnitIsPlayer", "UnitTreatAsPlayerForDisplay", "UnitClass", "UnitGUID", "UnitName", "GetNormalizedRealmName",
    "RegionalUniqueNamesEnabled", "RAID_CLASS_COLORS",
    "UnitPowerType", "UnitPower", "UnitPowerMax", "UnitPowerPercent", "CurveConstants", "PlayerFrame", "PersonalResourceDisplayFrame", "DruidComboPointBarFrame", "PetHitIndicator", "PlayerHitIndicator", "FriendsMicroButton",
    -- Quests
    "AcceptQuest", "CompleteQuest", "GetQuestReward", "GetNumQuestChoices", "IsQuestCompletable", "GetQuestMoneyToGet",
    "QuestGetAutoAccept", "QuestIsFromAdventureMap", "GetNumActiveQuests", "GetNumAvailableQuests", "GetActiveTitle",
    "GetActiveQuestID", "GetAvailableQuestInfo", "GetAvailableTitle", "C_QuestLog", "SelectActiveQuest", "SelectAvailableQuest",
    -- Bags, items and merchants
    "NUM_BAG_SLOTS", "NUM_TOTAL_EQUIPPED_BAG_SLOTS",
    "CanMerchantRepair", "GetRepairAllCost", "RepairAllItems", "GetMoney",
    "IsInGuild", "GuildBankFrame_LoadUI", "CanGuildBankRepair", "GetGuildBankWithdrawMoney", "GetGuildBankMoney",
    -- Loot, and the clock its throttle reads
    "GetNumLootItems", "LootSlot", "GetTime",
    -- Auction sales
    "PlaySoundFile", "ERR_AUCTION_SOLD_S",
    "GetAddOnMetadata", "IsAddOnLoaded", "IsMacClient", "GetBuildInfo", "issecurevariable",
    -- Namespaces
    "Enum", "C_ActionBar", "C_AddOns", "C_Container", "C_CVar", "C_EquipmentSet", "C_EventUtils", "C_GossipInfo", "C_Item", "C_Map", "C_MerchantFrame",
    "C_InputInterfaceStyle", "C_KeyBindings", "C_Texture", "C_Timer", "C_XMLUtil",
    "C_GamePad", "C_TooltipInfo", "C_Spell", "C_UnitAuras", "C_Secrets", "C_SpellBook", "C_MountJournal", "C_ToyBox",
}

files["Locales/"] = { max_line_length = false }

-- Tests replace the WoW API with stubs through _G.
files["tests/"] = {
    std = "max",
    ignore = { "111", "112", "113", "122", "142", "143" },
}
