-- =============================================================
-- StoreOptions.lua  -  the vehicle side of the StoreOptions rows
-- =============================================================
-- Added to every vehicle type that has FillUnit (DriveTuneMain.lua), after
-- FillUnit itself, so it can wrap the functions of FillUnit, Dischargeable and
-- Trailer. A vehicle type without one of those simply skips that wrap
-- (SpecializationUtil.registerOverwrittenFunction, lines 116-119).
--
-- CAPACITY (0.8.9.0): the Custom capacity row stores a factor per vehicle
-- (SoValueConfig.lua). We apply it at the moment the game reads each tank's
-- size out of the XML: FillUnit:loadFillUnitFromXML (FillUnit.lua:1772-1777),
-- called from FillUnit:onLoad for every fill unit (line 361, numbered from 1).
-- Because that is the very first moment the size exists, everything the game
-- builds afterwards uses the new size:
--   * the cargo heap, built once with the capacity (FillVolume.lua:171-176) -
--     this is why the heap no longer looks full at the stock amount,
--   * saved cargo, put back later in FillUnit:onPostLoad without being cut off.
-- The vehicle's chosen rows and our typed value are attached before any part
-- of the vehicle loads (ConfigurationUtil onPreLoad event, Vehicle.lua:673).
--
-- UNLOADING SPEED (0.9.1.0): same idea, at the moment the game reads each
-- discharge point (Dischargeable:loadDischargeNode, Dischargeable.lua:722-749).
-- New speed = stock speed x factor, where Auto's factor is the tank's
-- capacity factor (a full load then takes the stock time). Changing the speed
-- itself, not a factor applied later, also speeds up tipping onto the ground:
-- the ground buffer is sized from it (Dischargeable.lua:1023).
--
-- INSTANT TIP SIDE (0.9.1.0): a "Back (instant)" tip side on tipping trailers,
-- the idea from the Colossus pack's Titan trailer (Surfin asked how they do it;
-- read from its XML: a 5th tip side reusing the back animation at 4x speed,
-- pointing at an extra 10,000,000 l/s discharge node in their own model). We
-- can't add model nodes to other trailers, so ours reuses the back discharge
-- point and lets everything out at once while the instant side is chosen.
-- =============================================================

StoreOptions = {}
StoreOptions.TAG = "[StoreOptions]"

-- The instant side's tipping animation runs this much faster (Colossus: 4.0).
StoreOptions.INSTANT_SPEED_SCALE = 4
-- Tip side numbers travel over the network in 3 bits (Trailer.TIP_SIDE_NUM_BITS,
-- gameSource2 Trailer.lua:9), so 7 is the most a trailer can have.
StoreOptions.MAX_TIP_SIDES = 7
-- The XML name of the side we copy (Trailer:loadTipSide reads it raw).
StoreOptions.BACK_TIP_SIDE_NAME = "$l10n_info_tipSideBack"


-- 0.9.7.0: not only vehicles with tanks - implements with a working speed
-- (plows, cultivators, mowers) get it too (DriveTuneMain.lua decides which
-- types). Every wrap below skips a type that lacks the function it wraps.
function StoreOptions.prerequisitesPresent(specializations)
    return true
end


function StoreOptions.registerOverwrittenFunctions(vehicleType)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "loadFillUnitFromXML", StoreOptions.loadFillUnitFromXML)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "loadDischargeNode", StoreOptions.loadDischargeNode)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getDischargeNodeEmptyFactor", StoreOptions.getDischargeNodeEmptyFactor)
    -- I key: unload into the pallet the load came from (SoFillAndUnload.lua).
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getFillUnitUnloadPalletFilename", StoreOptions.getFillUnitUnloadPalletFilename)
    -- 0.9.6.0: the instant tip side can't be picked while the module is Off,
    -- and enlarged tanks weigh what the Cargo weight setting says.
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getIsTipSideAvailable", StoreOptions.getIsTipSideAvailable)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getAdditionalComponentMass", StoreOptions.getAdditionalComponentMass)
    -- 0.9.13.2: tank sizes a mode switch sets (Nexat Seedhopper, "Mode-switch sizes" below).
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "setFillUnitCapacity", StoreOptions.setFillUnitCapacity)
end


-- Is the Capacity & unloading module switched on (SoSettings.lua)?
local function isModuleOn()
    return SoSettings == nil or SoSettings.isCapacityOn()
end
StoreOptions.isModuleOn = isModuleOn


function StoreOptions.registerEventListeners(vehicleType)
    SpecializationUtil.registerEventListener(vehicleType, "onLoad", StoreOptions)
    SpecializationUtil.registerEventListener(vehicleType, "onPostLoad", StoreOptions)
    SpecializationUtil.registerEventListener(vehicleType, "onFillUnitUnloaded", StoreOptions)
    -- 0.9.8.7: a one-time working-width measurement; removed in onPostLoad from
    -- every vehicle that has no widened tool, the way Foldable drops listeners
    -- it doesn't need (Foldable.lua:383-395).
    SpecializationUtil.registerEventListener(vehicleType, "onUpdateTick", StoreOptions)
    -- 0.9.14.2: the paid record to joined players (SoSettings.writePaidToStream)
    SpecializationUtil.registerEventListener(vehicleType, "onWriteStream", StoreOptions)
    SpecializationUtil.registerEventListener(vehicleType, "onReadStream", StoreOptions)
end


-- Vehicles with an engine send their paid record in DriveTune's stream; this
-- part sends it only for the rest (trailers, implements), so each vehicle
-- sends it once. The test is the vehicle's type, the same on every PC.
local function sendsPaidRecord(vehicle)
    return DriveTuneConfig == nil or DriveTuneConfig.SPEC_TABLE_NAME == nil or vehicle[DriveTuneConfig.SPEC_TABLE_NAME] == nil
end


-- True when the vehicle also has our engine part (DriveTune), which then owns
-- its Ballast row.
local function hasDriveTune(vehicle)
    return not sendsPaidRecord(vehicle)
end


function StoreOptions:onWriteStream(streamId, connection)
    if sendsPaidRecord(self) then
        SoSettings.writePaidToStream(self, streamId)
    end
end


function StoreOptions:onReadStream(streamId, connection)
    if sendsPaidRecord(self) then
        SoSettings.readPaidFromStream(self, streamId)
    end
end


-- (Not removed from inside here: the game is walking this event's listener
-- list right now, and removing one would make the next skip a tick.)
function StoreOptions:onUpdateTick(dt, isActiveForInput, isActiveForInputIgnoreSelection, isSelected)
    local state = self.soWorkWidth
    if state ~= nil and state.checkLive and SoWorkWidth ~= nil then
        local ok = pcall(SoWorkWidth.checkLive, self)
        if not ok then
            state.checkLive = false
        end
    end
    if self.soModeWatch ~= nil then
        pcall(StoreOptions.resendLevels, self, dt)   -- 0.9.15.15, multiplayer only
    end
    -- 0.9.13.2: tanks a mode switch may resize (Nexat Seedhopper)
    if self.soModeWatch ~= nil and not self.soModeWatch.stopped then
        local ok = pcall(StoreOptions.checkModeSizes, self)
        if not ok then
            self.soModeWatch.stopped = true
        end
    end
    -- 0.9.15.0: the weight guard of hang-on weights (engine vehicles run it
    -- from DriveTune:onUpdate)
    if self.soWeightTick and SoWeight ~= nil and self.soWeightState ~= nil then
        local ok = pcall(SoWeight.tick, self, dt)
        if not ok then
            self.soWeightTick = false
        end
    end
end


-- The pallet a machine unloads into: the one this load came from, if known.
function StoreOptions.getFillUnitUnloadPalletFilename(self, superFunc, fillUnitIndex)
    if SoFillAndUnload ~= nil and isModuleOn() then
        local fillType = self:getFillUnitFillType(fillUnitIndex)
        local remembered = SoFillAndUnload.getRememberedPallet(self, fillType)
        if remembered ~= nil then
            return remembered
        end
    end
    return superFunc(self, fillUnitIndex)
end


-- The game is done unloading this machine (FillUnit.lua:1455, 1473).
function StoreOptions:onFillUnitUnloaded(...)
    if SoFillAndUnload ~= nil and SoFillAndUnload.unloadingSource == self then
        SoFillAndUnload.unloadingSource = nil
    end
end


-- Runs `func`; a failure is logged once per kind and never stops the vehicle loading.
local loggedErrors = {}
local function safely(what, func, ...)
    local ok, err = pcall(func, ...)
    if not ok and not loggedErrors[what] then
        loggedErrors[what] = true
        Logging.error("%s could not apply %s: %s", StoreOptions.TAG, what, tostring(err))
    end
end


-- The set of cargo fill unit numbers of this vehicle's chosen fill unit
-- configuration (the same rule the shop rows use), or nil.
local function cargoUnitsOf(vehicle)
    local item = SoValueConfig.getCapacityItem(vehicle.configFileName)
    if item == nil or item.soCargoUnitsByConfig == nil then
        return nil
    end
    local fillUnitConfigId = vehicle.configurations ~= nil and vehicle.configurations["fillUnit"] or 1
    return item.soCargoUnitsByConfig[fillUnitConfigId] or item.soCargoUnitsByConfig[1]
end


-- True when fill unit `index` is a harvester's hidden crop tank that the
-- capacity row may size (0.9.11.2, DLC sugarcane harvesters).
local function isHiddenCropUnit(vehicle, index)
    local item = SoValueConfig.getCapacityItem(vehicle.configFileName)
    if item == nil or item.soHiddenCropByConfig == nil then
        return false
    end
    local fillUnitConfigId = vehicle.configurations ~= nil and vehicle.configurations["fillUnit"] or 1
    local hidden = item.soHiddenCropByConfig[fillUnitConfigId] or item.soHiddenCropByConfig[1]
    return hidden ~= nil and hidden[index] == true
end


-- -------------------------------------------------------------
-- Capacity
-- -------------------------------------------------------------

-- Wraps FillUnit:loadFillUnitFromXML: the game reads the tank first, then we
-- resize it if this tank is cargo and the vehicle has a typed value.
function StoreOptions.loadFillUnitFromXML(self, superFunc, xmlFile, key, entry, index)
    if not superFunc(self, xmlFile, key, entry, index) then
        return false
    end
    safely("Custom capacity", StoreOptions.applyCapacity, self, entry, index)
    if SoCropTank ~= nil then
        safely("Crop tank", SoCropTank.apply, self, entry, index)   -- 0.9.9.4, spout-only harvesters
    end
    return true
end


-- The factor Custom capacity puts on tank `index` of this vehicle, or nil when
-- it leaves the tank alone (stock choice, module Off, the old capacity mod's
-- row on this vehicle, not a cargo tank). Shared by the load (applyCapacity)
-- and the mode-switch sizes (0.9.13.2), so both follow the same rules.
local function capacityFactorOf(vehicle, index)
    -- this tank's own size (a seeder's seed / fertilizer rows, 0.9.8.4), else the vehicle's factor
    -- (a forage wagon's additive tank: only its own size, 0.9.15.19)
    local item = SoValueConfig.getCapacityItem(vehicle.configFileName)
    local factor = SoValueConfig.getTankFactor(item, vehicle.configurations, vehicle.configurationData, index)
    if math.abs(factor - 1) < 0.0001 or not isModuleOn() then
        return nil
    end
    -- 0.9.11.0: only where the old capacity mod's own row is on this vehicle
    if SoValueConfig.vehicleHasOldRow(vehicle, SoValueConfig.OLD_CAPACITY_ROW) then
        return nil
    end
    if item ~= nil and item.soOwnTank ~= nil and item.soOwnTank.unit == index then
        return factor   -- not in the cargo set on purpose (SoValueConfig.readWagonAdditive)
    end
    local cargo = cargoUnitsOf(vehicle)
    if cargo == nil or not cargo[index] then
        return nil
    end
    return factor
end


function StoreOptions.applyCapacity(vehicle, entry, index)
    local factor = capacityFactorOf(vehicle, index)
    if factor == nil then
        return
    end

    local stock = entry.capacity
    if stock == nil or stock <= 0 or stock == math.huge then
        return
    end

    local newCapacity = stock * factor
    entry.soStockCapacity = stock          -- our own record of the stock size (unloading uses it)
    entry.soAppliedCapacity = newCapacity  -- the size we set (0.9.13.2: the mode-switch check compares to it)
    entry.capacity = newCapacity
    -- 0.9.14.2 (plan F10): the game sends a fill level to other players as a
    -- percent in 16 bits (FillUnit.lua 1.25.1.0 :542-547), chosen from the
    -- STOCK size (:1422-1428): a 1,000,000 l tank shows in ~15 l steps on their
    -- PC. Past 65,535 l send the liters themselves (32-bit float), the game's
    -- own option (its straw blower sets it the same way, StrawBlower.lua :53).
    -- The sender marks which format follows (:539), so the receiving PC reads
    -- either.
    if newCapacity > 65535 then
        entry.synchronizeFullFillLevel = true
    end
    -- Buckets and shovels put their size back to defaultCapacity after a
    -- scoop (Shovel.lua:318-334), so that has to move too.
    entry.defaultCapacity = newCapacity
    -- The "trailer fill limit" game setting stops filling at the vehicle's
    -- weight limit unless the tank ignores it (FillUnit.lua:1511-1530, 1888).
    entry.ignoreFillLimit = true
    -- A hidden crop tank (0.9.11.2, DLC sugarcane harvesters): the XML hides it
    -- because at 1,200 l it is only the cane passing through. Once it is a real
    -- tank, show it (the same FillUnit fields SoCropTank sets, FillUnit.lua
    -- :1903-1904); onPostLoad then makes a full tank switch the machine off.
    if isHiddenCropUnit(vehicle, index) then
        entry.showOnHud = true
        entry.showOnInfoHud = true
        vehicle.soHiddenCropEnlarged = true
    end
    -- Folding (0.9.9.6): a tank may say how many liters it can hold and still
    -- fold (#allowFoldingThreshold, liters, FillUnit.lua:1780, checked at
    -- :2592 and :1744). The VarioMaster's 450 l additive tank says 450 - "fold
    -- even when full". Keep that meaning at the new size, or a 5,000 l tank
    -- with more than 450 l in it could never fold. A smaller threshold ("only
    -- when nearly empty") stays as it is.
    if entry.allowFoldingThreshold ~= nil and entry.allowFoldingThreshold >= stock then
        entry.allowFoldingThreshold = newCapacity
    end
    -- Sold full (0.9.4.0): a new purchase is filled with #startFillLevel
    -- (FillUnit.lua:455-466), read just before us (:1867-1873). Scale it too,
    -- so a bag set to 35,000 l arrives with 35,000 l; the shop charged for it
    -- (SoValueConfig.contentsExtra). Vehicles loaded from a save keep their
    -- saved fill instead (:426-454), so this only affects new ones.
    if entry.startFillLevel ~= nil then
        entry.startFillLevel = math.min(entry.startFillLevel * factor, newCapacity)
    end
    -- Weight (0.9.6.0): an ENLARGED tank's cargo weighs what the Cargo weight
    -- setting says (StoreOptions.getAdditionalComponentMass); 0.8.9.0-0.9.5.1
    -- switched its weight off here with updateMass = false, which is now the
    -- setting's "None". A shrunk tank keeps its real weight.
    if factor > 1 then
        vehicle.soHasEnlargedTank = true
    end

    vehicle.soCapacityChanges = vehicle.soCapacityChanges or {}
    table.insert(vehicle.soCapacityChanges, string.format("unit %d %s -> %s l", index,
        tostring(math.floor(stock + 0.5)), tostring(math.floor(newCapacity + 0.5))))
end


-- -------------------------------------------------------------
-- Mode-switch sizes (0.9.13.2, Surfin's Nexat Seedhopper)
-- -------------------------------------------------------------
-- The Seedhopper's XML lists modes with their own tank sizes (Tempo 2,500 /
-- 18,000 l, Inspire 4,500 / 13,500 l). The DLC's script - not base game, not
-- read - sets the tanks to the chosen mode's STOCK size after load, which wiped
-- our size (Surfin's x1.95 hopper unloaded exactly 4,500 l of seeds, 2026-11-16).
-- When a tank gets exactly one of the sizes its own XML lists, we take it as the
-- new stock and make it stock x choice. Nothing else is touched: the base game
-- also sets tank sizes for bales (Baler.lua:665, :1517), after a shovel scoop
-- (Shovel.lua:249, :327), on straw blowers (StrawBlower.lua:146-283) and
-- consumables (Consumable.lua:227) - those items list no mode sizes.

local function modeStocksOf(vehicle)
    local item = SoValueConfig.getCapacityItem(vehicle.configFileName)
    return item ~= nil and item.soModeStocks or nil
end


-- The tank is now `stock` liters per its mode: our size becomes stock x factor.
local function takeModeStock(vehicle, entry, index, stock, factor, how)
    local newCapacity = stock * factor
    local before = entry.soAppliedCapacity
    entry.soStockCapacity = stock
    entry.soAppliedCapacity = newCapacity
    entry.defaultCapacity = newCapacity
    if before == nil or math.abs(before - newCapacity) >= 0.5 then
        print(string.format("%s %s: mode switch (%s): unit %d stock %d -> %d l (%s)", StoreOptions.TAG, vehicle:getFullName(),
            how, index, math.floor(stock + 0.5), math.floor(newCapacity + 0.5), SoValueConfig.formatFactor(factor)))
    end
    return newCapacity
end


-- While testing (trim before 1.0, PLAN_0.9.13.2.md B5): every size set on a
-- watched tank, once per new value, so the log shows which way the DLC works.
local function noteSizeCall(vehicle, index, capacity, result)
    vehicle.soModeCallSeen = vehicle.soModeCallSeen or {}
    local key = string.format("%d:%s", index, tostring(capacity))
    if vehicle.soModeCallSeen[key] then
        return
    end
    vehicle.soModeCallSeen[key] = true
    print(string.format("%s %s: tank size set by a script: unit %d -> %s l (%s)", StoreOptions.TAG, vehicle:getFullName(),
        index, tostring(capacity), result))
end


-- `capacity` is one of this tank's mode sizes and the tank has a Custom capacity
-- choice: our size for it, else nil. Also keeps the stock size and the size we
-- set up to date (unloading speed reads them).
local function scaleModeSize(vehicle, fillUnitIndex, capacity, how)
    local stocks = modeStocksOf(vehicle)
    local spec = vehicle.spec_fillUnit
    local entry = spec ~= nil and spec.fillUnits ~= nil and spec.fillUnits[fillUnitIndex] or nil
    if stocks == nil or entry == nil or not SoValueConfig.isModeStock(stocks[fillUnitIndex], capacity) then
        noteSizeCall(vehicle, fillUnitIndex, capacity, "passed on, not a mode size here")
        return nil
    end
    local factor = capacityFactorOf(vehicle, fillUnitIndex)
    if factor == nil then
        noteSizeCall(vehicle, fillUnitIndex, capacity, "passed on, no Custom capacity choice")
        return nil
    end
    local newCapacity = takeModeStock(vehicle, entry, fillUnitIndex, capacity, factor, how)
    noteSizeCall(vehicle, fillUnitIndex, capacity, string.format("made %d l", math.floor(newCapacity + 0.5)))
    return newCapacity
end


-- Wraps FillUnit:setFillUnitCapacity (FillUnit.lua 1.26 :860-866), which sets
-- the size and sends SetFillUnitCapacityEvent. The DLC's script calls it on
-- EVERY PC, so every PC scales its own call (0.9.15.15; before that only the
-- server did, and a joined player saw the stock tank: 4,500 l instead of 13,500).
-- What travels: a player's PC sends the stock size, the server sends the
-- finished one. Never told apart by the number itself: 2,500 l x 1.8 = 4,500 l
-- is the other mode's stock size (StoreOptions.runCapacityEvent below).
function StoreOptions.setFillUnitCapacity(self, superFunc, fillUnitIndex, capacity, noEventSend)
    if not self.soSettingOwnSize and modeStocksOf(self) ~= nil then
        local ok, scaled = pcall(scaleModeSize, self, fillUnitIndex, capacity, "set")
        if ok and scaled ~= nil then
            if not self.isServer then
                local hasChanged = self.spec_fillUnit.fillUnits[fillUnitIndex].capacity ~= scaled
                superFunc(self, fillUnitIndex, scaled, true)
                if hasChanged then
                    SetFillUnitCapacityEvent.sendEvent(self, fillUnitIndex, capacity, noEventSend)
                end
                return
            end
            capacity = scaled
        end
    end
    return superFunc(self, fillUnitIndex, capacity, noEventSend)
end


-- Wraps SetFillUnitCapacityEvent:run (1.26 :26-33), which sets the size that
-- arrived and, on the server, passes the same number on to the other players.
function StoreOptions.runCapacityEvent(event, superFunc, connection)
    local vehicle = event.vehicle
    if vehicle == nil or not vehicle:getIsSynchronized() or modeStocksOf(vehicle) == nil then
        return superFunc(event, connection)
    end
    if connection:getIsServer() then
        -- From the server: already our size. Only note which mode it belongs to.
        pcall(function()
            local entry = vehicle.spec_fillUnit.fillUnits[event.fillUnitIndex]
            local factor = capacityFactorOf(vehicle, event.fillUnitIndex)
            if entry ~= nil and factor ~= nil
                and SoValueConfig.isModeStock(modeStocksOf(vehicle)[event.fillUnitIndex], event.capacity / factor) then
                takeModeStock(vehicle, entry, event.fillUnitIndex, event.capacity / factor, factor, "from the server")
            end
        end)
    else
        -- From a player's PC: the stock size. Finish it here, so the other
        -- players are sent the finished one.
        local ok, scaled = pcall(scaleModeSize, vehicle, event.fillUnitIndex, event.capacity, "from a player")
        if ok and scaled ~= nil then
            event.capacity = scaled
        end
    end
    vehicle.soSettingOwnSize = true
    local ok, err = pcall(superFunc, event, connection)
    vehicle.soSettingOwnSize = nil
    if not ok then
        error(err, 0)
    end
end

if SetFillUnitCapacityEvent ~= nil and SetFillUnitCapacityEvent.run ~= nil then
    SetFillUnitCapacityEvent.run = Utils.overwrittenFunction(SetFillUnitCapacityEvent.run, StoreOptions.runCapacityEvent)
end


-- A joining player's PC gets the fill level while its tank still has the size
-- of the XML's mode, and cuts the level to that (FillUnit.lua 1.26 :478, :1176):
-- 13,500 l of seeds became 7,500. The game sends it again only once the level
-- changes. So the server sends a watched tank's levels again every 10 seconds
-- (the game's own update, a few bytes; only items with mode sizes).
StoreOptions.LEVEL_RESEND_MS = 10000
local function resendLevels(vehicle, dt)
    if not vehicle.isServer or g_currentMission == nil or g_currentMission.missionDynamicInfo == nil
        or not g_currentMission.missionDynamicInfo.isMultiplayer then
        return
    end
    vehicle.soLevelTimer = (vehicle.soLevelTimer or 0) + dt
    if vehicle.soLevelTimer >= StoreOptions.LEVEL_RESEND_MS then
        vehicle.soLevelTimer = 0
        vehicle:raiseDirtyFlags(vehicle.spec_fillUnit.dirtyFlag)
    end
end
StoreOptions.resendLevels = resendLevels


-- Safety net (PLAN B4): a script that writes fillUnit.capacity directly never
-- calls the function above. Checked once after load and then on every tick,
-- on watched vehicles only. Gives up (and says so once) if something keeps
-- rewriting the size, so we never fight another script every tick.
StoreOptions.MODE_FIGHT_LIMIT = 3          -- rescales of ONE tank ...
StoreOptions.MODE_FIGHT_WINDOW = 5000      -- ... within this many ms
function StoreOptions.checkModeSizes(vehicle)
    local state = vehicle.soModeWatch
    if state == nil or state.stopped then
        return
    end
    local stocks = modeStocksOf(vehicle)
    local spec = vehicle.spec_fillUnit
    if stocks == nil or spec == nil or spec.fillUnits == nil then
        return
    end
    for index, set in pairs(stocks) do
        local entry = spec.fillUnits[index]
        if entry ~= nil and entry.capacity ~= nil
            and (entry.soAppliedCapacity == nil or math.abs(entry.capacity - entry.soAppliedCapacity) >= 0.5)
            and SoValueConfig.isModeStock(set, entry.capacity) then
            local factor = capacityFactorOf(vehicle, index)
            if factor ~= nil then
                -- counted per TANK: one mode switch resizes both of the
                -- hopper's tanks, and two quick switches (the DLC's default
                -- mode at load, then the detected tool's) are normal
                local now = g_time or 0
                state.tanks = state.tanks or {}
                local tank = state.tanks[index]
                if tank == nil or now - tank.windowStart > StoreOptions.MODE_FIGHT_WINDOW then
                    tank = { windowStart = now, count = 0 }
                    state.tanks[index] = tank
                end
                tank.count = tank.count + 1
                if tank.count > StoreOptions.MODE_FIGHT_LIMIT then
                    state.stopped = true
                    print(string.format("%s %s: tank sizes keep being reset by another script - left alone from now on",
                        StoreOptions.TAG, vehicle:getFullName()))
                    return
                end
                local newCapacity = takeModeStock(vehicle, entry, index, entry.capacity, factor, "found")
                -- through the game's own function so a multiplayer client hears of it;
                -- our wrap must not take this size for a mode size again
                vehicle.soSettingOwnSize = true
                local ok = pcall(vehicle.setFillUnitCapacity, vehicle, index, newCapacity)
                vehicle.soSettingOwnSize = nil
                if not ok then
                    entry.capacity = newCapacity
                end
            end
        end
    end
end


-- -------------------------------------------------------------
-- Unloading speed
-- -------------------------------------------------------------

-- Wraps Dischargeable:loadDischargeNode: the game reads the discharge point
-- (its emptySpeed in liters per millisecond, Dischargeable.lua:749), then we
-- set the speed the Unloading speed row asks for.
function StoreOptions.loadDischargeNode(self, superFunc, xmlFile, key, entry)
    if not superFunc(self, xmlFile, key, entry) then
        return false
    end
    safely("Unloading speed", StoreOptions.applyDischarge, self, xmlFile, key, entry)
    return true
end


function StoreOptions.applyDischarge(vehicle, xmlFile, key, entry)
    if entry.fillUnitIndex == nil or entry.emptySpeed == nil then
        return
    end
    local cargo = cargoUnitsOf(vehicle)
    if cargo == nil or not cargo[entry.fillUnitIndex] then
        return
    end
    local fillUnit = vehicle.spec_fillUnit ~= nil and vehicle.spec_fillUnit.fillUnits ~= nil
        and vehicle.spec_fillUnit.fillUnits[entry.fillUnitIndex] or nil
    if fillUnit == nil then
        return
    end

    -- The tank's stock size and how much we enlarged it (1 if we didn't).
    local stockCapacity = fillUnit.soStockCapacity or fillUnit.capacity
    local capacityFactor = 1
    if fillUnit.soStockCapacity ~= nil and fillUnit.soStockCapacity > 0 then
        capacityFactor = fillUnit.capacity / fillUnit.soStockCapacity
    end

    local value = SoValueConfig.getDischargeValue(vehicle.configFileName, vehicle.configurations)
    if value == SoValueConfig.AUTO and math.abs(capacityFactor - 1) < 0.0001 then
        return   -- Auto on a stock-size tank: stock speed, nothing to do
    end
    if not isModuleOn() then
        return
    end
    if SoValueConfig.vehicleHasOldRow(vehicle, SoValueConfig.OLD_UNLOADING_ROW) then
        return   -- 0.9.11.0: the old unloading mod's row is on this vehicle
    end

    -- Stock speed in the game's own unit (liters per millisecond): the XML's
    -- emptySpeed, or with none the STOCK tank per second (the game's default
    -- used our enlarged size, which Auto would otherwise count twice).
    local platformFactor = Platform.gameplay.dischargeSpeedFactor or 1
    local xmlSpeed = xmlFile:getValue(key .. "#emptySpeed")
    local stockSpeed = (xmlSpeed or stockCapacity) / 1000 * platformFactor
    if stockSpeed <= 0 then
        return
    end

    local newSpeed = SoValueConfig.dischargeSpeed(stockSpeed, value, capacityFactor, SoValueConfig.MAX_DISCHARGE_LPS / 1000)
    entry.soStockEmptySpeed = stockSpeed
    if math.abs(newSpeed - entry.emptySpeed) < 0.0000001 then
        return
    end
    entry.emptySpeed = newSpeed

    vehicle.soDischargeChanges = vehicle.soDischargeChanges or {}
    table.insert(vehicle.soDischargeChanges, string.format("%s %s -> %s l/s",
        tostring(getName(entry.node)), tostring(math.floor(stockSpeed * 1000 + 0.5)), tostring(math.floor(newSpeed * 1000 + 0.5))))
    vehicle.soDischargeLabel = value == SoValueConfig.AUTO
        and string.format("auto (%s)", SoValueConfig.formatFactor(capacityFactor))
        or SoValueConfig.formatDischargeValue(value)
end


-- -------------------------------------------------------------
-- Instant tip side
-- -------------------------------------------------------------

-- Our onLoad runs after Trailer's (we are added after it), and before
-- Trailer:onPostLoad restores the saved tip side, so a trailer saved on the
-- instant side comes back on it.
function StoreOptions:onLoad(savegame)
    if self.spec_trailer ~= nil then
        safely("the instant tip side", StoreOptions.addInstantTipSide, self)
    end
    -- R-key fill speeds, bag side and machine side (SoFillAndUnload.lua).
    -- (The instant tip side above is added either way; while the module is Off
    -- it just can't be picked, so switching On works without a reload.)
    if SoFillAndUnload ~= nil and isModuleOn() then
        safely("fill speed", SoFillAndUnload.prepareFillSpeed, self, cargoUnitsOf(self))
    end
    -- A baler's bunker (0.9.9.6): Baler:onLoad (before us) has read its
    -- overloading time; keep the stock flow into the bale chamber.
    if self.spec_baler ~= nil and isModuleOn() then
        safely("the bunker overloading", StoreOptions.keepBunkerFlow, self)
    end
    -- Stationary balers take every crop that has a bale in their sizes
    -- (0.9.9.8, SoBalerCrops.lua). Baler:onLoad has read the bale sizes.
    -- Always on: not tied to any settings switch (Surfin, 2026-11-14).
    if SoBalerCrops ~= nil and self.spec_baler ~= nil then
        safely("the baler crops", SoBalerCrops.apply, self)
    end
    -- Working width (0.9.8.1, set once): the work-area nodes and AI markers
    -- are moved right after WorkArea:onLoad built the areas (we come after it
    -- in the vehicle type), before Foldable applies the saved fold state.
    if SoWorkWidth ~= nil then
        safely("Working width", SoWorkWidth.prepare, self)
    end
    -- Usage (0.9.11.0, SoUsage.lua): sprayers and seeders. Sowing and spraying
    -- have read their XML by now (they come before us in the type).
    if SoUsage ~= nil and (self.spec_sprayer ~= nil or self.spec_sowingMachine ~= nil) then
        safely("Usage", SoUsage.prepare, self)
    end
end


-- The bunker empties into the bale chamber at "bunker capacity / overloading
-- time" liters per ms (Baler.lua:1326-1327), so a bigger bunker would pour
-- faster - and whatever the chamber can't take on the last frame of a bale is
-- lost (:1330 takes delta out of the bunker, :1371 adds only what fits).
-- Stretching the time by the same factor keeps the stock flow
-- (VarioMaster: 20,000 l / 55 s = about 364 l/s, whatever the bunker size).
function StoreOptions.keepBunkerFlow(vehicle)
    local buffer = vehicle.spec_baler.buffer
    if buffer == nil or buffer.fillUnitIndex == nil or buffer.overloadingDuration == nil then
        return
    end
    local fillUnit = vehicle.spec_fillUnit ~= nil and vehicle.spec_fillUnit.fillUnits ~= nil
        and vehicle.spec_fillUnit.fillUnits[buffer.fillUnitIndex] or nil
    if fillUnit == nil or fillUnit.soStockCapacity == nil or fillUnit.soStockCapacity <= 0 then
        return   -- not enlarged by us
    end
    local factor = fillUnit.capacity / fillUnit.soStockCapacity
    local stock = buffer.overloadingDuration
    buffer.overloadingDuration = stock * factor
    print(string.format("%s %s: bunker overloading %.1f -> %.1f s (stock flow into the bale chamber kept)",
        StoreOptions.TAG, tostring(vehicle:getName()), stock / 1000, buffer.overloadingDuration / 1000))
end


function StoreOptions.addInstantTipSide(vehicle)
    local spec = vehicle.spec_trailer
    if spec.tipSides == nil or spec.tipSideCount == nil
        or spec.tipSideCount < 1 or spec.tipSideCount >= StoreOptions.MAX_TIP_SIDES then
        return
    end

    -- Find the back tip side in the XML the same way Trailer:onLoad does
    -- (Trailer.lua:187-212). A trailer that already has an instant side of its
    -- own (the Colossus Titan) is left alone.
    local xmlFile = vehicle.xmlFile
    local trailerConfigurationId = vehicle.configurations ~= nil and vehicle.configurations["trailer"] or 1
    local configKey = string.format("vehicle.trailer.trailerConfigurations.trailerConfiguration(%d).trailer", trailerConfigurationId - 1)
    local backKey = nil
    local i = 0
    while true do
        local key = string.format("%s.tipSide(%d)", configKey, i)
        if not xmlFile:hasProperty(key) then
            break
        end
        local rawName = tostring(xmlFile:getValue(key .. "#name") or "")
        if string.find(string.lower(rawName), "instant", 1, true) then
            return
        end
        if backKey == nil and rawName == StoreOptions.BACK_TIP_SIDE_NAME then
            backKey = key
        end
        i = i + 1
    end
    if backKey == nil then
        return
    end

    -- Load the back side a second time with the game's own loader, so the copy
    -- owns its own animated parts and sound: Trailer:onDelete deletes those
    -- per tip side (Trailer.lua:289-297), so they must not be shared.
    local entry = {}
    if not vehicle:loadTipSide(xmlFile, backKey, entry) or entry.dischargeNodeIndex == nil then
        return
    end
    entry.name = g_i18n:getText("SO_tipSide_instant")
    entry.animation.speedScale = entry.animation.speedScale * StoreOptions.INSTANT_SPEED_SCALE
    entry.soInstant = true

    table.insert(spec.tipSides, entry)
    entry.index = #spec.tipSides
    spec.tipSideCount = #spec.tipSides
    -- dischargeNodeIndexToTipSide is NOT changed: it keeps pointing at the
    -- real back side, whose animation is the same one, so the game's "has the
    -- box lifted far enough yet" check (Trailer.lua:945-967) works unchanged.
    vehicle.soInstantTipSideIndex = entry.index
end


-- While the instant side is the one tipping, the back discharge point lets the
-- whole load out at once (only once the game would start pouring anyway).
-- The game takes min(fill level, speed x factor x time) per frame
-- (Dischargeable.lua:651), so a factor of fill level / speed empties it in
-- one frame of a millisecond or more.
function StoreOptions.getDischargeNodeEmptyFactor(self, superFunc, dischargeNode)
    local factor = superFunc(self, dischargeNode)
    local spec = self.spec_trailer
    if factor <= 0 or spec == nil or self.soInstantTipSideIndex == nil or not isModuleOn() then
        return factor
    end
    local tipSide = spec.tipSides[spec.currentTipSideIndex or spec.preferedTipSideIndex]
    if tipSide == nil or not tipSide.soInstant or tipSide.dischargeNodeIndex ~= dischargeNode.index then
        return factor
    end
    local speed = dischargeNode.emptySpeed or 0
    if speed <= 0 then
        return factor
    end
    local fillLevel = self:getFillUnitFillLevel(dischargeNode.fillUnitIndex) or 0
    return math.max(factor, fillLevel / speed)
end


-- The instant side is only offered while the module is On (Trailer's own
-- check, gameSource2 Trailer.lua:438-450; the tip side key skips unavailable
-- sides, :451-463 and :963-966).
function StoreOptions.getIsTipSideAvailable(self, superFunc, sideIndex)
    local spec = self.spec_trailer
    local tipSide = spec ~= nil and spec.tipSides ~= nil and spec.tipSides[sideIndex] or nil
    if tipSide ~= nil and tipSide.soInstant and not isModuleOn() then
        return false
    end
    return superFunc(self, sideIndex)
end


-- A trailer set to the instant side moves on to the next side it can use.
-- Called at load and when the module is switched Off.
-- 0.9.14.3 (plan STEP 3.3): sendEvent = true for the live switch on the
-- server. Every PC does this at load by itself (same setting, same result),
-- but a live switch runs on the server only (SoSettings.setCapacity), so the
-- server then sends the game's own tip-side event (Trailer:setPreferedTipSide
-- with noEventSend false -> TrailerToggleTipSideEvent to every player).
-- Returns true when the trailer was moved.
function StoreOptions.leaveInstantTipSide(vehicle, sendEvent)
    local spec = vehicle.spec_trailer
    if spec == nil or vehicle.soInstantTipSideIndex == nil or isModuleOn() then
        return false
    end
    if spec.preferedTipSideIndex == vehicle.soInstantTipSideIndex and vehicle.getNextAvailableTipSide ~= nil then
        vehicle:setPreferedTipSide(vehicle:getNextAvailableTipSide(spec.preferedTipSideIndex), sendEvent ~= true)
        return true
    end
    return false
end


-- -------------------------------------------------------------
-- Cargo weight (0.9.6.0)
-- -------------------------------------------------------------
-- The game adds each tank's cargo to the body it sits on: fill level x the
-- fill type's weight per liter (FillUnit:getAdditionalComponentMass,
-- gameSourceFresh FillUnit.lua:1919-1933). For an ENLARGED tank we take back
-- the part the Cargo weight setting says shouldn't count: Real keeps all of
-- it, Reduced keeps 1 / sqrt(factor) per liter, None keeps nothing.
function StoreOptions.getAdditionalComponentMass(self, superFunc, component)
    local mass = superFunc(self, component)
    local spec = self.spec_fillUnit
    if spec == nil or spec.fillUnits == nil or SoSettings == nil or not self.soHasEnlargedTank then
        return mass
    end
    for _, fillUnit in ipairs(spec.fillUnits) do
        local stock = fillUnit.soStockCapacity
        if stock ~= nil and stock > 0 and fillUnit.updateMass and fillUnit.fillMassNode == component.node
            and fillUnit.fillType ~= nil and fillUnit.fillType ~= FillType.UNKNOWN then
            local share = SoSettings.weightShare(fillUnit.capacity / stock)
            if share < 1 then
                local desc = g_fillTypeManager:getFillTypeByIndex(fillUnit.fillType)
                if desc ~= nil and desc.massPerLiter ~= nil then
                    mass = mass - (1 - share) * fillUnit.fillLevel * desc.massPerLiter
                end
            end
        end
    end
    return math.max(mass, 0)
end


-- -------------------------------------------------------------
-- One log line per vehicle that was changed
-- -------------------------------------------------------------
function StoreOptions:onPostLoad(savegame)
    -- 0.9.13.2: a tank cart whose XML lists mode sizes (Nexat Seedhopper) is
    -- watched on the server (the size set there reaches clients by event).
    if self.isServer and modeStocksOf(self) ~= nil then
        self.soModeWatch = {}
        safely("the mode-switch sizes", StoreOptions.checkModeSizes, self)
    end
    -- 0.9.15.0: Ballast & weights on vehicles without an engine (hang-on
    -- weights; SoWeight.lua). Engine vehicles get it from DriveTune:onPostLoad.
    if SoWeight ~= nil and not hasDriveTune(self) then
        safely("Ballast & weights", SoWeight.prepareWithoutEngine, self)
        self.soWeightTick = self.soWeightState ~= nil
    end
    -- No widened tool and nothing to watch: the tick listener isn't needed.
    if self.soWorkWidth == nil and self.soModeWatch == nil and not self.soWeightTick then
        SpecializationUtil.removeEventListener(self, "onUpdateTick", StoreOptions)
    end
    -- Trailer:onPostLoad has put back the saved tip side by now.
    if not isModuleOn() then
        safely("the instant tip side", StoreOptions.leaveInstantTipSide, self)
    end
    -- Working speed (0.9.7.0, SoWorkSpeed.lua).
    if SoWorkSpeed ~= nil then
        safely("Working speed", SoWorkSpeed.prepare, self)
    end
    if self.propertyState == VehiclePropertyState.SHOP_CONFIG then
        return
    end
    if self.soWorkWidth ~= nil and self.soWorkWidth.factor ~= nil then
        local state = self.soWorkWidth
        local gpsText = state.stockGps ~= nil
            and string.format("GPS/AI %.2f -> %.2f m", state.stockGps, state.stockGps * (state.gpsFactor or state.factor))
            or "no GPS/AI markers"
        print(string.format("%s %s: working width %.1f -> %.1f m: %s, cut %.2f -> %.2f m (overlap %.2f m kept; %d work area(s), %d node(s) moved)%s",
            StoreOptions.TAG, self:getFullName(), state.stockSpan, state.target, gpsText,
            state.stockSpan, state.stockSpan * state.factor, state.margin or 0, state.areaCount, #state.nodes,
            state.isOn and "" or " - Working width is Off in the settings"))
    end
    if self.soWorkSpeedChanged and SoWorkSpeed ~= nil then
        print(string.format("%s %s: working speed %s -> %s (%.1f -> %.1f km/h)", StoreOptions.TAG, self:getFullName(),
            SoWorkSpeed.formatSpeed(self.soStockSpeedLimit), SoWorkSpeed.formatSpeed(self.speedLimit), self.soStockSpeedLimit, self.speedLimit))
    end
    if self.soCapacityChanges ~= nil then
        local data = SoValueConfig.getCapacityData(self.configurations, self.configurationData)
        local label = data ~= nil and data.units ~= nil and next(data.units) ~= nil and "per tank"
            or SoValueConfig.formatFactor(SoValueConfig.getFactorFrom(self.configurations, self.configurationData, SoValueConfig.CAPACITY))
        print(string.format("%s %s: capacity %s, %s", StoreOptions.TAG, self:getFullName(),
            label, table.concat(self.soCapacityChanges, ", ")))
    end
    if self.soCropTankLiters ~= nil then
        local combine = self.spec_combine
        print(string.format("%s %s: crop tank %d l (harvester now %s)", StoreOptions.TAG, self:getFullName(),
            math.floor(self.soCropTankLiters + 0.5), combine ~= nil and combine.isBufferCombine == false and "keeps its crop" or "still a buffer?"))
    end
    -- 0.9.11.2: an enlarged hidden crop tank (DLC sugarcane harvesters). Their
    -- XML says turnOffWhenFull="false", fine for 1,200 l passing through, but a
    -- full big tank would keep cutting and lose the cane. Combine:onLoad read it
    -- once (Combine.lua:230, :732); it is used at :2049-2052 and :2156-2159.
    if self.soHiddenCropEnlarged and self.spec_combine ~= nil then
        local wasOn = self.spec_combine.turnOffWhenFull
        self.spec_combine.turnOffWhenFull = true
        print(string.format("%s %s: crop tank now shown on the HUD; a full tank switches it off (was %s)",
            StoreOptions.TAG, self:getFullName(), tostring(wasOn)))
    end
    if self.soDischargeChanges ~= nil then
        print(string.format("%s %s: unloading %s, %s", StoreOptions.TAG, self:getFullName(),
            tostring(self.soDischargeLabel), table.concat(self.soDischargeChanges, ", ")))
    end
    if self.soBalerCropsNote ~= nil then
        print(string.format("%s %s: %s", StoreOptions.TAG, self:getFullName(), self.soBalerCropsNote))
    end
    if self.soFillSpeedNote ~= nil then
        print(string.format("%s %s: %s", StoreOptions.TAG, self:getFullName(), self.soFillSpeedNote))
    end
    if self.soInstantTipSideIndex ~= nil then
        print(string.format("%s %s: instant tip side added (side %d)", StoreOptions.TAG, self:getFullName(), self.soInstantTipSideIndex))
    end
    local usageNote = SoUsage ~= nil and SoUsage.describe(self) or nil
    if usageNote ~= nil then
        print(string.format("%s %s: %s", StoreOptions.TAG, self:getFullName(), usageNote))
    end
end


-- -------------------------------------------------------------
-- soCapacityInfo (0.9.13.2): every tank's real size, read from the log
-- -------------------------------------------------------------
-- For the vehicle you sit in and everything attached, like soUsageInfo. The
-- size three ways: the field (fillUnit.capacity), what getFillUnitCapacity()
-- answers (a script could override that instead), and capacityToDisplay (what
-- the HUD shows when set, FillUnit.lua:2562-2564).

local function liters(value)
    if value == nil then
        return "-"
    end
    if value == math.huge then
        return "unlimited"
    end
    return string.format("%d", math.floor(value + 0.5))
end


local function fillTypeNames(entry)
    local names = {}
    for fillTypeIndex in pairs(entry.supportedFillTypes or {}) do
        table.insert(names, g_fillTypeManager:getFillTypeNameByIndex(fillTypeIndex) or "?")
    end
    table.sort(names)
    if #names > 4 then
        return table.concat(names, " ", 1, 4) .. string.format(" +%d more", #names - 4)
    end
    return table.concat(names, " ")
end


function StoreOptions:consoleCapacityInfo()
    local current = g_localPlayer ~= nil and g_localPlayer:getCurrentVehicle() or nil
    if current == nil then
        return "[StoreOptions] get into a vehicle first"
    end
    local root = current.rootVehicle or current
    local list = root.getChildVehicles ~= nil and root:getChildVehicles() or { root }
    local lines = { string.format("%s soCapacityInfo - Capacity module %s", StoreOptions.TAG, isModuleOn() and "ON" or "OFF") }
    for _, vehicle in ipairs(list) do
        local spec = vehicle.spec_fillUnit
        if spec ~= nil and spec.fillUnits ~= nil and #spec.fillUnits > 0 then
            local watch = vehicle.soModeWatch
            local note = watch == nil and "" or (watch.stopped and " (mode sizes: watch stopped)" or " (mode sizes watched)")
            table.insert(lines, string.format("  %s%s", vehicle:getFullName(), note))
            for index, entry in ipairs(spec.fillUnits) do
                local getter = vehicle.getFillUnitCapacity ~= nil and vehicle:getFillUnitCapacity(index) or nil
                local factor = SoValueConfig.getTankFactor(SoValueConfig.getCapacityItem(vehicle.configFileName),
                    vehicle.configurations, vehicle.configurationData, index)
                table.insert(lines, string.format("    unit %d [%s]: level %s | capacity %s, getFillUnitCapacity %s, display %s | stock %s, choice %s, set by us %s",
                    index, fillTypeNames(entry), liters(entry.fillLevel), liters(entry.capacity), liters(getter),
                    liters(entry.capacityToDisplay), liters(entry.soStockCapacity), SoValueConfig.formatFactor(factor),
                    liters(entry.soAppliedCapacity)))
            end
        end
    end
    if #lines == 1 then
        table.insert(lines, "  no tanks in this vehicle or attached to it")
    end
    print(table.concat(lines, "\n"))
    return "[StoreOptions] soCapacityInfo written to the log"
end


addConsoleCommand("soCapacityInfo", "Store Options: tank sizes of your vehicle and everything attached", "consoleCapacityInfo", StoreOptions)
