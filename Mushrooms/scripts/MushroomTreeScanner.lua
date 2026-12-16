-- Локальный поиск стоящих деревьев через физический broadphase, без обхода карты.
MushroomTreeScanner = {}

-- Обрабатывает только неподвижные неразделённые split-shape деревьев.
function MushroomTreeScanner:overlapCallback(node)
    if node == nil or node == 0 or self.seen[node] then return end
    self.seen[node] = true
    if not getHasClassId(node, ClassIds.MESH_SPLIT_SHAPE)
        or getRigidBodyType(node) ~= RigidBodyType.STATIC
        or getIsSplitShapeSplit(node)
        or getUserAttribute(node, "isTreeStump") == true then return end
    local index = getSplitType(node)
    if index == 0 then return end
    local kind = g_splitShapeManager:getSplitTypeNameByIndex(index)
    if kind == nil or kind == "<NO_SPLIT_TYPE>" or kind == "DEADWOOD"
        or kind == "TRANSPORT" or kind == "RAVAGED" then return end
    local x, _, z = getWorldTranslation(node)
    local dx, dz = x - self.x, z - self.z
    if dx*dx + dz*dz <= self.radius*self.radius then
        self.trees[#self.trees+1] = {node=node, kind=kind, x=x, z=z}
    end
end

-- Сканирует ограниченный квадрат вокруг игрока; затем фильтрует реальный радиус.
function MushroomTreeScanner.scan(mission, x, y, z, radius)
    if g_splitShapeManager == nil then return {} end
    local scan = setmetatable({x=x,z=z,radius=radius,seen={},trees={}}, {__index=MushroomTreeScanner})
    overlapBox(x, y, z, 0, 0, 0, radius, 50, radius,
        "overlapCallback", scan, CollisionFlag.TREE, false, false, true, false)
    return scan.trees
end
