-- 读单局的实际判定范围，确保游标与按键使用相同的数值。
local UI = require("urhox-libs/UI")
local Meter = UI.Widget:Extend("GripMeter")
local function box(vg, x, y, w, h, r, color)
    nvgBeginPath(vg)
    nvgRoundedRect(vg,x,y,w,h,r)
    nvgFillColor(vg,color)
    nvgFill(vg)
end

function Meter:Render(vg)
    local l = self:GetAbsoluteLayout()
    if l.w < 24 or l.h <= 0 then return end
    local g = self.session.grip
    local w = l.w-16
    local x = w*g.cursor
    local green = nvgRGBA(95,232,173,255)
    local amber = nvgRGBA(255,192,74,255)
    local danger = nvgRGBA(255,111,82,255)
    local white = nvgRGBA(255,252,223,255)
    local track = nvgRGBA(64,98,111,255)
    local ink = nvgRGBA(7,32,45,255)
    local cursor = g.feedback=="miss" and danger or g.feedback=="hit" and green or white
    nvgSave(vg)
    nvgTranslate(vg,l.x+8,l.y)
    box(vg,-5,12,w+10,32,10,ink)
    box(vg,0,17,w,22,6,track)
    local left = (g.target-g.width/2)*w
    box(vg,left,14,w*g.width,28,5,green)
    box(vg,left+3,17,w*g.width-6,22,3,nvgRGBA(23,153,112,255))
    for i=1,39 do
        local h = i%5==0 and 10 or 5
        box(vg,i*w/40-.6,39-h,1.2,h,0,nvgRGBA(255,255,255,119))
    end
    box(vg,x-3.5,8,7,38,3,ink)
    box(vg,x-2,7,4,39,2,cursor)
    nvgBeginPath(vg)
    nvgMoveTo(vg,x-8,2)
    nvgLineTo(vg,x+8,2)
    nvgLineTo(vg,x,14)
    nvgClosePath(vg)
    nvgFillColor(vg,cursor)
    nvgFill(vg)
    local width = (w-6*(g.required-1))/g.required
    for i=1,g.required do
        box(vg,(i-1)*(width+6),52,width,6,3,i<=g.hits and amber or track)
    end
    nvgRestore(vg)
end

return function(session)
    local meter=Meter { id="grip-meter", width="100%", height=62, flexShrink=0, pointerEvents="none" }
    meter.session=session
    return meter
end
