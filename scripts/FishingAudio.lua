-- 只在钓点播放水岸环境音。收线共用一个声源，避免连续点按时叠音。
local CatchHighlight = require("CatchHighlight")
local FishingAudio = {}
FishingAudio.__index = FishingAudio

local levels = {
    shore = 0.067, reel = .026, click = 0.24,
    cast = 0.155, splash = 0.26, bite = 0.275, catch = 0.48,
    bigcatch = .5, dawn = .095, reward = .15,
    tense = 0.30, linebroke = 0.55,
}

function FishingAudio.New(node)
    local self = setmetatable({channels = {}}, FishingAudio)
    for name, level in pairs(levels) do
        local sound = cache:GetResource("Sound", "audio/sfx/sfx_" .. name .. ".wav")
        if sound then
            local source = node:CreateComponent("SoundSource")
            if name == "shore" then source:SetSoundType(SOUND_AMBIENT) end
            if name == "shore" or name == "reel" then sound.looped = true end
            self.channels[name] = {source = source, sound = sound, level = level, volume = 0}
        end
    end
    return self
end

-- 只修改游戏自己的声源，包含正在播放的环境声和一次性反馈。
function FishingAudio:SetVolume(percent, muted)
    local factor = muted and 0 or math.max(0, math.min(100, tonumber(percent) or 100)) / 100
    for name, channel in pairs(self.channels) do
        channel.level = levels[name] * factor
        local loop = name == "shore" or name == "reel"
        channel.source.gain = channel.level * (loop and channel.volume or 1)
    end
end

function FishingAudio:Click()
    local c = self.channels.click
    if c and c.level > 0 then c.source:Play(c.sound, 0, c.level) end
end

local function fade(channel, target, dt, duration)
    if not channel or dt <= 0 or channel.volume == target then return end
    if channel.volume == 0 then channel.source:Play(channel.sound, 0, 0) end
    local step = dt / duration
    if target > channel.volume then
        channel.volume = math.min(target, channel.volume + step)
    else
        channel.volume = math.max(target, channel.volume - step)
    end
    channel.source.gain = channel.volume * channel.level
    if channel.volume == 0 then channel.source:Stop() end
end

function FishingAudio:Update(dt, screen, session)
    local atWater = screen == "fishing" or screen == "grip" or screen == "bait" or screen == "result"
    local phase = atWater and session.phase or nil
    local highlight = (phase == "grip" or phase == "result") and session.grip and session.grip.highlight
    if phase == "grip" and session.grip and session.grip.liftDuration then
        phase = session.grip.age < CatchHighlight.breakAt and "lifting" or "breakwater"
    end
    if phase == "jump" and session.grip.flight >= 0.7 then phase = "splashback" end
    local pulling = phase == "reeling" and session.holding
    local channels = self.channels
    local celebration = phase == "result" and highlight and session.result == "caught"
    local duck = celebration and (session.resultTime or 0) < .42
    fade(channels.shore, duck and .35 or atWater and 1 or 0, dt, duck and .11 or atWater and 1.6 or .85)
    -- 实录收线声截取、均衡与交叉淡化：j1987「reel.wav」(CC0)
    -- https://freesound.org/people/j1987/sounds/95564/
    fade(channels.reel, pulling and 1 or 0, dt, pulling and .07 or .085)
    -- 大鱼遛鱼时紧张 BGM 渐入
    local r = phase == "reeling" and session.fish and session.fish.rarity or ""
    local tense = r == "legendary" or r == "mythic" or r == "secret"
    fade(channels.tense, tense and 1 or 0, dt, tense and 0.8 or 0.6)

    if phase == self.phase then return end
    local event
    if phase == "breakwater" then
        event = highlight and "splash" or session.fish.rarity == "secret" and "bigcatch" or "catch"
    elseif celebration then
        event = session.fish.rarity == "mythic" and "bigcatch" or "reward"
        local ch = channels[event] or channels.bigcatch
        if ch then ch.source:Play(ch.sound, 0, ch.level * .48) end
        event = nil
    elseif phase == "idle" and session.lesson and not self.playedDawn then
        self.playedDawn, event = true, "dawn"
    elseif phase == "result" and session.lesson and session.result == "caught" then
        event = "reward"
    elseif phase == "result" and session.result == "line_broke" then
        event = "linebroke"
    elseif phase == "casting" then
        event = "cast"
    elseif phase == "waiting" and self.phase == "casting" then
        event = "splash"
    elseif phase == "biting" then
        event = "bite"
    elseif phase == "grip" then
        -- 举鱼动画开始的这一帧只播一次出水声。大鱼用更华丽的音效。
        local r = session.fish and session.fish.rarity or ""
        event = (r == "legendary" or r == "mythic" or r == "secret") and "bigcatch" or "catch"
    elseif phase == "splashback" then
        event = "splash"
    end
    self.phase = phase
    local channel = channels[event]
    if channel then channel.source:Play(channel.sound, 0, channel.level) end
end

function FishingAudio:Stop()
    for _, channel in pairs(self.channels) do
        channel.source:Stop()
        channel.volume = 0
    end
    self.phase = nil
end

return FishingAudio
