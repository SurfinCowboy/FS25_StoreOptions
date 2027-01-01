-- =============================================================
-- SoCropTank.lua  -  a crop tank for spout-only harvesters (0.9.9.4)
-- =============================================================
-- Surfin (2026-11-10): "is there a way to add a crop tank onto forage
-- harvesters" - in Store Options (a machine property picked in the shop).
-- Decided with Surfin: a typed row in liters, empty = no tank (stock); free;
-- part of the Capacity & unloading module.
-- 0.9.11.1 (Surfin, 2026-11-15): every spout-only harvester, not just forage
-- harvesters (Dewulf P3K Profi, ZKIVSE, CASE IH Austoft 8800), but never a
-- pallet filler (Dewulf GCCI, P3CL Profi).
--
-- HOW (base game 1.25, References\gameSource):
--   * A spout-only harvester is a Combine whose crop fill unit has NO capacity in
--     its XML, which means unlimited (FillUnit.lua :1776, default math.huge).
--   * Combine:onPostLoad then calls it a "buffer combine" (Combine.lua :296):
--     crop goes straight out of the spout and is lost without a trailer.
--   * Giving that fill unit a real capacity while it loads (our
--     loadFillUnitFromXML hook, the same moment Custom capacity uses) makes the
--     game treat it as a combine WITH a tank: crop collects, the spout empties
--     it into a trailer underneath, a full tank stops harvesting, folding is
--     blocked with crop inside (:1729).
--   * The XML hides that fill unit on the HUD (showOnHud / showOnInfoHud
--     false), so we show it (:1903-1904).
--   * Weight follows the Cargo weight setting, counted as if a 5,000 l tank had
--     been enlarged (see REFERENCE_LITERS).
-- =============================================================

SoCropTank = {}
SoCropTank.TAG = "[StoreOptions]"
SoCropTank.NAME = "soCropTank"
SoCropTank.MIN_LITERS = 1000
SoCropTank.REFERENCE_LITERS = 5000   -- weight: a tank up to this weighs fully; above, Cargo weight applies
SoCropTank.count = 0


-- -------------------------------------------------------------
-- Which store items get the row
-- -------------------------------------------------------------

-- True when the vehicle type fills its own pallets (the base-game
-- specialization "palletFiller", vehicleTypes.xml type
-- attachableCombinePalletFiller: Dewulf GCCI and P3CL Profi). Its pallet is its
-- tank, and PalletFiller expects the crop to come straight through, so no crop
-- tank. Looked up by name (typeEntry.specializationsByName, the table
-- SpecializationUtil.initSpecializationsIntoTypeClass hands every vehicle).
local function isPalletFillerType(typeEntry)
    return typeEntry ~= nil and typeEntry.specializationsByName ~= nil
        and typeEntry.specializationsByName.palletFiller ~= nil
end


-- Every vehicle type a store item can load as. A vehicleType configuration
-- replaces the XML's type (Vehicle:setType, Vehicle.lua 1.25 :533-551); when
-- configuration sets pick it (the P3CL Profi's set picks index 2 =
-- attachableCombinePalletFiller of the shared p3Profi.xml), only those count.
local function possibleTypeNames(handle)
    local rootType = getXMLString(handle, "vehicle#type")
    local configTypes = {}
    local i = 0
    while hasXMLProperty(handle, string.format("vehicle.vehicleTypeConfigurations.vehicleTypeConfiguration(%d)", i)) do
        configTypes[i + 1] = getXMLString(handle,
            string.format("vehicle.vehicleTypeConfigurations.vehicleTypeConfiguration(%d)#vehicleType", i)) or rootType
        i = i + 1
    end
    if #configTypes == 0 then
        return { rootType }
    end
    local picked = {}
    local s = 0
    while hasXMLProperty(handle, string.format("vehicle.configurationSets.configurationSet(%d)", s)) do
        local c = 0
        while true do
            local key = string.format("vehicle.configurationSets.configurationSet(%d).configuration(%d)", s, c)
            if not hasXMLProperty(handle, key) then
                break
            end
            if getXMLString(handle, key .. "#name") == "vehicleType" then
                local index = getXMLInt(handle, key .. "#index")
                if index ~= nil and configTypes[index] ~= nil then
                    table.insert(picked, configTypes[index])
                end
            end
            c = c + 1
        end
        s = s + 1
    end
    return #picked > 0 and picked or configTypes
end


-- Is this setup of the store item a pallet filler? For a caller that has no vehicle
-- yet (SoContractApi); apply() asks the vehicle itself.
function SoCropTank.isPalletFillerSetup(storeItem, configurations)
    local typeItems = storeItem.configurations ~= nil and storeItem.configurations.vehicleType or nil
    local chosen = typeItems ~= nil and typeItems[configurations.vehicleType or 1] or nil
    if chosen == nil or chosen.vehicleType == nil or g_vehicleTypeManager == nil then
        return false
    end
    return isPalletFillerType(g_vehicleTypeManager:getTypeByName(chosen.vehicleType, storeItem.customEnvironment))
end


-- True when every type this store item can be is a pallet filler.
local function isOnlyPalletFiller(handle, customEnvironment)
    if g_vehicleTypeManager == nil then
        return false
    end
    for _, typeName in ipairs(possibleTypeNames(handle)) do
        if typeName ~= nil and not isPalletFillerType(g_vehicleTypeManager:getTypeByName(typeName, customEnvironment)) then
            return false
        end
    end
    return true
end


-- The crop fill unit number of a spout-only harvester (a Combine whose crop
-- unit has no capacity in any tank setup), or nil.
-- 0.9.11.1 (Surfin, 2026-11-15): any such harvester, not only the
-- "forageHarvester" crop group: forage harvesters, the Dewulf P3K Profi and
-- ZKIVSE (beetroot / carrot / parsnip) and the CASE IH Austoft 8800 (sugar
-- cane). Pallet fillers stay out (GCCI, P3CL Profi). Survey of base game, DLC
-- and Surfin's mods folder in PLAN_0.9.11.0.md part C.
function SoCropTank.readCropUnit(xmlFile, customEnvironment)
    local handle = xmlFile.handle
    if handle == nil or not hasXMLProperty(handle, "vehicle.combine") then
        return nil
    end
    local typeEntry = SoWorkSpeed ~= nil and SoWorkSpeed.getTypeEntry(xmlFile, customEnvironment) or nil
    if Combine == nil or typeEntry == nil or typeEntry.specializations == nil
        or not SpecializationUtil.hasSpecialization(Combine, typeEntry.specializations) then
        return nil
    end
    if isOnlyPalletFiller(handle, customEnvironment) then
        return nil
    end
    local unit = getXMLInt(handle, "vehicle.combine#fillUnitIndex") or 1
    local function isUnlimited(unitKey)
        return hasXMLProperty(handle, unitKey) and getXMLFloat(handle, unitKey .. "#capacity") == nil
    end
    local c = 0
    local found = false
    while hasXMLProperty(handle, string.format("vehicle.fillUnit.fillUnitConfigurations.fillUnitConfiguration(%d)", c)) do
        if isUnlimited(string.format("vehicle.fillUnit.fillUnitConfigurations.fillUnitConfiguration(%d).fillUnits.fillUnit(%d)", c, unit - 1)) then
            found = true
        end
        c = c + 1
    end
    if c == 0 and isUnlimited(string.format("vehicle.fillUnit.fillUnits.fillUnit(%d)", unit - 1)) then
        found = true
    end
    return found and unit or nil
end


-- -------------------------------------------------------------
-- The option class (one typed value: { liters })
-- -------------------------------------------------------------
-- Savegame: <configuration name="soCropTank" id="value" isActive="true" soLiters="20000"/>
SoCropTankConfigItem = {}
local SoCropTankConfigItem_mt = Class(SoCropTankConfigItem, VehicleConfigurationItem)

function SoCropTankConfigItem.new(configName, customMt)
    return SoCropTankConfigItem:superClass().new(configName, customMt or SoCropTankConfigItem_mt)
end


function SoCropTankConfigItem.postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
    if #configurationItems > 0 or configName ~= SoCropTank.NAME then
        return
    end
    local unit = SoCropTank.readCropUnit(xmlFile, customEnvironment)
    if unit == nil then
        return
    end
    local item = SoCropTankConfigItem.new(configName)
    item.name = g_i18n:getText("SO_config_cropTank")
    item.price = 0
    item.isDefault = true
    item.isSelectable = true
    item.saveId = "value"
    item.overwrittenTitle = item.name
    item.configKey = string.format("%s.%sConfiguration(0)", baseKey, configName)
    item.soCropUnit = unit

    table.insert(configurationItems, item)
    item:setIndex(#configurationItems)
    SoCropTank.count = SoCropTank.count + 1

    SoCropTankConfigItem:superClass().postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
end


function SoCropTankConfigItem:saveToXMLFile(xmlFile, key, isActive, configurationData)
    SoCropTankConfigItem:superClass().saveToXMLFile(self, xmlFile, key, isActive, configurationData)
    if configurationData ~= nil and configurationData.liters ~= nil then
        xmlFile:setValue(key .. "#soLiters", configurationData.liters)
    end
end


function SoCropTankConfigItem:loadFromSavegameXMLFile(xmlFile, key, configurationData)
    SoCropTankConfigItem:superClass().loadFromSavegameXMLFile(self, xmlFile, key, configurationData)
    configurationData.liters = xmlFile:getValue(key .. "#soLiters")
end


-- Multiplayer sync. Must read exactly what was written, in the same order.
function SoCropTankConfigItem:writeToStream(streamId, connection, configurationData)
    streamWriteFloat32(streamId, configurationData ~= nil and configurationData.liters or 0)
end


function SoCropTankConfigItem:readFromStream(streamId, connection, configurationData)
    configurationData.liters = streamReadFloat32(streamId)
end


function SoCropTankConfigItem:hasDataChanged(configurationData1, configurationData2)
    local a = configurationData1 ~= nil and configurationData1.liters or 0
    local b = configurationData2 ~= nil and configurationData2.liters or 0
    return math.abs(a - b) > 0.5
end


function SoCropTankConfigItem.registerSavegameXMLPaths(schema, basePath)
    SoCropTankConfigItem:superClass().registerSavegameXMLPaths(schema, basePath)
    schema:register(XMLValueType.FLOAT, basePath .. "#soLiters", "StoreOptions crop tank size in liters (0 = none)")
end


-- -------------------------------------------------------------
-- Looking the value up
-- -------------------------------------------------------------

-- The chosen crop tank size in liters (0 = none, the stock spout-only machine).
function SoCropTank.getLiters(configurations, configurationData)
    if configurations == nil or configurationData == nil then
        return 0
    end
    local configId = configurations[SoCropTank.NAME]
    local data = configurationData[SoCropTank.NAME]
    if configId == nil or data == nil or data[configId] == nil then
        return 0
    end
    return data[configId].liters or 0
end


function SoCropTank.isModuleOn()
    return SoSettings == nil or SoSettings.isCapacityOn()
end


-- "" / "0" / "none" -> 0; "20000" / "20,000 l" -> 20000; nil when it isn't a number.
function SoCropTank.parse(text)
    local s = string.lower(tostring(text or ""))
    s = string.gsub(s, "%s+", "")
    s = string.gsub(s, "[,']", "")
    s = string.gsub(s, "l$", "")
    if s == "" or s == "none" or s == "0" then
        return 0
    end
    local value = tonumber(s)
    if value == nil or value < 0 then
        return nil
    end
    return value
end


-- Within limits; also says whether it had to be changed.
function SoCropTank.clamp(liters)
    if liters <= 0 then
        return 0, false
    end
    local clamped = math.max(SoCropTank.MIN_LITERS, math.min(SoValueConfig.MAX_LITERS, liters))
    return clamped, clamped ~= liters
end


-- -------------------------------------------------------------
-- The shop row (shares the typed-row code in SoValueConfig.lua)
-- -------------------------------------------------------------

local KIND = { configName = SoCropTank.NAME }
KIND.allowed = SoValueConfig.characterSet("0123456789,.' lLnoeNOE")

function KIND.isOn()
    return SoCropTank.isModuleOn()
end

function KIND.hasRow(item)
    return item.soCropUnit ~= nil
end

local function shopLiters(screen)
    return SoCropTank.getLiters(screen.configurations, screen.configurationData)
end

-- "None (stock)" or "20,000 l".
function KIND.rowText(screen, row)
    local liters = shopLiters(screen)
    if liters <= 0 then
        return g_i18n:getText("SO_value_noTank")
    end
    return g_i18n:formatVolume(liters, 0)
end

function KIND.editText(screen, row)
    local liters = shopLiters(screen)
    return liters > 0 and tostring(math.floor(liters + 0.5)) or ""
end

function KIND.prompt(screen, row)
    return g_i18n:getText("SO_prompt_cropTank")
end

function KIND.priceExtra(screen)
    return 0   -- free (Surfin, 2026-11-10)
end

function KIND.apply(screen, row, text)
    local liters = SoCropTank.parse(text)
    if liters == nil then
        SoValueConfig.updateRowTexts(screen)
        InfoDialog.show(g_i18n:getText("SO_error_cropTank"))
        return
    end
    local clamped, wasClamped = SoCropTank.clamp(liters)
    SoValueConfig.setShopData(screen, SoCropTank.NAME, { liters = clamped })
    SoValueConfig.refreshShop(screen)
    print(string.format("%s shop: crop tank typed '%s' -> %d l", SoCropTank.TAG, tostring(text), math.floor(clamped + 0.5)))
    if wasClamped then
        InfoDialog.show(string.format(g_i18n:getText("SO_info_cropTankClamped"),
            g_i18n:formatVolume(SoCropTank.MIN_LITERS, 0), g_i18n:formatVolume(SoValueConfig.MAX_LITERS, 0),
            g_i18n:formatVolume(clamped, 0)))
    end
end

SoValueConfig.ROW_KINDS[SoCropTank.NAME] = KIND


-- -------------------------------------------------------------
-- The vehicle side (called from StoreOptions.loadFillUnitFromXML)
-- -------------------------------------------------------------

-- Right after the game read fill unit `index`: if it is this harvester's
-- crop unit and a tank was chosen, give it that size. Never on a pallet
-- filler: the type it really loads as (vehicleType configuration included,
-- Vehicle:setType) is checked here too, in case the shop let one through.
function SoCropTank.apply(vehicle, entry, index)
    if not SoCropTank.isModuleOn() or entry.capacity ~= math.huge or isPalletFillerType(vehicle) then
        return
    end
    local item = SoValueConfig.getConfigItem(vehicle.configFileName, SoCropTank.NAME)
    if item == nil or item.soCropUnit ~= index then
        return
    end
    local liters = SoCropTank.getLiters(vehicle.configurations, vehicle.configurationData)
    if liters <= 0 then
        return
    end
    entry.capacity = liters
    entry.defaultCapacity = liters
    entry.ignoreFillLimit = true
    entry.showOnHud = true
    entry.showOnInfoHud = true
    -- Cargo weight setting: up to REFERENCE_LITERS it weighs fully; a bigger
    -- tank counts as that one enlarged (StoreOptions.getAdditionalComponentMass).
    if liters > SoCropTank.REFERENCE_LITERS then
        entry.soStockCapacity = SoCropTank.REFERENCE_LITERS
        vehicle.soHasEnlargedTank = true
    end
    vehicle.soCropTankLiters = liters
end


-- -------------------------------------------------------------
-- Registration (at script load, before the store reads any vehicle)
-- -------------------------------------------------------------
local function register()
    if g_vehicleConfigurationManager == nil or VehicleConfigurationItem == nil then
        return
    end
    if g_vehicleConfigurationManager:getConfigurationDescByName(SoCropTank.NAME) ~= nil then
        Logging.warning("%s another mod already uses the row name '%s'; Crop tank is disabled.", SoCropTank.TAG, SoCropTank.NAME)
        return
    end
    g_vehicleConfigurationManager:addConfigurationType(SoCropTank.NAME, SoCropTank.NAME, "storeOptions", SoCropTankConfigItem)
    print(string.format("%s rows registered: %s (%s)", SoCropTank.TAG, SoCropTank.NAME, tostring(g_currentModName)))
end

register()
