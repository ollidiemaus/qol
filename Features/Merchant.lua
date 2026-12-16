local _, ns = ...
local L = ns.L
local Options = ns.Options

-- Repairs and sells junk when a merchant window opens.
local Merchant = {}
ns.Merchant = Merchant

local POOR = (Enum and Enum.ItemQuality and Enum.ItemQuality.Poor) or 0

local function lastBag()
    return NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
end

-- The item's sell price, or nil; and false as the second value while the client hasn't loaded the
-- item's info yet (C_Item.GetItemInfo returns nothing for it then).
local function sellPrice(itemID)
    if not (C_Item and C_Item.GetItemInfo) then return nil, true end
    local name, _, _, _, _, _, _, _, _, _, price = C_Item.GetItemInfo(itemID)
    if name == nil then return nil, false end
    if ns.IsUsable(price) then return price, true end
    return nil, true
end

-- Whether the item in the slot is in an equipment set, or the game doesn't say so usably. The game is
-- asked per slot, to tell two copies of one item apart. Classic Era lacks the function.
local function keptForSet(bag, slot)
    if not C_Container.GetContainerItemEquipmentSetInfo then return false end
    local inSet = C_Container.GetContainerItemEquipmentSetInfo(bag, slot)
    return not ns.IsUsable(inSet) or inSet
end

-- Whether the player excluded the bag from junk selling in its menu, or the game doesn't say so usably.
-- Classic Era has neither the menu nor the backpack's call: nothing is excluded there.
local function excluded(bag)
    if not C_Container.GetBackpackSellJunkDisabled then return false end
    local isExcluded
    if bag == 0 then
        isExcluded = C_Container.GetBackpackSellJunkDisabled()
    else
        isExcluded = C_Container.GetBagSlotFlag(bag, Enum.BagSlotFlags.ExcludeJunkSell)
    end
    return not ns.IsUsable(isExcluded) or isExcluded
end

-- The Junk list: QoLDB.junkList, the item IDs the player dropped on it, in the order added, the same
-- on every character. An entry that isn't a number (a newer QoL's) stays, left out of everything.
local function junkList()
    local db = ns.db
    if type(db.junkList) ~= "table" then db.junkList = {} end
    return db.junkList
end

local function listed()
    local set = {}
    for _, itemID in ipairs(junkList()) do
        if type(itemID) == "number" then set[itemID] = true end
    end
    return set
end

-- Who hears of changes to the Junk list (the page).
local listeners = {}

function Merchant.OnJunkListChange(fn)
    listeners[#listeners + 1] = fn
end

local function changed()
    for _, fn in ipairs(listeners) do fn() end
end

-- What waits for the client to load an item's info: the item dropped on the list, { itemID, link },
-- and the listed items whose names the page lacks, as keys. GET_ITEM_INFO_RECEIVED is heard while
-- any does.
local adding, unnamed = nil, {}
local onListItemInfo

local function hearItemInfo()
    ns.Events:Off("GET_ITEM_INFO_RECEIVED", onListItemInfo)
    if adding or next(unnamed) then ns.Events:On("GET_ITEM_INFO_RECEIVED", onListItemInfo) end
end

local function requestItem(itemID)
    if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
end

-- The Junk list's items QoL understands, in the list's order, as the page shows them:
-- { index (its place in the saved list, for RemoveJunk), name, icon }. A name the client hasn't
-- loaded yet is asked for, and the page hears when it comes.
function Merchant.JunkList()
    local lines, asked = {}, false
    for index, itemID in ipairs(junkList()) do
        if type(itemID) == "number" then
            local name, _, _, _, _, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
            if name == nil and not unnamed[itemID] then
                unnamed[itemID], asked = true, true
                requestItem(itemID)
            end
            lines[#lines + 1] = { index = index, name = name or L.JUNK_LIST_UNNAMED:format(itemID),
                icon = icon or (C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)) }
        end
    end
    if asked then hearItemInfo() end
    return lines
end

-- Adds the item to the list, or says why it can't be on it; an item already on it changes nothing.
-- Refused, it stays on the cursor. Added, it leaves the cursor if it's still there.
local function decide(itemID, link)
    local name, _, quality, _, _, _, _, _, _, _, price = C_Item.GetItemInfo(itemID)
    if name == nil then return false end
    local text = ns.IsUsable(link) and link or name
    if quality == POOR then
        ns.Print(L.JUNK_LIST_GREY:format(text))
    elseif not (ns.IsUsable(price) and price > 0) then
        ns.Print(L.JUNK_LIST_NO_PRICE:format(text))
    elseif not listed()[itemID] then
        local list = junkList()
        list[#list + 1] = itemID
        local cursorType, cursorID = GetCursorInfo()
        if cursorType == "item" and cursorID == itemID then ClearCursor() end
        changed()
    end
    return true
end

function onListItemInfo(_, itemID)
    local waiting = adding and adding.itemID == itemID and adding
    local named = unnamed[itemID]
    if not (waiting or named) then return end
    if waiting then adding = nil end
    unnamed[itemID] = nil
    hearItemInfo()
    if waiting then decide(waiting.itemID, waiting.link) end
    if named then changed() end
end

-- Adds the item on the cursor to the Junk list (decide). An item whose info the client hasn't loaded
-- is decided once it has; a later drop takes the place of one still waiting.
function Merchant.AddJunkFromCursor()
    local cursorType, itemID, link = GetCursorInfo()
    if cursorType ~= "item" or type(itemID) ~= "number" then return end
    if decide(itemID, link) then return end
    adding = { itemID = itemID, link = link }
    hearItemInfo()
    requestItem(itemID)
end

-- index: the item's place in the saved list (JunkList's index).
function Merchant.RemoveJunk(index)
    local list = junkList()
    if type(list[index]) ~= "number" then return end
    table.remove(list, index)
    changed()
end

-- The junk in the bags: every grey item and every item on the Junk list that a merchant pays for and
-- that is in no equipment set and no excluded bag: { bag, slot, itemID, count, value, grey }. Second,
-- the IDs of junk whose info isn't loaded yet, as keys (nil when there are none). Third, whether a grey
-- item is kept because of a set; a locked one counts too, as the lock only says that it's being moved.
function Merchant:FindJunk()
    local junk, unloaded, keepsGreySetItem = {}, nil, false
    local onList = listed()
    for bag = 0, lastBag() do
        for slot = 1, not excluded(bag) and C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local grey = info and info.quality == POOR
            if info and info.itemID and not info.hasNoValue and (grey or onList[info.itemID]) then
                if keptForSet(bag, slot) then
                    keepsGreySetItem = keepsGreySetItem or grey
                elseif not info.isLocked then
                    local price, loaded = sellPrice(info.itemID)
                    if not loaded then
                        unloaded = unloaded or {}
                        unloaded[info.itemID] = true
                    elseif price and price > 0 then
                        local count = info.stackCount or 1
                        junk[#junk + 1] = { bag = bag, slot = slot, itemID = info.itemID, count = count,
                            value = price * count, grey = grey }
                    end
                end
            end
        end
    end
    return junk, unloaded, keepsGreySetItem
end

-- The sale: the server sells only so many stacks at once (about 20, seen on Forever), so the visit's
-- junk goes in batches, with a look at the bags after each to see what really sold. A stack no longer
-- in its slot counts as sold and leaves the sale for good, so one bought back is kept. The sale ends
-- when nothing is left, when MAX_TRIES batches in a row sold nothing, or when the merchant closes.
local BATCH_SIZE = 10
local CHECK_SECONDS = 1 -- how long a batch may take before what's left of it is asked for again
local MAX_TRIES = 3
-- While selling: { left = the junk not sold yet (FindJunk's), sold, value, tries = the batches in a
-- row that sold nothing }.
local sale
local batches = 0 -- counts the batches and the sales' ends, so only the latest batch's timer acts
local onBagsChanged, onMerchantClosed

local function endSale(gaveUp)
    local ended = sale
    sale = nil
    batches = batches + 1
    ns.Events:Off("BAG_UPDATE_DELAYED", onBagsChanged)
    ns.Events:Off("MERCHANT_CLOSED", onMerchantClosed)
    if ended.sold > 0 then ns.Print(L.SOLD_JUNK:format(ended.sold, ns.FormatMoney(ended.value))) end
    if gaveUp and #ended.left > 0 then ns.Print(L.JUNK_NOT_SOLD:format(#ended.left)) end
end

-- Takes out of the sale what has sold, and what is no longer the visit's junk: now in a set or an
-- excluded bag, or a stack whose size changed (something bought back or looted went onto it).
local function takeOutSold()
    local left = {}
    for _, item in ipairs(sale.left) do
        local info = C_Container.GetContainerItemInfo(item.bag, item.slot)
        if not info or info.itemID ~= item.itemID then
            sale.sold, sale.value, sale.tries = sale.sold + 1, sale.value + item.value, 0
        elseif (info.stackCount or 1) == item.count and not excluded(item.bag)
            and not keptForSet(item.bag, item.slot) then
            left[#left + 1] = item
        end
    end
    sale.left = left
end

local sellBatch

-- The batch's time is up.
local function onBatchTimeout()
    takeOutSold()
    if #sale.left == 0 or sale.tries >= MAX_TRIES then
        endSale(true)
    else
        sellBatch()
    end
end

-- Asks for the next stacks, all the grey ones at once with sellAll. The ones asked for go to the back,
-- so stacks that don't sell can't keep the others from their turn. A locked one is being moved: left
-- alone.
function sellBatch(sellAll)
    batches = batches + 1
    local batch = batches
    sale.tries = sale.tries + 1
    if sellAll then C_MerchantFrame.SellAllJunkItems() end
    local left, asked = {}, {}
    local room = BATCH_SIZE
    for _, item in ipairs(sale.left) do
        local ask = sellAll and item.grey
        if not ask and room > 0 and not C_Container.GetContainerItemInfo(item.bag, item.slot).isLocked then
            C_Container.UseContainerItem(item.bag, item.slot)
            ask, room = true, room - 1
        end
        if ask then
            item.batch = batch
            asked[#asked + 1] = item
        else
            left[#left + 1] = item
        end
    end
    for _, item in ipairs(asked) do left[#left + 1] = item end
    sale.left = left
    C_Timer.After(CHECK_SECONDS, function()
        if batch == batches then onBatchTimeout() end
    end)
end

-- The next batch goes as soon as all of this one has sold; else it waits for its time to be up, as the
-- rest may still sell. Bag changes that aren't sales change nothing.
function onBagsChanged()
    takeOutSold()
    if #sale.left == 0 then
        endSale()
    elseif sale.tries == 0 and sale.left[#sale.left].batch ~= batches then
        sellBatch()
    end
end

function onMerchantClosed()
    takeOutSold()
    endSale()
end

local function sell(junk, keepsGreySetItem)
    if #junk == 0 then return end

    local anyGrey = false
    for _, item in ipairs(junk) do anyGrey = anyGrey or item.grey end

    -- The game's own "sell all junk" is a single request and keeps the buyback list intact, but takes
    -- only grey items. Some merchants turn it off, and it takes no exceptions, so it may not run while
    -- a grey set item is kept; then the grey items go one by one too, like a right-click would sell
    -- them. Listed items always go one by one. It runs only once a visit: later it would also take a
    -- grey item just bought back.
    local frameAPI = C_MerchantFrame
    local sellAll = anyGrey and not keepsGreySetItem and frameAPI and frameAPI.SellAllJunkItems
        and frameAPI.IsSellAllJunkEnabled and frameAPI.IsSellAllJunkEnabled()
    sale = { left = junk, sold = 0, value = 0, tries = 0 }
    ns.Events:On("BAG_UPDATE_DELAYED", onBagsChanged)
    ns.Events:On("MERCHANT_CLOSED", onMerchantClosed)
    sellBatch(sellAll)
end

-- A grey item whose info the client hasn't loaded has no price yet, so the junk waits for the
-- client to load it (GET_ITEM_INFO_RECEIVED), at most LOAD_SECONDS, and only then sells:
-- "sell all junk" would sell such an item too, and the count and value said would leave it out.
-- Closing the merchant ends the wait.
local LOAD_SECONDS = 1
local unloadedIDs -- the item IDs waited for, as keys, while waiting
local waits = 0 -- counts the waits, so an earlier wait's timer ends none after it
local onItemInfo, stopWaiting

local function finish()
    if not unloadedIDs then return end
    stopWaiting()
    local junk, _, keepsGreySetItem = Merchant:FindJunk()
    sell(junk, keepsGreySetItem)
end

function onItemInfo(_, itemID)
    if not (unloadedIDs and unloadedIDs[itemID]) then return end
    unloadedIDs[itemID] = nil
    if next(unloadedIDs) == nil then finish() end
end

function stopWaiting()
    unloadedIDs = nil
    ns.Events:Off("GET_ITEM_INFO_RECEIVED", onItemInfo)
    ns.Events:Off("MERCHANT_CLOSED", stopWaiting)
end

function Merchant:SellJunk()
    if unloadedIDs or sale then return end
    local junk, unloaded, keepsGreySetItem = self:FindJunk()
    if not unloaded then
        sell(junk, keepsGreySetItem)
        return
    end
    unloadedIDs = unloaded
    ns.Events:On("GET_ITEM_INFO_RECEIVED", onItemInfo)
    ns.Events:On("MERCHANT_CLOSED", stopWaiting)
    if C_Item.RequestLoadItemDataByID then
        for itemID in pairs(unloaded) do C_Item.RequestLoadItemDataByID(itemID) end
    end
    waits = waits + 1
    local wait = waits
    C_Timer.After(LOAD_SECONDS, function()
        if wait == waits then finish() end
    end)
end

local function guildFunds()
    local limit = GetGuildBankWithdrawMoney()
    local bank = GetGuildBankMoney() or 0
    if limit == -1 then return bank end
    return math.min(limit or 0, bank)
end

-- Whether this client has guild banks: Blizzard_GuildBankUI's bootstrap defines the loader at
-- startup on Forever and retail. Classic Era has no guild banks; its UI names the guild bank calls
-- only in dead code.
function Merchant.HasGuildBank()
    return GuildBankFrame_LoadUI ~= nil
end

function Merchant:Repair()
    if not CanMerchantRepair() then return end
    local cost, canRepair = GetRepairAllCost()
    if not canRepair or not cost or cost <= 0 then return end

    if Options:Get("guildRepair") and Merchant.HasGuildBank() and IsInGuild() and CanGuildBankRepair() then
        local guild = guildFunds()
        if guild >= cost then
            RepairAllItems(true)
            ns.Print(L.REPAIRED_GUILD:format(ns.FormatMoney(cost)))
            return
        end
        -- The guild covers what it can, our own gold the rest.
        local own = cost - guild
        if guild > 0 and GetMoney() >= own then
            RepairAllItems(true)
            ns.Print(L.REPAIRED_GUILD_PARTIAL:format(ns.FormatMoney(cost), ns.FormatMoney(guild), ns.FormatMoney(own)))
            return
        end
    end

    if GetMoney() >= cost then
        RepairAllItems(false)
        ns.Print(L.REPAIRED:format(ns.FormatMoney(cost)))
    else
        ns.Print(L.REPAIR_NO_MONEY:format(ns.FormatMoney(cost)))
    end
end

-- Repair first: selling is answered by the server later, so its gold isn't there yet anyway.
function Merchant:OnMerchantShow()
    if Options:Get("autoRepair") then
        self:Repair()
    end
    if Options:Get("sellJunk") then
        self:SellJunk()
    end
end

-- Repairs and sales wait a frame after MERCHANT_SHOW: addons that log them (TSM's ledger) mark the
-- merchant open on PLAYER_INTERACTION_MANAGER_FRAME_SHOW, which may come after it, and ignore what is
-- sold while they think it closed. The merchant closing before then (MERCHANT_CLOSED) cancels it.
local openings = 0 -- counts the merchant opening and closing, so a frame later only the latest acts

function Merchant:Init()
    ns.Events:On("MERCHANT_SHOW", function()
        openings = openings + 1
        local opening = openings
        C_Timer.After(0, function()
            if opening == openings then Merchant:OnMerchantShow() end
        end)
    end)
    ns.Events:On("MERCHANT_CLOSED", function()
        openings = openings + 1
    end)
end
