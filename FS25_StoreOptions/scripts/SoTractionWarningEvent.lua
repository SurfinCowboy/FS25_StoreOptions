-- =============================================================
-- SoTractionWarningEvent.lua  -  the slip warning, to the driving player's PC (0.9.14.3)
-- =============================================================
-- Multiplayer plan F9 (PLAN_MP_0.9.14.md). Traction control measures wheel
-- slip where the physics runs: on the server (DriveTune:onUpdate). The two
-- on-screen warnings it can show - "Wheelspin" (traction control off, wheels
-- past 30% slip) and "Traction control active" (it is holding power back) -
-- used to appear only on the server's own screen, so a joined player driving
-- never saw them.
--
-- Now the server sends this small message to the DRIVER's PC only (the
-- connection that controls the vehicle, Object:getOwnerConnection, set by
-- the game's VehicleEnterRequestEvent :45). It is sent at most every
-- DriveTune.REMOTE_WARNING_INTERVAL ms while the condition lasts; each one
-- keeps the warning up for DriveTune.WARNING_TIME ms there, so it stays on
-- while the wheels slip and goes away soon after.
--
-- The driver's PC shows it only if that player turned the messages on in
-- their own DriveTune settings file (modSettings, DriveTuneSettings.lua) -
-- the same rule as in single player. Off is the default for everyone.
--
-- Server -> player only. Read must match write exactly (guide 10).
-- Class name starts with the mod name, so it can't clash with another mod.
-- =============================================================

StoreOptionsTractionWarningEvent = {}
local StoreOptionsTractionWarningEvent_mt = Class(StoreOptionsTractionWarningEvent, Event)

InitEventClass(StoreOptionsTractionWarningEvent, "StoreOptionsTractionWarningEvent")

-- Kinds. Never renumber: they travel over the network.
StoreOptionsTractionWarningEvent.WHEELSPIN = 1
StoreOptionsTractionWarningEvent.TRACTION_ACTIVE = 2
StoreOptionsTractionWarningEvent.KIND_BITS = 2

-- The text each kind shows (translation_en.xml).
StoreOptionsTractionWarningEvent.TEXT_KEYS = {
    [StoreOptionsTractionWarningEvent.WHEELSPIN] = "DT_warning_wheelspin",
    [StoreOptionsTractionWarningEvent.TRACTION_ACTIVE] = "DT_warning_tractionActive",
}


-- The game builds an empty event first when one arrives, then fills it in readStream.
function StoreOptionsTractionWarningEvent.emptyNew()
    return Event.new(StoreOptionsTractionWarningEvent_mt)
end


function StoreOptionsTractionWarningEvent.new(vehicle, kind)
    local self = StoreOptionsTractionWarningEvent.emptyNew()
    self.vehicle = vehicle
    self.kind = kind
    return self
end


-- Sending side (the server): which vehicle, which warning.
function StoreOptionsTractionWarningEvent:writeStream(streamId, connection)
    NetworkUtil.writeNodeObject(streamId, self.vehicle)
    streamWriteUIntN(streamId, self.kind, StoreOptionsTractionWarningEvent.KIND_BITS)
end


-- Receiving side (the driver's PC): read in the same order, then act on it.
function StoreOptionsTractionWarningEvent:readStream(streamId, connection)
    self.vehicle = NetworkUtil.readNodeObject(streamId)
    self.kind = streamReadUIntN(streamId, StoreOptionsTractionWarningEvent.KIND_BITS)
    self:run(connection)
end


function StoreOptionsTractionWarningEvent:run(connection)
    -- Only ever acted on by a player's PC, coming from the server. Anything a
    -- player's PC might send the server is ignored.
    if not connection:getIsServer() then
        return
    end
    if self.vehicle ~= nil and self.vehicle.getIsSynchronized ~= nil and self.vehicle:getIsSynchronized()
        and DriveTune ~= nil and DriveTune.onRemoteTractionWarning ~= nil then
        DriveTune.onRemoteTractionWarning(self.vehicle, self.kind)
    end
end
