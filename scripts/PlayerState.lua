-- 玩家动态状态：金币、拥有的钓竿/鱼饵、当前装备、图鉴、已解锁场地。纯逻辑，无引擎依赖。
-- 当前为内存状态（重启重置），存档后续接入。
local GameData = require("GameData")

local PlayerState = {}
PlayerState.__index = PlayerState

function PlayerState.New()
    local self = setmetatable({}, PlayerState)
    self.coins = 60
    self.ownedRods = { bamboo = true }
    self.ownedBaits = { worm = true }
    self.equippedRod = "bamboo"
    self.equippedBait = "worm"
    self.selectedLocation = "lake"
    self.unlockedLocations = { lake = true }
    self.caught = {} -- fishId -> true
    return self
end

function PlayerState:CanAfford(cost)
    return self.coins >= cost
end

function PlayerState:Spend(cost)
    if self.coins < cost then return false end
    self.coins = self.coins - cost
    return true
end

function PlayerState:Earn(amount)
    self.coins = self.coins + amount
end

function PlayerState:IsLocationUnlocked(id)
    return self.unlockedLocations[id] == true
end

function PlayerState:UnlockLocation(id)
    local location = GameData.locationById[id]
    if not location or self:IsLocationUnlocked(id) then return false end
    if not self:Spend(location.unlockCost) then return false end
    self.unlockedLocations[id] = true
    return true
end

function PlayerState:OwnsRod(id)
    return self.ownedRods[id] == true
end

function PlayerState:OwnsBait(id)
    return self.ownedBaits[id] == true
end

function PlayerState:BuyRod(id)
    local rod = GameData.rodById[id]
    if not rod or self:OwnsRod(id) then return false end
    if not self:Spend(rod.cost) then return false end
    self.ownedRods[id] = true
    return true
end

function PlayerState:BuyBait(id)
    local bait = GameData.baitById[id]
    if not bait or self:OwnsBait(id) then return false end
    if not self:Spend(bait.cost) then return false end
    self.ownedBaits[id] = true
    return true
end

function PlayerState:EquipRod(id)
    if not self:OwnsRod(id) then return false end
    self.equippedRod = id
    return true
end

function PlayerState:EquipBait(id)
    if not self:OwnsBait(id) then return false end
    self.equippedBait = id
    return true
end

function PlayerState:SelectLocation(id)
    if not self:IsLocationUnlocked(id) then return false end
    self.selectedLocation = id
    return true
end

function PlayerState:RecordCaught(fishId)
    self.caught[fishId] = true
end

function PlayerState:HasCaught(fishId)
    return self.caught[fishId] == true
end

function PlayerState:CaughtCount()
    local count = 0
    for _ in pairs(self.caught) do count = count + 1 end
    return count
end

function PlayerState:TotalFish()
    return #GameData.fish
end

return PlayerState
