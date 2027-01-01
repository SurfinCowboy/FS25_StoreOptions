-- =============================================================
-- SoPricing.lua  -  Free / Paid option prices (0.9.9.0)
-- =============================================================
-- Designed with Surfin, 2026-11-09 (NOTES.md "PRICING"):
--   * A setting, Free (default) or Paid, asked once per savegame (SoSettings).
--   * ENGINE POWER: price by the hp you END UP with (Surfin's loophole check:
--     tuning the base engine must never undercut the maker's bigger engine).
--       - up to the maker's top engine: the vehicle's own $/hp, the overall
--         slope of its engine options (cheapest -> dearest), e.g. Landini REX 4
--         = $500/hp;
--       - beyond the top engine: real-world stages, a share of the vehicle's
--         store price by how far past the top engine it goes (chip tune 1%,
--         turbo 5%, repower 15%, then 25/35/45%, at most 50%; min $750).
--   * CAPACITY: up to the biggest factory tank the vehicle's own $/L (its
--     fill unit options); beyond it, per DOUBLING (Surfin: "completely free or
--     completely paid" - no cap, never free): trailers 30% of their price,
--     machines the tank's own liters x $0.80 (0.9.9.4).
--     Pallets and big bags: contents only (already charged, SoValueConfig).
--   * WORKING WIDTH: $250 per extra meter over stock (our own number; the
--     Colossus pack was only the idea).
--   * HANG-ON WEIGHTS (0.9.15.0, Surfin D6): $1.25 per kg above stock. Tractor
--     ballast is always free.
--   * MOLE (0.9.15.17, Surfin 2026-12-20): SoMole.priceOf, what Beretta_HD's own mod asks.
--     It counts as engine power and replaces that price: the Engine power row is
--     hidden and ignored under a Mole, so a leftover tune there costs nothing.
--     Sharing the "engine" record: a tune already paid for counts toward it.
--   * Free: working speed, unloading speed, top speed, chassis, ballast.
--   * Workshop (Surfin: "Remember what was paid"): a vehicle pays only for going
--     above what it already has or has paid for before; lowering is free and
--     no refund; going back up to a level already paid for is free.
--     Upgrades already on a vehicle when Paid is switched on are never charged.
--   * Resale (Surfin: "Yes, add them"): what is paid is added to the vehicle's
--     own price, which the game saves (Vehicle.lua #price) and sells from
--     (Vehicle:getSellPrice, :1860-1867).
--
-- Where the money goes through (gameSource2):
--   shop display  ShopConfigScreen:getConfigurationCostsAndChanges (:693-721)
--   purchase      BuyVehicleData:updatePrice (:59-64), paid in onBought (:119-136)
--   workshop      0.9.14.0: priced on the SERVER - ChangeVehicleConfigEvent:
--                 getChangePrice returns the game's price + ours, run charges
--                 it once (1.25.1.0 :74 / :101). The screen only shows it.
--   row "+$"      ShopConfigScreen:setConfigPrice (:1072-1082)
-- =============================================================

SoPricing = {}
SoPricing.TAG = "[StoreOptions]"

SoPricing.WIDTH_PER_METER = 250
SoPricing.WEIGHT_PER_KG = 1.25   -- 0.9.15.0: hang-on weights, per kg above stock (D6)
SoPricing.CAPACITY_SHARE_PER_DOUBLING = 0.30   -- trailers
-- Machines (0.9.9.4, Surfin 2026-11-10: "doubling on trailers only and find a
-- different way to do it on combines"): per doubling, the biggest factory
-- tank's liters at $0.80 - the real combine grain-tank extension price
-- (Demco/Maurer kits ~$0.80/l, NOTES 2026-11-09). Lexion 8900 18,000 l: x2
-- $14,400, x10 ~$47,800 (was 30% of $653,500 = $196,000 per doubling).
SoPricing.MACHINE_PER_LITER = 0.80
SoPricing.MIN_STAGE_PRICE = 750
-- How far past the maker's top engine (0.20 = +20%) -> share of the price.
SoPricing.STAGES = {
    { upTo = 0.20, share = 0.01 },   -- chip tune / tuning box
    { upTo = 0.50, share = 0.05 },   -- turbo, injectors
    { upTo = 1.00, share = 0.15 },   -- repower
    { upTo = 2.00, share = 0.25 },   -- beyond real
    { upTo = 4.00, share = 0.35 },
    { upTo = 8.00, share = 0.45 },
    { upTo = math.huge, share = 0.50 },
}
SoPricing.MODULES = { "engine", "capacity", "width", "weight" }


function SoPricing.isPaid()
    return SoSettings ~= nil and SoSettings.isPaid()
end


local function configItemOf(storeItem, configName, configurations)
    local items = storeItem ~= nil and storeItem.configurations ~= nil and storeItem.configurations[configName] or nil
    if items == nil then
        return nil
    end
    local id = configurations ~= nil and configurations[configName] or nil
    if id == nil then
        id = ConfigurationUtil.getDefaultConfigIdFromItems(items) or 1
    end
    return items[id]
end


function SoPricing.stageShare(ratio)
    if ratio == nil or ratio <= 0.0001 then
        return 0
    end
    for _, stage in ipairs(SoPricing.STAGES) do
        if ratio <= stage.upTo + 0.0001 then
            return stage.share
        end
    end
    return SoPricing.STAGES[#SoPricing.STAGES].share
end


-- -------------------------------------------------------------
-- The three prices (full value of a setup, whatever the mode)
-- -------------------------------------------------------------

function SoPricing.enginePrice(storeItem, configurations)
    if SoSettings ~= nil and not SoSettings.isEngineOn() then
        return 0
    end
    if SoMole ~= nil and SoMole.isChosen(storeItem, configurations) then
        return SoMole.priceOf(storeItem, configurations)
    end
    local item = configItemOf(storeItem, "dtPower", configurations)
    if item == nil or item.dtFactor == nil or item.dtFactor <= 1.0001 then
        return 0
    end
    local vehiclePrice = storeItem.price or 0
    local factoryPart = 0
    local ratio = item.dtFactor - 1   -- engines unknown: the level itself is "past the top"
    local engines = item.dtEngineHp
    if engines ~= nil and #engines > 0 then
        local motorIndex = configurations ~= nil and configurations["motor"] or 1
        local boughtHp = engines[motorIndex] or engines[1]
        local targetHp = boughtHp * DriveTuneMath.cappedFactor(item.dtFactor, boughtHp)
        local low, top = 1, 1
        for i, hp in ipairs(engines) do
            if hp < engines[low] then
                low = i
            end
            if hp > engines[top] then
                top = i
            end
        end
        local topHp = engines[top]
        local motorItems = storeItem.configurations ~= nil and storeItem.configurations["motor"] or nil
        if motorItems ~= nil and topHp > engines[low] + 0.5 then
            local lowPrice = motorItems[low] ~= nil and motorItems[low].price or 0
            local topPrice = motorItems[top] ~= nil and motorItems[top].price or 0
            local rate = (topPrice - lowPrice) / (topHp - engines[low])
            if rate > 0 then
                factoryPart = rate * math.max(0, math.min(targetHp, topHp) - boughtHp)
            end
        end
        ratio = targetHp / topHp - 1
    end
    local share = SoPricing.stageShare(ratio)
    local stagePart = 0
    if share > 0 then
        stagePart = math.max(share * vehiclePrice, SoPricing.MIN_STAGE_PRICE)
    end
    return math.floor(factoryPart + stagePart + 0.5)
end


-- One store item's tank numbers for the chosen options: stock liters of the
-- chosen tank setup, liters after the typed size, the biggest factory setup,
-- the factory $/L, and per tank how many liters were added.
local function tankNumbers(part, fillIndex, configurations, configurationData)
    local items = part ~= nil and part.configurations ~= nil and part.configurations[SoValueConfig.CAPACITY] or nil
    local item = items ~= nil and items[1] or nil
    if item == nil or item.soStockByConfig == nil or item.soUnitStockByConfig == nil then
        return nil
    end
    local stocks = item.soUnitStockByConfig[fillIndex] or item.soUnitStockByConfig[1] or {}
    local chosen, new, added, factors = 0, 0, {}, {}
    for unit, stock in pairs(stocks) do
        local factor = SoValueConfig.getUnitFactor(configurations, configurationData, unit)
        chosen = chosen + stock
        new = new + stock * factor
        added[unit] = math.max(0, stock * (factor - 1))
        factors[unit] = factor
    end
    local top, low, topIndex, lowIndex = 0, math.huge, nil, nil
    for index, total in pairs(item.soStockByConfig) do
        if total > top then
            top, topIndex = total, index
        end
        if total > 0 and total < low then
            low, lowIndex = total, index
        end
    end
    local rate = 0
    local fillItems = part.configurations["fillUnit"]
    if fillItems ~= nil and topIndex ~= nil and lowIndex ~= nil and top > low then
        local topPrice = fillItems[topIndex] ~= nil and fillItems[topIndex].price or 0
        local lowPrice = fillItems[lowIndex] ~= nil and fillItems[lowIndex].price or 0
        rate = math.max(0, (topPrice - lowPrice) / (top - low))
    end
    return { chosen = chosen, new = new, top = top, rate = rate, added = added, item = item,
        stocks = stocks, factors = factors }
end


-- Balers (0.9.9.6): each tank on its own, at the machine price - every
-- doubling of a tank costs its own stock liters at $0.80. Their tank-setup
-- option is "additive tank Yes/No" (VarioMaster +$2,000 for 450 l), not a
-- bigger factory tank, so the factory $/L rule above doesn't fit them, and
-- pricing the 450 l additive tank against the 20,000 l bunker would make it
-- cost four times as much.
local function balerPrice(numbers)
    local total, shares = 0, {}
    for unit, stock in pairs(numbers.stocks) do
        local factor = numbers.factors[unit] or 1
        if stock > 0 and factor > 1.0001 then
            local price = SoPricing.MACHINE_PER_LITER * stock * math.log(factor) / math.log(2)
            shares[unit] = math.floor(price + 0.5)
            total = total + shares[unit]
        end
    end
    return total, (total > 0) and shares or nil
end


-- A forage wagon's additive tank (0.9.15.19): priced on its own, the way balers
-- pay for theirs (10 -> 5,000 l is about $72). Put in with the crop tank, a
-- trailer's 30% per doubling of a $165,000 wagon would make it thousands.
local function ownTankPrice(storeItem, fillIndex, configurations, configurationData)
    local items = storeItem.configurations ~= nil and storeItem.configurations[SoValueConfig.CAPACITY] or nil
    local item = items ~= nil and items[1] or nil
    local stock = SoValueConfig.ownTankStock(item, fillIndex)
    if stock <= 0 then
        return 0, nil
    end
    local unit = item.soOwnTank.unit
    return balerPrice({ stocks = { [unit] = stock },
        factors = { [unit] = SoValueConfig.getTankFactor(item, configurations, configurationData, unit) } })
end


local cargoPrice

-- Returns the price and, per tank (fill unit number), its share of it.
function SoPricing.capacityPrice(storeItem, configurations, configurationData)
    local total, shares = cargoPrice(storeItem, configurations, configurationData)
    if (SoSettings ~= nil and not SoSettings.isCapacityOn())
        or SoValueConfig.hasOldRow(storeItem, SoValueConfig.OLD_CAPACITY_ROW) then
        return total, shares
    end
    local ownTotal, ownShares = ownTankPrice(storeItem, SoValueConfig.fillUnitIndexFor(storeItem, configurations),
        configurations, configurationData)
    if ownShares ~= nil then
        shares = shares or {}
        for unit, amount in pairs(ownShares) do
            shares[unit] = amount
        end
        total = total + ownTotal
    end
    return total, shares
end


-- The cargo tanks' part of it.
function cargoPrice(storeItem, configurations, configurationData)
    if SoSettings ~= nil and not SoSettings.isCapacityOn() then
        return 0
    end
    if SoValueConfig.hasOldRow(storeItem, SoValueConfig.OLD_CAPACITY_ROW) then
        return 0   -- 0.9.11.0: the old mod's row is used on this item, ours is not applied
    end
    local fillIndex = SoValueConfig.fillUnitIndexFor(storeItem, configurations)
    local parts = {}
    local bundleItems = storeItem.bundleInfo ~= nil and storeItem.bundleInfo.bundleItems or nil
    if bundleItems ~= nil and #bundleItems > 0 then
        for _, bundleItem in ipairs(bundleItems) do
            local numbers = tankNumbers(bundleItem.item, fillIndex, configurations, configurationData)
            if numbers ~= nil then
                table.insert(parts, numbers)
            end
        end
    else
        local numbers = tankNumbers(storeItem, fillIndex, configurations, configurationData)
        if numbers ~= nil then
            table.insert(parts, numbers)
        end
    end
    if #parts == 0 or parts[1].item.soIsPallet or SoValueConfig.isSoldFull(storeItem) then
        return 0   -- pallets and big bags: contents only (Surfin)
    end
    if #parts == 1 and parts[1].item.soIsBaler then
        return balerPrice(parts[1])
    end
    local chosen, new, top = 0, 0, 0
    for _, numbers in ipairs(parts) do
        chosen, new, top = chosen + numbers.chosen, new + numbers.new, top + numbers.top
    end
    if new <= chosen + 0.5 or top <= 0 then
        return 0   -- stock or smaller: free
    end
    local factoryPart = parts[1].rate * math.max(0, math.min(new, top) - chosen)
    local beyondPart = 0
    if new > top then
        local doublings = math.log(new / top) / math.log(2)
        if parts[1].item.soIsTrailer then
            -- trailers: 30% of the trailer's price per doubling
            beyondPart = SoPricing.CAPACITY_SHARE_PER_DOUBLING * (storeItem.price or 0) * doublings
        else
            -- machines (0.9.9.4): each doubling costs the tank's own liters at
            -- the real tank-extension price, not a share of a $650k combine
            beyondPart = SoPricing.MACHINE_PER_LITER * top * doublings
        end
    end
    local total = math.floor(factoryPart + beyondPart + 0.5)

    -- Split over the tanks by liters added (seeders show it on each tank row).
    local shares = nil
    if #parts == 1 and total > 0 then
        local sum = 0
        for _, liters in pairs(parts[1].added) do
            sum = sum + liters
        end
        if sum > 0 then
            shares = {}
            for unit, liters in pairs(parts[1].added) do
                shares[unit] = math.floor(total * liters / sum + 0.5)
            end
        end
    end
    return total, shares
end


function SoPricing.widthPrice(storeItem, configurations)
    if SoWorkWidth == nil or (SoSettings ~= nil and not SoSettings.isWorkWidthOn()) then
        return 0
    end
    local item = configItemOf(storeItem, SoWorkWidth.NAME, configurations)
    if item == nil or item.soWidth == nil or item.soWidth <= 0 then
        return 0
    end
    -- 0.9.12.0: above the tool's OWN width for the options chosen (a Lizard MT
    -- at 9 m + ours at 15 m pays for 6 m), not above its smallest.
    local own = SoWorkWidth.ownWidth ~= nil and SoWorkWidth.ownWidth(item, configurations) or item.soStockWidth
    return math.floor(SoPricing.WIDTH_PER_METER * math.max(0, item.soWidth - (own or 0)) + 0.5)
end


-- Hang-on weights (0.9.15.0): per kg above the weight's stock kg. The same
-- stock and limits the row uses (SoWeight.weightTargetKg: never lighter, at
-- most 3x). Tractor ballast is never priced.
function SoPricing.weightPrice(storeItem, configurations, configurationData)
    if SoWeight == nil or not SoWeight.isModuleOn() then
        return 0
    end
    local item = configItemOf(storeItem, SoWeight.NAME, configurations)
    if item == nil or item.soWeightKind ~= "weight" or item.soStockKg == nil then
        return 0
    end
    local stockKg = SoWeight.stockKg(item, configurations)   -- with the Design chosen (CLAAS W 1800)
    local target = SoWeight.weightTargetKg(stockKg, SoWeight.getData(configurations, configurationData))
    return math.floor(SoPricing.WEIGHT_PER_KG * math.max(0, (target or stockKg) - stockKg) + 0.5)
end


-- All four for a setup: { engine, capacity, width, weight }, plus the tank shares.
function SoPricing.prices(storeItem, configurations, configurationData)
    local result = { engine = 0, capacity = 0, width = 0, weight = 0 }
    if storeItem == nil then
        return result, nil
    end
    local shares
    result.engine = SoPricing.enginePrice(storeItem, configurations)
    result.capacity, shares = SoPricing.capacityPrice(storeItem, configurations, configurationData)
    result.width = SoPricing.widthPrice(storeItem, configurations)
    result.weight = SoPricing.weightPrice(storeItem, configurations, configurationData)
    return result, shares
end


function SoPricing.sum(values)
    local total = 0
    for _, module in ipairs(SoPricing.MODULES) do
        total = total + (values[module] or 0)
    end
    return total
end


function SoPricing.describe(values)
    return string.format("engine %s, capacity %s, width %s, weight %s", g_i18n:formatMoney(values.engine or 0, 0, true, false),
        g_i18n:formatMoney(values.capacity or 0, 0, true, false), g_i18n:formatMoney(values.width or 0, 0, true, false),
        g_i18n:formatMoney(values.weight or 0, 0, true, false))
end


-- What a vehicle already "has": per module the higher of what it paid before
-- and what its current setup is worth (an upgrade from before Paid mode, or
-- from a Free-mode save, is never charged).
function SoPricing.covered(vehicle)
    local storeItem = g_storeManager:getItemByXMLFilename(vehicle.configFileName)
    local current = SoPricing.prices(storeItem, vehicle.configurations, vehicle.configurationData)
    local record = SoSettings.getPaid(vehicle)
    local covered = {}
    for _, module in ipairs(SoPricing.MODULES) do
        covered[module] = math.max(record[module] or 0, current[module] or 0)
    end
    return covered
end


-- Workshop "+$" on each tank row (0.9.13.4, Surfin's R5 find): the charge goes to
-- the tanks whose OWN share goes up from what the vehicle has now. Before, it
-- was split by each tank's share of the whole new price, so changing only
-- Seeds x2 -> x3 on the Seedhopper showed +304 Seeds / +1,096 Fertilizer.
-- Only the labels change; the total charged is the same.
function SoPricing.workshopShares(newShares, storeItem, vehicle, charge, newTotal)
    local _, oldShares = SoPricing.prices(storeItem, vehicle.configurations, vehicle.configurationData)
    oldShares = oldShares or {}
    local rises, sum = {}, 0
    for unit, amount in pairs(newShares) do
        rises[unit] = math.max(0, amount - (oldShares[unit] or 0))
        sum = sum + rises[unit]
    end
    local result, given, biggest = {}, 0, nil
    for unit, amount in pairs(newShares) do
        local part
        if sum > 0 then
            part = charge * rises[unit] / sum
        else
            part = charge * amount / newTotal   -- no tank went up (e.g. a lower paid record): old split
        end
        result[unit] = math.floor(part + 0.5)
        given = given + result[unit]
        if biggest == nil or result[unit] > result[biggest] then
            biggest = unit
        end
    end
    -- Rounding: the rows add up to the charge exactly.
    if biggest ~= nil then
        result[biggest] = math.max(0, result[biggest] + math.floor(charge + 0.5) - given)
    end
    return result
end


-- Shop or workshop: what this screen's choice costs now.
function SoPricing.forScreen(screen, storeItem, vehicle, saleItem)
    if saleItem ~= nil then
        return nil   -- used-vehicle sales: their own price, nothing added
    end
    local new, shares = SoPricing.prices(storeItem, screen.configurations, screen.configurationData)
    local charges, record = {}, nil
    if vehicle == nil then
        for _, module in ipairs(SoPricing.MODULES) do
            charges[module] = new[module]
        end
    else
        local covered = SoPricing.covered(vehicle)
        local old = SoSettings.getPaid(vehicle)
        record = {}
        for _, module in ipairs(SoPricing.MODULES) do
            charges[module] = math.max(0, new[module] - covered[module])
            record[module] = charges[module] > 0 and new[module] or old[module]
        end
        if shares ~= nil and new.capacity > 0 then
            shares = SoPricing.workshopShares(shares, storeItem, vehicle, charges.capacity, new.capacity)
        end
    end
    return { vehicle = vehicle, new = new, charges = charges, record = record, shares = shares, total = SoPricing.sum(charges) }
end


-- -------------------------------------------------------------
-- Hooks
-- -------------------------------------------------------------

local function getConfigurationCostsAndChanges(screen, superFunc, storeItem, vehicle, saleItem)
    local basePrice, upgradePrice, hasChanges = superFunc(screen, storeItem, vehicle, saleItem)
    if type(screen) ~= "table" then
        return basePrice, upgradePrice, hasChanges
    end
    screen.soPricing, screen.soCapacityCharge, screen.soCapacityShares = nil, 0, nil
    if not SoPricing.isPaid() or storeItem == nil then
        return basePrice, upgradePrice, hasChanges
    end
    local ok, result = pcall(SoPricing.forScreen, screen, storeItem, vehicle, saleItem)
    if not ok then
        if not SoPricing.loggedError then
            SoPricing.loggedError = true
            Logging.error("%s pricing failed: %s", SoPricing.TAG, tostring(result))
        end
    elseif result ~= nil then
        screen.soPricing = result
        screen.soCapacityCharge = result.charges.capacity
        screen.soCapacityShares = result.shares
        upgradePrice = (upgradePrice or 0) + result.total
    end
    return basePrice, upgradePrice, hasChanges
end


-- The "+$" next to Engine power and Working width: what that option costs
-- (shop) or what it would add (workshop).
local PRICED_ROWS = { dtPower = "engine", soMole = "engine" }

local function setConfigPrice(screen, superFunc, configName, configIndex, priceTextElement, vehicle)
    superFunc(screen, configName, configIndex, priceTextElement, vehicle)
    local module = PRICED_ROWS[configName] or (SoWorkWidth ~= nil and configName == SoWorkWidth.NAME and "width" or nil)
    if module == nil or priceTextElement == nil or not SoPricing.isPaid() or screen.storeItem == nil or screen.saleItem ~= nil then
        return
    end
    local ok, amount = pcall(function()
        local configurations = table.clone(screen.configurations or {}, 1)
        configurations[configName] = configIndex
        local value
        if configName == "soMole" and not (SoMole ~= nil and SoMole.isChosen(screen.storeItem, configurations)) then
            value = 0   -- Off: a tune is priced on the Engine power row
        elseif module == "engine" then
            value = SoPricing.enginePrice(screen.storeItem, configurations)
        else
            value = SoPricing.widthPrice(screen.storeItem, configurations)
        end
        if vehicle ~= nil then
            value = math.max(0, value - SoPricing.covered(vehicle)[module])
        end
        return value
    end)
    if ok and amount ~= nil then
        priceTextElement:setText("+" .. g_i18n:formatMoney(amount))
    end
end


-- After every click: the engine's price depends on which factory engine is
-- picked, and (0.9.12.1) the width price on the tool's own width choice (e.g.
-- the Lizard MT's Design 6MT / 9MT / 12MT), so refresh both "+$" labels. The
-- game itself redraws only the row that was clicked.
local function refreshRowPrice(screen, configName)
    local listElement = screen.configurationToListElement[configName]
    local priceElement = listElement ~= nil and listElement:getDescendantByName("price") or nil
    local index = screen.configurations[configName]
    if priceElement ~= nil and index ~= nil then
        screen:setConfigPrice(configName, index, priceElement, screen.vehicle)
    end
end

local function refreshEnginePrice(screen)
    if type(screen) ~= "table" or screen.configurationToListElement == nil or screen.configurations == nil then
        return
    end
    refreshRowPrice(screen, "dtPower")
    refreshRowPrice(screen, "soMole")
    if SoWorkWidth ~= nil then
        refreshRowPrice(screen, SoWorkWidth.NAME)
    end
end


-- A new purchase: the game works the price out again (BuyVehicleData.lua:59-64).
local function updateBuyPrice(buyData)
    buyData.soPricing = nil
    if not SoPricing.isPaid() or buyData.saleItem ~= nil or buyData.isFreeOfCharge or buyData.storeItem == nil then
        return
    end
    local ok, new = pcall(SoPricing.prices, buyData.storeItem, buyData.configurations, buyData.configurationData)
    if not ok then
        Logging.error("%s purchase pricing failed: %s", SoPricing.TAG, tostring(new))
        return
    end
    local total = SoPricing.sum(new)
    if total <= 0 then
        return
    end
    if buyData.leaseVehicle then
        buyData.price = buyData.price + g_currentMission.economyManager:getInitialLeasingPrice(total)
    else
        buyData.price = buyData.price + total
    end
    buyData.soPricing = { new = new, total = total }
    print(string.format("%s purchase priced: %s - %s (total +%s)", SoPricing.TAG, tostring(buyData.storeItem.name),
        SoPricing.describe(new), g_i18n:formatMoney(total, 0, true, false)))
end


-- Bought: remember what was paid and add it to the vehicle's value.
local function onBought(buyData, vehicles, loadingState)
    local pricing = buyData.soPricing
    buyData.soPricing = nil
    if pricing == nil or loadingState ~= VehicleLoadingState.OK or vehicles == nil or #vehicles == 0 then
        return
    end
    local count = #vehicles
    for _, vehicle in ipairs(vehicles) do
        local record = {}
        for _, module in ipairs(SoPricing.MODULES) do
            record[module] = (pricing.new[module] or 0) / count
        end
        SoSettings.setPaid(vehicle, record)
        vehicle.price = (vehicle.price or 0) + pricing.total / count
        -- 0.9.9.5: so the purchase test (D6) and resale (D8) can be read from the log
        print(string.format("%s purchase recorded: %s - paid %s, value now %s", SoPricing.TAG, tostring(vehicle:getFullName()),
            SoPricing.describe(record), g_i18n:formatMoney(vehicle.price, 0, true, false)))
    end
end


-- The "workshop priced" log line (kept from 0.9.9.x; 0.9.13.4 added the "+$"
-- each tank row showed, so the workshop split can be read from the log).
local function logWorkshopPriced(vehicle, pricing)
    local rows = ""
    if pricing.shares ~= nil then
        local units = {}
        for unit in pairs(pricing.shares) do
            table.insert(units, unit)
        end
        table.sort(units)
        local parts = {}
        for _, unit in ipairs(units) do
            table.insert(parts, string.format("unit %d +%s", unit, g_i18n:formatMoney(pricing.shares[unit], 0, true, false)))
        end
        rows = " | tank rows: " .. table.concat(parts, ", ")
    end
    print(string.format("%s workshop priced: %s - %s (total +%s); paid record now %s, value now %s%s", SoPricing.TAG,
        tostring(vehicle:getFullName()), SoPricing.describe(pricing.charges), g_i18n:formatMoney(pricing.total, 0, true, false),
        SoPricing.describe(pricing.record), g_i18n:formatMoney(vehicle.price, 0, true, false), rows))
end


-- -------------------------------------------------------------
-- Workshop price, taken by the server (0.9.14.0, multiplayer plan STEP 1)
-- -------------------------------------------------------------
-- How the game runs a workshop change (ChangeVehicleConfigEvent:run, game
-- 1.25.1.0, lines 45-116), always on the server (your own game in single
-- player):
--   :74  price = self:getChangePrice(...)   the game's own price
--   :76  not enough money? -> refused
--   :80  new options put on the vehicle, :96 vehicle saved to a reload XML
--   :101 after the reload worked: the money is taken, once (addMoney)
--   :109 "success" sent back (ChangeVehicleConfigEvent.newServerToClient)
-- F2 (confirmed 2026-11-26 by the 0.9.13.5 check lines): the game's price at
-- :74 only knew the factory options, so our "+$" was shown but never taken.
-- Now our charge goes INSIDE that price, so the game's own money test (:76)
-- and its one addMoney (:101) cover it. We never take money ourselves.
-- The balance before / after lines stay, so every change can be read in the log.

SoPricing.workshopChecks = {}   -- changes going ahead, oldest first, waiting for the game's answer

local function moneyText(amount)
    return g_i18n:formatMoney(amount or 0, 0, true, false)
end


-- Our charge as the SERVER works it out: the same forScreen the shop screen
-- uses, fed with the options that came with the change instead of a screen.
local function serverPricing(event, storeItem, vehicle)
    local buyData = event.vehicleBuyData
    if buyData == nil or storeItem == nil or vehicle == nil then
        return nil
    end
    local choice = { configurations = buyData.configurations, configurationData = buyData.configurationData }
    local ok, result = pcall(SoPricing.forScreen, choice, storeItem, vehicle, nil)
    if not ok then
        Logging.error("%s workshop pricing on the server failed: %s", SoPricing.TAG, tostring(result))
        return nil
    end
    return result
end


-- Around the whole change, on the server only: remember which change is
-- running, so the price hook below only acts when the game's real change asks.
local function changeRun(event, superFunc, connection)
    if connection ~= nil and not connection:getIsServer() then
        SoPricing.activeChange = event
    end
    superFunc(event, connection)
    SoPricing.activeChange = nil
end


-- The game's own price (:74) plus ours. Called before :80, so the vehicle still
-- has its OLD options here - what it already has is measured right.
local function changePrice(event, superFunc, storeItem, vehicle)
    local price = superFunc(event, storeItem, vehicle)
    if event ~= SoPricing.activeChange or vehicle == nil then
        return price
    end
    local pricing = SoPricing.isPaid() and serverPricing(event, storeItem, vehicle) or nil
    local ours = pricing ~= nil and pricing.total or 0
    local full = price + ours
    local farmId = vehicle:getOwnerFarmId()
    local before = g_currentMission:getMoney(farmId)
    print(string.format("%s workshop check: %s - balance before %s; game's price %s (%s); our charge +%s; the game will take %s",
        SoPricing.TAG, tostring(vehicle:getFullName()), moneyText(before), moneyText(price),
        event.isOwnWorkshop and "own workshop, no fee" or "dealer, fee included", moneyText(ours), moneyText(full)))
    -- The same test the game makes on the next line (:76), with the same numbers.
    if before < full then
        print(string.format("%s workshop check: not enough money (needs %s) - the game refuses, nothing changed",
            SoPricing.TAG, moneyText(full)))
        return full
    end
    -- The change goes ahead. Record + value now, before the reload XML (:96),
    -- so the new vehicle loads with them (#price, same uniqueId). The old ones
    -- are kept in case the reload fails and no money is taken.
    local id = vehicle.getUniqueId ~= nil and vehicle:getUniqueId() or nil
    local check = { farmId = farmId, before = before, price = price, ours = ours, vehicle = vehicle, id = id,
        oldPrice = vehicle.price, oldRecord = id ~= nil and SoSettings.paid[id] or nil }
    if ours > 0 then
        vehicle.price = (vehicle.price or 0) + ours
        SoSettings.setPaid(vehicle, pricing.record)
        check.applied = true
        logWorkshopPriced(vehicle, pricing)
    end
    event.soCheck = check
    table.insert(SoPricing.workshopChecks, check)
    return full
end


-- The game's answer once the reload is done (:109, right after addMoney).
-- The answers sent from inside run (:52-77, refused before any money) are
-- skipped: their change never waited for one.
local function onChangeAnswer(errorCode)
    local active = SoPricing.activeChange
    if (active ~= nil and active.soCheck == nil) or #SoPricing.workshopChecks == 0 then
        return
    end
    local check = table.remove(SoPricing.workshopChecks, 1)
    if errorCode == ChangeVehicleConfigEvent.STATE_SUCCESS then
        local after = g_currentMission:getMoney(check.farmId)
        local taken = check.before - after
        local verdict
        if check.ours <= 0 then
            verdict = "no charge of ours in this change"
        elseif math.abs(taken - (check.price + check.ours)) < 0.5 then
            verdict = "our charge TAKEN"
        elseif math.abs(taken - check.price) < 0.5 then
            verdict = "our charge NOT taken"
        else
            verdict = "taken matches neither"
        end
        print(string.format("%s workshop check: balance after %s - taken %s (game's price %s, our charge %s): %s",
            SoPricing.TAG, moneyText(after), moneyText(taken), moneyText(check.price), moneyText(check.ours), verdict))
    else
        -- The reload failed (:104-107): no money taken, so put value + record back.
        if check.applied then
            check.vehicle.price = check.oldPrice
            if check.id ~= nil then
                SoSettings.paid[check.id] = check.oldRecord
            end
        end
        print(string.format("%s workshop check: the change failed (code %s), no money taken%s", SoPricing.TAG,
            tostring(errorCode), check.applied and "; value and paid record put back" or ""))
    end
end


-- 0.9.9.5: each hook is installed only if the game function is there, and the
-- log now says which ones are missing (before, it said "installed" either way).
local function install()
    local missing, installed = {}, 0
    local function hook(class, className, functionName, wrap)
        if class ~= nil and class[functionName] ~= nil then
            class[functionName] = wrap(class[functionName])
            installed = installed + 1
        else
            table.insert(missing, className .. "." .. functionName)
        end
    end
    hook(ShopConfigScreen, "ShopConfigScreen", "getConfigurationCostsAndChanges", function(base)
        return Utils.overwrittenFunction(base, getConfigurationCostsAndChanges) end)
    hook(ShopConfigScreen, "ShopConfigScreen", "setConfigPrice", function(base)
        return Utils.overwrittenFunction(base, setConfigPrice) end)
    hook(ShopConfigScreen, "ShopConfigScreen", "processAttributeData", function(base)
        return Utils.appendedFunction(base, refreshEnginePrice) end)
    hook(BuyVehicleData, "BuyVehicleData", "updatePrice", function(base)
        return Utils.appendedFunction(base, updateBuyPrice) end)
    hook(BuyVehicleData, "BuyVehicleData", "onBought", function(base)
        return Utils.appendedFunction(base, onBought) end)
    -- 0.9.14.0: the workshop is priced on the server (the screen's hand-over is gone).
    hook(ChangeVehicleConfigEvent, "ChangeVehicleConfigEvent", "run", function(base)
        return Utils.overwrittenFunction(base, changeRun) end)
    hook(ChangeVehicleConfigEvent, "ChangeVehicleConfigEvent", "getChangePrice", function(base)
        return Utils.overwrittenFunction(base, changePrice) end)
    -- A plain function (no "self"), so wrapped by hand: the game's answer first, then our line.
    hook(ChangeVehicleConfigEvent, "ChangeVehicleConfigEvent", "newServerToClient", function(base)
        return function(errorCode)
            local answer = base(errorCode)
            onChangeAnswer(errorCode)
            return answer
        end
    end)
    if #missing == 0 then
        print(string.format("%s pricing installed (Free/Paid setting, all %d hooks)", SoPricing.TAG, installed))
    else
        Logging.warning("%s pricing: %d game function(s) not found, that part of Paid mode is off: %s",
            SoPricing.TAG, #missing, table.concat(missing, ", "))
    end
end

install()
