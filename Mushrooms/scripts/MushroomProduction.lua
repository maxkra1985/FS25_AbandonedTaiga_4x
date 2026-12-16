-- Сдача грибов в хранилище солений через отдельный пеший триггер.
MushroomProduction = {}
MushroomProduction.stations = {}

function MushroomProduction.prerequisitesPresent(specializations)
    return true
end

-- Добавляет необязательный узел в XML только для нужного производства.
function MushroomProduction.registerXMLPaths(schema, basePath)
    schema:setXMLSpecializationType("MushroomProduction")
    schema:register(XMLValueType.NODE_INDEX, basePath .. ".mushroomDelivery#playerTrigger", "Mushroom delivery player trigger")
    schema:register(XMLValueType.NODE_INDEX, basePath .. ".mushroomDelivery#zoneNode", "Reference node for delivery area")
    schema:register(XMLValueType.FLOAT, basePath .. ".mushroomDelivery#radius", "Delivery area horizontal radius", 4)
    schema:register(XMLValueType.FLOAT, basePath .. ".mushroomDelivery#heightTolerance", "Delivery area vertical tolerance", 3)
    schema:setXMLSpecializationType()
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
    local key = "placeable.mushroomDelivery"
    -- У заранее размещённых объектов нет дополнительных узлов из отдельного I3D.
    -- Необязательный физический триггер читаем только при явной настройке.
    local node = nil
    if self.xmlFile:hasProperty(key.."#playerTrigger") then
        node = self.xmlFile:getValue(key.."#playerTrigger", nil, self.components, self.i3dMappings)
    end
    local zoneNode = self.xmlFile:getValue(key.."#zoneNode", nil, self.components, self.i3dMappings)
    if zoneNode == nil or zoneNode == 0 then zoneNode = node end
    if zoneNode == nil or zoneNode == 0 then
        Logging.warning("[Mushrooms] Не найдена зона сдачи грибов: %s", tostring(self.configFileName))
        return
    end
    local station = {
        node=node, zoneNode=zoneNode,
        radius=math.max(0.5,self.xmlFile:getValue(key.."#radius",4)),
        heightTolerance=math.max(0.5,self.xmlFile:getValue(key.."#heightTolerance",3)),
        players=setmetatable({}, {__mode="k"})
    }
    MushroomProduction.stations[self] = station
    if node ~= nil and node ~= 0 then
        addTrigger(node, "onMushroomDeliveryTrigger", self)
    end
    local x,y,z = getWorldTranslation(zoneNode)
    Logging.info("[Mushrooms] Зона сдачи зарегистрирована: %s, trigger=%s, marker=%s, x=%.2f y=%.2f z=%.2f, радиус=%.1f",
        tostring(self.configFileName),tostring(node),tostring(zoneNode),x,y,z,station.radius)
end

function MushroomProduction:onDelete()
    local station = MushroomProduction.stations[self]
    if station ~= nil then
        if station.node ~= nil and station.node ~= 0 then removeTrigger(station.node) end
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

-- Проверяет зону сдачи по реальным координатам игрока и маркера разгрузки.
-- Физический триггер остаётся дополнительным способом обнаружения игрока:
-- в сетевой игре его события могут отличаться на сервере и клиенте.
function MushroomProduction.find(player)
    if player == nil or player:getIsInVehicle() then return nil,"не пеший игрок" end
    local px,py,pz = player:getGraphicalPosition()
    local nearest, nearestDistance, nearestMode = nil, math.huge, nil
    for placeable, station in pairs(MushroomProduction.stations) do
        if entityExists(station.zoneNode) then
            local x,y,z = getWorldTranslation(station.zoneNode)
            local d = (px-x)^2+(pz-z)^2
            local inRadius = d<=station.radius^2 and math.abs(py-y)<=station.heightTolerance
            -- Ограничиваем и подтверждённое физикой присутствие расстоянием,
            -- чтобы пропущенный onLeave не позволил сдавать грибы издалека.
            local inTrigger = station.players[player] == true and d<=(station.radius+2)^2
                and math.abs(py-y)<=station.heightTolerance
            if (inRadius or inTrigger) and d<nearestDistance then
                nearest,nearestDistance,nearestMode=placeable,d,inRadius and "координаты" or "триггер"
            end
        end
    end
    if nearest == nil then return nil,"вне зоны" end
    if not g_currentMission.accessHandler:canFarmAccess(player:getFarmId(),nearest) then
        return nil,string.format("нет доступа: ферма игрока=%s, владелец=%s",tostring(player:getFarmId()),tostring(nearest:getOwnerFarmId())),nearest
    end
    local spec=nearest.spec_productionPoint
    local production=spec~=nil and spec.productionPoint or nil
    if production==nil or production.storage==nil then return nil,"нет хранилища производства",nearest end
    return production.storage,"доступ разрешён ("..nearestMode..")",nearest
end
