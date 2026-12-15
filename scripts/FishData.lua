-- 鱼类图鉴数据。纯数据，无引擎、UI 或存档依赖。
-- 每种鱼定义拉扯阶段的难度参数与价值，供 FishingSession 和 main.lua 复用。
local FishData = {}

---@class FishDef
---@field id string
---@field name string
---@field rarity string "common" | "rare" | "legendary"
---@field color table
---@field value number 捕获价值
---@field stamina number 需要命中绿区的次数
---@field speed number 鱼标每秒移动速度（0..1 归一化）
---@field zoneSize number 绿区高度占比
---@field struggle number 绿区跳动间隔（秒），越小挣扎越频繁

FishData.list = {
    { id = "crucian",   name = "鲫鱼",   rarity = "common",    color = {120, 140, 120}, value = 10,  stamina = 3, speed = 0.35, zoneSize = 0.30, struggle = 2.4 },
    { id = "carp",      name = "鲤鱼",   rarity = "common",    color = {176, 128, 88},  value = 15,  stamina = 4, speed = 0.42, zoneSize = 0.26, struggle = 2.1 },
    { id = "grasscarp", name = "草鱼",   rarity = "rare",      color = {84, 160, 120},  value = 45,  stamina = 5, speed = 0.55, zoneSize = 0.22, struggle = 1.6 },
    { id = "snakehead", name = "黑鱼",   rarity = "rare",      color = {76, 86, 118},   value = 70,  stamina = 6, speed = 0.65, zoneSize = 0.20, struggle = 1.4 },
    { id = "arowana",   name = "金龙鱼", rarity = "legendary", color = {214, 164, 52}, value = 200, stamina = 8, speed = 0.80, zoneSize = 0.16, struggle = 1.1 },
}

---@type table<string, number> 稀有度权重，用于咬钩时加权抽取
FishData.rarityWeight = {
    common = 70,
    rare = 25,
    legendary = 5,
}

FishData.rarityLabel = {
    common = "普通",
    rare = "稀有",
    legendary = "传说",
}

--- 按稀有度加权随机选一条鱼。
--- @param r? fun():number 随机函数，返回 [0,1)；缺省用 math.random。
--- @return FishDef
function FishData.RandomFish(r)
    r = r or math.random
    local roll = r() * 100
    local rarity = "common"
    local acc = 0
    for rarityName, weight in pairs(FishData.rarityWeight) do
        acc = acc + weight
        if roll <= acc then
            rarity = rarityName
            break
        end
    end
    local pool = {}
    for _, fish in ipairs(FishData.list) do
        if fish.rarity == rarity then
            pool[#pool + 1] = fish
        end
    end
    local index = math.floor(r() * #pool) + 1
    if index < 1 then index = 1 elseif index > #pool then index = #pool end
    return pool[index]
end

return FishData
