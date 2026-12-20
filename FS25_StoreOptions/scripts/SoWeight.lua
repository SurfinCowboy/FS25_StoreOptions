-- =============================================================
-- SoWeight.lua  -  Ballast & weights (0.9.15.0, PLAN_WEIGHT.md)
-- =============================================================
-- Decided with Surfin 2026-12-12 (PLAN_WEIGHT.md section 1, D1-D9 + section 10):
--   * BALLAST row on tractors and other driven vehicles (every vehicle with an
--     engine, except ones with a cargo weight limit, components#maxMass, which
--     are load carriers: ballast would only eat their payload). Empty = Auto:
--     a quarter of the vehicle's own weight per doubling of engine power, at
--     most double its own weight; nothing while the engine is stock. Typed kg
--     ("3000"); "0" = no ballast; at most 2x its own weight since 0.9.15.6.
--     Always free.
--   * WEIGHT row on hang-on weights (store category "weights"): typed like
--     Working speed ("+500" adds, "2500" sets, empty = stock), stock up to 3x,
--     never lighter than stock. Paid mode: $1.25 per kg above stock (SoPricing).
--   * The ballast sits per tractor toward a real-world front/rear split by
--     drive type (section 2.3), the balance point keeps its height and side.
--   * Ballast adds on top of the chassis / party trick weight, never
--     multiplied by them (D7).
--   * Own On/Off in ESC > ModHub, "Ballast & weights", live (SoSettings).
--
-- THE ONE OWNER of the main body's weight and balance point. DriveTune's
-- applyChassis used to set them itself; now it hands its chassis table here,
-- and everything (chassis massFactor / comDrop / comBack, then the ballast) is
-- worked out from the stock values captured once, so nothing can stack.
--
-- How the game uses these (old gameSource, pre-1.24, line numbers ❓ for 1.26):
--   component.defaultMass (tonnes) + load -> component.mass in updateMass
--   (Vehicle.lua:2316-2356), which runs on the next update when isMassDirty is
--   set (:1588-1591); setMass (physics) is called on the server only (:2350).
--   The shop's weight figure calls updateMass + getTotalMass on the preview
--   vehicle (Vehicle.getSpecValueWeight :3344-3350), so it follows by itself.
--   Wheels' own mass is part of getTotalMass (Wheels:getComponentMass :1039).
-- =============================================================

SoWeight = {}
SoWeight.TAG = "[StoreOptions]"
SoWeight.NAME = "soWeight"   -- one row name; the store item decides Ballast or Weight

-- Auto ballast (D3): own weight x AUTO_SHARE per doubling of power, at most
-- own weight x LIMIT. Surfin: "we can try A but may need to change to B" (B = 0.5).
SoWeight.AUTO_SHARE = 0.25
SoWeight.LIMIT = 1.0
-- Typed ballast (D5) may go higher than Auto (0.9.15.6, Surfin 2026-12-18: the
-- Fendt 309 x16 at 1.0 still spun 80-110 % when pulling away). Auto follows
-- only if this helps (then AUTO_SHARE 0.5 and LIMIT 2.0).
SoWeight.TYPED_LIMIT = 2.0
SoWeight.HANGON_MAX_FACTOR = 3       -- hang-on weights: up to 3x their stock kg (D5)

-- Target front share of the whole weight, by drive type (2.3). Real-world
-- guide values, NOT tested in this game; W12 may change them.
SoWeight.TARGET_EQUAL_4WD = 0.55     -- front and rear driven, fronts >= 90% of the rears' size
SoWeight.TARGET_FRONT_ASSIST = 0.40  -- front and rear driven, smaller fronts (Fendt 1000)
SoWeight.TARGET_REAR_DRIVE = 0.30    -- rear wheels only
SoWeight.TARGET_FRONT_DRIVE = 0.70   -- front wheels only, and EVERY combine (Surfin 2026-12-14)
SoWeight.EQUAL_WHEEL_RATIO = 0.90
SoWeight.MIN_WHEELBASE = 0.5         -- m; shorter = no usable axles

-- Guard for vehicles that change their own weight while in use (2.4).
SoWeight.GUARD_INTERVAL = 1000       -- ms between checks
SoWeight.MASS_TOLERANCE = 0.001      -- t (1 kg)
SoWeight.COM_TOLERANCE = 0.01        -- m
SoWeight.GUARD_MAX_LOG = 10          -- log lines per vehicle, then quiet

-- Springs (2.6): measured after load.
SoWeight.SPRING_CHECK_DELAY = 5000   -- ms after load, so the wheels have settled
SoWeight.BOTTOMED_SHARE = 0.02       -- spring length left <= 2% of its travel = bottomed (❓ direction, W15)
-- 0.9.15.2 (Surfin 2026-12-14, "longer travel first"): each axle's spring travel
-- grows with that axle's extra load from the ballast, so it has room before the
-- bump stop. The spring's top point, strength and damping stay stock. Server
-- only (physics; players' PCs get absolute wheel positions, WheelPhysics :246-260).
-- The game's spring pushes about spring x (travel - length left) (Fendt 1000 XML:
-- 38 x 0.30 x 0.25 = 2.85 for restLoad 3.3; 63 x 0.25 x 0.20 = 3.15 for 3.7), so
-- extra travel below a kept top point also LIFTS the body. Modes (console
-- "soWeightInfo travel load|height|off", live, server):
--   "load"   (Surfin's pick) travel x axle load ratio: same % compressed as stock;
--            predicted to sit HIGHER than stock by (ratio - 1) x stock length left
--            (Fendt 1050 x15.46: about +12 cm on both axles).
--   "height" travel x (1 + (ratio - 1) x stock compression), stock compression
--            from the XML (1 - deltaYOriginal / travel): about stock height and
--            stock room before the bump stop.
--   "off"    stock travel.
SoWeight.TRAVEL_MODE = "load"
SoWeight.TRAVEL_MODES = { load = true, height = true, off = true }
-- 0.9.15.12: sprung axles. The game itself goes to x10 (Arion 550, attached
-- tools); the most we ever ask for is about x3 (double weight, all at one end).
SoWeight.AXLE_SPRING_MAX_FACTOR = 4.0
SoWeight.MIN_AXLE_LOAD = 0.1           -- t: less body weight than this on an axle = no factor
SoWeight.TRAVEL_MAX_FACTOR = 2.0     -- never more than double the stock travel

SoWeight.WEIGHTS_CATEGORY = "WEIGHTS"

-- Store items seen when the shop loaded (the summary line).
SoWeight.counts = { ballast = 0, weight = 0, cargoLimit = 0 }


-- -------------------------------------------------------------
-- Small helpers
-- -------------------------------------------------------------

-- 14050 -> "14,050" (log lines, so tests can read them the same on any PC).
local function kg(value)
    local n = math.floor((value or 0) + 0.5)
    local s = tostring(math.abs(n))
    local out = string.reverse(string.gsub(string.reverse(s), "(%d%d%d)", "%1,"))
    out = string.gsub(out, "^,", "")
    return (n < 0 and "-" or "") .. out
end
SoWeight.kgText = kg


local function percent(share)
    return string.format("%d%%", math.floor((share or 0) * 100 + 0.5))
end


-- The shop's own kg text ("2,000 kg", the player's number format).
local function shopKg(value)
    return string.format("%s kg", g_i18n:formatNumber(math.floor((value or 0) + 0.5), 0))
end


local function text(key, fallback)
    if g_i18n ~= nil and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback
end


function SoWeight.isModuleOn()
    return SoSettings == nil or SoSettings.isWeightOn == nil or SoSettings.isWeightOn()
end


local function driveTuneSpec(vehicle)
    if DriveTune == nil or DriveTune.getSpec == nil then
        return nil
    end
    return DriveTune.getSpec(vehicle)
end
SoWeight.driveTuneSpec = driveTuneSpec


-- -------------------------------------------------------------
-- The vehicle's shape: axles and drive type
-- -------------------------------------------------------------

-- Front and rear axle positions along the main body (+z = forward), or nil.
function SoWeight.axleSpan(vehicle)
    local wheels = vehicle.spec_wheels ~= nil and vehicle.spec_wheels.wheels or nil
    local mainNode = vehicle.components ~= nil and vehicle.components[1] ~= nil and vehicle.components[1].node or nil
    if wheels == nil or mainNode == nil then
        return nil
    end
    local frontZ, rearZ = -math.huge, math.huge
    for _, wheel in ipairs(wheels) do
        local refNode = wheel.driveNode or wheel.repr
        if refNode ~= nil then
            local _, _, z = localToLocal(refNode, mainNode, 0, 0, 0)
            frontZ = math.max(frontZ, z)
            rearZ = math.min(rearZ, z)
        end
    end
    if frontZ == -math.huge or frontZ - rearZ < SoWeight.MIN_WHEELBASE then
        return nil
    end
    return frontZ, rearZ
end


-- The wheels the engine drives, as a set of wheel numbers, read from the
-- vehicle's XML the same way Motorized:loadDifferentials does (Motorized.lua
-- :1055-1089). Not from spec_motorized.differentials: the game fills that on
-- the server only, and every PC must get the same split (multiplayer, W14).
-- self.differentialIndex is set by Wheels:onLoad (Wheels.lua:298) on every PC.
local DIFFERENTIAL_KEY = "vehicle.motorized.differentialConfigurations.differentialConfiguration"

function SoWeight.drivenWheels(vehicle)
    local xmlFile = vehicle.xmlFile
    if xmlFile == nil or vehicle.spec_motorized == nil or ConfigurationUtil == nil then
        return nil
    end
    local key = ConfigurationUtil.getXMLConfigurationKey(xmlFile, vehicle.differentialIndex, DIFFERENTIAL_KEY,
        "vehicle.motorized.differentials", "differentials")
    local set, count = {}, 0
    local i = 0
    while true do
        local differentialKey = string.format("%s.differentials.differential(%d)", key, i)
        if not xmlFile:hasProperty(differentialKey) then
            break
        end
        for j = 1, 2 do
            local index = xmlFile:getValue(differentialKey .. string.format("#wheelIndex%d", j))
            if index ~= nil and not set[index] then
                set[index] = true
                count = count + 1
            end
        end
        i = i + 1
    end
    return count > 0 and set or nil
end


-- Drive type and its target front share. Front or rear is judged against the
-- main body's balance point, like DriveTune's captureChassis.
function SoWeight.driveType(vehicle, mainNode, mainComZ)
    local driven = SoWeight.drivenWheels(vehicle)
    local wheels = vehicle.spec_wheels ~= nil and vehicle.spec_wheels.wheels or nil
    if driven == nil or wheels == nil then
        return "unknown (no differentials)", SoWeight.TARGET_FRONT_ASSIST
    end
    local front, rear = { count = 0, radius = 0 }, { count = 0, radius = 0 }
    for index in pairs(driven) do
        local wheel = wheels[index]
        local refNode = wheel ~= nil and (wheel.driveNode or wheel.repr) or nil
        if refNode ~= nil then
            local _, _, z = localToLocal(refNode, mainNode, 0, 0, 0)
            local side = z < mainComZ and rear or front
            side.count = side.count + 1
            side.radius = side.radius + (wheel.physics ~= nil and wheel.physics.radius or 0)
        end
    end
    -- 0.9.15.1 (Surfin 2026-12-14): every combine aims for 70% front, also with a
    -- powered rear axle or on tracks. Track rollers have a small radius (0.445 m
    -- on the CR11/AF11) and sit on both sides of the balance point, so the size
    -- test below called a tracked AF11 "front-assist" and put ballast at the back.
    -- spec_combine = the game's Combine specialization (combines and other
    -- self-propelled harvesters that use it).
    if vehicle.spec_combine ~= nil and front.count > 0 then
        return "combine", SoWeight.TARGET_FRONT_DRIVE
    end
    if front.count > 0 and rear.count > 0 then
        local frontRadius, rearRadius = front.radius / front.count, rear.radius / rear.count
        if rearRadius > 0 and frontRadius / rearRadius >= SoWeight.EQUAL_WHEEL_RATIO then
            return "4WD equal", SoWeight.TARGET_EQUAL_4WD
        end
        return "front-assist", SoWeight.TARGET_FRONT_ASSIST
    elseif rear.count > 0 then
        return "rear", SoWeight.TARGET_REAR_DRIVE
    elseif front.count > 0 then
        return "front", SoWeight.TARGET_FRONT_DRIVE
    end
    return "unknown (driven wheels not found)", SoWeight.TARGET_FRONT_ASSIST
end


-- -------------------------------------------------------------
-- Capture (once per vehicle, at onPostLoad)
-- -------------------------------------------------------------
-- vehicle.soMassStock = {
--   main  = { x, y, z, defaultMass }   the main body's stock balance point and weight (t);
--            DriveTune's base.components[1] IS this table (one stock, never two)
--   parts = { { mass, z } }            other body parts (z along the main body)
--   wheels = { { mass, z } }           wheels (Wheel:getMass, every PC)
--   frontZ, rearZ                      axle positions, or nil
--   ownT, comZ, frontShare             derived (SoWeight.derive)
--   driveName, target                  drive type (ballast vehicles)
-- }
-- Body parts' defaultMass already holds factory option weights (config onLoad
-- runs before the specializations, Vehicle.lua:837-876), so they count as stock.

-- Own weight and resting front share from the stock tables.
function SoWeight.derive(stock)
    local total = stock.main.defaultMass
    local moment = stock.main.defaultMass * stock.main.z
    for _, list in ipairs({ stock.parts, stock.wheels }) do
        for _, entry in ipairs(list) do
            total = total + entry.mass
            moment = moment + entry.mass * entry.z
        end
    end
    stock.ownT = total
    stock.comZ = total > 0 and moment / total or stock.main.z
    stock.frontShare = nil
    if stock.frontZ ~= nil then
        local share = (stock.comZ - stock.rearZ) / (stock.frontZ - stock.rearZ)
        stock.frontShare = math.max(0, math.min(1, share))
    end
end


function SoWeight.capture(vehicle)
    if vehicle.soMassStock ~= nil then
        return vehicle.soMassStock
    end
    -- Not only dynamic bodies: on a joined player's PC the game makes every
    -- dynamic body kinematic before reading it (Vehicle:loadComponentFromXML,
    -- Vehicle.lua:2475-2477), and those PCs must work out the same numbers.
    local components = vehicle.components
    local main = components ~= nil and components[1] or nil
    if main == nil or main.node == nil or main.isStatic or main.defaultMass == nil or main.defaultMass <= 0 then
        return nil
    end
    local mainNode = main.node
    local x, y, z = getCenterOfMass(mainNode)
    local stock = { main = { x = x, y = y, z = z, defaultMass = main.defaultMass }, parts = {}, wheels = {} }

    for i, component in ipairs(components) do
        if i > 1 and component.node ~= nil and not component.isStatic and component.defaultMass ~= nil then
            local cx, cy, cz = getCenterOfMass(component.node)
            local _, _, pz = localToLocal(component.node, mainNode, cx, cy, cz)
            table.insert(stock.parts, { mass = component.defaultMass, z = pz })
        end
    end
    local wheels = vehicle.spec_wheels ~= nil and vehicle.spec_wheels.wheels or {}
    for _, wheel in ipairs(wheels) do
        local refNode = wheel.driveNode or wheel.repr
        if refNode ~= nil and wheel.getMass ~= nil then
            local ok, mass = pcall(wheel.getMass, wheel)
            if ok and type(mass) == "number" then
                local _, _, wz = localToLocal(refNode, mainNode, 0, 0, 0)
                table.insert(stock.wheels, { mass = mass, z = wz })
            end
        end
    end
    stock.frontZ, stock.rearZ = SoWeight.axleSpan(vehicle)
    if vehicle.spec_motorized ~= nil then
        stock.driveName, stock.target = SoWeight.driveType(vehicle, mainNode, z)
    end
    SoWeight.derive(stock)
    vehicle.soMassStock = stock
    return stock
end


-- -------------------------------------------------------------
-- The row's value
-- -------------------------------------------------------------
-- configurationData[soWeight][id] = { mode = "auto" | "set" | "add", kg = number }
--   Ballast: nil / auto = Auto; set = typed kg (0 = none).
--   Weight:  nil / auto / add 0 = stock; add = +kg on stock; set = kg.

SoWeight.MODES = { "auto", "set", "add" }   -- travels as its number (2 bits); never reorder

function SoWeight.isDefault(data)
    return data == nil or data.mode == nil or data.mode == "auto"
        or (data.mode == "add" and math.abs(data.kg or 0) < 0.5)
end


function SoWeight.getData(configurations, configurationData)
    if configurations == nil or configurationData == nil then
        return nil
    end
    local configId = configurations[SoWeight.NAME]
    local data = configurationData[SoWeight.NAME]
    if configId == nil or data == nil or data[configId] == nil or data[configId].mode == nil then
        return nil
    end
    return data[configId]
end


-- The row's option of a vehicle's store item (Ballast or Weight), or nil.
function SoWeight.getItem(vehicle)
    if vehicle == nil or SoValueConfig == nil then
        return nil
    end
    local item = SoValueConfig.getConfigItem(vehicle.configFileName, SoWeight.NAME)
    return item ~= nil and item.soWeightKind ~= nil and item or nil
end


-- Auto or typed ballast in kg for this own weight (kg). Returns kg, source
-- ("auto" / "typed"), whether the limit cut it, and the Auto share wanted.
function SoWeight.ballastKg(ownKg, data, powerFactor)
    if data == nil or data.mode ~= "set" then
        if powerFactor == nil or powerFactor <= 1.0001 then
            return 0, "auto", false
        end
        local share = SoWeight.AUTO_SHARE * math.log(powerFactor) / math.log(2)
        return ownKg * math.min(share, SoWeight.LIMIT), "auto", share >= SoWeight.LIMIT - 0.0001
    end
    local limit = ownKg * SoWeight.TYPED_LIMIT
    local wanted = math.max(0, data.kg or 0)
    if wanted > limit + 0.5 then
        return limit, "typed", true
    end
    return wanted, "typed", false
end


-- Front / rear part of the ballast (2.3 step 4): light end first, then both
-- ends at the target split. Bf = clamp(T x (M + B) - M x f0, 0, B).
function SoWeight.split(ownKg, ballastKg, frontShare, target)
    if frontShare == nil or target == nil then
        return nil, nil
    end
    local front = target * (ownKg + ballastKg) - ownKg * frontShare
    front = math.max(0, math.min(ballastKg, front))
    return front, ballastKg - front
end


-- Axle loads in kg without and with the ballast: frontBefore, frontAfter,
-- rearBefore, rearAfter (nil when the ballast has no front / rear split).
function SoWeight.axleLoads(stock, info)
    local f0 = stock.frontShare
    if f0 == nil or info.frontKg == nil then
        return nil
    end
    local frontBefore, rearBefore = info.ownKg * f0, info.ownKg * (1 - f0)
    return frontBefore, frontBefore + info.frontKg, rearBefore, rearBefore + info.rearKg
end


-- One axle's load ratio: load with ballast / load without, at least 1.
function SoWeight.loadRatio(before, after)
    if before == nil or after == nil or before < 1 then
        return 1
    end
    return math.max(1, after / before)
end


-- "load" mode travel factor for one axle: its load ratio, up to the limit.
function SoWeight.travelFactor(before, after)
    return math.min(SoWeight.TRAVEL_MAX_FACTOR, SoWeight.loadRatio(before, after))
end


-- Front ("F") or rear ("R") half of the vehicle for a wheel: ahead of or behind
-- the middle between the front and rear axles (the axles the ballast sits on);
-- without usable axles, the main body's balance point.
function SoWeight.wheelSide(vehicle, wheel, stock)
    local mainNode = vehicle.components ~= nil and vehicle.components[1] ~= nil and vehicle.components[1].node or nil
    local refNode = wheel.driveNode or wheel.repr
    if refNode == nil or mainNode == nil or stock == nil then
        return "?"
    end
    local _, _, z = localToLocal(refNode, mainNode, 0, 0, 0)
    local middle = stock.frontZ ~= nil and (stock.frontZ + stock.rearZ) / 2 or stock.main.z
    return z < middle and "R" or "F"
end


-- Sets each wheel's spring travel: stock x its factor (2.6, 0.9.15.2).
-- WheelPhysics.suspTravel is read only when the game builds the wheel's spring
-- (createWheelShape in WheelPhysics:updateBase :413-438, server only), and
-- isPositionDirty makes it rebuild on the next update (postUpdate :699-701).
-- The spring's top point (deltaY) is kept, so the extra travel is below it.
-- Stock travel is remembered the first time and put back at factor 1.
function SoWeight.applyTravel(vehicle, stock, info)
    info.travelFront, info.travelRear = 1, 1
    if not vehicle.isServer or vehicle.propertyState == VehiclePropertyState.SHOP_CONFIG then
        return
    end
    local wheels = vehicle.spec_wheels ~= nil and vehicle.spec_wheels.wheels or nil
    if wheels == nil then
        return
    end
    local mode = SoWeight.TRAVEL_MODE
    info.travelMode = mode
    local ratioFront, ratioRear = 1, 1
    if mode ~= "off" and info.kind == "ballast" and info.addKg >= 0.5 then
        local frontBefore, frontAfter, rearBefore, rearAfter = SoWeight.axleLoads(stock, info)
        ratioFront = SoWeight.loadRatio(frontBefore, frontAfter)
        ratioRear = SoWeight.loadRatio(rearBefore, rearAfter)
    end
    for _, wheel in ipairs(wheels) do
        local physics = wheel.physics
        if physics ~= nil and type(physics.suspTravel) == "number" and physics.suspTravel > 0 then
            local isFront = SoWeight.wheelSide(vehicle, wheel, stock) == "F"
            local ratio = isFront and ratioFront or ratioRear
            local factor = ratio
            if mode == "height" and ratio > 1 then
                local stockTravel = physics.soStockTravel or physics.suspTravel
                local compression = 1 - (physics.deltaYOriginal or stockTravel) / stockTravel
                compression = math.max(0, math.min(1, compression))
                factor = 1 + (ratio - 1) * compression
            end
            factor = math.min(SoWeight.TRAVEL_MAX_FACTOR, factor)
            if isFront then
                info.travelFront = math.max(info.travelFront, factor)
            else
                info.travelRear = math.max(info.travelRear, factor)
            end
            if physics.soStockTravel == nil and factor ~= 1 then
                physics.soStockTravel = physics.suspTravel
            end
            if physics.soStockTravel ~= nil then
                local travel = physics.soStockTravel * factor
                if math.abs(physics.suspTravel - travel) > 1e-6 then
                    physics.suspTravel = travel
                    physics.isPositionDirty = true
                end
            end
        end
    end
end


-- -------------------------------------------------------------
-- Sprung axles (0.9.15.12): axles that are a body part of their own
-- -------------------------------------------------------------
-- On many tractors an axle is its own body part, and the main body rests on it
-- through a spring in the joint between them (component joint transLimitSpring,
-- the middle number = up and down). Extra weight on the main body pressed that
-- spring in, and the JCB Fastrac 8330 with a Mole sank into its rear tyres
-- (Surfin 2026-12-19). The game has the same problem with its own factory weights
-- and makes the spring stronger for them (Magnum: x1.6 to x2.2,
-- dependentComponentJoint), so we do it too: spring x the body weight resting
-- on that axle now / stock.

-- The joint's data only exists on the server (Vehicle:loadComponentJointFromXML,
-- Vehicle.lua:2566); on a joined player's PC this list is empty.
-- { desc = jointDesc, isFront, pivotY, canTilt, part, side } per axle joint
local function axleJoints(vehicle, stock)
    if vehicle.soAxleJoints ~= nil then
        return vehicle.soAxleJoints
    end
    local list = {}
    if not vehicle.isServer or vehicle.components == nil or vehicle.spec_wheels == nil then
        return list
    end
    local middle = stock.frontZ ~= nil and (stock.frontZ + stock.rearZ) / 2 or stock.main.z
    for _, desc in ipairs(vehicle.componentJoints or {}) do
        local indices, poses = desc.componentIndices, desc.jointLocalPoses
        local side = indices ~= nil and (indices[1] == 1 and 1 or indices[2] == 1 and 2) or nil
        if side ~= nil and poses ~= nil and poses[side] ~= nil then
            local part = vehicle.components[indices[3 - side]]
            local hasWheel = false
            for _, wheel in ipairs(vehicle.spec_wheels.wheels or {}) do
                hasWheel = hasWheel or (part ~= nil and wheel.node == part.node)
            end
            if hasWheel then
                local trans = poses[side].trans
                table.insert(list, {
                    desc = desc, part = part, side = side,
                    isFront = trans[3] >= middle, pivotY = trans[2],
                    canTilt = desc.rotLimit ~= nil and (desc.rotLimit[3] or 0) > 0.001,
                })
            end
        end
    end
    vehicle.soAxleJoints = list
    return list
end


-- True when the main body has no wheels of its own and every axle it rests on
-- can tilt sideways (JCB Fastrac iCON). Such a body hangs between the axles'
-- pivots; lowering its balance point makes it swing INTO the turn (measured
-- 2026-12-19: Race 3.4 degrees in, Stock 0.4 out), so it is not lowered.
function SoWeight.hangsOnAxles(vehicle, stock)
    local joints = axleJoints(vehicle, stock)
    if #joints == 0 then
        return false
    end
    local tilting = {}
    for _, joint in ipairs(joints) do
        if not joint.canTilt then
            return false
        end
        tilting[joint.part.node] = true
    end
    for _, wheel in ipairs(vehicle.spec_wheels.wheels or {}) do
        if not tilting[wheel.node] then
            return false
        end
    end
    return true
end


-- The main body's weight resting on the front and rear axle, in t.
local function bodyLoads(stock, mass, z)
    local front = mass * (z - stock.rearZ) / (stock.frontZ - stock.rearZ)
    return front, mass - front
end


-- A height on an axle part (y in that part's own frame) as a height on the main
-- body, with the body sunk onto the axle's spring as far as at rest. Worked out
-- from the joint's fixed data, not from where the parts are right now, so it
-- gives the same answer at load and while driving. nil when not an axle part.
function SoWeight.axleHeightOnBody(vehicle, stock, node, y)
    for _, joint in ipairs(axleJoints(vehicle, stock)) do
        local other = joint.desc.jointLocalPoses[3 - joint.side]
        if joint.part.node == node and other ~= nil then
            local sunk = 0
            local spring = joint.stockSpring or (joint.desc.transLimitSpring ~= nil and joint.desc.transLimitSpring[2]) or 0
            if spring > 0 and stock.frontZ ~= nil then
                -- stock load on the stock spring: applyAxleSprings keeps the rest the same
                local front, rear = bodyLoads(stock, stock.main.defaultMass, stock.main.z)
                sunk = math.max(0, joint.isFront and front or rear) * 9.81 / spring
            end
            return joint.pivotY + (y - other.trans[2]) + sunk
        end
    end
    return nil
end


-- Spring factor for each axle joint, from the main body's weight and balance
-- point now against stock. Never weaker than stock. Always set from the
-- remembered stock values, so factor 1 is exactly the maker's spring.
function SoWeight.applyAxleSprings(vehicle, stock, info, mass, z)
    info.springFront, info.springRear = nil, nil
    if not vehicle.isServer or vehicle.propertyState == VehiclePropertyState.SHOP_CONFIG or stock.frontZ == nil then
        return
    end
    local frontBefore, rearBefore = bodyLoads(stock, stock.main.defaultMass, stock.main.z)
    local frontNow, rearNow = bodyLoads(stock, mass, z)
    for _, joint in ipairs(axleJoints(vehicle, stock)) do
        local desc = joint.desc
        local spring, damping = desc.transLimitSpring, desc.transLimitDamping
        if spring ~= nil and damping ~= nil and (spring[2] or 0) > 0 then
            local before, now = rearBefore, rearNow
            if joint.isFront then
                before, now = frontBefore, frontNow
            end
            local factor = 1
            if before > SoWeight.MIN_AXLE_LOAD then
                factor = math.max(1, math.min(SoWeight.AXLE_SPRING_MAX_FACTOR, now / before))
            end
            if joint.isFront then
                info.springFront = factor
            else
                info.springRear = factor
            end
            if joint.stockSpring == nil and factor ~= 1 then
                joint.stockSpring, joint.stockDamping = spring[2], damping[2]
            end
            if joint.stockSpring ~= nil then
                local newSpring = joint.stockSpring * factor
                if math.abs(spring[2] - newSpring) > 1e-4 then
                    -- kept in the joint's own table: the game builds the joint from
                    -- it every time the vehicle enters physics (createComponentJoint)
                    -- and multiplies it for attached tools (AttacherJointsCompControl)
                    spring[2] = newSpring
                    damping[2] = joint.stockDamping * factor
                    SoWeight.sendAxleSpring(vehicle, desc)
                end
            end
        end
    end
end


-- Sends a joint's spring to physics at once, when the joint exists there.
function SoWeight.sendAxleSpring(vehicle, desc)
    if not vehicle.isAddedToPhysics or desc.jointIndex == nil or desc.jointIndex == 0 then
        return
    end
    -- the game's own factor for an attached tool or a factory weight, if any
    local springFactor, dampingFactor = 1, 1
    local spec = vehicle.spec_attacherJointsCompControl
    if spec ~= nil and spec.dependentComponentJointData ~= nil and desc.jointNode ~= nil then
        local data = spec.dependentComponentJointData["dependentComponentJoint_" .. getName(desc.jointNode)]
        if data ~= nil then
            springFactor, dampingFactor = data.curTransSpringFactor or 1, data.curTransDampingFactor or 1
        end
    end
    setJointTranslationLimitSpring(desc.jointIndex, 1, desc.transLimitSpring[2] * springFactor, desc.transLimitDamping[2] * dampingFactor)
end


-- For the log: each sprung or tilting axle's spring factor, how far the body
-- has sunk onto it now, and its pivot against the body's balance point.
function SoWeight.axleText(vehicle)
    local stock = vehicle.soMassStock
    local main = vehicle.components ~= nil and vehicle.components[1] or nil
    if not vehicle.isServer or stock == nil or main == nil then
        return nil
    end
    local parts = {}
    local _, comY, _ = getCenterOfMass(main.node)
    for _, joint in ipairs(axleJoints(vehicle, stock)) do
        local desc = joint.desc
        local spring = desc.transLimitSpring ~= nil and desc.transLimitSpring[2] or 0
        if spring > 0 or joint.canTilt then
            local other = desc.jointLocalPoses[3 - joint.side]
            local sunk = 0
            if other ~= nil then
                local _, y, _ = localToLocal(joint.part.node, main.node, other.trans[1], other.trans[2], other.trans[3])
                sunk = y - joint.pivotY
            end
            table.insert(parts, string.format("%s spring x%.2f, body sunk %.1f cm, pivot %.0f cm %s the balance point%s",
                joint.isFront and "front" or "rear", joint.stockSpring ~= nil and spring / joint.stockSpring or 1, sunk * 100,
                math.abs(joint.pivotY + sunk - comY) * 100, joint.pivotY + sunk >= comY and "above" or "below", joint.canTilt and ", tilts" or ""))
        end
    end
    if #parts == 0 then
        return nil
    end
    return "axles on their own part: " .. table.concat(parts, "; ")
        .. (SoWeight.hangsOnAxles(vehicle, stock) and "; body hangs on its axles, not lowered" or "")
end


-- A hang-on weight's kg for a choice: stock up to 3x, never lighter.
-- Returns kg and "raised" / "capped" / nil.
function SoWeight.weightTargetKg(stockKg, data)
    if stockKg == nil or SoWeight.isDefault(data) then
        return stockKg, nil
    end
    local wanted = data.mode == "set" and (data.kg or 0) or (stockKg + (data.kg or 0))
    local top = stockKg * SoWeight.HANGON_MAX_FACTOR
    if wanted < stockKg - 0.5 then
        return stockKg, "raised"
    elseif wanted > top + 0.5 then
        return top, "capped"
    end
    return wanted, nil
end


-- What was typed. Returns a data table or nil (could not read it).
--   Ballast: "" / "auto" -> Auto; "3000" / "+3000" / "3,000 kg" -> 3,000 kg; "0" -> none
--   Weight:  "" / "stock" -> stock; "+500" -> add; "2500" -> set; "-500" -> add (raised to stock later)
-- Commas and spaces are read as thousands separators (kg has no decimals here).
function SoWeight.parse(textValue, kind)
    local s = string.lower(tostring(textValue or ""))
    s = string.gsub(s, "[%s,']", "")
    s = string.gsub(s, "kg$", "")
    if s == "" or s == "auto" or s == "stock" then
        return kind == "weight" and { mode = "add", kg = 0 } or { mode = "auto", kg = 0 }
    end
    local sign, number = string.match(s, "^([%+%-]?)(%d+%.?%d*)$")
    local value = tonumber(number)
    if value == nil then
        return nil
    end
    if kind == "weight" then
        if sign == "+" then
            return { mode = "add", kg = value }
        elseif sign == "-" then
            return { mode = "add", kg = -value }
        end
        return { mode = "set", kg = value }
    end
    if sign == "-" then
        return nil
    end
    return { mode = "set", kg = value }
end


-- -------------------------------------------------------------
-- Deciding and applying
-- -------------------------------------------------------------

-- What this vehicle gets right now. Returns an info table for logs and rows:
--   kind ("ballast" / "weight" / nil), ownKg, addKg, source, note, capped,
--   frontKg, rearKg (ballast), clamp (weight), off (module Off).
function SoWeight.decide(vehicle, stock)
    local info = { ownKg = stock.ownT * 1000, addKg = 0 }
    local item = SoWeight.getItem(vehicle)
    if item == nil then
        return info
    end
    local data = SoWeight.getData(vehicle.configurations, vehicle.configurationData)
    local isOn = SoWeight.isModuleOn()
    info.kind = item.soWeightKind
    info.off = not isOn

    if item.soWeightKind == "ballast" then
        local spec = driveTuneSpec(vehicle)
        -- The factor actually applied (after the 8,000 hp cap; 1 while Engine
        -- tuning is Off, so Auto gives none then - Surfin 2026-12-12).
        local powerFactor = spec ~= nil and spec.powerFactor or 1
        -- A Mole brings its own weight: Auto adds nothing on top (0.9.15.10).
        local isMole = SoMole ~= nil and SoMole.isActive(vehicle)
        if isMole then
            powerFactor = 1
        end
        local amount, source, capped = SoWeight.ballastKg(info.ownKg, data, powerFactor)
        info.wantedKg, info.source, info.capped, info.powerFactor = amount, source, capped, powerFactor
        if source == "auto" then
            info.note = isMole and "the Mole has its own weight" or powerFactor > 1.0001 and string.format("power x%s", (string.gsub(string.format("%.2f", powerFactor), "%.?0+$", ""))) or "stock engine"
        else
            info.note = amount < 0.5 and "typed 0 = none" or nil
        end
        if isOn then
            info.addKg = amount
        end
        info.frontKg, info.rearKg = SoWeight.split(info.ownKg, info.addKg, stock.frontShare, stock.target)
    else
        local target, clamp = SoWeight.weightTargetKg(info.ownKg, data)
        info.wantedKg, info.clamp = target, clamp
        info.source = SoWeight.isDefault(data) and "stock" or "typed"
        if isOn then
            info.addKg = math.max(0, target - info.ownKg)
        end
    end
    return info
end


-- Sets the main body's weight and balance point. chassis = DriveTune's chassis
-- table (massFactor, comDrop, comBack) when the chassis changes, nil to keep the
-- last one. isLive = while playing (also mass sent to physics at once).
-- Returns the info table (SoWeight.decide) or nil when the vehicle has no stock.
function SoWeight.apply(vehicle, chassis, isLive)
    local stock = vehicle.soMassStock
    local main = vehicle.components ~= nil and vehicle.components[1] or nil
    if stock == nil or main == nil or main.node == nil then
        return nil
    end
    local state = vehicle.soWeightState
    if state == nil then
        state = {}
        vehicle.soWeightState = state
    end
    if chassis ~= nil then
        state.chassis = chassis
    end
    if isLive == nil then
        isLive = state.loaded == true
    end
    chassis = state.chassis
    local massFactor = chassis ~= nil and chassis.massFactor or 1
    local comDrop = chassis ~= nil and chassis.comDrop or 0
    local comBack = chassis ~= nil and chassis.comBack or 0
    if comDrop > 0 and SoWeight.hangsOnAxles(vehicle, stock) then
        comDrop = 0   -- 0.9.15.12: it would swing into the turn (JCB Fastrac)
    end

    local info = SoWeight.decide(vehicle, stock)
    local bodyT = stock.main.defaultMass * massFactor
    local x, y, z = stock.main.x, stock.main.y - comDrop, stock.main.z - comBack
    local mass = bodyT
    if info.addKg > 0.5 then
        local added = info.addKg / 1000
        if info.kind == "ballast" and info.frontKg ~= nil and stock.frontZ ~= nil then
            -- Weighted mean of the body and the two ballast parts, which sit at
            -- the axles at the body's own height and side: only z moves.
            z = (bodyT * z + info.frontKg / 1000 * stock.frontZ + info.rearKg / 1000 * stock.rearZ) / (bodyT + added)
        end
        mass = bodyT + added
    end

    local isStock = math.abs(mass - stock.main.defaultMass) < 1e-6 and math.abs(y - stock.main.y) < 1e-6
        and math.abs(z - stock.main.z) < 1e-6
    info.bodyKg = mass * 1000
    info.comZ = z
    state.info = info
    SoWeight.applyTravel(vehicle, stock, info)
    SoWeight.applyAxleSprings(vehicle, stock, info, mass, z)
    if isStock and state.written == nil then
        return info   -- nothing of ours on this vehicle: leave it untouched
    end

    -- The balance point only matters to physics, which runs on the server (a
    -- player's PC has kinematic bodies); the weight is set everywhere, so the
    -- HUD / shop figures match.
    if main.isDynamic then
        setCenterOfMass(main.node, x, y, z)
    end
    main.defaultMass = mass
    vehicle.isMassDirty = true
    local written = { mass = mass }
    if vehicle.isServer and main.isDynamic then
        -- read back: the physics stores it in its own precision (the guard compares with this)
        written.x, written.y, written.z = getCenterOfMass(main.node)
    end
    state.written = written
    if isLive then
        -- A parked vehicle may not update for a while; work the weight out now
        -- (the game's own shop figure does the same, Vehicle.getSpecValueWeight).
        if vehicle.updateMass ~= nil then
            pcall(vehicle.updateMass, vehicle)
        end
        -- (not the shop's preview: it isn't in the game's vehicle list)
        if vehicle.raiseActive ~= nil and vehicle.propertyState ~= VehiclePropertyState.SHOP_CONFIG then
            vehicle:raiseActive()
        end
    end
    return info
end


-- True when this vehicle has one of our two rows.
function SoWeight.hasRow(vehicle)
    return SoWeight.getItem(vehicle) ~= nil
end


-- Hang-on weights and other vehicles without DriveTune: capture + apply from
-- the storeOptions part (StoreOptions:onPostLoad).
function SoWeight.prepareWithoutEngine(vehicle)
    if SoWeight.getItem(vehicle) == nil then
        return
    end
    if SoWeight.capture(vehicle) == nil then
        return
    end
    SoWeight.apply(vehicle, nil, false)
    SoWeight.onLoaded(vehicle)
end


-- -------------------------------------------------------------
-- Log lines (PLAN_WEIGHT section 7: built exactly so the tests can grep them)
-- -------------------------------------------------------------

local function vehicleName(vehicle)
    if vehicle.getFullName ~= nil then
        local ok, name = pcall(vehicle.getFullName, vehicle)
        if ok and name ~= nil then
            return name
        end
    end
    return tostring(vehicle.configFileName)
end
SoWeight.vehicleName = vehicleName


-- The ballast line, e.g. own 14,050 kg, ballast 14,050 kg (auto, power x16, capped) -> front ...
function SoWeight.describe(vehicle)
    local stock, state = vehicle.soMassStock, vehicle.soWeightState
    local info = state ~= nil and state.info or nil
    if stock == nil or info == nil or info.kind == nil then
        return nil
    end
    if info.kind == "weight" then
        local line = string.format("hang-on weight %s kg -> %s kg (%s)", kg(info.ownKg), kg(info.ownKg + info.addKg), info.source)
        -- The row and the price read the store's XML; the vehicle its own loaded
        -- weight. They should match (W2 / W7; ❓ for weights made from a parent file).
        local item = SoWeight.getItem(vehicle)
        local shopStock = item ~= nil and SoWeight.stockKg(item, vehicle.configurations) or nil
        if shopStock ~= nil and math.abs(shopStock - info.ownKg) > 0.5 then
            line = line .. string.format(" - WARNING: the shop row's stock is %s kg (store XML), the vehicle's own %s kg", kg(shopStock), kg(info.ownKg))
        else
            line = line .. string.format(" [shop stock %s kg]", kg(shopStock or 0))
        end
        if info.off then
            line = line .. string.format(" - Ballast & weights is Off (choice kept: %s kg)", kg(info.wantedKg))
        elseif info.clamp == "raised" then
            line = line .. " - typed value below stock, raised to stock"
        elseif info.clamp == "capped" then
            line = line .. string.format(" - capped at %dx stock", SoWeight.HANGON_MAX_FACTOR)
        end
        return line
    end

    local how = { info.source }
    if info.note ~= nil then
        table.insert(how, info.note)
    end
    if info.capped then
        table.insert(how, "capped")
    end
    local line = string.format("own %s kg, ballast %s kg (%s)", kg(info.ownKg), kg(info.addKg), table.concat(how, ", "))
    if info.off then
        return line .. string.format(" - Ballast & weights is Off (choice kept: %s kg)", kg(info.wantedKg))
    end
    if info.addKg < 0.5 then
        return line
    end
    if info.frontKg == nil then
        return line .. string.format(" -> at the body's balance point (no usable axles); body %s kg", kg(SoWeight.totalKg(vehicle)))
    end
    local f0 = stock.frontShare
    local frontBefore, frontAfter, rearBefore, rearAfter = SoWeight.axleLoads(stock, info)
    local shareAfter = (frontAfter) / (info.ownKg + info.addKg)
    line = line .. string.format(" -> front %s / rear %s kg; drive %s, front share %s -> %s (target %s); axle loads front %s -> %s / rear %s -> %s kg; body %s kg; CoM z %.2f -> %.2f (height same)",
        kg(info.frontKg), kg(info.rearKg), tostring(stock.driveName), percent(f0), percent(shareAfter), percent(stock.target),
        kg(frontBefore), kg(frontAfter), kg(rearBefore), kg(rearAfter), kg(SoWeight.totalKg(vehicle)),
        stock.main.z, info.comZ or stock.main.z)
    if vehicle.isServer then
        if info.travelMode ~= nil and info.travelMode ~= "off" then
            line = line .. string.format("; spring travel (%s) front x%.2f / rear x%.2f", info.travelMode, info.travelFront or 1, info.travelRear or 1)
        else
            line = line .. "; spring travel stock (travel mode off)"
        end
    end
    return line
end


-- The whole vehicle's own weight now (all body parts + wheels, no load), kg.
function SoWeight.totalKg(vehicle)
    local stock = vehicle.soMassStock
    local total = 0
    for _, component in ipairs(vehicle.components or {}) do
        total = total + (component.defaultMass or 0)
    end
    for _, wheel in ipairs(stock ~= nil and stock.wheels or {}) do
        total = total + wheel.mass
    end
    return total * 1000
end


-- Each wheel's spring at rest: compression and raw numbers. The spring's
-- "length" is what is LEFT of its travel (it starts at deltaY = (1 -
-- initialCompression) x suspTravel, WheelPhysics.lua:100-104, 216), so 0 = fully
-- compressed. ❓ for 1.26 - the raw numbers are printed so W15 can check it.
-- Server only: players get a 7-bit rounded copy (WheelPhysics.lua:276).
function SoWeight.springsText(vehicle)
    if not vehicle.isServer then
        return "springs: not measured on a joined player's PC (the server has the real values)"
    end
    local wheels = vehicle.spec_wheels ~= nil and vehicle.spec_wheels.wheels or nil
    local stock = vehicle.soMassStock
    local mainNode = vehicle.components ~= nil and vehicle.components[1] ~= nil and vehicle.components[1].node or nil
    if wheels == nil or #wheels == 0 or mainNode == nil then
        return "springs: no wheels"
    end
    local parts, bottomed = {}, {}
    for i, wheel in ipairs(wheels) do
        local physics = wheel.physics
        if physics ~= nil and physics.netInfo ~= nil and physics.suspTravel ~= nil and physics.suspTravel > 0 then
            local left = physics.netInfo.suspensionLength or 0
            local side = SoWeight.wheelSide(vehicle, wheel, stock)
            local travelNote = ""
            if physics.soStockTravel ~= nil and math.abs(physics.suspTravel - physics.soStockTravel) > 1e-6 then
                travelNote = string.format(", travel x%.2f of stock %.3f", physics.suspTravel / physics.soStockTravel, physics.soStockTravel)
            end
            table.insert(parts, string.format("%d %s %d%% (%.3f of %.3f m left%s)", i, side,
                math.floor((1 - left / physics.suspTravel) * 100 + 0.5), left, physics.suspTravel, travelNote))
            if left <= physics.suspTravel * SoWeight.BOTTOMED_SHARE then
                table.insert(bottomed, tostring(i))
            end
        end
    end
    local verdict = #bottomed > 0 and ("BOTTOMED wheel(s) " .. table.concat(bottomed, ", ")) or "no wheel bottomed"
    return string.format("springs (compression): %s; %s", table.concat(parts, ", "), verdict)
end


-- Load line for real vehicles (not the shop's preview), once.
function SoWeight.onLoaded(vehicle)
    local state = vehicle.soWeightState
    if state == nil then
        return
    end
    state.loaded = true
    if vehicle.propertyState == VehiclePropertyState.SHOP_CONFIG then
        return
    end
    local line = SoWeight.describe(vehicle)
    if line == nil then
        return
    end
    local info = state.info
    -- (0.9.15.12: also without ballast when the body got heavier, as on a Mole)
    local isHeavier = info.addKg >= 0.5 or (state.written ~= nil and vehicle.soMassStock ~= nil
        and state.written.mass > vehicle.soMassStock.main.defaultMass + 0.0005)
    if info.kind == "ballast" and isHeavier and vehicle.isServer and vehicle.spec_wheels ~= nil then
        line = line .. string.format("; springs: measured in %d s (next line)", SoWeight.SPRING_CHECK_DELAY / 1000)
        state.springsIn = SoWeight.SPRING_CHECK_DELAY
    end
    print(string.format("%s weight: %s: %s", SoWeight.TAG, vehicleName(vehicle), line))
end


-- -------------------------------------------------------------
-- The guard and the timed checks (called every frame / tick)
-- -------------------------------------------------------------
-- DriveTune:onUpdate (engine vehicles, every PC) and StoreOptions:onUpdateTick
-- (hang-on weights) call this.
function SoWeight.tick(vehicle, dt)
    local state = vehicle.soWeightState
    if state == nil or not state.loaded then
        return
    end
    if state.springsIn ~= nil then
        -- 0.9.15.1: keep the vehicle in the game's update list until the
        -- reading is taken. A parked vehicle drops out of it a moment after
        -- load (NetworkNode:updateActiveObjectsTick removes every object each
        -- tick unless raiseActive is called again), which froze this timer
        -- in 0.9.15.0 and the springs line never printed.
        if vehicle.raiseActive ~= nil then
            vehicle:raiseActive()
        end
        state.springsIn = state.springsIn - dt
        if state.springsIn <= 0 then
            state.springsIn = nil
            print(string.format("%s weight: %s: %s [Ballast & weights %s, ballast %s kg, travel %s]", SoWeight.TAG, vehicleName(vehicle),
                SoWeight.springsText(vehicle), SoWeight.isModuleOn() and "ON" or "OFF", kg(state.info ~= nil and state.info.addKg or 0),
                SoWeight.TRAVEL_MODE))
            local axles = SoWeight.axleText(vehicle)
            if axles ~= nil then
                print(string.format("%s weight: %s: %s", SoWeight.TAG, vehicleName(vehicle), axles))
            end
        end
    end
    if SoWeight.brakeWatch ~= nil and SoWeight.brakeWatch.vehicle == vehicle then
        SoWeight.updateBrakeWatch(vehicle)
    end
    state.guardTimer = (state.guardTimer or 0) + dt
    if state.guardTimer < SoWeight.GUARD_INTERVAL or state.written == nil or state.guardStopped then
        return
    end
    state.guardTimer = 0
    SoWeight.guard(vehicle)
end


-- A vehicle (a mod's object change or animation) set its own main body weight
-- or balance point after we did: take that as its new stock body and put the
-- ballast back on top (PLAN_WEIGHT 2.4). The balance point is only compared on
-- the server, where it is the real physics value.
function SoWeight.guard(vehicle)
    local state, stock = vehicle.soWeightState, vehicle.soMassStock
    local main = vehicle.components ~= nil and vehicle.components[1] or nil
    if state == nil or stock == nil or main == nil or main.defaultMass == nil then
        return
    end
    local written = state.written
    local massChanged = math.abs(main.defaultMass - written.mass) > SoWeight.MASS_TOLERANCE
    local comChanged = false
    local x, y, z
    if vehicle.isServer and written.z ~= nil then
        x, y, z = getCenterOfMass(main.node)
        comChanged = math.abs(x - written.x) > SoWeight.COM_TOLERANCE or math.abs(y - written.y) > SoWeight.COM_TOLERANCE
            or math.abs(z - written.z) > SoWeight.COM_TOLERANCE
    end
    if not massChanged and not comChanged then
        return
    end
    local before, after = written.mass * 1000, main.defaultMass * 1000
    if massChanged then
        stock.main.defaultMass = main.defaultMass
    end
    if comChanged then
        stock.main.x, stock.main.y, stock.main.z = x, y, z
    end
    SoWeight.derive(stock)
    SoWeight.apply(vehicle, nil, true)
    state.guardLogs = (state.guardLogs or 0) + 1
    if state.guardLogs <= SoWeight.GUARD_MAX_LOG then
        print(string.format("%s weight: %s: body changed by the vehicle itself (%s -> %s kg%s), ballast re-applied%s",
            SoWeight.TAG, vehicleName(vehicle), kg(before), kg(after), comChanged and ", balance point moved" or "",
            state.guardLogs == SoWeight.GUARD_MAX_LOG and " (further changes on this vehicle are not logged)" or ""))
    end
end


-- -------------------------------------------------------------
-- Live switch (ESC > ModHub "Ballast & weights")
-- -------------------------------------------------------------
-- Every PC runs this on its own copy of the vehicles (same inputs, same
-- numbers); only the server's updateMass sends the weight to physics.
function SoWeight.reapplyAll()
    local count = 0
    local system = g_currentMission ~= nil and g_currentMission.vehicleSystem or nil
    for _, vehicle in ipairs(system ~= nil and system.vehicles or {}) do
        if vehicle.soMassStock ~= nil and not vehicle.isDeleted and vehicle.propertyState ~= VehiclePropertyState.SHOP_CONFIG
            and SoWeight.hasRow(vehicle) then
            local ok, info = pcall(SoWeight.apply, vehicle, nil, true)
            if ok and info ~= nil then
                count = count + 1
                -- 0.9.15.2: a fresh springs reading 5 s later (W15 Off / On
                -- before-after without the console)
                local state = vehicle.soWeightState
                if vehicle.isServer and info.kind == "ballast" and state ~= nil and state.written ~= nil
                    and vehicle.spec_wheels ~= nil then
                    state.springsIn = SoWeight.SPRING_CHECK_DELAY
                end
            end
        end
    end
    return count
end


-- -------------------------------------------------------------
-- Console: soWeightInfo  (and soWeightInfo brake, for W16)
-- -------------------------------------------------------------

local function currentVehicle()
    return g_localPlayer ~= nil and g_localPlayer.getCurrentVehicle ~= nil and g_localPlayer:getCurrentVehicle() or nil
end


local function infoLines(vehicle)
    local stock, state = vehicle.soMassStock, vehicle.soWeightState
    local sumDefault = 0
    for _, component in ipairs(vehicle.components or {}) do
        sumDefault = sumDefault + (component.defaultMass or 0)
    end
    local total = 0
    if vehicle.getTotalMass ~= nil then
        local ok, value = pcall(vehicle.getTotalMass, vehicle, true)
        total = ok and value or 0
    end
    local main = vehicle.components ~= nil and vehicle.components[1] or nil
    local comText = "?"
    if main ~= nil and main.node ~= nil and not main.isStatic then
        local x, y, z = getCenterOfMass(main.node)
        comText = string.format("x %.2f y %.2f z %.2f", x, y, z)
    end
    local info = state ~= nil and state.info or nil
    local px, py, pz = 0, 0, 0
    if vehicle.rootNode ~= nil then
        px, py, pz = getWorldTranslation(vehicle.rootNode)
    end
    print(string.format("  %s: body parts (defaultMass) %s kg, getTotalMass(true) %s kg, main CoM %s%s | ballast %s kg, source %s%s | position %.2f %.2f %.2f",
        vehicleName(vehicle), kg(sumDefault * 1000), kg(total * 1000), comText,
        stock ~= nil and string.format(" (stock z %.2f)", stock.main.z) or "",
        kg(info ~= nil and info.addKg or 0),
        info ~= nil and info.kind ~= nil and (info.off and "off" or tostring(info.source)) or "none (no row)",
        info ~= nil and info.kind == "weight" and string.format(" (hang-on weight, stock %s kg)", kg(info.ownKg)) or "",
        px, py, pz))
    if vehicle.spec_wheels ~= nil and #vehicle.spec_wheels.wheels > 0 then
        print("    " .. SoWeight.springsText(vehicle))
        local axles = SoWeight.axleText(vehicle)
        if axles ~= nil then
            print("    " .. axles)
        end
    end
end


function SoWeight:consoleInfo(arg, value)
    if arg ~= nil and string.lower(arg) == "travel" then
        local mode = value ~= nil and string.lower(value) or nil
        if mode == nil or not SoWeight.TRAVEL_MODES[mode] then
            return string.format("%s soWeightInfo travel load|height|off (now: %s)", SoWeight.TAG, SoWeight.TRAVEL_MODE)
        end
        if g_server == nil then
            return SoWeight.TAG .. " soWeightInfo travel: only on the server / host (springs are physics)"
        end
        SoWeight.TRAVEL_MODE = mode
        local count = SoWeight.reapplyAll()
        print(string.format("%s weight: spring travel mode %s: %d vehicle(s) re-applied, springs lines in 5 s", SoWeight.TAG, mode, count))
        return string.format("%s travel mode %s (%d vehicle(s)); springs in the log in 5 s", SoWeight.TAG, mode, count)
    end
    if arg ~= nil and string.lower(arg) == "brake" then
        local vehicle = currentVehicle()
        if vehicle == nil then
            return SoWeight.TAG .. " soWeightInfo brake: get into a vehicle first"
        end
        SoWeight.brakeWatch = { vehicle = vehicle }
        return SoWeight.TAG .. " soWeightInfo brake: armed - drive at 40 km/h, then brake fully until you stop (one line in the log)"
    end
    local vehicle = currentVehicle()
    local list = {}
    if vehicle ~= nil then
        local root = vehicle.rootVehicle or vehicle
        table.insert(list, root)
        if root.getChildVehicles ~= nil then
            for _, child in ipairs(root:getChildVehicles() or {}) do
                if child ~= root then
                    table.insert(list, child)
                end
            end
        end
    else
        local system = g_currentMission ~= nil and g_currentMission.vehicleSystem or nil
        for _, v in ipairs(system ~= nil and system.vehicles or {}) do
            if v.soWeightState ~= nil and SoWeight.hasRow(v) then
                table.insert(list, v)
            end
        end
    end
    print(string.format("%s soWeightInfo (%s, Ballast & weights %s): %d vehicle(s)", SoWeight.TAG,
        g_server ~= nil and "server" or "player's PC", SoWeight.isModuleOn() and "ON" or "OFF", #list))
    for _, v in ipairs(list) do
        local ok, err = pcall(infoLines, v)
        if not ok then
            print("  " .. vehicleName(v) .. ": " .. tostring(err))
        end
    end
    return string.format("%s %d vehicle(s) listed", SoWeight.TAG, #list)
end
addConsoleCommand("soWeightInfo", "Store Options: weight, balance point, ballast and springs (soWeightInfo brake = measure a stop, W16; soWeightInfo travel load|height|off)", "consoleInfo", SoWeight)


-- W16 (temporary): one stopping-distance line. Starts when the brake pedal goes
-- down at 30 km/h or more, ends below 1 km/h.
function SoWeight.updateBrakeWatch(vehicle)
    local watch = SoWeight.brakeWatch
    local speed = math.abs(vehicle.lastSpeedReal or vehicle.lastSpeed or 0) * 3600   -- km/h
    local wheels = vehicle.spec_wheels
    local braking = wheels ~= nil and (wheels.brakePedal or 0) > 0.5
    if vehicle.rootNode == nil then
        return
    end
    local x, _, z = getWorldTranslation(vehicle.rootNode)
    if watch.startX == nil then
        if braking and speed >= 30 then
            watch.startX, watch.startZ, watch.startSpeed, watch.startTime = x, z, speed, g_time or 0
        end
        return
    end
    if speed < 1 then
        local distance = math.sqrt((x - watch.startX) ^ 2 + (z - watch.startZ) ^ 2)
        local info = vehicle.soWeightState ~= nil and vehicle.soWeightState.info or nil
        print(string.format("%s weight: %s: stop from %.0f km/h in %.1f m, %.1f s (weight %s kg, ballast %s kg)",
            SoWeight.TAG, vehicleName(vehicle), watch.startSpeed, distance, ((g_time or 0) - watch.startTime) / 1000,
            kg(SoWeight.totalKg(vehicle)), kg(info ~= nil and info.addKg or 0)))
        SoWeight.brakeWatch = nil
    end
end


-- -------------------------------------------------------------
-- The option class (one typed value: { mode, kg })
-- -------------------------------------------------------------
-- Savegame: <configuration name="soWeight" id="value" isActive="true" soMode="set" soKg="3000"/>
SoWeightConfigItem = {}
local SoWeightConfigItem_mt = Class(SoWeightConfigItem, VehicleConfigurationItem)

function SoWeightConfigItem.new(configName, customMt)
    return SoWeightConfigItem:superClass().new(configName, customMt or SoWeightConfigItem_mt)
end


local function xmlHasMotor(xmlFile)
    return xmlFile:hasProperty("vehicle.motorized.motorConfigurations.motorConfiguration(0)")
        or xmlFile:hasProperty("vehicle.motorized.motor")
        or xmlFile:hasProperty("vehicle.motor")
end


local function isWeightsCategory(storeItem)
    if storeItem == nil then
        return false
    end
    for _, name in ipairs(storeItem.categoryNames or {}) do
        if string.upper(name) == SoWeight.WEIGHTS_CATEGORY then
            return true
        end
    end
    return storeItem.categoryName ~= nil and string.upper(storeItem.categoryName) == SoWeight.WEIGHTS_CATEGORY
end


local function isTrainType(xmlFile, customEnvironment)
    local entry = SoWorkSpeed ~= nil and SoWorkSpeed.getTypeEntry(xmlFile, customEnvironment) or nil
    return entry ~= nil and entry.specializations ~= nil and SplineVehicle ~= nil
        and SpecializationUtil.hasSpecialization(SplineVehicle, entry.specializations)
end


-- The body parts' weight in the XML, kg (missing = 500 kg, as the game reads
-- it, Vehicle.lua:2504-2521).
local function xmlBodyKg(xmlFile)
    local total, i = 0, 0
    while true do
        local key = string.format("vehicle.base.components.component(%d)", i)
        if not xmlFile:hasProperty(key) then
            break
        end
        total = total + (xmlFile:getValue(key .. "#mass", 500) or 500)
        i = i + 1
    end
    return total
end


-- Some weights change their own weight with another shop option: the CLAAS
-- W 1800's Design goes from 1,800 to 3,400 kg (Surfin, 2026-12-19). Returns
-- { [option name] = { [choice] = kg } }, or nil. First from the option itself
-- (objectChange massActive, what the game puts on the body), else from the
-- shop's own weight list (storeData.specs.weight.config). Only for weights made
-- of one body part, where a mass in an option can only mean that part.
local function xmlOptionKg(xmlFile)
    if xmlFile:hasProperty("vehicle.base.components.component(1)") then
        return nil
    end
    local result
    local function add(name, index, value)
        if name ~= nil and value ~= nil and value > 0 then
            result = result or {}
            result[name] = result[name] or {}
            result[name][index] = value
        end
    end
    for _, desc in pairs(g_vehicleConfigurationManager:getConfigurations()) do
        local i = 0
        while xmlFile:hasProperty(string.format("%s(%d)", desc.configurationKey, i)) do
            local j = 0
            while true do
                local key = string.format("%s(%d).objectChange(%d)", desc.configurationKey, i, j)
                if not xmlFile:hasProperty(key) then
                    break
                end
                add(desc.name, i + 1, xmlFile:getValue(key .. "#massActive"))
                j = j + 1
            end
            i = i + 1
        end
    end
    if result == nil then
        local i = 0
        while true do
            local key = string.format("vehicle.storeData.specs.weight.config(%d)", i)
            if not xmlFile:hasProperty(key) then
                break
            end
            add(xmlFile:getValue(key .. "#name"), xmlFile:getValue(key .. "#index", 1), xmlFile:getValue(key .. "#value"))
            i = i + 1
        end
    end
    return result
end


-- A hang-on weight's stock kg for the options chosen. The row, the typed limits
-- and the price all read this one.
function SoWeight.stockKg(item, configurations)
    for name, byChoice in pairs(item.soOptionKg or {}) do
        local value = configurations ~= nil and byChoice[configurations[name] or 1] or nil
        if value ~= nil then
            return value
        end
    end
    return item.soStockKg
end


function SoWeightConfigItem.postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
    if #configurationItems > 0 or configName ~= SoWeight.NAME then
        return
    end
    local hasMotor = xmlHasMotor(xmlFile)
    local kind
    if xmlFile:getValue("vehicle.base.components#maxMass") ~= nil then
        SoWeight.counts.cargoLimit = SoWeight.counts.cargoLimit + 1
        return   -- a load carrier: ballast would only eat its payload
    end
    if not hasMotor and isWeightsCategory(storeItem) then
        kind = "weight"
    elseif hasMotor and not isWeightsCategory(storeItem) and not isTrainType(xmlFile, customEnvironment) then
        kind = "ballast"
    else
        return
    end

    local item = SoWeightConfigItem.new(configName)
    item.name = kind == "ballast" and text("SO_config_ballast", "Ballast") or text("SO_config_weight", "Weight")
    item.price = 0
    item.isDefault = true
    item.isSelectable = true
    item.saveId = "value"
    item.overwrittenTitle = item.name
    item.configKey = string.format("%s.%sConfiguration(0)", baseKey, configName)
    item.soWeightKind = kind
    item.soStockKg = xmlBodyKg(xmlFile)   -- hang-on weights: read through SoWeight.stockKg
    if kind == "weight" then
        item.soOptionKg = xmlOptionKg(xmlFile)
    end
    table.insert(configurationItems, item)
    item:setIndex(#configurationItems)
    SoWeight.counts[kind] = SoWeight.counts[kind] + 1

    SoWeightConfigItem:superClass().postLoad(xmlFile, baseKey, baseDir, customEnvironment, isMod, configurationItems, storeItem, configName)
end


function SoWeightConfigItem:saveToXMLFile(xmlFile, key, isActive, configurationData)
    SoWeightConfigItem:superClass().saveToXMLFile(self, xmlFile, key, isActive, configurationData)
    if configurationData ~= nil and configurationData.mode ~= nil then
        xmlFile:setValue(key .. "#soMode", configurationData.mode)
        xmlFile:setValue(key .. "#soKg", configurationData.kg or 0)
    end
end


function SoWeightConfigItem:loadFromSavegameXMLFile(xmlFile, key, configurationData)
    SoWeightConfigItem:superClass().loadFromSavegameXMLFile(self, xmlFile, key, configurationData)
    local mode = xmlFile:getValue(key .. "#soMode")
    if mode == "auto" or mode == "set" or mode == "add" then
        configurationData.mode = mode
        configurationData.kg = xmlFile:getValue(key .. "#soKg", 0)
    end
end


-- Multiplayer: the game sends bought configurations with their data
-- (ConfigurationUtil.lua:200-220). Must read exactly what was written.
local function modeIndex(mode)
    for i, known in ipairs(SoWeight.MODES) do
        if known == mode then
            return i - 1
        end
    end
    return 0
end


function SoWeightConfigItem:writeToStream(streamId, connection, configurationData)
    local mode = configurationData ~= nil and configurationData.mode or "auto"
    streamWriteUIntN(streamId, modeIndex(mode), 2)
    streamWriteFloat32(streamId, configurationData ~= nil and configurationData.kg or 0)
end


function SoWeightConfigItem:readFromStream(streamId, connection, configurationData)
    configurationData.mode = SoWeight.MODES[streamReadUIntN(streamId, 2) + 1] or "auto"
    configurationData.kg = streamReadFloat32(streamId)
end


function SoWeightConfigItem:hasDataChanged(configurationData1, configurationData2)
    local a, b = configurationData1, configurationData2
    if SoWeight.isDefault(a) and SoWeight.isDefault(b) then
        return false
    end
    if SoWeight.isDefault(a) ~= SoWeight.isDefault(b) then
        return true
    end
    return a.mode ~= b.mode or math.abs((a.kg or 0) - (b.kg or 0)) > 0.5
end


function SoWeightConfigItem.registerSavegameXMLPaths(schema, basePath)
    SoWeightConfigItem:superClass().registerSavegameXMLPaths(schema, basePath)
    schema:register(XMLValueType.STRING, basePath .. "#soMode", "StoreOptions ballast / weight: auto, set or add")
    schema:register(XMLValueType.FLOAT, basePath .. "#soKg", "StoreOptions ballast / weight in kg")
end


-- -------------------------------------------------------------
-- The shop row (shares the typed-row code in SoValueConfig.lua)
-- -------------------------------------------------------------

local KIND = { configName = SoWeight.NAME }
KIND.allowed = SoValueConfig.characterSet("0123456789.,+- kgKGautoAUTOstckSTCK")

function KIND.isOn()
    return SoWeight.isModuleOn()
end

function KIND.hasRow(item)
    return item.soWeightKind ~= nil
end

function KIND.title(item)
    return item.overwrittenTitle or item.name
end

local function shopData(screen)
    return SoWeight.getData(screen.configurations, screen.configurationData)
end

-- What the preview vehicle worked out (ballast needs its own weight and the
-- engine's power), or nil before it has loaded.
local function previewInfo(screen)
    for _, vehicle in ipairs(screen.previewVehicles or {}) do
        local state = vehicle.soWeightState
        if state ~= nil and state.info ~= nil and state.info.kind ~= nil then
            return state.info
        end
    end
    return nil
end

-- Weight: "Stock (3,300 kg)", "5,000 kg (+1,700 kg)".
-- Ballast: "Auto (+3.6 t)", "Auto (none, stock engine)", "None (0 kg)", "+2,000 kg".
function KIND.rowText(screen, row)
    local item = row.item
    local data = shopData(screen)
    if item.soWeightKind == "weight" then
        local stock = SoWeight.stockKg(item, screen.configurations) or 0
        local target = SoWeight.weightTargetKg(stock, data)
        if math.abs(target - stock) < 0.5 then
            return string.format("%s (%s)", text("SO_value_stock", "Stock"), shopKg(stock))
        end
        return string.format("%s (+%s)", shopKg(target), shopKg(target - stock))
    end
    local info = previewInfo(screen)
    if data == nil or data.mode ~= "set" then
        if info ~= nil then
            if info.addKg >= 0.5 then
                return string.format(text("SO_ballast_auto", "Auto (+%s)"), g_i18n:formatMass(info.addKg / 1000))
            end
            return text("SO_ballast_autoNone", "Auto (none, stock engine)")
        end
        return text("DT_level_auto", "Auto")
    end
    if (data.kg or 0) < 0.5 then
        return text("SO_ballast_none", "None (0 kg)")
    end
    return "+" .. shopKg(info ~= nil and info.addKg or data.kg)
end

function KIND.editText(screen, row)
    local data = shopData(screen)
    if SoWeight.isDefault(data) then
        return ""
    end
    local value = tostring(math.floor(math.abs(data.kg or 0) + 0.5))
    if data.mode == "add" then
        return ((data.kg or 0) >= 0 and "+" or "-") .. value
    end
    return value
end

function KIND.prompt(screen, row)
    local item = row.item
    if item.soWeightKind == "weight" then
        local stock = SoWeight.stockKg(item, screen.configurations) or 0
        return string.format(text("SO_prompt_weight", "Stock %s. Type +500 to add or 2500 to set it, up to %s. Empty = stock."),
            shopKg(stock), shopKg(stock * SoWeight.HANGON_MAX_FACTOR))
    end
    local info = previewInfo(screen)
    return string.format(text("SO_prompt_ballast", "Own weight %s. Type the ballast in kg (e.g. 3000), 0 for none. Empty = Auto (more ballast as engine power goes up)."),
        info ~= nil and shopKg(info.ownKg) or "?")
end

-- The "+$" in Paid mode (hang-on weights only; SoPricing fills screen.soPricing).
function KIND.priceExtra(screen)
    local pricing = screen.soPricing
    return pricing ~= nil and pricing.charges ~= nil and pricing.charges.weight or 0
end


-- The preview vehicle doesn't reload after a typed value (only option clicks
-- reload it), so its weight is worked out again here, before the info panel
-- reads it.
function SoWeight.applyToPreview(screen)
    for _, vehicle in ipairs(screen.previewVehicles or {}) do
        if vehicle.soMassStock ~= nil and vehicle.configurations ~= nil and SoWeight.hasRow(vehicle) then
            vehicle.configurations[SoWeight.NAME] = screen.configurations[SoWeight.NAME]
            vehicle.configurationData = vehicle.configurationData or {}
            local data = screen.configurationData ~= nil and screen.configurationData[SoWeight.NAME] or nil
            vehicle.configurationData[SoWeight.NAME] = data ~= nil and table.clone(data, math.huge) or nil
            local ok, err = pcall(SoWeight.apply, vehicle, nil, true)
            if not ok then
                Logging.warning("%s could not update the shop preview's weight: %s", SoWeight.TAG, tostring(err))
            end
        end
    end
end


function KIND.apply(screen, row, typed)
    local kind = row.item.soWeightKind
    local data = SoWeight.parse(typed, kind)
    if data == nil then
        SoValueConfig.updateRowTexts(screen)
        InfoDialog.show(kind == "weight" and text("SO_error_weight", "Could not read that. Type +500 to add, or a weight in kg like 2500.")
            or text("SO_error_ballast", "Could not read that. Type kg like 3000, 0 for none, or leave it empty for Auto."))
        return
    end
    SoValueConfig.setShopData(screen, SoWeight.NAME, data)
    SoWeight.applyToPreview(screen)
    SoValueConfig.refreshShop(screen)

    if kind == "weight" then
        local stock = SoWeight.stockKg(row.item, screen.configurations) or 0
        local target, clamp = SoWeight.weightTargetKg(stock, data)
        print(string.format("%s shop: weight typed '%s' -> %s kg (stock %s kg%s)", SoWeight.TAG, tostring(typed), kg(target), kg(stock),
            clamp ~= nil and ", " .. clamp or ""))
        if clamp ~= nil then
            InfoDialog.show(string.format(text("SO_info_weightClamped", "A weight can be %s to %s. Set to %s."),
                shopKg(stock), shopKg(stock * SoWeight.HANGON_MAX_FACTOR), shopKg(target)))
        end
        return
    end
    local info = previewInfo(screen)
    print(string.format("%s shop: ballast typed '%s' -> %s", SoWeight.TAG, tostring(typed),
        data.mode == "auto" and "Auto" or (kg(info ~= nil and info.addKg or data.kg) .. " kg" .. (info ~= nil and info.capped and " (capped)" or ""))))
    if data.mode == "set" and info ~= nil and info.capped then
        InfoDialog.show(string.format(text("SO_info_ballastCapped", "Ballast can be at most %s (twice the vehicle's own weight). Set to %s."),
            shopKg(info.ownKg * SoWeight.TYPED_LIMIT), shopKg(info.addKg)))
    end
end

SoValueConfig.ROW_KINDS[SoWeight.NAME] = KIND
table.insert(SoValueConfig.TYPED_ROW_ORDER, SoWeight.NAME)


-- The shop's weight figure: the game reads the preview vehicle (see the top),
-- so nothing to change; one log line per new figure for W4 / W7.
local function processStoreItemWeight(screen, superFunc, storeItem, realItem, saleItem)
    local baseWeight, additionalWeight = superFunc(screen, storeItem, realItem, saleItem)
    if type(realItem) == "table" and realItem.soWeightState ~= nil and realItem.soWeightState.info ~= nil
        and realItem.soWeightState.info.kind ~= nil and type(baseWeight) == "number" then
        local key = string.format("%s:%.3f", tostring(storeItem ~= nil and storeItem.xmlFilename), baseWeight)
        if key ~= SoWeight.lastShopFigure then
            SoWeight.lastShopFigure = key
            print(string.format("%s weight (shop): %s: figure %.2f t (game's getSpecValueWeight)", SoWeight.TAG,
                tostring(storeItem ~= nil and storeItem.name or "?"), baseWeight))
        end
    end
    return baseWeight, additionalWeight
end


-- -------------------------------------------------------------
-- After the map loads: the summary line and the 1.26 probe (plan 9.9)
-- -------------------------------------------------------------
local function onMapLoaded()
    print(string.format("%s weight rows: %d driven vehicles, %d hang-on weights; skipped %d with a cargo limit",
        SoWeight.TAG, SoWeight.counts.ballast, SoWeight.counts.weight, SoWeight.counts.cargoLimit))
    local function has(class, name)
        return class ~= nil and type(class[name]) == "function" and "yes" or "MISSING"
    end
    print(string.format("%s weight: game functions: Vehicle.updateMass %s, Vehicle.getTotalMass %s, Vehicle.getSpecValueWeight %s, ShopConfigScreen.processStoreItemWeight %s; Ballast & weights %s",
        SoWeight.TAG, has(Vehicle, "updateMass"), has(Vehicle, "getTotalMass"), has(Vehicle, "getSpecValueWeight"),
        has(ShopConfigScreen, "processStoreItemWeight"), SoWeight.isModuleOn() and "ON" or "OFF"))
end


-- -------------------------------------------------------------
-- Registration (at script load, before the store reads any vehicle)
-- -------------------------------------------------------------
local function register()
    if g_vehicleConfigurationManager == nil or VehicleConfigurationItem == nil then
        return
    end
    if g_vehicleConfigurationManager:getConfigurationDescByName(SoWeight.NAME) ~= nil then
        Logging.warning("%s another mod already uses the row name '%s'; Ballast & weights is disabled.", SoWeight.TAG, SoWeight.NAME)
        return
    end
    g_vehicleConfigurationManager:addConfigurationType(SoWeight.NAME, SoWeight.NAME, "storeOptions", SoWeightConfigItem)
    if ShopConfigScreen ~= nil and ShopConfigScreen.processStoreItemWeight ~= nil then
        ShopConfigScreen.processStoreItemWeight = Utils.overwrittenFunction(ShopConfigScreen.processStoreItemWeight, processStoreItemWeight)
    end
    if BaseMission ~= nil and BaseMission.loadMapFinished ~= nil then
        BaseMission.loadMapFinished = Utils.appendedFunction(BaseMission.loadMapFinished, function()
            pcall(onMapLoaded)
        end)
    end
    print(string.format("%s rows registered: %s (Ballast / Weight, %s)", SoWeight.TAG, SoWeight.NAME, tostring(g_currentModName)))
end

register()
