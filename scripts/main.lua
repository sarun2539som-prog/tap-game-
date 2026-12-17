-- 钓鱼游戏入口。基于 urhox-libs/UI 构建界面；FishingSession 承载单局规则，
-- PlayerState 承载进度，SaveLoad/Weather 提供存档、天气。
local UI = require("urhox-libs/UI")
local AnglerView = require("AnglerView")
local CatchHighlight = require("CatchHighlight")
local FishingAudio = require("FishingAudio")
local GripMeter = require("GripMeter")
local FishPortraits = require("FishPortraits")
local GameData = require("GameData")
local PlayerState = require("PlayerState")
local FishingSession = require("FishingSession")
local SaveLoad = require("SaveLoad")
local Weather = require("Weather")

local C = {
    bg = {26, 48, 74, 255}, water = {38, 88, 132, 255},
    paper = {247, 243, 232, 255}, paper2 = {240, 235, 221, 255},
    ink = {32, 40, 48, 255}, sub = {108, 118, 126, 255}, line = {206, 200, 182, 255},
    accent = {214, 164, 52, 255}, accentDim = {168, 128, 40, 255},
    green = {84, 150, 104, 255}, red = {196, 82, 68, 255},
}

local RARITY_COLOR = {
    common = {130, 140, 130, 255}, uncommon = {104, 160, 96, 255},
    rare = {88, 140, 190, 255}, epic = {150, 96, 190, 255}, legendary = {214, 164, 52, 255},
    mythic = CatchHighlight.mythic.accent, secret = {190, 60, 190, 255},
}

local MUTATION_COLOR = {
    shiny = {120, 200, 220, 255}, giant = {220, 130, 60, 255},
    golden = {230, 190, 40, 255}, mythic = {200, 80, 200, 255},
}

local INVENTORY_CAPACITY = 20

local player = PlayerState.New()
local session = FishingSession.New()
local root = nil
local screen = "home"
local shopTab = "rod"
local lastAchievements = {}
local catchPoster, newWeightRecord
local toast = nil
local rebuild = false
local lastWidth, lastHeight = 0, 0
local lastHint, lastAction

local function Label(text, size, color, extra)
    local props = {
        text = text, fontSize = size or 12, fontColor = color or C.ink,
        whiteSpace = "normal", wordBreak = "break-word", lineHeight = 1.5,
        flexShrink = 0, minWidth = 0,
    }
    for key, value in pairs(extra or {}) do props[key] = value end
    return UI.Label(props)
end

local function Row(children, gap, extra)
    local props = { flexDirection = "row", alignItems = "center", gap = gap or 8, children = children }
    for key, value in pairs(extra or {}) do props[key] = value end
    return UI.Panel(props)
end

local audioScene, fishingAudio

local function Button(text, id, action, ghost)
    return UI.Button {
        id = id, text = text, width = "100%", height = 46, flexShrink = 0,
        fontSize = 12, fontWeight = "bold", letterSpacing = 2,
        borderWidth = 1, borderColor = C.ink, borderRadius = 3,
        backgroundColor = ghost and C.paper or C.ink,
        textColor = ghost and C.ink or C.paper,
        hoverBackgroundColor = ghost and C.paper2 or C.accent,
        pressedBackgroundColor = ghost and C.paper or C.accentDim,
        boxShadow = false, hoverBoxShadow = false, pressedBoxShadow = false,
        backgroundGradient = false, hoverBackgroundGradient = false, pressedBackgroundGradient = false,
        onClick = function(...)
            action(...)
            fishingAudio:Click()
        end,
    }
end

-- 图鉴缩略图：用 FishPortraits 的 3D 低多边形模型绘制鱼
local ThumbColors = {}
local function ThumbColor(c, a)
    local key = c * 256 + math.floor(a or 255)
    if not ThumbColors[key] then
        ThumbColors[key] = nvgRGBA(c >> 16, c >> 8 & 255, c & 255, key & 255)
    end
    return ThumbColors[key]
end
local FishThumb = UI.Widget:Extend("FishThumb")
function FishThumb:Render(vg)
    local l = self:GetAbsoluteLayout()
    if l.w <= 0 or l.h <= 0 then return end
    local m = FishPortraits.Project(self.fishId, self.mutation or "normal", 0)
    if not m then return end
    local locked = self.locked
    nvgSave(vg)
    nvgTranslate(vg, l.x + l.w / 2, l.y + l.h / 2)
    local scale = math.min(l.w / 176, l.h / 104) * 0.92
    nvgScale(vg, scale, scale)
    nvgTranslate(vg, -80, -46)
    local p = {}
    function p.poly(c, ...)
        local args = { ... }
        if #args < 6 then return end
        nvgBeginPath(vg)
        nvgMoveTo(vg, args[1], args[2])
        for i = 3, #args, 2 do nvgLineTo(vg, args[i], args[i + 1]) end
        nvgClosePath(vg)
        nvgFillColor(vg, ThumbColor(locked and 0x8a949e or c))
        nvgFill(vg)
    end
    function p.oval(c, a, x, y, w, h)
        nvgBeginPath(vg)
        nvgEllipse(vg, x, y, w, h)
        nvgFillColor(vg, ThumbColor(locked and 0x8a949e or c, a))
        nvgFill(vg)
    end
    FishPortraits.Draw(p, m)
    nvgRestore(vg)
end

local function Rod() return GameData.rodById[player.equippedRod] end
local function LineDef() return GameData.lineById[player.equippedLine] end
local function HookDef() return GameData.hookById[player.equippedHook] end
local function FloatDef() return GameData.floatById[player.equippedFloat] end
local function Bait() return GameData.baitById[player.equippedBait] end

--- 返回强化后的钓竿属性（强化等级叠加绿区/鱼线/运气）
local function EnhancedRod()
    local rod = Rod()
    local enhance = player:GetRodEnhance(rod.id)
    if enhance <= 0 then return rod end
    return {
        id = rod.id, name = rod.name, cost = rod.cost, desc = rod.desc,
        zoneBonus = rod.zoneBonus + enhance * GameData.enhanceZoneBonus,
        tensionMax = rod.tensionMax + math.floor(enhance / 2),
        luck = rod.luck + enhance * GameData.enhanceLuck,
        speedReduce = rod.speedReduce,
    }
end

local function SaveNow() SaveLoad.Save(player) end

local function Vibrate(kind)
    if player.vibration and sdk then sdk:VibrateShort(kind or "light") end
end

-- 鱼的大小档位：1 小鱼 / 2 中鱼 / 3 大鱼
local function FishTier(fish)
    local r = fish and fish.rarity or "common"
    if r == "legendary" or r == "mythic" or r == "secret" then return 3 end
    if r == "rare" or r == "epic" then return 2 end
    return 1
end

local function VibrateBig()
    if player.vibration and sdk then sdk:VibrateLong() end
end


local function GoHome() screen = "home"; rebuild = true end
local function GoLocations() screen = "locations"; rebuild = true end
local function GoShop() screen = "shop"; shopTab = "rod"; rebuild = true end
local function GoCollection() screen = "collection"; rebuild = true end
local function GoInventory() screen = "inventory"; rebuild = true end
local function GoAchievements() screen = "achievements"; rebuild = true end
local function GoSettings() screen = "settings"; rebuild = true end
local function GoRecords()
    screen = "records"; rebuild = true
end
local function GoAquarium() screen = "aquarium"; rebuild = true end

local pointer
local function BeginFishing(locationId)
    player:SelectLocation(locationId)
    if player:InventoryCount() >= INVENTORY_CAPACITY then
        toast = "背包满了，先去卖鱼吧"
        GoInventory()
        return
    end
    if not player:CanUseBait(player.equippedBait) then player.equippedBait = "worm" end
    local secretMode = player:IsSecretMode(locationId)
    if secretMode then
        local cost = GameData.locationById[locationId].secretCost
        if not player:Spend(cost) then
            toast = "金币不足，无法进入绝密模式"
            screen, rebuild = "locations", true
            return
        end
        toast = "绝密模式：-" .. cost .. " 金币，稀有鱼概率大幅提升"
    end
    session:SetConfig({
        rod = EnhancedRod(), line = LineDef(), hook = HookDef(), float = FloatDef(),
        bait = Bait(), location = GameData.locationById[locationId],
        shoal = math.random() < .5 and -.4 or .4,
        weather = Weather.GetCurrent(locationId), hour = Weather.BeijingHour(),
        secretMode = secretMode,
    })
    pointer, screen, rebuild = nil, "fishing", true
end

local function Cast()
    if not session:Cast() then return end
    local cfg = session.config
    cfg.hour, cfg.weather = Weather.BeijingHour(), Weather.GetCurrent(cfg.location.id)
    for _, ef in ipairs(GameData.eventFish) do
        if ef.locationId == cfg.location.id and cfg.hour >= ef.startHour and cfg.hour < ef.endHour then
            cfg.eventFish = ef
            break
        end
    end
    player:ConsumeBait(cfg.bait.id)
    player.seenTutorial = true
    SaveNow()
    rebuild = true
end

local function Hook()
    if session:Hook() then
        pointer = nil
        rebuild = true
    end
end

local function Down(e, node)
    if pointer or screen ~= "fishing" or e.isPrimary == false then return end
    local action = node.props.id == "rod-action"
    if session.phase == "idle" and action then session:Charge() end
    if session.phase == "biting" and action then Hook(); return end
    pointer = { id = e.pointerId, x = e.x, y = e.y, aim = session.aim, rod = session.rodX,
        node = node }
    if session.phase == "reeling" then
        session:Pull(true)
    end
end

local function Move(e, node)
    if not pointer or e.pointerId ~= pointer.id or node ~= pointer.node then return end
    local delta = (e.x - pointer.x) / math.max(100, UI.GetWidth() * 0.35)
    if session.phase == "reeling" then
        session:Pull(true, pointer.rod + delta)
    elseif session.phase == "biting" and pointer.y - e.y >= 30 then
        Hook()
    else
        session:Aim(pointer.aim - delta)
    end
end

local function Up(e, node)
    -- 快速上滑可能只收到起点和终点，抬手也要判定一次手势。
    if not pointer or pointer.id ~= e.pointerId or node ~= pointer.node then return end
    Move(e, node)
    if not pointer then return end
    pointer = nil
    if session.phase == "charging" then Cast() else session:Pull(false) end
end

local function Cancel(e)
    if e and (not pointer or pointer.id ~= e.pointerId) then return end
    pointer = nil
    session:CancelInput()
end

local function LeaveFishing()
    Cancel()
    session:Reset()
    GoLocations()
end

local function FinishFishing()
    pointer, catchPoster, newWeightRecord = nil, nil, false
    screen, rebuild = "result", true
    lastAchievements = {}
    if session.result ~= "caught" then return end
    local fish = session.fish
    local previousWeight = player:GetMaxWeight(fish.id)
    newWeightRecord = previousWeight > 0 and session.weight > previousWeight
    if CatchHighlight[fish.rarity] and GameData.fishById[fish.id] and not player.catchPosters[fish.id] then
        catchPoster = {
            fishId = fish.id, mutation = session.mutation, locationId = session.config.location.id,
            weight = session.weight, value = session.caughtValue, hour = session.config.hour,
            poseAim = session.aim, weatherId = session.config.weather.id, wasKnown = player:HasCaught(fish.id),
        }
        player.catchPosters[fish.id] = catchPoster
    end
    if GameData.fishById[fish.id] then player:RecordCaught(fish.id) end
    if fish.rarity == "legendary" or fish.rarity == "mythic" or fish.rarity == "secret" then
        player.caughtLegendary = true
    end
    player:RecordWeight(fish.id, session.weight)
    player:RecordMutation(fish.id, session.mutation)
    player:AddToInventory({
        fishId = fish.id, name = fish.name, rarity = fish.rarity,
        weight = session.weight, value = session.caughtValue, mutation = session.mutation,
    })
    lastAchievements = player:CheckAchievements()
    local collectionRewards = player:CheckCollectionRewards()
    if #collectionRewards > 0 then
        local total = 0
        for _, loc in ipairs(collectionRewards) do total = total + loc.completeReward end
        toast = "图鉴集齐！+" .. total .. " 金币"
    end
    Vibrate("medium")
    if FishTier(session.fish) >= 3 then VibrateBig() end
    SaveNow()
end

local function BuyOrEquipRod(id) player:BuyOrEquipRod(id); lastAchievements = player:CheckAchievements(); SaveNow(); rebuild = true end
local function EnhanceRod(id)
    if player:EnhanceRod(id) then
        lastAchievements = player:CheckAchievements()
        SaveNow(); rebuild = true
    end
end
local function BuyOrEquipLine(id) player:BuyOrEquipLine(id); SaveNow(); rebuild = true end
local function BuyOrEquipHook(id) player:BuyOrEquipHook(id); SaveNow(); rebuild = true end
local function BuyOrEquipFloat(id) player:BuyOrEquipFloat(id); SaveNow(); rebuild = true end
local function BuyBait(id)
    player:BuyBait(id, 1); SaveNow(); rebuild = true
end
local function SelectBait(id)
    if player:SelectBait(id) then SaveNow(); rebuild = true end
end

local function TryUnlockLocation(id)
    if player:UnlockLocation(id) then
        lastAchievements = player:CheckAchievements()
        SaveNow(); rebuild = true
    end
end

local function SellAll()
    local total = player:SellAll()
    if total > 0 then
        toast = "卖出 " .. total .. " 金币"
        lastAchievements = player:CheckAchievements()
        SaveNow()
        rebuild = true
    end
end

local function ShowFish(index)
    if player:AddToAquarium(index) then
        toast = "已放入水族箱"
        SaveNow(); rebuild = true
    else
        toast = "水族箱已满"
        rebuild = true
    end
end

local function SellOne(index)
    local value = player:SellFish(index)
    if value > 0 then
        toast = "卖出 " .. value .. " 金币"
        lastAchievements = player:CheckAchievements()
        SaveNow(); rebuild = true
    end
end

local function RemoveFish(index)
    if player:RemoveFromAquarium(index) then
        SaveNow(); rebuild = true
    end
end

local function ToggleVibration()
    player.vibration = not player.vibration
    SaveNow(); rebuild = true
end

local function EquipCard(def, owned, equipped, attrText, onAction)
    local status = equipped and "使用中" or (owned and "已拥有" or (def.cost .. " 金币"))
    local card = {
        Row({ Label(def.name, 14, C.ink, { fontWeight = "bold" }),
            Label(status, 10, equipped and C.accent or C.sub, { whiteSpace = "nowrap" }) }, 8),
        Label(def.desc, 10.5, C.sub, {}),
        Label(attrText, 10, C.sub, {}),
    }
    if not equipped then
        card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
            children = { Button(owned and "装 备" or "购 买", def.id, onAction, owned) } }
    end
    return UI.Panel { width = "100%", padding = 12, gap = 5,
        backgroundColor = equipped and C.paper2 or C.paper, borderWidth = 1,
        borderColor = equipped and C.accent or C.line, borderRadius = 3, children = card }
end

-- ===== 界面 =====

local function Home()
    return UI.Panel { width = "100%", gap = 12, children = {
        Label("FISHING · MASTER", 9, C.accent, { textAlign = "center", letterSpacing = 3 }),
        Row({ Label("钓鱼", 26, C.ink, { fontWeight = "bold", whiteSpace = "nowrap" }),
            Label("大师", 26, C.accent, { fontWeight = "bold", letterSpacing = 3, whiteSpace = "nowrap" }) }, 10,
            { justifyContent = "center", flexWrap = "wrap", marginBottom = 4 }),
        Label("金币 " .. player.coins, 16, C.accent, { textAlign = "center", fontWeight = "bold" }),
        Row({ Label("竿 · " .. Rod().name, 11, C.ink, { whiteSpace = "nowrap" }),
            Label("饵 · " .. Bait().name, 11, C.ink, { whiteSpace = "nowrap" }) }, 12,
            { justifyContent = "center", flexWrap = "wrap" }),
        Label("图鉴 " .. player:CaughtCount() .. " / " .. player:TotalFish() .. " · 背包 " .. player:InventoryCount() .. " / " .. INVENTORY_CAPACITY, 11, C.sub, { textAlign = "center" }),
        UI.Panel { width = "100%", marginTop = 6, children = { Button("去 钓 鱼", "go-fish", GoLocations) } },
        UI.Panel { width = "100%", children = { Button("背 包 卖 鱼", "go-inventory", GoInventory, true) } },
        UI.Panel { width = "100%", children = { Button("水 族 箱", "go-aquarium", GoAquarium, true) } },
        UI.Panel { width = "100%", children = { Button("商 店", "go-shop", GoShop, true) } },
        Row({
            UI.Panel { flexGrow = 1, children = { Button("图鉴", "go-collection", GoCollection, true) } },
            UI.Panel { flexGrow = 1, children = { Button("成就", "go-achievements", GoAchievements, true) } },
        }, 8),
        Row({
            UI.Panel { flexGrow = 1, children = { Button("记录", "go-records", GoRecords, true) } },
            UI.Panel { flexGrow = 1, children = { Button("设置", "go-settings", GoSettings, true) } },
        }, 8),
        toast and Label(toast, 10.5, C.accent, { textAlign = "center", marginTop = 4 }) or nil,
    } }
end

local function Locations()
    local children = { Label("选择钓点", 18, C.ink, { fontWeight = "bold", textAlign = "center" }) }
    for _, loc in ipairs(GameData.locations) do
        local unlocked = player:IsLocationUnlocked(loc.id)
        local selected = player.selectedLocation == loc.id and unlocked
        local weather = Weather.GetCurrent(loc.id)
        local card = {
            Row({ Label(loc.name, 15, C.ink, { fontWeight = "bold", whiteSpace = "nowrap" }),
                selected and Label("当前", 10, C.accent, { whiteSpace = "nowrap" }) or Label(weather.name, 10, C.sub, { whiteSpace = "nowrap" }) }, 8),
            Label(loc.desc, 10.5, C.sub, {}),
        }
        if unlocked then
            local secret = player:IsSecretMode(loc.id)
            card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                children = { Button(secret and ("绝密模式 ON · " .. loc.secretCost .. " 金币/次") or "绝密模式 OFF",
                    "secret-" .. loc.id, function()
                        player:ToggleSecretMode(loc.id)
                        local now = player:IsSecretMode(loc.id)
                        toast = now
                            and ("已开启绝密模式：" .. loc.name .. " · " .. loc.secretCost .. " 金币/次，稀有鱼概率大幅提升")
                            or ("已关闭绝密模式：" .. loc.name)
                        SaveNow(); rebuild = true
                    end, not secret) } }
            card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                children = { Button("进入钓鱼", "go-" .. loc.id, function() BeginFishing(loc.id) end) } }
        else
            card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                children = { Button("解锁 · " .. loc.unlockCost .. " 金币", "unlock-" .. loc.id, function() TryUnlockLocation(loc.id) end, true) } }
        end
        children[#children + 1] = UI.Panel { width = "100%", padding = 14, gap = 6,
            backgroundColor = C.paper2, borderWidth = 1, borderColor = C.line, borderRadius = 3, children = card }
    end
    if toast then
        children[#children + 1] = Label(toast, 10.5, C.accent, { textAlign = "center", marginTop = 2 })
    end
    children[#children + 1] = UI.Panel { width = "100%", marginTop = 4, children = { Button("返 回", "back-home", GoHome, true) } }
    return UI.Panel { width = "100%", gap = 10, children = children }
end

local SHOP_TABS = {
    { key = "rod", label = "钓竿" }, { key = "line", label = "鱼线" }, { key = "hook", label = "鱼钩" },
    { key = "float", label = "浮标" }, { key = "bait", label = "鱼饵" },
}

local function ShopTab(label, tab)
    local active = shopTab == tab
    return UI.Button {
        text = label, height = 38, flexGrow = 1, flexShrink = 0,
        fontSize = 11, fontWeight = "bold", borderWidth = 1, borderColor = C.line, borderRadius = 3,
        backgroundColor = active and C.ink or C.paper2, textColor = active and C.paper or C.sub,
        onClick = function() fishingAudio:Click(); shopTab = tab; rebuild = true end,
    }
end

local function Shop()
    local children = {
        Label("商店", 18, C.ink, { fontWeight = "bold", textAlign = "center" }),
        Label("金币 " .. player.coins, 14, C.accent, { textAlign = "center", fontWeight = "bold" }),
        Row({ ShopTab("钓竿", "rod"), ShopTab("鱼线", "line"), ShopTab("鱼钩", "hook") }, 6),
        Row({ ShopTab("浮标", "float"), ShopTab("鱼饵", "bait") }, 6),
    }
    if shopTab == "rod" then
        for _, def in ipairs(GameData.rods) do
            local owned = player:OwnsRod(def.id)
            local equipped = player.equippedRod == def.id
            local enhance = player:GetRodEnhance(def.id)
            local status = equipped and "使用中" or (owned and "已拥有" or (def.cost .. " 金币"))
            local card = {
                Row({ Label(def.name, 14, C.ink, { fontWeight = "bold" }),
                    Label(status, 10, equipped and C.accent or C.sub, { whiteSpace = "nowrap" }) }, 8),
                Label(def.desc, 10.5, C.sub, {}),
                Label("绿区 +" .. math.floor(def.zoneBonus * 100) .. "% · 鱼线 " .. def.tensionMax .. " · 运气 +" .. def.luck, 10, C.sub, {}),
            }
            if owned then
                card[#card + 1] = Label("强化 +" .. enhance .. " / " .. GameData.maxEnhance, 11, enhance > 0 and C.accent or C.sub, {})
                if not equipped then
                    card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                        children = { Button("装 备", "rod-" .. def.id, function() BuyOrEquipRod(def.id) end, true) } }
                end
                if enhance < GameData.maxEnhance then
                    card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                        children = { Button("强 化 · " .. GameData.enhanceCost(enhance) .. " 金币", "enhance-" .. def.id, function() EnhanceRod(def.id) end, true) } }
                else
                    card[#card + 1] = Label("已满级", 10, C.green, { textAlign = "center" })
                end
            else
                card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                    children = { Button("购 买", "rod-" .. def.id, function() BuyOrEquipRod(def.id) end) } }
            end
            children[#children + 1] = UI.Panel { width = "100%", padding = 12, gap = 5,
                backgroundColor = equipped and C.paper2 or C.paper, borderWidth = 1,
                borderColor = equipped and C.accent or C.line, borderRadius = 3, children = card }
        end
    elseif shopTab == "line" then
        for _, def in ipairs(GameData.lines) do
            children[#children + 1] = EquipCard(def, player:OwnsLine(def.id), player.equippedLine == def.id,
                "鱼线张力 +" .. def.tensionBonus, function() BuyOrEquipLine(def.id) end)
        end
    elseif shopTab == "hook" then
        for _, def in ipairs(GameData.hooks) do
            children[#children + 1] = EquipCard(def, player:OwnsHook(def.id), player.equippedHook == def.id,
                "运气 +" .. def.luck, function() BuyOrEquipHook(def.id) end)
        end
    elseif shopTab == "float" then
        for _, def in ipairs(GameData.floats) do
            children[#children + 1] = EquipCard(def, player:OwnsFloat(def.id), player.equippedFloat == def.id,
                "咬钩窗口 +" .. def.biteBonus .. " 秒", function() BuyOrEquipFloat(def.id) end)
        end
    else
        for _, def in ipairs(GameData.baits) do
            local amount = player:BaitAmount(def.id)
            local equipped = player.equippedBait == def.id
            local amountText = def.id == "worm" and "不限量" or ("剩余 " .. amount)
            local status = equipped and "使用中" or amountText
            local card = {
                Row({ Label(def.name, 14, C.ink, { fontWeight = "bold" }),
                    Label(status, 10, equipped and C.accent or C.sub, { whiteSpace = "nowrap" }) }, 8),
                Label(def.desc, 10.5, C.sub, {}),
                Label("运气 +" .. def.luck .. " · 等待 -" .. math.floor(def.waitReduce * 100) .. "% · 每钓一次消耗 1 个", 10, C.sub, {}),
            }
            if not equipped then
                local label = (amount > 0) and "装 备" or "购 买 " .. def.cost .. " 金币"
                card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                    children = { Button(label, "bait-" .. def.id,
                        function() if amount > 0 then SelectBait(def.id) else BuyBait(def.id) end end, amount > 0) } }
            end
            children[#children + 1] = UI.Panel { width = "100%", padding = 12, gap = 5,
                backgroundColor = equipped and C.paper2 or C.paper, borderWidth = 1,
                borderColor = equipped and C.accent or C.line, borderRadius = 3, children = card }
        end
    end
    children[#children + 1] = UI.Panel { width = "100%", marginTop = 4, children = { Button("返 回", "back-home", GoHome, true) } }
    return UI.Panel { width = "100%", gap = 10, children = children }
end

local function Collection()
    local children = {
        Label("图鉴", 18, C.ink, { fontWeight = "bold", textAlign = "center" }),
        Label("已发现 " .. player:CaughtCount() .. " / " .. player:TotalFish() .. " 种 · 灰色剪影是还没钓到的鱼", 10.5, C.sub, { textAlign = "center" }),
    }
    for _, loc in ipairs(GameData.locations) do
        local caught = player:LocationCaughtCount(loc.id)
        local total = #loc.fish
        local complete = player:IsCollectionComplete(loc.id)
        local claimed = player:HasClaimedCollectionReward(loc.id)
        local titleRow = {
            Label(loc.name, 13, C.ink, { fontWeight = "bold", whiteSpace = "nowrap" }),
            Label(caught .. "/" .. total, 11, complete and C.green or C.sub, { whiteSpace = "nowrap" }),
        }
        if claimed then
            titleRow[#titleRow + 1] = Label("已领奖", 10, C.green, { whiteSpace = "nowrap" })
        elseif complete then
            titleRow[#titleRow + 1] = Label("集齐 +" .. loc.completeReward, 10, C.accent, { whiteSpace = "nowrap" })
        end
        children[#children + 1] = Row(titleRow, 8)
        -- 每行 2 张卡片
        for i = 1, #loc.fish, 2 do
            local rowCards = {}
            for j = i, math.min(i + 1, #loc.fish) do
                local entry = loc.fish[j]
                local fish = GameData.fishById[entry.id]
                local has = player:HasCaught(fish.id)
                local cardChildren
                if has then
                    local maxW = player:GetMaxWeight(fish.id)
                    local mutation = player:GetBestMutation(fish.id)
                    local mutName = (mutation ~= "normal" and GameData.mutationById[mutation]) and GameData.mutationById[mutation].name or nil
                    cardChildren = {
                        FishThumb { fishId = fish.id, mutation = mutation, width = "100%", height = 64, flexShrink = 0 },
                        Label(fish.name, 12, C.ink, { fontWeight = "bold", textAlign = "center", whiteSpace = "nowrap" }),
                        Label(GameData.rarityLabel[fish.rarity], 9.5, RARITY_COLOR[fish.rarity], { textAlign = "center", whiteSpace = "nowrap" }),
                        Label("最大 " .. maxW .. " 斤 · " .. fish.value .. " 金币", 9, C.sub, { textAlign = "center", whiteSpace = "nowrap" }),
                    }
                    if mutName then
                        cardChildren[#cardChildren + 1] = Label(mutName, 9, MUTATION_COLOR[mutation], { textAlign = "center", whiteSpace = "nowrap" })
                    end
                    if player.catchPosters[fish.id] then
                        cardChildren[#cardChildren + 1] = Button("渔获海报", "poster-" .. fish.id, function()
                            catchPoster, screen, rebuild = player.catchPosters[fish.id], "catch-poster", true
                        end, true)
                    end
                else
                    cardChildren = {
                        FishThumb { fishId = fish.id, locked = true, width = "100%", height = 64, flexShrink = 0 },
                        Label("未发现", 12, C.sub, { fontWeight = "bold", textAlign = "center", whiteSpace = "nowrap" }),
                        Label(GameData.rarityLabel[fish.rarity], 9.5, RARITY_COLOR[fish.rarity], { textAlign = "center", whiteSpace = "nowrap" }),
                    }
                end
                rowCards[#rowCards + 1] = UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, padding = 8, gap = 3,
                    backgroundColor = has and C.paper2 or C.paper, borderWidth = 1, borderColor = C.line, borderRadius = 4,
                    children = cardChildren }
            end
            if #rowCards == 1 then
                rowCards[2] = UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0 }
            end
            children[#children + 1] = Row(rowCards, 8, { alignItems = "stretch" })
        end
    end
    children[#children + 1] = UI.Panel { width = "100%", marginTop = 4, children = { Button("返 回", "back-home", GoHome, true) } }
    return UI.Panel { width = "100%", gap = 6, children = children }
end

local function Inventory()
    local children = {
        Label("背包", 18, C.ink, { fontWeight = "bold", textAlign = "center" }),
        Label("容量 " .. player:InventoryCount() .. " / " .. INVENTORY_CAPACITY .. " · 总价值 " .. player:InventoryValue() .. " 金币", 11, C.sub, { textAlign = "center" }),
    }
    for i, entry in ipairs(player.inventory) do
        local info = Row({
            Label(entry.name, 12, C.ink, { whiteSpace = "nowrap" }),
            Label(GameData.rarityLabel[entry.rarity] or "", 10, RARITY_COLOR[entry.rarity] or C.sub, { whiteSpace = "nowrap" }),
            Label(entry.weight .. " 斤", 10, C.sub, { whiteSpace = "nowrap" }),
            Label(entry.value .. " 金币", 10, C.accent, { whiteSpace = "nowrap" }),
        }, 8)
        local buttons = Row({
            UI.Panel { flexGrow = 1, children = { Button("展示", "show-" .. i, function() ShowFish(i) end, true) } },
            UI.Panel { flexGrow = 1, children = { Button("卖出", "sell-" .. i, function() SellOne(i) end, true) } },
        }, 8)
        children[#children + 1] = UI.Panel { width = "100%", padding = 12, gap = 8,
            backgroundColor = C.paper2, borderWidth = 1, borderColor = C.line, borderRadius = 3,
            children = { info, buttons } }
    end
    if player:InventoryCount() == 0 then
        children[#children + 1] = Label("背包还是空的，去钓鱼吧", 11, C.sub, { textAlign = "center", marginTop = 8 })
    end
    if player:InventoryCount() > 0 then
        children[#children + 1] = UI.Panel { width = "100%", marginTop = 6,
            children = { Button("全 部 卖 出", "sell-all", SellAll) } }
    end
    children[#children + 1] = UI.Panel { width = "100%", marginTop = 4, children = { Button("返 回", "back-home", GoHome, true) } }
    return UI.Panel { width = "100%", gap = 8, children = children }
end

local function AquariumScreen()
    local children = {
        Label("水族箱", 18, C.ink, { fontWeight = "bold", textAlign = "center" }),
        Label("展示 " .. player:AquariumCount() .. " / " .. PlayerState.AQUARIUM_CAPACITY, 11, C.sub, { textAlign = "center" }),
    }
    for i, entry in ipairs(player.aquarium) do
        local row = {
            Label(entry.name, 12, C.ink, { whiteSpace = "nowrap" }),
            Label(GameData.rarityLabel[entry.rarity] or "", 10, RARITY_COLOR[entry.rarity] or C.sub, { whiteSpace = "nowrap" }),
            Label(entry.weight .. " 斤", 10, C.sub, { whiteSpace = "nowrap" }),
        }
        if entry.mutation and entry.mutation ~= "normal" and GameData.mutationById[entry.mutation] then
            row[#row + 1] = Label(GameData.mutationById[entry.mutation].name, 10, MUTATION_COLOR[entry.mutation], { whiteSpace = "nowrap" })
        end
        children[#children + 1] = UI.Panel { width = "100%", padding = 12, gap = 8,
            backgroundColor = C.paper2, borderWidth = 1, borderColor = C.line, borderRadius = 3,
            children = { Row(row, 8), Button("放回背包", "remove-" .. i, function() RemoveFish(i) end, true) } }
    end
    if player:AquariumCount() == 0 then
        children[#children + 1] = Label("水族箱还是空的，把稀有鱼展示进来吧", 11, C.sub, { textAlign = "center", marginTop = 8 })
    end
    children[#children + 1] = UI.Panel { width = "100%", marginTop = 4, children = { Button("返 回", "back-home", GoHome, true) } }
    return UI.Panel { width = "100%", gap = 8, children = children }
end

local function Achievements()
    local children = {
        Label("成就", 18, C.ink, { fontWeight = "bold", textAlign = "center" }),
        Label("已达成 " .. player:AchievementCount() .. " / " .. #GameData.achievements, 11, C.sub, { textAlign = "center" }),
    }
    for _, ach in ipairs(GameData.achievements) do
        local unlocked = player:HasAchievement(ach.id)
        children[#children + 1] = Row({
            Label(unlocked and "✔" or "○", 12, unlocked and C.green or C.sub, { whiteSpace = "nowrap" }),
            Label(ach.name, 12, unlocked and C.ink or C.sub, { whiteSpace = "nowrap" }),
            Label(ach.desc, 10.5, unlocked and C.sub or C.sub, { whiteSpace = "nowrap" }),
            Label("+" .. ach.reward, 10, unlocked and C.accent or C.sub, { whiteSpace = "nowrap" }),
        }, 8)
    end
    children[#children + 1] = UI.Panel { width = "100%", marginTop = 4, children = { Button("返 回", "back-home", GoHome, true) } }
    return UI.Panel { width = "100%", gap = 6, children = children }
end

local function RecordsScreen()
    local children = {
        Label("我的记录", 18, C.ink, { fontWeight = "bold", textAlign = "center" }),
        Label("本机历史最佳成绩", 11, C.sub, { textAlign = "center" }),
    }
    local bestMutationName = "无"
    local bestRank = 0
    for _, mutationId in pairs(player.bestMutation) do
        local rank = GameData.mutationRank[mutationId] or 0
        if rank > bestRank and GameData.mutationById[mutationId] then
            bestRank = rank
            bestMutationName = GameData.mutationById[mutationId].name
        end
    end
    local records = {
        { "最大鱼", player.maxWeightEver .. " 斤" },
        { "图鉴完成", player:CaughtCount() .. " / " .. player:TotalFish() .. " 种" },
        { "累计金币", player.totalEarned .. " 金币" },
        { "成就达成", player:AchievementCount() .. " / " .. #GameData.achievements },
        { "最高变异", bestMutationName },
    }
    for _, record in ipairs(records) do
        children[#children + 1] = UI.Panel { width = "100%", padding = 14, gap = 4,
            backgroundColor = C.paper2, borderWidth = 1, borderColor = C.line, borderRadius = 3,
            children = { Label(record[1], 11, C.sub, {}), Label(record[2], 16, C.ink, { fontWeight = "bold" }) } }
    end
    children[#children + 1] = UI.Panel { width = "100%", marginTop = 4, children = { Button("返 回", "back-home", GoHome, true) } }
    return UI.Panel { width = "100%", gap = 8, children = children }
end

local function ApplyVolume()
    fishingAudio:SetVolume(player.volume, player.muted)
    SaveNow()
    rebuild = true
end

local function AdjustVolume(step)
    player:SetVolume(player.volume + step)
    ApplyVolume()
end

local function ToggleMute()
    if player.volume == 0 then player:SetVolume(10)
    else player.muted = not player.muted end
    ApplyVolume()
end

local function Settings()
    local silent = player.muted or player.volume == 0
    local level = silent and 0 or player.volume
    return UI.Panel { width = "100%", minHeight = 388, gap = 12, children = {
        Label("设置", 18, C.ink, { fontWeight = "bold", textAlign = "center" }),
        Row({ Label("游戏总音量", 14, C.ink, {whiteSpace="nowrap"}),
            Label(level .. "%", 15, C.ink, {id="volume-value",whiteSpace="nowrap",fontWeight="bold"}) }, 8,
            {justifyContent="space-between"}),
        Row({
            UI.Panel {width=76, children={Button("减 10","volume-down",function() AdjustVolume(-10) end,true)}},
            UI.Panel {height=10,flexGrow=1,flexBasis=0,borderRadius=5,backgroundColor=C.line,children={
                UI.Panel {width=level.."%",height=10,borderRadius=5,backgroundColor=C.green},
            }},
            UI.Panel {width=76, children={Button("加 10","volume-up",function() AdjustVolume(10) end,true)}},
        }, 12),
        Button(silent and "恢复声音" or "一键静音","toggle-mute",ToggleMute,true),
        Row({ Label("咬钩与捕获震动", 13, C.ink, { whiteSpace = "nowrap" }),
            Label(player.vibration and "开" or "关", 13, player.vibration and C.green or C.sub, { whiteSpace = "nowrap" }) }, 10,
            { justifyContent = "space-between" }),
        UI.Panel { width = "100%", children = { Button(player.vibration and "关 闭 震 动" or "开 启 震 动", "toggle-vibration", ToggleVibration, true) } },
        Label("存档会在钓鱼、买卖、解锁后自动保存", 10, C.sub, { textAlign = "center" }),
        UI.Panel { width = "100%", marginTop = 4, children = { Button("返 回", "back-home", GoHome, true) } },
    } }
end

local ivory, gold, navy = {255,250,226,255}, {255,193,87,255}, {9,38,53,232}
local function Hint()
    local phase = session.phase
    if phase == "idle" then return "左右滑动瞄准鱼群  ·  长按下方抛竿", "长按蓄力" end
    if phase == "charging" then
        return "松手抛出  ·  预计 " .. math.floor(5 + 25 * session.power + .5) .. " 米",
            math.floor(session.power * 100) .. "%  松手抛竿"
    end
    if phase == "casting" then return "抛竿中", session.distance .. " 米" end
    if phase == "waiting" then return "浮漂下沉时向上滑动提竿", "等待咬钩" end
    if phase == "biting" then return "有鱼咬钩！上滑或点按提竿", "立即提竿" end
    if session.straining then return "拉力过大！松开放线", "松手放线" end
    if session.tension < .1 then return "线快松了！按住收线", "按住收线" end
    local diff = session.fishX - session.rodX
    local dir = math.abs(diff) <= session:TrackingRange() and "已对准" or (diff < 0 and "向左拖" or "向右拖")
    return dir .. "  ·  按住收线，松开放线", session.holding and "收线中" or "按住收线"
end

local function Touch(props)
    props.onPointerDown, props.onPointerMove = Down, Move
    props.onPointerUp, props.onPointerCancel = Up, Cancel
    return UI.Panel(props)
end

local function Meter(id, title, tint)
    return Row({
        Label(title,12,ivory,{width=44}),
        UI.Panel {height=8,flexGrow=1,backgroundColor={255,255,255,58},borderRadius=4,children={
            UI.Panel {id=id,height=8,width="0%",backgroundColor=tint,borderRadius=4},
        }},
    }, 8, {pointerEvents="none"})
end

local function FishingOverlay()
    local cfg = session.config
    local idle = session.phase == "idle" or session.phase == "charging"
    local hint, action = Hint()
    local bottom = {}
    if session.phase == "reeling" then
        bottom[#bottom+1] = Meter("fish-energy","体力",{103,229,187,255})
        bottom[#bottom+1] = Meter("tension-bar","拉力",gold)
    elseif idle then
        bottom[#bottom+1] = Meter("power-bar","蓄力",gold)
    end
    bottom[#bottom+1] = Label(hint,14,ivory,{id="fishing-text",textAlign="center",pointerEvents="none"})
    bottom[#bottom+1] = Touch {
        id="rod-action", width="100%",height=58,alignItems="center",justifyContent="center",
        backgroundColor=gold,borderRadius=18,children={
            Label(action,19,navy,{id="action-text",width="100%",textAlign="center",fontWeight="bold",pointerEvents="none"}),
        },
    }
    local top = {
        UI.Panel {width=78,children={Button("返回","back-locations",LeaveFishing,true)}},
        Label(cfg.location.name .. "  ·  " .. cfg.weather.name,14,ivory,{flexGrow=1,flexBasis=0,textAlign="center",whiteSpace="nowrap",pointerEvents="none"}),
    }
    if idle then
        top[#top+1] = UI.Panel {width=120,children={
            Button("换饵 · " .. cfg.bait.name, "change-bait", function()
                if pointer then return end
                screen, rebuild = "bait", true
            end, true),
        }}
    else
        top[#top+1] = Label(cfg.bait.name .. "  " .. session.distance .. " 米",12,gold,{width=120,textAlign="center",pointerEvents="none"})
    end
    return UI.SafeAreaView {
        width="100%",height="100%",nativeMenuInset=true,padding=14,justifyContent="space-between",
        alignItems="center",pointerEvents="box-none",children={
            Row(top,6,{width="100%",maxWidth=500,padding=7,justifyContent="space-between",
                backgroundColor=navy,borderRadius=15,pointerEvents="box-none"}),
            UI.Panel {width="100%",maxWidth=460,padding=14,gap=8,backgroundColor=navy,
                borderRadius=22,children=bottom,pointerEvents="box-none"},
        },
    }
end

local function BaitPicker()
    local children = { Label("选择鱼饵",20,C.ink,{textAlign="center"}),
        Label("抛出后消耗 1 份，缺少的鱼饵可以在商店补充。",12,C.sub) }
    for _, bait in ipairs(GameData.baits) do
        local available = player:CanUseBait(bait.id)
        local amount = bait.id == "worm" and "不限量" or "剩余 " .. player:BaitAmount(bait.id)
        children[#children+1] = Button(bait.name .. " · " .. amount,"bait-" .. bait.id,function()
            if not available then return end
            SelectBait(bait.id)
            session.config.bait = Bait()
            screen = "fishing"
        end,not available)
        children[#children+1] = Label(bait.desc,11,C.sub)
    end
    children[#children+1] = Button("返回钓点","cancel-bait",function() screen,rebuild="fishing",true end,true)
    return UI.Panel {width="100%",minHeight=554,flexShrink=0,gap=8,children=children}
end

local danger = {255,99,73,255}
local safe = {103,229,187,255}

local function GripPrompt()
    local g = session.grip
    if session.phase == "jump" then return "没抓稳，鱼跳回水里了", "扑通！", danger end
    if g.feedback == "hit" then return "稳住了！", "命中", safe end
    if g.feedback == "miss" then return "手滑了，注意下一次", "错过", danger end
    if g.pause > 0 then return "准备接住它", "准备", gold end
    return "指针进入绿区时按下「稳住」", "稳住", gold
end

local function GripStatus()
    local g = session.grip
    return "命中 " .. g.hits .. " / " .. g.required .. "        失误 " .. g.misses .. " / " .. g.maxMisses
end

local function PressGrip(e)
    if screen ~= "grip" or e.isPrimary == false then return end
    local hit = session:Grip()
    if hit ~= nil then
        fishingAudio:Click()
        if not hit then Vibrate("light") end
    end
end

local function GripOverlay()
    local hint, action, tint = GripPrompt()
    local fish = session.fish
    local name = fish.name
    if session.mutation ~= "normal" then name = GameData.mutationById[session.mutation].name .. " " .. name end
    return UI.SafeAreaView {
        width="100%", height="100%", padding=15, nativeMenuInset=true,
        justifyContent="space-between", alignItems="center", children={
            UI.Panel { width="100%",maxWidth=460,backgroundColor=navy,borderRadius=16,padding=10,children={
                Label(name .. "  ·  " .. GameData.rarityLabel[fish.rarity],18,gold,{textAlign="center",fontWeight="bold"}),
                Label(session.weight .. " 斤    价值 " .. session.caughtValue .. " 金币",13,ivory,{textAlign="center"}),
            }},
            UI.Panel {width="100%",maxWidth=460,backgroundColor=navy,borderRadius=20,padding=15,gap=7,children={
                Label(GripStatus(),14,ivory,{id="grip-status",textAlign="center",fontWeight="bold"}),
                GripMeter(session),
                Label(hint,14,ivory,{id="grip-hint",textAlign="center"}),
                UI.Panel {id="grip-button",width="100%",height=55,borderRadius=15,justifyContent="center",
                    backgroundColor=tint,onPointerDown=PressGrip,children={
                        Label(action,19,navy,{id="grip-action",fontWeight="bold",textAlign="center",pointerEvents="none"}),
                    }},
            }},
        },
    }
end

local function CoinText(value)
    local digits = tostring(math.floor(value))
    return (digits:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")) .. " 金币"
end

local function PosterAmount()
    local reveal = math.max(0, math.min(1, (session.resultTime-.15)/.42))
    return CoinText(catchPoster.value * (1-(1-reveal)^3))
end

local function CatchPosterRoot(live)
    local entry = catchPoster
    local fish = GameData.fishById[entry.fishId]
    local location = GameData.locationById[entry.locationId]
    local theme = CatchHighlight[fish.rarity]
    local mutation = GameData.mutationById[entry.mutation]
    local name = (mutation and mutation.name .. " " or "") .. fish.name
    local weather = GameData.weathers[1]
    for _, candidate in ipairs(GameData.weathers) do
        if candidate.id == entry.weatherId then weather = candidate; break end
    end
    local pose = {
        config = {location=location, hour=entry.hour or 7, weather=weather},
        grip = {highlight=theme}, fish=fish, mutation=entry.mutation,
        aim=entry.poseAim or 0,
    }
    local dark = fish.rarity == "mythic" and {30, 9, 19, 248} or {35, 22, 13, 248}
    local actions
    if live then
        actions = Row({
            UI.Panel {flexGrow=1,flexBasis=0,children={Button("查看图鉴","catch-collection",GoCollection,true)}},
            UI.Panel {flexGrow=1,flexBasis=0,children={Button("再钓一竿","again-button",function()
                BeginFishing(location.id)
            end)}},
        })
    else
        actions = Button("返回图鉴","poster-back",GoCollection,true)
    end
    return UI.Panel {id="catch-poster",width="100%",height="100%",backgroundColor=dark,children={
        AnglerView(pose,true),
        UI.SafeAreaView {width="100%",height="100%",paddingHorizontal=16,paddingVertical=13,
            nativeMenuInset=true,alignItems="center",justifyContent="space-between",children={
                UI.Panel {width="100%",maxWidth=460,backgroundColor=dark,borderRadius=12,paddingHorizontal=13,paddingVertical=7,children={
                    Row({
                        Label(GameData.rarityLabel[fish.rarity],27,theme.accent,{width=104,fontWeight="bold"}),
                        Label(entry.wasKnown and "首次留影" or "首次捕获",12,ivory,{width=78,textAlign="right"}),
                    }, 10, {width="100%",justifyContent="space-between"}),
                }},
                UI.Panel {width="100%",maxWidth=460,padding=13,gap=7,backgroundColor=dark,borderRadius=16,
                    borderWidth=1,borderColor=theme.accent,children={
                    Label(name,25,ivory,{fontWeight="bold"}),
                    Row({
                        UI.Panel {flexGrow=1,flexBasis=0,children={
                            Label(location.name,13,ivory),
                            Label(string.format("%.2f 斤",entry.weight),17,ivory,{fontWeight="bold"}),
                        }},
                        UI.Panel {width=156,children={
                            Label("估值",12,ivory,{width="100%",textAlign="right"}),
                            Label(live and PosterAmount() or CoinText(entry.value),23,theme.accent,
                                {id="poster-value",width="100%",textAlign="right",fontWeight="bold"}),
                        }},
                    },8,{width="100%"}),
                    actions,
                    live and Label("海报已收录至图鉴",11,ivory) or nil,
                }},
            }},
    }}
end

local function FishingRoot()
    local children = { AnglerView(session) }
    if screen == "fishing" then
        children[2] = Touch {id="water-touch",position="absolute",left=0,right=0,top=0,bottom=0}
        children[3] = FishingOverlay()
    elseif screen == "grip" then
        local g = session.grip
        if g.age >= g.liftDuration then children[2] = GripOverlay() end
    else
        local fish = session.fish
        local caught = session.result == "caught"
        local title = session.result == "escaped" and "鱼脱钩了" or "鱼线断了"
        local detail = session.result == "escaped" and "别放松太久，及时按住收线" or "拉力变红时松一松，再继续收线"
        if session.result == "slipped" then
            title, detail = "鱼跳回水里了", "下次等指针进入绿区再按，失误 3 次就会跑掉"
        elseif caught then
            title = fish.name .. "  ·  " .. GameData.rarityLabel[fish.rarity]
            if session.mutation ~= "normal" then title = GameData.mutationById[session.mutation].name .. " " .. title end
            detail = session.weight .. " 斤  ·  " .. session.caughtValue .. " 金币  ·  已收入背包"
        end
        local info = {}
        local theme = caught and CatchHighlight[fish.rarity]
        local resultAccent = theme and theme.accent or gold
        if caught and FishTier(fish) >= 3 then
            local r = fish.rarity
            local slogan = theme and theme.caption or "秘藏巨物！"
            info[#info + 1] = Label(slogan, 30, resultAccent, { textAlign = "center", fontWeight = "bold" })
        end
        info[#info + 1] = Label(title, caught and FishTier(fish) >= 3 and 24 or 20, resultAccent, { textAlign = "center", fontWeight = "bold" })
        info[#info + 1] = Label(detail, 13, ivory, { textAlign = "center" })
        if #lastAchievements>0 then
            local names = {}
            for _,ach in ipairs(lastAchievements) do names[#names+1]=ach.name end
            info[#info+1] = Label("成就 · " .. table.concat(names,"、"),12,gold,{textAlign="center"})
        end
        if theme and newWeightRecord then
            info[#info+1] = Label("新重量纪录",13,resultAccent,{textAlign="center",fontWeight="bold"})
        end
        info[#info+1] = Row({
            UI.Panel {flexGrow=1,flexBasis=0,children={Button("去卖鱼","inventory-button",GoInventory,true)}},
            UI.Panel {flexGrow=1,flexBasis=0,children={Button("再钓一竿","again-button",function()
                BeginFishing(session.config.location.id)
            end,true)}},
        })
        children[#children+1] = UI.SafeAreaView {width="100%",height="100%",padding=16,
            justifyContent="space-between",alignItems="center",children={
                UI.Panel {width=94,alignSelf="flex-start",children={Button("返回","back-locations",LeaveFishing,true)}},
                UI.Panel {width="100%",maxWidth=460,padding=16,gap=9,backgroundColor=navy,borderRadius=20,children=info},
            }}
    end
    return UI.Panel {id="fish-root",width="100%",height="100%",backgroundColor=C.bg,children=children}
end

local function CreateUI()
    if screen == "catch-poster" or (screen == "result" and catchPoster) then
        root = CatchPosterRoot(screen == "result")
        UI.SetRoot(root,true)
        rebuild = false
        return
    end
    if screen == "fishing" or screen == "grip" or screen == "result" then
        root = FishingRoot()
        UI.SetRoot(root,true)
        lastHint,lastAction,rebuild = nil,nil,false
        return
    end
    local content
    if screen == "home" then content = Home()
    elseif screen == "locations" then content = Locations()
    elseif screen == "shop" then content = Shop()
    elseif screen == "collection" then content = Collection()
    elseif screen == "inventory" then content = Inventory()
    elseif screen == "aquarium" then content = AquariumScreen()
    elseif screen == "achievements" then content = Achievements()
    elseif screen == "records" then content = RecordsScreen()
    elseif screen == "settings" then content = Settings()
    elseif screen == "bait" then content = BaitPicker() end

    local narrow = UI.GetWidth() < 550
    local insets = UI.GetSafeAreaInsets()
    local minPageHeight = math.max(0, UI.GetHeight() - insets.top - insets.bottom - 24)
    root = UI.Panel {
        id = "fish-root", width = "100%", height = "100%", backgroundColor = C.bg, pointerEvents = "box-none",
        children = { UI.SafeAreaView {
            width = "100%", height = "100%", nativeMenuInset = true, paddingHorizontal = 12, paddingVertical = 12,
            children = { UI.ScrollView {
                id = "page-scroll", width = "100%", flexGrow = 1, flexShrink = 1, flexBasis = 0,
                scrollY = true, scrollX = false, showScrollbar = true, bounces = false,
                children = { UI.Panel {
                    width = "100%", minHeight = minPageHeight, alignItems = "center", justifyContent = "center",
                    paddingVertical = narrow and 12 or 24,
                    children = { UI.Panel {
                        id = "paper-card", width = "100%", maxWidth = 400,
                        paddingHorizontal = narrow and 22 or 32, paddingVertical = narrow and 26 or 36,
                        backgroundColor = C.paper, borderWidth = 1, borderColor = C.line, borderRadius = 4,
                        boxShadow = {{ x = 0, y = 2, blur = 0, color = C.line }, { x = 0, y = 12, blur = 24, color = {26, 48, 74, 40} }},
                        children = { content },
                    } },
                } },
            } },
        } },
    }
    UI.SetRoot(root, true)
    rebuild = false
end

function Start()
    graphics.windowTitle = "钓鱼大师 · 第一人称"
    input.mouseMode = MM_ABSOLUTE
    input.mouseVisible = true
    math.randomseed(os.time())
    UI.Init({
        theme = "default-taptap", scale = UI.Scale.DEFAULT,
        fonts = {{ family = "sans", weights = { normal = "Fonts/MiSans-Regular.ttf", bold = cache:Exists("Fonts/MiSans-Bold.ttf") and "Fonts/MiSans-Bold.ttf" or "Fonts/MiSans-Regular.ttf" } }},
    })
    audioScene = Scene()
    fishingAudio = FishingAudio.New(audioScene:CreateChild("SFX"))
    SaveLoad.Load(player)
    fishingAudio:SetVolume(player.volume, player.muted)
    lastWidth, lastHeight = UI.GetWidth(), UI.GetHeight()
    CreateUI()
    SubscribeToEvent("Update", "HandleUpdate")
    print("[Fishing] 钓鱼大师已就绪：场地 " .. #GameData.locations .. "，鱼种 " .. #GameData.fish
        .. "，装备/饵/成就/排行榜/存档已接入")
end

local function UpdateMeter(id, value, tint)
    local node = root:FindById(id)
    if node then
        local pct = math.floor(math.min(1,value)*100)
        if node.lastPct == pct and node.lastTint == tint then return end
        node.lastPct, node.lastTint = pct, tint
        node:SetStyle({ width=pct.."%", backgroundColor=tint })
    end
end


function HandleUpdate(eventType, eventData)
    local dt = math.min(.1, math.max(0,eventData:GetFloat("TimeStep")))
    if screen == "fishing" or screen == "grip" then
        local phase = session.phase
        local g = session.grip
        local showingLift = phase == "grip" and g.age < g.liftDuration
        session:Tick(dt)
        if showingLift and g.age >= g.liftDuration then rebuild = true end
        if phase == "waiting" and session.phase == "biting" then
            if FishTier(session.fish) >= 3 then VibrateBig() else Vibrate("light") end
        end
        if phase == "reeling" and session.phase == "grip" then
            pointer, screen, rebuild = nil, "grip", true
        elseif session.phase == "result" then
            FinishFishing()
        end
    end
    if screen == "result" then session.resultTime = session.resultTime + dt end
    fishingAudio:Update(dt, screen, session)
    if not rebuild and (screen == "fishing" or screen == "grip" or screen == "result") then
        local view = root:FindById("angler-view")
        view.clock = (view.clock + dt) % 3600
        if screen == "result" and catchPoster then
            if session.resultTime <= .57 + dt then root:FindById("poster-value"):SetText(PosterAmount()) end
        elseif screen == "grip" and root:FindById("grip-meter") then
            local hint, action, tint = GripPrompt()
            if hint ~= lastHint then
                root:FindById("grip-hint"):SetText(hint)
                root:FindById("grip-status"):SetText(GripStatus())
                root:FindById("grip-action"):SetText(action)
                root:FindById("grip-button"):SetStyle({backgroundColor=tint})
                lastHint = hint
            end
        elseif screen == "fishing" then
            local hint,action = Hint()
            if hint ~= lastHint then
                root:FindById("fishing-text"):SetText(hint)
                root:FindById("rod-action"):SetStyle({backgroundColor=session.straining and danger or gold})
                lastHint = hint
            end
            if action ~= lastAction then
                root:FindById("action-text"):SetText(action)
                lastAction = action
            end
            if session.phase == "reeling" then
                UpdateMeter("fish-energy",session.stamina/session.fish.stamina,safe)
                UpdateMeter("tension-bar",session.tension,session.straining and danger or gold)
            else
                UpdateMeter("power-bar",session.power,gold)
            end
        end
    end
    local width, height = UI.GetWidth(), UI.GetHeight()
    if math.abs(width - lastWidth) > 1 or math.abs(height - lastHeight) > 1 then
        lastWidth, lastHeight = width, height
        Cancel()
        rebuild = true
    end
    if rebuild then CreateUI() end
end

function Stop()
    UnsubscribeFromAllEvents()
    fishingAudio:Stop()
    fishingAudio, audioScene = nil, nil
    UI.Shutdown()
    root = nil
    print("[Fishing] 已释放界面")
end
