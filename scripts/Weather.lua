-- 天气与时间模块：基于服务器时间确定性生成天气，避免玩家改系统时间影响。
local GameData = require("GameData")

local Weather = {}

local PERIOD_SECONDS = 600 -- 每 10 分钟换一次天气

--- 权威时间（秒）。服务器时间未下发时回退设备时间。
function Weather.ServerTime()
    if common and common.get_server_time then
        local t = common.get_server_time()
        if t and t > 0 then return t end
    end
    return os.time()
end

--- 北京时间小时（0-23）。
function Weather.BeijingHour()
    local t = Weather.ServerTime()
    if t <= 0 then t = os.time() end
    return tonumber(os.date("!%H", t + 8 * 3600))
end

--- 获取某钓点当前的天气（确定性：同一时间段 + 同一钓点结果一致）。
function Weather.GetCurrent(locationId)
    local now = Weather.ServerTime()
    if now <= 0 then now = os.time() end
    local epoch = math.floor(now / PERIOD_SECONDS)
    local seed = epoch
    for i = 1, #locationId do
        seed = seed + string.byte(locationId, i) * 31
    end
    local index = (seed % #GameData.weathers) + 1
    return GameData.weathers[index]
end

return Weather
