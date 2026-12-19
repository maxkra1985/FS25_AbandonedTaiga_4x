--[[
    Abandoned Taiga - MissionTayga

    Класс миссии карты. Наследует штатный Mission00 и служит центральной
    точкой для глобальных систем карты, которым нужен lifecycle миссии.
]]

MissionTayga = {}
local MissionTayga_mt = Class(MissionTayga, Mission00)

MissionTayga.MAX_NUM_TREES = 130000
MissionTayga.LICENSE_PLATE_FONTS_XML = "map/russianLicensePlates/fonts.xml"
MissionTayga.loggingContractorModulesLoaded = false


-- Загружает модули системы подрядчиков один раз при создании MissionTayga.
-- Сетевые Event-классы загружаются здесь до создания g_currentMission, потому
-- что GIANTS разрешает InitEventClass только на этапе компиляции скриптов.
function MissionTayga.loadLoggingContractorModules(baseDirectory)
    if MissionTayga.loggingContractorModulesLoaded then
        LoggingContractorDialog.setBaseDirectory(baseDirectory)
        return
    end

    source(Utils.getFilename("scripts/loggingContractor/LoggingContractorJob.lua", baseDirectory))
    source(Utils.getFilename("scripts/loggingContractor/events/LoggingContractorResultEvent.lua", baseDirectory))
    source(Utils.getFilename("scripts/loggingContractor/events/LoggingContractorProgressEvent.lua", baseDirectory))
    source(Utils.getFilename("scripts/loggingContractor/events/LoggingContractorSyncRequestEvent.lua", baseDirectory))
    source(Utils.getFilename("scripts/loggingContractor/events/LoggingContractorStartEvent.lua", baseDirectory))
    source(Utils.getFilename("scripts/loggingContractor/LoggingContractorDialog.lua", baseDirectory))
    source(Utils.getFilename("scripts/loggingContractor/LoggingContractorTrigger.lua", baseDirectory))
    source(Utils.getFilename("scripts/loggingContractor/LoggingContractor.lua", baseDirectory))
    source(Utils.getFilename("scripts/loggingContractor/LoggingContractorExecution.lua", baseDirectory))
    source(Utils.getFilename("scripts/loggingContractor/LoggingContractorPersistence.lua", baseDirectory))
    source(Utils.getFilename("scripts/loggingContractor/LoggingContractorRules.lua", baseDirectory))
    source(Utils.getFilename("scripts/loggingContractor/LoggingContractorTreePhysics.lua", baseDirectory))
    source(Utils.getFilename("scripts/loggingContractor/LoggingContractorTreeProcessing.lua", baseDirectory))
    source(Utils.getFilename("scripts/loggingContractor/LoggingContractorOakChainsawRecorder.lua", baseDirectory))

    LoggingContractorDialog.setBaseDirectory(baseDirectory)
    MissionTayga.loggingContractorModulesLoaded = true
end


-- Загружает материалы русского шрифта перед штатной загрузкой конфигурации
-- номерных знаков. Сам licensePlates.xml полностью обрабатывает код GIANTS.
function MissionTayga.licensePlateManagerLoadMapData(manager, superFunc, xmlFile, missionInfo, baseDirectory)
    local fontsFilename = Utils.getFilename(MissionTayga.LICENSE_PLATE_FONTS_XML, baseDirectory)
    g_materialManager:loadFontMaterialsXML(fontsFilename, nil, baseDirectory)

    return superFunc(manager, xmlFile, missionInfo, baseDirectory)
end


-- Формирует собственные подписи вариантов российских номерных знаков.
function MissionTayga.licensePlateDialogUpdateVariations(dialog, superFunc)
    local texts = {}

    for i = 1, #dialog.licensePlate.variations do
        table.insert(texts, g_i18n:getText("ui_licensePlateType" .. i))
    end

    dialog.typeOption:setTexts(texts)
    dialog.typeOption:setState(dialog.currentVariation)
end


-- Возвращает допустимую область размещения номера для его формы и типа техники.
-- Значения перенесены без изменения из прежнего licensePlatesStandalone.lua.
function MissionTayga.getLicensePlatePlacementArea(vehicle, licensePlate)
    if licensePlate.preferedType == LicensePlateManager.PLATE_TYPE.ELONGATED then
        return {0.06, 0.265, 0.07, 0.265}
    end

    local hotspotType = vehicle.xmlFile:getValue("vehicle.base.mapHotspot#type", "OTHER")
    if licensePlate.preferedType == LicensePlateManager.PLATE_TYPE.SQUARISH
        and hotspotType ~= "TRUCK"
        and hotspotType ~= "CAR" then
        return {0.11, 0.15, 0.10, 0.15}
    end

    return {0.09, 0.15, 0.10, 0.15}
end


-- Применяет размеры номерного знака карты к уже созданному штатным
-- LicensePlates:onLoad объекту. Загрузка XML, objectChanges, savegame и сеть
-- при этом остаются полностью на стороне стандартного кода игры.
function MissionTayga.applyLicensePlatePlacement(vehicle, licensePlate)
    local data = licensePlate.data
    if data == nil or data.node == nil then
        return
    end

    local placementArea = MissionTayga.getLicensePlatePlacementArea(vehicle, licensePlate)
    licensePlate.placementArea = placementArea

    local widthPos = data.rawWidth * 0.5 + data.widthOffsetLeft
    local widthNeg = data.rawWidth * 0.5 + data.widthOffsetRight
    local heightPos = data.rawHeight * 0.5 + data.heightOffsetTop
    local heightNeg = data.rawHeight * 0.5 + data.heightOffsetBot

    local scaleFactorWidth = (placementArea[2] + placementArea[4]) / (widthPos + widthNeg)
    local scaleFactorHeight = (placementArea[1] + placementArea[3]) / (heightPos + heightNeg)
    local scaleFactor = math.clamp(math.min(scaleFactorWidth, scaleFactorHeight), 0, 1)

    -- setScale задаёт абсолютный масштаб и тем самым заменяет возможный масштаб,
    -- который штатный onLoad успел рассчитать по стандартной placementArea.
    setScale(data.node, scaleFactor, scaleFactor, scaleFactor)

    widthPos = widthPos * scaleFactor
    widthNeg = widthNeg * scaleFactor
    heightPos = heightPos * scaleFactor
    heightNeg = heightNeg * scaleFactor

    local moveX = -math.max(widthPos - placementArea[2], 0)
        + math.max(widthNeg - placementArea[4], 0)
    local moveY = -math.max(heightPos - placementArea[1], 0)
        + math.max(heightNeg - placementArea[3], 0)

    setTranslation(data.node, moveX, moveY, 0)
end


-- Сначала выполняет штатную загрузку LicensePlates, затем корректирует только
-- область размещения уже созданных российских номеров.
function MissionTayga.licensePlatesOnLoad(vehicle, superFunc, savegame)
    superFunc(vehicle, savegame)

    local spec = vehicle.spec_licensePlates
    if spec == nil or spec.licensePlates == nil then
        return
    end

    for _, licensePlate in ipairs(spec.licensePlates) do
        MissionTayga.applyLicensePlatePlacement(vehicle, licensePlate)
    end
end


-- Устанавливает hooks номерных знаков при создании MissionTayga.
-- Флаги нужны только как защита от повторного оборачивания функций,
-- если установка hooks будет вызвана более одного раза.
function MissionTayga.installLicensePlateHooks()
    if LicensePlateManager ~= nil and not LicensePlateManager.taigaMissionLoadMapDataHookInstalled then
        LicensePlateManager.loadMapData = Utils.overwrittenFunction(
            LicensePlateManager.loadMapData,
            MissionTayga.licensePlateManagerLoadMapData
        )
        LicensePlateManager.taigaMissionLoadMapDataHookInstalled = true
    end

    if LicensePlateDialog ~= nil and not LicensePlateDialog.taigaMissionVariationsHookInstalled then
        LicensePlateDialog.updateVariations = Utils.overwrittenFunction(
            LicensePlateDialog.updateVariations,
            MissionTayga.licensePlateDialogUpdateVariations
        )
        LicensePlateDialog.taigaMissionVariationsHookInstalled = true
    end

    if LicensePlates ~= nil and not LicensePlates.taigaMissionOnLoadHookInstalled then
        LicensePlates.onLoad = Utils.overwrittenFunction(
            LicensePlates.onLoad,
            MissionTayga.licensePlatesOnLoad
        )
        LicensePlates.taigaMissionOnLoadHookInstalled = true
    end

    Logging.info("[MissionTayga] License plate hooks installed")
end


-- Диагностирует отсутствующий тип миссии до штатного обращения к numInstances.
-- Не регистрирует типы задним числом и не меняет сетевой протокол: при
-- несовпадении реестров нужно знать точное имя, а не скрывать ошибку.
function MissionTayga.installMissionTypeDiagnostics()
    if MissionTayga.missionTypeDiagnosticsInstalled
        or MissionManager == nil
        or MissionManager.getMissionTypeDataByName == nil then
        return
    end

    local getTypeData = MissionManager.getMissionTypeDataByName
    local reported = {}
    MissionManager.getMissionTypeDataByName = function(manager, name)
        local data = getTypeData(manager, name)
        if data == nil then
            local key = tostring(name)
            if not reported[key] then
                reported[key] = true
                local registered = {}
                for index, missionType in ipairs(manager.missionTypes or {}) do
                    registered[#registered + 1] =
                        string.format("%d:%s", index, tostring(missionType.name))
                end
                local isServer = g_currentMission ~= nil
                    and g_currentMission:getIsServer() or false
                local diagnostic = name == nil
                    and "[ContractRating] СЕТЕВАЯ МИССИЯ БЕЗ ИМЕНИ ТИПА: name=%s, server=%s, types=[%s]"
                    or "[ContractRating] НЕ ЗАРЕГИСТРИРОВАН ТИП МИССИИ: name=%s, server=%s, types=[%s]"
                Logging.warning(diagnostic, key, tostring(isServer),
                    table.concat(registered, ", "))
            end
        end
        return data
    end
    MissionTayga.missionTypeDiagnosticsInstalled = true
end


-- Выводит состояние штатной системы контрактов на удаление камней после загрузки карты.
-- Диагностика не изменяет генерацию и выполняется только на сервере.
function MissionTayga.logDestructibleRockMissionDiagnostics(self)
    if not self:getIsServer() then
        return
    end

    local manager = g_missionManager
    if manager == nil then
        Logging.warning("[RockMission] Менеджер миссий не создан")
        return
    end

    local typeName = "destructibleRockMission"
    local missionType = manager:getMissionType(typeName)
    Logging.info("[RockMission] Регистрация типа: name=%s, registered=%s, typeId=%s",
        typeName, tostring(missionType ~= nil),
        missionType ~= nil and tostring(missionType.typeId) or "nil")

    local spotsPath = Utils.getFilename("map/missions/destructibleRocksSpots.i3d", self.baseDirectory)
    Logging.info("[RockMission] Файл точек: path=%s, exists=%s, configuredMaxInstances=6",
        tostring(spotsPath), tostring(fileExists(spotsPath)))

    -- Считаем уже созданные задания, не предполагая структуру внутренних генераторов.
    local total, rockCount = 0, 0
    for _, mission in pairs(manager.missions or {}) do
        total = total + 1
        if mission.type ~= nil and mission.type.name == typeName then
            rockCount = rockCount + 1
        end
    end
    Logging.info("[RockMission] После запуска карты: allMissions=%d, rockMissions=%d",
        total, rockCount)
end


-- Логирует каждую штатную попытку создать контракт на удаление камней.
-- Перехват не меняет аргументы, результат и порядок вызова генератора.
function MissionTayga.installRockMissionGenerationDiagnostics()
    if MissionTayga.rockMissionGenerationDiagnosticsInstalled then
        return
    end

    local manager = g_missionManager
    local rockType = manager ~= nil and manager:getMissionType("destructibleRockMission") or nil
    local rockClass = rockType ~= nil and rockType.classObject or nil
    if rockClass == nil or type(rockClass.tryGenerateMission) ~= "function" then
        Logging.warning("[RockMission] Перехват генератора не установлен: type=%s, tryGenerateMission=%s",
            tostring(rockType ~= nil), tostring(rockClass ~= nil and rockClass.tryGenerateMission ~= nil))
        return
    end

    local original = rockClass.tryGenerateMission
    local attempts = 0
    rockClass.tryGenerateMission = function(...)
        attempts = attempts + 1
        local data = rockType.data or {}
        local before = #(manager.missions or {})
        Logging.info("[RockMission] Попытка #%d: missions=%d, instances=%s, maxInstances=%s, generationInProgress=%s",
            attempts, before, tostring(data.numInstances), tostring(data.maxNumInstances),
            tostring(manager.missionGenerationInProgress))

        local mission = original(...)
        Logging.info("[RockMission] Результат #%d: %s, missionsBefore=%d, instances=%s, maxInstances=%s",
            attempts, mission ~= nil and "создан кандидат" or "кандидат не создан",
            before, tostring(data.numInstances), tostring(data.maxNumInstances))
        if mission == nil then
            Logging.info("[RockMission] Попытка #%d отклонена внутри штатного tryGenerateMission; конкретная причина не возвращается",
                attempts)
        end
        return mission
    end

    MissionTayga.rockMissionGenerationDiagnosticsInstalled = true
    Logging.info("[RockMission] Диагностика попыток штатного генератора установлена")
end


-- Создаёт экземпляр миссии карты, загружает собственные модули и сохраняет
-- полный штатный lifecycle Mission00.
function MissionTayga.new(baseDirectory, customMt)
    if TaigaWildlifePaths == nil then
        source(Utils.getFilename("scripts/TaigaWildlifePaths.lua", baseDirectory))
    end
    TaigaWildlifePaths.install(baseDirectory)

    -- Справочник карты загружается один раз после штатного менеджера справки.
    if MapHelpSystem == nil then
        source(Utils.getFilename("scripts/MapHelpSystem.lua", baseDirectory))
    end

    MissionTayga.loadLoggingContractorModules(baseDirectory)
    MissionTayga.installLicensePlateHooks()

    -- Классы и обработчики рейтинга загружаем до запуска игровой миссии.
    if ContractRatingRuntime == nil then
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractRatingLedger.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/events/ContractRatingSyncEvent.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/events/ContractRatingSyncRequestEvent.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/events/ContractRatingAccessDeniedEvent.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractRatingAccess.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractRatingRuntime.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractRatingForestMissionGuard.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractSupplyRotation.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractSupplyCalendar.lua", baseDirectory))
        -- TaigaSupplyMission уже загружен из modDesc.extraSourceFiles и
        -- зарегистрирован как сетевой класс до создания MissionTayga.
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractSupplyStations.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractSupplyVolumes.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractSupplyEconomy.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractSupplySeasonality.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractSupplyCustomers.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractDetailsLayout.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractRatingDialog.lua", baseDirectory))
        source(Utils.getFilename("scripts/ContractRatingSystem/ContractSupplyUnload.lua", baseDirectory))
    end
    -- В extraSourceFiles классы ProductionPoint ещё не существуют.
    -- Подключаем хуки при создании карты, до загрузки XML производств.
    if not ContractRatingProduction.install() then
        Logging.warning("[ContractRating] Не удалось установить контроль minRating при создании карты")
    end
    -- Не допускаем в GUI лесные контракты для земельных ID без Farmland.
    -- Хуки ставятся до загрузки миссий из сохранения и до новой генерации.
    ContractRatingForestMissionGuard.install()
    ContractRatingRuntime.installSaveHook()
    ContractSupplyCalendar.installSaveHook()
    if not ContractSupplyEconomy.loadConfig(baseDirectory) then
        Logging.warning("[ContractRating] Supply economy configuration invalid")
    end
    if not ContractSupplyVolumes.loadConfig(baseDirectory) then
        Logging.warning("[ContractRating] Supply volume configuration invalid")
    end
    ContractSupplyUnload.install()
    ContractDetailsLayout.install()
    ContractRatingDialog.install(baseDirectory)
    MissionTayga.installMissionTypeDiagnostics()
    -- Тип должен существовать до инициализации XML-схем менеджера миссий.
    if g_missionManager:getMissionType(TaigaSupplyMission.TYPE_NAME) == nil then
        g_missionManager:registerMissionType(TaigaSupplyMission, TaigaSupplyMission.TYPE_NAME, 3)
    end
    MissionTayga.installRockMissionGenerationDiagnostics()
    local supplyType = g_missionManager:getMissionType(TaigaSupplyMission.TYPE_NAME)
    Logging.info("[ContractRating] Тип поставки: registered=%s, typeId=%s, count=%d, networkClass=%s",
        tostring(supplyType ~= nil),
        supplyType ~= nil and tostring(supplyType.typeId) or "nil",
        #(g_missionManager.missionTypes or {}),
        tostring(TaigaSupplyMission.className))

    -- Схема missions.xml создаётся раньше, чем загружается класс нашей миссии.
    -- Если штатный обход типов уже завершён, регистрируем пути вручную.
    -- На раннем этапе штатный MissionManager выполнит эту регистрацию сам.
    local saveSchema = MissionManager.xmlSchemaSavegame
    if saveSchema ~= nil and saveSchema.paths ~= nil then
        local missionKey = string.format("missions.%s(?)", TaigaSupplyMission.TYPE_NAME)
        if saveSchema.paths[missionKey .. ".supply#stationKind"] == nil then
            TaigaSupplyMission.registerSavegameXMLPaths(saveSchema, missionKey)
            Logging.info("[ContractRating] Схема сохранения taigaSupplyMission зарегистрирована")
        end
    end
    ContractRatingAccess.loadConfig(baseDirectory)
    if not ContractRatingRuntime.loadRatingConfig(baseDirectory) then
        Logging.warning(
            "[ContractRating] Некорректная конфигурация рейтинга поставок; используются +3/-6")
    end
    ContractRatingAccess.install()

    -- Интервал попыток генерации контрактов: 30 игровых минут.
    MissionManager.MISSION_GENERATION_INTERVAL = 1800000
	
    MushroomManager.installHooks()
    local mission = MissionTayga:superClass().new(baseDirectory, customMt or MissionTayga_mt)
    -- Подключаем радиостанцию к конкретному SoundPlayer до регистрации
    -- пользовательских действий и до старта миссии.
    mission.taigaRadio = TaigaRadio.new(baseDirectory)
    mission.taigaRadio:install()

    -- Реестр подвижных приёмников наполняется только после загрузки map.i3d.
    mission.taigaRadioMapReceivers = TaigaRadioMapReceivers.new(mission)
    return mission
end


-- Регистрирует ровно три переносных радио как сетевые PhysicsObject.
-- Штатная findDynamicObjects продолжает обслуживать остальные объекты карты.
-- Кратковременная смена типа нужна, чтобы базовая функция не удалила
-- их динамическую физику при отсутствии mpCreatePhysicsObject в I3D.
function MissionTayga:findDynamicObjects(node)
    if not self.missionDynamicInfo.isMultiplayer then
        return MissionTayga:superClass().findDynamicObjects(self, node)
    end

    local radios = {}
    for i = 0, getNumOfChildren(node) - 1 do
        local child = getChildAt(node, i)
        if getRigidBodyType(child) == RigidBodyType.DYNAMIC
            and getUserAttribute(child, "mpCreatePhysicsObject") ~= true then
            local body, display, trigger = TaigaRadioMapReceivers.findModelNodes(child)
            if body ~= nil and display ~= nil and trigger ~= nil then
                setRigidBodyType(child, RigidBodyType.KINEMATIC)
                radios[#radios + 1] = child
            end
        end
    end

    MissionTayga:superClass().findDynamicObjects(self, node)

    for _, child in ipairs(radios) do
        local object = PhysicsObject.new(self:getIsServer(), self:getIsClient())
        self.onCreateObjectSystem:add(object)
        object:loadOnCreate(child)
        object:register(true)
        Logging.info("[TaigaRadio] Сетевая физика приёмника зарегистрирована: %s", getName(child))
    end
end


-- Получает от стандартного загрузчика готовый корневой узел map.i3d.
-- Обнаружение динамических приёмников не требует правки большого I3D-файла.
function MissionTayga:loadMission00Finished(node, arguments)
    if not self.cancelLoading and self.taigaRadioMapReceivers ~= nil then
        self.taigaRadioMapReceivers:discover(node)
    end

    MissionTayga:superClass().loadMission00Finished(self, node, arguments)
end


-- Запускает миссию, применяет увеличенный лимит деревьев и после штатного
-- запуска регистрирует систему подрядчиков на лесоповал.
function MissionTayga:onStartMission()
    if g_treePlantManager ~= nil then
        g_treePlantManager.maxNumTrees = MissionTayga.MAX_NUM_TREES
        Logging.info("Лимит деревьев установлен в 130 000")
    else
        Logging.warning("MissionTayga: g_treePlantManager не найден")
    end

    -- HelpLineManager уже загружен штатным Mission00; GUI прочитает категории при открытии.
    MapHelpSystem.load(self, "help/mapHelp.xml")

    MissionTayga:superClass().onStartMission(self)
    self.taigaMushrooms = MushroomManager.new(self)

    -- В начале каждой игровой сессии сервер включает приёмники с громкостью 40%.
    -- Для клиентов состояние доставляется существующими сетевыми событиями.
    if self.taigaRadioMapReceivers ~= nil then
        self.taigaRadioMapReceivers:startAllReceiversOnMissionStart()
    end

    MissionTayga.logDestructibleRockMissionDiagnostics(self)

    -- После полной клиентской загрузки повторяем запрос снимка состояния.
    -- Повторное состояние не перезапускает уже звучащий трек.
    if self:getIsClient() and not self:getIsServer() then
        TaigaRadioMapReceiverEvent.requestSnapshot()
    end

    self.loggingContractor = LoggingContractor.new(self)
    self.loggingContractor:initialize()
    self.loggingContractor:loadFromSavegame()

    -- Рейтинг загружается только на сервере, результаты обрабатываются после старта.
    self.contractRatingRuntime = ContractRatingRuntime.new(self)
    self.contractRatingRuntime:start()
    -- Сохранённые активные рецепты проверяются после загрузки рейтинга.
    ContractRatingProduction.enforceAll()
    -- К этому моменту типы продукции карты и сторонних модов уже зарегистрированы.
    if not ContractSupplyStations.loadConfig(self.baseDirectory) then
        Logging.warning("[ContractRating] Pallet selling station configuration invalid")
    end
    if not ContractSupplySeasonality.loadConfig(self.baseDirectory) then
        Logging.warning("[ContractRating] Seasonal product configuration invalid after map load")
    end
    if not ContractSupplyCustomers.loadConfig(self.baseDirectory) then
        Logging.warning("[ContractRating] Supply customer configuration invalid")
    end
    self.contractSupplyCalendar = ContractSupplyCalendar.new(self)
    self.contractSupplyCalendar:start()
    -- GUI может загрузиться позднее конструктора миссии.
    if not ContractDetailsLayout.install() then
        Logging.info("[ContractRating] Contracts GUI hook not installed at mission start")
    end
    -- Повторная проверка: GUI контрактов мог быть создан после конструктора.
    ContractRatingDialog.install(self.baseDirectory)
    if self:getIsClient() and not self:getIsServer() then
        ContractRatingSyncRequestEvent.sendEvent()
    end
end


-- Отдаёт новому игроку текущее состояние радио в штатной фазе синхронизации.
function MissionTayga:sendInitialClientState(connection, user, farm)
    MissionTayga:superClass().sendInitialClientState(self, connection, user, farm)
    if self.taigaRadioMapReceivers ~= nil then
        self.taigaRadioMapReceivers:sendSnapshot(connection)
    end
end


-- После штатной отправки split-shape update открывает подрядчику следующий
-- сетевой шаг изменения древесины.
function MissionTayga:onConnectionsUpdateTick(dt)
    MissionTayga:superClass().onConnectionsUpdateTick(self, dt)

    if self.loggingContractor ~= nil then
        self.loggingContractor:onNetworkUpdateTick()
    end
end


-- Передаёт серверный update в систему подрядчиков после штатного update миссии.
function MissionTayga:update(dt)
    MissionTayga:superClass().update(self, dt)
    if self.mapHelpStartup ~= nil then MapHelpSystem.updateStartup(self, dt) end
    if self.taigaMushrooms ~= nil then self.taigaMushrooms:update(dt) end

    if self.loggingContractor ~= nil then
        self.loggingContractor:update(dt)
    end

    if self.contractSupplyCalendar ~= nil then
        self.contractSupplyCalendar:update(dt)
    end

    if self.taigaRadioMapReceivers ~= nil then
        self.taigaRadioMapReceivers:update(dt)
    end
end


-- Рисует штатный HUD, затем поверх него компактный прогресс активных договоров.
function MissionTayga:draw()
    MissionTayga:superClass().draw(self)

    if self.loggingContractor ~= nil then
        self.loggingContractor:draw()
    end
end


-- Освобождает ресурсы собственных систем карты перед удалением Mission00.
function MissionTayga:delete()
    if self.cancelHelpUpdate ~= nil then MapHelpSystem.cancelStartup(self) end
    if self.taigaMushrooms ~= nil then
        self.taigaMushrooms:delete()
        self.taigaMushrooms = nil
    end
    if self.contractSupplyCalendar ~= nil then
        self.contractSupplyCalendar:delete()
        self.contractSupplyCalendar = nil
    end

    if self.contractRatingRuntime ~= nil then
        self.contractRatingRuntime:delete()
        self.contractRatingRuntime = nil
    end

    if self.loggingContractor ~= nil then
        self.loggingContractor:delete()
        self.loggingContractor = nil
    end

    if self.taigaRadioMapReceivers ~= nil then
        self.taigaRadioMapReceivers:delete()
        self.taigaRadioMapReceivers = nil
    end

    if self.taigaRadio ~= nil then
        self.taigaRadio:delete()
        self.taigaRadio = nil
    end

    MissionTayga:superClass().delete(self)
end
