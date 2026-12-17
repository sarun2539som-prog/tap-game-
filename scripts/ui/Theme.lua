-- 全局主题：颜色与常量（纯数据，无依赖）
local CatchHighlight = require("CatchHighlight")

local Theme = {
    C = {
        bg = {26, 48, 74, 255}, water = {38, 88, 132, 255},
        paper = {247, 243, 232, 255}, paper2 = {240, 235, 221, 255},
        ink = {32, 40, 48, 255}, sub = {108, 118, 126, 255}, line = {206, 200, 182, 255},
        accent = {214, 164, 52, 255}, accentDim = {168, 128, 40, 255},
        green = {84, 150, 104, 255}, red = {196, 82, 68, 255},
    },
    RARITY_COLOR = {
        common = {130, 140, 130, 255}, uncommon = {104, 160, 96, 255},
        rare = {88, 140, 190, 255}, epic = {150, 96, 190, 255}, legendary = {214, 164, 52, 255},
        mythic = CatchHighlight.mythic.accent, secret = {190, 60, 190, 255},
    },
    MUTATION_COLOR = {
        shiny = {120, 200, 220, 255}, giant = {220, 130, 60, 255},
        golden = {230, 190, 40, 255}, mythic = {200, 80, 200, 255},
    },
    INVENTORY_CAPACITY = 20,
    -- 钓鱼/结算界面专用色
    ivory = {255, 250, 226, 255},
    gold = {255, 193, 87, 255},
    navy = {9, 38, 53, 232},
    danger = {255, 99, 73, 255},
    safe = {103, 229, 187, 255},
    amber = {255, 192, 74, 255},
}
return Theme
