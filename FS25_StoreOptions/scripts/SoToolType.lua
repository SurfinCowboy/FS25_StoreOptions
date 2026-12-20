-- =============================================================
-- SoToolType.lua  -  the Tool type row (0.9.13.0)
-- =============================================================
-- Surfin, 2026-11-16: "I want it to be a real plow. For the options, Stock,
-- Plow, Cultivator, Weeder. Obviously if the stock is a cultivator or weeder
-- then it doesn't show that entry." Free in both price modes, no On/Off
-- switch (Surfin's answers the same day). Plan: PLAN_0.9.13.0.md.
--
-- HOW IT WORKS (base game, References\gameSource2):
--   * A vehicle "type" is a list of parts (specializations). The game's
--     plow, cultivator and weeder types are all baseGroundTool plus ONE part:
--     plow / cultivator (+ridgeMarker, workMode, chainRollers) / weeder
--     (+cropRowAdjustedNodes); turnOnCultivator = cultivator + turnOnVehicle
--     (dataS vehicleTypes.xml).
--   * Right before the game locks the types (TypeManager:finalizeTypes) we
--     make copies of those four types with the one part swapped, e.g.
--     "soToolType_plow_from_cultivator". Built like TypeManager:addType builds
--     a type (TypeManager.lua:48-77) but without its source() call, which
--     would run the class file again. The game then finishes our copies like
--     any other type.
--   * The shop choice is set on the vehicle BEFORE its type is picked
--     (VehicleLoadingData.lua:419-425, and :443-450 on multiplayer clients),
--     and Vehicle:setType (Vehicle.lua:432-448) is the one place a type is
--     picked. We wrap it: with Plow / Cultivator / Weeder chosen, the vehicle
--     gets our copy. The workshop reloads the vehicle (ChangeVehicleConfigEvent
--     .lua:37-81), so a change there goes through the same place.
--   * Each work area names its function in the XML, e.g.
--     functionName="processCultivatorArea", and the game drops the area if the
--     vehicle has no such function (WorkArea.lua:257-265). Its label (type)
--     also comes from the XML (:233-234), and each part only works on areas
--     with its own label. So, before the work areas load (our option's
--     onPreLoad, Vehicle.lua:538, after the type's functions were copied onto
--     the vehicle at :486), the old function names point at the new part's
--     function and the areas get the new label. A real plow then: plowed
--     ground, the Plow part's AI setup, and plow contracts look for PLOW areas
--     (PlowMission.lua:14-16).
-- =============================================================

SoToolType = {}
SoToolType.TAG = "[StoreOptions]"
SoToolType.NAME = "soToolType"

-- The kinds, the part (specialization) that makes each, the function its
-- work areas run, and its text. saveId is what the savegame stores.
SoToolType.KINDS = {
    { kind = "plow",       part = "plow",       func = "processPlowArea",       text = "SO_toolType_plow" },
    { kind = "cultivator", part = "cultivator", func = "processCultivatorArea", text = "SO_toolType_cultivator" },
    { kind = "weeder",     part = "weeder",     func = "processWeederArea",     text = "SO_toolType_weeder" },
}

-- The game's own types that can change, and what each one is.
SoToolType.SOURCE_KIND = {
    plow = "plow",
    cultivator = "cultivator",
    turnOnCultivator = "cultivator",
    weeder = "weeder",
}

SoToolType.copies = {}   -- copies[sourceTypeName][kind] = the copied type entry
SoToolType.count = 0     -- store items with the row


local function kindInfo(kind)
    for _, info in ipairs(SoToolType.KINDS) do
        if info.kind == kind then
            return info
        end
    end
    return nil
end


-- -------------------------------------------------------------
-- The type copies (called last in DriveTuneMain's finalizeTypes hook)
-- -------------------------------------------------------------

local function makeCopy(typeManager, source, fromPart, toPart, copyName)
    local entry = {}
    for key, value in pairs(source) do
        entry[key] = value
    end
    entry.name = copyName
    entry.specializations = {}
    entry.specializationNames = {}
    entry.specializationsByName = {}
    entry.functions = {}
    entry.events = {}
    entry.eventListeners = {}
    typeManager.types[copyName] = entry

    for _, specName in ipairs(source.specializationNames) do
        local name = (specName == fromPart) and toPart or specName
        if not typeManager:addSpecialization(copyName, name) then
            typeManager.types[copyName] = nil
            return nil, "part " .. tostring(name) .. " could not be added"
        end
    end
    -- the game checks this for its own types before finalizing (TypeManager:validateTypes)
    for _, specName in ipairs(entry.specializationNames) do
        local spec = entry.specializationsByName[specName]
        if spec.prerequisitesPresent == nil or not spec.prerequisitesPresent(entry.specializations) then
            typeManager.types[copyName] = nil
            return nil, "part " .. specName .. " needs a part the new kind doesn't have"
        end
    end
    return entry
end


function SoToolType.makeTypes(typeManager)
    SoToolType.copies = {}
    local made, problems = 0, {}
    for sourceName, sourceKind in pairs(SoToolType.SOURCE_KIND) do
        local source = typeManager.types[sourceName]
        -- only the game's own types (a mod's own type may lean on its part in ways we can't see)
        if source ~= nil and (source.customEnvironment == nil or source.customEnvironment == "") then
            local fromPart = kindInfo(sourceKind).part
            for _, info in ipairs(SoToolType.KINDS) do
                if info.kind ~= sourceKind and source.specializationsByName[info.part] == nil then
                    local copyName = string.format("soToolType_%s_from_%s", info.kind, sourceName)
                    local entry, why = makeCopy(typeManager, source, fromPart, info.part, copyName)
                    if entry ~= nil then
                        SoToolType.copies[sourceName] = SoToolType.copies[sourceName] or {}
                        SoToolType.copies[sourceName][info.kind] = entry
                        made = made + 1
                    else
                        table.insert(problems, string.format("%s: %s", copyName, why))
                    end
                end
            end
        end
    end
    print(string.format("%s tool type: %d vehicle type copies made (plow / cultivator / weeder)", SoToolType.TAG, made))
    for _, line in ipairs(problems) do
        print(string.format("%s tool type: not made - %s", SoToolType.TAG, line))
    end
    SoToolType.installSetType()
end


-- -------------------------------------------------------------
-- Picking the type (Vehicle:setType)
-- -------------------------------------------------------------

-- The kind chosen in our row, or nil for Stock / no row.
function SoToolType.getChosenKind(configFileName, configurations)
    local configId = configurations ~= nil and configurations[SoToolType.NAME] or nil
    if configId == nil then
        return nil
    end
    local item = ConfigurationUtil.getConfigItemByConfigId(configFileName, SoToolType.NAME, configId)
    return item ~= nil and item.soKind or nil
end


-- Our copy for this vehicle, or nil (then the game's setType runs unchanged).
local function resolveType(vehicle, typeDef)
    local kind = SoToolType.getChosenKind(vehicle.configFileName, vehicle.configurations)
    if kind == nil then
        return nil
    end
    -- the type the game would use: the XML's, or its vehicleType option's (Vehicle.lua:436-446)
    local effective = typeDef
    local vtItem = ConfigurationUtil.getConfigItemByConfigId(vehicle.configFileName, "vehicleType", vehicle.configurations.vehicleType)
    if vtItem ~= nil and vtItem.vehicleType ~= nil then
        local vtType = g_vehicleTypeManager:getTypeByName(vtItem.vehicleType, vehicle.customEnvironment)
        if vtType ~= nil then
            effective = vtType
        end
    end
    local name = effective ~= nil and effective.name or "?"
    local copy = SoToolType.copies[name] ~= nil and SoToolType.copies[name][kind] or nil
    if copy == nil then
        print(string.format("%s %s: Tool type %s not possible with its type '%s' - loads as stock",
            SoToolType.TAG, tostring(vehicle.configFileName), kind, name))
        return nil
    end
    return copy, SoToolType.SOURCE_KIND[name], kind
end


function SoToolType.installSetType()
    if SoToolType.setTypeInstalled or Vehicle == nil or Vehicle.setType == nil then
        return
    end
    SoToolType.setTypeInstalled = true
    local original = Vehicle.setType
    Vehicle.setType = function(self, typeDef, ...)
        -- every vehicle in the game comes through here: leave at once unless our row is set
        if self.configurations == nil or self.configurations[SoToolType.NAME] == nil then
            return original(self, typeDef, ...)
        end
        local ok, copy, fromKind, toKind = pcall(resolveType, self, typeDef)
        if not ok then
            if not SoToolType.loggedError then
                SoToolType.loggedError = true
                Logging.error("%s tool type failed: %s", SoToolType.TAG, tostring(copy))
            end
            return original(self, typeDef, ...)
        end
        if copy == nil then
            return original(self, typeDef, ...)
        end
        self.soToolTypeFrom = fromKind
        self.soToolTypeTo = toKind
        SpecializationUtil.initSpecializationsIntoTypeClass(g_vehicleTypeManager, copy, self)
    end
end


-- -------------------------------------------------------------
-- Work areas (our option's onPreLoad, before any part's onLoad)
-- -------------------------------------------------------------

local function doNothing()
    return 0, 0
end


function SoToolType.prepareWorkAreas(vehicle)
    local target = kindInfo(vehicle.soToolTypeTo)
    if target == nil or type(vehicle[target.func]) ~= "function" then
        return
    end
    -- old function names in the XML point at the new part's function
    for _, info in ipairs(SoToolType.KINDS) do
        if info.kind ~= target.kind and vehicle[info.func] == nil then
            vehicle[info.func] = vehicle[target.func]
        end
    end
    -- a turning plow's share marks: nothing to do on a cultivator or weeder
    if target.kind ~= "plow" and vehicle.processPlowShareArea == nil then
        vehicle.processPlowShareArea = doNothing
    end

    -- the areas labelled plow / cultivator / weeder get the new label
    local targetLabel = WorkAreaType[string.upper(target.kind)]
    local labels = {}
    for _, info in ipairs(SoToolType.KINDS) do
        local label = WorkAreaType[string.upper(info.kind)]
        if label ~= nil then
            labels[label] = true
        end
    end
    vehicle.soToolTypeAreas = 0
    local original = vehicle.loadWorkAreaFromXML
    if targetLabel == nil or type(original) ~= "function" then
        return
    end
    vehicle.loadWorkAreaFromXML = function(self, workArea, xmlFile, key)
        local result = original(self, workArea, xmlFile, key)
        if result and labels[workArea.type] and workArea.type ~= targetLabel then
            workArea.type = targetLabel
            self.soToolTypeAreas = (self.soToolTypeAreas or 0) + 1
        end
        return result
    end
end


-- -------------------------------------------------------------
-- Which store items get the row
-- -------------------------------------------------------------

-- The tool's own kind if the row applies, else nil: its XML type, or any of
-- its vehicleType options (Horsch Tiger 8MT: cultivator / with fertilizer).
function SoToolType.ownKind(xmlFile)
    local handle = xmlFile ~= nil and xmlFile.handle or nil
    if handle == nil then
        return nil
    end
    local names = { getXMLString(handle, "vehicle#type") }
    local i = 0
    while true do
        local key = string.format("vehicle.vehicleTypeConfigurations.vehicleTypeConfiguration(%d)", i)
        if not hasXMLProperty(handle, key) then
            break
        end
        table.insert(names, getXMLString(handle, key .. "#vehicleType"))
        i = i + 1
    end
    for _, name in pairs(names) do
        if name ~= nil and SoToolType.copies[name] ~= nil then
            return SoToolType.SOURCE_KIND[name]
        end
    end
    return nil
end


-- -------------------------------------------------------------
-- The option class
-- -------------------------------------------------------------
-- Savegame: <configuration name="soToolType" id="plow" isActive="true"/>
SoToolTypeConfigItem = {}
local SoToolTypeConfigItem_mt = Class(SoToolTypeConfigItem, VehicleConfigurationItem)

function SoToolTypeConfigItem.new(configName, customMt)
    return SoToolTypeConfigItem:superClass().new(configName, customMt or SoToolTypeConfigItem_mt)
end


function SoToolTypeConfigItem.postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
    if #configurationItems > 0 or configName ~= SoToolType.NAME then
        return
    end
    local own = SoToolType.ownKind(xmlFile)
    if own == nil then
        return
    end

    local title = g_i18n:getText("SO_config_toolType")
    local options = { { saveId = "stock", name = g_i18n:getText("SO_value_stock"), isDefault = true } }
    for _, info in ipairs(SoToolType.KINDS) do
        if info.kind ~= own then
            table.insert(options, { saveId = info.kind, name = g_i18n:getText(info.text), kind = info.kind })
        end
    end
    for i, option in ipairs(options) do
        local item = SoToolTypeConfigItem.new(configName)
        item.name = option.name
        item.price = 0   -- free in both price modes (Surfin, 2026-11-16)
        item.isDefault = option.isDefault == true
        item.isSelectable = true
        item.saveId = option.saveId
        item.overwrittenTitle = title
        item.configKey = string.format("%s.%sConfiguration(%d)", baseKey, configName, i - 1)
        item.soKind = option.kind   -- nil = Stock
        table.insert(configurationItems, item)
        item:setIndex(#configurationItems)
    end
    SoToolType.count = SoToolType.count + 1

    SoToolTypeConfigItem:superClass().postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
end


-- Vehicle.lua:538 - after the type's functions are on the vehicle, before
-- any part reads the XML.
function SoToolTypeConfigItem:onPreLoad(vehicle, configId)
    SoToolTypeConfigItem:superClass().onPreLoad(self, vehicle, configId)
    if vehicle.soToolTypeTo ~= nil then
        SoToolType.prepareWorkAreas(vehicle)
    end
end


function SoToolTypeConfigItem:onPostLoad(vehicle, configId)
    SoToolTypeConfigItem:superClass().onPostLoad(self, vehicle, configId)
    if vehicle.soToolTypeTo ~= nil then
        local name = vehicle.getFullName ~= nil and vehicle:getFullName() or tostring(vehicle.configFileName)
        print(string.format("%s %s: tool type %s -> %s (type %s), %d work area(s) relabelled",
            SoToolType.TAG, name, tostring(vehicle.soToolTypeFrom), vehicle.soToolTypeTo,
            tostring(vehicle.typeName), vehicle.soToolTypeAreas or 0))
    end
end


-- -------------------------------------------------------------
-- Registration (at script load, before the store reads any vehicle)
-- -------------------------------------------------------------
local function register()
    if g_vehicleConfigurationManager == nil or VehicleConfigurationItem == nil then
        return
    end
    if g_vehicleConfigurationManager:getConfigurationDescByName(SoToolType.NAME) ~= nil then
        Logging.warning("%s another mod already uses the row name '%s'; Tool type is disabled.", SoToolType.TAG, SoToolType.NAME)
        return
    end
    g_vehicleConfigurationManager:addConfigurationType(SoToolType.NAME, SoToolType.NAME, "storeOptions", SoToolTypeConfigItem)
    print(string.format("%s rows registered: %s (%s)", SoToolType.TAG, SoToolType.NAME, tostring(g_currentModName)))
end

register()
