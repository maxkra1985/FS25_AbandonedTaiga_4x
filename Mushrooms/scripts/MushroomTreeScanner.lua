-- Локальный поиск стоящих деревьев через физический broadphase, без обхода карты.
MushroomTreeScanner = {}

-- Обрабатывает стоящие деревья и отдельно считает причины отбраковки.
function MushroomTreeScanner:overlapCallback(node)
    if node == nil or node == 0 or self.seen[node] then return end
    self.seen[node] = true
    local s=self.stats
    s.hits=s.hits+1
    if not getHasClassId(node, ClassIds.MESH_SPLIT_SHAPE) then s.notSplit=s.notSplit+1; return end
    if getRigidBodyType(node) ~= RigidBodyType.STATIC then s.dynamic=s.dynamic+1; return end
    if getIsSplitShapeSplit(node) then s.cut=s.cut+1; return end
    if getUserAttribute(node, "isTreeStump") == true then s.stump=s.stump+1; return end
    local index = getSplitType(node)
    if index == nil or index == 0 then s.unknown=s.unknown+1; return end
    local splitName = g_splitShapeManager:getSplitTypeNameByIndex(index)
    local desc = g_treePlantManager~=nil and g_treePlantManager:getTreeTypeDescFromSplitType(index) or nil
    local kind = desc~=nil and desc.name or splitName
    kind = string.upper(kind or "")
    if kind=="SPRUCE1" or kind=="SPRUCE2" then kind="SPRUCE" end
    if kind == "" or kind == "<NO_SPLIT_TYPE>" or kind == "DEADWOOD"
        or kind == "TRANSPORT" or kind == "RAVAGED" then s.unknown=s.unknown+1; return end
    local x, _, z = getWorldTranslation(node)
    local dx, dz = x - self.x, z - self.z
    if dx*dx + dz*dz <= self.radius*self.radius then
        self.trees[#self.trees+1] = {node=node, kind=kind, x=x, z=z}
    else
        s.outside=s.outside+1
    end
end

-- Сканирует ограниченный квадрат вокруг игрока; затем фильтрует реальный радиус.
function MushroomTreeScanner.scan(mission, x, y, z, radius)
    if g_splitShapeManager == nil then return {},"SplitShapeManager отсутствует" end
    local stats={hits=0,notSplit=0,dynamic=0,cut=0,stump=0,unknown=0,outside=0}
    local scan = setmetatable({x=x,z=z,radius=radius,seen={},trees={},stats=stats}, {__index=MushroomTreeScanner})
    overlapBox(x, y, z, 0, 0, 0, radius, 50, radius,
        "overlapCallback", scan, CollisionFlag.TREE, false, false, true, false)
    return scan.trees,string.format("overlap=%d, не split-shape=%d, динамические=%d, спиленные=%d, пни=%d, неподходящие типы=%d, за радиусом=%d",
        stats.hits,stats.notSplit,stats.dynamic,stats.cut,stats.stump,stats.unknown,stats.outside)
end

-- Ширина области сечения для штатного testSplitShape; не диаметр дерева.
MushroomTreeScanner.TRUNK_PROBE_WIDTH = 6

-- Измеряет нижнюю часть ствола штатным методом GIANTS, без распила дерева.
-- Результат кешируется только в рамках текущего сканирования.
function MushroomTreeScanner.measureTrunk(tree, terrainRootNode)
    if tree.trunkMeasured then return tree.trunk end
    tree.trunkMeasured = true
    if not entityExists(tree.node) then return nil end

    local groundY = getTerrainHeightAtWorldPos(terrainRootNode, tree.x, 0, tree.z)
    local trunk = nil
    -- Сечения у основания учитывают расширение ствола и небольшой наклон.
    for _, height in ipairs({0.15, 0.40, 0.65}) do
        local cx, cy, cz, nx, ny, nz, radius = SplitShapeUtil.getTreeOffsetPosition(
            tree.node, tree.x, groundY + height, tree.z, MushroomTreeScanner.TRUNK_PROBE_WIDTH)
        if cx ~= nil and cz ~= nil and radius ~= nil and radius > 0
            and radius < MushroomTreeScanner.TRUNK_PROBE_WIDTH * 0.5 then
            if trunk == nil then
                trunk = {x=cx, z=cz, radius=radius}
            else
                local dx, dz = cx-trunk.x, cz-trunk.z
                trunk.radius = math.max(trunk.radius, math.sqrt(dx*dx+dz*dz)+radius)
            end
        end
    end
    -- Если сечение недоступно, не подставляем выдуманный радиус ствола.
    tree.trunk = trunk
    return trunk
end

-- Дополнительная проверка физического объёма гриба вблизи поверхности земли.
-- Учитывает в том числе соседние стволы и выступающие коллизионные корни.
function MushroomTreeScanner:spawnClearanceCallback(node)
    if node ~= nil and node ~= 0 and getHasClassId(node, ClassIds.MESH_SPLIT_SHAPE) then
        self.blocked = true
    end
end

function MushroomTreeScanner.isSpawnClear(x, y, z, radius)
    local probe = setmetatable({blocked=false}, {__index=MushroomTreeScanner})
    overlapBox(x, y+radius, z, 0, 0, 0, radius, radius, radius,
        "spawnClearanceCallback", probe, CollisionFlag.TREE, false, false, true, false)
    return not probe.blocked
end
