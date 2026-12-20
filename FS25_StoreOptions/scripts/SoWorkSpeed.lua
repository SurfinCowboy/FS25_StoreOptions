-- =============================================================
-- SoWorkSpeed.lua  -  the Working speed row (0.9.7.0)
-- =============================================================
-- Replaces FS25_adjustWorkingSpeed. Decided with Surfin (2026-11-07/08):
--   * A TYPED value in the player's own unit (mph or km/h, the game's setting,
--     g_i18n.useMiles): "+5" adds to stock, "-3" takes off, "25" sets it,
--     empty = stock. Stored in km/h, so a km/h player reads the same save right.
--   * At most 30 mph (48 km/h), but never below the implement's own stock
--     speed; at least 1 km/h. The tractor's top speed limits it anyway.
--   * Sprayers' "double rate" speed is scaled by the same ratio ("Scale it too").
--   * Not offered on vehicles that bring their own speed options (a
--     configuration that overwrites vehicle.base.speedLimit#value, like the
--     Colossus pack's "Working speed").
--   * Own On/Off in the settings, switching live, no warning popup.
--
-- HOW THE GAME DOES WORKING SPEED (gameSource2): one number per vehicle,
-- self.speedLimit (Vehicle.lua:845-852) = the XML's vehicle.base.speedLimit#value,
-- else the lowest getDefaultSpeedLimit() of its specializations (Cultivator 15,
-- Plow, Sprayer, Mower, ...); math.huge = no working limit. It is read through
-- getRawSpeedLimit (:2845), which PowerConsumer (+offset for strong tractors,
-- PowerConsumer.lua:198-209) and Sprayer (double rate, Sprayer.lua:738-749)
-- wrap, and the tractor slows to the slowest working implement
-- (getSpeedLimit, :2820-2844). We change self.speedLimit ITSELF, so those
-- game adjustments still apply on top, and since it is read every frame the
-- module can switch live.
-- =============================================================

SoWorkSpeed = {}
SoWorkSpeed.TAG = "[StoreOptions]"
SoWorkSpeed.NAME = "soWorkSpeed"
SoWorkSpeed.OLD_MOD = "FS25_adjustWorkingSpeed"

SoWorkSpeed.MAX_KMH = 30 / 0.621371   -- 30 mph (Surfin, 2026-11-08)
SoWorkSpeed.MIN_KMH = 1

SoWorkSpeed.count = 0


-- -------------------------------------------------------------
-- Numbers and units
-- -------------------------------------------------------------

-- The player's unit per km/h (0.62137 for mph, 1 for km/h; I18N.lua:252-258).
local function unitPerKmh()
    return g_i18n:getSpeed(1)
end


-- "12 mph" / "19 km/h". Decimals are CUT, not rounded, the way the game's own
-- info panel shows speeds ("%1d", Vehicle.lua:3221): rounding made the Nexco's
-- row say 14 mph next to the panel's 13 mph for the same 22 km/h (13.67 mph,
-- Surfin's test 2026-11-08). The tiny extra keeps an exact whole number (30 mph =
-- 48.28 km/h) from being cut down by floating-point noise.
function SoWorkSpeed.formatSpeed(kmh)
    return string.format("%d %s", math.floor(g_i18n:getSpeed(kmh) + 0.001), g_i18n:getSpeedMeasuringUnit())
end


-- The working speed (km/h) a choice gives on an implement with this stock speed,
-- and whether the limits had to cut it.
function SoWorkSpeed.targetKmh(stockKmh, data)
    if stockKmh == nil or data == nil or data.kmh == nil then
        return stockKmh, false
    end
    local wanted = data.mode == "set" and data.kmh or (stockKmh + data.kmh)
    local top = math.max(SoWorkSpeed.MAX_KMH, stockKmh)   -- never below its own stock speed
    local result = math.max(SoWorkSpeed.MIN_KMH, math.min(top, wanted))
    return result, math.abs(result - wanted) > 0.01
end


function SoWorkSpeed.isStock(data)
    return data == nil or data.kmh == nil or (data.mode ~= "set" and math.abs(data.kmh) < 0.001)
end


-- Reads what was typed. Returns { mode, kmh } or nil.
--   ""  / "stock"   -> stock
--   "+5" / "-3"     -> added to stock (player's unit)
--   "25"            -> set (player's unit)
-- A trailing "mph", "km/h", "kmh" or "kph" is allowed and ignored.
function SoWorkSpeed.parse(text)
    local s = string.lower(tostring(text or ""))
    s = string.gsub(s, "%s+", "")
    s = string.gsub(s, ",", ".")
    s = string.gsub(s, "mph$", "")
    s = string.gsub(s, "km/h$", "")
    s = string.gsub(s, "kmh$", "")
    s = string.gsub(s, "kph$", "")
    if s == "" or s == "stock" then
        return { mode = "add", kmh = 0 }
    end
    local sign, number = string.match(s, "^([%+%-]?)([%d%.]+)$")
    local value = tonumber(number)
    if value == nil then
        return nil
    end
    local kmh = value / unitPerKmh()
    if sign == "+" then
        return { mode = "add", kmh = kmh }
    elseif sign == "-" then
        return { mode = "add", kmh = -kmh }
    end
    if value <= 0 then
        return nil
    end
    return { mode = "set", kmh = kmh }
end


-- -------------------------------------------------------------
-- Reading a vehicle XML: stock working speed
-- -------------------------------------------------------------

-- True when some configuration of this vehicle sets the speed limit itself
-- (xmlOverwrites, VehicleConfigurationDataOverwrites.lua:2-36).
local function hasOwnSpeedOptions(xmlFile)
    local handle = xmlFile.handle
    if handle == nil then
        return false
    end
    for _, desc in pairs(g_vehicleConfigurationManager:getConfigurations()) do
        if desc.configurationKey ~= nil then
            local i = 0
            while hasXMLProperty(handle, string.format("%s(%d)", desc.configurationKey, i)) do
                local j = 0
                while true do
                    local setKey = string.format("%s(%d).xmlOverwrites.set(%d)", desc.configurationKey, i, j)
                    if not hasXMLProperty(handle, setKey) then
                        break
                    end
                    local path = getXMLString(handle, setKey .. "#path")
                    if path ~= nil and string.find(path, "speedLimit", 1, true) then
                        return true
                    end
                    j = j + 1
                end
                i = i + 1
            end
        end
    end
    return false
end


-- The vehicle type's lowest default working speed (the same rule as
-- Vehicle.lua:845-852), or nil when none of its parts has one.
-- The vehicle type a store item's XML names (also used by SoWorkWidth.lua and
-- SoCropTank.lua). 0.9.9.5: the game's own TypeManager:getTypeByName(type,
-- mod) (TypeManager.lua 1.25 :336-355), called the way Vehicle.lua:540 calls
-- it: the plain name first, then "<mod>.<type>". It only logs an error for a
-- type that exists nowhere, which the game itself reports when loading that
-- vehicle anyway.
function SoWorkSpeed.getTypeEntry(xmlFile, customEnvironment)
    local typeName = xmlFile:getValue("vehicle#type")
    if typeName == nil or g_vehicleTypeManager == nil then
        return nil
    end
    return g_vehicleTypeManager:getTypeByName(typeName, customEnvironment)
end


-- 0.9.13.1 (Surfin: "the Mercedes Zetros ... doesn't have the Usage option when
-- the Spreader config is selected"). An item's Vehicle type option swaps its
-- whole type when it loads (Vehicle:setType, Vehicle.lua:436-446): the
-- Zetros is type "tractor" with options tractor / selfPropelledSprayer. So a
-- row that asks "what is this item?" must look at every type it can be: the
-- XML's own type first, then each option's. Options are looked up the way
-- getTypeByName does (TypeManager.lua:248-263) but without its error line,
-- because a mod's option can name no real type ("None").
function SoWorkSpeed.getTypeEntries(xmlFile, customEnvironment)
    local entries = {}
    local main = SoWorkSpeed.getTypeEntry(xmlFile, customEnvironment)
    if main ~= nil and main.specializations ~= nil then
        table.insert(entries, main)
    end
    local handle = xmlFile ~= nil and xmlFile.handle or nil
    if handle == nil or g_vehicleTypeManager == nil then
        return entries
    end
    local types = g_vehicleTypeManager.types or {}
    local i = 0
    while true do
        local key = string.format("vehicle.vehicleTypeConfigurations.vehicleTypeConfiguration(%d)", i)
        if not hasXMLProperty(handle, key) then
            break
        end
        local name = getXMLString(handle, key .. "#vehicleType")
        local entry = name ~= nil and types[name] or nil
        if entry == nil and name ~= nil and customEnvironment ~= nil then
            entry = types[customEnvironment .. "." .. name]
        end
        local known = false
        for _, e in ipairs(entries) do
            known = known or e == entry
        end
        if entry ~= nil and entry.specializations ~= nil and not known then
            table.insert(entries, entry)
        end
        i = i + 1
    end
    return entries
end


-- 0.9.15.3 (Surfin, 2026-12-18: the Fliegl ASW 271 showed Working speed and Usage
-- on the plain trailer as well as on its manure spreader option). Which of an
-- item's Vehicle type options can use a row: { main = bool, byName = { [type
-- name as the XML writes it] = bool } }, or nil when the item has no such
-- options. `qualifies` is asked once per type. Asked again in the shop for the
-- chosen option (SoValueConfig.typeCanUse).
function SoWorkSpeed.readTypeUse(xmlFile, customEnvironment, qualifies)
    local handle = xmlFile ~= nil and xmlFile.handle or nil
    if handle == nil or g_vehicleTypeManager == nil
        or not hasXMLProperty(handle, "vehicle.vehicleTypeConfigurations.vehicleTypeConfiguration(0)") then
        return nil
    end
    local types = g_vehicleTypeManager.types or {}
    local main = SoWorkSpeed.getTypeEntry(xmlFile, customEnvironment)
    local use = { main = main ~= nil and qualifies(main) == true, byName = {} }
    local i = 0
    while true do
        local key = string.format("vehicle.vehicleTypeConfigurations.vehicleTypeConfiguration(%d)", i)
        if not hasXMLProperty(handle, key) then
            break
        end
        local name = getXMLString(handle, key .. "#vehicleType")
        if name ~= nil then
            local entry = types[name]
            if entry == nil and customEnvironment ~= nil then
                entry = types[customEnvironment .. "." .. name]
            end
            -- a name that is no real type leaves the item at its own type
            -- (Vehicle:setType, Vehicle.lua 1.26 :426-440)
            if entry ~= nil then
                use.byName[name] = qualifies(entry) == true
            end
        end
        i = i + 1
    end
    return use
end


local function typeDefaultKmh(typeEntry)
    if typeEntry == nil or typeEntry.specializations == nil then
        return nil
    end
    local lowest = math.huge
    for _, spec in ipairs(typeEntry.specializations) do
        if spec.getDefaultSpeedLimit ~= nil then
            local ok, limit = pcall(spec.getDefaultSpeedLimit)
            if ok and type(limit) == "number" then
                lowest = math.min(lowest, limit)
            end
        end
    end
    return lowest ~= math.huge and lowest or nil
end


-- 0.9.8.8 (Surfin, 2026-11-09: "a regular tractor has our working speed option
-- now and it shouldn't"). The game only holds a vehicle to its speed limit
-- while one of its parts says so: Vehicle:getSpeedLimit(true) asks
-- doCheckSpeedLimit (Vehicle.lua:2820-2843), which is plain false
-- (:2743-2745) unless a working part overrides it (Cutter.lua:987, Plow.lua
-- :466, SowingMachine.lua:566, Baler, Mower, Sprayer, Shovel...). A tractor,
-- truck or a combine's own body has none, so a speedLimit in its XML is only
-- a shop label and our row would change nothing.
--
-- 0.9.8.11 (Surfin: still on tractors): tractors and trucks carry
-- BunkerSiloCompacter (silage packing), which overrides doCheckSpeedLimit but
-- only limits anything when the XML switches it on (#useSpeedLimit, default
-- false; BunkerSiloCompacter.lua:10, 46, 91-98) - a dedicated compactor
-- roller. Shovel works the same way (Shovel.lua:10, 72, 405-407). Those two
-- count only with their switch on.
local OPT_IN_PATHS = {
    { getSpec = function() return BunkerSiloCompacter end, path = "vehicle.bunkerSiloCompacter#useSpeedLimit" },
    { getSpec = function() return Shovel end,              path = "vehicle.shovel#useSpeedLimit" },
}

local function optInPath(spec)
    for _, entry in ipairs(OPT_IN_PATHS) do
        if spec ~= nil and spec == entry.getSpec() then
            return entry.path
        end
    end
    return nil
end


-- 0.9.8.12 (Surfin: the Landini REX 4 GT still had it). Precision Farming adds
-- cropSensor to EVERY motorized type (FS25_precisionFarming
-- AdditionalSpecializations.lua:11), and CropSensor overrides
-- doCheckSpeedLimit for a standalone sensor (CropSensor.lua:367-370) - it has
-- no working speed of its own. So a part counts only when it is a real
-- working tool: it overrides doCheckSpeedLimit AND has its own default
-- working speed (getDefaultSpeedLimit: Plow, Cultivator, Cutter, Baler,
-- Mower, SowingMachine, Sprayer... see Vehicle.lua:845-852). Sensors and
-- PF's SoilSampler have no default and don't count. The two opt-in parts
-- (silage packing, buckets) need their XML switch.
-- 0.9.8.13 (Surfin: "hide it unless crop sensor is added", like the fertilizer
-- row). Precision Farming's CropSensor holds a vehicle to its speed only when
-- the vehicle IS the sensor: isStandaloneSensor = sensor points in its own XML
-- (vehicle.cropSensor.sensorNode, CropSensor.lua:186-230; doCheckSpeedLimit
-- :367-370). A tractor with the Isaria Pro Compact fitted links the sensor in
-- later (:232-266) and is never limited. The standalone Isaria Pro Active
-- (type cropSensor, speedLimit 18 km/h) is - so it keeps the row.
-- Matched by the part's NAME ("<PF mod>.cropSensor"): PF is a mod, so its
-- CropSensor class may not be visible from our mod's environment.
local function isStandaloneCropSensor(specName, xmlFile)
    if type(specName) ~= "string" or (specName ~= "cropSensor" and not specName:find("%.cropSensor$")) then
        return false
    end
    return xmlFile:getValue("vehicle.base.speedLimit#value") ~= nil
        and xmlFile.handle ~= nil and hasXMLProperty(xmlFile.handle, "vehicle.cropSensor.sensorNode(0)#node")
end


local function typeChecksSpeedLimit(typeEntry, xmlFile)
    if typeEntry == nil or typeEntry.specializations == nil then
        return false
    end
    local specNames = typeEntry.specializationNames or {}
    for i, spec in ipairs(typeEntry.specializations) do
        if type(spec.doCheckSpeedLimit) == "function" then
            local path = optInPath(spec)
            if path ~= nil then
                -- raw read: these paths are registered by the base game (schema)
                if xmlFile.handle ~= nil and getXMLBool(xmlFile.handle, path) == true then
                    return true
                end
            elseif type(spec.getDefaultSpeedLimit) == "function" then
                return true
            elseif RidgeFormer ~= nil and spec == RidgeFormer
                and xmlFile:getValue("vehicle.base.speedLimit#value") ~= nil then
                -- a working tool without a default (the base "ridgeFormer"
                -- type has no other tool part): its XML speed is the limit
                return true
            elseif isStandaloneCropSensor(specNames[i], xmlFile) then
                return true
            end
        end
    end
    return false
end


-- Stock working speed in km/h, or nil when this vehicle gets no row.
-- 0.9.13.1: the first of the item's types (its own, then its Vehicle type
-- options) that holds it to a working speed; its default is the stock speed.
function SoWorkSpeed.readStockKmh(xmlFile, customEnvironment)
    local workingType = nil
    for _, typeEntry in ipairs(SoWorkSpeed.getTypeEntries(xmlFile, customEnvironment)) do
        if workingType == nil and typeChecksSpeedLimit(typeEntry, xmlFile) then
            workingType = typeEntry
        end
    end
    if workingType == nil then
        return nil
    end
    local stock = xmlFile:getValue("vehicle.base.speedLimit#value")
    if stock == nil then
        stock = typeDefaultKmh(workingType)
    end
    if stock == nil or stock <= 0 or stock == math.huge then
        return nil
    end
    if hasOwnSpeedOptions(xmlFile) then
        return nil
    end
    return stock
end


-- -------------------------------------------------------------
-- The option class (one typed value: { mode, kmh })
-- -------------------------------------------------------------
-- Savegame: <configuration name="soWorkSpeed" id="value" isActive="true" soMode="add" soKmh="10"/>
SoWorkSpeedConfigItem = {}
local SoWorkSpeedConfigItem_mt = Class(SoWorkSpeedConfigItem, VehicleConfigurationItem)

function SoWorkSpeedConfigItem.new(configName, customMt)
    return SoWorkSpeedConfigItem:superClass().new(configName, customMt or SoWorkSpeedConfigItem_mt)
end


function SoWorkSpeedConfigItem.postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
    if #configurationItems > 0 or configName ~= SoWorkSpeed.NAME then
        return
    end
    local stock = SoWorkSpeed.readStockKmh(xmlFile, customEnvironment)
    if stock == nil then
        return
    end

    local item = SoWorkSpeedConfigItem.new(configName)
    item.name = g_i18n:getText("SO_config_workSpeed")
    item.price = 0
    item.isDefault = true
    item.isSelectable = true
    item.saveId = "value"
    item.overwrittenTitle = item.name
    item.configKey = string.format("%s.%sConfiguration(0)", baseKey, configName)
    item.soStockKmh = stock
    -- 0.9.15.3: the row only shows on Vehicle type options that can use it
    item.soTypeUse = SoWorkSpeed.readTypeUse(xmlFile, customEnvironment, function(typeEntry)
        return typeChecksSpeedLimit(typeEntry, xmlFile)
    end)

    table.insert(configurationItems, item)
    item:setIndex(#configurationItems)
    SoWorkSpeed.count = SoWorkSpeed.count + 1

    SoWorkSpeedConfigItem:superClass().postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
end


function SoWorkSpeedConfigItem:saveToXMLFile(xmlFile, key, isActive, configurationData)
    SoWorkSpeedConfigItem:superClass().saveToXMLFile(self, xmlFile, key, isActive, configurationData)
    if configurationData ~= nil and configurationData.kmh ~= nil then
        xmlFile:setValue(key .. "#soMode", configurationData.mode or "add")
        xmlFile:setValue(key .. "#soKmh", configurationData.kmh)
    end
end


function SoWorkSpeedConfigItem:loadFromSavegameXMLFile(xmlFile, key, configurationData)
    SoWorkSpeedConfigItem:superClass().loadFromSavegameXMLFile(self, xmlFile, key, configurationData)
    configurationData.kmh = xmlFile:getValue(key .. "#soKmh")
    configurationData.mode = xmlFile:getValue(key .. "#soMode", "add")
end


-- Multiplayer sync. Must read exactly what was written, in the same order.
function SoWorkSpeedConfigItem:writeToStream(streamId, connection, configurationData)
    local isSet = configurationData ~= nil and configurationData.mode == "set"
    local kmh = configurationData ~= nil and configurationData.kmh or 0
    streamWriteBool(streamId, isSet)
    streamWriteFloat32(streamId, kmh)
end


function SoWorkSpeedConfigItem:readFromStream(streamId, connection, configurationData)
    configurationData.mode = streamReadBool(streamId) and "set" or "add"
    configurationData.kmh = streamReadFloat32(streamId)
end


function SoWorkSpeedConfigItem:hasDataChanged(configurationData1, configurationData2)
    local a, b = configurationData1 or {}, configurationData2 or {}
    if SoWorkSpeed.isStock(a) and SoWorkSpeed.isStock(b) then
        return false
    end
    return (a.mode or "add") ~= (b.mode or "add") or math.abs((a.kmh or 0) - (b.kmh or 0)) > 0.001
end


function SoWorkSpeedConfigItem.registerSavegameXMLPaths(schema, basePath)
    SoWorkSpeedConfigItem:superClass().registerSavegameXMLPaths(schema, basePath)
    schema:register(XMLValueType.STRING, basePath .. "#soMode", "StoreOptions working speed: add (to stock) or set")
    schema:register(XMLValueType.FLOAT, basePath .. "#soKmh", "StoreOptions working speed in km/h")
end


-- -------------------------------------------------------------
-- Looking the value up
-- -------------------------------------------------------------

-- The { mode, kmh } a vehicle or the shop has stored, or nil.
function SoWorkSpeed.getData(configurations, configurationData)
    if configurations == nil or configurationData == nil then
        return nil
    end
    local configId = configurations[SoWorkSpeed.NAME]
    local data = configurationData[SoWorkSpeed.NAME]
    if configId == nil or data == nil or data[configId] == nil or data[configId].kmh == nil then
        return nil
    end
    return data[configId]
end


function SoWorkSpeed.isModuleOn()
    return SoSettings == nil or SoSettings.isWorkSpeedOn()
end


-- -------------------------------------------------------------
-- The shop row (shares the typed-row code in SoValueConfig.lua)
-- -------------------------------------------------------------

local KIND = { configName = SoWorkSpeed.NAME }
KIND.allowed = SoValueConfig.characterSet("0123456789.,+- mphkMPHK/")

function KIND.isOn()
    return SoWorkSpeed.isModuleOn()
end

function KIND.hasRow(item, screen)
    return item.soStockKmh ~= nil
        and (screen == nil or SoValueConfig.typeCanUse(screen.storeItem, screen.configurations, SoWorkSpeed.NAME))
end

local function shopData(screen)
    return SoWorkSpeed.getData(screen.configurations, screen.configurationData)
end

-- "Stock (12 mph)", "+5 mph (17 mph)", "25 mph".
function KIND.rowText(screen, row)
    local stock = row.item.soStockKmh
    local data = shopData(screen)
    if SoWorkSpeed.isStock(data) then
        return string.format("%s (%s)", g_i18n:getText("SO_value_stock"), SoWorkSpeed.formatSpeed(stock))
    end
    local target = SoWorkSpeed.targetKmh(stock, data)
    if data.mode == "set" then
        return SoWorkSpeed.formatSpeed(target)
    end
    local delta = math.floor(g_i18n:getSpeed(data.kmh) + (data.kmh >= 0 and 0.5 or -0.5))
    return string.format("%s%d %s (%s)", delta >= 0 and "+" or "", delta, g_i18n:getSpeedMeasuringUnit(), SoWorkSpeed.formatSpeed(target))
end

-- What the typing window starts with: "+5", "25", or the stock number.
function KIND.editText(screen, row)
    local data = shopData(screen)
    if SoWorkSpeed.isStock(data) then
        return ""
    end
    local value = math.floor(g_i18n:getSpeed(math.abs(data.kmh)) + 0.5)
    if data.mode == "set" then
        return tostring(value)
    end
    return (data.kmh >= 0 and "+" or "-") .. tostring(value)
end

function KIND.prompt(screen, row)
    return string.format(g_i18n:getText("SO_prompt_workSpeed"), SoWorkSpeed.formatSpeed(row.item.soStockKmh))
end

function KIND.apply(screen, row, text)
    local data = SoWorkSpeed.parse(text)
    if data == nil then
        SoValueConfig.updateRowTexts(screen)
        InfoDialog.show(g_i18n:getText("SO_error_workSpeed"))
        return
    end
    local stock = row.item.soStockKmh
    local target, wasCut = SoWorkSpeed.targetKmh(stock, data)
    SoValueConfig.setShopData(screen, SoWorkSpeed.NAME, data)
    SoValueConfig.refreshShop(screen)
    print(string.format("%s shop: working speed typed '%s' -> %.1f km/h (stock %.1f)", SoWorkSpeed.TAG, tostring(text), target, stock))
    if wasCut then
        InfoDialog.show(string.format(g_i18n:getText("SO_info_workSpeedClamped"),
            SoWorkSpeed.formatSpeed(SoWorkSpeed.MIN_KMH), SoWorkSpeed.formatSpeed(math.max(SoWorkSpeed.MAX_KMH, stock)),
            SoWorkSpeed.formatSpeed(target)))
    end
end

SoValueConfig.ROW_KINDS[SoWorkSpeed.NAME] = KIND


-- Info panel "working speed" figure (ShopConfigScreen.processStoreItemWorkingSpeed,
-- ShopConfigScreen.lua:349-351, km/h) follows the typed value.
local function processStoreItemWorkingSpeed(screen, superFunc, storeItem, realItem, saleItem)
    local speed = superFunc(screen, storeItem, realItem, saleItem)
    if not SoWorkSpeed.isModuleOn() or storeItem == nil or storeItem.configurations == nil then
        return speed
    end
    local items = storeItem.configurations[SoWorkSpeed.NAME]
    local item = items ~= nil and items[1] or nil
    if item == nil or item.soStockKmh == nil or type(screen) ~= "table" then
        return speed
    end
    if not SoValueConfig.typeCanUse(storeItem, screen.configurations, SoWorkSpeed.NAME) then
        return speed   -- 0.9.15.3: no row on this Vehicle type option, so no typed speed either
    end
    local data = shopData(screen)
    if SoWorkSpeed.isStock(data) then
        return speed
    end
    -- The panel cuts decimals off the mph figure ("%1d", Vehicle.lua:3221), so
    -- a typed 25 mph (40.2335 km/h -> 24.99999 mph) would show as 24. The tiny
    -- extra keeps exact whole numbers whole (same fix as DriveTuneShop's top speed).
    local target = SoWorkSpeed.targetKmh(item.soStockKmh, data)
    return target + 0.001
end


-- -------------------------------------------------------------
-- The vehicle side (called from StoreOptions.lua)
-- -------------------------------------------------------------

-- Remembers the stock speeds once, then applies the choice. Called in
-- StoreOptions:onPostLoad: self.speedLimit was set while the vehicle loaded
-- (Vehicle.lua:845-852) and Sprayer:onLoad has worked out its double-rate
-- speed from it (Sprayer.lua:197-202).
function SoWorkSpeed.prepare(vehicle)
    if vehicle.soStockSpeedLimit ~= nil then
        return
    end
    local stock = vehicle.speedLimit
    if stock == nil or stock == math.huge or stock <= 0 then
        return
    end
    if SoValueConfig.getConfigItem(vehicle.configFileName, SoWorkSpeed.NAME) == nil then
        return
    end
    vehicle.soStockSpeedLimit = stock
    local sprayer = vehicle.spec_sprayer
    if sprayer ~= nil and sprayer.doubledAmountSpeed ~= nil then
        vehicle.soStockDoubledSpeed = sprayer.doubledAmountSpeed
    end
    SoWorkSpeed.apply(vehicle, SoWorkSpeed.isModuleOn())
end


-- Sets the vehicle's working speed for the module being On or Off. Returns
-- true when the vehicle has a non-stock choice (whether applied or not).
function SoWorkSpeed.apply(vehicle, isOn)
    local stock = vehicle.soStockSpeedLimit
    if stock == nil then
        return false
    end
    local data = SoWorkSpeed.getData(vehicle.configurations, vehicle.configurationData)
    local hasChoice = not SoWorkSpeed.isStock(data)
    local target = stock
    if isOn and hasChoice and not SoValueConfig.isModActive(SoWorkSpeed.OLD_MOD, "Working speed") then
        target = SoWorkSpeed.targetKmh(stock, data)
    end
    vehicle.speedLimit = target
    local sprayer = vehicle.spec_sprayer
    if sprayer ~= nil and vehicle.soStockDoubledSpeed ~= nil then
        sprayer.doubledAmountSpeed = vehicle.soStockDoubledSpeed * target / stock
    end
    vehicle.soWorkSpeedChanged = math.abs(target - stock) > 0.01
    return hasChoice
end


-- -------------------------------------------------------------
-- Registration (at script load, before the store reads any vehicle)
-- -------------------------------------------------------------
local function register()
    if g_vehicleConfigurationManager == nil or VehicleConfigurationItem == nil then
        return
    end
    if g_vehicleConfigurationManager:getConfigurationDescByName(SoWorkSpeed.NAME) ~= nil then
        Logging.warning("%s another mod already uses the row name '%s'; Working speed is disabled.", SoWorkSpeed.TAG, SoWorkSpeed.NAME)
        return
    end
    g_vehicleConfigurationManager:addConfigurationType(SoWorkSpeed.NAME, SoWorkSpeed.NAME, "storeOptions", SoWorkSpeedConfigItem)
    if ShopConfigScreen ~= nil and ShopConfigScreen.processStoreItemWorkingSpeed ~= nil then
        ShopConfigScreen.processStoreItemWorkingSpeed = Utils.overwrittenFunction(ShopConfigScreen.processStoreItemWorkingSpeed, processStoreItemWorkingSpeed)
    end
    print(string.format("%s rows registered: %s (%s)", SoWorkSpeed.TAG, SoWorkSpeed.NAME, tostring(g_currentModName)))
end

register()
