-- Disposable QEMU fixture for tools/screenshots.py. Four imaginary local EPUB
-- editions have their own jackets assembled from Folio's stock art and glyphs.
-- No user files, system catalog, actual EPUBs or external images are read.
local ffi=require("ffi")
local floor,min,max=math.floor,math.min,math.max
local catalog={
    {title="Treasure Island",author="Robert Louis Stevenson"},
    {title="Persuasion",author="Jane Austen"},
    {title="The Time Machine",author="H. G. Wells"},
    {title="A Room with a View",author="E. M. Forster"},
}
for i,b in ipairs(catalog) do
    b.kind,b.format,b.path="file","EPUB","/mnt/us/books/volume"..i..".epub"
end

-- Only the eight-bit, portrait-oriented blits needed by this fixture.
BB={COLOR_BLACK=0,COLOR_WHITE=255,TYPE_BB8=1}
BB.__index=BB
function BB.new(w,h)
    return setmetatable({w=w,h=h,data=ffi.new("uint8_t[?]",w*h)},BB)
end
function BB:getWidth() return self.w end
function BB:getHeight() return self.h end
function BB:free() self.data=nil end
function BB:invert()
    for i=0,self.w*self.h-1 do self.data[i]=255-self.data[i] end
end
function BB:paintRect(x,y,w,h,color)
    assert(x>=0 and y>=0 and x+w<=self.w and y+h<=self.h)
    for j=y,y+h-1 do ffi.fill(self.data+j*self.w+x,w,color) end
end
function BB:blitFrom(src,x,y,u,v,w,h)
    u,v=u or 0,v or 0
    w,h=w or src.w,h or src.h
    assert(x>=0 and y>=0 and x+w<=self.w and y+h<=self.h)
    assert(u>=0 and v>=0 and u+w<=src.w and v+h<=src.h)
    for j=0,h-1 do
        ffi.copy(self.data+(y+j)*self.w+x,src.data+(v+j)*src.w+u,w)
    end
end
package.loaded["ffi/blitbuffer"]=BB
local render={}
package.loaded["ui/renderimage"]=render
function render:scaleBlitBuffer(src,w,h)
    local out=BB.new(w,h)
    for y=0,h-1 do
        local top=floor(y*src.h/h)
        local bottom=max(top,floor((y+1)*src.h/h)-1)
        for x=0,w-1 do
            local left=floor(x*src.w/w)
            local right=max(left,floor((x+1)*src.w/w)-1)
            local sum=0
            for j=top,bottom do
                for i=left,right do sum=sum+src.data[j*src.w+i] end
            end
            out.data[y*w+x]=floor(sum/((right-left+1)*(bottom-top+1))+.5)
        end
    end
    return out
end

-- Read exactly the bitmap resources consumed by the native C renderer.
local file=assert(io.open("/usr/share/folio/print.bin","rb"))
local function int() return tonumber(ffi.cast("int32_t *",file:read(4))[0]) end
local faces,plates={},{}
local n,c=int(),int()
for i=0,n-1 do
    local face={}
    faces[i]=face
    for j=32,31+c do
        local adv,x,y,w,h=int(),int(),int(),int(),int()
        face[j]={adv=adv,x=x,y=y,w=w,h=h,data=file:read(w*h)}
    end
end
file:seek("cur",int()*112*112)
for i=1,6 do plates[i]=assert(file:read(881*289)) end
file:close()

local function measure(glyphs,s,tracking)
    local w=0
    for i=1,#s do w=w+glyphs[s:byte(i)].adv+tracking end
    return w-tracking
end
local function drawText(buf,x,baseline,s,glyphs,ink,tracking)
    for i=1,#s do
        local g=glyphs[s:byte(i)]
        for r=0,g.h-1 do
            local y=baseline+g.y+r
            local start=y*buf.w+x+g.x
            for k=0,g.w-1 do
                local alpha=g.data:byte(r*g.w+k+1)
                if alpha>0 and y>=0 and y<buf.h and x+g.x+k>=0 and x+g.x+k<buf.w then
                    local bg=buf.data[start+k]
                    buf.data[start+k]=floor((ink*alpha+bg*(255-alpha)+127)/255)
                end
            end
        end
        x=x+g.adv+tracking
    end
end

-- Fictional bindings for the screenshot catalog. Coordinates are in jacket
-- space, independent of the guest's window layout and cover placement.
local function jacket(index)
    local bb=BB.new(420,568)
    local function rect(...) bb:paintRect(...) end
    local function border(x,y,w,h,k,ink)
        rect(x,y,w,k,ink);rect(x,y+h-k,w,k,ink)
        rect(x,y,k,h,ink);rect(x+w-k,y,k,h,ink)
    end
    local function imprint(font,y,s,ink,tracking)
        local glyphs=faces[font]
        local x=floor((420-measure(glyphs,s,tracking or 0))/2)
        assert(x>0,s)
        drawText(bb,x,y,s,glyphs,ink,tracking or 0)
    end
    local function scene(id,x,y,w,h,focus,radius)
        local art=plates[id]
        local scale=min(881/w,289/h)
        local origin=max(0,min(881-w*scale,focus-w*scale/2))
        for j=0,h-1 do
            local row=floor((289-h*scale)/2+(j+.5)*scale)*881
            for i=0,w-1 do
                local d=(i-w/2)^2+(j-h/2)^2
                if not radius or d<radius^2 then
                    local v=art:byte(row+floor(origin+(i+.5)*scale)+1)
                    if radius and d>(radius-5)^2 then v=0 end
                    bb.data[(y+j)*bb.w+x+i]=v
                end
            end
        end
    end
    if index==1 then
        -- Black cloth, inset double rule, lighthouse woodcut.
        border(11,11,398,546,4,255);border(21,21,378,526,2,255)
        imprint(2,91,"TREASURE",255,7)
        imprint(0,159,"ISLAND",255,9)
        scene(6,32,190,356,222,620)
        imprint(13,469,"ROBERT LOUIS",255,5)
        imprint(13,516,"STEVENSON",255,7)
    elseif index==2 then
        -- White linen, bird medallion and a delicate ruled colophon.
        rect(0,0,420,568,255);border(10,10,400,548,4,0)
        imprint(12,100,"Persuasion",0,1)
        scene(4,60,133,300,300,460,149)
        rect(97,466,226,3,0)
        imprint(3,521,"JANE AUSTEN",0,3)
    elseif index==3 then
        -- Nocturnal railway, oversized stacked type, white author panel.
        imprint(0,88,"THE TIME",255)
        imprint(0,161,"MACHINE",255)
        scene(3,0,194,420,267,442)
        rect(0,186,420,4,255);rect(0,465,420,103,255)
        imprint(2,533,"H. G. WELLS",0,1)
    else
        -- A triptych of windows overlooking an orchard.
        rect(0,0,420,568,255);border(9,9,402,550,5,0)
        scene(5,32,32,356,237,446)
        border(28,28,364,245,5,0)
        for _,x in ipairs{145,266} do rect(x,32,9,237,0) end
        rect(32,98,356,8,0)
        imprint(0,353,"A Room",0,2)
        imprint(2,414,"with a View",0,1)
        rect(14,450,392,104,0);imprint(3,515,"E. M. FORSTER",255,3)
    end
    return bb
end
local info={}
package.loaded["apps/filemanager/filemanagerbookinfo"]=info
function info:getCoverImage(_,path)
    for i,b in ipairs(catalog) do
        if b.path==path then return jacket(i) end
    end
end

-- Stand in for KOReader's text widgets. Reuse the most similar bundled
-- bitmap face at each requested height. All metadata is ASCII in this test.
package.loaded["ui/font"]={getFace=function(_,name,size) return {name=name,h=size} end}
local Text={}
package.loaded["ui/widget/textwidget"]=Text
function Text:getFontSizeToFitHeight(_,h) return h end
function Text:new(t)
    local h=t.face.h
    local font
    if t.face.name=="tfont" then
        font=h>=74 and 0 or h>=60 and 12 or h>=53 and 2 or h>=46 and 3 or 5
    else
        font=h>=46 and 4 or h>=39 and 8 or 6
    end
    t.glyphs=faces[font]
    return setmetatable(t,{__index=self})
end
function Text:getSize()
    return {w=measure(self.glyphs,self.text,0),h=self.face.h}
end
function Text:paintTo(buf,x,y)
    assert(not self.max_width or self:getSize().w<=self.max_width,self.text)
    drawText(buf,x,y+floor(self.face.h*.79),self.text,self.glyphs,self.fgcolor or 0,0)
end
function Text:free() end

Covers=dofile("/covers.lua")
local Books=dofile("/books.lua")
local page={catalog=catalog,back=BB.new(1264,1680,BB.TYPE_BB8)}
local home,library
io.stdout:setvbuf("no")
for line in io.lines() do
    local dark,offset,drop=line:match("^H (%d) (%d+) (%-?%d+)$")
    if dark then home={tonumber(offset),dark=="1",tonumber(drop)} end
    if line:match("^L [01]$") then library=true end
    print(line)
    local n=tonumber(line:match("^R (%d+)$"))
    if n then
        assert(n==1264*1680)
        local pixels=assert(io.read(n))
        if home or library then
            ffi.copy(page.back.data,pixels,n)
            if library then
                page.books={rows=catalog,page=1,query="",dark=false}
                Books.paint(page)
                page.books=nil
            else
                Books.paintHome(page,unpack(home))
            end
            pixels=ffi.string(page.back.data,n)
            home,library=nil,nil
        end
        io.write(pixels)
    end
end
