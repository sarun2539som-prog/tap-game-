-- 存档模块：用引擎本地文件存储（File + cjson）保存/加载玩家状态。
-- 只在 Save/Load 被调用时访问引擎 API，可独立做语法检查。
local SaveLoad = {}

local SAVE_FILE = "save.json"

-- 需要持久化的字段（不含方法，全部可 JSON 序列化）
local FIELDS = {
    "coins", "totalEarned",
    "koiSeen", "koiWon", "visitedRiver", "goalRewards", "rodCredit",
    "ownedRods", "ownedLines", "ownedHooks", "ownedFloats",
    "equippedRod", "equippedLine", "equippedHook", "equippedFloat", "equippedBait",
    "baitCount", "rodEnhance", "selectedLocation", "unlockedLocations", "locationMode",
    "caught", "maxWeight", "maxWeightEver", "caughtLegendary", "caughtMutation", "bestMutation",
    "inventory", "aquarium", "catchPosters", "collectionRewards", "unlockedAchievements", "seenTutorial", "vibration", "volume", "muted", "topCatch",
    "mainQuestIndex", "caughtRarity", "dailyDate", "dailyGoals", "dailyCatch", "dailyRare", "dailyEarned", "tutorialStep", "nets", "bigNets", "goldenNets", "netDailyDate", "netWatchCount", "baitAdDate", "baitAdCount",
}

--- 保存玩家状态，返回是否成功。
function SaveLoad.Save(player)
    local data = {}
    for _, key in ipairs(FIELDS) do
        data[key] = player[key]
    end
    local file = File(SAVE_FILE, FILE_WRITE)
    if not file or not file:IsOpen() then
        return false
    end
    file:WriteString(cjson.encode(data))
    file:Close()
    return true
end

--- 从存档加载到玩家对象，返回是否成功（无存档或失败返回 false，保留默认新玩家状态）。
function SaveLoad.Load(player)
    if not fileSystem:FileExists(SAVE_FILE) then
        return false
    end
    local file = File(SAVE_FILE, FILE_READ)
    if not file or not file:IsOpen() then
        return false
    end
    local ok, data = pcall(cjson.decode, file:ReadString())
    file:Close()
    if not ok or type(data) ~= "table" then
        return false
    end
    for _, key in ipairs(FIELDS) do
        if data[key] ~= nil and (key ~= "catchPosters" or type(data[key]) == "table") then
            player[key] = data[key]
        end
    end
    return true
end

return SaveLoad
