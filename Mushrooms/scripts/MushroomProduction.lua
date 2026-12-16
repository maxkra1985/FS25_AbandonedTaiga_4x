-- Сдача грибов в хранилище солений через отдельный пеший триггер.
MushroomProduction = {}
MushroomProduction.stations = {}

function MushroomProduction.prerequisitesPresent(specializations)
    return true
end

-- Добавляет необязательный узел в XML только для нужного производства.
function MushroomProduction.registerXMLPaths(schema, basePath)
    schema:register(XMLValueType.NODE_INDEX, basePath .. ".mushroomDelivery#playerTrigger", "Mushroom delivery player trigger")
end

function MushroomProduction.registerFunctions(placeableType)
    SpecializationUtil.registerFunction(placeableType, "onMushroomDeliveryTrigger", MushroomProduction.onMushroomDeliveryTrigger)
end

function MushroomProduction.registerEventListeners(placeableType)
    SpecializationUtil.registerEventListener(placeableType, "onLoad", MushroomProduction)
    SpecializationUtil.registerEventListener(placeableType, "onDelete", MushroomProduction)
end

-- Регистрирует триггер и список находящихся в нём игроков на обеих сторонах.
function MushroomProduction:onLoad(savegame)
    if not self.xmlFile:hasProperty("placeable.mushroomDelivery") then return end
    local node = self.xmlFile:getValue("placeable.mushroomDelivery#playerTrigger", nil, self.components, self.i3dMappings)
    if node == nil then
        Logging.warning("[Mushrooms] Триггер сдачи грибов не найден")
        return
    end
    MushroomProduction.stations[self] = {node=node, players={}}
    addTrigger(node, "onMushroomDeliveryTrigger", self)
end

function MushroomProduction:onDelete()
    local station = MushroomProduction.stations[self]
    if station ~= nil then
        removeTrigger(station.node)
        MushroomProduction.stations[self] = nil
    end
end

-- Отслеживает фактические входы/выходы; не принимает сведения о зоне от клиента.
function MushroomProduction:onMushroomDeliveryTrigger(triggerId, otherId, onEnter, onLeave, onStay)
    local station = MushroomProduction.stations[self]
    local mission = g_currentMission
    if station == nil or mission == nil or mission.playerSystem == nil then return end
    local player = mission.playerSystem:getPlayerByRootNode(otherId)
    if player == nil then return end
    if onLeave then station.players[player] = nil
    elseif onEnter or onStay then station.players[player] = true end
end

-- Находит только доступное игроку производство с рабочим хранилищем.
function MushroomProduction.find(player)
    if player == nil or player:getIsInVehicle() then return nil end
    for placeable, station in pairs(MushroomProduction.stations) do
        if station.players[player] and g_currentMission.accessHandler:canFarmAccess(player:getFarmId(), placeable) then
            local spec = placeable.spec_productionPoint
            local production = spec ~= nil and spec.productionPoint or nil
            if production ~= nil and production.storage ~= nil then return production.storage end
        end
    end
    return nil
end
