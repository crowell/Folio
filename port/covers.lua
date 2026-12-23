-- Read artwork on the KOReader side. Only the visible books are requested.
local Covers={}
local maxWidth,maxHeight=328,504
local limit=20 -- At most 3.2 MiB of eight-bit thumbnails in the session cache.

local function thumbnail(path)
    if not path then return end
    local ok,lfs=pcall(require,"libs/libkoreader-lfs")
    if not ok then lfs=require("lfs") end
    local attr=lfs.symlinkattributes(path)
    if not attr or attr.mode~="file" or attr.size<=0 or attr.size>8*1024*1024 then return end
    local render=require("ui/renderimage")
    local decoded,bb=pcall(render.renderImageFile,render,path,false)
    if decoded then return bb end
end

local function source(w,b)
    local bb=thumbnail(b.thumbnail)
    if bb then return bb end
    if b.asin and b.cde then
        local path="/mnt/us/system/thumbnails/thumbnail_"..b.asin.."_"..b.cde.."_portrait.jpg"
        if path~=b.thumbnail then bb=thumbnail(path) end
        if bb then return bb end
    end
    if b.kind=="file" and b.path then
        local info=require("apps/filemanager/filemanagerbookinfo")
        local doc=w.owner and w.owner.ui and w.owner.ui.document
        return info:getCoverImage(doc,b.path)
    end
end

-- Preserve the entire front cover, even for a landscape document.
local function fit(bb,mw,mh)
    local w,h=bb:getWidth(),bb:getHeight()
    assert(w>0 and h>0)
    local ratio=math.min(mw/w,mh/h)
    local width=math.max(1,math.floor(w*ratio+0.5))
    local height=math.max(1,math.floor(h*ratio+0.5))
    if width==w and height==h then return bb end
    return assert(require("ui/renderimage"):scaleBlitBuffer(bb,width,height,false))
end

local function load(w,b)
    local original=source(w,b)
    if not original then return end
    local scaled=fit(original,maxWidth,maxHeight)
    local width,height=scaled:getWidth(),scaled:getHeight()
    local out=BB.new(width,height,BB.TYPE_BB8)
    out:blitFrom(scaled,0,0,0,0,width,height)
    if scaled~=original then scaled:free() end
    original:free()
    return out
end

local function remember(w,key,bb)
    local keys=w.coverKeys
    if #keys>=limit then
        local old=table.remove(keys,1)
        if w.covers[old] then w.covers[old]:free() end
        w.covers[old]=nil
    end
    keys[#keys+1]=key
    w.covers[key]=bb or false
end

local function cancel(w)
    local job=w.coverJob
    if not job then return end
    w.coverJob=nil
    UIManager:unschedule(job.poll)
    reap(job.pid,0)
    job.file:close()
end

function Covers.close(w)
    cancel(w)
    for _,bb in pairs(w.covers or {}) do if bb then bb:free() end end
    w.covers,w.coverKeys,w.pending=nil,nil,nil
end

function Covers.begin(w)
    cancel(w)
    w.covers=w.covers or {}
    w.coverKeys=w.coverKeys or {}
    w.pending={}
end

local function get(w,b)
    -- The screenshot renderer has no UI event loop or private runtime.
    if not w.dir then return load(w,b) end
    local key=b.path or (b.asin and b.cde..":"..b.asin) or b.thumbnail
    if not key then return end
    if w.covers[key]==nil then
        w.pending[key]=b
    else
        -- A shelf turn should not evict the featured book that stays visible.
        for i,k in ipairs(w.coverKeys) do
            if k==key then
                table.remove(w.coverKeys,i)
                w.coverKeys[#w.coverKeys+1]=key
                break
            end
        end
    end
    return w.covers[key]
end

-- Place a thin rule and optional classic Mac shadow around the image.
-- Clear the old binding or file icon only after scaling succeeds.
function Covers.paint(w,b,x,y,width,height,dark,style)
    local bb=get(w,b)
    if not bb then return false end
    local row=style=="row"
    local border,shadow=row and 2 or 4,row and 0 or 7
    local space=style=="tile" and 56 or 0
    local ok,img=pcall(fit,bb,width-2*border-shadow,height-2*border-shadow-space)
    if not ok then return false end
    local iw,ih=img:getWidth(),img:getHeight()
    local left=x+math.floor((width-iw-shadow)/2)
    local top=y+math.floor((height-ih-shadow-space)/2)
    local ink=dark and BB.COLOR_WHITE or BB.COLOR_BLACK
    local dst=w.back
    dst:paintRect(x,y,width,height,dark and BB.COLOR_BLACK or BB.COLOR_WHITE)
    if shadow>0 then
        dst:paintRect(left-border+shadow,top-border+shadow,iw+2*border,ih+2*border,ink)
    end
    dst:paintRect(left-border,top-border,iw+2*border,ih+2*border,ink)
    dst:blitFrom(img,left,top,0,0,iw,ih)
    if img~=bb then img:free() end
    if not w.dir then bb:free() end
    return true
end

-- A decoder can be slow or fail on a malformed document. Do that work in
-- one child per visible set. The unlinked RAM file never enters the chroot.
local function decode(w,jobs,file)
    C.close(w.socket)
    for _,job in ipairs(jobs) do
        local ok,bb=pcall(load,w,job.book)
        if ok and bb then
            local width,height=bb:getWidth(),bb:getHeight()
            file:write(width.." "..height.."\n",ffi.string(bb.data,width*height))
            bb:free()
        else
            file:write("0 0\n")
        end
        file:flush()
    end
end

local function readImage(file)
    local line=file:read("*l") or ""
    local width,height=line:match("^(%d+) (%d+)$")
    width,height=tonumber(width),tonumber(height)
    if not width or width<1 or height<1 or width>maxWidth or height>maxHeight then return end
    local bytes=file:read(width*height)
    if not bytes or #bytes~=width*height then return end
    local bb=BB.new(width,height,BB.TYPE_BB8)
    ffi.copy(bb.data,bytes,#bytes)
    return bb
end

function Covers.finish(w,redraw)
    if not next(w.pending) then return end
    local jobs={}
    for key,b in pairs(w.pending) do jobs[#jobs+1]={key=key,book=b} end
    local path=w.dir.."/covers.tmp"
    local file=io.open(path,"w+b")
    if not file then return end
    if not os.remove(path) then file:close();return end
    local ok,pid=pcall(util.runInSubProcess,function() decode(w,jobs,file) end,false)
    if not ok or not pid or pid<=0 then file:close();return end
    local job={pid=pid,file=file,deadline=os.time()+8}
    w.coverJob=job
    job.poll=function()
        if w.closed or w.coverJob~=job then return end
        if not util.isSubProcessDone(pid,false) then
            if os.time()>job.deadline then cancel(w);return end
            UIManager:scheduleIn(0.06,job.poll)
            return
        end
        w.coverJob=nil
        file:seek("set",0)
        local changed=false
        for _,item in ipairs(jobs) do
            local image=readImage(file)
            remember(w,item.key,image)
            if image then changed=true end
        end
        file:close()
        if changed and not w.busy then redraw(w) end
    end
    UIManager:scheduleIn(0.06,job.poll)
end
return Covers
