-- =============================================================
-- SoValueConfig.lua  -  StoreOptions shop rows
-- =============================================================
-- Two rows so far:
--   * Custom capacity (soCapacity, 0.8.8 - 0.8.9): a TYPED value, entered with
--     the pencil field and the game's typing window.
--   * Unloading speed (soDischarge, 0.9.1.0): a normal arrow SELECTION.
--     Surfin (2026-11-07): "Discharge speed should be a selection not a typed
--     value, because how many people know what to type there?" Auto is the
--     answer to a typed capacity: it follows whatever capacity was typed.
-- This file is the SHOP side and the saved values. The vehicle side, which
-- actually changes tanks and unloading, is StoreOptions.lua.
--
-- How the capacity value is stored: every vehicle has a `configurationData`
-- table the game saves, syncs and compares for us. The base game keeps custom
-- paint colours there (VehicleConfigurationItemColor.lua:90-163). Our item
-- class does the same with one number, the factor (x1 = stock).
--
-- How the capacity row exists: soCapacity is a real configuration type with
-- ONE option. A row with fewer than two options is never drawn by the game
-- itself (ShopConfigScreen.lua:1228), so the slot is free for our own
-- clickable row, added in addShopRow below. Unloading speed has many options,
-- so the game draws it itself; we only make sure Custom capacity is drawn
-- right above it (Surfin: "it requires capacity to really work").
-- =============================================================

SoValueConfig = {}
SoValueConfig.TAG = "[StoreOptions]"
SoValueConfig.CAPACITY = "soCapacity"
SoValueConfig.DISCHARGE = "soDischarge"

-- Capacity limits; anything outside is pulled back to the edge.
-- The top is in LITERS, not a multiplier (Surfin, 2026-11-07: every trailer must
-- reach 1 million or more; x20 left an 8,000 l Farmtech at 160,000 l).
-- 10 million because multiplayer sends fill levels as 32-bit floats, which
-- count whole liters exactly only up to 16,777,216.
SoValueConfig.MIN_FACTOR = 0.25
SoValueConfig.MAX_LITERS = 10000000

-- Unloading speed "Auto": unloading follows the capacity factor, so a full
-- load takes as long as it did at stock size. Stored as 0 (no real factor is 0).
SoValueConfig.AUTO = 0
-- "Max": as fast as the cap allows.
SoValueConfig.MAX = -1
-- The cap (Surfin, 2026-11-07): 1,000,000 liters per second per discharge point.
-- The game never takes out more than is in the tank (Dischargeable.lua:651).
-- The instant tip side is not limited by it.
SoValueConfig.MAX_DISCHARGE_LPS = 1000000

-- The Unloading speed list (agreed with Surfin, 2026-11-07). saveId is what the
-- savegame stores, so these ids must never change. x0.5 to x10 are needed to
-- carry over FS25_AdjustableUnloadingSpeed's choices (its list is 0.5x, 0.75x,
-- 1x, 1.5x, 2x, 3x, 5x, 10x); x25 and up are for very big tanks.
SoValueConfig.DISCHARGE_OPTIONS = {
    { saveId = "auto",  value = 0,    textKey = "SO_value_auto_discharge", isDefault = true },
    { saveId = "x0.5",  value = 0.5 },
    { saveId = "x0.75", value = 0.75 },
    { saveId = "stock", value = 1,    textKey = "SO_value_stock" },
    { saveId = "x1.5",  value = 1.5 },
    { saveId = "x2",    value = 2 },
    { saveId = "x3",    value = 3 },
    { saveId = "x5",    value = 5 },
    { saveId = "x10",   value = 10 },
    { saveId = "x25",   value = 25 },
    { saveId = "x50",   value = 50 },
    { saveId = "x100",  value = 100 },
    { saveId = "max",   value = -1,   textKey = "SO_value_max_discharge" },
}

-- TextInputDialog remembers the last limit it was given, so pass it every time.
SoValueConfig.MAX_CHARACTERS = 12

-- While these mods run, ours stays out of the same job (both would multiply).
SoValueConfig.OLD_CAPACITY_MOD = "FS25_adjustableFillLevelAdvanced"
SoValueConfig.OLD_UNLOADING_MOD = "FS25_AdjustableUnloadingSpeed"

-- How many store items got each row; printed once in the log.
SoValueConfig.counts = { [SoValueConfig.CAPACITY] = 0, [SoValueConfig.DISCHARGE] = 0 }

-- Fill types that are never cargo: engine supplies. Lower case.
local SUPPLY_FILL_TYPES = {
    diesel = true, def = true, air = true, electriccharge = true, methane = true,
}

-- Fill types that mean "not a normal tank" (tree planters, wood). Lower case.
local SKIP_FILL_TYPES = {
    treesaplings = true, wood = true, poplar = true,
}


-- True (and says so once in the log) while one of the old mods is loaded.
local warnedMods = {}
function SoValueConfig.isModActive(modName, what)
    if g_modIsLoaded ~= nil and g_modIsLoaded[modName] then
        if not warnedMods[modName] then
            warnedMods[modName] = true
            Logging.warning("%s %s is installed; %s is NOT applied while it is (both would change the same thing). Remove it to use ours.",
                SoValueConfig.TAG, modName, what)
        end
        return true
    end
    return false
end


-- 0.9.11.0 (tester report 2026-11-15: two rows doing the same job). Each old
-- mod adds its own shop row, by configuration name (read from their register
-- files; the same names SoCarryOver converts), and only to the vehicles it
-- handles - the capacity one skips balers, pallets, big bags, conveyor belts
-- and more. So instead of switching ours off everywhere, ours steps aside only
-- on a vehicle whose shop entry carries the old row. That row only exists while
-- the old mod is loaded.
SoValueConfig.OLD_CAPACITY_ROW = "adjustableFillLevel"
SoValueConfig.OLD_UNLOADING_ROW = "adjustableUnloadingSpeed"

local OLD_ROW_INFO = {
    [SoValueConfig.OLD_CAPACITY_ROW] = { mod = SoValueConfig.OLD_CAPACITY_MOD, what = "Custom capacity" },
    [SoValueConfig.OLD_UNLOADING_ROW] = { mod = SoValueConfig.OLD_UNLOADING_MOD, what = "Unloading speed" },
}
local notedRows = {}

-- True when this store item has the old mod's row (says so once in the log).
function SoValueConfig.hasOldRow(storeItem, rowName)
    if storeItem == nil or storeItem.configurations == nil or storeItem.configurations[rowName] == nil then
        return false
    end
    if not notedRows[rowName] then
        notedRows[rowName] = true
        local info = OLD_ROW_INFO[rowName] or { mod = rowName, what = "a row" }
        print(string.format("%s %s is installed: on vehicles that have its row, Store Options' %s steps aside and its row is used (first one: %s)",
            SoValueConfig.TAG, info.mod, info.what, tostring(storeItem.xmlFilename)))
    end
    return true
end


function SoValueConfig.vehicleHasOldRow(vehicle, rowName)
    if vehicle == nil or vehicle.configFileName == nil or g_storeManager == nil then
        return false
    end
    return SoValueConfig.hasOldRow(g_storeManager:getItemByXMLFilename(vehicle.configFileName), rowName)
end


-- -------------------------------------------------------------
-- Reading a vehicle XML: cargo tanks and discharge points
-- -------------------------------------------------------------

-- Fill unit numbers (1-based) that feed the engine, from every consumer list.
local function consumerFillUnits(xmlFile)
    local set = {}
    local function scan(base)
        local i = 0
        while xmlFile:hasProperty(string.format("%s.consumer(%d)", base, i)) do
            local index = xmlFile:getValue(string.format("%s.consumer(%d)#fillUnitIndex", base, i))
            if index ~= nil then
                set[index] = true
            end
            i = i + 1
        end
    end

    scan("vehicle.motorized.consumers")
    local c = 0
    while xmlFile:hasProperty(string.format("vehicle.motorized.consumerConfigurations.consumerConfiguration(%d)", c)) do
        scan(string.format("vehicle.motorized.consumerConfigurations.consumerConfiguration(%d)", c))
        c = c + 1
    end
    return set
end


-- Looks at a fill unit's "fillTypes" list. Returns "supply" when every type
-- in it is an engine supply, "skip" when any is a tree/wood type, else nil.
local function classifyFillTypes(fillTypes)
    if fillTypes == nil or fillTypes == "" then
        return nil
    end
    local allSupply = true
    for name in string.gmatch(fillTypes, "%S+") do
        local lower = string.lower(name)
        if SKIP_FILL_TYPES[lower] then
            return "skip"
        end
        if not SUPPLY_FILL_TYPES[lower] then
            allSupply = false
        end
    end
    return allSupply and "supply" or nil
end


-- BALERS (0.9.9.6, Surfin 2026-11-12: "silage additive pallets are 5,000 l, so one
-- whole pallet fills it"; and the Goeweil VarioMaster's bunker). The bale
-- chamber is never ours: the baler sizes it to the bale itself
-- (Baler:onChangedFillType, Baler.lua:1516-1517, and from the save at :665).
-- Two other tanks a baler names in its XML may be sized:
--   * the additive tank, <additives fillUnitIndex> (Baler.lua:190, read at
--     :627), on the baler itself or in each balerConfiguration (:312-317; the
--     Krone BigPack 1290 HDP VC has it only there). Base game: Goeweil G-1 F125
--     Kombi 100 l, VarioMaster 450 l, Krone BigPack 120 l - all hidden in the
--     shop (showInShop="false"), so the normal cargo rule would skip them;
--   * the bunker, <buffer fillUnitIndex> (:160, :560), only when the baler
--     doesn't size it itself (no #capacityPercentage, :1519-1521) and it is a
--     tank the shop shows (VarioMaster 20,000 l; not the CP690's hidden one).
-- Read raw, like readSeederTanks. Returns { [unit] = "additive"|"bunker" } and
-- the split list for the shop rows ({ {unit, role}, ... }), or nil.
function SoValueConfig.readBalerTanks(xmlFile)
    local handle = xmlFile.handle
    if handle == nil or not hasXMLProperty(handle, "vehicle.baler") then
        return nil
    end
    local bases = { "vehicle.baler" }
    local c = 0
    while hasXMLProperty(handle, string.format("vehicle.baler.balerConfigurations.balerConfiguration(%d)", c)) do
        table.insert(bases, string.format("vehicle.baler.balerConfigurations.balerConfiguration(%d)", c))
        c = c + 1
    end

    local chambers = {}
    local additive, bunker = nil, nil
    for _, base in ipairs(bases) do
        chambers[getXMLInt(handle, base .. "#fillUnitIndex") or 1] = true
    end
    for _, base in ipairs(bases) do
        local a = getXMLInt(handle, base .. ".additives#fillUnitIndex")
        if a ~= nil and additive == nil then
            additive = a
        end
        local b = getXMLInt(handle, base .. ".buffer#fillUnitIndex")
        if b ~= nil and bunker == nil and getXMLFloat(handle, base .. ".buffer#capacityPercentage") == nil then
            bunker = b
        end
    end
    -- never a chamber, and never one tank in two roles
    if additive ~= nil and chambers[additive] then
        additive = nil
    end
    if bunker ~= nil and (chambers[bunker] or bunker == additive) then
        bunker = nil
    end

    local roles, split = {}, {}
    if bunker ~= nil then
        roles[bunker] = "bunker"
        table.insert(split, { unit = bunker, role = "bunker" })
    end
    if additive ~= nil then
        roles[additive] = "additive"
        table.insert(split, { unit = additive, role = "additive" })
    end
    if #split == 0 then
        return nil
    end
    return roles, split
end


-- FORAGE WAGONS (0.9.15.19, Surfin 2026-12-22): the additive tank gets its own
-- "Capacity - Additive" row NEXT TO Custom capacity, so a whole 5,000 l additive
-- pallet fits. A wagon names it in <forageWagon><additives fillUnitIndex>
-- (ForageWagon.lua 1.26 :65). Base game: fill unit 2, SILAGE_ADDITIVE, 10 l, only
-- in the "Yes" tank setup of six of the seven wagons, always hidden in the shop
-- (showInShop="false"), which is why Custom capacity leaves it out.
-- It is kept APART from the cargo tanks (item.soOwnTank, not soStockByConfig /
-- soCargoUnitsByConfig): the wagon's own liters, price and unloading speed never
-- see it, and it never follows Custom capacity (getTankFactor below).
-- A mod wagon that shows the tank in the shop has it in Custom capacity already
-- and keeps that. Returns { unit, role, stockByConfig } or nil.
function SoValueConfig.readWagonAdditive(xmlFile, cargoUnitsByConfig)
    local handle = xmlFile.handle
    if handle == nil or not hasXMLProperty(handle, "vehicle.forageWagon") or hasXMLProperty(handle, "vehicle.baler") then
        return nil
    end
    local unit = getXMLInt(handle, "vehicle.forageWagon.additives#fillUnitIndex")
    if unit == nil or unit < 1 or unit == (getXMLInt(handle, "vehicle.forageWagon#fillUnitIndex") or 1) then
        return nil
    end
    for _, cargo in pairs(cargoUnitsByConfig or {}) do
        if cargo[unit] then
            return nil
        end
    end
    local stockByConfig, any = {}, false
    local c = 0
    while true do
        local configKey = string.format("vehicle.fillUnit.fillUnitConfigurations.fillUnitConfiguration(%d)", c)
        if not xmlFile:hasProperty(configKey) then
            break
        end
        local capacity = xmlFile:getValue(string.format("%s.fillUnits.fillUnit(%d)#capacity", configKey, unit - 1))
        local usable = capacity ~= nil and capacity > 0 and capacity ~= math.huge
        stockByConfig[c + 1] = usable and capacity or 0   -- 0: this tank setup has no additive tank
        any = any or usable
        c = c + 1
    end
    return any and { unit = unit, role = "additive", stockByConfig = stockByConfig } or nil
end


-- The stock liters of that tank in tank setup `configIndex`; 0 without one.
function SoValueConfig.ownTankStock(item, configIndex)
    local own = item ~= nil and item.soOwnTank or nil
    return own ~= nil and own.stockByConfig[configIndex or 1] or 0
end


-- 0.9.11.2 (Surfin, 2026-11-15): a harvester whose own crop tank is hidden in the
-- shop but unloads through a pipe - the Beans & Alpacas CASE IH Austoft 9900
-- and John Deere CH950 (1,200 l sugarcane, showInShop="false"). Their crop tank
-- counts as cargo although hidden. Not balers (cotton harvesters and the
-- BioBaler hide their module / bale chamber) and not pipe-less machines (the
-- Holaras onion drop harvester). Survey in PLAN_0.9.11.2.md. Raw XML reads:
-- <combine> is what the Combine part reads (Combine.lua:230, :731), <pipe> the
-- Pipe part. Returns the crop fill unit number, or nil.
local function hiddenCropUnit(xmlFile)
    local handle = xmlFile.handle
    if handle == nil or not hasXMLProperty(handle, "vehicle.combine")
        or not hasXMLProperty(handle, "vehicle.pipe") or hasXMLProperty(handle, "vehicle.baler") then
        return nil
    end
    return getXMLInt(handle, "vehicle.combine#fillUnitIndex") or 1
end


-- Stock cargo liters for each fill unit configuration of this XML. Returns:
--   total cargo liters per fillUnit configuration,
--   the set of cargo fill unit numbers per configuration,
--   soldFull: true when a cargo tank comes filled on purchase (#startFillLevel),
--   the stock liters per unit per configuration,
--   the set of HIDDEN crop units counted as cargo per configuration (0.9.11.2).
-- Nil when the vehicle has no cargo tank at all, or is a kind we leave alone.
function SoValueConfig.readCargoCapacities(xmlFile)
    -- Balers: only their additive tank and bunker (readBalerTanks above).
    -- PALLETS (0.9.3.0) and BIG BAGS (0.9.4.0) are in (Surfin, 2026-11-07).
    -- Something sold full arrives full at the new size and the extra contents
    -- are paid for (contentsExtra below), so no free goods.
    local balerRoles = nil
    if xmlFile:hasProperty("vehicle.baler") then
        balerRoles = SoValueConfig.readBalerTanks(xmlFile)
        if balerRoles == nil then
            return nil
        end
    end

    local consumers = consumerFillUnits(xmlFile)
    local cropUnit = balerRoles == nil and hiddenCropUnit(xmlFile) or nil
    local result = {}
    local cargoUnits = {}   -- per configuration: set of cargo fill unit numbers (1-based)
    local unitStock = {}    -- per configuration: fill unit number -> stock liters (0.9.8.4)
    local hiddenCrop = {}   -- per configuration: hidden crop units counted as cargo (0.9.11.2)
    local anyCargo = false
    local soldFull = false

    local c = 0
    while true do
        local configKey = string.format("vehicle.fillUnit.fillUnitConfigurations.fillUnitConfiguration(%d)", c)
        if not xmlFile:hasProperty(configKey) then
            break
        end

        local total = 0
        local units = {}
        local stocks = {}
        local hidden = {}
        local u = 0
        while true do
            local unitKey = string.format("%s.fillUnits.fillUnit(%d)", configKey, u)
            if not xmlFile:hasProperty(unitKey) then
                break
            end

            local capacity = xmlFile:getValue(unitKey .. "#capacity")
            local showInShop = xmlFile:getValue(unitKey .. "#showInShop", true)
            local kind = classifyFillTypes(xmlFile:getValue(unitKey .. "#fillTypes"))

            local isHiddenCrop = not showInShop and cropUnit == u + 1
            local isCargo = capacity ~= nil and capacity > 0 and capacity ~= math.huge
                and (showInShop or isHiddenCrop)
                and kind == nil
                and not consumers[u + 1]
            if isCargo and isHiddenCrop then
                hidden[u + 1] = true
            end
            if balerRoles ~= nil then
                -- a baler: only the tanks readBalerTanks named; the additive
                -- tank even though the shop hides it
                local role = balerRoles[u + 1]
                isCargo = capacity ~= nil and capacity > 0 and capacity ~= math.huge
                    and (role == "additive" or (role == "bunker" and showInShop))
            end
            if isCargo then
                total = total + capacity
                units[u + 1] = true
                stocks[u + 1] = capacity
                -- The game fills new purchases from these two (FillUnit.lua:455-466).
                if xmlFile:getValue(unitKey .. "#startFillLevel") ~= nil and xmlFile:getValue(unitKey .. "#startFillType") ~= nil then
                    soldFull = true
                end
            end
            u = u + 1
        end

        result[c + 1] = total
        cargoUnits[c + 1] = units
        unitStock[c + 1] = stocks
        hiddenCrop[c + 1] = hidden
        if total > 0 then
            anyCargo = true
        end
        c = c + 1
    end

    if not anyCargo then
        return nil
    end
    return result, cargoUnits, soldFull, unitStock, hiddenCrop
end


-- SEED CARTS (0.9.13.2, Surfin: "The Nexat Seedhopper only has one capacity, even
-- though it accepts both seed and Fert"): a tank cart with no seeder parts of
-- its own (type fillableImplement / fillableImplementMultiAttach) that feeds a
-- seeder from two tanks. The Nexat pack's Seedhopper: fill unit 1
-- fillTypes="seeds" 2,500 l, fill unit 2 fillTypes="fertilizer" 18,000 l; the
-- Plains & Prairies Vaderstad aircart PD1000 the same (none in the base game).
-- When one cargo tank of a tank setup takes only seeds and another only
-- fertilizer, it gets the same two rows as a seeder.
local function readSeedCartTanks(xmlFile, cargoUnitsByConfig)
    local c = 0
    while true do
        local configKey = string.format("vehicle.fillUnit.fillUnitConfigurations.fillUnitConfiguration(%d)", c)
        if not xmlFile:hasProperty(configKey) then
            return nil
        end
        local cargo = cargoUnitsByConfig ~= nil and cargoUnitsByConfig[c + 1] or nil
        local seedUnit, fertilizerUnit = nil, nil
        local u = 0
        while true do
            local unitKey = string.format("%s.fillUnits.fillUnit(%d)", configKey, u)
            if not xmlFile:hasProperty(unitKey) then
                break
            end
            local unit = u + 1
            local fillTypes = string.lower(string.match(xmlFile:getValue(unitKey .. "#fillTypes") or "", "^%s*(.-)%s*$"))
            if cargo ~= nil and cargo[unit] then
                if fillTypes == "seeds" and seedUnit == nil then
                    seedUnit = unit
                elseif fillTypes == "fertilizer" and fertilizerUnit == nil then
                    fertilizerUnit = unit
                end
            end
            u = u + 1
        end
        if seedUnit ~= nil and fertilizerUnit ~= nil then
            return {
                { unit = seedUnit, role = "seeds" },
                { unit = fertilizerUnit, role = "fertilizer" },
            }
        end
        c = c + 1
    end
end


-- SEEDERS (0.9.8.4, Surfin: "a lot of times you want the seeder to hold more fert
-- than seed or vice versa"): a seeder names its seed tank in
-- <sowingMachine fillUnitIndex> and its fertilizer tank in <sprayer
-- fillUnitIndex> (base Bednar Omega 6000 FL: 1 and 2; the tank setup option
-- only changes their sizes). When both are separate cargo tanks, the shop
-- shows one capacity row per tank. Returns { {unit, role}, ... } or nil.
-- Read raw (both default to fill unit 1 in the game when the attribute is
-- missing: SowingMachine / Sprayer onLoad).
function SoValueConfig.readSeederTanks(xmlFile, cargoUnitsByConfig)
    local handle = xmlFile.handle
    if handle == nil then
        return nil
    end
    local hasSowing = hasXMLProperty(handle, "vehicle.sowingMachine")
    local hasSprayer = hasXMLProperty(handle, "vehicle.sprayer")
    -- Not a full seeder: maybe a seed cart (above). 0.9.13.3 (Surfin's R1 test):
    -- 0.9.13.2 only looked when BOTH parts were missing, which caught the
    -- Seedhopper but not the PD1000 air cart - its XML has a <sprayer
    -- fillUnitIndex="2"> (it feeds the seeder's fertilizer) and no
    -- <sowingMachine>.
    if not (hasSowing and hasSprayer) then
        return readSeedCartTanks(xmlFile, cargoUnitsByConfig)
    end
    local seedUnit = getXMLInt(handle, "vehicle.sowingMachine#fillUnitIndex") or 1
    local fertilizerUnit = getXMLInt(handle, "vehicle.sprayer#fillUnitIndex") or 1
    if seedUnit == fertilizerUnit then
        return nil
    end
    -- ANY tank setup with both tanks (0.9.8.5): five base seeders list their
    -- seed-only setup first (AgroMasz Aquila 400, Great Plains 1500, Horsch
    -- Maestro 975RX, Poettinger Aerosem VT 5000 DD, Sola Velox 300), so
    -- looking at the first setup alone missed them.
    local found = false
    for _, cargo in pairs(cargoUnitsByConfig or {}) do
        if cargo[seedUnit] and cargo[fertilizerUnit] then
            found = true
        end
    end
    if not found then
        return nil
    end
    return {
        { unit = seedUnit, role = "seeds" },
        { unit = fertilizerUnit, role = "fertilizer" },
    }
end


-- MODE SIZES (0.9.13.2, Surfin's Nexat Seedhopper). Its XML has a
-- <fillUnitModeSwitch> listing modes and the tank sizes each one uses
-- (Tempo: unit 1 2,500 l, unit 2 18,000 l; Inspire: 4,500 / 13,500). That is
-- the DLC's own script - not in the base game, and we don't read it - which
-- sets the tanks to those STOCK sizes after load, wiping a Custom capacity
-- size (Surfin's x1.95 hopper unloaded exactly 4,500 l). Read raw from the
-- item's own XML: { [fill unit] = { [liters] = true } }, or nil. The vehicle
-- side (StoreOptions.lua) scales exactly these sizes and nothing else.
function SoValueConfig.readModeStocks(xmlFile)
    local handle = xmlFile.handle
    if handle == nil or not hasXMLProperty(handle, "vehicle.fillUnitModeSwitch") then
        return nil
    end
    local stocks = {}
    local any = false
    local m = 0
    while true do
        local modeKey = string.format("vehicle.fillUnitModeSwitch.fillUnitMode(%d)", m)
        if not hasXMLProperty(handle, modeKey) then
            break
        end
        local u = 0
        while true do
            local key = string.format("%s.fillUnit(%d)", modeKey, u)
            if not hasXMLProperty(handle, key) then
                break
            end
            local index = getXMLInt(handle, key .. "#fillUnitIndex")
            local capacity = getXMLFloat(handle, key .. "#capacity")
            if index ~= nil and capacity ~= nil and capacity > 0 then
                stocks[index] = stocks[index] or {}
                stocks[index][capacity] = true
                any = true
            end
            u = u + 1
        end
        m = m + 1
    end
    return any and stocks or nil
end


-- Is `capacity` one of the mode sizes in `set` (half a liter either way)?
function SoValueConfig.isModeStock(set, capacity)
    if set == nil or type(capacity) ~= "number" then
        return false
    end
    for liters in pairs(set) do
        if math.abs(liters - capacity) < 0.5 then
            return true
        end
    end
    return false
end


-- True when at least one discharge point empties a cargo tank, looking where
-- Dischargeable:onLoad looks (Dischargeable.lua:225-245: the dischargeable
-- configurations, or the plain list when there are none).
function SoValueConfig.hasCargoDischarge(xmlFile, cargoUnitsByConfig)
    local function check(base)
        local i = 0
        while true do
            local key = string.format("%s.dischargeNode(%d)", base, i)
            if not xmlFile:hasProperty(key) then
                return false
            end
            local fillUnitIndex = xmlFile:getValue(key .. "#fillUnitIndex")
            for _, units in pairs(cargoUnitsByConfig or {}) do
                if fillUnitIndex ~= nil and units[fillUnitIndex] then
                    return true
                end
            end
            i = i + 1
        end
    end

    local c = 0
    while xmlFile:hasProperty(string.format("vehicle.dischargeable.dischargeableConfigurations.dischargeableConfiguration(%d)", c)) do
        if check(string.format("vehicle.dischargeable.dischargeableConfigurations.dischargeableConfiguration(%d)", c)) then
            return true
        end
        c = c + 1
    end
    return check("vehicle.dischargeable")
end


-- -------------------------------------------------------------
-- Numbers
-- -------------------------------------------------------------

local function isStock(factor)
    return factor == nil or math.abs(factor - 1) < 0.0001
end


-- Turns the typed capacity into a factor. Returns factor, or nil + reason.
--   ""  / "stock"     -> 1
--   "x2.5" / "2.5x"   -> 2.5
--   "30000" / "30,000" -> 30000 liters, divided by the stock size
function SoValueConfig.parseCapacityInput(text, stockLiters)
    local s = string.lower(tostring(text or ""))
    s = string.gsub(s, "%s+", "")
    if s == "" or s == "stock" then
        return 1
    end

    local multiplier = string.match(s, "^x([%d%.]+)$") or string.match(s, "^([%d%.]+)x$")
    if multiplier ~= nil then
        local value = tonumber(multiplier)
        if value == nil or value <= 0 then
            return nil, "bad"
        end
        return value
    end

    -- Plain liters; allow thousands separators and a trailing "l".
    local liters = string.gsub(s, "[,']", "")
    liters = string.gsub(liters, "l$", "")
    local value = tonumber(liters)
    if value == nil or value <= 0 or stockLiters == nil or stockLiters <= 0 then
        return nil, "bad"
    end
    return value / stockLiters
end


-- The largest capacity factor this stock size may get (10 million liters in total).
function SoValueConfig.maxFactor(stockLiters)
    if stockLiters == nil or stockLiters <= 0 then
        return 1
    end
    return math.max(1, SoValueConfig.MAX_LITERS / stockLiters)
end


-- Keeps a capacity factor inside the limits; also says whether it had to.
function SoValueConfig.clampFactor(factor, stockLiters)
    local clamped = math.max(SoValueConfig.MIN_FACTOR, math.min(SoValueConfig.maxFactor(stockLiters), factor))
    return clamped, clamped ~= factor
end


-- The speed limit for one discharge point, in the same units as `stockSpeed`.
-- A point already faster than the cap in its own XML keeps its stock speed as
-- the limit: we never slow a vehicle below what its maker set.
function SoValueConfig.speedLimit(stockSpeed, capInSameUnits)
    return math.max(capInSameUnits, stockSpeed or 0)
end


-- The unloading speed for one discharge point (any unit, same as stockSpeed).
--   dischargeValue: AUTO, MAX or a factor;  capacityFactor: the tank's factor.
function SoValueConfig.dischargeSpeed(stockSpeed, dischargeValue, capacityFactor, capInSameUnits)
    local limit = SoValueConfig.speedLimit(stockSpeed, capInSameUnits)
    if dischargeValue == SoValueConfig.MAX then
        return limit
    end
    local factor = dischargeValue
    if dischargeValue == nil or dischargeValue == SoValueConfig.AUTO then
        factor = capacityFactor or 1
    end
    return math.min(stockSpeed * factor, limit)
end


-- "x3" or "x2.5" (at most two decimals, no trailing zeros).
function SoValueConfig.formatFactor(factor)
    local text = string.format("%.2f", factor)
    text = string.gsub(text, "0+$", "")
    text = string.gsub(text, "%.$", "")
    return "x" .. text
end


-- "Auto", "x10", "Max" - for the log.
function SoValueConfig.formatDischargeValue(value)
    if value == nil or value == SoValueConfig.AUTO then
        return "auto"
    end
    if value == SoValueConfig.MAX then
        return "max"
    end
    return SoValueConfig.formatFactor(value)
end


-- "45,000 l (x3)" or "15,000 l (stock)".
function SoValueConfig.capacityText(stockLiters, factor)
    local liters = g_i18n:formatVolume((stockLiters or 0) * (factor or 1), 0)
    if isStock(factor) then
        return string.format("%s (%s)", liters, string.lower(g_i18n:getText("SO_value_stock")))
    end
    return string.format("%s (%s)", liters, SoValueConfig.formatFactor(factor))
end


-- -------------------------------------------------------------
-- The Custom capacity option class (one typed value)
-- -------------------------------------------------------------
SoValueConfigItem = {}
local SoValueConfigItem_mt = Class(SoValueConfigItem, VehicleConfigurationItem)

function SoValueConfigItem.new(configName, customMt)
    return SoValueConfigItem:superClass().new(configName, customMt or SoValueConfigItem_mt)
end


-- Called once per store item after the game read its XML (ConfigurationUtil
-- .lua:514). We add the single carrier option on vehicles with a cargo tank.
function SoValueConfigItem.postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
    -- A vehicle that declares this row itself wins; never fight it.
    if #configurationItems > 0 or configName ~= SoValueConfig.CAPACITY then
        return
    end

    local stockByConfig, cargoUnitsByConfig, soldFull, unitStockByConfig, hiddenCropByConfig = SoValueConfig.readCargoCapacities(xmlFile)
    if stockByConfig == nil then
        return
    end

    local item = SoValueConfigItem.new(configName)
    item.soSoldFull = soldFull
    item.soUnitStockByConfig = unitStockByConfig
    item.soHiddenCropByConfig = hiddenCropByConfig   -- 0.9.11.2: shown on the HUD once enlarged
    item.soModeStocks = SoValueConfig.readModeStocks(xmlFile)   -- 0.9.13.2: Nexat Seedhopper
    -- Seeders with separate seed and fertilizer tanks get a row per tank (0.9.8.4).
    item.soSplit = SoValueConfig.readSeederTanks(xmlFile, cargoUnitsByConfig)
    -- Balers (0.9.9.6): always a row per tank ("Capacity - Bunker" /
    -- "Capacity - Additive"), never one Custom capacity row, so it's clear
    -- the bale itself doesn't change.
    local _, balerSplit = SoValueConfig.readBalerTanks(xmlFile)
    if balerSplit ~= nil then
        item.soSplit = balerSplit
        item.soIsBaler = true
    end
    item.soOwnTank = SoValueConfig.readWagonAdditive(xmlFile, cargoUnitsByConfig)   -- 0.9.15.19: forage wagons
    -- A shop stand-in ("buy 1-8 bags") spawns the real item; whether that one
    -- comes full is looked up later (MultipleItemPurchase.lua:183-206).
    local spawnFilename = xmlFile:getValue("vehicle.multipleItemPurchase#filename")
    if spawnFilename ~= nil and xmlFile:getValue("vehicle.multipleItemPurchase#isVehicle", false) then
        item.soSpawnFilename = Utils.getFilename(spawnFilename, baseDir)
    end
    -- Pallets and big bags (0.9.9.0, Surfin: "contents only"): no tank price.
    -- Every one carries the game's Pallet part (bigBag and treeSaplingPallet
    -- types are children of "pallet", dataS vehicleTypes.xml).
    local typeEntry = SoWorkSpeed ~= nil and SoWorkSpeed.getTypeEntry(xmlFile, customEnvironment) or nil
    item.soIsPallet = item.soSpawnFilename ~= nil or (Pallet ~= nil and typeEntry ~= nil and typeEntry.specializations ~= nil
        and SpecializationUtil.hasSpecialization(Pallet, typeEntry.specializations))
    -- Trailers (0.9.9.4, Surfin: "doubling on trailers only"): the tipping-trailer
    -- part and no engine - tippers, semis, auger and forage wagons, mixer and
    -- water trailers, stone pickers (dataS vehicleTypes.xml). Everything else
    -- with a tank (combines, sprayers, seeders, trucks...) is priced as a machine.
    item.soIsTrailer = Trailer ~= nil and typeEntry ~= nil and typeEntry.specializations ~= nil
        and SpecializationUtil.hasSpecialization(Trailer, typeEntry.specializations)
        and not SpecializationUtil.hasSpecialization(Motorized, typeEntry.specializations)
    item.name = g_i18n:getText("SO_config_capacity")
    item.price = 0
    item.isDefault = true
    item.isSelectable = true
    item.saveId = "value"
    item.overwrittenTitle = item.name
    item.configKey = string.format("%s.%sConfiguration(0)", baseKey, configName)
    item.soStockByConfig = stockByConfig
    item.soCargoUnitsByConfig = cargoUnitsByConfig

    table.insert(configurationItems, item)
    item:setIndex(#configurationItems)
    SoValueConfig.counts[configName] = SoValueConfig.counts[configName] + 1

    SoValueConfigItem:superClass().postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
end


-- Savegame: <configuration name="soCapacity" id="value" isActive="true" soFactor="3"/>
-- 0.9.8.4: a seeder with its own size per tank adds soUnits="1=1.5 2=3" (fill
-- unit number = factor). A tank without its own entry uses soFactor, so saves
-- from before stay as they were.
local function unitsToString(units)
    local parts = {}
    for unit, factor in pairs(units or {}) do
        table.insert(parts, string.format("%d=%s", unit, tostring(factor)))
    end
    table.sort(parts)
    return table.concat(parts, " ")
end


local function unitsFromString(text)
    local units = nil
    for unit, factor in string.gmatch(tostring(text or ""), "(%d+)=([%d%.eE%+%-]+)") do
        local u, f = tonumber(unit), tonumber(factor)
        if u ~= nil and f ~= nil then
            units = units or {}
            units[u] = f
        end
    end
    return units
end


function SoValueConfigItem:saveToXMLFile(xmlFile, key, isActive, configurationData)
    SoValueConfigItem:superClass().saveToXMLFile(self, xmlFile, key, isActive, configurationData)
    if configurationData ~= nil and configurationData.factor ~= nil then
        xmlFile:setValue(key .. "#soFactor", configurationData.factor)
    end
    if configurationData ~= nil and configurationData.units ~= nil and next(configurationData.units) ~= nil then
        xmlFile:setValue(key .. "#soUnits", unitsToString(configurationData.units))
    end
end


function SoValueConfigItem:loadFromSavegameXMLFile(xmlFile, key, configurationData)
    SoValueConfigItem:superClass().loadFromSavegameXMLFile(self, xmlFile, key, configurationData)
    configurationData.factor = xmlFile:getValue(key .. "#soFactor")
    configurationData.units = unitsFromString(xmlFile:getValue(key .. "#soUnits"))
end


-- Multiplayer sync. Must read exactly what was written, in the same order.
function SoValueConfigItem:writeToStream(streamId, connection, configurationData)
    local factor = 1
    if configurationData ~= nil and configurationData.factor ~= nil then
        factor = configurationData.factor
    end
    streamWriteFloat32(streamId, factor)
    local list = {}
    for unit, unitFactor in pairs(configurationData ~= nil and configurationData.units or {}) do
        table.insert(list, { unit, unitFactor })
    end
    streamWriteUIntN(streamId, math.min(#list, 15), 4)
    for i = 1, math.min(#list, 15) do
        streamWriteUIntN(streamId, list[i][1], 8)
        streamWriteFloat32(streamId, list[i][2])
    end
end


function SoValueConfigItem:readFromStream(streamId, connection, configurationData)
    configurationData.factor = streamReadFloat32(streamId)
    local count = streamReadUIntN(streamId, 4)
    configurationData.units = nil
    for _ = 1, count do
        local unit = streamReadUIntN(streamId, 8)
        local unitFactor = streamReadFloat32(streamId)
        configurationData.units = configurationData.units or {}
        configurationData.units[unit] = unitFactor
    end
end


-- The workshop asks this to decide whether "Confirm" is allowed
-- (ConfigurationUtil.getConfigurationDataHasChanged, lines 350-377).
function SoValueConfigItem:hasDataChanged(configurationData1, configurationData2)
    local a = configurationData1 or {}
    local b = configurationData2 or {}
    if math.abs((a.factor or 1) - (b.factor or 1)) > 0.0001 then
        return true
    end
    local seen = {}
    for unit in pairs(a.units or {}) do
        seen[unit] = true
    end
    for unit in pairs(b.units or {}) do
        seen[unit] = true
    end
    local ownUnit = self.soOwnTank ~= nil and self.soOwnTank.unit or nil
    for unit in pairs(seen) do
        -- a wagon's additive tank without a size of its own is stock (0.9.15.19)
        local fa = (a.units ~= nil and a.units[unit]) or (unit ~= ownUnit and a.factor) or 1
        local fb = (b.units ~= nil and b.units[unit]) or (unit ~= ownUnit and b.factor) or 1
        if math.abs(fa - fb) > 0.0001 then
            return true
        end
    end
    return false
end


function SoValueConfigItem.registerSavegameXMLPaths(schema, basePath)
    SoValueConfigItem:superClass().registerSavegameXMLPaths(schema, basePath)
    schema:register(XMLValueType.FLOAT, basePath .. "#soFactor", "StoreOptions typed value (x1 = stock)")
    schema:register(XMLValueType.STRING, basePath .. "#soUnits", "StoreOptions size per tank: fill unit=factor, space separated")
end


-- -------------------------------------------------------------
-- The Unloading speed option class (a normal list of options)
-- -------------------------------------------------------------
-- Built in Lua the way the game builds options from XML: one item per choice,
-- with a name (what the arrow row shows), a saveId (what the savegame keeps)
-- and isDefault. The game draws, saves, syncs and compares it from there.
-- Savegame: <configuration name="soDischarge" id="x10" isActive="true"/>
SoDischargeConfigItem = {}
local SoDischargeConfigItem_mt = Class(SoDischargeConfigItem, VehicleConfigurationItem)

function SoDischargeConfigItem.new(configName, customMt)
    return SoDischargeConfigItem:superClass().new(configName, customMt or SoDischargeConfigItem_mt)
end


function SoDischargeConfigItem.postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
    if #configurationItems > 0 or configName ~= SoValueConfig.DISCHARGE then
        return
    end
    -- Only on vehicles that pour cargo out somewhere.
    local stockByConfig, cargoUnitsByConfig = SoValueConfig.readCargoCapacities(xmlFile)
    if stockByConfig == nil or not SoValueConfig.hasCargoDischarge(xmlFile, cargoUnitsByConfig) then
        return
    end

    local title = g_i18n:getText("SO_config_discharge")
    for i, option in ipairs(SoValueConfig.DISCHARGE_OPTIONS) do
        local item = SoDischargeConfigItem.new(configName)
        if option.textKey ~= nil then
            item.name = g_i18n:getText(option.textKey)
        else
            item.name = SoValueConfig.formatFactor(option.value)
        end
        item.price = 0
        item.isDefault = option.isDefault == true
        item.isSelectable = true
        item.saveId = option.saveId
        item.overwrittenTitle = title
        item.configKey = string.format("%s.%sConfiguration(%d)", baseKey, configName, i - 1)
        item.soDischarge = option.value
        table.insert(configurationItems, item)
        item:setIndex(#configurationItems)
    end
    SoValueConfig.counts[configName] = SoValueConfig.counts[configName] + 1

    SoDischargeConfigItem:superClass().postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
end


-- -------------------------------------------------------------
-- Looking values up (shop and vehicle side)
-- -------------------------------------------------------------

-- The value a vehicle (or the shop) has stored for a typed row, or `default`.
function SoValueConfig.getValueFrom(configurations, configurationData, configName, default)
    if configurations == nil or configurationData == nil then
        return default
    end
    local configId = configurations[configName]
    local data = configurationData[configName]
    if configId == nil or data == nil or data[configId] == nil or data[configId].factor == nil then
        return default
    end
    return data[configId].factor
end


-- The capacity factor a vehicle or the shop has, or 1.
function SoValueConfig.getFactorFrom(configurations, configurationData, configName)
    return SoValueConfig.getValueFrom(configurations, configurationData, configName, 1)
end


-- The whole Custom capacity data table ({ factor, units }) or nil.
function SoValueConfig.getCapacityData(configurations, configurationData)
    if configurations == nil or configurationData == nil then
        return nil
    end
    local configId = configurations[SoValueConfig.CAPACITY]
    local data = configurationData[SoValueConfig.CAPACITY]
    return configId ~= nil and data ~= nil and data[configId] or nil
end


-- One tank's factor (0.9.8.4): its own size if it has one (seeders), else
-- the vehicle's factor, else 1.
function SoValueConfig.getUnitFactor(configurations, configurationData, unitIndex)
    local data = SoValueConfig.getCapacityData(configurations, configurationData)
    if data == nil then
        return 1
    end
    if data.units ~= nil and data.units[unitIndex] ~= nil then
        return data.units[unitIndex]
    end
    return data.factor or 1
end


-- The same for a tank of this store item's Custom capacity option (0.9.15.19). A
-- forage wagon's additive tank follows only its OWN size, never the vehicle's: a
-- wagon saved with a x3 crop tank must not get a x3 additive tank with it.
function SoValueConfig.getTankFactor(item, configurations, configurationData, unitIndex)
    if item ~= nil and item.soOwnTank ~= nil and item.soOwnTank.unit == unitIndex then
        local data = SoValueConfig.getCapacityData(configurations, configurationData)
        return data ~= nil and data.units ~= nil and data.units[unitIndex] or 1
    end
    return SoValueConfig.getUnitFactor(configurations, configurationData, unitIndex)
end


-- Any tank not at stock?
function SoValueConfig.hasCapacityChoice(configurations, configurationData)
    local data = SoValueConfig.getCapacityData(configurations, configurationData)
    if data == nil then
        return false
    end
    if not isStock(data.factor) then
        return true
    end
    for _, factor in pairs(data.units or {}) do
        if not isStock(factor) then
            return true
        end
    end
    return false
end


-- The biggest factor of any tank (the machine's R-key intake follows it).
function SoValueConfig.getMaxUnitFactor(configurations, configurationData)
    local data = SoValueConfig.getCapacityData(configurations, configurationData)
    if data == nil then
        return 1
    end
    local largest = data.factor or 1
    for _, factor in pairs(data.units or {}) do
        largest = math.max(largest, factor)
    end
    return largest
end


-- The chosen Unloading speed of a vehicle: AUTO, MAX or a factor. Auto when
-- the vehicle has no such row (bought before 0.9.1.0, or not a cargo vehicle).
function SoValueConfig.getDischargeValue(configFileName, configurations)
    local configId = configurations ~= nil and configurations[SoValueConfig.DISCHARGE] or nil
    local item = DriveTuneConfig.getConfigItem(configFileName, SoValueConfig.DISCHARGE, configId)   -- the game's lookup (0.9.9.5)
    if item == nil or item.soDischarge == nil then
        return SoValueConfig.AUTO
    end
    return item.soDischarge
end


-- One row's first option of a store item, or nil. Used by the vehicle side
-- (StoreOptions.lua) to know which tanks are cargo.
function SoValueConfig.getConfigItem(configFileName, configName)
    local storeItem = configFileName ~= nil and g_storeManager:getItemByXMLFilename(configFileName) or nil
    if storeItem == nil or storeItem.configurations == nil then
        return nil
    end
    local items = storeItem.configurations[configName]
    return items ~= nil and items[1] or nil
end


function SoValueConfig.getCapacityItem(configFileName)
    return SoValueConfig.getConfigItem(configFileName, SoValueConfig.CAPACITY)
end


-- -------------------------------------------------------------
-- The Custom capacity shop row
-- -------------------------------------------------------------

-- The shop's fill unit choice decides which stock size we show.
-- BUNDLES (0.9.8.3): a store item made of several vehicles bought together
-- (the base Lode King Prestige Super-B = front + back trailer, 2 x 20,200 l
-- each) shows ONE set of rows, built from the first vehicle's options
-- (StoreManager.lua:779-797), so the row only knew the front trailer's
-- 40,400 l while the info panel added up both (80.8 m3, Surfin's screenshot
-- 2026-11-08). Every vehicle of the bundle gets the same factor at purchase,
-- so the row shows - and typed liters mean - the whole set.
-- The tank setup (fill unit configuration) the vehicle will REALLY get
-- (0.9.8.6). Some vehicles don't let you pick it directly: another option
-- picks it for you through a dependentConfiguration. The base Poettinger
-- Aerosem VT 5000 DD's "Tank setup" is a vehicle type option whose fertilizer
-- choice sets fillUnit to 2 (aerosemVT5000DD.xml:838-845); the game hides the
-- real fillUnit row and only applies the switch when the vehicle is built
-- (VehicleLoadingData:getConfigurations, gameSource2 :150-164), so in the shop
-- screen.configurations.fillUnit still said 1 and our rows showed the
-- seed-only 2,800 l (Surfin's screenshot, 2026-11-08). Same walk as the game's.
function SoValueConfig.shopFillUnitIndex(screen)
    return SoValueConfig.fillUnitIndexFor(screen.storeItem, screen.configurations)
end


-- The same walk for any store item + chosen options (0.9.9.0: the price of a
-- purchase is worked out again without the shop screen).
function SoValueConfig.fillUnitIndexFor(storeItem, configurations)
    return SoValueConfig.chosenIndexFor(storeItem, configurations, "fillUnit") or 1
end


-- ... for any option name (0.9.15.3); nil when nothing is chosen.
function SoValueConfig.chosenIndexFor(storeItem, configurations, wantedName)
    configurations = configurations or {}
    local index = configurations[wantedName]
    if storeItem == nil or storeItem.configurations == nil then
        return index
    end
    for configName, items in pairs(storeItem.configurations) do
        local configId = configurations[configName]
        if configId == nil and ConfigurationUtil.getDefaultConfigIdFromItems ~= nil then
            configId = ConfigurationUtil.getDefaultConfigIdFromItems(items)
        end
        local item = configId ~= nil and items[configId] or nil
        if item ~= nil and item.dependentConfigurations ~= nil then
            for _, dependent in ipairs(item.dependentConfigurations) do
                if dependent.name == wantedName and dependent.index ~= nil then
                    index = dependent.index
                end
            end
        end
    end
    return index
end


-- 0.9.15.3 (Surfin, 2026-12-18, Fliegl ASW 271): can the chosen Vehicle type
-- option use this row (Working speed, Usage)? Yes for every item without such
-- options, and for bundles (one row for several vehicles, left as it was).
-- soTypeUse: SoWorkSpeed.readTypeUse.
function SoValueConfig.typeCanUse(storeItem, configurations, rowName)
    local all = storeItem ~= nil and storeItem.configurations or nil
    local items = all ~= nil and all[rowName] or nil
    local use = items ~= nil and items[1] ~= nil and items[1].soTypeUse or nil
    local typeItems = all ~= nil and all.vehicleType or nil
    if use == nil or typeItems == nil or storeItem.bundleInfo ~= nil then
        return true
    end
    local index = SoValueConfig.chosenIndexFor(storeItem, configurations, "vehicleType")
    if index == nil and ConfigurationUtil.getDefaultConfigIdFromItems ~= nil then
        index = ConfigurationUtil.getDefaultConfigIdFromItems(typeItems)
    end
    local chosen = index ~= nil and typeItems[index] or nil
    local name = chosen ~= nil and chosen.vehicleType or nil
    local answer = name ~= nil and use.byName[name]
    if answer == nil or name == nil then
        return use.main   -- no type of its own: the item's own type
    end
    return answer
end


-- Which of those rows the chosen option has, as a text to compare: a change
-- means the rows must be drawn again (SoValueConfig.checkTypeRows).
local TYPE_ROWS = { "soWorkSpeed", "soUsage" }

local function typeRowsKey(storeItem, configurations)
    local parts = {}
    for _, rowName in ipairs(TYPE_ROWS) do
        table.insert(parts, tostring(SoValueConfig.typeCanUse(storeItem, configurations, rowName)))
    end
    -- 0.9.15.17: a Mole takes three rows away (takeOutMoleRows)
    table.insert(parts, tostring(SoMole ~= nil and SoMole.isChosen(storeItem, configurations)))
    return table.concat(parts, ",")
end


local function shopStockLiters(screen, item)
    local index = SoValueConfig.shopFillUnitIndex(screen)
    local storeItem = screen.storeItem
    local bundleItems = storeItem ~= nil and storeItem.bundleInfo ~= nil and storeItem.bundleInfo.bundleItems or nil
    if bundleItems ~= nil and #bundleItems > 0 then
        local total = 0
        for _, bundleItem in ipairs(bundleItems) do
            local part = bundleItem.item
            local items = part ~= nil and part.configurations ~= nil and part.configurations[SoValueConfig.CAPACITY] or nil
            local partItem = items ~= nil and items[1] or nil
            if partItem ~= nil and partItem.soStockByConfig ~= nil then
                total = total + (partItem.soStockByConfig[index] or partItem.soStockByConfig[1] or 0)
            end
        end
        if total > 0 then
            return total
        end
    end
    return item.soStockByConfig[index] or item.soStockByConfig[1] or 0
end


-- Stores a typed row's data table in the shop's choice. Always stored, stock
-- included: the workshop only notices a change in entries that exist
-- (ConfigurationUtil.lua:359-374).
function SoValueConfig.setShopData(screen, configName, data)
    local configId = screen.configurations[configName] or 1
    screen.configurations[configName] = configId
    screen.configurationData[configName] = screen.configurationData[configName] or {}
    screen.configurationData[configName][configId] = data
end


local function shopCapacityFactor(screen)
    return SoValueConfig.getFactorFrom(screen.configurations, screen.configurationData, SoValueConfig.CAPACITY)
end


-- -------------------------------------------------------------
-- Typed row KINDS (0.9.7.0)
-- -------------------------------------------------------------
-- Custom capacity and Working speed share the field, the typing window, the
-- undo and the price label below. What differs lives in a "kind":
--   configName, rowText(screen, row), editText(screen, row), prompt(screen, row),
--   apply(screen, row, text) -> true when the value changed, allowed (characters
--   that may be typed), priceExtra(screen), isOn() (its settings module).
SoValueConfig.ROW_KINDS = {}
-- The typed rows drawn after the game's own rows, top to bottom (Custom
-- capacity has its own place, above Unloading speed).
SoValueConfig.TYPED_ROW_ORDER = { "soCropTank", "soWorkSpeed" }

local CAPACITY_KIND = { configName = SoValueConfig.CAPACITY }
SoValueConfig.ROW_KINDS[SoValueConfig.CAPACITY] = CAPACITY_KIND

-- What the row shows when you are not typing: "45,000 l (x3)".
function CAPACITY_KIND.rowText(screen, row)
    return SoValueConfig.capacityText(shopStockLiters(screen, row.item), shopCapacityFactor(screen))
end

-- What the field and the typing window start with: the size in plain liters
-- (Surfin's design: the field holds the capacity, you edit it).
function CAPACITY_KIND.editText(screen, row)
    return tostring(math.floor(shopStockLiters(screen, row.item) * shopCapacityFactor(screen) + 0.5))
end

function CAPACITY_KIND.prompt(screen, row)
    return string.format(g_i18n:getText("SO_prompt_capacity"), g_i18n:formatVolume(shopStockLiters(screen, row.item), 0))
end

-- Contents of something sold full (0.9.4.0) plus, in Paid mode, the bigger
-- tank itself (0.9.9.0, SoPricing.lua).
function CAPACITY_KIND.priceExtra(screen)
    local charge = screen.soCapacityCharge or 0
    -- a forage wagon's additive tank shows its share on its own row (0.9.15.19)
    local items = screen.storeItem ~= nil and screen.storeItem.configurations ~= nil
        and screen.storeItem.configurations[SoValueConfig.CAPACITY] or nil
    local own = items ~= nil and items[1] ~= nil and items[1].soOwnTank or nil
    if own ~= nil and screen.soCapacityShares ~= nil then
        charge = charge - (screen.soCapacityShares[own.unit] or 0)
    end
    return (screen.soContentsExtra or 0) + charge
end

function CAPACITY_KIND.isOn()
    return SoSettings == nil or SoSettings.isCapacityOn()
end


function SoValueConfig.rowText(screen, row)
    return row.kind.rowText(screen, row)
end


local function editText(screen, row)
    return row.kind.editText(screen, row)
end


-- How the row looks and works. Every shop row holds all of these parts and the
-- game shows only the ones a row needs (seen in the log, 2026-11-07):
--   option (arrow box: background, left, right, text), yesNoOption,
--   color (button: colorImage, colorImageMetallic/Glossy/Matte, icon box,
--   overlay), title, price.
-- Rows are recycled for other options afterwards, so every change is
-- recorded and undone before the game builds its rows again.

local function remember(row, object, key)
    table.insert(row.undo, { object = object, key = key, value = rawget(object, key), hadKey = rawget(object, key) ~= nil })
end


local function hide(row, element)
    if element ~= nil then
        table.insert(row.undoVisible, { element = element, visible = element:getIsVisible() })
        element:setVisible(false)
    end
end


local function restoreRow(row)
    -- Our own text field is ours alone: stop typing and remove it.
    if row.field ~= nil then
        local field = row.field
        row.field = nil
        pcall(function()
            if field.forcePressed then
                field:setForcePressed(false)
            end
            FocusManager:removeElement(field)
            field:delete()
        end)
    end
    for i = #row.undoVisible, 1, -1 do
        local entry = row.undoVisible[i]
        entry.element:setVisible(entry.visible)
    end
    for i = #row.undo, 1, -1 do
        local entry = row.undo[i]
        if entry.hadKey then
            rawset(entry.object, entry.key, entry.value)
        else
            rawset(entry.object, entry.key, nil)
        end
    end
end


local function restoreRecycledRows(screen)
    local rows = screen.soRows
    screen.soRows = nil
    screen.soAddedRows = nil
    for i = #(rows or {}), 1, -1 do
        restoreRow(rows[i])
    end
end


local function neverFocus()
    return false
end


-- The characters a row's value may contain, as a lookup set.
function SoValueConfig.characterSet(characters)
    local set = {}
    for c in string.gmatch(characters, ".") do
        set[string.byte(c)] = true
    end
    return set
end

-- Only characters a capacity can contain: digits, x, . , ' l and spaces.
CAPACITY_KIND.allowed = SoValueConfig.characterSet("0123456789xX.,'lL ")


-- THE HAIL MARY (Surfin, 2026-11-07): a real text box inside the shop row. The
-- base game never does this in the shop; every typed value there goes through
-- a dialog. We copy the game's own text field out of its typing dialog
-- (TextInputDialog.INSTANCE.textElement, TextInputElement.lua) and put it where
-- the row's option box sits.
--
-- How the field behaves (TextInputElement.lua): click or accept starts typing
-- and switches the keyboard into typing mode, which blocks the shop's own keys
-- (setCaptureInput, 225-273). Enter, or clicking outside, finishes and raises
-- onEnterPressedCallback; Esc raises onEscPressedCallback (keyEvent 547-555,
-- mouseEvent 396-403). Callbacks get the target first (GuiElement:raiseCallback).
SoValueConfig.USE_TEXT_FIELD = true
SoValueConfig.CLICK_OPENS_DIALOG = true

function SoValueConfig.buildTextField(screen, listElement, row)
    if not SoValueConfig.USE_TEXT_FIELD or TextInputDialog == nil or TextInputDialog.INSTANCE == nil then
        return false
    end
    local source = TextInputDialog.INSTANCE.textElement
    local option = listElement:getDescendantByName("option")
    if source == nil or option == nil then
        return false
    end

    local field = source:clone(listElement, false, true, true)
    if field == nil then
        return false
    end
    row.field = field

    -- Same place and size as the option box: same parent, same layout values.
    field.position = table.clone(option.position)
    field.size = table.clone(option.size)
    field.anchors = table.clone(option.anchors)
    field.anchorDeltas = table.clone(option.anchorDeltas)
    field.pivot = table.clone(option.pivot)
    field.margin = table.clone(option.margin)
    field:updateAbsolutePosition()

    -- The pencil box. In the game's typing dialog it sits just OUTSIDE the
    -- field's right edge (fs25_dialogTextInputIconBox: 40px, anchorMiddleRight,
    -- position 40px; the field itself is shifted left to make room). In the
    -- row that would be past the panel edge, so: shrink it to the row height,
    -- narrow the field by its width, then nudge it so it ends exactly where
    -- the option box ended. Measured, not assumed, so it lands right either way.
    local rowLeft, rowBottom = field.absPosition[1], field.absPosition[2]
    local rowRight, rowHeight = field.absPosition[1] + field.absSize[1], field.absSize[2]
    local iconBox = nil
    for _, child in ipairs(field.elements or {}) do
        if string.find(tostring(child.profile), "IconBox", 1, true) then
            iconBox = child
        end
    end
    if iconBox ~= nil and iconBox.absSize[2] > 0 then
        local scale = math.min(1, rowHeight / iconBox.absSize[2])
        local boxWidth = iconBox.absSize[1] * scale
        local boxHeight = iconBox.absSize[2] * scale
        iconBox.anchorDeltas[3] = iconBox.anchorDeltas[1] + boxWidth
        iconBox.anchorDeltas[4] = iconBox.anchorDeltas[2] + boxHeight

        field.anchorDeltas[3] = field.anchorDeltas[3] - boxWidth
        field:updateAbsolutePosition()

        local dx = rowRight - (iconBox.absPosition[1] + iconBox.absSize[1])
        local dy = (rowBottom + rowHeight * 0.5) - (iconBox.absPosition[2] + iconBox.absSize[2] * 0.5)
        iconBox.anchorDeltas[1] = iconBox.anchorDeltas[1] + dx
        iconBox.anchorDeltas[3] = iconBox.anchorDeltas[3] + dx
        iconBox.anchorDeltas[2] = iconBox.anchorDeltas[2] + dy
        iconBox.anchorDeltas[4] = iconBox.anchorDeltas[4] + dy
        iconBox:updateAbsolutePosition()
        row.iconBox = iconBox
    end
    if field.absPosition[1] < rowLeft - 0.0001 then
        Logging.warning("%s text field ended up left of the row", SoValueConfig.TAG)
    end

    field.maxInputTextWidth = field.absSize[1] * 0.85
    field:setVisible(true)
    field:setDisabled(false)

    -- The option box and the colour button stay hidden (getOrCreateConfigItem
    -- shows only the colour button for a "color" row; hide that too).
    hide(row, listElement:getDescendantByName("color"))

    -- Behaviour.
    field.target = screen                 -- needs disableInputForDuration (FrameElement)
    field.name = "button"                 -- so the shop routes Enter/A to it (ShopConfigScreen.lua:1935-1949, 1908-1916)
    field.maxCharacters = 24
    field.applyProfanityFilter = false
    field.enterWhenClickOutside = true
    -- The copy carried the dialog's own callbacks; none of them may run here.
    field.onTextChangedCallback = nil
    field.onEnterCallback = nil
    field.onClickCallback = nil
    field.onHighlightCallback = nil
    field.onHighlightRemoveCallback = nil
    local allowed = row.kind.allowed or {}
    field.onIsUnicodeAllowedCallback = function(_, unicode)
        return allowed[unicode] == true
    end
    field.onEnterPressedCallback = function(_, element)
        SoValueConfig.applyText(screen, row, element.text)
    end
    field.onEscPressedCallback = function()
        SoValueConfig.updateRowTexts(screen)
    end
    field.onFocusCallback = function(_, element)
        screen:onFocusConfigurationOption(element)
    end
    field.onLeaveCallback = function(_, element)
        screen:onLeaveConfigurationOption(element)
    end

    -- What a click does. Surfin (2026-11-07, after the first test): clicked
    -- expecting a box to pop up -> CLICK_OPENS_DIALOG: the field and its pencil
    -- open the game's typing window (like his Farm Index search). Set it to
    -- false to type in place instead (worked in 0.8.8.2).
    local function isOver(element, posX, posY)
        return element ~= nil and element:getIsVisible()
            and GuiUtils.checkOverlayOverlap(posX, posY, element.absPosition[1], element.absPosition[2], element.absSize[1], element.absSize[2])
    end
    local iconBoxForClicks = row.iconBox
    local baseMouseEvent = field.mouseEvent
    field.mouseEvent = function(self, posX, posY, isDown, isUp, button, eventUsed)
        local over = isOver(self, posX, posY) or isOver(iconBoxForClicks, posX, posY)
        if SoValueConfig.CLICK_OPENS_DIALOG then
            if not eventUsed and over and self:getIsActive() then
                if isUp and button == Input.MOUSE_BUTTON_LEFT then
                    SoValueConfig.openDialog(screen, row)
                end
                return true
            end
            return eventUsed
        end
        -- Typing in place: a click on the pencil starts typing too.
        if not eventUsed and not self.forcePressed and isOver(iconBoxForClicks, posX, posY)
            and isUp and button == Input.MOUSE_BUTTON_LEFT then
            self:setForcePressed(true)
            return true
        end
        return baseMouseEvent(self, posX, posY, isDown, isUp, button, eventUsed)
    end
    local baseFocusActivate = field.onFocusActivate
    field.onFocusActivate = function(self)
        if SoValueConfig.CLICK_OPENS_DIALOG then
            SoValueConfig.openDialog(screen, row)
            return
        end
        baseFocusActivate(self)
    end

    -- Swap the shown text ("40,000 l (x5)") for the editable liters the moment
    -- typing starts, whether by mouse click or by Enter/A.
    local baseSetForcePressed = field.setForcePressed
    field.setForcePressed = function(self, force)
        if force and not self.forcePressed then
            self:setText(editText(screen, row))
        end
        baseSetForcePressed(self, force)
    end

    -- Focus: a fresh id (the copy carried the dialog field's), registered with
    -- the shop screen, which is the current focus GUI while rows are built
    -- (ShopConfigScreen.lua:1633-1641).
    field.focusId = nil
    field.focusChangeData = {}
    FocusManager:loadElementFromCustomValues(field)
    field.forceFocusScrollToTop = screen.focusableElementForScroll == nil
    screen.focusableElementForScroll = field
    listElement:getDescendantByName("title").getIsSelected = function()
        return field:getIsFocused()
    end

    return true
end


-- The 0.8.8.1 row, kept as the fallback: the option box shows the value, an
-- invisible colour button on top opens the typing dialog.
function SoValueConfig.buildDialogRow(screen, listElement, row)
    local openDialog = function()
        SoValueConfig.openDialog(screen, row)
    end

    -- The invisible button on top: every part of the colour button hidden.
    local button = listElement:getDescendantByName("color")
    if button ~= nil then
        for _, child in ipairs(button.elements or {}) do
            hide(row, child)
        end
        remember(row, button, "onClickCallback")
        button.onClickCallback = openDialog
    end

    -- The arrow box underneath, showing the value, arrows hidden, and never
    -- taking focus itself (the button does).
    local option = listElement:getDescendantByName("option")
    if option ~= nil then
        table.insert(row.undoVisible, { element = option, visible = false })
        option:setVisible(true)
        hide(row, option:getDescendantByName("left"))
        hide(row, option:getDescendantByName("right"))
        -- Hidden arrows would still react to clicks without this
        -- (MultiTextOptionElement.lua:446-451).
        remember(row, option, "hideLeftRightButtons")
        option.hideLeftRightButtons = true
        remember(row, option, "canReceiveFocus")
        option.canReceiveFocus = neverFocus
        -- If a click lands on the box instead of the button, open it from here too.
        remember(row, option, "onClickCallback")
        option.onClickCallback = openDialog
        row.option = option
    end
end


-- Adds one typed row once per rebuild. Custom capacity: right before the game
-- draws Unloading speed (so capacity sits above it), or after all the game's
-- rows when there is no Unloading speed row. Working speed: after the game's rows.
function SoValueConfig.addTypedRow(screen, storeItem, kind)
    screen.soRows = screen.soRows or {}
    screen.soAddedRows = screen.soAddedRows or {}
    -- (a seeder's seed and fertilizer rows share the Custom capacity setting,
    -- so a kind may carry its own id)
    local rowKey = kind ~= nil and (kind.id or kind.configName) or nil
    if kind == nil or screen.soAddedRows[rowKey] then
        return 0   -- already added in this rebuild
    end
    screen.soAddedRows[rowKey] = true
    if not kind.isOn() then
        return 0   -- module Off in the settings (0.9.6.0): no row
    end
    -- 0.9.11.0: the old capacity mod's row is on this vehicle; it is used instead.
    -- (Balers never get that row, so their Bunker / Additive rows stay.)
    if kind.configName == SoValueConfig.CAPACITY and SoValueConfig.hasOldRow(storeItem, SoValueConfig.OLD_CAPACITY_ROW) then
        return 0
    end

    local items = storeItem ~= nil and storeItem.configurations ~= nil and storeItem.configurations[kind.configName] or nil
    local item = items ~= nil and items[1] or nil
    if item == nil or (kind.hasRow ~= nil and not kind.hasRow(item, screen)) then
        return 0
    end

    local listElement = screen:getOrCreateConfigItem("color")
    local row = { configName = kind.configName, kind = kind, list = listElement, item = item, undo = {}, undoVisible = {} }
    table.insert(screen.soRows, row)

    local ok, built = pcall(SoValueConfig.buildTextField, screen, listElement, row)
    if not ok then
        Logging.warning("%s text field failed, using the typing dialog instead: %s", SoValueConfig.TAG, tostring(built))
        built = false
        if row.field ~= nil then
            row.field:setVisible(false)
        end
    end
    if not built then
        SoValueConfig.buildDialogRow(screen, listElement, row)
    end

    listElement:getDescendantByName("title"):setText(kind.title ~= nil and kind.title(item) or (item.overwrittenTitle or item.name))
    -- Same "+0 $" as the game's own rows (ShopConfigScreen.lua:1413).
    local priceElement = listElement:getDescendantByName("price")
    priceElement:setVisible(true)
    priceElement:setText("+" .. g_i18n:formatMoney(0))
    row.priceElement = priceElement

    SoValueConfig.updateRowTexts(screen)
    return 1
end


-- Custom capacity: one row, or on a seeder with separate seed and fertilizer
-- tanks (item.soSplit, 0.9.8.4) one row per tank.
function SoValueConfig.addCapacityRow(screen, storeItem)
    local added = SoValueConfig.addTypedRow(screen, storeItem, CAPACITY_KIND)
    for _, kind in ipairs(SoValueConfig.TANK_KINDS) do
        added = added + SoValueConfig.addTypedRow(screen, storeItem, kind)
    end
    return added
end

-- 0.9.9.5: and only while the chosen tank setup really has a cargo tank, like
-- the per-tank rows (a forage harvester setup without the additive tank
-- showed "0 l (stock)").
CAPACITY_KIND.hasRow = function(item, screen)
    if item.soStockByConfig == nil or item.soSplit ~= nil then
        return false
    end
    return screen == nil or shopStockLiters(screen, item) > 0
end


-- -------------------------------------------------------------
-- A row per tank (seeders, 0.9.8.4)
-- -------------------------------------------------------------
-- Same field, typing window and limits as Custom capacity, but each row sizes
-- its own tank: it shows that tank's size, and what you type is read against
-- that tank's stock. The value is kept per fill unit (data.units), next to the
-- vehicle's factor, which a tank without its own size still uses.

local function shopUnitStock(screen, item, unit)
    local index = SoValueConfig.shopFillUnitIndex(screen)
    if item.soOwnTank ~= nil and item.soOwnTank.unit == unit then
        return SoValueConfig.ownTankStock(item, index)   -- a forage wagon's additive tank (0.9.15.19)
    end
    local stocks = item.soUnitStockByConfig ~= nil and (item.soUnitStockByConfig[index] or item.soUnitStockByConfig[1]) or nil
    return stocks ~= nil and stocks[unit] or 0
end


local function tankUnit(item, role)
    for _, tank in ipairs(item.soSplit or {}) do
        if tank.role == role then
            return tank.unit
        end
    end
    if item.soOwnTank ~= nil and item.soOwnTank.role == role then
        return item.soOwnTank.unit
    end
    return nil
end


local function makeTankKind(role, titleKey, fallbackTitle)
    local kind = { configName = SoValueConfig.CAPACITY, id = SoValueConfig.CAPACITY .. "." .. role, role = role,
        allowed = CAPACITY_KIND.allowed }

    function kind.isOn()
        return CAPACITY_KIND.isOn()
    end

    -- Only while the selected tank setup has this tank (0.9.8.5, Surfin: "Does the
    -- Capacity - Fert row go away when switching to no fert?").
    function kind.hasRow(item, screen)
        local unit = tankUnit(item, role)
        if item.soUnitStockByConfig == nil or unit == nil then
            return false
        end
        return screen == nil or shopUnitStock(screen, item, unit) > 0
    end

    function kind.title(item)
        if g_i18n ~= nil and g_i18n:hasText(titleKey) then   -- the game's own check (0.9.9.5)
            return g_i18n:getText(titleKey)
        end
        return fallbackTitle
    end

    local function stockAndFactor(screen, row)
        local unit = tankUnit(row.item, role)
        return unit, shopUnitStock(screen, row.item, unit),
            SoValueConfig.getTankFactor(row.item, screen.configurations, screen.configurationData, unit)
    end

    function kind.rowText(screen, row)
        local _, stock, factor = stockAndFactor(screen, row)
        return SoValueConfig.capacityText(stock, factor)
    end

    function kind.editText(screen, row)
        local _, stock, factor = stockAndFactor(screen, row)
        return tostring(math.floor(stock * factor + 0.5))
    end

    function kind.prompt(screen, row)
        local _, stock = stockAndFactor(screen, row)
        return string.format(g_i18n:getText("SO_prompt_capacity"), g_i18n:formatVolume(stock, 0))
    end

    -- Paid mode (0.9.9.0): this tank's share of the bigger-tank price.
    function kind.priceExtra(screen)
        local items = screen.storeItem ~= nil and screen.storeItem.configurations ~= nil
            and screen.storeItem.configurations[SoValueConfig.CAPACITY] or nil
        local item = items ~= nil and items[1] or nil
        local unit = item ~= nil and tankUnit(item, role) or nil
        local shares = screen.soCapacityShares
        return unit ~= nil and shares ~= nil and shares[unit] or 0
    end

    function kind.apply(screen, row, text)
        local unit, stock = stockAndFactor(screen, row)
        local factor = SoValueConfig.parseCapacityInput(text, stock)
        if factor == nil then
            SoValueConfig.updateRowTexts(screen)
            InfoDialog.show(g_i18n:getText("SO_error_capacity"))
            return
        end
        local clamped, wasClamped = SoValueConfig.clampFactor(factor, stock)
        local current = SoValueConfig.getCapacityData(screen.configurations, screen.configurationData)
        local data = current ~= nil and table.clone(current, 3) or { factor = 1 }
        data.factor = data.factor or 1
        data.units = data.units or {}
        data.units[unit] = clamped
        SoValueConfig.setShopData(screen, SoValueConfig.CAPACITY, data)
        SoValueConfig.refreshShop(screen)

        print(string.format("%s shop: %s capacity typed '%s' -> %s (fill unit %d)", SoValueConfig.TAG, role,
            tostring(text), SoValueConfig.formatFactor(clamped), unit))

        if wasClamped then
            InfoDialog.show(string.format(g_i18n:getText("SO_info_clamped"),
                g_i18n:formatVolume(stock * SoValueConfig.MIN_FACTOR, 0), g_i18n:formatVolume(SoValueConfig.MAX_LITERS, 0),
                SoValueConfig.capacityText(stock, clamped)))
        end
    end

    return kind
end

SoValueConfig.TANK_KINDS = {
    makeTankKind("seeds", "SO_config_capacitySeeds", "Capacity - Seeds"),
    makeTankKind("fertilizer", "SO_config_capacityFertilizer", "Capacity - Fertilizer"),
    -- balers (0.9.9.6): the bunker (Goeweil VarioMaster) above the additive tank
    -- (forage wagons, 0.9.15.19: the additive row under their Custom capacity)
    makeTankKind("bunker", "SO_config_capacityBunker", "Capacity - Bunker"),
    makeTankKind("additive", "SO_config_capacityAdditive", "Capacity - Additive"),
}


-- After every option click (appended to processAttributeData): if the tank
-- setup just gained or lost a tank, rebuild the rows so its row comes or goes.
-- The game only rebuilds its rows when the shop opens or a sub-option changes
-- (ShopConfigScreen:updateConfigOptionsDisplay, gameSource2 :1698-1711, called
-- at :860 and :1506); we call the same function, and only when needed.
function SoValueConfig.checkTankRows(screen)
    if screen == nil or screen.soBuildingStoreItem ~= nil or screen.soRebuildingTanks
        or screen.updateConfigOptionsDisplay == nil then
        return
    end
    local storeItem = screen.storeItem
    local items = storeItem ~= nil and storeItem.configurations ~= nil and storeItem.configurations[SoValueConfig.CAPACITY] or nil
    local item = items ~= nil and items[1] or nil
    if item == nil or not CAPACITY_KIND.isOn() then
        return
    end
    if SoValueConfig.hasOldRow(storeItem, SoValueConfig.OLD_CAPACITY_ROW) then
        return   -- 0.9.11.0: our rows are left out on purpose here (addTypedRow)
    end
    local present = {}
    for _, row in ipairs(screen.soRows or {}) do
        present[row.kind.id or row.kind.configName] = true
    end
    -- seeders: a row per tank; everything else (0.9.9.5): the one Custom
    -- capacity row, which also comes and goes with the tank setup now
    -- (a forage wagon has both: Custom capacity and its additive tank, 0.9.15.19)
    local kinds = {}
    if item.soSplit == nil then
        table.insert(kinds, CAPACITY_KIND)
    end
    if item.soSplit ~= nil or item.soOwnTank ~= nil then
        for _, kind in ipairs(SoValueConfig.TANK_KINDS) do
            table.insert(kinds, kind)
        end
    end
    local changed = false
    for _, kind in ipairs(kinds) do
        if (kind.hasRow(item, screen) == true) ~= (present[kind.id or kind.configName] == true) then
            changed = true
        end
    end
    if not changed then
        return
    end
    SoValueConfig.rebuildRows(screen, storeItem)
end


-- 0.9.15.3: the same for Working speed and Usage when another Vehicle type
-- option was picked. (A configuration set, like the Fliegl ASW 271's, redraws
-- the rows itself, ShopConfigScreen.lua 1.26 :1408-1419; a plain option row
-- doesn't.) Compared with what the last draw showed.
function SoValueConfig.checkTypeRows(screen)
    if screen == nil or screen.soBuildingStoreItem ~= nil or screen.soRebuildingTanks
        or screen.updateConfigOptionsDisplay == nil or screen.soTypeRowsKey == nil then
        return
    end
    local storeItem = screen.storeItem
    if storeItem == nil or storeItem.configurations == nil
        or typeRowsKey(storeItem, screen.configurations) == screen.soTypeRowsKey then
        return
    end
    SoValueConfig.rebuildRows(screen, storeItem)
end


-- Which option row the player is on (its name), or nil (a button, a typed row).
local function focusedRowName(screen)
    local focused = FocusManager ~= nil and FocusManager:getFocusedElement() or nil
    if focused == nil then
        return nil
    end
    for configName, listElement in pairs(screen.configurationToListElement or {}) do
        if focused == listElement:getDescendantByName("option") or focused == listElement:getDescendantByName("yesNoOption") then
            return configName
        end
    end
    return nil
end


-- Back on the same row after a redraw: it is another element then, and the game
-- forgets the old one. The game does the same for its own options that change the
-- rows (ShopConfigScreen.lua 1.26 :1518-1519). When that row itself has gone (one
-- of the three a Mole replaces), the Mole row is the one to be on.
local function focusRow(screen, configName)
    local elements = screen.configurationToListElement or {}
    local listElement = elements[configName]
    if listElement == nil and SoMole ~= nil then
        listElement = elements[SoMole.NAME]
    end
    if listElement == nil then
        return
    end
    local element = listElement:getDescendantByName("option")
    if element == nil or not element:getIsVisible() then
        element = listElement:getDescendantByName("yesNoOption")
    end
    if element ~= nil then
        FocusManager:unsetFocus(element)
        FocusManager:setFocus(element)
        print(string.format("%s shop rows redrawn: was on %s, now on %s (%s)", SoValueConfig.TAG, tostring(configName),
            elements[configName] ~= nil and tostring(configName) or "the Mole row",
            FocusManager:getFocusedElement() == element and "ok" or "NOT focused"))
    end
end


function SoValueConfig.rebuildRows(screen, storeItem)
    local focusOk, focusedRow = pcall(focusedRowName, screen)
    screen.soRebuildingTanks = true
    local ok, err = pcall(screen.updateConfigOptionsDisplay, screen, storeItem, screen.vehicle, screen.saleItem)
    screen.soRebuildingTanks = false
    if not ok and not SoValueConfig.loggedTankRowError then
        SoValueConfig.loggedTankRowError = true
        Logging.error("%s could not rebuild the shop rows: %s", SoValueConfig.TAG, tostring(err))
    end
    -- The live hp and top speed labels are written just before this (appended
    -- first, DriveTuneShop.lua); the redraw put the list's own texts back.
    if DriveTuneShop ~= nil and DriveTuneShop.updateOptionTexts ~= nil then
        pcall(DriveTuneShop.updateOptionTexts, screen, storeItem)
    end
    if focusOk and focusedRow ~= nil then
        pcall(focusRow, screen, focusedRow)
    end
end


function SoValueConfig.updateRowTexts(screen)
    for _, row in ipairs(screen.soRows or {}) do
        local text = SoValueConfig.rowText(screen, row)
        if row.field ~= nil then
            -- Never overwrite what the player is typing right now.
            if not row.field.forcePressed then
                row.field:setText(text)
            end
        elseif row.option ~= nil then
            row.option:setTexts({ text })
            row.option:setState(1)
        end
        -- The contents of something sold full (0.9.4.0); "+0 $" otherwise.
        -- Worked out by getConfigurationCostsAndChanges, which runs first.
        if row.priceElement ~= nil then
            local extra = row.kind.priceExtra ~= nil and row.kind.priceExtra(screen) or 0
            row.priceElement:setText((extra < 0 and "" or "+") .. g_i18n:formatMoney(extra))
        end
    end
end


-- How many items the shop's Amount row asks for (1 for normal store items).
function SoValueConfig.shopItemAmount(screen, storeItem)
    local index = screen.configurations ~= nil and screen.configurations["multipleItemPurchaseAmount"] or nil
    if index == nil then
        return 1
    end
    local items = storeItem.configurations ~= nil and storeItem.configurations["multipleItemPurchaseAmount"] or nil
    local item = items ~= nil and items[index] or nil
    return math.max(1, tonumber(item ~= nil and item.name or nil) or index)
end


-- The info panel's capacity figure ("8 M3"). The game adds up the fill units of
-- the chosen fill unit configuration from the XML (FillUnit.getSpecValueCapacity,
-- FillUnit.lua:2874-2905; spec entries carry fillUnitIndex, 2858). With a typed
-- value we add them up again, cargo units times the factor, in the same units.
local function processStoreItemCapacity(screen, superFunc, storeItem, realItem, saleItem)
    local capacity, unit = superFunc(screen, storeItem, realItem, saleItem)

    local items = storeItem.configurations ~= nil and storeItem.configurations[SoValueConfig.CAPACITY] or nil
    local item = items ~= nil and items[1] or nil
    if item == nil or item.soCargoUnitsByConfig == nil or storeItem.specs == nil or storeItem.specs.capacity == nil then
        return capacity, unit
    end
    if SoSettings ~= nil and not SoSettings.isCapacityOn() then
        return capacity, unit
    end
    if SoValueConfig.hasOldRow(storeItem, SoValueConfig.OLD_CAPACITY_ROW) then
        return capacity, unit   -- 0.9.11.0: the old mod's row is used on this vehicle
    end
    if not SoValueConfig.hasCapacityChoice(screen.configurations, screen.configurationData) then
        return capacity, unit
    end

    local configIndex = SoValueConfig.shopFillUnitIndex(screen)
    local specConfig = storeItem.specs.capacity[configIndex] or storeItem.specs.capacity[1]
    local cargo = item.soCargoUnitsByConfig[configIndex] or item.soCargoUnitsByConfig[1] or {}
    if specConfig == nil or specConfig.fillUnits == nil then
        return capacity, unit
    end

    local total = 0
    for _, fillUnit in ipairs(specConfig.fillUnits) do
        local unitCapacity = fillUnit.capacity or 0
        if fillUnit.fillUnitIndex ~= nil and cargo[fillUnit.fillUnitIndex] then
            -- each tank its own size (0.9.8.4 seeders), else the vehicle's factor
            unitCapacity = unitCapacity * SoValueConfig.getUnitFactor(screen.configurations, screen.configurationData, fillUnit.fillUnitIndex)
        end
        total = total + unitCapacity
        unit = unit or fillUnit.unit
    end
    -- A "buy 1-8" stand-in: the game shows the capacity of ALL the items
    -- (MultipleItemPurchase:getFillUnitCapacity, MultipleItemPurchase.lua
    -- :290-305), so we multiply by the amount picked too (Surfin, 2026-11-08: with
    -- Amount 2 the panel still showed one tank). Its options are named "1".."8".
    total = total * SoValueConfig.shopItemAmount(screen, storeItem)
    -- Whole numbers for liters, one decimal for small units like m3.
    if total >= 100 then
        total = math.floor(total + 0.5)
    else
        total = math.floor(total * 10 + 0.5) / 10
    end
    return total, unit
end


-- The typing window, prefilled with the current value (Surfin's design).
function SoValueConfig.openDialog(screen, row)
    local prompt = row.kind.prompt(screen, row)
    g_inputBinding:setShowMouseCursor(true)
    TextInputDialog.show(SoValueConfig.onDialogEntered, SoValueConfig, editText(screen, row), prompt, prompt,
        SoValueConfig.MAX_CHARACTERS, g_i18n:getText("button_ok"), { screen = screen, row = row }, nil, false)
end


function SoValueConfig:onDialogEntered(text, clickOk, args)
    if not clickOk or args == nil or args.screen == nil or args.row == nil then
        return
    end
    SoValueConfig.applyText(args.screen, args.row, text)
end


-- Shared by the text field (Enter / click outside) and the typing dialog.
function SoValueConfig.applyText(screen, row, text)
    row.kind.apply(screen, row, text)
end


-- After a typed value changed: the row texts, prices, the Buy / Confirm
-- button (ShopConfigScreen.lua:656-659) and the info panel (normally only
-- redone when the preview vehicle reloads, ShopConfigScreen.lua:737-738).
function SoValueConfig.refreshShop(screen)
    SoValueConfig.updateRowTexts(screen)
    screen:updateData(screen.storeItem, screen.vehicle, screen.saleItem)
    local ok, err = pcall(screen.processAttributeData, screen, screen.storeItem, screen.previewVehicles ~= nil and screen.previewVehicles[1] or screen.vehicle, screen.saleItem)
    if not ok then
        Logging.warning("%s could not refresh the info panel: %s", SoValueConfig.TAG, tostring(err))
    end
end


function CAPACITY_KIND.apply(screen, row, text)
    local stock = shopStockLiters(screen, row.item)
    local factor = SoValueConfig.parseCapacityInput(text, stock)
    if factor == nil then
        SoValueConfig.updateRowTexts(screen)
        InfoDialog.show(g_i18n:getText("SO_error_capacity"))
        return
    end

    local clamped, wasClamped = SoValueConfig.clampFactor(factor, stock)
    -- Typing here leaves a forage wagon's additive tank at its own size (0.9.15.19).
    local own = row.item.soOwnTank
    local ownFactor = own ~= nil and SoValueConfig.getTankFactor(row.item, screen.configurations, screen.configurationData, own.unit) or 1
    SoValueConfig.setShopData(screen, SoValueConfig.CAPACITY,
        { factor = clamped, units = not isStock(ownFactor) and { [own.unit] = ownFactor } or nil })
    SoValueConfig.refreshShop(screen)

    print(string.format("%s shop: capacity typed '%s' -> %s", SoValueConfig.TAG, tostring(text), SoValueConfig.formatFactor(clamped)))

    if wasClamped then
        InfoDialog.show(string.format(g_i18n:getText("SO_info_clamped"),
            g_i18n:formatVolume(stock * SoValueConfig.MIN_FACTOR, 0), g_i18n:formatVolume(SoValueConfig.MAX_LITERS, 0),
            SoValueConfig.capacityText(stock, clamped)))
    end
end


-- 0.9.9.7 (Surfin, Salek ANS-1900 "Bale trailer"): Unloading speed only while the
-- chosen setup has a cargo tank - the same check that hides Custom capacity
-- (shopStockLiters, 0.9.9.5), not "is the capacity row on screen" (a split
-- seeder or the old capacity mod hide that row while there are still spouts).
-- The game draws the rows of the current configuration set from one list
-- (ShopConfigScreen.lua:1542-1557) that lives as long as the screen, so the
-- row is taken out only while the game draws, and put back right after.
-- Returns what to put back, or nil.
local function takeOutDischargeRow(screen, storeItem)
    local selection = screen.configSelection
    local list = selection ~= nil and selection.options ~= nil and selection.options[screen.currentConfigSet] or nil
    local items = storeItem ~= nil and storeItem.configurations ~= nil and storeItem.configurations[SoValueConfig.CAPACITY] or nil
    local item = items ~= nil and items[1] or nil
    if list == nil or item == nil or item.soStockByConfig == nil or shopStockLiters(screen, item) > 0 then
        return nil
    end
    for i, option in ipairs(list) do
        if option.name == SoValueConfig.DISCHARGE then
            table.remove(list, i)
            return { list = list, index = i, option = option }
        end
    end
    return nil
end


-- 0.9.15.3: the Usage row, the same way, while the chosen Vehicle type option
-- can't use it (Working speed is our own typed row: its kind.hasRow decides).
local function takeOutUsageRow(screen, storeItem)
    local selection = screen.configSelection
    local list = selection ~= nil and selection.options ~= nil and selection.options[screen.currentConfigSet] or nil
    if list == nil or SoValueConfig.typeCanUse(storeItem, screen.configurations, "soUsage") then
        return nil
    end
    for i, option in ipairs(list) do
        if option.name == "soUsage" then
            table.remove(list, i)
            return { list = list, index = i, option = option }
        end
    end
    return nil
end


-- 0.9.15.17 (Surfin, 2026-12-20): Engine power, Top speed and Chassis, the same way,
-- while a Mole is chosen - it replaces all three. `taken` is filled as it goes, so
-- what was taken out can always be put back (last one first).
local function takeOutMoleRows(screen, storeItem, taken)
    local selection = screen.configSelection
    local list = selection ~= nil and selection.options ~= nil and selection.options[screen.currentConfigSet] or nil
    if list == nil or SoMole == nil or not SoMole.isChosen(storeItem, screen.configurations) then
        return
    end
    for i = #list, 1, -1 do
        if SoMole.REPLACED_ROWS[list[i].name] then
            table.insert(taken, { list = list, index = i, option = list[i] })
            table.remove(list, i)
        end
    end
end


-- One log line when a tractor with a Mole row was drawn: which rows are there.
local function logMoleRows(screen, storeItem)
    if SoMole == nil or storeItem.configurations == nil or storeItem.configurations[SoMole.NAME] == nil then
        return
    end
    local elements = screen.configurationToListElement or {}
    local function shown(name)
        return elements[name] ~= nil and "shown" or "hidden"
    end
    local line = string.format("%s shop rows: %s, Mole %s: Engine power %s, Top speed %s, Chassis %s", SoValueConfig.TAG,
        tostring(storeItem.name), SoMole.isChosen(storeItem, screen.configurations) and "chosen" or "off",
        shown("dtPower"), shown("dtSpeed"), shown("dtChassis"))
    if line ~= SoValueConfig.lastMoleRowsLine then
        SoValueConfig.lastMoleRowsLine = line
        print(line)
    end
end


-- One log line when an item whose Vehicle type options differ was drawn: which
-- of the two rows are really on screen (test Q4 is read from this).
local function logTypeRows(screen, storeItem)
    local all = storeItem.configurations or {}
    local speed, usage = all.soWorkSpeed, all.soUsage
    if (speed == nil or speed[1] == nil or speed[1].soTypeUse == nil)
        and (usage == nil or usage[1] == nil or usage[1].soTypeUse == nil) then
        return
    end
    local hasSpeed = false
    for _, row in ipairs(screen.soRows or {}) do
        hasSpeed = hasSpeed or row.kind.configName == "soWorkSpeed"
    end
    local hasUsage = screen.configurationToListElement ~= nil and screen.configurationToListElement["soUsage"] ~= nil
    local line = string.format("%s shop rows: %s, vehicle type option %s: Working speed %s, Usage %s", SoValueConfig.TAG,
        tostring(storeItem.name), tostring(SoValueConfig.chosenIndexFor(storeItem, screen.configurations, "vehicleType")),
        hasSpeed and "shown" or "hidden", hasUsage and "shown" or "hidden")
    if line ~= SoValueConfig.lastTypeRowsLine then
        SoValueConfig.lastTypeRowsLine = line
        print(line)
    end
end


-- Wrapped around the game's row builder: the game's rows, with Custom
-- capacity slipped in right before Unloading speed (see below); if it wasn't
-- needed there, it goes after the game's rows as before. The function returns
-- how many rows there are, so ours is added to that count.
local function updateConfigOptionsData(screen, superFunc, storeItem, vehicle, saleItem)
    restoreRecycledRows(screen)
    local hideOk, takenOut = pcall(takeOutDischargeRow, screen, storeItem)
    if not hideOk then
        takenOut = nil
    end
    local usageOk, usageOut = pcall(takeOutUsageRow, screen, storeItem)
    if not usageOk then
        usageOut = nil
    end
    local moleOut = {}
    pcall(takeOutMoleRows, screen, storeItem, moleOut)
    local keyOk, key = pcall(typeRowsKey, storeItem, screen.configurations)
    screen.soTypeRowsKey = keyOk and key or nil
    screen.soBuildingStoreItem = storeItem
    local ok, count = pcall(superFunc, screen, storeItem, vehicle, saleItem)
    screen.soBuildingStoreItem = nil
    for i = #moleOut, 1, -1 do   -- taken out last, so put back first
        table.insert(moleOut[i].list, moleOut[i].index, moleOut[i].option)
    end
    if usageOut ~= nil then
        table.insert(usageOut.list, usageOut.index, usageOut.option)
    end
    if takenOut ~= nil then
        table.insert(takenOut.list, takenOut.index, takenOut.option)   -- back for the next redraw
    end
    if not ok then
        error(count, 0)   -- the game's own error, unchanged
    end

    -- Custom capacity (if it wasn't drawn above Unloading speed), then any
    -- other typed rows (Working speed, SoWorkSpeed.lua), after the game's rows.
    local ok, err = pcall(SoValueConfig.addCapacityRow, screen, storeItem)
    if not ok and not SoValueConfig.loggedRowError then
        SoValueConfig.loggedRowError = true
        Logging.error("%s could not add the Custom capacity row: %s", SoValueConfig.TAG, tostring(err))
    end
    -- 0.9.9.5: in a fixed order (pairs() has none, so the rows could swap places)
    for _, configName in ipairs(SoValueConfig.TYPED_ROW_ORDER) do
        local kind = SoValueConfig.ROW_KINDS[configName]
        if kind ~= nil then
            local rowOk, rowErr = pcall(SoValueConfig.addTypedRow, screen, storeItem, kind)
            if not rowOk and not SoValueConfig.loggedRowError then
                SoValueConfig.loggedRowError = true
                Logging.error("%s could not add the %s row: %s", SoValueConfig.TAG, configName, tostring(rowErr))
            end
        end
    end
    pcall(logTypeRows, screen, storeItem)
    pcall(logMoleRows, screen, storeItem)
    -- The game counts only its own rows, so every one of ours is added.
    return count + #(screen.soRows or {})
end


-- The game draws its option rows one by one, in order (ShopConfigScreen.lua
-- :1543-1557). Just before it draws Unloading speed, we draw Custom capacity,
-- so capacity sits directly above the row that depends on it (Surfin, 2026-11-07).
local function updateConfigOptionElement(screen, superFunc, configElementIndex, option, storeItem, vehicle, saleItem)
    if option ~= nil and option.name == SoValueConfig.DISCHARGE and screen.soBuildingStoreItem ~= nil then
        local ok, err = pcall(SoValueConfig.addCapacityRow, screen, screen.soBuildingStoreItem)
        if not ok and not SoValueConfig.loggedRowError then
            SoValueConfig.loggedRowError = true
            Logging.error("%s could not add the Custom capacity row: %s", SoValueConfig.TAG, tostring(err))
        end
    end
    return superFunc(screen, configElementIndex, option, storeItem, vehicle, saleItem)
end


-- -------------------------------------------------------------
-- Sold-full items: contents price and spawned bags (0.9.4.0)
-- -------------------------------------------------------------
-- Surfin (2026-11-07): "if I wanted 1 bag of seed that held 35,000 L" - a pallet
-- or bag that comes filled from the shop arrives full at its new size
-- (StoreOptions.applyCapacity scales #startFillLevel), and the extra contents
-- are paid for: price x (factor - 1). A shop price for a filled bag is its
-- contents (fertilizer bag: 1,920 $ for 1,000 l), so this keeps the economy.
-- Shrinking gives the matching discount. Things bought empty cost nothing extra.

-- True when buying this store item gives something that is filled on purchase:
-- the item itself, or what its "buy 1-8" stand-in spawns.
function SoValueConfig.isSoldFull(storeItem)
    local items = storeItem ~= nil and storeItem.configurations ~= nil and storeItem.configurations[SoValueConfig.CAPACITY] or nil
    local item = items ~= nil and items[1] or nil
    if item == nil then
        return false
    end
    if item.soSoldFull then
        return true
    end
    if item.soSpawnFilename ~= nil then
        local spawned = g_storeManager:getItemByXMLFilename(item.soSpawnFilename)
        local spawnedItems = spawned ~= nil and spawned.configurations ~= nil and spawned.configurations[SoValueConfig.CAPACITY] or nil
        return spawnedItems ~= nil and spawnedItems[1] ~= nil and spawnedItems[1].soSoldFull == true
    end
    return false
end


-- The extra (or, when shrunk, the discount) for the contents of a NEW purchase.
-- `price` is what the game charges without us.
function SoValueConfig.contentsExtra(storeItem, configurations, configurationData, price)
    if price == nil or price <= 0 or not SoValueConfig.isSoldFull(storeItem) then
        return 0
    end
    if SoValueConfig.hasOldRow(storeItem, SoValueConfig.OLD_CAPACITY_ROW) then
        return 0   -- the old mod's row is used on this item, so nothing extra of ours arrives
    end
    if SoSettings ~= nil and not SoSettings.isCapacityOn() then
        return 0   -- module Off in the settings: arrives at stock size
    end
    local factor = SoValueConfig.getFactorFrom(configurations, configurationData, SoValueConfig.CAPACITY)
    if isStock(factor) then
        return 0
    end
    return math.floor(price * (factor - 1) + 0.5)
end


-- The shop's price. New purchases only (vehicle == nil): the workshop never
-- refills what you already own, so it never charges for contents.
local function getConfigurationCostsAndChanges(screen, superFunc, storeItem, vehicle, saleItem)
    local basePrice, upgradePrice, hasChanges = superFunc(screen, storeItem, vehicle, saleItem)
    screen.soContentsExtra = 0
    if vehicle == nil and storeItem ~= nil then
        local ok, extra = pcall(SoValueConfig.contentsExtra, storeItem, screen.configurations, screen.configurationData, (basePrice or 0) + (upgradePrice or 0))
        if ok and extra ~= 0 then
            screen.soContentsExtra = extra
            upgradePrice = (upgradePrice or 0) + extra
        end
    end
    return basePrice, upgradePrice, hasChanges
end


-- The price actually charged. The game works it out again when the purchase
-- goes through, from the store item and the chosen options only
-- (BuyVehicleData.lua:126-132, ShopController.lua:954), so we add it there too.
local function updateBuyPrice(buyData)
    if buyData.leaseVehicle or buyData.saleItem ~= nil or buyData.isFreeOfCharge then
        return
    end
    local ok, extra = pcall(SoValueConfig.contentsExtra, buyData.storeItem, buyData.configurations, buyData.configurationData, buyData.price)
    if ok and extra ~= 0 then
        buyData.price = buyData.price + extra
        print(string.format("%s purchase: %s, Custom capacity %s, contents %s%s", SoValueConfig.TAG,
            tostring(buyData.storeItem ~= nil and buyData.storeItem.name or "?"),
            SoValueConfig.formatFactor(SoValueConfig.getFactorFrom(buyData.configurations, buyData.configurationData, SoValueConfig.CAPACITY)),
            extra > 0 and "+" or "", g_i18n:formatMoney(extra, 0, true, false)))
    end
end


-- Bags and pallets bought through a "buy 1-8" stand-in are spawned by it
-- (MultipleItemPurchase:loadItemAtPosition, MultipleItemPurchase.lua:183-206).
-- It passes on WHICH options were picked, but not our typed number
-- (configurationData), so the bags came out at stock size. While it spawns,
-- we hand its configurationData for our row to the new item.
-- Installed just before the game copies class functions into vehicle types
-- (TypeManager:finalizeTypes, TypeManager.lua:264-291), from DriveTuneMain.
function SoValueConfig.installSpawnHook()
    if SoValueConfig.spawnHookInstalled or MultipleItemPurchase == nil or MultipleItemPurchase.loadItemAtPosition == nil
        or VehicleLoadingData == nil or VehicleLoadingData.setConfigurations == nil then
        return
    end
    SoValueConfig.spawnHookInstalled = true

    local baseLoadItemAtPosition = MultipleItemPurchase.loadItemAtPosition
    MultipleItemPurchase.loadItemAtPosition = function(self, position)
        SoValueConfig.pendingSpawnData = self.configurationData
        local ok, err = pcall(baseLoadItemAtPosition, self, position)
        SoValueConfig.pendingSpawnData = nil
        if not ok then
            error(err, 0)
        end
    end

    local baseSetConfigurations = VehicleLoadingData.setConfigurations
    VehicleLoadingData.setConfigurations = function(self, configurations)
        baseSetConfigurations(self, configurations)
        local pending = SoValueConfig.pendingSpawnData
        local name = SoValueConfig.CAPACITY
        if pending ~= nil and configurations ~= nil and configurations[name] ~= nil and pending[name] ~= nil then
            local data = self.configurationData or {}
            data[name] = table.clone(pending[name], math.huge)
            self:setConfigurationData(data)
        end
    end
end


-- -------------------------------------------------------------
-- Registration (at script load, before the store reads any vehicle)
-- -------------------------------------------------------------
local function register()
    if g_vehicleConfigurationManager == nil or VehicleConfigurationItem == nil then
        Logging.error("%s vehicle configuration system not available, StoreOptions rows disabled.", SoValueConfig.TAG)
        return
    end

    -- xmlKey "storeOptions": a vehicle COULD declare these rows itself under
    -- <vehicle><storeOptions><soCapacityConfigurations>; none do.
    local rows = {
        { name = SoValueConfig.CAPACITY, class = SoValueConfigItem },
        { name = SoValueConfig.DISCHARGE, class = SoDischargeConfigItem },
    }
    local registered = {}
    for _, row in ipairs(rows) do
        if g_vehicleConfigurationManager:getConfigurationDescByName(row.name) ~= nil then
            Logging.warning("%s another mod already uses the row name '%s'; that row is disabled.", SoValueConfig.TAG, row.name)
        else
            g_vehicleConfigurationManager:addConfigurationType(row.name, row.name, "storeOptions", row.class)
            table.insert(registered, row.name)
        end
    end
    if #registered == 0 then
        return
    end

    ShopConfigScreen.updateConfigOptionsData = Utils.overwrittenFunction(ShopConfigScreen.updateConfigOptionsData, updateConfigOptionsData)
    ShopConfigScreen.updateConfigOptionElement = Utils.overwrittenFunction(ShopConfigScreen.updateConfigOptionElement, updateConfigOptionElement)
    ShopConfigScreen.processStoreItemCapacity = Utils.overwrittenFunction(ShopConfigScreen.processStoreItemCapacity, processStoreItemCapacity)
    ShopConfigScreen.getConfigurationCostsAndChanges = Utils.overwrittenFunction(ShopConfigScreen.getConfigurationCostsAndChanges, getConfigurationCostsAndChanges)
    BuyVehicleData.updatePrice = Utils.appendedFunction(BuyVehicleData.updatePrice, updateBuyPrice)
    -- Picking another of the vehicle's own capacity options changes the stock
    -- size our row shows; the info panel is redone after every such change.
    ShopConfigScreen.processAttributeData = Utils.appendedFunction(ShopConfigScreen.processAttributeData, SoValueConfig.updateRowTexts)
    -- A seeder's Fertilizer row comes and goes with its tank (0.9.8.5).
    ShopConfigScreen.processAttributeData = Utils.appendedFunction(ShopConfigScreen.processAttributeData, SoValueConfig.checkTankRows)
    -- Working speed and Usage come and go with the Vehicle type option (0.9.15.3).
    ShopConfigScreen.processAttributeData = Utils.appendedFunction(ShopConfigScreen.processAttributeData, SoValueConfig.checkTypeRows)

    print(string.format("%s rows registered: %s (%s)", SoValueConfig.TAG, table.concat(registered, ", "), tostring(g_currentModName)))
end

register()
