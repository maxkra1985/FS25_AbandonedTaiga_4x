--[[
    MapHelpSystem — универсальная загрузка справочника карты.
    Каждый раздел хранится в штатном формате GIANTS helpLines.
    Справочник регистрируется в окружении карты, отдельно от базовой игры.
]]

MapHelpSystem = {}

local LOG_PREFIX = "[MapHelpSystem]"

-- Проверяет наличие заголовка категории и всех её страниц.
-- Пустые категории не передаются в GUI, который ожидает список страниц.
function MapHelpSystem.validateCategory(xmlFile, key)
    if string.isNilOrWhitespace(xmlFile:getString(key .. "#title")) then
        return nil
    end

    local pageCount = 0
    for _, pageKey in xmlFile:iterator(key .. ".page") do
        if string.isNilOrWhitespace(xmlFile:getString(pageKey .. "#title")) then
            return nil
        end
        pageCount = pageCount + 1
    end

    return pageCount > 0 and pageCount or nil
end


-- Загружает один XML-раздел штатным HelpLineManager.
-- Локализация, структура страниц и изображения обрабатываются кодом игры.
function MapHelpSystem.loadSection(manager, filename, baseDirectory, customEnvironment)
    if not fileExists(filename) then
        Logging.warning("%s Файл раздела не найден: %s", LOG_PREFIX, filename)
        return 0, 0
    end

    local xmlFile = XMLFile.load("mapHelpSection", filename)
    if xmlFile == nil then
        Logging.warning("%s Не удалось открыть раздел: %s", LOG_PREFIX, filename)
        return 0, 0
    end

    local categoryCount, pageCount = 0, 0
    for _, key in xmlFile:iterator("helpLines.category") do
        local count = MapHelpSystem.validateCategory(xmlFile, key)
        if count == nil then
            Logging.warning("%s Пропущена категория без заголовка или страниц: %s (%s)",
                LOG_PREFIX, filename, key)
        else
            -- addModCategory регистрирует окружение в переключателе справочников.
            local ok, err = pcall(manager.addModCategory, manager, xmlFile, key, baseDirectory, customEnvironment)
            if ok then
                categoryCount = categoryCount + 1
                pageCount = pageCount + count
            else
                Logging.warning("%s Ошибка загрузки категории %s (%s): %s",
                    LOG_PREFIX, filename, key, tostring(err))
            end
        end
    end

    xmlFile:delete()
    if categoryCount == 0 then
        Logging.warning("%s Нет пригодных категорий: %s", LOG_PREFIX, filename)
    end
    return categoryCount, pageCount
end



-- Регистрирует атлас через штатный OverlayManager.
-- Префикс должен быть глобально уникальным: HelpFrame ищет sliceId без customEnvironment.
-- Отсутствие текстуры или конфликт имён не должны прерывать загрузку справочника.
function MapHelpSystem.loadAtlas(filename, prefix)
    local manager = g_overlayManager
    if manager == nil or type(manager.addTextureConfigFile) ~= "function" or manager.textureConfigs == nil then
        Logging.warning("%s Менеджер атласов недоступен: %s", LOG_PREFIX, prefix)
        return false
    end

    local existing = manager.textureConfigs[prefix]
    if existing ~= nil and existing.xmlFilename ~= filename then
        Logging.warning("%s Префикс атласа уже занят: %s (%s)", LOG_PREFIX, prefix, tostring(existing.xmlFilename))
        return false
    end

    if not fileExists(filename) then
        Logging.warning("%s XML атласа не найден: %s", LOG_PREFIX, filename)
        return false
    end

    local xmlFile = XMLFile.load("mapHelpAtlas", filename)
    if xmlFile == nil then
        Logging.warning("%s Не удалось открыть XML атласа: %s", LOG_PREFIX, filename)
        return false
    end

    -- OverlayManager разрешает имя текстуры относительно каталога XML атласа.
    -- Проверяем обязательные данные до регистрации, включая отсутствие самой текстуры.
    local image = xmlFile:getString("texture.meta.filename")
    local width = xmlFile:getInt("texture.meta.size#width")
    local height = xmlFile:getInt("texture.meta.size#height")
    local valid = not string.isNilOrWhitespace(image)
        and width ~= nil and width > 0 and height ~= nil and height > 0

    local sliceCount = 0
    local ids = {}
    if valid then
        for _, key in xmlFile:iterator("texture.slices.slice") do
            local id = xmlFile:getString(key .. "#id")
            local uvs = xmlFile:getString(key .. "#uvs")
            local tokens = {}
            if uvs ~= nil then
                for token in uvs:gmatch("%S+") do
                    tokens[#tokens + 1] = token
                end
            end
            if string.isNilOrWhitespace(id) or id:find("%.") ~= nil or ids[id] or #tokens ~= 4 then
                Logging.warning("%s Некорректная ячейка атласа: %s (%s)", LOG_PREFIX, filename, key)
                valid = false
                break
            end
            ids[id] = true
            sliceCount = sliceCount + 1
        end
    end
    xmlFile:delete()

    if not valid or sliceCount == 0 then
        Logging.warning("%s Некорректное описание атласа: %s", LOG_PREFIX, filename)
        return false
    end

    local imageFilename = Utils.getDirectory(filename) .. image
    if not fileExists(imageFilename) then
        Logging.info("%s Атлас %s пока без текстуры: %s; миниатюры скрыты", LOG_PREFIX, prefix, imageFilename)
        return false
    end

    -- Менеджер атласов живёт дольше миссии: при повторном входе в карту
    -- используем уже зарегистрированный атлас, не трогая атласы других модов.
    if existing == nil then
        local ok, err = pcall(manager.addTextureConfigFile, manager, filename, prefix)
        if not ok then
            Logging.warning("%s Ошибка регистрации атласа %s: %s", LOG_PREFIX, prefix, tostring(err))
            return false
        end
    end

    local config = manager.textureConfigs[prefix]
    if config == nil or config.slices == nil then
        Logging.warning("%s Атлас не зарегистрирован: %s", LOG_PREFIX, prefix)
        return false
    end

    local registeredCount = 0
    for _ in pairs(config.slices) do
        registeredCount = registeredCount + 1
    end
    if registeredCount == 0 then
        Logging.warning("%s Атлас без зарегистрированных ячеек: %s", LOG_PREFIX, prefix)
        return false
    end

    Logging.info("%s Атлас %s: ячеек=%d", LOG_PREFIX, prefix, registeredCount)
    return true
end


-- Загружает все атласы, перечисленные в оглавлении карты, до загрузки статей.
-- Таблица состояния позволяет отличить отсутствующую текстуру от загруженной.
function MapHelpSystem.loadAtlases(manifest, baseDirectory)
    local status = {}
    local count = 0
    for _, key in manifest:iterator("mapHelp.atlas") do
        local path = manifest:getString(key .. "#filename")
        local prefix = manifest:getString(key .. "#prefix")
        if string.isNilOrWhitespace(path) or string.isNilOrWhitespace(prefix)
            or prefix:match("^[%w_%-]+$") == nil then
            Logging.warning("%s Не указан файл или некорректен префикс атласа: %s", LOG_PREFIX, key)
        elseif status[prefix] ~= nil then
            Logging.warning("%s Повторный префикс атласа пропущен: %s", LOG_PREFIX, prefix)
        else
            local loaded = MapHelpSystem.loadAtlas(Utils.getFilename(path, baseDirectory), prefix)
            status[prefix] = loaded
            if loaded then
                count = count + 1
            end
        end
    end
    return status, count
end


-- Проверяет ссылки миниатюр только в новых категориях этой карты.
-- Убирает неразрешимые ссылки из данных GUI, иначе штатный HelpFrame
-- будет выдавать предупреждение при каждом отображении строки списка.
function MapHelpSystem.validateThumbnails(manager, customEnvironment, firstCategory, atlasStatus)
    local categories = manager:getCategories(customEnvironment) or {}
    local configs = g_overlayManager ~= nil and g_overlayManager.textureConfigs or {}
    local validCount, missingCount = 0, 0
    local reported = {}
    for i = firstCategory, #categories do
        for _, page in ipairs(categories[i].pages) do
            local id = page.iconSliceId
            if id ~= nil then
                local prefix, sliceId = id:match("^([^.]+)%.([^.]+)$")
                local config = prefix ~= nil and configs[prefix] or nil
                local available = (prefix ~= nil and atlasStatus[prefix] ~= false)
                    and config ~= nil and config.slices ~= nil and config.slices[sliceId] ~= nil
                if available then
                    validCount = validCount + 1
                else
                    page.iconSliceId = nil
                    missingCount = missingCount + 1
                    -- Ошибка регистрации атласа уже диагностирована выше.
                    if (prefix == nil or atlasStatus[prefix] ~= false) and not reported[id] then
                        Logging.warning("%s Не найдена миниатюра: %s", LOG_PREFIX, id)
                        reported[id] = true
                    end
                end
            end
        end
    end
    return validCount, missingCount
end


-- Загружает список разделов из отдельного XML-оглавления.
-- Вызывать после штатной загрузки HelpLineManager, до открытия справки.
-- Серверу без клиента справочник не нужен; повторный вызов не дублирует данные.
function MapHelpSystem.load(mission, manifestPath)
    if not mission:getIsClient() or mission.mapHelpLoaded then
        return
    end

    local manager = g_helpLineManager
    if manager == nil or not manager.loadedMapData or type(manager.addModCategory) ~= "function" then
        Logging.warning("%s Штатный менеджер справки недоступен", LOG_PREFIX)
        return
    end

    local filename = Utils.getFilename(manifestPath, mission.baseDirectory)
    local customEnvironment, baseDirectory = Utils.getModNameAndBaseDirectory(filename)
    if string.isNilOrWhitespace(customEnvironment) then
        Logging.warning("%s Не удалось определить окружение карты: %s", LOG_PREFIX, filename)
        return
    end

    if not fileExists(filename) then
        Logging.warning("%s Оглавление не найдено: %s", LOG_PREFIX, filename)
        return
    end

    local manifest = XMLFile.load("mapHelpManifest", filename)
    if manifest == nil then
        Logging.warning("%s Не удалось открыть оглавление: %s", LOG_PREFIX, filename)
        return
    end

    local atlasStatus, atlasCount = MapHelpSystem.loadAtlases(manifest, baseDirectory)
    local categories = manager:getCategories(customEnvironment) or {}
    local firstCategory = #categories + 1

    local visited = {}
    local fileCount, categoryCount, pageCount = 0, 0, 0
    for _, key in manifest:iterator("mapHelp.section") do
        local path = manifest:getString(key .. "#filename")
        if string.isNilOrWhitespace(path) then
            Logging.warning("%s Не указан файл раздела: %s", LOG_PREFIX, key)
        else
            local sectionFilename = Utils.getFilename(path, baseDirectory)
            if not visited[sectionFilename] then
                visited[sectionFilename] = true
                local categories, pages = MapHelpSystem.loadSection(
                    manager, sectionFilename, baseDirectory, customEnvironment)
                if categories > 0 then
                    fileCount = fileCount + 1
                    categoryCount = categoryCount + categories
                    pageCount = pageCount + pages
                end
            else
                Logging.warning("%s Повторный файл раздела пропущен: %s", LOG_PREFIX, sectionFilename)
            end
        end
    end

    manifest:delete()
    local validIcons, missingIcons = MapHelpSystem.validateThumbnails(
        manager, customEnvironment, firstCategory, atlasStatus)
    mission.mapHelpLoaded = true
    if pageCount > 0 then
        mission.mapHelpStartup = {environment = customEnvironment, section = firstCategory, elapsed = 0}
    end

    Logging.info("%s Миниатюры: атласов=%d, доступно=%d, скрыто=%d",
        LOG_PREFIX, atlasCount, validIcons, missingIcons)

    Logging.info("%s Справочник карты %s: файлов=%d, разделов=%d, статей=%d",
        LOG_PREFIX, customEnvironment, fileCount, categoryCount, pageCount)
end

-- В списке справки могут быть другие моды. Ищем название карты, а не номер вкладки.
local function findMapSelector(element, environment, title)
    if type(element.setState) == "function" and type(element.texts) == "table" then
        for index, text in ipairs(element.texts) do
            if text == environment or text == title
                or (type(text) == "string" and type(title) == "string" and utf8ToUpper(text) == utf8ToUpper(title)) then
                return element, index
            end
        end
    end
    for _, child in ipairs(element.elements or {}) do
        local selector, index = findMapSelector(child, environment, title)
        if selector ~= nil then return selector, index end
    end
end

-- Выбираем статью только после того, как GUI действительно открыл HelpFrame.
local function selectMapArticle(frame, request)
    local selector, index = findMapSelector(frame, request.environment, request.title)
    if selector == nil then return false end
    if not request.selected or selector:getState() ~= index then
        selector:setState(index, true)
        request.selected = true
    end
    if selector:getState() ~= index then return false end

    for _, control in pairs(frame) do
        if type(control) == "table" and control.dataSource == frame
            and type(control.setSelectedItem) == "function" then
            control:setSelectedItem(request.section, 1, true, true)
            if control.selectedSectionIndex == request.section and control.selectedIndex == 1 then
                return true
            end
        end
    end
    return false
end

-- В FS25 справка вложена в меню с плитками сохранения и настроек.
local function openHelpTile(menu, frame)
    local hub = menu.currentPage
    if hub ~= nil then
        local click = hub.onClickHelpLine or hub.onClickHelp
        if type(click) == "function" then
            click(hub)
            return
        end
        local button = hub.helpLineButton or hub.helpButton
        if button ~= nil and type(button.raiseClickCallback) == "function" then
            button:raiseClickCallback(true)
            return
        end
    end
    local open = menu.openHelpLineScreen or menu.openHelpScreen
    if type(open) == "function" then
        open(menu)
    else
        menu:goToPage(frame, true)
    end
end

local function advanceHelp(menu, frame, request)
    if g_gui.currentGuiName ~= "InGameMenu" or g_gui:getIsDialogVisible() then
        return true -- закрыто игроком или открыт другой экран
    end
    request.frames = request.frames + 1
    if menu.currentPage ~= frame then
        if request.entered then return true end
        if request.frames == 1 then
            request.initialPage = menu.currentPage
            if menu.pageSave ~= nil then
                menu:goToPage(menu.pageSave, true)
            elseif type(menu.openSaveScreen) == "function" then
                menu:openSaveScreen()
            else
                menu:goToPage(frame, true)
            end
        elseif not request.clicked and menu.currentPage ~= nil
            and (menu.currentPage == menu.pageSave or menu.currentPage ~= request.initialPage
                or request.frames >= 4) then
            request.clicked = true
            Logging.info("%s Переход к справке из %s", LOG_PREFIX, tostring(menu.currentPage.name))
            openHelpTile(menu, frame)
        elseif request.frames == 7 and menu.pagingElement ~= nil then
            -- Резервный переход только для доступной вкладки.
            local paging = menu.pagingElement
            for index, pageId in ipairs(paging.pageMapping or {}) do
                if paging:getPageElementByIndex(pageId) == frame then
                    paging:setPage(index)
                    break
                end
            end
        end
    elseif not request.entered then
        request.entered = true
    elseif selectMapArticle(frame, request) then
        Logging.info("%s Выбрана справка %s, раздел %d, статья 1", LOG_PREFIX,
            request.environment, request.section)
        return true
    end
    if request.frames >= 20 then
        if menu.currentPage ~= frame then
            local names = {}
            for key, value in pairs(InGameMenu or {}) do
                if type(key) == "string" and type(value) == "function"
                    and string.find(string.lower(key), "help", 1, true) then
                    table.insert(names, key)
                end
            end
            Logging.info("%s Методы справки InGameMenu: %s", LOG_PREFIX, table.concat(names, ", "))
        end
        for key, control in pairs(frame) do
            if type(control) == "table" and type(control.texts) == "table" then
                Logging.info("%s %s: %s", LOG_PREFIX, tostring(key), table.concat(control.texts, " | "))
            end
        end
        Logging.warning("%s Автозапуск: вкладка=%s, справка=%s, название=%s, раздел=%d",
            LOG_PREFIX, tostring(menu.currentPage and menu.currentPage.name),
            tostring(frame.name), tostring(request.title), request.section)
        return true
    end
    return false
end

-- В одиночной игре пауза останавливает миссию, но не обновление GUI.
function MapHelpSystem.cancelStartup(mission)
    if mission.cancelHelpUpdate ~= nil then mission.cancelHelpUpdate() end
end

local function openMapHelp(mission, menu, request)
    local frame = menu.pageHelpLine or menu.pageHelp
    if frame == nil or type(menu.goToPage) ~= "function" then
        Logging.warning("%s Вкладка справки недоступна", LOG_PREFIX)
        return
    end
    local mod = g_modManager:getModByName(request.environment)
    request.title = mod ~= nil and mod.title or nil
    request.frames = 0
    g_gui:showGui("InGameMenu")

    local gui = g_gui
    local previous, override = gui.update, rawget(gui, "update")
    local active = true
    local function update(self, dt)
        previous(self, dt)
        if not active then return end
        local ok, done = pcall(advanceHelp, menu, frame, request)
        if not ok or done then
            MapHelpSystem.cancelStartup(mission)
            if not ok then
                Logging.warning("%s Ошибка выбора справки: %s", LOG_PREFIX, tostring(done))
            end
        end
    end
    mission.cancelHelpUpdate = function()
        active = false
        if gui.update == update then gui.update = override end
        mission.cancelHelpUpdate = nil
    end
    gui.update = update
end

-- Запрос живёт только в этой миссии. Ждём закрытия стартовых диалогов и выбора фермы.
function MapHelpSystem.updateStartup(mission, dt)
    local request = mission.mapHelpStartup
    if request == nil then return end
    local menu = g_inGameMenu or mission.inGameMenu
    if menu ~= nil and menu.currentPage ~= nil and g_gui ~= nil and g_gui.currentGuiName == "InGameMenu"
        and (menu.currentPage == menu.pageHelpLine or menu.currentPage == menu.pageHelp) then
        mission.mapHelpStartup = nil
        return
    end
    if menu == nil or g_gui == nil or g_localPlayer == nil or g_gui:getIsGuiVisible()
        or mission:getFarmId() == nil or mission:getFarmId() == FarmManager.SPECTATOR_FARM_ID then
        request.elapsed = 0
        return
    end
    request.elapsed = request.elapsed + dt
    if request.elapsed < 1000 then return end

    mission.mapHelpStartup = nil
    local ok, err = pcall(openMapHelp, mission, menu, request)
    if not ok then
        Logging.warning("%s Не удалось открыть справку карты: %s", LOG_PREFIX, tostring(err))
    end
end
