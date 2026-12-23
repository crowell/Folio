-- Stand in for KOReader's text widgets during QEMU screenshot capture.
-- This fixture lives only in the disposable VM. The plugin uses the real
-- device catalog and KOReader's fonts.
local ffi=require("ffi")
local catalog={
    {title="Treasure Island",author="Robert Louis Stevenson"},
    {title="Persuasion",author="Jane Austen"},
    {title="The Time Machine",author="H. G. Wells"},
    {title="A Room with a View",author="E. M. Forster"},
}
BB={COLOR_BLACK=0,COLOR_WHITE=255}
local file=assert(io.open("/usr/share/folio/print.bin","rb"))
local function int() return tonumber(ffi.cast("int32_t *",file:read(4))[0]) end
local faces={}
local n,c=int(),int()
for i=0,n-1 do
    local face={}
    faces[i]=face
    for j=32,31+c do
        local adv,x,y,w,h=int(),int(),int(),int(),int()
        face[j]={adv=adv,x=x,y=y,w=w,h=h,data=file:read(w*h)}
    end
end
file:close()
package.loaded["ui/font"]={getFace=function(_,name,size) return size end}
local Text={}
package.loaded["ui/widget/textwidget"]=Text
function Text:getFontSizeToFitHeight(_,h) return h end
function Text:new(t)
    t.glyphs=faces[({[68]=2,[47]=4,[41]=3,[35]=6})[t.face]]
    return setmetatable(t,{__index=self})
end
function Text:getSize()
    local w=0
    for c in self.text:gmatch(".") do w=w+self.glyphs[c:byte()].adv end
    return {w=w,h=self.face}
end
function Text:paintTo(buf,x,y)
    assert(self:getSize().w<=self.max_width,self.text)
    local baseline=y+math.floor(self.face*.79)
    for c in self.text:gmatch(".") do
        local g=self.glyphs[c:byte()]
        for r=0,g.h-1 do
            local start=(baseline+g.y+r)*1264+x+g.x
            for k=0,g.w-1 do
                local alpha=g.data:byte(r*g.w+k+1)
                if alpha>0 then buf[start+k]=255-alpha end
            end
        end
        x=x+g.adv
    end
end
function Text:free() end
local Books=dofile("/books.lua")
local page={catalog=catalog,back=ffi.new("uint8_t[?]",1264*1680)}
io.stdout:setvbuf("no")
local home=false
for line in io.lines() do
    if line=="H 0 0" then home=true end
    print(line)
    local n=tonumber(line:match("^R (%d+)$"))
    if n then
        assert(n==1264*1680)
        local pixels=assert(io.read(n))
        if home then
            ffi.copy(page.back,pixels,n)
            Books.paintHome(page,0,false)
            pixels=ffi.string(page.back,n)
            home=false
        end
        io.write(pixels)
    end
end
