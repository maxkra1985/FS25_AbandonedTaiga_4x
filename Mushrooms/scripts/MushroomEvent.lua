-- Один сетевой протокол: сервер передаёт состояние, клиент только запрашивает действие.
MushroomEvent = {}
local MushroomEvent_mt = Class(MushroomEvent, Event)
InitEventClass(MushroomEvent, "MushroomEvent")
MushroomEvent.SPAWN = 1
MushroomEvent.REMOVE = 2
MushroomEvent.CLEAR = 3
MushroomEvent.INVENTORY = 4
MushroomEvent.SNAPSHOT = 5
MushroomEvent.COLLECT = 6
MushroomEvent.DELIVER = 7
MushroomEvent.NOTICE = 8

-- Создаёт сетевое событие указанного вида.
function MushroomEvent.emptyNew()
    return Event.new(MushroomEvent_mt)
end

function MushroomEvent.new(kind, data)
    local self = MushroomEvent.emptyNew()
    self.kind, self.data = kind, data or {}
    return self
end

-- Передаёт только необходимые для конкретной операции поля.
function MushroomEvent:writeStream(streamId, connection)
    streamWriteUInt8(streamId, self.kind)
    local d = self.data
    if self.kind == MushroomEvent.SPAWN then
        streamWriteInt32(streamId, d.id)
        streamWriteUInt8(streamId, d.species)
        streamWriteFloat32(streamId, d.x)
        streamWriteFloat32(streamId, d.y)
        streamWriteFloat32(streamId, d.z)
        streamWriteFloat32(streamId, d.yaw)
    elseif self.kind == MushroomEvent.REMOVE or self.kind == MushroomEvent.COLLECT then
        streamWriteInt32(streamId, d.id)
    elseif self.kind == MushroomEvent.INVENTORY then
        for i = 1, 5 do streamWriteInt32(streamId, d[i] or 0) end
    elseif self.kind == MushroomEvent.NOTICE then
        streamWriteString(streamId, d.key or "")
    end
end

-- Восстанавливает событие; направление связи проверяется в run.
function MushroomEvent:readStream(streamId, connection)
    self.kind = streamReadUInt8(streamId)
    local d = {}
    if self.kind == MushroomEvent.SPAWN then
        d.id = streamReadInt32(streamId)
        d.species = streamReadUInt8(streamId)
        d.x = streamReadFloat32(streamId)
        d.y = streamReadFloat32(streamId)
        d.z = streamReadFloat32(streamId)
        d.yaw = streamReadFloat32(streamId)
    elseif self.kind == MushroomEvent.REMOVE or self.kind == MushroomEvent.COLLECT then
        d.id = streamReadInt32(streamId)
    elseif self.kind == MushroomEvent.INVENTORY then
        for i = 1, 5 do d[i] = streamReadInt32(streamId) end
    elseif self.kind == MushroomEvent.NOTICE then
        d.key = streamReadString(streamId)
    end
    self.data = d
    self:run(connection)
end

-- Сервер сам определяет игрока по соединению. Клиент не может назначить
-- координаты, вид, количество грибов или владельца инвентаря.
function MushroomEvent:run(connection)
    local manager = g_currentMission ~= nil and g_currentMission.taigaMushrooms or nil
    if manager == nil then return end
    if connection:getIsServer() then
        if not manager.mission:getIsServer() then
            manager:receive(self.kind, self.data)
        end
    elseif manager.mission:getIsServer() then
        local player = manager.mission.playerSystem:getPlayerByConnection(connection)
        if player == nil then return end
        if self.kind == MushroomEvent.SNAPSHOT then
            manager:sendSnapshot(connection, player)
        elseif self.kind == MushroomEvent.COLLECT then
            manager:collect(player, self.data.id)
        elseif self.kind == MushroomEvent.DELIVER then
            manager:deliver(player)
        end
    end
end
