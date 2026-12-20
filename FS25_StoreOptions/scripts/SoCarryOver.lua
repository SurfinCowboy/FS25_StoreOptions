-- =============================================================
-- SoCarryOver.lua  -  take over the old mods' choices (StoreOptions)
-- =============================================================
-- Surfin (2026-11-07): carry over what FS25_adjustableFillLevelAdvanced,
-- FS25_AdjustableUnloadingSpeed and (0.9.7.0) FS25_adjustWorkingSpeed set, so
-- all three can be removed without losing anything.
--
-- WHERE: ConfigurationUtil.loadConfigurationsFromXMLFile (ConfigurationUtil
-- .lua:190-258) reads every saved <configuration> line of a vehicle, before
-- the vehicle loads (VehicleLoadingData.lua:146). Lines whose name no mod
-- registered are skipped (:202-203) - but they are still in the file at that
-- moment, until the next save drops them. Right after the game has read the
-- lines it knows, we read the two old ones and fill in our rows. The vehicle
-- then loads with our values, so the tank, the cargo pile and the unloading
-- speed are right from the start.
--
-- RULES (agreed with Surfin, 2026-11-07):
--   * Ours wins: an old value is only used while our row is at its default
--     (Custom capacity x1, Unloading speed Auto).
--   * The old unloading mod's id 3 is its own default ("1x (Default)"), never
--     picked by the player, so it stays on Auto.
--   * Carried values are marked bought, like any option the vehicle owns.
--   * Also runs while an old mod is still installed: our rows get filled but
--     stay switched off until that mod is removed (StoreOptions.lua).
--   * No "first start" flag needed: after one save the old lines are gone.
--
-- The old lists, read from the old mods' own XML (Surfin asked us to look):
--   adjustableFillLevelAdvancedConfigurations.xml: Standard, 1.5X, 2X, 3X, 4X, 6X, 8X, 10X
--   adjustableUnloadingSpeedConfigurations.xml:    0.5x, 0.75x, 1x (Default), 1.5x, 2x, 3x, 5x, 10x
-- Neither sets saveIds, so their saved ids are the positions "1" to "8".
-- =============================================================

SoCarryOver = {}
SoCarryOver.TAG = "[StoreOptions]"

SoCarryOver.OLD_CAPACITY_NAME = "adjustableFillLevel"
SoCarryOver.OLD_CAPACITY_FACTORS = {
    ["1"] = 1, ["2"] = 1.5, ["3"] = 2, ["4"] = 3, ["5"] = 4, ["6"] = 6, ["7"] = 8, ["8"] = 10,
}

SoCarryOver.OLD_UNLOADING_NAME = "adjustableUnloadingSpeed"
-- Old id -> our Unloading speed saveId (SoValueConfig.DISCHARGE_OPTIONS).
-- "3" is missing on purpose: it was the old mod's default, so it stays Auto.
SoCarryOver.OLD_UNLOADING_SAVE_IDS = {
    ["1"] = "x0.5", ["2"] = "x0.75", ["4"] = "x1.5", ["5"] = "x2", ["6"] = "x3", ["7"] = "x5", ["8"] = "x10",
}

-- FS25_adjustWorkingSpeed (0.9.7.0): adjustWorkingSpeedConfigurations.xml
-- lists -10 to +10 km/h in 1 km/h steps, saved as ids "1" to "21"; "11" is
-- its Standard (no change). Id N = (N - 11) km/h added to the stock speed.
SoCarryOver.OLD_WORKSPEED_NAME = "adjustWorkingSpeed"
SoCarryOver.OLD_WORKSPEED_STANDARD = 11


-- The active old lines of one vehicle: { adjustableFillLevel = "6", ... }.
local function readOldLines(xmlFile, key)
    local found = {}
    for _, configKey in xmlFile:iterator(key) do
        local name = xmlFile:getValue(configKey .. "#name")
        if name == SoCarryOver.OLD_CAPACITY_NAME or name == SoCarryOver.OLD_UNLOADING_NAME or name == SoCarryOver.OLD_WORKSPEED_NAME then
            if xmlFile:getValue(configKey .. "#isActive", true) then
                found[name] = tostring(xmlFile:getValue(configKey .. "#id"))
            end
        end
    end
    return found
end


local function markBought(boughtConfigurations, configName, index)
    boughtConfigurations[configName] = boughtConfigurations[configName] or {}
    boughtConfigurations[configName][index] = true
end


-- Fills our rows from the old lines. Returns a list of what happened, for the log.
function SoCarryOver.apply(configFileName, xmlFile, key, configurations, boughtConfigurations, configurationData)
    local found = readOldLines(xmlFile, key)
    if found[SoCarryOver.OLD_CAPACITY_NAME] == nil and found[SoCarryOver.OLD_UNLOADING_NAME] == nil
        and found[SoCarryOver.OLD_WORKSPEED_NAME] == nil then
        return nil
    end
    local storeItem = g_storeManager:getItemByXMLFilename(configFileName)
    if storeItem == nil or configurations == nil then
        return nil
    end
    local storeConfigs = storeItem.configurations or {}
    local notes = {}

    -- Capacity
    local oldCapacityId = found[SoCarryOver.OLD_CAPACITY_NAME]
    local factor = oldCapacityId ~= nil and SoCarryOver.OLD_CAPACITY_FACTORS[oldCapacityId] or nil
    if factor ~= nil and factor ~= 1 then
        local name = SoValueConfig.CAPACITY
        local items = storeConfigs[name]
        if items == nil or items[1] == nil then
            table.insert(notes, string.format("capacity %s skipped (no Custom capacity row on this vehicle)", SoValueConfig.formatFactor(factor)))
        else
            local current = SoValueConfig.getValueFrom(configurations, configurationData, name, 1)
            if math.abs(current - 1) < 0.0001 then
                configurations[name] = 1
                markBought(boughtConfigurations, name, 1)
                configurationData[name] = configurationData[name] or {}
                configurationData[name][1] = configurationData[name][1] or {}
                configurationData[name][1].factor = factor
                table.insert(notes, string.format("capacity %s (Adjustable Fill Level id %s)", SoValueConfig.formatFactor(factor), oldCapacityId))
            else
                table.insert(notes, string.format("capacity kept at our %s (old id %s ignored)", SoValueConfig.formatFactor(current), oldCapacityId))
            end
        end
    end

    -- Unloading speed
    local oldUnloadingId = found[SoCarryOver.OLD_UNLOADING_NAME]
    local saveId = oldUnloadingId ~= nil and SoCarryOver.OLD_UNLOADING_SAVE_IDS[oldUnloadingId] or nil
    if saveId ~= nil then
        local name = SoValueConfig.DISCHARGE
        local items = storeConfigs[name]
        local targetIndex = nil
        for index, item in ipairs(items or {}) do
            if item.saveId == saveId then
                targetIndex = index
            end
        end
        if targetIndex == nil then
            table.insert(notes, string.format("unloading %s skipped (no Unloading speed row on this vehicle)", saveId))
        else
            local currentIndex = configurations[name]
            local currentItem = currentIndex ~= nil and items[currentIndex] or nil
            if currentItem == nil or currentItem.soDischarge == SoValueConfig.AUTO then
                configurations[name] = targetIndex
                markBought(boughtConfigurations, name, targetIndex)
                table.insert(notes, string.format("unloading %s (Adjustable Unloading Speed id %s)", saveId, oldUnloadingId))
            else
                table.insert(notes, string.format("unloading kept at our %s (old id %s ignored)", tostring(currentItem.saveId), oldUnloadingId))
            end
        end
    end

    -- Working speed
    local oldSpeedId = found[SoCarryOver.OLD_WORKSPEED_NAME]
    local oldSpeedNumber = tonumber(oldSpeedId)
    if oldSpeedNumber ~= nil and oldSpeedNumber ~= SoCarryOver.OLD_WORKSPEED_STANDARD and SoWorkSpeed ~= nil then
        local name = SoWorkSpeed.NAME
        local kmh = oldSpeedNumber - SoCarryOver.OLD_WORKSPEED_STANDARD
        local items = storeConfigs[name]
        if items == nil or items[1] == nil then
            table.insert(notes, string.format("working speed %+d km/h skipped (no Working speed row on this vehicle)", kmh))
        else
            local current = SoWorkSpeed.getData(configurations, configurationData)
            if SoWorkSpeed.isStock(current) then
                configurations[name] = 1
                markBought(boughtConfigurations, name, 1)
                configurationData[name] = configurationData[name] or {}
                configurationData[name][1] = { mode = "add", kmh = kmh }
                table.insert(notes, string.format("working speed %+d km/h (Adjust Working Speed id %s)", kmh, oldSpeedId))
            else
                table.insert(notes, string.format("working speed kept at ours (old id %s ignored)", oldSpeedId))
            end
        end
    end

    if #notes == 0 then
        return nil
    end
    return string.format("%s carry-over: %s: %s", SoCarryOver.TAG, tostring(storeItem.name), table.concat(notes, ", "))
end


-- Our wrap. Written out by hand (not Utils.overwrittenFunction) because this
-- is a plain function, not a method: the game calls it as
-- ConfigurationUtil.loadConfigurationsFromXMLFile(configFileName, xmlFile, key).
local baseLoadConfigurations = ConfigurationUtil.loadConfigurationsFromXMLFile
ConfigurationUtil.loadConfigurationsFromXMLFile = function(configFileName, xmlFile, key)
    local configurations, boughtConfigurations, configurationData = baseLoadConfigurations(configFileName, xmlFile, key)

    local ok, result = pcall(SoCarryOver.apply, configFileName, xmlFile, key, configurations, boughtConfigurations, configurationData)
    if not ok then
        if not SoCarryOver.loggedError then
            SoCarryOver.loggedError = true
            Logging.error("%s carry-over failed: %s", SoCarryOver.TAG, tostring(result))
        end
    elseif result ~= nil then
        print(result)
    end

    return configurations, boughtConfigurations, configurationData
end
