-- =============================================================
-- DriveTuneMain.lua  -  attaches the DriveTune specialization to vehicles
-- =============================================================
-- A vehicle "type" (e.g. "tractor", "combineDrivable") is a list of
-- specializations: modules like Motorized, Wheels, Drivable. Each vehicle gets
-- the behaviour of every specialization in its type's list.
--
-- Right before the game locks those lists (TypeManager:finalizeTypes), we add
-- DriveTune to every type that already has Motorized, so every vehicle with an
-- engine gets it: base game and mods alike, with no XML edits.
-- =============================================================

-- The game's own source does not settle whether a specialization declared in
-- modDesc ends up named "driveTune" or "<modName>.driveTune" (in game it is
-- "FS25_StoreOptions.driveTune"; "FS25_DriveTune.driveTune" before the rename), so we look
-- for both and remember which one exists. Stage 1's log line reports it.
local function resolveSpecName(baseName)
    baseName = baseName or "driveTune"
    local candidates = { DriveTuneConfig.MOD_NAME .. "." .. baseName, baseName }
    for _, name in ipairs(candidates) do
        -- getSpecializationByName on the mod's wrapper also tries the prefixed
        -- form; we try both explicitly so we know exactly which one matched.
        if g_specializationManager:getSpecializationByName(name) ~= nil then
            return name
        end
    end
    return nil
end


-- Trains stay out entirely (Surfin, 2026-11-08: "you can't customize trains in
-- the store"; the map's Grain and Woodchips Wagons had been getting the instant
-- tip side). Locomotives and wagons both run on rails through SplineVehicle
-- (Locomotive.lua:11-13).
local function isTrain(typeEntry)
    return SplineVehicle ~= nil and SpecializationUtil.hasSpecialization(SplineVehicle, typeEntry.specializations)
end


local function addToVehicleTypes(typeManager)
    -- finalizeTypes runs for vehicles, placeables and hand tools; we only want vehicles.
    if typeManager.typeName ~= "vehicle" then
        return
    end

    local specName = resolveSpecName()
    if specName == nil then
        Logging.error("%s specialization 'driveTune' was not registered; nothing will be tuned.", DriveTuneConfig.TAG)
        return
    end
    -- The per-vehicle data table is named "spec_" + the specialization name.
    DriveTuneConfig.SPEC_NAME = specName
    DriveTuneConfig.SPEC_TABLE_NAME = "spec_" .. specName

    local added = 0
    for typeName, typeEntry in pairs(typeManager:getTypes()) do
        if SpecializationUtil.hasSpecialization(Motorized, typeEntry.specializations)
            and typeEntry.specializationsByName[specName] == nil and not isTrain(typeEntry) then
            typeManager:addSpecialization(typeName, specName)
            added = added + 1
        end
    end

    print(string.format("%s specialization '%s' added to %d vehicle types", DriveTuneConfig.TAG, specName, added))

    -- StoreOptions: every vehicle with tanks (trailers, combines, buckets...),
    -- not only engines. Added last so it comes after FillUnit in the list and
    -- can wrap FillUnit's functions (StoreOptions.lua).
    local soSpecName = resolveSpecName("storeOptions")
    if soSpecName == nil then
        Logging.error("%s specialization 'storeOptions' was not registered; Custom capacity will not apply.", DriveTuneConfig.TAG)
        return
    end
    -- 0.9.7.0: also every type with a working speed (a part that has a
    -- default speed limit, e.g. Cultivator or Plow; Vehicle.lua:845-852), for
    -- the Working speed row.
    local function hasWorkingSpeed(typeEntry)
        for _, spec in ipairs(typeEntry.specializations or {}) do
            if spec.getDefaultSpeedLimit ~= nil then
                return true
            end
        end
        return false
    end
    -- 0.9.15.0: also every type that can be attached (Attachable), so hang-on
    -- weights (type "implement" = baseAttachable + attacherJointControl) get
    -- the Weight row (SoWeight.lua). Cheap: the part does nothing on a vehicle
    -- without one of our rows.
    local function isAttachable(typeEntry)
        return Attachable ~= nil and SpecializationUtil.hasSpecialization(Attachable, typeEntry.specializations)
    end
    local soAdded, attachableOnly = 0, 0
    for typeName, typeEntry in pairs(typeManager:getTypes()) do
        local hasFillOrSpeed = SpecializationUtil.hasSpecialization(FillUnit, typeEntry.specializations) or hasWorkingSpeed(typeEntry)
        if (hasFillOrSpeed or isAttachable(typeEntry))
            and typeEntry.specializationsByName[soSpecName] == nil and not isTrain(typeEntry) then
            typeManager:addSpecialization(typeName, soSpecName)
            soAdded = soAdded + 1
            if not hasFillOrSpeed then
                attachableOnly = attachableOnly + 1
            end
        end
    end
    print(string.format("%s specialization '%s' added to %d vehicle types (%d of them only for the Weight row: attachable, no tank or working speed)",
        DriveTuneConfig.TAG, soSpecName, soAdded, attachableOnly))

    -- Bags spawned by the shop's "buy 1-8" stand-in get our Custom capacity
    -- value (SoValueConfig.lua). Must happen before the game copies class
    -- functions into the types, which is right after this function returns.
    if SoValueConfig ~= nil and SoValueConfig.installSpawnHook ~= nil then
        SoValueConfig.installSpawnHook()
        if SoValueConfig.spawnHookInstalled then
            print(string.format("%s multi-buy spawn hook installed", DriveTuneConfig.TAG))
        end
    end
    -- The shop's crop icons for stationary balers (SoBalerCrops.lua, 0.9.9.9).
    if SoBalerCrops ~= nil and SoBalerCrops.installShop ~= nil then
        -- If the store's entry doesn't exist yet, SoSettings.lua tries again
        -- once the map has loaded.
        if SoBalerCrops.installShop() then
            print(string.format("%s baler crops: shop crop list hook installed", DriveTuneConfig.TAG))
        end    end
    -- R-key fill speed and I-key unloading into pallets (SoFillAndUnload.lua).
    if SoFillAndUnload ~= nil then
        SoFillAndUnload.install()
    end
    -- 0.9.13.0 Tool type row: copies of the plow / cultivator / weeder types
    -- with the one part swapped (SoToolType.lua). Last, after our own parts are
    -- in the types, so the copies have them too. In pcall: an error here must
    -- not stop the game from finishing its types.
    if SoToolType ~= nil and SoToolType.makeTypes ~= nil then
        local ok, err = pcall(SoToolType.makeTypes, typeManager)
        if not ok then
            Logging.error("%s tool type copies failed: %s", DriveTuneConfig.TAG, tostring(err))
        end
    end
end

-- Utils.prependedFunction wraps the game's function: ours runs first, then the
-- original runs exactly as before. We add to the game rather than replace it.
TypeManager.finalizeTypes = Utils.prependedFunction(TypeManager.finalizeTypes, addToVehicleTypes)
