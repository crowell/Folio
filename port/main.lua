-- Folio PW6. The plugin is inert until its Tools item is selected.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UIManager = require("ui/uimanager")
local Folio = WidgetContainer:extend{ name="folio", is_doc_only=false }
local W,H = 1264,1680  -- Folio's logical canvas. The PW6 exposes 1272 x 1696.
local manifest = {
-- MANIFEST
}
local directories = {"rootfs","rootfs/lib","rootfs/usr","rootfs/usr/local","rootfs/usr/local/bin",
    "rootfs/usr/share","rootfs/usr/share/folio","rootfs/usr/share/folio/library"}
local ffi, C, util, BB, Covers
local function notice(message)
    local text=tostring(message):gsub("^.-main%.lua:%d+:%s*","")
    UIManager:show(require("ui/widget/infomessage"):new{text="Folio\n\n"..text})
end

-- Keep native interfaces lazy, so opening KOReader does not run any Folio code.
local function runtime()
    ffi = require("ffi")
    C = ffi.C
    util = require("ffi/util")
    BB = require("ffi/blitbuffer")
    local device = require("device")
    assert(device:isKindle() and ffi.os=="Linux" and ffi.arch=="arm","This build needs a Kindle running ARM Linux.")
    local sw,sh=tonumber(device.screen:getWidth()),tonumber(device.screen:getHeight())
    assert(sw<sh, "Turn KOReader to portrait. It reports "..sw.." × "..sh..".")
    assert(sw>=W and sh>=H, "Folio needs at least "..W.." × "..H.." pixels. KOReader reports "..sw.." × "..sh..".")
    local defs={
        getuid="unsigned int getuid(void);", geteuid="unsigned int geteuid(void);",
        getpid="int getpid(void);",getppid="int getppid(void);",
        chmod="int chmod(const char *,unsigned int);", mkdir="int mkdir(const char *,unsigned int);",
        mkdtemp="char *mkdtemp(char *);", rmdir="int rmdir(const char *);",
        socketpair="int socketpair(int,int,int,int *);", dup2="int dup2(int,int);",
        close="int close(int);", send="int send(int,const void *,unsigned int,int);",
        recv="int recv(int,void *,unsigned int,int);",
        execve="int execve(const char *,char *const [],char *const []);", _exit="void _exit(int);",
        kill="int kill(int,int);", write="int write(int,const void *,unsigned int);",
    }
    for name,def in pairs(defs) do
        if not pcall(function() return C[name] end) then ffi.cdef(def) end
    end
    assert(C.getuid()==0 and C.geteuid()==0,
        "KOReader cannot start a chroot with its current permissions. Nothing was changed.")
    assert(util.runInSubProcess and util.isSubProcessDone,"This KOReader lacks subprocess support.")
    return sw,sh
end

local function crc32(bytes)
    local bit=require("bit")
    local crc=-1
    local table32=ffi.new("uint32_t[256]")
    local bxor, band, rshift=bit.bxor, bit.band, bit.rshift
    for i=0,255 do
        local x=i
        for j=1,8 do
            x=bxor(rshift(x,1),band(x,1)==1 and 0xedb88320 or 0)
        end
        table32[i]=x
    end
    for i=1,#bytes do
        crc=bxor(rshift(crc,8),table32[band(bxor(crc,bytes:byte(i)),255)])
    end
    return tonumber(ffi.cast("uint32_t",bit.bnot(crc)))
end

local function cleanup(self)
    if not self.dir then return end
    if self.source then self.source:close();self.source=nil end
    for _,entry in ipairs(manifest) do os.remove(self.dir.."/"..entry[1]) end
    for i=#directories,1,-1 do C.rmdir(self.dir.."/"..directories[i]) end
    C.rmdir(self.dir);self.dir=nil
end

local function unpackRuntime(self)
    local tmp=ffi.new("char[32]","/tmp/folio.XXXXXX")
    assert(C.mkdtemp(tmp)~=nil,"Could not create the temporary folder.")
    self.dir=ffi.string(tmp)
    assert(C.chmod(self.dir,448)==0,"Could not make a private work folder.")
    for _,sub in ipairs(directories) do
        local path=self.dir.."/"..sub
        assert(C.mkdir(path,493)==0 and C.chmod(path,493)==0,"Could not prepare the RAM filesystem.")
    end
    self.source=assert(io.open(self.base.."/payload.bin","rb"))
    for _,entry in ipairs(manifest) do
        local name,size,checksum,mode=unpack(entry)
        local data=self.source:read(size)
        assert(data and #data==size and crc32(data)==checksum,"Incomplete Folio payload. Recopy the plugin.")
        local path=self.dir.."/"..name
        local f=assert(io.open(path,"wb"))
        local ok=f:write(data)
        local finished=f:close()
        assert(ok and finished and C.chmod(path,mode)==0,"Could not write the temporary files.")
    end
    assert(not self.source:read(1),"Unexpected data after the Folio payload.")
    self.source:close();self.source=nil
end

local function spawn(self)
    local sockets=ffi.new("int[2]")
    assert(C.socketpair(1,1,0,sockets)==0,"Could not create the local display channel.")
    local parent,child=tonumber(sockets[0]),tonumber(sockets[1])
    self.socket,self.peer=parent,child
    local path=self.dir.."/enter-folio"
    local root=self.dir.."/rootfs"
    local argv=ffi.new("const char *[3]")
    local env=ffi.new("const char *[1]")
    local pid=util.runInSubProcess(function()
        argv[0]=path;argv[1]=root
        C.close(parent)
        for target=0,2 do if C.dup2(child,target)<0 then C._exit(126) end end
        C.execve(path,ffi.cast("char **",argv),ffi.cast("char **",env))
        local msg="Launcher failed (Linux error "..ffi.errno()..").\n"
        C.write(2,msg,#msg)
        C._exit(127)
    end,false)
    C.close(child);self.peer=nil
    assert(pid and pid>0,"Could not start the Folio process.")
    self.pid=pid
end

local function reap(pid,tries)
    if util.isSubProcessDone(pid,false) then return end
    if tries==6 then C.kill(pid,15) end
    if tries==12 then C.kill(pid,9) end
    if tries<24 then UIManager:scheduleIn(0.05,function() reap(pid,tries+1) end) end
end

local function release(self)
    if self.closed then return end
    self.closed=true
    if self.poll then UIManager:unschedule(self.poll) end
    if self.clock then UIManager:unschedule(self.clock) end
    if self.socket then C.close(self.socket);self.socket=nil end
    if self.peer then C.close(self.peer);self.peer=nil end
    if self.pid then reap(self.pid,0) end
    Covers.close(self)
    cleanup(self)
    self.books=nil
    self.catalog=nil
    if self.front then self.front:free();self.front=nil end
    if self.back then self.back:free();self.back=nil end
    self.owner.window=nil
end

local function finish(self,stock,err)
    if self.closed then return end
    if self.shown then UIManager:close(self,"full") end
    release(self)
    if stock then
        -- The same event as KOReader's own Exit menu. The Kindle launcher
        -- remains responsible for returning control to Amazon's framework.
        UIManager:nextTick(function()
            UIManager:broadcastEvent(require("ui/event"):new("Exit"))
        end)
    elseif err then notice(tostring(err):sub(1,260)) end
end

local function timeCommand(w)
    local t=os.date("*t")
    -- The chroot uses UTC. Interpret the Kindle's wall clock as UTC for display.
    local u=os.date("!*t");u.isdst=t.isdst
    return "D "..tostring(os.time()+os.difftime(os.time(t),os.time(u))).." "..#w.catalog
end
local function send(self,command)
    local s=command.."\n"
    -- MSG_DONTWAIT | MSG_NOSIGNAL. A closed child cannot terminate KOReader.
    assert(C.send(self.socket,s,#s,0x4040)==#s,"Folio stopped reading commands.")
end
local function request(self,command)
    if self.closed or self.busy then return true end
    self.busy=true;self.deadline=os.time()+8
    local ok,err=pcall(send,self,command)
    if not ok then finish(self,false,err) else UIManager:scheduleIn(0.01,self.poll) end
    return true
end
local Catalog=(function()
-- CATALOG
end)()
local Handoff=(function()
-- HANDOFF
end)()
Covers=(function()
-- COVERS
end)()
local Books=(function()
-- BOOKS
end)()
local function saveState(self,data)
    assert(#data<1500 and data:match("^1 [0-9 %-]+$"),"Bad state from the reader.")
    if data==self.saved then return end
    local p=self.base.."/folio.state"
    local f=io.open(p..".new","wb")
    if not f then return end
    local ok=f:write(data)
    local done=f:close()
    if ok and done and os.rename(p..".new",p) then self.saved=data end
end
local function onHeader(self,s)
    if s=="FOLIO/1" and not self.started then
        self.started=true
        local f=io.open(self.base.."/folio.state","rb")
        if f then
            local v=f:read(1500);f:close()
            if v and #v<1500 and v:match("^1 [0-9 %-]+$") then
                self.saved=v;send(self,"S "..v)
            end
        end
        self.catalog=Catalog.load()
        self.deadline=os.time()+8
        send(self,timeCommand(self))
    elseif s=="B" and self.started and not self.books then Books.open(self)
    elseif self.books and (s=="L 0" or s=="L 1") then self.books.dark=s=="L 1"
    elseif not self.books and s:match("^H [01] %d+ %-?%d+$") then
        local offset,drop=s:match("^H [01] (%d+) (%-?%d+)$")
        self.homeOffset,self.homeDrop=tonumber(offset),tonumber(drop)
        self.homeDark=s:sub(3,3)=="1"
    elseif not self.books and s:match("^O %d+$") then
        self.selection=self.catalog[tonumber(s:sub(3))+1]
    elseif s:sub(1,2)=="S " then saveState(self,s:sub(3))
    elseif s=="R "..tostring(W*H) then self.received=0
    elseif s=="X Kindle" then finish(self,true)
    elseif s=="X KOReader" then finish(self,false)
    else error("Could not start the reader. "..s:sub(1,160)) end
end

-- Nonblocking, bounded reads. Never monopolize KOReader's event loop if
-- the process is missing or a display frame is incomplete.
local function pump(self)
    if self.closed then return end
    assert(os.time()<=self.deadline,"Folio took too long to respond. Returned to KOReader.")
    for _=1,1800 do
        local pixels=self.received~=nil
        local dst=pixels and (ffi.cast("uint8_t *",self.back.data)+self.received) or self.byte
        local want=pixels and (W*H-self.received) or 1
        local n=tonumber(C.recv(self.socket,dst,want,0x40))
        if n<0 and (ffi.errno()==11 or ffi.errno()==4) then break end
        assert(n>0,self.started and "The Folio reader stopped." or "The Folio launcher stopped before the first frame.")
        if pixels then
            self.received=self.received+n
            if self.received==W*H then
                Covers.begin(self)
                if self.books then Books.paint(self) end
                if self.homeOffset then
                    Books.paintHome(self,self.homeOffset,self.homeDark,self.homeDrop)
                    self.homeOffset=nil
                end
                self.front,self.back=self.back,self.front
                self.received=nil;self.busy=false
                if not self.shown then self.shown=true;UIManager:show(self,"full") end
                self.frames=self.frames+1
                UIManager:setDirty(self,self.frames%8==1 and "full" or "partial")
                if self.selection then
                    local b=self.selection
                    self.selection=nil
                    Books.choose(self,b)
                else
                    Covers.finish(self,Books.redraw)
                end
                return
            end
        elseif self.byte[0]==10 then
            local s=self.header;self.header=""
            onHeader(self,s)
            if self.closed then return end
        else
            self.header=self.header..string.char(self.byte[0])
            assert(#self.header<1550,"Invalid display data.")
        end
    end
    UIManager:scheduleIn(0.008,self.poll)
end

local function launch(owner)
    if owner.window then return end
    local sw,sh=runtime()
    -- Use KOReader's real screen for refreshes and input, but keep the actual
    -- frame one-to-one so type and pixel art stay sharp on the PW6.
    local dx,dy=math.floor((sw-W)/2),math.floor((sh-H)/2)
    local Screen=require("ui/widget/container/inputcontainer"):extend{
        name="FolioScreen",covers_fullscreen=true,stop_events_propagation=true,
        is_always_active=false,modal=true,owner=owner,frames=0,header="",busy=true,
    }
    function Screen:init()
        self.dimen=require("ui/geometry"):new{x=0,y=0,w=sw,h=sh}
        self.key_events.FolioLeave={{"Back"},{"Home"}}
        local full={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1}
        self:registerTouchZones({
            {id="folio_hold",ges="hold",screen_zone=full,handler=function()
                finish(self,false);return true
            end},
            {id="folio_tap",ges="tap",screen_zone=full,handler=function(ges)
                local x,y=ges.pos.x-dx,ges.pos.y-dy
                if x<0 or x>=W or y<0 or y>=H then return true end
                if self.books then return Books.gesture(self,x,y) end
                return request(self,string.format("T %d %d",x,y))
            end},
            {id="folio_swipe",ges="swipe",screen_zone=full,handler=function(ges)
                if self.books then return Books.gesture(self,-1,1700,ges.direction) end
                if ges.direction=="west" then return request(self,"K next") end
                if ges.direction=="east" then return request(self,"K prev") end
                if ges.direction=="south" then return request(self,"K back") end
                return true
            end},
        })
    end
    function Screen:getSize() return self.dimen end
    function Screen:paintTo(bb,x,y)
        if self.front and not self.closed then
            if sw~=W or sh~=H then bb:paintRect(x,y,sw,sh,BB.COLOR_WHITE) end
            bb:blitFrom(self.front,x+dx,y+dy,0,0,W,H)
        end
    end
    function Screen:onFolioLeave() finish(self,false);return true end
    Screen.onHome=Screen.onFolioLeave
    function Screen:onCloseWidget() release(self) end
    function Screen:onSuspend() finish(self,false) end
    function Screen:onSetRotationMode() finish(self,false) end
    local w=Screen:new{}
    owner.window=w
    w.base=owner.path or "plugins/folio.koplugin"
    w.front=BB.new(W,H,BB.TYPE_BB8)
    w.back=BB.new(W,H,BB.TYPE_BB8)
    w.byte=ffi.new("uint8_t[1]")
    unpackRuntime(w)
    spawn(w)
    w.deadline=os.time()+9
    w.poll=function()
        local ok,err=pcall(pump,w)
        if not ok then finish(w,false,err) end
    end
    w.clock=function()
        if w.closed then return end
        if not w.busy and not w.books then request(w,timeCommand(w)) end
        if not w.closed then UIManager:scheduleIn(61-tonumber(os.date("%S")),w.clock) end
    end
    UIManager:scheduleIn(0.02,w.poll)
    UIManager:scheduleIn(61-tonumber(os.date("%S")),w.clock)
end
function Folio:init()
    self.ui.menu:registerToMainMenu(self)
end
function Folio:addToMainMenu(menu)
    menu.folio={
        text="Folio",sorting_hint="more_tools",
        callback=function()
            UIManager:nextTick(function()
                local ok,err=pcall(launch,self)
                if not ok then
                    if self.window then release(self.window) end
                    notice(tostring(err))
                end
            end)
        end,
    }
end
function Folio:onSuspend()
    if self.window then finish(self.window,false) end
end
function Folio:onCloseWidget()
    if self.window then finish(self.window,false) end
end
return Folio
