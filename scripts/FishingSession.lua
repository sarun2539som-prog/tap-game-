-- 纯 Lua：单局钓鱼规则。无引擎、UI、广告或存档依赖，可独立单元测试。
-- 状态机：idle -> charging -> casting -> waiting -> biting -> reeling -> grip -> [jump] -> result。
-- 钓竿/鱼线/鱼钩/浮标/鱼饵/天气共同影响数值；鱼有随机重量；支持限时鱼。
local GameData = require("GameData")
local CatchHighlight = require("CatchHighlight")

local Session = {}
Session.__index = Session

local PHASE = {
    idle = "idle", charging = "charging", casting = "casting", waiting = "waiting",
    biting = "biting", reeling = "reeling", grip = "grip", jump = "jump", result = "result",
}

local CAST_DURATION = 1.0
local BASE_BITE_WINDOW = 1.65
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
    self.lakeTime, self.resultTime = 0, 0
    self.duel, self.missedBite = false, false
    self.lesson = self.config.lesson and self.config.location.id == "lake" or false
    self.trail = self.config.trail and not self.lesson and self.config.location.id == "lake" or false
    self.phase = PHASE.idle
    self.fish = nil
    self.weight = 0
    self.caughtValue = 0
    self.mutation = "normal"
    self.castTimer = 0
    self.waitTimer = 0
    self.biteTimer = 0
    self.aim, self.power, self.distance = 0, 0, 0
    self.shoal = self.config.shoal or 0.4
    self.fishX, self.rodX, self.turn = 0, 0, 0
    self.holding, self.straining = false, false
    self.elapsed, self.slack, self.surge = 0, 0, 0
    self.warning, self.tired = 0, 0
    self.stamina, self.tension = 0, 0
    self.quickTap = nil
    self.fake, self.leap = 0, 0
    self.evolved, self.advanceFlag = false, false
    self.result, self.grip = nil, nil
end

local function clamp(x, a, b) return math.min(b, math.max(a, x)) end

function Session:Aim(value)
    if self.phase == PHASE.idle or self.phase == PHASE.charging then
        self.aim = clamp(value, -1, 1)
    end
end

function Session:Charge()
    if self.phase ~= PHASE.idle then return false end
    self.phase, self.power = PHASE.charging, 0
    return true
end

function Session:CancelInput()
    self.holding = false
    if self.phase == PHASE.charging then
        self.phase, self.power = PHASE.idle, 0
    end
end

-- 金圈与鱼饵使用同一组世界坐标，松手时锁定，飞行期间不改变结果。
function Session:KoiTarget()
    return .56 + .20*math.sin(self.lakeTime*.95), .68, .19, .135
end

function Session:OnKoi()
    if not self.trail or self.phase ~= PHASE.charging then return false end
    local x,y,rx,ry = self:KoiTarget()
    return ((self.aim-x)/rx)^2 + ((self.power-y)/ry)^2 <= 1
end

function Session:Cast()
    if self.phase ~= PHASE.charging then return false end
    if self.lesson then
        self.aim, self.power = self.shoal, .72
    end
    self.duel = self:OnKoi()
    self.phase, self.castTimer = PHASE.casting, CAST_DURATION
    self.distance = math.floor(5 + self.power * 25 + 0.5)
    return true
end

function Session:_wait()
    self.phase = PHASE.waiting
    self.waitTimer = self:_waitTime()
    self.waitDuration = self.waitTimer
    self.fish = self:_pickFish()
end

function Session:Tick(dt)
    if self.phase == PHASE.idle or self.phase == PHASE.charging then
        self.lakeTime = self.lakeTime + dt
    end
    if self.phase == PHASE.charging then
        self.power = math.min(1, self.power + dt / 1.15)
    elseif self.phase == PHASE.casting then
        self.castTimer = self.castTimer - dt
        if self.castTimer <= 0 then self:_wait() end
    elseif self.phase == PHASE.waiting then
        self.waitTimer = self.waitTimer - dt
        if self.waitTimer <= 0 then
            self.phase, self.biteTimer = PHASE.biting, self:_biteWindow()
        end
    elseif self.phase == PHASE.biting then
        self.biteTimer = self.biteTimer - dt
        if self.biteTimer <= 0 then
            self.missedBite = true
            if self.duel then self:_finish("late") else self:_wait() end
        end
    elseif self.phase == PHASE.grip then
        self:_tickGrip(dt)
    elseif self.phase == PHASE.jump then
        self.grip.flight = self.grip.flight + dt
        if self.grip.flight >= 1.05 then self:_finish("slipped") end
    elseif self.phase == PHASE.reeling then
        -- 分步积分，避免低帧率下跳过冲刺或断线判定。
        while dt > 0 and self.phase == PHASE.reeling do
            local step = math.min(dt, 1/60)
            self:_tickReeling(step)
            dt = dt - step
        end
    end
end

function Session:Hook()
    if self.phase ~= PHASE.biting then return false end
    self.phase, self.stamina, self.tension = PHASE.reeling, self.fish.stamina, 0.34
    self.struggleTimer = self.duel and 2.1 or self.fish.struggle
    self.burstCount = 0
    self.warning, self.tired = 0, 0
    self.direction = self:_rand(0, 1) < 0.5 and -1 or 1
    return true
end

-- 左右拖动使竿尖跟随鱼影。松手放线，短时间内不丢失进度。
function Session:Pull(holding, x)
    if self.phase ~= PHASE.reeling then return end
    self.holding = holding
    if x then self.rodX = clamp(x, -1, 1) end
end

function Session:SurgeSoon()
    return self.duel and self.phase == PHASE.reeling and self.burstCount < 3 and self.struggleTimer <= .46
end

function Session:SafeLimit()
    local bonus = self.config.rod and self.config.rod.zoneBonus or 0
    return math.min(0.90, 0.74 + bonus * 0.16)
end

-- 快速点击 QTE：玩家点击一次，集满 required 次削鱼体力并结束
function Session:QuickTap()
    if not self.quickTap or self.phase ~= PHASE.reeling then return false end
    self.quickTap.hits = self.quickTap.hits + 1
    if self.quickTap.hits >= self.quickTap.required then
        self.stamina = math.max(0, self.stamina - 2.5)
        self.quickTap = nil
        return true
    end
    return false
end

function Session:_tickReeling(dt)
    local fish = self.fish
    self.elapsed = self.elapsed + dt
    if self.holding then self.turn = self.turn + dt * 9 end
    if self.duel then
        -- 黄金锦鲤：三次预警后冲刺，越到后面节奏越紧（保留原机制）。
        self.struggleTimer = self.struggleTimer - dt
        if self.struggleTimer <= 0 and self.burstCount < 3 then
            self.burstCount = self.burstCount + 1
            self.struggleTimer = 2.55 - .25*self.burstCount
            self.direction = -self.direction
            self.surge = .5
        end
        self.surge = math.max(0, self.surge - dt)
    else
        -- 普通鱼：平静 -> 预警 -> 冲刺 -> 疲软，制造「冲→歇」的拉扯节奏。
        local weatherStruggle = self.config.weather and self.config.weather.struggleMul or 1
        if self.evolved then weatherStruggle = weatherStruggle * 0.72 end
        if self.fake > 0 then
            -- 假动作：鱼突然变向（不冲刺），跟错方向张力上涨
            self.fake = self.fake - dt
            if self.fake <= 0 then
                self.struggleTimer = fish.struggle * weatherStruggle
            end
        elseif self.warning > 0 then
            self.warning = self.warning - dt
            if self.warning <= 0 then
                self.direction = -self.direction
                self.surge = .55
            end
        elseif self.surge > 0 then
            self.surge = self.surge - dt
            if self.surge <= 0 then self.tired = 1.2 end
        elseif self.tired > 0 then
            self.tired = self.tired - dt
        else
            self.struggleTimer = self.struggleTimer - dt
            if self.struggleTimer <= 0 then
                -- 垂死挣扎：体力不足 30% 时冲刺更频繁，最后时刻最紧张。
                local frantic = self.stamina < self.fish.stamina * 0.3
                self.struggleTimer = fish.struggle * (frantic and 0.55 or 1) * weatherStruggle
                self.warning = .4
            end
        end
    end
    -- 假动作：平静期每帧小概率突然变向（独立于冲刺，不依赖挣扎周期）
    if self.fake <= 0 and self.warning <= 0 and self.surge <= 0 and self.tired <= 0 and not self.duel and not self.lesson then
        local fakeRoll = self:_rand(0, 1)
        if fakeRoll > 0.60 and fakeRoll < 0.615 then
            self.direction = -self.direction
            self.fake = .35
        end
    end
    -- 鱼跃出水面：随机触发，跃起时收线张力剧增，必须松手
    if self.leap <= 0 and not self.duel and not self.lesson and self.surge <= 0 and self.warning <= 0 and self.fake <= 0 then
        local leapRoll = self:_rand(0, 1)
        if leapRoll > 0.60 and leapRoll < 0.61 then
            self.leap = .6
        end
    end
    if self.leap > 0 then
        self.leap = self.leap - dt
        if self.holding then
            self.tension = math.min(1, self.tension + dt * 1.1)
        end
    end
    -- 随机快速点击 QTE：拉扯过程中随机弹出快速点击，成功削鱼体力，失败涨张力
    if not self.quickTap and not self.duel and not self.lesson and self.surge <= 0 and self.fake <= 0 and self.leap <= 0 then
        local tapRoll = self:_rand(0, 1)
        if tapRoll > 0.60 and tapRoll < 0.62 then
            self.quickTap = { time = 2.5, hits = 0, required = 5 }
        end
    end
    if self.quickTap then
        self.quickTap.time = self.quickTap.time - dt
        if self.quickTap.time <= 0 then
            if self.quickTap.hits < self.quickTap.required then
                self.tension = math.min(1, self.tension + 0.3)
            end
            self.quickTap = nil
        end
    end
    local sprint = self.surge > 0
    local warning = self.warning > 0
    local tired = self.tired > 0
    local speed = fish.speed * (1 - (self.config.rod and self.config.rod.speedReduce or 0))
    if self.lesson then speed = speed*.5 end
    if self.duel then speed = speed*(.63+.08*self.burstCount) end
    if self.evolved then speed = speed*1.18 end
    if warning then speed = speed*1.5 end
    if tired then speed = speed*.55 end
    self.fishX = clamp(self.fishX + dt * self.direction * speed * (sprint and 2.4 or 1.35), -1, 1)
    if math.abs(self.fishX) >= 1 then self.direction = -self.direction end
    local errorX = math.abs(self.fishX - self.rodX)
    local aligned = errorX <= self:TrackingRange()
    -- 假动作期间跟错方向，张力额外上涨
    local fakeBoost = self.fake > 0 and 0.35 or 0
    -- 冲刺时收线，张力急剧上涨，1 秒内逼近断线；预警期也有轻微上扬。
    local evolveLoad = self.evolved and 1.12 or 1
    local load = (0.16 + speed * 0.12 + math.min(errorX, 1) * (0.15 + fakeBoost)
        + (sprint and 0.85 or 0) + (warning and 0.12 or 0)) * BASE_TENSION / self:_tensionMax() * evolveLoad
    if self.lesson then load = load*.50 end
    if self.duel and sprint then load = load + .66 end
    self.tension = math.max(0, self.tension + dt * (self.holding and load or -0.57))
    self.straining = self.tension > self:SafeLimit()
    self.slack = self.tension < 0.06 and self.slack + dt or 0
    if self.tension >= 1 then
        self:_finish("line_broke")
    elseif self.slack > (self.duel and 1.35 or 2.0) then
        self:_finish("escaped")
    elseif self.holding and not self.straining and self.tension >= 0.06 then
        -- 降低体力消耗，拉长遛鱼时间；对齐才高效，错位收线几乎不耗体力。
        local drain = aligned and 1.15 or 0.35
        if self.duel then
            drain = aligned and not sprint and 1.65 or 0
        elseif self.lesson then
            drain = .88
        end
        self.stamina = math.max(0, self.stamina - dt * drain)
        if self.stamina <= 0 then
            -- 小概率进阶：体力回满，难度更高（普通鱼，只进阶一次）
            local evoRoll = self:_rand(0, 1)
            if not self.evolved and not self.duel and not self.lesson and evoRoll > 0.60 and evoRoll < 0.80 then
                self.evolved = true
                self.advanceFlag = true
                self.stamina = self.fish.stamina
                self.struggleTimer = self.fish.struggle
            else
                self:_surface()
            end
        end
    end
end

--- 根据场地鱼群、限时鱼与总运气加权抽取一条鱼
function Session:_pickFish()
    if self.lesson then return GameData.fishById.carp end
    if self.duel then return GameData.fishById.golden_koi end
    local location = self.config.location
    local luck = (self.config.rod and self.config.rod.luck or 0)
        + (self.config.hook and self.config.hook.luck or 0)
        + (self.config.bait and self.config.bait.luck or 0)
        + (self.config.weather and self.config.weather.luckBonus or 0)
    if self.config.secretMode then
        luck = luck + GameData.secretLuck
    end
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
    if self.lesson or self.duel then return self:_rand(1,2) end
    local baitReduce = self.config.bait and self.config.bait.waitReduce or 0
    local weatherReduce = self.config.weather and self.config.weather.waitReduce or 0
    -- 抛向活跃水域能缩短等待，深水和浅水都保留完整鱼池。
    local shoal = math.abs(self.aim - self.shoal) < 0.28 and self.power > 0.48
    return self:_rand(2.5, 5.5) * (1 - baitReduce - weatherReduce) * (shoal and 0.72 or 1)
end

function Session:_biteWindow()
    local biteBonus = self.config.float and self.config.float.biteBonus or 0
    if self.lesson then return 3 end
    return (self.duel and 1.15 or BASE_BITE_WINDOW) + biteBonus
end

function Session:TrackingRange()
    local zoneSize = self.fish.zoneSize
    local bonus = self.config.rod and self.config.rod.zoneBonus or 0
    if self.duel then return .30 + bonus*.12 end
    return zoneSize * (1 + bonus) + 0.14
end

function Session:_tensionMax()
    local rodMax = (self.config.rod and self.config.rod.tensionMax) or BASE_TENSION
    local lineBonus = self.config.line and self.config.line.tensionBonus or 0
    return rodMax + lineBonus
end

-- 先生成本次渔获的实际售价。只有稳住后才能结算，失败时不能重掷价值。
function Session:_surface()
    self.holding = false
    self.mutation = self.lesson and "normal" or self:_rollMutation()
    local mutation = GameData.mutationById[self.mutation]
    local raw = self:_rand(self.fish.weightMin, self.fish.weightMax)
    if mutation then raw = raw * mutation.weightMult end
    self.weight = math.floor(raw * 100 + 0.5) / 100
    local weightBase = (self.fish.weightMin + self.fish.weightMax) / 2
    local value = self.fish.value * self.weight / weightBase
    if mutation then value = value * mutation.valueMult end
    self.caughtValue = math.max(1, math.floor(value + 0.5))

    local rank = clamp(math.log(1 + self.caughtValue / 25) / math.log(121), 0, 1)
    local highlight = CatchHighlight[self.fish.rarity]
    self.phase = PHASE.grip
    self.grip = {
        highlight = highlight, liftDuration = highlight and highlight.duration or .55,
        hits = 0, misses = 0, maxMisses = 3,
        required = self.caughtValue >= 600 and 4 or self.caughtValue >= 80 and 3 or 2,
        width = 0.36 - 0.20 * rank, speed = 0.55 + 0.47 * rank,
        cursor = 0, target = self:_rand(0.44, 0.73), direction = 1,
        pause = highlight and highlight.duration or .72, age = 0,
    }
    local g = self.grip
    if self.lesson then
        g.required, g.width, g.speed, g.target = 1, .5, .49, .52
    elseif self.duel then
        g.required, g.maxMisses, g.width, g.speed = 5, 2, .18, .93
    end
end

function Session:InTarget()
    local g = self.grip
    return self.phase == PHASE.grip and g.pause <= 0
        and math.abs(g.cursor - g.target) <= g.width / 2
end

-- 每次横扫只有一次机会。停顿期的重复点击不会多算成功或失败。
function Session:Grip()
    local g = self.grip
    if self.phase ~= PHASE.grip or g.pause > 0 then return nil end
    local hit = self:InTarget()
    if hit then g.hits = g.hits + 1 else g.misses = g.misses + 1 end
    g.feedback = hit and "hit" or "miss"
    g.pause = self.lesson and not hit and 1.25 or .38
    return hit
end

function Session:_tickGrip(dt)
    local g = self.grip
    g.age = g.age + dt
    if g.pause > 0 then
        g.pause = math.max(0, g.pause - dt)
        if g.pause > 0 or not g.feedback then return end
        if g.hits >= g.required then
            self:_finish("caught")
        elseif g.misses >= g.maxMisses then
            self.phase, g.flight = PHASE.jump, 0
        else
            g.direction = -g.direction
            g.cursor = g.direction == 1 and 0 or 1
            g.target = g.direction == 1 and self:_rand(0.46, 0.75) or self:_rand(0.25, 0.54)
            if self.duel then
                g.width, g.speed = .18 - .01*g.hits, .93 + .055*g.hits
            end
            g.feedback = nil
        end
        return
    end
    g.cursor = clamp(g.cursor + g.direction * g.speed * dt, 0, 1)
    if (g.direction == 1 and g.cursor == 1) or (g.direction == -1 and g.cursor == 0) then self:Grip() end
end

function Session:_finish(reason)
    self.phase, self.result = PHASE.result, reason
    self.holding = false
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
