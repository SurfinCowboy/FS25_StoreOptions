-- =============================================================
-- DriveTuneToggleEvent.lua  -  switch a DriveTune feature on/off, over the network
-- =============================================================
-- Traction control and the party trick both run where the physics runs: on
-- the server (in single player your own PC is the server). When a player
-- presses the key, their PC sends this event to the server, the server switches
-- the feature on that vehicle, then forwards the event to every other player so
-- everyone agrees. Same shape as the game's own VehicleSetBeaconLightEvent.
--
-- One event for both features: it carries WHICH feature as a small number.
-- =============================================================

DriveTuneToggleEvent = {}
local DriveTuneToggleEvent_mt = Class(DriveTuneToggleEvent, Event)

InitEventClass(DriveTuneToggleEvent, "DriveTuneToggleEvent")

-- Feature numbers. Never renumber: they travel over the network.
DriveTuneToggleEvent.TRACTION = 1
DriveTuneToggleEvent.PARTY_TRICK = 2


-- The game builds an empty event first when one arrives, then fills it in readStream.
function DriveTuneToggleEvent.emptyNew()
    return Event.new(DriveTuneToggleEvent_mt)
end


function DriveTuneToggleEvent.new(vehicle, feature, isEnabled)
    local self = DriveTuneToggleEvent.emptyNew()
    self.vehicle = vehicle
    self.feature = feature
    self.isEnabled = isEnabled
    return self
end


-- Sending side: which vehicle, which feature, on or off.
function DriveTuneToggleEvent:writeStream(streamId, connection)
    NetworkUtil.writeNodeObject(streamId, self.vehicle)
    streamWriteUInt8(streamId, self.feature)
    streamWriteBool(streamId, self.isEnabled)
end


-- Receiving side: read in the same order it was written, then act on it.
function DriveTuneToggleEvent:readStream(streamId, connection)
    self.vehicle = NetworkUtil.readNodeObject(streamId)
    self.feature = streamReadUInt8(streamId)
    self.isEnabled = streamReadBool(streamId)
    self:run(connection)
end


function DriveTuneToggleEvent:run(connection)
    if self.vehicle ~= nil and self.vehicle:getIsSynchronized() then
        -- noEventSend = true: we are acting on a received event, not starting a new one.
        DriveTune.setFeature(self.vehicle, self.feature, self.isEnabled, true)
    end
    -- Arrived at the server from a player: pass it on to everyone else.
    if not connection:getIsServer() then
        g_server:broadcastEvent(DriveTuneToggleEvent.new(self.vehicle, self.feature, self.isEnabled), nil, connection, self.vehicle)
    end
end


-- Start a change from this machine: the server tells everyone, a client tells the server.
function DriveTuneToggleEvent.sendEvent(vehicle, feature, isEnabled, noEventSend)
    if noEventSend then
        return
    end
    if g_server ~= nil then
        g_server:broadcastEvent(DriveTuneToggleEvent.new(vehicle, feature, isEnabled), nil, nil, vehicle)
    else
        g_client:getServerConnection():sendEvent(DriveTuneToggleEvent.new(vehicle, feature, isEnabled))
    end
end
