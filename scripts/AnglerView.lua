-- 第一人称绘制。水面按透视深度定位；手、竿与轮用低多边形截面建模，
-- 直接投影到 UI 的 NanoVG 画布，和触控坐标使用同一套安全区布局。
local UI = require("urhox-libs/UI")
local Portraits = require("FishPortraits")
local CatchHighlight = require("CatchHighlight")
local View = UI.Widget:Extend("AnglerView")
local sin, cos, pi, abs = math.sin, math.cos, math.pi, math.abs
local colors = {}
local function color(c, a)
    local key = c*256 + math.floor(a or 255)
    if not colors[key] then colors[key] = nvgRGBA(c >> 16, c >> 8 & 255, c & 255, key & 255) end
    return colors[key]
end

local function brush(vg)
    local b = {}
    function b.poly(c, ...)
        nvgBeginPath(vg)
        local firstX,firstY=...
        nvgMoveTo(vg,firstX,firstY)
        for i = 3, select("#", ...), 2 do
            local x, y = select(i, ...)
            nvgLineTo(vg,x,y)
        end
        nvgClosePath(vg)
        nvgFillColor(vg, color(c))
        nvgFill(vg)
    end
    function b.line(c,a,w,x,y,u,v)
        nvgBeginPath(vg)
        nvgMoveTo(vg,x,y)
        nvgLineTo(vg,u,v)
        nvgStrokeWidth(vg,w)
        nvgStrokeColor(vg,color(c,a))
        nvgStroke(vg)
    end
    function b.oval(c,a,x,y,w,h,stroke)
        nvgBeginPath(vg)
        nvgEllipse(vg,x,y,w,h)
        if stroke then
            nvgStrokeWidth(vg,stroke)
            nvgStrokeColor(vg,color(c,a))
            nvgStroke(vg)
        else
            nvgFillColor(vg,color(c,a))
            nvgFill(vg)
        end
    end
    function b.curve(c,w,x,y,u,v,ex,ey,a)
        nvgBeginPath(vg)
        nvgMoveTo(vg,x,y)
        nvgQuadTo(vg,u,v,ex,ey)
        nvgStrokeWidth(vg,w)
        nvgStrokeColor(vg,color(c,a))
        nvgStroke(vg)
    end
    function b.fade(c,d,y,h,a)
        nvgBeginPath(vg)
        nvgRect(vg,-8,y,416,h)
        nvgFillPaint(vg,nvgLinearGradient(vg,0,y,0,y+h,color(c,a),color(d)))
        nvgFill(vg)
    end
    return b
end

-- 天空、霞光、山、树、水面、深水、阳光
local palettes = {
    lake = {0x4C9EB9,0xFFE1A2,0x83ABB1,0x215963,0x64C7C2,0x073247,0xFFF2BC},
    river = {0x5CBBD2,0xFFF1BF,0x82B8A0,0x22564E,0x6CD6BA,0x043947,0xFFF7D1},
    coast = {0x957FB3,0xFFBD86,0xAD8291,0x48436D,0xD89989,0x193354,0xFFEE9A},
    deep_sea = {0x0D163F,0x8279AD,0x4D507E,0x222749,0x4666A9,0x081632,0xD7F1FF},
    swamp = {0x728E97,0xE5DE95,0x7B966F,0x214845,0x83A976,0x102F38,0xFFE9A2},
    ice_lake = {0x658AC2,0xFCD7CA,0x98B8D8,0x325678,0x7FCEE0,0x133451,0xFFF1E0},
}
local night = {0x081839,0x6B72A0,0x414E80,0x192948,0x386FA2,0x06182E,0xDBF7FF}

local function pine(b,x,y,h,c)
    b.line(c,255,1.6,x,y,x,y-h)
    for i=1,3 do
        local r, base = h*(.08+.045*i), y-h*(.58-.17*i)
        b.poly(c,x-r,base,x,base-h*.52,x+r,base)
    end
end

local function horizon(b,s,t,h)
    local cfg = s.config
    local id, rain = cfg.location.id, cfg.weather.id=="rainy"
    local dark = cfg.hour < 6 or cfg.hour >= 19 or id=="deep_sea"
    local c = dark and night or palettes[id]
    local sea = id=="coast" or id=="deep_sea"
    local y = h*.345
    local sun = 276 - s.aim*40
    b.fade(c[1],c[2],-10,y+11)
    if dark then
        for i=1,54 do b.oval(0xFFFFFF,160+70*sin(i+t),i*89%410,i*49%(y-28),.9,.9) end
    end
    for i=3,1,-1 do b.oval(c[7],i==1 and 250 or 38,sun,y-87,28*i,28*i) end
    for i=1,9 do
        local x, cy = (i*89+t*2-s.aim*18)%550-120,y-50-i*23%128
        b.line(c[7],115,2,x,cy,x+74,cy)
        b.line(c[7],85,4,x+13,cy-3,x+48,cy-3)
    end
    for layer=1,2 do
        local offset=s.aim*(layer==1 and 42 or 75)
        for i=-3,9 do
            local x=i*64-offset
            local peak=y-(sea and 22 or 89)*(1+.36*sin(i*8.2+layer))/layer
            local shade=layer==1 and c[3] or c[4]
            b.poly(shade,x-86,y+1,x,peak,x+11,y+1)
            b.poly(layer==1 and c[4] or shade,x,peak,x+93,y+1,x+9,y+1)
            if id=="ice_lake" or (not sea and layer==1 and i%3==0) then
                b.poly(dark and 0xA0B0D1 or 0xFFEDD5,x-23,peak+(y-peak)*.27,x,peak,
                    x+26,peak+(y-peak)*.28,x+9,peak+13,x+3,peak+19,x-6,peak+12)
            end
        end
        if layer==1 then b.fade(c[2],c[3],y-60,60,0) end
    end
    if not sea then
        for i=-13,54 do
            local x=i*10-s.aim*96
            local height=(36+24*(1+sin(i*2.6)))*(.24+abs(x-222)/196)
            pine(b,x,y,height, dark and 0x121D36 or 0x123E49)
        end
        local x=88-s.aim*99
        b.poly(0x985038,x-22,y,x-22,y-19,x+4,y-31,x+23,y-16,x+23,y)
        b.poly(0x352D3B,x-29,y-16,x-14,y-32,x+7,y-32,x+15,y-16)
        b.line(0xFFEADB,255,3,x-14,y-32,x+8,y-32)
        for i=0,2 do b.line(0xFFBD51,255,6,x-13+i*12,y-12,x-13+i*12,y-5) end
    else
        local x=84-s.aim*80
        b.poly(0xFFF4CC,x-9,y,x-5,y-55,x+5,y-55,x+9,y)
        b.line(0xD85237,255,14,x,y-34,x,y-21)
        b.line(0xFFF7A1,255,10,x,y-56,x,y-48)
        b.poly(0xB94535,x-10,y-56,x,y-67,x+10,y-56)
    end
    for i=1,5 do
        local x,by = (440+i*19-t*6-s.aim*32)%500-40,y-124+sin(i)*12
        local dy=3+sin(t*4+i)*2
        b.line(c[4],216,1.5,x-6,by-dy,x,by)
        b.line(c[4],216,1.5,x,by,x+6,by-dy)
    end
    b.fade(c[5],c[6],y,h-y+10)
    b.fade(c[5],c[2],y+68,-69,0)
    for i=0,88 do
        local d=(i*37%89)/89
        local x=sun+sin(i*8+t)*d*80
        local cy=y+3+d*d*h*.48
        b.line(c[7],(1-d)*160+22,1+d,x,cy,x+5+17*sin(i+t),cy)
        local u=(i*59-s.aim*(54+d*90)+sin(i+t)*5)%445-25
        b.line(i%3==0 and c[4] or c[7],50,1.4,u,cy,u+d*27+7,cy)
    end
    -- 微风吹散岸边树影，远处波纹更密。
    for i=1,72 do
        local x=(i*73-s.aim*99)%438-18
        local d=abs(x-215)*.23
        local cy=y+2+d*(.47+.45*sin(i*1.7))
        b.line(c[4],48,1+i%3,x,cy,x+14+sin(i+t)*9,cy)
    end
    if rain or cfg.weather.id=="cloudy" then
        for i=1,8 do
            local x=(i*71+t*6)%528-64
            b.oval(0xCEDDE0,rain and 152 or 86,x,62+19*sin(i),64,17)
        end
    end
    if rain then
        for i=1,62 do
            local x,cy=(i*163-t*84)%428-14,(i*57+t*560)%h
            b.line(0xECFFFF,118,1,x,cy,x+3,cy-16)
            local f=(i*.73+t*1.75)%1
            b.oval(0xE3FDFF,125*(1-f),i*53%400,y+14+i*37%(h*.44),12*f,3*f,1)
        end
    end
    return c
end

local function shadow(b,x,y,k,dir,t,leap)
    local tail=x-dir*k*22
    local tint=leap and 0x184552 or 0x123D49
    local wiggle=sin(t*8)*4*k
    b.oval(tint,leap and 238 or 121,x,y,19*k,6*k)
    b.line(tint,148,4*k,tail+dir*8*k,y,tail-dir*6*k,y-5*k+wiggle)
    b.line(tint,148,4*k,tail+dir*8*k,y,tail-dir*6*k,y+5*k+wiggle)
    b.line(0xD5F6CC,leap and 195 or 62,1.5*k,x-10*k,y-3*k,x+9*k,y-3*k)
    if leap then b.oval(0xFFDC76,255,x+dir*13*k,y-1,2,2) end
end

local function splash(b,x,y,p)
    if p<0 or p>1 then return end
    for i=1,14 do
        local dx=(i*17%29-14)*6
        local dy=36+(i*73)%80
        b.oval(0xF2FFFF,230*(1-p),x+dx*p,y-4*dy*p*(1-p),2.3,3.7)
    end
end

-- 以相机为原点，z 向前。每个关节由两圈不同半径的顶点相连，背面先画。
local leather={0x102736,0x173849,0x255064,0x366679,0x244955,0x173647}
local coat={0x944327,0xB64F29,0xE77536,0xFFAA53,0xEE873D,0xB75A30}
local skin={0x934C35,0xAD5B3A,0xD97E51,0xFFB77D,0xF39A66,0xCC7046}
local brass={0x6A3F1E,0xBA7133,0xF1AB4D,0xFFE596,0xE89634,0xB66523}
local function limb(b,h,palette,x,y,z,r,u,v,w,q)
    local dx,dy=u-x,v-y
    local len=math.sqrt(dx*dx+dy*dy+.0001)
    local nx,ny=-dy/len,dx/len
    local function point(a,b0,d,radius,i)
        local angle=i*pi/3
        local scale=340/(d+sin(angle)*radius)
        local side=cos(angle)*radius
        return 200+(a+nx*side)*scale,h*.5+(b0+ny*side)*scale
    end
    -- 先画远侧半圈，再画朝向镜头的半圈。
    for i=1,6 do
        local ax,ay=point(x,y,z,r,i-1)
        local bx,by=point(x,y,z,r,i)
        local cx,cy=point(u,v,w,q,i)
        local ex,ey=point(u,v,w,q,i-1)
        b.poly(palette[i],ax,ay,bx,by,cx,cy,ex,ey)
    end
end

local function hands(b,h,x,y,flip,open)
    local function bone(p,a,d,z,r,u,v,w,q)
        limb(b,h,p,(x-200+flip*a)*z/340,(y-h*.5+d)*z/340,z,r*z/340,
            (x-200+flip*u)*w/340,(y-h*.5+v)*w/340,w,q*w/340)
    end
    if open then
        bone(coat,246,355,205,94,48,56,259,37)
    else
        bone(coat,141,197,164,65,48,56,259,37)
    end
    bone(leather,64,79,249,44,34,40,279,37)
    bone(brass,53,64,253,42,48,58,257,41)
    bone(leather,41,48,264,34,4,0,316,32)
    bone(leather,15,23,290,32,4,-15,321,27)
    for i=0,3 do
        local d=i*13-23
        if open then
            local a=18-i*13
            bone(skin,a,1,319,8,a-10,-24+i*2,340,7)
            bone(skin,a-10,-24+i*2,340,7,a-13,-34+i*2,354,5)
        else
            bone(leather,4+d*.24,d,325,8,-23+d*.24,d+4,289,8)
            bone(skin,-23+d*.24,d+4,289,8,-6+d*.24,d+10,282,6)
        end
    end
    bone(leather,22,6,289,14,13,-18,280,12)
    bone(skin,13,-18,280,12,-6,-31,296,8)
    b.line(0xFFD1A0,190,3,x+flip*9,y-23,x-flip*1,y-29)
end

local function rod(b,s,t,h,x,y,haul)
    local reel = s.phase=="reeling"
    local load = reel and s.tension or 0
    local cast = s.phase=="casting" and s.castTimer or 0
    local lift = s.phase=="charging" and s.power or cast^7
    local snap = sin(cast*pi*2)*cast
    local jerk = reel and math.max(0,1-s.elapsed*3) or 0
    local flex = load*70 + snap*65
    local rx = 306 + s.rodX*47 + lift*41 + sin(t*1.9)*2
    local ry = .745*h - lift*63 - jerk*44 + sin(t*1.8)*3
    local tipX=145+lift*233+s.rodX*68 + s.fishX*45 + snap*48
    local tipY=h*.265 - lift*h*.25 + flex*.8 - jerk*h*.15 + sin(t*2)*3
    if haul then
        rx, ry = 316 + 20*haul, h*(.74 - .14*haul)
        tipX, tipY = 156 + 145*haul, h*(.35 - .39*haul)
        flex = 36*(1-haul)
    end
    local function shaft(f)
        return rx+(tipX-rx)*f, ry+(tipY-ry)*f-4*f*(1-f)*flex
    end
    local slack = haul and 2 or (reel and (1-load)*16 or 29)
    local u,v=tipX,tipY
    for i=1,16 do
        local f=i/16
        local a,d=tipX+(x-tipX)*f,tipY+(y-tipY)*f+4*f*(1-f)*slack
        b.line(0x0B253D,88,2,u,v,a,d)
        b.line(0xFFF5CE,226,1,u,v,a,d)
        u,v=a,d
    end
    local gx,gy=shaft(-.33)
    b.line(0x141E2B,255,22,gx,gy,rx,ry)
    b.line(0xC68951,255,15,gx,gy,rx,ry)
    local prevX,prevY=rx-6,ry
    for i=1,32 do
        local f=i/32
        local ax,ay=shaft(f-1/32)
        local bx,by=shaft(f)
        local r=2+12*(1-f)^2
        local band=i%5==0 or i==4
        b.line(0x091B26,255,r+2,ax,ay,bx,by)
        b.line(band and 0xF5A944 or 0x275064,255,r,ax,ay,bx,by)
        b.line(band and 0xFFF5A6 or 0x92B8B9,255,r*.22,ax-r*.26,ay,bx-r*.26,by)
        if i%5==0 or i==32 then
            local ux=bx-r*.92
            b.oval(0x102536,255,ux,by,r*.52,r*.38,2)
            b.line(0xFFF8CC,186,.8,prevX,prevY,ux,by)
            prevX,prevY=ux,by
        end
    end
    local mx,my=rx-43,ry+4
    b.line(0x1E3342,255,12,rx-9,ry-19,mx,my)
    for _,ring in ipairs({{29,0x0E2432},{25,0xE79A40},{22,0x193548},{17,0x48727A},{12,0x172D40},{6,0xFCBF54}}) do
        b.oval(ring[2],255,mx,my,ring[1],ring[1])
    end
    for i=1,10 do
        local a=pi*i/5+s.turn
        b.oval(0x0A2330,255,mx+14*cos(a),my+14*sin(a),2,2)
    end
    local hx,hy=mx-33+cos(s.turn)*16,my+18+sin(s.turn)*21
    b.line(0xF9C363,255,6,mx,my,hx,hy)
    b.line(0x142A36,255,13,hx,hy,hx-22,hy)
    hands(b,h,rx,ry,1,false)
    hands(b,h,hx-22,hy,-1,false)
end

local function sparkle(b,x,y,r)
    b.poly(0xFFF3A8,x-r,y,x-r*.24,y-r*.22,x,y-r*1.5,x+r*.24,y-r*.22,
        x+r,y,x+r*.2,y+r*.25,x,y+1.5*r,x-r*.2,y+r*.25)
end

-- 俯视锦鲤。水下尾鳍与胸鳍独立摆动，金色水圈表示实际有效落点。
local function koi(b,x,y,t,dir)
    local tail = x-dir*32
    local wave = sin(t*6)*6
    b.oval(0x073A44,75,x,y+7,35,10)
    b.oval(0xFFE17B,45,x,y,49,18)
    b.poly(0xE49727,tail+dir*6,y,tail-dir*13,y+wave-10,tail-dir*9,y+wave,tail-dir*13,y+wave+10)
    for _,d in ipairs({-1,1}) do
        b.poly(0xF3BA45,x+dir*10,y,x-dir*5,y+d*(16+sin(t*5)*2),x-dir*6,y)
        b.poly(d==1 and 0xC67B22 or 0xFFD769,tail,y+wave*.55,x-dir*4,y+d*10,x+dir*16,y+d*8,x+dir*26,y)
    end
    b.poly(0xFFF4AE,tail+dir*6,y+wave*.4,x,y-5,x+dir*18,y-3,x+dir*20,y,x,y+2)
    b.oval(0xF37920,230,x+dir*8,y-2,6,4)
    b.oval(0x63311B,225,x+dir*20,y-3,1.6,1.6)
    for i=1,7 do
        local f = (t*.62+i*.37)%1
        sparkle(b,x-dir*(12+47*f),y+sin(i*3.6)*19,3.7*sin(pi*f))
    end
end

local function water(b,s,t,h)
    local fight=s.phase=="reeling"
    local ready=s.phase=="idle" or s.phase=="charging"
    local approach=s.phase=="waiting" and math.min(1,s.waitTimer/1.6) or 1
    local y=(.626-.184*s.power)*h
    local x=176
    for i=1,7 do
        local f=i/7
        local scatter=s.trail and math.min(1,s.lakeTime*1.25) or 0
        local fx=176+(s.shoal-s.aim)*122+sin(t*.85+i)*42+scatter*(i%2==0 and 102 or -102)
        local fy=h*(.445+.087*f)+sin(t*1.5+i)*5
        shadow(b,fx,fy,.43+f*.32,cos(t*.85+i)>0 and 1 or -1,t+i)
    end
    for i=1,4 do
        local fx=(i*127+t*17-s.aim*153)%550-75
        shadow(b,fx,h*(.565+.038*i)+sin(t+i)*8,1+i*.11,1,t+i)
    end
    if ready and s.trail then
        local u,v,rx,ry = s:KoiTarget()
        local cx,cy=176+(u-s.aim)*122,h*(.626-.184*v)
        local locked=s:OnKoi()
        local tint=locked and 0x88FFD7 or 0xFFDC71
        koi(b,cx,cy,t,cos(s.lakeTime*.95)>0 and 1 or -1)
        local k=(s.lakeTime*.85)%1
        if s.lakeTime<.75 then splash(b,cx,cy,s.lakeTime/.75) end
        b.oval(tint,185*(1-k),cx,cy,rx*122+34*k,ry*.184*h+9*k,1.4)
        b.oval(tint,240,cx,cy,rx*122,ry*.184*h,locked and 4 or 2)
    end
    if fight then
        x=200+s.fishX*139
        y=h*(.465+.16*(1-s.stamina/s.fish.stamina))
        local jump=s.surge>0 and s.fish.stamina>=5 and sin(pi*s.surge/math.min(.55,s.fish.struggle*.55)) or 0
        -- 鱼跃出水面：leap 时跃起更高，带水花
        local leapH = 0
        if s.leap and s.leap > 0 then
            leapH = math.sin(pi * (1 - s.leap / .6)) * 58
        end
        -- 体力可视化：越虚弱摆尾越慢
        local energy = math.max(0, s.stamina / s.fish.stamina)
        local tailT = t * (0.6 + energy)
        if s.duel then
            koi(b,x,y+6-jump*46-leapH,t*1.4,s.direction)
            if s:SurgeSoon() then b.oval(0xFF835B,235,x,y,54,18,3) end
        else
            shadow(b,x,y+9-jump*65-leapH,1.3+s.fish.stamina*.065,s.direction,tailT,jump>.1 or leapH>5)
        end
        if leapH > 5 then splash(b,x,y+leapH,0.5) end
        -- 竿尖瞄准标记与规则层用同一个容错范围。
        local u=200+s.rodX*139
        local tint=abs(s.fishX-s.rodX)<=s:TrackingRange() and 0x99FFD9 or 0xFFBD5B
        b.poly(tint,u-8,y-41,u+8,y-41,u,y-30)
        splash(b,x,y,s.elapsed*1.6)
        if jump>0 then splash(b,x,y,1-s.surge/.55) end
    elseif s.phase=="casting" then
        x=x+156*s.castTimer^3
        y=y*(1-s.castTimer)+h*.16*s.castTimer-h*.22*sin(pi*s.castTimer)
    elseif not ready then
        local dir=s.aim<0 and -1 or 1
        if s.phase=="biting" then approach=0 end
        if s.duel then koi(b,x-dir*approach*78,y+9,t,dir)
        else shadow(b,x-dir*approach*126,y+9,1.25,dir,t) end
        if s.phase=="waiting" then splash(b,x,y,(s.waitDuration-s.waitTimer)*1.8) end
    end
    if s.phase~="casting" then
        for i=1,3 do
            local d=(t*(fight and 1.6 or .68)+i/3)%1
            b.oval(0xEAFFFA,195*(1-d),x,y,5+41*d,2+10*d,1.4)
        end
    end
    if ready then
        b.oval(0xFCF9DC,240,x,y,21,7,2)
        b.oval(0xFFC14D,255,x,y,6,3)
        x,y=145+233*s.power+sin(t*3)*9,h*(.415-.17*s.power)
    end
    local bite=s.phase=="biting"
    y=y+(bite and 10+sin(t*24)*4 or sin(t*3)*2)
    if not fight then
        b.line(0x182D38,255,3,x,y-27,x,y+8)
        b.line(0xFF4929,255,4,x,y-27,x,y-19)
        b.oval(0x102C3C,230,x,y-4,8,12)
        b.oval(0xFFFFE6,255,x,y-4,6.5,10)
        b.oval(0xFF462A,255,x,y-8,6.5,6)
        if ready then
            b.line(0x334F59,220,1,x,y+5,x,y+33)
            local bait=s.config.bait.id
            if bait=="worm" then
                for i=1,11 do b.oval(0xE46F48,255,x+sin(i*.64)*4,y+30+i,2.3,2.3) end
            elseif bait=="minnow" then shadow(b,x,y+34,.56,1,t,true)
            elseif bait=="shrimp" then
                for i=1,8 do b.oval(0xFE9056,255,x+7*cos(i*.49),y+36+6*sin(i*.49),4-i*.3,3) end
            else b.oval(bait=="bread" and 0xF6CA8A or 0xFFB620,255,x,y+34,7,6) end
        elseif bite then
            b.oval(0xFC683B,255,x,y-58,16,16)
            b.line(0xFFFFFF,255,4,x,y-68,x,y-57)
            b.oval(0xFFFFFF,255,x,y-51,2.3,2.3)
        end
    end
    return x,y-22
end

-- 鱼在掌心腾跃，鱼尾和胸鳍独立摆动。跳脱后沿抛物线落回远处的水面。
local function shade(vg, tint, alpha)
    nvgBeginPath(vg)
    nvgRect(vg, -220, -300, 840, 2400)
    nvgFillColor(vg, color(tint, alpha))
    nvgFill(vg)
end

local function burst(b, theme, x, y, power, alpha)
    b.oval(theme.light, alpha, x, y, 25 + 135*power, 5 + 32*power, 2)
    b.oval(theme.burst, alpha*.55, x, y, 16 + 104*power, 3 + 24*power, 1)
    for i = 1, 23 do
        local angle = i*2.4
        local radius = 17 + power*(42 + i%7*14)
        local u, v = x+cos(angle)*radius, y+sin(angle)*radius*.5
        b.line(i%3 == 0 and theme.burst or theme.light, alpha, i%4+1,
            u, v, u+cos(angle)*(3+i%6), v+sin(angle)*(3+i%6))
    end
end

local function leapingFish(vg, b, s, h, age, theme, poster)
    local waterY = h*.63
    local elapsed = math.max(0, age-CatchHighlight.breakAt)
    local rise = math.min(1, elapsed/.37)
    local ease = 1 - (1-rise)^3
    local x = 200 - 24*(1-ease)
    local y = waterY - h*.25*ease
    local scale = 1.12 + .48*ease
    local tilt = -.65 + .48*ease
    if not poster then
        local lift = math.min(1, age/.34)
        rod(b,s,age,h,x,y,1-(1-lift)^2)
    end
    if age < CatchHighlight.breakAt then return end
    local spray = math.min(1, elapsed/.65)
    splash(b, x, waterY, spray)
    burst(b, theme, x, waterY, spray, poster and 210 or 250*(1-spray))
    if poster then
        b.oval(theme.light, 62, x, y, 166, 90, 2)
        b.oval(theme.burst, 90, x, y, 159, 83, 1)
        burst(b, theme, x, y, .78, 170)
        scale, tilt = 1.92, -.19
    end
    local model = Portraits.Project(s.lesson and "lake_red" or s.fish.id,s.mutation,7*sin(elapsed*11))
    nvgSave(vg)
    nvgTranslate(vg,x,y)
    nvgRotate(vg,tilt)
    nvgScale(vg,scale,scale)
    nvgTranslate(vg,-80,-46)
    Portraits.Draw(b,model)
    nvgRestore(vg)
end

local function inHands(vg,b,s,t,h)
    local g = s.grip
    local flying = s.phase == "jump"
    local won = s.result == "caught"
    local flight = math.min(1,(g.flight or 0)/.72)
    local lift = g.highlight and 0 or math.max(0,1-g.age/.55)^2
    local rest = h*.385
    local hop = 0
    if not flying and not won then
        local cycle = math.max(0,g.age-.48) % 1.5
        if cycle < .84 then
            local beat = cycle % .42 / .42
            hop = 4*beat*(1-beat) * (cycle < .42 and 29 or 16)
        end
        if g.feedback == "miss" then hop = hop + 22*sin(pi*g.pause/.38) end
    end
    local swing = sin(t*(won and 4 or 15))
    local side = hop*.1*swing
    local model = Portraits.Project(s.lesson and "lake_red" or s.fish.id,s.mutation,swing*(won and 2 or 8))
    local size = 1.88*(1-lift*.55)
    local angle = swing*(won and .012 or .055)
    local baseY = rest+lift*h*.37
    -- 手掌先画在鱼后方。左右手各贴合当地鱼腹，鱼跳起时只轻微跟随。
    local function cradle(dir, u, v)
        local dx,dy = (u-80)*size,(v-46)*size
        local x = dx*cos(angle)-dy*sin(angle)
        local y = dx*sin(angle)+dy*cos(angle)
        local center = 200 + side + dir*math.max(32,dir*x)
        hands(b,h,center,baseY+y+30-hop*.12+flight*h*.42,dir,true)
    end
    cradle(-1,model.supports[1],model.left)
    cradle(1,model.supports[2],model.right)
    if flight < 1 then
        local x = 200+side-75*flight
        local y = baseY-hop+(h*.55-rest)*flight-h*.22*4*flight*(1-flight)
        local scale = size*(1-flight*.78)
        nvgSave(vg)
        nvgTranslate(vg,x,y)
        -- 起跳抬头，过最高点后转向水面。
        local pitch = flying and (1.15 - 2.42*flight)*math.min(1,flight*6) or 0
        nvgRotate(vg,pitch-hop*.007+angle)
        nvgScale(vg,scale,scale)
        nvgTranslate(vg,-80,-46)
        Portraits.Draw(b,model)
        nvgRestore(vg)
    end
    if flying then
        local p = ((g.flight or 0)-.7)/.35
        if p>=0 then
            splash(b,125,h*.55,p)
            b.oval(0xC6FFFF,190,125,h*.55,13+52*p,3+12*p,2)
        end
    elseif not won then
        splash(b,200,h*.56,g.age*1.5)
    end
end

function View:Render(vg)
    local l,s = self:GetAbsoluteLayout(),self.session
    local poster = self.poster
    if l.w<=0 or l.h<=0 then return end
    local h=math.max(680,400*l.h/l.w)
    local t = poster and .7 or self.clock
    local theme = s.grip and s.grip.highlight
    local outing = s.phase == "grip" and s.grip.age < s.grip.liftDuration
    local impact = theme and s.result == "caught" and math.min(1, s.resultTime/.5)
    if impact and s.resultTime < .15 then t = 0 end
    nvgSave(vg)
    nvgIntersectScissor(vg,l.x,l.y,l.w,l.h)
    nvgTranslate(vg,l.x,l.y)
    nvgScale(vg,l.w/400,l.h/h)
    -- 镜头调度：大鱼遛鱼时广角拉远，出水/捕获时特写拉近。
    local zoom = 1
    if s.fish then
        local r = s.fish.rarity
        local big = r == "legendary" or r == "mythic" or r == "secret"
        if s.phase == "reeling" and big then
            zoom = s.duel and 1 or .84
        elseif s.phase == "grip" or s.phase == "jump" or s.result == "caught" then
            zoom = 1.32
        end
    end
    if outing then zoom = 1 + .32*math.min(1, s.grip.age/.38) end
    if zoom ~= 1 then
        local cx, cy = 200, h * 0.5
        nvgTranslate(vg, cx * (1 - zoom), cy * (1 - zoom))
        nvgScale(vg, zoom, zoom)
    end
    local shake=s.phase=="reeling" and math.max(s.surge,1-s.elapsed*3) or 0
    nvgTranslate(vg,shake*4*sin(t*58),shake*3*cos(t*45))
    local b=brush(vg)
    local c=horizon(b,s,t,h)
    if s.config.camp then
        for i=1,9 do
            local u=(t*13+i*73)%500-50
            shadow(b,u,h*(.415+.023*(i%5))+sin(t+i)*6,.55+i*.07,1,t+i)
        end
        if s.config.goldTrail then koi(b,200+112*sin(t*.5),h*.48,t,cos(t*.5)>0 and 1 or -1) end
        -- 近景栈桥与系船桩
        for i=0,8 do
            local f=i/9
            local v=h*(.59+f*.42)
            local a=82-f*174
            b.poly(i%2==0 and 0x94614A or 0x85553D,a,v,400-a,v,420-a,v+h*.046,a-20,v+h*.046)
            b.line(0xF7BB78,150,1.6,a+1,v+2,399-a,v+2)
        end
        for _,x in ipairs({70,330}) do
            b.line(0x553C36,255,29,x,h*.554,x,h*.65)
            b.oval(0xE5B075,255,x,h*.554,14.5,6)
            b.oval(0x845238,255,x,h*.554,8,3,1.3)
            for j=1,3 do b.line(0xE5BD7D,230,4,x-15,h*.56+6*j,x+15,h*.56+6*j) end
        end
        nvgRestore(vg)
        return
    end
    for i=1,23 do
        local x=i%2==0 and i*1.3 or 400-i*1.4
        local y=h*(.74+.21*sin(i))
        local u=x+sin(i*18+t*.7)*22
        b.poly(c[4],x-5,h,u,y,x+6,h)
        b.line(c[7],110,1.3,x,h,u,y)
    end
    if outing or poster then
        local age = poster and CatchHighlight.freezeAt or s.grip.age
        local showcase = poster or s.fish.rarity == "mythic"
        if theme and showcase then shade(vg, theme.shadow, poster and 162 or 105*math.min(1,age/.18)) end
        if outing and showcase and age > CatchHighlight.breakAt then
            local shake = math.max(0,1-(age-CatchHighlight.breakAt)/.16)
            nvgTranslate(vg, shake*4*sin(age*88), shake*3*cos(age*79))
        end
        leapingFish(vg,b,s,h,age,theme or CatchHighlight.water,poster)
    elseif s.phase=="grip" or s.phase=="jump" or s.result=="caught" then
        if impact and impact < 1 then
            burst(b, theme, 200, h*.385, impact, 215*(1-impact))
        elseif theme and s.phase == "jump" then
            local fall = math.min(1,(s.grip.flight or 0)/.7)
            burst(b, theme, 190-65*fall, h*(.37+.18*fall), .13, 140*(1-fall))
        end
        inHands(vg,b,s,t,h)
    elseif s.result=="slipped" then
        b.oval(0xBCF9F5,140,125,h*.55,42+8*sin(t*3),9,1.6)
        shadow(b,125+math.sin(t)*75,h*.56,1.45,cos(t)>0 and 1 or -1,t)
    else
        local x,y=water(b,s,t,h)
        nvgSave(vg)
        if s.lesson and s.phase=="idle" then nvgTranslate(vg,0,h*.72*math.max(0,1-s.lakeTime/1.45)^3) end
        rod(b,s,t,h,x,y)
        nvgRestore(vg)
        if s.lesson and s.phase=="idle" then
            local beat=(sin(t*5)+1)*.5
            b.oval(0xFFF5C2,125*(1-beat),200,h*.49,30+32*beat,10+11*beat,2)
            if s.lakeTime<1 then
                nvgBeginPath(vg)
                nvgRect(vg,0,0,400,h)
                nvgFillColor(vg,color(0x081E2C,220*(1-s.lakeTime)))
                nvgFill(vg)
            end
        end
    end
    if s.lesson and s.result=="caught" then
        local f=math.min(1,s.resultTime/1.75)
        for i=1,16 do
            local a=2*pi*i/16
            sparkle(b,200+cos(a)*(125+30*f),h*.385+sin(a)*(70+18*f),2.5+2*sin(t*4+i))
        end
        for i=1,7 do
            local k=(f*1.85-i*.09)
            if k>=0 and k<1 then
                local x=200+124*k+sin(i*16)*50*(1-k)
                local y=h*(.56-.49*k)-sin(pi*k)*64
                b.oval(0xB46C16,255,x,y,7,7)
                b.oval(0xFFDC63,255,x,y-1,6,6)
                b.line(0xFFF5C0,255,2,x,y-5,x,y+2)
            end
        end
    end
    nvgRestore(vg)
end

return function(session, poster)
    local view=View {id=session.config.camp and "camp-view" or "angler-view",position="absolute",left=0,right=0,top=0,bottom=0,pointerEvents="none"}
    view.session,view.clock,view.poster=session,0,poster
    return view
end
