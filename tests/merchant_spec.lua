local T = require("testlib")
local Stubs = require("wow_stubs")
local describe, it = T.describe, T.it

local POOR, COMMON = 0, 1

local function start(savedOptions)
    local ns = Stubs.LoadAddon()
    Stubs.Login(savedOptions)
    return ns, Stubs.state()
end

-- Logged in with a saved Junk list (item IDs) and options.
local function startWithList(junkList, savedOptions, client)
    local ns = Stubs.LoadAddon({ client = client })
    _G.QoLDB = { options = savedOptions, junkList = junkList }
    Stubs.Fire("ADDON_LOADED", "QoL")
    Stubs.Fire("PLAYER_LOGIN")
    Stubs.Fire("PLAYER_ENTERING_WORLD")
    Stubs.RunTimers()
    return ns, Stubs.state()
end

-- The merchant opens, and the frames after it run.
local function openMerchant()
    Stubs.Fire("MERCHANT_SHOW")
    Stubs.RunTimers()
end

describe("when a merchant opens", function()
    it("repairs and sells a frame later, once every addon has seen the merchant open", function()
        Stubs.LoadAddon()
        _G.QoLDB = { options = { autoRepair = true }, junkList = { 200 } }
        Stubs.Fire("ADDON_LOADED", "QoL")
        Stubs.Fire("PLAYER_LOGIN")
        Stubs.Fire("PLAYER_ENTERING_WORLD")
        Stubs.RunTimers()
        local state = Stubs.state()
        state.canRepair, state.repairCost, state.money = true, 500, 1000
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10 },
            { bag = 0, slot = 2, itemID = 200, quality = COMMON, price = 50 },
        })
        Stubs.Fire("MERCHANT_SHOW")
        T.same(state.repairs, {}, "nothing in the event itself")
        T.same(state.used, {})
        T.eq(state.soldAll, 0)
        Stubs.RunTimers()
        T.same(state.repairs, { "own" })
        T.eq(state.soldAll, 1)
        T.same(state.used, { "0:2" })
    end)

    it("does nothing when the merchant closes before that frame", function()
        local _, state = start({ autoRepair = true })
        state.canRepair, state.repairCost, state.money = true, 500, 1000
        Stubs.SetBags({ { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10 } })
        Stubs.Fire("MERCHANT_SHOW")
        Stubs.Fire("MERCHANT_CLOSED")
        Stubs.RunTimers()
        T.same(state.repairs, {})
        T.eq(state.soldAll, 0)
        T.eq(#state.messages, 0)
    end)
end)

describe("selling junk", function()
    it("sells all grey items with the game's sell-all and reports count and value", function()
        local _, state = start()
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, count = 3, price = 10 },
            { bag = 2, slot = 5, itemID = 101, quality = POOR, count = 1, price = 250 },
            { bag = 1, slot = 2, itemID = 200, quality = COMMON, count = 1, price = 999 },
        })
        openMerchant()
        T.eq(state.soldAll, 1)
        T.eq(#state.used, 0)
        T.same(state.messages, { "|cff33ff99Quality of Life|r: Sold 2 junk |4item:items; for 280c." })
    end)

    it("ignores grey items without value, without price and locked ones", function()
        local ns = start()
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10, hasNoValue = true },
            { bag = 0, slot = 2, itemID = 101, quality = POOR, price = 0 },
            { bag = 0, slot = 3, itemID = 102, quality = POOR, price = 5, isLocked = true },
        })
        T.eq(#ns.Merchant:FindJunk(), 0)
    end)

    it("sells item by item where the merchant has sell-all turned off", function()
        local _, state = start()
        state.sellAllEnabled = false
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10 },
            { bag = 3, slot = 7, itemID = 101, quality = POOR, price = 20 },
        })
        openMerchant()
        T.eq(state.soldAll, 0)
        T.same(state.used, { "0:1", "3:7" })
    end)

    it("waits for the client to load an item's info, then sells all the junk at once", function()
        local _, state = start()
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, count = 3, price = 10 },
            { bag = 2, slot = 5, itemID = 101, quality = POOR, count = 1, price = 250 },
        })
        Stubs.UnloadItem(101)
        openMerchant()
        T.eq(state.soldAll, 0, "waits")
        T.same(state.itemRequests, { 101 })
        Stubs.LoadItem(101)
        T.eq(state.soldAll, 1)
        Stubs.RunTimers()
        T.same(state.messages, { "|cff33ff99Quality of Life|r: Sold 2 junk |4item:items; for 280c." })
        Stubs.AdvanceTime()
        T.eq(state.soldAll, 1, "the timer ends nothing more")
    end)

    it("sells what it knows when an item's info doesn't come within a second", function()
        local _, state = start()
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, count = 3, price = 10 },
            { bag = 2, slot = 5, itemID = 101, quality = POOR, count = 1, price = 250 },
        })
        Stubs.UnloadItem(101)
        openMerchant()
        Stubs.AdvanceTime()
        T.eq(state.soldAll, 1)
        T.same(state.messages, { "|cff33ff99Quality of Life|r: Sold 1 junk |4item:items; for 30c." })
    end)

    it("stops waiting when the merchant closes", function()
        local _, state = start()
        Stubs.SetBags({ { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10 } })
        Stubs.UnloadItem(100)
        openMerchant()
        Stubs.Fire("MERCHANT_CLOSED")
        Stubs.LoadItem(100)
        Stubs.AdvanceTime()
        T.eq(state.soldAll, 0)
        T.eq(#state.messages, 0)
    end)

    it("keeps a grey item in an equipment set and sells the rest one by one", function()
        local _, state = start()
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10, inSet = true },
            { bag = 0, slot = 2, itemID = 101, quality = POOR, count = 2, price = 20 },
            { bag = 3, slot = 7, itemID = 100, quality = POOR, price = 10 },
        })
        openMerchant()
        T.eq(state.soldAll, 0)
        T.same(state.used, { "0:2", "3:7" })
        T.same(state.messages, { "|cff33ff99Quality of Life|r: Sold 2 junk |4item:items; for 50c." })
    end)

    it("keeps a grey item when the game doesn't say usably whether it's in a set", function()
        local _, state = start()
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10, inSet = Stubs.SECRET },
            { bag = 0, slot = 2, itemID = 101, quality = POOR, price = 20 },
        })
        openMerchant()
        T.eq(state.soldAll, 0)
        T.same(state.used, { "0:2" })
    end)

    it("sells nothing when the only grey items are in sets, and doesn't wait for their info", function()
        local _, state = start()
        Stubs.SetBags({ { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10, inSet = true } })
        Stubs.UnloadItem(100)
        openMerchant()
        T.same(state.itemRequests, {})
        T.eq(state.soldAll, 0)
        T.same(state.used, {})
        T.eq(#state.messages, 0)
    end)

    it("still keeps set items after waiting for another item's info", function()
        local _, state = start()
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10, inSet = true },
            { bag = 0, slot = 2, itemID = 101, quality = POOR, price = 20 },
        })
        Stubs.UnloadItem(101)
        openMerchant()
        Stubs.LoadItem(101)
        T.eq(state.soldAll, 0)
        T.same(state.used, { "0:2" })
    end)

    it("doesn't use sell-all while a set item is locked", function()
        local _, state = start()
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10, inSet = true, isLocked = true },
            { bag = 0, slot = 2, itemID = 101, quality = POOR, price = 20 },
        })
        openMerchant()
        T.eq(state.soldAll, 0)
        T.same(state.used, { "0:2" })
    end)

    it("does nothing without junk", function()
        local _, state = start()
        Stubs.SetBags({ { bag = 0, slot = 1, itemID = 200, quality = COMMON, price = 50 } })
        openMerchant()
        T.eq(state.soldAll, 0)
        T.eq(#state.messages, 0)
    end)

    it("does nothing while turned off", function()
        local _, state = start({ sellJunk = false })
        Stubs.SetBags({ { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10 } })
        openMerchant()
        T.eq(state.soldAll, 0)
    end)
end)

describe("selling the junk list", function()
    it("sells listed items one by one after the grey items' sell-all, and says both in one line", function()
        local _, state = startWithList({ 200 })
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, count = 3, price = 10 },
            { bag = 1, slot = 2, itemID = 200, quality = COMMON, count = 5, price = 4 },
            { bag = 2, slot = 3, itemID = 201, quality = COMMON, price = 999 },
        })
        openMerchant()
        T.eq(state.soldAll, 1)
        T.same(state.used, { "1:2" })
        T.same(state.messages, { "|cff33ff99Quality of Life|r: Sold 2 junk |4item:items; for 50c." })
    end)

    it("sells every stack of a listed item, at any quality", function()
        local _, state = startWithList({ 200 })
        Stubs.SetBags({
            { bag = 0, slot = 4, itemID = 200, quality = COMMON, count = 20, price = 1 },
            { bag = 3, slot = 1, itemID = 200, quality = 3, count = 2, price = 1 },
        })
        openMerchant()
        T.eq(state.soldAll, 0, "no grey item, no sell-all")
        T.same(state.used, { "0:4", "3:1" })
        T.same(state.messages, { "|cff33ff99Quality of Life|r: Sold 2 junk |4item:items; for 22c." })
    end)

    it("keeps a listed item in an equipment set, and still sells the grey items with sell-all", function()
        local _, state = startWithList({ 200 })
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10 },
            { bag = 0, slot = 2, itemID = 200, quality = COMMON, price = 50, inSet = true },
            { bag = 0, slot = 3, itemID = 200, quality = COMMON, price = 50 },
        })
        openMerchant()
        T.eq(state.soldAll, 1)
        T.same(state.used, { "0:3" })
    end)

    it("sells everything one by one while a grey item is kept for a set", function()
        local _, state = startWithList({ 200 })
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10, inSet = true },
            { bag = 0, slot = 2, itemID = 101, quality = POOR, price = 10 },
            { bag = 0, slot = 3, itemID = 200, quality = COMMON, price = 50 },
        })
        openMerchant()
        T.eq(state.soldAll, 0)
        T.same(state.used, { "0:2", "0:3" })
    end)

    it("skips a listed item without value or locked", function()
        local _, state = startWithList({ 200, 201 })
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 200, quality = COMMON, price = 50, hasNoValue = true },
            { bag = 0, slot = 2, itemID = 201, quality = COMMON, price = 50, isLocked = true },
        })
        openMerchant()
        T.same(state.used, {})
        T.eq(#state.messages, 0)
    end)

    it("waits for a listed item's info to load, then sells it", function()
        local _, state = startWithList({ 200 })
        Stubs.SetBags({ { bag = 0, slot = 1, itemID = 200, quality = COMMON, count = 2, price = 30 } })
        Stubs.UnloadItem(200)
        openMerchant()
        T.same(state.used, {}, "waits")
        T.eq(state.itemRequests[#state.itemRequests], 200)
        Stubs.LoadItem(200)
        T.same(state.used, { "0:1" })
        Stubs.RunTimers()
        T.same(state.messages, { "|cff33ff99Quality of Life|r: Sold 1 junk |4item:items; for 60c." })
    end)

    it("sells nothing from the list while selling junk is off", function()
        local _, state = startWithList({ 200 }, { sellJunk = false })
        Stubs.SetBags({ { bag = 0, slot = 1, itemID = 200, quality = COMMON, price = 30 } })
        openMerchant()
        T.same(state.used, {})
    end)

    it("sells listed items on Classic Era, which can't say what's in a set", function()
        Stubs.LoadAddon({ client = "classicEra" })
        _G.QoLDB = { junkList = { 200 } }
        Stubs.Fire("ADDON_LOADED", "QoL")
        Stubs.Fire("PLAYER_LOGIN")
        Stubs.Fire("PLAYER_ENTERING_WORLD")
        Stubs.RunTimers()
        local state = Stubs.state()
        Stubs.SetBags({ { bag = 0, slot = 1, itemID = 200, quality = COMMON, price = 30 } })
        openMerchant()
        T.same(state.used, { "0:1" })
        T.same(state.errors, {})
    end)
end)

describe("selling more junk than the merchant takes at once", function()
    local PREFIX = "|cff33ff99Quality of Life|r: "
    local GREY, LISTED = 100, 200

    -- Logged in with item 200 on the Junk list, at a server that sells at most 20 stacks in one go.
    local function startLimited(client)
        local _, state = startWithList({ LISTED }, nil, client)
        state.sellLimit = 20
        return state
    end

    local function grey(fields)
        local item = { itemID = GREY, quality = POOR, price = 10 }
        for key, value in pairs(fields or {}) do item[key] = value end
        return item
    end

    local function listed(fields)
        local item = { itemID = LISTED, quality = COMMON, price = 3 }
        for key, value in pairs(fields or {}) do item[key] = value end
        return item
    end

    -- Fills the bags from the backpack's first slot on with count items made by make(index).
    local function fill(count, make)
        local items = {}
        for index = 1, count do
            local item = make(index)
            item.bag, item.slot = math.floor((index - 1) / 16), (index - 1) % 16 + 1
            items[index] = item
        end
        Stubs.SetBags(items)
    end

    local function itemsLeft(state)
        local count = 0
        for bag = 0, 5 do
            for slot = 1, 16 do
                if state.bags[bag][slot] then count = count + 1 end
            end
        end
        return count
    end

    -- Long enough for any sale to end.
    local function wait()
        for _ = 1, 20 do Stubs.AdvanceTime() end
    end

    it("sells all the grey items in one visit, with one sell-all and one line", function()
        local state = startLimited()
        fill(33, function() return grey() end)
        openMerchant()
        T.same(state.messages, {}, "no line while junk is left")
        wait()
        T.eq(itemsLeft(state), 0)
        T.eq(state.soldAll, 1)
        T.same(state.messages, { PREFIX .. "Sold 33 junk |4item:items; for 330c." })
    end)

    it("sells all the listed items in one visit, never more than the merchant takes at once", function()
        local state = startLimited()
        fill(33, function() return listed() end)
        openMerchant()
        wait()
        T.eq(itemsLeft(state), 0)
        T.eq(#state.used, 33, "each asked for once")
        T.same(state.messages, { PREFIX .. "Sold 33 junk |4item:items; for 99c." })
    end)

    it("sells a mix of grey and listed items", function()
        local state = startLimited()
        fill(50, function(index) return index % 2 == 0 and grey() or listed() end)
        openMerchant()
        wait()
        T.eq(itemsLeft(state), 0)
        T.eq(state.soldAll, 1)
        T.same(state.messages, { PREFIX .. "Sold 50 junk |4item:items; for 325c." })
    end)

    it("sells all the grey items one by one where sell-all is turned off", function()
        local state = startLimited()
        state.sellAllEnabled = false
        fill(33, function() return grey() end)
        openMerchant()
        wait()
        T.eq(itemsLeft(state), 0)
        T.eq(state.soldAll, 0)
        T.same(state.messages, { PREFIX .. "Sold 33 junk |4item:items; for 330c." })
    end)

    it("stops when the merchant closes and says what was sold until then", function()
        local state = startLimited()
        fill(33, function() return grey() end)
        openMerchant()
        Stubs.Fire("MERCHANT_CLOSED")
        T.same(state.messages, { PREFIX .. "Sold 20 junk |4item:items; for 200c." })
        wait()
        T.eq(itemsLeft(state), 13)
        T.same(state.used, {})
        T.eq(#state.messages, 1)
    end)

    it("says nothing when the merchant closes before anything was sold", function()
        local state = startLimited()
        state.sellLimit = 0
        fill(3, function() return grey() end)
        openMerchant()
        Stubs.Fire("MERCHANT_CLOSED")
        wait()
        T.same(state.messages, {})
    end)

    it("gives up on items that don't sell, sells the others, and says how many are left", function()
        local state = startLimited()
        fill(40, function(index) return listed({ unsellable = index <= 12 }) end)
        openMerchant()
        wait()
        T.eq(itemsLeft(state), 12)
        T.same(state.messages, { PREFIX .. "Sold 28 junk |4item:items; for 84c.",
            PREFIX .. "12 junk |4item:items; couldn't be sold." })
        local asked = #state.used
        wait()
        T.eq(#state.used, asked, "nothing more is asked for")
    end)

    it("says only what couldn't be sold when nothing sells", function()
        local state = startLimited()
        fill(2, function() return grey({ unsellable = true }) end)
        openMerchant()
        wait()
        T.same(state.messages, { PREFIX .. "2 junk |4item:items; couldn't be sold." })
    end)

    it("doesn't take other bag changes for failed tries", function()
        local state = startLimited()
        state.sellLimit = 0
        fill(2, function() return listed() end)
        openMerchant()
        for _ = 1, 10 do Stubs.Fire("BAG_UPDATE_DELAYED") end
        T.same(state.messages, {})
        T.eq(#state.used, 2)
        state.sellLimit = 20
        wait()
        T.same(state.messages, { PREFIX .. "Sold 2 junk |4item:items; for 6c." })
    end)

    it("keeps items bought back during the sale, in their old slot or another", function()
        local state = startLimited()
        fill(33, function() return grey() end)
        openMerchant()
        Stubs.SetSlot(0, 1, grey())
        Stubs.SetSlot(4, 1, grey())
        wait()
        T.eq(itemsLeft(state), 2)
        T.truthy(state.bags[0][1])
        T.truthy(state.bags[4][1])
        T.same(state.messages, { PREFIX .. "Sold 33 junk |4item:items; for 330c." })
    end)

    it("leaves a stack that grew during the sale, as by something bought back into it", function()
        local state = startLimited()
        state.sellLimit = 5
        fill(10, function() return listed({ count = 2 }) end)
        openMerchant()
        Stubs.SetSlot(0, 10, listed({ count = 4 }))
        wait()
        T.eq(itemsLeft(state), 1)
        T.eq(state.bags[0][10].stackCount, 4)
        T.same(state.messages, { PREFIX .. "Sold 9 junk |4item:items; for 54c." })
    end)

    it("leaves junk that comes into the bags during the sale", function()
        local state = startLimited()
        fill(33, function() return grey() end)
        openMerchant()
        Stubs.SetSlot(4, 1, listed())
        wait()
        T.truthy(state.bags[4][1])
        T.eq(itemsLeft(state), 1)
    end)

    it("leaves a slot alone that got another item or is locked", function()
        local state = startLimited()
        fill(33, function() return grey() end)
        openMerchant()
        Stubs.SetSlot(2, 1, { itemID = 300, quality = COMMON })
        state.bags[1][16].isLocked = true
        wait()
        T.eq(itemsLeft(state), 2)
        T.eq(state.bags[2][1].itemID, 300)
        T.truthy(state.bags[1][16])
        T.eq(state.messages[2], PREFIX .. "1 junk |4item:items; couldn't be sold.")
    end)

    it("keeps set items through the retries, also one that joins a set during the sale", function()
        local state = startLimited()
        fill(33, function(index) return grey({ inSet = index == 1 }) end)
        state.sellLimit = 5
        openMerchant()
        state.bags[2][1].inSet = true
        wait()
        T.eq(itemsLeft(state), 2)
        T.truthy(state.bags[0][1])
        T.truthy(state.bags[2][1])
        T.eq(state.soldAll, 0)
        T.same(state.messages, { PREFIX .. "Sold 31 junk |4item:items; for 310c." })
    end)

    it("starts afresh when the merchant is opened again during a sale", function()
        local state = startLimited()
        fill(33, function() return grey() end)
        openMerchant()
        Stubs.Fire("MERCHANT_CLOSED")
        openMerchant()
        wait()
        T.eq(itemsLeft(state), 0)
        T.eq(state.soldAll, 2)
        T.same(state.messages, { PREFIX .. "Sold 20 junk |4item:items; for 200c.",
            PREFIX .. "Sold 13 junk |4item:items; for 130c." })
    end)

    it("hears bag changes only during the sale", function()
        startLimited()
        fill(33, function() return grey() end)
        T.falsy(Stubs.Listens("BAG_UPDATE_DELAYED"))
        openMerchant()
        T.truthy(Stubs.Listens("BAG_UPDATE_DELAYED"))
        wait()
        T.falsy(Stubs.Listens("BAG_UPDATE_DELAYED"))
    end)

    it("sells everything on Classic Era without sell-all", function()
        local state = startLimited("classicEra")
        _G.C_MerchantFrame = nil
        fill(33, function(index) return index % 2 == 0 and grey() or listed() end)
        openMerchant()
        wait()
        T.eq(itemsLeft(state), 0)
        T.same(state.messages, { PREFIX .. "Sold 33 junk |4item:items; for 211c." })
        T.same(state.errors, {})
    end)
end)

describe("bags excluded from junk selling", function()
    -- A grey and a listed item in the backpack and in bag 2.
    local function fillBoth()
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10 },
            { bag = 0, slot = 2, itemID = 200, quality = COMMON, price = 3 },
            { bag = 2, slot = 1, itemID = 100, quality = POOR, price = 10 },
            { bag = 2, slot = 2, itemID = 200, quality = COMMON, price = 3 },
        })
    end

    it("keeps grey and listed items in an excluded bag, and still uses sell-all for the others", function()
        local _, state = startWithList({ 200 })
        fillBoth()
        Stubs.ExcludeBag(2)
        openMerchant()
        T.eq(state.soldAll, 1)
        T.same(state.used, { "0:2" })
        T.truthy(state.bags[2][1])
        T.same(state.messages, { "|cff33ff99Quality of Life|r: Sold 2 junk |4item:items; for 13c." })
    end)

    it("keeps what's in an excluded backpack", function()
        local _, state = startWithList({ 200 })
        fillBoth()
        Stubs.ExcludeBag(0)
        openMerchant()
        T.same(state.used, { "2:2" })
        T.truthy(state.bags[0][1])
        T.same(state.messages, { "|cff33ff99Quality of Life|r: Sold 2 junk |4item:items; for 13c." })
    end)

    it("uses sell-all though a grey set item is in an excluded bag", function()
        local _, state = startWithList({ 200 })
        Stubs.SetBags({
            { bag = 0, slot = 1, itemID = 100, quality = POOR, price = 10 },
            { bag = 1, slot = 1, itemID = 101, quality = POOR, price = 10, inSet = true },
        })
        Stubs.ExcludeBag(1)
        openMerchant()
        T.eq(state.soldAll, 1)
        T.truthy(state.bags[1][1])
    end)

    it("neither waits for items in an excluded bag nor says anything about them", function()
        local _, state = startWithList({ 200 })
        Stubs.SetBags({ { bag = 1, slot = 1, itemID = 100, quality = POOR, price = 10 } })
        Stubs.UnloadItem(100)
        Stubs.ExcludeBag(1)
        state.itemRequests = {}
        openMerchant()
        T.same(state.itemRequests, {})
        Stubs.AdvanceTime()
        T.eq(state.soldAll, 0)
        T.same(state.messages, {})
    end)

    it("keeps what's left in a bag the player excludes during the sale, without a warning", function()
        local _, state = startWithList({ 200 })
        state.sellLimit = 1
        fillBoth()
        openMerchant()
        Stubs.ExcludeBag(2)
        for _ = 1, 10 do Stubs.AdvanceTime() end
        T.truthy(state.bags[2][1])
        T.truthy(state.bags[2][2])
        T.same(state.messages, { "|cff33ff99Quality of Life|r: Sold 2 junk |4item:items; for 13c." })
    end)
end)

describe("repairing", function()
    -- Repairs are opt-in; these turn them on.
    local REPAIR = { autoRepair = true }
    local GUILD_REPAIR = { autoRepair = true, guildRepair = true }

    local function repairState(state, fields)
        state.canRepair = true
        for key, value in pairs(fields) do state[key] = value end
    end

    it("pays with own gold", function()
        local _, state = start(REPAIR)
        repairState(state, { repairCost = 500, money = 1000 })
        openMerchant()
        T.same(state.repairs, { "own" })
        T.eq(state.messages[1], "|cff33ff99Quality of Life|r: Repaired for 500c.")
    end)

    it("lets the guild pay when its funds cover the cost", function()
        local _, state = start(GUILD_REPAIR)
        repairState(state, { repairCost = 500, money = 0, inGuild = true, guildCanRepair = true,
            guildLimit = 800, guildMoney = 10000 })
        openMerchant()
        T.same(state.repairs, { "guild" })
        T.eq(state.messages[1], "|cff33ff99Quality of Life|r: Repaired for 500c from the guild bank.")
    end)

    it("treats a withdrawal limit of -1 (guild master) as the whole bank", function()
        local _, state = start(GUILD_REPAIR)
        repairState(state, { repairCost = 500, money = 0, inGuild = true, guildCanRepair = true,
            guildLimit = -1, guildMoney = 600 })
        openMerchant()
        T.same(state.repairs, { "guild" })
    end)

    it("splits the cost when the guild covers only part of it", function()
        local _, state = start(GUILD_REPAIR)
        repairState(state, { repairCost = 500, money = 1000, inGuild = true, guildCanRepair = true,
            guildLimit = 200, guildMoney = 10000 })
        openMerchant()
        T.same(state.repairs, { "guild" })
        T.eq(state.messages[1], "|cff33ff99Quality of Life|r: Repaired for 500c (guild bank 200c, you 300c).")
    end)

    it("pays alone while guild funds are off", function()
        local _, state = start(REPAIR)
        repairState(state, { repairCost = 500, money = 1000, inGuild = true, guildCanRepair = true,
            guildLimit = -1, guildMoney = 10000 })
        openMerchant()
        T.same(state.repairs, { "own" })
    end)

    it("says so when the gold isn't enough", function()
        local _, state = start(REPAIR)
        repairState(state, { repairCost = 500, money = 100 })
        openMerchant()
        T.same(state.repairs, {})
        T.eq(state.messages[1], "|cff33ff99Quality of Life|r: Not enough gold to repair (500c needed).")
    end)

    it("does nothing at a merchant who can't repair, or with nothing to repair", function()
        local _, state = start(REPAIR)
        state.repairCost = 500
        state.money = 1000
        openMerchant()
        repairState(state, { repairCost = 0 })
        openMerchant()
        T.same(state.repairs, {})
        T.eq(#state.messages, 0)
    end)

    it("is off until the player turns it on", function()
        local _, state = start()
        repairState(state, { repairCost = 500, money = 1000 })
        openMerchant()
        T.same(state.repairs, {})
    end)
end)

describe("at a merchant on Classic Era", function()
    -- Guild bank repair saved on, as a player who also plays on Forever or retail may have it.
    local function startClassicEra()
        Stubs.LoadAddon({ client = "classicEra" })
        Stubs.Login({ autoRepair = true, guildRepair = true })
        return Stubs.state()
    end

    it("sells the junk and repairs with own gold, without trying the guild bank it doesn't have", function()
        local state = startClassicEra()
        Stubs.SetBags({ { bag = 0, slot = 1, itemID = 100, quality = POOR, count = 2, price = 15 } })
        state.canRepair, state.repairCost, state.money, state.inGuild = true, 500, 1000, true
        openMerchant()
        T.same(state.repairs, { "own" })
        T.eq(state.soldAll, 1)
        T.same(state.messages, { "|cff33ff99Quality of Life|r: Repaired for 500c.",
            "|cff33ff99Quality of Life|r: Sold 1 junk |4item:items; for 30c." })
        T.same(state.errors, {})
    end)
end)
