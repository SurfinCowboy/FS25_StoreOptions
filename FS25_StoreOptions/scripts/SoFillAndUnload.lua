-- =============================================================
-- SoFillAndUnload.lua  -  filling from pallets, and unloading into them
-- =============================================================
-- Two things Surfin found on 2026-11-08 with a 50,000 l fertilizer big bag:
--
-- 1. FILL SPEED (driving a machine up to a bag/IBC and pressing R).
--    The game asks for liters at the MACHINE's rate (FillUnit spec.fillTrigger
--    .litersPerSecond, FillUnit.lua:350, 688-692) and the bag caps that at ITS
--    rate (FillTrigger.fillLitersPerSecond, FillTrigger.lua:99-100). Both are
--    200 l/s by default, so a 50,000 l bag crawls. The slower one wins, so
--    BOTH are raised. Tested 2026-11-08 with a switch (0.9.5.0, since
--    removed): bag side alone and machine side alone were both still slow
--    (Surfin stopped early), both sides together moved 50,000 l. So it is
--    always both.
--    Bag side: the Unloading speed rule (Auto = the bag's capacity factor).
--    Machine side: an enlarged machine takes in faster by its own capacity
--    factor (all its fill triggers, diesel included). Both capped at
--    1,000,000 l/s; nothing ever goes below stock.
--
-- 2. UNLOADING INTO PALLETS (pressing I on a machine, FillUnit:unloadFillUnits,
--    FillUnit.lua:1352-1479). The game spawns the fill type's standard pallet
--    (fillType.palletFilename, :1283-1288) at stock size, so 50,000 l became
--    50 bags. Now (Surfin's wishes):
--      * it comes out as the SAME pallet it went in from (a big bag stays a
--        big bag, an IBC stays an IBC), remembered while filling, and
--      * the first pallet is sized to hold everything of that fill type, so
--        50,000 l comes out as one 50,000 l bag.
--    The remembered pallet lasts until the game is closed (not saved yet);
--    after a reload the game's standard pallet is used, still sized for the lot.
-- =============================================================

SoFillAndUnload = {}
SoFillAndUnload.TAG = "[StoreOptions]"


-- Called by StoreOptions:onLoad for every vehicle (after FillUnit and
-- FillTriggerVehicle have loaded theirs).
function SoFillAndUnload.prepareFillSpeed(vehicle, cargo)
    local fillUnits = vehicle.spec_fillUnit ~= nil and vehicle.spec_fillUnit.fillUnits or nil
    if fillUnits == nil then
        return
    end
    local cap = SoValueConfig.MAX_DISCHARGE_LPS

    -- Bag side: a vehicle others fill FROM (big bags, IBCs, water/milk trailers).
    local ftv = vehicle.spec_fillTriggerVehicle
    if ftv ~= nil and ftv.fillTrigger ~= nil and ftv.fillTrigger.fillLitersPerSecond ~= nil
        and cargo ~= nil and cargo[ftv.fillUnitIndex]
        and not SoValueConfig.vehicleHasOldRow(vehicle, SoValueConfig.OLD_UNLOADING_ROW) then
        local fillUnit = fillUnits[ftv.fillUnitIndex]
        local capacityFactor = 1
        if fillUnit ~= nil and fillUnit.soStockCapacity ~= nil and fillUnit.soStockCapacity > 0 then
            capacityFactor = fillUnit.capacity / fillUnit.soStockCapacity
        end
        local value = SoValueConfig.getDischargeValue(vehicle.configFileName, vehicle.configurations)
        local stock = ftv.fillTrigger.fillLitersPerSecond
        local scaled = math.max(stock, SoValueConfig.dischargeSpeed(stock, value, capacityFactor, cap))
        if scaled > stock + 0.001 then
            ftv.fillTrigger.fillLitersPerSecond = scaled
            vehicle.soFillSpeedNote = string.format("bag fill trigger %d -> %d l/s", math.floor(stock + 0.5), math.floor(scaled + 0.5))
        end
    end

    -- Machine side: a vehicle that fills itself from triggers (R key).
    local intake = vehicle.spec_fillUnit.fillTrigger
    if intake ~= nil and intake.litersPerSecond ~= nil and vehicle.soCapacityChanges ~= nil then
        -- the biggest tank factor (a seeder may size seed and fertilizer differently, 0.9.8.4)
        local factor = SoValueConfig.getMaxUnitFactor(vehicle.configurations, vehicle.configurationData)
        if factor > 1 then
            local stock = intake.litersPerSecond
            local scaled = math.min(stock * factor, math.max(cap, stock))
            intake.litersPerSecond = scaled
            local note = string.format("intake %d -> %d l/s", math.floor(stock + 0.5), math.floor(scaled + 0.5))
            vehicle.soFillSpeedNote = vehicle.soFillSpeedNote ~= nil and (vehicle.soFillSpeedNote .. ", " .. note) or note
        end
    end
end


-- -------------------------------------------------------------
-- Remembering which pallet a load came from
-- -------------------------------------------------------------

-- 0.9.9.5: the game's own answer - the vehicle carries the Pallet part
-- (Pallet.lua; big bags and sapling pallets are child types of "pallet",
-- dataS vehicleTypes.xml). The old test searched the type NAME for "pallet"
-- every frame, which also matched machines like the Dewulf pallet filler
-- (type palletFiller...), so a trailer filled from one could have unloaded
-- into a harvester.
local function isPalletLike(object)
    return object ~= nil and object.spec_pallet ~= nil
end


-- target took liters of fillType from source: remember source's XML.
function SoFillAndUnload.rememberSource(target, fillType, source)
    if target == nil or target.spec_fillUnit == nil or source == nil or source == target
        or fillType == nil or fillType == FillType.UNKNOWN or not isPalletLike(source) or source.configFileName == nil then
        return
    end
    target.soUnloadPallet = target.soUnloadPallet or {}
    target.soUnloadPallet[fillType] = source.configFileName
end


-- The pallet a machine should unload fillType into, or nil for the game's own.
function SoFillAndUnload.getRememberedPallet(vehicle, fillType)
    local filename = vehicle.soUnloadPallet ~= nil and vehicle.soUnloadPallet[fillType] or nil
    if filename ~= nil and g_storeManager:getItemByXMLFilename(filename) ~= nil then
        return filename
    end
    return nil
end


-- -------------------------------------------------------------
-- Sizing the pallet that unloading spawns
-- -------------------------------------------------------------

-- How many liters the unloading machine still has that will go into pallets
-- made from this store item.
local function litersBoundFor(source, storeItem)
    local total = 0
    for index, fillUnit in ipairs(source:getFillUnits()) do
        local level = source:getFillUnitFillLevel(index)
        if fillUnit.canBeUnloaded and level > 0 then
            local filename = source:getFillUnitUnloadPalletFilename(index)
            if filename ~= nil and g_storeManager:getItemByXMLFilename(filename) == storeItem then
                total = total + level
            end
        end
    end
    return total
end


-- While a machine unloads, the pallet it spawns gets a Custom capacity big
-- enough for everything of that fill type (whole stock pallets, rounded up).
function SoFillAndUnload.sizeUnloadPallet(data)
    local source = SoFillAndUnload.unloadingSource
    local storeItem = data.storeItem
    if source == nil or storeItem == nil or storeItem.configurations == nil then
        return
    end
    if SoValueConfig.hasOldRow(storeItem, SoValueConfig.OLD_CAPACITY_ROW) then
        return   -- 0.9.11.0: per pallet (the old capacity mod leaves pallets alone)
    end
    if SoSettings ~= nil and not SoSettings.isCapacityOn() then
        return   -- module Off in the settings: the game's stock pallets
    end
    local items = storeItem.configurations[SoValueConfig.CAPACITY]
    local item = items ~= nil and items[1] or nil
    if item == nil or item.soStockByConfig == nil then
        return
    end
    local configurations = data.configurations or {}
    if configurations[SoValueConfig.CAPACITY] ~= nil then
        return   -- someone already chose a size
    end
    local stock = item.soStockByConfig[configurations["fillUnit"] or 1] or item.soStockByConfig[1] or 0
    local liters = litersBoundFor(source, storeItem)
    if stock <= 0 or liters <= stock then
        return
    end
    -- Fill levels are floats: a "50,000 l" load can be 50,000.3 l, and a plain
    -- ceil would turn that into x51. Shave a hair (0.1 l) off before rounding up.
    local factor = math.min(math.ceil((liters - 0.1) / stock), SoValueConfig.maxFactor(stock))

    configurations[SoValueConfig.CAPACITY] = 1
    data.configurations = configurations
    data.boughtConfigurations = data.boughtConfigurations or {}
    data.boughtConfigurations[SoValueConfig.CAPACITY] = { [1] = true }
    data.configurationData = data.configurationData or {}
    data.configurationData[SoValueConfig.CAPACITY] = { [1] = { factor = factor } }
    print(string.format("%s unloading %s: %s into one %s (x%d)", SoFillAndUnload.TAG, tostring(source:getFullName()),
        g_i18n:formatVolume(liters, 0), tostring(storeItem.name), factor))
end


-- 0.9.9.5: is the noted machine really still unloading? The game raises
-- onFillUnitUnloaded (which clears our note) only when a pallet loads OK or
-- finds no space (FillUnit.lua:1440-1458); any other result left the note set,
-- and a later pallet of the same kind spawned anywhere could have been sized
-- from it. So the note only counts while the game's own "unloading" flag is up
-- (spec.unloadingFillUnitsRunning, :1357-1360) and for at most a minute.
SoFillAndUnload.MAX_UNLOAD_MS = 60000

function SoFillAndUnload.isStillUnloading()
    local source = SoFillAndUnload.unloadingSource
    if source == nil or source.isDeleted or source.spec_fillUnit == nil
        or not source.spec_fillUnit.unloadingFillUnitsRunning then
        return false
    end
    local since = SoFillAndUnload.unloadingSince
    return since == nil or g_time == nil or g_time - since < SoFillAndUnload.MAX_UNLOAD_MS
end


-- -------------------------------------------------------------
-- Hooks. Installed from DriveTuneMain just before the game copies class
-- functions into vehicle types (TypeManager:finalizeTypes, :264-291).
-- -------------------------------------------------------------
function SoFillAndUnload.install()
    if SoFillAndUnload.installed then
        return
    end
    SoFillAndUnload.installed = true

    -- Filling through a trigger (R key). The fill type is read BEFORE the
    -- game's step, because a step that empties the bag resets its fill type.
    if FillTrigger ~= nil and FillTrigger.fillVehicle ~= nil then
        local baseFillVehicle = FillTrigger.fillVehicle
        FillTrigger.fillVehicle = function(self, vehicle, delta, dt)
            local fillType = self.sourceObject ~= nil and self:getCurrentFillType() or nil
            local applied = baseFillVehicle(self, vehicle, delta, dt)
            if applied ~= nil and applied > 0 and self.sourceObject ~= nil then
                SoFillAndUnload.rememberSource(vehicle, fillType, self.sourceObject)
            end
            return applied
        end
    end

    -- Pouring into a machine (bag hanging over it, pallet tipped into it).
    if Dischargeable ~= nil and Dischargeable.dischargeToObject ~= nil then
        local baseDischargeToObject = Dischargeable.dischargeToObject
        Dischargeable.dischargeToObject = function(self, dischargeNode, emptyLiters, object, targetFillUnitIndex)
            local fillType = self:getDischargeFillType(dischargeNode)
            local discharged = baseDischargeToObject(self, dischargeNode, emptyLiters, object, targetFillUnitIndex)
            if discharged ~= nil and discharged ~= 0 then
                SoFillAndUnload.rememberSource(object, fillType, self)
            end
            return discharged
        end
    end

    -- Unloading into pallets (I key): note who is unloading until the game
    -- says it is done (onFillUnitUnloaded, raised at :1455 and :1473).
    if FillUnit ~= nil and FillUnit.unloadFillUnits ~= nil then
        local baseUnloadFillUnits = FillUnit.unloadFillUnits
        FillUnit.unloadFillUnits = function(self, ignoreWarning)
            if self.isServer then
                SoFillAndUnload.unloadingSource = self
                SoFillAndUnload.unloadingSince = g_time
            end
            return baseUnloadFillUnits(self, ignoreWarning)
        end
    end

    if VehicleLoadingData ~= nil and VehicleLoadingData.load ~= nil then
        local baseLoad = VehicleLoadingData.load
        VehicleLoadingData.load = function(self, ...)
            if SoFillAndUnload.unloadingSource ~= nil and not SoFillAndUnload.isStillUnloading() then
                SoFillAndUnload.unloadingSource = nil   -- 0.9.9.5: a stale note, see isStillUnloading
            end
            if SoFillAndUnload.unloadingSource ~= nil then
                local ok, err = pcall(SoFillAndUnload.sizeUnloadPallet, self)
                if not ok and not SoFillAndUnload.loggedSizeError then
                    SoFillAndUnload.loggedSizeError = true
                    Logging.error("%s could not size the unloaded pallet: %s", SoFillAndUnload.TAG, tostring(err))
                end
            end
            return baseLoad(self, ...)
        end
    end

    print(string.format("%s fill/unload hooks installed", SoFillAndUnload.TAG))
end
