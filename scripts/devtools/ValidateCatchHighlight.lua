-- 单独验证传说、神话的出水和首钓海报流程。
local UI = require("urhox-libs/UI")
local GameData = require("GameData")
local PlayerState = require("PlayerState")
local SaveLoad = require("SaveLoad")
local V = _G.V

local function find(id)
    return UI.GetRoot():FindById(id)
end

local function click(id)
    local node = find(id)
    if V.assert(node ~= nil, "存在控件 " .. id) then node.props.onClick(node) end
end

local game
local function surface(id)
    game = find("angler-view").session
    game.random = function() return .5 end
    game.duel = id == "golden_koi"
    game.fish = GameData.fishById[id]
    game.phase = "reeling"
    local tick = game.Tick
    game.Tick = function(self)
        self.Tick = tick
        self:_surface()
    end
end

local function endLift()
    local g = game.grip
    g.age = g.highlight.duration - .002
    g.pause = .002
end

local function secure()
    local g = game.grip
    local button = find("grip-button")
    if not V.assert(button ~= nil, "出水结束后才显示稳鱼按钮") then return end
    for i = 1, g.required do
        g.cursor = g.target
        button.props.onPointerDown({isPrimary=true})
        if i < g.required then game:Tick(.39) end
    end
    g.pause = .002
end

V.atFrame(3,function()
    if find("angler-view") then click("back-locations") end
end)
V.atFrame(6,function()
    if find("back-home") then click("back-home") end
end)
V.atFrame(10,function() click("go-fish") end)
V.atFrame(15,function() click("go-lake") end)
V.atFrame(20,function() surface("golden_koi") end)
V.atFrame(23,function()
    V.assert(game.grip.highlight.duration == 1.2 and game.grip.highlight.accent[1] == 255
        and game.grip.highlight.accent[2] < 120, "神话鱼用红色和 1.2 秒出水")
    V.assert(not find("grip-button") and game:Grip() == nil, "出水期间不会误按稳鱼")
    game.grip.age, game.grip.pause = .59, .61
end)
V.atFrame(37,endLift)
V.atFrame(43,secure)
V.atFrame(48,function()
    V.assert(find("catch-poster") ~= nil, "首条黄金锦鲤成功后直接显示海报")
    local saved = PlayerState.New()
    V.assert(SaveLoad.Load(saved) and saved.catchPosters.golden_koi.value == game.caughtValue
        and saved.catchPosters.golden_koi.weight == game.weight, "海报记录实际重量和价值并可从存档读回")
end)
V.atFrame(93,function() click("catch-collection") end)
V.atFrame(98,function() click("poster-golden_koi") end)
V.atFrame(103,function()
    V.assert(find("catch-poster") ~= nil and find("poster-back") ~= nil, "图鉴可打开已收藏的海报")
    click("poster-back")
end)
V.atFrame(109,function() click("back-home") end)
V.atFrame(114,function() click("go-fish") end)
V.atFrame(119,function() click("go-lake") end)
V.atFrame(124,function() surface("golden_koi") end)
V.atFrame(129,endLift)
V.atFrame(135,secure)
V.atFrame(140,function()
    V.assert(not find("catch-poster") and find("again-button") ~= nil, "同种神话鱼再次钓获直接结算")
    click("again-button")
end)
V.atFrame(145,function() surface("koi") end)
V.atFrame(149,function()
    local theme = game.grip.highlight
    V.assert(theme.duration == .8 and theme.accent[2] > 185, "传说鱼用金色和 0.8 秒出水")
    game.grip.age, game.grip.pause = .57, .23
end)
V.atFrame(162,endLift)
V.atFrame(168,function()
    local g = game.grip
    for _=1,g.maxMisses do
        g.cursor = g.target < .5 and 1 or 0
        find("grip-button").props.onPointerDown({isPrimary=true})
        game:Tick(.39)
    end
    V.assert(game.phase == "jump", "稳鱼失误后鱼跳向水面")
    g.flight = 1.04
end)
V.atFrame(177,function()
    local saved = PlayerState.New()
    V.assert(game.result == "slipped" and not find("catch-poster"), "鱼跳回水里时没有海报")
    V.assert(SaveLoad.Load(saved) and saved.catchPosters.koi == nil, "失误不会写入收藏")
    click("again-button")
end)
V.atFrame(182,function() surface("koi") end)
V.atFrame(187,endLift)
V.atFrame(193,secure)
V.atFrame(205,function()
    V.assert(find("catch-poster") ~= nil, "首次稳住传说鱼也获得海报")
    local ordinary = require("FishingSession").New(game.config)
    ordinary.fish = GameData.fishById.crucian
    ordinary:_surface()
    V.assert(ordinary.grip.liftDuration == .55 and not ordinary.grip.highlight,
        "普通鱼会短暂提竿出水，不使用稀有鱼配色")
    V.finish()
end)
