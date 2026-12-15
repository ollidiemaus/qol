local _, ns = ...

-- What a ring holds: spells, items, toys, mounts and macros, each saved as { kind = ..., id = ... }
-- (a spell, item, toy or mount ID, a macro's name). The rings are the same on every character, and
-- each character's ring shows only the entries it can use (Known): spells it knows, items in its
-- bags or worn, toys and mounts it has, macros by that name.
--
-- Action turns an entry into what the ring's secure button does with it: type "spell", "item",
-- "toy" or "macro", or for a mount MOUNT_ACTION, a type of our own that UseMount carries out. The
-- rest draws an entry on a slot (icon, usability, count, cooldown), names it and shows its tooltip.
-- Drawing runs in combat too: values the game may hand out as secrets only go to widgets, or through
-- ns.IsUsable first. Owned lists what this character has of a kind, for the editor's list (out of
-- combat).
local Entries = {}
ns.RingEntries = Entries

-- The action type of a mount, its value the mount's ID. The game has no such type: its secure
-- template runs the handler of that name on the button instead, as insecure code.
Entries.MOUNT_ACTION = "qolmount"

-- A value safe to test, or false.
local function plain(value)
    return ns.IsUsable(value) and value
end

local Buttons = ns.Buttons

local function setUsable(button, usable, noMana)
    Buttons.SetUsable(button.icon, usable, noMana)
end

local function showSpell(button, id)
    setUsable(button, C_Spell.IsSpellUsable(id))
    -- A count for spells that use up something or have charges, as the action buttons show it.
    if plain(C_Spell.IsConsumableSpell(id)) or plain(C_Spell.GetSpellCharges(id)) then
        Buttons.SetCount(button.count, C_Spell.GetSpellDisplayCount(id, 9999))
    else
        Buttons.SetCount(button.count, "")
    end
    local duration = C_Spell.GetSpellCooldownDuration(id)
    if duration then
        Buttons.SetCooldownDuration(button.cooldown, duration)
    else
        Buttons.ClearCooldown(button.cooldown)
    end
end

local function itemCooldown(button, id)
    local start, duration = C_Item.GetItemCooldown(id)
    Buttons.SetCooldown(button.cooldown, start, duration)
end

local function showItem(button, id)
    setUsable(button, C_Item.IsUsableItem(id))
    if plain(C_Item.IsConsumableItem(id)) or (plain(C_Item.GetItemMaxStackSizeByID(id)) or 1) > 1 then
        Buttons.SetCount(button.count, C_Item.GetItemCount(id, false, true))
    else
        Buttons.SetCount(button.count, "")
    end
    itemCooldown(button, id)
end

-- Items whose name the client hadn't loaded when asked: it was asked to load them, and
-- GET_ITEM_INFO_RECEIVED says when (Entries.NameArrived).
local requestedNames = {}

-- Whether the item's name was one asked for, now loaded.
function Entries.NameArrived(itemID)
    if not requestedNames[itemID] then return false end
    requestedNames[itemID] = nil
    return true
end

-- name, spell, icon, usable and whether this character has it, or nil for an unknown mount. Several
-- values, not a table: the ring's refresh asks for each mount's on every cooldown event.
local function mount(id)
    local journal = C_MountJournal
    if not (journal and journal.GetMountInfoByID) then return nil end
    local name, spellID, icon, _, usable, _, _, _, _, hidden, collected = journal.GetMountInfoByID(id)
    if not name then return nil end
    return name, spellID, icon, usable, collected and not hidden
end

-- Summons the mount, or dismounts when it's the one ridden, as the mount journal's button does. The
-- game says why when it can't.
function Entries.UseMount(id)
    local active = select(4, C_MountJournal.GetMountInfoByID(id))
    if plain(active) then
        C_MountJournal.Dismiss()
    else
        C_MountJournal.SummonByID(id)
    end
end

-- A toy's name and icon from the toy box, which knows them even when the item isn't loaded yet.
local function toyInfo(id)
    local box = C_ToyBox
    if box and box.GetToyInfo then
        local _, name, icon = box.GetToyInfo(id)
        return name, icon
    end
end

-- The macro's index on this character, or nil.
local function macro(name)
    local index = GetMacroIndexByName(name)
    if index and index > 0 then return index end
end

local KINDS = {
    spell = {
        known = function(id) return C_SpellBook.IsSpellKnownOrInSpellBook(id) end,
        action = function(id) return "spell", id end,
        icon = function(id) return C_Spell.GetSpellTexture(id) end,
        name = function(id) return C_Spell.GetSpellName(id) end,
        show = showSpell,
        tooltip = function(tooltip, id) tooltip:SetSpellByID(id) end,
        pickup = function(id) C_Spell.PickupSpell(id) end,
        -- The line under its name in the spell book (a rank, "Racial"), or "".
        subtext = function(id) return C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(id) end,
    },
    item = {
        known = function(id) return C_Item.GetItemCount(id) > 0 or C_Item.IsEquippedItem(id) end,
        action = function(id) return "item", "item:" .. id end,
        icon = function(id) return C_Item.GetItemIconByID(id) end,
        name = function(id)
            local name = C_Item.GetItemNameByID(id)
            if name == nil and not requestedNames[id] and C_Item.RequestLoadItemDataByID then
                requestedNames[id] = true
                C_Item.RequestLoadItemDataByID(id)
            end
            return name
        end,
        show = showItem,
        tooltip = function(tooltip, id) tooltip:SetItemByID(id) end,
        pickup = function(id) C_Item.PickupItem(id) end,
    },
    toy = {
        known = function(id) return PlayerHasToy ~= nil and PlayerHasToy(id) end,
        action = function(id) return "toy", id end,
        icon = function(id) return select(2, toyInfo(id)) or C_Item.GetItemIconByID(id) end,
        name = function(id) return toyInfo(id) or C_Item.GetItemNameByID(id) end,
        show = function(button, id)
            -- Not in Blizzard's API documentation; a client without it shows every toy as usable.
            setUsable(button, not (C_ToyBox and C_ToyBox.IsToyUsable) or C_ToyBox.IsToyUsable(id))
            Buttons.SetCount(button.count, "")
            itemCooldown(button, id)
        end,
        tooltip = function(tooltip, id)
            if tooltip.SetToyByItemID then tooltip:SetToyByItemID(id) else tooltip:SetItemByID(id) end
        end,
        -- Classic Era has no toy box: a toy a ring already holds can't be picked up there.
        pickup = function(id)
            if C_ToyBox then C_ToyBox.PickupToyBoxItem(id) end
        end,
    },
    -- A mount is summoned through the mount journal (UseMount): Forever ignores its spell cast by ID,
    -- and by name it depends on the language, and two mounts may share one. It can't be put on the
    -- cursor by its ID, only by its place in the mount journal's list; its spell may go there instead
    -- (FromCursor makes it a mount again), else taking it off the ring just removes it.
    mount = {
        known = function(id)
            local name, _, _, _, known = mount(id)
            return name ~= nil and known == true
        end,
        action = function(id) return Entries.MOUNT_ACTION, id end,
        icon = function(id) return select(3, mount(id)) end,
        name = function(id) return (mount(id)) end,
        show = function(button, id)
            local name, spellID, _, usable = mount(id)
            setUsable(button, name and usable)
            Buttons.SetCount(button.count, "")
            local duration = name and C_Spell.GetSpellCooldownDuration(spellID)
            if duration then
                Buttons.SetCooldownDuration(button.cooldown, duration)
            else
                Buttons.ClearCooldown(button.cooldown)
            end
        end,
        tooltip = function(tooltip, id)
            local name, spellID = mount(id)
            if not name then return end
            if tooltip.SetMountBySpellID then
                tooltip:SetMountBySpellID(spellID)
            else
                tooltip:SetSpellByID(spellID)
            end
        end,
        pickup = function(id)
            local name, spellID = mount(id)
            if name then C_Spell.PickupSpell(spellID) end
        end,
    },
    -- A macro looks like the spell or item it uses (#showtooltip), else just its icon.
    macro = {
        known = function(name) return macro(name) ~= nil end,
        action = function(name) return "macro", name end,
        icon = function(name)
            local index = macro(name)
            return index and select(2, GetMacroInfo(index))
        end,
        name = function(name) return name end,
        show = function(button, name)
            local index = macro(name)
            local spell = index and GetMacroSpell(index)
            local item = index and not spell and select(2, GetMacroItem(index))
            local itemID = item and C_Item.GetItemInfoInstant(item)
            if spell then
                showSpell(button, spell)
            elseif itemID then
                showItem(button, itemID)
            else
                setUsable(button, true)
                Buttons.SetCount(button.count, "")
                Buttons.ClearCooldown(button.cooldown)
            end
        end,
        tooltip = function(tooltip, name) tooltip:SetText(name) end,
        pickup = function(name) PickupMacro(name) end,
    },
}

local function kind(entry)
    return type(entry) == "table" and KINDS[entry.kind]
end

-- What changes the entries a character can use: spells learned, items gained or used up, toys,
-- mounts and macros made or renamed. The rings and click casting watch them.
Entries.KNOWN_EVENTS = {
    "SPELLS_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "UPDATE_MACROS", "NEW_TOY_ADDED",
    "TOYS_UPDATED", "NEW_MOUNT_ADDED", "COMPANION_LEARNED",
}

-- Whether this character can use the entry (out of combat: items and toys are counted).
function Entries.Known(entry)
    local info = kind(entry)
    return info and entry.id ~= nil and info.known(entry.id) == true or false
end

-- The secure action: type, and the value of the attribute named like the type.
function Entries.Action(entry)
    return kind(entry).action(entry.id)
end

function Entries.Name(entry)
    local info = kind(entry)
    return info and info.name(entry.id)
end

function Entries.Icon(entry)
    local info = kind(entry)
    return info and info.icon(entry.id)
end

-- A spell's line under its name, or nil.
function Entries.Subtext(entry)
    local info = kind(entry)
    local text = info and info.subtext and info.subtext(entry.id)
    return text ~= "" and text or nil
end

function Entries.Same(a, b)
    return a.kind == b.kind and a.id == b.id
end

-- Draws an entry on a button's icon, count and cooldown regions, or clears them for nil.
function Entries.Refresh(button, entry)
    local info = kind(entry)
    if not info then
        button.icon:Hide()
        Buttons.SetCount(button.count, "")
        Buttons.ClearCooldown(button.cooldown)
        return
    end
    Buttons.SetIcon(button.icon, info.icon(entry.id))
    button.icon:Show()
    info.show(button, entry.id)
end

function Entries.Tooltip(tooltip, entry)
    kind(entry).tooltip(tooltip, entry.id)
end

-- Puts the entry on the cursor, as far as the game lets us.
function Entries.Pickup(entry)
    kind(entry).pickup(entry.id)
end

-- A spell as an entry: a mount's spell is the mount.
function Entries.FromSpell(id)
    local journal = C_MountJournal
    local mountID = journal and journal.GetMountFromSpell and journal.GetMountFromSpell(id)
    if mountID then return { kind = "mount", id = mountID } end
    return { kind = "spell", id = id }
end

-- What's on the cursor as an entry, or nil for anything a ring can't hold (battle pets, equipment
-- sets, flyouts, money...).
function Entries.FromCursor()
    local cursorType, info1, _, spellID, baseSpellID = GetCursorInfo()
    if cursorType == "spell" then
        local id = baseSpellID or spellID
        return id and Entries.FromSpell(id)
    elseif cursorType == "item" then
        if PlayerHasToy and PlayerHasToy(info1) then return { kind = "toy", id = info1 } end
        return { kind = "item", id = info1 }
    elseif cursorType == "mount" then
        return { kind = "mount", id = info1 }
    elseif cursorType == "macro" then
        local name = GetMacroInfo(info1)
        return name and { kind = "macro", id = name }
    end
    return nil
end

---------------------------------------------------------------------------------------------------
-- What this character has
---------------------------------------------------------------------------------------------------

-- A list of entries that takes each one once.
local function collector()
    local list, seen = {}, {}
    return list, function(entry)
        local key = entry.kind .. ":" .. tostring(entry.id)
        if seen[key] then return end
        seen[key] = true
        list[#list + 1] = entry
    end
end

-- Classic Era's spell book has no skill lines, so it's read by tab and slot, as its own spell book
-- does. Passives, spells still to learn and hidden or off-spec tabs are left out. Which ranks are
-- there is up to the game's "Show all spell ranks" box.
local function addSpellTabs(add)
    for tab = 1, GetNumSpellTabs() do
        local _, _, offset, slots, _, offSpecID, shouldHide = GetSpellTabInfo(tab)
        if not shouldHide and (offSpecID or 0) == 0 then
            for slot = offset + 1, offset + slots do
                local slotType, id = GetSpellBookItemInfo(slot, BOOKTYPE_SPELL)
                if slotType == "SPELL" and id and not IsPassiveSpell(slot, BOOKTYPE_SPELL) then
                    add(Entries.FromSpell(id))
                end
            end
        end
    end
end

-- The spell book's spells in its order, a flyout's known spells in its place (a mage's portals);
-- passives and other specializations' spells left out.
local function spellBook()
    local list, add = collector()
    local book = C_SpellBook
    if not (book and book.GetNumSpellBookSkillLines) then
        if GetNumSpellTabs then addSpellTabs(add) end
        return list
    end
    local bank, types = Enum.SpellBookSpellBank.Player, Enum.SpellBookItemType
    for line = 1, book.GetNumSpellBookSkillLines() do
        local info = book.GetSpellBookSkillLineInfo(line)
        if info and not info.shouldHide then
            for slot = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                local item = book.GetSpellBookItemInfo(slot, bank)
                if item and item.itemType == types.Spell and not item.isPassive and not item.isOffSpec then
                    add(Entries.FromSpell(item.actionID))
                elseif item and item.itemType == types.Flyout then
                    local _, _, slots = GetFlyoutInfo(item.actionID)
                    for flyoutSlot = 1, slots or 0 do
                        local spellID, _, known = GetFlyoutSlotInfo(item.actionID, flyoutSlot)
                        if known then add(Entries.FromSpell(spellID)) end
                    end
                end
            end
        end
    end
    return list
end

-- Items with a use, in the bags or worn (equipment slots 1 to 19), toys left to the toy box.
local function items()
    local list, add = collector()
    local function addItem(id)
        if id and C_Item.GetItemSpell(id) and not (PlayerHasToy and PlayerHasToy(id)) then
            add({ kind = "item", id = id })
        end
    end
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            addItem(info and info.itemID)
        end
    end
    for slot = 1, 19 do addItem(GetInventoryItemID("player", slot)) end
    return list
end

-- The toys this character has, as far as the toy box's own filter shows them (its search box
-- too): it lists toys only through that filter, and changing it would change the Toy Box.
local function toys()
    local list, add = collector()
    local box = C_ToyBox
    if not (box and box.GetNumFilteredToys) then return list end
    for index = 1, box.GetNumFilteredToys() do
        local id = box.GetToyFromIndex(index)
        if id and id > 0 and PlayerHasToy(id) then add({ kind = "toy", id = id }) end
    end
    return list
end

local function mounts()
    local list, add = collector()
    local journal = C_MountJournal
    if not (journal and journal.GetMountIDs) then return list end
    for _, id in ipairs(journal.GetMountIDs()) do
        local name, _, _, _, known = mount(id)
        if name and known then add({ kind = "mount", id = id }) end
    end
    return list
end

-- The account's macros, then this character's, as the macro window lists them.
local function macros()
    local list, add = collector()
    local account, character = GetNumMacros()
    local first = MAX_ACCOUNT_MACROS or 120
    local function addMacro(index)
        local name = GetMacroInfo(index)
        if name then add({ kind = "macro", id = name }) end
    end
    for index = 1, account or 0 do addMacro(index) end
    for index = first + 1, first + (character or 0) do addMacro(index) end
    return list
end

local function byName(list)
    table.sort(list, function(a, b)
        return (Entries.Name(a) or ""):lower() < (Entries.Name(b) or ""):lower()
    end)
    return list
end

local OWNED = {
    spell = spellBook,
    item = function() return byName(items()) end,
    toy = function() return byName(toys()) end,
    mount = function() return byName(mounts()) end,
    macro = macros,
}

-- What this character has of a kind ("spell", "item", "toy", "mount" or "macro"), as entries:
-- spells in the spell book's order, macros in the macro window's, the rest by name.
function Entries.Owned(kindName)
    return OWNED[kindName]()
end
