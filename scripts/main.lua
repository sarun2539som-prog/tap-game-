-- 钓鱼游戏入口。基于 urhox-libs/UI 构建界面；FishingSession 承载单局规则，
-- PlayerState 承载进度，SaveLoad/Weather 提供存档、天气。
local UI = require("urhox-libs/UI")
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
    mythic = {214, 90, 60, 255}, secret = {190, 60, 190, 255},
}

local MUTATION_COLOR = {
    shiny = {120, 200, 220, 255}, giant = {220, 130, 60, 255},
    golden = {230, 190, 40, 255}, mythic = {200, 80, 200, 255},
}

-- 钓点 → 背景/波光图文件名
local LOCATION_BG = {
    lake = { bg = "lake_bg", glint = "lake_glint" },
    river = { bg = "river_bg", glint = "river_glint" },
    coast = { bg = "coast_bg", glint = "coast_glint" },
    deep_sea = { bg = "deep_sea_bg", glint = "deep_sea_glint" },
    swamp = { bg = "swamp_bg", glint = "swamp_glint" },
    ice_lake = { bg = "ice_bg", glint = "ice_glint" },
}

-- 鱼 id → 图文件名（60 种鱼全部精确映射）
local FISH_IMAGE_BY_ID = {
    crucian = "fish_crucian", carp = "fish_carp", koi = "fish_koi", golden_koi = "fish_golden_koi",
    grasscarp = "fish_grasscarp", bream = "fish_bream", blackcarp = "fish_blackcarp",
    silvercarp = "fish_silvercarp", mandarinfish = "fish_mandarinfish", softshell_turtle = "fish_softshell_turtle",
    whitebait = "fish_whitebait", gudgeon = "fish_gudgeon", opsariichthys = "fish_opsariichthys",
    bitterling = "fish_bitterling", bass = "fish_bass", culter = "fish_culter", catfish = "fish_catfish",
    snakehead = "fish_snakehead", giant_salamander = "fish_giant_salamander", river_spirit = "fish_river_spirit",
    sardine = "fish_sardine", herring = "fish_herring", flounder = "fish_flounder", sea_perch = "fish_sea_perch",
    sea_bream = "fish_sea_bream", grouper = "fish_grouper", spanish_mackerel = "fish_spanish_mackerel",
    tuna = "fish_tuna", sailfish = "fish_sailfish", mermaid = "fish_mermaid",
    lanternfish = "fish_lanternfish", krill = "fish_krill", octopus = "fish_octopus", jellyfish = "fish_jellyfish",
    sunfish = "fish_sunfish", manta_ray = "fish_manta_ray", shark = "fish_shark", giant_octopus = "fish_giant_octopus",
    giant_squid = "fish_giant_squid", leviathan = "fish_leviathan",
    loach = "fish_loach", ricefish = "fish_ricefish", swamp_eel = "fish_swamp_eel", bullfrog = "fish_bullfrog",
    mudskipper = "fish_mudskipper", water_snake = "fish_water_snake", giant_eel = "fish_giant_eel",
    alligator_gar = "fish_alligator_gar", swamp_dragon = "fish_swamp_dragon", bog_guardian = "fish_bog_guardian",
    arctic_char = "fish_arctic_char", whitefish = "fish_whitefish", grayling = "fish_grayling", burbot = "fish_burbot",
    salmon = "fish_salmon", trout = "fish_trout", pike = "fish_pike", sturgeon = "fish_sturgeon",
    ice_dragonfish = "fish_ice_dragonfish", frost_leviathan = "fish_frost_leviathan",
}
-- 稀有度 → 鱼图（兕底）
local FISH_IMAGE_BY_RARITY = {
    common = "fish_crucian", uncommon = "fish_carp", rare = "fish_koi",
    epic = "fish_koi", legendary = "fish_koi", mythic = "fish_golden_koi", secret = "fish_golden_koi",
}
local function FishImage(fish)
    if not fish then return "fish_crucian.png" end
    local name = FISH_IMAGE_BY_ID[fish.id] or FISH_IMAGE_BY_RARITY[fish.rarity] or "fish_crucian"
    return name .. ".png"
end

local INVENTORY_CAPACITY = 20

local player = PlayerState.New()
local session = FishingSession.New()
local root = nil
local screen = "home"
local shopTab = "rod"
local showTutorial = false
local lastAchievements = {}
local toast = nil
local rebuild = false
local waterTime = 0
local bobberPhase = ""
local fishAnimated = false
local catchAnimating = false
local lastWidth, lastHeight = 0, 0
local lastBar, lastStamina, lastTension, lastFishingText = "", "", "", ""
local lastPhase = "idle"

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
        onClick = action,
    }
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

-- 音效播放（独立音频场景 + SoundSource）
local sfxNode = nil
local function PlaySfx(name, gain)
    if not sfxNode then return end
    local src = sfxNode:CreateComponent("SoundSource")
    src.autoRemoveMode = REMOVE_COMPONENT
    src:Play(cache:GetResource("Sound", "audio/sfx/" .. name .. ".wav"), 0, gain or 0.8)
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

local function BeginFishing(locationId)
    player:SelectLocation(locationId)
    if player:InventoryCount() >= INVENTORY_CAPACITY then
        toast = "背包满了，先去卖鱼吧"
        screen = "inventory"
        rebuild = true
        return
    end
    if not player:CanUseBait(player.equippedBait) then
        player.equippedBait = "worm"
    end
    player:ConsumeBait(player.equippedBait)
    local location = GameData.locationById[locationId]
    local weather = Weather.GetCurrent(locationId)
    local eventFish = nil
    local hour = Weather.BeijingHour()
    for _, ef in ipairs(GameData.eventFish) do
        if ef.locationId == locationId and hour >= ef.startHour and hour < ef.endHour then
            eventFish = ef
            break
        end
    end
    showTutorial = not player.seenTutorial
    if showTutorial then player.seenTutorial = true; SaveNow() end
    session:SetConfig({
        rod = EnhancedRod(), line = LineDef(), hook = HookDef(), float = FloatDef(),
        bait = Bait(), location = location, weather = weather, eventFish = eventFish,
    })
    if session:Start() then
        lastBar, lastStamina, lastTension, lastFishingText = "", "", "", ""
        bobberPhase = ""
        screen = "fishing"
        rebuild = true
        PlaySfx("sfx_cast", 0.7)
    end
end

local function DoHook()
    if session.phase ~= "biting" then return end
    if session:Hook() then
        lastBar, lastStamina, lastTension = "", "", ""
        fishAnimated = false
        screen = "reeling"
        rebuild = true
        PlaySfx("sfx_reel", 0.7)
    end
end

local function PlayCatchAnimation()
    catchAnimating = true
    local fish = root and root:FindById("fish-sprite")
    local finish = function()
        -- 背包提示弹出
        local bag = root and root:FindById("bag-pop")
        if bag then
            bag:Animate({
                keyframes = {
                    [0] = { scale = 0.5, opacity = 0 },
                    [0.4] = { scale = 1.3, opacity = 1 },
                    [0.7] = { scale = 1.0, opacity = 1 },
                    [1] = { scale = 1.0, opacity = 1 },
                },
                duration = 0.4,
                onComplete = function()
                    catchAnimating = false
                    screen = "result"
                    rebuild = true
                end,
            })
        else
            catchAnimating = false
            screen = "result"
            rebuild = true
        end
    end
    if fish then
        fish:StopAnimation()
        fish:Animate({
            keyframes = {
                [0] = { translateY = 0, translateX = 0, rotate = 0, scale = 1, opacity = 1 },
                [0.15] = { translateY = -170, translateX = 40, rotate = -22, scale = 1.15, opacity = 1 },
                [0.4] = { translateY = -380, translateX = -25, rotate = 18, scale = 0.85, opacity = 1 },
                [0.65] = { translateY = -60, translateX = 15, rotate = 0, scale = 0.45, opacity = 1 },
                [1] = { translateY = 820, translateX = 0, rotate = 0, scale = 0.15, opacity = 0 },
            },
            duration = 1.3, easing = "easeInOut",
            onComplete = finish,
        })
    else
        finish()
    end
    -- 水花飞溅
    local splash = root and root:FindById("splash")
    if splash then
        splash:SetStyle({ opacity = 1 })
        local dirs = { { -38, -58 }, { 38, -58 }, { -58, -18 }, { 58, -18 }, { -28, 30 }, { 28, 30 } }
        for i, dir in ipairs(dirs) do
            local dot = splash:FindById("splash-dot-" .. i)
            if dot then
                dot:Animate({
                    keyframes = {
                        [0] = { translateX = 0, translateY = 0, opacity = 1, scale = 1 },
                        [0.6] = { translateX = dir[1], translateY = dir[2], opacity = 0.9, scale = 1.3 },
                        [1] = { translateX = dir[1] * 1.3, translateY = dir[2] * 1.3 + 30, opacity = 0, scale = 0.7 },
                    },
                    duration = 0.6, easing = "easeOut",
                })
            end
        end
    end
end

local function DoReel()
    if screen ~= "reeling" then return end
    session:Reel()
    if session.phase == "result" then
        if session.result == "caught" then
            local fish = session.fish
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
            PlaySfx("sfx_catch", 0.8)
            PlaySfx("sfx_splash", 0.7)
            SaveNow()
            PlayCatchAnimation()
        else
            screen = "result"
            rebuild = true
        end
    end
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
            Row({ Label(loc.name, 15, C.ink, { fontWeight = "bold" }),
                selected and Label("当前", 10, C.accent, { whiteSpace = "nowrap" }) or Label(weather.name, 10, C.sub, { whiteSpace = "nowrap" }) }, 8),
            Label(loc.desc, 10.5, C.sub, {}),
        }
        if unlocked then
            card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                children = { Button("进入钓鱼", "go-" .. loc.id, function() BeginFishing(loc.id) end) } }
        else
            card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                children = { Button("解锁 · " .. loc.unlockCost .. " 金币", "unlock-" .. loc.id, function() TryUnlockLocation(loc.id) end, true) } }
        end
        children[#children + 1] = UI.Panel { width = "100%", padding = 14, gap = 6,
            backgroundColor = C.paper2, borderWidth = 1, borderColor = C.line, borderRadius = 3, children = card }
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
        onClick = function() shopTab = tab; rebuild = true end,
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
        Label("已发现 " .. player:CaughtCount() .. " / " .. player:TotalFish() .. " 种", 11, C.sub, { textAlign = "center" }),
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
        for _, entry in ipairs(loc.fish) do
            local fish = GameData.fishById[entry.id]
            if player:HasCaught(fish.id) then
                local maxW = player:GetMaxWeight(fish.id)
                local mutation = player:GetBestMutation(fish.id)
                local row = {
                    Label(fish.name, 12, C.ink, { whiteSpace = "nowrap" }),
                    Label(GameData.rarityLabel[fish.rarity], 10, RARITY_COLOR[fish.rarity], { whiteSpace = "nowrap" }),
                    Label("最大 " .. maxW .. " 斤", 10, C.sub, { whiteSpace = "nowrap" }),
                }
                if mutation ~= "normal" and GameData.mutationById[mutation] then
                    row[#row + 1] = Label(GameData.mutationById[mutation].name, 10, MUTATION_COLOR[mutation], { whiteSpace = "nowrap" })
                end
                children[#children + 1] = Row(row, 8)
            else
                children[#children + 1] = Label("？？？", 12, C.sub, {})
            end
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

local function Settings()
    return UI.Panel { width = "100%", gap = 12, children = {
        Label("设置", 18, C.ink, { fontWeight = "bold", textAlign = "center" }),
        Row({ Label("咬钩与捕获震动", 13, C.ink, { whiteSpace = "nowrap" }),
            Label(player.vibration and "开" or "关", 13, player.vibration and C.green or C.sub, { whiteSpace = "nowrap" }) }, 10,
            { justifyContent = "space-between" }),
        UI.Panel { width = "100%", children = { Button(player.vibration and "关 闭 震 动" or "开 启 震 动", "toggle-vibration", ToggleVibration, true) } },
        Label("存档会在钓鱼、买卖、解锁后自动保存", 10, C.sub, { textAlign = "center" }),
        UI.Panel { width = "100%", marginTop = 4, children = { Button("返 回", "back-home", GoHome, true) } },
    } }
end

local function Fishing()
    local location = session.config.location or GameData.locationById.lake
    local weather = session.config.weather or GameData.weathers[1]
    local children = {}
    if showTutorial then
        children[#children + 1] = Label("首次钓鱼：浮标下沉出现「！」时，尽快点下方「收线」。", 10, C.accent, { textAlign = "center" })
    end
    children[#children + 1] = Label("正在抛竿…", 12, C.ink, { id = "fishing-text", textAlign = "center" })
    children[#children + 1] = UI.Panel { width = "100%", marginTop = 6, children = { Button("收 线", "hook-button", DoHook) } }
    children[#children + 1] = UI.Panel { width = "100%", children = { Button("返 回", "back-locations", GoLocations, true) } }
    children[#children + 1] = Label(location.name .. " · " .. weather.name, 10, C.sub, { textAlign = "center" })
    return UI.Panel { width = "100%", gap = 10, children = children }
end

local function RenderBar(bobber, zone, zoneSize, width)
    width = width or 20
    local half = zoneSize / 2
    local cells = {}
    for i = 0, width - 1 do
        local p = (i + 0.5) / width
        if math.abs(p - zone) <= half then cells[i + 1] = "=" else cells[i + 1] = "-" end
    end
    local bi = math.floor(bobber * width) + 1
    if bi < 1 then bi = 1 elseif bi > width then bi = width end
    cells[bi] = "O"
    return "[" .. table.concat(cells) .. "]"
end

local function Reeling()
    local fish = session.fish
    local rarity = fish and fish.rarity or "common"
    local rod = session.config.rod
    local line = session.config.line
    local zoneSize = fish and (fish.zoneSize * (1 + (rod and rod.zoneBonus or 0))) or 0.2
    local tensionMax = ((rod and rod.tensionMax) or 5) + ((line and line.tensionBonus) or 0)
    return UI.Panel { width = "100%", gap = 10, children = {
        Label("上钩了！", 12, C.sub, { textAlign = "center", letterSpacing = 2 }),
        Row({ Label(fish and fish.name or "?", 22, C.ink, { fontWeight = "bold", whiteSpace = "nowrap" }),
            Label(GameData.rarityLabel[rarity] or "", 11, RARITY_COLOR[rarity] or C.sub, { whiteSpace = "nowrap" }) }, 10,
            { justifyContent = "center", flexWrap = "wrap" }),
        Label(RenderBar(session.bobber, session.zone, zoneSize, 20), 16, C.ink,
            { id = "tension-bar", whiteSpace = "nowrap", textAlign = "center", letterSpacing = 1, marginTop = 6 }),
        Label("耐力 " .. session.stamina .. " / " .. (fish and fish.stamina or 0), 11, C.sub, { id = "stamina-text", textAlign = "center" }),
        Label("鱼线 " .. session.tension .. " / " .. tensionMax, 11, C.sub, { id = "tension-text", textAlign = "center" }),
        Label("鱼标 O 在绿色区域时点击收线，绿区会跳动", 10, C.sub, { textAlign = "center" }),
        UI.Panel { width = "100%", marginTop = 6, children = { Button("收 线", "reel-button", DoReel) } },
    } }
end

local function Result()
    local fish = session.fish
    local caught = session.result == "caught"
    local title = caught and "捕获成功！" or "鱼线断了"
    local titleColor = caught and C.green or C.red
    local inner = { Row({ Label(fish and fish.name or "?", 20, C.ink, { fontWeight = "bold" }),
        Label(GameData.rarityLabel[fish and fish.rarity or "common"], 11,
            RARITY_COLOR[fish and fish.rarity or "common"]) }, 10, { justifyContent = "center" }) }
    if caught then
        if session.mutation ~= "normal" then
            local mutation = GameData.mutationById[session.mutation]
            if mutation then
                inner[#inner + 1] = Label("变异 · " .. mutation.name, 12, MUTATION_COLOR[session.mutation] or C.accent,
                    { textAlign = "center", fontWeight = "bold" })
            end
        end
        inner[#inner + 1] = Label(session.weight .. " 斤 · 价值 " .. session.caughtValue .. " 金币", 13, C.accent, { textAlign = "center" })
        inner[#inner + 1] = Label("已放进背包（" .. player:InventoryCount() .. "/" .. INVENTORY_CAPACITY .. "）", 10.5, C.sub, { textAlign = "center" })
    else
        inner[#inner + 1] = Label("换鱼饵或升级装备再试", 11, C.sub, { textAlign = "center" })
    end
    local children = {
        Label(title, 20, titleColor, { textAlign = "center", fontWeight = "bold" }),
        UI.Panel { width = "100%", padding = 18, gap = 6, backgroundColor = C.paper2,
            borderWidth = 1, borderColor = C.line, borderRadius = 3, children = inner },
    }
    if #lastAchievements > 0 then
        local achNames = {}
        for _, ach in ipairs(lastAchievements) do achNames[#achNames + 1] = ach.name end
        children[#children + 1] = Label("成就达成：" .. table.concat(achNames, "、"), 11, C.accent, { textAlign = "center" })
    end
    children[#children + 1] = UI.Panel { width = "100%", marginTop = 4,
        children = { Button("再 钓 一 竿", "again-button", function() BeginFishing(session.config.location.id) end) } }
    children[#children + 1] = UI.Panel { width = "100%",
        children = { Button("去 卖 鱼", "inventory-button", GoInventory, true) } }
    return UI.Panel { width = "100%", gap = 12, children = children }
end

local function CreateUI()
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
    elseif screen == "fishing" then content = Fishing()
    elseif screen == "reeling" then content = Reeling()
    else content = Result() end

    -- 钓鱼/拉扯场景用完整背景 + 波光层（lighter 混合叠加在水面）
    if screen == "fishing" or screen == "reeling" then
        local locId = session.config.location and session.config.location.id or "lake"
        local locBg = LOCATION_BG[locId] or LOCATION_BG.lake
        local bgChildren = {
            UI.Panel { position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
                backgroundImage = "image/" .. locBg.bg .. ".jpg", backgroundFit = "cover" },
            UI.Panel { id = "glint-layer", position = "absolute", left = 0, right = 0, top = "40%", height = "45%",
                backgroundImage = "image/" .. locBg.glint .. ".jpg", backgroundFit = "cover", blendMode = "lighter", backgroundImageOpacity = 0.7 },
            UI.Panel { id = "bobber", position = "absolute", left = "50%", top = "44%", width = 30, height = 46,
                marginLeft = -15, opacity = 0,
                children = {
                    UI.Panel { position = "absolute", left = "50%", top = 0, width = 3, height = 20, marginLeft = -1.5, backgroundColor = {255, 255, 255, 255} },
                    UI.Panel { position = "absolute", left = 0, top = 16, width = 30, height = 30, borderRadius = 15,
                        backgroundColor = {220, 60, 50, 255}, borderWidth = 2, borderColor = {255, 255, 255, 255},
                        boxShadow = { x = 0, y = 2, blur = 8, color = {0, 0, 0, 90} } },
                } },
        }
        -- 拉扯场景显示鱼图（按稀有度选择代表图）
        if screen == "reeling" and session.fish then
            local fishImage = FishImage(session.fish)
            bgChildren[#bgChildren + 1] = UI.Panel {
                id = "fish-sprite", position = "absolute", left = "50%", top = "36%", width = 200, height = 130,
                marginLeft = -100, backgroundImage = "image/" .. fishImage, backgroundFit = "contain",
                opacity = 0, borderRadius = 12, backgroundColor = {255, 255, 255, 70 },
            }
            -- 水花（捕获时飞溅）
            bgChildren[#bgChildren + 1] = UI.Panel {
                id = "splash", position = "absolute", left = "50%", top = "42%", width = 0, height = 0,
                opacity = 0, pointerEvents = "none",
                children = {
                    UI.Panel { id = "splash-dot-1", position = "absolute", left = -4, top = -4, width = 9, height = 9, borderRadius = 4.5, backgroundColor = {255, 255, 255, 255} },
                    UI.Panel { id = "splash-dot-2", position = "absolute", left = -4, top = -4, width = 9, height = 9, borderRadius = 4.5, backgroundColor = {255, 255, 255, 255} },
                    UI.Panel { id = "splash-dot-3", position = "absolute", left = -4, top = -4, width = 9, height = 9, borderRadius = 4.5, backgroundColor = {255, 255, 255, 255} },
                    UI.Panel { id = "splash-dot-4", position = "absolute", left = -4, top = -4, width = 9, height = 9, borderRadius = 4.5, backgroundColor = {255, 255, 255, 255} },
                    UI.Panel { id = "splash-dot-5", position = "absolute", left = -4, top = -4, width = 9, height = 9, borderRadius = 4.5, backgroundColor = {255, 255, 255, 255} },
                    UI.Panel { id = "splash-dot-6", position = "absolute", left = -4, top = -4, width = 9, height = 9, borderRadius = 4.5, backgroundColor = {255, 255, 255, 255} },
                },
            }
            -- 背包提示（鱼落入时弹出）
            bgChildren[#bgChildren + 1] = UI.Panel {
                id = "bag-pop", position = "absolute", left = "50%", top = "78%", width = 220, height = 60,
                marginLeft = -110, opacity = 0, pointerEvents = "none",
                justifyContent = "center", alignItems = "center",
                children = { Label("收入背包！", 16, {255, 255, 255, 255}, { fontWeight = "bold", textShadow = { offsetX = 1, offsetY = 1, blur = 3, color = "#000000" } }) },
            }
        end
        bgChildren[#bgChildren + 1] = UI.SafeAreaView {
            width = "100%", height = "100%", nativeMenuInset = true, paddingHorizontal = 12, paddingVertical = 12,
            children = { UI.Panel {
                width = "100%", flexGrow = 1, justifyContent = "flex-end",
                children = { UI.Panel {
                    width = "100%", padding = 14, backgroundColor = {255, 255, 255, 215}, borderRadius = 8, borderWidth = 1, borderColor = C.line,
                    children = { content },
                } },
            } },
        }
        root = UI.Panel { id = "fish-root", width = "100%", height = "100%", backgroundColor = C.bg, children = bgChildren }
        UI.SetRoot(root, true)
        rebuild = false
        return
    end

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
    graphics.windowTitle = "钓鱼大师"
    input.mouseMode = MM_ABSOLUTE
    input.mouseVisible = true
    math.randomseed(os.time())
    UI.Init({
        theme = "default-taptap", scale = UI.Scale.DEFAULT,
        fonts = {{ family = "sans", weights = { normal = "Fonts/MiSans-Regular.ttf", bold = "Fonts/MiSans-Bold.ttf" } }},
    })
    local audioScene = Scene()
    sfxNode = audioScene:CreateChild("SFX")
    SaveLoad.Load(player)
    lastWidth, lastHeight = UI.GetWidth(), UI.GetHeight()
    CreateUI()
    SubscribeToEvent("Update", "HandleUpdate")
    print("[Fishing] 钓鱼大师已就绪：场地 " .. #GameData.locations .. "，鱼种 " .. #GameData.fish
        .. "，装备/饵/成就/排行榜/存档已接入")
end

local function FishingText()
    if session.phase == "casting" then return "正在抛竿…" end
    if session.phase == "waiting" then return "浮标漂浮，等待鱼儿上钩…" end
    if session.phase == "biting" then return "！！！有鱼咬钩，快收线！" end
    return ""
end

function HandleUpdate(eventType, eventData)
    local dt = math.max(0, eventData:GetFloat("TimeStep"))
    session:Tick(dt)

    -- 波光层动画（水平漂移 + 轻微起伏，模拟水面波光）
    waterTime = waterTime + dt
    if (screen == "fishing" or screen == "reeling") and root then
        local glint = root:FindById("glint-layer")
        if glint then
            glint:SetStyle({ translateX = math.sin(waterTime * 0.8) * 20, translateY = math.sin(waterTime * 2.5) * 4 })
        end
    end

    -- 咬钩瞬间震动 + 音效
    if lastPhase == "waiting" and session.phase == "biting" then
        Vibrate("light")
        PlaySfx("sfx_bite", 0.8)
    end
    lastPhase = session.phase

    if screen == "fishing" and root then
        local text = FishingText()
        if text ~= lastFishingText then
            lastFishingText = text
            local label = root:FindById("fishing-text")
            if label then label:SetText(text) end
        end
        -- 浮标动作动画：按阶段切换 抛竿飞入 / 等待漂浮 / 咬钩下沉
        local bobber = root:FindById("bobber")
        if bobber and session.phase ~= bobberPhase then
            bobberPhase = session.phase
            bobber:StopAnimation()
            if session.phase == "casting" then
                bobber:Animate({
                    keyframes = { [0] = { translateY = -520, opacity = 0 }, [0.7] = { translateY = 0, opacity = 1 }, [1] = { translateY = 6, opacity = 1 } },
                    duration = 1.0, easing = "easeIn", fillMode = "forwards",
                })
            elseif session.phase == "waiting" then
                bobber:Animate({
                    keyframes = { [0] = { translateY = 0 }, [0.5] = { translateY = -6 }, [1] = { translateY = 0 } },
                    duration = 2.2, easing = "easeInOut", loop = true,
                })
            elseif session.phase == "biting" then
                bobber:Animate({
                    keyframes = { [0] = { translateY = 0 }, [0.2] = { translateY = 24 }, [0.4] = { translateY = -6 }, [0.6] = { translateY = 16 }, [1] = { translateY = 0 } },
                    duration = 0.5, loop = true,
                })
            end
        end
    end

    if screen == "reeling" and root then
        -- 鱼挣扎摆动动画（进入拉扯后触发一次）
        local fishSprite = root:FindById("fish-sprite")
        if fishSprite and not fishAnimated then
            fishAnimated = true
            fishSprite:SetStyle({ opacity = 1 })
            fishSprite:Animate({
                keyframes = {
                    [0] = { translateX = -18, rotate = -7, translateY = 0 },
                    [0.25] = { translateX = 18, rotate = 7, translateY = -9 },
                    [0.5] = { translateX = -18, rotate = -7, translateY = 0 },
                    [0.75] = { translateX = 18, rotate = 7, translateY = -9 },
                    [1] = { translateX = -18, rotate = -7, translateY = 0 },
                },
                duration = 1.2, loop = true, easing = "easeInOut",
            })
        end
        local fish = session.fish
        local rod = session.config.rod
        local zoneSize = fish and (fish.zoneSize * (1 + (rod and rod.zoneBonus or 0))) or 0.2
        local bar = RenderBar(session.bobber, session.zone, zoneSize, 20)
        if bar ~= lastBar then
            lastBar = bar
            local node = root:FindById("tension-bar")
            if node then node:SetText(bar) end
        end
        local staminaText = "耐力 " .. session.stamina .. " / " .. (fish and fish.stamina or 0)
        if staminaText ~= lastStamina then
            lastStamina = staminaText
            local node = root:FindById("stamina-text")
            if node then node:SetText(staminaText) end
        end
        local line = session.config.line
        local tensionMax = ((rod and rod.tensionMax) or 5) + ((line and line.tensionBonus) or 0)
        local tensionText = "鱼线 " .. session.tension .. " / " .. tensionMax
        if tensionText ~= lastTension then
            lastTension = tensionText
            local node = root:FindById("tension-text")
            if node then node:SetText(tensionText) end
        end
    end

    local width, height = UI.GetWidth(), UI.GetHeight()
    if math.abs(width - lastWidth) > 1 or math.abs(height - lastHeight) > 1 then
        lastWidth, lastHeight = width, height
        rebuild = true
    end
    if rebuild then CreateUI() end
end

function Stop()
    UnsubscribeFromAllEvents()
    UI.Shutdown()
    root = nil
    print("[Fishing] 已释放界面")
end
