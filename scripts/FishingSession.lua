-- 纯 Lua：单局钓鱼规则。无引擎、UI、广告或存档依赖，可独立单元测试。
-- 状态机：idle -> casting -> waiting -> biting -> reeling -> result。
-- 钓竿/鱼线/鱼钩/浮标/鱼饵/天气共同影响数值；鱼有随机重量；支持限时鱼。
local GameData = require("GameData")

local Session = {}
Session.__index = Session

local PHASE = {
    idle = "idle", casting = "casting", waiting = "waiting",
    biting = "biting", reeling = "reeling", result = "result",
}

local CAST_DURATION = 1.0
local BASE_BITE_WINDOW = 1.2
local BASE_TENSION = 5

--- @param config table { rod, line, hook, float, bait, location, weather, eventFish?, random? }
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
    self.weight = 0
    self.caughtValue = 0
    self.mutation = "normal"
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
    self.weight = 0
    self.caughtValue = 0
    self.mutation = "normal"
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
            self.biteTimer = self:_biteWindow()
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
    local speedReduce = self.config.rod and self.config.rod.speedReduce or 0
    local speed = self.fish.speed * (1 - speedReduce)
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

--- 根据场地鱼群、限时鱼与总运气加权抽取一条鱼
function Session:_pickFish()
    local location = self.config.location
    local luck = (self.config.rod and self.config.rod.luck or 0)
        + (self.config.hook and self.config.hook.luck or 0)
        + (self.config.bait and self.config.bait.luck or 0)
        + (self.config.weather and self.config.weather.luckBonus or 0)
    local entries = {}
    local total = 0
    local function add(fish, baseWeight)
        local factor = GameData.rarityLuckFactor[fish.rarity] or 0
        local weight = baseWeight * (1 + luck * factor)
        total = total + weight
        entries[#entries + 1] = { fish = fish, weight = weight }
    end
    for _, entry in ipairs(location.fish) do
        add(GameData.fishById[entry.id], entry.weight)
    end
    if self.config.eventFish then
        add(self.config.eventFish, self.config.eventFish.weight or 5)
    end
    if #entries == 0 then return nil end
    local roll = self:_rand(0, total)
    local acc = 0
    for _, entry in ipairs(entries) do
        acc = acc + entry.weight
        if roll <= acc then return entry.fish end
    end
    return entries[#entries].fish
end

function Session:_waitTime()
    local baitReduce = self.config.bait and self.config.bait.waitReduce or 0
    local weatherReduce = self.config.weather and self.config.weather.waitReduce or 0
    return self:_rand(2.5, 5.5) * (1 - baitReduce - weatherReduce)
end

function Session:_biteWindow()
    local biteBonus = self.config.float and self.config.float.biteBonus or 0
    return BASE_BITE_WINDOW + biteBonus
end

function Session:_zoneHalf()
    local zoneSize = self.fish.zoneSize
    local bonus = self.config.rod and self.config.rod.zoneBonus or 0
    return zoneSize * (1 + bonus) / 2
end

function Session:_tensionMax()
    local rodMax = (self.config.rod and self.config.rod.tensionMax) or BASE_TENSION
    local lineBonus = self.config.line and self.config.line.tensionBonus or 0
    return rodMax + lineBonus
end

function Session:_finish(reason)
    self.phase = PHASE.result
    self.result = reason
    if reason == "caught" then
        self.mutation = self:_rollMutation()
        local mutation = GameData.mutationById[self.mutation]
        local raw = self:_rand(self.fish.weightMin, self.fish.weightMax)
        if mutation then raw = raw * mutation.weightMult end
        self.weight = math.floor(raw * 100 + 0.5) / 100
        local weightBase = (self.fish.weightMin + self.fish.weightMax) / 2
        local value = self.fish.value * self.weight / weightBase
        if mutation then value = value * mutation.valueMult end
        self.caughtValue = math.max(1, math.floor(value + 0.5))
    end
end

--- 捕获时按运气 roll 变异（从高稀有到低稀有判断）
function Session:_rollMutation()
    local luck = (self.config.rod and self.config.rod.luck or 0)
        + (self.config.hook and self.config.hook.luck or 0)
        + (self.config.bait and self.config.bait.luck or 0)
        + (self.config.weather and self.config.weather.luckBonus or 0)
    local luckFactor = 1 + luck * 0.05
    for i = #GameData.mutations, 1, -1 do
        local mutation = GameData.mutations[i]
        if self:_rand(0, 1) < mutation.base * luckFactor then
            return mutation.id
        end
    end
    return "normal"
end

function Session:_rand(a, b)
    local r = self.random or math.random
    return a + r() * (b - a)
end

return Session
