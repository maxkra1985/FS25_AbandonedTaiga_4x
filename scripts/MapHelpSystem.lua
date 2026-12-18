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
    mission.mapHelpLoaded = true

    Logging.info("%s Справочник карты %s: файлов=%d, разделов=%d, статей=%d",
        LOG_PREFIX, customEnvironment, fileCount, categoryCount, pageCount)
end
