-- 纯 Lua：单局钓鱼规则。无引擎、UI、广告或存档依赖，可独立单元测试。
-- 状态机：idle -> casting -> waiting -> biting -> reeling -> result。
-- 场地决定鱼群，钓竿决定绿区与鱼线，鱼饵决定咬钩速度与稀有鱼概率。
local GameData = require("GameData")

local Session = {}
Session.__index = Session

local PHASE = {
    idle = "idle",
    casting = "casting",
    waiting = "waiting",
    biting = "biting",
    reeling = "reeling",
    result = "result",
}

local CAST_DURATION = 1.0
local BITE_WINDOW = 1.2
local BASE_TENSION = 5

--- @param config table { rod=RodDef, bait=BaitDef, location=LocationDef, random=fun? }
function Session.New(config)
    local self = setmetatable({}, Session)
    self.config = config or {}
    self.random = self.config.random
    self:Reset()
    return self
end

function Session:SetConfig(config)
    self.config = config or {}
    self.random = self.config.random
    self:Reset()
end

function Session:Reset()
    self.phase = PHASE.idle
    self.fish = nil
    self.caughtValue = 0
    self.castTimer = 0
    self.waitTimer = 0
    self.biteTimer = 0
    self.bobber = 0.5
    self.bobberDir = 1
    self.zone = 0.5
    self.stamina = 0
    self.tension = 0
    self.struggleTimer = 0
    self.result = nil
end

function Session:Start()
    if self.phase ~= PHASE.idle and self.phase ~= PHASE.result then
        return false
    end
    self.phase = PHASE.casting
    self.castTimer = CAST_DURATION
    self.fish = nil
    self.caughtValue = 0
    self.result = nil
    return true
end

function Session:Tick(dt)
    if self.phase == PHASE.casting then
        self.castTimer = self.castTimer - dt
        if self.castTimer <= 0 then
            self.phase = PHASE.waiting
            self.waitTimer = self:_waitTime()
            self.fish = self:_pickFish()
        end
    elseif self.phase == PHASE.waiting then
        self.waitTimer = self.waitTimer - dt
        if self.waitTimer <= 0 then
            self.phase = PHASE.biting
            self.biteTimer = BITE_WINDOW
        end
    elseif self.phase == PHASE.biting then
        self.biteTimer = self.biteTimer - dt
        if self.biteTimer <= 0 then
            self.phase = PHASE.waiting
            self.waitTimer = self:_waitTime()
            self.fish = self:_pickFish()
        end
    elseif self.phase == PHASE.reeling then
        self:_tickReeling(dt)
    end
end

function Session:Hook()
    if self.phase ~= PHASE.biting then return false end
    self.phase = PHASE.reeling
    self.bobber = 0.5
    self.bobberDir = 1
    self.zone = self:_rand(0.15, 0.85)
    self.stamina = self.fish.stamina
    self.tension = 0
    self.struggleTimer = self.fish.struggle
    return true
end

function Session:Reel()
    if self.phase ~= PHASE.reeling then return false end
    local half = self:_zoneHalf()
    if math.abs(self.bobber - self.zone) <= half then
        self.stamina = self.stamina - 1
        self.zone = self:_rand(0.15, 0.85)
        if self.stamina <= 0 then
            self:_finish("caught")
        end
    else
        self.tension = self.tension + 1
        if self.tension >= self:_tensionMax() then
            self:_finish("line_broke")
        end
    end
    return true
end

function Session:_tickReeling(dt)
    local speed = self.fish.speed * (1 - (self.config.rod and self.config.rod.speedReduce or 0))
    self.bobber = self.bobber + self.bobberDir * speed * dt
    if self.bobber >= 1.0 then
        self.bobber = 1.0
        self.bobberDir = -1
    elseif self.bobber <= 0.0 then
        self.bobber = 0.0
        self.bobberDir = 1
    end
    self.struggleTimer = self.struggleTimer - dt
    if self.struggleTimer <= 0 then
        self.zone = self:_rand(0.15, 0.85)
        self.struggleTimer = self.fish.struggle
    end
end

--- 根据场地鱼群与运气加权抽取一条鱼
function Session:_pickFish()
    local location = self.config.location
    local luck = (self.config.rod and self.config.rod.luck or 0) + (self.config.bait and self.config.bait.luck or 0)
    local total = 0
    local entries = {}
    for _, entry in ipairs(location.fish) do
        local fish = GameData.fishById[entry.id]
        local factor = GameData.rarityLuckFactor[fish.rarity] or 0
        local weight = entry.weight * (1 + luck * factor)
        total = total + weight
        entries[#entries + 1] = { fish = fish, weight = weight }
    end
    local roll = self:_rand(0, total)
    local acc = 0
    for _, entry in ipairs(entries) do
        acc = acc + entry.weight
        if roll <= acc then
            return entry.fish
        end
    end
    return entries[#entries].fish
end

function Session:_waitTime()
    local base = self:_rand(2.5, 5.5)
    local reduce = self.config.bait and self.config.bait.waitReduce or 0
    return base * (1 - reduce)
end

function Session:_zoneHalf()
    local zoneSize = self.fish.zoneSize
    local bonus = self.config.rod and self.config.rod.zoneBonus or 0
    return zoneSize * (1 + bonus) / 2
end

function Session:_tensionMax()
    return (self.config.rod and self.config.rod.tensionMax) or BASE_TENSION
end

function Session:_finish(reason)
    self.phase = PHASE.result
    self.result = reason
    if reason == "caught" then
        -- 重量波动带来价值变化
        local factor = self:_rand(0.8, 1.3)
        self.caughtValue = math.max(1, math.floor(self.fish.value * factor + 0.5))
    end
end

function Session:_rand(a, b)
    local r = self.random or math.random
    return a + r() * (b - a)
end

return Session
