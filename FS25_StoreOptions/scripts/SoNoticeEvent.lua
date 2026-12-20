-- =============================================================
-- SoNoticeEvent.lua  -  reload messages, from the server to the players (0.9.15.16)
-- =============================================================
-- Switching Capacity & unloading rebuilds vehicles on the SERVER. In single
-- player the screen says "reloading..." and "... reloaded"; on a dedicated
-- server those messages had no screen to appear on, and nobody told the
-- players (Surfin, 2026-12-19). This small message carries them:
--
--   RELOADING / RELOADED   to every player, with the number of vehicles.
--   WAITING_ON / _OFF      to one driver: yours was skipped because you are
--                          in it, and reloads once you get out (_ON / _OFF =
--                          what the switch was set to).
--
-- The player's PC queues it like our other side messages (SoSettings.notices),
-- so it shows once no menu is open.
--
-- Server -> player only. Read must match write exactly (guide 10).
-- Class name starts with the mod name, so it can't clash with another mod.
-- =============================================================

StoreOptionsNoticeEvent = {}
local StoreOptionsNoticeEvent_mt = Class(StoreOptionsNoticeEvent, Event)

InitEventClass(StoreOptionsNoticeEvent, "StoreOptionsNoticeEvent")

-- Kinds. Never renumber: they travel over the network.
StoreOptionsNoticeEvent.RELOADING = 1
StoreOptionsNoticeEvent.RELOADED = 2
StoreOptionsNoticeEvent.WAITING_ON = 3
StoreOptionsNoticeEvent.WAITING_OFF = 4
StoreOptionsNoticeEvent.KIND_BITS = 3
StoreOptionsNoticeEvent.COUNT_BITS = 16


-- The game builds an empty event first when one arrives, then fills it in readStream.
function StoreOptionsNoticeEvent.emptyNew()
    return Event.new(StoreOptionsNoticeEvent_mt)
end


function StoreOptionsNoticeEvent.new(kind, count)
    local self = StoreOptionsNoticeEvent.emptyNew()
    self.kind = kind
    self.count = math.min(math.max(count or 0, 0), 65535)
    return self
end


function StoreOptionsNoticeEvent:writeStream(streamId, connection)
    streamWriteUIntN(streamId, self.kind, StoreOptionsNoticeEvent.KIND_BITS)
    streamWriteUIntN(streamId, self.count, StoreOptionsNoticeEvent.COUNT_BITS)
end


function StoreOptionsNoticeEvent:readStream(streamId, connection)
    self.kind = streamReadUIntN(streamId, StoreOptionsNoticeEvent.KIND_BITS)
    self.count = streamReadUIntN(streamId, StoreOptionsNoticeEvent.COUNT_BITS)
    self:run(connection)
end


function StoreOptionsNoticeEvent:run(connection)
    -- Only ever acted on by a player's PC, coming from the server.
    if connection:getIsServer() and SoSettings ~= nil and SoSettings.onServerNotice ~= nil then
        SoSettings.onServerNotice(self.kind, self.count)
    end
end
