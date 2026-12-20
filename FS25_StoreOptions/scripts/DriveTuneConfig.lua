-- =============================================================
-- DriveTuneConfig.lua  -  the three shop rows (Engine power, Top speed, Chassis)
-- =============================================================
-- How the rows exist without editing any vehicle XML:
--   1. addConfigurationType() registers each row as a real configuration type,
--      exactly like the game does for "motor", "wheel" or colours. The game then
--      handles saving, multiplayer sync and price for us.
--   2. When the game reads each vehicle's XML it finds no entries for our rows,
--      then calls our postLoad(), which fills the options in from code. Same
--      trick the game uses to generate tyre options (VehicleConfigurationItemWheel).
--
-- Shop rules worth knowing (ShopConfigScreen.lua):
--   * a row with fewer than two options is hidden (line 1228)
--   * an option with isSelectable = false is left out of the list entirely
--     (lines 1198-1212) - it is not greyed out, it just isn't there
-- =============================================================

-- Shared table: the other DriveTune scripts read the row names from here.
DriveTuneConfig = {}
DriveTuneConfig.MOD_NAME = g_currentModName
DriveTuneConfig.TAG = "[DriveTune]"

-- One entry per shop row. `name` is the internal id the savegame stores, so it
-- must never change once people have saves with it.
DriveTuneConfig.ROWS = {
    { name = "dtPower",   titleKey = "DT_config_power",   fallbackTitle = "Engine power" },
    { name = "dtSpeed",   titleKey = "DT_config_speed",   fallbackTitle = "Top speed" },
    { name = "dtChassis", titleKey = "DT_config_chassis", fallbackTitle = "Chassis" },
}

DriveTuneConfig.ROW_BY_NAME = {}
for _, row in ipairs(DriveTuneConfig.ROWS) do
    DriveTuneConfig.ROW_BY_NAME[row.name] = row
end

-- Engine power levels. `id` is the saveId written into the savegame: a word,
-- not a position, so levels can be added or reordered later without old saves
-- pointing at the wrong one. `factor` multiplies the stock torque curve.
DriveTuneConfig.POWER_LEVELS = {
    { id = "stock", label = nil,      factor = 1.00 },
    { id = "p10",   label = "+10%",   factor = 1.10 },
    { id = "p20",   label = "+20%",   factor = 1.20 },
    { id = "p30",   label = "+30%",   factor = 1.30 },
    { id = "p50",   label = "+50%",   factor = 1.50 },
    { id = "p75",   label = "+75%",   factor = 1.75 },
    { id = "p100",  label = "+100%",  factor = 2.00 },
    { id = "p200",  label = "+200%",  factor = 3.00 },
    { id = "p400",  label = "+400%",  factor = 5.00 },
    { id = "p800",  label = "+800%",  factor = 9.00 },
    { id = "p1500", label = "+1500%", factor = 16.00 },
}

-- Top speed: Auto (default, follows engine power), Stock, then fixed
-- percentages (Surfin, 2026-10-23). Percentages instead of mph targets because a
-- row's choice is saved and synced as a POSITION in this list, so the list must
-- be the same on every player's PC whatever units they use; "+50%" is.
-- The label shows the resulting speed in the player's own units.
DriveTuneConfig.SPEED_LEVELS = {
    { id = "auto",  textKey = "DT_level_auto" },
    { id = "stock", textKey = "DT_level_stock" },
    { id = "s10",   label = "+10%",  factor = 1.10 },
    { id = "s20",   label = "+20%",  factor = 1.20 },
    { id = "s30",   label = "+30%",  factor = 1.30 },
    { id = "s50",   label = "+50%",  factor = 1.50 },
    { id = "s75",   label = "+75%",  factor = 1.75 },
    { id = "s100",  label = "+100%", factor = 2.00 },
    { id = "s150",  label = "+150%", factor = 2.50 },
    { id = "s200",  label = "+200%", factor = 3.00 },
}

-- Chassis: Auto (default) picks Stock, Sport or Race from how far the vehicle
-- was pushed past stock. The strengths live in DriveTune.CHASSIS.
DriveTuneConfig.CHASSIS_LEVELS = {
    { id = "auto",  textKey = "DT_level_auto" },
    { id = "stock", textKey = "DT_level_stock" },
    { id = "sport", textKey = "DT_level_sport" },
    { id = "race",  textKey = "DT_level_race" },
}

-- How many store items received our rows; printed once in the log.
DriveTuneConfig.storeItemCount = 0


-- -------------------------------------------------------------
-- Reading engines out of a vehicle XML (for the shop labels)
-- -------------------------------------------------------------
local MOTOR_CONFIG = "vehicle.motorized.motorConfigurations.motorConfiguration"

-- 1,234 style thousands separators for the labels. 0.9.9.5: the game's own
-- I18N:formatNumber (gameSource2 I18N.lua:350-381, used by Vehicle.lua:4568),
-- which also uses the player's language's separator. It cuts decimals off, so
-- round first.
local function formatHp(hp)
    return g_i18n:formatNumber(math.floor(hp + 0.5), 0)
end


-- One Engine power option's text for an engine of engineHp: "+50% (776 hp)",
-- or "+1500% (8,000 hp max)" when the 8,000 hp ceiling holds it back. Shared
-- with the live label in DriveTuneShop.lua so both always read the same.
function DriveTuneConfig.powerOptionText(label, engineHp, factor)
    local hp = math.min(engineHp * factor, DriveTuneMath.MAX_HP)
    local maxText = ""
    if engineHp * factor > DriveTuneMath.MAX_HP then
        maxText = " max"
    end
    return string.format("%s (%s hp%s)", label, formatHp(hp), maxText)
end


-- One Top speed option's text for an engine whose stock top speed is
-- stockKmh: "+50% (59 mph)", or "+200% (100 mph max)" at the ceiling. In the
-- player's units; shared with the live label in DriveTuneShop.lua.
function DriveTuneConfig.speedOptionText(label, stockKmh, factor)
    local capKmh = DriveTuneMath.MAX_SPEED_MS * 3.6
    local kmh = math.min(stockKmh * factor, capKmh)
    local maxText = ""
    if stockKmh * factor > capKmh + 0.01 then
        maxText = " max"
    end
    return string.format("%s (%d %s%s)", label, math.floor(g_i18n:getSpeed(kmh) + 0.5), g_i18n:getSpeedMeasuringUnit(), maxText)
end


-- Real peak hp of engine number `index` (0 = first), read exactly the way
-- Motorized:loadMotor does (Motorized.lua:1446-1555): every value comes from
-- that engine's own entry, or from engine 0 when it doesn't set it. That is how
-- the Fendt 1042/1046/1050 inherit the 1038's curve and only change torqueScale.
local function engineHpFromXml(xmlFile, index)
    local key = string.format("%s(%d)", MOTOR_CONFIG, index)
    local fallbackKey = MOTOR_CONFIG .. "(0)"

    local maxRpm = ConfigurationUtil.getConfigurationValue(xmlFile, key, ".motor", "#maxRpm", 1800, fallbackKey)
    local torqueScale = ConfigurationUtil.getConfigurationValue(xmlFile, key, ".motor", "#torqueScale", 1, fallbackKey)

    local torqueBase = fallbackKey .. ".motor.torque"
    if xmlFile:hasProperty(key .. ".motor.torque(0)") then
        torqueBase = key .. ".motor.torque"
    end

    local points = {}
    local i = 0
    while true do
        local torqueKey = string.format("%s(%d)", torqueBase, i)
        local normRpm = xmlFile:getValue(torqueKey .. "#normRpm")
        local rpm
        if normRpm ~= nil then
            rpm = normRpm * maxRpm
        else
            rpm = xmlFile:getValue(torqueKey .. "#rpm")
        end
        local torque = xmlFile:getValue(torqueKey .. "#torque")
        if torque == nil or rpm == nil then
            break
        end
        table.insert(points, { rpm = rpm, torque = torque * torqueScale })
        i = i + 1
    end

    if #points == 0 then
        return nil
    end
    local kw = DriveTuneMath.peakPower(points)
    return DriveTuneMath.kwToHp(kw)
end


-- hp of every engine option the vehicle offers, or nil if it has no
-- motorConfigurations block (old-style XMLs: those get percentage labels only).
local function allEngineHp(xmlFile)
    local list = {}
    local index = 0
    while xmlFile:hasProperty(string.format("%s(%d)", MOTOR_CONFIG, index)) do
        local hp = engineHpFromXml(xmlFile, index)
        if hp == nil then
            return nil
        end
        table.insert(list, hp)
        index = index + 1
    end
    if #list == 0 then
        return nil
    end
    return list
end


-- -------------------------------------------------------------
-- The option class
-- -------------------------------------------------------------
-- Class(child, parent): DriveTuneConfigItem inherits everything from the
-- game's VehicleConfigurationItem, so it behaves like any other shop option.
DriveTuneConfigItem = {}
local DriveTuneConfigItem_mt = Class(DriveTuneConfigItem, VehicleConfigurationItem)

function DriveTuneConfigItem.new(configName, customMt)
    return DriveTuneConfigItem:superClass().new(configName, customMt or DriveTuneConfigItem_mt)
end


-- True when the vehicle XML has an engine. Same fallbacks Motorized uses.
local function xmlHasMotor(xmlFile)
    return xmlFile:hasProperty("vehicle.motorized.motorConfigurations.motorConfiguration(0)")
        or xmlFile:hasProperty("vehicle.motorized.motor")
        or xmlFile:hasProperty("vehicle.motor")
end


-- Builds one option and adds it to the row's list.
local function addItem(configurationItems, configName, baseKey, titleText, saveId, name, isDefault, isSelectable)
    local item = DriveTuneConfigItem.new(configName)
    item.name = name
    item.price = 0                       -- Paid mode prices it in SoPricing.lua, not here
    item.isDefault = isDefault
    item.isSelectable = isSelectable
    item.saveId = saveId
    -- The row heading shown in the shop. Set per option because the
    -- translation files may not be loaded yet when the row is registered.
    item.overwrittenTitle = titleText
    item.configKey = string.format("%s.%sConfiguration(%d)", baseKey, configName, #configurationItems)

    table.insert(configurationItems, item)
    item:setIndex(#configurationItems)
    return item
end


local function buildPowerRow(xmlFile, baseKey, configName, titleText, configurationItems)
    local engines = allEngineHp(xmlFile)
    local singleHp = (engines ~= nil and #engines == 1) and engines[1] or nil

    -- The weakest engine decides which levels exist: a level is offered while
    -- the level below it still leaves that engine under the 8,000 hp ceiling.
    -- Stronger engines are held at 8,000 hp when the vehicle loads.
    local weakestHp = nil
    if engines ~= nil then
        weakestHp = math.min(unpack(engines))
    end

    for i, level in ipairs(DriveTuneConfig.POWER_LEVELS) do
        local isSelectable = true
        if i > 1 and weakestHp ~= nil then
            local previous = DriveTuneConfig.POWER_LEVELS[i - 1]
            isSelectable = weakestHp * previous.factor < DriveTuneMath.MAX_HP
        end

        local text = level.label or g_i18n:getText("DT_level_stock")
        if singleHp ~= nil then
            -- One engine: the resulting hp is known now, so show it.
            text = DriveTuneConfig.powerOptionText(text, singleHp, level.factor)
        end
        -- Several engines: a plain percentage here; DriveTuneShop.lua rewrites
        -- it live for whichever engine is selected in the shop.

        local item = addItem(configurationItems, configName, baseKey, titleText, level.id, text, i == 1, isSelectable)
        item.dtFactor = level.factor
        -- Kept for the live label (DriveTuneShop.lua), which rewrites these texts
        -- for whichever engine is selected in the shop.
        item.dtLabel = level.label or g_i18n:getText("DT_level_stock")
        item.dtEngineHp = engines
    end
end


-- Stock top speed (km/h) of every engine option, each read with the same
-- fallback to engine 0 the game uses (the Fendt Mole's big engines set 88 km/h,
-- the stock ones inherit 63). Nil when the XML leaves top speed to the gearing.
local function allEngineSpeedKmh(xmlFile)
    local list = {}
    local fallbackKey = MOTOR_CONFIG .. "(0)"
    local index = 0
    while xmlFile:hasProperty(string.format("%s(%d)", MOTOR_CONFIG, index)) do
        local key = string.format("%s(%d)", MOTOR_CONFIG, index)
        local kmh = ConfigurationUtil.getConfigurationValue(xmlFile, key, ".motor", "#maxForwardSpeed", nil, fallbackKey)
        if kmh == nil or kmh <= 0 then
            return nil
        end
        table.insert(list, kmh)
        index = index + 1
    end
    if #list == 0 then
        return nil
    end
    return list
end


local function buildSpeedRow(xmlFile, baseKey, configName, titleText, configurationItems)
    local speeds = allEngineSpeedKmh(xmlFile)
    local firstKmh = speeds ~= nil and speeds[1] or nil
    local capKmh = DriveTuneMath.MAX_SPEED_MS * 3.6

    -- Like the power row: a percentage is offered while the level below it
    -- still leaves the SLOWEST engine under the 100 mph ceiling.
    local slowestKmh = nil
    if speeds ~= nil then
        slowestKmh = math.min(unpack(speeds))
    end

    local previousFactor = 1
    for i, level in ipairs(DriveTuneConfig.SPEED_LEVELS) do
        local isSelectable = true
        local text
        if level.factor == nil then
            -- Auto / Stock
            text = g_i18n:getText(level.textKey)
            if level.id == "stock" and firstKmh ~= nil then
                text = string.format("%s (%d %s)", text, math.floor(g_i18n:getSpeed(firstKmh) + 0.5), g_i18n:getSpeedMeasuringUnit())
            end
        else
            if slowestKmh ~= nil then
                isSelectable = slowestKmh * previousFactor < capKmh
            end
            text = level.label
            if firstKmh ~= nil then
                text = DriveTuneConfig.speedOptionText(level.label, firstKmh, level.factor)
            end
            previousFactor = level.factor
        end

        local item = addItem(configurationItems, configName, baseKey, titleText, level.id, text, i == 1, isSelectable)
        -- Kept for applying the level and for the live label (DriveTuneShop.lua).
        item.dtSpeedFactor = level.factor
        item.dtLabel = level.label or g_i18n:getText(level.textKey)
        item.dtEngineSpeedKmh = speeds
    end
end


-- Chassis row: a plain list of named options, Auto first.
local function buildNamedRow(xmlFile, baseKey, configName, titleText, configurationItems, levels)
    for i, level in ipairs(levels) do
        addItem(configurationItems, configName, baseKey, titleText, level.id, g_i18n:getText(level.textKey), i == 1, true)
    end
end


-- Called by the game once per store item and row, after it read the XML
-- (ConfigurationUtil.lua:514). configurationItems is the list of options the
-- XML produced, which for our rows is normally empty; we fill it in.
function DriveTuneConfigItem.postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
    -- A vehicle that declares these rows itself wins; never fight it.
    if #configurationItems > 0 then
        return
    end
    -- No engine, no tuning rows (trailers, implements, pallets...).
    if not xmlHasMotor(xmlFile) then
        return
    end

    local row = DriveTuneConfig.ROW_BY_NAME[configName]
    if row == nil then
        return
    end
    local titleText = g_i18n:getText(row.titleKey)

    if configName == "dtPower" then
        buildPowerRow(xmlFile, baseKey, configName, titleText, configurationItems)
        DriveTuneConfig.storeItemCount = DriveTuneConfig.storeItemCount + 1
    elseif configName == "dtSpeed" then
        buildSpeedRow(xmlFile, baseKey, configName, titleText, configurationItems)
    else
        buildNamedRow(xmlFile, baseKey, configName, titleText, configurationItems, DriveTuneConfig.CHASSIS_LEVELS)
    end

    -- Let the base class do its usual tidy-up (duplicate-name and saveId checks).
    DriveTuneConfigItem:superClass().postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
end


-- The option a vehicle has chosen in one row, or nil. The vehicle only stores
-- a position in the list; the store item holds the actual option objects.
-- 0.9.9.5: the lookup is the game's own ConfigurationUtil.getConfigItemByConfigId
-- (ConfigurationUtil.lua:75-87). It assumes the vehicle has a store item, so
-- that is checked first; shared with the StoreOptions files.
function DriveTuneConfig.getConfigItem(configFileName, configName, configId)
    if configId == nil or configFileName == nil or g_storeManager:getItemByXMLFilename(configFileName) == nil then
        return nil
    end
    return ConfigurationUtil.getConfigItemByConfigId(configFileName, configName, configId)
end


function DriveTuneConfig.getChosenItem(vehicle, configName)
    local index = vehicle.configurations ~= nil and vehicle.configurations[configName] or nil
    return DriveTuneConfig.getConfigItem(vehicle.configFileName, configName, index)
end


-- -------------------------------------------------------------
-- Registration: must run before the store reads any vehicle,
-- which is why it happens right here, when the script is loaded.
-- -------------------------------------------------------------
local function registerRows()
    if g_vehicleConfigurationManager == nil or VehicleConfigurationItem == nil then
        Logging.error("%s vehicle configuration system not available, shop rows disabled.", DriveTuneConfig.TAG)
        return
    end

    for _, row in ipairs(DriveTuneConfig.ROWS) do
        if g_vehicleConfigurationManager:getConfigurationDescByName(row.name) == nil then
            -- xmlKey "driveTune" means a vehicle COULD declare these rows itself
            -- under <vehicle><driveTune><dtPowerConfigurations>; none do.
            g_vehicleConfigurationManager:addConfigurationType(row.name, row.fallbackTitle, "driveTune", DriveTuneConfigItem)
        end
    end

    print(string.format("%s shop rows registered (%s)", DriveTuneConfig.TAG, DriveTuneConfig.MOD_NAME))
end

registerRows()
