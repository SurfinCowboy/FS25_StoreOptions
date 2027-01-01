-- =============================================================
-- SoSettings.lua  -  the per-savegame module switches (0.9.6.0)
-- =============================================================
-- Three settings, shown under ESC > Settings > General (SoSettingsMenu.lua):
--   Engine tuning         On / Off   (power, top speed, chassis)
--   Capacity & unloading  On / Off   (Custom capacity, Unloading speed, instant
--                                     tip side, R-key fill speed, unloading into
--                                     one pallet, sold-full pricing)
--   Cargo weight          Real / Reduced / None   (enlarged tanks only)
--
-- Decided with Surfin (2026-11-07/08):
--   * Stored PER SAVEGAME, in <savegame folder>/FS25_SCG_StoreOptions.xml, the way
--     our own FS25_FlexibleContracts does it (FlexibleContracts.lua:582-746):
--     read once the map is loaded, which is before any vehicle loads
--     (FSBaseMission.lua:1191 then :1219 -> Mission00:loadVehicles), and
--     written every time the game saves (the game deletes unknown files in the
--     savegame folder, so it has to be written again each time).
--   * Off = that module behaves stock on every vehicle, but each vehicle's
--     choice is REMEMBERED (the shop rows stay registered and keep saving), so
--     On again brings it back.
--   * Every switch takes effect AT ONCE (Surfin: "Why can't we make a module
--     switch take affect asap?"):
--       - engine: rebuilt from the stock values we keep (DriveTune.applyTune),
--       - capacity: everything but tank SIZE is checked while playing; a tank's
--         size is baked into its cargo pile when it loads (FillVolume.lua
--         :172-176), so vehicles with a changed size or unloading speed are
--         reloaded in place, the way the game's gsVehicleReload does it
--         (VehicleSystem.lua gameSource2 :507-619), as soon as the menu closes,
--       - weight: the vehicles' mass is recalculated (setMassDirty).
--   * Weight (Surfin: "percentage based ... as you increase the capacity it
--     reduces the weight more and more"): on a tank enlarged xF, each liter
--     weighs 1 / sqrt(F) of normal, so a full tank weighs sqrt(F) stock loads
--     (x4 -> 2, x25 -> 5, x125 -> 11.2). Default None = no cargo weight, which
--     is what 0.8.9.0 - 0.9.5.1 did.
-- =============================================================

SoSettings = {}
SoSettings.TAG = "[StoreOptions]"
-- 0.9.16.1: renamed with the zip. A save that only has the old file is still read
-- (getReadPath); its next save writes the new one. Same way as our own Flexible Contracts.
SoSettings.FILE_NAME = "FS25_SCG_StoreOptions.xml"
SoSettings.OLD_FILE_NAME = "FS25_StoreOptions.xml"
-- The zip names this mod had before. Loaded next to this one, both would change
-- the same vehicles (warnAboutOldCopy below).
SoSettings.OLD_NAMES = { "FS25_StoreOptions", "FS25_DriveTune" }
SoSettings.XML_ROOT = "storeOptions"

-- Cargo weight choices, in the order the menu lists them.
SoSettings.WEIGHTS = { "real", "reduced", "none" }

-- Pricing (0.9.9.0, SoPricing.lua): Free (default) or Paid.
SoSettings.PRICINGS = { "free", "paid" }

SoSettings.DEFAULTS = {
    engineTuning = true,
    capacity = true,
    workSpeed = true,      -- 0.9.7.0: the Working speed row (SoWorkSpeed.lua)
    workWidth = true,      -- 0.9.8.0: the Working width row (SoWorkWidth.lua)
    usage = true,          -- 0.9.11.0: the Usage row (SoUsage.lua)
    weight = true,         -- 0.9.15.0: Ballast & weights (SoWeight.lua)
    cargoWeight = "none",
    pricing = "free",      -- 0.9.9.0
}

-- What each vehicle has really paid per module (0.9.9.0, Surfin: "Remember what
-- was paid"): uniqueId -> { engine = $, capacity = $, width = $ }. Kept in this
-- same file, so it survives saves and the workshop's reload (same uniqueId).
SoSettings.paid = {}

SoSettings.values = {}
for key, value in pairs(SoSettings.DEFAULTS) do
    SoSettings.values[key] = value
end


-- -------------------------------------------------------------
-- What the rest of the mod asks
-- -------------------------------------------------------------

function SoSettings.isEngineOn()
    return SoSettings.values.engineTuning ~= false
end


function SoSettings.isCapacityOn()
    return SoSettings.values.capacity ~= false
end


-- 0.9.11.0 (Surfin, 2026-11-15): while FS25_adjustWorkingSpeed is loaded, Working
-- speed is Off and its switch greyed out. That mod gives its row to every shop
-- item with vehicle.base.speedLimit#value (its register file), the same items
-- ours needs (SoWorkSpeed.lua), so ours would have nothing left to do.
function SoSettings.isWorkSpeedBlocked()
    return g_modIsLoaded ~= nil and SoWorkSpeed ~= nil and g_modIsLoaded[SoWorkSpeed.OLD_MOD] == true
end


-- The player's own choice, kept apart from what is in effect, so the save file
-- keeps it while the old mod is installed.
function SoSettings.getStoredWorkSpeed()
    return SoSettings.values.workSpeed ~= false
end


-- In effect: the choice, unless the old mod blocks it.
function SoSettings.isWorkSpeedOn()
    return SoSettings.getStoredWorkSpeed() and not SoSettings.isWorkSpeedBlocked()
end


function SoSettings.isWorkWidthOn()
    return SoSettings.values.workWidth ~= false
end


function SoSettings.isUsageOn()
    return SoSettings.values.usage ~= false
end


-- 0.9.15.0: the Ballast and Weight rows (SoWeight.lua). Not the same as
-- Cargo weight below (the load in enlarged tanks).
function SoSettings.isWeightOn()
    return SoSettings.values.weight ~= false
end


function SoSettings.getCargoWeight()
    return SoSettings.values.cargoWeight or SoSettings.DEFAULTS.cargoWeight
end


function SoSettings.getPricing()
    return SoSettings.values.pricing or SoSettings.DEFAULTS.pricing
end


-- -------------------------------------------------------------
-- Multiplayer (0.9.14.1, plan STEP 2): who owns and who may change
-- -------------------------------------------------------------

-- A multiplayer game (host, dedicated server or a joined player).
function SoSettings.isMultiplayer()
    local mission = g_currentMission
    return mission ~= nil and mission.missionDynamicInfo ~= nil and mission.missionDynamicInfo.isMultiplayer == true
end


-- This PC is the server (single player, the host, or a dedicated server).
function SoSettings.isServer()
    return g_currentMission == nil or g_currentMission:getIsServer()
end


-- 0.9.14.3 (plan F12, Surfin Q1: dedicated servers are supported): a dedicated
-- server has no player at the screen - nobody to read a message, answer a
-- question or close a menu. The game's own test for that is g_dedicatedServer
-- (FSBaseMission.lua 1.25.1.0 :1648-1700 guards its dialogs with it). NOT
-- g_client: a dedicated server makes one too (MPLoadingScreen:startServer
-- :379-390), and it has a HUD (BaseMission:initialize :90).
function SoSettings.isDedicated()
    return g_dedicatedServer ~= nil
end


-- The vehicle the player at this PC sits in (nil on a dedicated server).
function SoSettings.getLocalVehicle()
    if SoSettings.isDedicated() or g_localPlayer == nil or g_localPlayer.getCurrentVehicle == nil then
        return nil
    end
    return g_localPlayer:getCurrentVehicle()
end


-- May this PC's player change the ESC > Settings rows? Single player and the
-- host: yes. A joined player: only an admin (the game's own "master user",
-- FSBaseMission.isMasterUser). The server checks again when the request comes.
-- Shop and workshop rows are NOT limited by this (Surfin's rule, 2026-11-23).
function SoSettings.canChange()
    if not SoSettings.isMultiplayer() or SoSettings.isServer() then
        return true
    end
    return g_currentMission.isMasterUser == true
end


-- Server: is the player behind this connection an admin? (0.9.15.5)
-- isLocal = the host's own game. Otherwise the player's entry in the server's
-- user list: typing the admin password makes the game call setIsMasterUser on
-- it (GetAdminEvent.lua 1.26 -> UserManager.lua :143-157). Not the game's
-- getIsConnectionMasterUser (UserManager.lua :173): in our 1.26 source it
-- answers "no" for everyone, so a dedicated server would refuse every admin.
function SoSettings.isAdminConnection(connection)
    if connection == nil then
        return false
    end
    if connection:getIsLocal() then
        return true
    end
    local userManager = g_currentMission ~= nil and g_currentMission.userManager or nil
    local user = userManager ~= nil and userManager:getUserByConnection(connection) or nil
    return user ~= nil and user:getIsMasterUser() == true
end


-- The settings as a plain table (what the network message carries).
function SoSettings.copyValues()
    local copy = {}
    for key, value in pairs(SoSettings.values) do
        copy[key] = value
    end
    return copy
end


function SoSettings.isPaid()
    return SoSettings.getPricing() == "paid"
end


-- The record of what a vehicle paid (a table, maybe empty).
function SoSettings.getPaid(vehicle)
    -- 0.9.14.2: a joined player's PC has the record the server sent with the vehicle
    if vehicle ~= nil and vehicle.soPaidRecord ~= nil and not SoSettings.isServer() then
        return vehicle.soPaidRecord
    end
    local id = vehicle ~= nil and vehicle.getUniqueId ~= nil and vehicle:getUniqueId() or nil
    return id ~= nil and SoSettings.paid[id] or {}
end


function SoSettings.setPaid(vehicle, record)
    local id = vehicle ~= nil and vehicle.getUniqueId ~= nil and vehicle:getUniqueId() or nil
    if id ~= nil and record ~= nil then
        SoSettings.paid[id] = record
    end
end


-- The share of its normal weight each liter has in a tank enlarged x factor.
-- Stock and shrunk tanks always weigh normally.
function SoSettings.weightShare(factor)
    if factor == nil or factor <= 1.0001 then
        return 1
    end
    local mode = SoSettings.getCargoWeight()
    if mode == "real" then
        return 1
    elseif mode == "reduced" then
        return 1 / math.sqrt(factor)
    end
    return 0
end


-- The shop rows each module owns, hidden in the shop while it is Off.
-- (Custom capacity is our own drawn row, skipped in SoValueConfig.addCapacityRow.)
SoSettings.ENGINE_ROWS = { dtPower = true, dtSpeed = true, dtChassis = true, soMole = true }
SoSettings.CAPACITY_ROWS = { soDischarge = true }

function SoSettings.isRowHidden(configName, storeItem)
    if SoSettings.ENGINE_ROWS[configName] then
        return not SoSettings.isEngineOn()
    end
    if configName == "soWorkWidth" then
        return not SoSettings.isWorkWidthOn()
    end
    if configName == "soUsage" then
        return not SoSettings.isUsageOn()
    end
    if SoSettings.CAPACITY_ROWS[configName] then
        if not SoSettings.isCapacityOn() then
            return true
        end
        -- 0.9.11.0: the old unloading mod's row is on this vehicle and is used instead
        return configName == "soDischarge" and SoValueConfig ~= nil
            and SoValueConfig.hasOldRow(storeItem, SoValueConfig.OLD_UNLOADING_ROW)
    end
    return false
end


-- -------------------------------------------------------------
-- The file
-- -------------------------------------------------------------

function SoSettings.getPath()
    local missionInfo = g_currentMission ~= nil and g_currentMission.missionInfo or nil
    local directory = missionInfo ~= nil and missionInfo.savegameDirectory or nil
    if directory == nil then
        return nil   -- a brand new save has no folder until it is first saved
    end
    return directory .. "/" .. SoSettings.FILE_NAME
end


-- The file this save has now: the new name, or the old one in a save the renamed
-- mod has not saved yet. The old file is never read again once the new one exists.
function SoSettings.getReadPath()
    local path = SoSettings.getPath()
    if path == nil or fileExists(path) then
        return path
    end
    local oldPath = g_currentMission.missionInfo.savegameDirectory .. "/" .. SoSettings.OLD_FILE_NAME
    return fileExists(oldPath) and oldPath or path
end


local function isWeight(mode)
    for _, known in ipairs(SoSettings.WEIGHTS) do
        if known == mode then
            return true
        end
    end
    return false
end


function SoSettings.summary()
    local workSpeed = SoSettings.isWorkSpeedOn() and "ON" or "OFF"
    if SoSettings.isWorkSpeedBlocked() then
        workSpeed = string.format("OFF (%s is installed; own choice %s)", SoWorkSpeed.OLD_MOD,
            SoSettings.getStoredWorkSpeed() and "ON" or "OFF")
    end
    return string.format("engine tuning %s, capacity & unloading %s, working speed %s, working width %s, usage %s, ballast & weights %s, cargo weight %s, pricing %s",
        SoSettings.isEngineOn() and "ON" or "OFF", SoSettings.isCapacityOn() and "ON" or "OFF",
        workSpeed, SoSettings.isWorkWidthOn() and "ON" or "OFF", SoSettings.isUsageOn() and "ON" or "OFF",
        SoSettings.isWeightOn() and "ON" or "OFF", SoSettings.getCargoWeight(), SoSettings.getPricing())
end


-- 0.9.15.0: "weight" = hang-on weights (tractor ballast is always free).
-- The list travels with each vehicle (writePaidToStream): host and players
-- need the same version, as for every setting.
local PAID_MODULES = { "engine", "capacity", "width", "weight" }


-- 0.9.14.2 (plan F7): the paid record travels with the vehicle to joined
-- players. Their PC can't look it up: records are kept by the vehicle's
-- uniqueId, which the game never sends (Vehicle.lua :591-593 / :1298-1303).
-- Written by our vehicle part's onWriteStream (server), read on the player's
-- PC into vehicle.soPaidRecord, which getPaid uses there. A workshop change
-- makes a new vehicle object, so it always carries the fresh record.
function SoSettings.writePaidToStream(vehicle, streamId)
    local record = SoSettings.getPaid(vehicle)
    for _, module in ipairs(PAID_MODULES) do
        streamWriteFloat32(streamId, record[module] or 0)
    end
end


function SoSettings.readPaidFromStream(vehicle, streamId)
    local record = {}
    for _, module in ipairs(PAID_MODULES) do
        local value = streamReadFloat32(streamId)
        if value > 0 then
            record[module] = value
        end
    end
    vehicle.soPaidRecord = record
end


-- Read when the map has loaded, before any vehicle. A missing file or line
-- means the default; a value the menu can't show is put back to the default.
function SoSettings.load()
    -- 0.9.14.1: a joined player never reads (or writes) a file of its own: its
    -- savegame folder is a local one, unrelated to the server's game (guide 10).
    -- It waits for the server's settings, which arrive before any vehicle.
    if not SoSettings.isServer() then
        SoSettings.loaded = true
        SoSettings.askPricing = false
        if not SoSettings.receivedFromServer then
            for key, value in pairs(SoSettings.DEFAULTS) do
                SoSettings.values[key] = value
            end
            SoSettings.paid = {}
            print(string.format("%s settings: joined a multiplayer game - waiting for the server's settings", SoSettings.TAG))
        end
        return
    end
    for key, value in pairs(SoSettings.DEFAULTS) do
        SoSettings.values[key] = value
    end
    SoSettings.paid = {}
    SoSettings.loaded = true
    -- Asked once per savegame (0.9.9.0, Surfin: "a pop up message the first time
    -- the player loads the mod asking them"); a file that already has the
    -- answer turns this off below.
    SoSettings.askPricing = true

    local path = SoSettings.getReadPath()
    local from = "defaults (new save)"
    if path ~= nil and fileExists(path) then
        local xml = loadXMLFile("StoreOptionsSettings", path)
        if xml ~= nil and xml ~= 0 then
            local root = SoSettings.XML_ROOT
            local engine = getXMLBool(xml, root .. ".engineTuning")
            if engine ~= nil then
                SoSettings.values.engineTuning = engine
            end
            local capacity = getXMLBool(xml, root .. ".capacity")
            if capacity ~= nil then
                SoSettings.values.capacity = capacity
            end
            local workSpeed = getXMLBool(xml, root .. ".workSpeed")
            if workSpeed ~= nil then
                SoSettings.values.workSpeed = workSpeed
            end
            local workWidth = getXMLBool(xml, root .. ".workWidth")
            if workWidth ~= nil then
                SoSettings.values.workWidth = workWidth
            end
            local usage = getXMLBool(xml, root .. ".usage")
            if usage ~= nil then
                SoSettings.values.usage = usage
            end
            local ballast = getXMLBool(xml, root .. ".weight")
            if ballast ~= nil then
                SoSettings.values.weight = ballast
            end
            local weight = getXMLString(xml, root .. ".cargoWeight")
            if weight ~= nil then
                weight = string.lower(weight)
                if isWeight(weight) then
                    SoSettings.values.cargoWeight = weight
                else
                    print(string.format("%s cargoWeight '%s' is not real, reduced or none; using %s", SoSettings.TAG, weight, SoSettings.DEFAULTS.cargoWeight))
                end
            end
            local pricing = getXMLString(xml, root .. ".pricing")
            if pricing ~= nil then
                pricing = string.lower(pricing)
                if pricing == "free" or pricing == "paid" then
                    SoSettings.values.pricing = pricing
                    SoSettings.askPricing = false
                end
            end
            local i = 0
            while true do
                local key = string.format("%s.paid.vehicle(%d)", root, i)
                local id = getXMLString(xml, key .. "#id")
                if id == nil then
                    break
                end
                local record = {}
                for _, module in ipairs(PAID_MODULES) do
                    record[module] = getXMLFloat(xml, key .. "#" .. module)
                end
                SoSettings.paid[id] = record
                i = i + 1
            end
            delete(xml)
            from = path
        else
            from = "defaults (could not read " .. path .. ")"
        end
    elseif path ~= nil then
        from = "defaults (no settings file in this save yet)"
    end
    print(string.format("%s settings: %s (from %s)", SoSettings.TAG, SoSettings.summary(), from))
end


-- The switches themselves (not the paid records).
local function writeValues(xml, root)
    setXMLBool(xml, root .. ".engineTuning", SoSettings.isEngineOn())
    setXMLBool(xml, root .. ".capacity", SoSettings.isCapacityOn())
    setXMLBool(xml, root .. ".workSpeed", SoSettings.getStoredWorkSpeed())   -- the choice, not what the old mod forces
    setXMLBool(xml, root .. ".workWidth", SoSettings.isWorkWidthOn())
    setXMLBool(xml, root .. ".usage", SoSettings.isUsageOn())
    setXMLBool(xml, root .. ".weight", SoSettings.isWeightOn())
    setXMLString(xml, root .. ".cargoWeight", SoSettings.getCargoWeight())
    if not SoSettings.askPricing then
        setXMLString(xml, root .. ".pricing", SoSettings.getPricing())
    end
end


-- Written every time the game saves; the whole table, so a file from an older
-- version gains any new line at the next save.
function SoSettings.save()
    local path = SoSettings.getPath()
    if path == nil or not SoSettings.loaded or not SoSettings.isServer() then   -- 0.9.14.1: server only
        return
    end
    local root = SoSettings.XML_ROOT
    local xml = createXMLFile("StoreOptionsSettings", path, root)
    if xml == nil or xml == 0 then
        print(string.format("%s could not write %s", SoSettings.TAG, path))
        return
    end
    writeValues(xml, root)
    -- Only vehicles that still exist (sold ones drop out).
    local i = 0
    for _, vehicle in ipairs(g_currentMission ~= nil and g_currentMission.vehicleSystem ~= nil and g_currentMission.vehicleSystem.vehicles or {}) do
        local id = vehicle.getUniqueId ~= nil and vehicle:getUniqueId() or nil
        local record = id ~= nil and SoSettings.paid[id] or nil
        if record ~= nil and not vehicle.isDeleted then
            local key = string.format("%s.paid.vehicle(%d)", root, i)
            setXMLString(xml, key .. "#id", id)
            for _, module in ipairs(PAID_MODULES) do
                if record[module] ~= nil and record[module] > 0 then
                    setXMLFloat(xml, key .. "#" .. module, record[module])
                end
            end
            i = i + 1
        end
    end
    saveXMLFile(xml)
    delete(xml)
end


-- 0.9.15.5: a dedicated server writes an admin's change at once, so it is not
-- lost if the server stops before the next game save. Only the switches: the
-- paid records in the file stay as they were at that game save, because they
-- belong with the vehicles in that same save.
-- While the game is saving, savegameDirectory points at the folder being
-- written (SavegameController.lua 1.26 :384, set back in onSaveComplete :655),
-- so the change waits until the save is done (SoSettings:update).
function SoSettings.saveValuesNow()
    SoSettings.pendingWrite = nil
    if not SoSettings.loaded or not SoSettings.isServer() then
        return
    end
    if g_savegameController ~= nil and g_savegameController:getIsSaving() then
        SoSettings.pendingWrite = true
        return
    end
    -- 0.9.16.1: in a save that still has only the old file, the switches go into
    -- that one. A new file here would have no paid records, and it would be read first.
    local path = SoSettings.getReadPath()
    if path == nil or not fileExists(g_currentMission.missionInfo.savegameDirectory .. "/careerSavegame.xml") then
        print(string.format("%s settings not written yet: this game has never been saved (they go in with its first save)", SoSettings.TAG))
        return
    end
    local root = SoSettings.XML_ROOT
    local xml
    if fileExists(path) then
        xml = loadXMLFile("StoreOptionsSettings", path)
    else
        xml = createXMLFile("StoreOptionsSettings", path, root)
    end
    if xml == nil or xml == 0 then
        Logging.error("%s could not write %s", SoSettings.TAG, path)
        return
    end
    writeValues(xml, root)
    saveXMLFile(xml)
    delete(xml)
    print(string.format("%s settings saved on the server: %s (in %s)", SoSettings.TAG, SoSettings.summary(), path))
end


function SoSettings.setPricing(mode)
    if mode ~= "free" and mode ~= "paid" then
        return
    end
    SoSettings.askPricing = false
    if SoSettings.getPricing() == mode then
        return
    end
    SoSettings.values.pricing = mode
    print(string.format("%s pricing %s (upgrades already on vehicles are never charged)", SoSettings.TAG, mode))
end


-- -------------------------------------------------------------
-- Vehicles each switch affects
-- -------------------------------------------------------------

local function allVehicles()
    local system = g_currentMission ~= nil and g_currentMission.vehicleSystem or nil
    return system ~= nil and system.vehicles or {}
end


local function isRealVehicle(vehicle)
    return vehicle ~= nil and vehicle.propertyState ~= VehiclePropertyState.SHOP_CONFIG and not vehicle.isDeleted
end


-- Vehicles whose engine tuning is not stock (their choice, whether or not it
-- is applied right now).
function SoSettings.getTunedVehicles()
    local list = {}
    if DriveTune == nil then
        return list
    end
    for _, vehicle in ipairs(allVehicles()) do
        local spec = DriveTune.getSpec(vehicle)
        if isRealVehicle(vehicle) and spec ~= nil and spec.hasTune then
            table.insert(list, vehicle)
        end
    end
    return list
end


-- 0.9.9.4: a forage harvester with a crop tank (SoCropTank.lua) is set up at
-- load too, so it reloads with the capacity switch.
local function hasCropTank(vehicle)
    return SoCropTank ~= nil and SoCropTank.getLiters(vehicle.configurations, vehicle.configurationData) > 0
end


-- Vehicles with a non-stock Custom capacity or Unloading speed choice: the
-- ones whose tanks and discharge points are set up at load, so switching the
-- module reloads them.
function SoSettings.getCapacityVehicles()
    local list = {}
    for _, vehicle in ipairs(allVehicles()) do
        if isRealVehicle(vehicle) and vehicle.spec_fillUnit ~= nil and SoValueConfig.getCapacityItem(vehicle.configFileName) ~= nil then
            local discharge = SoValueConfig.getDischargeValue(vehicle.configFileName, vehicle.configurations)
            if SoValueConfig.hasCapacityChoice(vehicle.configurations, vehicle.configurationData) or discharge ~= SoValueConfig.AUTO
                or hasCropTank(vehicle) then
                table.insert(list, vehicle)
            end
        elseif isRealVehicle(vehicle) and hasCropTank(vehicle) then
            table.insert(list, vehicle)
        end
    end
    return list
end


-- -------------------------------------------------------------
-- Switching (called by the menu, after any warning was accepted)
-- -------------------------------------------------------------

function SoSettings.setEngineTuning(isOn)
    if SoSettings.isEngineOn() == isOn then
        return
    end
    SoSettings.values.engineTuning = isOn
    local changed = 0
    if DriveTune ~= nil then
        for _, vehicle in ipairs(allVehicles()) do
            local spec = DriveTune.getSpec(vehicle)
            if isRealVehicle(vehicle) and spec ~= nil and spec.hasTune then
                local ok, err = pcall(DriveTune.applyTune, vehicle, isOn, true)
                if ok then
                    changed = changed + 1
                else
                    Logging.error("%s engine tuning %s failed on %s: %s", SoSettings.TAG, isOn and "on" or "off",
                        tostring(vehicle.configFileName), tostring(err))
                end
            end
        end
    end
    print(string.format("%s engine tuning %s: %d vehicle(s) %s", SoSettings.TAG, isOn and "ON" or "OFF", changed,
        isOn and "tuned again" or "back to stock (choices kept)"))
    SoSettings.queueNotice(isOn and "SO_notify_engineOn" or "SO_notify_engineOff",
        isOn and "Store Options: engine tuning on, %d vehicle(s) tuned again" or "Store Options: engine tuning off, %d vehicle(s) back to stock",
        changed)
end


-- Working speed (0.9.7.0): a plain number per implement, so it switches live
-- with no reload and no warning (Surfin: "Build it without the pop up").
function SoSettings.setWorkSpeed(isOn)
    if SoSettings.isWorkSpeedBlocked() then
        return   -- 0.9.11.0: the switch is greyed out while the old mod is loaded
    end
    if SoSettings.isWorkSpeedOn() == isOn then
        return
    end
    SoSettings.values.workSpeed = isOn
    local changed = 0
    if SoWorkSpeed ~= nil then
        for _, vehicle in ipairs(allVehicles()) do
            if isRealVehicle(vehicle) and vehicle.soStockSpeedLimit ~= nil then
                local ok, hasChoice = pcall(SoWorkSpeed.apply, vehicle, isOn)
                if ok and hasChoice then
                    changed = changed + 1
                end
            end
        end
    end
    print(string.format("%s working speed %s: %d implement(s) %s", SoSettings.TAG, isOn and "ON" or "OFF", changed,
        isOn and "back to their chosen speed" or "back to stock (choices kept)"))
    SoSettings.queueNotice(isOn and "SO_notify_workSpeedOn" or "SO_notify_workSpeedOff",
        isOn and "Store Options: working speed on, %d implement(s) at their chosen speed" or "Store Options: working speed off, %d implement(s) back to stock",
        changed)
end


function SoSettings.setCapacity(isOn)
    if SoSettings.isCapacityOn() == isOn then
        return
    end
    SoSettings.values.capacity = isOn

    -- 0.9.14.1: a joined player only notes the new value. The server reloads
    -- the vehicles, and the game sends the new ones (built with this value) here.
    if not SoSettings.isServer() then
        print(string.format("%s capacity & unloading %s (the server reloads the vehicles)", SoSettings.TAG, isOn and "ON" or "OFF"))
        return
    end

    -- The instant tip side stays on the trailer but can't be picked while Off
    -- (StoreOptions.getIsTipSideAvailable); a trailer set to it moves to the
    -- next side.
    -- 0.9.14.3 (STEP 3.3): the server tells every player the new side (the
    -- game's own tip-side event); a trailer that isn't reloaded would otherwise
    -- show the instant side on a joined player's PC.
    if not isOn and StoreOptions ~= nil then
        local moved = 0
        for _, vehicle in ipairs(allVehicles()) do
            if isRealVehicle(vehicle) then
                local ok, didMove = pcall(StoreOptions.leaveInstantTipSide, vehicle, true)
                if ok and didMove then
                    moved = moved + 1
                end
            end
        end
        if moved > 0 then
            print(string.format("%s capacity & unloading OFF: %d trailer(s) moved off the instant tip side (sent to all players)", SoSettings.TAG, moved))
        end
    end

    -- Tank sizes and discharge points: reload those vehicles once the player
    -- is back in the game (see SoSettings:update).
    SoSettings.pendingReload = SoSettings.getCapacityVehicles()
    local system = g_currentMission ~= nil and g_currentMission.vehicleSystem or nil
    SoSettings.recollect = system ~= nil and system.isReloadRunning or nil
    print(string.format("%s capacity & unloading %s: %d vehicle(s) to reload", SoSettings.TAG, isOn and "ON" or "OFF", #SoSettings.pendingReload))
end


function SoSettings.setCargoWeight(mode)
    if not isWeight(mode) or SoSettings.getCargoWeight() == mode then
        return
    end
    SoSettings.values.cargoWeight = mode
    local changed = 0
    for _, vehicle in ipairs(allVehicles()) do
        if isRealVehicle(vehicle) and vehicle.soHasEnlargedTank and vehicle.setMassDirty ~= nil then
            vehicle:setMassDirty()
            changed = changed + 1
        end
    end
    print(string.format("%s cargo weight %s: %d enlarged vehicle(s) reweighed", SoSettings.TAG, mode, changed))
end


-- -------------------------------------------------------------
-- Reloading vehicles in place
-- -------------------------------------------------------------
-- Modelled on the game's own VehicleSystem:consoleCommandReloadVehicle
-- (gameSource2 VehicleSystem.lua:507-619): a whole rig (tractor + everything
-- attached) is saved to a temporary XML, taken out of physics, loaded again
-- from that XML, and the old copies are deleted. The player is put back into
-- the vehicle they were driving. (0.9.14.1: the server does it in multiplayer.)

-- Every vehicle of a rig into `list`, and why it can't be reloaded now:
--   info.fixed    never: a contract's borrowed machine (can't be saved), a train
--   info.drivers  not yet: another player is driving it (0.9.14.1). Not pulled
--                 out from under them: since 0.9.15.16 it waits until they get
--                 out (see "Waiting for a driver" below). The host's own
--                 vehicle is fine (reloadVehicles puts the host back in); a
--                 dedicated server has no driver of its own.
local function collectRig(vehicle, list, used, info, own)
    if used[vehicle] then
        return
    end
    used[vehicle] = true
    table.insert(list, vehicle)
    if not vehicle.isVehicleSaved or vehicle.spec_locomotive ~= nil or vehicle.spec_splineVehicle ~= nil then
        info.fixed = true
    end
    if vehicle.getIsControlled ~= nil and vehicle:getIsControlled() and vehicle ~= own then
        table.insert(info.drivers, vehicle)
    end
    if vehicle.getAttachedImplements ~= nil then
        for _, implement in pairs(vehicle:getAttachedImplements()) do
            if implement.object ~= nil then
                collectRig(implement.object, list, used, info, own)
            end
        end
    end
end


-- Whole rigs, each vehicle once. Returns the vehicles to reload, how many rigs
-- can't be (a train, or hitched to something that isn't saved), the vehicles
-- of `vehicles` whose rig another player drives, and those driven vehicles.
function SoSettings.collectReload(vehicles)
    local affected, skipped, waiting, driven = {}, 0, {}, {}
    local used, rigs = {}, {}
    local own = SoSettings.getLocalVehicle()
    for _, vehicle in ipairs(vehicles) do
        if not vehicle.isDeleted then
            local root = vehicle.rootVehicle or vehicle
            local info = rigs[root]
            if info == nil then
                info = { drivers = {} }
                rigs[root] = info
                local rig = {}
                collectRig(root, rig, used, info, own)
                if info.fixed then
                    skipped = skipped + 1
                elseif #info.drivers > 0 then
                    for _, v in ipairs(info.drivers) do
                        table.insert(driven, v)
                    end
                else
                    for _, v in ipairs(rig) do
                        table.insert(affected, v)
                    end
                end
            end
            if not info.fixed and #info.drivers > 0 then
                table.insert(waiting, vehicle)
            end
        end
    end
    return affected, skipped, waiting, driven
end


-- Our translation, or the English fallback (0.9.9.5: the game's own
-- I18N:hasText, gameSource2 I18N.lua:194-210).
local function textOr(key, fallback)
    if g_i18n ~= nil and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback
end


-- A short message at the side of the screen.
local function notify(key, fallback, ...)
    if SoSettings.isDedicated() then
        return   -- 0.9.14.3: no screen; the log line next to each notice says it
    end
    local message = textOr(key, fallback)
    local hud = g_currentMission ~= nil and g_currentMission.hud or nil
    if hud ~= nil and hud.addSideNotification ~= nil then
        pcall(hud.addSideNotification, hud, FSBaseMission.INGAME_NOTIFICATION_INFO, string.format(message, ...), SoSettings.NOTICE_TIME[key] or 6000)
    end
end


-- -------------------------------------------------------------
-- The reload messages in multiplayer (0.9.15.16, SoNoticeEvent.lua)
-- -------------------------------------------------------------

-- What each network kind says. `kind`: a newer message of the same kind
-- replaces one still waiting in the queue ("reloaded" makes "reloading" old).
local SERVER_NOTICES = {}
if StoreOptionsNoticeEvent ~= nil then
    SERVER_NOTICES[StoreOptionsNoticeEvent.RELOADING] = { kind = "reload", key = "SO_notify_reloading",
        fallback = "Store Options: reloading %d vehicle(s)..." }
    SERVER_NOTICES[StoreOptionsNoticeEvent.RELOADED] = { kind = "reload", key = "SO_notify_reloaded",
        fallback = "Store Options: %d vehicle(s) reloaded" }
    SERVER_NOTICES[StoreOptionsNoticeEvent.WAITING_ON] = { kind = "reloadWaiting", key = "SO_notify_reloadWaitOn",
        fallback = "Store Options: your vehicle was skipped. It reloads with its chosen capacity after you get out." }
    SERVER_NOTICES[StoreOptionsNoticeEvent.WAITING_OFF] = { kind = "reloadWaiting", key = "SO_notify_reloadWaitOff",
        fallback = "Store Options: your vehicle was skipped. It reloads at stock capacity after you get out, and cargo above that is LOST." }
end


-- Server: one message to every joined player. The local player (single player,
-- the host) gets it from notify() as before; broadcastEvent leaves them out.
local function sendToPlayers(kind, count)
    if g_server ~= nil and SoSettings.isMultiplayer() and StoreOptionsNoticeEvent ~= nil then
        g_server:broadcastEvent(StoreOptionsNoticeEvent.new(kind, count))
    end
end


-- A player's PC: such a message arrived. Queued, because the admin is usually
-- still in the menu, where side messages are hidden.
function SoSettings.onServerNotice(kind, count)
    local notice = SERVER_NOTICES[kind]
    if notice == nil then
        return
    end
    print(string.format("%s message from the server: %s (%d)", SoSettings.TAG, notice.key, count))
    SoSettings.queueNotice(notice.key, notice.fallback, count, notice.kind)
end


-- -------------------------------------------------------------
-- Waiting for a driver (0.9.15.16, Surfin 2026-12-19)
-- -------------------------------------------------------------
-- A vehicle another player sits in is skipped by the capacity switch. It used
-- to keep its old sizes until the next start, without a word. Now its driver
-- is told, and the server reloads it once nobody drives the rig and no AI
-- worker runs it (a reload would stop the worker's job).

SoSettings.DRIVER_CHECK_TIME = 500   -- ms between looks
SoSettings.DRIVER_GONE_TIME = 2000   -- ms the rig must be free (a quick hop out and in is no reason to reload)
-- list of { vehicle, builtOn = the setting its tanks were built with, freeTime = ms }
SoSettings.waitingReload = {}


local function rememberWaiting(waiting, driven)
    local isOn = SoSettings.isCapacityOn()
    local known = {}
    for _, entry in ipairs(SoSettings.waitingReload) do
        known[entry.vehicle] = entry
    end
    local count = 0
    for _, vehicle in ipairs(waiting) do
        local entry = known[vehicle]
        if entry == nil then
            entry = { vehicle = vehicle, builtOn = not isOn }
            known[vehicle] = entry
            table.insert(SoSettings.waitingReload, entry)
        end
        entry.freeTime = 0
        if entry.builtOn ~= isOn then
            count = count + 1
        end
    end
    if count == 0 then
        return   -- switched back while they were driving: it still has the right sizes
    end
    print(string.format("%s %d vehicle(s) not reloaded yet: a player is driving (%d rig(s)); they reload after the player gets out",
        SoSettings.TAG, count, #driven))
    for _, vehicle in ipairs(driven) do
        local connection = vehicle.getOwnerConnection ~= nil and vehicle:getOwnerConnection() or nil
        if connection ~= nil and not connection:getIsLocal() and StoreOptionsNoticeEvent ~= nil then
            connection:sendEvent(StoreOptionsNoticeEvent.new(
                isOn and StoreOptionsNoticeEvent.WAITING_ON or StoreOptionsNoticeEvent.WAITING_OFF, count))
        end
    end
end


-- Server, every DRIVER_CHECK_TIME: hand rigs that are free now to the normal reload.
local function checkWaiting(elapsed)
    local isOn = SoSettings.isCapacityOn()
    local still, ready = {}, {}
    for _, entry in ipairs(SoSettings.waitingReload) do
        local vehicle = entry.vehicle
        -- gone: sold, or rebuilt by the workshop (with the setting in force).
        -- builtOn == isOn: switched back meanwhile, nothing to do.
        if not vehicle.isDeleted and not vehicle.markedForDeletion and entry.builtOn ~= isOn then
            local _, _, waiting = SoSettings.collectReload({ vehicle })
            local root = vehicle.rootVehicle or vehicle
            if #waiting > 0 or root.isReconfigurating or vehicle.isReconfigurating   -- (in the workshop right now)
                or (root.getIsAIActive ~= nil and root:getIsAIActive()) then
                entry.freeTime = 0
            else
                entry.freeTime = entry.freeTime + elapsed
            end
            if entry.freeTime >= SoSettings.DRIVER_GONE_TIME then
                table.insert(ready, vehicle)
            else
                table.insert(still, entry)
            end
        end
    end
    SoSettings.waitingReload = still
    if #ready > 0 then
        print(string.format("%s the player got out: %d vehicle(s) to reload now", SoSettings.TAG, #ready))
        SoSettings.pendingReload = SoSettings.pendingReload or {}
        for _, vehicle in ipairs(ready) do
            table.insert(SoSettings.pendingReload, vehicle)
        end
    end
end


-- 0.9.16.0: a running contract keeps its own list of the machines it lent
-- (AbstractMission.vehicles). The game's own reset tells it "this one became that
-- one" (Vehicle:reset publishes VEHICLE_RESET; AbstractMission:onVehicleReset swaps
-- them). Our reload didn't, so the contract kept the deleted machine and lost the
-- new one. Same message, before the old ones are deleted; borrowed machines only.
-- Returns how many were handed over.
function SoSettings.tellContracts(oldVehicles, newVehicles)
    local newById = {}
    for _, vehicle in ipairs(newVehicles) do
        newById[vehicle:getUniqueId()] = vehicle
    end
    local count = 0
    for _, old in ipairs(oldVehicles) do
        local new = newById[old:getUniqueId()]
        if new ~= nil and old.propertyState == VehiclePropertyState.MISSION then
            g_messageCenter:publish(MessageType.VEHICLE_RESET, old, new)
            count = count + 1
        end
    end
    return count
end


function SoSettings.reloadVehicles(vehicles)
    local mission = g_currentMission
    local system = mission ~= nil and mission.vehicleSystem or nil
    if system == nil or #vehicles == 0 then
        return
    end
    -- 0.9.14.1 (Surfin, Q3: "reload at once"): the server reloads in multiplayer
    -- too; the new vehicles reach every player like a workshop change does.
    if not mission:getIsServer() then
        return
    end
    if system.isReloadRunning then
        SoSettings.pendingReload = vehicles   -- try again next frame
        return
    end

    local affected, skipped, waiting, driven = SoSettings.collectReload(vehicles)
    if #waiting > 0 then
        rememberWaiting(waiting, driven)
    end
    if skipped > 0 then
        print(string.format("%s %d vehicle(s) not reloaded (train, or hitched to something that can't be saved); the change applies at the next start", SoSettings.TAG, skipped))
    end
    if #affected == 0 then
        return
    end

    local xmlFile = XMLFile.create("storeOptionsReload", "", "vehicles", Vehicle.xmlSchemaSavegame)
    if xmlFile == nil then
        Logging.error("%s could not create the XML to reload vehicles", SoSettings.TAG)
        return
    end

    local steerableId = nil
    local current = SoSettings.getLocalVehicle()   -- 0.9.14.3: nil on a dedicated server
    if current ~= nil then
        steerableId = current:getUniqueId()
    end

    simulatePhysics(false)
    system.isReloadRunning = true
    for _, vehicle in ipairs(affected) do
        vehicle.isReconfigurating = true
        -- 0.9.14.1: tell every player it is being rebuilt, as the game's own
        -- workshop does (ChangeVehicleConfigEvent.lua 1.25.1.0 :94-95).
        if g_server ~= nil and VehicleSetIsReconfiguratingEvent ~= nil then
            g_server:broadcastEvent(VehicleSetIsReconfiguratingEvent.new(vehicle), nil, nil, vehicle)
        end
        system.vehicleByUniqueId[vehicle:getUniqueId()] = nil
    end
    system:saveToXML(affected, xmlFile, {})
    for _, vehicle in ipairs(affected) do
        vehicle:removeFromPhysics()
    end

    local function onLoaded(_, loaded, loadState, _)
        local success = loadState == VehicleLoadingState.OK and #loaded == #affected
        if success then
            local ok, result = pcall(SoSettings.tellContracts, affected, loaded)
            if not ok then
                Logging.error("%s could not tell the contracts about reloaded machines: %s", SoSettings.TAG, tostring(result))
            elseif result > 0 then
                print(string.format("%s %d borrowed contract machine(s) reloaded and handed back to their contract", SoSettings.TAG, result))
            end
            for _, vehicle in ipairs(affected) do
                vehicle:delete()
            end
            if steerableId ~= nil then
                for _, vehicle in ipairs(loaded) do
                    if vehicle:getUniqueId() == steerableId and g_localPlayer ~= nil then
                        g_localPlayer:requestToEnterVehicle(vehicle)
                    end
                end
            end
            print(string.format("%s reloaded %d vehicle(s) for the capacity switch", SoSettings.TAG, #affected))
            notify("SO_notify_reloaded", "Store Options: %d vehicle(s) reloaded", #affected)
            sendToPlayers(StoreOptionsNoticeEvent ~= nil and StoreOptionsNoticeEvent.RELOADED, #affected)
        else
            Logging.error("%s reloading %d vehicle(s) failed; they were put back as they were", SoSettings.TAG, #affected)
            for _, vehicle in ipairs(loaded) do
                vehicle:delete()
            end
            for _, vehicle in ipairs(affected) do
                vehicle.isReconfigurating = false
                vehicle:addToPhysics()
                system.vehicleByUniqueId[vehicle:getUniqueId()] = vehicle
            end
        end
        xmlFile:delete()
        system.isReloadRunning = false
        simulatePhysics(true)
    end

    g_asyncTaskManager:addTask(function()
        system:loadFromXMLFile(xmlFile, onLoaded, nil, nil, false, true)
    end)
end


-- Working width (set once at load since 0.9.8.1): switches live with no
-- reload (SoWorkWidth.setOn moves the points back or out again and, since
-- 0.9.8.9, makes the GPS/AI forget its old Auto width); no warning, a short
-- message after the menu.
function SoSettings.setWorkWidth(isOn)
    if SoSettings.isWorkWidthOn() == isOn then
        return
    end
    SoSettings.values.workWidth = isOn
    local changed = 0
    if SoWorkWidth ~= nil then
        for _, vehicle in ipairs(allVehicles()) do
            if isRealVehicle(vehicle) and vehicle.soWorkWidth ~= nil then
                local ok, didChange = pcall(SoWorkWidth.setOn, vehicle, isOn)
                if ok and didChange then
                    changed = changed + 1
                end
            end
        end
    end
    print(string.format("%s working width %s: %d implement(s) %s", SoSettings.TAG, isOn and "ON" or "OFF", changed,
        isOn and "back to their chosen width" or "back to stock (choices kept)"))
    SoSettings.queueNotice(isOn and "SO_notify_workWidthOn" or "SO_notify_workWidthOff",
        isOn and "Store Options: working width on, %d implement(s) at their chosen width" or "Store Options: working width off, %d implement(s) back to stock",
        changed)
end


-- Usage (0.9.11.0, SoUsage.lua): live, no warning, nothing is lost. Sprayers
-- read the switch every time they spread; seeders get their seed scale set
-- again here.
function SoSettings.setUsage(isOn)
    if SoSettings.isUsageOn() == isOn then
        return
    end
    SoSettings.values.usage = isOn
    local changed = 0
    if SoUsage ~= nil then
        for _, vehicle in ipairs(allVehicles()) do
            if isRealVehicle(vehicle) and vehicle.soUsageFactor ~= nil and vehicle.soUsageFactor ~= 1 then
                pcall(SoUsage.applySeeds, vehicle)
                changed = changed + 1
            end
        end
    end
    print(string.format("%s usage %s: %d machine(s) %s", SoSettings.TAG, isOn and "ON" or "OFF", changed,
        isOn and "back to their chosen usage" or "back to stock usage (choices kept)"))
    SoSettings.queueNotice(isOn and "SO_notify_usageOn" or "SO_notify_usageOff",
        isOn and "Store Options: usage on, %d machine(s) at their chosen usage" or "Store Options: usage off, %d machine(s) back to stock usage",
        changed)
end


-- Ballast & weights (0.9.15.0, SoWeight.lua): live, no warning, nothing is
-- lost. Every PC re-works the weight of its own copy of each vehicle (same
-- inputs, same numbers); the server's sends it to physics. On a dedicated
-- server this runs at once, with no menu to wait for.
function SoSettings.setWeight(isOn)
    if SoSettings.isWeightOn() == isOn then
        return
    end
    SoSettings.values.weight = isOn
    local count = 0
    if SoWeight ~= nil then
        count = SoWeight.reapplyAll()
    end
    local where = ""
    if SoSettings.isMultiplayer() then
        where = SoSettings.isServer() and " (sent to all players)" or " (from the server)"
    end
    print(string.format("%s ballast & weights %s: %d vehicle(s) re-applied%s", SoSettings.TAG, isOn and "ON" or "OFF", count, where))
    SoSettings.queueNotice(isOn and "SO_notify_ballastOn" or "SO_notify_ballastOff",
        isOn and "Store Options: ballast & weights on, %d vehicle(s) at their chosen weight" or "Store Options: ballast & weights off, %d vehicle(s) back to stock weight",
        count)
end


-- -------------------------------------------------------------
-- Changing a setting, single player and multiplayer (0.9.14.1)
-- -------------------------------------------------------------

-- Each setting and the switch that applies it (the same ones as single player).
local SETTERS = {
    engineTuning = function(value) SoSettings.setEngineTuning(value) end,
    capacity = function(value) SoSettings.setCapacity(value) end,
    workSpeed = function(value) SoSettings.setWorkSpeed(value) end,
    workWidth = function(value) SoSettings.setWorkWidth(value) end,
    usage = function(value) SoSettings.setUsage(value) end,
    weight = function(value) SoSettings.setWeight(value) end,
    cargoWeight = function(value) SoSettings.setCargoWeight(value) end,
    pricing = function(value) SoSettings.setPricing(value) end,
}
-- Fixed order, so the log reads the same on every PC.
local SETTING_ORDER = { "engineTuning", "capacity", "workSpeed", "workWidth", "usage", "cargoWeight", "pricing", "weight" }

-- What this PC holds for a setting (working speed: the stored choice, which is
-- what travels, not what an old mod forces).
local function currentValue(key)
    if key == "workSpeed" then
        return SoSettings.getStoredWorkSpeed()
    end
    return SoSettings.values[key]
end


-- Run the switch of every setting that differs from `values`.
local function applyValues(values)
    for _, key in ipairs(SETTING_ORDER) do
        local value = values[key]
        if value ~= nil and value ~= currentValue(key) then
            local ok, err = pcall(SETTERS[key], value)
            if not ok then
                Logging.error("%s could not switch %s: %s", SoSettings.TAG, key, tostring(err))
                SoSettings.values[key] = value   -- keep the same value as the server anyway
            end
        end
    end
end


-- Server: tell every joined player the settings now in force.
function SoSettings.broadcast()
    if g_server ~= nil and SoSettings.isMultiplayer() and SoSettingsEvent ~= nil then
        g_server:broadcastEvent(SoSettingsEvent.new(SoSettingsEvent.CHANGE))
        print(string.format("%s settings sent to all players: %s", SoSettings.TAG, SoSettings.summary()))
    end
end


-- The menu's way to change one setting. Single player / host: switch it here,
-- then tell the other players. A joined admin: ask the server; the answer
-- (SoSettingsEvent CHANGE) switches it here like on every other PC.
function SoSettings.change(key, value)
    if SETTERS[key] == nil or not SoSettings.canChange() then
        return
    end
    if SoSettings.isServer() then
        SETTERS[key](value)
        SoSettings.broadcast()
    elseif g_client ~= nil and SoSettingsEvent ~= nil then
        local wanted = SoSettings.copyValues()
        wanted[key] = value
        g_client:getServerConnection():sendEvent(SoSettingsEvent.new(SoSettingsEvent.REQUEST, wanted))
        print(string.format("%s asked the server to set %s = %s", SoSettings.TAG, key, tostring(value)))
    end
end


-- Server: an admin player asked for these settings (SoSettingsEvent checked
-- the admin rights already).
function SoSettings.applyRequest(values)
    print(string.format("%s settings change from an admin player", SoSettings.TAG))
    applyValues(values)
    SoSettings.askPricing = false
    SoSettings.broadcast()
    if SoSettings.isDedicated() then
        local ok, err = pcall(SoSettings.saveValuesNow)   -- 0.9.15.5
        if not ok then
            Logging.error("%s could not write the settings: %s", SoSettings.TAG, tostring(err))
        end
    end
    -- (0.9.14.3: a dedicated server has no menu to redraw)
    if not SoSettings.isDedicated() and SoSettingsMenu ~= nil and SoSettingsMenu.refresh ~= nil then
        pcall(SoSettingsMenu.refresh)
    end
end


-- A joined player's PC: the server's settings arrived. On joining they are
-- simply taken (no vehicle exists yet); later, each changed one is switched
-- the same way as in single player.
function SoSettings.applyFromServer(values, isJoin)
    if isJoin then
        for _, key in ipairs(SETTING_ORDER) do
            if values[key] ~= nil then
                SoSettings.values[key] = values[key]
            end
        end
    else
        applyValues(values)
    end
    SoSettings.receivedFromServer = true
    SoSettings.loaded = true
    SoSettings.askPricing = false
    print(string.format("%s settings received from server (%s): %s", SoSettings.TAG, isJoin and "join" or "change",
        SoSettings.summary()))
    if SoSettingsMenu ~= nil and SoSettingsMenu.refresh ~= nil then
        pcall(SoSettingsMenu.refresh)
    end
end


-- Server: a player is joining. Called by our hook right before the game sends
-- that player every vehicle (Server:sendObjects, FSBaseMission.lua :746 in
-- 1.25.1.0). Both go out on the same ordered channel, so the settings arrive
-- first (plan F4; to confirm in the log: "settings received" before vehicles).
local function onSendObjects(_, connection)
    if connection == nil or SoSettingsEvent == nil then
        return
    end
    connection:sendEvent(SoSettingsEvent.new(SoSettingsEvent.JOIN))
    print(string.format("%s settings sent to a joining player: %s", SoSettings.TAG, SoSettings.summary()))
end


-- Short messages for switches that take effect at once (Surfin, 2026-11-08:
-- "Maybe add a little in-game notification once they get out of the menu").
-- Side messages are hidden while a menu is open, so they wait in a queue and
-- show as the player returns to the game. A later switch of the same kind
-- replaces an earlier one (Off then On again shows only On).
SoSettings.notices = {}
-- ms on screen, where it isn't 6000: the two long ones need more reading time.
SoSettings.NOTICE_TIME = { SO_notify_reloadWaitOn = 12000, SO_notify_reloadWaitOff = 12000 }

function SoSettings.queueNotice(key, fallback, count, kind)
    kind = kind or string.gsub(key, "O[nf]+$", "")
    for i = #SoSettings.notices, 1, -1 do
        if SoSettings.notices[i].kind == kind then
            table.remove(SoSettings.notices, i)
        end
    end
    table.insert(SoSettings.notices, { kind = kind, key = key, fallback = fallback, count = count })
end


-- How long the "reloading..." message is on screen before the reload starts.
-- The reload holds the game for a few seconds (about 4-5 s for 15 vehicles,
-- Surfin's test 2026-11-08), and a message shown on that same frame would only
-- appear afterwards; this gives the HUD a few frames to draw it first.
SoSettings.RELOAD_NOTICE_DELAY = 400   -- ms

-- Runs every frame (mod event listener): a pending reload waits until no menu
-- or dialog is open, so it happens as the player returns to the game.
-- The one-time pricing question (0.9.9.0): YesNoDialog.show(callback, target,
-- text, title, yesText, noText) (gameSource2 YesNoDialog.lua:8-22), answer
-- comes back as (target, yes). Paid is the "yes" button, so closing it with
-- Esc means Free (Surfin: default Free).
function SoSettings.onPricingAnswered(_, yes)
    SoSettings.setPricing(yes and "paid" or "free")
    SoSettings.broadcast()   -- 0.9.14.1: players already joined get the answer
    if SoSettingsMenu ~= nil and SoSettingsMenu.refresh ~= nil then
        pcall(SoSettingsMenu.refresh)
    end
end


local function askPricing()
    SoSettings.askPricing = false
    local mission = g_currentMission
    -- 0.9.14.1 (Surfin: the host / admin answers it): a joined player is never
    -- asked (the server's answer arrives by itself); the host is asked like in
    -- single player; a dedicated server has no one to ask -> Free until an
    -- admin changes it in the menu.
    if not SoSettings.isServer() then
        return
    end
    if YesNoDialog == nil or YesNoDialog.show == nil or mission == nil or mission.missionDynamicInfo == nil
        or g_dedicatedServer ~= nil then
        SoSettings.setPricing("free")
        return
    end
    YesNoDialog.show(SoSettings.onPricingAnswered, SoSettings,
        textOr("SO_ask_pricing", "Store Options: should the shop options cost money?\n\nFree: every option is free.\nPaid: engine power, the Mole, bigger tanks, working width and heavier hang-on weights cost a realistic price. Upgrades already on your vehicles are never charged.\n\nYou can change this any time in ESC, Settings, General (or under ModHub, if you use ModSettingsHub)."),
        textOr("SO_ask_pricing_title", "Store Options"), textOr("SO_pricing_paid", "Paid"), textOr("SO_pricing_free", "Free"))
end


-- 0.9.16.1: says so once, in the log and on screen, when an older zip of this
-- mod is switched on too. It changes nothing by itself. Asked from update,
-- when every mod is loaded (the game fills g_modIsLoaded one mod at a time).
-- Returns true when it opened a message.
function SoSettings.warnAboutOldCopy()
    SoSettings.oldCopyChecked = true
    for _, modName in ipairs(SoSettings.OLD_NAMES) do
        if g_modIsLoaded ~= nil and g_modIsLoaded[modName] == true then
            Logging.error("%s an older copy of this mod is switched on too: %s.zip. Both change the same vehicles. Quit without saving, delete %s.zip and load the save again.",
                SoSettings.TAG, modName, modName)
            if InfoDialog ~= nil and InfoDialog.show ~= nil and not SoSettings.isDedicated() then
                InfoDialog.show(string.format(textOr("SO_old_copy",
                    "Store Options is switched on twice: %s.zip is its old file.\n\nQuit without saving, delete %s.zip from your mods folder, then load this save again."),
                    modName, modName))
                return true
            end
            return false
        end
    end
    return false
end


function SoSettings:update(dt)
    -- 0.9.14.3 (F12): a dedicated server has no player to close a menu, so it
    -- never waits for one. Without this an admin's capacity switch would leave
    -- the reload pending for ever while players join with the new sizes.
    local dedicated = SoSettings.isDedicated()
    if SoSettings.pendingWrite and g_savegameController ~= nil and not g_savegameController:getIsSaving() then
        -- 0.9.15.5: an admin's change that came while the game was saving
        local ok, err = pcall(SoSettings.saveValuesNow)
        if not ok then
            Logging.error("%s could not write the settings: %s", SoSettings.TAG, tostring(err))
        end
    end
    if not dedicated and (g_gui == nil or g_gui:getIsGuiVisible()) then
        return
    end
    if not SoSettings.oldCopyChecked and g_currentMission ~= nil and g_currentMission.isMissionStarted then
        local ok, result = pcall(SoSettings.warnAboutOldCopy)
        if not ok then
            Logging.error("%s could not check for an older copy: %s", SoSettings.TAG, tostring(result))
        elseif result then
            return   -- the pricing question waits until the message is closed
        end
    end
    if SoSettings.askPricing and SoSettings.loaded and g_currentMission ~= nil and g_currentMission.isMissionStarted then
        local ok, err = pcall(askPricing)
        if not ok then
            SoSettings.askPricing = false
            Logging.error("%s could not ask about pricing: %s", SoSettings.TAG, tostring(err))
        end
        return
    end
    if #SoSettings.notices > 0 then
        for _, notice in ipairs(SoSettings.notices) do
            notify(notice.key, notice.fallback, notice.count)
            if notice.kind == "reload" or notice.kind == "reloadWaiting" then
                print(string.format("%s message shown: %s", SoSettings.TAG, notice.key))
            end
        end
        SoSettings.notices = {}
    end
    local system = g_currentMission ~= nil and g_currentMission.vehicleSystem or nil
    if system ~= nil and system.isReloadRunning then
        return   -- 0.9.15.16: one reload at a time; the next is announced when this one is done
    end
    if SoSettings.recollect then
        -- switched again during a reload: its new vehicles were not in the list yet
        SoSettings.recollect = nil
        SoSettings.pendingReload = SoSettings.getCapacityVehicles()
    end
    if #SoSettings.waitingReload > 0 then
        SoSettings.waitingTimer = (SoSettings.waitingTimer or 0) + dt
        if SoSettings.waitingTimer >= SoSettings.DRIVER_CHECK_TIME then
            local elapsed = SoSettings.waitingTimer
            SoSettings.waitingTimer = 0
            local ok, err = pcall(checkWaiting, elapsed)
            if not ok then
                SoSettings.waitingReload = {}
                Logging.error("%s could not check the vehicles waiting to reload: %s", SoSettings.TAG, tostring(err))
            end
        end
    end
    if SoSettings.pendingReload == nil then
        return
    end
    if SoSettings.reloadDelay == nil then
        local ok, affected = pcall(SoSettings.collectReload, SoSettings.pendingReload)
        if ok and affected ~= nil and #affected > 0 then
            notify("SO_notify_reloading", "Store Options: reloading %d vehicle(s)...", #affected)
            sendToPlayers(StoreOptionsNoticeEvent ~= nil and StoreOptionsNoticeEvent.RELOADING, #affected)
            SoSettings.reloadDelay = SoSettings.RELOAD_NOTICE_DELAY
            return
        end
        SoSettings.reloadDelay = 0   -- nothing to announce: go straight on
    end
    SoSettings.reloadDelay = SoSettings.reloadDelay - dt
    if SoSettings.reloadDelay > 0 then
        return
    end
    SoSettings.reloadDelay = nil
    local vehicles = SoSettings.pendingReload
    SoSettings.pendingReload = nil
    local ok, err = pcall(SoSettings.reloadVehicles, vehicles)
    if not ok then
        Logging.error("%s could not reload vehicles: %s", SoSettings.TAG, tostring(err))
    end
end


-- Leaving a savegame: back to the defaults, so the next one starts clean.
function SoSettings:deleteMap()
    SoSettings.pendingReload = nil
    SoSettings.recollect = nil
    SoSettings.waitingReload = {}
    SoSettings.waitingTimer = nil
    SoSettings.pendingWrite = nil
    SoSettings.reloadDelay = nil
    SoSettings.notices = {}
    SoSettings.loaded = false
    SoSettings.askPricing = false
    SoSettings.receivedFromServer = false
    SoSettings.paid = {}
    for key, value in pairs(SoSettings.DEFAULTS) do
        SoSettings.values[key] = value
    end
end


-- -------------------------------------------------------------
-- Install (once, at script load)
-- -------------------------------------------------------------

-- Shop: a row of a module that is Off is not offered. Returning nothing is how
-- the game itself drops a row (ShopConfigScreen.lua gameSourceFresh :1228-1230).
-- The workshop still keeps the vehicle's own value for a hidden row (setStoreItem
-- starts from the vehicle's configurations, :935-959).
local function processStoreItemConfigurationOption(screen, superFunc, storeItem, configName, ...)
    if SoSettings.isRowHidden(configName, storeItem) then
        return nil
    end
    return superFunc(screen, storeItem, configName, ...)
end


local function install()
    if BaseMission ~= nil and BaseMission.loadMapFinished ~= nil then
        BaseMission.loadMapFinished = Utils.appendedFunction(BaseMission.loadMapFinished, function()
            local ok, err = pcall(SoSettings.load)
            if not ok then
                Logging.error("%s could not read the settings: %s", SoSettings.TAG, tostring(err))
            end
            -- The shop's crop icons for stationary balers (SoBalerCrops.lua,
            -- 0.9.9.9): a second try, in case the store's entry didn't exist
            -- yet when DriveTuneMain.lua tried.
            if SoBalerCrops ~= nil and SoBalerCrops.installShop ~= nil and not SoBalerCrops.shopInstalled then
                local installed, result = pcall(SoBalerCrops.installShop)
                if installed and result then
                    print(string.format("%s baler crops: shop crop list hook installed (after map load)", SoSettings.TAG))
                else
                    Logging.warning("%s baler crops: could not hook the shop's crop list; the shop shows the stock crops", SoSettings.TAG)
                end
            end
            -- 0.9.10.0: the game's function itself, for pages of other mods
            -- that call it by name (Surfin's owned-vehicles page).
            if SoBalerCrops ~= nil and SoBalerCrops.installByName ~= nil and not SoBalerCrops.classInstalled then
                local installed, result = pcall(SoBalerCrops.installByName)
                if installed and result then
                    print(string.format("%s baler crops: game crop list function wrapped (for other mods' pages)", SoSettings.TAG))
                else
                    Logging.warning("%s baler crops: could not wrap the game's crop list function", SoSettings.TAG)
                end
            end
        end)
    else
        Logging.warning("%s BaseMission.loadMapFinished missing; settings stay at their defaults", SoSettings.TAG)
    end

    if ItemSystem ~= nil and ItemSystem.save ~= nil then
        ItemSystem.save = Utils.prependedFunction(ItemSystem.save, function()
            local ok, err = pcall(SoSettings.save)
            if not ok then
                Logging.error("%s could not write the settings: %s", SoSettings.TAG, tostring(err))
            end
        end)
    else
        Logging.warning("%s ItemSystem.save missing; settings will not be saved", SoSettings.TAG)
    end

    -- 0.9.14.1: a joining player gets the settings just before the vehicles.
    if Server ~= nil and Server.sendObjects ~= nil then
        Server.sendObjects = Utils.prependedFunction(Server.sendObjects, onSendObjects)
    else
        Logging.warning("%s Server.sendObjects missing; joining players won't get the settings", SoSettings.TAG)
    end

    if ShopConfigScreen ~= nil and ShopConfigScreen.processStoreItemConfigurationOption ~= nil then
        ShopConfigScreen.processStoreItemConfigurationOption = Utils.overwrittenFunction(
            ShopConfigScreen.processStoreItemConfigurationOption, processStoreItemConfigurationOption)
    end

    addModEventListener(SoSettings)
end

install()
