-- Специализация корзинки: маркер инструмента и принудительный вид от первого лица.
MushroomBasket = {}

function MushroomBasket.prerequisitesPresent(specializations)
    return true
end

-- Регистрирует штатные события жизненного цикла ручного инструмента.
function MushroomBasket.registerEventListeners(handToolType)
    for _, name in ipairs({"onLoad", "onHeldStart", "onHeldEnd", "onDelete", "onCarryingPlayerChanged"}) do
        SpecializationUtil.registerEventListener(handToolType, name, MushroomBasket)
    end
end

-- Маркер не зависит от имени файла и пространства имён типа.
function MushroomBasket:onLoad(xmlFile, baseDirectory)
    self.taigaMushroomBasket = true
    Logging.info("[Mushrooms] Загружен инструмент корзинки")
end

-- Стандартный HandTool сам блокирует камеру, если включена соответствующая настройка.
-- При отключённой настройке блокируем её самостоятельно только для корзинки.
function MushroomBasket:onHeldStart(player)
    Logging.info("[Mushrooms] Корзинка выбрана: server=%s, client=%s",tostring(self.isServer),tostring(self.isClient))
    if player == nil or not player.isOwner or player.camera == nil then return end
    if not player:getForceHandToolFirstPerson() then
        local camera = player.camera
        self.taigaBasketCamera = camera
        self.taigaBasketWasFirstPerson = camera.isFirstPerson
        self.taigaBasketWasLocked = camera:getIsSwitchingLocked()
        camera:unlockSwitching()
        camera:lockFirstPersonMode()
        self:attachToolToCamera()
    end
end

-- Возвращает исходный режим и блокировку камеры при снятии корзинки.
function MushroomBasket.releaseCamera(tool)
    local camera = tool.taigaBasketCamera
    if camera == nil then return end
    tool.taigaBasketCamera = nil
    camera:unlockSwitching()
    camera:switchToPerspective(tool.taigaBasketWasFirstPerson)
    if tool.taigaBasketWasLocked then camera:lockSwitching() end
end

function MushroomBasket:onHeldEnd()
    Logging.info("[Mushrooms] Корзинка убрана: server=%s, client=%s",tostring(self.isServer),tostring(self.isClient))
    MushroomBasket.releaseCamera(self)
end

function MushroomBasket:onCarryingPlayerChanged(player, lastPlayer)
    if player ~= lastPlayer then MushroomBasket.releaseCamera(self) end
end

function MushroomBasket:onDelete()
    MushroomBasket.releaseCamera(self)
end
