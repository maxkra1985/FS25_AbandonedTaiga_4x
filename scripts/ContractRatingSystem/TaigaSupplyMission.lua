--[[
    TaigaSupplyMission
    Штатная миссия поставки продукции.
    Генератор намеренно не публикует контракт без разрешённой точки,
    fillType и объёма. Контроль разгрузки подключается отдельно.
]]
TaigaSupplyMission = {}
local TaigaSupplyMission_mt = Class(TaigaSupplyMission, AbstractMission)
-- Отдельный сетевой класс необходим, чтобы клиент создавал TaigaSupplyMission,
-- а не базовый AbstractMission с пустым getMissionTypeName().
-- InitObjectClass вызывается при компиляции extraSourceFiles до создания миссии.
InitObjectClass(TaigaSupplyMission, "TaigaSupplyMission")
TaigaSupplyMission.TYPE_NAME = "taigaSupplyMission"

-- Регистрирует дополнительные XML-поля для сохранения миссий.
function TaigaSupplyMission.registerSavegameXMLPaths(schema, key)
    AbstractMission.registerSavegameXMLPaths(schema, key)
    schema:register(XMLValueType.STRING, key .. ".supply#stationKind", "Supply station category")
    schema:register(XMLValueType.STRING, key .. ".supply#stationId", "Target station unique id")
    schema:register(XMLValueType.STRING, key .. ".supply#fillType", "Required fill type")
    schema:register(XMLValueType.FLOAT, key .. ".supply#required", "Required liters")
    schema:register(XMLValueType.FLOAT, key .. ".supply#delivered", "Delivered liters")
    schema:register(XMLValueType.INT, key .. ".supply#monthIndex", "Generated month")
    schema:register(XMLValueType.STRING, key .. ".supply#category", "Supply duration category")
    schema:register(XMLValueType.STRING, key .. ".supply#customer", "External buyer organization")
    schema:register(XMLValueType.INT, key .. ".supply#baseAmount", "Fixed base value")
    schema:register(XMLValueType.INT, key .. ".supply#deliveryPremium", "Fixed delivery premium")
end

-- Создаёт экземпляр без выдачи награды и без доступного товара.
function TaigaSupplyMission.new(isServer, isClient)
    local self = AbstractMission.new(
        isServer, isClient, TaigaLocalization.get("taiga_product_delivery_90867"),
        TaigaLocalization.get("taiga_deliver_the_specified_products_to_the_1b968"),
        TaigaSupplyMission_mt
    )
    self.stationKind = nil
    self.stationId = nil
    self.fillTypeName = nil
    self.requiredLiters = 0
    self.deliveredLiters = 0
    self.monthIndex = nil
    self.supplyCategory = nil
    self.customerName = nil
    self.baseAmount = nil
    self.deliveryPremium = nil
    self.vehiclesToLoad = nil
    self.vehicleGroupIdentifier = -1
    return self
end

-- Возвращает имя зарегистрированного типа миссии.
function TaigaSupplyMission:getMissionTypeName()
    return TaigaSupplyMission.TYPE_NAME
end

-- Не предлагает аренду: доставка выполняется техникой игрока.
function TaigaSupplyMission:getVehicleGroup()
    return {}, -1
end

-- Запрещает штатному GUI предлагать аренду даже при восстановлении старого сохранения.
function TaigaSupplyMission:hasLeasableVehicles()
    return false
end

-- Контракты поставки не арендуют технику и не имеют расходов на аренду.
function TaigaSupplyMission:getVehicleCosts()
    return 0
end

-- Возвращает текущий прогресс реальной доставки.
function TaigaSupplyMission:getCompletion()
    if self.requiredLiters <= 0 then
        return 0
    end
    return math.min(self.deliveredLiters / self.requiredLiters, 1)
end

-- Названия точек и типов сроков для штатного меню контрактов.
TaigaSupplyMission.STATION_NAMES = {
    elevator = TaigaLocalization.get("taiga_stepanych_s_grain_elevator_bc690"),
    wood = TaigaLocalization.get("taiga_forester_mikhalych_0a900"),
    pallets = TaigaLocalization.get("taiga_dmitrich_s_buying_station_87f90")
}
TaigaSupplyMission.CATEGORY_NAMES = {
    short = TaigaLocalization.get("taiga_short_term_month_b30da"),
    medium = TaigaLocalization.get("taiga_medium_term_month_4dda4"),
    long = TaigaLocalization.get("taiga_long_term_months_e2982")
}

-- Подставляет существующего персонажа карты для выбранного предприятия.
function TaigaSupplyMission:getNPC()
    -- BetterContracts обращается к npc.index: нужен настоящий NPC из
    -- g_npcManager, а не таблица только с именем и изображением.
    local names = {
        elevator = TaigaLocalization.get("taiga_stepanych_3d389"),
        wood = TaigaLocalization.get("taiga_mikhalych_7b1e4"),
        pallets = TaigaLocalization.get("taiga_dmitrich_aec47")
    }
    local name = names[self.stationKind]
    if name == nil or g_npcManager == nil
        or g_npcManager.getNPCByIndex == nil then
        return nil
    end
    for index = 1, 64 do
        local npc = g_npcManager:getNPCByIndex(index)
        if npc ~= nil and npc.title == name and npc.index ~= nil then
            return npc
        end
    end
    -- Не отдаём объект без index: BetterContracts падает на таком NPC.
    return nil
end

-- Центрирует мини-карту контракта на его пункте приёма, а не на (0, 0).
-- Координаты берутся из фактически загруженного placeable на клиенте.
function TaigaSupplyMission:getWorldPosition()
    local station, placeable = ContractSupplyStations.resolve(self.stationKind, self.stationId, self.fillTypeIndex)
    if placeable == nil or placeable.uniqueId ~= self.stationId then
        return nil, nil
    end

    -- Наиболее точная позиция — узел разгрузочного триггера.
    if station ~= nil then
        for _, trigger in ipairs(station.unloadTriggers or {}) do
            local node = trigger.triggerNode
            if node ~= nil and node ~= 0 then
                local x, _, z = getWorldTranslation(node)
                return x, z
            end
        end
    end

    if placeable.rootNode ~= nil and placeable.rootNode ~= 0 then
        local x, _, z = getWorldTranslation(placeable.rootNode)
        return x, z
    end
    return nil, nil
end

-- Показывает на карточке контракта штатный значок точки приёма.
-- Новый hotspot не создаётся: используются маркеры реального placeable.
function TaigaSupplyMission:getMapHotspots()
    local _, placeable = ContractSupplyStations.resolve(self.stationKind)
    if placeable == nil or placeable.uniqueId ~= self.stationId then
        return {}
    end
    local hotspot = placeable.mapHotspot
    if hotspot == nil and placeable.spec_mapHotspot ~= nil then
        hotspot = placeable.spec_mapHotspot.mapHotspot
    end
    if hotspot == nil and placeable.spec_sellingStation ~= nil then
        hotspot = placeable.spec_sellingStation.mapHotspot
    end
    if hotspot ~= nil and hotspot.getWorldPosition ~= nil then
        return {hotspot}
    end
    return {}
end

-- Возвращает читаемое название товара, используя зарегистрированный fillType.
function TaigaSupplyMission:getProductName()
    if self.fillTypeName == "WOOD" then
        return TaigaLocalization.get("taiga_timber_06ffd")
    end
    local fillType = self.fillTypeName ~= nil
        and g_fillTypeManager:getFillTypeByName(self.fillTypeName) or nil
    if fillType ~= nil then
        return fillType.title or fillType.name
    end
    return self.fillTypeName or TaigaLocalization.get("taiga_not_specified_5696d")
end

-- Формирует заголовок контракта после загрузки и для сетевых клиентов.
function TaigaSupplyMission:getTitle()
    return TaigaLocalization.get("taiga_delivery_f16ad") .. self:getProductName()
end

-- Указывает реальную точку, а не пустую стандартную локацию.
function TaigaSupplyMission:getLocation()
    return TaigaSupplyMission.STATION_NAMES[self.stationKind] or TaigaLocalization.get("taiga_unknown_location_41d8e")
end

-- Описывает товар, объём, пункт назначения и сроки выполнения.
function TaigaSupplyMission:getDescription()
    local mediator = ({
        elevator = TaigaLocalization.get("taiga_stepanych_3d389"),
        wood = TaigaLocalization.get("taiga_mikhalych_7b1e4"),
        pallets = TaigaLocalization.get("taiga_dmitrich_aec47")
    })[self.stationKind] or TaigaLocalization.get("taiga_local_intermediary_cd447")
    if self.customerName ~= nil and self.customerName ~= "" then
        return string.format(TaigaLocalization.get("taiga_s_is_buying_s_receipt_and_b31a8"),
            TaigaLocalization.resolve(self.customerName), self:getProductName(), mediator)
    end
    return string.format(TaigaLocalization.get("taiga_an_external_organization_is_buying_s_72ba6"),
        self:getProductName(), mediator)
end

-- Возвращает разбивку итоговой суммы. Старые сохранения не содержат полей. 
function TaigaSupplyMission:getPaymentBreakdown()
    if self.baseAmount ~= nil and self.deliveryPremium ~= nil then
        return self.baseAmount, self.deliveryPremium
    end
    local category = ContractSupplyEconomy.categories[self.supplyCategory]
    if category == nil or type(self.reward) ~= "number" then
        return nil, nil
    end
    -- Для старых предложений восстанавливаем суммы из зафиксированной награды;
    -- исходная цена не сохранялась, поэтому возможна разница округления на 1 евро.
    local base = math.floor(self.reward / (1 + category.premium) + 0.5)
    return base, self.reward - base
end

-- Показывает условия поставки в деталях; аренда техники недоступна.
function TaigaSupplyMission:getDetails()
    local base, premium = self:getPaymentBreakdown()
    local details = {
        {title = TaigaLocalization.get("taiga_receiving_point_0b424"), value = self:getLocation()},
        {title = TaigaLocalization.get("taiga_duration_71e1e"), value = self:getDurationHours() ~= nil
            and string.format(TaigaLocalization.get("taiga_g_in_game_hours_321b2"), self:getDurationHours()) or TaigaLocalization.get("taiga_not_specified_3b3c4")},
        {title = TaigaLocalization.get("taiga_required_16840"), value = string.format(TaigaLocalization.get("taiga_f_l_dcf61"), self.requiredLiters or 0)},
        {title = TaigaLocalization.get("taiga_delivered_40a35"), value = string.format(TaigaLocalization.get("taiga_f_l_dcf61"), self.deliveredLiters or 0)}
    }
    -- Общая выплата уже показана отдельным крупным блоком штатного меню.
    -- Заказчик указан в описании, а товар в заголовке, поэтому не дублируем их.
    if base ~= nil then
        details[#details + 1] = {
            title = TaigaLocalization.get("taiga_product_value_49d63"),
            value = g_i18n:formatMoney(base, 0, true, true)
        }
        details[#details + 1] = {
            title = TaigaLocalization.get("taiga_delivery_bonus_941db"),
            value = g_i18n:formatMoney(premium, 0, true, true)
        }
    end
    return details
end

-- Отображает текущую поставку рядом с индикатором прогресса.
function TaigaSupplyMission:getExtraProgressText()
    return string.format(TaigaLocalization.get("taiga_f_f_l_9e1aa"),
        self.deliveredLiters or 0, self.requiredLiters or 0)
end

-- Возвращает сумму, зафиксированную при генерации предложения.
function TaigaSupplyMission:getReward()
    return self.reward or 0
end

-- Вычисляет оставшееся время поставки по абсолютному игровому дню.
-- Штатная функция AbstractMission.getMinutesLeft ошибается, когда текущий
-- час суток больше времени окончания, а до окончания ещё несколько дней.
-- Здесь одинаковая формула применяется к любым дням, включая просрочку.
function TaigaSupplyMission:getMinutesLeft()
    if self.endDate == nil then
        return nil
    end

    local environment = g_currentMission.environment
    local dayDifference = self.endDate.endDay - environment.currentMonotonicDay
    local timeDifference = self.endDate.endDayTime - environment.dayTime
    return (dayDifference * 86400000 + timeDifference) / 60000
end

-- Устанавливает дедлайн относительно текущего игрового времени.
function TaigaSupplyMission:setDeadlineFromNow(durationMs)
    local env = g_currentMission.environment
    local target = env.dayTime + durationMs
    local dayOffset = math.floor(target / 86400000)
    self:setEndDate(env.currentMonotonicDay + dayOffset, target % 86400000)
    if self.isServer then
        self:raiseDirtyFlags(self.missionDirtyFlag)
    end
end

-- Отображает срок выполнения в часах при текущей длине игрового месяца.
function TaigaSupplyMission:getDurationHours()
    local config = ContractSupplyEconomy.categories[self.supplyCategory]
    local env = g_currentMission ~= nil and g_currentMission.environment or nil
    if config == nil or env == nil then return nil end
    return config.months * env.daysPerPeriod * 24
end

-- Отправляет клиентам изменённый дедлайн при принятии и смене настройки.
function TaigaSupplyMission:writeUpdateStream(streamId, connection, dirtyMask)
    AbstractMission.writeUpdateStream(self, streamId, connection, dirtyMask)
    streamWriteBool(streamId, self.endDate ~= nil)
    if self.endDate ~= nil then
        streamWriteInt32(streamId, self.endDate.endDay)
        streamWriteFloat32(streamId, self.endDate.endDayTime)
    end
end

-- Получает серверный дедлайн, не вычисляя его независимо у клиента.
function TaigaSupplyMission:readUpdateStream(streamId, timestamp, connection)
    AbstractMission.readUpdateStream(self, streamId, timestamp, connection)
    if streamReadBool(streamId) then
        self:setEndDate(streamReadInt32(streamId), streamReadFloat32(streamId))
    else
        self.endDate = nil
    end
end

-- Назначает срок выполнения от момента принятия, сохраняя штатный запуск.
function TaigaSupplyMission:start(spawnVehicles)
    local duration = ContractSupplyEconomy.getDuration(
        self.supplyCategory, g_currentMission.environment.daysPerPeriod)
    if duration == nil then return false end
    -- Отсчёт начинается с текущего часа, а не с полуночи.
    self:setDeadlineFromNow(duration)
    return AbstractMission.start(self, false)
end

-- Проверяет содержательность задания и штатный срок действия.
function TaigaSupplyMission:validate()
    return self.stationId ~= nil
        and self.stationKind ~= nil
        and self.fillTypeName ~= nil
        and self.requiredLiters > 0
        and ContractSupplyEconomy.categories[self.supplyCategory] ~= nil
        and AbstractMission.validate(self)
end

-- Учитывает только подтверждённые сервером литры от назначенной фермы.
-- Вызывающий обработчик триггера должен гарантировать принятый объём.
function TaigaSupplyMission:addDeliveredLiters(farmId, stationId, fillTypeName, liters)
    if not self.isServer or self.status ~= MissionStatus.RUNNING
        or farmId ~= self.farmId or stationId ~= self.stationId
        or fillTypeName ~= self.fillTypeName or type(liters) ~= "number"
        or liters <= 0 or liters ~= liters then
        return 0
    end
    local accepted = math.min(liters, self.requiredLiters - self.deliveredLiters)
    if accepted <= 0 then
        return 0
    end
    self.deliveredLiters = self.deliveredLiters + accepted
    self.completion = self:getCompletion()
    self:raiseDirtyFlags(self.missionDirtyFlag)
    if self.completion >= 1 then
        self:finish(MissionFinishState.SUCCESS)
    end
    return accepted
end

-- Сохраняет собственные параметры вместе со штатным состоянием миссии.
function TaigaSupplyMission:saveToXMLFile(xmlFile, key)
    AbstractMission.saveToXMLFile(self, xmlFile, key)
    xmlFile:setValue(key .. ".supply#stationKind", self.stationKind)
    xmlFile:setValue(key .. ".supply#stationId", self.stationId)
    xmlFile:setValue(key .. ".supply#fillType", self.fillTypeName)
    xmlFile:setValue(key .. ".supply#required", self.requiredLiters)
    xmlFile:setValue(key .. ".supply#delivered", self.deliveredLiters)
    xmlFile:setValue(key .. ".supply#monthIndex", self.monthIndex)
    xmlFile:setValue(key .. ".supply#category", self.supplyCategory)
    if self.customerName ~= nil then
        xmlFile:setValue(key .. ".supply#customer", self.customerName)
    end
    if self.baseAmount ~= nil then
        xmlFile:setValue(key .. ".supply#baseAmount", self.baseAmount)
        xmlFile:setValue(key .. ".supply#deliveryPremium", self.deliveryPremium)
    end
end

-- Загружает данные поставки, отвергая пустые или повреждённые задания.
function TaigaSupplyMission:loadFromXMLFile(xmlFile, key)
    if not AbstractMission.loadFromXMLFile(self, xmlFile, key) then
        return false
    end
    self.stationKind = xmlFile:getValue(key .. ".supply#stationKind")
    self.stationId = xmlFile:getValue(key .. ".supply#stationId")
    self.fillTypeName = xmlFile:getValue(key .. ".supply#fillType")
    self.requiredLiters = xmlFile:getValue(key .. ".supply#required", 0)
    self.deliveredLiters = xmlFile:getValue(key .. ".supply#delivered", 0)
    self.monthIndex = xmlFile:getValue(key .. ".supply#monthIndex")
    self.supplyCategory = xmlFile:getValue(key .. ".supply#category")
    self.customerName = xmlFile:getValue(key .. ".supply#customer")
    self.baseAmount = xmlFile:getValue(key .. ".supply#baseAmount")
    self.deliveryPremium = xmlFile:getValue(key .. ".supply#deliveryPremium")
    return self:validate() and self.deliveredLiters >= 0
        and self.deliveredLiters <= self.requiredLiters
end

-- Передаёт параметры задания при подключении сетевого клиента.
function TaigaSupplyMission:writeStream(streamId, connection)
    AbstractMission.writeStream(self, streamId, connection)
    streamWriteString(streamId, self.stationKind or "")
    streamWriteString(streamId, self.stationId or "")
    streamWriteString(streamId, self.fillTypeName or "")
    streamWriteFloat32(streamId, self.requiredLiters)
    streamWriteFloat32(streamId, self.deliveredLiters)
    streamWriteInt32(streamId, self.monthIndex or -1)
    streamWriteString(streamId, self.supplyCategory or "")
    streamWriteString(streamId, self.customerName or "")
    local base, premium = self:getPaymentBreakdown()
    streamWriteInt32(streamId, base or -1)
    streamWriteInt32(streamId, premium or -1)
end

-- Восстанавливает параметры задания из серверного сетевого потока.
function TaigaSupplyMission:readStream(streamId, connection)
    AbstractMission.readStream(self, streamId, connection)
    self.stationKind = streamReadString(streamId)
    self.stationId = streamReadString(streamId)
    self.fillTypeName = streamReadString(streamId)
    self.requiredLiters = streamReadFloat32(streamId)
    self.deliveredLiters = streamReadFloat32(streamId)
    self.monthIndex = streamReadInt32(streamId)
    self.supplyCategory = streamReadString(streamId)
    self.customerName = streamReadString(streamId)
    local base = streamReadInt32(streamId)
    local premium = streamReadInt32(streamId)
    self.baseAmount = base >= 0 and base or nil
    self.deliveryPremium = premium >= 0 and premium or nil
end

-- Не создаёт необеспеченных предложений без проверенной станции и товара.
function TaigaSupplyMission.tryGenerateMission()
    return nil
end
