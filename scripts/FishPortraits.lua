-- 根据鱼种创建低多边形网格，在举鱼画布中投影，鱼头向左，正 Z 朝向玩家。
local Portraits = {}
local shapes = {
    crucian={"round",0x759E91,0xD9A653,"scale"},
    lake_red={"carp",0xE44A2B,0xFF8F40,"scale"},
    carp={"carp",0xC09138,0xE87032,"scale"},
    grasscarp={"long",0x61936B,0xD9AC51,"scale"},
    bream={"round",0x7596B5,0x456A8A,"stripe"},
    blackcarp={"long",0x345363,0x6B8394,"scale"},
    silvercarp={"carp",0x7BA3B5,0x567C86,"stripe"},
    mandarinfish={"perch",0x9A9948,0xDA8042,"spot"},
    softshell_turtle={"turtle",0x458164,0xAABF62},
    koi={"carp",0xE25733,0xF1894E,"koi"},
    golden_koi={"carp",0xEB9F17,0xEB6233,"koi"},
    whitebait={"slim",0x85A5A9,0x5C959E,"stripe"},
    gudgeon={"slim",0x907449,0xD59441,"spot"},
    opsariichthys={"long",0x428E9D,0xEC6441,"bar"},
    bitterling={"round",0xB77BAB,0xF59D60,"stripe"},
    bass={"perch",0x5C8C55,0xCED154,"bar"},
    culter={"slim",0x5588A8,0x507782,"scale"},
    catfish={"whisker",0x525D66,0x9BAF7F,"spot"},
    snakehead={"long",0x40584B,0x8C9B49,"spot"},
    giant_salamander={"newt",0x976443,0x623F32},
    river_spirit={"spirit",0x705574,0xEF9F5E},
    sardine={"slim",0x468AAD,0xB7C6DF,"spot"},
    herring={"long",0x416AA3,0x628FC0,"stripe"},
    flounder={"flat",0x92673B,0xD2AE6C,"spot"},
    sea_perch={"perch",0x548CA1,0x547093,"spot"},
    sea_bream={"round",0xD15B38,0xB94124,"scale"},
    grouper={"perch",0xAE573E,0xF09249,"spot"},
    spanish_mackerel={"long",0x3A6088,0xD4AA3E,"bar"},
    tuna={"tuna",0x325B86,0xEEB635,"stripe"},
    sailfish={"sail",0x2F69AE,0x418ED4,"bar"},
    mermaid={"mermaid",0x23AAA3,0x754E99},
    lanternfish={"lantern",0x485982,0xF98953,"spot"},
    krill={"shrimp",0xE36051,0xFFA079},
    octopus={"octopus",0xC65E88,0x812D67},
    jellyfish={"jelly",0xAD80D9,0x734CAD},
    sunfish={"sun",0x6B9BB1,0x3B7897,"spot"},
    manta_ray={"ray",0x315A82,0x68BECB},
    shark={"shark",0x497998,0x2F526F,"stripe"},
    giant_octopus={"octopus",0x9F3249,0xD5633E},
    giant_squid={"squid",0xCA5455,0x853757},
    leviathan={"dragon",0x5360AB,0xDB7AE8,"bar"},
    loach={"eel",0x8C6C50,0xC9A165,"spot"},
    ricefish={"slim",0xCC9941,0xEA753B,"stripe"},
    swamp_eel={"eel",0xA97423,0xDEBB53,"stripe"},
    bullfrog={"frog",0x72A64C,0x376B51},
    mudskipper={"skipper",0x827B52,0xC99131,"spot"},
    water_snake={"eel",0x486C54,0xACC96E,"bar"},
    giant_eel={"eel",0x36416D,0x409E8C,"spot"},
    alligator_gar={"bill",0x4D725E,0xB69156,"spot"},
    swamp_dragon={"dragon",0x2A896C,0xD49339,"scale"},
    bog_guardian={"spirit",0x337464,0xBCCA5D},
    arctic_char={"long",0x5B7D9A,0xFC764C,"spot"},
    whitefish={"carp",0x7794A2,0x488891,"scale"},
    grayling={"sail",0x83709A,0xB35484,"stripe"},
    burbot={"whisker",0x847860,0xB6A675,"spot"},
    salmon={"tuna",0xC55348,0x537D73,"spot"},
    trout={"long",0x53897D,0xD8787A,"spot"},
    pike={"bill",0x618355,0xA9A660,"bar"},
    sturgeon={"slim",0x385670,0x7690A4,"armor"},
    ice_dragonfish={"dragon",0x399CBD,0x716BC4,"armor"},
    frost_leviathan={"spirit",0x4F72AE,0x73DFEC},
    night_jellyfish={"jelly",0x5169DD,0x13BEC9},
}

function Portraits.Has(id) return shapes[id] ~= nil end

local sin, cos, pi = math.sin, math.cos, math.pi
local halfHeight = {
    round=25, carp=21, slim=11, long=15, flat=21, sun=31, perch=22, shark=17,
    eel=10, newt=14, ray=17, frog=24, turtle=25, spirit=29,
}
-- 两个承托截面选在躯干上，避开吻部、尾柄与鳍。
local supports = {
    jelly={57,103}, octopus={59,101}, squid={59,101}, spirit={59,101},
    ray={38,82}, shrimp={38,94}, mermaid={45,93}, eel={43,103},
    newt={41,100}, turtle={43,102}, frog={43,102}, bill={48,99}, sail={48,99},
}
local defaultSupports = {37,97}

local function clamp(v) return math.max(0, math.min(255, math.floor(v+.5))) end
local function rgb(r,g,b) return (clamp(r)<<16) | (clamp(g)<<8) | clamp(b) end
local function channels(c) return c>>16, (c>>8)&255, c&255 end
local function mix(a,b,t)
    local r,g,k = channels(a)
    local x,y,z = channels(b)
    return rgb(r+(x-r)*t,g+(y-g)*t,k+(z-k)*t)
end

-- 模型只在换鱼时生成。每帧复用顶点、索引和深度排序缓冲区。
function Portraits.NewModel(id,mutation)
    local kind,base,fin,pattern = table.unpack(shapes[id] or shapes.crucian)
    local belly = 0xFFE6BE
    if mutation=="golden" then base,fin=0xF6A31D,0xD86416
    elseif mutation=="mythic" then base,fin=0xA957C8,0xF4779E
    elseif mutation=="shiny" then belly,fin=0xC0FFFC,0x39BADE end
    local dark=mix(base,0x211C31,.51)
    local m={id=id,mutation=mutation,points={},faces={},eyes={},visible={},supports=supports[kind] or defaultSupports}
    local function vertex(x,y,z,flex)
        local v={x=x,y=y,z=z,flex=flex or 0}
        m.points[#m.points+1]=v
        return v
    end
    local function face(a,b,c,color,layer)
        local r,g,k=channels(color)
        local i=#m.faces+1
        m.faces[i]={a,b,c,r,g,k,layer or 0,((i*73)%29-14)*.007}
    end
    local function eye(x,y,z,r)
        m.eyes[#m.eyes+1]={vertex(x,y,z),r}
    end
    -- 变半径横截面，交错经线避免表面呈规则棋盘状。
    local function hull(profile,paint,n,layer)
        local prev
        for i,q in ipairs(profile) do
            local ring={}
            for j=1,n do
                local theta=(j-1+(i%2)*.32)*2*pi/n
                ring[j]=vertex(q[1],q[2]-cos(theta)*q[3],(q[5] or 0)+sin(theta)*q[4])
            end
            if prev then
                for j=1,n do
                    local k=j%n+1
                    local a,b,c,d=prev[j],ring[j],ring[k],prev[k]
                    local function facet(u,v,w)
                        local col=paint
                        if type(paint)=="function" then
                            col=paint((u.x+v.x+w.x)/3,(u.y+v.y+w.y)/3,i,j)
                        end
                        face(u,v,w,col,layer)
                        m.faces[#m.faces].body = true
                    end
                    if i%2==0 then facet(a,b,c);facet(a,c,d)
                    else facet(a,b,d);facet(d,b,c) end
                end
            end
            prev=ring
        end
    end
    local function oval(x,y,z,w,h,d,col,layer)
        local rings={}
        for i=0,6 do
            local angle=i*pi/6
            rings[i+1]={x-w*cos(angle),y,h*sin(angle),d*sin(angle),z}
        end
        hull(rings,col,10,layer)
    end
    -- 辐射状的鳍条带有前后起伏。两面都可见，胸鳍随水平方向摆动。
    local function fan(root,edge,col,layer,flex)
        local center=vertex(table.unpack(root))
        local last
        for i,q in ipairs(edge) do
            local rim=vertex(q[1],q[2],(q[3] or 0)+(i%2)*1.1,flex)
            if last then face(center,last,rim,mix(col,belly,i%2==0 and .04 or .23),layer) end
            last=rim
        end
    end
    local function ribbon(points,col,width,layer)
        local a,b
        for i,q in ipairs(points) do
            local nextPoint=points[i+1] or q
            local prev=points[i-1] or q
            local dx,dy=nextPoint[1]-prev[1],nextPoint[2]-prev[2]
            local f=width*(1-.75*(i-1)/#points)/math.max(.01,math.sqrt(dx*dx+dy*dy))
            local c=vertex(q[1]-dy*f,q[2]+dx*f,q[3])
            local d=vertex(q[1]+dy*f,q[2]-dx*f,q[3])
            if a then face(a,b,c,col,layer);face(b,d,c,mix(col,belly,.22),layer) end
            a,b=c,d
        end
    end

    if kind=="jelly" or kind=="octopus" or kind=="squid" then
        for i=1,8 do
            local x=80+(i-4.5)*8
            ribbon({{x,40,0},{x+4,56,0},{x+(i-5)*4,68,2},{x+(i-5)*8,72+7*sin(i),3}},fin,4,-1)
        end
        oval(80,32,0,kind=="jelly" and 49 or 36,25,22,base)
        if kind=="squid" then fan({80,27,0},{{39,31},{80,0},{121,31}},fin,-1) end
        if kind~="jelly" then eye(66,37,21,4);eye(94,37,21,4) end
    elseif kind=="ray" then
        fan({50,46,0},{{109,49},{122,3},{33,36},{14,46},{33,56},{122,88},{109,49}},base,-1)
        ribbon({{87,44,1},{130,51,1},{153,72,1}},dark,3,-1)
        oval(60,46,0,42,17,10,base);eye(37,42,10,3)
    elseif kind=="shrimp" then
        for i=0,6 do
            oval(38+i*13,34+(i-2)^2,0,19-i,18-i,14-i,base)
            ribbon({{37+i*11,42,0},{37+i*11,60,3},{32+i*11,66,4}},fin,1.5,-1)
        end
        fan({112,49,2},{{109,76},{130,75},{147,62},{115,48}},fin)
        ribbon({{40,31,6},{22,20,4},{6,40,0}},fin,1,1)
        eye(28,28,14,4)
    elseif kind=="turtle" or kind=="frog" or kind=="newt" then
        for _,sign in ipairs({-1,1}) do
            for _,x in ipairs({53,107}) do
                ribbon({{x,45,1},{x+15,45+sign*25,3},{x-6,45+sign*33,4}},fin,9,-1)
            end
        end
        if kind=="newt" then ribbon({{95,45,1},{135,57,1},{153,28,2}},base,10,-1) end
        oval(86,45,0,42,kind=="newt" and 14 or 25,18,base)
        if kind=="turtle" then oval(85,40,8,36,21,15,mix(base,fin,.37),1) end
        oval(38,44,4,24,17,16,base);eye(29,37,20,4)
    elseif kind=="eel" then
        hull({{7,45,0,0},{16,42,9,6},{36,39,12,9},{54,36,9,7},{78,45,8,6},
            {97,55,7,6},{119,54,6,5},{141,41,4,3},{154,34,0,0}},base,12)
        eye(21,39,7,3)
    elseif kind=="spirit" then
        for _,x in ipairs({44,116}) do fan({x,31,0},{{x-14,40},{x-8,2},{x+20,28}},fin,-1) end
        oval(80,45,0,45,33,24,base)
        oval(80,53,17,30,20,10,fin,1)
        eye(62,42,26,5);eye(98,42,26,5)
        fan({80,60,31},{{74,53,30},{86,53,30}},dark,2)
    elseif kind=="mermaid" then
        hull({{38,38,0,0},{52,46,15,11},{73,59,12,9},{96,63,9,7},{123,34,5,4},{126,30,0,0}},base,10)
        fan({122,38,0},{{104,6},{131,23},{154,11},{142,34}},base)
        oval(43,32,0,26,23,19,fin)
        oval(49,35,10,18,16,14,0xE8A86D,1);eye(40,34,21,3)
    else
        local h=halfHeight[kind] or 19
        local narrow=kind=="bill" or kind=="sail"
        local nose=narrow and 30 or 6
        local depth=math.min(15,h*.74)
        -- 身体比例：不同鱼的长短胖瘦，让轮廓有明显差异
        local bodyLen, widthMul = 123, 1
        if kind=="round" or kind=="sun" then bodyLen,widthMul=98,1.28
        elseif kind=="slim" or kind=="long" then bodyLen,widthMul=131,.72
        elseif kind=="flat" then bodyLen,widthMul=110,1.38
        elseif kind=="shark" or kind=="tuna" then bodyLen,widthMul=127,.9
        elseif kind=="perch" then bodyLen,widthMul=118,1.12
        elseif kind=="bill" then bodyLen,widthMul=132,.8
        elseif kind=="carp" then bodyLen,widthMul=115,1.02
        elseif kind=="whisker" then bodyLen,widthMul=104,1.15
        elseif kind=="dragon" then bodyLen,widthMul=128,.85
        elseif kind=="lantern" then bodyLen,widthMul=100,1.05
        elseif kind=="sail" then bodyLen,widthMul=135,.75 end
        -- 背部曲线：高背鱼拱起，流线鱼平缓
        local backArch = 1
        if kind=="perch" then backArch = 1.6
        elseif kind=="shark" or kind=="tuna" then backArch = 0.55
        elseif kind=="round" or kind=="sun" then backArch = 1.2 end
        local function bodyPaint(x,y,i,j)
            local f=(y-45)/h
            local c=mix(base,dark,math.max(0,-f)*.97)
            if pattern=="stripe" and math.abs(f)<.12 then c=mix(c,belly,.45) end
            if pattern=="bar" and i%2==0 and f<.2 then c=mix(c,dark,.52) end
            if pattern=="koi" and (x>62 and x<77 or x<47) then c=mix(belly,0xFFFFFF,.5) end
            if pattern=="armor" and math.abs(f)<.28 then c=mix(c,belly,.57) end
            if pattern=="spot" and (i*7+j)%5==0 then c=mix(c,dark,.88) end
            if f>0 then c=mix(c,belly,math.min(.96,f*1.36)) end
            return c
        end
        local profile={}
        for i,q in ipairs({
            {0,.18,.07,.04},{.065,.13,.3,.28},{.17,.01,.55,.54},{.28,-.01,.79,.82},
            {.40,-.05,.95,.96},{.54,-.065,1,1},{.66,-.04,.90,.92},
            {.77,-.015,.72,.73},{.87,0,.48,.48},{.95,.01,.28,.28},{1,0,.22,.19},{1.03,0,0,0}
        }) do
            local yOff = q[2] < 0 and q[2] * backArch or q[2]
            profile[i]={nose+(bodyLen-nose)*q[1],45+h*yOff,h*q[3]*widthMul,depth*q[4]}
        end
        hull(profile,bodyPaint,14)
        if kind=="sun" then
            fan({95,44,0},{{68,22},{102,2},{122,44},{102,89},{68,59}},fin,-1)
        else
            local fork=kind=="tuna" and (bodyLen+35) or (bodyLen+30)
            fan({bodyLen-10,45,0},{{bodyLen+1,39},{bodyLen+17,29},{fork,21},{bodyLen+28,27},{bodyLen+26,33},{bodyLen+23,38},
                {bodyLen+21,45},{bodyLen+24,52},{bodyLen+26,57},{fork,69},{bodyLen+21,64},{bodyLen+14,60},{bodyLen+1,51}},fin,-1)
        end
        local top=45-h
        local crest=(kind=="sail" or kind=="dragon") and 2 or top-13
        if kind=="shark" then
            fan({72,36,0},{{48,27},{85,3},{85,35}},fin,-1)
        else
            fan({76,36,0},{{39,top+9},{50,crest+9},{54,crest+8},{60,crest+3},
                {62,crest+5},{68,crest},{69,crest+4},{73,crest+1},{74,crest+5},{79,crest+4},
                {80,crest+8},{85,crest+6},{87,crest+11},{93,top+3},{102,top+13}},fin,-1)
        end
        fan({91,49,0},{{79,45+h*.8},{101,52+h},{94,49+h*.53}},fin,-1)
        fan({53,50,-3},{{45,45+h*.65},{63,55+h},{61,45+h*.7}},fin,-1)
        local cheek=nose+(bodyLen-nose)*.29
        local d=depth*.88
        fan({cheek+2,48,d},{{cheek+14,48,d+1},{cheek+30,54,d+5},
            {cheek+27,58,d+4},{cheek+21,59,d+3},{cheek+8,55,d}},fin,1,1)
        ribbon({{cheek-4,45-h*.57,d-1},{cheek+2,44,d},{cheek,45+h*.34,d},
            {cheek-8,45+h*.60,d-1}},dark,1.1,1)
        local lip=45+h*.18
        fan({nose+6,lip+4,3},{{nose,lip-1,2},{nose+11,lip+1,4},{nose+15,lip-1,6}},dark,1)
        fan({nose+1,lip+2,3},{{nose+12,lip+2,5},{nose+12,lip+5,5},{nose+6,lip+5,3}},mix(base,belly,.56),1)
        if narrow then fan({nose+12,lip,0},{{1,lip-2},{3,lip+1},{nose+2,lip+3}},base) end
        if kind=="whisker" or kind=="carp" then
            ribbon({{nose+9,lip+2,6},{nose+6,lip+8,7},{nose+17,lip+16,6}},fin,1,1)
        elseif kind=="lantern" then
            ribbon({{54,31,0},{43,7,1},{22,7,1},{16,19,1}},base,2,-1)
            oval(16,20,1,5,5,4,0xFFDA6F)
        end
        eye(nose+(bodyLen-nose)*.15,45-h*.08,depth*.51,kind=="slim" and 3.1 or 4.2)
        if kind=="flat" then eye(nose+26,39,depth*.72,3.3) end
    end
    return m
end

local current
local function nearLast(a,b)
    if a.depth==b.depth then return a[8]<b[8] end
    return a.depth<b.depth
end

-- 以三角面法线计算侧上方光照。色阶取整以限制 NanoVG 颜色缓存大小。
local function shade(face,a,b,c)
    local ux,uy,uz=b.X-a.X,b.Y-a.Y,b.Z-a.Z
    local vx,vy,vz=c.X-a.X,c.Y-a.Y,c.Z-a.Z
    local x,y,z=uy*vz-uz*vy,uz*vx-ux*vz,ux*vy-uy*vx
    local length=math.sqrt(x*x+y*y+z*z)
    if length < .0001 then return nil end
    local sign=z>0 and 1 or -1
    local key=sign*(-.38*x-.58*y+.72*z)/length
    local k=math.floor((.82+.32*key+face[8])*24+.5)/24
    local rim=math.max(0,key-.84)
    local gleam=math.floor(rim*13+.5)*14
    return rgb(face[4]*k+gleam,face[5]*k+gleam*.94,face[6]*k+gleam*.76)
end

-- 求投影后三角面与竖直截线相交处的最低点。只采样躯干，甩尾时手不会被尾鳍带走。
local function underside(edgeX, low, a, b)
    if (a.u <= edgeX and b.u > edgeX) or (b.u <= edgeX and a.u > edgeX) then
        local t = (edgeX - a.u) / (b.u - a.u)
        return math.max(low, a.v + t * (b.v - a.v))
    end
    return low
end

local function supportAt(x, low, a, b, c)
    if x < math.min(a.u,b.u,c.u) or x > math.max(a.u,b.u,c.u) then return low end
    low = underside(x,low,a,b)
    low = underside(x,low,b,c)
    return underside(x,low,c,a)
end

function Portraits.Project(id,mutation,swing)
    if not current or current.id~=id or current.mutation~=mutation then
        current=Portraits.NewModel(id,mutation)
    end
    return Portraits.Pose(current,swing)
end

-- 每条游鱼持有独立网格，复用顶点和三角面，只计算新的姿势。
function Portraits.Pose(m,swing)
    local beat=(swing or 0)/8
    local yaw=.065+beat*.11
    local roll=.07+beat*.15
    local cy,sy,cr,sr=cos(yaw),sin(yaw),cos(roll),sin(roll)
    for _,v in ipairs(m.points) do
        local f=math.max(0,(v.x-84)/72)
        local x=v.x-80-f*f*beat*beat*6
        local y=v.y-46+f*f*beat*6+v.flex*beat*1.6
        local z=v.z+(f*f*21+v.flex*2)*beat
        local depth=z*cy-x*sy
        v.X,v.Y,v.Z=x*cy+z*sy,y*cr-depth*sr,y*sr+depth*cr
        local perspective=430/(430-v.Z)
        v.u,v.v=80+v.X*perspective,46+v.Y*perspective
    end
    local count=0
    local left, right = 0, 0
    for _,face in ipairs(m.faces) do
        local a,b,c=face[1],face[2],face[3]
        local cross=(b.u-a.u)*(c.v-a.v)-(b.v-a.v)*(c.u-a.u)
        if math.abs(cross)>.02 then
            if face.body then
                left = supportAt(m.supports[1],left,a,b,c)
                right = supportAt(m.supports[2],right,a,b,c)
            end
            face.depth=(a.Z+b.Z+c.Z)/3+face[7]*50
            count=count+1
            m.visible[count]=face
        end
    end
    for i=#m.visible,count+1,-1 do m.visible[i]=nil end
    m.left, m.right, m.beat = left, right, beat
    table.sort(m.visible,nearLast)
    return m
end

function Portraits.Draw(p,m)
    local mutation, beat = m.mutation, m.beat
    for _,face in ipairs(m.visible) do
        local a,b,c=face[1],face[2],face[3]
        local tint=shade(face,a,b,c)
        if tint then
            -- 轻微扩边，避免相邻三角面之间漏出水面颜色。
            local u,v=(a.u+b.u+c.u)/3,(a.v+b.v+c.v)/3
            p.poly(tint,a.u+(a.u-u)*.037,a.v+(a.v-v)*.037,
                b.u+(b.u-u)*.037,b.v+(b.v-v)*.037,c.u+(c.u-u)*.037,c.v+(c.v-v)*.037)
        end
    end
    for _,eye in ipairs(m.eyes) do
        local v,r=eye[1],eye[2]
        local x,y=v.u,v.v
        p.oval(0x612D20,255,x,y,r+1,r+1)
        p.oval(0xF8BE5C,255,x,y,r,r)
        p.oval(0x2E1917,255,x,y,r*.81,r*.81)
        p.oval(0x100F19,255,x-.3,y-.2,r*.57,r*.57)
        p.oval(0xFFFADE,255,x-1.2,y-1.35,r*.22,r*.22)
    end
    if mutation and mutation~="normal" then
        for i=1,3 do
            local x,y=26+i*29,7+i%2*6+beat*2
            p.poly(0xFFF4C2,x,y-4,x+1,y-1,x+4,y,x+1,y+1,x,y+4,x-1,y+1,x-4,y,x-1,y-1)
        end
    end
end

return Portraits
