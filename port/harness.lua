-- Only the outer KOReader UI and event loop are simulated. The plugin,
-- process pipes, unpacked Alpine chroot, reader and 8-bit frames are real.
local ffi = require("ffi")
local C = ffi.C
ffi.cdef[[
    int fork(void);
    int waitpid(int, int *, int);
    int usleep(unsigned int);
    void _exit(int);
]]
io.stdout:setvbuf("no")
io.stderr:setvbuf("no")
local W, H = 1264, 1680
local sw,sh = 1272,1696
local dx,dy = 4,8

local function module(name, object)
    package.preload[name] = function() return object end
end
local function now()
    local f = assert(io.open("/proc/uptime","r"))
    local t = f:read("*n")
    f:close()
    return t
end

local Widget = {}
function Widget:extend(o)
    return setmetatable(o or {}, {__index = self})
end
function Widget:new(o)
    local w = self:extend(o)
    w.key_events = w.key_events or {}
    if w.init then w:init() end
    return w
end
function Widget:registerTouchZones(zones)
    self.zones = self.zones or {}
    for _, zone in ipairs(zones) do
        self.zones[zone.ges] = zone
    end
end
function Widget:getSize()
    return self.dimen or {x=0, y=0, w=W, h=H}
end

module("ui/widget/container/widgetcontainer", Widget)
module("ui/widget/container/inputcontainer", Widget)
module("ui/geometry", Widget)
module("ui/widget/infomessage", Widget:extend{info=true})
module("ui/event", {new=function(_,name) return {name=name} end})
local screen = {getWidth=function() return sw end, getHeight=function() return sh end}
module("device", {screen=screen, isKindle=function() return true end})

local fixture=dofile("/fixtures.lua")
local BB = {TYPE_BB8=1,COLOR_WHITE=255,COLOR_BLACK=0}
function BB.new(w,h,kind)
    assert(w==W and h==H and kind==BB.TYPE_BB8, "unexpected display geometry or format")
    local b={data=ffi.new("uint8_t[?]",w*h)}
    function b:free() self.data=nil end
    return b
end
module("ffi/blitbuffer", BB)

local children = {}
local util = {}
function util.runInSubProcess(callback, use_pipe, detach)
    assert(not use_pipe)
    local pid = C.fork()
    assert(pid>=0, "fork failed")
    if pid==0 then
        if detach then
            local inner=C.fork()
            if inner~=0 then C._exit(inner<0 and 1 or 0) end
        end
        local ok, err = pcall(callback)
        if not ok then io.stderr:write("Child error: ", tostring(err), "\n") end
        C._exit(1)
    end
    if detach then C.waitpid(pid,nil,0);return pid end
    children[pid]=true
    return pid
end
function util.isSubProcessDone(pid, wait)
    local status=ffi.new("int[1]")
    local rc=C.waitpid(pid,status,wait and 0 or 1)
    if rc==0 then return false end
    children[pid]=nil
    return true,tonumber(status[0])
end
module("ffi/util", util)

local scheduled = {}
local active, exited, repaint, last_info = nil, false, 0, ""
local UI = {}
function UI:show(w)
    if w.dialog then fixture.dialog=w;return end
    if w.info then
        last_info=w.text or "unknown message"
        io.stderr:write("KOReader message: ",last_info,"\n")
        return
    end
    assert(not active, "unexpected second full-screen widget")
    active=w
    self:setDirty(w)
end
function UI:close(w)
    if w.dialog then fixture.dialog=nil;return end
    if w==active then active=nil end
    if w.onCloseWidget then w:onCloseWidget() end
end
function UI:setDirty(w)
    if active and active.front and active.front.data then
        repaint=repaint+1
    end
end
function UI:scheduleIn(delay, fn, ...)
    scheduled[#scheduled+1]={time=now()+delay, fn=fn, args={...}}
end
function UI:nextTick(fn, ...)
    self:scheduleIn(0,fn,...)
end
function UI:unschedule(fn)
    for i=#scheduled,1,-1 do
        if scheduled[i].fn==fn then table.remove(scheduled,i) end
    end
end
function UI:broadcastEvent(ev)
    assert(ev.name=="Exit", "unexpected KOReader broadcast")
    assert(not active, "Exit was signalled before Folio closed")
    exited=true
end
module("ui/uimanager",UI)

local function waitfor(message, ready)
    local deadline=now()+9
    while not ready() do
        local current=now()
        if current>deadline then error("Timed out waiting for "..message..". "..last_info) end
        local soonest=1
        for i=2,#scheduled do
            if scheduled[i].time<scheduled[soonest].time then soonest=i end
        end
        if scheduled[soonest] and scheduled[soonest].time<=current then
            local work=table.remove(scheduled,soonest)
            work.fn(unpack(work.args))
        else
            C.usleep(3000)
        end
    end
end
local function getframe()
    assert(active and active.front and active.front.data, "missing screen")
    local current
    local size=active:getSize()
    assert(size.w==sw and size.h==sh,"wrong KOReader widget size")
    local cleared=false
    local canvas = {paintRect=function(_,x,y,w,h,color)
        assert(x==0 and y==0 and w==sw and h==sh and color==BB.COLOR_WHITE)
        cleared=true
    end, blitFrom=function(_, source, x,y,u,v,w,h)
        assert(cleared or (sw==W and sh==H),"margins were not cleared")
        assert(x==dx and y==dy and u==0 and v==0 and w==W and h==H, "incorrect paint bounds")
        current=ffi.string(source.data,w*h)
    end}
    active:paintTo(canvas,0,0)
    return assert(current, "paintTo didn't blit a screen")
end
local function input(kind,x,y,direction)
    local gesture=assert(active.zones[kind], "missing gesture "..kind)
    gesture.handler({ges=kind,pos={x=x+dx,y=y+dy},direction=direction})
end
local function tap(x,y,direction)
    local before=repaint
    input(direction and "swipe" or "tap",x,y,direction)
    waitfor("tap repaint",function() return active and not active.busy and repaint>before end)
    return getframe()
end
local function idle()
    return not active and not next(children) and #scheduled==0
end
local path="plugins/folio.koplugin"
local menu, registered = {}, nil
local ui={menu={registerToMainMenu=function(_,plugin) registered=plugin end}}
local Plugin=dofile(path.."/main.lua")
Plugin.path=path
local plugin=Plugin:new{ui=ui}
assert(registered==plugin,"plugin did not register")
plugin:addToMainMenu(menu)
local launch=assert(menu.folio.callback,"Folio menu missing")
local function start()
    local before=repaint
    launch()
    waitfor("first frame",function() return active and not active.busy and repaint>before end)
    assert(next(children),"reader is not running")
    return getframe()
end
-- Negative cases operate only on the guest's disposable copy of the package.
local function rejected(pattern)
    last_info=""
    launch()
    waitfor("launch refusal", function() return idle() and last_info~="" end)
    assert(last_info:find(pattern,1,true),last_info)
    assert(not exited and not plugin.window)
end
sw,sh=1696,1272
rejected("portrait")
sw,sh=1072,1448
rejected("1072")
sw,sh=1272,1696
local bin=path.."/payload.bin"
assert(os.rename(bin,bin..".stage"))
local bad=assert(io.open(bin,"wb"))
assert(bad:write("truncated"))
assert(bad:close())
rejected("Incomplete Folio payload")
assert(os.rename(bin..".stage",bin))
print("PASS  Wrong display dimensions and truncated payload failed before launch")
local home=start()
input("tap",-1,900)
input("tap",W,900)
input("tap",840,-1)
input("tap",840,H)
assert(not active.busy,"a tap in the bezel margin was passed to the reader")
print("PASS  PW6 1272x1696 widget, centered canvas and bezel taps")
local levels={}
for i=1,#home,5 do levels[home:byte(i)]=true end
local n=0
for _ in pairs(levels) do n=n+1 end
assert(n==16,"expected 16 rendered ink levels, got "..n)
print("PASS  Registered the actual plugin and received a 16-level 1264x1680 buffer")
assert(#active.catalog==12 and not active.books)
assert(fixture.labels[1]=="Story 1" and fixture.labels[3]=="Story 2" and fixture.labels[7]=="Story 4")
tap(1040,725)
assert(fixture.dialog and fixture.dialog.ok_text=="Open in Kindle" and fixture.dialog.text:find("Story 1",1,true))
UI:close(fixture.dialog)
fixture.labels={}
tap(1176,1363)
assert(fixture.labels[3]=="Story 5")
tap(215,1130)
assert(fixture.dialog and fixture.dialog.text:find("Story 5",1,true))
UI:close(fixture.dialog)
tap(600,750,"east")
tap(1077,890)
assert(active.books and #active.books.rows==12 and active.books.rows[1].title=="Story 1")
assert(tap(120,157)==home)
print("PASS  Home, shelf paging, real title selection and View All use device records")

local function samples()
    tap(195,47)
    local grid=tap(354,423)
    assert(not active.books and grid~=home)
    return grid
end
samples()
local page1=tap(220,550)
local page2=tap(1080,900)
assert(home~=page1 and page1~=page2,"page tap did not change the frame")
assert(tap(10,600,"east")==page1 and tap(1100,600,"west")==page2,"swipe mismatch")
local resumed=tap(60,58)
assert(resumed~=page2 and resumed~=home,"expected the sample grid")
tap(158,1519)
assert(active.books and #active.books.rows==12)
assert(tap(110,161)==home,"My Books returned to demo shelf")
print("PASS  Sample Stories is separate from Home and My Books")
input("hold",600,840)
waitfor("return to KOReader",idle)
assert(not exited,"hold should leave KOReader open")
print("PASS  Hold closed Folio and reaped the child without exiting KOReader")
fixture.labels={}
start()
assert(fixture.labels[1]=="Story 1" and #active.catalog==12)
samples()
assert(tap(220,550)==page2,"reader did not resume at the same page")
tap(60,58)
print("PASS  Launch opens real titles while keeping sample progress separate")
active:onSuspend()
waitfor("safe suspend",idle)
assert(not exited)
start()
active:onSetRotationMode()
waitfor("rotation exit",idle)
assert(not exited)
print("PASS  Suspend and rotation dismissed the reader and released child resources")
start()
-- Simulate an unexpected reader failure in this disposable QEMU guest.
-- The process must be ours, and the plugin must not ask KOReader to exit.
local child=assert(active.pid)
assert(child>1 and children[child])
last_info=""
assert(C.kill(child,15)==0)
C.usleep(20000)
input("tap",154,1518)
waitfor("recovery from a stopped child",function() return idle() and last_info~="" end)
assert(not exited and not plugin.window)
print("PASS  An unexpected reader exit returned control to the KOReader stub")
start()
tap(550,40)
input("tap",650,508)
waitfor("Special menu return",idle)
assert(not exited)
print("PASS  Special menu returned to KOReader")
fixture.empty=true
fixture.labels={}
start()
assert(#active.catalog==0 and #fixture.labels==0)
tap(1070,900)
assert(active.books and #active.books.rows==0 and #fixture.labels==0 and active.books.warn==0)
tap(110,160)
fixture.unavailable=true
tap(158,1519)
assert(active.books and #active.books.rows==0 and #fixture.labels==0 and active.books.warn==1)
input("hold",600,840)
waitfor("empty device exit",idle)
fixture.empty=false
fixture.unavailable=false
print("PASS  Empty or unavailable catalog never falls back to the bundled stories")
fixture.labels={}
start()
local shelf=tap(158,1519)
assert(active.books and active.books.warn==0 and #active.books.rows==12,"Expected nine catalog books and three files")
assert(fixture.labels[1]=="Story 1" and fixture.labels[2]=="Writer 1","title or author wrong")
assert(shelf~=tap(400,871,"west") and active.books.page==2)
assert(tap(400,871,"east")==shelf and active.books.page==1)
tap(412,275)
assert(#active.books.rows==9 and active.books.filter==1)
input("tap",555,485)
assert(fixture.dialog and fixture.dialog.ok_text=="Open in Kindle")
UI:close(fixture.dialog)
input("tap",555,635)
assert(fixture.dialog and fixture.dialog.ok_text=="Exit to Kindle")
UI:close(fixture.dialog)
input("tap",1040,262)
assert(fixture.dialog)
fixture.dialog.buttons[1][2].callback()
waitfor("find",function() return not active.busy end)
assert(#active.books.rows==1 and active.books.rows[1].title=="Story 2")
tap(1040,262)
assert(#active.books.rows==9)
tap(650,255)
assert(#active.books.rows==3)
tap(130,162)
assert(not active.books)
print("PASS  Mixed My Books shelf, pagination, swipe, author search, filters and two Kindle prompts")
fixture.unavailable=true
tap(158,1519)
assert(active.books.warn==1 and #active.books.rows==3)
input("tap",460,480)
waitfor("KOReader file open",idle)
assert(fixture.file=="/mnt/us/documents/a.epub" and not exited)
print("PASS  Without a Kindle database the file shelf still opened a personal EPUB via KOReader stub")
fixture.unavailable=false
sw,sh,dx,dy=W,H,0,0
start()
input("tap",840,40)
waitfor("Exit event and child cleanup",function() return idle() and exited end)
print("PASS  Exit to Kindle emitted KOReader's Exit event and reaped the child")
exited=false
start()
tap(155,1519)
input("tap",400,485)
assert(fixture.dialog.ok_text=="Open in Kindle")
fixture.dialog.ok_callback()
UI:close(fixture.dialog)
waitfor("Kindle handoff",function() return idle() and exited end)
assert(not io.open("/tmp/handoff","r"),"should wait for KOReader to close")
