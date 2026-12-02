local T = require("testlib")
local Stubs = require("wow_stubs")
local describe, it = T.describe, T.it

local POOR, COMMON = 0, 1

local function start(savedOptions)
    local ns = Stubs.LoadAddon()
    Stubs.Login(savedOptions)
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
    -- Logged in with a saved Junk list (item IDs) and options.
    local function startWithList(junkList, savedOptions)
        local ns = Stubs.LoadAddon()
        _G.QoLDB = { options = savedOptions, junkList = junkList }
        Stubs.Fire("ADDON_LOADED", "QoL")
        Stubs.Fire("PLAYER_LOGIN")
        Stubs.Fire("PLAYER_ENTERING_WORLD")
        Stubs.RunTimers()
        return ns, Stubs.state()
    end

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
