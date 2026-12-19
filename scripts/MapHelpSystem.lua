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

    Logging.info("%s Миниатюры: атласов=%d, доступно=%d, скрыто=%d",
        LOG_PREFIX, atlasCount, validIcons, missingIcons)

    Logging.info("%s Справочник карты %s: файлов=%d, разделов=%d, статей=%d",
        LOG_PREFIX, customEnvironment, fileCount, categoryCount, pageCount)
end
