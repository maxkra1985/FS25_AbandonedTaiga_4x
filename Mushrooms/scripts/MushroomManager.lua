-- Серверная генерация, общий пространственный список и личные корзинки.
MushroomManager = {}
local MushroomManager_mt = Class(MushroomManager)

-- Загружает настройки; порядок видов фиксирован и используется сетевым протоколом.
function MushroomManager.new(mission)
    local self = setmetatable({}, MushroomManager_mt)
    self.mission = mission
    self.capacity, self.radius, self.halfWidth, self.targetCount = 50,20,5,3
    self.treeDistance,self.minTreeDistance,self.collectDistance,self.interval = 1.5,0.3,1,2000
    self.litersPerMushroom = 1
    self.modelScale = 2.5
    self.modelClearanceRadius = 0.12
    self.loggedModels = {}
    self.debug = true
    self.debugClock = 0
    self.playerDiagnostics = setmetatable({}, {__mode="k"})
    self.months = {[7]=true,[8]=true,[9]=true,[10]=true}
    self.species = {
        {id="mossBolete",fillType="MOSS_BOLETE",trees={ANY=true}},
        {id="aspenBolete",fillType="ASPEN_BOLETE",trees={SPRUCE=true,PINE=true,STONEPINE=true,LODGEPOLEPINE=true,PONDEROSAPINE=true,PINUSTABULIFORMIS=true,PINUSSYLVESTRIS=true}},
        {id="bayBolete",fillType="BAY_BOLETE",trees={BIRCH=true,BETULAERMANII=true}},
        {id="saffronMilkCap",fillType="SAFFRON_MILK_CAP",trees={ANY=true}},
        {id="oakBolete",fillType="OAK_BOLETE",trees={OAK=true}}
    }
    self.objects,self.grid,self.inventories = {},{},{}
    self.nextId,self.count,self.elapsed,self.clientElapsed = 1,0,0,0
    self.localInventory = {0,0,0,0,0}
    self.snapshotReady = mission:getIsServer()
    self.snapshotTimer = 5000
    self.snapshotRequests = {}
    self:loadConfig()
    if mission:getIsServer() then self:load() end
    Logging.info("[Mushrooms] Инициализация диагностики v3: радиус=%.1f, коридор=%.1f, лимит=%d, корзинка=%d, масштаб=%.2f, debug=%s, server=%s, client=%s",
        self.radius,self.halfWidth*2,self.targetCount,self.capacity,self.modelScale,tostring(self.debug),
        tostring(mission:getIsServer()),tostring(mission:getIsClient()))
    return self
end

-- Читает числа и виды из XML; некорректные значения заменяются безопасными.
function MushroomManager:loadConfig()
    local xml = loadXMLFile("taigaMushroomsConfig", self.mission.baseDirectory .. "Mushrooms/mushrooms.xml")
    if xml == nil or xml == 0 then
        Logging.warning("[Mushrooms] Не загружен mushrooms.xml; используются настройки по умолчанию")
        return
    end
    local function number(name, default, min, max)
        return math.clamp(getXMLFloat(xml,"mushrooms#"..name) or default,min,max)
    end
    self.capacity = math.floor(number("capacity",50,1,10000))
    self.radius = number("radius",20,2,100)
    self.halfWidth = number("corridorHalfWidth",5,0.5,self.radius)
    self.targetCount = math.floor(number("targetCount",3,1,30))
    self.treeDistance = number("treeDistance",1.5,0.1,5)
    self.minTreeDistance = number("minTreeDistance",0.3,0,self.treeDistance)
    self.collectDistance = number("collectDistance",1,0.2,5)
    self.interval = number("intervalMs",2000,250,60000)
    self.litersPerMushroom = number("litersPerMushroom",1,0.01,100)
    self.modelScale = number("modelScale",2.5,0.1,10)
    self.modelClearanceRadius = number("modelClearanceRadius",0.12,0.01,1)
    local debugValue = getXMLBool(xml,"mushrooms#debug")
    if debugValue ~= nil then self.debug = debugValue == true end
    local months = {}
    for value in string.gmatch(getXMLString(xml,"mushrooms#months") or "", "%d+") do
        local n=tonumber(value)
        if n>=1 and n<=12 then months[n]=true end
    end
    if next(months) ~= nil then self.months=months end
    for i, species in ipairs(self.species) do
        local key=string.format("mushrooms.species(%d)",i-1)
        if getXMLString(xml,key.."#id") == species.id then
            local trees={}
            for name in string.gmatch(getXMLString(xml,key.."#trees") or "", "%S+") do trees[string.upper(name)]=true end
            if next(trees) ~= nil then species.trees=trees end
        end
    end
    delete(xml)
end

-- Календарь FS25: период 1 соответствует марту, а не январю.
function MushroomManager:isSeason()
    local environment = self.mission.environment
    local period = environment ~= nil and environment.currentPeriod or nil
    return period ~= nil and self.months[(period+1)%12+1] == true
end

-- Определяет корзинку по специализации или точному пути её XML.
-- Второй вариант позволяет распознать уже сохранённый экземпляр инструмента.
function MushroomManager.isBasket(tool)
    if tool == nil then return false end
    if tool.taigaMushroomBasket == true then return true end
    local filename = string.lower(tool.configFileName or "")
    filename = string.gsub(filename, "\\", "/")
    local suffix = "map/tools/basket/mushroombasket.xml"
    return string.sub(filename,-#suffix) == suffix
end

-- Наличие и активность определяются штатным инвентарём и выбранным инструментом.
function MushroomManager.hasBasket(player)
    if player == nil then return false end
    for _, tool in ipairs(player.carriedHandTools or {}) do
        if MushroomManager.isBasket(tool) then return true end
    end
    return false
end

-- Player:setCurrentHandTool сам вызывает startHolding/stopHolding.
-- Для механики используем выбранный и принадлежащий игроку инструмент,
-- а не дополнительное визуальное состояние HandTool.isHeld.
function MushroomManager.isActive(player)
    if player == nil or player:getIsInVehicle() then return false end
    local tool = player:getHeldHandTool()
    return MushroomManager.isBasket(tool) and player:getIsCarryingHandTool(tool)
end

-- Постоянный ID пользователя, не farmId и не временный сетевой ID.
function MushroomManager:getInventory(player, create)
    local id = player:getUniqueUserId()
    if id == nil or id == "" then return nil end
    if self.inventories[id] == nil and create then self.inventories[id]={0,0,0,0,0} end
    return self.inventories[id]
end

function MushroomManager.total(inventory)
    local total=0
    for _, count in ipairs(inventory or {}) do total=total+count end
    return total
end

-- Пространственные ячейки ограничивают поиск только ближайшими объектами.
function MushroomManager:cellKey(x,z)
    return math.floor(x/self.radius)..":"..math.floor(z/self.radius)
end

function MushroomManager:nearby(x,z,radius)
    local result={}
    for ix=math.floor((x-radius)/self.radius),math.floor((x+radius)/self.radius) do
        for iz=math.floor((z-radius)/self.radius),math.floor((z+radius)/self.radius) do
            for id in pairs(self.grid[ix..":"..iz] or {}) do
                local o=self.objects[id]
                if o ~= nil and (o.x-x)^2+(o.z-z)^2<=radius^2 then
                    result[#result+1]=o
                end
            end
        end
    end
    return result
end

-- Создаёт визуальный I3D только там, где есть клиент; сервер хранит координаты.
function MushroomManager:addObject(o)
    if self.objects[o.id] ~= nil or self.species[o.species] == nil then return end
    self.objects[o.id]=o
    local key=self:cellKey(o.x,o.z)
    self.grid[key]=self.grid[key] or {}
    self.grid[key][o.id]=true
    self.count=self.count+1
    if self.mission:getIsClient() then
        local filename=self.mission.baseDirectory.."Mushrooms/"..self.species[o.species].id..".i3d"
        local node, requestId=g_i3DManager:loadSharedI3DFile(filename,false,false)
        if requestId ~= nil then g_i3DManager:releaseSharedI3DFile(requestId) end
        if node ~= nil and node ~= 0 then
            link(getRootNode(),node)
            setTranslation(node,o.x,o.y,o.z)
            setRotation(node,0,o.yaw,0)
            -- Масштабируем относительно основания ножки, не меняя точку сбора.
            setScale(node,self.modelScale,self.modelScale,self.modelScale)
            setVisibility(node,true)
            o.node=node
            if self.debug and not self.loggedModels[o.species] then
                self.loggedModels[o.species]=true
                Logging.info("[Mushrooms] Модель загружена: %s, масштаб=%.2f, дочерних узлов=%d",filename,self.modelScale,getNumOfChildren(node))
            end
        else
            Logging.warning("[Mushrooms] Не загружена модель %s",filename)
        end
    end
end

-- Удаляет объект одновременно из списка, индекса и сцены.
function MushroomManager:removeObject(id)
    local o=self.objects[id]
    if o==nil then return end
    if o.node~=nil and entityExists(o.node) then delete(o.node) end
    local key=self:cellKey(o.x,o.z)
    local cell=self.grid[key]
    if cell~=nil then
        cell[id]=nil
        if next(cell)==nil then self.grid[key]=nil end
    end
    self.objects[id]=nil
    self.count=self.count-1
end

function MushroomManager:clear()
    for _,o in pairs(self.objects) do
        if o.node~=nil and entityExists(o.node) then delete(o.node) end
    end
    self.objects,self.grid={},{}
    self.count=0
end

-- Сервер рассылает только изменения; хост уже обновил собственное состояние.
function MushroomManager:broadcast(kind,data)
    if g_server~=nil then g_server:broadcastEvent(MushroomEvent.new(kind,data)) end
end

function MushroomManager:clearAndBroadcast(reason)
    if self.count==0 then return end
    Logging.info("[Mushrooms] Очистка: %s, объектов=%d",reason,self.count)
    self:clear()
    self:broadcast(MushroomEvent.CLEAR)
end

-- Определяет горизонтальное направление движения, а на месте направление взгляда.
function MushroomManager:direction(player)
    local vx,_,vz=player:getGraphicalVelocity()
    local length=math.sqrt(vx*vx+vz*vz)
    if length>0.15 then return vx/length,vz/length end
    if player.isOwner and player.camera~=nil then
        local dx,_,dz=localDirectionToWorld(player.camera:getCurrentCameraNode(),0,0,-1)
        local l=math.sqrt(dx*dx+dz*dz)
        if l>0.01 then return dx/l,dz/l end
    end
    return MathUtil.getDirectionFromYRotation(player:getGraphicalYaw())
end

-- Предварительный отбор деревьев учитывает возможную толщину ствола.
-- Точный коридор проверяется после расчёта позиции самого гриба.
function MushroomManager:isTreeCandidate(tree,x,z,fx,fz)
    local dx,dz=tree.x-x,tree.z-z
    local reach=self.treeDistance+MushroomTreeScanner.TRUNK_PROBE_WIDTH*0.5+self.modelClearanceRadius*self.modelScale
    return dx*fx+dz*fz>=-reach and math.abs(dx*fz-dz*fx)<=self.halfWidth+reach
end

-- Проверяем конечную точку гриба по горизонтали для всех игроков, включая тех, кто без корзинки.
local MIN_SPAWN_DISTANCE = 10
local function isSpawnFarEnough(px,pz,positions)
    for _,pos in ipairs(positions) do
        local dx,dz=px-pos.x,pz-pos.z
        if dx*dx+dz*dz<MIN_SPAWN_DISTANCE*MIN_SPAWN_DISTANCE then return false end
    end
    return true
end

-- Выбирает вид случайно, затем случайное подходящее дерево и точку около него.
-- Исчерпанные виды исключаются только на текущую попытку.
function MushroomManager:spawnOne(trees,x,z,fx,fz,positions)
    local kinds={1,2,3,4,5}
    while #kinds>0 do
        local speciesIndex=table.remove(kinds,math.random(#kinds))
        local species=self.species[speciesIndex]
        local candidates={}
        for _,tree in ipairs(trees) do
            if (species.trees.ANY or species.trees[tree.kind])
                and self:isTreeCandidate(tree,x,z,fx,fz) then
                candidates[#candidates+1]=tree
            end
        end
        -- Перебираем деревья в случайном порядке, а не от ближайшего.
        while #candidates>0 do
            local tree=table.remove(candidates,math.random(#candidates))
            local trunk=MushroomTreeScanner.measureTrunk(tree,self.mission.terrainRootNode)
            if trunk~=nil then
                local modelRadius=self.modelClearanceRadius*self.modelScale
                -- Старые 0.3–1.5 м теперь означают отступ от поверхности ствола
                -- до края модели, а не расстояние от оси дерева до ножки гриба.
                for _=1,8 do
                    local angle=math.random()*math.pi*2
                    local gap=self.minTreeDistance+math.random()*(self.treeDistance-self.minTreeDistance)
                    local distance=trunk.radius+modelRadius+gap
                    local px,pz=trunk.x+math.cos(angle)*distance,trunk.z+math.sin(angle)*distance
                    local dx,dz=px-x,pz-z
                    if dx*fx+dz*fz>0.1 and math.abs(dx*fz-dz*fx)<=self.halfWidth
                        and dx*dx+dz*dz<=self.radius*self.radius
                        and isSpawnFarEnough(px,pz,positions)
                        and #self:nearby(px,pz,0.25)==0 then
                        local py=getTerrainHeightAtWorldPos(self.mission.terrainRootNode,px,0,pz)
                        if MushroomTreeScanner.isSpawnClear(px,py,pz,modelRadius) then
                            local object={id=self.nextId,species=speciesIndex,x=px,y=py,z=pz,yaw=math.random()*math.pi*2}
                            self.nextId=self.nextId+1
                            self:addObject(object)
                            self:broadcast(MushroomEvent.SPAWN,object)
                            if self.debug then
                                Logging.info("[Mushrooms] Создан #%d %s, дерево=%s, x=%.2f z=%.2f, всего=%d, диаметр=%.2f м, отступ=%.2f м",
                                    object.id,species.id,tree.kind,px,pz,self.count,trunk.radius*2,gap)
                            end
                            return true
                        end
                    end
                end
            end
        end
    end
    return false
end

-- Дополняет общее количество до трёх и возвращает причину результата для журнала.
function MushroomManager:generate(player)
    local x,y,z=player:getGraphicalPosition()
    local existing=#self:nearby(x,z,self.radius)
    local missing=self.targetCount-existing
    if missing<=0 then return "лимит в радиусе",string.format("рядом=%d",existing) end
    local fx,fz=self:direction(player)
    local trees,stats=MushroomTreeScanner.scan(self.mission,x,y,z,self.radius)
    local corridor,created=0,0
    local bySpecies={}
    for _,tree in ipairs(trees) do
        if self:isTreeCandidate(tree,x,z,fx,fz) then
            corridor=corridor+1
            bySpecies[tree.kind]=(bySpecies[tree.kind] or 0)+1
        end
    end
    local positions={{x=x,z=z}}
    local system=self.mission.playerSystem
    for i=1,system:getPlayerCount() do
        local other=system:getPlayerByIndex(i)
        if other~=nil and other~=player then
            local ox,_,oz=other:getGraphicalPosition()
            positions[#positions+1]={x=ox,z=oz}
        end
    end
    for _=1,missing do
        if not self:spawnOne(trees,x,z,fx,fz,positions) then break end
        created=created+1
    end
    local measured,unmeasurable=0,0
    for _,tree in ipairs(trees) do
        if tree.trunkMeasured then
            measured=measured+1
            if tree.trunk==nil then unmeasurable=unmeasurable+1 end
        end
    end
    stats=string.format("%s, измерено стволов=%d, без сечения=%d",stats or "",measured,unmeasurable)
    local kinds={}
    for kind,count in pairs(bySpecies) do kinds[#kinds+1]=kind..":"..count end
    table.sort(kinds)
    local details=string.format("x=%.2f y=%.2f z=%.2f, направление=(%.2f,%.2f), рядом=%d, нужно=%d, деревьев=%d, кандидатов=%d [%s], создано=%d; %s",
        x,y,z,fx,fz,existing,missing,#trees,corridor,table.concat(kinds,", "),created,stats or "")
    local status=created>0 and "создание" or (#trees==0 and "нет стоящих деревьев" or (corridor==0 and "нет деревьев в коридоре" or "нет свободной позиции"))
    return status,details
end

-- Пишет смену состояния сразу, повторную диагностику не чаще раза в 10 секунд.
function MushroomManager:logPlayerState(player,status,details)
    if not self.debug then return end
    local previous=self.playerDiagnostics[player]
    if previous==nil or previous.status~=status or self.debugClock-previous.time>=10000 then
        Logging.info("[Mushrooms] Генерация: %s; %s",status,details or "")
        self.playerDiagnostics[player]={status=status,time=self.debugClock}
    end
end

-- Выполняет периодическую серверную проверку всех подключённых игроков.
function MushroomManager:updateServer(dt)
    self.elapsed=self.elapsed+dt
    self.debugClock=self.debugClock+dt
    if self.elapsed<self.interval then return end
    self.elapsed=self.elapsed%self.interval
    local period=self.mission.environment~=nil and self.mission.environment.currentPeriod or nil
    local month=period~=nil and (period+1)%12+1 or nil
    local season=self:isSeason()
    local active=0
    local system=self.mission.playerSystem
    local count=system:getPlayerCount()
    local summary=string.format("игроков=%d, период=%s, месяц=%s, сезон=%s",count,tostring(period),tostring(month),tostring(season))
    if self.debug and summary~=self.lastServerSummary then
        Logging.info("[Mushrooms] Серверная проверка: %s",summary)
        self.lastServerSummary=summary
    end
    for i=1,count do
        local p=system:getPlayerByIndex(i)
        if p~=nil then
            local tool=p:getHeldHandTool()
            local owns=MushroomManager.hasBasket(p)
            local selected=MushroomManager.isActive(p)
            local uid=p:getUniqueUserId()
            local hasId=uid~=nil and uid~=""
            local inventory=MushroomManager.total(self:getInventory(p,false))
            local state=string.format("месяц=%s, корзинка=%s, выбрана=%s, инструмент=%s, isHeld=%s, в технике=%s, ID имеется=%s, грибов=%d",
                tostring(month),tostring(owns),tostring(selected),tool~=nil and tostring(tool.configFileName) or "нет",
                tostring(tool~=nil and tool:getIsHeld()),tostring(p:getIsInVehicle()),tostring(hasId),inventory)
            if selected then active=active+1 end
            if not season then self:logPlayerState(p,"вне сезона",state)
            elseif not owns then self:logPlayerState(p,"корзинки нет",state)
            elseif not selected then self:logPlayerState(p,"корзинка не выбрана",state)
            elseif not hasId then self:logPlayerState(p,"не установлен ID игрока",state)
            elseif inventory>=self.capacity then self:logPlayerState(p,"корзинка заполнена",state)
            else
                local result,details=self:generate(p)
                self:logPlayerState(p,result,state.."; "..(details or ""))
            end
        end
    end
    if not season then self:clearAndBroadcast("вне сезона")
    elseif active==0 then self:clearAndBroadcast("нет активных корзинок") end
end

-- Выбирает ближайший гриб в одном метре, с ограничением разницы высоты.
function MushroomManager:nearest(player)
    local x,y,z=player:getGraphicalPosition()
    local best,bestD=nil,self.collectDistance^2
    for _,o in ipairs(self:nearby(x,z,self.collectDistance)) do
        local d=(o.x-x)^2+(o.z-z)^2
        if d<=bestD and math.abs(o.y-y)<=2 then best,bestD=o,d end
    end
    return best
end

-- Обновляет только личный счётчик игрока, не рассылает чужие корзинки.
function MushroomManager:syncInventory(player)
    local inv=self:getInventory(player,false) or {0,0,0,0,0}
    if player.isOwner and self.mission:getIsClient() then
        self.localInventory={unpack(inv)}
    elseif player.connection~=nil then
        player.connection:sendEvent(MushroomEvent.new(MushroomEvent.INVENTORY,inv))
    end
end

function MushroomManager:notice(player,key)
    if player.isOwner and self.mission:getIsClient() then
        self.mission:showBlinkingWarning(TaigaLocalization.get(key),2500)
    elseif player.connection~=nil then
        player.connection:sendEvent(MushroomEvent.new(MushroomEvent.NOTICE,{key=key}))
    end
end

-- Сервер повторяет все проверки при сборе и исключает повторное получение гриба.
function MushroomManager:collect(player,id)
    if not MushroomManager.hasBasket(player) then self:notice(player,"mushroom_buy"); return end
    if not MushroomManager.isActive(player) then self:notice(player,"mushroom_equip"); return end
    if not self:isSeason() then self:notice(player,"mushroom_out_of_season"); return end
    local inv=self:getInventory(player,true)
    if inv==nil then return end
    if MushroomManager.total(inv)>=self.capacity then self:notice(player,"mushroom_full"); return end
    local o=self.objects[id]
    if o==nil then return end
    local x,y,z=player:getGraphicalPosition()
    if (o.x-x)^2+(o.z-z)^2>self.collectDistance^2 or math.abs(o.y-y)>2 then return end
    inv[o.species]=(inv[o.species] or 0)+1
    self:removeObject(id)
    self:broadcast(MushroomEvent.REMOVE,{id=id})
    self:syncInventory(player)
    if self.debug then Logging.info("[Mushrooms] Собран #%d, в корзинке=%d, на карте=%d",id,MushroomManager.total(inv),self.count) end
end

-- Переносит целые грибы в штатное хранилище, учитывает доступ и свободную ёмкость.
-- Коэффициент литров временный и вынесен в конфигурацию до согласования рецептов.
function MushroomManager:deliver(player)
    local inv=self:getInventory(player,false)
    if inv==nil or MushroomManager.total(inv)==0 or not MushroomManager.hasBasket(player) then return end
    local storage,reason=MushroomProduction.find(player)
    if storage==nil then
        Logging.warning("[Mushrooms] Сдача отклонена: %s, ферма=%s",tostring(reason),tostring(player:getFarmId()))
        return
    end
    local delivered=0
    for i,species in ipairs(self.species) do
        local fillType=g_fillTypeManager:getFillTypeIndexByName(species.fillType)
        if fillType~=nil and storage:getIsFillTypeSupported(fillType) then
            local count=math.min(inv[i],math.floor((storage:getFreeCapacity(fillType)+0.00001)/self.litersPerMushroom))
            if count>0 then
                local before=storage:getFillLevel(fillType)
                storage:setFillLevel(before+count*self.litersPerMushroom,fillType)
                local accepted=math.min(count,math.floor((storage:getFillLevel(fillType)-before+0.00001)/self.litersPerMushroom))
                inv[i]=inv[i]-accepted
                delivered=delivered+accepted
            end
        end
    end
    self:syncInventory(player)
    self:notice(player,delivered>0 and "mushroom_delivered" or "mushroom_storage_full")
    Logging.info("[Mushrooms] Сдано грибов=%d, осталось=%d",delivered,MushroomManager.total(inv))
end

-- Снимок для позднего подключения: отдельные записи, без лимита размера массива.
function MushroomManager:sendSnapshot(connection,player)
    local now=g_time or 0
    local last=self.snapshotRequests[connection]
    if last~=nil and now-last<1000 then return end
    self.snapshotRequests[connection]=now
    connection:sendEvent(MushroomEvent.new(MushroomEvent.CLEAR))
    for _,o in pairs(self.objects) do connection:sendEvent(MushroomEvent.new(MushroomEvent.SPAWN,o)) end
    self:syncInventory(player)
end

-- Принимает только подтверждённое серверное состояние.
function MushroomManager:receive(kind,data)
    if kind==MushroomEvent.SPAWN then self:addObject(data)
    elseif kind==MushroomEvent.REMOVE then self:removeObject(data.id)
    elseif kind==MushroomEvent.CLEAR then self:clear()
    elseif kind==MushroomEvent.INVENTORY then self.localInventory=data; self.snapshotReady=true
    elseif kind==MushroomEvent.NOTICE then self.mission:showBlinkingWarning(TaigaLocalization.get(data.key),2500) end
end

-- Запрос действий клиента; в одиночной игре используется тот же серверный обработчик.
function MushroomManager:request(kind,data)
    local player=self.mission.playerSystem:getLocalPlayer()
    if player==nil then return end
    if self.mission:getIsServer() then
        if kind==MushroomEvent.COLLECT then self:collect(player,data.id)
        elseif kind==MushroomEvent.DELIVER then self:deliver(player) end
    elseif g_client~=nil then
        g_client:getServerConnection():sendEvent(MushroomEvent.new(kind,data))
    end
end

-- Открывает простое штатное окно со всеми пятью видами.
function MushroomManager:showInventory()
    local player=self.mission.playerSystem:getLocalPlayer()
    if player==nil or not MushroomManager.hasBasket(player) then return end
    local lines={TaigaLocalization.get("mushroom_basket"),string.format("%d / %d",MushroomManager.total(self.localInventory),self.capacity),""}
    for i,species in ipairs(self.species) do
        lines[#lines+1]=string.format("%s: %d",TaigaLocalization.get("mushroom_"..species.id),self.localInventory[i] or 0)
    end
    InfoDialog.show(table.concat(lines,"\n"))
end

-- Сохраняет только содержимое личных корзинок. Временный мир не сохраняется.
function MushroomManager:save(directory)
    if not self.mission:getIsServer() or directory==nil then return end
    local xml=createXMLFile("taigaMushroomsSave",directory.."/mushrooms.xml","mushrooms")
    if xml==nil or xml==0 then return end
    local index=0
    for id,inv in pairs(self.inventories) do
        local key=string.format("mushrooms.player(%d)",index)
        setXMLString(xml,key.."#id",id)
        for i,species in ipairs(self.species) do setXMLInt(xml,key.."#"..species.id,inv[i] or 0) end
        index=index+1
    end
    saveXMLFile(xml); delete(xml)
end

-- Восстанавливает инвентари по постоянному ID даже для отключённых игроков.
function MushroomManager:load()
    local info=self.mission.missionInfo
    local dir=info~=nil and info.savegameDirectory or nil
    if dir==nil or not fileExists(dir.."/mushrooms.xml") then return end
    local xml=loadXMLFile("taigaMushroomsSave",dir.."/mushrooms.xml")
    if xml==nil or xml==0 then return end
    local i=0
    while hasXMLProperty(xml,string.format("mushrooms.player(%d)",i)) do
        local key=string.format("mushrooms.player(%d)",i)
        local id=getXMLString(xml,key.."#id")
        if id~=nil and id~="" then
            local inv={}
            for n,species in ipairs(self.species) do inv[n]=math.max(0,getXMLInt(xml,key.."#"..species.id) or 0) end
            self.inventories[id]=inv
        end
        i=i+1
    end
    delete(xml)
    Logging.info("[Mushrooms] Загружено записей игроков: %d",i)
end

-- Клиентское обновление F1 выполняется без поиска деревьев и физики.
function MushroomManager:updateClient(dt)
    local p=self.mission.playerSystem:getLocalPlayer()
    if p==nil then return end
    if self.mission:getIsServer() and not self.hostInventoryLoaded then
        self:syncInventory(p)
        self.hostInventoryLoaded=true
    elseif not self.snapshotReady then
        self.snapshotTimer=self.snapshotTimer+dt
        if self.snapshotTimer>=5000 then
            self.snapshotTimer=0
            self:request(MushroomEvent.SNAPSHOT)
        end
    end
    self.clientElapsed=self.clientElapsed+dt
    if self.clientElapsed<100 then return end
    self.clientElapsed=0
    local input=p.inputComponent
    if input==nil then return end
    local walking=not p:getIsInVehicle()
    local nearest=walking and self:nearest(p) or nil
    local owns=MushroomManager.hasBasket(p)
    local label="mushroom_collect"
    if not owns then label="mushroom_buy"
    elseif not MushroomManager.isActive(p) then label="mushroom_equip"
    elseif not self:isSeason() then label="mushroom_out_of_season"
    elseif MushroomManager.total(self.localInventory)>=self.capacity then label="mushroom_full" end
    MushroomManager.setAction(input.taigaMushroomCollect,nearest~=nil,label)
    MushroomManager.setAction(input.taigaMushroomMenu,walking and owns,"mushroom_menu")
    local storage,deliveryReason,station=MushroomProduction.find(p)
    local total=MushroomManager.total(self.localInventory)
    local canDeliver=walking and owns and total>0 and storage~=nil
    MushroomManager.setAction(input.taigaMushroomDeliver,canDeliver,"mushroom_deliver")
    -- Логируем только смену состояния в зоне сдачи, а не каждый кадр.
    local state=nil
    if station~=nil then
        state=string.format("%s, корзинка=%s, грибов=%d, actionId=%s, F1=%s",
            tostring(deliveryReason),tostring(owns),total,tostring(input.taigaMushroomDeliver),tostring(canDeliver))
    end
    if self.debug and state~=self.lastDeliveryState then
        if state~=nil then Logging.info("[Mushrooms] Зона сдачи: %s",state)
        else Logging.info("[Mushrooms] Игрок вышел из зоны сдачи") end
    end
    self.lastDeliveryState=state
end

-- Показывает и активирует только актуальные подсказки F1.
function MushroomManager.setAction(id,active,label)
    if id==nil then return end
    g_inputBinding:setActionEventActive(id,active)
    g_inputBinding:setActionEventTextVisibility(id,active)
    if active then g_inputBinding:setActionEventText(id,TaigaLocalization.get(label)) end
end

-- Единая точка обновления миссии.
function MushroomManager:update(dt)
    if self.mission:getIsServer() then self:updateServer(dt) end
    if self.mission:getIsClient() then self:updateClient(dt) end
end

function MushroomManager:delete()
    self:clear()
end

-- Ввод регистрируется штатным PlayerInputComponent и автоматически снимается
-- его методом unregisterActionEvents (target совпадает с input component).
function MushroomManager.installHooks()
    if MushroomManager.hooksInstalled then return end
    MushroomManager.hooksInstalled=true
    PlayerInputComponent.registerActionEvents=Utils.appendedFunction(PlayerInputComponent.registerActionEvents,function(input)
        if not input.player.isOwner or InputAction.TAIGA_MUSHROOM_COLLECT==nil then return end
        g_inputBinding:beginActionEventsModification(PlayerInputComponent.INPUT_CONTEXT_NAME)
        local function add(action, callback)
            local success,id=g_inputBinding:registerActionEvent(action,input,callback,false,true,false,false,nil,true,false)
            if success and id~=nil then
                g_inputBinding:setActionEventTextPriority(id,GS_PRIO_VERY_HIGH)
                g_inputBinding:setActionEventTextVisibility(id,false)
                return id
            end
            return nil
        end
        input.taigaMushroomCollect=add(InputAction.TAIGA_MUSHROOM_COLLECT,function(component)
            local m=g_currentMission~=nil and g_currentMission.taigaMushrooms or nil
            if m==nil then return end
            local o=m:nearest(component.player)
            if o~=nil then m:request(MushroomEvent.COLLECT,{id=o.id}) end
        end)
        input.taigaMushroomMenu=add(InputAction.TAIGA_MUSHROOM_MENU,function()
            local m=g_currentMission~=nil and g_currentMission.taigaMushrooms or nil
            if m~=nil then m:showInventory() end
        end)
        input.taigaMushroomDeliver=add(InputAction.TAIGA_MUSHROOM_DELIVER,function()
            local m=g_currentMission~=nil and g_currentMission.taigaMushrooms or nil
            if m~=nil then m:request(MushroomEvent.DELIVER) end
        end)
        if input.taigaMushroomDeliver==nil then
            Logging.warning("[Mushrooms] Не зарегистрировано действие TAIGA_MUSHROOM_DELIVER")
        end
        g_inputBinding:endActionEventsModification()
    end)
    PlayerInputComponent.unregisterActionEvents=Utils.appendedFunction(PlayerInputComponent.unregisterActionEvents,function(input)
        input.taigaMushroomCollect=nil
        input.taigaMushroomMenu=nil
        input.taigaMushroomDeliver=nil
    end)
    FSCareerMissionInfo.saveToXMLFile=Utils.appendedFunction(FSCareerMissionInfo.saveToXMLFile,function(info)
        local m=g_currentMission~=nil and g_currentMission.taigaMushrooms or nil
        if m~=nil and m.mission:getIsServer() then m:save(info.savegameDirectory) end
    end)
end
