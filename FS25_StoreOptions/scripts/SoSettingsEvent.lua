-- =============================================================
-- SoSettingsEvent.lua  -  Store Options settings over the network (0.9.14.1)
-- =============================================================
-- Multiplayer plan STEP 2 (PLAN_MP_0.9.14.md). The SERVER owns the settings
-- (module On/Off, cargo weight, Free/Paid): only it reads and writes the
-- savegame's FS25_SCG_StoreOptions.xml. This one message carries all of them:
--
--   JOIN     server -> one joining player, sent just BEFORE the game sends that
--            player the vehicles (Server:sendObjects, see SoSettings install),
--            so every vehicle is built there with the server's settings.
--   CHANGE   server -> everyone, after the host or an admin changed a setting.
--            Each PC then runs the same switch it runs in single player.
--   REQUEST  a player -> server: "please change to these". The server checks
--            the player is an admin (Surfin 2026-11-23: host / admin only). A
--            refused player gets the real settings back, so their menu snaps back.
--
-- Read must match write exactly, in the same order (guide 10).
-- 0.9.15.0 appended Ballast & weights: host and players need the same version.
-- =============================================================

SoSettingsEvent = {}
local SoSettingsEvent_mt = Class(SoSettingsEvent, Event)

InitEventClass(SoSettingsEvent, "SoSettingsEvent")

-- Kinds. Never renumber: they travel over the network.
SoSettingsEvent.JOIN = 0
SoSettingsEvent.CHANGE = 1
SoSettingsEvent.REQUEST = 2
SoSettingsEvent.KIND_BITS = 2


function SoSettingsEvent.emptyNew()
    return Event.new(SoSettingsEvent_mt)
end


-- values: a table like SoSettings.values (nil = this PC's current settings).
function SoSettingsEvent.new(kind, values)
    local self = SoSettingsEvent.emptyNew()
    self.kind = kind
    self.values = values or SoSettings.copyValues()
    return self
end


-- A choice list (cargo weight, pricing) travels as its number in the list.
local function indexOf(list, value)
    for i, known in ipairs(list) do
        if known == value then
            return i
        end
    end
    return 1
end


function SoSettingsEvent:writeStream(streamId, connection)
    local v = self.values
    streamWriteUIntN(streamId, self.kind, SoSettingsEvent.KIND_BITS)
    streamWriteBool(streamId, v.engineTuning ~= false)
    streamWriteBool(streamId, v.capacity ~= false)
    streamWriteBool(streamId, v.workSpeed ~= false)
    streamWriteBool(streamId, v.workWidth ~= false)
    streamWriteBool(streamId, v.usage ~= false)
    streamWriteUInt8(streamId, indexOf(SoSettings.WEIGHTS, v.cargoWeight))
    streamWriteUInt8(streamId, indexOf(SoSettings.PRICINGS, v.pricing))
    streamWriteBool(streamId, v.weight ~= false)   -- 0.9.15.0: Ballast & weights (appended)
end


function SoSettingsEvent:readStream(streamId, connection)
    self.kind = streamReadUIntN(streamId, SoSettingsEvent.KIND_BITS)
    local v = {}
    v.engineTuning = streamReadBool(streamId)
    v.capacity = streamReadBool(streamId)
    v.workSpeed = streamReadBool(streamId)
    v.workWidth = streamReadBool(streamId)
    v.usage = streamReadBool(streamId)
    v.cargoWeight = SoSettings.WEIGHTS[streamReadUInt8(streamId)] or SoSettings.DEFAULTS.cargoWeight
    v.pricing = SoSettings.PRICINGS[streamReadUInt8(streamId)] or SoSettings.DEFAULTS.pricing
    v.weight = streamReadBool(streamId)   -- 0.9.15.0
    self.values = v
    self:run(connection)
end


function SoSettingsEvent:run(connection)
    if connection:getIsServer() then
        -- Arrived on a player's PC, from the server.
        SoSettings.applyFromServer(self.values, self.kind == SoSettingsEvent.JOIN)
        return
    end
    -- Arrived on the server, from a player.
    if self.kind ~= SoSettingsEvent.REQUEST then
        return
    end
    if not SoSettings.isAdminConnection(connection) then
        print(string.format("%s settings change refused: the player is not an admin", SoSettings.TAG))
        connection:sendEvent(SoSettingsEvent.new(SoSettingsEvent.CHANGE))
        return
    end
    SoSettings.applyRequest(self.values)
end
