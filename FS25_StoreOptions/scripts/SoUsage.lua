-- =============================================================
-- SoUsage.lua  -  the Usage row (0.9.11.0)
-- =============================================================
-- A tester's idea, decided with Surfin (2026-11-15):
--   * Turn DOWN (or up) how much a sprayer, slurry tanker, spreader or seeder
--     uses, picked in the shop. x0.1 to x5, Stock = x1. Mostly for lowering -
--     the opposite of our other rows, which only raise.
--   * One row covers a seeder's seeds AND fertilizer (Surfin: "Let's do one row
--     for seed and fert, and then I'll see how I like that").
--   * Its own On/Off switch in the settings, live. Free in both price modes.
--
-- HOW IT WORKS (base game, References\gameSource):
--   * Sprayer part (sprayers, slurry tankers, manure / lime / fertilizer
--     spreaders, injectors, a seeder's or cultivator's fertilizer part): every
--     liter comes from Sprayer:getSprayerUsage (Sprayer.lua:648-677). The tool
--     doing the work asks it, also when the liquid comes from another
--     vehicle's tank (:1185-1209), and when an AI helper buys what it spreads
--     (getExternalFill :488-575), so that bill follows too. We multiply its
--     answer.
--   * Precision Farming (a GIANTS internal mod in dataS, internalMods\
--     FS25_precisionFarming) replaces that answer for fertilizer and lime with
--     its own liters per hectare (ExtendedSprayer.lua:1441-1604). Its part
--     may come before or after ours in a vehicle type, depending on which mod
--     loads first (its own finalizeTypes, misc\AdditionalSpecializations.lua).
--     So we don't wrap at type level: the game copies every type function
--     onto each vehicle (SpecializationUtil.copyTypeFunctionsInto,
--     SpecializationUtil.lua:256-259), and we wrap the vehicle's own copy in
--     onLoad, after all of them. Ours is then always the last word.
--   * Seeds: seedUsagePerSqm x area x spec_sowingMachine.seedUsageScale
--     (SowingMachine.lua:1058; read from the XML at :248, GIANTS' own note:
--     "Can be used to increase or decrease the usage"). Precision Farming uses
--     the same number (ExtendedSowingMachine.lua:150). We set it to stock x
--     the factor; the switch puts it back or sets it again.
--   * The field is treated the same either way: only the liters change.
-- =============================================================

SoUsage = {}
SoUsage.TAG = "[StoreOptions]"
SoUsage.NAME = "soUsage"

-- saveId is what the savegame stores: these must never change.
SoUsage.OPTIONS = {
    { saveId = "u010",  factor = 0.1 },
    { saveId = "u025",  factor = 0.25 },
    { saveId = "u050",  factor = 0.5 },
    { saveId = "u075",  factor = 0.75 },
    { saveId = "stock", factor = 1, isDefault = true },
    { saveId = "u150",  factor = 1.5 },
    { saveId = "u200",  factor = 2 },
    { saveId = "u300",  factor = 3 },
    { saveId = "u500",  factor = 5 },
}

SoUsage.count = 0


function SoUsage.isModuleOn()
    return SoSettings == nil or SoSettings.isUsageOn()
end


-- -------------------------------------------------------------
-- Which store items get the row
-- -------------------------------------------------------------

-- Anything with a Sprayer or SowingMachine part - in its own type or in any
-- of its Vehicle type options (0.9.13.1, the Zetros truck / spreader). On an
-- option without one the row does nothing: prepare() only touches
-- spec_sowingMachine and spec_sprayer.
-- 0.9.15.3: and the shop only shows the row on options that have one
-- (soTypeUse, SoValueConfig.typeCanUse).
local function typeUsesMaterial(typeEntry)
    local function has(specClass)
        return specClass ~= nil and typeEntry.specializations ~= nil
            and SpecializationUtil.hasSpecialization(specClass, typeEntry.specializations)
    end
    return has(Sprayer) or has(SowingMachine)
end

-- 0.9.16.0: does any of its types sow? Borrowed contract seeders get no Usage choice
-- (SoContractApi.lua).
local function typeSows(typeEntry)
    return SowingMachine ~= nil and typeEntry.specializations ~= nil
        and SpecializationUtil.hasSpecialization(SowingMachine, typeEntry.specializations)
end

function SoUsage.isEligible(xmlFile, customEnvironment)
    if SoWorkSpeed == nil or SoWorkSpeed.getTypeEntries == nil then
        return false
    end
    for _, typeEntry in ipairs(SoWorkSpeed.getTypeEntries(xmlFile, customEnvironment)) do
        if typeUsesMaterial(typeEntry) then
            return true
        end
    end
    return false
end


-- -------------------------------------------------------------
-- The option class (a normal list, like Working width)
-- -------------------------------------------------------------
-- Savegame: <configuration name="soUsage" id="u050" isActive="true"/>
SoUsageConfigItem = {}
local SoUsageConfigItem_mt = Class(SoUsageConfigItem, VehicleConfigurationItem)

function SoUsageConfigItem.new(configName, customMt)
    return SoUsageConfigItem:superClass().new(configName, customMt or SoUsageConfigItem_mt)
end


function SoUsageConfigItem.postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
    if #configurationItems > 0 or configName ~= SoUsage.NAME then
        return
    end
    if not SoUsage.isEligible(xmlFile, customEnvironment) then
        return
    end

    local title = g_i18n:getText("SO_config_usage")
    local typeUse = SoWorkSpeed.readTypeUse(xmlFile, customEnvironment, typeUsesMaterial)
    local sows = false
    for _, typeEntry in ipairs(SoWorkSpeed.getTypeEntries(xmlFile, customEnvironment)) do
        sows = sows or typeSows(typeEntry)
    end
    for i, option in ipairs(SoUsage.OPTIONS) do
        local item = SoUsageConfigItem.new(configName)
        if option.factor == 1 then
            item.name = g_i18n:getText("SO_value_stock")
        else
            item.name = SoValueConfig.formatFactor(option.factor)
        end
        item.price = 0   -- free in both price modes (Surfin, 2026-11-15)
        item.isDefault = option.isDefault == true
        item.isSelectable = true
        item.saveId = option.saveId
        item.overwrittenTitle = title
        item.configKey = string.format("%s.%sConfiguration(%d)", baseKey, configName, i - 1)
        item.soFactor = option.factor
        item.soTypeUse = typeUse
        item.soSows = sows
        table.insert(configurationItems, item)
        item:setIndex(#configurationItems)
    end
    SoUsage.count = SoUsage.count + 1

    SoUsageConfigItem:superClass().postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
end


-- The chosen factor (1 = stock) for a store item + configurations.
function SoUsage.getChosenFactor(configFileName, configurations)
    local configId = configurations ~= nil and configurations[SoUsage.NAME] or nil
    if configId == nil then
        return 1
    end
    local item = DriveTuneConfig.getConfigItem(configFileName, SoUsage.NAME, configId)   -- the game's lookup
    return item ~= nil and item.soFactor or 1
end


-- -------------------------------------------------------------
-- The vehicle side (called from StoreOptions.lua)
-- -------------------------------------------------------------

-- The factor a sprayer's usage gets right now. Its own choice; if it has
-- none (Stock) and draws from another vehicle's tank - an injector on a slurry
-- tanker - that tank's choice, found the way the game finds the tank
-- (Sprayer.lua:1185-1209: its own tank if it has anything in it, else the
-- first source holding that fill type).
function SoUsage.sprayFactor(vehicle, fillType)
    if not SoUsage.isModuleOn() then
        return 1
    end
    local own = vehicle.soUsageFactor or 1
    if own ~= 1 then
        return own
    end
    local spec = vehicle.spec_sprayer
    if spec == nil or spec.fillTypeSources == nil or fillType == nil then
        return 1
    end
    local ownUnit = vehicle.getSprayerFillUnitIndex ~= nil and vehicle:getSprayerFillUnitIndex() or nil
    if ownUnit ~= nil and vehicle:getFillUnitFillLevel(ownUnit) > 0 then
        return 1
    end
    for _, src in ipairs(spec.fillTypeSources[fillType] or {}) do
        local source = src.vehicle
        if source ~= nil and source ~= vehicle and source.getFillUnitFillLevel ~= nil
            and source:getFillUnitFillLevel(src.fillUnitIndex) > 0
            and source:getFillUnitFillType(src.fillUnitIndex) == fillType then
            return source.soUsageFactor or 1
        end
    end
    return 1
end


-- Seeds: the seed scale is a plain number (SowingMachine.lua:248, used :1058).
-- Returns true when it is not at stock now.
function SoUsage.applySeeds(vehicle)
    local spec = vehicle.spec_sowingMachine
    if spec == nil or vehicle.soStockSeedUsageScale == nil then
        return false
    end
    local factor = SoUsage.isModuleOn() and (vehicle.soUsageFactor or 1) or 1
    spec.seedUsageScale = vehicle.soStockSeedUsageScale * factor
    return factor ~= 1
end


-- StoreOptions:onLoad - we come after SowingMachine and Sprayer in the type,
-- so their onLoad has read the XML already.
function SoUsage.prepare(vehicle)
    -- the choice, kept whether or not the module is On
    vehicle.soUsageFactor = SoUsage.getChosenFactor(vehicle.configFileName, vehicle.configurations)

    local sowing = vehicle.spec_sowingMachine
    if sowing ~= nil and sowing.seedUsageScale ~= nil then
        vehicle.soStockSeedUsageScale = sowing.seedUsageScale
        SoUsage.applySeeds(vehicle)
    end

    -- Every sprayer is wrapped, Stock ones too: an injector left at Stock
    -- still follows the slurry tanker it draws from.
    if vehicle.spec_sprayer ~= nil and type(vehicle.getSprayerUsage) == "function" and vehicle.soUsageOriginal == nil then
        local original = vehicle.getSprayerUsage
        vehicle.soUsageOriginal = original
        vehicle.getSprayerUsage = function(self, fillType, dt)
            local usage = original(self, fillType, dt)
            if usage == nil or usage == 0 then
                return usage
            end
            return usage * SoUsage.sprayFactor(self, fillType)
        end
    end
end


-- One line for the log at load (StoreOptions:onPostLoad), or nil at Stock.
function SoUsage.describe(vehicle)
    local factor = vehicle.soUsageFactor
    if factor == nil or factor == 1 then
        return nil
    end
    local parts = {}
    if vehicle.spec_sprayer ~= nil then
        table.insert(parts, "sprayer usage " .. SoValueConfig.formatFactor(factor))
    end
    if vehicle.soStockSeedUsageScale ~= nil and vehicle.spec_sowingMachine ~= nil then
        table.insert(parts, string.format("seed scale %.2f -> %.2f", vehicle.soStockSeedUsageScale, vehicle.spec_sowingMachine.seedUsageScale))
    end
    return string.format("usage %s: %s%s", SoValueConfig.formatFactor(factor), table.concat(parts, ", "),
        SoUsage.isModuleOn() and "" or " - Usage is Off in the settings (choice kept)")
end


-- -------------------------------------------------------------
-- soUsageInfo: numbers for testing, read from the log
-- -------------------------------------------------------------

local function sprayFillType(vehicle)
    local spec = vehicle.spec_sprayer
    local unit = vehicle.getSprayerFillUnitIndex ~= nil and vehicle:getSprayerFillUnitIndex() or nil
    local fillType = unit ~= nil and vehicle:getFillUnitFillType(unit) or FillType.UNKNOWN
    if fillType == FillType.UNKNOWN and spec.supportedSprayTypes ~= nil then
        -- empty: whatever a source tank holds, else the first type it can spread
        for _, supported in ipairs(spec.supportedSprayTypes) do
            for _, src in ipairs(spec.fillTypeSources ~= nil and spec.fillTypeSources[supported] or {}) do
                if src.vehicle ~= nil and src.vehicle:getFillUnitFillLevel(src.fillUnitIndex) > 0 then
                    return supported
                end
            end
        end
        fillType = spec.supportedSprayTypes[1] or FillType.UNKNOWN
    end
    return fillType
end


function SoUsage:consoleUsageInfo()
    local current = g_localPlayer ~= nil and g_localPlayer:getCurrentVehicle() or nil
    if current == nil then
        return "[StoreOptions] get into a vehicle first"
    end
    local root = current.rootVehicle or current
    local list = root.getChildVehicles ~= nil and root:getChildVehicles() or { root }
    local lines = { string.format("%s soUsageInfo - Usage module %s", SoUsage.TAG, SoUsage.isModuleOn() and "ON" or "OFF") }
    for _, vehicle in ipairs(list) do
        if vehicle.spec_sprayer ~= nil or vehicle.spec_sowingMachine ~= nil then
            local line = string.format("  %s: choice %s", vehicle:getFullName(), SoValueConfig.formatFactor(vehicle.soUsageFactor or 1))
            if vehicle.spec_sprayer ~= nil and vehicle.soUsageOriginal ~= nil then
                local fillType = sprayFillType(vehicle)
                local name = g_fillTypeManager:getFillTypeNameByIndex(fillType) or "?"
                -- liters per second at the tool's working speed (dt = 1000 ms)
                local stock = vehicle.soUsageOriginal(vehicle, fillType, 1000) or 0
                local now = vehicle:getSprayerUsage(fillType, 1000) or 0
                line = line .. string.format(" | %s: stock %.3f l/s, now %.3f l/s (x%.2f)", name, stock, now,
                    stock > 0 and now / stock or 1)
            end
            if vehicle.spec_sowingMachine ~= nil and vehicle.soStockSeedUsageScale ~= nil then
                line = line .. string.format(" | seed scale stock %.2f, now %.2f", vehicle.soStockSeedUsageScale,
                    vehicle.spec_sowingMachine.seedUsageScale)
            end
            table.insert(lines, line)
        end
    end
    if #lines == 1 then
        table.insert(lines, "  no sprayer, spreader or seeder in this vehicle or attached to it")
    end
    local text = table.concat(lines, "\n")
    print(text)
    return "[StoreOptions] soUsageInfo written to the log"
end


-- -------------------------------------------------------------
-- Registration (at script load, before the store reads any vehicle)
-- -------------------------------------------------------------
local function register()
    if g_vehicleConfigurationManager == nil or VehicleConfigurationItem == nil then
        return
    end
    if g_vehicleConfigurationManager:getConfigurationDescByName(SoUsage.NAME) ~= nil then
        Logging.warning("%s another mod already uses the row name '%s'; Usage is disabled.", SoUsage.TAG, SoUsage.NAME)
        return
    end
    g_vehicleConfigurationManager:addConfigurationType(SoUsage.NAME, SoUsage.NAME, "storeOptions", SoUsageConfigItem)
    addConsoleCommand("soUsageInfo", "Store Options: usage of the sprayers / seeders in and behind your vehicle", "consoleUsageInfo", SoUsage)
    print(string.format("%s rows registered: %s (%s)", SoUsage.TAG, SoUsage.NAME, tostring(g_currentModName)))
end

register()
