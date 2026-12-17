-- 纯 UI 组件：Label / Row / Button / FishThumb / Slot / CampButton / EquipCard / Meter
-- 只依赖 UI 库、FishPortraits 与 Theme，不依赖业务状态。
-- Button 的点击音效由 main.lua 在音频初始化后注入：Widgets.clickSound = function() ... end
local UI = require("urhox-libs/UI")
local FishPortraits = require("FishPortraits")
local Theme = require("ui/Theme")
local C = Theme.C

local Widgets = {}

Widgets.clickSound = function() end

function Widgets.Label(text, size, color, extra)
    local props = {
        text = text, fontSize = size or 12, fontColor = color or C.ink,
        whiteSpace = "normal", wordBreak = "break-word", lineHeight = 1.5,
        flexShrink = 0, minWidth = 0,
    }
    for key, value in pairs(extra or {}) do props[key] = value end
    return UI.Label(props)
end

function Widgets.Row(children, gap, extra)
    local props = { flexDirection = "row", alignItems = "center", gap = gap or 8, children = children }
    for key, value in pairs(extra or {}) do props[key] = value end
    return UI.Panel(props)
end

function Widgets.Button(text, id, action, ghost)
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
            Widgets.clickSound()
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
function Widgets.FishBrush(vg, locked)
    local p = {}
    function p.poly(c, x, y, ...)
        nvgBeginPath(vg)
        nvgMoveTo(vg, x, y)
        for i = 1, select("#", ...), 2 do
            local u, v = select(i, ...)
            nvgLineTo(vg, u, v)
        end
        nvgClosePath(vg)
        nvgFillColor(vg, ThumbColor(locked and 0x98A5A6 or c))
        nvgFill(vg)
    end
    function p.oval(c, a, x, y, w, h)
        nvgBeginPath(vg)
        nvgEllipse(vg, x, y, w, h)
        nvgFillColor(vg, ThumbColor(locked and 0x98A5A6 or c, a))
        nvgFill(vg)
    end
    return p
end

local FishThumb = UI.Widget:Extend("FishThumb")
function Widgets.FishThumb(props)
    local thumb = FishThumb(props)
    -- 自定义字段不会自动成为 Widget 成员。每张卡片单独保留鱼种和变异。
    thumb.fishId, thumb.mutation, thumb.locked = props.fishId, props.mutation or "normal", props.locked
    return thumb
end

function FishThumb:Render(vg)
    local l = self:GetAbsoluteLayout()
    -- ScrollView 用画布变换滚动内容，布局坐标不包含滚动偏移。
    local scroll = UI.GetRoot():FindById("page-scroll")
    local y = l.y - (scroll and scroll.state.scrollY or 0)
    if l.w <= 0 or l.h <= 0 or y + l.h < 0 or y > UI.GetHeight() then return end
    if not self.model then
        self.model = FishPortraits.Pose(FishPortraits.NewModel(self.fishId, self.mutation), 0)
    end
    nvgSave(vg)
    nvgTranslate(vg, l.x + l.w / 2, l.y + l.h / 2)
    local scale = math.min(l.w / 176, l.h / 104) * 0.92
    nvgScale(vg, scale, scale)
    nvgTranslate(vg, -80, -46)
    FishPortraits.Draw(Widgets.FishBrush(vg, self.locked), self.model)
    nvgRestore(vg)
end

function Widgets.Slot(node)
    return UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, children = { node } }
end

function Widgets.CampButton(text, id, action, primary)
    local b = Widgets.Button(text, id, action, true)
    b:SetStyle({
        borderRadius = 12, borderWidth = 1, borderColor = primary and Theme.gold or {98, 154, 157, 160},
        backgroundColor = primary and Theme.gold or {27, 70, 84, 255}, textColor = primary and C.ink or Theme.ivory,
        fontSize = primary and 16 or 14, letterSpacing = 1,
    })
    return b
end

function Widgets.EquipCard(def, owned, equipped, attrText, onAction)
    local status = equipped and "使用中" or (owned and "已拥有" or (def.cost .. " 金币"))
    local card = {
        Widgets.Row({ Widgets.Label(def.name, 14, C.ink, { fontWeight = "bold" }),
            Widgets.Label(status, 10, equipped and C.accent or C.sub, { whiteSpace = "nowrap" }) }, 8),
        Widgets.Label(def.desc, 10.5, C.sub, {}),
        Widgets.Label(attrText, 10, C.sub, {}),
    }
    if not equipped then
        card[#card + 1] = UI.Panel { width = "100%", marginTop = 4,
            children = { Widgets.Button(owned and "装 备" or "购 买", def.id, onAction, owned) } }
    end
    return UI.Panel { width = "100%", padding = 12, gap = 5,
        backgroundColor = equipped and C.paper2 or C.paper, borderWidth = 1,
        borderColor = equipped and C.accent or C.line, borderRadius = 3, children = card }
end

function Widgets.Meter(id, title, tint)
    return Widgets.Row({
        Widgets.Label(title, 12, Theme.ivory, { width = 44 }),
        UI.Panel { height = 8, flexGrow = 1, backgroundColor = {255, 255, 255, 58}, borderRadius = 4, children = {
            UI.Panel { id = id, height = 8, width = "0%", backgroundColor = tint, borderRadius = 4 },
        } },
    }, 8, { pointerEvents = "none" })
end

return Widgets
