-- =============================================================
-- SoContractApi.lua  -  our rows for machines another mod spawns (0.9.16.0)
-- =============================================================
-- Flexible Contracts lets players set capacity, crop tank, working width, working
-- speed and usage of the machines a contract lends them. It asks this file:
--   getRows  which of our rows a machine has, and between which values
--   build    turn choices into the two tables a vehicle is loaded with
--   read     what a spawned vehicle REALLY has (measured, not what was asked)
-- Only facts are answered here. Which steps are offered, the limits and the
-- prices for a contract are Flexible Contracts' business.
--
-- Another mod reaches this table through our mod environment
-- (_G["FS25_SCG_StoreOptions"].SoContractApi). VERSION goes up when something a
-- caller relies on changes; adding a function doesn't change it.
--
-- WHY TWO TABLES. A list row (Working width, Usage) is stored as an option
-- number in `configurations`. A typed row (Custom capacity, Crop tank, Working speed)
-- always is option 1; the value itself sits next to it, in
-- `configurationData[row][1]`. A contract only hands over `configurations`
-- (AbstractMission:spawnVehicle), so the caller must pass both on
-- (VehicleLoadingData:setConfigurationData).
-- =============================================================

SoContractApi = {}
SoContractApi.VERSION = 1


-- The options the vehicle will really be loaded with: what isn't chosen gets the
-- item's default (the same as VehicleLoadingData:getConfigurations, 1.26).
local function completeConfigurations(storeItem, configurations)
    local result = {}
    for name, index in pairs(configurations or {}) do
        result[name] = index
    end
    for name, items in pairs(storeItem.configurations or {}) do
        if result[name] == nil then
            result[name] = ConfigurationUtil.getDefaultConfigIdFromItems(items)
        end
    end
    return result
end


-- The store item, or nil for something our rows can't be used on here. A bundle is
-- several vehicles sharing one set of rows; contracts never lend one.
local function usableStoreItem(filename)
    local storeItem = filename ~= nil and g_storeManager:getItemByXMLFilename(filename) or nil
    if storeItem == nil or storeItem.configurations == nil or storeItem.bundleInfo ~= nil then
        return nil
    end
    return storeItem
end


local function rowItems(storeItem, rowName)
    local items = storeItem.configurations[rowName]
    return items ~= nil and items[1] ~= nil and items or nil
end


-- -------------------------------------------------------------
-- One function per row. nil = this machine has no such row right now.
-- -------------------------------------------------------------

-- { stockLiters, maxLiters, isTrailer }
-- Left out: pallets, bags and anything sold full (more contents for nothing), and
-- balers (their rows are for the additive tank and the bunker, not the crop).
local function capacityRow(storeItem, complete)
    local items = rowItems(storeItem, SoValueConfig.CAPACITY)
    if items == nil or not SoSettings.isCapacityOn()
        or SoValueConfig.hasOldRow(storeItem, SoValueConfig.OLD_CAPACITY_ROW) then
        return nil
    end
    local item = items[1]
    if item.soIsPallet or item.soIsBaler or SoValueConfig.isSoldFull(storeItem) or item.soStockByConfig == nil then
        return nil
    end
    local index = SoValueConfig.fillUnitIndexFor(storeItem, complete)
    local stock = item.soStockByConfig[index] or item.soStockByConfig[1]
    if stock == nil or stock <= 0 or stock == math.huge then
        return nil
    end
    return { stockLiters = stock, maxLiters = SoValueConfig.MAX_LITERS, isTrailer = item.soIsTrailer == true }
end


-- { minLiters, maxLiters } on a harvester without a tank of its own (SoCropTank.lua):
-- forage harvesters, and the few others whose crop only goes out of the spout.
local function cropTankRow(storeItem, complete)
    if rowItems(storeItem, SoCropTank.NAME) == nil or not SoCropTank.isModuleOn()
        or SoCropTank.isPalletFillerSetup(storeItem, complete) then
        return nil
    end
    return { minLiters = SoCropTank.MIN_LITERS, maxLiters = SoValueConfig.MAX_LITERS }
end


-- { ownWidth, options = { { saveId, width }, ... } }, only widths above its own
local function widthRow(storeItem, complete)
    local items = rowItems(storeItem, SoWorkWidth.NAME)
    if items == nil or not SoWorkWidth.isModuleOn() then
        return nil
    end
    local ownWidth = SoWorkWidth.ownWidth(items[1], complete)
    local options = {}
    for _, item in ipairs(items) do
        if item.soWidth ~= nil and item.soWidth > (ownWidth or 0) + 0.05 then
            table.insert(options, { saveId = item.saveId, width = item.soWidth })
        end
    end
    if #options == 0 then
        return nil
    end
    return { ownWidth = ownWidth, options = options }
end


-- { stockKmh, maxKmh }
local function speedRow(storeItem, complete)
    local items = rowItems(storeItem, SoWorkSpeed.NAME)
    if items == nil or not SoSettings.isWorkSpeedOn() or items[1].soStockKmh == nil
        or not SoValueConfig.typeCanUse(storeItem, complete, SoWorkSpeed.NAME) then
        return nil
    end
    return { stockKmh = items[1].soStockKmh, maxKmh = SoWorkSpeed.MAX_KMH }
end


-- { options = { { saveId, factor }, ... } }, without Stock. Not on seeders: a sowing
-- contract refunds the normal amount of seed whatever was used
-- (SowMission:calculateReimbursement), so a lower usage would pay out money.
local function usageRow(storeItem, complete)
    local items = rowItems(storeItem, SoUsage.NAME)
    if items == nil or not SoUsage.isModuleOn() or items[1].soSows
        or not SoValueConfig.typeCanUse(storeItem, complete, SoUsage.NAME) then
        return nil
    end
    local options = {}
    for _, item in ipairs(items) do
        if item.soFactor ~= nil and item.soFactor ~= 1 then
            table.insert(options, { saveId = item.saveId, factor = item.soFactor })
        end
    end
    return { options = options }
end


-- Returns { capacity=, cropTank=, width=, speed=, usage= } with only the rows this machine has
-- and whose module is switched on; nil when it has none.
function SoContractApi.getRows(filename, configurations)
    local storeItem = usableStoreItem(filename)
    if storeItem == nil then
        return nil
    end
    local complete = completeConfigurations(storeItem, configurations)
    local rows = {
        capacity = capacityRow(storeItem, complete),
        cropTank = cropTankRow(storeItem, complete),
        width = widthRow(storeItem, complete),
        speed = speedRow(storeItem, complete),
        usage = usageRow(storeItem, complete),
    }
    if next(rows) == nil then
        return nil
    end
    return rows
end


-- The option number of a saveId on THIS machine, or nil. Not
-- ConfigurationUtil.getConfigIdBySaveId: that one answers with some other option
-- when the id isn't there.
local function indexOfSaveId(storeItem, rowName, saveId)
    for index, item in ipairs(rowItems(storeItem, rowName) or {}) do
        if item.saveId == saveId then
            return index
        end
    end
    return nil
end


-- values: { capacityLiters=, cropTankLiters=, speedKmh=, widthId=, usageId= }, each optional.
-- Returns NEW tables: configurations (a copy of what was given plus our rows) and
-- configurationData; or nil + the reason. The tables passed in are never changed.
function SoContractApi.build(filename, configurations, values)
    local storeItem = usableStoreItem(filename)
    local rows = SoContractApi.getRows(filename, configurations)
    if storeItem == nil or rows == nil then
        return nil, "no Store Options rows"
    end

    local newConfigurations, data = {}, {}
    for name, index in pairs(configurations or {}) do
        newConfigurations[name] = index
    end

    if values.capacityLiters ~= nil then
        if rows.capacity == nil then
            return nil, "no capacity row"
        end
        local factor = SoValueConfig.clampFactor(values.capacityLiters / rows.capacity.stockLiters, rows.capacity.stockLiters)
        newConfigurations[SoValueConfig.CAPACITY] = 1
        data[SoValueConfig.CAPACITY] = { [1] = { factor = factor } }
    end
    if values.cropTankLiters ~= nil then
        if rows.cropTank == nil then
            return nil, "no crop tank row"
        end
        newConfigurations[SoCropTank.NAME] = 1
        data[SoCropTank.NAME] = { [1] = { liters = (SoCropTank.clamp(values.cropTankLiters)) } }
    end
    if values.speedKmh ~= nil then
        if rows.speed == nil then
            return nil, "no working speed row"
        end
        newConfigurations[SoWorkSpeed.NAME] = 1
        data[SoWorkSpeed.NAME] = { [1] = { mode = "set", kmh = values.speedKmh } }
    end
    if values.widthId ~= nil then
        local index = rows.width ~= nil and indexOfSaveId(storeItem, SoWorkWidth.NAME, values.widthId) or nil
        if index == nil then
            return nil, "no working width " .. tostring(values.widthId)
        end
        newConfigurations[SoWorkWidth.NAME] = index
    end
    if values.usageId ~= nil then
        local index = rows.usage ~= nil and indexOfSaveId(storeItem, SoUsage.NAME, values.usageId) or nil
        if index == nil then
            return nil, "no usage " .. tostring(values.usageId)
        end
        newConfigurations[SoUsage.NAME] = index
    end
    return newConfigurations, data
end


-- -------------------------------------------------------------
-- What a spawned vehicle really has
-- -------------------------------------------------------------

-- Every number is taken from the vehicle's own working parts, so a choice that got
-- lost on the way shows up as the stock number. A field is nil when the machine has
-- no such part.
--   capacity, stockCapacity, fillLevel   liters, all cargo tanks together
--   cropTank                             liters; 0 = a spout-only harvester without one
--   sprayerFillLevel                     liters in the tank a sprayer or spreader works from
--   width, stockWidth                    m, the AI/GPS width (the number passes are planned with)
--   speedKmh, stockSpeedKmh
--   usageFactor                          measured: liters now / liters without us
function SoContractApi.read(vehicle)
    local result = {}

    local fillSpec = vehicle.spec_fillUnit
    if fillSpec ~= nil and fillSpec.fillUnits ~= nil then
        local item = SoValueConfig.getCapacityItem(vehicle.configFileName)
        local setup = vehicle.configurations ~= nil and vehicle.configurations["fillUnit"] or 1
        local byConfig = item ~= nil and item.soCargoUnitsByConfig or nil
        local cargo = byConfig ~= nil and (byConfig[setup] or byConfig[1]) or {}
        for index, unit in ipairs(fillSpec.fillUnits) do
            if cargo[index] and unit.capacity ~= nil and unit.capacity ~= math.huge then
                result.capacity = (result.capacity or 0) + unit.capacity
                result.stockCapacity = (result.stockCapacity or 0) + (unit.soStockCapacity or unit.capacity)
                result.fillLevel = (result.fillLevel or 0) + (unit.fillLevel or 0)
            end
        end
    end

    local tankItem = SoValueConfig.getConfigItem(vehicle.configFileName, SoCropTank.NAME)
    local cropUnit = tankItem ~= nil and fillSpec ~= nil and fillSpec.fillUnits ~= nil
        and fillSpec.fillUnits[tankItem.soCropUnit] or nil
    if cropUnit ~= nil and cropUnit.capacity ~= nil then
        local hasTank = cropUnit.capacity ~= math.huge
        result.cropTank = hasTank and cropUnit.capacity or 0
        if hasTank then
            result.fillLevel = cropUnit.fillLevel or 0
        end
    end

    local ai = vehicle.spec_aiImplement
    if vehicle.spec_workArea ~= nil and #(vehicle.spec_workArea.workAreas or {}) > 0 and ai ~= nil and ai.aiMarkerWidth ~= nil then
        result.width = ai.aiMarkerWidth
        result.stockWidth = vehicle.soWorkWidth ~= nil and vehicle.soWorkWidth.stockGps or ai.aiMarkerWidth
    end

    if vehicle.soStockSpeedLimit ~= nil then
        result.speedKmh = vehicle.speedLimit
        result.stockSpeedKmh = vehicle.soStockSpeedLimit
    end

    if vehicle.spec_sprayer ~= nil and vehicle.soUsageOriginal ~= nil then
        local spec = vehicle.spec_sprayer
        local unit = vehicle.getSprayerFillUnitIndex ~= nil and vehicle:getSprayerFillUnitIndex() or nil
        if unit ~= nil then
            result.sprayerFillLevel = vehicle:getFillUnitFillLevel(unit)
        end
        local fillType = spec.supportedSprayTypes ~= nil and spec.supportedSprayTypes[1] or nil
        if fillType ~= nil then
            local ok, before, now = pcall(function()
                return vehicle.soUsageOriginal(vehicle, fillType, 1000), vehicle:getSprayerUsage(fillType, 1000)
            end)
            if ok and before ~= nil and now ~= nil and before > 0 then
                result.usageFactor = now / before
            end
        end
    end
    return result
end


print(string.format("[StoreOptions] options for borrowed contract machines ready (version %d, with crop tank)", SoContractApi.VERSION))
