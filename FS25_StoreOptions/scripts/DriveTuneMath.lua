-- =============================================================
-- DriveTuneMath.lua  -  the spreadsheet's formulas, and nothing else
-- =============================================================
-- Source: "FS19 torqueScale, HP and Speed calculator" (Jens Ejvinsson, 2019;
-- peak interpolation by Stegei @ Giants). The game's own VehicleMotor.new
-- (VehicleMotor.lua:233-272) computes peak power the same way, so numbers from
-- here match what the engine really produces in game.
--
-- No game objects are touched in this file, so every function can be checked
-- against the spreadsheet by hand (see tools/check_drivetune_math.py).
--
-- Units used throughout:
--   torque  kN*m   (what the game's torque curve holds after torqueScale)
--   rpm     revolutions per minute
--   power   kW     (kN*m x rad/s)
--   speed   m/s    (the game's internal unit; km/h = m/s x 3.6)
-- =============================================================

DriveTuneMath = {}

-- Metric horsepower per kW. The spreadsheet's 1.35962161.
DriveTuneMath.HP_PER_KW = 1.35962161

-- The power ceiling Surfin chose: no level may push an engine past this.
DriveTuneMath.MAX_HP = 8000

-- The top-speed ceiling: exactly 100 mph, in m/s. 160 km/h was 99.4 mph, which
-- made the speedometer flicker between 99 and 100 at the limit (Surfin, 2026-10-23).
-- 0.62137 is the game's own km/h -> mph factor (I18N:getSpeed). Above roughly
-- this, collisions, trailers and the AI helper misbehave in FS25 physics, and
-- cruise control speeds travel the network as a single byte (max 255 km/h).
DriveTuneMath.MAX_SPEED_MS = (100 / 0.62137) / 3.6

-- Auto's own, lower ceiling: 60 mph (97 km/h), in m/s (Surfin, 2026-12-19).
-- A speed chosen by hand in the shop may still go up to MAX_SPEED_MS.
DriveTuneMath.AUTO_MAX_SPEED_MS = (60 / 0.62137) / 3.6


-- Rounds a top speed (m/s) to a whole number of mph, the same on every PC.
-- A vehicle held at its limit wobbles a little above and below it; a limit of
-- 77.6 mph keeps crossing the 77.5 rounding line, so the speedometer flickers
-- between 77 and 78. Until 0.9.15.14 each PC rounded in the unit its player had
-- picked: the server (km/h) and Surfin (mph) got different speeds, 70 km/h and 43 mph.
-- Some whole mph sit on that line in km/h (60 mph = 96.56), so those get a hair
-- extra, at most 0.35 mph: steady on both speedometers. Only ever up: the shop
-- cuts decimals off, so 59.9 would read 59.
DriveTuneMath.MPH_PER_KMH = 0.62137     -- the game's own (I18N:getSpeed)
DriveTuneMath.STEADY_MARGIN_KMH = 0.25  -- at least this far from an xx.5 km/h line (77.6 mph, 0.16 km/h off it, flickered)

function DriveTuneMath.roundTopSpeed(speedMs)
    if speedMs == nil or speedMs <= 0 then
        return speedMs
    end
    local mph = math.floor(speedMs * 3.6 * DriveTuneMath.MPH_PER_KMH + 0.5)
    local kmh = mph / DriveTuneMath.MPH_PER_KMH
    for step = 0, 7 do
        local try = (mph + step * 0.05) / DriveTuneMath.MPH_PER_KMH
        if math.abs(try - math.floor(try) - 0.5) >= DriveTuneMath.STEADY_MARGIN_KMH then
            kmh = try
            break
        end
    end
    return kmh / 3.6
end


function DriveTuneMath.kwToHp(kw)
    return kw * DriveTuneMath.HP_PER_KW
end

function DriveTuneMath.hpToKw(hp)
    return hp / DriveTuneMath.HP_PER_KW
end


-- Peak power of a torque curve given as a list of { rpm = ..., torque = ... },
-- sorted by rpm. Between two points the torque is a straight line, so
-- torque x rpm is a parabola whose top can fall BETWEEN the points; the
-- spreadsheet's hidden column W finds it with
--     rpm* = (rpm1*t0 - rpm0*t1) / (2*(t0 - t1)),  clamped to [rpm0, rpm1].
-- Returns peak power in kW and the rpm it happens at.
function DriveTuneMath.peakPower(points)
    local bestProduct, bestRpm = 0, 0

    if #points == 1 then
        bestProduct = points[1].rpm * points[1].torque
        bestRpm = points[1].rpm
    end

    for i = 2, #points do
        local p0, p1 = points[i - 1], points[i]
        local rpm, torque
        if math.abs(p0.torque - p1.torque) > 0.0001 then
            rpm = (p1.rpm * p0.torque - p0.rpm * p1.torque) / (2 * (p0.torque - p1.torque))
            rpm = math.min(math.max(rpm, p0.rpm), p1.rpm)
            -- torque on the straight line between the two points, at that rpm
            torque = p0.torque + (rpm - p0.rpm) / (p1.rpm - p0.rpm) * (p1.torque - p0.torque)
        else
            -- flat segment: the spreadsheet (W8) and the game (VehicleMotor.lua:253)
            -- both take the left end here; we match them so our hp equals theirs
            rpm, torque = p0.rpm, p0.torque
        end
        if rpm * torque > bestProduct then
            bestProduct, bestRpm = rpm * torque, rpm
        end
    end

    -- rpm -> rad/s is x pi/30
    return bestProduct * math.pi / 30, bestRpm
end


-- The spreadsheet's main formula (cell D18): which torqueScale makes a curve
-- of NORMALISED points ({ normRpm, normTorque }) deliver targetHp at maxRpm.
function DriveTuneMath.torqueScaleForHp(targetHp, normPoints, maxRpm)
    local points = {}
    for i, p in ipairs(normPoints) do
        points[i] = { rpm = p.normRpm * maxRpm, torque = p.normTorque }
    end
    local unitKw = DriveTuneMath.peakPower(points)   -- peak with torqueScale = 1
    if unitKw <= 0 then
        return nil
    end
    return DriveTuneMath.hpToKw(targetHp) / unitKw
end


-- How much a power level may really multiply this engine: the level's factor,
-- but never past MAX_HP. A 517 hp engine at x16 would make 8,272 hp, so it is
-- held at 8000 / 517 = x15.47 instead.
function DriveTuneMath.cappedFactor(levelFactor, stockHp)
    if stockHp == nil or stockHp <= 0 then
        return levelFactor
    end
    return math.max(1, math.min(levelFactor, DriveTuneMath.MAX_HP / stockHp))
end


-- Gear ratio that reaches speedMs (m/s) with the engine at rpm. Same formula
-- as the spreadsheet's speed calculator (F40-F42) with speed already in m/s.
function DriveTuneMath.gearRatioFor(rpm, speedMs)
    if speedMs == nil or speedMs <= 0 then
        return nil
    end
    return (rpm * math.pi / 30) / speedMs
end


-- The spreadsheet's recommended ratio (F43): the average of the ratios that
-- reach top speed at max-torque rpm, max-power rpm and maxRpm. Gearing this
-- way puts top speed near the engine's strongest rpm instead of at redline.
function DriveTuneMath.recommendedGearRatio(maxTorqueRpm, maxPowerRpm, maxRpm, speedMs)
    local a = DriveTuneMath.gearRatioFor(maxTorqueRpm, speedMs)
    local b = DriveTuneMath.gearRatioFor(maxPowerRpm, speedMs)
    local c = DriveTuneMath.gearRatioFor(maxRpm, speedMs)
    if a == nil or b == nil or c == nil then
        return nil
    end
    return (a + b + c) / 3
end


-- Torque curve point list -> the rpm where torque is highest (the first one,
-- if the curve is flat on top). Spreadsheet column X34's "rpm at max torque".
function DriveTuneMath.maxTorqueRpm(points)
    local bestRpm, bestTorque = nil, -math.huge
    for _, p in ipairs(points) do
        if p.torque > bestTorque then
            bestRpm, bestTorque = p.rpm, p.torque
        end
    end
    return bestRpm
end


-- How much to multiply a gear ratio so the driveline reaches targetMs the
-- spreadsheet's way. Returns 1 when the stock gearing already gets there
-- (gearing is only ever made taller, never shorter), else a number below 1.
--   stockMinRatio: the vehicle's fastest overall ratio (top gear x top group, or a CVT's min ratio)
function DriveTuneMath.gearScaleFor(stockMinRatio, maxTorqueRpm, maxPowerRpm, maxRpm, targetMs)
    if stockMinRatio == nil or stockMinRatio <= 0 then
        return 1
    end
    local wanted = DriveTuneMath.recommendedGearRatio(maxTorqueRpm, maxPowerRpm, maxRpm, targetMs)
    if wanted == nil or wanted >= stockMinRatio then
        return 1
    end
    return wanted / stockMinRatio
end


-- Auto top speed (decided 2026-10-23): speed grows with the quarter power of
-- the power gain. x4 power -> x1.41 speed, matching the Fendt Mole's 63 -> 88 km/h.
function DriveTuneMath.autoSpeedFactor(powerFactor)
    if powerFactor == nil or powerFactor <= 1 then
        return 1
    end
    return powerFactor ^ 0.25
end


-- The same, but held at AUTO_MAX_SPEED_MS (0.9.15.7). A vehicle its maker
-- already built faster than that keeps its own speed: never below 1.
--   stockMs: the vehicle's own top speed in m/s
function DriveTuneMath.autoSpeedLimited(powerFactor, stockMs)
    local full = DriveTuneMath.autoSpeedFactor(powerFactor)
    if stockMs == nil or stockMs <= 0 then
        return full
    end
    return math.max(1, math.min(full, DriveTuneMath.AUTO_MAX_SPEED_MS / stockMs))
end
