-- =============================================================
-- SoWorkWidth.lua  -  the Working width row (0.9.8.0, set-once 0.9.8.1)
-- =============================================================
-- Decided with Surfin (2026-11-08):
--   * Tools: "anything that doesn't have an ability to adjust on the fly base
--     game". So not sprayers or spreaders (section control shrinks them in
--     game, and spray past the booms would look wrong), and nothing with
--     VariableWorkWidth sections. Yes: headers, plows, cultivators, stone
--     pickers, seeders/planters, mowers, forage wagons, balers, rakes, tedders,
--     rollers, mulchers (and weeders, same family).
--     Surfin: seeders WITH section control should get it too later ("we can
--     revisit after the first implementation").
--   * A selection in meters: Stock, 5, 10, 15, 20, 25, 30, 40, 50, 75, 100 m;
--     only widths wider than the tool's own are listed. The value is the real
--     width you get, not a multiplier.
--   * The AI helper works the wider width too.
--   * Own On/Off in the settings, live, no popup, a side message after.
--   * 0.9.12.0 (Surfin, 2026-11-16): on tools with their OWN width choice (Lemken
--     Juwel 4 / 4+1 furrows, Lizard MT 6 / 9 / 12 m, Colossus designs) the row
--     stacks on it: it widens the width picked for the tool. Narrower than
--     that = no change, no charge. Plan: PLAN_0.9.12.0.md.
--
-- HOW IT WORKS (base game, gameSource2), SET ONCE (Surfin, 2026-11-08: "why not
-- ... set it once and be done?" - 0.9.8.0 stretched the area every work tick):
--   A work area is three nodes in the model (start, width, height: a
--   parallelogram, WorkArea.lua:215-294); everything that works the ground
--   reads where those nodes are. The XML's workingWidth is only the shop label
--   (Vehicle.lua:3143-3158). So we MOVE THE NODES, once, while the vehicle loads.
--
--   Why load time is safe: Foldable reads the saved fold state in onLoad but
--   only applies it in onPostLoad (Foldable.lua:367-382), so during every
--   specialization's onLoad - ours too - the model is still in its i3d pose,
--   the same pose the game measures its own width in (WorkArea:onLoad ->
--   updateWorkAreaWidth :307-315). A node we move rides along with its wing or
--   plow frame from then on, like any other part of the model. The game itself
--   moves work-area nodes for section control (VariableWorkWidth.lua:309-320).
--
--   Each node goes sideways around the centre of the tool's whole working span
--   (sections stay side by side). Parents first: a node's new local position is
--   worked out after its parent has moved, so nothing moves twice.
--
--   AI: the helper's three marker nodes (AIImplement.lua:340-353) are moved
--   too, so they end up exactly the chosen width apart (that distance is the
--   GPS "Auto" width); the cut keeps the stock overlap on top (0.9.8.8, see
--   prepare). Moved before AIImplement:onPostLoad caches its hitch offsets from them
--   (:242-264) and before it measures the marker width (lazily, :435-455).
--   Courseplay and AutoDrive read the same nodes.
--
--   Usage: seeds are counted from the worked area, so they follow by
--   themselves (SowingMachine.lua:749-750). A seeder's fertilizer part counts
--   with the XML's fixed width (Sprayer.lua:503-525), so that width is
--   multiplied once too.
--
--   Settings Off/On: the saved positions go back (or out again), the widths are
--   measured again and the AI marker data is rebuilt. Nothing runs per tick.
-- =============================================================

SoWorkWidth = {}
SoWorkWidth.TAG = "[StoreOptions]"
SoWorkWidth.NAME = "soWorkWidth"

-- saveId is what the savegame stores: these must never change.
SoWorkWidth.OPTIONS = {
    { saveId = "stock", width = 0, isDefault = true },
    { saveId = "w5",   width = 5 },
    { saveId = "w10",  width = 10 },
    { saveId = "w15",  width = 15 },
    { saveId = "w20",  width = 20 },
    { saveId = "w25",  width = 25 },
    { saveId = "w30",  width = 30 },
    { saveId = "w40",  width = 40 },
    { saveId = "w50",  width = 50 },
    { saveId = "w75",  width = 75 },
    { saveId = "w100", width = 100 },
}

SoWorkWidth.count = 0


-- -------------------------------------------------------------
-- Which store items get the row
-- -------------------------------------------------------------

-- The tool parts that may be widened (Surfin's list).
local function toolSpecializations()
    return { Cutter, Plow, Cultivator, StonePicker, SowingMachine, Mower, ForageWagon, Baler,
        Windrower, Tedder, Roller, Mulcher, Weeder }
end


local function typeHas(typeEntry, specClass)
    return specClass ~= nil and SpecializationUtil.hasSpecialization(specClass, typeEntry.specializations)
end


-- Raw XML reads on the file handle (paths that aren't in the schema, and
-- loops over every configuration type).
local function hasRaw(xmlFile, path)
    return xmlFile.handle ~= nil and hasXMLProperty(xmlFile.handle, path)
end


-- The tool's OWN width choice (0.9.12.0, Surfin 2026-11-16: "build it" - our row
-- now STACKS on it instead of staying away). Read raw, the same values the
-- game's shop data holds (Vehicle.loadSpecValueWorkingWidthConfig,
-- Vehicle.lua 1.25 :4579-4594): every configuration type whose options carry
-- #workingWidth (the Juwel's work-area setups 2 / 2.5 m, the Lizard MT's
-- 6 / 9 / 12 m designs, Colossus designs...).
-- Returns:
--   widths[configName][optionIndex] = width (optionIndex = the game's configId,
--     1-based, in XML order),
--   the smallest and largest selectable own width (nil when none),
--   movesLate: true when such a width choice moves its nodes AFTER onPostLoad
--     (#postLoadObjectChange, VehicleConfigurationDataObjectChange.lua:15,
--     :36-41) - then it would land on top of our stretch, so no row. None of
--     the tools surveyed on 2026-11-15 does this; it is a safety net.
-- Why stacking works at all: configuration object changes run before every
-- specialization's onLoad (Vehicle.lua 1.25 :1052 then :1056), and only the
-- chosen work-area setup is loaded, so SoWorkWidth.prepare measures the width
-- the player picked for the tool itself.
local function readOwnWidths(xmlFile)
    local widths = {}
    local minWidth, maxWidth = nil, nil
    local movesLate = false
    local handle = xmlFile.handle
    if handle == nil then
        return widths, nil, nil, false
    end
    for name, desc in pairs(g_vehicleConfigurationManager:getConfigurations()) do
        if desc.configurationKey ~= nil then
            local perOption = nil
            local seen, differs = nil, false
            local i = 0
            while hasXMLProperty(handle, string.format("%s(%d)", desc.configurationKey, i)) do
                local key = string.format("%s(%d)", desc.configurationKey, i)
                local width = getXMLFloat(handle, key .. "#workingWidth")
                if width ~= nil and width > 0 then
                    perOption = perOption or {}
                    perOption[i + 1] = width
                    if getXMLBool(handle, key .. "#isSelectable") ~= false then
                        minWidth = math.min(minWidth or width, width)
                        maxWidth = math.max(maxWidth or width, width)
                    end
                    if seen ~= nil and math.abs(seen - width) > 0.01 then
                        differs = true
                    end
                    seen = width
                end
                i = i + 1
            end
            if perOption ~= nil then
                widths[name] = perOption
                if differs and desc.configurationsKey ~= nil
                    and getXMLBool(handle, desc.configurationsKey .. "#postLoadObjectChange") == true then
                    movesLate = true
                end
            end
        end
    end
    return widths, minWidth, maxWidth, movesLate
end


-- Section control (VariableWorkWidth sections, VariableWorkWidth.lua:27-42, 70-110).
local function hasSections(xmlFile)
    return hasRaw(xmlFile, "vehicle.variableWorkWidth.sections.section(0)")
        or hasRaw(xmlFile, "vehicle.variableWorkWidth.variableWorkWidthConfigurations.variableWorkWidthConfiguration(0).sections.section(0)")
end


-- Returns false when this store item gets no row. Otherwise:
--   the SMALLEST stock width (the list starts above it; nil if the XML gives
--     none),
--   the largest stock width (for the "Stock (6-12 m)" label),
--   the tool's own widths per configuration (readOwnWidths), and the XML's
--     storeData width.
function SoWorkWidth.readStockWidth(xmlFile, customEnvironment)
    if not hasRaw(xmlFile, "vehicle.workAreas.workArea(0)")
        and not hasRaw(xmlFile, "vehicle.workAreas.workAreaConfigurations.workAreaConfiguration(0).workArea(0)") then
        return false
    end
    local typeEntry = SoWorkSpeed ~= nil and SoWorkSpeed.getTypeEntry(xmlFile, customEnvironment) or nil
    if typeEntry == nil or typeEntry.specializations == nil then
        return false
    end
    local isTool = false
    for _, specClass in ipairs(toolSpecializations()) do
        if typeHas(typeEntry, specClass) then
            isTool = true
        end
    end
    if not isTool then
        return false
    end
    -- Sprayers and spreaders stay out; a seeder with a fertilizer part is fine.
    if typeHas(typeEntry, Sprayer) and not typeHas(typeEntry, SowingMachine) then
        return false
    end
    if hasSections(xmlFile) then
        return false
    end
    local ownWidths, ownMin, ownMax, movesLate = readOwnWidths(xmlFile)
    if movesLate then
        return false
    end
    local specWidth = xmlFile:getValue("vehicle.storeData.specs.workingWidth")
    local minWidth, maxWidth = ownMin, ownMax
    if specWidth ~= nil and specWidth > 0 then
        minWidth = math.min(minWidth or specWidth, specWidth)
        maxWidth = math.max(maxWidth or specWidth, specWidth)
    end
    return minWidth, maxWidth, ownWidths, specWidth
end


-- The tool's own width for the options chosen (0.9.12.0): the widest
-- #workingWidth among the chosen options of every configuration type that has
-- one (the per-type lookup Vehicle.getSpecValueWorkingWidthConfig does,
-- Vehicle.lua :4602-4609), else the XML's storeData width, else nil. `item` is
-- any option of our row (they all share soOwnWidths / soSpecWidth).
function SoWorkWidth.ownWidth(item, configurations)
    if item == nil then
        return nil
    end
    local width = nil
    if item.soOwnWidths ~= nil and configurations ~= nil then
        for configName, perOption in pairs(item.soOwnWidths) do
            local chosen = perOption[configurations[configName] or 1]
            if chosen ~= nil then
                width = math.max(width or chosen, chosen)
            end
        end
    end
    return width or item.soSpecWidth or item.soStockWidth
end


function SoWorkWidth.formatWidth(meters)
    return string.format("%s m", g_i18n:formatNumber(meters, meters < 10 and 1 or 0, true))
end


-- -------------------------------------------------------------
-- The option class (a normal list, like Unloading speed)
-- -------------------------------------------------------------
-- Savegame: <configuration name="soWorkWidth" id="w25" isActive="true"/>
SoWorkWidthConfigItem = {}
local SoWorkWidthConfigItem_mt = Class(SoWorkWidthConfigItem, VehicleConfigurationItem)

function SoWorkWidthConfigItem.new(configName, customMt)
    return SoWorkWidthConfigItem:superClass().new(configName, customMt or SoWorkWidthConfigItem_mt)
end


function SoWorkWidthConfigItem.postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
    if #configurationItems > 0 or configName ~= SoWorkWidth.NAME then
        return
    end
    local stock, stockMax, ownWidths, specWidth = SoWorkWidth.readStockWidth(xmlFile, customEnvironment)
    if stock == false then
        return
    end

    -- "Stock (6 m)", or "Stock (6-12 m)" for a tool with its own width choice.
    local stockText = g_i18n:getText("SO_value_stock")
    if stock ~= nil and stockMax ~= nil and stockMax > stock + 0.05 then
        stockText = string.format("%s (%s-%s)", stockText, g_i18n:formatNumber(stock, stock < 10 and 1 or 0, true),
            SoWorkWidth.formatWidth(stockMax))
    elseif stock ~= nil then
        stockText = string.format("%s (%s)", stockText, SoWorkWidth.formatWidth(stock))
    end

    local title = g_i18n:getText("SO_config_workWidth")
    local added = 0
    for i, option in ipairs(SoWorkWidth.OPTIONS) do
        if option.width == 0 or stock == nil or option.width > stock + 0.05 then
            local item = SoWorkWidthConfigItem.new(configName)
            if option.width == 0 then
                item.name = stockText
            else
                item.name = SoWorkWidth.formatWidth(option.width)
            end
            item.price = 0
            item.isDefault = option.isDefault == true
            item.isSelectable = true
            item.saveId = option.saveId
            item.overwrittenTitle = title
            item.configKey = string.format("%s.%sConfiguration(%d)", baseKey, configName, i - 1)
            item.soWidth = option.width
            item.soStockWidth = stock             -- the smallest own width
            item.soOwnWidths = ownWidths          -- 0.9.12.0: per own option (SoWorkWidth.ownWidth)
            item.soSpecWidth = specWidth
            table.insert(configurationItems, item)
            item:setIndex(#configurationItems)
            added = added + 1
        end
    end
    if added <= 1 then
        -- Already wider than 100 m: nothing to offer (a 1-option row is hidden anyway).
        return
    end
    SoWorkWidth.count = SoWorkWidth.count + 1

    SoWorkWidthConfigItem:superClass().postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
end


-- The chosen width in meters (0 = stock) for a store item + configurations.
function SoWorkWidth.getChosenWidth(configFileName, configurations)
    local configId = configurations ~= nil and configurations[SoWorkWidth.NAME] or nil
    local item = DriveTuneConfig.getConfigItem(configFileName, SoWorkWidth.NAME, configId)   -- the game's lookup (0.9.9.5)
    return item ~= nil and item.soWidth or 0
end


function SoWorkWidth.isModuleOn()
    return SoSettings == nil or SoSettings.isWorkWidthOn()
end


-- -------------------------------------------------------------
-- The vehicle side (called from StoreOptions.lua)
-- -------------------------------------------------------------

local function rootNode(vehicle)
    return vehicle.components ~= nil and vehicle.components[1] ~= nil and vehicle.components[1].node or nil
end


-- How deep a node sits below the vehicle's root node (parents move first).
local function depthBelow(node, root)
    local depth = 0
    local current = node
    while current ~= nil and current ~= 0 and current ~= root and depth < 100 do
        current = getParent(current)
        depth = depth + 1
    end
    return depth
end


-- This vehicle's own AI setups: the main one and any aiBaseSetups
-- (AIImplement.lua:340-353; each holds leftMarker, rightMarker, backMarker
-- and aiMarkerWidth).
local function aiSetups(vehicle)
    local ai = vehicle.spec_aiImplement
    if ai == nil then
        return {}
    end
    local setups = { ai }
    for _, setup in ipairs(ai.aiBaseSetups or {}) do
        table.insert(setups, setup)
    end
    return setups
end


-- Called from StoreOptions:onLoad, right after WorkArea:onLoad built the
-- areas. The model is still in its i3d pose: Foldable applies the saved fold
-- state only in onPostLoad (Foldable.lua:380-382).
function SoWorkWidth.prepare(vehicle)
    local spec = vehicle.spec_workArea
    if spec == nil or spec.workAreas == nil or #spec.workAreas == 0 or vehicle.soWorkWidth ~= nil then
        return
    end
    local target = SoWorkWidth.getChosenWidth(vehicle.configFileName, vehicle.configurations)
    if target <= 0 then
        return
    end
    local root = rootNode(vehicle)
    if root == nil then
        return
    end

    -- Every node to move, once each (areas can share nodes). Work-area nodes
    -- first, so a marker that is also an area node counts as an area node.
    local nodes, seen = {}, {}
    local function addNode(node, isArea, setupEntry)
        if node == nil or node == 0 or seen[node] then
            return
        end
        seen[node] = true
        local x, y, z = localToLocal(node, root, 0, 0, 0)
        local tx, ty, tz = getTranslation(node)
        table.insert(nodes, { node = node, isArea = isArea, setupEntry = setupEntry, x = x, y = y, z = z,
            depth = depthBelow(node, root), original = { tx, ty, tz } })
    end
    local areas = {}
    for _, workArea in ipairs(spec.workAreas) do
        if workArea.start ~= nil and workArea.width ~= nil and workArea.height ~= nil then
            addNode(workArea.start, true)
            addNode(workArea.width, true)
            addNode(workArea.height, true)
            -- the game measured this one just now (WorkArea.lua:85, 307-315)
            table.insert(areas, { workArea = workArea, stockWorkWidth = workArea.workWidth })
        end
    end
    if #areas == 0 then
        return
    end
    local setups = {}
    for _, setup in ipairs(aiSetups(vehicle)) do
        if setup.leftMarker ~= nil and setup.rightMarker ~= nil then
            local leftX = localToLocal(setup.leftMarker, root, 0, 0, 0)
            local rightX = localToLocal(setup.rightMarker, root, 0, 0, 0)
            local setupEntry = { setup = setup,
                stockWidth = setup.aiMarkerWidth or calcDistanceFrom(setup.leftMarker, setup.rightMarker),
                markerSpan = math.abs(leftX - rightX), markerCentre = (leftX + rightX) * 0.5 }
            table.insert(setups, setupEntry)
            addNode(setup.leftMarker, false, setupEntry)
            addNode(setup.rightMarker, false, setupEntry)
            addNode(setup.backMarker, false, setupEntry)
        end
    end

    -- The tool's whole working span, side to side, in the root frame.
    local minX, maxX = math.huge, -math.huge
    for _, entry in ipairs(nodes) do
        if entry.isArea then
            minX = math.min(minX, entry.x)
            maxX = math.max(maxX, entry.x)
        end
    end
    local span = maxX - minX
    if span <= 0.05 or target <= span + 0.05 then
        return   -- not wider than it already is
    end
    local centre = (minX + maxX) * 0.5

    -- 0.9.8.8 (Surfin, 2026-11-09: GPS Auto showed ~23 m for a 25 m header).
    -- The game's own GPS width is the distance between the AI markers
    -- (AIImplement:updateAIMarkerWidth :435-455, read by FieldCourseSettings
    -- :556-568), and GIANTS set the markers a little inside the cut so passes
    -- overlap (FD250: cut 15.24 m, markers ~14.0 m). Surfin's pick: the markers
    -- get exactly the chosen width, and the cut keeps the stock overlap in
    -- meters on top (FD250 at 25 m: GPS 25.0, cut 26.2).
    --
    -- 0.9.8.10: the overlap comes from the game's OWN number, not from where
    -- the marker nodes sit now. AIImplement measures aiMarkerWidth once in its
    -- onLoad (AIImplement.lua:349-353) and GPS Auto reads that number; on the
    -- MacDon FD250 it measured 14.0 m while by our onLoad the markers are
    -- 15.24 m apart (log 2026-11-09 19:08: markers at the cut edges, number
    -- 22.97 after x1.64 -> GPS showed 23.0). So: GPS number = exactly the
    -- chosen width; cut = chosen + (stock cut - stock GPS number), capped at a
    -- quarter of the stock cut in case a tool was measured in an odd pose.
    local main = setups[1]
    local gpsStock = main ~= nil and main.stockWidth or 0
    local margin = 0
    if gpsStock > 0.05 then
        -- a GPS number wider than the cut: margin 0, never cut less than chosen
        margin = math.min(math.max(span - gpsStock, 0), span * 0.25)
    end
    local areaFactor = (target + margin) / span
    local markerFactor = main ~= nil and main.markerSpan > 0.05 and target / main.markerSpan or areaFactor
    local gpsFactor = gpsStock > 0.05 and target / gpsStock or areaFactor

    -- Where a node goes, side to side, in the root frame. Area nodes stretch
    -- around the centre of the cut. Markers: their own centre follows the cut
    -- (an off-centre setup stays off-centre), their spread gets markerFactor.
    local function stretchedX(entry)
        local setupEntry = entry.setupEntry
        if entry.isArea or setupEntry == nil then
            return centre + (entry.x - centre) * areaFactor
        end
        local markerCentre = centre + (setupEntry.markerCentre - centre) * areaFactor
        return markerCentre + (entry.x - setupEntry.markerCentre) * markerFactor
    end

    -- Move them, parents first: each new local position is worked out after
    -- its parent has moved, so nothing is moved twice.
    table.sort(nodes, function(a, b) return a.depth < b.depth end)
    for _, entry in ipairs(nodes) do
        local parent = getParent(entry.node)
        local tx, ty, tz = localToLocal(root, parent, stretchedX(entry), entry.y, entry.z)
        setTranslation(entry.node, tx, ty, tz)
        entry.stretched = { tx, ty, tz }
    end

    -- A seeder's fertilizer part counts with a fixed XML width (Sprayer.lua
    -- :136-139, 503-525, 616-623): note each such width to scale it.
    local usageScales = {}
    local sprayer = vehicle.spec_sprayer
    if sprayer ~= nil then
        local function addUsage(usageScale)
            if usageScale ~= nil and usageScale.workAreaIndex == nil and usageScale.workingWidth ~= nil then
                table.insert(usageScales, { usageScale = usageScale, stock = usageScale.workingWidth })
            end
        end
        addUsage(sprayer.usageScale)
        for _, sprayType in ipairs(sprayer.sprayTypes or {}) do
            if sprayType.usageScale ~= sprayer.usageScale then
                addUsage(sprayType.usageScale)
            end
        end
    end

    vehicle.soWorkWidth = {
        target = target, stockSpan = span, factor = areaFactor, markerFactor = markerFactor, margin = margin,
        gpsFactor = gpsFactor, stockGps = gpsStock > 0.05 and gpsStock or nil, areaCount = #areas, isOn = true,
        nodes = nodes, areas = areas, setups = setups, usageScales = usageScales,
        root = root, stockMinX = minX, stockMaxX = maxX,
        checkLive = true,   -- measure the edges once while really working (0.9.8.7)
    }
    SoWorkWidth.applyNumbers(vehicle)
    SoWorkWidth.logEdges(vehicle, "at load")
    if not SoWorkWidth.isModuleOn() then
        -- Off in the settings: back to stock now. The AI's hitch offsets are
        -- measured by the game itself in AIImplement:onPostLoad, after this.
        SoWorkWidth.setOn(vehicle, false, true)
    end
end


-- DIAGNOSTICS (0.9.8.7, Surfin 2026-11-09: a MacDon FD250 at 20 m "missing" crop
-- with the GPS at 18.4 m, and it looked "only one sided"). The work-area edges
-- measured side to side: in the tool's own frame, and in the frame of the
-- machine pulling or carrying it.
local function areaEdges(vehicle, frameNode)
    local minX, maxX = math.huge, -math.huge
    local spec = vehicle.spec_workArea
    for _, workArea in ipairs(spec ~= nil and spec.workAreas or {}) do
        for _, node in ipairs({ workArea.start, workArea.width, workArea.height }) do
            if node ~= nil then
                local x = localToLocal(node, frameNode, 0, 0, 0)
                minX = math.min(minX, x)
                maxX = math.max(maxX, x)
            end
        end
    end
    return minX, maxX
end


function SoWorkWidth.logEdges(vehicle, when)
    local state = vehicle.soWorkWidth
    if state == nil then
        return
    end
    local minX, maxX = areaEdges(vehicle, state.root)
    local text = string.format("%s %s: working width %s - edges %.2f / %.2f m = %.2f m wide, centre %.2f (stock %.2f / %.2f)",
        SoWorkWidth.TAG, tostring(vehicle.getFullName ~= nil and vehicle:getFullName() or vehicle.configFileName), when,
        minX, maxX, maxX - minX, (minX + maxX) * 0.5, state.stockMinX or 0, state.stockMaxX or 0)
    local main = state.setups[1]
    if main ~= nil and main.setup.leftMarker ~= nil and main.setup.rightMarker ~= nil then
        local leftX = localToLocal(main.setup.leftMarker, state.root, 0, 0, 0)
        local rightX = localToLocal(main.setup.rightMarker, state.root, 0, 0, 0)
        text = text .. string.format(" | GPS/AI markers %.2f / %.2f = %.2f m (aiMarkerWidth %.2f)",
            math.min(leftX, rightX), math.max(leftX, rightX), math.abs(leftX - rightX), main.setup.aiMarkerWidth or 0)
    end
    local carrier = vehicle.rootVehicle
    if carrier ~= nil and carrier ~= vehicle and carrier.components ~= nil and carrier.components[1] ~= nil then
        local cMin, cMax = areaEdges(vehicle, carrier.components[1].node)
        text = text .. string.format(" | from %s's centre: %.2f / %.2f", tostring(carrier:getFullName()), cMin, cMax)
    end
    print(text)
end


-- Once, the first time the tool really works the ground with the wider width
-- (StoreOptions:onUpdateTick, removed again right after).
function SoWorkWidth.checkLive(vehicle)
    local state = vehicle.soWorkWidth
    if state == nil or not state.checkLive then
        return true
    end
    if not state.isOn then
        return false
    end
    local spec = vehicle.spec_workArea
    for _, workArea in ipairs(spec ~= nil and spec.workAreas or {}) do
        if WorkArea.getIsWorkAreaProcessing(vehicle, workArea) then
            state.checkLive = false
            SoWorkWidth.logEdges(vehicle, "while working")
            return true
        end
    end
    return false
end


-- The numbers the game keeps alongside the nodes: each area's width
-- (getWorkAreaWidth, getAIWorkAreaWidth), the AI marker width, the fixed
-- sprayer usage width. From the values stored at load, never re-measured, so
-- the pose the tool is in when you switch doesn't matter.
function SoWorkWidth.applyNumbers(vehicle)
    local state = vehicle.soWorkWidth
    if state == nil then
        return
    end
    local factor = state.isOn and state.factor or 1
    -- the GPS/AI number: exactly the chosen width on the main setup (0.9.8.10)
    local gpsFactor = state.isOn and (state.gpsFactor or state.factor) or 1
    for _, area in ipairs(state.areas) do
        if area.stockWorkWidth ~= nil and area.stockWorkWidth > 0 then
            area.workArea.workWidth = area.stockWorkWidth * factor
        end
    end
    for _, entry in ipairs(state.setups) do
        entry.setup.aiMarkerWidth = entry.stockWidth * gpsFactor
    end
    for _, entry in ipairs(state.usageScales) do
        entry.usageScale.workingWidth = entry.stock * factor
    end
end


-- Switched in the settings (SoSettings.setWorkWidth): the nodes go back to
-- their saved positions (or out again), once. atLoad: the game hasn't built
-- its AI hitch offsets yet, so they're left to it.
function SoWorkWidth.setOn(vehicle, isOn, atLoad)
    local state = vehicle.soWorkWidth
    if state == nil then
        return false
    end
    state.isOn = isOn
    for _, entry in ipairs(state.nodes) do
        local position = isOn and entry.stretched or entry.original
        setTranslation(entry.node, position[1], position[2], position[3])
    end
    SoWorkWidth.applyNumbers(vehicle)

    -- The AI's hitch offsets were measured from the markers where they were;
    -- measure again the way AIImplement:onPostLoad does (AIImplement.lua:255-264).
    local ai = vehicle.spec_aiImplement
    if not atLoad and ai ~= nil and vehicle.calcAIMarkerAttacherJointOffset ~= nil then
        ai.inputAttacherJointToMarkerOffset = {}
        for _, setup in ipairs(aiSetups(vehicle)) do
            if setup.leftMarker ~= nil and setup.backMarker ~= nil then
                vehicle:calcAIMarkerAttacherJointOffset(setup.leftMarker, setup.rightMarker, setup.backMarker)
            end
        end
    end

    -- 0.9.8.9 (Surfin, 2026-11-09: after switching Off, the GPS / AI Auto width
    -- stayed at the wide value until he got out and customized the machine).
    -- The tractor or combine keeps its GPS/AI settings, Auto width included, in
    -- spec_aiModeSelection (AIModeSelection.lua:144-150, 215-226) and only
    -- drops them on attach / detach (onStateChange :120-126) or a reload. Drop
    -- them the same way, so the next look measures the tool again.
    local root = vehicle.rootVehicle
    local modeSpec = not atLoad and root ~= nil and root.spec_aiModeSelection or nil
    if modeSpec ~= nil and not (g_currentMission.vehicleSystem ~= nil and g_currentMission.vehicleSystem.isReloadRunning) then
        modeSpec.fieldCourseSettings = nil
        modeSpec.userSettings = nil
    end
    return true
end


-- -------------------------------------------------------------
-- Shop info panel
-- -------------------------------------------------------------

-- ShopConfigScreen:processStoreItemWorkingWidth (ShopConfigScreen.lua:337-348)
-- returns min, max width; the chosen width replaces both.
local function processStoreItemWorkingWidth(screen, superFunc, storeItem, realItem, saleItem)
    local minWidth, maxWidth = superFunc(screen, storeItem, realItem, saleItem)
    if not SoWorkWidth.isModuleOn() or storeItem == nil or storeItem.configurations == nil
        or storeItem.configurations[SoWorkWidth.NAME] == nil or type(screen) ~= "table" or screen.configurations == nil then
        return minWidth, maxWidth
    end
    local items = storeItem.configurations[SoWorkWidth.NAME]
    local item = items[screen.configurations[SoWorkWidth.NAME] or 0]
    if item == nil or item.soWidth == nil or item.soWidth <= 0 then
        return minWidth, maxWidth
    end
    -- 0.9.12.0: narrower than the tool's own chosen width = no change on the
    -- machine (SoWorkWidth.prepare), so show the game's own numbers. Compared
    -- with OUR lookup: for a new purchase the game's own one gives the whole
    -- range, not the chosen option (ShopConfigScreen:processStoreItemWorkingWidth
    -- -> Vehicle.getSpecValueWorkingWidthConfig, Vehicle.lua :4602).
    local own = SoWorkWidth.ownWidth(item, screen.configurations)
    if own ~= nil and item.soWidth <= own + 0.05 then
        return minWidth, maxWidth
    end
    return item.soWidth, item.soWidth
end


-- -------------------------------------------------------------
-- Registration (at script load, before the store reads any vehicle)
-- -------------------------------------------------------------
local function register()
    if g_vehicleConfigurationManager == nil or VehicleConfigurationItem == nil then
        return
    end
    if g_vehicleConfigurationManager:getConfigurationDescByName(SoWorkWidth.NAME) ~= nil then
        Logging.warning("%s another mod already uses the row name '%s'; Working width is disabled.", SoWorkWidth.TAG, SoWorkWidth.NAME)
        return
    end
    g_vehicleConfigurationManager:addConfigurationType(SoWorkWidth.NAME, SoWorkWidth.NAME, "storeOptions", SoWorkWidthConfigItem)
    if ShopConfigScreen ~= nil and ShopConfigScreen.processStoreItemWorkingWidth ~= nil then
        ShopConfigScreen.processStoreItemWorkingWidth = Utils.overwrittenFunction(ShopConfigScreen.processStoreItemWorkingWidth, processStoreItemWorkingWidth)
    end
    print(string.format("%s rows registered: %s (%s)", SoWorkWidth.TAG, SoWorkWidth.NAME, tostring(g_currentModName)))
end

register()
