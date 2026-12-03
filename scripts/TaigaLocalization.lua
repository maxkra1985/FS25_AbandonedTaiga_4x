-- UI lookup shared by map subsystems. Identifiers and game state remain language-neutral.
TaigaLocalization = {}
TaigaLocalization.MOD_NAME = g_currentModName
function TaigaLocalization.get(key)
    return g_i18n:getText(key, TaigaLocalization.MOD_NAME)
end
function TaigaLocalization.resolve(value)
    if value == nil then return "" end
    if string.sub(value, 1, 6) == "$l10n_" then
        return TaigaLocalization.get(string.sub(value, 7))
    end
    local entry = TaigaLocalization.legacyTexts[value]
    return entry ~= nil and g_i18n:getText(entry[1], entry[2]) or value
end
-- Unit separators preserve spaces, punctuation and empty local message prefixes.
function TaigaLocalization.message(key, ...)
    local parts = {"$l10n_" .. key}
    for _, value in ipairs({...}) do parts[#parts + 1] = tostring(value) end
    return table.concat(parts, "\31")
end
function TaigaLocalization.resolveMessage(value)
    if value == nil then return "" end
    local parts = {}
    for part in string.gmatch(value, "[^\31]+") do parts[#parts + 1] = part end
    if #parts < 2 then return TaigaLocalization.resolve(value) end
    local text = TaigaLocalization.resolve(parts[1])
    local args = {}
    for index = 2, #parts do
        local part = parts[index]
        if string.sub(part, 1, 6) == "money:" then
            part = g_i18n:formatMoney(tonumber(string.sub(part, 7)) or 0, 0, true, true)
        else
            part = tonumber(part) or part
        end
        args[#args + 1] = part
    end
    return string.format(text, unpack(args))
end

-- Resolve display strings from older saves and from hosts using another language.
TaigaLocalization.legacyTexts = {
    ["Barrel-pickled cucumbers"] = {"taiga_barrel_pickled_cucumbers_bb6ae", "FS25_AbandonedTaiga_4x"},
    ["Barrel-pickled tomatoes"] = {"taiga_barrel_pickled_tomatoes_c7a7d", "FS25_AbandonedTaiga_4x"},
    ["Beef"] = {"fillType_beef", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Bottled buffalo milk"] = {"milkProcessing_buffalomilkBottled", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Bottled goat milk"] = {"milkProcessing_goatmilkBottled", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Bottled milk"] = {"milkProcessing_milkBottled", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Buffalo mozzarella"] = {"milkProcessing_buffalomozzarella", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Butter aus Büffelmilch"] = {"milkProcessing_butter_buffaloMilk", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Butter aus Kuhmilch"] = {"milkProcessing_butter_milk", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Butter aus Ziegenmilch"] = {"milkProcessing_butter_goatMilk", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Butter from buffalo milk"] = {"milkProcessing_butter_buffaloMilk", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Butter from cow milk"] = {"milkProcessing_butter_milk", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Butter from goat milk"] = {"milkProcessing_butter_goatMilk", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Büffelmilch in Flaschen"] = {"milkProcessing_buffalomilkBottled", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Büffelmozzarella"] = {"milkProcessing_buffalomozzarella", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Cabbage"] = {"taiga_cabbage_7e170", "FS25_AbandonedTaiga_4x"},
    ["Cheese from cow milk"] = {"milkProcessing_cheese", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Chicken fillet"] = {"fillType_chickenmeat", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Cleaning barley"] = {"taiga_cleaning_barley_bf5ab", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Cleaning barley with seed selection [rating 10]"] = {"taiga_cleaning_barley_with_seed_selection_rating_8f731", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Cleaning oats"] = {"taiga_cleaning_oats_c10fc", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Cleaning oats with seed selection [rating 10]"] = {"taiga_cleaning_oats_with_seed_selection_rating_cf523", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Cleaning sorghum"] = {"taiga_cleaning_sorghum_db5f0", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Cleaning sorghum with seed selection [rating 10]"] = {"taiga_cleaning_sorghum_with_seed_selection_rating_5b255", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Cleaning wheat"] = {"taiga_cleaning_wheat_93a30", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Cleaning wheat with seed selection [rating 10]"] = {"taiga_cleaning_wheat_with_seed_selection_rating_1f6c0", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Condensed milk"] = {"milkProcessing_condensedMilk", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Cucumbers"] = {"taiga_cucumbers_51509", "FS25_AbandonedTaiga_4x"},
    ["Diesel aus Raps"] = {"dieselProduction_canola", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Diesel aus Soja"] = {"dieselProduction_soybean", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Diesel aus Sonnenblumen"] = {"dieselProduction_sunflower", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Diesel from canola"] = {"dieselProduction_canola", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Diesel from soybeans"] = {"dieselProduction_soybean", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Diesel from sunflowers"] = {"dieselProduction_sunflower", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Erdbeeren"] = {"taiga_strawberries_f07b3", "FS25_AbandonedTaiga_4x"},
    ["Erdbeermarmelade"] = {"taiga_strawberry_jam_a3218", "FS25_AbandonedTaiga_4x"},
    ["Fassgurken"] = {"taiga_barrel_pickled_cucumbers_bb6ae", "FS25_AbandonedTaiga_4x"},
    ["Fasstomaten"] = {"taiga_barrel_pickled_tomatoes_c7a7d", "FS25_AbandonedTaiga_4x"},
    ["Futtermischwerk Nord"] = {"taiga_northern_feed_mill_320d6", "FS25_AbandonedTaiga_4x"},
    ["Gerste reinigen"] = {"taiga_cleaning_barley_bf5ab", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Gerste reinigen und Saatgut auswählen [Bewertung 10]"] = {"taiga_cleaning_barley_with_seed_selection_rating_8f731", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Goat cheese"] = {"milkProcessing_goatcheese", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Gurken"] = {"taiga_cucumbers_51509", "FS25_AbandonedTaiga_4x"},
    ["Hafer reinigen"] = {"taiga_cleaning_oats_c10fc", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Hafer reinigen und Saatgut auswählen [Bewertung 10]"] = {"taiga_cleaning_oats_with_seed_selection_rating_cf523", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Hammelfleisch"] = {"fillType_mutton", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Hähnchenfilet"] = {"fillType_chickenmeat", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Kohl"] = {"taiga_cabbage_7e170", "FS25_AbandonedTaiga_4x"},
    ["Kondensmilch"] = {"milkProcessing_condensedMilk", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Käse aus Kuhmilch"] = {"milkProcessing_cheese", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Lipinsky livestock complex"] = {"taiga_lipinsky_livestock_complex_56c85", "FS25_AbandonedTaiga_4x"},
    ["Magermilchpulver"] = {"milkProcessing_skimmedMilkPowder", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Milch in Flaschen"] = {"milkProcessing_milkBottled", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Mutton"] = {"fillType_mutton", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Northern feed mill"] = {"taiga_northern_feed_mill_320d6", "FS25_AbandonedTaiga_4x"},
    ["Pork"] = {"fillType_porc", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Priozersk heat and power company"] = {"taiga_priozersk_heat_and_power_company_c9390", "FS25_AbandonedTaiga_4x"},
    ["Regional retail chain"] = {"taiga_regional_retail_chain_6ca3c", "FS25_AbandonedTaiga_4x"},
    ["Regionale Handelskette"] = {"taiga_regional_retail_chain_6ca3c", "FS25_AbandonedTaiga_4x"},
    ["Rindfleisch"] = {"fillType_beef", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Sauerkraut"] = {"taiga_sauerkraut_cf5bc", "FS25_AbandonedTaiga_4x"},
    ["Schweinefleisch"] = {"fillType_porc", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Siberian timber processing plant"] = {"taiga_siberian_timber_processing_plant_4788b", "FS25_AbandonedTaiga_4x"},
    ["Sibirisches Holzverarbeitungswerk"] = {"taiga_siberian_timber_processing_plant_4788b", "FS25_AbandonedTaiga_4x"},
    ["Skimmed milk powder"] = {"milkProcessing_skimmedMilkPowder", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Sorghum reinigen"] = {"taiga_cleaning_sorghum_db5f0", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Sorghum reinigen und Saatgut auswählen [Bewertung 10]"] = {"taiga_cleaning_sorghum_with_seed_selection_rating_5b255", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Strawberries"] = {"taiga_strawberries_f07b3", "FS25_AbandonedTaiga_4x"},
    ["Strawberry jam"] = {"taiga_strawberry_jam_a3218", "FS25_AbandonedTaiga_4x"},
    ["Taiga construction company"] = {"taiga_taiga_construction_company_7e5a1", "FS25_AbandonedTaiga_4x"},
    ["Taiga-Bauunternehmen"] = {"taiga_taiga_construction_company_7e5a1", "FS25_AbandonedTaiga_4x"},
    ["Tomaten"] = {"taiga_tomatoes_81f61", "FS25_AbandonedTaiga_4x"},
    ["Tomatoes"] = {"taiga_tomatoes_81f61", "FS25_AbandonedTaiga_4x"},
    ["Viehzuchtbetrieb Lipinski"] = {"taiga_lipinsky_livestock_complex_56c85", "FS25_AbandonedTaiga_4x"},
    ["Weizen reinigen"] = {"taiga_cleaning_wheat_93a30", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Weizen reinigen und Saatgut auswählen [Bewertung 10]"] = {"taiga_cleaning_wheat_with_seed_selection_rating_1f6c0", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Wärme- und Energieversorger Priozersk"] = {"taiga_priozersk_heat_and_power_company_c9390", "FS25_AbandonedTaiga_4x"},
    ["Ziegenkäse"] = {"milkProcessing_goatcheese", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Ziegenmilch in Flaschen"] = {"milkProcessing_goatmilkBottled", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Баранина"] = {"fillType_mutton", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Бочковые огурцы"] = {"taiga_barrel_pickled_cucumbers_bb6ae", "FS25_AbandonedTaiga_4x"},
    ["Бочковые помидоры"] = {"taiga_barrel_pickled_tomatoes_c7a7d", "FS25_AbandonedTaiga_4x"},
    ["Буйволиная моцарелла"] = {"milkProcessing_buffalomozzarella", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Буйволиное молоко в бутылках"] = {"milkProcessing_buffalomilkBottled", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Говядина"] = {"fillType_beef", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Дизель из канолы"] = {"dieselProduction_canola", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Дизель из подсолнечника"] = {"dieselProduction_sunflower", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Дизель из сои"] = {"dieselProduction_soybean", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Капуста"] = {"taiga_cabbage_7e170", "FS25_AbandonedTaiga_4x"},
    ["Квашеная капуста"] = {"taiga_sauerkraut_cf5bc", "FS25_AbandonedTaiga_4x"},
    ["Квашенная капуста"] = {"taiga_sauerkraut_cf5bc", "FS25_AbandonedTaiga_4x"},
    ["Клубника"] = {"taiga_strawberries_f07b3", "FS25_AbandonedTaiga_4x"},
    ["Клубничное варенье"] = {"taiga_strawberry_jam_a3218", "FS25_AbandonedTaiga_4x"},
    ["Козий сыр"] = {"milkProcessing_goatcheese", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Козье молоко в бутылках"] = {"milkProcessing_goatmilkBottled", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Липинский животноводческий комплекс"] = {"taiga_lipinsky_livestock_complex_56c85", "FS25_AbandonedTaiga_4x"},
    ["Масло из буйволиного молока"] = {"milkProcessing_butter_buffaloMilk", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Масло из козьего молока"] = {"milkProcessing_butter_goatMilk", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Масло из коровьего молока"] = {"milkProcessing_butter_milk", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Молоко в бутылках"] = {"milkProcessing_milkBottled", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Огурцы"] = {"taiga_cucumbers_51509", "FS25_AbandonedTaiga_4x"},
    ["Очистка овса"] = {"taiga_cleaning_oats_c10fc", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Очистка овса с отбором семян [рейтинг 10]"] = {"taiga_cleaning_oats_with_seed_selection_rating_cf523", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Очистка пшеницы"] = {"taiga_cleaning_wheat_93a30", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Очистка пшеницы с отбором семян [рейтинг 10]"] = {"taiga_cleaning_wheat_with_seed_selection_rating_1f6c0", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Очистка сорго"] = {"taiga_cleaning_sorghum_db5f0", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Очистка сорго с отбором семян [рейтинг 10]"] = {"taiga_cleaning_sorghum_with_seed_selection_rating_5b255", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Очистка ячменя"] = {"taiga_cleaning_barley_bf5ab", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Очистка ячменя с отбором семян [рейтинг 10]"] = {"taiga_cleaning_barley_with_seed_selection_rating_8f731", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Помидоры"] = {"taiga_tomatoes_81f61", "FS25_AbandonedTaiga_4x"},
    ["Приозёрская теплоэнергетическая компания"] = {"taiga_priozersk_heat_and_power_company_c9390", "FS25_AbandonedTaiga_4x"},
    ["Региональная торговая сеть"] = {"taiga_regional_retail_chain_6ca3c", "FS25_AbandonedTaiga_4x"},
    ["Свинина"] = {"fillType_porc", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Сгущённое молоко"] = {"milkProcessing_condensedMilk", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Северный комбикормовый завод"] = {"taiga_northern_feed_mill_320d6", "FS25_AbandonedTaiga_4x"},
    ["Сибирский деревообрабатывающий комбинат"] = {"taiga_siberian_timber_processing_plant_4788b", "FS25_AbandonedTaiga_4x"},
    ["Сухое обезжиренное молоко"] = {"milkProcessing_skimmedMilkPowder", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Сыр из коровьего молока"] = {"milkProcessing_cheese", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["Таёжная строительная компания"] = {"taiga_taiga_construction_company_7e5a1", "FS25_AbandonedTaiga_4x"},
    ["Филе куриное"] = {"fillType_chickenmeat", "FS25_AbandonedTaiga_BuildingsUnderConstruction"},
    ["бочковые помидоры"] = {"taiga_barrel_pickled_tomatoes_c7a7d", "FS25_AbandonedTaiga_4x"},
    ["капуста"] = {"taiga_cabbage_7e170", "FS25_AbandonedTaiga_4x"},
    ["клубничное варенье"] = {"taiga_strawberry_jam_a3218", "FS25_AbandonedTaiga_4x"},
}
