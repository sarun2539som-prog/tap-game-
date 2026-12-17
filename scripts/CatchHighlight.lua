-- 稀有渔获共用的镜头节奏和配色。
local CatchHighlight = {
    legendary = {
        duration = .8, accent = {255, 201, 96, 255}, light = 0xFFC960,
        shadow = 0x382113, burst = 0xFFE4A1, caption = "传说入手",
    },
    mythic = {
        duration = 1.2, accent = {255, 101, 118, 255}, light = 0xFF3457,
        shadow = 0x350B1D, burst = 0xFFBDC5, caption = "神话入手",
    },
    water = {light = 0xC3F1F5, burst = 0xEDFFFF},
    breakAt = .24,
    freezeAt = .58,
}

return CatchHighlight
