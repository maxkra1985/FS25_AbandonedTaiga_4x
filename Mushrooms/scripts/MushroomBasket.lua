-- Специализация корзинки: маркер инструмента и принудительный вид от первого лица.
MushroomBasket = {}

function MushroomBasket.prerequisitesPresent(specializations)
    return true
end

-- Регистрирует штатные события жизненного цикла ручного инструмента.
function MushroomBasket.registerEventListeners(handToolType)
    for _, name in ipairs({"onLoad", "onHeldStart", "onHeldEnd", "onDelete", "onCarryingPlayerChanged", "onUpdate"}) do
        SpecializationUtil.registerEventListener(handToolType, name, MushroomBasket)
    end
end

-- Переопределяет только привязку корзинки, остальные инструменты не затрагиваются.
function MushroomBasket.registerOverwrittenFunctions(handToolType)
    SpecializationUtil.registerOverwrittenFunction(handToolType, "attachTool", MushroomBasket.attachTool)
end

-- Выбирает родительский узел по фактической активной камере.
-- Локальный вид от первого лица использует pitchNode; внешний вид,
-- режим строительства и удалённые игроки используют правую кисть.
function MushroomBasket.getAttachmentTarget(tool)
    local player = tool:getCarryingPlayer()
    if player == nil then return nil, nil end
    local camera = player.camera
    local mission = g_currentMission
    local constructionOpen = mission ~= nil and mission.lastConstructionScreenOpenTime ~= nil
        and mission.lastConstructionScreenOpenTime >= 0
    if player.isOwner and camera ~= nil and camera.isFirstPerson and not constructionOpen then
        local activeCamera = g_cameraManager ~= nil and g_cameraManager:getActiveCamera() or nil
        if activeCamera == nil or activeCamera == camera:getCurrentCameraNode() then
            return camera.pitchNode, "firstPerson"
        end
    end
    local graphics = player.graphicsComponent
    local model = graphics ~= nil and graphics.model or nil
    if model ~= nil then
        return model.thirdPersonRightHandNode, "rightHand"
    end
    return nil, nil
end

-- Использует штатные методы GIANTS, но не ограничивает привязку
-- условием getForceHandToolFirstPerson(), которое ложно для сетевых игроков.
function MushroomBasket:attachTool(superFunc)
    if not self:getIsHeld() or self.rootNode == nil or not entityExists(self.rootNode) then return end
    local target, mode = MushroomBasket.getAttachmentTarget(self)
    if target == nil or target == 0 or not entityExists(target) then
        setVisibility(self.rootNode, false)
        self.taigaBasketAttachmentMode = nil
        return
    end

    if mode == "firstPerson" then
        self:attachToolToCamera()
    else
        self:attachToolToHand()
    end
    if getParent(self.rootNode) ~= target then
        setVisibility(self.rootNode, false)
        self.taigaBasketAttachmentMode = nil
        return
    end
    setVisibility(self.rootNode, true)
    self.taigaBasketAttachmentMode = mode
    local x,y,z = getTranslation(self.rootNode)
    Logging.info("[Mushrooms] Привязка корзинки: %s, родитель=%s, позиция=(%.3f %.3f %.3f)",
        mode, getName(target), x,y,z)
end

-- Проверяет только смену режима/родителя. При обычном движении
-- корзинка наследует трансформацию камеры или кости без покадровой перепривязки.
function MushroomBasket:onUpdate(dt)
    local player = self:getCarryingPlayer()
    if player == nil or not self:getIsHeld() or not player:getIsControlled()
        or self.rootNode == nil or not entityExists(self.rootNode) then return end
    local target, mode = MushroomBasket.getAttachmentTarget(self)
    if target == nil or target == 0 or not entityExists(target) then
        if self.taigaBasketAttachmentMode ~= nil then
            self:detachTool()
            self.taigaBasketAttachmentMode = nil
        end
        return
    end
    if self.taigaBasketAttachmentMode ~= mode or getParent(self.rootNode) ~= target then
        self:attachTool()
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
        self:attachTool()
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
    self.taigaBasketAttachmentMode = nil
    Logging.info("[Mushrooms] Корзинка убрана: server=%s, client=%s",tostring(self.isServer),tostring(self.isClient))
    MushroomBasket.releaseCamera(self)
end

function MushroomBasket:onCarryingPlayerChanged(player, lastPlayer)
    if player ~= lastPlayer then
        self.taigaBasketAttachmentMode = nil
        MushroomBasket.releaseCamera(self)
    end
end

function MushroomBasket:onDelete()
    MushroomBasket.releaseCamera(self)
end
