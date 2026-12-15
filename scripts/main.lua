-- 钓鱼游戏入口。基于 urhox-libs/UI 构建 UI 树，FishingSession 承载纯规则。
-- 核心循环：抛竿 -> 等待 -> 咬钩（限时收线）-> 拉扯（鱼标命中绿区）-> 捕获/断线。
local UI = require("urhox-libs/UI")
local FishData = require("FishData")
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
    rare = {88, 140, 190, 255},
    legendary = {214, 164, 52, 255},
}

local session = FishingSession.New()
local root = nil
local screen = "home"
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
        id = id, text = text, width = "100%", height = 52, flexShrink = 0,
        fontSize = 12, fontWeight = "bold", letterSpacing = 3,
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

-- 把鱼标位置和绿区渲染成等宽字符张力条，便于用 SetText 逐帧刷新。
---@param bobber number 0..1
---@param zone number 0..1 绿区中心
---@param zoneSize number 绿区高度占比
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

local function StartCast()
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
        screen = "result"
        rebuild = true
    end
end

local function Home()
    return UI.Panel { width = "100%", gap = 12, children = {
        Label("FISHING · MASTER", 9, C.accent, { textAlign = "center", letterSpacing = 3 }),
        Row({ Label("钓鱼", 26, C.ink, { fontWeight = "bold", whiteSpace = "nowrap" }),
            Label("大师", 26, C.accent, { fontWeight = "bold", letterSpacing = 3, whiteSpace = "nowrap" }) }, 10,
            { justifyContent = "center", flexWrap = "wrap", marginBottom = 4 }),
        Label("抛竿，等鱼上钩，看准绿区收线", 11, C.sub, { textAlign = "center" }),
        Label("普通 · 稀有 · 传说 三种稀有度，越稀有越难钓", 10.5, C.sub, { textAlign = "center" }),
        Label("已捕获 " .. session:CaughtSpeciesCount() .. " / " .. #FishData.list .. " 种鱼", 11, C.ink,
            { textAlign = "center", marginTop = 6 }),
        UI.Panel { width = "100%", marginTop = 12, children = { Button("开 始 钓 鱼", "start-cast", StartCast) } },
        Label("单机休闲小游戏 · 无广告", 9, C.sub, { textAlign = "center", marginTop = 10 }),
    } }
end

local function Fishing()
    return UI.Panel { width = "100%", gap = 10, children = {
        Label("钓鱼中", 18, C.ink, { id = "fishing-title", fontWeight = "bold", textAlign = "center", letterSpacing = 2 }),
        UI.Panel {
            width = "100%", height = 120, justifyContent = "center", alignItems = "center",
            backgroundColor = C.water, borderRadius = 4, borderWidth = 1, borderColor = C.line,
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
    return UI.Panel { width = "100%", gap = 10, children = {
        Label("上钩了！", 12, C.sub, { textAlign = "center", letterSpacing = 2 }),
        Row({ Label(fish and fish.name or "?", 22, C.ink, { fontWeight = "bold", whiteSpace = "nowrap" }),
            Label(FishData.rarityLabel[rarity] or "", 11, rarityColor, { whiteSpace = "nowrap" }) }, 10,
            { justifyContent = "center", flexWrap = "wrap" }),
        Label(RenderBar(session.bobber, session.zone, fish and fish.zoneSize or 0.2, 20), 16, C.ink,
            { id = "tension-bar", whiteSpace = "nowrap", textAlign = "center", letterSpacing = 1, marginTop = 6 }),
        Label("耐力 " .. session.stamina .. " / " .. (fish and fish.stamina or 0), 11, C.sub,
            { id = "stamina-text", textAlign = "center" }),
        Label("鱼线 " .. session.tension .. " / 5", 11, C.sub,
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
        Label(FishData.rarityLabel[fish and fish.rarity or "common"], 11,
            RARITY_COLOR[fish and fish.rarity or "common"]) }, 10, { justifyContent = "center" }) }
    if caught then
        inner[#inner + 1] = Label("价值 +" .. fish.value, 13, C.accent, { textAlign = "center" })
        inner[#inner + 1] = Label("已捕获 " .. session:CaughtSpeciesCount() .. " / " .. #FishData.list .. " 种",
            10.5, C.sub, { textAlign = "center" })
    else
        inner[#inner + 1] = Label("换一条鱼再试一次", 11, C.sub, { textAlign = "center" })
    end
    return UI.Panel { width = "100%", gap = 12, children = {
        Label(title, 20, titleColor, { textAlign = "center", fontWeight = "bold" }),
        UI.Panel { width = "100%", padding = 18, gap = 6, backgroundColor = C.paper2,
            borderWidth = 1, borderColor = C.line, borderRadius = 3, children = inner },
        UI.Panel { width = "100%", marginTop = 4, children = { Button("再 钓 一 竿", "again-button", StartCast) } },
        UI.Panel { width = "100%", children = { Button("返 回 首 页", "home-button", function() screen = "home"; rebuild = true end, true) } },
    } }
end

local function CreateUI()
    local content = screen == "home" and Home() or (screen == "fishing" and Fishing() or (screen == "reeling" and Reeling() or Result()))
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
    print("[Fishing] 钓鱼大师已就绪，单机，鱼种 " .. #FishData.list .. "，无广告/存档")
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

    -- 咬钩或错过咬钩时，状态文案与浮标提示需刷新
    if screen == "fishing" and root then
        local text = FishingText()
        if text ~= lastFishingText then
            lastFishingText = text
            local label = root:FindById("fishing-text")
            if label then label:SetText(text) end
            local bobber = root:FindById("bobber-icon")
            if bobber then
                bobber:SetText(session.phase == "biting" and "！！！" or "浮 标")
            end
        end
    end

    if screen == "reeling" and root then
        local fish = session.fish
        local bar = RenderBar(session.bobber, session.zone, fish and fish.zoneSize or 0.2, 20)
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
        local tensionText = "鱼线 " .. session.tension .. " / 5"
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
