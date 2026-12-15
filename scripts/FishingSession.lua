-- 纯 Lua：钓鱼玩法规则。无引擎、UI、广告或存档依赖，可独立于引擎做单元测试。
-- 状态机：idle -> casting -> waiting -> biting -> reeling -> result。
local FishData = require("FishData")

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
local MAX_TENSION = 5 -- 错 5 次断线

--- @param random? fun():number 可选随机函数，返回 [0,1)；用于确定性测试。
function Session.New(random)
    local self = setmetatable({}, Session)
    self.random = random
    self:Reset()
    return self
end

function Session:Reset()
    self.phase = PHASE.idle
    self.fish = nil
    self.caught = {}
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

--- 从主页或结算页开始新的一竿。
function Session:Start()
    if self.phase ~= PHASE.idle and self.phase ~= PHASE.result then
        return false
    end
    self.phase = PHASE.casting
    self.castTimer = CAST_DURATION
    self.fish = nil
    self.result = nil
    return true
end

--- 每帧推进。
--- @param dt number 秒
function Session:Tick(dt)
    if self.phase == PHASE.casting then
        self.castTimer = self.castTimer - dt
        if self.castTimer <= 0 then
            self.phase = PHASE.waiting
            self.waitTimer = self:_rand(2.0, 5.0)
            self.fish = FishData.RandomFish(self.random)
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
            -- 错过咬钩，换一条鱼重新等待
            self.phase = PHASE.waiting
            self.waitTimer = self:_rand(2.0, 5.0)
            self.fish = FishData.RandomFish(self.random)
        end
    elseif self.phase == PHASE.reeling then
        self:_tickReeling(dt)
    end
end

--- 咬钩窗口内收线，进入拉扯阶段。
function Session:Hook()
    if self.phase ~= PHASE.biting then
        return false
    end
    self.phase = PHASE.reeling
    self.bobber = 0.5
    self.bobberDir = 1
    self.zone = self:_rand(0.15, 0.85)
    self.stamina = self.fish.stamina
    self.tension = 0
    self.struggleTimer = self.fish.struggle
    return true
end

--- 拉扯阶段点击收线：命中绿区扣耐力，未命中涨张力。
function Session:Reel()
    if self.phase ~= PHASE.reeling then
        return false
    end
    local half = self.fish.zoneSize / 2
    if math.abs(self.bobber - self.zone) <= half then
        self.stamina = self.stamina - 1
        self.zone = self:_rand(0.15, 0.85)
        if self.stamina <= 0 then
            self:_finish("caught")
        end
    else
        self.tension = self.tension + 1
        if self.tension >= MAX_TENSION then
            self:_finish("line_broke")
        end
    end
    return true
end

function Session:_tickReeling(dt)
    -- 鱼标 ping-pong 移动
    self.bobber = self.bobber + self.bobberDir * self.fish.speed * dt
    if self.bobber >= 1.0 then
        self.bobber = 1.0
        self.bobberDir = -1
    elseif self.bobber <= 0.0 then
        self.bobber = 0.0
        self.bobberDir = 1
    end
    -- 挣扎：绿区按鱼的节奏跳动
    self.struggleTimer = self.struggleTimer - dt
    if self.struggleTimer <= 0 then
        self.zone = self:_rand(0.15, 0.85)
        self.struggleTimer = self.fish.struggle
    end
end

function Session:_finish(reason)
    self.phase = PHASE.result
    self.result = reason
    if reason == "caught" then
        self.caught[#self.caught + 1] = self.fish
    end
end

function Session:CaughtCount()
    return #self.caught
end

--- 已捕获的鱼类去重计数。
function Session:CaughtSpeciesCount()
    local seen = {}
    for _, fish in ipairs(self.caught) do
        seen[fish.id] = true
    end
    local count = 0
    for _ in pairs(seen) do
        count = count + 1
    end
    return count
end

function Session:_rand(a, b)
    local r = self.random or math.random
    return a + r() * (b - a)
end

return Session
