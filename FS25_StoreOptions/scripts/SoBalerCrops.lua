-- =============================================================
-- SoBalerCrops.lua  -  stationary balers take every crop that has a bale
-- =============================================================
-- (0.9.9.8, Surfin 2026-11-14.) A stationary baler such as the Goeweil
-- Vario-Master lists the crops it accepts by hand in its XML (straw, hay,
-- grass, chaff, cut sugar beet, forage). The game and the map know bales for
-- more crops in the same sizes (silage; on NF Marsch also alfalfa, clover,
-- hemp ...). Here we add those to the baler's bale chamber and bunker.
--
-- Nothing is typed in: we ASK THE GAME which crops have a bale, with the same
-- function the baler itself uses when its crop changes
-- (Baler:onChangedFillType, Baler.lua:1507 -> BaleManager:getBaleIndex,
-- BaleManager.lua:359-387). So another map gives another list.
--
-- Two rules, both read from the game's code:
--   * A crop must have a bale in EVERY size the baler can make. With no bale
--     for the chosen size the chamber's capacity becomes 0 and no bale is
--     ever made (Baler.lua:1507-1527, BaleManager.lua:493-506). This is why
--     wood chips stay out of the Vario-Master: their bale exists at 1.25 m
--     only, not at 1.50 m.
--   * Stationary balers only. On a baler with a pickup, the game copies the
--     chamber's crops into its pickup list (Baler:onPostLoad, Baler.lua:
--     685-689), so it would start collecting those crops off the ground.
--
-- Called from StoreOptions:onLoad, which runs after Baler:onLoad: the bale
-- sizes (spec.baleTypes) are known by then, and "does this tank take this
-- crop" is looked up in the tank's list each time it is asked
-- (FillUnit.lua:970-974, 1017-1029), so adding to the list is enough.
-- =============================================================

SoBalerCrops = {}


-- Is this a stationary baler (vehicle type "balerStationary" or one built on it)?
local function isStationaryBaler(vehicle)
    return BalerStationary ~= nil and vehicle.spec_baler ~= nil
        and SpecializationUtil.hasSpecialization(BalerStationary, vehicle.specializations)
end


-- Every crop that appears in any bale the game has loaded (base game, map
-- and mods), as a set: crop index -> true.
local function cropsWithAnyBale()
    local crops = {}
    for _, bale in ipairs(g_baleManager.bales or {}) do
        for _, data in ipairs(bale.fillTypes or {}) do
            crops[data.fillTypeIndex] = true
        end
    end
    return crops
end


-- How many of the baler's sizes have a bale for this crop.
-- customEnvironment = the mod the baler comes from (nil for the base game);
-- the game looks in that mod's own bales first (BaleManager.lua:359-387).
local function countSizesWithBale(customEnvironment, baleTypes, crop)
    local count = 0
    for _, size in ipairs(baleTypes) do
        local baleIndex = g_baleManager:getBaleIndex(crop, size.isRoundBale, size.width, size.height,
            size.length, size.diameter, customEnvironment)
        if baleIndex ~= nil then
            count = count + 1
        end
    end
    return count
end


function SoBalerCrops.apply(vehicle)
    if not isStationaryBaler(vehicle) or g_baleManager == nil then
        return
    end
    local spec = vehicle.spec_baler
    local baleTypes = spec.baleTypes
    local fillUnits = vehicle.spec_fillUnit ~= nil and vehicle.spec_fillUnit.fillUnits or nil
    if baleTypes == nil or #baleTypes == 0 or fillUnits == nil then
        return
    end

    -- The bale chamber, and the bunker if the baler has one.
    local tanks = {}
    local chamber = fillUnits[spec.fillUnitIndex]
    if chamber == nil or chamber.supportedFillTypes == nil then
        return
    end
    table.insert(tanks, chamber)
    local bunker = spec.buffer ~= nil and spec.buffer.fillUnitIndex ~= nil and fillUnits[spec.buffer.fillUnitIndex] or nil
    if bunker ~= nil and bunker.supportedFillTypes ~= nil then
        table.insert(tanks, bunker)
    end

    local added, skipped = {}, {}
    for crop, _ in pairs(cropsWithAnyBale()) do
        if not chamber.supportedFillTypes[crop] then
            local sizes = countSizesWithBale(vehicle.customEnvironment, baleTypes, crop)
            local name = tostring(g_fillTypeManager:getFillTypeNameByIndex(crop))
            if sizes == #baleTypes then
                for _, tank in ipairs(tanks) do
                    tank.supportedFillTypes[crop] = true
                end
                table.insert(added, name)
            elseif sizes > 0 then
                -- a near miss worth showing in the log (wood chips)
                table.insert(skipped, string.format("%s (bale in %d of %d sizes)", name, sizes, #baleTypes))
            end
        end
    end

    table.sort(added)
    table.sort(skipped)
    vehicle.soBalerCropsNote = string.format("baler crops added to %d tank(s): %s; left out: %s", #tanks,
        #added > 0 and table.concat(added, " ") or "none",
        #skipped > 0 and table.concat(skipped, ", ") or "none")
end


-- =============================================================
-- The shop's crop icons (0.9.9.9)
-- =============================================================
-- Surfin, 2026-11-14: "it's not showing the extra filltypes in the shop". The
-- shop never looks at a loaded baler. It asks the store's "fillTypes" entry
-- for a list of crops (ShopController:makeDisplayItem, gameSourceFresh
-- gui/ShopController.lua:385-430), and that entry answers from the crop
-- NAMES in the vehicle's XML (FillUnit.getSpecValueFillTypes, FillUnit.lua:
-- 3113-3151). So we wrap that one answer: the game builds its list first,
-- then for a stationary baler we add the same crops SoBalerCrops.apply adds
-- to the real machine - same rule, a bale in every size.
--
-- No baler exists in the shop, so the bale sizes are read from the store
-- item's XML file, the same attributes and defaults Baler:onLoad reads
-- (Baler.lua:376-388). Each file is read once and remembered.

local shopInfoByFile = {}


-- { base = sizes, byConfig = { [n] = sizes } } for a stationary baler's XML
-- file, or false for anything else.
local function readShopInfo(storeItem)
    local filename = storeItem.xmlFilename
    if filename == nil or BalerStationary == nil or g_vehicleTypeManager == nil then
        return false
    end
    local xml = loadXMLFile("soBalerCropsShop", filename)
    if xml == nil or xml == 0 then
        return false
    end

    -- The bale sizes listed under one XML key, or nil when there are none.
    local function readSizes(baseKey)
        local sizes = {}
        local i = 0
        while true do
            local key = string.format("%s.baleTypes.baleType(%d)", baseKey, i)
            if not hasXMLProperty(xml, key) then
                break
            end
            table.insert(sizes, {
                isRoundBale = getXMLBool(xml, key .. "#isRoundBale") or false,
                width = MathUtil.round(getXMLFloat(xml, key .. "#width") or 1.2, 2),
                height = MathUtil.round(getXMLFloat(xml, key .. "#height") or 0.9, 2),
                length = MathUtil.round(getXMLFloat(xml, key .. "#length") or 2.4, 2),
                diameter = MathUtil.round(getXMLFloat(xml, key .. "#diameter") or 1.8, 2),
            })
            i = i + 1
        end
        return #sizes > 0 and sizes or nil
    end

    local info = false
    local typeName = getXMLString(xml, "vehicle#type")
    if typeName ~= nil and hasXMLProperty(xml, "vehicle.baler") then
        local typeEntry = g_vehicleTypeManager:getTypeByName(typeName, storeItem.customEnvironment)
        if typeEntry ~= nil and typeEntry.specializations ~= nil
            and SpecializationUtil.hasSpecialization(BalerStationary, typeEntry.specializations) then
            -- A baler may keep its whole <baler> part under a "baler"
            -- configuration; the game then reads the sizes from there
            -- (Baler.lua:312-317).
            local byConfig = {}
            local c = 0
            while true do
                local configKey = string.format("vehicle.baler.balerConfigurations.balerConfiguration(%d)", c)
                if not hasXMLProperty(xml, configKey) then
                    break
                end
                byConfig[c + 1] = readSizes(configKey)
                c = c + 1
            end
            local base = readSizes("vehicle.baler")
            if base ~= nil or next(byConfig) ~= nil then
                info = { base = base, byConfig = byConfig }
            end
        end
    end
    delete(xml)
    return info
end


-- The game's crop list for a store item, plus our crops for a stationary baler.
function SoBalerCrops.addShopCrops(storeItem, list, configurations)
    if type(list) ~= "table" or storeItem == nil or g_baleManager == nil or #(g_baleManager.bales or {}) == 0 then
        return list
    end
    local filename = storeItem.xmlFilename
    if filename == nil then
        return list
    end
    local info = shopInfoByFile[filename]
    if info == nil then
        info = readShopInfo(storeItem)
        shopInfoByFile[filename] = info
    end
    if info == false then
        return list
    end
    -- the chosen "baler" configuration's sizes, else the first one's, else the plain ones
    local configId = type(configurations) == "table" and configurations["baler"] or 1
    local sizes = info.byConfig[configId] or info.byConfig[1] or info.base
    if sizes == nil then
        return list
    end

    local has = {}
    for _, crop in pairs(list) do
        has[crop] = true
    end
    local extra = {}
    for crop, _ in pairs(cropsWithAnyBale()) do
        if not has[crop] and countSizesWithBale(storeItem.customEnvironment, sizes, crop) == #sizes then
            table.insert(extra, crop)
        end
    end
    if #extra == 0 then
        return list
    end
    table.sort(extra)
    -- One log line per store item, the first time the shop shows it: this is
    -- how the shop part is checked (from the log, not by eye).
    if not info.logged then
        info.logged = true
        local names = {}
        for _, crop in ipairs(extra) do
            table.insert(names, tostring(g_fillTypeManager:getFillTypeNameByIndex(crop)))
        end
        table.sort(names)
        print(string.format("[StoreOptions] shop: %s shows %d extra baler crop(s): %s",
            tostring(filename), #names, table.concat(names, " ")))
    end
    -- a copy: the game's list may be one it keeps and hands out again
    local result = {}
    for _, crop in pairs(list) do
        table.insert(result, crop)
    end
    for _, crop in ipairs(extra) do
        table.insert(result, crop)
    end
    return result
end


-- Wraps the store's "fillTypes" answer. Tried from DriveTuneMain.lua and
-- again when the map has loaded (SoSettings.lua); the second call does
-- nothing if the first one worked.
--
-- 0.9.10.0: the game's function itself is wrapped as well. The store's entry
-- only holds a copy of its address (FillUnit.lua:37), and a page that calls
-- FillUnit.getSpecValueFillTypes by name never goes through that entry.
-- Surfin's owned-vehicles page (the Garage Menu mod) did exactly that and
-- showed the stock crops (2026-11-14). Being asked twice would be harmless:
-- addShopCrops leaves out crops that are already in the list.

-- A function that calls the game's one, then adds our crops to its answer.
-- byName = true for the wrap of the game's function itself: it then writes
-- its own log line, once per file, so a page that calls the function by
-- name can be checked from the log.
local byNameLogged = {}

local function wrapCropList(gameFunc, byName)
    return function(storeItem, realItem, configurations, ...)
        local list = gameFunc(storeItem, realItem, configurations, ...)
        local ok, result = pcall(SoBalerCrops.addShopCrops, storeItem, list, configurations)
        if ok then
            if byName and result ~= list and storeItem ~= nil and storeItem.xmlFilename ~= nil
                and not byNameLogged[storeItem.xmlFilename] then
                byNameLogged[storeItem.xmlFilename] = true
                print(string.format("[StoreOptions] crop list asked by name: %s got %d crop(s) instead of %d",
                    tostring(storeItem.xmlFilename), #result, #list))
            end
            return result
        end
        if not SoBalerCrops.shopErrorLogged then
            SoBalerCrops.shopErrorLogged = true
            Logging.error("[StoreOptions] could not add the baler crops to the shop: %s", tostring(result))
        end
        return list
    end
end


-- The game's own function, for pages that call it by name. Done only once
-- the store's entry is settled (SoSettings.lua, after the map has loaded),
-- so that entry keeps the game's original and the two paths stay apart.
function SoBalerCrops.installByName()
    if SoBalerCrops.classInstalled then
        return true
    end
    if FillUnit == nil or FillUnit.getSpecValueFillTypes == nil then
        return false
    end
    FillUnit.getSpecValueFillTypes = wrapCropList(FillUnit.getSpecValueFillTypes, true)
    SoBalerCrops.classInstalled = true
    return true
end


-- The store's entry, for the game's own shop pages.
function SoBalerCrops.installShop()
    if SoBalerCrops.shopInstalled then
        return true
    end
    local specType = g_storeManager ~= nil and g_storeManager:getSpecTypeByName("fillTypes") or nil
    if specType == nil or specType.getValueFunc == nil then
        return false
    end
    specType.getValueFunc = wrapCropList(specType.getValueFunc, false)
    SoBalerCrops.shopInstalled = true
    return true
end
