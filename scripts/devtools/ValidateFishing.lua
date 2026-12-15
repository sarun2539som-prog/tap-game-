-- 受控验证：仅通过 -validate-test=devtools/ValidateFishing.lua 加载，不被游戏入口引用。
-- 覆盖：数据完整性、单局状态机（命中与断线）、经济/装备/鱼饵消耗/背包/成就，以及 UI 交互链路。
local UI = require("urhox-libs/UI")
local GameData = require("GameData")
local PlayerState = require("PlayerState")
local FishingSession = require("FishingSession")

---@class FishingValidationAPI
---@field assert fun(condition: boolean, message: string): boolean
---@field atFrame fun(frame: integer, callback: fun())
---@field finish fun()
local V = _G["V"] --[[@as FishingValidationAPI]]

local function Find(id)
    local root = UI.GetRoot()
    return root and root:FindById(id) or nil
end

local function Click(id)
    local widget = Find(id)
    if not V.assert(widget ~= nil, "控件存在：" .. id) then return false end
    local callback = widget.props.onClick
    if not V.assert(type(callback) == "function", "控件有点击回调：" .. id) then return false end
    callback(widget)
    return true
end

local function TestGameData()
    V.assert(#GameData.fish == 60, "60 种鱼")
    V.assert(#GameData.locations == 6, "6 个钓点")
    V.assert(#GameData.rods == 5, "5 根钓竿")
    V.assert(#GameData.lines == 4 and #GameData.hooks == 4 and #GameData.floats == 4, "线/钩/浮标各 4 种")
    V.assert(#GameData.baits == 5, "5 种鱼饵")
    V.assert(#GameData.achievements == 10, "10 个成就")
    V.assert(#GameData.mutations == 4, "4 种变异")
    V.assert(#GameData.rarityOrder == 7, "7 档稀有度")
    for _, fish in ipairs(GameData.fish) do
        V.assert(fish.weightMin and fish.weightMax and fish.weightMax >= fish.weightMin, "重量范围合法：" .. fish.id)
        V.assert(GameData.rarityLabel[fish.rarity] ~= nil, "稀有度有效：" .. fish.id)
        V.assert(fish.stamina > 0 and fish.speed > 0 and fish.zoneSize > 0, "拉扯参数有效：" .. fish.id)
    end
    for _, loc in ipairs(GameData.locations) do
        V.assert(#loc.fish >= 1, "钓点有鱼群：" .. loc.id)
    end
end

local function BuildConfig(random)
    return {
        rod = GameData.rodById.bamboo, line = GameData.lineById.basic_line,
        hook = GameData.hookById.basic_hook, float = GameData.floatById.basic_float,
        bait = GameData.baitById.worm, location = GameData.locationById.lake,
        weather = GameData.weathers[1], random = random,
    }
end

local function TestSessionCatch()
    -- random 0.5：zone 与 bobber 都落在 0.5，必然命中绿区
    local session = FishingSession.New(BuildConfig(function() return 0.5 end))
    V.assert(session.phase == "idle", "初始 idle")
    V.assert(session:Start() and session.phase == "casting", "开始进入抛竿")
    session:Tick(1.0)
    V.assert(session.phase == "waiting" and session.fish ~= nil, "抛竿后等待并抽到鱼")
    session:Tick(session.waitTimer)
    V.assert(session.phase == "biting", "等待结束咬钩")
    V.assert(session:Hook() and session.phase == "reeling", "咬钩收线进入拉扯")
    local fish = session.fish
    for i = 1, fish.stamina do
        V.assert(session:Reel(), "收线命中：" .. i)
    end
    V.assert(session.phase == "result" and session.result == "caught", "捕获成功")
    V.assert(session.weight >= fish.weightMin and session.weight <= fish.weightMax, "重量在范围内")
    V.assert(session.caughtValue > 0, "价值为正")
end

local function TestSessionEscape()
    -- random 0.0：zone 落到 0.15，bobber 在 0.5，必然错位 -> 断线
    local session = FishingSession.New(BuildConfig(function() return 0.0 end))
    session:Start()
    session:Tick(1.0)
    session:Tick(10.0)
    V.assert(session.phase == "biting", "进入咬钩")
    session:Hook()
    for _ = 1, 5 do session:Reel() end
    V.assert(session.phase == "result" and session.result == "line_broke", "5 次错位后断线")
end

local function TestPlayerState()
    local player = PlayerState.New()
    V.assert(player.coins == 60 and player:CaughtCount() == 0, "初始状态")
    -- 金币不足时拒绝购买
    V.assert(not player:BuyBait("bread", 3), "金币不足时买 3 个面包被拒绝")
    V.assert(player:BaitAmount("bread") == 0, "未成交数量为 0")
    V.assert(not player:BuyOrEquipLine("strong_line"), "金币不足时买鱼线被拒绝")
    -- 加金币后再买
    player:Earn(5000)
    V.assert(player:BuyBait("bread", 3), "有金币买 3 个面包")
    V.assert(player:BaitAmount("bread") == 3, "买 3 个面包饵")
    V.assert(player:ConsumeBait("bread") and player:BaitAmount("bread") == 2, "消耗 1 个饵")
    V.assert(player:BaitAmount("worm") > 1000, "蚯蚓不限量")
    -- 装备
    V.assert(player:BuyOrEquipLine("strong_line") and player.equippedLine == "strong_line", "买并装备强力鱼线")
    V.assert(player:BuyOrEquipHook("sharp_hook") and player.equippedHook == "sharp_hook", "买并装备锋利鱼钩")
    -- 钓竿强化
    V.assert(player:GetRodEnhance("bamboo") == 0, "初始强化 0 级")
    V.assert(player:EnhanceRod("bamboo") and player:GetRodEnhance("bamboo") == 1, "强化 1 级")
    V.assert(player:EnhanceRod("bamboo") and player:GetRodEnhance("bamboo") == 2, "强化 2 级")
    -- 变异记录
    player:RecordMutation("carp", "shiny")
    player:RecordMutation("carp", "golden")
    V.assert(player:GetBestMutation("carp") == "golden", "保留最高稀有变异")
    V.assert(player.caughtMutation, "标记已钓到变异鱼")
    -- 背包与卖鱼
    player:AddToInventory({ fishId = "carp", name = "鲤鱼", rarity = "common", weight = 2.0, value = 20 })
    player:AddToInventory({ fishId = "koi", name = "锦鲤", rarity = "legendary", weight = 1.5, value = 400 })
    V.assert(player:InventoryCount() == 2 and player:InventoryValue() == 420, "背包 2 条价值 420")
    V.assert(player:SellAll() == 420 and player:InventoryCount() == 0, "全部卖出 420")
    -- 水族箱
    player:AddToInventory({ fishId = "koi", name = "锦鲤", rarity = "legendary", weight = 1.5, value = 400, mutation = "golden" })
    V.assert(player:AddToAquarium(1) and player:AquariumCount() == 1 and player:InventoryCount() == 0, "放入水族箱")
    V.assert(player:RemoveFromAquarium(1) and player:AquariumCount() == 0 and player:InventoryCount() == 1, "放回背包")
    -- 重量记录
    player:RecordWeight("carp", 2.5)
    player:RecordWeight("carp", 3.0)
    V.assert(player:GetMaxWeight("carp") == 3.0, "记录最大重量")
    -- 图鉴 + 成就
    player:RecordCaught("carp")
    player:CheckAchievements()
    V.assert(player:HasAchievement("first_catch"), "首钓成就达成")
    V.assert(player:HasAchievement("mutation"), "变异成就达成")
    -- 图鉴集齐奖励
    local lake = GameData.locationById.lake
    for _, entry in ipairs(lake.fish) do
        player:RecordCaught(entry.id)
    end
    local claimed = player:CheckCollectionRewards()
    V.assert(#claimed == 1 and claimed[1].id == "lake", "集齐湖泊获奖励")
    V.assert(player:HasClaimedCollectionReward("lake"), "标记已领奖")
    V.assert(#player:CheckCollectionRewards() == 0, "重复领奖被忽略")
end

V.atFrame(10, function()
    TestGameData()
    TestSessionCatch()
    TestSessionEscape()
    TestPlayerState()
    V.assert(Find("go-fish") ~= nil, "首页「去钓鱼」按钮存在")
    V.assert(Find("go-shop") ~= nil, "首页「商店」按钮存在")
    V.assert(Find("go-inventory") ~= nil, "首页「背包卖鱼」按钮存在")
end)

V.atFrame(15, function() Click("go-fish") end)
V.atFrame(20, function()
    V.assert(Find("go-lake") ~= nil, "场地列表显示湖泊入口")
    V.assert(Find("unlock-river") ~= nil, "河流显示解锁按钮")
end)
V.atFrame(25, function() Click("go-lake") end)
V.atFrame(30, function()
    V.assert(Find("hook-button") ~= nil, "进入钓鱼场景显示收线按钮")
    V.assert(Find("fishing-text") ~= nil, "钓鱼场景显示状态文案")
end)

-- 轮询收线：反复点 hook-button 直到咬钩触发，再反复点 reel-button 直到出结果
local resultEntered = false
for frame = 35, 600, 8 do
    V.atFrame(frame, function()
        if resultEntered then return end
        if Find("again-button") ~= nil then
            resultEntered = true
            return
        end
        if Find("reel-button") ~= nil then
            Click("reel-button")
            return
        end
        if Find("hook-button") ~= nil then
            Click("hook-button")
        end
    end)
end

V.atFrame(610, function()
    V.assert(resultEntered, "UI 链路走通：钓鱼→咬钩收线→拉扯→结果页")
    V.assert(Find("inventory-button") ~= nil, "结果页有「去卖鱼」入口")
end)

V.atFrame(615, function() Click("inventory-button") end)
V.atFrame(625, function()
    V.assert(Find("back-home") ~= nil, "进入背包界面")
end)

V.atFrame(640, function() V.finish() end)
