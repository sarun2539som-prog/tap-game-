-- 排行榜模块：用 clientCloud 的整数云变量做三张榜。
-- 仅在客户端可用；本地调试（clientCloud 为 nil）时静默跳过。
local Leaderboard = {}

Leaderboard.keys = {
    maxWeight = "max_weight",   -- 最大鱼重量（百分斤）
    collection = "collection",  -- 图鉴完成数
    totalValue = "total_value", -- 累计价值
}

function Leaderboard.IsAvailable()
    return clientCloud ~= nil
end

--- 把玩家当前成绩写入排行榜。
function Leaderboard.Update(player)
    if not Leaderboard.IsAvailable() then return end
    clientCloud:BatchSet()
        :SetInt(Leaderboard.keys.maxWeight, math.floor(player.maxWeightEver * 100))
        :SetInt(Leaderboard.keys.collection, player:CaughtCount())
        :SetInt(Leaderboard.keys.totalValue, player.totalEarned)
        :Save("排行榜分数")
end

--- 读取某张榜的前 N 名，通过 callback(rankList) 返回原始榜单条目。
function Leaderboard.GetRankList(key, count, callback)
    if not Leaderboard.IsAvailable() then
        if callback then callback({}) end
        return
    end
    clientCloud:GetRankList(key, 0, count or 10, {
        ok = function(rankList)
            if callback then callback(rankList) end
        end,
        error = function()
            if callback then callback({}) end
        end,
    })
end

return Leaderboard
