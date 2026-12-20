-- =============================================================
-- DriveTuneShop.lua  -  the shop's configuration screen shows the TUNED figures
-- =============================================================
-- Three layers on the game's shop code (decided 2026-10-23: real hp everywhere):
--
--   1. Info panel horsepower ("126 KW / 171 HP")
--   2. Info panel top speed ("24 MPH")
--   3. Engine power option texts on vehicles with several engines, rewritten
--      for whichever engine is selected
--
-- Why this works: after every click the shop rebuilds its preview vehicle with
-- the chosen options, and only THEN recalculates the info panel
-- (ShopConfigScreen:onVehiclesLoaded -> processAttributeData). The preview
-- vehicle already carries DriveTune's applied power and speed, so the panel
-- just asks it. The shop's item list has no preview vehicle and keeps the
-- game's own figures.
-- =============================================================

DriveTuneShop = {}


-- The DriveTune data on a shop preview (or any real) vehicle, or nil.
local function tunedSpec(realItem)
    if type(realItem) ~= "table" or DriveTune == nil then
        return nil
    end
    local spec = DriveTune.getSpec(realItem)
    if spec == nil or spec.base == nil then
        return nil
    end
    return spec
end


-- 1. Horsepower. The game's version reads the hp typed into the engine's XML
-- (ShopConfigScreen.lua:313). Ours returns the real peak hp from the torque
-- curve times the applied power factor, which already includes the 8,000 hp cap.
function DriveTuneShop.processStoreItemPowerOutput(screen, superFunc, storeItem, realItem, saleItem)
    local spec = tunedSpec(realItem)
    if spec ~= nil and spec.base.peakMotorPower ~= nil and spec.base.peakMotorPower > 0 then
        return DriveTuneMath.kwToHp(spec.base.peakMotorPower) * (spec.powerFactor or 1)
    end
    return superFunc(screen, storeItem, realItem, saleItem)
end


-- 2. Top speed. The game's version reads the shop spec figure, which can
-- differ from the engine's real limit (Zetor: shop 24 mph, engine 26 mph).
-- Ours returns the limit DriveTune actually applied, in km/h like the original.
local originalGetSpecValueMaxSpeed = Motorized.getSpecValueMaxSpeed

function DriveTuneShop.getSpecValueMaxSpeed(storeItem, realItem, configurations, saleItem, returnValues, returnRange)
    local spec = tunedSpec(realItem)
    if spec ~= nil and spec.base.maxForwardSpeed ~= nil and spec.base.maxForwardSpeed > 0 then
        local maxSpeedKmh = spec.base.maxForwardSpeed * (spec.speedFactor or 1) * 3.6
        if returnValues then
            -- NOT rounded: the panel converts this to mph and then cuts the
            -- decimals off ("%1d", ShopConfigScreen.lua:527). Rounding km/h first
            -- turned an exact 73.0 mph (117.48 km/h -> 117 -> 72.7) into "72"
            -- (Surfin, 2026-10-23, Kubota). The tiny extra keeps an exact whole
            -- number from being cut down by floating-point noise.
            return maxSpeedKmh + 0.001
        end
        return string.format(g_i18n:getText("shop_maxSpeed"), string.format("%1d", g_i18n:getSpeed(maxSpeedKmh)), g_i18n:getSpeedMeasuringUnit())
    end
    return originalGetSpecValueMaxSpeed(storeItem, realItem, configurations, saleItem, returnValues, returnRange)
end


-- 3. Engine power texts for the selected engine. Runs right after the game
-- has recalculated the info panel, i.e. after every click.
function DriveTuneShop.updatePowerOptionTexts(screen, storeItem)
    if storeItem == nil or storeItem.configurations == nil or screen.configurationToListElement == nil then
        return
    end
    local items = storeItem.configurations["dtPower"]
    local listElement = screen.configurationToListElement["dtPower"]
    if items == nil or listElement == nil or items[1] == nil or items[1].dtEngineHp == nil then
        return
    end

    local engines = items[1].dtEngineHp
    local engineIndex = (screen.configurations ~= nil and screen.configurations["motor"]) or 1
    local engineHp = engines[engineIndex] or engines[1]
    if engineHp == nil then
        return
    end

    -- Same order the shop listed them in: only selectable options are shown
    -- (ShopConfigScreen.lua:1198-1212).
    local texts = {}
    for _, item in ipairs(items) do
        if item.isSelectable ~= false then
            table.insert(texts, DriveTuneConfig.powerOptionText(item.dtLabel, engineHp, item.dtFactor or 1))
        end
    end

    local optionElement = listElement:getDescendantByName("option")
    if optionElement ~= nil and optionElement.setTexts ~= nil then
        -- setTexts keeps the current selection (MultiTextOptionElement.lua:299).
        optionElement:setTexts(texts)
    end
end


-- 3b. Top speed texts for the selected engine (the Fendt Mole's engines differ:
-- 63 km/h stock ones, 88 km/h big ones). Same idea as the power texts.
function DriveTuneShop.updateSpeedOptionTexts(screen, storeItem)
    if storeItem == nil or storeItem.configurations == nil or screen.configurationToListElement == nil then
        return
    end
    local items = storeItem.configurations["dtSpeed"]
    local listElement = screen.configurationToListElement["dtSpeed"]
    if items == nil or listElement == nil or items[1] == nil or items[1].dtEngineSpeedKmh == nil then
        return
    end

    local speeds = items[1].dtEngineSpeedKmh
    local engineIndex = (screen.configurations ~= nil and screen.configurations["motor"]) or 1
    local stockKmh = speeds[engineIndex] or speeds[1]
    if stockKmh == nil then
        return
    end

    -- Auto's speed depends on the Engine power currently selected: the same
    -- power factor DriveTune will apply (8,000 hp cap included), then the
    -- quarter-power rule, held at 60 mph. So "Auto (47 mph)" follows every power or engine click.
    local autoFactor = 1
    local powerItems = storeItem.configurations["dtPower"]
    local powerIndex = screen.configurations ~= nil and screen.configurations["dtPower"] or nil
    local powerItem = powerItems ~= nil and powerIndex ~= nil and powerItems[powerIndex] or nil
    if powerItem ~= nil and powerItem.dtFactor ~= nil then
        local engines = powerItem.dtEngineHp
        local engineHp = engines ~= nil and (engines[engineIndex] or engines[1]) or nil
        autoFactor = DriveTuneMath.autoSpeedLimited(DriveTuneMath.cappedFactor(powerItem.dtFactor, engineHp), stockKmh / 3.6)
    end

    local texts = {}
    for _, item in ipairs(items) do
        if item.isSelectable ~= false then
            local text
            if item.dtSpeedFactor ~= nil then
                text = DriveTuneConfig.speedOptionText(item.dtLabel, stockKmh, item.dtSpeedFactor)
            elseif item.saveId == "stock" then
                text = string.format("%s (%d %s)", item.dtLabel, math.floor(g_i18n:getSpeed(stockKmh) + 0.5), g_i18n:getSpeedMeasuringUnit())
            else
                text = DriveTuneConfig.speedOptionText(item.dtLabel, stockKmh, autoFactor)   -- Auto
            end
            table.insert(texts, text)
        end
    end

    local optionElement = listElement:getDescendantByName("option")
    if optionElement ~= nil and optionElement.setTexts ~= nil then
        optionElement:setTexts(texts)
    end
end


-- Both live labels, run after every click.
function DriveTuneShop.updateOptionTexts(screen, storeItem)
    DriveTuneShop.updatePowerOptionTexts(screen, storeItem)
    DriveTuneShop.updateSpeedOptionTexts(screen, storeItem)
end


-- Install the three layers. Each wraps the game's function and still calls
-- it, so the shop keeps working for everything DriveTune doesn't touch.
ShopConfigScreen.processStoreItemPowerOutput = Utils.overwrittenFunction(ShopConfigScreen.processStoreItemPowerOutput, DriveTuneShop.processStoreItemPowerOutput)
Motorized.getSpecValueMaxSpeed = DriveTuneShop.getSpecValueMaxSpeed
ShopConfigScreen.processAttributeData = Utils.appendedFunction(ShopConfigScreen.processAttributeData, DriveTuneShop.updateOptionTexts)
