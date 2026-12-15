-- 钓鱼游戏入口。基于 urhox-libs/UI 构建界面，FishingSession 承载单局规则，
-- PlayerState 承载金币/装备/图鉴，GameData 提供场地、鱼类、钓竿、鱼饵数据。
local UI = require("urhox-libs/UI")
local GameData = require("GameData")
local PlayerState = require("PlayerState")
local FishingSession = require("FishingSession")

local C = {
    bg = {26, 48, 74, 255},
    water = {38, 88, 132, 255},
    paper = {247, 243, 232, 255},
    paper2 = {240, 235, 221, 255},
    ink = {32, 40, 48, 255},
    sub = {108, 118, 126, 255},
    line = {206, 200, 182, 255},
    accent = {214, 164, 52, 255},
    accentDim = {168, 128, 40, 255},
    green = {84, 150, 104, 255},
    red = {196, 82, 68, 255},
}

local RARITY_COLOR = {
    common = {130, 140, 130, 255},
    uncommon = {104, 160, 96, 255},
    rare = {88, 140, 190, 255},
    epic = {150, 96, 190, 255},
    legendary = {214, 164, 52, 255},
}

local player = PlayerState.New()
local session = FishingSession.New()
local root = nil
local screen = "home"
local shopTab = "rod"
local rebuild = false
local lastWidth, lastHeight = 0, 0
local lastBar = ""
local lastStamina = ""
local lastTension = ""
local lastFishingText = ""

---@param text string
---@param size? number
---@param color? table
---@param extra? table
local function Label(text, size, color, extra)
    local props = {
        text = text, fontSize = size or 12, fontColor = color or C.ink,
        whiteSpace = "normal", wordBreak = "break-word", lineHeight = 1.5,
        flexShrink = 0, minWidth = 0,
    }
    for key, value in pairs(extra or {}) do props[key] = value end
    return UI.Label(props)
end

---@param children Widget[]
---@param gap? number
---@param extra? table
local function Row(children, gap, extra)
    local props = { flexDirection = "row", alignItems = "center", gap = gap or 8, children = children }
    for key, value in pairs(extra or {}) do props[key] = value end
    return UI.Panel(props)
end

---@param text string
---@param id string
---@param action function
---@param ghost? boolean
local function Button(text, id, action, ghost)
    return UI.Button {
        id = id, text = text, width = "100%", height = 48, flexShrink = 0,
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

local function Rod()
    return GameData.rodById[player.equippedRod]
end

local function Bait()
    return GameData.baitById[player.equippedBait]
end

---@param bobber number 0..1
---@param zone number 0..1
---@param zoneSize number 绿区总占比
---@param width? number
local function RenderBar(bobber, zone, zoneSize, width)
    width = width or 20
    local half = zoneSize / 2
    local cells = {}
    for i = 0, width - 1 do
        local p = (i + 0.5) / width
        if math.abs(p - zone) <= half then
            cells[i + 1] = "="
        else
            cells[i + 1] = "-"
        end
    end
    local bi = math.floor(bobber * width) + 1
    if bi < 1 then bi = 1 elseif bi > width then bi = width end
    cells[bi] = "O"
    return "[" .. table.concat(cells) .. "]"
end

local function GoHome() screen = "home"; rebuild = true end
local function GoLocations() screen = "locations"; rebuild = true end
local function GoShop() screen = "shop"; shopTab = "rod"; rebuild = true end
local function GoCollection() screen = "collection"; rebuild = true end

local function BeginFishing(locationId)
    player:SelectLocation(locationId)
    local location = GameData.locationById[locationId]
    session:SetConfig({
        rod = Rod(),
        bait = Bait(),
        location = location,
    })
    if session:Start() then
        lastBar, lastStamina, lastTension, lastFishingText = "", "", "", ""
        screen = "fishing"
        rebuild = true
    end
end

local function DoHook()
    if session.phase ~= "biting" then return end
    if session:Hook() then
        lastBar, lastStamina, lastTension = "", "", ""
        screen = "reeling"
        rebuild = true
    end
end

local function DoReel()
    if screen ~= "reeling" then return end
    session:Reel()
    if session.phase == "result" then
        if session.result == "caught" then
            player:Earn(session.caughtValue)
            player:RecordCaught(session.fish.id)
        end
        screen = "result"
        rebuild = true
    end
end

local function TryUnlockLocation(id)
    if player:UnlockLocation(id) then
        rebuild = true
    end
end

local function BuyOrEquipRod(id)
    if player:OwnsRod(id) then
        player:EquipRod(id)
    else
        player:BuyRod(id)
    end
    rebuild = true
end

local function BuyOrEquipBait(id)
    if player:OwnsBait(id) then
        player:EquipBait(id)
    else
        player:BuyBait(id)
    end
    rebuild = true
end

local function Home()
    local rod = Rod()
    local bait = Bait()
    return UI.Panel { width = "100%", gap = 12, children = {
        Label("FISHING · MASTER", 9, C.accent, { textAlign = "center", letterSpacing = 3 }),
        Row({ Label("钓鱼", 26, C.ink, { fontWeight = "bold", whiteSpace = "nowrap" }),
            Label("大师", 26, C.accent, { fontWeight = "bold", letterSpacing = 3, whiteSpace = "nowrap" }) }, 10,
            { justifyContent = "center", flexWrap = "wrap", marginBottom = 4 }),
        Label("金币 " .. player.coins, 16, C.accent, { textAlign = "center", fontWeight = "bold" }),
        Row({ Label("竿 · " .. rod.name, 11, C.ink, { whiteSpace = "nowrap" }),
            Label("饵 · " .. bait.name, 11, C.ink, { whiteSpace = "nowrap" }) }, 12,
            { justifyContent = "center", flexWrap = "wrap" }),
        Label("图鉴 " .. player:CaughtCount() .. " / " .. player:TotalFish() .. " 种", 11, C.sub, { textAlign = "center" }),
        UI.Panel { width = "100%", marginTop = 8, children = { Button("去 钓 鱼", "go-fish", GoLocations) } },
        UI.Panel { width = "100%", children = { Button("商 店", "go-shop", GoShop, true) } },
        UI.Panel { width = "100%", children = { Button("图 鉴", "go-collection", GoCollection, true) } },
    } }
end

local function Locations()
    local children = { Label("选择钓点", 18, C.ink, { fontWeight = "bold", textAlign = "center" }) }
    for _, loc in ipairs(GameData.locations) do
        local unlocked = player:IsLocationUnlocked(loc.id)
        local selected = player.selectedLocation == loc.id and unlocked
        local cardChildren = {
            Row({ Label(loc.name, 15, C.ink, { fontWeight = "bold" }),
                selected and Label("当前", 10, C.accent, { whiteSpace = "nowrap" }) or nil }, 8),
            Label(loc.desc, 10.5, C.sub, {}),
        }
        -- 清理 nil（selected 为 false 时 Label(...) or nil 会引入 nil）
        local cleaned = {}
        for _, child in ipairs(cardChildren) do
            if child then cleaned[#cleaned + 1] = child end
        end
        if unlocked then
            cleaned[#cleaned + 1] = UI.Panel { width = "100%", marginTop = 4,
                children = { Button("进入钓鱼", "go-" .. loc.id, function() BeginFishing(loc.id) end) } }
        else
            cleaned[#cleaned + 1] = UI.Panel { width = "100%", marginTop = 4,
                children = { Button("解锁 · " .. loc.unlockCost .. " 金币", "unlock-" .. loc.id,
                    function() TryUnlockLocation(loc.id) end, true) } }
        end
        children[#children + 1] = UI.Panel { width = "100%", padding = 14, gap = 6,
            backgroundColor = C.paper2, borderWidth = 1, borderColor = C.line, borderRadius = 3,
            children = cleaned }
    end
    children[#children + 1] = UI.Panel { width = "100%", marginTop = 4, children = { Button("返 回", "back-home", GoHome, true) } }
    return UI.Panel { width = "100%", gap = 10, children = children }
end

local function ShopTab(label, tab)
    local active = shopTab == tab
    return UI.Button {
        text = label, height = 40, flexGrow = 1, flexShrink = 0,
        fontSize = 12, fontWeight = "bold",
        borderWidth = 1, borderColor = C.line, borderRadius = 3,
        backgroundColor = active and C.ink or C.paper2,
        textColor = active and C.paper or C.sub,
        onClick = function() shopTab = tab; rebuild = true end,
    }
end

local function Shop()
    local children = {
        Label("商店", 18, C.ink, { fontWeight = "bold", textAlign = "center" }),
        Label("金币 " .. player.coins, 14, C.accent, { textAlign = "center", fontWeight = "bold" }),
        Row({ ShopTab("钓竿", "rod"), ShopTab("鱼饵", "bait") }, 8),
    }
    if shopTab == "rod" then
        for _, rod in ipairs(GameData.rods) do
            local owned = player:OwnsRod(rod.id)
            local equipped = player.equippedRod == rod.id
            local statusText = equipped and "使用中" or (owned and "已拥有" or (rod.cost .. " 金币"))
            local card = { Row({ Label(rod.name, 14, C.ink, { fontWeight = "bold" }),
                Label(statusText, 10, equipped and C.accent or C.sub, { whiteSpace = "nowrap" }) }, 8) }
            card[#card + 1] = Label(rod.desc, 10.5, C.sub, {})
            card[#card + 1] = Label("绿区 +" .. math.floor(rod.zoneBonus * 100) .. "% · 鱼线 " .. rod.tensionMax
                .. " · 运气 +" .. rod.luck, 10, C.sub, {})
            if not equipped then
                local actionLabel = owned and "装 备" or "购 买"
                card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                    children = { Button(actionLabel, "rod-" .. rod.id, function() BuyOrEquipRod(rod.id) end, owned) } }
            end
            children[#children + 1] = UI.Panel { width = "100%", padding = 12, gap = 5,
                backgroundColor = equipped and C.paper2 or C.paper, borderWidth = 1,
                borderColor = equipped and C.accent or C.line, borderRadius = 3, children = card }
        end
    else
        for _, bait in ipairs(GameData.baits) do
            local owned = player:OwnsBait(bait.id)
            local equipped = player.equippedBait == bait.id
            local statusText = equipped and "使用中" or (owned and "已拥有" or (bait.cost .. " 金币"))
            local card = { Row({ Label(bait.name, 14, C.ink, { fontWeight = "bold" }),
                Label(statusText, 10, equipped and C.accent or C.sub, { whiteSpace = "nowrap" }) }, 8) }
            card[#card + 1] = Label(bait.desc, 10.5, C.sub, {})
            card[#card + 1] = Label("运气 +" .. bait.luck .. " · 等待 -" .. math.floor(bait.waitReduce * 100) .. "%",
                10, C.sub, {})
            if not equipped then
                local actionLabel = owned and "装 备" or "购 买"
                card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
                    children = { Button(actionLabel, "bait-" .. bait.id, function() BuyOrEquipBait(bait.id) end, owned) } }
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
        children[#children + 1] = Label(loc.name, 13, C.ink, { fontWeight = "bold", marginTop = 4 })
        for _, entry in ipairs(loc.fish) do
            local fish = GameData.fishById[entry.id]
            local caught = player:HasCaught(fish.id)
            if caught then
                children[#children + 1] = Row({
                    Label(fish.name, 12, C.ink, { whiteSpace = "nowrap" }),
                    Label(GameData.rarityLabel[fish.rarity], 10, RARITY_COLOR[fish.rarity], { whiteSpace = "nowrap" }),
                    Label("价值 " .. fish.value, 10, C.sub, { whiteSpace = "nowrap" }),
                }, 8)
            else
                children[#children + 1] = Label("？？？", 12, C.sub, {})
            end
        end
    end
    children[#children + 1] = UI.Panel { width = "100%", marginTop = 4, children = { Button("返 回", "back-home", GoHome, true) } }
    return UI.Panel { width = "100%", gap = 6, children = children }
end

local function Fishing()
    local location = session.config.location or GameData.locationById.lake
    local theme = location.theme or { bg = C.bg, water = C.water }
    return UI.Panel { width = "100%", gap = 10, children = {
        Label(location.name .. " · 钓鱼中", 16, C.ink, { fontWeight = "bold", textAlign = "center" }),
        UI.Panel {
            width = "100%", height = 120, justifyContent = "center", alignItems = "center",
            backgroundColor = theme.water, borderRadius = 4, borderWidth = 1, borderColor = C.line,
            children = { Label("浮 标", 20, {250, 250, 245, 255}, { id = "bobber-icon", letterSpacing = 2 }) },
        },
        Label("正在抛竿…", 12, C.sub, { id = "fishing-text", textAlign = "center" }),
        UI.Panel { width = "100%", marginTop = 6, children = { Button("收 线", "hook-button", DoHook) } },
        Label("有鱼咬钩时，尽快点击收线", 9.5, C.sub, { textAlign = "center" }),
    } }
end

local function Reeling()
    local fish = session.fish
    local rarity = fish and fish.rarity or "common"
    local rarityColor = RARITY_COLOR[rarity] or C.sub
    local rod = session.config.rod
    local zoneSize = fish and (fish.zoneSize * (1 + (rod and rod.zoneBonus or 0))) or 0.2
    local tensionMax = (rod and rod.tensionMax) or 5
    return UI.Panel { width = "100%", gap = 10, children = {
        Label("上钩了！", 12, C.sub, { textAlign = "center", letterSpacing = 2 }),
        Row({ Label(fish and fish.name or "?", 22, C.ink, { fontWeight = "bold", whiteSpace = "nowrap" }),
            Label(GameData.rarityLabel[rarity] or "", 11, rarityColor, { whiteSpace = "nowrap" }) }, 10,
            { justifyContent = "center", flexWrap = "wrap" }),
        Label(RenderBar(session.bobber, session.zone, zoneSize, 20), 16, C.ink,
            { id = "tension-bar", whiteSpace = "nowrap", textAlign = "center", letterSpacing = 1, marginTop = 6 }),
        Label("耐力 " .. session.stamina .. " / " .. (fish and fish.stamina or 0), 11, C.sub,
            { id = "stamina-text", textAlign = "center" }),
        Label("鱼线 " .. session.tension .. " / " .. tensionMax, 11, C.sub,
            { id = "tension-text", textAlign = "center" }),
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
        inner[#inner + 1] = Label("价值 +" .. session.caughtValue .. " 金币", 13, C.accent, { textAlign = "center" })
        inner[#inner + 1] = Label("图鉴 " .. player:CaughtCount() .. " / " .. player:TotalFish() .. " 种",
            10.5, C.sub, { textAlign = "center" })
    else
        inner[#inner + 1] = Label("换一种鱼饵或升级钓竿再试", 11, C.sub, { textAlign = "center" })
    end
    return UI.Panel { width = "100%", gap = 12, children = {
        Label(title, 20, titleColor, { textAlign = "center", fontWeight = "bold" }),
        UI.Panel { width = "100%", padding = 18, gap = 6, backgroundColor = C.paper2,
            borderWidth = 1, borderColor = C.line, borderRadius = 3, children = inner },
        UI.Panel { width = "100%", marginTop = 4,
            children = { Button("再 钓 一 竿", "again-button", function() BeginFishing(session.config.location.id) end) } },
        UI.Panel { width = "100%",
            children = { Button("换 个 钓 点", "locations-button", GoLocations, true) } },
    } }
end

local function CreateUI()
    local content
    if screen == "home" then content = Home()
    elseif screen == "locations" then content = Locations()
    elseif screen == "shop" then content = Shop()
    elseif screen == "collection" then content = Collection()
    elseif screen == "fishing" then content = Fishing()
    elseif screen == "reeling" then content = Reeling()
    else content = Result() end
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
    lastWidth, lastHeight = UI.GetWidth(), UI.GetHeight()
    CreateUI()
    SubscribeToEvent("Update", "HandleUpdate")
    print("[Fishing] 钓鱼大师已就绪：场地 " .. #GameData.locations .. "，鱼种 " .. #GameData.fish
        .. "，钓竿 " .. #GameData.rods .. "，鱼饵 " .. #GameData.baits)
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

    if screen == "fishing" and root then
        local text = FishingText()
        if text ~= lastFishingText then
            lastFishingText = text
            local label = root:FindById("fishing-text")
            if label then label:SetText(text) end
            local bobber = root:FindById("bobber-icon")
            if bobber then bobber:SetText(session.phase == "biting" and "！！！" or "浮 标") end
        end
    end

    if screen == "reeling" and root then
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
        local tensionMax = (rod and rod.tensionMax) or 5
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
