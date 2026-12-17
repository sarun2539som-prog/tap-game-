local UI = require("urhox-libs/UI")
local Portraits = require("FishPortraits")
local Widgets = require("ui/Widgets")
local Tank = UI.Widget:Extend("Aquarium")
local sin, cos, pi = math.sin, math.cos, math.pi

local function tint(rgb, alpha)
    return nvgRGBA(rgb >> 16, rgb >> 8 & 255, rgb & 255, alpha or 255)
end

local function gradient(vg, w, y, bottom, topColor, bottomColor)
    nvgBeginPath(vg)
    nvgRect(vg, 0, y, w, bottom-y)
    nvgFillPaint(vg, nvgLinearGradient(vg, 0, y, 0, bottom, tint(topColor), tint(bottomColor)))
    nvgFill(vg)
end

local function rock(p, x, y, radius, height)
    local left, right = x-radius, x+radius
    local peak, ridge = y-height, y-height*.55
    p.poly(0x153C57, left,y, left+radius*.24,ridge, x,peak, right,ridge, right,y)
    p.poly(0x448796, left+radius*.24,ridge, x,peak, x+radius*.66,peak+height*.17, x+radius*.1,ridge)
    p.poly(0x265E75, x+radius*.1,ridge, x+radius*.66,peak+height*.17, right,ridge, right,y)
    p.poly(0x1C4C67, left,y, left+radius*.24,ridge, x+radius*.1,ridge, x+radius*.5,y)
end

local function grass(p, x, y, length, t, light, dark)
    for i=-3,3 do
        local height = length*(1-.14*math.abs(i))*(.9+.12*sin(i*7+x))
        local lean = i*height*.15
        local tip = x+lean+sin(t*1.3+i+x)*height*.08
        local mid = x+lean*.28+cos(t+i)*height*.04
        local width = math.min(8, height*.1)
        p.poly(dark, x,y, mid-width,y-height*.4, tip,y-height, mid,y-height*.48)
        p.poly(light, x,y, mid,y-height*.48, tip,y-height, mid+width,y-height*.34)
    end
end

local function scenery(vg, p, h, t)
    gradient(vg,400,0,h*.45,0x65E2DC,0x137AA1)
    gradient(vg,400,h*.45-1,h,0x137AA1,0x082C4B)
    -- 光柱和水面折射
    for i=0,7 do
        local x = i*71-65+10*sin(t*.35+i)
        nvgBeginPath(vg)
        nvgMoveTo(vg,x,0)
        nvgLineTo(vg,x+16+i%3*17,0)
        nvgLineTo(vg,x-40,h*.8)
        nvgLineTo(vg,x-160,h*.8)
        nvgClosePath(vg)
        nvgFillPaint(vg,nvgLinearGradient(vg,0,0,0,h*.8,tint(0xE1FFF0,48),tint(0xB7FFFF,0)))
        nvgFill(vg)
    end
    for i=1,48 do
        local x = (i*139+t*6)%480-40
        local y = 4+(i*23%47)^2*.018+sin(t*1.3+i)*2
        p.oval(0xDBFFF8, i%3==0 and 132 or 66, x,y, 6+i%8*3, .9)
    end
    for i=0,10 do
        local x = i*42
        grass(p,x,h*.92,h*(.1+.14*cos(i)^2),t*.65,0x166580,0x135777)
    end
    for i=0,7 do
        rock(p,i*65,h*.93,44,30+cos(i*3)*12+math.abs(i-3)*14)
    end
    gradient(vg,400,h*.91,h,0x90C8BA,0x477E8D)
    for i=1,62 do
        local x, y = i*137%400, h*(.918+.075*(i*19%61)/61)
        p.oval(i%3==0 and 0xF9E0AD or 0x1C5668,132,x,y,2+i%5,1+i%3*.5)
    end
    for i=0,1 do
        local edge, dir = i*400, 1-2*i
        grass(p,edge+dir*40,h*.94,h*(.28+i*.07),t,0x49C997,0x158A82)
        rock(p,edge+dir*15,h*.975,60,65)
        grass(p,edge+dir*78,h*.98,65,t,0xF99870,0xC55460)
        grass(p,edge+dir*21,h,80,t,0x9DD960,0x309E7B)
        rock(p,edge+dir*117,h,29,21)
        grass(p,edge+dir*142,h,33,t,0x56CBA0,0x277D80)
    end
    for i=1,32 do
        local f = (t*(.045+i%5*.009)+i*.618)%1
        local x = (i%2==0 and 80 or 328)+sin(i*8)*22+sin(t*1.3+i)*6
        local y, r = h*(.89-.9*f), 1.2+i%4
        nvgBeginPath(vg)
        nvgEllipse(vg,x,y,r,r)
        nvgStrokeColor(vg,tint(0xC3F9FF,135))
        nvgStrokeWidth(vg,.9)
        nvgStroke(vg)
        p.oval(0xFFFFFF,185,x-r*.34,y-r*.4,r*.26,r*.22)
    end
    for i=1,40 do
        p.oval(0xB6FFF3,100,(i*93+t*3)%400,h*((i*.317-t*.009)%1),1,1)
    end
end

-- 按鱼缸密度分配游动深度。左右折返时逐渐转身，尾鳍沿深度方向摆动。
function Tank:UpdateSwimmers(t, h)
    local count = #self.fish
    local lanes = math.min(count,8)
    local step = math.floor(t*24)
    for i,fish in ipairs(self.fish) do
        local lane = (i-1)%lanes
        local group = math.floor((i-1)/lanes)
        local members = math.ceil((count-lane)/lanes)
        -- 同一水层的鱼保持间隔，迎面交错时一条上浮，另一条下潜。
        local phase = (lane+1)*2.4 + t*(.34+.035*(lane%5)) + 2*pi*group/members
        local wave = sin(phase)
        local size = fish.size * math.min(1.25, 2.15/math.sqrt(count), h/(lanes*64+90))
        local half = 85*size
        fish.x = 200 + (190-half)*cos(phase)
        local drift = members>1 and .027*wave or .027*sin(t*.81+i*1.9)
        fish.y = h*(.13+.68*(lane+.5)/lanes + drift + .008*cos(phase*2))
        fish.scale = size
        fish.turn = math.max(-1,math.min(1,wave*5))
        fish.pitch = .065*sin(t*.81+i*1.9)
        if fish.step ~= step then
            Portraits.Pose(fish.model, 6*sin(t*fish.beat+i))
            fish.step = step
        end
    end
end

function Tank:Pick(x, y)
    local box = self:GetAbsoluteLayout()
    if box.w<=0 then return end
    local u, v = (x-box.x)*400/box.w, (y-box.y)*400/box.w
    local index, distance
    for i,fish in ipairs(self.fish) do
        if fish.x then
            local dx = (u-fish.x)/math.max(22,78*fish.scale*math.abs(fish.turn))
            local dy = (v-fish.y)/math.max(22,37*fish.scale)
            local d = dx*dx+dy*dy
            if d<=1.1 and (not distance or d<=distance) then index,distance=i,d end
        end
    end
    if index then self.onSelect(index) end
end

function Tank:Render(vg)
    local box = self:GetAbsoluteLayout()
    if box.w<=0 or box.h<=0 then return end
    local h = box.h*400/box.w
    local p = Widgets.FishBrush(vg)
    nvgSave(vg)
    nvgIntersectScissor(vg,box.x,box.y,box.w,box.h)
    nvgTranslate(vg,box.x,box.y)
    nvgScale(vg,box.w/400,box.w/400)
    scenery(vg,p,h,self.clock)
    self:UpdateSwimmers(self.clock,h)
    for i,fish in ipairs(self.fish) do
        local x,y = fish.x,fish.y
        if i==self.selected then
            local marker = y-44*fish.scale-6+2*sin(self.clock*3)
            p.poly(0xFFDA89,x-7,marker-6,x+7,marker-6,x,marker+1)
        end
        nvgSave(vg)
        nvgTranslate(vg,x,y)
        nvgRotate(vg,fish.pitch*fish.turn)
        local width = .16+.84*math.abs(fish.turn)
        nvgScale(vg,(fish.turn<0 and -width or width)*fish.scale,fish.scale)
        nvgTranslate(vg,-80,-46)
        Portraits.Draw(p,fish.model)
        nvgRestore(vg)
    end
    nvgRestore(vg)
end

return function(entries, selected, clock, onSelect)
    local tank = Tank {id="tank",width="100%",flexGrow=1,flexBasis=0,
        onPointerDown=function(e,node)
            if e.isPrimary~=false then node:Pick(e.x,e.y) end
        end}
    tank.fish, tank.selected, tank.clock, tank.onSelect = {}, selected, clock, onSelect
    for i,entry in ipairs(entries) do
        local size = .76 + .09*math.log(1+entry.weight)
        if entry.mutation=="giant" then size=size*1.18 end
        tank.fish[i] = {
            model=Portraits.NewModel(entry.fishId,entry.mutation),
            beat=3.6+.45*(i%4),
            size=math.min(1.19,size),
        }
    end
    return tank
end
