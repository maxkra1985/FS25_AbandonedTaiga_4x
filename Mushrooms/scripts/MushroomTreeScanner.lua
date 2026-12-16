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
