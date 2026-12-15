-- 静态游戏数据：钓点、鱼类、装备、变异、天气、成就、限时鱼。纯数据，无逻辑依赖。
local GameData = {}

GameData.rarityOrder = { "common", "uncommon", "rare", "epic", "legendary", "mythic", "secret" }
GameData.rarityLabel = {
    common = "普通", uncommon = "少见", rare = "稀有", epic = "史诗",
    legendary = "传说", mythic = "神话", secret = "秘藏",
}
GameData.rarityLuckFactor = {
    common = 0, uncommon = 0.03, rare = 0.06, epic = 0.10,
    legendary = 0.15, mythic = 0.22, secret = 0.30,
}

-- 变异：捕获时按概率触发，价值/重量有倍数加成。base 为基础概率，受运气放大。
GameData.mutations = {
    { id = "shiny",  name = "发光", valueMult = 2,  weightMult = 1.0, base = 0.08 },
    { id = "giant",  name = "巨型", valueMult = 2,  weightMult = 2.5, base = 0.05 },
    { id = "golden", name = "金色", valueMult = 5,  weightMult = 1.0, base = 0.02 },
    { id = "mythic", name = "神话", valueMult = 15, weightMult = 1.0, base = 0.005 },
}
GameData.mutationById = {}
for _, mutation in ipairs(GameData.mutations) do GameData.mutationById[mutation.id] = mutation end
-- 变异稀有度排序（价值倍数越大越稀有）
GameData.mutationRank = { normal = 0, shiny = 1, giant = 1, golden = 2, mythic = 3 }

-- 钓竿强化：0 到 maxEnhance 级，每级 +3% 绿区、+2 运气、每 2 级 +1 鱼线
GameData.maxEnhance = 10
GameData.enhanceCost = function(level) return 50 * (level + 1) * (level + 1) end
GameData.enhanceZoneBonus = 0.03
GameData.enhanceLuck = 2

-- 鱼类图鉴（40 种）。value 为基准价值，weightMin/weightMax 为重量范围（斤）。
GameData.fish = {
    -- 湖泊
    { id = "crucian",          name = "鲫鱼",     rarity = "common",    value = 8,    stamina = 3,  speed = 0.32, zoneSize = 0.30, struggle = 2.6, weightMin = 0.2, weightMax = 1.0 },
    { id = "carp",             name = "鲤鱼",     rarity = "common",    value = 12,   stamina = 4,  speed = 0.38, zoneSize = 0.28, struggle = 2.4, weightMin = 0.5, weightMax = 3.0 },
    { id = "grasscarp",        name = "草鱼",     rarity = "uncommon",  value = 28,   stamina = 4,  speed = 0.48, zoneSize = 0.24, struggle = 2.0, weightMin = 1.0, weightMax = 5.0 },
    { id = "bream",            name = "鳊鱼",     rarity = "uncommon",  value = 32,   stamina = 4,  speed = 0.46, zoneSize = 0.25, struggle = 2.0, weightMin = 0.5, weightMax = 2.5 },
    { id = "blackcarp",        name = "青鱼",     rarity = "rare",      value = 65,   stamina = 5,  speed = 0.58, zoneSize = 0.20, struggle = 1.7, weightMin = 2.0, weightMax = 8.0 },
    { id = "silvercarp",       name = "鲢鱼",     rarity = "rare",      value = 70,   stamina = 5,  speed = 0.56, zoneSize = 0.21, struggle = 1.7, weightMin = 3.0, weightMax = 12.0 },
    { id = "mandarinfish",     name = "鳜鱼",     rarity = "epic",      value = 150,  stamina = 6,  speed = 0.66, zoneSize = 0.18, struggle = 1.4, weightMin = 0.5, weightMax = 2.0 },
    { id = "softshell_turtle", name = "甲鱼",     rarity = "epic",      value = 170,  stamina = 6,  speed = 0.64, zoneSize = 0.18, struggle = 1.4, weightMin = 1.0, weightMax = 4.0 },
    { id = "koi",              name = "锦鲤",     rarity = "legendary", value = 350,  stamina = 8,  speed = 0.78, zoneSize = 0.15, struggle = 1.2, weightMin = 0.5, weightMax = 2.0 },
    { id = "golden_koi",       name = "黄金锦鲤", rarity = "mythic",    value = 1500, stamina = 10, speed = 0.85, zoneSize = 0.12, struggle = 0.9, weightMin = 0.5, weightMax = 2.5 },
    -- 河流
    { id = "whitebait",        name = "白条",     rarity = "common",    value = 10,   stamina = 3,  speed = 0.40, zoneSize = 0.28, struggle = 2.3, weightMin = 0.05, weightMax = 0.3 },
    { id = "gudgeon",          name = "麦穗鱼",   rarity = "common",    value = 9,    stamina = 3,  speed = 0.38, zoneSize = 0.29, struggle = 2.4, weightMin = 0.02, weightMax = 0.15 },
    { id = "opsariichthys",    name = "马口鱼",   rarity = "uncommon",  value = 30,   stamina = 4,  speed = 0.50, zoneSize = 0.24, struggle = 1.9, weightMin = 0.1, weightMax = 0.5 },
    { id = "bitterling",       name = "鳑鲏",     rarity = "uncommon",  value = 26,   stamina = 4,  speed = 0.44, zoneSize = 0.25, struggle = 2.0, weightMin = 0.05, weightMax = 0.3 },
    { id = "bass",             name = "鲈鱼",     rarity = "rare",      value = 80,   stamina = 5,  speed = 0.62, zoneSize = 0.20, struggle = 1.6, weightMin = 0.5, weightMax = 3.0 },
    { id = "culter",           name = "翘嘴",     rarity = "rare",      value = 90,   stamina = 5,  speed = 0.60, zoneSize = 0.19, struggle = 1.6, weightMin = 1.0, weightMax = 5.0 },
    { id = "catfish",          name = "鲶鱼",     rarity = "epic",      value = 150,  stamina = 7,  speed = 0.68, zoneSize = 0.18, struggle = 1.4, weightMin = 2.0, weightMax = 10.0 },
    { id = "snakehead",        name = "黑鱼",     rarity = "epic",      value = 160,  stamina = 7,  speed = 0.66, zoneSize = 0.18, struggle = 1.4, weightMin = 1.0, weightMax = 5.0 },
    { id = "giant_salamander", name = "娃娃鱼",   rarity = "legendary", value = 480,  stamina = 8,  speed = 0.80, zoneSize = 0.15, struggle = 1.1, weightMin = 1.0, weightMax = 5.0 },
    { id = "river_spirit",     name = "水猴子",   rarity = "secret",    value = 2500, stamina = 12, speed = 0.88, zoneSize = 0.11, struggle = 0.8, weightMin = 3.0, weightMax = 15.0 },
    -- 海岸
    { id = "sardine",          name = "沙丁鱼",   rarity = "common",    value = 15,   stamina = 4,  speed = 0.45, zoneSize = 0.26, struggle = 2.0, weightMin = 0.1, weightMax = 0.5 },
    { id = "herring",          name = "鲱鱼",     rarity = "common",    value = 14,   stamina = 4,  speed = 0.44, zoneSize = 0.27, struggle = 2.1, weightMin = 0.1, weightMax = 0.5 },
    { id = "flounder",         name = "比目鱼",   rarity = "uncommon",  value = 45,   stamina = 5,  speed = 0.55, zoneSize = 0.22, struggle = 1.7, weightMin = 0.5, weightMax = 2.0 },
    { id = "sea_perch",        name = "海鲈",     rarity = "uncommon",  value = 40,   stamina = 5,  speed = 0.52, zoneSize = 0.23, struggle = 1.8, weightMin = 0.5, weightMax = 3.0 },
    { id = "sea_bream",        name = "鲷鱼",     rarity = "rare",      value = 95,   stamina = 6,  speed = 0.65, zoneSize = 0.19, struggle = 1.5, weightMin = 1.0, weightMax = 4.0 },
    { id = "grouper",          name = "石斑鱼",   rarity = "rare",      value = 110,  stamina = 6,  speed = 0.63, zoneSize = 0.18, struggle = 1.5, weightMin = 2.0, weightMax = 10.0 },
    { id = "spanish_mackerel", name = "鲅鱼",     rarity = "epic",      value = 180,  stamina = 7,  speed = 0.72, zoneSize = 0.17, struggle = 1.3, weightMin = 3.0, weightMax = 12.0 },
    { id = "tuna",             name = "金枪鱼",   rarity = "epic",      value = 220,  stamina = 7,  speed = 0.70, zoneSize = 0.16, struggle = 1.2, weightMin = 10.0, weightMax = 50.0 },
    { id = "sailfish",         name = "旗鱼",     rarity = "legendary", value = 560,  stamina = 9,  speed = 0.85, zoneSize = 0.14, struggle = 1.0, weightMin = 20.0, weightMax = 60.0 },
    { id = "mermaid",          name = "美人鱼",   rarity = "secret",    value = 3000, stamina = 13, speed = 0.90, zoneSize = 0.10, struggle = 0.7, weightMin = 30.0, weightMax = 80.0 },
    -- 深海
    { id = "lanternfish",      name = "灯笼鱼",   rarity = "common",    value = 20,   stamina = 4,  speed = 0.48, zoneSize = 0.26, struggle = 1.9, weightMin = 0.05, weightMax = 0.3 },
    { id = "krill",            name = "磷虾",     rarity = "common",    value = 18,   stamina = 3,  speed = 0.42, zoneSize = 0.27, struggle = 2.0, weightMin = 0.01, weightMax = 0.1 },
    { id = "octopus",          name = "章鱼",     rarity = "uncommon",  value = 55,   stamina = 6,  speed = 0.58, zoneSize = 0.22, struggle = 1.6, weightMin = 1.0, weightMax = 5.0 },
    { id = "jellyfish",        name = "水母",     rarity = "uncommon",  value = 50,   stamina = 5,  speed = 0.54, zoneSize = 0.23, struggle = 1.7, weightMin = 0.5, weightMax = 3.0 },
    { id = "sunfish",          name = "翻车鱼",   rarity = "rare",      value = 120,  stamina = 6,  speed = 0.68, zoneSize = 0.18, struggle = 1.4, weightMin = 50.0, weightMax = 200.0 },
    { id = "manta_ray",        name = "蝠鲼",     rarity = "rare",      value = 130,  stamina = 6,  speed = 0.66, zoneSize = 0.17, struggle = 1.4, weightMin = 20.0, weightMax = 80.0 },
    { id = "shark",            name = "鲨鱼",     rarity = "epic",      value = 260,  stamina = 8,  speed = 0.75, zoneSize = 0.16, struggle = 1.2, weightMin = 30.0, weightMax = 150.0 },
    { id = "giant_octopus",    name = "巨型章鱼", rarity = "epic",      value = 280,  stamina = 8,  speed = 0.73, zoneSize = 0.15, struggle = 1.2, weightMin = 10.0, weightMax = 40.0 },
    { id = "giant_squid",      name = "大王乌贼", rarity = "legendary", value = 800,  stamina = 10, speed = 0.88, zoneSize = 0.13, struggle = 0.9, weightMin = 50.0, weightMax = 300.0 },
    { id = "leviathan",        name = "利维坦",   rarity = "mythic",    value = 2000, stamina = 12, speed = 0.92, zoneSize = 0.11, struggle = 0.8, weightMin = 100.0, weightMax = 500.0 },
}

-- 场地（钓点）
GameData.locations = {
    { id = "lake", name = "湖泊", unlockCost = 0, desc = "平静的淡水湖，适合新手练习。",
      theme = { bg = {26, 48, 74, 255}, water = {38, 88, 132, 255} },
      fish = {
        { id = "crucian", weight = 100 }, { id = "carp", weight = 100 },
        { id = "grasscarp", weight = 55 }, { id = "bream", weight = 55 },
        { id = "blackcarp", weight = 25 }, { id = "silvercarp", weight = 22 },
        { id = "mandarinfish", weight = 10 }, { id = "softshell_turtle", weight = 8 },
        { id = "koi", weight = 3 }, { id = "golden_koi", weight = 0.4 },
      } },
    { id = "river", name = "河流", unlockCost = 100, desc = "湍急的河流，鱼儿更有力气。",
      theme = { bg = {30, 54, 60, 255}, water = {44, 98, 110, 255} },
      fish = {
        { id = "whitebait", weight = 100 }, { id = "gudgeon", weight = 100 },
        { id = "opsariichthys", weight = 55 }, { id = "bitterling", weight = 55 },
        { id = "bass", weight = 25 }, { id = "culter", weight = 22 },
        { id = "catfish", weight = 10 }, { id = "snakehead", weight = 9 },
        { id = "giant_salamander", weight = 2 }, { id = "river_spirit", weight = 0.25 },
      } },
    { id = "coast", name = "海岸", unlockCost = 500, desc = "咸咸的海风，藏着更值钱的鱼。",
      theme = { bg = {20, 52, 82, 255}, water = {36, 96, 150, 255} },
      fish = {
        { id = "sardine", weight = 100 }, { id = "herring", weight = 100 },
        { id = "flounder", weight = 55 }, { id = "sea_perch", weight = 55 },
        { id = "sea_bream", weight = 25 }, { id = "grouper", weight = 22 },
        { id = "spanish_mackerel", weight = 10 }, { id = "tuna", weight = 9 },
        { id = "sailfish", weight = 2 }, { id = "mermaid", weight = 0.25 },
      } },
    { id = "deep_sea", name = "深海", unlockCost = 2000, desc = "漆黑的深海，传说在等你。",
      theme = { bg = {12, 22, 42, 255}, water = {20, 44, 86, 255} },
      fish = {
        { id = "lanternfish", weight = 100 }, { id = "krill", weight = 100 },
        { id = "octopus", weight = 55 }, { id = "jellyfish", weight = 55 },
        { id = "sunfish", weight = 25 }, { id = "manta_ray", weight = 22 },
        { id = "shark", weight = 10 }, { id = "giant_octopus", weight = 9 },
        { id = "giant_squid", weight = 2 }, { id = "leviathan", weight = 0.4 },
      } },
}

-- 钓竿
GameData.rods = {
    { id = "bamboo",        name = "竹竿",     cost = 0,    zoneBonus = 0.00, tensionMax = 5,  luck = 0,  speedReduce = 0.00, desc = "新手竿，中规中矩。" },
    { id = "carbon",        name = "碳素竿",   cost = 200,  zoneBonus = 0.25, tensionMax = 6,  luck = 3,  speedReduce = 0.05, desc = "更轻，绿区更大，鱼线更韧。" },
    { id = "fiberglass",    name = "玻璃钢竿", cost = 800,  zoneBonus = 0.40, tensionMax = 7,  luck = 6,  speedReduce = 0.08, desc = "手感扎实，稀有鱼更愿意上钩。" },
    { id = "sea_rod",       name = "海钓竿",   cost = 2500, zoneBonus = 0.55, tensionMax = 8,  luck = 12, speedReduce = 0.12, desc = "为大海而生，轻松应对强鱼。" },
    { id = "legendary_rod", name = "传说竿",   cost = 8000, zoneBonus = 0.75, tensionMax = 10, luck = 25, speedReduce = 0.18, desc = "钓友梦寐以求的神竿。" },
}

-- 鱼线
GameData.lines = {
    { id = "basic_line",   name = "基础鱼线", cost = 0,    tensionBonus = 0, desc = "普通的尼龙线。" },
    { id = "strong_line",  name = "强力鱼线", cost = 300,  tensionBonus = 2, desc = "更韧，多容两次失误。" },
    { id = "braided_line", name = "编织鱼线", cost = 1000, tensionBonus = 4, desc = "几乎拉不断。" },
    { id = "deep_line",    name = "深海鱼线", cost = 3000, tensionBonus = 6, desc = "为巨物而生。" },
}

-- 鱼钩
GameData.hooks = {
    { id = "basic_hook",  name = "基础鱼钩", cost = 0,    luck = 0,  desc = "普通钩。" },
    { id = "sharp_hook",  name = "锋利鱼钩", cost = 200,  luck = 5,  desc = "锋利，稀有鱼更愿意咬。" },
    { id = "lucky_hook",  name = "幸运鱼钩", cost = 800,  luck = 12, desc = "自带好运。" },
    { id = "golden_hook", name = "黄金鱼钩", cost = 2500, luck = 25, desc = "传说鱼的青睐。" },
}

-- 浮标
GameData.floats = {
    { id = "basic_float",     name = "基础浮标", cost = 0,    biteBonus = 0.0, desc = "普通浮标。" },
    { id = "sensitive_float", name = "灵敏浮标", cost = 150,  biteBonus = 0.4, desc = "反应更早，容你慢半拍。" },
    { id = "smart_float",     name = "智能浮标", cost = 600,  biteBonus = 0.8, desc = "大幅延长咬钩窗口。" },
    { id = "crystal_float",   name = "水晶浮标", cost = 2000, biteBonus = 1.2, desc = "几乎不会错过咬钩。" },
}

-- 鱼饵
GameData.baits = {
    { id = "worm",    name = "蚯蚓",     cost = 0,    luck = 0,  waitReduce = 0.00, desc = "万能的基础饵，不限量。" },
    { id = "bread",   name = "面包",     cost = 40,   luck = 2,  waitReduce = 0.05, desc = "松软香甜，鱼咬钩更快。" },
    { id = "minnow",  name = "小鱼",     cost = 120,  luck = 6,  waitReduce = 0.10, desc = "掠食鱼的最爱。" },
    { id = "shrimp",  name = "鲜虾",     cost = 350,  luck = 12, waitReduce = 0.15, desc = "海鱼难以抗拒。" },
    { id = "special", name = "特制饵",   cost = 1200, luck = 28, waitReduce = 0.30, desc = "秘制配方，稀有鱼上钩率大增。" },
}

-- 天气
GameData.weathers = {
    { id = "sunny",  name = "晴天", luckBonus = 0,  waitReduce = 0.00 },
    { id = "cloudy", name = "阴天", luckBonus = 5,  waitReduce = 0.05 },
    { id = "rainy",  name = "雨天", luckBonus = 15, waitReduce = 0.15 },
}

-- 成就
GameData.achievements = {
    { id = "first_catch", name = "初出茅庐", desc = "钓到第一只鱼", reward = 50 },
    { id = "catch_10",    name = "钓鱼达人", desc = "钓到 10 种鱼", reward = 200 },
    { id = "catch_25",    name = "百鱼斩",   desc = "钓到 25 种鱼", reward = 800 },
    { id = "catch_all",   name = "全图鉴",   desc = "钓到全部 40 种鱼", reward = 5000 },
    { id = "legendary",   name = "传说渔夫", desc = "钓到一只传说鱼", reward = 500 },
    { id = "mutation",    name = "变异猎手", desc = "钓到一只变异鱼", reward = 300 },
    { id = "big_fish",    name = "大家伙",   desc = "钓到 20 斤以上的鱼", reward = 300 },
    { id = "rich",        name = "小富翁",   desc = "累计金币达到 5000", reward = 1000 },
    { id = "unlock_all",  name = "走遍四海", desc = "解锁全部 4 个钓点", reward = 800 },
    { id = "rod_master",  name = "装备大师", desc = "拥有全部 5 根钓竿", reward = 1500 },
}

-- 限时鱼
GameData.eventFish = {
    { id = "night_jellyfish", name = "夜光水母", rarity = "epic", value = 300,
      stamina = 7, speed = 0.70, zoneSize = 0.17, struggle = 1.3,
      weightMin = 0.5, weightMax = 3.0, locationId = "deep_sea", startHour = 20, endHour = 22, weight = 8 },
}

-- 按 id 建索引
GameData.fishById = {}
for _, fish in ipairs(GameData.fish) do GameData.fishById[fish.id] = fish end
GameData.rodById = {}
for _, rod in ipairs(GameData.rods) do GameData.rodById[rod.id] = rod end
GameData.lineById = {}
for _, line in ipairs(GameData.lines) do GameData.lineById[line.id] = line end
GameData.hookById = {}
for _, hook in ipairs(GameData.hooks) do GameData.hookById[hook.id] = hook end
GameData.floatById = {}
for _, f in ipairs(GameData.floats) do GameData.floatById[f.id] = f end
GameData.baitById = {}
for _, bait in ipairs(GameData.baits) do GameData.baitById[bait.id] = bait end
GameData.weatherById = {}
for _, weather in ipairs(GameData.weathers) do GameData.weatherById[weather.id] = weather end
GameData.achievementById = {}
for _, ach in ipairs(GameData.achievements) do GameData.achievementById[ach.id] = ach end
GameData.locationById = {}
for _, location in ipairs(GameData.locations) do GameData.locationById[location.id] = location end

return GameData
