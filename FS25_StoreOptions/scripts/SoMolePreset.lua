-- =============================================================
-- SoMolePreset.lua  -  the Mole row: Off / FS22 Mole / FS25 Mole
-- =============================================================
-- Turns a tractor into Beretta_HD's Fendt Mole (the 8,000 hp FS22 one or the FS25
-- one). The numbers were read from Beretta_HD's mods; the code is ours. Made 0.9.13.6,
-- taken out 0.9.15.4, back in 0.9.15.10 because Beretta_HD likes it (Surfin, 2026-12-19).
--
-- EVERYTHING about the Mole is in this file. The rest of the mod only asks
-- "is there a Mole?" in a few places, always as SoMole ~= nil, so taking out
-- this file's line in modDesc.xml removes the whole option:
--   DriveTune.lua   applyTuneParts, applyChassis (frontGripAbs), currentChassis,
--                   hasTractionControl, hasPartyTrick, onPostLoad
--   SoWeight.lua    decide (no Auto ballast on a Mole)
--   SoSettings.lua  ENGINE_ROWS (the row hides with Engine tuning)
--   SoPricing.lua   enginePrice, the row's "+$" (0.9.15.17)
--   SoValueConfig.lua  the three rows it replaces are not drawn (0.9.15.17)
--
-- What a preset does:
--   * engine transplant: the Mole's torque curve x its torqueScale, its rpm
--     range and damping; the clutch limit stays the game's default, as on Beretta_HD's
--     Moles (they never raise it)
--   * gearing and top / reverse speed: on CVT tractors Beretta_HD's own ratio bands
--     (scaled only for rear tyre size); on gearboxes our gearing maths for the
--     new rpm range (approximate)
--   * grip: the Mole's own frictionScale values, set as they are (not x stock)
--   * weight: the main body x1.6 like Beretta_HD did (relative), or the Mole's fixed
--     weight - console command soMoleWeight relative|fixed (host / server only).
--     Auto ballast adds nothing on top; a typed ballast weight still does.
--   * balance point: 20 cm lower and ~80 cm back, the "back" part scaled to
--     the tractor's wheelbase and never past the rear axle area
--   * brakes: x2 (FS22) / x2.5 (FS25), as Beretta_HD did
-- Our own handling stays on top of it (Surfin, 2026-12-19): the lean to the outside
-- of a turn (pushBelow, as on Sport and Race), Race's quicker steering at speed
-- and traction control (LAlt+T). Not the party trick: it would replace the
-- Mole's grip, weight and balance point.
-- Not offered on Beretta_HD's own Moles (Surfin, 2026-12-19): they already are one.
-- The Engine power / Top speed / Chassis rows are ignored while a preset is on,
-- and since 0.9.15.17 the shop doesn't show them then (Surfin, 2026-12-20: "That way
-- people don't get confused"). Their choices are kept and come back with Off.
-- Paid mode (Surfin, 2026-12-20): costs what Beretta_HD's FS25 mod asks for its Mole engine.
-- A preset may also carry (0.9.15.20, all optional; without them it works like a Mole):
--   categories   the shop categories it is offered in, instead of all tractors
--   price        its own price in Paid mode, instead of SoMole.PRICE
--   rotInertia   its own flywheel, instead of the game's default
--   ownWeightGain  extra weight as a share of the WHOLE tractor, instead of massFactor
--   no cvt table = our gearing maths on every gearbox, and never slower than stock
--   no frontGrip / rearGrip = the tyres keep their own grip
-- =============================================================

SoMole = {}
SoMole.TAG = "[StoreOptions]"
SoMole.NAME = "soMole"

-- Tractors only for now (Surfin, 2026-11-26). The vehicle type "tractor" also
-- covers trucks and loaders, so the shop categories decide. Set
-- ALL_MOTOR_VEHICLES to true to offer it on every vehicle with an engine.
SoMole.ALL_MOTOR_VEHICLES = false
SoMole.TRACTOR_CATEGORIES = { TRACTORSS = true, TRACTORSM = true, TRACTORSL = true }

-- relative (default) or fixed; console soMoleWeight. Not saved.
SoMole.weightMode = "relative"

-- The base Fendt 1000 Vario both Moles were made from: used to scale the
-- balance-point shift to other tractors' wheelbases. 3.27 m is an assumption
-- (the real 1000 Vario); the log prints each tractor's measured wheelbase, so
-- this is checked on the base Fendt 1000 in the first test.
SoMole.FENDT1000_XML = "data/vehicles/fendt/vario1000/vario1000.xml"
SoMole.FENDT1000_WHEELBASE = 3.27
-- The balance point is never moved closer to the rear axle than this share of
-- the wheelbase (not applied on the Fendt 1000 itself, where Beretta_HD's shift is exact).
SoMole.MIN_COM_AHEAD_OF_REAR = 0.20
-- CVT gearing is copied from the Moles. A gear ratio means wheel turns per
-- engine turn, so on a tractor with other-sized rear tyres the ratios are
-- scaled by rear tyre radius / this, to keep the same pull at the same road
-- speed. 1.0 m is an assumption for the Fendt 1000's rear tyres; on the
-- Fendt 1000 itself the scale is 1, and the log prints each tractor's radius.
SoMole.FENDT1000_REAR_RADIUS = 1.0

-- The Fendt 1000 torque curve both Moles keep (normRpm, torque before torqueScale).
local FENDT_CURVE = {
    { 0.45, 0.90 }, { 0.50, 0.97 }, { 0.59, 1.00 }, { 0.72, 1.00 }, { 0.86, 0.88 }, { 1.00, 0.72 },
}

-- Beretta_HD's numbers. Relative values are against the base Fendt 1000 of the same
-- game: FS22 11,815 kg, balance point 0.85 / 0.20, brakes 16; FS25 11,400 kg,
-- 0.85 / 0.22, brakes 16.
SoMole.PRESETS = {
    fs22 = {
        key = "fs22", text = "FS22 Mole",
        curve = FENDT_CURVE, torqueScale = 33.747, minRpm = 650, maxRpm = 2200, dampingRateScale = 14.0,
        topSpeedKmh = 97, reverseKmh = 22,
        cvt = { minForward = 6.98, maxForward = 300, minBackward = 25, maxBackward = 300 },
        frontGrip = 6.0, rearGrip = 8.0,
        massFactor = 18960 / 11815, fixedMassKg = 18960,
        comDrop = 0.20, comBack = 0.80,
        brakeFactor = 32 / 16,
    },
    fs25 = {
        key = "fs25", text = "FS25 Mole",
        curve = FENDT_CURVE, torqueScale = 33.747, minRpm = 650, maxRpm = 1700, dampingRateScale = 15.8,
        topSpeedKmh = 88, reverseKmh = 33,
        cvt = { minForward = 6.2, maxForward = 300, minBackward = 20, maxBackward = 300 },
        frontGrip = 3.5, rearGrip = 5.5,
        massFactor = 18400 / 11400, fixedMassKg = 18400,
        comDrop = 0.20, comBack = 0.82,
        brakeFactor = 40 / 16,
    },
}
SoMole.ORDER = { "fs22", "fs25" }

-- Paid mode: Beretta_HD's own price of "The Mole 8000hp" engine on his FS25 Fendt 1000
-- (vario1000.xml motorConfiguration 7, price 38900; his 1050 Vario is 33000).
-- The game charges an engine option's full price, so this is also what turning
-- an owned 1050 into the Mole costs in his mod. The same for both Moles: there is
-- no FS22 price to read. Charged INSTEAD of the Engine power price, never on top.
SoMole.PRICE = 38900

-- The shop rows a Mole replaces, not drawn while one is chosen.
SoMole.REPLACED_ROWS = { dtPower = true, dtSpeed = true, dtChassis = true }


-- Lean: the side push sits this far below the balance point, as on Sport and
-- Race. On a Fendt 1000 that is about the 0.65 Beretta_HD's FS22 Mole uses; Beretta_HD's FS25 Mole
-- kept the stock push point and leans INTO turns (measured 2026-12-19).
SoMole.PUSH_BELOW = 0.13
-- Steering at speed, as quick as on Race (Beretta_HD's Moles keep the stock steering).
SoMole.STEER_QUICK = 2.0


-- Is a Mole chosen in these shop / workshop options? Works from the store item
-- and the options alone, so the server can ask too (it has no shop screen).
function SoMole.isChosen(storeItem, configurations)
    local items = storeItem ~= nil and storeItem.configurations ~= nil and storeItem.configurations[SoMole.NAME] or nil
    if items == nil then
        return false
    end
    local id = configurations ~= nil and configurations[SoMole.NAME] or nil
    local item = id ~= nil and items[id] or nil   -- nothing chosen yet: Off, the default
    return item ~= nil and item.soMolePreset ~= nil
end


-- Paid mode: what the preset chosen in these options costs (0 = Off).
function SoMole.priceOf(storeItem, configurations)
    if not SoMole.isChosen(storeItem, configurations) then
        return 0
    end
    local item = storeItem.configurations[SoMole.NAME][configurations[SoMole.NAME]]
    local preset = SoMole.PRESETS[item.soMolePreset]
    return preset ~= nil and preset.price or SoMole.PRICE
end


-- The preset chosen on this vehicle, or nil (Off / no row).
function SoMole.getPreset(vehicle)
    local configId = vehicle.configurations ~= nil and vehicle.configurations[SoMole.NAME] or nil
    if configId == nil or DriveTuneConfig == nil then
        return nil
    end
    local item = DriveTuneConfig.getConfigItem(vehicle.configFileName, SoMole.NAME, configId)
    local key = item ~= nil and item.soMolePreset or nil
    return key ~= nil and SoMole.PRESETS[key] or nil
end


-- True while a Mole is chosen AND engine tuning is On in the settings.
function SoMole.isActive(vehicle)
    return SoMole.getPreset(vehicle) ~= nil and (SoSettings == nil or SoSettings.isEngineOn())
end


-- Front and rear axle positions along the main body: SoWeight.axleSpan
-- (moved to SoWeight.lua in 0.9.15.0 so the shared build has it too).
local function axleSpan(vehicle)
    return SoWeight.axleSpan(vehicle)
end


-- The chassis table DriveTune's applyChassis takes, worked out for this
-- vehicle (base = DriveTune's captured stock values). Also returns what was
-- decided, for the log.
function SoMole.chassisFor(vehicle, base, preset)
    local info = {}

    -- ---- weight: the main body ----
    local stock = base.components ~= nil and base.components[1] or nil
    local massFactor = preset.massFactor
    info.mode = SoMole.weightMode
    if stock ~= nil and stock.defaultMass ~= nil and stock.defaultMass > 0 then
        local others = 0   -- the other body parts (a pivoting front axle)
        for i, component in ipairs(vehicle.components or {}) do
            if i > 1 and component.defaultMass ~= nil then
                others = others + component.defaultMass
            end
        end
        if preset.ownWeightGain ~= nil then
            -- a share of the whole tractor; the main body carries all of it
            massFactor = 1 + preset.ownWeightGain * (stock.defaultMass + others) / stock.defaultMass
        end
        if SoMole.weightMode == "fixed" then
            -- the whole vehicle's own weight (all body parts) becomes the Mole's
            local targetMain = preset.fixedMassKg / 1000 - others
            massFactor = math.max(0.2, targetMain / stock.defaultMass)
        end
        info.massBefore = stock.defaultMass
        info.massAfter = stock.defaultMass * massFactor
    end

    -- ---- balance point: back by the Mole's shift, scaled to this wheelbase ----
    local comBack = preset.comBack
    local frontZ, rearZ = axleSpan(vehicle)
    if frontZ ~= nil then
        local wheelbase = frontZ - rearZ
        info.wheelbase = wheelbase
        local scale = 1
        if vehicle.configFileName ~= SoMole.FENDT1000_XML then
            scale = wheelbase / SoMole.FENDT1000_WHEELBASE
        end
        comBack = preset.comBack * scale
        -- on the Fendt 1000 itself Beretta_HD's shift is used exactly as he made it
        if stock ~= nil and stock.z ~= nil and vehicle.configFileName ~= SoMole.FENDT1000_XML then
            local limit = rearZ + wheelbase * SoMole.MIN_COM_AHEAD_OF_REAR
            local maxBack = math.max(0, stock.z - limit)
            if comBack > maxBack then
                comBack = maxBack
                info.comClamped = true
            end
        end
    end
    info.comBack = comBack
    -- 0.9.15.12: for the log; SoWeight.apply is what leaves the drop out
    local hangs = SoWeight ~= nil and SoWeight.hangsOnAxles ~= nil and vehicle.soMassStock ~= nil
        and SoWeight.hangsOnAxles(vehicle, vehicle.soMassStock)
    info.comDrop = hangs and 0 or preset.comDrop

    return {
        frontGrip = 1, rearGrip = 1,
        frontGripAbs = preset.frontGrip, rearGripAbs = preset.rearGrip,
        sideStiffness = 1, steerQuick = SoMole.STEER_QUICK,
        comDrop = preset.comDrop, comBack = comBack,
        pushBelow = SoMole.PUSH_BELOW,
        massFactor = massFactor,
        isPreset = true,
    }, info
end


-- How much to scale the Moles' CVT ratios on this tractor (1 on the Fendt
-- 1000), and the rear tyre radius it was worked out from.
function SoMole.ratioScale(vehicle, base)
    if vehicle.configFileName == SoMole.FENDT1000_XML then
        return 1, nil
    end
    local wheels = vehicle.spec_wheels ~= nil and vehicle.spec_wheels.wheels or nil
    local sum, count = 0, 0
    for i, stock in pairs(base.wheels or {}) do
        local physics = wheels ~= nil and wheels[i] ~= nil and wheels[i].physics or nil
        if stock.isRear and physics ~= nil and physics.radius ~= nil and physics.radius > 0 then
            sum = sum + physics.radius
            count = count + 1
        end
    end
    if count == 0 then
        return 1, nil
    end
    local radius = sum / count
    return radius / SoMole.FENDT1000_REAR_RADIUS, radius
end


-- -------------------------------------------------------------
-- Putting a preset on a vehicle, and taking it off
-- -------------------------------------------------------------

-- The preset's torque curve as { rpm, torque } points (torque x torqueScale).
local function presetPoints(preset)
    local points = {}
    for _, p in ipairs(preset.curve) do
        table.insert(points, { rpm = p[1] * preset.maxRpm, torque = p[2] * preset.torqueScale })
    end
    return points
end


-- Replaces the engine with the preset's: its torque curve x torqueScale, its
-- rpm range, flywheel and damping - built the way the game builds an engine
-- from XML (Motorized.lua:1533-1566, VehicleMotor.lua:233-279). Returns the
-- curve points, peak kW and the rpm of peak power.
local function transplantEngine(motor, base, preset)
    local curve = AnimCurve.new(linearInterpolator1)
    local points = presetPoints(preset)
    for _, p in ipairs(points) do
        curve:addKeyframe({ p.torque, time = p.rpm })
    end
    motor.torqueCurve = curve
    motor.minRpm = preset.minRpm
    motor.maxRpm = preset.maxRpm

    local peakTorque = 0
    for _, p in ipairs(points) do
        peakTorque = math.max(peakTorque, p.torque)
    end
    local kw, powerRpm = DriveTuneMath.peakPower(points)
    motor.peakMotorTorque = peakTorque
    motor.peakMotorPower = kw
    motor.peakMotorPowerRotSpeed = powerRpm * math.pi / 30
    -- The clutch limit stays the tractor's own (the game's 5 for every vehicle,
    -- VehicleMotor.lua:77): Beretta_HD's Moles never raise it, so neither does the
    -- preset - otherwise it would pull harder than the Mole it copies. (Our
    -- Engine power row does raise it; see setPower.)
    motor.maxClutchTorque = base.clutchTorque
    -- the game's own default flywheel (peak torque / 600) - the Moles set none
    motor:setRotInertia(preset.rotInertia or peakTorque / 600)
    motor:setDampingRateScale(preset.dampingRateScale)
    return points, kw, powerRpm
end


-- Undoes transplantEngine's rpm range. The curve, flywheel and damping are put
-- back by setPower, which always works from the stock values.
local function restoreEngineRange(motor, base)
    motor.minRpm = base.minRpm
    motor.maxRpm = base.maxRpm
    motor.peakMotorPowerRotSpeed = base.powerRpm * math.pi / 30
end


-- For a preset without a cvt table (so not the Moles) that is no faster than the tractor already is:
-- the speeds stay the tractor's own. If the new engine revs lower than the old
-- one, the same gears would now be slower, so every ratio shrinks by the same
-- share and each gear keeps its road speed. setStockSpeed puts them back.
local function keepSpeedAtLowerRpm(motor, base, preset)
    if base.maxRpm <= preset.maxRpm then
        return
    end
    local scale = preset.maxRpm / base.maxRpm
    if base.forward.fastRatio ~= nil then
        motor.minForwardGearRatioOrigin = base.forward.fastRatio * scale
    end
    if base.reverse.fastRatio ~= nil then
        motor.minBackwardGearRatioOrigin = base.reverse.fastRatio * scale
    end
    for i, ratio in ipairs(base.forward.gears or {}) do
        motor.forwardGears[i].ratio = ratio * scale
    end
    for i, ratio in ipairs(base.reverse.gears or {}) do
        motor.backwardGears[i].ratio = ratio * scale
    end
end


-- Applies a whole preset. Returns the kW and the top-speed factor reached.
local function applyPreset(vehicle, spec, motor, base, preset, isLive)
    local points, kw, powerRpm = transplantEngine(motor, base, preset)

    local achieved = 1
    local gearing
    if base.forward.fastRatio ~= nil and preset.cvt ~= nil then
        -- CVT: Beretta_HD's own ratio bands and top speeds, scaled only for the rear tyre size
        local scale, radius = SoMole.ratioScale(vehicle, base)
        spec.presetRatioScale, spec.presetRearRadius = scale, radius
        motor.minForwardGearRatioOrigin = preset.cvt.minForward * scale
        motor.maxForwardGearRatioOrigin = preset.cvt.maxForward * scale
        if base.reverse.fastRatio ~= nil then
            motor.minBackwardGearRatioOrigin = preset.cvt.minBackward * scale
            motor.maxBackwardGearRatioOrigin = preset.cvt.maxBackward * scale
        end
        local forward = math.min(preset.topSpeedKmh / 3.6, DriveTuneMath.MAX_SPEED_MS)
        local backward = math.min(preset.reverseKmh / 3.6, DriveTuneMath.MAX_SPEED_MS)
        motor.maxForwardSpeedOrigin = forward
        motor.maxBackwardSpeedOrigin = backward
        DriveTune.tools.useNewGearing(motor)
        achieved = forward / base.forward.speed
        -- cruise control follows, the way setTopSpeed does it
        DriveTune.tools.setCruiseLimits(vehicle, DriveTune.tools.cruiseLimit(forward * 3.6), DriveTune.tools.cruiseLimit(backward * 3.6), isLive)
        gearing = string.format("CVT Beretta_HD's ratios x%.2f%s, reverse %d km/h", scale,
            radius ~= nil and string.format(" (rear tyre %.2f m)", radius) or " (Fendt 1000)", math.floor(backward * 3.6 + 0.5))
    else
        -- Gearbox (or no preset gearing): our gearing maths with the stock
        -- values and the NEW engine's rpm range - an approximation of Beretta_HD's.
        local presetBase = {}
        for key, value in pairs(base) do
            presetBase[key] = value
        end
        presetBase.minRpm, presetBase.maxRpm = preset.minRpm, preset.maxRpm
        presetBase.torqueRpm = DriveTuneMath.maxTorqueRpm(points)
        presetBase.powerRpm = powerRpm
        local speedFactor = (preset.topSpeedKmh / 3.6) / base.forward.speed
        if speedFactor > 1.0001 then
            achieved = DriveTune.tools.setTopSpeed(vehicle, motor, presetBase, speedFactor, isLive)
        end
        if achieved <= 1.0001 then
            if preset.cvt == nil then
                achieved = 1
                keepSpeedAtLowerRpm(motor, base, preset)
            end
            DriveTune.tools.useNewGearing(motor)
        end
        gearing = "gearbox: our gearing maths for the new rpm range (approximate)"
    end
    spec.presetGearing = gearing
    -- brakes as Beretta_HD set them (nothing else has touched them by now)
    motor.brakeForce = base.brakeForce * preset.brakeFactor

    local chassis, info = SoMole.chassisFor(vehicle, base, preset)
    spec.presetChassis = chassis
    spec.presetInfo = info
    DriveTune.tools.applyChassis(vehicle, base, chassis)
    return kw, achieved
end


-- One log line per preset vehicle: everything the test needs to check.
local function logPreset(vehicle, spec, preset, kw, achieved)
    local base = spec.base
    local info = spec.presetInfo or {}
    local grips = {}
    for i, stock in pairs(base.wheels or {}) do
        local physics = vehicle.spec_wheels.wheels[i].physics
        table.insert(grips, string.format("%d %s %.2f->%.2f", i, stock.isRear and "R" or "F", stock.frictionScale, physics.frictionScale))
    end
    local motor = vehicle.spec_motorized ~= nil and vehicle.spec_motorized.motor or nil
    print(string.format("%s %s: Mole preset %s (our Engine power / Top speed / Chassis rows ignored) | engine %d hp (stock %d), rpm %d-%d, clutch limit %.1f (kept, as Beretta_HD's) | top speed %d km/h (stock %d, x%.2f), %s | brakes x%.2f | weight %s main body %.2f -> %.2f t | balance point %.2f m down, %.2f m back%s (wheelbase %s) | grip %s | steering x%.1f, traction control on LAlt+T, no party trick",
        DriveTuneConfig.TAG, tostring(vehicle.configFileName), preset.text,
        math.floor(DriveTuneMath.kwToHp(kw) + 0.5), math.floor(DriveTuneMath.kwToHp(base.peakMotorPower) + 0.5),
        motor ~= nil and math.floor(motor.minRpm) or 0, motor ~= nil and math.floor(motor.maxRpm) or 0,
        motor ~= nil and motor.maxClutchTorque or 0,
        math.floor(base.forward.speed * achieved * 3.6 + 0.5), math.floor(base.forward.speed * 3.6 + 0.5), achieved,
        tostring(spec.presetGearing),
        preset.brakeFactor, tostring(info.mode), info.massBefore or 0, info.massAfter or 0,
        info.comDrop or preset.comDrop, info.comBack or 0, info.comClamped and " (held ahead of the rear axle)" or "",
        info.wheelbase ~= nil and string.format("%.2f m", info.wheelbase) or "?",
        table.concat(grips, ", "), SoMole.STEER_QUICK))
    local ok, leanText = pcall(DriveTune.leanText, vehicle)
    if not ok or leanText ~= nil then
        print(string.format("%s %s: %s", DriveTuneConfig.TAG, tostring(vehicle:getName()), tostring(leanText)))
    end
end


-- Takes a preset off a vehicle while playing (Engine tuning switched Off):
-- engine, gears, speeds, brakes, grip and weight back to stock.
local function removePreset(vehicle, spec, motor, base)
    spec.presetChassis = nil
    spec.presetInfo = nil
    if motor ~= nil then
        restoreEngineRange(motor, base)
        DriveTune.tools.setPower(motor, base, 1)
        DriveTune.tools.setStockSpeed(vehicle, motor, base)
    end
    DriveTune.tools.applyChassis(vehicle, base, DriveTune.CHASSIS.stock)
    spec.powerFactor, spec.speedFactor, spec.pushFactor = 1, 1, 1
    spec.chassisLevel = "stock"
end


-- Called by DriveTune's applyTuneParts for every vehicle with an engine, before
-- it does anything itself. True = a Mole is on and everything is done; false =
-- carry on with the normal rows.
function SoMole.applyTune(vehicle, spec, motor, isOn, isLive)
    local base = spec.base
    local isShopPreview = vehicle.propertyState == VehiclePropertyState.SHOP_CONFIG
    local preset = isOn and SoMole.getPreset(vehicle) or nil
    if preset == nil then
        if spec.presetChassis ~= nil and not isShopPreview then
            removePreset(vehicle, spec, motor, base)
        end
        return false
    end

    spec.chassisLevel = "preset"
    spec.pushFactor = 1             -- the preset sets its own brakes
    if isShopPreview or motor == nil then
        -- The shop's preview only REPORTS figures (DriveTuneShop.lua reads
        -- powerFactor / speedFactor for the info panel): the preset's.
        local kw = DriveTuneMath.peakPower(presetPoints(preset))
        spec.powerFactor = base.peakMotorPower > 0 and kw / base.peakMotorPower or 1
        spec.speedFactor = base.forward.speed > 0
            and math.min(preset.topSpeedKmh / 3.6, DriveTuneMath.MAX_SPEED_MS) / base.forward.speed or 1
        if preset.cvt == nil then
            spec.speedFactor = math.max(1, spec.speedFactor)   -- never slower than stock (keepSpeedAtLowerRpm)
        end
        return true
    end

    local kw, achieved = applyPreset(vehicle, spec, motor, base, preset, isLive)
    spec.powerFactor = base.peakMotorPower > 0 and kw / base.peakMotorPower or 1
    spec.speedFactor = achieved
    logPreset(vehicle, spec, preset, kw, achieved)
    if isLive then
        DriveTune.tools.refreshGear(motor)
        DriveTune.tools.sendToGame(vehicle)
    end
    return true
end


-- soMoleWeight: re-works the preset chassis with the new weight mode. True if
-- this vehicle has a preset on.
local function reapplyWeight(vehicle)
    local spec = DriveTune.getSpec(vehicle)
    local preset = SoMole.getPreset(vehicle)
    if spec == nil or spec.base == nil or spec.presetChassis == nil or preset == nil then
        return false
    end
    local chassis, info = SoMole.chassisFor(vehicle, spec.base, preset)
    spec.presetChassis = chassis
    spec.presetInfo = info
    DriveTune.tools.applyChassis(vehicle, spec.base, chassis)
    print(string.format("%s %s: Mole weight %s, main body %.2f -> %.2f t", DriveTuneConfig.TAG,
        tostring(vehicle.configFileName), tostring(info.mode), info.massBefore or 0, info.massAfter or 0))
    return true
end


-- -------------------------------------------------------------
-- Console: soMoleWeight relative|fixed  (switches live, no reload)
-- -------------------------------------------------------------
function SoMole:consoleWeight(mode)
    if g_server == nil then
        return SoMole.TAG .. " soMoleWeight: only on the server / host"
    end
    mode = mode ~= nil and string.lower(mode) or nil
    if mode ~= "relative" and mode ~= "fixed" then
        return string.format("%s soMoleWeight relative|fixed  (now: %s)", SoMole.TAG, SoMole.weightMode)
    end
    SoMole.weightMode = mode
    local count = 0
    local vehicles = g_currentMission ~= nil and g_currentMission.vehicleSystem ~= nil and g_currentMission.vehicleSystem.vehicles or {}
    for _, vehicle in ipairs(vehicles) do
        if reapplyWeight(vehicle) then
            count = count + 1
        end
    end
    return string.format("%s Mole weight now %s (%d vehicle(s) updated)", SoMole.TAG, mode, count)
end
addConsoleCommand("soMoleWeight", "Store Options: Mole preset weight - relative (x1.6 of the tractor) or fixed (the Mole's own)", "consoleWeight", SoMole)


-- -------------------------------------------------------------
-- The option class (the row)
-- -------------------------------------------------------------
-- Savegame: <configuration name="soMole" id="fs25" isActive="true"/>
SoMoleConfigItem = {}
local SoMoleConfigItem_mt = Class(SoMoleConfigItem, VehicleConfigurationItem)

function SoMoleConfigItem.new(configName, customMt)
    return SoMoleConfigItem:superClass().new(configName, customMt or SoMoleConfigItem_mt)
end


local function xmlHasMotor(xmlFile)
    return xmlFile:hasProperty("vehicle.motorized.motorConfigurations.motorConfiguration(0)")
        or xmlFile:hasProperty("vehicle.motorized.motor")
        or xmlFile:hasProperty("vehicle.motor")
end


-- Beretta_HD's own Mole: by its mod name (FS25_Fendt_Mole), or by "Mole" as a word in the
-- vehicle's name in case the mod is ever renamed.
local function isRealMole(storeItem, customEnvironment)
    if customEnvironment ~= nil and string.find(string.lower(customEnvironment), "fendt_?mole") ~= nil then
        return true
    end
    local name = storeItem ~= nil and storeItem.name or nil
    return type(name) == "string" and string.find(" " .. string.lower(name) .. " ", "%Wmole%W") ~= nil
end


local function isOfferedOn(storeItem, categories)
    if SoMole.ALL_MOTOR_VEHICLES then
        return true
    end
    categories = categories or SoMole.TRACTOR_CATEGORIES
    for _, name in ipairs(storeItem ~= nil and storeItem.categoryNames or {}) do
        if categories[string.upper(name)] then
            return true
        end
    end
    return false
end


function SoMoleConfigItem.postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
    if #configurationItems > 0 or configName ~= SoMole.NAME then
        return
    end
    if not xmlHasMotor(xmlFile) or not isOfferedOn(storeItem) or isRealMole(storeItem, customEnvironment) then
        return
    end

    local options = { { saveId = "off", name = "Off", isDefault = true } }
    for _, key in ipairs(SoMole.ORDER) do
        if isOfferedOn(storeItem, SoMole.PRESETS[key].categories) then
            table.insert(options, { saveId = key, name = SoMole.PRESETS[key].text, preset = key })
        end
    end
    for i, option in ipairs(options) do
        local item = SoMoleConfigItem.new(configName)
        item.name = option.name
        item.price = 0   -- Paid mode prices it in SoPricing.lua (SoMole.PRICE), not here
        item.isDefault = option.isDefault == true
        item.isSelectable = true
        item.saveId = option.saveId
        item.overwrittenTitle = "Mole"
        item.configKey = string.format("%s.%sConfiguration(%d)", baseKey, configName, i - 1)
        item.soMolePreset = option.preset   -- nil = Off
        table.insert(configurationItems, item)
        item:setIndex(#configurationItems)
    end

    SoMoleConfigItem:superClass().postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
end


-- -------------------------------------------------------------
-- Registration (at script load, before the store reads any vehicle)
-- -------------------------------------------------------------
local function register()
    if g_vehicleConfigurationManager == nil or VehicleConfigurationItem == nil then
        return
    end
    if g_vehicleConfigurationManager:getConfigurationDescByName(SoMole.NAME) ~= nil then
        Logging.warning("%s another mod already uses the row name '%s'; the Mole row is disabled.", SoMole.TAG, SoMole.NAME)
        return
    end
    g_vehicleConfigurationManager:addConfigurationType(SoMole.NAME, "Mole", "storeOptions", SoMoleConfigItem)
    print(string.format("%s rows registered: %s (Mole: FS22 / FS25)", SoMole.TAG, SoMole.NAME))
end

register()
