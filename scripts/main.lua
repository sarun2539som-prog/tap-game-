-- 钓鱼游戏入口。基于 urhox-libs/UI 构建界面；FishingSession 承载单局规则，
-- PlayerState 承载进度，SaveLoad/Weather 提供存档、天气。
local UI = require("urhox-libs/UI")
local Toast = require("urhox-libs/UI/Widgets/Toast")
local AnglerView = require("AnglerView")
local CatchHighlight = require("CatchHighlight")
local FishingAudio = require("FishingAudio")
local GripMeter = require("GripMeter")
local FishPortraits = require("FishPortraits")
local GameData = require("GameData")
local PlayerState = require("PlayerState")
local FishingSession = require("FishingSession")
local SaveLoad = require("SaveLoad")
local Weather = require("Weather")
local Theme = require("ui/Theme")
local Widgets = require("ui/Widgets")
local Aquarium = require("ui/Aquarium")

-- 颜色与常量（来自 Theme）
local C = Theme.C
local RARITY_COLOR = Theme.RARITY_COLOR
local MUTATION_COLOR = Theme.MUTATION_COLOR
local INVENTORY_CAPACITY = Theme.INVENTORY_CAPACITY
local ivory, gold, navy = Theme.ivory, Theme.gold, Theme.navy
local danger, safe = Theme.danger, Theme.safe
local amber = Theme.amber

-- UI 组件（来自 Widgets）
local Label = Widgets.Label
local Row = Widgets.Row
local Button = Widgets.Button
local FishThumb = Widgets.FishThumb
local Slot = Widgets.Slot
local CampButton = Widgets.CampButton
local EquipCard = Widgets.EquipCard
local Meter = Widgets.Meter

local player = PlayerState.New()
local session = FishingSession.New()
local root = nil
local screen = "home"
local shopTab = "rod"
local lastAchievements = {}
local catchPoster, newWeightRecord
local toast = nil
local rebuild = false
local lastWidth, lastHeight = 0, 0
local lastHint, lastAction
local lastWarning = false
local lastStrainVibe = 0
local lastSurge = false
local lastEvolved = false
local showRank = false
local netResult = nil
local adWatching = false
local lastGoals, firstReward = {}, 0
local function NewAngler() return player:CaughtCount()==0 and not player:HasAchievement("first_catch") end

local audioScene, fishingAudio

local function Rod() return GameData.rodById[player.equippedRod] end
local function LineDef() return GameData.lineById[player.equippedLine] end
local function HookDef() return GameData.hookById[player.equippedHook] end
local function FloatDef() return GameData.floatById[player.equippedFloat] end
local function Bait() return GameData.baitById[player.equippedBait] end

--- 返回强化后的钓竿属性（强化等级叠加绿区/鱼线/运气）
local function EnhancedRod()
    local rod = Rod()
    local enhance = player:GetRodEnhance(rod.id)
    if enhance <= 0 then return rod end
    return {
        id = rod.id, name = rod.name, cost = rod.cost, desc = rod.desc,
        zoneBonus = rod.zoneBonus + enhance * GameData.enhanceZoneBonus,
        tensionMax = rod.tensionMax + math.floor(enhance / 2),
        luck = rod.luck + enhance * GameData.enhanceLuck,
        speedReduce = rod.speedReduce,
    }
end

local function SaveNow() SaveLoad.Save(player) end

local function Vibrate(kind)
    if player.vibration and sdk then sdk:VibrateShort(kind or "light") end
end

-- 鱼的大小档位：1 小鱼 / 2 中鱼 / 3 大鱼
local function FishTier(fish)
    local r = fish and fish.rarity or "common"
    if r == "legendary" or r == "mythic" or r == "secret" then return 3 end
    if r == "rare" or r == "epic" then return 2 end
    return 1
end

local function VibrateBig()
    if player.vibration and sdk then sdk:VibrateLong() end
end


local function GoHome() screen = "home"; rebuild = true end
local function GoLocations() screen = "locations"; rebuild = true end
local function GoShop() screen = "shop"; shopTab = "rod"; rebuild = true end
local function GoCollection() screen = "collection"; rebuild = true end
local function GoInventory() screen = "inventory"; rebuild = true end
local function GoAchievements() screen = "achievements"; rebuild = true end
local function GoSettings() screen = "settings"; rebuild = true end
local function GoRecords()
    screen = "records"; rebuild = true
end
local tankClock, selectedFish = 0, 0
local function GoAquarium()
    selectedFish = player:AquariumCount()
    screen, rebuild = "aquarium", true
end
local function GoGoals() screen, rebuild = "goals", true end

-- 通用界面标题栏：左上角返回键 + 居中标题
local function ScreenHeader(title)
    return Row({
        UI.Button {
            id = "back-home", text = "‹", width = 44, height = 38, flexShrink = 0,
            fontSize = 26, fontWeight = "bold", lineHeight = 1,
            borderWidth = 1, borderColor = C.ink, borderRadius = 8,
            backgroundColor = C.paper, textColor = C.ink,
            hoverBackgroundColor = C.paper2, pressedBackgroundColor = C.accentDim,
            boxShadow = false, hoverBoxShadow = false, pressedBoxShadow = false,
            backgroundGradient = false, hoverBackgroundGradient = false, pressedBackgroundGradient = false,
            onClick = function() GoHome() Widgets.clickSound() end,
        },
        Label(title, 18, C.ink, { fontWeight = "bold", textAlign = "center", flexGrow = 1, flexBasis = 0 }),
        UI.Panel { width = 44, flexShrink = 0 },
    }, 8, { width = "100%" })
end

-- 看激励视频广告获得指定类型的渔网
local function WatchAdForNet(kind)
    local net = GameData.netById[kind] or GameData.netById.net
    local ok, reason = player:CanWatchAd(net.id)
    if not ok then
        toast = reason
        rebuild = true
        return
    end
    if adWatching then return end
    if not sdk or not sdk.ShowRewardVideoAd then
        toast = "当前环境不支持广告"
        rebuild = true
        return
    end
    adWatching = true
    local completed = false
    local function finish(result)
        if completed then return end
        completed = true
        adWatching = false
        if result and result.success then
            player:RecordWatchAd(net.id)
            player:AddNet(net.id)
            toast = "获得 1 张" .. net.name .. "！"
            SaveNow()
        else
            toast = "需完整观看广告才能获得奖励"
        end
        rebuild = true
    end
    local callbackFired = false
    local accepted = sdk:ShowRewardVideoAd(function(result)
        callbackFired = true
        finish(result)
    end)
    if accepted == false and not callbackFired then
        finish({ success = false, msg = "广告暂不可用" })
    end
end

-- 看激励视频广告获得鱼饵
local function WatchAdForBait(baitId)
    local bait = GameData.baitById[baitId]
    if not bait or not (bait.adReward and bait.adReward > 0) then return end
    local ok, reason = player:CanWatchBaitAd(bait.id)
    if not ok then
        toast = reason
        rebuild = true
        return
    end
    if adWatching then return end
    if not sdk or not sdk.ShowRewardVideoAd then
        toast = "当前环境不支持广告"
        rebuild = true
        return
    end
    adWatching = true
    local completed = false
    local function finish(result)
        if completed then return end
        completed = true
        adWatching = false
        if result and result.success then
            player:RecordWatchBaitAd(bait.id)
            player.baitCount[bait.id] = (player.baitCount[bait.id] or 0) + bait.adReward
            toast = "获得 " .. bait.adReward .. " 个" .. bait.name .. "！"
            SaveNow()
        else
            toast = "需完整观看广告才能获得奖励"
        end
        rebuild = true
    end
    local callbackFired = false
    local accepted = sdk:ShowRewardVideoAd(function(result)
        callbackFired = true
        finish(result)
    end)
    if accepted == false and not callbackFired then
        finish({ success = false, msg = "广告暂不可用" })
    end
end

-- 渔网捕捞：一次捕捞多条鱼（按钓点权重 + 装备运气，netKind 对应 GameData.nets）
local function UseNetAt(locationId, netKind)
    local loc = GameData.locationById[locationId]
    if not loc then return end
    local net = GameData.netById[netKind or "net"] or GameData.netById.net
    if not player:UseNet(net.id) then
        toast = "没有" .. net.name .. "了，看广告可以获得"
        rebuild = true
        return
    end
    local luck = EnhancedRod().luck + HookDef().luck + Bait().luck + (net.rareBonus or 0)
    local N = net.catchCount
    local results = {}
    player:EnsureDaily()
    for _ = 1, N do
        -- 按钓点权重选鱼
        local entries, total = {}, 0
        for _, entry in ipairs(loc.fish) do
            local fish = GameData.fishById[entry.id]
            local factor = GameData.rarityLuckFactor[fish.rarity] or 0
            local w = entry.weight * (1 + luck * factor)
            total = total + w
            entries[#entries + 1] = { fish = fish, w = w }
        end
        local fish = entries[#entries].fish
        local roll = math.random() * total
        local acc = 0
        for _, e in ipairs(entries) do
            acc = acc + e.w
            if roll <= acc then fish = e.fish break end
        end
        -- 变异
        local mutation = "normal"
        for m = #GameData.mutations, 1, -1 do
            local mut = GameData.mutations[m]
            if math.random() < mut.base * (1 + luck * 0.02) then
                mutation = mut.id
                break
            end
        end
        local mut = GameData.mutationById[mutation]
        -- 重量与价值
        local weight = fish.weightMin + math.random() * (fish.weightMax - fish.weightMin)
        if mut then weight = weight * mut.weightMult end
        weight = math.floor(weight * 100 + 0.5) / 100
        local weightBase = (fish.weightMin + fish.weightMax) / 2
        local value = fish.value * weight / weightBase
        if mut then value = value * mut.valueMult end
        value = math.max(1, math.floor(value + 0.5))
        -- 记录图鉴/背包/成就/每日目标
        player:RecordCaught(fish.id)
        player:RecordWeight(fish.id, weight)
        player:RecordMutation(fish.id, mutation)
        local entry = { fishId = fish.id, name = fish.name, rarity = fish.rarity, weight = weight, value = value, mutation = mutation }
        player:AddToInventory(entry)
        player:RecordCatchValue(entry)
        if fish.rarity == "legendary" or fish.rarity == "mythic" or fish.rarity == "secret" then
            player.caughtLegendary = true
        end
        player.dailyCatch = player.dailyCatch + 1
        if fish.rarity ~= "common" and fish.rarity ~= "uncommon" then
            player.dailyRare = player.dailyRare + 1
        end
        player.caughtRarity[fish.rarity] = true
        results[#results + 1] = { name = fish.name, rarity = fish.rarity, weight = weight, value = value }
    end
    player:CheckMainQuest()
    player:UpdateDaily()
    lastAchievements = player:CheckAchievements()
    SaveNow()
    netResult = results
    screen, rebuild = "net-result", true
end

-- 撒网收获界面
local function NetResult()
    local children = { ScreenHeader("撒网收获") }
    local totalValue = 0
    for _, r in ipairs(netResult or {}) do
        totalValue = totalValue + r.value
        children[#children + 1] = Row({
            Label(r.name, 13, C.ink, { fontWeight = "bold", whiteSpace = "nowrap" }),
            Label(GameData.rarityLabel[r.rarity] or "", 10, RARITY_COLOR[r.rarity] or C.sub, { whiteSpace = "nowrap" }),
            Label(r.weight .. " 斤", 11, C.sub, { whiteSpace = "nowrap" }),
            Label(r.value .. " 金币", 11, C.accent, { whiteSpace = "nowrap" }),
        }, 8, { justifyContent = "space-between" })
    end
    children[#children + 1] = Label("共捕获 " .. #(netResult or {}) .. " 条 · 总价值 " .. totalValue .. " 金币", 13, C.accent, { textAlign = "center", fontWeight = "bold", marginTop = 6 })
    return UI.Panel { width = "100%", gap = 8, children = children }
end

-- 浮在当前页面上，滚动到任一钓点也能看见。连续点击只保留最新一条。
local function InsufficientCoins()
    Toast.GetGlobal({position="top", maxToasts=1, toastWidth=110, toastHeight=40,
        fontSize=14, showIcon=false, borderRadius=12})
    Toast.Show("金币不足", {type="warning", duration=1.45, showClose=false})
end

local pointer
local function BeginFishing(locationId, useSelectedMode)
    if player:InventoryCount() >= INVENTORY_CAPACITY then
        toast = "背包满了，先去卖鱼吧"
        GoInventory()
        return
    end
    -- 营地快捷入口和追踪金影走免费路线，只有明确选择绝密钓点才收费。
    local lesson = locationId == "lake" and NewAngler()
    local secretMode = useSelectedMode and not lesson and player:IsSecretMode(locationId)
    if secretMode then
        local cost = GameData.locationById[locationId].secretCost
        if not player:Spend(cost) then
            InsufficientCoins()
            return
        end
        toast = "绝密模式：-" .. cost .. " 金币，稀有鱼概率大幅提升"
    end
    player:SelectLocation(locationId)
    if not player:CanUseBait(player.equippedBait) then player.equippedBait = "worm" end
    local trail = locationId == "lake" and not lesson and not secretMode and not player.koiWon
    session:SetConfig({
        lesson = lesson, trail = trail,
        rod = EnhancedRod(), line = LineDef(), hook = HookDef(), float = FloatDef(),
        bait = Bait(), location = GameData.locationById[locationId],
        shoal = lesson and 0 or (math.random() < .5 and -.4 or .4),
        weather = Weather.GetCurrent(locationId), hour = Weather.BeijingHour(),
        secretMode = secretMode,
    })
    if lesson then
        session.config.hour, session.config.weather = 7, GameData.weathers[1]
    end
    if trail then player.koiSeen = true end
    if locationId == "river" then player.visitedRiver = true end
    if trail or secretMode or locationId == "river" then SaveNow() end
    if lesson and player.tutorialStep == 0 then player.tutorialStep = 1 end
    pointer, screen, rebuild = nil, "fishing", true
end

local function Cast()
    if not session:Cast() then return end
    local cfg = session.config
    if not session.lesson then
        cfg.hour, cfg.weather = Weather.BeijingHour(), Weather.GetCurrent(cfg.location.id)
    end
    for _, ef in ipairs(GameData.eventFish) do
        if ef.locationId == cfg.location.id and cfg.hour >= ef.startHour and cfg.hour < ef.endHour then
            cfg.eventFish = ef
            break
        end
    end
    player:ConsumeBait(cfg.bait.id)
    player.seenTutorial = true
    SaveNow()
    rebuild = true
end

local function Hook()
    if session:Hook() then
        Vibrate("medium") -- 鱼上钩那一下的短震动
        pointer = nil
        rebuild = true
    end
end

local function Down(e, node)
    if pointer or screen ~= "fishing" or e.isPrimary == false then return end
    local action = node.props.id == "rod-action"
    if session.phase == "idle" and action then session:Charge() end
    if session.phase == "biting" and action then Hook(); return end
    pointer = { id = e.pointerId, x = e.x, y = e.y, aim = session.aim, rod = session.rodX,
        node = node }
    if session.phase == "reeling" then
        session:Pull(true)
    end
end

local function Move(e, node)
    if not pointer or e.pointerId ~= pointer.id or node ~= pointer.node then return end
    local delta = (e.x - pointer.x) / math.max(100, UI.GetWidth() * 0.35)
    if session.phase == "reeling" then
        session:Pull(true, pointer.rod + delta)
    elseif session.phase == "biting" and pointer.y - e.y >= 30 then
        Hook()
    else
        session:Aim(pointer.aim - delta)
    end
end

local function Up(e, node)
    -- 快速上滑可能只收到起点和终点，抬手也要判定一次手势。
    if not pointer or pointer.id ~= e.pointerId or node ~= pointer.node then return end
    Move(e, node)
    if not pointer then return end
    pointer = nil
    if session.phase == "charging" then Cast() else session:Pull(false) end
end

local function Cancel(e)
    if e and (not pointer or pointer.id ~= e.pointerId) then return end
    pointer = nil
    session:CancelInput()
end

local function LeaveFishing()
    Cancel()
    session:Reset()
    GoLocations()
end

local function FinishFishing()
    pointer, catchPoster, newWeightRecord = nil, nil, false
    screen, rebuild = "result", true
    lastAchievements, lastGoals, firstReward = {}, {}, 0
    session.resultTime = 0
    if session.result ~= "caught" then return end
    if session.lesson and player.tutorialStep == 5 then player.tutorialStep = 6 end
    local fish = session.fish
    local previousWeight = player:GetMaxWeight(fish.id)
    newWeightRecord = previousWeight > 0 and session.weight > previousWeight
    if CatchHighlight[fish.rarity] and GameData.fishById[fish.id] and not player.catchPosters[fish.id] then
        catchPoster = {
            fishId = fish.id, mutation = session.mutation, locationId = session.config.location.id,
            weight = session.weight, value = session.caughtValue, hour = session.config.hour,
            poseAim = session.aim, weatherId = session.config.weather.id, wasKnown = player:HasCaught(fish.id),
        }
        player.catchPosters[fish.id] = catchPoster
    end
    if session.duel then player.koiWon = true end
    if GameData.fishById[fish.id] then player:RecordCaught(fish.id) end
    if fish.rarity == "legendary" or fish.rarity == "mythic" or fish.rarity == "secret" then
        player.caughtLegendary = true
    end
    player:RecordWeight(fish.id, session.weight)
    player:RecordMutation(fish.id, session.mutation)
    player:AddToInventory({
        fishId = fish.id, name = fish.name, rarity = fish.rarity,
        weight = session.weight, value = session.caughtValue, mutation = session.mutation,
    })
    player:RecordCatchValue({
        fishId = fish.id, name = fish.name, rarity = fish.rarity,
        weight = session.weight, value = session.caughtValue, mutation = session.mutation,
    })
    -- 每日目标 + 主线目标记录
    player:EnsureDaily()
    player.dailyCatch = player.dailyCatch + 1
    if fish.rarity ~= "common" and fish.rarity ~= "uncommon" then
        player.dailyRare = player.dailyRare + 1
    end
    player.caughtRarity[fish.rarity] = true
    local questDone = player:CheckMainQuest()
    if questDone then
        toast = "主线目标完成：" .. questDone.name .. " +" .. questDone.reward .. " 金币"
    end
    player:UpdateDaily()
    lastAchievements = player:CheckAchievements()
    lastGoals = player:CheckLakeGoals()
    for _,ach in ipairs(lastAchievements) do
        if ach.id=="first_catch" then firstReward = ach.reward end
    end
    local collectionRewards = player:CheckCollectionRewards()
    if #collectionRewards > 0 then
        local total = 0
        for _, loc in ipairs(collectionRewards) do total = total + loc.completeReward end
        toast = "图鉴集齐！+" .. total .. " 金币"
    end
    Vibrate("medium")
    if FishTier(session.fish) >= 3 then VibrateBig() end
    SaveNow()
end

local function BuyOrEquipRod(id) player:BuyOrEquipRod(id); lastAchievements = player:CheckAchievements(); SaveNow(); rebuild = true end
local function EnhanceRod(id)
    if player:EnhanceRod(id) then
        lastAchievements = player:CheckAchievements()
        SaveNow(); rebuild = true
    end
end
local function BuyOrEquipLine(id) player:BuyOrEquipLine(id); SaveNow(); rebuild = true end
local function BuyOrEquipHook(id) player:BuyOrEquipHook(id); SaveNow(); rebuild = true end
local function BuyOrEquipFloat(id) player:BuyOrEquipFloat(id); SaveNow(); rebuild = true end
local function BuyBait(id)
    player:BuyBait(id, 1); SaveNow(); rebuild = true
end
local function SelectBait(id)
    if player:SelectBait(id) then SaveNow(); rebuild = true end
end

local function TryUnlockLocation(id)
    if player:UnlockLocation(id) then
        lastAchievements = player:CheckAchievements()
        local questDone = player:CheckMainQuest()
        if questDone then toast = "主线目标完成：" .. questDone.name .. " +" .. questDone.reward .. " 金币" end
        SaveNow(); rebuild = true
    end
end

local function SellAll()
    local total = player:SellAll()
    if total > 0 then
        toast = "卖出 " .. total .. " 金币"
        player:EnsureDaily()
        player.dailyEarned = player.dailyEarned + total
        player:UpdateDaily()
        lastAchievements = player:CheckAchievements()
        SaveNow()
        rebuild = true
    end
end

local function PutInAquarium(index)
    if player:AddToAquarium(index) then
        SaveNow()
        Toast.Show("已放入水族箱", {type="success", duration=1.5, showClose=false})
    else
        Toast.Show("水族箱已满", {type="warning", duration=1.5, showClose=false})
    end
end

local function SellOne(index)
    local value = player:SellFish(index)
    if value > 0 then
        toast = "卖出 " .. value .. " 金币"
        player:EnsureDaily()
        player.dailyEarned = player.dailyEarned + value
        player:UpdateDaily()
        lastAchievements = player:CheckAchievements()
        SaveNow(); rebuild = true
    end
end

local function RemoveFish(index)
    if player:InventoryCount() >= INVENTORY_CAPACITY then
        Toast.Show("背包已满", {type="warning", duration=1.5, showClose=false})
        return
    end
    if player:RemoveFromAquarium(index) then
        selectedFish = math.min(index, player:AquariumCount())
        SaveNow(); rebuild = true
    end
end

local function ToggleVibration()
    player.vibration = not player.vibration
    SaveNow(); rebuild = true
end

-- ===== 界面 =====

local function Home()
    local camp = FishingSession.New({camp=true, location=GameData.locationById.lake,
        weather=Weather.GetCurrent("lake"), hour=Weather.BeijingHour(), goldTrail=player.koiSeen and not player.koiWon})
    local bg = AnglerView(camp)
    local function Shortcut(name,id,action)
        return Slot(CampButton(name,id,action,false))
    end
    local panel = {
        Label(Rod().name.."  ·  "..Bait().name.."      背包 "..player:InventoryCount().." / "..INVENTORY_CAPACITY,
            13,ivory,{textAlign="center"}),
        CampButton(NewAngler() and "初到晨曦湖" or "继续钓鱼","continue",function()
            BeginFishing(NewAngler() and "lake" or player.selectedLocation)
        end,true),
        Row({Shortcut("地图","go-fish",GoLocations),Shortcut("图鉴","go-collection",GoCollection),
             Shortcut("背包","go-inventory",GoInventory)},6),
        Row({Shortcut("商店","go-shop",GoShop),Shortcut("水族箱","go-aquarium",GoAquarium),
             Shortcut("目标","go-goals",GoGoals)},6),
        Row({Shortcut("记录","go-records",GoRecords),Shortcut("成就","go-achievements",GoAchievements),
             Shortcut("设置","go-settings",GoSettings)},6),
    }
    if toast then table.insert(panel,1,Label(toast,12,gold,{textAlign="center"})) end
    local line = NewAngler() and "湖面上，第一群鱼正游向岸边" or
        (player.koiWon and "黄金锦鲤挑战已完成" or "湖中出现金色鱼影 · 可前往追踪")
    return UI.Panel {id="camp",width="100%",height="100%",children={bg,
        UI.SafeAreaView {width="100%",height="100%",padding=16,nativeMenuInset=true,
            justifyContent="space-between",alignItems="center",children={
                UI.Panel {width="100%",maxWidth=440,backgroundColor=navy,padding=14,borderRadius=18,gap=4,children={
                    Label("晨曦湖营地    ·    "..player.coins.." 金币",19,gold,{fontWeight="bold",whiteSpace="nowrap"}),
                    Label(camp.config.weather.name.."   /   图鉴 "..player:CaughtCount().." 种   /   "..(player.visitedRiver and "已探索河流" or "河流待探索"),12,ivory),
                    Label(line,13,gold),
                }},
                UI.Panel {width="100%",maxWidth=440,gap=7,padding=13,backgroundColor=navy,borderRadius=18,children=panel},
            }},
    }}
end

local function Locations()
    local children = { ScreenHeader("选择钓点") }
    -- 渔网道具：看广告获得，撒网一次捕捞多条鱼
    do
        local netLoc = GameData.locationById[player.selectedLocation]
        local netChildren = {
            Row({
                Label("渔网道具", 14, C.ink, { fontWeight = "bold" }),
                Label("撒网点 · " .. (netLoc and netLoc.name or ""), 11, C.sub, { whiteSpace = "nowrap" }),
            }, 8, { justifyContent = "space-between" }),
            Label("看广告获得 · 撒网一次捕捞多条鱼", 10.5, C.sub, {}),
        }
        for _, net in ipairs(GameData.nets) do
            local cnt = player:NetCount(net.id)
            local canWatch, reason = player:CanWatchAd(net.id)
            local subText = net.catchCount .. " 条" .. (net.rareBonus > 0 and " · 稀有↑" or "")
            if net.dailyLimit > 0 then
                local watched = player.netWatchCount[net.id] or 0
                subText = subText .. " · 今日剩 " .. math.max(0, net.dailyLimit - watched) .. "/" .. net.dailyLimit
            else
                subText = subText .. " · 不限次"
            end
            netChildren[#netChildren+1] = Row({
                Label(net.name, 13, C.ink, { fontWeight = "bold", whiteSpace = "nowrap", width = 76 }),
                Label(subText, 10, C.sub, { whiteSpace = "nowrap", flexGrow = 1 }),
                Label("x" .. cnt, 11, C.accent, { whiteSpace = "nowrap" }),
            }, 6)
            netChildren[#netChildren+1] = Row({
                Slot(Button("看广告", "watch-net-" .. net.id, function() WatchAdForNet(net.id) end, canWatch)),
                Slot(Button("撒网", "use-net-" .. net.id, function() UseNetAt(player.selectedLocation, net.id) end, cnt > 0)),
            }, 8)
            if not canWatch then
                netChildren[#netChildren+1] = Label(reason, 10, danger, { textAlign = "center" })
            end
        end
        children[#children+1] = UI.Panel { width = "100%", padding = 12, gap = 6,
            backgroundColor = C.paper2, borderWidth = 1, borderColor = C.line, borderRadius = 3,
            children = netChildren }
    end
    if not NewAngler() and not player.koiWon then
        children[#children+1] = Button("晨曦湖 · 追踪金影","track-koi",function() BeginFishing("lake") end)
    end
    for _, loc in ipairs(GameData.locations) do
        local unlocked = player:IsLocationUnlocked(loc.id)
        local selected = player.selectedLocation == loc.id and unlocked
        local weather = Weather.GetCurrent(loc.id)
        local card = {
            Row({ Label(loc.id=="lake" and "晨曦湖" or loc.id=="river" and "翡翠河流" or loc.name, 15, C.ink, { fontWeight = "bold", whiteSpace = "nowrap" }),
                selected and Label("当前", 10, C.accent, { whiteSpace = "nowrap" }) or Label(weather.name, 10, C.sub, { whiteSpace = "nowrap" }) }, 8),
            Label(loc.desc, 10.5, C.sub, {}),
        }
        if unlocked then
            local secret = player:IsSecretMode(loc.id)
            if loc.id~="lake" or not NewAngler() then
                card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                    children = { Button(secret and ("绝密模式 ON · " .. loc.secretCost .. " 金币/次") or "绝密模式 OFF",
                        "secret-" .. loc.id, function()
                            if not player:ToggleSecretMode(loc.id) then InsufficientCoins(); return end
                            local now = player:IsSecretMode(loc.id)
                            toast = now
                                and ("已开启绝密模式：" .. loc.name .. " · " .. loc.secretCost .. " 金币/次，稀有鱼概率大幅提升")
                                or ("已关闭绝密模式：" .. loc.name)
                            SaveNow(); rebuild = true
                        end, not secret) } }
            end
            card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                children = { Button("进入钓鱼", "go-" .. loc.id, function() BeginFishing(loc.id,true) end) } }
        else
            card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                children = { Button("解锁 · " .. loc.unlockCost .. " 金币", "unlock-" .. loc.id, function() TryUnlockLocation(loc.id) end, true) } }
        end
        children[#children + 1] = UI.Panel { width = "100%", padding = 14, gap = 6,
            backgroundColor = C.paper2, borderWidth = 1, borderColor = C.line, borderRadius = 3, children = card }
    end
    if toast then
        children[#children + 1] = Label(toast, 10.5, C.accent, { textAlign = "center", marginTop = 2 })
    end
    return UI.Panel { width = "100%", gap = 10, children = children }
end

local SHOP_TABS = {
    { key = "rod", label = "钓竿" }, { key = "line", label = "鱼线" }, { key = "hook", label = "鱼钩" },
    { key = "float", label = "浮标" }, { key = "bait", label = "鱼饵" },
}

local function ShopTab(label, tab)
    local active = shopTab == tab
    return UI.Button {
        text = label, height = 38, flexGrow = 1, flexShrink = 0,
        fontSize = 11, fontWeight = "bold", borderWidth = 1, borderColor = C.line, borderRadius = 3,
        backgroundColor = active and C.ink or C.paper2, textColor = active and C.paper or C.sub,
        onClick = function() fishingAudio:Click(); shopTab = tab; rebuild = true end,
    }
end

local function Shop()
    local children = {
        ScreenHeader("商店"),
        Label("金币 " .. player.coins, 14, C.accent, { textAlign = "center", fontWeight = "bold" }),
        Row({ ShopTab("钓竿", "rod"), ShopTab("鱼线", "line"), ShopTab("鱼钩", "hook") }, 6),
        Row({ ShopTab("浮标", "float"), ShopTab("鱼饵", "bait") }, 6),
    }
    if shopTab == "rod" then
        for _, def in ipairs(GameData.rods) do
            local owned = player:OwnsRod(def.id)
            local equipped = player.equippedRod == def.id
            local enhance = player:GetRodEnhance(def.id)
            local status = equipped and "使用中" or (owned and "已拥有" or (def.cost .. " 金币"))
            local card = {
                Row({ Label(def.name, 14, C.ink, { fontWeight = "bold" }),
                    Label(status, 10, equipped and C.accent or C.sub, { whiteSpace = "nowrap" }) }, 8),
                Label(def.desc, 10.5, C.sub, {}),
                Label("绿区 +" .. math.floor(def.zoneBonus * 100) .. "% · 鱼线 " .. def.tensionMax .. " · 运气 +" .. def.luck, 10, C.sub, {}),
            }
            if owned then
                card[#card + 1] = Label("强化 +" .. enhance .. " / " .. GameData.maxEnhance, 11, enhance > 0 and C.accent or C.sub, {})
                if not equipped then
                    card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                        children = { Button("装 备", "rod-" .. def.id, function() BuyOrEquipRod(def.id) end, true) } }
                end
                if enhance < GameData.maxEnhance then
                    card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                        children = { Button("强 化 · " .. player:EnhanceCost(def.id) .. " 金币" .. (player.rodCredit>0 and " · 已抵扣" or ""), "enhance-" .. def.id, function() EnhanceRod(def.id) end, true) } }
                else
                    card[#card + 1] = Label("已满级", 10, C.green, { textAlign = "center" })
                end
            else
                card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                    children = { Button("购 买", "rod-" .. def.id, function() BuyOrEquipRod(def.id) end) } }
            end
            children[#children + 1] = UI.Panel { width = "100%", padding = 12, gap = 5,
                backgroundColor = equipped and C.paper2 or C.paper, borderWidth = 1,
                borderColor = equipped and C.accent or C.line, borderRadius = 3, children = card }
        end
    elseif shopTab == "line" then
        for _, def in ipairs(GameData.lines) do
            children[#children + 1] = EquipCard(def, player:OwnsLine(def.id), player.equippedLine == def.id,
                "鱼线张力 +" .. def.tensionBonus, function() BuyOrEquipLine(def.id) end)
        end
    elseif shopTab == "hook" then
        for _, def in ipairs(GameData.hooks) do
            children[#children + 1] = EquipCard(def, player:OwnsHook(def.id), player.equippedHook == def.id,
                "运气 +" .. def.luck, function() BuyOrEquipHook(def.id) end)
        end
    elseif shopTab == "float" then
        for _, def in ipairs(GameData.floats) do
            children[#children + 1] = EquipCard(def, player:OwnsFloat(def.id), player.equippedFloat == def.id,
                "咬钩窗口 +" .. def.biteBonus .. " 秒", function() BuyOrEquipFloat(def.id) end)
        end
    else
        for _, def in ipairs(GameData.baits) do
            local amount = player:BaitAmount(def.id)
            local equipped = player.equippedBait == def.id
            local amountText = def.id == "worm" and "不限量" or ("剩余 " .. amount)
            local status = equipped and "使用中" or amountText
            local card = {
                Row({ Label(def.name, 14, C.ink, { fontWeight = "bold" }),
                    Label(status, 10, equipped and C.accent or C.sub, { whiteSpace = "nowrap" }) }, 8),
                Label(def.desc, 10.5, C.sub, {}),
                Label("运气 +" .. def.luck .. " · 等待 -" .. math.floor(def.waitReduce * 100) .. "% · 每钓一次消耗 1 个", 10, C.sub, {}),
            }
            if not equipped then
                local label = (amount > 0) and "装 备" or "购 买 " .. def.cost .. " 金币"
                card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                    children = { Button(label, "bait-" .. def.id,
                        function() if amount > 0 then SelectBait(def.id) else BuyBait(def.id) end end, amount > 0) } }
            end
            -- 付费鱼饵可看广告获得
            if def.adReward and def.adReward > 0 then
                local canWatch, reason = player:CanWatchBaitAd(def.id)
                local watchText = "看广告得 " .. def.adReward .. " 个"
                if def.adDailyLimit > 0 then
                    local watched = player.baitAdCount[def.id] or 0
                    watchText = watchText .. " · 今日剩 " .. math.max(0, def.adDailyLimit - watched) .. "/" .. def.adDailyLimit
                end
                card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                    children = { Button(watchText, "bait-ad-" .. def.id, function() WatchAdForBait(def.id) end, canWatch) } }
                if not canWatch then
                    card[#card + 1] = Label(reason, 10, danger, { textAlign = "center" })
                end
            end
            children[#children + 1] = UI.Panel { width = "100%", padding = 12, gap = 5,
                backgroundColor = equipped and C.paper2 or C.paper, borderWidth = 1,
                borderColor = equipped and C.accent or C.line, borderRadius = 3, children = card }
        end
    end
    return UI.Panel { width = "100%", gap = 10, children = children }
end

local function Collection()
    local children = {
        ScreenHeader("图鉴"),
        Label(player.koiWon and "黄金锦鲤 · 挑战成功" or player.koiSeen and
            "神话线索 · 晨曦湖的金色鱼影。左右滑动对准，金圈变绿时松手。" or "湖畔传闻 · 一条金色锦鲤藏在晨曦湖",12,C.green),
        Label("已发现 " .. player:CaughtCount() .. " / " .. player:TotalFish() .. " 种 · 灰色剪影是还没钓到的鱼", 10.5, C.sub, { textAlign = "center" }),
    }
    for _, loc in ipairs(GameData.locations) do
        local caught = player:LocationCaughtCount(loc.id)
        local total = #loc.fish
        local complete = player:IsCollectionComplete(loc.id)
        local claimed = player:HasClaimedCollectionReward(loc.id)
        local titleRow = {
            Label(loc.name, 13, C.ink, { fontWeight = "bold", whiteSpace = "nowrap" }),
            Label(caught .. "/" .. total, 11, complete and C.green or C.sub, { whiteSpace = "nowrap" }),
        }
        if claimed then
            titleRow[#titleRow + 1] = Label("已领奖", 10, C.green, { whiteSpace = "nowrap" })
        elseif complete then
            titleRow[#titleRow + 1] = Label("集齐 +" .. loc.completeReward, 10, C.accent, { whiteSpace = "nowrap" })
        end
        children[#children + 1] = Row(titleRow, 8)
        -- 每行 2 张卡片
        for i = 1, #loc.fish, 2 do
            local rowCards = {}
            for j = i, math.min(i + 1, #loc.fish) do
                local entry = loc.fish[j]
                local fish = GameData.fishById[entry.id]
                local has = player:HasCaught(fish.id)
                local cardChildren
                if has then
                    local maxW = player:GetMaxWeight(fish.id)
                    local mutation = player:GetBestMutation(fish.id)
                    local mutName = (mutation ~= "normal" and GameData.mutationById[mutation]) and GameData.mutationById[mutation].name or nil
                    cardChildren = {
                        FishThumb { id = "thumb-"..fish.id, fishId = fish.id, mutation = mutation, width = "100%", height = 88, flexShrink = 0 },
                        Label(fish.name, 12, C.ink, { fontWeight = "bold", textAlign = "center", whiteSpace = "nowrap" }),
                        Label(GameData.rarityLabel[fish.rarity], 9.5, RARITY_COLOR[fish.rarity], { textAlign = "center", whiteSpace = "nowrap" }),
                        Label("最大 " .. maxW .. " 斤 · " .. fish.value .. " 金币", 9, C.sub, { textAlign = "center", whiteSpace = "nowrap" }),
                    }
                    if mutName then
                        cardChildren[#cardChildren + 1] = Label(mutName, 9, MUTATION_COLOR[mutation], { textAlign = "center", whiteSpace = "nowrap" })
                    end
                    if player.catchPosters[fish.id] then
                        cardChildren[#cardChildren + 1] = Button("渔获海报", "poster-" .. fish.id, function()
                            catchPoster, screen, rebuild = player.catchPosters[fish.id], "catch-poster", true
                        end, true)
                    end
                else
                    cardChildren = {
                        FishThumb { id = "thumb-"..fish.id, fishId = fish.id, locked = true, width = "100%", height = 88, flexShrink = 0 },
                        Label("未发现", 12, C.sub, { fontWeight = "bold", textAlign = "center", whiteSpace = "nowrap" }),
                        Label(GameData.rarityLabel[fish.rarity], 9.5, RARITY_COLOR[fish.rarity], { textAlign = "center", whiteSpace = "nowrap" }),
                    }
                end
                rowCards[#rowCards + 1] = UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, padding = 8, gap = 3,
                    backgroundColor = has and C.paper2 or C.paper, borderWidth = 1, borderColor = C.line, borderRadius = 4,
                    children = cardChildren }
            end
            if #rowCards == 1 then
                rowCards[2] = UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0 }
            end
            children[#children + 1] = Row(rowCards, 8, { alignItems = "stretch" })
        end
    end
    return UI.Panel { width = "100%", gap = 6, children = children }
end

local function Inventory()
    local children = {
        ScreenHeader("背包"),
        Label("容量 " .. player:InventoryCount() .. " / " .. INVENTORY_CAPACITY .. " · 总价值 " .. player:InventoryValue() .. " 金币", 11, C.sub, { textAlign = "center" }),
    }
    for i, entry in ipairs(player.inventory) do
        local info = Row({
            Label(entry.name, 12, C.ink, { whiteSpace = "nowrap" }),
            Label(GameData.rarityLabel[entry.rarity] or "", 10, RARITY_COLOR[entry.rarity] or C.sub, { whiteSpace = "nowrap" }),
            Label(entry.weight .. " 斤", 10, C.sub, { whiteSpace = "nowrap" }),
            Label(entry.value .. " 金币", 10, C.accent, { whiteSpace = "nowrap" }),
        }, 8)
        local buttons = Row({
            Slot(Button("放入水族箱", "show-" .. i, function() PutInAquarium(i) end, true)),
            Slot(Button("卖出", "sell-" .. i, function() SellOne(i) end, true)),
        }, 8)
        children[#children + 1] = UI.Panel { width = "100%", padding = 12, gap = 8,
            backgroundColor = C.paper2, borderWidth = 1, borderColor = C.line, borderRadius = 3,
            children = { info, buttons } }
    end
    if player:InventoryCount() == 0 then
        children[#children + 1] = Label("背包还是空的，去钓鱼吧", 11, C.sub, { textAlign = "center", marginTop = 8 })
    end
    if player:InventoryCount() > 0 then
        children[#children + 1] = UI.Panel { width = "100%", marginTop = 6,
            children = { Button("全 部 卖 出", "sell-all", SellAll) } }
    end
    return UI.Panel { width = "100%", gap = 8, children = children }
end

local function AquariumScreen()
    local count = player:AquariumCount()
    local function selectFish(index)
        selectedFish, rebuild = index, true
    end
    local entry = player.aquarium[selectedFish]
    local controls = {}
    if entry then
        local mutation = GameData.mutationById[entry.mutation]
        local name = (mutation and mutation.name.." · " or "")..entry.name
        controls[1] = Row({
            Label(name,18,ivory,{fontWeight="bold",flexGrow=1,flexShrink=1}),
            Label(entry.weight.." 斤",14,gold,{whiteSpace="nowrap"}),
        },8,{width="100%"})
        local actions = {}
        if count>1 then
            actions[1] = Slot(CampButton("下一条","tank-next",function() selectFish(selectedFish%count+1) end))
        end
        actions[#actions+1] = Slot(CampButton("放回背包","tank-remove",function() RemoveFish(selectedFish) end,true))
        controls[2] = Row(actions,8,{width="100%"})
    else
        controls[1] = Label("从背包挑一条鱼放进来吧",14,ivory,{textAlign="center"})
    end
    return UI.Panel {width="100%",height="100%",backgroundColor={7,36,52,255},children={
        UI.SafeAreaView {width="100%",height="100%",nativeMenuInset=true,children={
            Row({
                UI.Panel {width=76,children={CampButton("营地","back-home",GoHome)}},
                Label("水族箱  "..count.." / "..PlayerState.AQUARIUM_CAPACITY,16,ivory,
                    {flexGrow=1,textAlign="center",fontWeight="bold"}),
                UI.Panel {width=76,children={CampButton("背包","tank-bag",GoInventory)}},
            },6,{width="100%",padding=12}),
            Aquarium(player.aquarium,selectedFish,tankClock,selectFish),
            UI.Panel {width="100%",padding=16,gap=10,children=controls},
        }},
    }}
end

local function Achievements()
    local children = {
        ScreenHeader("营地目标"),
        Label("收集 3 种鱼  ·  "..(player.goalRewards.species and "面包饵已领取" or math.min(3,player:CaughtCount()).."/3  ·  面包饵 ×2"),12,C.green),
        Label("钓到 5 斤大鱼  ·  "..(player.goalRewards.weight and "已获得强化券" or "强化抵扣 50 金币"),12,C.green),
        Label("探索翡翠河流  ·  "..(player.visitedRiver and "已抵达" or "解锁新鱼群"),12,C.green),
        Label("成就", 18, C.ink, { fontWeight = "bold", textAlign = "center" }),
        Label("已达成 " .. player:AchievementCount() .. " / " .. #GameData.achievements, 11, C.sub, { textAlign = "center" }),
    }
    for _, ach in ipairs(GameData.achievements) do
        local unlocked = player:HasAchievement(ach.id)
        children[#children + 1] = Row({
            Label(unlocked and "✔" or "○", 12, unlocked and C.green or C.sub, { whiteSpace = "nowrap" }),
            Label(ach.name, 12, unlocked and C.ink or C.sub, { whiteSpace = "nowrap" }),
            Label(ach.desc, 10.5, unlocked and C.sub or C.sub, { whiteSpace = "nowrap" }),
            Label("+" .. ach.reward, 10, unlocked and C.accent or C.sub, { whiteSpace = "nowrap" }),
        }, 8)
    end
    return UI.Panel { width = "100%", gap = 6, children = children }
end

local function RecordsScreen()
    local children = {
        ScreenHeader("我的记录"),
        Label("本机历史最佳成绩", 11, C.sub, { textAlign = "center" }),
    }
    local bestMutationName = "无"
    local bestRank = 0
    for _, mutationId in pairs(player.bestMutation) do
        local rank = GameData.mutationRank[mutationId] or 0
        if rank > bestRank and GameData.mutationById[mutationId] then
            bestRank = rank
            bestMutationName = GameData.mutationById[mutationId].name
        end
    end
    local records = {
        { "最大鱼", player.maxWeightEver .. " 斤" },
        { "图鉴完成", player:CaughtCount() .. " / " .. player:TotalFish() .. " 种" },
        { "累计金币", player.totalEarned .. " 金币" },
        { "成就达成", player:AchievementCount() .. " / " .. #GameData.achievements },
        { "最高变异", bestMutationName },
    }
    for _, record in ipairs(records) do
        children[#children + 1] = UI.Panel { width = "100%", padding = 14, gap = 4,
            backgroundColor = C.paper2, borderWidth = 1, borderColor = C.line, borderRadius = 3,
            children = { Label(record[1], 11, C.sub, {}), Label(record[2], 16, C.ink, { fontWeight = "bold" }) } }
    end
    return UI.Panel { width = "100%", gap = 8, children = children }
end

local function ApplyVolume()
    fishingAudio:SetVolume(player.volume, player.muted)
    SaveNow()
    rebuild = true
end

local function AdjustVolume(step)
    player:SetVolume(player.volume + step)
    ApplyVolume()
end

local function ToggleMute()
    if player.volume == 0 then player:SetVolume(10)
    else player.muted = not player.muted end
    ApplyVolume()
end

local function Settings()
    local silent = player.muted or player.volume == 0
    local level = silent and 0 or player.volume
    return UI.Panel { width = "100%", minHeight = 388, gap = 12, children = {
        ScreenHeader("设置"),
        Row({ Label("游戏总音量", 14, C.ink, {whiteSpace="nowrap"}),
            Label(level .. "%", 15, C.ink, {id="volume-value",whiteSpace="nowrap",fontWeight="bold"}) }, 8,
            {justifyContent="space-between"}),
        Row({
            UI.Panel {width=76, children={Button("减 10","volume-down",function() AdjustVolume(-10) end,true)}},
            UI.Panel {height=10,flexGrow=1,flexBasis=0,borderRadius=5,backgroundColor=C.line,children={
                UI.Panel {width=level.."%",height=10,borderRadius=5,backgroundColor=C.green},
            }},
            UI.Panel {width=76, children={Button("加 10","volume-up",function() AdjustVolume(10) end,true)}},
        }, 12),
        Button(silent and "恢复声音" or "一键静音","toggle-mute",ToggleMute,true),
        Row({ Label("咬钩与捕获震动", 13, C.ink, { whiteSpace = "nowrap" }),
            Label(player.vibration and "开" or "关", 13, player.vibration and C.green or C.sub, { whiteSpace = "nowrap" }) }, 10,
            { justifyContent = "space-between" }),
        UI.Panel { width = "100%", children = { Button(player.vibration and "关 闭 震 动" or "开 启 震 动", "toggle-vibration", ToggleVibration, true) } },
        Label("存档会在钓鱼、买卖、解锁后自动保存", 10, C.sub, { textAlign = "center" }),
    } }
end

local function Goals()
    player:EnsureDaily()
    player:UpdateDaily()
    local children = { ScreenHeader("目标") }
    -- 主线目标
    local quest = player:CurrentMainQuest()
    children[#children + 1] = Label("主线目标", 13, C.ink, { fontWeight = "bold", marginTop = 6 })
    if quest then
        children[#children + 1] = Label(quest.name, 14, C.accent, { fontWeight = "bold" })
        children[#children + 1] = Label(quest.desc .. "  ·  奖励 " .. quest.reward .. " 金币", 11, C.sub, {})
    else
        children[#children + 1] = Label("主线目标全部完成！", 13, C.green, { fontWeight = "bold" })
    end
    -- 每日目标
    children[#children + 1] = Label("每日目标", 13, C.ink, { fontWeight = "bold", marginTop = 8 })
    for i, g in ipairs(player.dailyGoals) do
        local prog = 0
        if g.type == "catch" then prog = player.dailyCatch
        elseif g.type == "rare" then prog = player.dailyRare
        elseif g.type == "earn" then prog = player.dailyEarned end
        local rowChildren = { Label(g.name .. "  " .. math.min(prog, g.target) .. "/" .. g.target, 11, g.done and C.green or C.sub, { whiteSpace = "nowrap" }) }
        if g.claimed then
            rowChildren[1] = Label(g.name .. "  ✓已领取", 11, C.green, { whiteSpace = "nowrap" })
        elseif g.done then
            rowChildren[1] = Label(g.name .. "  ✓可领取 +" .. g.reward, 11, C.green, { whiteSpace = "nowrap" })
            rowChildren[#rowChildren + 1] = UI.Panel { width = 80, flexShrink = 0, children = {
                Button("领取", "claim-daily-" .. i, function() player:ClaimDailyGoal(i) SaveNow(); rebuild = true end, true) } }
        end
        children[#children + 1] = Row(rowChildren, 8, { justifyContent = "space-between" })
    end
    children[#children + 1] = Label("每天 0 点刷新", 10, C.sub, { textAlign = "center", marginTop = 4 })
    return UI.Panel { width = "100%", gap = 6, children = children }
end

-- 分步骤新手教程：每一步的标题和说明，做完动作自动推进
local TUTORIAL = {
    { title = "瞄准鱼群", desc = "左右滑动屏幕，把准星对准水面上的鱼群" },
    { title = "蓄力抛竿", desc = "长按下方按钮蓄力，松手把鱼饵抛出去" },
    { title = "等待咬钩", desc = "盯住浮漂，下沉的瞬间向上滑提竿" },
    { title = "收线遛鱼", desc = "按住收线把鱼拉近，拉力过大就松手放线" },
    { title = "抓鱼上岸", desc = "看鱼头顶的体力条，耗尽后鱼就上钩！" },
}

local function Hint()
    local phase = session.phase
    if session.lesson then
        if phase=="idle" then return "长按下方按钮，松手抛出鱼饵", "长按蓄力" end
        if phase=="waiting" and session.missedBite then return "刚才慢了一点，浮漂下沉就点提竿", "等待咬钩" end
        if phase=="reeling" and not session.straining then
            if session.stamina < 1 then return "快到岸了，稳住拉力！", "继续收线" end
            return "按住收线，拉力变红就松手", "按住收线"
        end
    elseif session.trail and (phase=="idle" or phase=="charging") then
        local x,y,_,radius = session:KoiTarget()
        if session:OnKoi() then return "已对准金影！现在松手", "松手挑战" end
        if phase=="charging" and session.power>y+radius then return "已越过金圈，本竿可正常钓鱼", "松手抛出" end
        if math.abs(x-session.aim)>.14 then
            return (x>session.aim and "向左滑动" or "向右滑动").."，把金影移到白圈上方", "长按蓄力"
        end
        return "长按蓄力，金圈变绿时松手", "瞄准金影"
    end
    if session.duel then
        if phase=="casting" then return "金影锁定！准备提竿", "抛竿中" end
        if phase=="waiting" then return "浮漂下沉后迅速提竿", "等待锦鲤" end
        if phase=="reeling" then
            if session:SurgeSoon() then return "冲刺预警  "..(session.burstCount+1).."/3  ·  现在松手！","松开放线" end
            if session.surge>0 then return "锦鲤冲刺中，等它停下", "保持松手" end
        end
    end
    if phase == "idle" then return "左右滑动瞄准鱼群  ·  长按下方抛竿", "长按蓄力" end
    if phase == "charging" then
        return "松手抛出  ·  预计 " .. math.floor(5 + 25 * session.power + .5) .. " 米",
            math.floor(session.power * 100) .. "%  松手抛竿"
    end
    if phase == "casting" then return "抛竿中", session.distance .. " 米" end
    if phase == "waiting" then return "浮漂下沉时向上滑动提竿", "等待咬钩" end
    if phase == "biting" then return "有鱼咬钩！上滑或点按提竿", "立即提竿" end
    if session.straining then return "拉力过大！松开放线", "松手放线" end
    if session.tension < .1 then return "线快松了！按住收线", "按住收线" end
    local diff = session.fishX - session.rodX
    local dir = math.abs(diff) <= session:TrackingRange() and "已对准" or (diff < 0 and "向左拖" or "向右拖")
    if session.duel then
        local cue = session.burstCount==3 and "冲刺结束" or "冲刺 "..session.burstCount.."/3"
        return cue.."  ·  "..dir.."，对准后收线", "按住跟鱼"
    end
    return dir .. "  ·  按住收线，松开放线", session.holding and "收线中" or "按住收线"
end

local function Touch(props)
    props.onPointerDown, props.onPointerMove = Down, Move
    props.onPointerUp, props.onPointerCancel = Up, Cancel
    return UI.Panel(props)
end

-- 用按钮本身的布局定位手势示意，避免屏幕比例改变时偏离触点。
local Coach = UI.Widget:Extend("LakeCoach")
function Coach:Render(vg)
    local l=self:GetAbsoluteLayout()
    local t=session.lakeTime
    if session.phase~="idle" or t>9 then return end
    local f=(math.sin(t*4)+1)/2
    local x,y=l.x+l.w*.5,l.y+l.h*.37+4*f
    local function disc(u,v,r,a)
        nvgBeginPath(vg)
        nvgEllipse(vg,u,v,r,r)
        nvgFillColor(vg,nvgRGBA(255,255,234,a))
        nvgFill(vg)
    end
    disc(x,y,8+9*f,math.floor(165*(1-f)))
    disc(x,y,6,255)
    nvgBeginPath(vg)
    nvgMoveTo(vg,x,y)
    nvgLineTo(vg,x,y+13)
    nvgLineTo(vg,x-6,y+10)
    nvgLineTo(vg,x+1,y+20)
    nvgLineTo(vg,x+12,y+20)
    nvgLineTo(vg,x+13,y+8)
    nvgLineTo(vg,x+4,y+6)
    nvgLineTo(vg,x+4,y)
    nvgClosePath(vg)
    nvgFillColor(vg,nvgRGBA(23,56,64,240))
    nvgFill(vg)
end

local function FishingOverlay()
    local cfg = session.config
    local idle = session.phase == "idle" or session.phase == "charging"
    local hint, action = Hint()
    local bottom = {}
    if session.phase == "reeling" then
        bottom[#bottom+1] = Meter("tension-bar","拉力",gold)
    elseif idle then
        bottom[#bottom+1] = Meter("power-bar","蓄力",gold)
    end
    bottom[#bottom+1] = Label(hint,14,ivory,{id="fishing-text",textAlign="center",pointerEvents="none"})
    bottom[#bottom+1] = Touch {
        id="rod-action", width="100%",height=58,alignItems="center",justifyContent="center",
        backgroundColor=gold,borderRadius=18,children={
            Label(action,19,navy,{id="action-text",width="100%",textAlign="center",fontWeight="bold",pointerEvents="none"}),
            session.lesson and Coach {position="absolute",right=20,width=40,height=54,pointerEvents="none"} or nil,
        },
    }
    local top = {
        UI.Panel {width=78,children={Button("返回","back-locations",LeaveFishing,true)}},
        Label((session.duel and "黄金锦鲤" or cfg.location.name) .. "  ·  " .. cfg.weather.name,14,ivory,{flexGrow=1,flexBasis=0,textAlign="center",whiteSpace="nowrap",pointerEvents="none"}),
    }
    if session.lesson and idle then
        top[2]=Label("第一天 · 晨曦湖",15,gold,{fontWeight="bold",textAlign="center",flexGrow=1})
    end
    if idle then
        top[#top+1] = UI.Panel {width=session.lesson and 78 or 120,children={
            Button(session.lesson and "换饵" or "换饵 · " .. cfg.bait.name, "change-bait", function()
                if pointer then return end
                screen, rebuild = "bait", true
            end, true),
        }}
    else
        top[#top+1] = Label(cfg.bait.name .. "  " .. session.distance .. " 米",12,gold,{width=120,textAlign="center",pointerEvents="none"})
    end
    local upper = {Row(top,6,{width="100%",justifyContent="space-between",pointerEvents="box-none"})}
    if session.lesson and idle then
        upper[2] = Label("听说，晨光下有一条金色锦鲤……",13,ivory,{id="lake-legend",textAlign="center"})
    elseif session.trail and idle then
        upper[2] = Label("神话线索  ·  金影出没，投进金圈挑战",13,gold,{textAlign="center"})
    end
    local quickTapPanel
    if session.quickTap then
        quickTapPanel = UI.Panel { width = 180, justifyContent = "center", alignItems = "center", padding = 10,
            backgroundColor = safe, borderRadius = 20, borderWidth = 2, borderColor = gold,
            onPointerDown = function()
                if session:QuickTap() then Vibrate("medium") end
                rebuild = true
            end,
            children = { Label("快速点击！ " .. session.quickTap.hits .. "/" .. session.quickTap.required, 16, navy,
                { textAlign = "center", fontWeight = "bold", pointerEvents = "none" }) } }
    end
    local overlayChildren = {
        UI.Panel {width="100%",maxWidth=500,padding=8,gap=5,backgroundColor=navy,
            borderRadius=15,pointerEvents="box-none",children=upper},
    }
    if quickTapPanel then
        overlayChildren[#overlayChildren+1] = UI.Panel {position="absolute",top="40%",left=0,right=0,alignItems="center",
            pointerEvents="box-none",children={quickTapPanel}}
    end
    -- 体力条放在鱼上方，直观看到体力耗尽鱼就上钩
    if session.phase == "reeling" then
        overlayChildren[#overlayChildren+1] = UI.Panel {position="absolute",top="34%",left=0,right=0,alignItems="center",
            pointerEvents="box-none",children={
                UI.Panel {width=200,paddingHorizontal=10,paddingVertical=6,backgroundColor=navy,borderRadius=10,
                    children={ Meter("fish-energy","体力",{103,229,187,255}) }}}}
    end
    -- 分步骤教程提示卡
    if session.lesson and player.tutorialStep >= 1 and player.tutorialStep <= 5 then
        local t = TUTORIAL[player.tutorialStep]
        overlayChildren[#overlayChildren+1] = UI.Panel {position="absolute",bottom="34%",left=0,right=0,alignItems="center",
            pointerEvents="box-none",children={
                UI.Panel {maxWidth=320,padding=14,gap=6,backgroundColor=navy,borderRadius=16,borderWidth=1,borderColor=gold,
                    children={
                        Label("第 " .. player.tutorialStep .. "/5 步 · " .. t.title, 15, gold, {id="tutorial-title",textAlign="center",fontWeight="bold",whiteSpace="nowrap"}),
                        Label(t.desc, 13, ivory, {id="tutorial-desc",textAlign="center",lineHeight=1.5}),
                    }}}}
    end
    -- 价值排行榜：右上角按钮 + Top 10 浮层
    overlayChildren[#overlayChildren+1] = UI.Panel {position="absolute",top=62,right=10,width=48,height=48,
        justifyContent="center",alignItems="center",backgroundColor=navy,borderRadius=24,borderWidth=1,borderColor=gold,
        onPointerDown=function() showRank = not showRank; rebuild = true end,
        children={Label("榜",14,gold,{textAlign="center",fontWeight="bold",pointerEvents="none"})}}
    if showRank then
        local rankChildren = { Label("价值榜 · Top 10", 13, gold, {textAlign="center",fontWeight="bold",whiteSpace="nowrap"}) }
        local topCatch = player:GetTopCatch()
        if #topCatch == 0 then
            rankChildren[#rankChildren+1] = Label("还没钓到鱼", 11, ivory, {textAlign="center"})
        else
            for i, entry in ipairs(topCatch) do
                local col = i == 1 and gold or (i <= 3 and {255,205,130,255} or ivory)
                rankChildren[#rankChildren+1] = Label(i .. ". " .. entry.name .. "  " .. entry.value .. " 金币", 11, col, {whiteSpace="nowrap"})
            end
        end
        overlayChildren[#overlayChildren+1] = UI.Panel {position="absolute",top=116,right=8,width=190,padding=10,gap=3,
            backgroundColor=navy,borderRadius=12,borderWidth=1,borderColor=gold,
            children=rankChildren}
    end
    overlayChildren[#overlayChildren+1] = UI.Panel {width="100%",maxWidth=460,padding=14,gap=8,backgroundColor=navy,
        borderRadius=22,children=bottom,pointerEvents="box-none"}
    return UI.SafeAreaView {
        width="100%",height="100%",nativeMenuInset=true,padding=14,justifyContent="space-between",
        alignItems="center",pointerEvents="box-none",children=overlayChildren,
    }
end

local function BaitPicker()
    local children = { Label("选择鱼饵",20,C.ink,{textAlign="center"}),
        Label("抛出后消耗 1 份，缺少的鱼饵可以在商店补充。",12,C.sub) }
    for _, bait in ipairs(GameData.baits) do
        local available = player:CanUseBait(bait.id)
        local amount = bait.id == "worm" and "不限量" or "剩余 " .. player:BaitAmount(bait.id)
        children[#children+1] = Button(bait.name .. " · " .. amount,"bait-" .. bait.id,function()
            if not available then return end
            SelectBait(bait.id)
            session.config.bait = Bait()
            screen = "fishing"
        end,not available)
        children[#children+1] = Label(bait.desc,11,C.sub)
    end
    children[#children+1] = Button("返回钓点","cancel-bait",function() screen,rebuild="fishing",true end,true)
    return UI.Panel {width="100%",minHeight=554,flexShrink=0,gap=8,children=children}
end

local function GripPrompt()
    local g = session.grip
    if session.phase == "jump" then return "没抓稳，鱼跳回水里了", "扑通！", danger end
    if g.feedback == "hit" then return "稳住了！", "命中", safe end
    if g.feedback=="miss" and session.lesson then return "等白线滑入绿色区域，再按一次", "再试一次", danger end
    if g.feedback == "miss" then return "手滑了，注意下一次", "错过", danger end
    if g.pause > 0 then return "准备接住它", "准备", gold end
    if session:InTarget() then return "就是现在！", "稳住", safe end
    return "指针进入绿区时按下「稳住」", "稳住", gold
end

local function GripStatus()
    local g = session.grip
    return (session.duel and "金影  ·  " or "").."命中 " .. g.hits .. " / " .. g.required .. "        失误 " .. g.misses .. " / " .. g.maxMisses
end

local function PressGrip(e)
    if screen ~= "grip" or e.isPrimary == false then return end
    local hit = session:Grip()
    if hit ~= nil then
        fishingAudio:Click()
        if not hit then Vibrate("light") end
    end
end

local function GripOverlay()
    local hint, action, tint = GripPrompt()
    local fish = session.fish
    local name = session.lesson and "红鲤鱼" or fish.name
    if session.mutation ~= "normal" then name = GameData.mutationById[session.mutation].name .. " " .. name end
    return UI.SafeAreaView {
        width="100%", height="100%", padding=15, nativeMenuInset=true,
        justifyContent="space-between", alignItems="center", children={
            UI.Panel { width="100%",maxWidth=460,backgroundColor=navy,borderRadius=16,padding=10,children={
                Label(name .. "  ·  " .. GameData.rarityLabel[fish.rarity],18,gold,{textAlign="center",fontWeight="bold"}),
                Label(session.weight .. " 斤    价值 " .. session.caughtValue .. " 金币",13,ivory,{textAlign="center"}),
            }},
            UI.Panel {width="100%",maxWidth=460,backgroundColor=navy,borderRadius=20,padding=15,gap=7,children={
                Label(GripStatus(),14,ivory,{id="grip-status",textAlign="center",fontWeight="bold"}),
                GripMeter(session),
                Label(hint,14,ivory,{id="grip-hint",textAlign="center"}),
                UI.Panel {id="grip-button",width="100%",height=55,borderRadius=15,justifyContent="center",
                    backgroundColor=tint,onPointerDown=PressGrip,children={
                        Label(action,19,navy,{id="grip-action",fontWeight="bold",textAlign="center",pointerEvents="none"}),
                    }},
            }},
        },
    }
end

local function CoinText(value)
    local digits = tostring(math.floor(value))
    return (digits:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")) .. " 金币"
end

local function PosterAmount()
    local reveal = math.max(0, math.min(1, (session.resultTime-.15)/.42))
    return CoinText(catchPoster.value * (1-(1-reveal)^3))
end

local function CatchPosterRoot(live)
    local entry = catchPoster
    local fish = GameData.fishById[entry.fishId]
    local location = GameData.locationById[entry.locationId]
    local theme = CatchHighlight[fish.rarity]
    local mutation = GameData.mutationById[entry.mutation]
    local name = (mutation and mutation.name .. " " or "") .. fish.name
    local weather = GameData.weathers[1]
    for _, candidate in ipairs(GameData.weathers) do
        if candidate.id == entry.weatherId then weather = candidate; break end
    end
    local pose = {
        config = {location=location, hour=entry.hour or 7, weather=weather},
        grip = {highlight=theme}, fish=fish, mutation=entry.mutation,
        aim=entry.poseAim or 0,
    }
    local dark = fish.rarity == "mythic" and {30, 9, 19, 248} or {35, 22, 13, 248}
    local actions
    if live then
        actions = Row({
            UI.Panel {flexGrow=1,flexBasis=0,children={Button("查看图鉴","catch-collection",GoCollection,true)}},
            UI.Panel {flexGrow=1,flexBasis=0,children={Button("再钓一竿","again-button",function()
                BeginFishing(location.id)
            end)}},
        })
    else
        actions = Button("返回图鉴","poster-back",GoCollection,true)
    end
    return UI.Panel {id="catch-poster",width="100%",height="100%",backgroundColor=dark,children={
        AnglerView(pose,true),
        UI.SafeAreaView {width="100%",height="100%",paddingHorizontal=16,paddingVertical=13,
            nativeMenuInset=true,alignItems="center",justifyContent="space-between",children={
                UI.Panel {width="100%",maxWidth=460,backgroundColor=dark,borderRadius=12,paddingHorizontal=13,paddingVertical=7,children={
                    Row({
                        Label(GameData.rarityLabel[fish.rarity],27,theme.accent,{width=104,fontWeight="bold"}),
                        Label(entry.wasKnown and "首次留影" or "首次捕获",12,ivory,{width=78,textAlign="right"}),
                    }, 10, {width="100%",justifyContent="space-between"}),
                }},
                UI.Panel {width="100%",maxWidth=460,padding=13,gap=7,backgroundColor=dark,borderRadius=16,
                    borderWidth=1,borderColor=theme.accent,children={
                    Label(name,25,ivory,{fontWeight="bold"}),
                    Row({
                        UI.Panel {flexGrow=1,flexBasis=0,children={
                            Label(location.name,13,ivory),
                            Label(string.format("%.2f 斤",entry.weight),17,ivory,{fontWeight="bold"}),
                        }},
                        UI.Panel {width=156,children={
                            Label("估值",12,ivory,{width="100%",textAlign="right"}),
                            Label(live and PosterAmount() or CoinText(entry.value),23,theme.accent,
                                {id="poster-value",width="100%",textAlign="right",fontWeight="bold"}),
                        }},
                    },8,{width="100%"}),
                    actions,
                    live and Label("海报已收录至图鉴",11,ivory) or nil,
                }},
            }},
    }}
end

local function FishingRoot()
    local children = { AnglerView(session) }
    if screen == "fishing" then
        children[2] = Touch {id="water-touch",position="absolute",left=0,right=0,top=0,bottom=0}
        children[3] = FishingOverlay()
    elseif screen == "grip" then
        local g = session.grip
        if g.age >= g.liftDuration then children[2] = GripOverlay() end
    else
        local fish = session.fish
        local caught = session.result == "caught"
        local title = session.result == "escaped" and "鱼脱钩了" or "鱼线断了"
        local detail = session.result == "escaped" and "别放松太久，及时按住收线" or "拉力变红时松一松，再继续收线"
        if session.result=="late" then
            title, detail = "锦鲤游走了", "浮漂下沉时立即点提竿，金影还会出现"
        elseif session.result == "slipped" then
            title, detail = "鱼跳回水里了", "指针进入绿区再按，失误 "..session.grip.maxMisses.." 次就会跑掉"
        elseif caught then
            title = fish.name .. "  ·  " .. GameData.rarityLabel[fish.rarity]
            if session.mutation ~= "normal" then title = GameData.mutationById[session.mutation].name .. " " .. title end
            detail = session.weight .. " 斤  ·  " .. session.caughtValue .. " 金币  ·  已收入背包"
        end
        local info = {}
        local theme = caught and CatchHighlight[fish.rarity]
        local resultAccent = theme and theme.accent or gold
        local first = caught and firstReward > 0
        if first then
            title = session.lesson and "首次捕获  ·  红鲤鱼" or "首次捕获  ·  "..fish.name
            info[#info+1] = Label(title,20,gold,{textAlign="center",fontWeight="bold"})
            info[#info+1] = Label(session.weight.." 斤  ·  新图鉴已收录",14,ivory,{id="first-weight",height=24,textAlign="center"})
            info[#info+1] = Label(session.resultTime>.75 and "初出茅庐  + "..firstReward.." 金币" or "",14,gold,{id="first-reward",height=24,textAlign="center"})
            if not player:IsLocationUnlocked("river") then
                local cost=GameData.locationById.river.unlockCost
                info[#info+1] = Label("新钓点  ·  翡翠河流    "..cost.." 金币可解锁",13,ivory,{textAlign="center"})
            end
        elseif caught and FishTier(fish) >= 3 then
            local r = fish.rarity
            local slogan = theme and theme.caption or "秘藏巨物！"
            info[#info + 1] = Label(slogan, 30, resultAccent, { textAlign = "center", fontWeight = "bold" })
        end
        if not first then
            info[#info + 1] = Label(title, caught and FishTier(fish) >= 3 and 24 or 20, resultAccent, { textAlign = "center", fontWeight = "bold" })
            info[#info + 1] = Label(detail, 13, ivory, { textAlign = "center" })
        end
        if #lastGoals>0 then
            info[#info+1] = Label(table.concat(lastGoals,"  "),12,gold,{textAlign="center"})
        end
        if not first and #lastAchievements>0 then
            local names = {}
            for _,ach in ipairs(lastAchievements) do names[#names+1]=ach.name end
            info[#info+1] = Label("成就 · " .. table.concat(names,"、"),12,gold,{textAlign="center"})
        end
        if theme and newWeightRecord then
            info[#info+1] = Label("新重量纪录",13,resultAccent,{textAlign="center",fontWeight="bold"})
        end
        info[#info+1] = Row({
            first and Slot(Button("查看地图","first-map",GoLocations,true)) or Slot(Button("去卖鱼","inventory-button",GoInventory,true)),
            UI.Panel {flexGrow=1,flexBasis=0,children={Button(session.config.secretMode and ("再钓 · "..session.config.location.secretCost.." 金币") or
                session.duel and not caught and "再追金影" or "再钓一竿","again-button",function()
                BeginFishing(session.config.location.id,session.config.secretMode)
            end,true)}},
        })
        children[#children+1] = UI.SafeAreaView {width="100%",height="100%",padding=16,
            justifyContent="space-between",alignItems="center",children={
                Row({
                    UI.Panel {width=94,children={Button("营地","back-locations",GoHome,true)}},
                    first and UI.Panel {width=135,padding=10,backgroundColor=navy,borderRadius=14,children={
                        Label(player.coins.." 金币",15,gold,{id="wallet",textAlign="center"})}} or nil,
                },8,{width="100%",justifyContent="space-between"}),
                UI.Panel {width="100%",maxWidth=460,padding=13,gap=5,flexShrink=0,marginBottom=22,
                    minHeight=not first and caught and FishTier(fish)>=3 and 229 or 175,
                    backgroundColor=navy,borderRadius=20,justifyContent="center",children=info},
            }}
    end
    children[#children + 1] = UI.Panel {id="danger-vignette",position="absolute",left=0,right=0,top=0,bottom=0,
        backgroundColor={255,48,32,0},pointerEvents="none"}
    return UI.Panel {id="fish-root",width="100%",height="100%",backgroundColor=C.bg,children=children}
end

local function CreateUI()
    if screen == "catch-poster" or (screen == "result" and catchPoster) then
        root = CatchPosterRoot(screen == "result")
        UI.SetRoot(root,true)
        rebuild = false
        return
    end
    if screen == "fishing" or screen == "grip" or screen == "result" then
        root = FishingRoot()
        UI.SetRoot(root,true)
        lastHint,lastAction,rebuild = nil,nil,false
        return
    end
    local content
    if screen == "home" or screen == "aquarium" then
        root = screen == "home" and Home() or AquariumScreen()
        UI.SetRoot(root,true)
        rebuild=false
        return
    elseif screen == "locations" then content = Locations()
    elseif screen == "shop" then content = Shop()
    elseif screen == "collection" then content = Collection()
    elseif screen == "inventory" then content = Inventory()
    elseif screen == "achievements" then content = Achievements()
    elseif screen == "records" then content = RecordsScreen()
    elseif screen == "settings" then content = Settings()
    elseif screen == "goals" then content = Goals()
    elseif screen == "net-result" then content = NetResult()
    elseif screen == "bait" then content = BaitPicker() end

    local narrow = UI.GetWidth() < 550
    local insets = UI.GetSafeAreaInsets()
    local minPageHeight = math.max(0, UI.GetHeight() - insets.top - insets.bottom - 24)
    root = UI.Panel {
        id = "fish-root", width = "100%", height = "100%", backgroundColor = C.bg, pointerEvents = "box-none",
        children = { UI.SafeAreaView {
            width = "100%", height = "100%", nativeMenuInset = true, paddingHorizontal = 12, paddingVertical = 12,
            children = { UI.ScrollView {
                id = "page-scroll", width = "100%", flexGrow = 1, flexShrink = 1, flexBasis = 0,
                scrollY = true, scrollX = false, showScrollbar = true, bounces = false,
                children = { UI.Panel {
                    width = "100%", minHeight = minPageHeight, alignItems = "center",
                    paddingVertical = narrow and 12 or 24,
                    children = { UI.Panel {
                        id = "paper-card", width = "100%", maxWidth = 400,
                        paddingHorizontal = narrow and 22 or 32, paddingVertical = narrow and 26 or 36,
                        backgroundColor = C.paper, borderWidth = 1, borderColor = C.line, borderRadius = 4,
                        boxShadow = {{ x = 0, y = 2, blur = 0, color = C.line }, { x = 0, y = 12, blur = 24, color = {26, 48, 74, 40} }},
                        children = { content },
                    } },
                } },
            } },
        } },
    }
    UI.SetRoot(root, true)
    rebuild = false
end

function Start()
    graphics.windowTitle = "钓鱼大师 · 第一人称"
    input.mouseMode = MM_ABSOLUTE
    input.mouseVisible = true
    math.randomseed(os.time())
    UI.Init({
        theme = "default-taptap", scale = UI.Scale.DEFAULT,
        fonts = {{ family = "sans", weights = { normal = "Fonts/MiSans-Regular.ttf", bold = cache:Exists("Fonts/MiSans-Bold.ttf") and "Fonts/MiSans-Bold.ttf" or "Fonts/MiSans-Regular.ttf" } }},
    })
    audioScene = Scene()
    fishingAudio = FishingAudio.New(audioScene:CreateChild("SFX"))
    Widgets.clickSound = function() fishingAudio:Click() end
    local loaded = SaveLoad.Load(player)
    if not loaded or (NewAngler() and not player.seenTutorial) then BeginFishing("lake") end
    fishingAudio:SetVolume(player.volume, player.muted)
    lastWidth, lastHeight = UI.GetWidth(), UI.GetHeight()
    CreateUI()
    -- 启动震动自检：进游戏震一下，方便确认震动是否生效
    Vibrate("light")
    SubscribeToEvent("Update", "HandleUpdate")
    print("[Fishing] 钓鱼大师已就绪：场地 " .. #GameData.locations .. "，鱼种 " .. #GameData.fish
        .. "，装备/饵/成就/排行榜/存档已接入")
end

local function UpdateMeter(id, value, tint)
    local node = root:FindById(id)
    if node then
        local pct = math.floor(math.min(1,value)*100)
        if node.lastPct == pct and node.lastTint == tint then return end
        node.lastPct, node.lastTint = pct, tint
        node:SetStyle({ width=pct.."%", backgroundColor=tint })
    end
end


function HandleUpdate(eventType, eventData)
    local dt = math.min(.1, math.max(0,eventData:GetFloat("TimeStep")))
    if screen == "fishing" or screen == "grip" then
        local phase = session.phase
        local g = session.grip
        local showingLift = phase == "grip" and g.age < g.liftDuration
        session:Tick(dt)
        if showingLift and g.age >= g.liftDuration then rebuild = true end
        if phase == "waiting" and session.phase == "biting" then
            if FishTier(session.fish) >= 3 then VibrateBig() else Vibrate("medium") end
        end
        if phase == "reeling" and session.phase == "grip" then
            pointer, screen, rebuild = nil, "grip", true
        elseif session.phase == "result" then
            if session.result == "line_broke" then VibrateBig() end
            FinishFishing()
        end
    end
    if screen == "result" then session.resultTime = session.resultTime + dt end
    if screen=="home" and not rebuild then
        local camp=root:FindById("camp-view")
        if camp then camp.clock=(camp.clock+dt)%3600 end
    elseif screen == "aquarium" and not rebuild then
        tankClock = tankClock + dt
        root:FindById("tank").clock = tankClock
    end
    fishingAudio:Update(dt, screen, session)
    if not rebuild and (screen == "fishing" or screen == "grip" or screen == "result") then
        local view = root:FindById("angler-view")
        view.clock = (view.clock + dt) % 3600
        if screen == "result" and catchPoster then
            if session.resultTime <= .57 + dt then root:FindById("poster-value"):SetText(PosterAmount()) end
        elseif screen=="result" and firstReward>0 and session.resultTime<=2.2 then
            local t=session.resultTime
            local gain=math.floor(firstReward*math.min(1,math.max(0,t-.75)))
            root:FindById("wallet"):SetText((player.coins-firstReward+gain).." 金币")
            root:FindById("first-weight"):SetText(string.format("%.2f 斤  ·  %s",session.weight*math.min(1,t/.6),t>.6 and "新图鉴已收录" or "称重中"))
            if t>.75 then root:FindById("first-reward"):SetText("初出茅庐  + "..firstReward.." 金币") end
        elseif screen == "grip" and root:FindById("grip-hint") then
            local hint, action, tint = GripPrompt()
            if hint ~= lastHint then
                root:FindById("grip-hint"):SetText(hint)
                root:FindById("grip-status"):SetText(GripStatus())
                root:FindById("grip-action"):SetText(action)
                root:FindById("grip-button"):SetStyle({backgroundColor=tint})
                lastHint = hint
            end
        elseif screen == "fishing" then
            -- 分步骤教程：做完动作自动推进下一步（用 SetText 更新提示卡，不重建 UI，避免打断手势）
            if session.lesson and player.tutorialStep >= 1 and player.tutorialStep < 5 then
                local step = player.tutorialStep
                local advance = (step == 1 and session.phase == "charging")
                    or (step == 2 and session.phase == "casting")
                    or (step == 3 and session.phase == "reeling")
                    or (step == 4 and session.holding)
                if advance then
                    player.tutorialStep = step + 1
                    local t = TUTORIAL[player.tutorialStep]
                    local title = root:FindById("tutorial-title")
                    if title then title:SetText("第 " .. player.tutorialStep .. "/5 步 · " .. t.title) end
                    local desc = root:FindById("tutorial-desc")
                    if desc then desc:SetText(t.desc) end
                end
            end
            local hint,action = Hint()
            if session.lesson and session.phase=="idle" then
                local legend = root:FindById("lake-legend")
                if legend and session.lakeTime>3 and not legend.revealed then
                    legend:SetText("第一竿  ·  试试把鱼饵抛到水波里")
                    legend.revealed=true
                end
                root:FindById("rod-action"):SetStyle({backgroundColor={255,199+math.floor(17*math.sin(session.lakeTime*4)),94,255}})
            end
            if hint ~= lastHint then
                root:FindById("fishing-text"):SetText(hint)
                local warning=session.straining or session:SurgeSoon()
                local locked=session.phase=="charging" and session:OnKoi()
                root:FindById("rod-action"):SetStyle({backgroundColor=warning and danger or locked and safe or gold})
                lastHint = hint
            end
            if action ~= lastAction then
                root:FindById("action-text"):SetText(action)
                lastAction = action
            end
            if session.phase == "reeling" then
                -- 鱼进阶正反馈：体力耗完时进阶，重震 + 华丽音效 + 提示
                if session.evolved and not lastEvolved then
                    lastEvolved = true
                    VibrateBig()
                    local ch = fishingAudio and fishingAudio.channels and fishingAudio.channels.bigcatch
                    if ch and ch.source then ch.source:Play(ch.sound, 0, ch.level) end
                    Toast.Show("鱼进阶了！体力回满，更难对付！", {type="success", duration=2.5, showClose=false})
                end
                if session.warning > 0 and not lastWarning then Vibrate("medium") end
                lastWarning = session.warning > 0
                -- 冲刺瞬间冲击震
                local surging = session.surge > 0
                if surging and not lastSurge then Vibrate("medium") end
                lastSurge = surging
                -- 红区持续拉力震动（周期性中震模拟）
                if session.straining then
                    lastStrainVibe = lastStrainVibe - dt
                    if lastStrainVibe <= 0 then Vibrate("medium"); lastStrainVibe = 0.25 end
                else
                    lastStrainVibe = 0
                end
                UpdateMeter("fish-energy",session.stamina/session.fish.stamina,safe)
                local tt = session.tension >= 0.74 and danger or session.tension >= 0.5 and amber or safe
                UpdateMeter("tension-bar",session.tension,tt)
                local vg = root:FindById("danger-vignette")
                if vg then
                    local alpha = session.straining and 55 or (surging or session.warning > 0) and 25 or 0
                    if vg.lastAlpha ~= alpha then vg.lastAlpha = alpha; vg:SetStyle({backgroundColor={255,48,32,alpha}}) end
                end
            else
                UpdateMeter("power-bar",session.power,session:OnKoi() and safe or gold)
            end
        end
    end
    local width, height = UI.GetWidth(), UI.GetHeight()
    if math.abs(width - lastWidth) > 1 or math.abs(height - lastHeight) > 1 then
        lastWidth, lastHeight = width, height
        Cancel()
        rebuild = true
    end
    if rebuild then CreateUI() end
end

function Stop()
    UnsubscribeFromAllEvents()
    fishingAudio:Stop()
    fishingAudio, audioScene = nil, nil
    UI.Shutdown()
    root = nil
    print("[Fishing] 已释放界面")
end
