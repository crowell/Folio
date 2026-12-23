-- Synthetic metadata only. These shims run in the disposable test guest.
local ffi=require("ffi")
local function module(name, object)
    package.preload[name] = function() return object end
end
local state={labels={}}
local files={"a.epub","z.pdf","older.txt","More","More.sdr","My Clippings.txt","ignore.kfx"}
local lfs={}
function lfs.dir(path)
    local t=not state.empty and path=="/mnt/us/documents" and files or {}
    local i=0
    return function() i=i+1;return t[i] end
end
function lfs.symlinkattributes(path,key)
    if path=="/mnt/us/books" then return nil end
    local mode=path=="/mnt/us/documents" and "directory" or "file"
    return key and mode or {mode=mode,modification=1}
end
function lfs.attributes(path,key)
    if path=="/usr/bin/lipc-set-prop" then return "file" end
end
module("libs/libkoreader-lfs",lfs)
module("lfs",lfs)

local columns={"p_cdeType","p_type","p_titles_0_nominal","p_cdeKey","p_lastAccess",
               "p_contentState","p_location","p_isArchived","p_credits_0_name_collation"}
local data={}
for n=1,9 do
    data[n]={p_cdeType="EBOK",p_type="Entry:Item",p_titles_0_nominal="Story "..n,
        p_cdeKey="B00000000"..n,p_lastAccess=tostring(200-n),p_contentState=n==2 and "0" or "1",
        p_isArchived=n==2 and "1" or "0",p_credits_0_name_collation="Writer "..n,
        p_location=n==2 and "" or "/mnt/us/documents/test"..n..".kfx"}
end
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
