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
        V.assert(loc.secretCost and loc.secretCost > 0, "绝密收费已配置：" .. loc.id)
    end
    V.assert(GameData.secretLuck and GameData.secretLuck > 0, "绝密幸运加成已配置")
    local legendaryBoost = 1 + GameData.secretLuck * (GameData.rarityLuckFactor.legendary or 0)
    V.assert(legendaryBoost >= 8, "绝密模式传说鱼权重倍率≥8，实际 " .. legendaryBoost)
end

local function BuildConfig(random)
    return {
        rod = GameData.rodById.bamboo, line = GameData.lineById.basic_line,
        hook = GameData.hookById.basic_hook, float = GameData.floatById.basic_float,
        bait = GameData.baitById.worm, location = GameData.locationById.lake,
        weather = GameData.weathers[1], random = random,
    }
end

local function fight()
    local s = FishingSession.New(BuildConfig(function() return 0 end))
    V.assert(s.phase=="idle" and not s:Cast(), "未蓄力不能直接抛竿")
    V.assert(s:Charge(), "按下蓄力")
    s:Tick(.3)
    s:CancelInput()
    V.assert(s.phase=="idle" and s.power==0, "取消手势恢复待机")
    s:Aim(2)
    V.assert(s.aim==1, "视角有边界")
    s:Aim(.4)
    s:Charge()
    s:Tick(1.2)
    V.assert(s:Cast() and s.distance==30 and not s:Cast(), "满力抛出 30 米且不能重复抛")
    s:Tick(1)
    V.assert(s.phase=="waiting" and s.waitTimer<2.5 and not s:Hook(), "命中鱼群加速等待，提前提竿无效")
    s:Tick(s.waitTimer)
    V.assert(s.phase=="biting", "进入咬钩")
    s:Tick(s.biteTimer)
    V.assert(s.phase=="waiting", "错过咬钩继续等待")
    s:Tick(s.waitTimer)
    V.assert(s:Hook() and s.phase=="reeling", "上滑提竿")
    return s
end

local function SecureFish(s)
    for _ = 1, 1200 do
        if s.phase ~= "grip" then break end
        s:Tick(1/60)
        if s:InTarget() then s:Grip() end
    end
end

local function TestGrip()
    local function surface(id)
        local s = FishingSession.New(BuildConfig(function() return .5 end))
        s.fish = GameData.fishById[id]
        s:_surface()
        return s
    end
    local easy, rare = surface("crucian"), surface("golden_koi")
    V.assert(easy.grip.width > rare.grip.width and easy.grip.speed < rare.grip.speed
        and easy.grip.required < rare.grip.required, "实际售价越高，目标越窄、速度越快、要求越高")
    V.assert(easy:Grip() == nil and easy.grip.misses == 0, "刚举起时忽略误触")
    for attempt = 1,3 do
        easy:Tick(1)
        V.assert(easy:Grip() == false and easy.grip.misses == attempt, "按偏一次仅计一次失误")
        V.assert(easy:Grip() == nil and easy.grip.misses == attempt, "连点不能重复判定")
    end
    easy:Tick(.4)
    V.assert(easy.phase == "jump" and easy.result == nil, "三次失误跳回水面")
    easy:Tick(1.1)
    V.assert(easy.result == "slipped" and easy:Grip() == nil, "跳脱后不能再次抓取")
    for _=1,200 do rare:Tick(.05) end
    V.assert(rare.result == "slipped", "未按键也会错过本轮")
end

local function TestSessionCatch()
    local s = fight()
    for i=1,100 do
        s:Pull(s.tension<.62,s.fishX)
        s:Tick(.05)
        if s.phase~="reeling" then break end
    end
    V.assert(s.phase=="grip" and not s.result, "耗尽体力尚未入包")
    SecureFish(s)
    V.assert(s.result=="caught" and s.caughtValue>0 and s.weight>0,"跟鱼左右移动并控制拉力成功捕获")
    local caught = s.caughtValue
    s:Tick(80)
    V.assert(s.caughtValue==caught and not s:Hook(),"捕获后不重复结算")
    local short = FishingSession.New(BuildConfig())
    short:Charge()
    short:Tick(.1)
    short:Cast()
    V.assert(short.distance < s.distance, "短按近抛")
end

local function TestSessionEscape()
    local hard = fight()
    hard:Pull(true,1)
    hard:Tick(6)
    V.assert(hard.result=="line_broke","逆向硬拉断线")
    local loose = fight()
    loose:Tick(4)
    V.assert(loose.result=="escaped","持续放线脱钩")
end

local function TestHandSupport(fish)
    local portraits = require("FishPortraits")
    local ok = true
    for _,swing in ipairs({-8,0,8}) do
        local model = portraits.Project(fish.id,"shiny",swing)
        ok = ok and model.supports[1] < model.supports[2]
            and model.left > 0 and model.left < 92
            and model.right > 0 and model.right < 92
    end
    V.assert(ok,"双手托住鱼腹：" .. fish.id)
end

local function TestAllFish()
    for _,fish in ipairs(GameData.fish) do
        local s = FishingSession.New(BuildConfig(function() return .5 end))
        s:Charge()
        s:Cast()
        s:Tick(1)
        s:Tick(s.waitTimer)
        s.fish = fish
        s:Hook()
        -- 固定时间步跟鱼，拉力靠近危险区时松手，降下来后继续。
        for _=1,450 do
            local hold = s.tension < .22 or (s.holding and s.tension < .62)
            s:Pull(hold,s.fishX)
            s:Tick(1/30)
            if s.phase~="reeling" then break end
        end
        V.assert(require("FishPortraits").Has(fish.id),"低多边形鱼种：" .. fish.id)
        SecureFish(s)
        V.assert(s.result=="caught","基础装备能钓起：" .. fish.id)
    end
end

local function TestPlayerState()
    local player = PlayerState.New()
    V.assert(player.volume == 100 and not player.muted, "旧存档默认音量不变")
    player:SetVolume(-10)
    V.assert(player.volume == 0, "音量下限")
    player:SetVolume(110)
    V.assert(player.volume == 100, "音量上限")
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
    -- 绝密模式切换与存档
    V.assert(not player:IsSecretMode("lake"), "默认普通模式")
    player:ToggleSecretMode("lake")
    V.assert(player:IsSecretMode("lake"), "切到绝密模式")
    player:ToggleSecretMode("lake")
    V.assert(not player:IsSecretMode("lake"), "切回普通模式")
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

local function TestSecretMode()
    local cfg = BuildConfig(function() return 0.5 end)
    cfg.secretMode = true
    local fs = FishingSession.New(cfg):_pickFish()
    V.assert(fs and GameData.rarityLabel[fs.rarity] ~= nil, "绝密模式正常钓到鱼")
end

-- 真实加载 WAV，用记录调用的声源核对时序，避免测试额外发声。
local function TestAudio()
    local node = {}
    function node:CreateComponent()
        return {
            count = 0,
            SetSoundType = function(self, kind) self.kind = kind end,
            Play = function(self, sound, _, gain)
                self.count = self.count + 1
                self.gain, self.active = gain, true
            end,
            Stop = function(self) self.active = false end,
        }
    end
    local mix = require("FishingAudio").New(node)
    local channels = mix.channels
    for _, name in ipairs({"shore", "cast", "splash", "bite", "reel", "catch", "click"}) do
        if not V.assert(channels[name] ~= nil, "加载钓鱼音效：" .. name) then return end
    end
    local shore, reel = channels.shore.source, channels.reel.source
    local s = {phase = "idle"}
    mix:Update(0.1, "home", s)
    V.assert(shore.count == 0, "首页不播放环境音")
    mix:Update(0.1, "fishing", s)
    local first = shore.gain
    mix:Update(2, "bait", s)
    V.assert(shore.count == 1 and first > 0 and first < shore.gain and shore.gain < 0.1, "环境音渐入，换饵不断音")
    local original = shore.gain
    mix:SetVolume(40, false)
    mix:Click()
    V.assert(math.abs(shore.gain - original*.4) < .0001 and channels.click.source.count == 1, "总音量实时调节环境声和点击反馈")
    mix:SetVolume(40, true)
    mix:Click()
    V.assert(shore.gain == 0 and channels.click.source.gain == 0 and channels.click.source.count == 1, "静音不播放点击声")
    mix:SetVolume(100, false)
    for _, phase in ipairs({"casting","waiting","biting","waiting","biting","reeling"}) do
        s.phase = phase
        mix:Update(0.1, "fishing", s)
    end
    V.assert(channels.splash.source.count == 1 and channels.bite.source.count == 2, "错过咬钩不重复播放落水声")
    V.assert(reel.count == 0, "提竿不抢先播放收线声")
    s.holding = true
    for i = 1, 180 do mix:Update(1/60, "fishing", s) end
    V.assert(reel.count == 1 and reel.gain < 0.15, "持续收线只有一个轻声循环")
    s.holding = false
    mix:Update(0.02, "fishing", s)
    s.holding = true
    mix:Update(0.08, "fishing", s)
    V.assert(reel.count == 1, "快速松按不叠音")
    s.holding = false
    mix:Update(0.1, "fishing", s)
    V.assert(not reel.active and reel.gain == 0, "松开停止鱼线声")
    for _, result in ipairs({"escaped","line_broke","caught"}) do
        s.phase, s.holding = "reeling", true
        mix:Update(0.1, "fishing", s)
        if result == "caught" then
            s.phase = "grip"
            mix:Update(0.1, "grip", s)
            mix:Update(0.1, "grip", s)
        end
        s.phase, s.result = "result", result
        mix:Update(0.1, "result", s)
        mix:Update(0.1, "result", s)
        V.assert(channels.catch.source.count == (result == "caught" and 1 or 0), "鱼出水时只响一次，结算不重复播：" .. result)
    end
    s.phase, s.grip = "jump", {flight=.78}
    mix:Update(.1, "grip", s)
    mix:Update(.1, "grip", s)
    V.assert(channels.splash.source.count == 2, "跳回水中只响一次")
    mix:Update(1, "inventory", s)
    V.assert(not shore.active and not reel.active, "离开钓点淡出并停播")
    mix:Stop()
end

-- 与下方从第 90 帧开始的交互检查错开，同帧注册会覆盖已有回调。
local supportFrame = 91
for _,list in ipairs({GameData.fish, GameData.eventFish}) do
    for _,fish in ipairs(list) do
        V.atFrame(supportFrame,function() TestHandSupport(fish) end)
        supportFrame = supportFrame + 3
    end
end

V.atFrame(10, function()
    TestAudio()
    TestGameData()
    TestSessionCatch()
    TestSessionEscape()
    TestGrip()
    TestAllFish()
    TestPlayerState()
    TestSecretMode()
    V.assert(Find("go-fish") ~= nil, "首页「去钓鱼」按钮存在")
    V.assert(Find("go-shop") ~= nil, "首页「商店」按钮存在")
    V.assert(Find("go-inventory") ~= nil, "首页「背包卖鱼」按钮存在")
end)

V.atFrame(11, function() Click("go-settings") end)
V.atFrame(13, function() Click("volume-down") end)
V.atFrame(15, function()
    local saved = PlayerState.New()
    V.assert(require("SaveLoad").Load(saved) and saved.volume == 90, "总音量保存到本地")
    Click("volume-up")
end)
V.atFrame(17, function() Click("back-home") end)
V.atFrame(19, function() Click("go-fish") end)
V.atFrame(21, function()
    V.assert(Find("go-lake") ~= nil, "场地列表显示湖泊入口")
    V.assert(Find("unlock-river") ~= nil, "河流显示解锁按钮")
end)
V.atFrame(23, function() Click("go-lake") end)
V.atFrame(25, function() Click("back-locations") end)
V.atFrame(27, function() Click("go-lake") end)
local function Point(id,event,x,y)
    local node = Find(id)
    if not node then V.assert(false,"缺失手势区域 "..id); return end
    node.props[event]({pointerId=1,x=x,y=y,isPrimary=true},node)
end

V.atFrame(30,function()
    V.assert(Find("angler-view") and Find("fishing-text")~=nil,"进入第一人称钓鱼")
    Click("change-bait")
end)
V.atFrame(34,function()
    for _,bait in ipairs(GameData.baits) do
        V.assert(Find("bait-"..bait.id)~=nil,"换饵列表："..bait.id)
    end
    Click("bait-worm")
end)
local game
V.atFrame(38,function()
    game=Find("angler-view").session
    game.random=function() return .01 end
    game.shoal=.4
    Point("water-touch","onPointerDown",180,300)
    Point("water-touch","onPointerMove",125,300)
    Point("water-touch","onPointerUp",125,300)
    V.assert(game.aim>0,"滑动视角")
    Point("rod-action","onPointerDown",80,20)
    Point("rod-action","onPointerCancel",80,20)
    V.assert(game.phase=="idle","手势取消不抛竿")
    Point("rod-action","onPointerDown",80,20)
end)
V.atFrame(85,function()
    V.assert(game.phase=="charging" and game.power>0,"按住持续蓄力")
    Point("rod-action","onPointerUp",80,20)
    V.assert(game.phase=="casting","松手抛竿")
end)

local entered,hooked,holding,secured = false,false,false,false
for frame=90,645,3 do
    V.atFrame(frame,function()
        if entered then return end
        if Find("again-button") then entered=true; return end
        if game.phase=="grip" and Find("grip-button") then
            if not secured then
                V.assert(Find("grip-meter") ~= nil and not Find("again-button"),"先稳鱼，再入包")
                secured = true
            end
            if game:InTarget() then Point("grip-button","onPointerDown",80,20) end
        elseif game.phase=="biting" then
            Point("water-touch","onPointerDown",190,420)
            Point("water-touch","onPointerMove",190,340)
            hooked=game.phase=="reeling"
        elseif game.phase=="reeling" then
            if not holding and game.tension<.52 then
                Point("rod-action","onPointerDown",100,20)
                holding=true
            elseif holding and game.tension>.65 then
                Point("rod-action","onPointerUp",100,20)
                holding=false
            end
        end
    end)
end
V.atFrame(650,function()
    V.assert(hooked,"上滑手势进入遛鱼")
    V.assert((entered or Find("again-button")) and secured and game.result=="caught",
        "交互链路成功钓到鱼，实际结果：" .. tostring(game.result))
    V.assert(Find("angler-view")~=nil and Find("inventory-button")~=nil,"举鱼展示和背包入口")
end)
V.atFrame(658,function() Click("inventory-button") end)
V.atFrame(673,function() V.assert(Find("back-home")~=nil,"进入背包界面") end)
V.atFrame(688,function() V.finish() end)
