-- 玩家动态状态：金币、装备、图鉴、变异记录、钓竿强化、成就、背包、设置。纯逻辑。
local GameData = require("GameData")
local Weather = require("Weather")
local CatchHighlight = require("CatchHighlight")

-- 北京时间日期（服务器时间优先，防改系统时间刷奖励）
local function BeijingDate()
    local t = Weather.ServerTime()
    if t <= 0 then t = os.time() end
    return os.date("%Y-%m-%d", t + 8 * 3600)
end

-- 每日目标模板：每天刷新 3 个小任务
local DAILY_TEMPLATES = {
    { type = "catch", target = 5, reward = 80, name = "钓到 5 条鱼" },
    { type = "rare", target = 1, reward = 150, name = "钓到 1 条稀有鱼" },
    { type = "earn", target = 200, reward = 100, name = "卖鱼赚 200 金币" },
}

local PlayerState = {}
PlayerState.__index = PlayerState

function PlayerState.New()
    local self = setmetatable({}, PlayerState)
    self.coins = 60
    self.totalEarned = 0
    self.ownedRods = { bamboo = true }
    self.ownedLines = { basic_line = true }
    self.ownedHooks = { basic_hook = true }
    self.ownedFloats = { basic_float = true }
    self.equippedRod = "bamboo"
    self.equippedLine = "basic_line"
    self.equippedHook = "basic_hook"
    self.equippedFloat = "basic_float"
    self.equippedBait = "worm"
    self.baitCount = {}
    self.rodEnhance = {} -- rodId -> 强化等级
    self.selectedLocation = "lake"
    self.unlockedLocations = { lake = true }
    self.locationMode = {} -- locationId -> "secret" 表示绝密模式
    self.caught = {} -- fishId -> true
    self.maxWeight = {} -- fishId -> 最大重量
    self.maxWeightEver = 0
    self.caughtLegendary = false
    self.caughtMutation = false
    self.bestMutation = {} -- fishId -> 最高变异 id
    self.inventory = {}
    self.aquarium = {}
    self.catchPosters = {} -- fishId -> data from the first successful catch
    self.topCatch = {} -- 价值 Top 10（单条渔获，按 value 降序）
    self.mainQuestIndex = 0 -- 主线目标进度（完成到第几步）
    self.caughtRarity = {} -- rarity -> true（钓到过的稀有度）
    self.dailyDate = "" -- 每日目标日期
    self.dailyGoals = {} -- 每日目标列表
    self.dailyCatch = 0 -- 今天钓的鱼数
    self.dailyRare = 0 -- 今天稀有鱼数
    self.dailyEarned = 0 -- 今天赚的金币
    self.nets = 0 -- 渔网（5 条）
    self.bigNets = 0 -- 大渔网（10 条）
    self.goldenNets = 0 -- 黄金渔网（20 条 + 稀有提升）
    self.netDailyDate = "" -- 每日渔网广告刷新日期
    self.netWatchCount = {} -- netId -> 今天看广告次数
    self.baitAdDate = "" -- 每日鱼饵广告刷新日期
    self.baitAdCount = {} -- baitId -> 今天看广告次数
    self.collectionRewards = {} -- locationId -> true（已领取集齐奖励）
    self.unlockedAchievements = {}
    self.seenTutorial = false
    self.tutorialStep = 0 -- 分步骤教程进度（0=未开始,1~5=步骤,6=完成）
    self.koiSeen, self.koiWon, self.visitedRiver = false, false, false
    self.goalRewards, self.rodCredit = {}, 0
    self.vibration = true
    self.volume = 100
    self.muted = false
    return self
end

function PlayerState:SetVolume(value)
    self.volume = math.max(0, math.min(100, math.floor(tonumber(value) or 100)))
    self.muted = false
end

function PlayerState:CanAfford(cost) return self.coins >= cost end
function PlayerState:Spend(cost)
    if self.coins < cost then return false end
    self.coins = self.coins - cost
    return true
end
function PlayerState:Earn(amount)
    self.coins = self.coins + amount
    self.totalEarned = self.totalEarned + amount
end

function PlayerState:IsLocationUnlocked(id) return self.unlockedLocations[id] == true end
function PlayerState:UnlockLocation(id)
    local location = GameData.locationById[id]
    if not location or self:IsLocationUnlocked(id) then return false end
    if not self:Spend(location.unlockCost) then return false end
    self.unlockedLocations[id] = true
    return true
end
function PlayerState:UnlockedLocationCount()
    local count = 0
    for _ in pairs(self.unlockedLocations) do count = count + 1 end
    return count
end

local function buyEquip(self, ownedTable, def, equippedField)
    if ownedTable[def.id] then
        self[equippedField] = def.id
        return true
    end
    if not self:Spend(def.cost) then return false end
    ownedTable[def.id] = true
    self[equippedField] = def.id
    return true
end
function PlayerState:BuyOrEquipRod(id) return buyEquip(self, self.ownedRods, GameData.rodById[id], "equippedRod") end
function PlayerState:BuyOrEquipLine(id) return buyEquip(self, self.ownedLines, GameData.lineById[id], "equippedLine") end
function PlayerState:BuyOrEquipHook(id) return buyEquip(self, self.ownedHooks, GameData.hookById[id], "equippedHook") end
function PlayerState:BuyOrEquipFloat(id) return buyEquip(self, self.ownedFloats, GameData.floatById[id], "equippedFloat") end

function PlayerState:OwnsRod(id) return self.ownedRods[id] == true end
function PlayerState:OwnsLine(id) return self.ownedLines[id] == true end
function PlayerState:OwnsHook(id) return self.ownedHooks[id] == true end
function PlayerState:OwnsFloat(id) return self.ownedFloats[id] == true end

-- 钓竿强化
function PlayerState:GetRodEnhance(id) return self.rodEnhance[id] or 0 end
function PlayerState:EnhanceCost(id)
    local level = self:GetRodEnhance(id)
    if level >= GameData.maxEnhance then return nil end
    return math.max(0, GameData.enhanceCost(level) - self.rodCredit)
end
function PlayerState:EnhanceRod(id)
    local rod = GameData.rodById[id]
    if not rod or not self:OwnsRod(id) then return false end
    local level = self:GetRodEnhance(id)
    if level >= GameData.maxEnhance then return false end
    if not self:Spend(self:EnhanceCost(id)) then return false end
    self.rodCredit = 0
    self.rodEnhance[id] = level + 1
    return true
end

-- 鱼饵消耗品
function PlayerState:BaitAmount(id)
    if id == "worm" then return math.huge end
    return self.baitCount[id] or 0
end
function PlayerState:BuyBait(id, amount)
    local bait = GameData.baitById[id]
    if not bait then return false end
    amount = amount or 1
    if id ~= "worm" then
        if not self:Spend(bait.cost * amount) then return false end
        self.baitCount[id] = (self.baitCount[id] or 0) + amount
    end
    self.equippedBait = id
    return true
end
function PlayerState:CanUseBait(id) return id == "worm" or (self.baitCount[id] or 0) > 0 end
function PlayerState:ConsumeBait(id)
    if id == "worm" then return true end
    if (self.baitCount[id] or 0) <= 0 then return false end
    self.baitCount[id] = self.baitCount[id] - 1
    return true
end
function PlayerState:SelectBait(id)
    if not self:CanUseBait(id) then return false end
    self.equippedBait = id
    return true
end

function PlayerState:SelectLocation(id)
    if not self:IsLocationUnlocked(id) then return false end
    self.selectedLocation = id
    return true
end

-- 绝密模式
function PlayerState:IsSecretMode(locationId)
    return self.locationMode[locationId] == "secret"
end
function PlayerState:ToggleSecretMode(locationId)
    if self:IsSecretMode(locationId) then
        self.locationMode[locationId] = nil
    else
        -- 开启时只检查余额，真正进入钓点时再扣费。关闭始终免费。
        if not self:CanAfford(GameData.locationById[locationId].secretCost) then return false end
        self.locationMode[locationId] = "secret"
    end
    return true
end

-- 图鉴、重量、变异
function PlayerState:RecordCaught(fishId) self.caught[fishId] = true end
function PlayerState:HasCaught(fishId) return self.caught[fishId] == true end
function PlayerState:CaughtCount()
    local count = 0
    for _ in pairs(self.caught) do count = count + 1 end
    return count
end
function PlayerState:TotalFish() return #GameData.fish end

-- 生涯奖励按存档只结算一次，不改变玩家当前选择的饵或竿。
function PlayerState:CheckLakeGoals()
    local earned = {}
    if self:CaughtCount() >= 3 and not self.goalRewards.species then
        self.goalRewards.species = true
        self.baitCount.bread = self:BaitAmount("bread") + 2
        earned[#earned+1] = "集齐三种鱼 · 面包饵 +2"
    end
    if self.maxWeightEver >= 5 and not self.goalRewards.weight then
        self.goalRewards.weight = true
        self.rodCredit = 60
        earned[#earned+1] = "大鱼上岸 · 强化券 60 金币"
    end
    return earned
end

-- 图鉴集齐奖励
function PlayerState:LocationCaughtCount(locationId)
    local location = GameData.locationById[locationId]
    if not location then return 0 end
    local count = 0
    for _, entry in ipairs(location.fish) do
        if self:HasCaught(entry.id) then count = count + 1 end
    end
    return count
end
function PlayerState:IsCollectionComplete(locationId)
    local location = GameData.locationById[locationId]
    if not location then return false end
    return self:LocationCaughtCount(locationId) >= #location.fish
end
function PlayerState:HasClaimedCollectionReward(locationId)
    return self.collectionRewards[locationId] == true
end
--- 检查所有已集齐但未领奖的钓点，发奖并返回新领奖的钓点列表。
function PlayerState:CheckCollectionRewards()
    local claimed = {}
    for _, location in ipairs(GameData.locations) do
        if not self:HasClaimedCollectionReward(location.id) and self:IsCollectionComplete(location.id) then
            self.collectionRewards[location.id] = true
            self:Earn(location.completeReward)
            claimed[#claimed + 1] = location
        end
    end
    return claimed
end
function PlayerState:RecordWeight(fishId, weight)
    if weight > (self.maxWeight[fishId] or 0) then self.maxWeight[fishId] = weight end
    if weight > self.maxWeightEver then self.maxWeightEver = weight end
end
function PlayerState:GetMaxWeight(fishId) return self.maxWeight[fishId] or 0 end
function PlayerState:RecordMutation(fishId, mutationId)
    if not mutationId or mutationId == "normal" then return end
    self.caughtMutation = true
    local current = self:GetBestMutation(fishId)
    if (GameData.mutationRank[mutationId] or 0) > (GameData.mutationRank[current] or 0) then
        self.bestMutation[fishId] = mutationId
    end
end
function PlayerState:GetBestMutation(fishId) return self.bestMutation[fishId] or "normal" end

-- 价值排行榜：记录单条渔获价值 Top 10
function PlayerState:RecordCatchValue(entry)
    self.topCatch[#self.topCatch + 1] = entry
    table.sort(self.topCatch, function(a, b) return a.value > b.value end)
    while #self.topCatch > 10 do
        self.topCatch[#self.topCatch] = nil
    end
end
function PlayerState:GetTopCatch() return self.topCatch end

-- 主线目标链：按顺序完成
function PlayerState:CurrentMainQuest()
    return GameData.mainQuests[self.mainQuestIndex + 1] or nil
end
function PlayerState:CheckMainQuest()
    local firstCompleted = nil
    while true do
        local quest = self:CurrentMainQuest()
        if not quest then break end
        local done = false
        if quest.target == "caught" then
            done = self:CaughtCount() >= quest.value
        elseif quest.target == "unlock" then
            done = self:IsLocationUnlocked(quest.value)
        elseif quest.target == "rarity" then
            -- 钓到目标稀有度及以上的鱼都算完成
            local targetRank = 0
            for i, r in ipairs(GameData.rarityOrder) do
                if r == quest.value then targetRank = i break end
            end
            for i = targetRank, #GameData.rarityOrder do
                if self.caughtRarity[GameData.rarityOrder[i]] then
                    done = true
                    break
                end
            end
        end
        if not done then break end
        self.mainQuestIndex = self.mainQuestIndex + 1
        self:Earn(quest.reward)
        if not firstCompleted then firstCompleted = quest end
    end
    return firstCompleted
end

-- 每日目标：每天刷新 3 个小任务
function PlayerState:EnsureDaily()
    local today = BeijingDate()
    if self.dailyDate ~= today then
        self.dailyDate = today
        self.dailyCatch, self.dailyRare, self.dailyEarned = 0, 0, 0
        self.dailyGoals = {}
        for i, t in ipairs(DAILY_TEMPLATES) do
            self.dailyGoals[i] = { type = t.type, target = t.target, reward = t.reward, name = t.name, done = false, claimed = false }
        end
    end
end
function PlayerState:UpdateDaily()
    self:EnsureDaily()
    local completed = {}
    for _, g in ipairs(self.dailyGoals) do
        if not g.done then
            local prog = 0
            if g.type == "catch" then prog = self.dailyCatch
            elseif g.type == "rare" then prog = self.dailyRare
            elseif g.type == "earn" then prog = self.dailyEarned end
            if prog >= g.target then
                g.done = true
                completed[#completed + 1] = g
            end
        end
    end
    return completed
end
function PlayerState:ClaimDailyGoal(index)
    self:EnsureDaily()
    local g = self.dailyGoals[index]
    if g and g.done and not g.claimed then
        g.claimed = true
        self:Earn(g.reward)
        return g.reward
    end
    return nil
end

-- 渔网道具：看广告获得，一次捕捞多条鱼
function PlayerState:NetCount(kind)
    if kind == "big" then return self.bigNets
    elseif kind == "golden" then return self.goldenNets
    else return self.nets end
end
function PlayerState:AddNet(kind, n)
    n = n or 1
    if kind == "big" then self.bigNets = self.bigNets + n
    elseif kind == "golden" then self.goldenNets = self.goldenNets + n
    else self.nets = self.nets + n end
end
function PlayerState:UseNet(kind)
    if kind == "big" then
        if self.bigNets <= 0 then return false end
        self.bigNets = self.bigNets - 1
    elseif kind == "golden" then
        if self.goldenNets <= 0 then return false end
        self.goldenNets = self.goldenNets - 1
    else
        if self.nets <= 0 then return false end
        self.nets = self.nets - 1
    end
    return true
end

-- 每日渔网广告次数刷新
function PlayerState:EnsureNetDaily()
    local today = BeijingDate()
    if self.netDailyDate ~= today then
        self.netDailyDate = today
        self.netWatchCount = {}
    end
end
-- 是否还能看广告获得某网（返回 ok, 失败原因）
function PlayerState:CanWatchAd(netId)
    self:EnsureNetDaily()
    local net = GameData.netById[netId]
    if not net then return false, "未知渔网" end
    if self:NetCount(net.id) >= net.maxHold then
        return false, net.name .. "已满 " .. net.maxHold .. " 张，先使用一些吧"
    end
    local watched = self.netWatchCount[net.id] or 0
    if net.dailyLimit > 0 and watched >= net.dailyLimit then
        return false, "今天已看满 " .. net.dailyLimit .. " 次" .. net.name .. "广告"
    end
    return true, ""
end
function PlayerState:RecordWatchAd(netId)
    self:EnsureNetDaily()
    self.netWatchCount[netId] = (self.netWatchCount[netId] or 0) + 1
end

-- 每日鱼饵广告次数刷新
function PlayerState:EnsureBaitAdDaily()
    local today = BeijingDate()
    if self.baitAdDate ~= today then
        self.baitAdDate = today
        self.baitAdCount = {}
    end
end
-- 是否还能看广告获得某鱼饵（返回 ok, 失败原因）
function PlayerState:CanWatchBaitAd(baitId)
    self:EnsureBaitAdDaily()
    local bait = GameData.baitById[baitId]
    if not bait then return false, "未知鱼饵" end
    local watched = self.baitAdCount[baitId] or 0
    if bait.adDailyLimit > 0 and watched >= bait.adDailyLimit then
        return false, "今天已看满 " .. bait.adDailyLimit .. " 次" .. bait.name .. "广告"
    end
    return true, ""
end
function PlayerState:RecordWatchBaitAd(baitId)
    self:EnsureBaitAdDaily()
    self.baitAdCount[baitId] = (self.baitAdCount[baitId] or 0) + 1
end

-- 背包与卖鱼
function PlayerState:AddToInventory(entry) table.insert(self.inventory, entry) end
function PlayerState:InventoryCount() return #self.inventory end
function PlayerState:SellFish(index)
    local entry = self.inventory[index]
    if not entry then return 0 end
    table.remove(self.inventory, index)
    self:Earn(entry.value)
    return entry.value
end
function PlayerState:SellAll()
    local total = 0
    for _, entry in ipairs(self.inventory) do total = total + entry.value end
    self.inventory = {}
    self:Earn(total)
    return total
end
function PlayerState:InventoryValue()
    local total = 0
    for _, entry in ipairs(self.inventory) do total = total + entry.value end
    return total
end

-- 水族箱展示（单机收藏）
PlayerState.AQUARIUM_CAPACITY = 20
function PlayerState:AquariumCount() return #self.aquarium end
function PlayerState:AddToAquarium(index)
    local entry = self.inventory[index]
    if not entry then return false end
    if #self.aquarium >= PlayerState.AQUARIUM_CAPACITY then return false end
    table.remove(self.inventory, index)
    table.insert(self.aquarium, entry)
    return true
end
function PlayerState:RemoveFromAquarium(index)
    local entry = self.aquarium[index]
    if not entry then return false end
    table.remove(self.aquarium, index)
    table.insert(self.inventory, entry)
    return true
end

-- 成就
function PlayerState:HasAchievement(id) return self.unlockedAchievements[id] == true end
function PlayerState:OwnedRodCount()
    local count = 0
    for _ in pairs(self.ownedRods) do count = count + 1 end
    return count
end
function PlayerState:CheckAchievements()
    local unlocked = {}
    local conditions = {
        first_catch = function() return self:CaughtCount() >= 1 end,
        catch_10 = function() return self:CaughtCount() >= 10 end,
        catch_25 = function() return self:CaughtCount() >= 25 end,
        catch_all = function() return self:CaughtCount() >= #GameData.fish end,
        legendary = function() return self.caughtLegendary end,
        mutation = function() return self.caughtMutation end,
        big_fish = function() return self.maxWeightEver >= 20 end,
        rich = function() return self.totalEarned >= 5000 end,
        unlock_all = function() return self:UnlockedLocationCount() >= #GameData.locations end,
        rod_master = function() return self:OwnedRodCount() >= #GameData.rods end,
    }
    for _, achievement in ipairs(GameData.achievements) do
        if not self:HasAchievement(achievement.id) then
            local check = conditions[achievement.id]
            if check and check() then
                self.unlockedAchievements[achievement.id] = true
                self:Earn(achievement.reward)
                unlocked[#unlocked + 1] = achievement
            end
        end
    end
    return unlocked
end
function PlayerState:AchievementCount()
    local count = 0
    for _ in pairs(self.unlockedAchievements) do count = count + 1 end
    return count
end

-- 渔网捕捞：一次捕抓多条鱼，完成图鉴/背包/海报/每日目标记录，返回结果列表
function PlayerState:NetCatch(locationId, luck, count)
    local loc = GameData.locationById[locationId]
    if not loc then return {} end
    local results = {}
    self:EnsureDaily()
    for _ = 1, count do
        -- 按钓点权重选鱼（运气加成）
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
        -- 首钓海报（在 RecordCaught 之前记 wasKnown）
        local wasKnown = self:HasCaught(fish.id)
        -- 记录图鉴/背包/每日目标
        self:RecordCaught(fish.id)
        self:RecordWeight(fish.id, weight)
        self:RecordMutation(fish.id, mutation)
        local entry = { fishId = fish.id, name = fish.name, rarity = fish.rarity, weight = weight, value = value, mutation = mutation }
        self:AddToInventory(entry)
        self:RecordCatchValue(entry)
        if fish.rarity == "legendary" or fish.rarity == "mythic" or fish.rarity == "secret" then
            self.caughtLegendary = true
        end
        if CatchHighlight[fish.rarity] and not self.catchPosters[fish.id] then
            self.catchPosters[fish.id] = { fishId = fish.id, mutation = mutation, locationId = locationId, weight = weight, value = value, wasKnown = wasKnown }
        end
        self.dailyCatch = self.dailyCatch + 1
        if fish.rarity ~= "common" and fish.rarity ~= "uncommon" then
            self.dailyRare = self.dailyRare + 1
        end
        self.caughtRarity[fish.rarity] = true
        results[#results + 1] = { name = fish.name, rarity = fish.rarity, weight = weight, value = value }
    end
    return results
end

return PlayerState
