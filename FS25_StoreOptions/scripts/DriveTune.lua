-- =============================================================
-- DriveTune.lua  -  the per-vehicle specialization
-- =============================================================
-- One copy of this runs inside every vehicle that has an engine.
--
-- Stage 2 (engine power): when the vehicle loads, remember its stock engine
-- once, then rebuild the engine from those stock values times the chosen power
-- factor. Always working from stock means levels can never stack on top of
-- each other, however often the vehicle is reloaded or reconfigured.
--
-- The new values reach the physics engine on their own: Motorized sends the
-- torque curve, inertia and damping to physics when the vehicle is added to
-- the world (Motorized.lua:2739 -> updateMotorProperties), reading them fresh
-- from the motor each time.
-- =============================================================

DriveTune = {}

-- The clutch can only pass this much torque on to the wheels; the game sets it
-- to 5 kN*m for every vehicle (VehicleMotor.lua:77). A tuned engine would hit
-- that wall, so it is raised to keep at least this much headroom over peak.
DriveTune.CLUTCH_HEADROOM = 2.0

-- Chassis strengths (agreed 2026-10-23, to be tuned after testing).
--   frontGrip / rearGrip  multiply each wheel's frictionScale (grip on every surface)
--   sideStiffness         multiplies maxLatStiffness (how hard a tyre resists sliding sideways)
--   comDrop               metres the main body's centre of mass is lowered
--   steerQuick            how much quicker the steering responds at high speed
--   pushBelow             metres: how far below the main body's balance point the tyres' sideways
--                         push should act (0.9.15.9). Below it = the vehicle leans to the OUTSIDE
--                         of a turn, like a real one; above it = it leans INTO the turn (GIANTS'
--                         own check says so too, VehicleDebug.lua:1848-1855). Race lowers the
--                         balance point, which had put the Fendt 1050's push above it. nil = the
--                         maker's own push point. Each wheel's forcePointRatio is worked out from
--                         this in pushRatio; one fixed ratio (0.9.15.8: 0.65) was far too much on
--                         tall vehicles.
-- The Fendt Mole, built for 8,000 hp, uses grip x3.5 front / x5.5 rear and a 20 cm drop.
DriveTune.CHASSIS = {
    stock = { frontGrip = 1.0, rearGrip = 1.0, sideStiffness = 1.0, comDrop = 0.00, steerQuick = 1.0 },
    sport = { frontGrip = 1.5, rearGrip = 2.0, sideStiffness = 1.3, comDrop = 0.10, steerQuick = 1.5, pushBelow = 0.13 },
    race  = { frontGrip = 2.5, rearGrip = 3.5, sideStiffness = 1.6, comDrop = 0.20, steerQuick = 2.0, pushBelow = 0.13 },
}

-- Bodies that hang on their axles (SoWeight.hangsOnAxles, the JCB Fastrac iCON),
-- 0.9.15.14, both measured on it by Surfin 2026-12-19 up to what its tyres reach:
--   * the push acts 5 cm below the balance point, not 13 (at 13 it rolled over at 5 g)
--   * Race uses Sport's values: with Race's it still tipped with 6.1 and 15.6 t of
--     ballast, with Sport's it stayed at 1.3 degrees with 15.6 t (turns up to 3.1 g)
DriveTune.HANG_PUSH_BELOW = 0.05

-- The push point is never lowered past this share of the wheel radius.
DriveTune.MAX_PUSH_RATIO = 0.85

-- Auto chassis: picked from how much faster than stock the vehicle ended up.
-- The secret "party trick" (Surfin, 2026-10-24): a climbing chassis, a bit past
-- the Fendt Mole (grip x3.5 / x5.5, +61% weight, 20 cm lower, 82 cm back).
-- Extra fields any chassis may set (they default to "no change"):
--   longStiffness  multiplies maxLongStiffness (how hard a tyre can push forward before it slips)
--   comBack        metres the main body's centre of mass moves rearward (more weight on the driving wheels)
--   massFactor     multiplies the main body's own weight (presses the tyres into the ground)
DriveTune.PARTY_TRICK = {
    frontGrip = 4.0, rearGrip = 6.0, sideStiffness = 1.6, longStiffness = 2.0,
    comDrop = 0.30, comBack = 0.50, massFactor = 1.6, steerQuick = 2.0,
    hangPushBelow = 0.13,   -- only for a body that is not lowered (pushRatio)
}
DriveTune.PARTY_TRICK_MIN_HP = 1000                         -- only vehicles making more than this get it
DriveTune.PARTY_TRICK_MAX_SPEED_MS = (70 / 0.62137) / 3.6   -- 70 mph, or the vehicle's own top speed if lower

DriveTune.AUTO_SPORT_ABOVE = 1.10   -- more than +10% top speed -> Sport
DriveTune.AUTO_RACE_ABOVE = 1.40    -- more than +40% top speed -> Race
DriveTune.AUTO_POWER_SPORT = 3.0    -- 3x power or more gets at least Sport (launch grip)

-- Traction control (agreed 2026-10-23): Sport/Race chassis only, OFF until the
-- player presses LAlt+T, starts cutting power above 30% wheel slip.
DriveTune.TC_SLIP_THRESHOLD = 0.30       -- real tractors run 10-15% slip in tillage; 30% is clear wheelspin
DriveTune.TC_CUT_PER_SLIP = 2.5          -- each 10% of slip past the threshold removes 25% throttle
DriveTune.TC_MIN_THROTTLE = 0.2          -- never cut below 20%, so the vehicle can always creep forward
DriveTune.TC_MIN_SPEED = 5 / 3600        -- 5 km/h in m/ms: slip is measured against at least this speed
DriveTune.TC_CUT_TIME = 80               -- ms: how quickly the cut bites
DriveTune.TC_RESTORE_TIME = 600          -- ms: how gently power comes back


-- The game asks this before adding us to a vehicle type: only types that
-- already have an engine (Motorized) qualify.
function DriveTune.prerequisitesPresent(specializations)
    return SpecializationUtil.hasSpecialization(Motorized, specializations)
end


-- Tell the game which moments ("events") we want to be called at.
function DriveTune.registerEventListeners(vehicleType)
    SpecializationUtil.registerEventListener(vehicleType, "onLoad", DriveTune)
    SpecializationUtil.registerEventListener(vehicleType, "onPostLoad", DriveTune)
    SpecializationUtil.registerEventListener(vehicleType, "onUpdate", DriveTune)
    SpecializationUtil.registerEventListener(vehicleType, "onRegisterActionEvents", DriveTune)
    SpecializationUtil.registerEventListener(vehicleType, "onReadStream", DriveTune)
    SpecializationUtil.registerEventListener(vehicleType, "onWriteStream", DriveTune)
end


-- Layer on top of existing vehicle functions. Each overwritten function gets
-- the original as `superFunc` and must call it, so other mods' layers still run.
function DriveTune.registerOverwrittenFunctions(vehicleType)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "controlVehicle", DriveTune.controlVehicle)
end


-- Our own data table on a vehicle. Its name is decided in DriveTuneMain.lua
-- (confirmed in game: spec_FS25_DriveTune.driveTune).
function DriveTune.getSpec(vehicle)
    local tableName = DriveTuneConfig.SPEC_TABLE_NAME
    if tableName == nil then
        return nil
    end
    return vehicle[tableName]
end


-- onLoad: the vehicle is being built. `self` is the vehicle.
function DriveTune:onLoad(savegame)
    local spec = DriveTune.getSpec(self)
    if spec == nil then
        Logging.warning("%s no data table '%s' on %s", DriveTuneConfig.TAG, tostring(DriveTuneConfig.SPEC_TABLE_NAME), tostring(self.configFileName))
        return
    end
    spec.base = nil          -- stock engine values, captured in onPostLoad
    spec.powerFactor = 1     -- what was actually applied (after the 8,000 hp cap)
    spec.chassisLevel = "stock"
    spec.tcEnabled = false   -- traction control: off until the player turns it on
    spec.tcThrottle = 1      -- share of the throttle traction control lets through (1 = all)
    spec.partyEnabled = false -- the secret party trick: off until the player turns it on
    spec.actionEvents = {}
end


-- ============================================================
-- Traction control
-- ============================================================

-- The wheels that drive a tracked machine's tracks (the game's crawler system,
-- Crawlers.lua:371-387), as a set: wheel -> true. Empty for wheeled vehicles,
-- and for vehicles whose tracks are only visual (no wheels attached).
function DriveTune.getTrackWheels(vehicle)
    local set = {}
    local crawlers = vehicle.spec_crawlers ~= nil and vehicle.spec_crawlers.crawlers or nil
    for _, crawler in ipairs(crawlers or {}) do
        for _, wheelData in ipairs(crawler.wheels or {}) do
            if wheelData.wheel ~= nil then
                set[wheelData.wheel] = true
            end
        end
    end
    return set
end


-- Only vehicles on a Sport or Race chassis, or a Mole, get traction control. (Tracked
-- vehicles were briefly excluded; dtSlipInfo on the TerraTrac Lexion showed the
-- tracks measure fine and the false slip was cornering, so they're back in.)
function DriveTune.hasTractionControl(vehicle)
    local spec = DriveTune.getSpec(vehicle)
    return spec ~= nil and (spec.chassisLevel == "sport" or spec.chassisLevel == "race" or spec.presetChassis ~= nil)
end


-- Switches traction control on or off. noEventSend is true when we are acting
-- on a change that came over the network, so it isn't sent back out again.
function DriveTune.setTractionControl(vehicle, isEnabled, noEventSend)
    local spec = DriveTune.getSpec(vehicle)
    if spec == nil or spec.tcEnabled == isEnabled then
        return
    end
    spec.tcEnabled = isEnabled
    if not isEnabled then
        spec.tcThrottle = 1
    end
    -- 0.9.14.3: a log line on every PC it reaches (key press and network), so
    -- the multiplayer test can compare the host's and the player's logs.
    print(string.format("%s %s: traction control %s (%s)", DriveTuneConfig.TAG, tostring(vehicle.configFileName),
        isEnabled and "ON" or "OFF", noEventSend and "from the network" or "key on this PC"))

    DriveTuneToggleEvent.sendEvent(vehicle, DriveTuneToggleEvent.TRACTION, isEnabled, noEventSend)
    DriveTune.updateActionText(vehicle)
end


-- Short message at the side of the screen.
local function notify(textKey)
    if g_currentMission ~= nil and g_currentMission.hud ~= nil and g_currentMission.hud.addSideNotification ~= nil then
        -- pcall: a missing HUD (dedicated server, odd state) must never break the key
        pcall(g_currentMission.hud.addSideNotification, g_currentMission.hud, FSBaseMission.INGAME_NOTIFICATION_INFO, g_i18n:getText(textKey))
    end
end


-- Key handler for LAlt+T. The arguments are the game's standard action-event ones.
function DriveTune.actionToggleTraction(vehicle, actionName, inputValue, callbackState, isAnalog)
    local spec = DriveTune.getSpec(vehicle)
    if spec == nil or not DriveTune.hasTractionControl(vehicle) then
        return
    end
    DriveTune.setTractionControl(vehicle, not spec.tcEnabled)
    notify(spec.tcEnabled and "DT_notify_tractionOn" or "DT_notify_tractionOff")
end


-- Key handler for LAlt+C, the party trick.
function DriveTune.actionPartyTrick(vehicle, actionName, inputValue, callbackState, isAnalog)
    local spec = DriveTune.getSpec(vehicle)
    if spec == nil or not DriveTune.hasPartyTrick(vehicle) then
        return
    end
    DriveTune.setPartyTrick(vehicle, not spec.partyEnabled)
    notify(spec.partyEnabled and "DT_notify_partyOn" or "DT_notify_partyOff")
end


-- The F1 help line says what the key WILL do, like the game's own entries.
function DriveTune.updateActionText(vehicle)
    local spec = DriveTune.getSpec(vehicle)
    if spec == nil or spec.actionEvents == nil then
        return
    end
    local actionEvent = spec.actionEvents[InputAction.DT_TOGGLE_TRACTION]
    if actionEvent ~= nil and actionEvent.actionEventId ~= nil then
        g_inputBinding:setActionEventText(actionEvent.actionEventId,
            g_i18n:getText(spec.tcEnabled and "DT_action_tractionOff" or "DT_action_tractionOn"))
    end
end


-- Called whenever the player gets in, switches seat or selects another tool.
function DriveTune:onRegisterActionEvents(isActiveForInput, isActiveForInputIgnoreSelection)
    if not self.isClient then
        return
    end
    local spec = DriveTune.getSpec(self)
    if spec == nil then
        return
    end
    self:clearActionEventsTable(spec.actionEvents)

    if isActiveForInputIgnoreSelection and DriveTune.hasTractionControl(self) and InputAction.DT_TOGGLE_TRACTION ~= nil then
        local _, actionEventId = self:addActionEvent(spec.actionEvents, InputAction.DT_TOGGLE_TRACTION, self,
            DriveTune.actionToggleTraction, false, true, false, true, nil)
        if actionEventId ~= nil then
            g_inputBinding:setActionEventTextPriority(actionEventId, GS_PRIO_NORMAL)
            DriveTune.updateActionText(self)
        end
    end

    -- The party trick: registered so the key works, but its F1 help line is
    -- hidden, so it stays a secret (Surfin, 2026-10-24). It can only be seen, as
    -- "Party trick", in the game's controls menu, where every key is listed.
    if isActiveForInputIgnoreSelection and DriveTune.hasPartyTrick(self) and InputAction.DT_PARTY_TRICK ~= nil then
        local _, actionEventId = self:addActionEvent(spec.actionEvents, InputAction.DT_PARTY_TRICK, self,
            DriveTune.actionPartyTrick, false, true, false, true, nil)
        if actionEventId ~= nil then
            g_inputBinding:setActionEventTextVisibility(actionEventId, false)
        end
    end
end


-- ============================================================
-- Slip measurement: per wheel, turn-corrected (Surfin, 2026-10-24)
-- ============================================================
-- Real traction control compares each wheel with how fast THAT wheel should be
-- turning. In a turn the outside wheels must turn faster and the inside ones
-- slower; the old "fastest wheel vs vehicle speed" read that as slip (the
-- TerraTrac Lexion: +17-21% on the outside wheels in a 10 km/h turn, with no
-- spin at all).
--
-- So every frame we note where each wheel's hub is and how far it moved along
-- the direction the wheel points. That is the speed of the ground under that
-- wheel, cornering, steering and articulated frames included. Slip is the
-- wheel's rim speed against that hub ground speed.
--
-- Speeds in m/ms, like the game's own wheel speed (WheelPhysics.lua:983).

DriveTune.HUB_SMOOTHING = 0.1     -- same 0.9 / 0.1 smoothing the game uses for wheel speed
DriveTune.HUB_MAX_JUMP = 0.2      -- m/ms (720 km/h): anything faster is a reset/teleport, ignored


-- Distance a node moved since last frame along a world direction (flat on the
-- ground), divided by dt, smoothed. Shared by the wheel hubs and the body.
local function trackPoint(store, key, node, dirX, dirZ, dt)
    local x, _, z = getWorldTranslation(node)
    local point = store[key]
    if point == nil then
        store[key] = { x = x, z = z, speed = 0 }
        return
    end
    local length = math.sqrt(dirX * dirX + dirZ * dirZ)
    local along = 0
    if length > 0.0001 then
        along = math.abs(((x - point.x) * dirX + (z - point.z) * dirZ) / length) / dt
    end
    if along < DriveTune.HUB_MAX_JUMP then
        point.speed = point.speed * (1 - DriveTune.HUB_SMOOTHING) + along * DriveTune.HUB_SMOOTHING
    end
    point.x, point.z = x, z
end


-- The direction a wheel's tyre rolls, in the world (x, y, z), taken the way the
-- game's physics sees it, not from the model's nodes: the tyre's axle and
-- suspension direction in the body it hangs on (WheelPhysics.lua:186-211;
-- normally axle = x, suspension = down), turned by the physics steering angle
-- around "up". The game turns the visible wheel the same way:
-- setRotation(repr, 0, steeringAngle, 0) (Wheel.lua:219-224), i.e. straight
-- ahead (0, 0, 1) becomes (sin a, 0, cos a).
-- Why not the repr node's own z: on the Krone BiG M 450 the rear wheels' repr
-- sits under a node rotated 270 degrees in the model (bigM450.i3d,
-- axisBackLeftRot), so its z points sideways. At 55.9 km/h the rear hubs read
-- 0.2 km/h and +1113% slip while the game's own slip was 0% (Surfin's dtSlipInfo,
-- 2026-11-14). Nil if the wheel has no physics or body node.
local function wheelRollDirection(wheel)
    local physics = wheel.physics
    local bodyNode = wheel.node
    if physics == nil or bodyNode == nil then
        return nil
    end
    -- axle (a) and up (u = minus the suspension direction), in the body's frame
    local ax, ay, az = physics.axleX or 1, physics.axleY or 0, physics.axleZ or 0
    local ux, uy, uz = -(physics.directionX or 0), -(physics.directionY or -1), -(physics.directionZ or 0)
    -- straight ahead = axle x up   (normal wheel: (1,0,0) x (0,1,0) = (0,0,1))
    local fx, fy, fz = ay * uz - az * uy, az * ux - ax * uz, ax * uy - ay * ux
    -- side = up x straight ahead   (normal wheel: (1,0,0))
    local sx, sy, sz = uy * fz - uz * fy, uz * fx - ux * fz, ux * fy - uy * fx
    -- turned by the steering angle around up
    local angle = physics.steeringAngle or 0
    local c, s = math.cos(angle), math.sin(angle)
    return localDirectionToWorld(bodyNode, fx * c + sx * s, fy * c + sy * s, fz * c + sz * s)
end


-- Called every frame (server) while slip is needed: updates each wheel's hub
-- ground speed (spec.hubs[wheel index]) and the main body's (spec.hubs.body),
-- all measured the same way.
local function updateHubSpeeds(vehicle, spec, dt)
    local wheels = vehicle.spec_wheels ~= nil and vehicle.spec_wheels.wheels or nil
    local mainNode = vehicle.components ~= nil and vehicle.components[1] ~= nil and vehicle.components[1].node or nil
    if wheels == nil or mainNode == nil or dt <= 0 then
        return
    end
    spec.hubs = spec.hubs or {}
    local bodyX, _, bodyZ = localDirectionToWorld(mainNode, 0, 0, 1)
    trackPoint(spec.hubs, "body", mainNode, bodyX, bodyZ, dt)
    local now = g_currentMission ~= nil and g_currentMission.time or 0
    for i, wheel in ipairs(wheels) do
        local node = wheel.repr        -- steers with the wheel but does not spin
        if node ~= nil then
            -- the point measured is still the repr node; only the direction
            -- comes from the physics (the model node's z only as a fallback)
            local dirX, _, dirZ = wheelRollDirection(wheel)
            if dirX == nil then
                dirX, _, dirZ = localDirectionToWorld(node, 0, 0, 1)
            end
            trackPoint(spec.hubs, i, node, dirX, dirZ, dt)
            -- remember when the wheel last touched down, for the landing grace
            local hub = spec.hubs[i]
            local grounded = wheel.physics ~= nil and wheel.physics.hasGroundContact == true
            if grounded and not hub.grounded then
                hub.groundedAt = now
            end
            hub.grounded = grounded
        end
    end
end


-- A wheel's ground speed, calibrated. Measuring position change over the frame
-- time read about 8% fast on the server (Surfin's log, 2026-10-24: every wheel
-- -7..-8% while cruising), because the game's server positions only move when
-- the physics steps; the game itself reads speed from the physics engine
-- instead (getLocalLinearVelocity, Vehicle.lua:1878-1882). So the main body is
-- measured the same way as the hubs and compared with the game's physics speed;
-- the ratio corrects every hub, keeping the left/right differences in turns.
local function hubGroundSpeed(vehicle, spec, wheelIndex)
    local hub = spec.hubs ~= nil and spec.hubs[wheelIndex] or nil
    if hub == nil then
        return nil
    end
    local body = spec.hubs.body
    local physicsSpeed = math.abs(vehicle.lastSpeedSmoothed or 0)
    if body ~= nil and body.speed > 0.0001 then
        return hub.speed * (physicsSpeed / body.speed)
    end
    return hub.speed
end


-- Enhanced Vehicle's diff locks and drive mode, if that mod is installed. It
-- keeps them on the vehicle (FS25_EnhancedVehicle.lua: vData.is[1] front lock,
-- [2] rear lock, [3] 0 = 2WD, 1 = 4WD, 2 = front-wheel drive). Nil when absent.
function DriveTune.getEnhancedVehicleState(vehicle)
    local vData = vehicle.vData
    if type(vData) ~= "table" or type(vData.is) ~= "table" then
        return nil
    end
    return { frontLock = vData.is[1] == true, rearLock = vData.is[2] == true, driveMode = vData.is[3] }
end


-- A wheel that just touched down is ignored for this long (ms). In the air it
-- spins up freely, and the game's smoothed wheel speed still reads high for a
-- moment after landing, while contact is already back on: on the TerraTrac
-- Lexion that made track rollers bounce up to 203% "slip" (Surfin's LiveData
-- session, 2026-10-24).
DriveTune.LANDING_GRACE = 500


-- Which wheels drive the same track: wheel index -> group key ("track1", ...).
-- A real track is one rigid belt, so its rollers are judged together. The game
-- attaches track wheels after our onPostLoad, so this is built on first use and
-- retried until the tracks are there.
local function getTrackGroups(vehicle, spec)
    if spec.trackGroups ~= nil then
        return spec.trackGroups
    end
    local wheels = vehicle.spec_wheels ~= nil and vehicle.spec_wheels.wheels or nil
    local crawlers = vehicle.spec_crawlers ~= nil and vehicle.spec_crawlers.crawlers or nil
    if wheels == nil or crawlers == nil or #crawlers == 0 then
        return nil
    end
    local indexOf = {}
    for i, wheel in ipairs(wheels) do
        indexOf[wheel] = i
    end
    local groups, found = {}, false
    for c, crawler in ipairs(crawlers) do
        for _, wheelData in ipairs(crawler.wheels or {}) do
            local index = wheelData.wheel ~= nil and indexOf[wheelData.wheel] or nil
            if index ~= nil then
                groups[index] = "track" .. c
                found = true
            end
        end
    end
    if found then
        spec.trackGroups = groups
        return groups
    end
    return nil
end


-- Slip of each wheel (index -> e.g. 0.3 = 30%), and the highest one.
-- Wheels are judged in groups where they cannot really turn independently:
--   * rollers of the same track (one rigid belt), and
--   * both wheels of an axle Enhanced Vehicle has LOCKED (a locked axle forces
--     equal speeds, so in a turn the inside wheel scrubs; that is not spin).
-- A group compares its average rim speed with its average ground speed. Only
-- wheels on the ground and past the landing grace count.
local function measureSlip(vehicle)
    local spec = DriveTune.getSpec(vehicle)
    local wheels = vehicle.spec_wheels ~= nil and vehicle.spec_wheels.wheels or nil
    if spec == nil or wheels == nil or spec.hubs == nil or spec.base == nil or spec.base.wheels == nil then
        return 0, {}
    end

    local ev = DriveTune.getEnhancedVehicleState(vehicle)
    local locked = { front = ev ~= nil and ev.frontLock, rear = ev ~= nil and ev.rearLock }
    local trackGroups = getTrackGroups(vehicle, spec) or {}
    local now = g_currentMission ~= nil and g_currentMission.time or 0

    local groups = {}       -- key -> { wheel = sum, ground = sum, n = count, members = { index, ... } }
    for i, wheel in ipairs(wheels) do
        local physics = wheel.physics
        local hub = spec.hubs[i]
        local ground = hubGroundSpeed(vehicle, spec, i)
        local stock = spec.base.wheels[i]
        local settled = hub ~= nil and hub.grounded and (now - (hub.groundedAt or now)) >= DriveTune.LANDING_GRACE
        if physics ~= nil and physics.netInfo ~= nil and ground ~= nil and stock ~= nil and settled then
            local side = stock.isRear and "rear" or "front"
            local key
            if locked[side] then
                key = side
            elseif trackGroups[i] ~= nil then
                key = trackGroups[i]
            else
                key = i                 -- on its own
            end
            local g = groups[key]
            if g == nil then
                g = { wheel = 0, ground = 0, n = 0, members = {} }
                groups[key] = g
            end
            g.wheel = g.wheel + math.abs(physics.netInfo.lastSpeedSmoothed or 0)
            g.ground = g.ground + ground
            g.n = g.n + 1
            table.insert(g.members, i)
        end
    end

    local highest, perWheel = 0, {}
    for _, g in pairs(groups) do
        local wheelAvg, groundAvg = g.wheel / g.n, g.ground / g.n
        local slip = (wheelAvg - groundAvg) / math.max(groundAvg, DriveTune.TC_MIN_SPEED)
        for _, i in ipairs(g.members) do
            perWheel[i] = slip
        end
        highest = math.max(highest, slip)
    end
    return highest, perWheel
end


-- On-screen messages while driving: "Wheelspin" (traction control off, wheels
-- past 30% slip) and "Traction control active" (it is cutting power). Tried for
-- everyone and removed (Surfin, 2026-10-23: they would get annoying); now only shown
-- when the player's own settings file turns them on (DriveTuneSettings.lua), for
-- Surfin's testing and stream. Uses the game's blinking warning, as for "start the
-- engine first" (BaseMission.lua:980); each call keeps it up for WARNING_TIME ms,
-- so calling it every frame holds it on screen while the condition lasts.
DriveTune.WARNING_TIME = 500
DriveTune.TC_ACTIVE_BELOW = 0.95     -- "active" once more than 5% throttle is being held back

local function showWarning(textKey)
    if g_dedicatedServer ~= nil then
        return   -- 0.9.14.3 (F12): no screen on a dedicated server
    end
    if g_currentMission ~= nil and g_currentMission.showBlinkingWarning ~= nil then
        g_currentMission:showBlinkingWarning(g_i18n:getText(textKey), DriveTune.WARNING_TIME)
    end
end


-- -------------------------------------------------------------
-- 0.9.14.3 (plan F9): the warnings for a player driving on another PC
-- -------------------------------------------------------------
-- The server measures; the driver's PC shows (SoTractionWarningEvent.lua).
-- Sent a little more often than a warning lasts, so it stays up while the
-- condition lasts. Log lines on both PCs at most every LOG_INTERVAL per
-- vehicle, so the two logs can be compared (STEP 5 check 10).
DriveTune.REMOTE_WARNING_INTERVAL = 400   -- ms, under WARNING_TIME (500)
DriveTune.REMOTE_WARNING_LOG_INTERVAL = 10000   -- ms

local function warningName(kind)
    local key = StoreOptionsTractionWarningEvent ~= nil and StoreOptionsTractionWarningEvent.TEXT_KEYS[kind] or nil
    return key ~= nil and (g_i18n:hasText(key) and g_i18n:getText(key) or key) or tostring(kind)
end


-- Server: the connection of the player driving this vehicle on ANOTHER PC,
-- or nil. In single player and for the host's own driving the controlling
-- connection is the local one (stream 0, Server.lua :213), so this is nil
-- there and nothing changes. Traction control vehicles only.
function DriveTune.getRemoteDriver(vehicle)
    if not vehicle.isServer or StoreOptionsTractionWarningEvent == nil or not DriveTune.hasTractionControl(vehicle)
        or vehicle.getIsControlled == nil or not vehicle:getIsControlled() or vehicle.getOwnerConnection == nil then
        return nil
    end
    local connection = vehicle:getOwnerConnection()
    if connection == nil or connection:getIsLocal() then
        return nil
    end
    return connection
end


-- Server: send one warning to the remote driver, at most every REMOTE_WARNING_INTERVAL.
local function sendRemoteWarning(vehicle, spec, connection, kind)
    local now = g_time or 0
    if spec.remoteWarningAt ~= nil and spec.remoteWarningKind == kind
        and now - spec.remoteWarningAt < DriveTune.REMOTE_WARNING_INTERVAL then
        return
    end
    spec.remoteWarningAt = now
    spec.remoteWarningKind = kind
    connection:sendEvent(StoreOptionsTractionWarningEvent.new(vehicle, kind))
    spec.remoteWarningSent = (spec.remoteWarningSent or 0) + 1
    if spec.remoteWarningLogAt == nil or now - spec.remoteWarningLogAt >= DriveTune.REMOTE_WARNING_LOG_INTERVAL then
        print(string.format("%s %s: traction warning '%s' sent to the driving player's PC (%d sent since the last line)",
            DriveTuneConfig.TAG, tostring(vehicle.configFileName), warningName(kind), spec.remoteWarningSent))
        spec.remoteWarningLogAt = now
        spec.remoteWarningSent = 0
    end
end


-- The driver's PC: a warning arrived from the server. Shown only when this
-- player is in that vehicle and turned the messages on (as in single player).
function DriveTune.onRemoteTractionWarning(vehicle, kind)
    local spec = DriveTune.getSpec(vehicle)
    local textKey = StoreOptionsTractionWarningEvent.TEXT_KEYS[kind]
    if spec == nil or textKey == nil then
        return
    end
    local current = g_localPlayer ~= nil and g_localPlayer.getCurrentVehicle ~= nil and g_localPlayer:getCurrentVehicle() or nil
    local wanted = DriveTuneSettings ~= nil and DriveTuneSettings.showTractionMessages == true
    local shown = wanted and current == vehicle and g_dedicatedServer == nil
    if shown then
        showWarning(textKey)
    end
    local now = g_time or 0
    spec.remoteWarningGot = (spec.remoteWarningGot or 0) + 1
    if spec.remoteWarningLogAt == nil or now - spec.remoteWarningLogAt >= DriveTune.REMOTE_WARNING_LOG_INTERVAL then
        local how = shown and "shown"
            or (not wanted and "not shown (messages are off in your DriveTune settings.xml)")
            or "not shown (you are not in that vehicle)"
        print(string.format("%s %s: traction warning '%s' from the server: %s (%d received since the last line)",
            DriveTuneConfig.TAG, tostring(vehicle.configFileName), warningName(kind), how, spec.remoteWarningGot))
        spec.remoteWarningLogAt = now
        spec.remoteWarningGot = 0
    end
end


-- Every frame on the server: work out how much throttle to let through.
function DriveTune:onUpdate(dt, isActiveForInput, isActiveForInputIgnoreSelection, isSelected)
    -- 0.9.15.0: the weight guard and timed checks (every PC, SoWeight.lua)
    if SoWeight ~= nil and self.soWeightState ~= nil then
        SoWeight.tick(self, dt)
    end
    if not self.isServer then
        return
    end
    local spec = DriveTune.getSpec(self)
    if spec == nil then
        return
    end

    -- 0.9.14.3 (F9): a player on another PC driving a traction-control vehicle.
    local remote = DriveTune.getRemoteDriver(self)

    -- Keep each wheel's hub ground speed current while anyone is in the vehicle
    -- (so dtSlipInfo works on any vehicle) or traction control is on. When
    -- tracking stops, forget the old positions so the next start is clean.
    -- (0.9.14.3: "anyone" now includes a player driving on another PC.)
    if isActiveForInputIgnoreSelection == true or spec.tcEnabled or remote ~= nil then
        updateHubSpeeds(self, spec, dt)
    else
        spec.hubs = nil
    end

    if not DriveTune.hasTractionControl(self) then
        spec.tcThrottle = 1
        return
    end

    local showMessages = DriveTuneSettings ~= nil and DriveTuneSettings.showTractionMessages
        and isActiveForInputIgnoreSelection == true

    -- Measure only when needed: traction control is on, or the messages are
    -- switched on and the player is sitting in this vehicle.
    -- (0.9.14.3: a remote driver gets them sent; their own PC decides whether to show.)
    if not spec.tcEnabled then
        spec.tcThrottle = 1
        if (showMessages or remote ~= nil) and measureSlip(self) > DriveTune.TC_SLIP_THRESHOLD then
            if showMessages then
                showWarning("DT_warning_wheelspin")
            end
            if remote ~= nil then
                sendRemoteWarning(self, spec, remote, StoreOptionsTractionWarningEvent.WHEELSPIN)
            end
        end
        return
    end

    local slip = measureSlip(self)

    local target = 1
    if slip > DriveTune.TC_SLIP_THRESHOLD then
        target = math.max(DriveTune.TC_MIN_THROTTLE, 1 - (slip - DriveTune.TC_SLIP_THRESHOLD) * DriveTune.TC_CUT_PER_SLIP)
    end

    if target < spec.tcThrottle then
        -- cut quickly
        spec.tcThrottle = spec.tcThrottle + (target - spec.tcThrottle) * math.min(dt / DriveTune.TC_CUT_TIME, 1)
    else
        -- restore gently
        spec.tcThrottle = math.min(target, spec.tcThrottle + dt / DriveTune.TC_RESTORE_TIME)
    end

    if spec.tcThrottle < DriveTune.TC_ACTIVE_BELOW then
        if showMessages then
            showWarning("DT_warning_tractionActive")
        end
        if remote ~= nil then
            sendRemoteWarning(self, spec, remote, StoreOptionsTractionWarningEvent.TRACTION_ACTIVE)
        end
    end
end


-- Our layer on the game's controlVehicle (Motorized.lua:2781), which receives
-- the final throttle every frame (WheelsUtil.lua:458). Everything else passes
-- straight through unchanged.
function DriveTune:controlVehicle(superFunc, acceleratorPedal, ...)
    local spec = DriveTune.getSpec(self)
    if spec ~= nil and spec.tcThrottle ~= nil and spec.tcThrottle < 1 then
        acceleratorPedal = acceleratorPedal * spec.tcThrottle
    end
    return superFunc(self, acceleratorPedal, ...)
end


-- Multiplayer join: the server tells a joining player whether traction control
-- and the party trick are on for each vehicle. Both sides must write and read
-- the same things in the same order.
function DriveTune:onWriteStream(streamId, connection)
    local spec = DriveTune.getSpec(self)
    streamWriteBool(streamId, spec ~= nil and spec.tcEnabled == true)
    streamWriteBool(streamId, spec ~= nil and spec.partyEnabled == true)
    -- 0.9.14.2: what the vehicle has paid (Paid mode), for the player's workshop "+$"
    SoSettings.writePaidToStream(self, streamId)
end

function DriveTune:onReadStream(streamId, connection)
    local tcEnabled = streamReadBool(streamId)
    local partyEnabled = streamReadBool(streamId)
    local spec = DriveTune.getSpec(self)
    if spec ~= nil then
        spec.tcEnabled = tcEnabled
        spec.partyEnabled = partyEnabled
    end
    SoSettings.readPaidFromStream(self, streamId)
end


-- Copies the untouched stock engine values. Read once, before we change anything.
local function captureBase(motor)
    if motor == nil or motor.torqueCurve == nil then
        return nil
    end

    local base = {}

    -- The torque curve: each point's rpm and its torque (already x torqueScale).
    base.torque = {}
    for _, keyframe in ipairs(motor.torqueCurve.keyframes or {}) do
        if keyframe.time ~= nil then
            table.insert(base.torque, { rpm = keyframe.time, value = motor.torqueCurve:get(keyframe.time) })
        end
    end
    if #base.torque == 0 then
        return nil
    end

    -- Values the game worked out from the curve once, in VehicleMotor.new.
    -- PowerConsumer reads peakMotorPower to decide if an implement is too heavy.
    base.peakMotorTorque = motor.peakMotorTorque or 0
    base.peakMotorPower = motor.peakMotorPower or 0          -- kW
    base.maxClutchTorque = motor.maxClutchTorque or 5

    -- Engine "feel": flywheel inertia and internal friction (damping).
    base.rotInertia = motor:getRotInertia()
    base.dampingFullThrottle = motor.dampingRateFullThrottle
    base.dampingZeroThrottleClutchEngaged = motor.dampingRateZeroThrottleClutchEngaged
    base.dampingZeroThrottleClutchDisengaged = motor.dampingRateZeroThrottleClutchDisengaged

    -- Speed and gearing. The *Origin fields are the real stock values: the game
    -- copies them back into the live fields on every direction change
    -- (VehicleMotor:setTransmissionDirection, VehicleMotor.lua:2355).
    base.maxRpm = motor.maxRpm
    base.minRpm = motor.minRpm
    base.maxForwardSpeed = motor.maxForwardSpeedOrigin or motor.maxForwardSpeed       -- m/s
    base.maxBackwardSpeed = motor.maxBackwardSpeedOrigin or motor.maxBackwardSpeed    -- m/s
    base.minForwardGearRatio = motor.minForwardGearRatioOrigin                       -- CVT only
    base.maxForwardGearRatio = motor.maxForwardGearRatioOrigin
    base.minBackwardGearRatio = motor.minBackwardGearRatioOrigin
    base.maxBackwardGearRatio = motor.maxBackwardGearRatioOrigin
    base.forwardGearRatios = nil                                                     -- gearbox only
    if motor.forwardGears ~= nil then
        base.forwardGearRatios = {}
        for i, gear in ipairs(motor.forwardGears) do
            base.forwardGearRatios[i] = gear.ratio
        end
    end
    base.backwardGearRatios = nil
    if motor.backwardGears ~= nil then
        base.backwardGearRatios = {}
        for i, gear in ipairs(motor.backwardGears) do
            base.backwardGearRatios[i] = gear.ratio
        end
    end
    base.brakeForce = motor.brakeForce
    -- applySpeed recomputes this for new gears; kept so Off can put it back (0.9.6.0).
    base.maxClutchSpeedDifference = motor.maxClutchSpeedDifference

    -- rpm of peak torque and of peak power, for the spreadsheet's gear ratio.
    local points = {}
    for i, point in ipairs(base.torque) do
        points[i] = { rpm = point.rpm, torque = point.value }
    end
    base.maxTorqueRpm = DriveTuneMath.maxTorqueRpm(points)
    base.maxPowerRpm = (motor.peakMotorPowerRotSpeed or 0) * 30 / math.pi

    return base
end


-- Cruise control limits are set by Drivable from the STOCK speed before we get
-- here (Drivable.lua:185-191), so they are captured separately.
local function captureCruiseControl(vehicle, base)
    local drivable = vehicle.spec_drivable
    if drivable ~= nil and drivable.cruiseControl ~= nil then
        base.ccMaxSpeed = drivable.cruiseControl.maxSpeed                -- km/h
        base.ccMaxSpeedReverse = drivable.cruiseControl.maxSpeedReverse  -- km/h
    end
end


-- Rebuilds the engine at `factor` x stock power.
local function applyPower(motor, base, factor)
    -- A new curve built the same way Motorized:loadMotor builds the original
    -- (Motorized.lua:1533-1555). Multiplying every point by the factor is the
    -- same as multiplying torqueScale in the XML: same shape, same peak rpm.
    local curve = AnimCurve.new(linearInterpolator1)
    for _, point in ipairs(base.torque) do
        curve:addKeyframe({ point.value * factor, time = point.rpm })
    end
    motor.torqueCurve = curve

    motor.peakMotorTorque = base.peakMotorTorque * factor
    motor.peakMotorPower = base.peakMotorPower * factor

    motor.maxClutchTorque = math.max(base.maxClutchTorque, motor.peakMotorTorque * DriveTune.CLUTCH_HEADROOM)

    -- Inertia and damping grow with torque, so the engine revs up and settles
    -- at the same pace as stock instead of flaring and dropping sharply. The
    -- game's own default inertia is peak torque / 600 (VehicleMotor.lua:276),
    -- which is why the Fendt Mole's big engines got heavier flywheels for free;
    -- the Mole also raised damping 4.5 -> 15.8 by hand. We scale both together.
    motor:setRotInertia(base.rotInertia * factor)
    motor.dampingRateFullThrottle = base.dampingFullThrottle * factor
    motor.dampingRateZeroThrottleClutchEngaged = base.dampingZeroThrottleClutchEngaged * factor
    motor.dampingRateZeroThrottleClutchDisengaged = base.dampingZeroThrottleClutchDisengaged * factor
end


-- The fastest overall ratio a gear set can reach: its smallest gear times the
-- fastest forward gear group (groups multiply every gear, VehicleMotor.lua:2408;
-- the game's own calculatePhysicalMaximumSpeed leaves groups out).
local function fastestGearboxRatio(gearRatios, gearGroups)
    if gearRatios == nil or #gearRatios == 0 then
        return nil
    end
    local smallest = math.huge
    for _, ratio in ipairs(gearRatios) do
        if ratio > 0 then
            smallest = math.min(smallest, ratio)
        end
    end
    local groupMultiplier = 1
    if gearGroups ~= nil and #gearGroups > 0 then
        groupMultiplier = math.huge
        for _, group in ipairs(gearGroups) do
            if group.ratio > 0 then
                groupMultiplier = math.min(groupMultiplier, group.ratio)
            end
        end
        if groupMultiplier == math.huge then
            groupMultiplier = 1
        end
    end
    if smallest == math.huge then
        return nil
    end
    return smallest * groupMultiplier
end


-- The forward top speed (m/s) for `speedFactor` x stock, after the 100 mph cap
-- and rounding to whole mph (DriveTuneMath.roundTopSpeed), plus the factor that actually achieves.
local function speedTarget(base, speedFactor)
    local targetFwd = DriveTuneMath.roundTopSpeed(math.min(base.maxForwardSpeed * speedFactor, DriveTuneMath.MAX_SPEED_MS))
    return targetFwd, targetFwd / base.maxForwardSpeed
end


-- Rebuilds speed, gearing and cruise control for `speedFactor` x stock top
-- speed (the brakes are set in applyTuneParts since 0.9.15.7). Returns the speed factor actually achieved (after the 100 mph cap).
local function applySpeed(vehicle, motor, base, speedFactor, savegame, isLive)
    local targetFwd, achieved = speedTarget(base, speedFactor)
    if achieved <= 1.0001 then
        return 1
    end
    -- Reverse rises by the same proportion as forward (Surfin, 2026-10-23). The
    -- game always fills maxBackwardSpeed in (VehicleMotor.lua:221), but if it
    -- ever didn't, reverse is left exactly as it was.
    local targetBwd = base.maxBackwardSpeed
    if targetBwd ~= nil and targetBwd > 0 then
        targetBwd = DriveTuneMath.roundTopSpeed(math.min(targetBwd * achieved, DriveTuneMath.MAX_SPEED_MS))
    else
        targetBwd = nil
    end

    local function scaleFor(stockMinRatio, targetMs)
        return DriveTuneMath.gearScaleFor(stockMinRatio, base.maxTorqueRpm, base.maxPowerRpm, base.maxRpm, targetMs)
    end

    -- ---- forward gearing ----
    if base.minForwardGearRatio ~= nil then
        -- CVT: only the fast end of the ratio band moves. The slow end (max
        -- ratio) stays stock, so crawling and field work are untouched.
        local scale = scaleFor(base.minForwardGearRatio, targetFwd)
        motor.minForwardGearRatioOrigin = base.minForwardGearRatio * scale
        motor.maxForwardGearRatioOrigin = base.maxForwardGearRatio
    elseif base.forwardGearRatios ~= nil then
        -- Gearbox: every gear moves by the same amount, like fitting a taller
        -- final drive, so the steps between gears stay as the maker built them.
        local scale = scaleFor(fastestGearboxRatio(base.forwardGearRatios, motor.gearGroups), targetFwd)
        if base.backwardGearRatios == nil and base.minBackwardGearRatio == nil and targetBwd ~= nil then
            -- No reverse gears of its own: reverse uses these same gears, so
            -- one scale has to serve both directions.
            scale = math.min(scale, scaleFor(fastestGearboxRatio(base.forwardGearRatios, motor.gearGroups), targetBwd))
        end
        for i, ratio in ipairs(base.forwardGearRatios) do
            motor.forwardGears[i].ratio = ratio * scale
        end
    end

    -- ---- reverse gearing ----
    if targetBwd ~= nil then
        if base.minBackwardGearRatio ~= nil then
            local scale = scaleFor(base.minBackwardGearRatio, targetBwd)
            motor.minBackwardGearRatioOrigin = base.minBackwardGearRatio * scale
            motor.maxBackwardGearRatioOrigin = base.maxBackwardGearRatio
        elseif base.backwardGearRatios ~= nil then
            local scale = scaleFor(fastestGearboxRatio(base.backwardGearRatios, motor.gearGroups), targetBwd)
            for i, ratio in ipairs(base.backwardGearRatios) do
                motor.backwardGears[i].ratio = ratio * scale
            end
        end
    end

    -- ---- speed limits ----
    motor.maxForwardSpeedOrigin = targetFwd
    if targetBwd ~= nil then
        motor.maxBackwardSpeedOrigin = targetBwd
    end
    -- Copies the Origin values into the live ones, respecting the direction
    -- the vehicle is currently set to drive in.
    motor:setTransmissionDirection(motor.transmissionDirection or 1)

    -- The clutch slips until the wheels reach a speed worked out from minRpm
    -- and the gear ratios (VehicleMotor.lua:103-122); recompute it for the new gears.
    local slipSpeed = 0
    for _, gears in ipairs({ motor.forwardGears, motor.backwardGears }) do
        for _, gear in ipairs(gears or {}) do
            if gear.ratio ~= nil and gear.ratio > 0 then
                slipSpeed = math.max(slipSpeed, base.minRpm / gear.ratio * math.pi / 30)
            end
        end
    end
    motor.maxClutchSpeedDifference = slipSpeed

    -- ---- cruise control ----
    local drivable = vehicle.spec_drivable
    if drivable ~= nil and drivable.cruiseControl ~= nil and base.ccMaxSpeed ~= nil then
        local cc = drivable.cruiseControl
        local reverseAchieved = 1
        if targetBwd ~= nil then
            reverseAchieved = targetBwd / base.maxBackwardSpeed
        end
        -- Both travel the network as a single byte, so never above 255 km/h.
        cc.maxSpeed = math.min(255, math.max(1, MathUtil.round(base.ccMaxSpeed * achieved)))
        if base.ccMaxSpeedReverse ~= nil then
            cc.maxSpeedReverse = math.min(255, math.max(1, MathUtil.round(base.ccMaxSpeedReverse * reverseAchieved)))
        end

        -- Drivable already restored the saved cruise speeds, but clamped them to
        -- the STOCK limit. Read them again so a saved 70 km/h survives a reload;
        -- a brand new vehicle starts at its new maximum, as a stock one would.
        local speed, speedReverse = cc.maxSpeed, cc.maxSpeedReverse
        if savegame ~= nil and savegame.xmlFile ~= nil then
            speed = savegame.xmlFile:getValue(savegame.key .. ".drivable#cruiseControl", speed)
            speedReverse = savegame.xmlFile:getValue(savegame.key .. ".drivable#cruiseControlReverse", speedReverse)
        elseif isLive then
            -- switched back on from the settings menu: keep the player's own setting
            speed, speedReverse = cc.speed or speed, cc.speedReverse or speedReverse
        end
        vehicle:setCruiseControlMaxSpeed(speed, speedReverse)
    end

    return achieved
end


-- Puts the stock gearing, speed limits, brakes and cruise control back: the
-- reverse of applySpeed, for switching engine tuning off while playing
-- (0.9.6.0). Every value comes from what captureBase saved before we changed
-- anything.
local function restoreSpeed(vehicle, motor, base)
    if base.minForwardGearRatio ~= nil then
        motor.minForwardGearRatioOrigin = base.minForwardGearRatio
        motor.maxForwardGearRatioOrigin = base.maxForwardGearRatio
    elseif base.forwardGearRatios ~= nil and motor.forwardGears ~= nil then
        for i, ratio in ipairs(base.forwardGearRatios) do
            if motor.forwardGears[i] ~= nil then
                motor.forwardGears[i].ratio = ratio
            end
        end
    end
    if base.minBackwardGearRatio ~= nil then
        motor.minBackwardGearRatioOrigin = base.minBackwardGearRatio
        motor.maxBackwardGearRatioOrigin = base.maxBackwardGearRatio
    elseif base.backwardGearRatios ~= nil and motor.backwardGears ~= nil then
        for i, ratio in ipairs(base.backwardGearRatios) do
            if motor.backwardGears[i] ~= nil then
                motor.backwardGears[i].ratio = ratio
            end
        end
    end

    motor.maxForwardSpeedOrigin = base.maxForwardSpeed
    if base.maxBackwardSpeed ~= nil then
        motor.maxBackwardSpeedOrigin = base.maxBackwardSpeed
    end
    motor:setTransmissionDirection(motor.transmissionDirection or 1)

    if base.maxClutchSpeedDifference ~= nil then
        motor.maxClutchSpeedDifference = base.maxClutchSpeedDifference
    end
    motor.brakeForce = base.brakeForce

    local drivable = vehicle.spec_drivable
    if drivable ~= nil and drivable.cruiseControl ~= nil and base.ccMaxSpeed ~= nil then
        local cc = drivable.cruiseControl
        cc.maxSpeed = base.ccMaxSpeed
        if base.ccMaxSpeedReverse ~= nil then
            cc.maxSpeedReverse = base.ccMaxSpeedReverse
        end
        -- the player's own setting, cut down to the stock maximum
        vehicle:setCruiseControlMaxSpeed(math.min(cc.speed or cc.maxSpeed, cc.maxSpeed),
            math.min(cc.speedReverse or cc.maxSpeedReverse or cc.maxSpeed, cc.maxSpeedReverse or cc.maxSpeed))
    end
end


-- Stock chassis values: each wheel's grip and whether it sits ahead of or
-- behind its body's centre of mass, the bodies' centres of mass, and the
-- steering slowdown setting.
local function captureChassis(vehicle, base)
    base.wheels = {}
    local wheelsSpec = vehicle.spec_wheels
    local mainNode = vehicle.components ~= nil and vehicle.components[1] ~= nil and vehicle.components[1].node or nil
    if wheelsSpec ~= nil and wheelsSpec.wheels ~= nil and mainNode ~= nil then
        -- Front or rear is judged against the MAIN body's balance point. Judging
        -- each wheel against its own body part failed on the Lexion 8900 (Surfin,
        -- 2026-10-24): its rear wheels hang on a separate axle body whose balance
        -- point is at its own centre, so all 6 wheels counted as "front".
        local _, _, mainComZ = getCenterOfMass(mainNode)
        for i, wheel in ipairs(wheelsSpec.wheels) do
            local physics = wheel.physics
            local refNode = wheel.driveNode or wheel.repr
            if physics ~= nil and refNode ~= nil and physics.frictionScale ~= nil then
                -- where this wheel sits along the main body (+z = forward)
                local _, _, z = localToLocal(refNode, mainNode, 0, 0, 0)
                base.wheels[i] = {
                    frictionScale = physics.frictionScale,
                    maxLatStiffness = physics.maxLatStiffness,
                    maxLongStiffness = physics.maxLongStiffness,
                    forcePointRatio = physics.forcePointRatio,
                    isRear = z < mainComZ,
                }
            end
        end
    end

    -- Centre of mass: the MAIN body only (component 1), as the Fendt Mole does.
    -- Lowering it on every body part made the modded Pickled Kubota M7 bounce
    -- and fly out of the world on Sport and Race (Surfin, 2026-10-23): its front
    -- axle is a separate 1,000 kg part on a joint with its balance point exactly
    -- at the pivot, and moving that point down makes the joint fight itself.
    -- 0.9.15.0: the stock balance point and weight are captured by SoWeight
    -- (the one owner of both); base.components[1] IS its stock table, so the
    -- weight guard always reads the same numbers.
    base.components = {}
    if SoWeight ~= nil then
        local ok, stock = pcall(SoWeight.capture, vehicle)
        if not ok then
            Logging.error("%s %s: weight capture failed: %s", DriveTuneConfig.TAG, tostring(vehicle.configFileName), tostring(stock))
        elseif stock ~= nil then
            base.components[1] = stock.main
        end
    end

    local drivable = vehicle.spec_drivable
    if drivable ~= nil then
        base.speedRotScale = drivable.speedRotScale
    end
end


-- Which chassis Auto picks, from the speed (before Auto's 60 mph limit) and
-- the power applied.
local function autoChassisLevel(speedFactor, powerFactor)
    local level = "stock"
    if speedFactor > DriveTune.AUTO_RACE_ABOVE then
        level = "race"
    elseif speedFactor > DriveTune.AUTO_SPORT_ABOVE then
        level = "sport"
    end
    if level == "stock" and powerFactor >= DriveTune.AUTO_POWER_SPORT then
        level = "sport"
    end
    return level
end


-- How far below the wheel's centre the tyre's sideways push should act on this
-- wheel, as a share of its radius (the game's forcePointRatio). Worked out from
-- stock values only: the push sits at positionY + deltaY - radius x ratio on the
-- body (VehicleDebug.lua:1851), and the balance point at its stock height minus
-- the chassis' comDrop. Never less than the maker's own ratio, so a vehicle
-- whose push is already low enough is not touched. Wheels on a body part of
-- their own (a pivoting front axle) keep the maker's: only the main body is
-- lowered, and a pivoting axle can't lean it.
-- 0.9.15.13: except when the body has no wheels of its own (JCB Fastrac). It is
-- not lowered (SoWeight.hangsOnAxles), so the maker's push point, low down, rolled
-- it over at about 2.5 g with Race grip (Surfin 2026-12-19). There the push is moved
-- UP to HANG_PUSH_BELOW under the balance point, also under the maker's ratio.
local function pushRatio(vehicle, base, index, chassis)
    local stock = base.wheels[index]
    local wheel = vehicle.spec_wheels.wheels[index]
    local physics = wheel.physics
    local main = base.components ~= nil and base.components[1] or nil
    if main == nil or main.y == nil or physics.positionY == nil or physics.radius == nil or physics.radius <= 0 then
        return stock.forcePointRatio
    end
    if wheel.node ~= vehicle.components[1].node then
        local pushBelow = chassis.pushBelow or chassis.hangPushBelow
        local mass = vehicle.soMassStock
        if pushBelow == nil or SoWeight == nil or mass == nil or not SoWeight.hangsOnAxles(vehicle, mass) then
            return stock.forcePointRatio
        end
        local y = SoWeight.axleHeightOnBody(vehicle, mass, wheel.node, physics.positionY + (physics.deltaY or 0))
        if y == nil then
            return stock.forcePointRatio
        end
        return math.max(0, math.min((y - (main.y - DriveTune.HANG_PUSH_BELOW)) / physics.radius, DriveTune.MAX_PUSH_RATIO))
    end
    if chassis.pushBelow == nil then
        return stock.forcePointRatio
    end
    local pushY = main.y - chassis.comDrop - chassis.pushBelow
    local ratio = (physics.positionY + (physics.deltaY or 0) - pushY) / physics.radius
    return math.max(stock.forcePointRatio, math.min(ratio, DriveTune.MAX_PUSH_RATIO))
end


-- True for a body that hangs between tilting axles. Only known on the server
-- (the joints' data is not on a joined player's PC), where the physics runs.
function DriveTune.hangsOnAxles(vehicle)
    return SoWeight ~= nil and SoWeight.hangsOnAxles ~= nil and vehicle.soMassStock ~= nil
        and SoWeight.hangsOnAxles(vehicle, vehicle.soMassStock)
end


-- Applies one chassis level (or the party trick), always calculated from the
-- stock values, so applying "stock" puts everything back exactly as it was.
local function applyChassis(vehicle, base, chassis)
    if chassis == DriveTune.CHASSIS.race and DriveTune.hangsOnAxles(vehicle) then
        chassis = DriveTune.CHASSIS.sport   -- see HANG_PUSH_BELOW
    end
    -- ---- tyre grip ----
    local wheelsSpec = vehicle.spec_wheels
    for i, stock in pairs(base.wheels) do
        local physics = wheelsSpec.wheels[i].physics
        local grip = stock.isRear and chassis.rearGrip or chassis.frontGrip
        physics.frictionScale = stock.frictionScale * grip
        -- a Mole (SoMolePreset.lua) sets its own values as they are, not x stock
        local gripAbs = stock.isRear and chassis.rearGripAbs or chassis.frontGripAbs
        if gripAbs ~= nil then
            physics.frictionScale = gripAbs
        end
        physics.maxLatStiffness = stock.maxLatStiffness * chassis.sideStiffness
        if stock.maxLongStiffness ~= nil then
            physics.maxLongStiffness = stock.maxLongStiffness * (chassis.longStiffness or 1)
        end
        -- The game re-sends a wheel's grip to physics whenever this flag is set
        -- (WheelPhysics.lua:941 -> updateTireFriction).
        physics.isFrictionDirty = true

        -- ---- lean: where the sideways push acts ----
        -- Physics runs on the server only; the flag makes the game re-send the
        -- wheel (WheelPhysics.lua:700-701 -> updateBase :430-432), the same way
        -- SoWeight lengthens the springs.
        if vehicle.isServer and stock.forcePointRatio ~= nil then
            local ratio = pushRatio(vehicle, base, i, chassis)
            if math.abs((physics.forcePointRatio or 0) - ratio) > 1e-6 then
                physics.forcePointRatio = ratio
                physics.isPositionDirty = true
            end
        end
    end

    -- ---- centre of mass and weight: main body only (see captureChassis) ----
    -- 0.9.15.0: SoWeight sets both from the stock values: weight x massFactor,
    -- balance point lower by comDrop and back by comBack (the vehicle's forward
    -- is +z), then the ballast on top (PLAN_WEIGHT 2.4).
    if SoWeight ~= nil then
        local ok, err = pcall(SoWeight.apply, vehicle, chassis)
        if not ok then
            Logging.error("%s %s: weight could not be applied: %s", DriveTuneConfig.TAG, tostring(vehicle.configFileName), tostring(err))
        end
    end

    -- ---- quicker steering at speed ----
    -- Drivable slows how fast the wheels turn as speed rises:
    -- factor = 1 / (speed x speedRotScale + 0.7) (Drivable.lua:541). Dividing
    -- speedRotScale by steerQuick makes the steering about that much quicker at
    -- high speed while leaving low-speed steering untouched.
    local drivable = vehicle.spec_drivable
    if drivable ~= nil and base.speedRotScale ~= nil then
        drivable.speedRotScale = base.speedRotScale / chassis.steerQuick
    end
end


-- Where the sideways push acts against the main body's balance point, front and
-- rear wheels apart, for the log: "below" = leans outward, "ABOVE" = inward.
-- Same formula as the game's own check (VehicleDebug.lua:1851).
function DriveTune.leanText(vehicle)
    local spec = DriveTune.getSpec(vehicle)
    local main = vehicle.components ~= nil and vehicle.components[1] or nil
    if not vehicle.isServer or spec == nil or spec.base == nil or main == nil or vehicle.spec_wheels == nil then
        return nil
    end
    local _, comY, _ = getCenterOfMass(main.node)
    local function side(isRear)
        local count, below, stockRatio, ratio, ownPart, stockBelow = 0, 0, 0, 0, 0, 0
        local hangs = SoWeight ~= nil and vehicle.soMassStock ~= nil and SoWeight.hangsOnAxles(vehicle, vehicle.soMassStock)
        for i, stock in pairs(spec.base.wheels) do
            local wheel = vehicle.spec_wheels.wheels[i]
            local physics = wheel ~= nil and wheel.physics or nil
            if stock.isRear == isRear and physics ~= nil and stock.forcePointRatio ~= nil and wheel.node ~= nil
                and physics.positionY ~= nil and physics.radius ~= nil then
                local y = physics.positionY + (physics.deltaY or 0)
                if wheel.node ~= main.node then
                    ownPart = ownPart + 1
                    y = hangs and SoWeight.axleHeightOnBody(vehicle, vehicle.soMassStock, wheel.node, y) or nil
                end
                if y ~= nil then
                    count = count + 1
                    below = below + comY - (y - physics.radius * physics.forcePointRatio)
                    stockBelow = stockBelow + comY - (y - physics.radius * stock.forcePointRatio)
                    stockRatio = stockRatio + stock.forcePointRatio
                    ratio = ratio + physics.forcePointRatio
                end
            end
        end
        if count == 0 then
            return ownPart > 0 and "kept (axle is its own part), not measured against" or "none"
        end
        below = below / count * 100
        return string.format("%.2f -> %.2f, %.0f cm %s%s", stockRatio / count, ratio / count, math.abs(below), below >= 0 and "below" or "ABOVE",
            ownPart > 0 and string.format(" (maker's push %.0f cm below)", stockBelow / count * 100) or "")
    end
    return string.format("lean: side push front %s / rear %s the balance point%s", side(false), side(true),
        spec.chassisLevel == "race" and DriveTune.hangsOnAxles(vehicle) and "; body hangs on its axles, Race uses Sport's grip" or "")
end


-- The chassis this vehicle should have right now (a Mole's own table, or the
-- chosen level). The ONE lookup used when the tune is applied and when the
-- party trick is switched off.
function DriveTune.currentChassis(spec)
    if spec.presetChassis ~= nil then
        return spec.presetChassis
    end
    return DriveTune.CHASSIS[spec.chassisLevel] or DriveTune.CHASSIS.stock
end


-- ============================================================
-- The party trick (secret climb mode, LAlt+C)
-- ============================================================

-- Only real vehicles making more than 1,000 hp with DriveTune applied.
function DriveTune.hasPartyTrick(vehicle)
    local spec = DriveTune.getSpec(vehicle)
    if spec == nil or spec.base == nil or spec.base.peakMotorPower == nil then
        return false
    end
    if vehicle.propertyState == VehiclePropertyState.SHOP_CONFIG then
        return false
    end
    -- not on a Mole: it would replace the Mole's grip, weight and balance point
    if spec.presetChassis ~= nil then
        return false
    end
    local hp = DriveTuneMath.kwToHp(spec.base.peakMotorPower) * (spec.powerFactor or 1)
    return hp > DriveTune.PARTY_TRICK_MIN_HP
end


-- Switches the party trick on or off. Off puts back exactly the vehicle's own
-- Chassis level and top speed. noEventSend: see setTractionControl.
function DriveTune.setPartyTrick(vehicle, isEnabled, noEventSend)
    local spec = DriveTune.getSpec(vehicle)
    if spec == nil or spec.base == nil or spec.partyEnabled == isEnabled then
        return
    end
    spec.partyEnabled = isEnabled
    local motor = vehicle.spec_motorized ~= nil and vehicle.spec_motorized.motor or nil

    if isEnabled then
        applyChassis(vehicle, spec.base, DriveTune.PARTY_TRICK)
        -- Top speed: the vehicle's current one, but never more than 70 mph.
        if motor ~= nil and motor.maxForwardSpeedOrigin ~= nil then
            spec.partySavedForwardSpeed = motor.maxForwardSpeedOrigin
            motor.maxForwardSpeedOrigin = math.min(motor.maxForwardSpeedOrigin, DriveTune.PARTY_TRICK_MAX_SPEED_MS)
            motor:setTransmissionDirection(motor.transmissionDirection or 1)
        end
    else
        applyChassis(vehicle, spec.base, DriveTune.currentChassis(spec))
        if motor ~= nil and spec.partySavedForwardSpeed ~= nil then
            motor.maxForwardSpeedOrigin = spec.partySavedForwardSpeed
            motor:setTransmissionDirection(motor.transmissionDirection or 1)
            spec.partySavedForwardSpeed = nil
        end
    end

    DriveTuneToggleEvent.sendEvent(vehicle, DriveTuneToggleEvent.PARTY_TRICK, isEnabled, noEventSend)
end


-- Called by DriveTuneToggleEvent when a switch arrives over the network.
function DriveTune.setFeature(vehicle, feature, isEnabled, noEventSend)
    if feature == DriveTuneToggleEvent.TRACTION then
        DriveTune.setTractionControl(vehicle, isEnabled, noEventSend)
    elseif feature == DriveTuneToggleEvent.PARTY_TRICK then
        DriveTune.setPartyTrick(vehicle, isEnabled, noEventSend)
    end
end


-- A gearbox copies the engaged gear's ratio into the motor only when it shifts
-- (VehicleMotor:applyTargetGear, gameSource2 VehicleMotor.lua :1122-1133), so
-- the gear you're in kept its old ratio until the next shift: switched back On,
-- Surfin's Farmall stayed at 15 mph until he got out and back in (2026-11-08).
-- Refresh it the same way the game does. A CVT re-reads its range every frame
-- (:1155-1162) and manual-clutch mode every frame too (:1312-1328), so they
-- need nothing.
local function refreshGear(motor)
    if motor ~= nil and motor.currentGears ~= nil and motor.gearShiftMode ~= VehicleMotor.SHIFT_MODE_MANUAL_CLUTCH then
        local gear = motor.gear ~= nil and motor.currentGears[motor.gear] or nil
        if gear ~= nil and gear.ratio ~= nil and motor.getGearRatioMultiplier ~= nil then
            motor.minGearRatio = gear.ratio * motor:getGearRatioMultiplier()
            motor.maxGearRatio = motor.minGearRatio
        end
    end
end


-- After a live change: the new engine goes to physics, and the LAlt+T / LAlt+C
-- keys come and go with the chassis.
local function sendToGame(vehicle)
    if vehicle.updateMotorProperties ~= nil and vehicle.spec_motorized ~= nil and vehicle.spec_motorized.motorizedNode ~= nil then
        vehicle:updateMotorProperties()
    end
    if vehicle.requestActionEventUpdate ~= nil then
        vehicle:requestActionEventUpdate()
    end
end


-- The same tools for SoMolePreset.lua, so the Mole can live in its own file.
DriveTune.tools = {
    applyPower = applyPower,
    applySpeed = applySpeed,
    restoreSpeed = restoreSpeed,
    applyChassis = applyChassis,
    refreshGear = refreshGear,
    sendToGame = sendToGame,
}


-- ============================================================
-- Applying the tune, or taking it off (0.9.6.0)
-- ============================================================
-- isOn = engine tuning is On in the settings. At load (isLive false) this
-- only ever changes a vehicle that has a tune, exactly as before 0.9.6.0.
-- Switched from the settings menu (isLive true) it rebuilds the engine from
-- the stock values captured at load, either way: power and chassis are always
-- calculated from stock (applyPower / applyChassis), top speed has
-- restoreSpeed for the way back. Then the new engine is sent to physics,
-- which otherwise only happens when a vehicle is added to the world
-- (Motorized:updateMotorProperties, Motorized.lua:2038-2043).
--
-- The shop's preview vehicle only has to REPORT the tuned figures for the
-- info panel (DriveTuneShop.lua). It is a live physics object, but the shop
-- never runs the driving code that holds the parking brake, so a physically
-- tuned engine (+400% and up) rolled it across the shop floor (Surfin,
-- 2026-10-23). In the shop we work the numbers out but change nothing.
local function applyTuneParts(vehicle, isOn, savegame, isLive)
    local spec = DriveTune.getSpec(vehicle)
    if spec == nil or spec.base == nil or spec.tune == nil then
        return
    end
    local base, tune = spec.base, spec.tune
    local motor = vehicle.spec_motorized ~= nil and vehicle.spec_motorized.motor or nil
    local isShopPreview = vehicle.propertyState == VehiclePropertyState.SHOP_CONFIG

    -- The party trick sits on top of the chassis and speed; take it off first.
    if isLive and spec.partyEnabled then
        DriveTune.setPartyTrick(vehicle, false)
    end

    -- A Mole replaces our power, top speed and chassis rows (SoMolePreset.lua).
    if SoMole ~= nil and SoMole.applyTune(vehicle, spec, motor, isOn, savegame, isLive) then
        return
    end

    -- ---- engine power ----
    local powerFactor = isOn and tune.powerFactor or 1
    if not isShopPreview and motor ~= nil and (powerFactor ~= 1 or (isLive and (spec.powerFactor or 1) ~= 1)) then
        applyPower(motor, base, powerFactor)
    end
    spec.powerFactor = powerFactor

    -- ---- top speed ----
    local wasFaster = (spec.speedFactor or 1) > 1
    local speedFactor = 1
    if isOn and tune.speedFactor > 1 and base.maxForwardSpeed ~= nil and base.maxForwardSpeed > 0 then
        if isShopPreview then
            local _, achieved = speedTarget(base, tune.speedFactor)
            speedFactor = achieved > 1.0001 and achieved or 1
        elseif motor ~= nil then
            speedFactor = applySpeed(vehicle, motor, base, tune.speedFactor, savegame, isLive)
        end
    elseif isLive and wasFaster and not isShopPreview and motor ~= nil then
        restoreSpeed(vehicle, motor, base)
    end
    spec.speedFactor = speedFactor

    -- How hard this vehicle was pushed, before Auto's 60 mph limit (0.9.15.7).
    -- The brakes and Auto chassis follow this figure, so limiting the speed
    -- takes away neither grip nor brakes. For a speed chosen by hand it is
    -- simply the speed reached.
    local pushFactor = 1
    if isOn and base.maxForwardSpeed ~= nil and base.maxForwardSpeed > 0 then
        local _, achieved = speedTarget(base, tune.fullSpeedFactor or tune.speedFactor)
        pushFactor = achieved > 1.0001 and achieved or 1
    end

    -- ---- brakes: in proportion to that (Surfin, 2026-10-23) ----
    if not isShopPreview and motor ~= nil and base.brakeForce ~= nil
        and (pushFactor > 1 or (isLive and (spec.pushFactor or 1) > 1)) then
        motor.brakeForce = base.brakeForce * pushFactor
    end
    spec.pushFactor = pushFactor

    if isLive and not isShopPreview then
        refreshGear(motor)
    end

    -- ---- chassis ----
    local oldLevel = spec.chassisLevel or "stock"
    local level = "stock"
    if isOn then
        level = tune.chassisMode
        if level == "auto" then
            level = autoChassisLevel(pushFactor, powerFactor)
        end
    end
    spec.chassisLevel = level
    if not isShopPreview and (level ~= "stock" or (isLive and oldLevel ~= "stock")) then
        applyChassis(vehicle, base, DriveTune.currentChassis(spec))
    end

    -- Traction control only exists on Sport and Race.
    if not DriveTune.hasTractionControl(vehicle) then
        spec.tcEnabled = false
        spec.tcThrottle = 1
    end

    if isLive and not isShopPreview then
        sendToGame(vehicle)
    end
end


function DriveTune.applyTune(vehicle, isOn, savegame, isLive)
    applyTuneParts(vehicle, isOn, savegame, isLive)
    -- 0.9.15.0: the ballast follows the power just applied (Auto), on every
    -- path above (stock chassis, shop preview). Worked out from
    -- the stock values, so running it after applyChassis changes nothing twice.
    if SoWeight ~= nil and vehicle.soMassStock ~= nil then
        local ok, err = pcall(SoWeight.apply, vehicle, nil, isLive)
        if not ok then
            Logging.error("%s %s: weight could not be applied: %s", DriveTuneConfig.TAG, tostring(vehicle.configFileName), tostring(err))
        end
    end
end


-- onPostLoad: every specialization has finished loading, so the engine and the
-- chosen configurations are all there.
function DriveTune:onPostLoad(savegame)
    local spec = DriveTune.getSpec(self)
    if spec == nil then
        return
    end

    if not DriveTune.printedSummary then
        DriveTune.printedSummary = true
        print(string.format("%s shop rows were added to %d store items with an engine", DriveTuneConfig.TAG, DriveTuneConfig.storeItemCount))
    end

    local motor = self.spec_motorized ~= nil and self.spec_motorized.motor or nil
    if spec.base == nil then
        spec.base = captureBase(motor)
        if spec.base ~= nil then
            captureCruiseControl(self, spec.base)
            captureChassis(self, spec.base)
        end
    end
    if spec.base == nil then
        return
    end
    local base = spec.base

    -- ---- the chosen tune (0.9.6.0: worked out even while engine tuning is
    -- switched Off in the settings, so switching it On again finds it) ----
    local powerItem = DriveTuneConfig.getChosenItem(self, "dtPower")
    local levelFactor = powerItem ~= nil and powerItem.dtFactor or 1
    local stockHp = DriveTuneMath.kwToHp(base.peakMotorPower)
    local tune = { powerFactor = 1, speedFactor = 1 }
    if levelFactor ~= 1 then
        tune.powerFactor = DriveTuneMath.cappedFactor(levelFactor, stockHp)
    end
    local speedItem = DriveTuneConfig.getChosenItem(self, "dtSpeed")
    tune.speedMode = speedItem ~= nil and speedItem.saveId or "auto"
    if tune.speedMode == "auto" then
        tune.speedFactor = DriveTuneMath.autoSpeedLimited(tune.powerFactor, base.maxForwardSpeed)
        tune.fullSpeedFactor = DriveTuneMath.autoSpeedFactor(tune.powerFactor)
    elseif speedItem ~= nil and speedItem.dtSpeedFactor ~= nil then
        -- a fixed percentage chosen in the shop: +10% ... +200%
        tune.speedFactor = speedItem.dtSpeedFactor
    end
    local chassisItem = DriveTuneConfig.getChosenItem(self, "dtChassis")
    tune.chassisMode = chassisItem ~= nil and chassisItem.saveId or "auto"
    spec.tune = tune
    -- Anything to switch? (Auto chassis on an untuned engine stays stock.)
    spec.hasTune = tune.powerFactor ~= 1 or tune.speedFactor > 1.0001
        or (tune.chassisMode ~= "auto" and tune.chassisMode ~= "stock")
        or (SoMole ~= nil and SoMole.getPreset(self) ~= nil)

    local isOn = SoSettings == nil or SoSettings.isEngineOn()
    DriveTune.applyTune(self, isOn, savegame, false)
    local speedMode, chassisMode = tune.speedMode, tune.chassisMode
    -- 0.9.15.0: the Ballast row's load line (real vehicles only)
    if SoWeight ~= nil and self.soWeightState ~= nil then
        SoWeight.onLoaded(self)
    end

    if not isOn and spec.hasTune and self.propertyState ~= VehiclePropertyState.SHOP_CONFIG then
        print(string.format("%s %s: engine tuning is Off in the settings, kept at stock (its choice is remembered)",
            DriveTuneConfig.TAG, tostring(self.configFileName)))
    end

    -- The shop's preview vehicle reloads on every click; only log real vehicles.
    -- (a Mole already wrote its own line)
    if self.propertyState ~= VehiclePropertyState.SHOP_CONFIG and spec.presetChassis == nil
        and (spec.powerFactor ~= 1 or spec.speedFactor ~= 1 or spec.chassisLevel ~= "stock") then
        local unit = g_i18n:getSpeedMeasuringUnit()
        local rearWheels, frontWheels = 0, 0
        for _, wheel in pairs(base.wheels) do
            if wheel.isRear then
                rearWheels = rearWheels + 1
            else
                frontWheels = frontWheels + 1
            end
        end
        -- 0.9.15.7: says so when Auto was held at 60 mph, and the brakes used
        local limitText = ""
        if (spec.pushFactor or 1) > spec.speedFactor + 0.001 then
            limitText = string.format(" LIMITED from %d", math.floor(g_i18n:getSpeed(base.maxForwardSpeed * spec.pushFactor * 3.6) + 0.5))
        end
        print(string.format("%s %s: power x%.2f = %d hp (stock %d) | speed %s x%.2f = %d %s%s (stock %d), top ratio %s | brakes x%.2f | chassis %s -> %s (%d front / %d rear wheels)",
            DriveTuneConfig.TAG, tostring(self.configFileName),
            spec.powerFactor, math.floor(stockHp * spec.powerFactor + 0.5), math.floor(stockHp + 0.5),
            speedMode, spec.speedFactor,
            math.floor(g_i18n:getSpeed(base.maxForwardSpeed * spec.speedFactor * 3.6) + 0.5), unit, limitText,
            math.floor(g_i18n:getSpeed(base.maxForwardSpeed * 3.6) + 0.5),
            tostring(motor.minForwardGearRatioOrigin and string.format("%.2f", motor.minForwardGearRatioOrigin) or "gearbox"),
            spec.pushFactor or 1,
            chassisMode, spec.chassisLevel, frontWheels, rearWheels))
        if spec.chassisLevel ~= "stock" then
            local ok, leanText = pcall(DriveTune.leanText, self)
            if not ok or leanText ~= nil then
                print(string.format("%s %s: %s", DriveTuneConfig.TAG, tostring(self:getName()), tostring(leanText)))
            end
        end
    end
end


-- ============================================================
-- Public: slip report for other mods (FS25_LiveData)
-- ============================================================
-- DriveTune's per-wheel, turn-corrected slip, for FS25_LiveData's live feed
-- and watcher (Surfin, 2026-10-24). Returns nil when there is nothing to report,
-- else { highest = 0.3, wheels = { [wheel index] = 0.3 or nil } } as fractions
-- (0.3 = 30%); a missing wheel was not judged (e.g. no ground contact).
-- Hub speeds are only tracked while someone sits in the vehicle or traction
-- control is on, which is exactly when LiveData asks (the vehicle you drive).
function DriveTune.getSlipReport(vehicle)
    local spec = vehicle ~= nil and DriveTune.getSpec(vehicle) or nil
    if spec == nil or spec.hubs == nil then
        return nil
    end
    local highest, perWheel = measureSlip(vehicle)
    -- 0.9.15.0: the ballast on this vehicle, so a slip test can be read against the weight
    local weightInfo = vehicle.soWeightState ~= nil and vehicle.soWeightState.info or nil
    return { highest = highest, wheels = perWheel, ballastKg = weightInfo ~= nil and weightInfo.addKg or 0 }
end


-- ============================================================
-- Console: dtSlipInfo (diagnostics)
-- ============================================================
-- Prints every wheel of the vehicle you are sitting in: tyre or track, front or
-- rear, ground contact, the wheel's rim speed, the ground speed at its hub and
-- the resulting slip, plus Enhanced Vehicle's diff locks and drive mode if that
-- mod is installed. Speeds in km/h. (Surfin, 2026-10-24)
local DRIVE_MODE_NAMES = { [0] = "2WD", [1] = "4WD", [2] = "front-wheel drive" }

function DriveTune:consoleSlipInfo()
    local vehicle = g_localPlayer ~= nil and g_localPlayer:getCurrentVehicle() or nil
    if vehicle == nil then
        return "[DriveTune] get into a vehicle first"
    end
    local wheels = vehicle.spec_wheels ~= nil and vehicle.spec_wheels.wheels or nil
    if wheels == nil or #wheels == 0 then
        return "[DriveTune] this vehicle has no wheels"
    end

    local spec = DriveTune.getSpec(vehicle)
    local trackWheels = DriveTune.getTrackWheels(vehicle)
    local highest, perWheel = measureSlip(vehicle)

    local weightInfo = vehicle.soWeightState ~= nil and vehicle.soWeightState.info or nil
    print(string.format("[DriveTune] slip info: %s | vehicle %.1f km/h | chassis %s | ballast %d kg | traction control %s | highest slip %+.0f%%%s",
        tostring(vehicle.configFileName), math.abs(vehicle.lastSpeedSmoothed or 0) * 3600,
        spec ~= nil and tostring(spec.chassisLevel) or "?",
        math.floor((weightInfo ~= nil and weightInfo.addKg or 0) + 0.5),
        DriveTune.hasTractionControl(vehicle) and (spec.tcEnabled and "on" or "off") or "n/a",
        highest * 100,
        vehicle.isServer and "" or " (client: wheel data may be missing)"))

    local ev = DriveTune.getEnhancedVehicleState(vehicle)
    if ev ~= nil then
        print(string.format("  Enhanced Vehicle: front diff lock %s | rear diff lock %s | drive mode %s",
            ev.frontLock and "ON" or "off", ev.rearLock and "ON" or "off",
            DRIVE_MODE_NAMES[ev.driveMode] or tostring(ev.driveMode)))
    else
        print("  Enhanced Vehicle: not installed (or not on this vehicle)")
    end

    for i, wheel in ipairs(wheels) do
        local physics = wheel.physics
        if physics ~= nil and physics.netInfo ~= nil then
            local side = "?"
            if spec ~= nil and spec.base ~= nil and spec.base.wheels ~= nil and spec.base.wheels[i] ~= nil then
                side = spec.base.wheels[i].isRear and "rear" or "front"
            end
            local ground = spec ~= nil and hubGroundSpeed(vehicle, spec, i) or nil
            local slipText = perWheel[i] ~= nil and string.format("%+5.0f%%", perWheel[i] * 100) or "  n/a"
            -- TEMPORARY check for the 0.9.10.1 direction fix (remove once tested):
            -- angle between the model node's z (the old direction) and the
            -- physics roll direction, ignoring forward/back. About 0 on a normal
            -- wheel, about 90 on the BiG M 450's rear wheels.
            local nodeText = "  n/a"
            local newX, _, newZ = wheelRollDirection(wheel)
            if newX ~= nil and wheel.repr ~= nil then
                local oldX, _, oldZ = localDirectionToWorld(wheel.repr, 0, 0, 1)
                local lengths = math.sqrt(oldX * oldX + oldZ * oldZ) * math.sqrt(newX * newX + newZ * newZ)
                if lengths > 0.0001 then
                    local cosine = math.min(math.abs(oldX * newX + oldZ * newZ) / lengths, 1)
                    nodeText = string.format("%3.0f deg", math.deg(math.acos(cosine)))
                end
            end
            print(string.format("  wheel %d  %-5s %-5s contact=%-5s  wheel %5.1f km/h  ground %5.1f km/h  slip %s  (game's own %3.0f%%)  model node off by %s  steer %+4.0f deg",
                i, trackWheels[wheel] and "track" or "tyre", side, tostring(physics.hasGroundContact == true),
                math.abs(physics.netInfo.lastSpeedSmoothed or 0) * 3600, ground ~= nil and ground * 3600 or 0,
                slipText, (physics.netInfo.slip or 0) * 100, nodeText, math.deg(physics.steeringAngle or 0)))
        end
    end
    return string.format("[DriveTune] %d wheels listed", #wheels)
end


-- Console: soLean 20 - tries another lean on every Sport and Race vehicle at
-- once: the tyres' side push at least 20 cm below the balance point. Until the
-- game is closed (nothing is saved). soLean off = the makers' own; soLean alone
-- shows the vehicle you are in. Single player, host or dedicated server only.
function DriveTune:consoleLean(arg)
    if g_server == nil then
        return "[DriveTune] soLean: only on the server / host (the lean is physics)"
    end
    local function nowText()
        local value = DriveTune.CHASSIS.race.pushBelow
        return value ~= nil and string.format("%.0f cm", value * 100) or "off"
    end
    if arg ~= nil then
        local value = tonumber(arg)
        if string.lower(arg) ~= "off" and (value == nil or value < 1 or value > 60) then
            return "[DriveTune] soLean: give centimetres from 1 to 60, for example soLean 13, or soLean off"
        end
        value = value ~= nil and value / 100 or nil
        DriveTune.CHASSIS.sport.pushBelow = value
        DriveTune.CHASSIS.race.pushBelow = value
        if SoMole ~= nil then
            SoMole.PUSH_BELOW = value
        end
        DriveTune.HANG_PUSH_BELOW = value or DriveTune.HANG_PUSH_BELOW
        local count = 0
        for _, vehicle in pairs(g_currentMission.vehicleSystem.vehicles) do
            local spec = DriveTune.getSpec(vehicle)
            if spec ~= nil and spec.base ~= nil and spec.base.wheels ~= nil and not spec.partyEnabled
                and (spec.chassisLevel == "sport" or spec.chassisLevel == "race" or spec.presetChassis ~= nil) then
                if spec.presetChassis ~= nil then
                    spec.presetChassis.pushBelow = value   -- a Mole (0.9.15.13)
                end
                applyChassis(vehicle, spec.base, DriveTune.currentChassis(spec))
                count = count + 1
            end
        end
        print(string.format("[DriveTune] soLean %s: %d Sport / Race / Mole vehicle(s) changed (not saved)", nowText(), count))
    end
    local vehicle = g_localPlayer ~= nil and g_localPlayer:getCurrentVehicle() or nil
    local text = vehicle ~= nil and DriveTune.leanText(vehicle) or nil
    if text ~= nil then
        print(string.format("[DriveTune] %s: %s", tostring(vehicle:getName()), text))
    end
    return string.format("[DriveTune] soLean: Race and Sport at %s%s", nowText(), text ~= nil and ("; " .. text) or "")
end

addConsoleCommand("soLean", "Store Options: how far below the balance point Sport and Race tyres push in turns, 1 to 60 cm, or off (try-out, not saved)", "consoleLean", DriveTune)
addConsoleCommand("dtSlipInfo", "DriveTune: list every wheel's speed and slip for the vehicle you are in", "consoleSlipInfo", DriveTune)
