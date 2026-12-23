-- Synthetic metadata only. These shims run in the disposable test guest.
local ffi=require("ffi")
local function module(name, object)
    package.preload[name] = function() return object end
end
local state={labels={},colors={hero=51,shelf=136,personal=204}}
local files={"a.epub","z.pdf","older.txt","More","More.sdr","My Clippings.txt","ignore.kfx"}
local cache="/mnt/us/system/thumbnails/"
local hero=cache.."thumbnail_B000000001_EBOK_portrait.jpg"
local shelf=cache.."catalog-only.jpg"
local corrupt=cache.."thumbnail_B000000004_EBOK_portrait.jpg"
local personal="/mnt/us/documents/a.epub"
local thumbs={[hero]=state.colors.hero,[shelf]=state.colors.shelf,[corrupt]="corrupt"}
local lfs={}
function lfs.dir(path)
    local t=not state.empty and path=="/mnt/us/documents" and files or {}
    local i=0
    return function() i=i+1;return t[i] end
end
function lfs.symlinkattributes(path,key)
    if path=="/mnt/us/books" then return nil end
    local info={mode="file",modification=1,size=16384}
    if path=="/mnt/us/documents" or path==cache:sub(1,-2) then
        info.mode="directory"
    elseif not thumbs[path] and not path:match("^/mnt/us/documents/") then
        return nil
    end
    if key then return info[key] end
    return info
end
function lfs.attributes(path,key)
    if path=="/usr/bin/lipc-set-prop" then return "file" end
    return lfs.symlinkattributes(path,key)
end
module("libs/libkoreader-lfs",lfs)
module("lfs",lfs)

-- Synthetic solid-color buffers make it possible to check exact pixels after
-- scaling and compositing. These fixtures never open a file or a document.
local function solid(color)
    local BB=require("ffi/blitbuffer")
    local image=BB.new(210,300,BB.TYPE_BB8)
    ffi.fill(image.data,image.w*image.h,color)
    return image
end
local render={}
function render:renderImageFile(path,wantFrames)
    assert(wantFrames==false)
    local color=thumbs[path]
    if not color then return nil end
    if color=="corrupt" then error("Synthetic invalid JPEG") end
    return solid(color)
end
function render:scaleBlitBuffer(src,w,h,freeOriginal)
    assert(src.data and freeOriginal==false)
    local BB=require("ffi/blitbuffer")
    local dst=BB.new(w,h,BB.TYPE_BB8)
    for y=0,h-1 do
        local row=math.floor(y*src.h/h)*src.w
        for x=0,w-1 do
            dst.data[y*w+x]=src.data[row+math.floor(x*src.w/w)]
        end
    end
    return dst
end
module("ui/renderimage",render)
local bookInfo={}
function bookInfo:getCoverImage(doc,path)
    if path==personal then return solid(state.colors.personal) end
end
module("apps/filemanager/filemanagerbookinfo",bookInfo)

local columns={"p_cdeType","p_type","p_titles_0_nominal","p_cdeKey","p_lastAccess",
               "p_contentState","p_location","p_isArchived","p_credits_0_name_collation","p_thumbnail"}
local data={}
for n=1,9 do
    data[n]={p_cdeType="EBOK",p_type="Entry:Item",p_titles_0_nominal="Story "..n,
        p_cdeKey="B00000000"..n,p_lastAccess=tostring(200-n),p_contentState=n==2 and "0" or "1",
        p_isArchived=n==2 and "1" or "0",p_credits_0_name_collation="Writer "..n,
        p_location=n==2 and "" or "/mnt/us/documents/test"..n..".kfx"}
end
data[3].p_thumbnail="file://"..shelf
local sql,index,names={},0
function sql.folio_db_open(uri,ptr,flags)
    assert(uri:find("mode=ro",1,true) and flags==0x41)
    ptr[0]=ffi.cast("void *",1)
    return 0
end
function sql.folio_db_prepare(db,q,size,stmt)
    index=0;names=nil
    if q:find("^SELECT ") then
        names={}
        for name in q:match("^SELECT (.-) FROM"):gmatch("[^,]+") do names[#names+1]=name end
    else assert(q:find("PRAGMA table_info",1,true)) end
    stmt[0]=ffi.cast("void *",2)
    return 0
end
function sql.folio_db_step()
    index=index+1;return index<=(names and (state.empty and 0 or #data) or #columns) and 100 or 101
end
function sql.folio_db_text(stmt,col)
    if not names then return columns[index] end
    return data[index][names[col+1]]
end
function sql.folio_db_size(stmt,col) return #sql.folio_db_text(stmt,col) end
function sql.folio_db_finish() return 0 end
function sql.folio_db_close() return 0 end
function ffi.loadlib(name)
    assert(name=="sqlite3")
    if state.unavailable then error("No catalog in guest") end
    return sql
end

local tw={}
function tw:getFontSizeToFitHeight(font,h) return h-4 end
function tw:new(o) return setmetatable(o,{__index=self}) end
function tw:getSize() return {h=self.face,w=math.min(self.max_width or 3000,#self.text*18)} end
function tw:paintTo(bb,x,y)
    assert(x>=0 and x+self.max_width<=1264 and y>=0 and y+self.face<=1680)
    state.labels[#state.labels+1]=self.text
end
function tw:free() end
module("ui/widget/textwidget",tw)
module("ui/font",{getFace=function(_,name,size) return size end})
module("document/documentregistry",{hasProvider=function() return true end})
module("apps/reader/readerui",{showReader=function(_,path) state.file=path end})
local dialog={new=function(_,o)
    o.dialog=true
    o.getInputText=function() return "WRIter 2" end
    o.onShowKeyboard=function() end
    return o
end}
module("ui/widget/inputdialog",dialog)
module("ui/widget/confirmbox",dialog)
return state
